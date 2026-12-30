import Foundation
import Observation
import AuthenticationServices
import CryptoKit
#if os(macOS)
import AppKit
import SystemConfiguration
#endif

// MARK: - Dropbox Errors

public enum DropboxSyncError: LocalizedError, Sendable {
    case notConnected
    case signedOut
    case noAppKey
    case noCode
    case http(Int, String)
    case authFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Dropbox is not connected yet."
        case .signedOut:
            return "Your Dropbox connection expired. Please disconnect and connect again."
        case .noAppKey:
            return "Paste your Dropbox app key first."
        case .noCode:
            return "No sign-in code came back from Dropbox."
        case .http(let code, let text):
            if text.contains("missing_scope") {
                return "Your Dropbox app is missing a permission. In Dropbox App Console → Permissions, check files.metadata.read, files.content.read, and files.content.write, click Submit, then reconnect."
            }
            if code == 429 {
                return "Dropbox asked us to slow down temporarily. Please try syncing again in a moment."
            }
            if code >= 500 {
                return "Dropbox is temporarily unavailable (error \(code)). Please try again soon."
            }
            return "Dropbox returned error \(code). Check your connection and try again."
        case .authFailed(let text):
            if text.contains("redirect_uri") {
                return "Dropbox didn't recognize the redirect link. Add pilotmap-dropbox://auth to your Dropbox app's Redirect URIs."
            }
            return "Dropbox sign-in failed. \(text)"
        case .cancelled:
            return "Sign-in was cancelled."
        }
    }
}

// MARK: - Dropbox OAuth2 PKCE Auth

@MainActor
public final class DropboxSyncAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    public static let shared = DropboxSyncAuth()
    public static let keychainAccount = "sync.dropbox"
    public static let redirectURI = "pilotmap-dropbox://auth"
    public static let redirectScheme = "pilotmap-dropbox"
    public static let appKeyDefaultsKey = "PilotMap.DropboxAppKey"

    /// Injected by the iOS app target so `PilotMapCoreiOS` stays free of `UIApplication.shared` (App Extension safe).
    public var openExternalURL: ((URL) -> Void)?
    public var presentationAnchorProvider: (() -> ASPresentationAnchor)?

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }

    private var activeSession: ASWebAuthenticationSession?
    private var cachedAccessToken: (token: String, expiresAt: Date)?
    private var activeRefreshTask: Task<String, Error>?
    private var pendingVerifier: String?
    private var pendingState: String?

    private static let authSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 60
        return URLSession(configuration: cfg)
    }()

    nonisolated public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            if let provided = presentationAnchorProvider {
                return provided()
            }
            #if os(macOS)
            return NSApp.keyWindow ?? NSApp.windows.first ?? NSWindow()
            #else
            return ASPresentationAnchor()
            #endif
        }
    }

    public var appKey: String {
        get {
            (UserDefaults.standard.string(forKey: Self.appKeyDefaultsKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.appKeyDefaultsKey)
        }
    }

    public var isConnected: Bool {
        KeychainStore.load(Self.keychainAccount) != nil
    }

    public func disconnect() {
        activeSession?.cancel()
        activeSession = nil
        activeRefreshTask?.cancel()
        activeRefreshTask = nil
        pendingVerifier = nil
        pendingState = nil
        KeychainStore.delete(Self.keychainAccount)
        cachedAccessToken = nil
    }

    private func authorizeURL(verifier: String, state: String, includeRedirect: Bool) throws -> URL {
        guard !appKey.isEmpty else { throw DropboxSyncError.noAppKey }
        guard var comps = URLComponents(string: "https://www.dropbox.com/oauth2/authorize") else {
            throw DropboxSyncError.authFailed("Invalid Dropbox authorization URL.")
        }
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "code_challenge", value: Self.codeChallenge(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "token_access_type", value: "offline"),
            URLQueryItem(name: "state", value: state)
        ]
        if includeRedirect {
            comps.queryItems?.append(URLQueryItem(name: "redirect_uri", value: Self.redirectURI))
        }
        guard let url = comps.url else {
            throw DropboxSyncError.authFailed("Could not build Dropbox authorization URL.")
        }
        return url
    }

    public func connect() async throws {
        let verifier = try Self.randomString()
        let state = try Self.randomString()
        let url = try authorizeURL(verifier: verifier, state: state, includeRedirect: true)
        let code = try await runWebAuth(url: url, expectedState: state)
        try await exchangeCode(code, verifier: verifier, includeRedirect: true)
    }

    public func startCodePasteFlow() throws -> URL {
        let verifier = try Self.randomString()
        let state = try Self.randomString()
        pendingVerifier = verifier
        pendingState = state
        let url = try authorizeURL(verifier: verifier, state: state, includeRedirect: false)
        if let opener = openExternalURL {
            opener(url)
        } else {
            #if os(macOS)
            NSWorkspace.shared.open(url)
            #endif
        }
        return url
    }

    public func finishCodePasteFlow(_ pastedCode: String) async throws {
        let code = pastedCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let verifier = pendingVerifier, !code.isEmpty else { throw DropboxSyncError.noCode }
        try await exchangeCode(code, verifier: verifier, includeRedirect: false)
        pendingVerifier = nil
        pendingState = nil
    }

    private func runWebAuth(url: URL, expectedState: String) async throws -> String {
        let sessionBox = SessionCancelBox()
        let callback: URL = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                let session = ASWebAuthenticationSession(url: url, callbackURLScheme: Self.redirectScheme) { [weak self] url, error in
                    Task { @MainActor in
                        self?.activeSession = nil
                    }
                    if let url {
                        cont.resume(returning: url)
                    } else if let asErr = error as? ASWebAuthenticationSessionError, asErr.code == .canceledLogin {
                        cont.resume(throwing: DropboxSyncError.cancelled)
                    } else {
                        cont.resume(throwing: error ?? DropboxSyncError.cancelled)
                    }
                }
                session.presentationContextProvider = self
                session.prefersEphemeralWebBrowserSession = false
                self.activeSession = session
                sessionBox.session = session
                if !session.start() {
                    self.activeSession = nil
                    sessionBox.session = nil
                    cont.resume(throwing: DropboxSyncError.authFailed("Could not open the Dropbox sign-in window."))
                }
            }
        } onCancel: {
            Task { @MainActor in
                sessionBox.session?.cancel()
            }
        }

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let returnedState = items.first(where: { $0.name == "state" })?.value
        guard returnedState == expectedState else {
            PilotMapLog.security.error("Dropbox OAuth callback state mismatch")
            throw DropboxSyncError.authFailed("Sign-in security check failed. Please try connecting again.")
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw DropboxSyncError.noCode
        }
        return code
    }

    private final class SessionCancelBox: @unchecked Sendable {
        @MainActor var session: ASWebAuthenticationSession?
        nonisolated init() {}
    }

    private func exchangeCode(_ code: String, verifier: String, includeRedirect: Bool) async throws {
        var params = [
            "client_id": appKey,
            "code": code,
            "code_verifier": verifier,
            "grant_type": "authorization_code"
        ]
        if includeRedirect {
            params["redirect_uri"] = Self.redirectURI
        }
        let tokens = try await Self.tokenRequest(params)
        guard let refresh = tokens.refresh_token else {
            throw DropboxSyncError.authFailed("Dropbox did not return a refresh token. Check 'token_access_type=offline'.")
        }
        guard KeychainStore.save(refresh, for: Self.keychainAccount) else {
            throw DropboxSyncError.authFailed("Could not save your Dropbox sign-in securely in Keychain.")
        }
        cachedAccessToken = (tokens.access_token, Date().addingTimeInterval(Double(tokens.expires_in) - 60))
    }

    public func validAccessToken() async throws -> String {
        if let cached = cachedAccessToken, cached.expiresAt > Date() {
            return cached.token
        }
        if let inflight = activeRefreshTask {
            return try await inflight.value
        }
        guard let refresh = KeychainStore.load(Self.keychainAccount) else {
            throw DropboxSyncError.notConnected
        }
        let key = appKey
        let task = Task<String, Error> {
            let tokens = try await Self.tokenRequest([
                "client_id": key,
                "refresh_token": refresh,
                "grant_type": "refresh_token"
            ])
            return tokens.access_token + "\n" + String(tokens.expires_in) + "\n" + (tokens.refresh_token ?? "")
        }
        activeRefreshTask = task
        defer { activeRefreshTask = nil }

        do {
            let packed = try await task.value
            let parts = packed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 2, let expiresIn = Int(parts[1]) else {
                throw DropboxSyncError.authFailed("Invalid token response from Dropbox.")
            }
            let accessToken = parts[0]
            if parts.count >= 3, !parts[2].isEmpty {
                KeychainStore.save(parts[2], for: Self.keychainAccount)
            }
            cachedAccessToken = (accessToken, Date().addingTimeInterval(Double(expiresIn) - 60))
            return accessToken
        } catch DropboxSyncError.authFailed(let text) where text.contains("invalid_grant") {
            KeychainStore.delete(Self.keychainAccount)
            cachedAccessToken = nil
            throw DropboxSyncError.signedOut
        }
    }

    public func invalidateCachedToken() {
        cachedAccessToken = nil
    }

    private static func tokenRequest(_ params: [String: String]) async throws -> TokenResponse {
        guard let tokenURL = URL(string: "https://api.dropboxapi.com/oauth2/token") else {
            throw DropboxSyncError.authFailed("Invalid Dropbox token URL.")
        }
        var req = URLRequest(url: tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let encoded = body.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8) else {
            throw DropboxSyncError.authFailed("Could not encode sign-in request.")
        }
        req.httpBody = encoded
        let (data, resp) = try await authSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let bodyText = String(data: data, encoding: .utf8) ?? "HTTP \(code)"
            PilotMapLog.sync.error("Dropbox token request failed HTTP \(code)")
            throw DropboxSyncError.authFailed(bodyText)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private static func codeChallenge(_ verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func randomString() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            PilotMapLog.security.error("SecRandomCopyBytes failed with status \(status)")
            throw DropboxSyncError.authFailed("Could not generate a secure sign-in token.")
        }
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Dropbox API v2 Client

public struct DropboxEntry: Sendable {
    public let tag: String
    public let name: String
    public let pathLower: String
    public let pathDisplay: String
    public let rev: String?
}

public final class DropboxClient: Sendable {
    private let session: URLSession
    private let tokenProvider: @Sendable () async throws -> String
    private let tokenInvalidator: @Sendable () async -> Void

    public static func makeDefaultSession() -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg)
    }

    public init(
        session: URLSession = DropboxClient.makeDefaultSession(),
        tokenProvider: (@Sendable () async throws -> String)? = nil,
        tokenInvalidator: (@Sendable () async -> Void)? = nil
    ) {
        self.session = session
        self.tokenProvider = tokenProvider ?? { try await DropboxSyncAuth.shared.validAccessToken() }
        self.tokenInvalidator = tokenInvalidator ?? { await MainActor.run { DropboxSyncAuth.shared.invalidateCachedToken() } }
    }

    /// Encodes a dictionary as ASCII-safe JSON for `Dropbox-API-Arg`, using proper UTF-16 surrogate pairs for emoji / non-BMP characters.
    public static func argHeader(_ dict: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let raw = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        var out = ""
        out.reserveCapacity(raw.count)
        for unit in raw.utf16 {
            if unit < 0x80 {
                if let scalar = UnicodeScalar(unit) {
                    out.append(Character(scalar))
                }
            } else {
                out += String(format: "\\u%04x", unit)
            }
        }
        return out
    }

    private func authorizedRequest(_ build: (String) -> URLRequest) async throws -> Data {
        var didRefresh401 = false
        let maxAttempts = 3
        for attempt in 0..<maxAttempts {
            try Task.checkCancellation()
            let token = try await tokenProvider()
            let req = build(token)
            let (data, resp) = try await session.data(for: req)
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? 0
            if (200..<300).contains(code) { return data }

            if code == 401 && !didRefresh401 {
                didRefresh401 = true
                await tokenInvalidator()
                continue
            }

            if (code == 429 || (500...599).contains(code)) && attempt < maxAttempts - 1 {
                let retryAfter = http?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                let delay = retryAfter ?? (pow(2.0, Double(attempt)) * 0.8)
                PilotMapLog.sync.warning("Dropbox HTTP \(code); retrying in \(delay, privacy: .public)s")
                try await Task.sleep(for: .seconds(min(30.0, max(0.25, delay))))
                continue
            }

            let text = String(data: data, encoding: .utf8) ?? ""
            PilotMapLog.sync.error("Dropbox API HTTP \(code): \(String(text.prefix(240)), privacy: .private)")
            throw DropboxSyncError.http(code, String(text.prefix(300)))
        }
        throw DropboxSyncError.signedOut
    }

    private func rpc(_ endpoint: String, body: [String: Any]) async throws -> Data {
        guard let url = URL(string: "https://api.dropboxapi.com/2/\(endpoint)") else {
            throw DropboxSyncError.http(0, "Invalid Dropbox endpoint.")
        }
        let payload = try JSONSerialization.data(withJSONObject: body)
        return try await authorizedRequest { token in
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = payload
            return req
        }
    }

    public func listFolder(path: String = "", recursive: Bool = true) async throws -> [DropboxEntry] {
        struct ListReply: Decodable {
            struct Item: Decodable {
                let tag: String
                let name: String
                let path_lower: String?
                let path_display: String?
                let rev: String?
                enum CodingKeys: String, CodingKey {
                    case tag = ".tag", name, path_lower, path_display, rev
                }
            }
            let entries: [Item]
            let cursor: String
            let has_more: Bool
        }

        let firstData: Data
        do {
            firstData = try await rpc("files/list_folder", body: ["path": path, "recursive": recursive])
        } catch DropboxSyncError.http(409, let text) where text.contains("not_found") {
            return []
        }

        var reply = try JSONDecoder().decode(ListReply.self, from: firstData)
        var all: [DropboxEntry] = []
        while true {
            try Task.checkCancellation()
            all += reply.entries.map {
                DropboxEntry(
                    tag: $0.tag,
                    name: $0.name,
                    pathLower: $0.path_lower ?? "\(path)/\($0.name)".lowercased(),
                    pathDisplay: $0.path_display ?? "\(path)/\($0.name)",
                    rev: $0.rev
                )
            }
            guard reply.has_more else { break }
            let nextData = try await rpc("files/list_folder/continue", body: ["cursor": reply.cursor])
            reply = try JSONDecoder().decode(ListReply.self, from: nextData)
        }
        return all
    }

    public func download(path: String) async throws -> Data {
        guard let url = URL(string: "https://content.dropboxapi.com/2/files/download") else {
            throw DropboxSyncError.http(0, "Invalid Dropbox download URL.")
        }
        let arg = Self.argHeader(["path": path])
        return try await authorizedRequest { token in
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue(arg, forHTTPHeaderField: "Dropbox-API-Arg")
            return req
        }
    }

    public func upload(path: String, data: Data) async throws {
        guard let url = URL(string: "https://content.dropboxapi.com/2/files/upload") else {
            throw DropboxSyncError.http(0, "Invalid Dropbox upload URL.")
        }
        let arg = Self.argHeader(["path": path, "mode": "overwrite", "mute": true])
        _ = try await authorizedRequest { token in
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue(arg, forHTTPHeaderField: "Dropbox-API-Arg")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.httpBody = data
            return req
        }
    }

    public func delete(path: String) async throws {
        _ = try await rpc("files/delete_v2", body: ["path": path])
    }

    public func whoAmI() async -> String? {
        struct Account: Decodable { let email: String? }
        guard let url = URL(string: "https://api.dropboxapi.com/2/users/get_current_account") else { return nil }
        guard let data = try? await authorizedRequest({ token in
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("null".utf8)
            return req
        }) else { return nil }
        return (try? JSONDecoder().decode(Account.self, from: data))?.email
    }
}

// MARK: - Dropbox Sync Engine (10.1 & 10.7)

@MainActor
@Observable
public final class DropboxSyncEngine {
    public static let shared = DropboxSyncEngine()

    /// Injected by the iOS app target so `PilotMapCoreiOS` stays App Extension safe.
    public static var deviceNameProvider: (() -> String)?

    private static let enabledKey = "PilotMap.DropboxSyncEnabled"
    private static let deviceIDKey = "PilotMap.SyncDeviceID"
    nonisolated private static let ledgerFileName = "sync-ledger.json"

    public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled && isConnected {
                startTimer()
                scheduleSyncSoon(delay: 1.5)
            } else {
                stopTimer()
            }
        }
    }

    public private(set) var isConnected: Bool
    public private(set) var isSyncing: Bool = false
    public private(set) var accountEmail: String?
    public private(set) var lastSyncDate: Date?
    public private(set) var lastSummary: String = "Not synced yet"
    public private(set) var lastError: String?
    public private(set) var connectedDevices: [SyncedDeviceInfo] = []
    public private(set) var recentEvents: [SyncLogEntry] = []

    @ObservationIgnored private let client = DropboxClient()
    @ObservationIgnored private var periodicTask: Task<Void, Never>?
    @ObservationIgnored private var pendingTask: Task<Void, Never>?
    @ObservationIgnored private var activeSyncTask: Task<Void, Never>?
    @ObservationIgnored private var needsFollowUpSync: Bool = false
    @ObservationIgnored private var boundLibraryURL: URL?
    @ObservationIgnored private var boundActiveMapID: (() -> UUID?)?
    @ObservationIgnored private var boundOnChanged: (() -> Void)?

    nonisolated private static func makeEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    nonisolated private static func makeDecoder() -> JSONDecoder {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return dec
    }

    public static var deviceID: String {
        if let saved = UserDefaults.standard.string(forKey: deviceIDKey), !saved.isEmpty {
            return saved
        }
        let fresh = UUID().uuidString.lowercased()
        UserDefaults.standard.set(fresh, forKey: deviceIDKey)
        return fresh
    }

    public static var deviceName: String {
        if let provider = deviceNameProvider {
            return provider()
        }
        #if os(macOS)
        return (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
        #else
        return ProcessInfo.processInfo.hostName
        #endif
    }

    public static var devicePlatform: String {
        #if os(macOS)
        return "macOS"
        #else
        return "iOS"
        #endif
    }

    private init() {
        self.isEnabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        self.isConnected = DropboxSyncAuth.shared.isConnected
    }

    public func bind(
        libraryURL: URL,
        activeMapID: @escaping () -> UUID?,
        onLibraryChanged: @escaping () -> Void
    ) {
        self.boundLibraryURL = libraryURL
        self.boundActiveMapID = activeMapID
        self.boundOnChanged = onLibraryChanged
        self.isConnected = DropboxSyncAuth.shared.isConnected
        if isEnabled && isConnected {
            startTimer()
            Task { await refreshAccountEmail() }
        }
    }

    public func connect() async throws {
        try await DropboxSyncAuth.shared.connect()
        isConnected = true
        isEnabled = true
        lastError = nil
        appendLog("Connected to Dropbox")
        await refreshAccountEmail()
        startTimer()
        if let lib = boundLibraryURL {
            await syncNow(libraryURL: lib, activeMapID: boundActiveMapID?(), onLibraryChanged: boundOnChanged)
        }
    }

    public func finishCodePasteFlow(_ code: String) async throws {
        try await DropboxSyncAuth.shared.finishCodePasteFlow(code)
        isConnected = true
        isEnabled = true
        lastError = nil
        appendLog("Connected to Dropbox with sign-in code")
        await refreshAccountEmail()
        startTimer()
        if let lib = boundLibraryURL {
            await syncNow(libraryURL: lib, activeMapID: boundActiveMapID?(), onLibraryChanged: boundOnChanged)
        }
    }

    public func disconnect() {
        activeSyncTask?.cancel()
        activeSyncTask = nil
        needsFollowUpSync = false
        DropboxSyncAuth.shared.disconnect()
        stopTimer()
        isConnected = false
        isEnabled = false
        isSyncing = false
        accountEmail = nil
        connectedDevices = []
        lastSummary = "Disconnected"
        lastError = nil
        appendLog("Disconnected from Dropbox")
    }

    public func refreshAccountEmail() async {
        guard isConnected else { accountEmail = nil; return }
        accountEmail = await client.whoAmI()
    }

    public func scheduleSyncSoon(delay: TimeInterval = 15) {
        guard isEnabled && isConnected else { return }
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let lib = self.boundLibraryURL else { return }
            await self.syncNow(libraryURL: lib, activeMapID: self.boundActiveMapID?(), onLibraryChanged: self.boundOnChanged)
        }
    }

    public func markMapDeleted(mapID: UUID, in libraryURL: URL) {
        var ledger = Self.loadLedger(in: libraryURL)
        if var existing = ledger[mapID] {
            existing.deletedAt = Date()
            ledger[mapID] = existing
        } else {
            ledger[mapID] = MapSyncLedgerEntry(
                lastSyncedMapHash: "",
                lastSyncedRevision: 0,
                fileHashes: [:],
                deletedAt: Date()
            )
        }
        Self.saveLedger(ledger, in: libraryURL)
        scheduleSyncSoon(delay: 2.0)
    }

    private func startTimer() {
        stopTimer()
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(120))
                guard !Task.isCancelled, let self, self.isEnabled, self.isConnected, let lib = self.boundLibraryURL else {
                    continue
                }
                await self.syncNow(libraryURL: lib, activeMapID: self.boundActiveMapID?(), onLibraryChanged: self.boundOnChanged)
            }
        }
    }

    private func stopTimer() {
        periodicTask?.cancel()
        periodicTask = nil
        pendingTask?.cancel()
        pendingTask = nil
    }

    nonisolated private static func ledgerURL(in libraryURL: URL) -> URL {
        libraryURL.appendingPathComponent(ledgerFileName)
    }

    nonisolated private static func loadLedger(in libraryURL: URL) -> MapSyncLedger {
        let url = ledgerURL(in: libraryURL)
        guard FileManager.default.fileExists(atPath: url.path) else {
            return MapSyncLedger()
        }
        do {
            let data = try Data(contentsOf: url)
            return try makeDecoder().decode(MapSyncLedger.self, from: data)
        } catch {
            PilotMapLog.sync.error("Failed decoding sync-ledger.json: \(error.localizedDescription, privacy: .public)")
            PilotMapLog.record("sync", "Sync ledger unreadable; starting clean baseline.")
            return MapSyncLedger()
        }
    }

    nonisolated private static func saveLedger(_ ledger: MapSyncLedger, in libraryURL: URL) {
        do {
            let data = try makeEncoder().encode(ledger)
            try data.write(to: ledgerURL(in: libraryURL), options: .atomic)
        } catch {
            PilotMapLog.sync.error("Failed saving sync-ledger.json: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func appendLog(_ message: String, isWarning: Bool = false) {
        PilotMapLog.record("sync", message)
        if isWarning {
            PilotMapLog.sync.warning("\(message, privacy: .public)")
        } else {
            PilotMapLog.sync.info("\(message, privacy: .public)")
        }
        recentEvents.insert(SyncLogEntry(message: message, isWarning: isWarning), at: 0)
        if recentEvents.count > 25 {
            recentEvents = Array(recentEvents.prefix(25))
        }
    }

    public func syncNow(
        libraryURL: URL,
        activeMapID: UUID? = nil,
        onLibraryChanged: (() -> Void)? = nil
    ) async {
        guard isConnected else {
            lastError = DropboxSyncError.notConnected.localizedDescription
            return
        }
        if isSyncing {
            needsFollowUpSync = true
            return
        }

        isSyncing = true
        lastError = nil
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performSync(libraryURL: libraryURL, onLibraryChanged: onLibraryChanged)
        }
        activeSyncTask = task
        await task.value
        activeSyncTask = nil
        isSyncing = false

        if needsFollowUpSync && isConnected && isEnabled {
            needsFollowUpSync = false
            await syncNow(libraryURL: libraryURL, activeMapID: activeMapID, onLibraryChanged: onLibraryChanged)
        }
    }

    private func performSync(libraryURL: URL, onLibraryChanged: (() -> Void)?) async {
        let deviceID = Self.deviceID
        let deviceName = Self.deviceName
        let devicePlatform = Self.devicePlatform
        let client = self.client

        do {
            try Task.checkCancellation()

            // 1. Register this device
            let myDevice = SyncedDeviceInfo(id: deviceID, name: deviceName, platform: devicePlatform, lastSeenAt: Date())
            let myDeviceData = try Self.makeEncoder().encode(myDevice)
            try await client.upload(path: "/devices/\(deviceID).json", data: myDeviceData)

            // 2. Build local manifests off MainActor with streaming SHA-256
            let localResult = await Task.detached(priority: .utility) { () -> ([MapSyncManifest], [UUID: URL], [String]) in
                let entries = MapPackageStore.listMaps(in: libraryURL)
                var manifests: [MapSyncManifest] = []
                var urlsByID: [UUID: URL] = [:]
                var warnings: [String] = []
                for entry in entries {
                    do {
                        let manifest = try MapSyncPlanner.buildManifest(for: entry.url, deviceID: deviceID, deviceName: deviceName)
                        manifests.append(manifest)
                        urlsByID[manifest.mapID] = entry.url
                    } catch {
                        warnings.append("Skipped unreadable map “\(entry.meta.title)” during sync.")
                        PilotMapLog.sync.error("Failed building manifest: \(error.localizedDescription, privacy: .public)")
                    }
                }
                return (manifests, urlsByID, warnings)
            }.value

            try Task.checkCancellation()
            let localManifests = localResult.0
            var localURLsByID = localResult.1
            for w in localResult.2 { appendLog(w, isWarning: true) }

            // 3. List Dropbox folder & reuse cached remote manifests when `rev` is unchanged
            let remoteEntries = try await client.listFolder(path: "", recursive: true)
            var ledger = await Task.detached(priority: .utility) { Self.loadLedger(in: libraryURL) }.value
            var cachedRevs = ledger.cachedManifestRevs ?? [:]
            var cachedManifests = ledger.cachedManifests ?? [:]

            let manifestEntries = remoteEntries.filter {
                $0.tag == "file" && $0.pathLower.hasPrefix("/maps/") && $0.name == "sync-manifest.json"
            }
            var remoteManifests: [MapSyncManifest] = []
            var skippedMapIDs = Set<UUID>()
            for mEntry in manifestEntries {
                try Task.checkCancellation()
                let mapIDString = mEntry.pathLower.split(separator: "/").dropFirst().first.map(String.init)
                let mapUUID = mapIDString.flatMap(UUID.init(uuidString:))
                if let mapUUID, let rev = mEntry.rev, cachedRevs[mapUUID.uuidString] == rev,
                   let cached = cachedManifests[mapUUID.uuidString] {
                    remoteManifests.append(cached)
                    continue
                }
                do {
                    let data = try await client.download(path: mEntry.pathLower)
                    let manifest = try Self.makeDecoder().decode(MapSyncManifest.self, from: data)
                    remoteManifests.append(manifest)
                    if let rev = mEntry.rev {
                        cachedRevs[manifest.mapID.uuidString] = rev
                        cachedManifests[manifest.mapID.uuidString] = manifest
                    }
                } catch {
                    // CRITICAL: Never treat a transient download failure as a missing remote map (prevents overwriting newer remote data!)
                    if let mapUUID { skippedMapIDs.insert(mapUUID) }
                    appendLog("Skipped remote map check due to download error", isWarning: true)
                    PilotMapLog.sync.error("Manifest download failed for \(mEntry.pathLower, privacy: .private): \(error.localizedDescription, privacy: .public)")
                }
            }
            ledger.cachedManifestRevs = cachedRevs
            ledger.cachedManifests = cachedManifests

            let deviceEntries = remoteEntries.filter {
                $0.tag == "file" && $0.pathLower.hasPrefix("/devices/") && $0.name.hasSuffix(".json")
            }
            var devices: [SyncedDeviceInfo] = []
            for dEntry in deviceEntries {
                try Task.checkCancellation()
                if let data = try? await client.download(path: dEntry.pathLower),
                   let info = try? Self.makeDecoder().decode(SyncedDeviceInfo.self, from: data) {
                    devices.append(info)
                }
            }
            connectedDevices = devices.sorted { $0.lastSeenAt > $1.lastSeenAt }

            // 4. Plan sync actions (excluding maps whose remote manifest failed to load)
            let eligibleLocal = localManifests.filter { !skippedMapIDs.contains($0.mapID) }
            let actions = MapSyncPlanner.plan(
                localMaps: eligibleLocal,
                remoteManifests: remoteManifests,
                ledger: ledger
            )

            var uploaded = 0
            var downloaded = 0
            var conflicts = 0
            var didModifyLocal = false

            for action in actions {
                try Task.checkCancellation()
                let remoteBase = "/maps/\(action.mapID.uuidString)"
                switch action.kind {
                case .noop:
                    continue

                case .uploadNewMap, .uploadUpdate:
                    guard let localURL = localURLsByID[action.mapID],
                          let localManifest = action.localManifest else { continue }
                    try await uploadMap(localManifest, from: localURL, files: action.filesToUpload, remoteBase: remoteBase)
                    for rel in action.filesToDeleteRemote {
                        try? await client.delete(path: "\(remoteBase)/\(rel)")
                    }
                    ledger[action.mapID] = ledgerEntry(from: localManifest)
                    await Task.detached(priority: .utility) { [ledger] in Self.saveLedger(ledger, in: libraryURL) }.value
                    uploaded += 1
                    appendLog("Uploaded “\(action.title)”")

                case .downloadNewMap:
                    guard let remoteManifest = action.remoteManifest else { continue }
                    let destURL = MapPackageStore.uniquePackageURL(for: remoteManifest.title, in: libraryURL)
                    try await downloadMapStaged(remoteManifest, to: destURL, files: action.filesToDownload, remoteBase: remoteBase)
                    ledger[action.mapID] = ledgerEntry(from: remoteManifest)
                    await Task.detached(priority: .utility) { [ledger] in Self.saveLedger(ledger, in: libraryURL) }.value
                    localURLsByID[action.mapID] = destURL
                    downloaded += 1
                    didModifyLocal = true
                    appendLog("Downloaded new map “\(action.title)”")

                case .downloadUpdate:
                    guard let localURL = localURLsByID[action.mapID],
                          let remoteManifest = action.remoteManifest else { continue }
                    _ = try? MapPackageStore.createSnapshotBackup(of: localURL, reason: "pre-sync")
                    try await downloadMapStaged(remoteManifest, to: localURL, files: action.filesToDownload, remoteBase: remoteBase)
                    for rel in action.filesToDeleteLocal {
                        if let safe = try? MapPackageStore.safeSubpathURL(relativePath: rel, inside: localURL) {
                            try? FileManager.default.removeItem(at: safe)
                        }
                    }
                    ledger[action.mapID] = ledgerEntry(from: remoteManifest)
                    await Task.detached(priority: .utility) { [ledger] in Self.saveLedger(ledger, in: libraryURL) }.value
                    downloaded += 1
                    didModifyLocal = true
                    appendLog("Updated “\(action.title)” from \(remoteManifest.deviceName)")

                case .resolveConflict(let winner):
                    guard let localURL = localURLsByID[action.mapID],
                          let localManifest = action.localManifest,
                          let remoteManifest = action.remoteManifest else { continue }
                    conflicts += 1
                    _ = try? MapPackageStore.createSnapshotBackup(of: localURL, reason: "pre-conflict")

                    if winner == .remote {
                        // CRITICAL: Never overwrite local copy if saving the conflict copy fails!
                        do {
                            _ = try MapPackageStore.createConflictCopy(
                                of: localURL,
                                sourceDeviceName: deviceName,
                                in: libraryURL
                            )
                        } catch {
                            appendLog("Skipped conflict update on “\(action.title)”: could not back up your local copy", isWarning: true)
                            PilotMapLog.sync.error("Conflict copy failed: \(error.localizedDescription, privacy: .public)")
                            continue
                        }
                        try await downloadMapStaged(remoteManifest, to: localURL, files: action.filesToDownload, remoteBase: remoteBase)
                        for rel in action.filesToDeleteLocal {
                            if let safe = try? MapPackageStore.safeSubpathURL(relativePath: rel, inside: localURL) {
                                try? FileManager.default.removeItem(at: safe)
                            }
                        }
                        ledger[action.mapID] = ledgerEntry(from: remoteManifest)
                        await Task.detached(priority: .utility) { [ledger] in Self.saveLedger(ledger, in: libraryURL) }.value
                        didModifyLocal = true
                        appendLog("Conflict on “\(action.title)”: kept newer version from \(remoteManifest.deviceName) and saved your local copy", isWarning: true)
                    } else {
                        let remoteTemp = FileManager.default.temporaryDirectory
                            .appendingPathComponent("pilotmap-conflict-\(UUID().uuidString).pilotmap", isDirectory: true)
                        defer { try? FileManager.default.removeItem(at: remoteTemp) }
                        try await downloadMapStaged(remoteManifest, to: remoteTemp, files: remoteManifest.files.map(\.relativePath), remoteBase: remoteBase)
                        do {
                            _ = try MapPackageStore.createConflictCopy(
                                of: remoteTemp,
                                sourceDeviceName: remoteManifest.deviceName,
                                in: libraryURL
                            )
                        } catch {
                            appendLog("Skipped conflict upload on “\(action.title)”: could not save remote copy", isWarning: true)
                            PilotMapLog.sync.error("Remote conflict copy failed: \(error.localizedDescription, privacy: .public)")
                            continue
                        }
                        try await uploadMap(localManifest, from: localURL, files: action.filesToUpload, remoteBase: remoteBase)
                        for rel in action.filesToDeleteRemote {
                            try? await client.delete(path: "\(remoteBase)/\(rel)")
                        }
                        ledger[action.mapID] = ledgerEntry(from: localManifest)
                        await Task.detached(priority: .utility) { [ledger] in Self.saveLedger(ledger, in: libraryURL) }.value
                        didModifyLocal = true
                        appendLog("Conflict on “\(action.title)”: kept your newer copy and saved \(remoteManifest.deviceName)’s version", isWarning: true)
                    }

                case .deleteRemote:
                    let entriesToDelete = remoteEntries.filter { $0.pathLower.hasPrefix(remoteBase.lowercased() + "/") }
                    for item in entriesToDelete {
                        try? await client.delete(path: item.pathLower)
                    }
                    ledger[action.mapID] = nil
                    ledger.cachedManifestRevs?[action.mapID.uuidString] = nil
                    ledger.cachedManifests?[action.mapID.uuidString] = nil
                    await Task.detached(priority: .utility) { [ledger] in Self.saveLedger(ledger, in: libraryURL) }.value
                    appendLog("Removed deleted map “\(action.title)” from Dropbox")

                case .deleteLocal:
                    break
                }
            }

            ledger.lastSyncAt = Date()
            await Task.detached(priority: .utility) { [ledger] in Self.saveLedger(ledger, in: libraryURL) }.value

            lastSyncDate = Date()
            if uploaded == 0 && downloaded == 0 && conflicts == 0 {
                lastSummary = "Up to date"
            } else {
                var parts: [String] = []
                if uploaded > 0 { parts.append("\(uploaded) uploaded") }
                if downloaded > 0 { parts.append("\(downloaded) downloaded") }
                if conflicts > 0 { parts.append("\(conflicts) conflict\(conflicts == 1 ? "" : "s") saved") }
                lastSummary = parts.joined(separator: " · ")
            }

            if didModifyLocal {
                onLibraryChanged?()
            }
        } catch is CancellationError {
            appendLog("Sync cancelled")
        } catch DropboxSyncError.signedOut {
            isConnected = false
            isEnabled = false
            lastError = DropboxSyncError.signedOut.localizedDescription
            appendLog("Dropbox sign-in expired — please reconnect", isWarning: true)
        } catch {
            lastError = error.localizedDescription
            appendLog("Sync failed: \(error.localizedDescription)", isWarning: true)
        }
    }

    private func ledgerEntry(from manifest: MapSyncManifest) -> MapSyncLedgerEntry {
        MapSyncLedgerEntry(
            lastSyncedMapHash: manifest.mapJSONHash,
            lastSyncedRevision: manifest.syncRevision,
            fileHashes: Dictionary(manifest.files.map { ($0.relativePath, $0.sha256) }, uniquingKeysWith: { _, new in new })
        )
    }

    private func uploadMap(
        _ manifest: MapSyncManifest,
        from packageURL: URL,
        files: [String],
        remoteBase: String
    ) async throws {
        for rel in files {
            try Task.checkCancellation()
            let fileURL = try MapPackageStore.safeSubpathURL(relativePath: rel, inside: packageURL)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                let data = try Data(contentsOf: fileURL)
                try await client.upload(path: "\(remoteBase)/\(rel)", data: data)
            }
        }
        let mapData = try Data(contentsOf: packageURL.appendingPathComponent(MapPackageStore.mapFileName))
        try await client.upload(path: "\(remoteBase)/\(MapPackageStore.mapFileName)", data: mapData)
        let metaURL = packageURL.appendingPathComponent(MapPackageStore.metaFileName)
        if let metaData = try? Data(contentsOf: metaURL) {
            try await client.upload(path: "\(remoteBase)/\(MapPackageStore.metaFileName)", data: metaData)
        }
        let manifestData = try Self.makeEncoder().encode(manifest)
        try await client.upload(path: "\(remoteBase)/sync-manifest.json", data: manifestData)
    }

    /// Downloads remote files into a temporary staging folder first, validates every path, and commits atomically into `packageURL`.
    private func downloadMapStaged(
        _ manifest: MapSyncManifest,
        to packageURL: URL,
        files: [String],
        remoteBase: String
    ) async throws {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("pilotmap-stage-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: stagingDir) }
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        var validatedFiles: [(rel: String, stagedURL: URL)] = []
        for rel in files {
            try Task.checkCancellation()
            // Validate against packageURL first to block any path traversal from a remote manifest
            _ = try MapPackageStore.safeSubpathURL(relativePath: rel, inside: packageURL)
            let stagedURL = try MapPackageStore.safeSubpathURL(relativePath: rel, inside: stagingDir)
            let data = try await client.download(path: "\(remoteBase)/\(rel)")
            try fm.createDirectory(at: stagedURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: stagedURL, options: .atomic)
            validatedFiles.append((rel, stagedURL))
        }

        let mapData = try await client.download(path: "\(remoteBase)/\(MapPackageStore.mapFileName)")
        let stagedMapURL = stagingDir.appendingPathComponent(MapPackageStore.mapFileName)
        try mapData.write(to: stagedMapURL, options: .atomic)
        // Verify JSON decodes cleanly before touching live package
        _ = try Self.makeDecoder().decode(MindMapData.self, from: mapData)

        let metaData = try? await client.download(path: "\(remoteBase)/\(MapPackageStore.metaFileName)")

        // Commit into destination package only after all downloads succeeded
        try MapPackageStore.ensureSubfolders(at: packageURL)
        for item in validatedFiles {
            let dest = try MapPackageStore.safeSubpathURL(relativePath: item.rel, inside: packageURL)
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.moveItem(at: item.stagedURL, to: dest)
        }
        try mapData.write(to: packageURL.appendingPathComponent(MapPackageStore.mapFileName), options: .atomic)
        if let metaData {
            try metaData.write(to: packageURL.appendingPathComponent(MapPackageStore.metaFileName), options: .atomic)
        } else {
            let loaded = try MapPackageStore.load(from: packageURL)
            try MapPackageStore.save(loaded, to: packageURL)
        }
    }
}
