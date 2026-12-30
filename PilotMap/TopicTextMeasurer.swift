import AppKit
import PilotMapCore

@MainActor
enum TopicTextMeasurer {
    private static var cache: [String: Size2D] = [:]

    static func font(for depth: Int, style: TopicStyle? = nil) -> NSFont {
        let defaultSize: CGFloat = depth == 0 ? 16 : (depth == 1 ? 13.5 : 12.5)
        let size = CGFloat(style?.fontSize ?? Double(defaultSize))
        let isBold = style?.isBold ?? (depth <= 1)
        let isItalic = style?.isItalic ?? false
        let family = style?.fontFamily ?? .system

        let weight: NSFont.Weight = isBold ? (depth == 0 ? .bold : .semibold) : .regular
        let base: NSFont
        switch family {
        case .system:
            base = NSFont.systemFont(ofSize: size, weight: weight)
        case .rounded:
            let sys = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = sys.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: desc, size: size) {
                base = f
            } else {
                base = sys
            }
        case .serif:
            let sys = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = sys.fontDescriptor.withDesign(.serif), let f = NSFont(descriptor: desc, size: size) {
                base = f
            } else {
                base = NSFont(name: isBold ? "Georgia-Bold" : "Georgia", size: size) ?? sys
            }
        case .monospaced:
            base = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        }

        if isItalic {
            let desc = base.fontDescriptor.withSymbolicTraits(.italic)
            return NSFont(descriptor: desc, size: size) ?? base
        }
        return base
    }

    static func padding(for depth: Int) -> (h: CGFloat, v: CGFloat) {
        if depth == 0 { return (22, 13) }
        if depth == 1 { return (15, 9) }
        return (12, 7)
    }

    static func hasNotes(_ node: TopicNode) -> Bool {
        !(node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    static func measure(_ node: TopicNode, depth: Int) -> Size2D {
        let styleKey = "\(node.style?.fontSize ?? 0)|\(node.style?.fontFamily?.rawValue ?? "")|\(node.style?.isBold.map(String.init) ?? "")|\(node.style?.isItalic.map(String.init) ?? "")|\(node.style?.shape?.rawValue ?? "")"
        let imgKey = node.image.map { "\($0.displayWidth)x\($0.displayHeight)-\($0.placement.rawValue)" } ?? ""
        let metaKey = "\(node.icons.count)|\(node.task != nil ? (node.task?.dueDate != nil ? "td" : "t") : "")|\(hasNotes(node) ? "n" : "")|\(node.links.isEmpty ? "" : "l")|\(node.attachments.count)|\(node.emails.count)|\(node.mailFolders.count)|\(node.calendarEvents.count)"
        let key = "\(depth)|\(styleKey)|\(imgKey)|\(metaKey)|\(node.title)"
        if let cached = cache[key] { return cached }

        let maxTextWidth: CGFloat = depth == 0 ? 236 : 200
        let f = font(for: depth, style: node.style)
        let pad = padding(for: depth)
        let display = node.title.isEmpty ? " " : node.title

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = depth == 0 ? .center : .left
        paragraph.lineBreakMode = .byWordWrapping

        let attrs: [NSAttributedString.Key: Any] = [
            .font: f,
            .paragraphStyle: paragraph
        ]
        let rect = (display as NSString).boundingRect(
            with: CGSize(width: maxTextWidth, height: 800),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs
        )

        var contentW = max(depth == 0 ? 88 : 42, ceil(rect.width) + 4)
        var contentH = max(depth == 0 ? 22 : 16, ceil(rect.height))

        // Inline icons & task checkbox row width
        var leadingRowW: CGFloat = 0
        if node.task != nil {
            leadingRowW += 20
        }
        if !node.icons.isEmpty {
            leadingRowW += CGFloat(min(node.icons.count, 5)) * 17 + 4
        }
        contentW += leadingRowW

        // Attachment thumbnail strip (embedded without paperclip, linked with paperclip badge)
        if !node.attachments.isEmpty {
            let visibleCount = min(node.attachments.count, 4)
            let stripW = CGFloat(visibleCount) * 40.0 + (node.attachments.count > 4 ? 26.0 : 0.0)
            contentW = max(contentW, stripW)
            contentH += 42.0
        }

        // Metadata footer strip (due date, notes, links, emails, mail folders, calendar events)
        let showFooter = hasNotes(node) || !node.links.isEmpty || !node.emails.isEmpty || !node.mailFolders.isEmpty || !node.calendarEvents.isEmpty || (node.task?.dueDate != nil)
        var footerW: CGFloat = 0
        if showFooter {
            if node.task?.dueDate != nil { footerW += 58 }
            if hasNotes(node) { footerW += 18 }
            if !node.links.isEmpty { footerW += 18 }
            if !node.emails.isEmpty { footerW += 30 }
            if !node.mailFolders.isEmpty { footerW += 30 }
            if !node.calendarEvents.isEmpty { footerW += 30 }
            contentW = max(contentW, footerW)
            contentH += 19
        }

        // Embedded image
        if let img = node.image {
            let iw = CGFloat(img.displayWidth)
            let ih = CGFloat(img.displayHeight)
            switch img.placement {
            case .above:
                contentW = max(contentW, iw)
                contentH += ih + 8
            case .leading:
                contentW += iw + 10
                contentH = max(contentH, ih)
            }
        }

        let minW: CGFloat = depth == 0 ? 132 : (depth == 1 ? 88 : 68)
        let minH: CGFloat = depth == 0 ? 48 : (depth == 1 ? 34 : 28)
        var w = max(minW, contentW + pad.h * 2)
        var h = max(minH, contentH + pad.v * 2)

        if node.style?.shape == .diamond {
            w += 38
            h += 24
        } else if node.style?.shape == .pill {
            w += 10
        }

        let size = Size2D(width: Double(w), height: Double(h))
        if cache.count > 2500 { cache.removeAll() }
        cache[key] = size
        return size
    }
}
