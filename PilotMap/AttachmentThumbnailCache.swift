import AppKit
import ImageIO
import UniformTypeIdentifiers
import QuickLookThumbnailing
import PilotMapCore

extension Notification.Name {
    static let pilotMapThumbnailDidLoad = Notification.Name("PilotMapThumbnailDidLoad")
}

@MainActor
final class AttachmentThumbnailCache {
    static let shared = AttachmentThumbnailCache()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 200
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()
    private var inFlight: Set<String> = []
    private var notifyTask: Task<Void, Never>?
    private let generator = QLThumbnailGenerator.shared

    private init() {}

    func clear() {
        cache.removeAllObjects()
        inFlight.removeAll()
        notifyTask?.cancel()
        notifyTask = nil
    }

    func thumbnail(for attachment: TopicAttachment, resolvedURL: URL?, cachedPreviewURL: URL? = nil) -> NSImage {
        let effectiveURL = resolvedURL ?? cachedPreviewURL
        guard let url = effectiveURL else {
            return DocumentLinkResolver.icon(for: attachment, resolvedURL: nil)
        }

        let key = "\(attachment.id.uuidString)|\(url.path)"
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }

        if !inFlight.contains(key) {
            inFlight.insert(key)

            // Downsample images off the main thread so large photos never block canvas drawing.
            if UTType(filenameExtension: attachment.fileExtension)?.conforms(to: .image) == true {
                let targetURL = url
                Task { @MainActor [weak self] in
                    let cgImg = await Task.detached(priority: .userInitiated) {
                        Self.downsampleImage(at: targetURL, maxPixelSize: 640)
                    }.value
                    guard let self else { return }
                    self.inFlight.remove(key)
                    if let cgImg {
                        let cost = cgImg.bytesPerRow * cgImg.height
                        let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                        self.cache.setObject(nsImg, forKey: key as NSString, cost: cost)
                        self.scheduleThumbnailNotification()
                    }
                }
            } else {
                let req = QLThumbnailGenerator.Request(
                    fileAt: url,
                    size: CGSize(width: 320, height: 320),
                    scale: 2.0,
                    representationTypes: .thumbnail
                )
                generator.generateBestRepresentation(for: req) { [weak self] rep, _ in
                    // Extract Sendable CGImage before hopping back to @MainActor.
                    let cgImg = rep?.cgImage
                    Task { @MainActor in
                        guard let self else { return }
                        self.inFlight.remove(key)
                        if let cgImg {
                            let cost = cgImg.bytesPerRow * cgImg.height
                            let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                            self.cache.setObject(nsImg, forKey: key as NSString, cost: cost)
                            self.scheduleThumbnailNotification()
                        }
                    }
                }
            }
        }

        return DocumentLinkResolver.icon(for: attachment, resolvedURL: url)
    }

    private func scheduleThumbnailNotification() {
        guard notifyTask == nil else { return }
        notifyTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(40))
            guard let self else { return }
            self.notifyTask = nil
            NotificationCenter.default.post(name: .pilotMapThumbnailDidLoad, object: nil)
        }
    }

    private nonisolated static func downsampleImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts as CFDictionary) else {
            return nil
        }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, opts as CFDictionary)
    }
}
