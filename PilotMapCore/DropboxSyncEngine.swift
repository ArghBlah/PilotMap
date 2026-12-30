import Foundation
import Observation
import AuthenticationServices
import CryptoKit
#if os(macOS)
import AppKit
import SystemConfiguration
#elseif os(iOS)
import UIKit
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
        case .notConnected: return "Dropbox is not connected yet."
        case .signedOut: return "Your Dropbox connection expired. Please disconnect and connect again."
        case .noAppKey: return "Paste your Dropbox app key first."
        case .noCode: return "No sign-in code came back from Dropbox."
        case .http(let code, let text):
            if text.contains("missing_scope") {
                return "Your Dropbox app is missing a permission. In Dropbox App Console → Permissions, check files.metadata.read, files.content.read, and files.content.write, click Submit, then reconnect."
            }
            return "Dropbox returned error \(code): \(text)"
        case .authFailed(let text):
            if text.contains("redirect_uri") {
                return "Dropbox didn't recognize the redirect link. Add pilotmap-dropbox://auth to your Dropbox app's Redirect URIs."
            }
            return "Dropbox sign-in failed: \(text)"
        case .cancelled:
            return "Sign-in was cancelled."
        }
    }
}

// MARK: - Dropbox OAuth2 PKCE Auth (mirrors PilotMail SyncCloud.swift)

@MainActor
public final class DropboxSyncAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    public static let shared = DropboxSyncAuth()
    public static let keychainAccount = "sync.dropbox"
    public static let redirectURI = "pilotmap-dropbox://auth"
    public static let redirectScheme = "pilotmap-dropbox"
    public static let appKeyDefaultsKey = "PilotMap.DropboxAppKey"

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
    }

    private var activeSession: ASWebAuthenticationSession?
    private var cachedAccessToken: (token: String, expiresAt: Date)?
    private var pendingVerifier: String?

    nonisolated public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if os(macOS)
            return NSApp.keyWindow ?? NSApp.windows.first ?? NSWindow()
            #else
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            if let window = scene?.keyWindow ?? scene?.windows.first {
                return window
            }
            if let scene {
                return UIWindow(windowScene: scene)
            }
            return UIWindow()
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
        KeychainStore.delete(Self.keychainAccount)
        cachedAccessToken = nil
    }

    private func authorizeURL(verifier: String, includeRedirect: Bool) throws -> URL {
        guard !appKey.isEmpty else { throw DropboxSyncError.noAppKey }
        var comps = URLComponents(string: "https://www.dropbox.com/oauth2/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: appKey),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "code_challenge", value: Self.codeChallenge(verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "token_access_type", value: "offline")
        ]
        if includeRedirect {
            comps.queryItems?.append(URLQueryItem(name: "redirect_uri", value: Self.redirectURI))
        }
        return comps.url!
    }

    public func connect() async throws {
        let verifier = Self.randomString()
        let url = try authorizeURL(verifier: verifier, includeRedirect: true)
        let code = try await runWebAuth(url: url)
        try await exchangeCode(code, verifier: verifier, includeRedirect: true)
    }

    public func startCodePasteFlow() throws -> URL {
        let verifier = Self.randomString()
        pendingVerifier = verifier
        let url = try authorizeURL(verifier: verifier, includeRedirect: false)
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
        return url
    }

    public func finishCodePasteFlow(_ pastedCode: String) async throws {
        let code = pastedCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let verifier = pendingVerifier, !code.isEmpty else { throw DropboxSyncError.noCode }
        try await exchangeCode(code, verifier: verifier, includeRedirect: false)
        pendingVerifier = nil
    }

    private func runWebAuth(url: URL) async throws -> String {
        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: Self.redirectScheme) { url, error in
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
            session.start()
        }
        guard let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "code" })?.value else {
            throw DropboxSyncError.noCode
        }
        return code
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
        KeychainStore.save(refresh, for: Self.keychainAccount)
        cachedAccessToken = (tokens.access_token, Date().addingTimeInterval(Double(tokens.expires_in) - 60))
    }

    public func validAccessToken() async throws -> String {
        if let cached = cachedAccessToken, cached.expiresAt > Date() {
            return cached.token
        }
        guard let refresh = KeychainStore.load(Self.keychainAccount) else {
            throw DropboxSyncError.notConnected
        }
        let tokens: TokenResponse
        do {
            tokens = try await Self.tokenRequest([
                "client_id": appKey,
                "refresh_token": refresh,
                "grant_type": "refresh_token"
            ])
        } catch DropboxSyncError.authFailed(let text) where text.contains("invalid_grant") {
            throw DropboxSyncError.signedOut
        }
        cachedAccessToken = (tokens.access_token, Date().addingTimeInterval(Double(tokens.expires_in) - 60))
        return tokens.access_token
    }

    public func invalidateCachedToken() {
        cachedAccessToken = nil
    }

    private static func tokenRequest(_ params: [String: String]) async throws -> TokenResponse {
        var req = URLRequest(url: URL(string: "https://api.dropboxapi.com/oauth2/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = body.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw DropboxSyncError.authFailed(String(data: data, encoding: .utf8) ?? "HTTP \(code)")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private static func codeChallenge(_ verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    private static func randomString() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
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

@MainActor
public final class DropboxClient {
    public init() {}

    private static func argHeader(_ dict: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: dict)) ?? Data()
        let raw = String(data: data, encoding: .utf8) ?? "{}"
        return raw.unicodeScalars.map {
            $0.isASCII ? String($0) : String(format: "\\u%04x", $0.value)
        }.joined()
    }

    private func authorizedRequest(_ build: (String) -> URLRequest) async throws -> Data {
        for attempt in 0..<2 {
            let token = try await DropboxSyncAuth.shared.validAccessToken()
            let req = build(token)
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code) { return data }
            if code == 401 && attempt == 0 {
                DropboxSyncAuth.shared.invalidateCachedToken()
                continue
            }
            let text = String(data: data, encoding: .utf8) ?? ""
            throw DropboxSyncError.http(code, String(text.prefix(300)))
        }
        throw DropboxSyncError.signedOut
    }

    private func rpc(_ endpoint: String, body: [String: Any]) async throws -> Data {
        let url = URL(string: "https://api.dropboxapi.com/2/\(endpoint)")!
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
        } catch DropboxSyncError.http(409, _) {
            // Folder doesn't exist yet on Dropbox
            return []
        }

        var reply = try JSONDecoder().decode(ListReply.self, from: firstData)
        var all: [DropboxEntry] = []
        while true {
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
        let url = URL(string: "https://content.dropboxapi.com/2/files/download")!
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
        let url = URL(string: "https://content.dropboxapi.com/2/files/upload")!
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
        let url = URL(string: "https://api.dropboxapi.com/2/users/get_current_account")!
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

    private static let enabledKey = "PilotMap.DropboxSyncEnabled"
    private static let deviceIDKey = "PilotMap.SyncDeviceID"
    private static let ledgerFileName = "sync-ledger.json"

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
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pendingTask: Task<Void, Never>?
    @ObservationIgnored private var boundLibraryURL: URL?
    @ObservationIgnored private var boundActiveMapID: (() -> UUID?)?
    @ObservationIgnored private var boundOnChanged: (() -> Void)?

    private static func makeEncoder() -> JSONEncoder {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return enc
    }

    private static func makeDecoder() -> JSONDecoder {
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
        #if os(macOS)
        return (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? "Mac"
        #else
        return UIDevice.current.name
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
        DropboxSyncAuth.shared.disconnect()
        stopTimer()
        isConnected = false
        isEnabled = false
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

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isEnabled, self.isConnected, let lib = self.boundLibraryURL else { return }
                await self.syncNow(libraryURL: lib, activeMapID: self.boundActiveMapID?(), onLibraryChanged: self.boundOnChanged)
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        pendingTask?.cancel()
        pendingTask = nil
    }

    private func ledgerURL(in libraryURL: URL) -> URL {
        libraryURL.appendingPathComponent(Self.ledgerFileName)
    }

    private func loadLedger(in libraryURL: URL) -> MapSyncLedger {
        guard let data = try? Data(contentsOf: ledgerURL(in: libraryURL)),
              let ledger = try? Self.makeDecoder().decode(MapSyncLedger.self, from: data) else {
            return MapSyncLedger()
        }
        return ledger
    }

    private func saveLedger(_ ledger: MapSyncLedger, in libraryURL: URL) {
        if let data = try? Self.makeEncoder().encode(ledger) {
            try? data.write(to: ledgerURL(in: libraryURL), options: .atomic)
        }
    }

    private func appendLog(_ message: String, isWarning: Bool = false) {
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
        guard !isSyncing else { return }
        isSyncing = true
        lastError = nil
        defer { isSyncing = false }

        do {
            // 1. Register this device
            let myDevice = SyncedDeviceInfo(
                id: Self.deviceID,
                name: Self.deviceName,
                platform: Self.devicePlatform,
                lastSeenAt: Date()
            )
            let myDeviceData = try Self.makeEncoder().encode(myDevice)
            try await client.upload(path: "/devices/\(Self.deviceID).json", data: myDeviceData)

            // 2. Load local maps and build manifests
            let entries = MapPackageStore.listMaps(in: libraryURL)
            var localManifests: [MapSyncManifest] = []
            var localURLsByID: [UUID: URL] = [:]
            for entry in entries {
                if let manifest = try? MapSyncPlanner.buildManifest(
                    for: entry.url,
                    deviceID: Self.deviceID,
                    deviceName: Self.deviceName
                ) {
                    localManifests.append(manifest)
                    localURLsByID[manifest.mapID] = entry.url
                }
            }

            // 3. List Dropbox folder to discover remote manifests & devices
            let remoteEntries = try await client.listFolder(path: "", recursive: true)
            let manifestEntries = remoteEntries.filter {
                $0.tag == "file" && $0.pathLower.hasPrefix("/maps/") && $0.name == "sync-manifest.json"
            }
            var remoteManifests: [MapSyncManifest] = []
            for mEntry in manifestEntries {
                if let data = try? await client.download(path: mEntry.pathLower),
                   let manifest = try? Self.makeDecoder().decode(MapSyncManifest.self, from: data) {
                    remoteManifests.append(manifest)
                }
            }

            let deviceEntries = remoteEntries.filter {
                $0.tag == "file" && $0.pathLower.hasPrefix("/devices/") && $0.name.hasSuffix(".json")
            }
            var devices: [SyncedDeviceInfo] = []
            for dEntry in deviceEntries {
                if let data = try? await client.download(path: dEntry.pathLower),
                   let info = try? Self.makeDecoder().decode(SyncedDeviceInfo.self, from: data) {
                    devices.append(info)
                }
            }
            connectedDevices = devices.sorted { $0.lastSeenAt > $1.lastSeenAt }

            // 4. Plan sync actions
            var ledger = loadLedger(in: libraryURL)
            let actions = MapSyncPlanner.plan(
                localMaps: localManifests,
                remoteManifests: remoteManifests,
                ledger: ledger
            )

            var uploaded = 0
            var downloaded = 0
            var conflicts = 0
            var didModifyLocal = false

            for action in actions {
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
                    uploaded += 1
                    appendLog("Uploaded “\(action.title)”")

                case .downloadNewMap:
                    guard let remoteManifest = action.remoteManifest else { continue }
                    let destURL = MapPackageStore.uniquePackageURL(for: remoteManifest.title, in: libraryURL)
                    try await downloadMap(remoteManifest, to: destURL, files: action.filesToDownload, remoteBase: remoteBase)
                    ledger[action.mapID] = ledgerEntry(from: remoteManifest)
                    localURLsByID[action.mapID] = destURL
                    downloaded += 1
                    didModifyLocal = true
                    appendLog("Downloaded new map “\(action.title)”")

                case .downloadUpdate:
                    guard let localURL = localURLsByID[action.mapID],
                          let remoteManifest = action.remoteManifest else { continue }
                    _ = try? MapPackageStore.createSnapshotBackup(of: localURL, reason: "pre-sync")
                    try await downloadMap(remoteManifest, to: localURL, files: action.filesToDownload, remoteBase: remoteBase)
                    for rel in action.filesToDeleteLocal {
                        try? FileManager.default.removeItem(at: localURL.appendingPathComponent(rel))
                    }
                    ledger[action.mapID] = ledgerEntry(from: remoteManifest)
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
                        // Preserve local version as a separate conflict copy before taking newer remote
                        _ = try? MapPackageStore.createConflictCopy(
                            of: localURL,
                            sourceDeviceName: Self.deviceName,
                            in: libraryURL
                        )
                        try await downloadMap(remoteManifest, to: localURL, files: action.filesToDownload, remoteBase: remoteBase)
                        for rel in action.filesToDeleteLocal {
                            try? FileManager.default.removeItem(at: localURL.appendingPathComponent(rel))
                        }
                        ledger[action.mapID] = ledgerEntry(from: remoteManifest)
                        didModifyLocal = true
                        appendLog("Conflict on “\(action.title)”: kept newer version from \(remoteManifest.deviceName) and saved your local copy", isWarning: true)
                    } else {
                        // Save the remote version as a conflict copy so nothing is lost, then upload local winner
                        let remoteTemp = FileManager.default.temporaryDirectory
                            .appendingPathComponent("pilotmap-conflict-\(UUID().uuidString).pilotmap", isDirectory: true)
                        defer { try? FileManager.default.removeItem(at: remoteTemp) }
                        try await downloadMap(remoteManifest, to: remoteTemp, files: remoteManifest.files.map(\.relativePath), remoteBase: remoteBase)
                        _ = try? MapPackageStore.createConflictCopy(
                            of: remoteTemp,
                            sourceDeviceName: remoteManifest.deviceName,
                            in: libraryURL
                        )
                        try await uploadMap(localManifest, from: localURL, files: action.filesToUpload, remoteBase: remoteBase)
                        for rel in action.filesToDeleteRemote {
                            try? await client.delete(path: "\(remoteBase)/\(rel)")
                        }
                        ledger[action.mapID] = ledgerEntry(from: localManifest)
                        didModifyLocal = true
                        appendLog("Conflict on “\(action.title)”: kept your newer copy and saved \(remoteManifest.deviceName)’s version", isWarning: true)
                    }

                case .deleteRemote:
                    if let entriesToDelete = Optional(remoteEntries.filter { $0.pathLower.hasPrefix(remoteBase.lowercased() + "/") }) {
                        for item in entriesToDelete {
                            try? await client.delete(path: item.pathLower)
                        }
                    }
                    ledger[action.mapID] = nil
                    appendLog("Removed deleted map “\(action.title)” from Dropbox")

                case .deleteLocal:
                    break
                }
            }

            ledger.lastSyncAt = Date()
            saveLedger(ledger, in: libraryURL)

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
            _ = activeMapID
        } catch {
            lastError = error.localizedDescription
            appendLog("Sync failed: \(error.localizedDescription)", isWarning: true)
        }
    }

    private func ledgerEntry(from manifest: MapSyncManifest) -> MapSyncLedgerEntry {
        MapSyncLedgerEntry(
            lastSyncedMapHash: manifest.mapJSONHash,
            lastSyncedRevision: manifest.syncRevision,
            fileHashes: Dictionary(uniqueKeysWithValues: manifest.files.map { ($0.relativePath, $0.sha256) })
        )
    }

    private func uploadMap(
        _ manifest: MapSyncManifest,
        from packageURL: URL,
        files: [String],
        remoteBase: String
    ) async throws {
        for rel in files {
            let fileURL = packageURL.appendingPathComponent(rel)
            if let data = try? Data(contentsOf: fileURL) {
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

    private func downloadMap(
        _ manifest: MapSyncManifest,
        to packageURL: URL,
        files: [String],
        remoteBase: String
    ) async throws {
        try MapPackageStore.ensureSubfolders(at: packageURL)
        for rel in files {
            let data = try await client.download(path: "\(remoteBase)/\(rel)")
            let dest = packageURL.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: dest, options: .atomic)
        }
        let mapData = try await client.download(path: "\(remoteBase)/\(MapPackageStore.mapFileName)")
        try mapData.write(to: packageURL.appendingPathComponent(MapPackageStore.mapFileName), options: .atomic)
        let metaData = try? await client.download(path: "\(remoteBase)/\(MapPackageStore.metaFileName)")
        if let metaData {
            try? metaData.write(to: packageURL.appendingPathComponent(MapPackageStore.metaFileName), options: .atomic)
        } else if let loaded = try? MapPackageStore.load(from: packageURL) {
            try? MapPackageStore.save(loaded, to: packageURL)
        }
    }
}
