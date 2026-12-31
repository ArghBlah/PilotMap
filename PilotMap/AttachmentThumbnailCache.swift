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

    private struct CacheEntry {
        let image: NSImage
        let cost: Int
    }

    private let maxEntries = 200
    private let maxTotalBytes = 128 * 1024 * 1024
    private var entries: [String: CacheEntry] = [:]
    private var lruOrder: [String] = []
    private var totalBytes: Int = 0
    private var inFlight: Set<String> = []
    private var failedKeys: Set<String> = []
    private var notifyTask: Task<Void, Never>?
    private let generator = QLThumbnailGenerator.shared

    private init() {}

    func clear() {
        entries.removeAll()
        lruOrder.removeAll()
        totalBytes = 0
        inFlight.removeAll()
        failedKeys.removeAll()
        notifyTask?.cancel()
        notifyTask = nil
    }

    private func cachedImage(for key: String) -> NSImage? {
        guard let entry = entries[key] else { return nil }
        touchLRU(key)
        return entry.image
    }

    private func storeImage(_ image: NSImage, cost: Int, for key: String) {
        if let existing = entries[key] {
            totalBytes -= existing.cost
        }
        entries[key] = CacheEntry(image: image, cost: cost)
        totalBytes += cost
        touchLRU(key)

        while (entries.count > maxEntries || totalBytes > maxTotalBytes) && lruOrder.count > 1 {
            let oldestKey = lruOrder.removeFirst()
            if let removed = entries.removeValue(forKey: oldestKey) {
                totalBytes -= removed.cost
            }
        }
    }

    private func touchLRU(_ key: String) {
        if let idx = lruOrder.firstIndex(of: key) {
            lruOrder.remove(at: idx)
        }
        lruOrder.append(key)
    }

    func thumbnail(for attachment: TopicAttachment, resolvedURL: URL?, cachedPreviewURL: URL? = nil) -> NSImage {
        let effectiveURL = resolvedURL ?? cachedPreviewURL
        guard let url = effectiveURL else {
            return DocumentLinkResolver.icon(for: attachment, resolvedURL: nil)
        }

        let key = "\(attachment.id.uuidString)|\(url.path)"
        if let cached = cachedImage(for: key) {
            return cached
        }

        if failedKeys.contains(key) {
            return DocumentLinkResolver.icon(for: attachment, resolvedURL: url)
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
                        self.storeImage(nsImg, cost: cost, for: key)
                        self.scheduleThumbnailNotification()
                    } else {
                        self.failedKeys.insert(key)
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
                    // Extract Sendable CGImage and downsample oversized QuickLook images (e.g. spreadsheets/PDFs)
                    // before hopping back to @MainActor so cache limits never trigger eviction ping-pong.
                    let rawCGImage = rep?.cgImage
                    Task { @MainActor in
                        let cgImg: CGImage?
                        if let rawCGImage {
                            cgImg = await Task.detached(priority: .userInitiated) {
                                Self.downsampleCGImage(rawCGImage, maxPixelSize: 640)
                            }.value
                        } else {
                            cgImg = nil
                        }
                        guard let self else { return }
                        self.inFlight.remove(key)
                        if let cgImg {
                            let cost = cgImg.bytesPerRow * cgImg.height
                            let nsImg = NSImage(cgImage: cgImg, size: NSSize(width: cgImg.width, height: cgImg.height))
                            self.storeImage(nsImg, cost: cost, for: key)
                            self.scheduleThumbnailNotification()
                        } else {
                            self.failedKeys.insert(key)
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

    private nonisolated static func downsampleCGImage(_ image: CGImage, maxPixelSize: Int) -> CGImage {
        let maxDim = max(image.width, image.height)
        guard maxDim > maxPixelSize, maxDim > 0 else { return image }

        let scale = Double(maxPixelSize) / Double(maxDim)
        let targetW = max(1, Int((Double(image.width) * scale).rounded()))
        let targetH = max(1, Int((Double(image.height) * scale).rounded()))

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage() ?? image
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
