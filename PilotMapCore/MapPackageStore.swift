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
}
