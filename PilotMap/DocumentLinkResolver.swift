import Foundation
import AppKit
import UniformTypeIdentifiers
import QuickLookThumbnailing
import PDFKit
import PilotMapCore

enum DocumentAvailability: Equatable {
    case available(URL)
    case offlineVolume(volumeName: String, volumeKind: VolumeKind, serverURL: String?)
    case missing(lastPath: String)

    var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    var url: URL? {
        if case .available(let u) = self { return u }
        return nil
    }
}

enum DocumentLinkResolver {
    static func detectVolumeInfo(for url: URL) -> (name: String?, kind: VolumeKind, serverURL: String?) {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeIsLocalKey,
            .volumeIsRemovableKey,
            .volumeIsInternalKey,
            .volumeURLForRemountingKey
        ]
        guard let vals = try? url.resourceValues(forKeys: keys) else {
            if url.path.hasPrefix("/Volumes/") {
                let comps = url.pathComponents
                let volName = comps.count > 2 ? comps[2] : nil
                return (volName, .unknown, nil)
            }
            return (nil, .local, nil)
        }

        let name = vals.volumeName
        let isLocal = vals.volumeIsLocal ?? true
        let isInternal = vals.volumeIsInternal ?? true
        let isRemovable = vals.volumeIsRemovable ?? false
        let remount = vals.volumeURLForRemounting?.absoluteString

        if !isLocal || remount != nil {
            return (name, .network, remount)
        }
        if isRemovable || !isInternal {
            return (name, .usb, nil)
        }
        return (name, .local, nil)
    }

    static func fileSize(at url: URL) -> Int64? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value
    }

    static func imageAspectRatio(at url: URL) -> Double? {
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true else {
            return nil
        }
        guard let img = NSImage(contentsOf: url) else { return nil }
        let repSize = img.representations.first.map { CGSize(width: $0.pixelsWide, height: $0.pixelsHigh) } ?? img.size
        guard repSize.width > 0, repSize.height > 0 else { return nil }
        let ratio = Double(repSize.width / repSize.height)
        return max(0.35, min(3.0, ratio))
    }

    static func createAttachment(
        from url: URL,
        mode: AttachmentStorageMode,
        packageURL: URL
    ) throws -> TopicAttachment {
        let displayName = url.lastPathComponent
        let ext = url.pathExtension.lowercased()
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let ratio = isDir ? nil : imageAspectRatio(at: url)

        if mode == .embedded && !isDir {
            let (relPath, size) = try MapPackageStore.embedFile(from: url, in: packageURL)
            return TopicAttachment(
                kind: .document,
                storageMode: .embedded,
                displayName: displayName,
                fileExtension: ext,
                relativePath: relPath,
                externalPath: nil,
                bookmarkBase64: nil,
                volumeName: "Embedded",
                volumeKind: .local,
                networkServerURL: nil,
                fileSizeBytes: size,
                aspectRatio: ratio
            )
        }

        // Linked file or folder: capture macOS bookmark + volume metadata
        let bookmarkData = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let vol = detectVolumeInfo(for: url)
        let size = isDir ? nil : fileSize(at: url)
        return TopicAttachment(
            kind: isDir ? .folder : .document,
            storageMode: .linked,
            displayName: displayName,
            fileExtension: ext,
            relativePath: nil,
            externalPath: url.path,
            bookmarkBase64: bookmarkData?.base64EncodedString(),
            volumeName: vol.name,
            volumeKind: vol.kind,
            networkServerURL: vol.serverURL,
            fileSizeBytes: size,
            aspectRatio: ratio
        )
    }

    static func resolve(
        _ attachment: TopicAttachment,
        packageURL: URL?
    ) -> (availability: DocumentAvailability, refreshedBookmark: String?) {
        let fm = FileManager.default

        if attachment.storageMode == .embedded {
            if let packageURL, let rel = attachment.relativePath {
                let target = MapPackageStore.resolveEmbeddedFile(relativePath: rel, in: packageURL)
                if fm.fileExists(atPath: target.path) {
                    return (.available(target), nil)
                }
                return (.missing(lastPath: rel), nil)
            }
            return (.missing(lastPath: attachment.displayName), nil)
        }

        // Linked file: try smart macOS bookmark first (survives renames/moves on local volumes!)
        if let b64 = attachment.bookmarkBase64, let data = Data(base64Encoded: b64) {
            var isStale = false
            if let resolved = try? URL(
                resolvingBookmarkData: data,
                options: [.withoutUI, .withoutMounting],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            ), fm.fileExists(atPath: resolved.path) {
                let refreshed: String?
                if isStale, let newData = try? resolved.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                    refreshed = newData.base64EncodedString()
                } else {
                    refreshed = nil
                }
                return (.available(resolved), refreshed)
            }
        }

        // Fall back to stored path
        if let path = attachment.externalPath, !path.isEmpty {
            let url = URL(fileURLWithPath: path)
            if fm.fileExists(atPath: path) {
                return (.available(url), nil)
            }
            // Check if the volume mount point itself is offline (USB unplugged or SMB/NFS disconnected)
            if path.hasPrefix("/Volumes/") {
                let parts = path.split(separator: "/").map(String.init)
                if parts.count >= 2 {
                    let mountPath = "/Volumes/\(parts[1])"
                    if !fm.fileExists(atPath: mountPath) {
                        return (.offlineVolume(
                            volumeName: attachment.volumeName ?? parts[1],
                            volumeKind: attachment.volumeKind == .local ? .unknown : attachment.volumeKind,
                            serverURL: attachment.networkServerURL
                        ), nil)
                    }
                }
            }
            if attachment.volumeKind == .network || attachment.volumeKind == .usb {
                return (.offlineVolume(
                    volumeName: attachment.volumeName ?? (attachment.volumeKind == .network ? "Network Share" : "USB Drive"),
                    volumeKind: attachment.volumeKind,
                    serverURL: attachment.networkServerURL
                ), nil)
            }
            return (.missing(lastPath: path), nil)
        }

        return (.missing(lastPath: attachment.displayName), nil)
    }

    static func openInHostApp(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func reconnectShare(_ serverURLString: String) {
        guard let url = URL(string: serverURLString),
              let scheme = url.scheme?.lowercased(),
              ["smb", "nfs", "afp", "afps", "dav", "davs", "https"].contains(scheme) else {
            PilotMapLog.security.warning("Blocked unsafe share URL scheme")
            return
        }
        NSWorkspace.shared.open(url)
    }

    static func convertLinkedToEmbedded(_ attachment: TopicAttachment, packageURL: URL) throws -> TopicAttachment {
        let resolved = resolve(attachment, packageURL: packageURL)
        guard case .available(let url) = resolved.availability else {
            throw MapPackageError.fileWriteFailed("File is currently unavailable and cannot be embedded.")
        }
        let (relPath, size) = try MapPackageStore.embedFile(from: url, in: packageURL)
        var copy = attachment
        copy.storageMode = .embedded
        copy.relativePath = relPath
        copy.externalPath = nil
        copy.bookmarkBase64 = nil
        copy.volumeName = "Embedded"
        copy.volumeKind = .local
        copy.networkServerURL = nil
        copy.fileSizeBytes = size
        return copy
    }

    static func formattedSize(_ bytes: Int64?) -> String? {
        guard let bytes, bytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func icon(for attachment: TopicAttachment, resolvedURL: URL?) -> NSImage {
        if let resolvedURL {
            return NSWorkspace.shared.icon(forFile: resolvedURL.path)
        }
        if attachment.kind == .folder {
            return NSImage(systemSymbolName: "folder.fill", accessibilityDescription: "Folder") ?? NSImage()
        }
        let utType = attachment.fileExtension.isEmpty ? UTType.data : (UTType(filenameExtension: attachment.fileExtension) ?? .data)
        return NSWorkspace.shared.icon(for: utType)
    }

    static func volumeBadgeLabel(for attachment: TopicAttachment, isOffline: Bool) -> String {
        if isOffline {
            if let v = attachment.volumeName, !v.isEmpty { return "\(v) (Offline)" }
            return "Offline"
        }
        if attachment.storageMode == .embedded { return "Embedded" }
        switch attachment.volumeKind {
        case .local: return "Local"
        case .usb: return attachment.volumeName ?? "USB"
        case .network: return attachment.volumeName ?? "Network"
        case .unknown: return attachment.volumeName ?? "External"
        }
    }

    static func isEditableTextExtension(_ ext: String) -> Bool {
        ["txt", "md", "markdown", "json", "xml", "yaml", "yml", "log", "swift", "py", "js", "ts", "html", "css", "sh", "ini", "toml"].contains(ext.lowercased())
    }

    static func isEditableRTFExtension(_ ext: String) -> Bool {
        ext.lowercased() == "rtf"
    }

    static func isEditableCSVExtension(_ ext: String) -> Bool {
        ext.lowercased() == "csv"
    }

    static func isDocxExtension(_ ext: String) -> Bool {
        ext.lowercased() == "docx"
    }

    static func isXlsxExtension(_ ext: String) -> Bool {
        ext.lowercased() == "xlsx"
    }

    static func supportsInlineEditing(_ ext: String) -> Bool {
        isEditableTextExtension(ext) || isEditableRTFExtension(ext) || isEditableCSVExtension(ext) || isDocxExtension(ext) || isXlsxExtension(ext)
    }

    // MARK: - Cached Offline Preview Snapshots (7.8)

    static func cachedPreviewURL(for attachment: TopicAttachment, packageURL: URL?) -> URL? {
        guard let packageURL, let rel = attachment.cachedPreviewRelativePath, !rel.isEmpty else {
            return nil
        }
        let url = MapPackageStore.resolvePreviewSnapshot(relativePath: rel, in: packageURL)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    static func captureOfflinePreview(
        for attachment: TopicAttachment,
        resolvedURL: URL,
        packageURL: URL
    ) async -> (relativePath: String, capturedAt: Date)? {
        guard attachment.kind != .folder else { return nil }
        let ext = attachment.fileExtension.lowercased()

        // 1. Plain text / markdown / CSV: save compact text snapshot (up to 64 KB)
        if isEditableTextExtension(ext) || isEditableCSVExtension(ext),
           let data = try? Data(contentsOf: resolvedURL), !data.isEmpty {
            let capped = data.prefix(65_536)
            if let rel = try? MapPackageStore.savePreviewSnapshot(data: Data(capped), fileExtension: ext.isEmpty ? "txt" : ext, attachmentID: attachment.id, in: packageURL) {
                return (rel, Date())
            }
        }

        // 2. Quick Look high-res thumbnail snapshot (PNG up to 1024x1024)
        let req = QLThumbnailGenerator.Request(
            fileAt: resolvedURL,
            size: CGSize(width: 1024, height: 1024),
            scale: 1.0,
            representationTypes: .thumbnail
        )
        let cgImage: CGImage? = await withCheckedContinuation { cont in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
                cont.resume(returning: rep?.cgImage)
            }
        }
        if let cg = cgImage {
            let bitmap = NSBitmapImageRep(cgImage: cg)
            if let png = bitmap.representation(using: .png, properties: [:]),
               let rel = try? MapPackageStore.savePreviewSnapshot(data: png, fileExtension: "png", attachmentID: attachment.id, in: packageURL) {
                return (rel, Date())
            }
        }

        // 3. Fallback: PDF first page or direct image resize
        if ext == "pdf", let pdf = PDFDocument(url: resolvedURL), let page = pdf.page(at: 0) {
            let img = page.thumbnail(of: CGSize(width: 1024, height: 1024), for: .mediaBox)
            if let tiff = img.tiffRepresentation,
               let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]),
               let rel = try? MapPackageStore.savePreviewSnapshot(data: png, fileExtension: "png", attachmentID: attachment.id, in: packageURL) {
                return (rel, Date())
            }
        }

        if UTType(filenameExtension: ext)?.conforms(to: .image) == true,
           let img = NSImage(contentsOf: resolvedURL),
           let tiff = img.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]),
           let rel = try? MapPackageStore.savePreviewSnapshot(data: png, fileExtension: "png", attachmentID: attachment.id, in: packageURL) {
            return (rel, Date())
        }

        return nil
    }
}

extension Notification.Name {
    static let pilotMapVolumeStatusDidChange = Notification.Name("PilotMapVolumeStatusDidChange")
}

/// Short-lived cache for attachment availability checks so canvas pan/zoom doesn't resolve
/// macOS bookmarks synchronously on every frame, while reacting immediately to drive mounts/unmounts.
@MainActor
final class DocumentAvailabilityCache {
    static let shared = DocumentAvailabilityCache()

    private struct Entry {
        let availability: DocumentAvailability
        let checkedAt: Date
    }

    private var cache: [String: Entry] = [:]
    private let ttl: TimeInterval = 5.0
    private var mountObserver: NSObjectProtocol?
    private var unmountObserver: NSObjectProtocol?

    private init() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        mountObserver = wsCenter.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.invalidate()
                NotificationCenter.default.post(name: .pilotMapVolumeStatusDidChange, object: nil)
            }
        }
        unmountObserver = wsCenter.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.invalidate()
                NotificationCenter.default.post(name: .pilotMapVolumeStatusDidChange, object: nil)
            }
        }
    }

    func availability(for attachment: TopicAttachment, packageURL: URL?) -> DocumentAvailability {
        let key = "\(attachment.id)|\(packageURL?.path ?? "")|\(attachment.storageMode.rawValue)|\(attachment.externalPath ?? "")|\(attachment.relativePath ?? "")"
        let now = Date()
        if let entry = cache[key], now.timeIntervalSince(entry.checkedAt) < ttl {
            return entry.availability
        }
        let result = DocumentLinkResolver.resolve(attachment, packageURL: packageURL).availability
        if cache.count > 500 { cache.removeAll() }
        cache[key] = Entry(availability: result, checkedAt: now)
        return result
    }

    func invalidate() {
        cache.removeAll()
    }
}
