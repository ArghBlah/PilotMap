import Foundation
import CryptoKit

// MARK: - Sync Models & Manifests (10.1 & 10.7)

public struct MapSyncFileEntry: Codable, Equatable, Sendable {
    public var relativePath: String
    public var sha256: String
    public var size: Int
    public var modifiedAt: Date

    public init(relativePath: String, sha256: String, size: Int, modifiedAt: Date) {
        self.relativePath = relativePath
        self.sha256 = sha256
        self.size = size
        self.modifiedAt = modifiedAt
    }
}

public struct MapSyncManifest: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID { mapID }
    public var mapID: UUID
    public var title: String
    public var syncRevision: Int
    public var modifiedAt: Date
    public var deviceID: String
    public var deviceName: String
    public var mapJSONHash: String
    public var files: [MapSyncFileEntry]

    public init(
        mapID: UUID,
        title: String,
        syncRevision: Int,
        modifiedAt: Date,
        deviceID: String,
        deviceName: String,
        mapJSONHash: String,
        files: [MapSyncFileEntry] = []
    ) {
        self.mapID = mapID
        self.title = title
        self.syncRevision = syncRevision
        self.modifiedAt = modifiedAt
        self.deviceID = deviceID
        self.deviceName = deviceName
        self.mapJSONHash = mapJSONHash
        self.files = files
    }
}

public struct MapSyncLedgerEntry: Codable, Equatable, Sendable {
    public var lastSyncedMapHash: String
    public var lastSyncedRevision: Int
    public var fileHashes: [String: String]
    public var deletedAt: Date?

    public init(
        lastSyncedMapHash: String,
        lastSyncedRevision: Int,
        fileHashes: [String: String] = [:],
        deletedAt: Date? = nil
    ) {
        self.lastSyncedMapHash = lastSyncedMapHash
        self.lastSyncedRevision = lastSyncedRevision
        self.fileHashes = fileHashes
        self.deletedAt = deletedAt
    }
}

public struct MapSyncLedger: Codable, Equatable, Sendable {
    public var entries: [String: MapSyncLedgerEntry]
    public var lastSyncAt: Date?

    public init(entries: [String: MapSyncLedgerEntry] = [:], lastSyncAt: Date? = nil) {
        self.entries = entries
        self.lastSyncAt = lastSyncAt
    }

    public subscript(mapID: UUID) -> MapSyncLedgerEntry? {
        get { entries[mapID.uuidString] }
        set { entries[mapID.uuidString] = newValue }
    }
}

public struct SyncedDeviceInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var platform: String
    public var lastSeenAt: Date

    public init(id: String, name: String, platform: String, lastSeenAt: Date) {
        self.id = id
        self.name = name
        self.platform = platform
        self.lastSeenAt = lastSeenAt
    }
}

public struct SyncLogEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var message: String
    public var isWarning: Bool

    public init(id: UUID = UUID(), timestamp: Date = Date(), message: String, isWarning: Bool = false) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
        self.isWarning = isWarning
    }
}

public enum MapSyncConflictWinner: String, Equatable, Sendable {
    case local
    case remote
}

public enum MapSyncActionKind: Equatable, Sendable {
    case uploadNewMap
    case uploadUpdate
    case downloadNewMap
    case downloadUpdate
    case resolveConflict(winner: MapSyncConflictWinner)
    case deleteLocal
    case deleteRemote
    case noop
}

public struct MapSyncPlannedAction: Equatable, Sendable {
    public let mapID: UUID
    public let title: String
    public let kind: MapSyncActionKind
    public let localManifest: MapSyncManifest?
    public let remoteManifest: MapSyncManifest?
    public let filesToUpload: [String]
    public let filesToDownload: [String]
    public let filesToDeleteRemote: [String]
    public let filesToDeleteLocal: [String]

    public init(
        mapID: UUID,
        title: String,
        kind: MapSyncActionKind,
        localManifest: MapSyncManifest? = nil,
        remoteManifest: MapSyncManifest? = nil,
        filesToUpload: [String] = [],
        filesToDownload: [String] = [],
        filesToDeleteRemote: [String] = [],
        filesToDeleteLocal: [String] = []
    ) {
        self.mapID = mapID
        self.title = title
        self.kind = kind
        self.localManifest = localManifest
        self.remoteManifest = remoteManifest
        self.filesToUpload = filesToUpload
        self.filesToDownload = filesToDownload
        self.filesToDeleteRemote = filesToDeleteRemote
        self.filesToDeleteLocal = filesToDeleteLocal
    }
}

public struct MapSyncFileDiff: Equatable, Sendable {
    public let toUpload: [String]
    public let toDownload: [String]
    public let removedLocally: [String]
    public let removedRemotely: [String]
}

// MARK: - Pure Sync Planner & Hashing

public enum MapSyncPlanner {
    public static let syncedSubfolders = ["files", "emails", "assets", "previews"]

    public static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func buildManifest(
        for packageURL: URL,
        deviceID: String,
        deviceName: String
    ) throws -> MapSyncManifest {
        let fm = FileManager.default
        let mapURL = packageURL.appendingPathComponent(MapPackageStore.mapFileName)
        let mapData = try Data(contentsOf: mapURL)
        let map = try MapPackageStore.load(from: packageURL)
        let mapHash = sha256Hex(mapData)

        var entries: [MapSyncFileEntry] = []
        for sub in syncedSubfolders {
            let dir = packageURL.appendingPathComponent(sub, isDirectory: true)
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for fileURL in items {
                let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
                guard vals?.isRegularFile == true else { continue }
                guard let fileData = try? Data(contentsOf: fileURL) else { continue }
                let rel = "\(sub)/\(fileURL.lastPathComponent)"
                entries.append(MapSyncFileEntry(
                    relativePath: rel,
                    sha256: sha256Hex(fileData),
                    size: fileData.count,
                    modifiedAt: vals?.contentModificationDate ?? map.modifiedAt
                ))
            }
        }
        entries.sort { $0.relativePath < $1.relativePath }

        return MapSyncManifest(
            mapID: map.id,
            title: map.title,
            syncRevision: map.syncRevision ?? 1,
            modifiedAt: map.modifiedAt,
            deviceID: deviceID,
            deviceName: deviceName,
            mapJSONHash: mapHash,
            files: entries
        )
    }

    public static func fileDiff(
        local: MapSyncManifest?,
        remote: MapSyncManifest?,
        ledger: MapSyncLedgerEntry?
    ) -> MapSyncFileDiff {
        let localMap = Dictionary(uniqueKeysWithValues: (local?.files ?? []).map { ($0.relativePath, $0.sha256) })
        let remoteMap = Dictionary(uniqueKeysWithValues: (remote?.files ?? []).map { ($0.relativePath, $0.sha256) })
        let baseMap = ledger?.fileHashes ?? [:]

        let allPaths = Set(localMap.keys).union(remoteMap.keys).union(baseMap.keys).sorted()
        var toUpload: [String] = []
        var toDownload: [String] = []
        var removedLocally: [String] = []
        var removedRemotely: [String] = []

        for path in allPaths {
            let l = localMap[path]
            let r = remoteMap[path]
            let b = baseMap[path]

            if l == r { continue }

            switch (l, r, b) {
            case (let lh?, nil, nil):
                toUpload.append(path)
                _ = lh
            case (nil, let rh?, nil):
                toDownload.append(path)
                _ = rh
            case (let lh?, nil, _?):
                // Deleted remotely — keep track so conflict logic or local deletion can act cleanly
                removedRemotely.append(path)
                _ = lh
            case (nil, let rh?, _?):
                removedLocally.append(path)
                _ = rh
            case (let lh?, let rh?, let bh?):
                let localChanged = (lh != bh)
                let remoteChanged = (rh != bh)
                if localChanged && !remoteChanged {
                    toUpload.append(path)
                } else if !localChanged && remoteChanged {
                    toDownload.append(path)
                } else {
                    toUpload.append(path)
                    toDownload.append(path)
                }
            case (let lh?, let rh?, nil):
                toUpload.append(path)
                toDownload.append(path)
                _ = lh; _ = rh
            case (nil, nil, _):
                break
            }
        }

        return MapSyncFileDiff(
            toUpload: toUpload,
            toDownload: toDownload,
            removedLocally: removedLocally,
            removedRemotely: removedRemotely
        )
    }

    public static func plan(
        localMaps: [MapSyncManifest],
        remoteManifests: [MapSyncManifest],
        ledger: MapSyncLedger
    ) -> [MapSyncPlannedAction] {
        let localByID = Dictionary(uniqueKeysWithValues: localMaps.map { ($0.mapID, $0) })
        let remoteByID = Dictionary(uniqueKeysWithValues: remoteManifests.map { ($0.mapID, $0) })
        let allIDs = Set(localByID.keys).union(remoteByID.keys).sorted { $0.uuidString < $1.uuidString }

        var actions: [MapSyncPlannedAction] = []

        for mapID in allIDs {
            let local = localByID[mapID]
            let remote = remoteByID[mapID]
            let entry = ledger[mapID]
            let diff = fileDiff(local: local, remote: remote, ledger: entry)

            switch (local, remote) {
            case (let l?, nil):
                if entry?.deletedAt != nil {
                    actions.append(MapSyncPlannedAction(mapID: mapID, title: l.title, kind: .noop, localManifest: l))
                } else if entry != nil && l.mapJSONHash == entry?.lastSyncedMapHash {
                    // Previously synced, now missing remotely — delete local? Wait: protect user data by only deleting if explicitly marked.
                    actions.append(MapSyncPlannedAction(
                        mapID: mapID,
                        title: l.title,
                        kind: .uploadNewMap,
                        localManifest: l,
                        filesToUpload: l.files.map(\.relativePath)
                    ))
                } else {
                    actions.append(MapSyncPlannedAction(
                        mapID: mapID,
                        title: l.title,
                        kind: .uploadNewMap,
                        localManifest: l,
                        filesToUpload: l.files.map(\.relativePath)
                    ))
                }

            case (nil, let r?):
                if entry?.deletedAt != nil {
                    actions.append(MapSyncPlannedAction(mapID: mapID, title: r.title, kind: .deleteRemote, remoteManifest: r))
                } else {
                    actions.append(MapSyncPlannedAction(
                        mapID: mapID,
                        title: r.title,
                        kind: .downloadNewMap,
                        remoteManifest: r,
                        filesToDownload: r.files.map(\.relativePath)
                    ))
                }

            case (let l?, let r?):
                let mapsEqual = (l.mapJSONHash == r.mapJSONHash)
                if mapsEqual && diff.toUpload.isEmpty && diff.toDownload.isEmpty && diff.removedLocally.isEmpty && diff.removedRemotely.isEmpty {
                    actions.append(MapSyncPlannedAction(mapID: mapID, title: l.title, kind: .noop, localManifest: l, remoteManifest: r))
                    continue
                }

                guard let base = entry else {
                    // No common baseline yet and hashes differ -> resolve safely by newer modifiedAt and keep conflict copy
                    let winner: MapSyncConflictWinner = (l.modifiedAt >= r.modifiedAt) ? .local : .remote
                    let allUpload = winner == .local ? l.files.map(\.relativePath).filter { path in
                        r.files.first(where: { $0.relativePath == path })?.sha256 != l.files.first(where: { $0.relativePath == path })?.sha256
                    } : []
                    let allDownload = winner == .remote ? r.files.map(\.relativePath).filter { path in
                        l.files.first(where: { $0.relativePath == path })?.sha256 != r.files.first(where: { $0.relativePath == path })?.sha256
                    } : []
                    actions.append(MapSyncPlannedAction(
                        mapID: mapID,
                        title: winner == .local ? l.title : r.title,
                        kind: .resolveConflict(winner: winner),
                        localManifest: l,
                        remoteManifest: r,
                        filesToUpload: allUpload,
                        filesToDownload: allDownload
                    ))
                    continue
                }

                let localChanged = (l.mapJSONHash != base.lastSyncedMapHash) || !diff.toUpload.isEmpty || !diff.removedLocally.isEmpty
                let remoteChanged = (r.mapJSONHash != base.lastSyncedMapHash) || !diff.toDownload.isEmpty || !diff.removedRemotely.isEmpty

                if localChanged && remoteChanged && !mapsEqual {
                    let winner: MapSyncConflictWinner = (l.modifiedAt >= r.modifiedAt) ? .local : .remote
                    let uploadSet = Set(diff.toUpload).union(winner == .local ? diff.toDownload : [])
                    let downloadSet = Set(diff.toDownload).union(winner == .remote ? diff.toUpload : [])
                    let uploadList = winner == .local
                        ? l.files.map(\.relativePath).filter { path in
                            uploadSet.contains(path) || r.files.first(where: { $0.relativePath == path })?.sha256 != l.files.first(where: { $0.relativePath == path })?.sha256
                        }
                        : []
                    let downloadList = winner == .remote
                        ? r.files.map(\.relativePath).filter { path in
                            downloadSet.contains(path) || l.files.first(where: { $0.relativePath == path })?.sha256 != r.files.first(where: { $0.relativePath == path })?.sha256
                        }
                        : []
                    actions.append(MapSyncPlannedAction(
                        mapID: mapID,
                        title: winner == .local ? l.title : r.title,
                        kind: .resolveConflict(winner: winner),
                        localManifest: l,
                        remoteManifest: r,
                        filesToUpload: uploadList,
                        filesToDownload: downloadList,
                        filesToDeleteRemote: winner == .local ? diff.removedLocally : [],
                        filesToDeleteLocal: winner == .remote ? diff.removedRemotely : []
                    ))
                } else if localChanged {
                    actions.append(MapSyncPlannedAction(
                        mapID: mapID,
                        title: l.title,
                        kind: .uploadUpdate,
                        localManifest: l,
                        remoteManifest: r,
                        filesToUpload: diff.toUpload,
                        filesToDeleteRemote: diff.removedLocally
                    ))
                } else if remoteChanged {
                    actions.append(MapSyncPlannedAction(
                        mapID: mapID,
                        title: r.title,
                        kind: .downloadUpdate,
                        localManifest: l,
                        remoteManifest: r,
                        filesToDownload: diff.toDownload,
                        filesToDeleteLocal: diff.removedRemotely
                    ))
                } else {
                    actions.append(MapSyncPlannedAction(mapID: mapID, title: l.title, kind: .noop, localManifest: l, remoteManifest: r))
                }

            case (nil, nil):
                break
            }
        }

        return actions
    }
}
