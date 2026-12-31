import Foundation
import AppKit
import Observation
import PilotMapCore

struct PilotMailStatusDTO: Codable, Sendable {
    let ok: Bool
    let app: String
    let version: String
    let accountCount: Int
    let todoCount: Int
    let eventCount: Int
}

struct PilotMailFolderDTO: Codable, Identifiable, Hashable, Sendable {
    let account: String
    let id: String
    let labelID: String?
    let name: String
    let path: String
    let isLabel: Bool
}

struct PilotMailEmailSummaryDTO: Codable, Identifiable, Hashable, Sendable {
    var id: String { key }
    let key: String
    let account: String
    let threadID: String
    let subject: String
    let fromName: String
    let fromAddress: String
    let snippet: String
    let date: Date
    let unread: Bool
    let messageCount: Int
    let messageIDHeader: String?
    let folderHint: String?
}

struct PilotMailSpawnedTodoDTO: Codable, Hashable, Sendable {
    let id: String
    let title: String
    let notes: String
    let priority: Int
    let dueDate: Date?
    let done: Bool
    let repeatRule: TaskRepeatRule?
}

struct PilotMailTodoDTO: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let notes: String
    let priority: Int
    let dueDate: Date?
    let done: Bool
    let conversationKey: String?
    let conversationTitle: String?
    let repeatRule: TaskRepeatRule?
    let nextRepeatID: String?
    let spawnedNext: PilotMailSpawnedTodoDTO?
}

struct PilotMailCalEventDTO: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let eventID: String
    let seriesKey: String?
    let account: String
    let calendarID: String
    let calendarName: String
    let calendarColor: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let location: String
    let notes: String
}

struct PilotMailBackLinkDTO: Codable, Sendable {
    let kind: String
    let targetID: String
    let seriesKey: String?
    let mapTitle: String
    let topicID: String
    let topicTitle: String
    let deepLinkURL: String
}

@MainActor
@Observable
final class PilotMailBridgeClient {
    static let shared = PilotMailBridgeClient()
    static let baseURL = "http://127.0.0.1:48721"
    static let pilotMailBundleID = "com.ErikSebellinRoss.PilotMail"
    static let changedNotification = Notification.Name("com.ErikSebellinRoss.PilotMail.bridgeDidChange")
    static let tokenRequestNotification = Notification.Name("com.ErikSebellinRoss.PilotMap.requestBridgeToken")

    var isConnected: Bool = false
    var statusText: String = "Checking PilotMail…"
    var lastChecked: Date?
    var cachedFolders: [PilotMailFolderDTO] = []
    var cachedTodos: [PilotMailTodoDTO] = []
    var cachedEvents: [PilotMailCalEventDTO] = []

    private var bridgeChangeObservers: [UUID: () -> Void] = [:]

    func addBridgeChangeObserver(_ handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        bridgeChangeObservers[id] = handler
        return id
    }

    func removeBridgeChangeObserver(_ id: UUID) {
        bridgeChangeObservers.removeValue(forKey: id)
    }

    private let session: URLSession
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private var cachedBridgeToken: String?
    private var pendingTokenContinuations: [CheckedContinuation<String?, Never>] = []
    private var pairingInFlight: Bool = false
    @ObservationIgnored private nonisolated(unsafe) var observer: NSObjectProtocol?

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 1.5
        cfg.timeoutIntervalForResource = 6.0
        session = URLSession(configuration: cfg)

        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.changedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for handler in self.bridgeChangeObservers.values {
                    handler()
                }
            }
        }
    }

    deinit {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    private static var pairedTokenURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/PilotMap/pilotmail-bridge.token")
    }

    func receivePairedToken(_ rawToken: String) {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.count >= 32 else { return }
        cachedBridgeToken = token
        let url = Self.pairedTokenURL
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? Data(token.utf8).write(to: url, options: .atomic)) != nil {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        pairingInFlight = false
        let waiters = pendingTokenContinuations
        pendingTokenContinuations.removeAll()
        for cont in waiters {
            cont.resume(returning: token)
        }
    }

    private func requestTokenFromPilotMail() async -> String? {
        await withCheckedContinuation { cont in
            pendingTokenContinuations.append(cont)
            guard !pairingInFlight else { return }
            pairingInFlight = true
            DistributedNotificationCenter.default().postNotificationName(
                Self.tokenRequestNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(1500))
                guard let self, self.pairingInFlight else { return }
                self.pairingInFlight = false
                let waiters = self.pendingTokenContinuations
                self.pendingTokenContinuations.removeAll()
                for waiter in waiters {
                    waiter.resume(returning: nil)
                }
            }
        }
    }

    private func loadBridgeToken(forceReload: Bool = false) -> String? {
        if !forceReload, let cachedBridgeToken, !cachedBridgeToken.isEmpty {
            return cachedBridgeToken
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            Self.pairedTokenURL,
            home.appendingPathComponent("Library/Application Support/PilotMail/bridge-token.secret")
        ]
        for url in candidates {
            if let token = try? String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               token.count >= 32 {
                cachedBridgeToken = token
                return token
            }
        }
        return nil
    }

    private func request<T: Decodable>(_ method: String = "GET", path: String, query: [URLQueryItem] = [], body: Data? = nil, timeout: TimeInterval = 1.5) async throws -> T {
        guard var comps = URLComponents(string: Self.baseURL + path) else {
            throw URLError(.badURL)
        }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { throw URLError(.badURL) }

        for attempt in 0..<2 {
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.timeoutInterval = timeout
            if let token = loadBridgeToken(forceReload: attempt == 1) {
                req.setValue(token, forHTTPHeaderField: "X-PilotMap-Token")
            }
            if let body {
                req.httpBody = body
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }

            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 401 && attempt == 0 {
                    cachedBridgeToken = nil
                    _ = await requestTokenFromPilotMail()
                    continue
                }
                if !(200...299).contains(http.statusCode) {
                    PilotMapLog.mailBridge.warning("PilotMail bridge returned HTTP \(http.statusCode) for \(path, privacy: .public)")
                    throw URLError(.badServerResponse)
                }
            }
            return try decoder.decode(T.self, from: data)
        }
        throw URLError(.userAuthenticationRequired)
    }

    @discardableResult
    func checkStatus() async -> Bool {
        do {
            let s: PilotMailStatusDTO = try await request(path: "/status", timeout: 1.5)
            isConnected = s.ok
            statusText = s.ok ? "Connected (\(s.todoCount) to-dos · \(s.eventCount) events)" : "PilotMail offline"
            lastChecked = Date()
            return s.ok
        } catch {
            isConnected = false
            statusText = "PilotMail not running (or needs updated build)"
            lastChecked = Date()
            return false
        }
    }

    func launchPilotMail() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.pilotMailBundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, _ in
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    await self?.checkStatus()
                }
            }
        }
    }

    func fetchFolders() async throws -> [PilotMailFolderDTO] {
        struct Wrap: Decodable { let folders: [PilotMailFolderDTO] }
        let res: Wrap = try await request(path: "/folders", timeout: 3.0)
        cachedFolders = res.folders
        isConnected = true
        return res.folders
    }

    func fetchEmails(query: String = "", folder: String = "", account: String = "", limit: Int = 60) async throws -> [PilotMailEmailSummaryDTO] {
        struct Wrap: Decodable { let emails: [PilotMailEmailSummaryDTO] }
        var items = [URLQueryItem(name: "limit", value: "\(limit)")]
        if !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }
        if !folder.isEmpty { items.append(URLQueryItem(name: "folder", value: folder)) }
        if !account.isEmpty { items.append(URLQueryItem(name: "account", value: account)) }
        let res: Wrap = try await request(path: "/emails", query: items, timeout: 10.0)
        isConnected = true
        return res.emails
    }

    func fetchEmailSnapshot(key: String, messageID: String? = nil) async throws -> EmailSnapshotPackage {
        var items = [URLQueryItem(name: "key", value: key)]
        if let messageID, !messageID.isEmpty {
            items.append(URLQueryItem(name: "messageID", value: messageID))
        }
        let snap: EmailSnapshotPackage = try await request(path: "/email", query: items, timeout: 10.0)
        isConnected = true
        return snap
    }

    func fetchTodos() async throws -> [PilotMailTodoDTO] {
        struct Wrap: Decodable { let todos: [PilotMailTodoDTO] }
        let res: Wrap = try await request(path: "/todos", timeout: 2.5)
        cachedTodos = res.todos
        isConnected = true
        return res.todos
    }

    func upsertTodo(
        id: String? = nil,
        title: String? = nil,
        notes: String? = nil,
        priority: Int? = nil,
        dueDate: Date? = nil,
        clearDueDate: Bool = false,
        done: Bool? = nil,
        repeatRule: TaskRepeatRule? = nil,
        clearRepeatRule: Bool = false
    ) async throws -> PilotMailTodoDTO {
        struct Payload: Encodable {
            let id: String?
            let title: String?
            let notes: String?
            let priority: Int?
            let dueDate: Date?
            let clearDueDate: Bool
            let done: Bool?
            let repeatRule: TaskRepeatRule?
            let clearRepeatRule: Bool
        }
        let data = try encoder.encode(Payload(
            id: id, title: title, notes: notes, priority: priority,
            dueDate: dueDate, clearDueDate: clearDueDate, done: done,
            repeatRule: repeatRule, clearRepeatRule: clearRepeatRule
        ))
        let dto: PilotMailTodoDTO = try await request("POST", path: "/todos", body: data, timeout: 3.0)
        isConnected = true
        return dto
    }

    func fetchCalendarEvents() async throws -> [PilotMailCalEventDTO] {
        struct Wrap: Decodable { let events: [PilotMailCalEventDTO] }
        let res: Wrap = try await request(path: "/calendar", timeout: 3.0)
        cachedEvents = res.events
        isConnected = true
        return res.events
    }

    func registerBackLink(_ link: PilotMailBackLinkDTO) async {
        guard let data = try? encoder.encode(link) else { return }
        struct Ok: Decodable { let ok: Bool }
        let _: Ok? = try? await request("POST", path: "/links", body: data, timeout: 2.0)
    }

    func removeBackLink(kind: String, targetID: String, topicID: String) async {
        struct Ok: Decodable { let ok: Bool }
        let _: Ok? = try? await request("DELETE", path: "/links", query: [
            URLQueryItem(name: "kind", value: kind),
            URLQueryItem(name: "targetID", value: targetID),
            URLQueryItem(name: "topicID", value: topicID)
        ], timeout: 2.0)
    }

    @discardableResult
    func openInPilotMail(
        kind: String,
        key: String? = nil,
        messageIDHeader: String? = nil,
        title: String? = nil,
        account: String? = nil,
        folderPath: String? = nil
    ) async -> Bool {
        struct Payload: Encodable {
            let kind: String
            let key: String?
            let messageIDHeader: String?
            let title: String?
            let account: String?
            let folderPath: String?
        }
        struct Ok: Decodable { let ok: Bool }
        guard let data = try? encoder.encode(Payload(
            kind: kind, key: key, messageIDHeader: messageIDHeader,
            title: title, account: account, folderPath: folderPath
        )) else { return false }
        do {
            let _: Ok = try await request("POST", path: "/open", body: data, timeout: 3.0)
            isConnected = true
            return true
        } catch {
            isConnected = false
            return false
        }
    }
}
