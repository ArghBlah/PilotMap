import Foundation

public enum MapPackageError: LocalizedError, Sendable {
    case missingMapFile(URL)
    case invalidPackage(URL)
    case fileWriteFailed(String)
    case invalidPath(String)

    public var errorDescription: String? {
        switch self {
        case .missingMapFile(let url):
            return "Could not find map.json inside “\(url.lastPathComponent)”."
        case .invalidPackage(let url):
            return "“\(url.lastPathComponent)” is not a valid PilotMap package."
        case .fileWriteFailed(let message):
            return "Failed to save map: \(message)"
        case .invalidPath(let path):
            return "Blocked unsafe file path: “\(path)”."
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

    public static func safeSubpathURL(relativePath: String, inside baseURL: URL) throws -> URL {
        guard !relativePath.isEmpty,
              !relativePath.contains("\0"),
              !relativePath.hasPrefix("/"),
              !relativePath.contains("\\") else {
            throw MapPackageError.invalidPath(relativePath)
        }
        let components = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        for comp in components {
            if comp == ".." || comp == "." || comp.isEmpty {
                throw MapPackageError.invalidPath(relativePath)
            }
        }
        let baseStd = baseURL.standardizedFileURL
        let candidate = baseStd.appendingPathComponent(relativePath).standardizedFileURL
        let basePrefix = baseStd.path.hasSuffix("/") ? baseStd.path : baseStd.path + "/"
        guard candidate.path.hasPrefix(basePrefix) else {
            throw MapPackageError.invalidPath(relativePath)
        }
        return candidate
    }

    private static func sanitizedExtension(_ raw: String, defaultExt: String = "png") -> String {
        let stripped = raw.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        let allowed = stripped.unicodeScalars.filter { ($0.value >= 48 && $0.value <= 57) || ($0.value >= 97 && $0.value <= 122) }
        let result = String(String.UnicodeScalarView(allowed))
        return result.isEmpty ? defaultExt : result
    }

    private static func copyPackageExcludingBackups(from sourceURL: URL, to destURL: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destURL, withIntermediateDirectories: true)
        let items = try fm.contentsOfDirectory(at: sourceURL, includingPropertiesForKeys: nil, options: [])
        for item in items where item.lastPathComponent != "backups" {
            let target = destURL.appendingPathComponent(item.lastPathComponent)
            try fm.copyItem(at: item, to: target)
        }
    }

    public static func savePreviewSnapshot(
        data: Data,
        fileExtension: String,
        attachmentID: UUID,
        in packageURL: URL
    ) throws -> String {
        let dir = packageURL.appendingPathComponent("previews", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = sanitizedExtension(fileExtension, defaultExt: "png")
        let fileName = "\(attachmentID.uuidString).\(ext)"
        let rel = "previews/\(fileName)"
        try data.write(to: dir.appendingPathComponent(fileName), options: .atomic)
        return rel
    }

    public static func resolvePreviewSnapshot(relativePath: String, in packageURL: URL) -> URL {
        if let safe = try? safeSubpathURL(relativePath: relativePath, inside: packageURL) {
            return safe
        }
        PilotMapLog.security.warning("Blocked unsafe preview snapshot path")
        let safeName = sanitizeFileName((relativePath as NSString).lastPathComponent)
        return packageURL.appendingPathComponent("previews", isDirectory: true).appendingPathComponent(safeName)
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
        let forbidden = CharacterSet(charactersIn: "/\\:?%*|\"<>").union(.controlCharacters)
        let stripped = raw.replacingOccurrences(of: "\0", with: "")
        var cleaned = stripped.components(separatedBy: forbidden).joined(separator: "-")
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.utf8.count > 180 {
            var bytes = 0
            var truncated = ""
            for ch in cleaned {
                let sz = String(ch).utf8.count
                if bytes + sz > 180 { break }
                truncated.append(ch)
                bytes += sz
            }
            cleaned = truncated.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return cleaned.isEmpty || cleaned == "." || cleaned == ".." ? "Untitled Map" : cleaned
    }

    public static func uniquePackageURL(for title: String, in folderURL: URL, excluding existingURL: URL? = nil) -> URL {
        let base = sanitizeFileName(title)
        let fm = FileManager.default
        let existingPath = existingURL?.standardizedFileURL.path
        var candidate = folderURL.appendingPathComponent("\(base).\(fileExtension)", isDirectory: true)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            if let existingPath, candidate.standardizedFileURL.path.caseInsensitiveCompare(existingPath) == .orderedSame {
                break
            }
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
        try copyPackageExcludingBackups(from: url, to: destURL)

        var copyMap = original
        copyMap.id = UUID()
        copyMap.title = copyTitle
        if var root = copyMap.nodes[copyMap.rootID] {
            root.title = copyTitle
            copyMap.nodes[copyMap.rootID] = root
        }
        copyMap.modifiedAt = Date()
        do {
            try save(copyMap, to: destURL)
        } catch {
            try? FileManager.default.removeItem(at: destURL)
            throw error
        }
        return destURL
    }

    // MARK: - Package Assets (Images)

    public static func assetsDirectoryURL(in packageURL: URL) -> URL {
        packageURL.appendingPathComponent("assets", isDirectory: true)
    }

    public static func assetURL(for fileName: String, in packageURL: URL) -> URL {
        let dir = assetsDirectoryURL(in: packageURL)
        if let safe = try? safeSubpathURL(relativePath: fileName, inside: dir) {
            return safe
        }
        PilotMapLog.security.warning("Blocked unsafe asset filename")
        return dir.appendingPathComponent(sanitizeFileName((fileName as NSString).lastPathComponent))
    }

    @discardableResult
    public static func saveAsset(data: Data, fileExtension: String, in packageURL: URL) throws -> String {
        try ensureSubfolders(at: packageURL)
        let finalExt = sanitizedExtension(fileExtension, defaultExt: "png")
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
        if let safe = try? safeSubpathURL(relativePath: relativePath, inside: packageURL) {
            return safe
        }
        PilotMapLog.security.warning("Blocked unsafe embedded file path")
        let safeName = sanitizeFileName((relativePath as NSString).lastPathComponent)
        return filesDirectoryURL(in: packageURL).appendingPathComponent(safeName)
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
        let stamp = makeSnapshotDateFormatter().string(from: Date())
        let base = fileURL.deletingPathExtension().lastPathComponent
        let ext = fileURL.pathExtension
        let safeBase = sanitizeFileName(base)
        let name = ext.isEmpty ? "\(safeBase)-\(stamp)" : "\(safeBase)-\(stamp).\(ext)"
        let destURL = backupDir.appendingPathComponent(name)
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }
        try fm.copyItem(at: fileURL, to: destURL)

        // Prune safety backups for the same document stem beyond the newest 15
        if let existing = try? fm.contentsOfDirectory(at: backupDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
            let matching = existing.filter {
                $0.lastPathComponent.hasPrefix("\(safeBase)-") && !$0.lastPathComponent.hasPrefix("snapshot-")
            }.sorted { $0.lastPathComponent > $1.lastPathComponent }
            if matching.count > 15 {
                for old in matching.dropFirst(15) {
                    try? fm.removeItem(at: old)
                }
            }
        }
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
        let url = try safeSubpathURL(relativePath: relativePath, inside: packageURL)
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

    private static func makeSnapshotDateFormatter() -> DateFormatter {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return df
    }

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
        let stamp = makeSnapshotDateFormatter().string(from: now)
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
                createdAt = makeSnapshotDateFormatter().date(from: datePart)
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
        try copyPackageExcludingBackups(from: packageURL, to: destURL)

        var copyMap = original
        copyMap.id = UUID()
        copyMap.title = conflictTitle
        if var root = copyMap.nodes[copyMap.rootID] {
            root.title = conflictTitle
            copyMap.nodes[copyMap.rootID] = root
        }
        copyMap.modifiedAt = Date()
        copyMap.syncRevision = 1
        do {
            try save(copyMap, to: destURL)
        } catch {
            try? FileManager.default.removeItem(at: destURL)
            throw error
        }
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
        public var stagedAttachmentRelativePath: String?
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
            stagedAttachmentRelativePath: String? = nil,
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
            self.stagedAttachmentRelativePath = stagedAttachmentRelativePath
            self.isImage = isImage
            self.createdAt = createdAt
        }

        enum CodingKeys: String, CodingKey {
            case id, title, notes, linkURL, asTask, targetMapID, parentTopicID
            case attachmentFileName, attachmentBase64, stagedAttachmentRelativePath
            case isImage, createdAt
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Captured Item"
            notes = try c.decodeIfPresent(String.self, forKey: .notes)
            linkURL = try c.decodeIfPresent(String.self, forKey: .linkURL)
            asTask = try c.decodeIfPresent(Bool.self, forKey: .asTask) ?? false
            targetMapID = try c.decodeIfPresent(UUID.self, forKey: .targetMapID)
            parentTopicID = try c.decodeIfPresent(UUID.self, forKey: .parentTopicID)
            attachmentFileName = try c.decodeIfPresent(String.self, forKey: .attachmentFileName)
            attachmentBase64 = try c.decodeIfPresent(String.self, forKey: .attachmentBase64)
            stagedAttachmentRelativePath = try c.decodeIfPresent(String.self, forKey: .stagedAttachmentRelativePath)
            isImage = try c.decodeIfPresent(Bool.self, forKey: .isImage) ?? false
            createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        }
    }

    public static func shareInboxURL(in libraryURL: URL) -> URL {
        libraryURL.appendingPathComponent(".share-inbox", isDirectory: true)
    }

    public static func shareInboxAttachmentsURL(in libraryURL: URL) -> URL {
        shareInboxURL(in: libraryURL).appendingPathComponent("attachments", isDirectory: true)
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

        var entries = listMaps(in: libraryURL)
        var modifiedMapIDs: [UUID] = []
        let coordinator = NSFileCoordinator(filePresenter: nil)

        for itemURL in jsonURLs {
            guard let data = try? Data(contentsOf: itemURL),
                  let item = try? makeDecoder().decode(ShareCaptureItem.self, from: data) else {
                let failedDir = dir.appendingPathComponent("failed", isDirectory: true)
                try? fm.createDirectory(at: failedDir, withIntermediateDirectories: true)
                let quarantineURL = failedDir.appendingPathComponent(itemURL.lastPathComponent)
                try? fm.removeItem(at: quarantineURL)
                try? fm.moveItem(at: itemURL, to: quarantineURL)
                PilotMapLog.shareExtension.error("Quarantined unreadable share capture item")
                PilotMapLog.record("shareExtension", "Quarantined unreadable item: \(itemURL.lastPathComponent)")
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
                entries.insert(LibraryMapEntry(url: mapURL, meta: MapPackageMeta(from: map)), at: 0)
            } else {
                continue
            }

            var savedOK = false
            var stagedToCleanup: URL?
            var coordError: NSError?

            coordinator.coordinate(writingItemAt: mapURL, options: [], error: &coordError) { coordinatedURL in
                if let fresh = try? load(from: coordinatedURL) {
                    map = fresh
                }
                let parsed = MindMapData.extractInlineTags(from: item.title.trimmingCharacters(in: .whitespacesAndNewlines))
                let cleanTitle = parsed.cleanTitle.isEmpty ? "Captured Item" : parsed.cleanTitle
                let parentID = (item.parentTopicID.flatMap { map.nodes[$0] != nil ? $0 : nil }) ?? map.rootID
                guard let nodeID = map.addChild(to: parentID, title: cleanTitle) else { return }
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
                    map.setTask(TaskInfo(isDone: false, progress: 0, syncWithPilotMail: true), on: [nodeID])
                }

                // Prefer streamed staged file (avoids Base64 RAM spikes in iOS Share Extension)
                if let stagedRel = item.stagedAttachmentRelativePath,
                   let stagedURL = try? safeSubpathURL(relativePath: stagedRel, inside: dir),
                   fm.fileExists(atPath: stagedURL.path) {
                    let origName = sanitizeFileName(item.attachmentFileName ?? stagedURL.lastPathComponent)
                    let ext = sanitizedExtension((origName as NSString).pathExtension, defaultExt: item.isImage ? "jpg" : "bin")
                    do {
                        try ensureSubfolders(at: coordinatedURL)
                        if item.isImage {
                            let assetName = "\(UUID().uuidString).\(ext)"
                            try fm.copyItem(at: stagedURL, to: assetURL(for: assetName, in: coordinatedURL))
                            if var n = map.nodes[nodeID] {
                                n.image = TopicImage(assetFileName: assetName)
                                map.nodes[nodeID] = n
                            }
                        } else {
                            let prefix = String(UUID().uuidString.prefix(8))
                            let storedName = "\(prefix)-\(origName)"
                            let destURL = filesDirectoryURL(in: coordinatedURL).appendingPathComponent(storedName)
                            try fm.copyItem(at: stagedURL, to: destURL)
                            let size = (try? fm.attributesOfItem(atPath: destURL.path)[.size] as? NSNumber)?.int64Value ?? 0
                            map.addAttachment(TopicAttachment(
                                storageMode: .embedded,
                                displayName: origName,
                                fileExtension: ext,
                                relativePath: "files/\(storedName)",
                                fileSizeBytes: size
                            ), to: nodeID)
                        }
                        stagedToCleanup = stagedURL
                    } catch {
                        PilotMapLog.shareExtension.error("Failed copying staged share attachment: \(error.localizedDescription, privacy: .public)")
                    }
                } else if let b64 = item.attachmentBase64,
                          let fileData = Data(base64Encoded: b64) {
                    let origName = sanitizeFileName(item.attachmentFileName ?? (item.isImage ? "image.png" : "attachment.bin"))
                    let ext = (origName as NSString).pathExtension
                    if item.isImage {
                        if let savedName = try? saveAsset(data: fileData, fileExtension: ext.isEmpty ? "png" : ext, in: coordinatedURL) {
                            if var n = map.nodes[nodeID] {
                                n.image = TopicImage(assetFileName: savedName)
                                map.nodes[nodeID] = n
                            }
                        }
                    } else {
                        try? ensureSubfolders(at: coordinatedURL)
                        let prefix = String(UUID().uuidString.prefix(8))
                        let storedName = "\(prefix)-\(origName)"
                        let relPath = "files/\(storedName)"
                        if (try? fileData.write(to: filesDirectoryURL(in: coordinatedURL).appendingPathComponent(storedName), options: .atomic)) != nil {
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
                do {
                    try save(map, to: coordinatedURL)
                    savedOK = true
                } catch {
                    PilotMapLog.shareExtension.error("Failed saving ingested share capture: \(error.localizedDescription, privacy: .public)")
                }
            }

            if savedOK && coordError == nil {
                if !modifiedMapIDs.contains(map.id) {
                    modifiedMapIDs.append(map.id)
                }
                if let idx = entries.firstIndex(where: { $0.meta.id == map.id }) {
                    entries[idx] = LibraryMapEntry(url: mapURL, meta: MapPackageMeta(from: map))
                }
                if let stagedToCleanup {
                    try? fm.removeItem(at: stagedToCleanup)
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
