import Foundation

public enum MapPackageError: LocalizedError, Sendable {
    case missingMapFile(URL)
    case invalidPackage(URL)
    case fileWriteFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingMapFile(let url):
            return "Could not find map.json inside “\(url.lastPathComponent)”."
        case .invalidPackage(let url):
            return "“\(url.lastPathComponent)” is not a valid PilotMap package."
        case .fileWriteFailed(let message):
            return "Failed to save map: \(message)"
        }
    }
}

public enum MapPackageStore {
    public static let fileExtension = "pilotmap"
    public static let mapFileName = "map.json"
    public static let metaFileName = "meta.json"
    public static let subfolders = ["files", "emails", "assets", "previews"]

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public static func ensureSubfolders(at packageURL: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: packageURL, withIntermediateDirectories: true)
        for name in subfolders {
            let dir = packageURL.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    public static func save(_ map: MindMapData, to packageURL: URL) throws {
        try ensureSubfolders(at: packageURL)
        let encoder = makeEncoder()

        let mapData = try encoder.encode(map)
        let mapURL = packageURL.appendingPathComponent(mapFileName)
        try mapData.write(to: mapURL, options: .atomic)

        let meta = MapPackageMeta(from: map)
        let metaData = try encoder.encode(meta)
        let metaURL = packageURL.appendingPathComponent(metaFileName)
        try metaData.write(to: metaURL, options: .atomic)
    }

    // MARK: - Offline Preview Snapshots (7.8)

    public static func savePreviewSnapshot(
        data: Data,
        fileExtension: String,
        attachmentID: UUID,
        in packageURL: URL
    ) throws -> String {
        let dir = packageURL.appendingPathComponent("previews", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cleanExt = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let ext = cleanExt.isEmpty ? "png" : cleanExt
        let fileName = "\(attachmentID.uuidString).\(ext)"
        let rel = "previews/\(fileName)"
        try data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
        return rel
    }

    public static func resolvePreviewSnapshot(relativePath: String, in packageURL: URL) -> URL {
        packageURL.appendingPathComponent(relativePath)
    }

    public static func load(from packageURL: URL) throws -> MindMapData {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: packageURL.path, isDirectory: &isDir), isDir.boolValue else {
            throw MapPackageError.invalidPackage(packageURL)
        }
        let mapURL = packageURL.appendingPathComponent(mapFileName)
        guard FileManager.default.fileExists(atPath: mapURL.path) else {
            throw MapPackageError.missingMapFile(packageURL)
        }
        let data = try Data(contentsOf: mapURL)
        return try makeDecoder().decode(MindMapData.self, from: data)
    }

    public static func loadMeta(from packageURL: URL) -> MapPackageMeta? {
        let metaURL = packageURL.appendingPathComponent(metaFileName)
        if let data = try? Data(contentsOf: metaURL),
           let meta = try? makeDecoder().decode(MapPackageMeta.self, from: data) {
            return meta
        }
        if let map = try? load(from: packageURL) {
            return MapPackageMeta(from: map)
        }
        return nil
    }

    public static func listMaps(in folderURL: URL) -> [LibraryMapEntry] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var entries: [LibraryMapEntry] = []
        for url in items where url.pathExtension.lowercased() == fileExtension {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { continue }
            if let meta = loadMeta(from: url) {
                entries.append(LibraryMapEntry(url: url, meta: meta))
            }
        }
        return entries.sorted { $0.meta.modifiedAt > $1.meta.modifiedAt }
    }

    public static func sanitizeFileName(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        let parts = raw.components(separatedBy: forbidden).joined(separator: "-")
        let trimmed = parts.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled Map" : trimmed
    }

    public static func uniquePackageURL(for title: String, in folderURL: URL, excluding existingURL: URL? = nil) -> URL {
        let base = sanitizeFileName(title)
        let fm = FileManager.default
        var candidate = folderURL.appendingPathComponent("\(base).\(fileExtension)", isDirectory: true)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) && candidate.standardizedFileURL != existingURL?.standardizedFileURL {
            candidate = folderURL.appendingPathComponent("\(base) \(counter).\(fileExtension)", isDirectory: true)
            counter += 1
        }
        return candidate
    }

    @discardableResult
    public static func createNewMap(
        named title: String,
        in folderURL: URL,
        initialData: MindMapData? = nil
    ) throws -> (URL, MindMapData) {
        let fm = FileManager.default
        try fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled Map" : title
        var map = initialData ?? MindMapData.blank(title: cleanTitle)
        map.title = cleanTitle
        if var root = map.nodes[map.rootID], initialData == nil {
            root.title = cleanTitle
            map.nodes[map.rootID] = root
        }
        map.modifiedAt = Date()
        let url = uniquePackageURL(for: cleanTitle, in: folderURL)
        try save(map, to: url)
        return (url, map)
    }

    @discardableResult
    public static func renameMap(at url: URL, to newTitle: String) throws -> URL {
        let cleanTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return url }
        var map = try load(from: url)
        map.title = cleanTitle
        if var root = map.nodes[map.rootID] {
            root.title = cleanTitle
            map.nodes[map.rootID] = root
        }
        map.modifiedAt = Date()
        let parent = url.deletingLastPathComponent()
        let destURL = uniquePackageURL(for: cleanTitle, in: parent, excluding: url)
        try save(map, to: url)
        if destURL.standardizedFileURL != url.standardizedFileURL {
            try FileManager.default.moveItem(at: url, to: destURL)
            return destURL
        }
        return url
    }

    @discardableResult
    public static func duplicateMap(at url: URL) throws -> URL {
        let original = try load(from: url)
        let parent = url.deletingLastPathComponent()
        let copyTitle = "\(original.title) Copy"
        let destURL = uniquePackageURL(for: copyTitle, in: parent)
        try FileManager.default.copyItem(at: url, to: destURL)

        var copyMap = original
        copyMap.id = UUID()
        copyMap.title = copyTitle
        if var root = copyMap.nodes[copyMap.rootID] {
            root.title = copyTitle
            copyMap.nodes[copyMap.rootID] = root
        }
        copyMap.modifiedAt = Date()
        try save(copyMap, to: destURL)
        return destURL
    }

    // MARK: - Package Assets (Images)

    public static func assetsDirectoryURL(in packageURL: URL) -> URL {
        packageURL.appendingPathComponent("assets", isDirectory: true)
    }

    public static func assetURL(for fileName: String, in packageURL: URL) -> URL {
        assetsDirectoryURL(in: packageURL).appendingPathComponent(fileName)
    }

    @discardableResult
    public static func saveAsset(data: Data, fileExtension: String, in packageURL: URL) throws -> String {
        try ensureSubfolders(at: packageURL)
        let ext = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        let finalExt = ext.isEmpty ? "png" : ext
        let fileName = "\(UUID().uuidString).\(finalExt)"
        let destURL = assetURL(for: fileName, in: packageURL)
        try data.write(to: destURL, options: .atomic)
        return fileName
    }

    // MARK: - Embedded Files & Safety Backups

    public static func filesDirectoryURL(in packageURL: URL) -> URL {
        packageURL.appendingPathComponent("files", isDirectory: true)
    }

    public static func backupsDirectoryURL(in packageURL: URL) -> URL {
        packageURL.appendingPathComponent("backups", isDirectory: true)
    }

    public static func resolveEmbeddedFile(relativePath: String, in packageURL: URL) -> URL {
        packageURL.appendingPathComponent(relativePath)
    }

    public static func embedFile(from sourceURL: URL, in packageURL: URL) throws -> (relativePath: String, fileSize: Int64) {
        try ensureSubfolders(at: packageURL)
        let fm = FileManager.default
        let prefix = String(UUID().uuidString.prefix(8))
        let safeName = sanitizeFileName(sourceURL.lastPathComponent)
        let destFileName = "\(prefix)-\(safeName)"
        let destURL = filesDirectoryURL(in: packageURL).appendingPathComponent(destFileName)
        try fm.copyItem(at: sourceURL, to: destURL)
        let attrs = try? fm.attributesOfItem(atPath: destURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return ("files/\(destFileName)", size)
    }

    public static func createSafetyBackup(of fileURL: URL, in packageURL: URL?) throws -> URL {
        let fm = FileManager.default
        let backupDir: URL
        if let packageURL {
            backupDir = backupsDirectoryURL(in: packageURL)
        } else {
            backupDir = fileURL.deletingLastPathComponent().appendingPathComponent(".pilotmap-backups", isDirectory: true)
        }
        try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let base = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension
        let safeBase = sanitizeFileName(base)
        let name = ext.isEmpty ? "\(safeBase)-\(stamp)" : "\(safeBase)-\(stamp).\(ext)"
        let destURL = backupDir.appendingPathComponent(name)
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }
        try fm.copyItem(at: fileURL, to: destURL)
        return destURL
    }

    // MARK: - Embedded Email Snapshots

    public static func emailsDirectoryURL(in packageURL: URL) -> URL {
        packageURL.appendingPathComponent("emails", isDirectory: true)
    }

    @discardableResult
    public static func saveEmailSnapshot(_ snapshot: EmailSnapshotPackage, in packageURL: URL) throws -> String {
        try ensureSubfolders(at: packageURL)
        let fileName = "\(UUID().uuidString).json"
        let destURL = emailsDirectoryURL(in: packageURL).appendingPathComponent(fileName)
        let data = try makeEncoder().encode(snapshot)
        try data.write(to: destURL, options: .atomic)
        return "emails/\(fileName)"
    }

    public static func loadEmailSnapshot(relativePath: String, in packageURL: URL) throws -> EmailSnapshotPackage {
        let url = packageURL.appendingPathComponent(relativePath)
        let data = try Data(contentsOf: url)
        return try makeDecoder().decode(EmailSnapshotPackage.self, from: data)
    }

    // MARK: - Shared Library Folder (macOS & iOS App Group)

    public static func sharedLibraryURL(appGroupID: String = "group.com.ErikSebellinRoss.PilotMap") -> URL {
        #if os(iOS)
        if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let dir = container.appendingPathComponent("PilotMaps", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        }
        #endif
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
        let dir = docs.appendingPathComponent("PilotMaps", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - Automatic Snapshot Backups & Conflict Copies (10.7)

    public struct MapSnapshotBackup: Identifiable, Equatable, Sendable {
        public let id: String
        public let url: URL
        public let fileName: String
        public let createdAt: Date
        public let reason: String
        public let byteCount: Int

        public init(id: String, url: URL, fileName: String, createdAt: Date, reason: String, byteCount: Int) {
            self.id = id
            self.url = url
            self.fileName = fileName
            self.createdAt = createdAt
            self.reason = reason
            self.byteCount = byteCount
        }
    }

    private static let snapshotDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return df
    }()

    @discardableResult
    public static func createSnapshotBackup(
        of packageURL: URL,
        reason: String = "manual",
        maxKeep: Int = 20
    ) throws -> MapSnapshotBackup {
        let fm = FileManager.default
        let mapURL = packageURL.appendingPathComponent(mapFileName)
        guard fm.fileExists(atPath: mapURL.path) else {
            throw MapPackageError.missingMapFile(packageURL)
        }
        let backupDir = backupsDirectoryURL(in: packageURL)
        try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)

        let now = Date()
        let stamp = snapshotDateFormatter.string(from: now)
        let cleanReason = sanitizeFileName(reason)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
        let reasonSlug = cleanReason.isEmpty ? "backup" : cleanReason
        let fileName = "snapshot-\(stamp)-\(reasonSlug).json"
        let destURL = backupDir.appendingPathComponent(fileName)
        let data = try Data(contentsOf: mapURL)
        try data.write(to: destURL, options: .atomic)

        // Prune oldest snapshot-*.json backups beyond maxKeep
        if maxKeep > 0 {
            let all = listSnapshotBackups(in: packageURL)
            if all.count > maxKeep {
                for old in all.dropFirst(maxKeep) {
                    try? fm.removeItem(at: old.url)
                }
            }
        }

        return MapSnapshotBackup(
            id: fileName,
            url: destURL,
            fileName: fileName,
            createdAt: now,
            reason: reasonSlug,
            byteCount: data.count
        )
    }

    public static func listSnapshotBackups(in packageURL: URL) -> [MapSnapshotBackup] {
        let fm = FileManager.default
        let backupDir = backupsDirectoryURL(in: packageURL)
        guard let urls = try? fm.contentsOfDirectory(
            at: backupDir,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var backups: [MapSnapshotBackup] = []
        for url in urls where url.lastPathComponent.hasPrefix("snapshot-") && url.pathExtension.lowercased() == "json" {
            let name = url.lastPathComponent
            let stem = url.deletingPathExtension().lastPathComponent
            // Format: snapshot-yyyyMMdd-HHmmss-SSS-reason
            let remainder = String(stem.dropFirst("snapshot-".count))
            let parts = remainder.split(separator: "-", maxSplits: 3, omittingEmptySubsequences: false)
            let createdAt: Date
            let reason: String
            if parts.count >= 4 {
                let datePart = "\(parts[0])-\(parts[1])-\(parts[2])"
                createdAt = snapshotDateFormatter.date(from: datePart)
                    ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                    ?? Date.distantPast
                reason = String(parts[3])
            } else {
                createdAt = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date.distantPast
                reason = "backup"
            }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            backups.append(MapSnapshotBackup(
                id: name,
                url: url,
                fileName: name,
                createdAt: createdAt,
                reason: reason,
                byteCount: size
            ))
        }
        return backups.sorted {
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.fileName > $1.fileName
        }
    }

    @discardableResult
    public static func restoreSnapshotBackup(_ backup: MapSnapshotBackup, into packageURL: URL) throws -> MindMapData {
        let data = try Data(contentsOf: backup.url)
        var restored = try makeDecoder().decode(MindMapData.self, from: data)
        if FileManager.default.fileExists(atPath: packageURL.appendingPathComponent(mapFileName).path) {
            _ = try? createSnapshotBackup(of: packageURL, reason: "before-restore")
        }
        restored.modifiedAt = Date()
        restored.syncRevision = (restored.syncRevision ?? 0) + 1
        try save(restored, to: packageURL)
        return restored
    }

    @discardableResult
    public static func createConflictCopy(
        of packageURL: URL,
        sourceDeviceName: String,
        in libraryURL: URL
    ) throws -> URL {
        let original = try load(from: packageURL)
        let df = DateFormatter()
        df.dateFormat = "MMM d h-mm a"
        let stamp = df.string(from: Date())
        let safeDevice = sanitizeFileName(sourceDeviceName)
        let conflictTitle = "\(original.title) (Conflict from \(safeDevice) \(stamp))"
        let destURL = uniquePackageURL(for: conflictTitle, in: libraryURL)
        try FileManager.default.copyItem(at: packageURL, to: destURL)

        var copyMap = original
        copyMap.id = UUID()
        copyMap.title = conflictTitle
        if var root = copyMap.nodes[copyMap.rootID] {
            root.title = conflictTitle
            copyMap.nodes[copyMap.rootID] = root
        }
        copyMap.modifiedAt = Date()
        copyMap.syncRevision = 1
        try save(copyMap, to: destURL)
        return destURL
    }

    // MARK: - Share Sheet Capture Queue (10.6)

    public struct ShareCaptureItem: Codable, Equatable, Identifiable, Sendable {
        public var id: UUID
        public var title: String
        public var notes: String?
        public var linkURL: String?
        public var asTask: Bool
        public var targetMapID: UUID?
        public var parentTopicID: UUID?
        public var attachmentFileName: String?
        public var attachmentBase64: String?
        public var isImage: Bool
        public var createdAt: Date

        public init(
            id: UUID = UUID(),
            title: String,
            notes: String? = nil,
            linkURL: String? = nil,
            asTask: Bool = false,
            targetMapID: UUID? = nil,
            parentTopicID: UUID? = nil,
            attachmentFileName: String? = nil,
            attachmentBase64: String? = nil,
            isImage: Bool = false,
            createdAt: Date = Date()
        ) {
            self.id = id
            self.title = title
            self.notes = notes
            self.linkURL = linkURL
            self.asTask = asTask
            self.targetMapID = targetMapID
            self.parentTopicID = parentTopicID
            self.attachmentFileName = attachmentFileName
            self.attachmentBase64 = attachmentBase64
            self.isImage = isImage
            self.createdAt = createdAt
        }
    }

    public static func shareInboxURL(in libraryURL: URL) -> URL {
        libraryURL.appendingPathComponent(".share-inbox", isDirectory: true)
    }

    @discardableResult
    public static func enqueueShareCapture(_ item: ShareCaptureItem, in libraryURL: URL) throws -> URL {
        let dir = shareInboxURL(in: libraryURL)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent("\(item.id.uuidString).json")
        let data = try makeEncoder().encode(item)
        try data.write(to: dest, options: .atomic)
        return dest
    }

    @discardableResult
    public static func ingestPendingShareCaptures(in libraryURL: URL) -> [UUID] {
        let fm = FileManager.default
        let dir = shareInboxURL(in: libraryURL)
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let jsonURLs = urls.filter { $0.pathExtension.lowercased() == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !jsonURLs.isEmpty else { return [] }

        let entries = listMaps(in: libraryURL)
        var modifiedMapIDs: [UUID] = []

        for itemURL in jsonURLs {
            guard let data = try? Data(contentsOf: itemURL),
                  let item = try? makeDecoder().decode(ShareCaptureItem.self, from: data) else {
                try? fm.removeItem(at: itemURL)
                continue
            }

            let targetEntry: LibraryMapEntry?
            if let wantedID = item.targetMapID {
                targetEntry = entries.first(where: { $0.meta.id == wantedID }) ?? entries.first
            } else {
                targetEntry = entries.first
            }

            let mapURL: URL
            var map: MindMapData
            if let entry = targetEntry, let loaded = try? load(from: entry.url) {
                mapURL = entry.url
                map = loaded
            } else if let created = try? createNewMap(named: "Quick Captures", in: libraryURL) {
                mapURL = created.0
                map = created.1
            } else {
                continue
            }

            let parsed = MindMapData.extractInlineTags(from: item.title.trimmingCharacters(in: .whitespacesAndNewlines))
            let cleanTitle = parsed.cleanTitle.isEmpty ? "Captured Item" : parsed.cleanTitle
            let parentID = (item.parentTopicID.flatMap { map.nodes[$0] != nil ? $0 : nil }) ?? map.rootID
            guard let nodeID = map.addChild(to: parentID, title: cleanTitle) else {
                try? fm.removeItem(at: itemURL)
                continue
            }
            for tag in parsed.tags {
                map.addTag(tag, to: [nodeID])
            }
            if let notes = item.notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                map.setNotes(notes, on: nodeID)
            }
            if let linkStr = item.linkURL, !linkStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let host = URL(string: linkStr)?.host ?? "Link"
                map.addLink(TopicLink(title: host, urlString: linkStr, kind: .web), to: nodeID)
            }
            if item.asTask {
                map.setTask(TaskInfo(isDone: false, progress: 0), on: [nodeID])
            }
            if let b64 = item.attachmentBase64,
               let fileData = Data(base64Encoded: b64) {
                let origName = sanitizeFileName(item.attachmentFileName ?? (item.isImage ? "image.png" : "attachment.bin"))
                let ext = (origName as NSString).pathExtension
                if item.isImage {
                    if let savedName = try? saveAsset(data: fileData, fileExtension: ext.isEmpty ? "png" : ext, in: mapURL) {
                        if var n = map.nodes[nodeID] {
                            n.image = TopicImage(assetFileName: savedName)
                            map.nodes[nodeID] = n
                        }
                    }
                } else {
                    try? ensureSubfolders(at: mapURL)
                    let prefix = String(UUID().uuidString.prefix(8))
                    let storedName = "\(prefix)-\(origName)"
                    let relPath = "files/\(storedName)"
                    if (try? fileData.write(to: filesDirectoryURL(in: mapURL).appendingPathComponent(storedName), options: .atomic)) != nil {
                        let att = TopicAttachment(
                            storageMode: .embedded,
                            displayName: origName,
                            fileExtension: ext.lowercased(),
                            relativePath: relPath,
                            fileSizeBytes: Int64(fileData.count)
                        )
                        map.addAttachment(att, to: nodeID)
                    }
                }
            }

            map.modifiedAt = Date()
            map.syncRevision = (map.syncRevision ?? 0) + 1
            if (try? save(map, to: mapURL)) != nil {
                if !modifiedMapIDs.contains(map.id) {
                    modifiedMapIDs.append(map.id)
                }
                try? fm.removeItem(at: itemURL)
            }
        }

        return modifiedMapIDs
    }
}

// MARK: - PilotPhone Deep-Link Helper (10.5)

public enum PilotPhoneDeepLink {
    public static let scheme = "pilotmail"

    public static func emailURL(
        account: String,
        conversationKey: String,
        subject: String? = nil,
        messageIDHeader: String? = nil
    ) -> URL? {
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "open-email"
        var items: [URLQueryItem] = [
            URLQueryItem(name: "account", value: account),
            URLQueryItem(name: "key", value: conversationKey)
        ]
        if let subject, !subject.isEmpty {
            items.append(URLQueryItem(name: "subject", value: subject))
        }
        if let messageIDHeader, !messageIDHeader.isEmpty {
            items.append(URLQueryItem(name: "messageID", value: messageIDHeader))
        }
        comps.queryItems = items
        return comps.url
    }

    public static func todoURL(id: UUID) -> URL? {
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "open-todo"
        comps.queryItems = [URLQueryItem(name: "id", value: id.uuidString)]
        return comps.url
    }

    public static func calendarURL() -> URL? {
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "open-calendar"
        return comps.url
    }
}
