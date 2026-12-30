import AppKit
import UniformTypeIdentifiers
import QuickLookThumbnailing
import PilotMapCore

extension Notification.Name {
    static let pilotMapThumbnailDidLoad = Notification.Name("PilotMapThumbnailDidLoad")
}

@MainActor
final class AttachmentThumbnailCache {
    static let shared = AttachmentThumbnailCache()

    private var cache: [String: NSImage] = [:]
    private var inFlight: Set<String> = []
    private let generator = QLThumbnailGenerator.shared

    private init() {}

    func clear() {
        cache.removeAll()
        inFlight.removeAll()
    }

    func thumbnail(for attachment: TopicAttachment, resolvedURL: URL?, cachedPreviewURL: URL? = nil) -> NSImage {
        let effectiveURL = resolvedURL ?? cachedPreviewURL
        guard let url = effectiveURL else {
            return DocumentLinkResolver.icon(for: attachment, resolvedURL: nil)
        }

        let modDate = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let key = "\(url.path)|\(Int(modDate))"

        if let cached = cache[key] {
            return cached
        }

        // For image files, decode directly once for crisp, exact aspect-ratio resizing up to 320pt
        if UTType(filenameExtension: attachment.fileExtension)?.conforms(to: .image) == true,
           let direct = NSImage(contentsOf: url) {
            if cache.count > 400 { cache.removeAll() }
            cache[key] = direct
            return direct
        }

        if !inFlight.contains(key) {
            inFlight.insert(key)
            let req = QLThumbnailGenerator.Request(
                fileAt: url,
                size: CGSize(width: 320, height: 320),
                scale: 2.0,
                representationTypes: .thumbnail
            )
            generator.generateBestRepresentation(for: req) { [weak self] rep, _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.inFlight.remove(key)
                    if let cgImg = rep?.cgImage {
                        let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                        if self.cache.count > 400 { self.cache.removeAll() }
                        self.cache[key] = nsImg
                        NotificationCenter.default.post(name: .pilotMapThumbnailDidLoad, object: key)
                    }
                }
            }
        }

        return DocumentLinkResolver.icon(for: attachment, resolvedURL: url)
    }
}
