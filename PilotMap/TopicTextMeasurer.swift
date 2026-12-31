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

    static func measure(
        _ rawNode: TopicNode,
        depth: Int,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty
    ) -> Size2D {
        let node = smartRules.effectiveNode(rawNode)
        let metrics = projectPlan.metrics(for: node.id)
        let hasExtraTaskMeta = node.task.map { t in
            t.repeatRule != nil || t.isMilestone || !t.assignees.isEmpty || (metrics?.totalPlannedCost ?? 0) > 0 || (metrics?.isCritical ?? false) || (metrics?.isRollupParent ?? false) || (t.progress ?? 0) > 0
        } ?? false
        let showRollupStrip = (node.task == nil && (metrics?.isRollupParent == true))
        let visibleProps = node.properties.filter(\.showOnTopic)
        let propDisplays: [(TopicProperty, String)] = visibleProps.map { p in
            let res = evaluation.result(nodeID: node.id, propertyID: p.id)
            return (p, res?.displayText ?? p.value)
        }

        let customWKey = node.customWidth.map { Int($0.rounded()) } ?? 0
        let styleKey = "\(node.style?.fontSize ?? 0)|\(node.style?.fontFamily?.rawValue ?? "")|\(node.style?.isBold.map(String.init) ?? "")|\(node.style?.isItalic.map(String.init) ?? "")|\(node.style?.isStrikethrough.map(String.init) ?? "")|\(node.style?.shape?.rawValue ?? "")|\(customWKey)"
        let imgKey = node.image.map { "\($0.displayWidth.rounded())x\($0.displayHeight.rounded())-\($0.placement.rawValue)" } ?? ""
        let attKey = node.attachments.prefix(4).map { "\($0.resolvedWidth.rounded())x\($0.resolvedHeight.rounded())" }.joined(separator: ",")
        let folderKey = node.mailFolders.map { "\($0.resolvedIconSize.rounded()):\($0.name)" }.joined(separator: ",")
        let taskKey = node.task.map { t in "t:\(t.dueDate != nil ? 1 : 0):\(hasExtraTaskMeta ? 1 : 0):\(t.isMilestone ? 1 : 0):\(t.assignees.count):\((t.pilotMailTodoTitle ?? "").count):\(t.repeatRule?.summary ?? "")" } ?? (showRollupStrip ? "rup:\(metrics?.childTaskCount ?? 0):\(Int(metrics?.effectiveProgress ?? 0))" : "")
        let emailKey = "e:\(node.emails.count):\(node.emails.map(\.subject.count).reduce(0, +))"
        let calKey = "c:\(node.calendarEvents.count):\(node.calendarEvents.map(\.title.count).reduce(0, +))"
        let tagsKey = node.tags.joined(separator: ",")
        let propsKey = propDisplays.map { "\($0.0.name)=\($0.1)" }.joined(separator: ";")
        let iconsKey = node.icons.joined(separator: ",")
        let metaKey = "\(iconsKey)|\(taskKey)|\(hasNotes(node) ? "n" : "")|\(node.links.isEmpty ? "" : "l")|\(node.attachments.count):\(attKey)|\(folderKey)|\(emailKey)|\(calKey)|\(tagsKey)|\(propsKey)"
        let key = "\(depth)|\(styleKey)|\(imgKey)|\(metaKey)|\(node.title)"
        if let cached = cache[key] { return cached }

        let fixedWidth = node.customWidth.map { CGFloat(max(80.0, min(900.0, $0))) }
        let f = font(for: depth, style: node.style)
        let pad = padding(for: depth)
        let diamondExtraW: CGFloat = node.style?.shape == .diamond ? 38 : 0
        let pillExtraW: CGFloat = node.style?.shape == .pill ? 10 : 0
        let iconsW: CGFloat = node.icons.isEmpty ? 0 : (CGFloat(min(node.icons.count, 5)) * 17 + 4)
        let leadingImgW: CGFloat = (node.image?.placement == .leading) ? (CGFloat(node.image?.displayWidth ?? 0) + 10) : 0
        let maxTextWidth: CGFloat
        if let fixedWidth {
            maxTextWidth = max(24, fixedWidth - pad.h * 2 - diamondExtraW - pillExtraW - iconsW - leadingImgW)
        } else {
            maxTextWidth = depth == 0 ? 236 : 200
        }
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

        // Inline icons row width (To-Do now has its own dedicated cream card below!)
        if !node.icons.isEmpty {
            contentW += CGFloat(min(node.icons.count, 5)) * 17 + 4
        }

        // 1. Attachment thumbnail strip (resizable, aspect-preserving)
        if !node.attachments.isEmpty {
            let visible = node.attachments.prefix(4)
            let stripW = visible.reduce(CGFloat(0)) { $0 + CGFloat($1.resolvedWidth) + 8 } + (node.attachments.count > 4 ? 28 : 0)
            let stripH = (visible.map { CGFloat($0.resolvedHeight) }.max() ?? 34) + 8
            contentW = max(contentW, stripW)
            contentH += stripH
        }

        // 2. Embedded email cards (large 28pt envelope icon + subject + sender/date)
        if !node.emails.isEmpty {
            contentW = max(contentW, 200)
            contentH += CGFloat(node.emails.count) * 44
        }

        // 3. Embedded mail folders (horizontal row of resizable icon + folder name label)
        if !node.mailFolders.isEmpty {
            let rowW = node.mailFolders.reduce(CGFloat(0)) { acc, folder in
                let iconSz = CGFloat(folder.resolvedIconSize)
                let labelW = min(110, ceil((folder.name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium)]).width) + 10)
                return acc + max(iconSz + 14, labelW) + 8
            }
            let maxFolderH = (node.mailFolders.map { CGFloat($0.resolvedIconSize) + 20 }.max() ?? 52) + 6
            contentW = max(contentW, rowW)
            contentH += maxFolderH
        }

        // 4. Cream To-Do card (checkbox/milestone diamond + headline + optional deadline + Phase L3 meta/progress)
        if let task = node.task {
            let headline = (task.pilotMailTodoTitle?.isEmpty == false) ? task.pilotMailTodoTitle! : node.title
            let hSize = (headline as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)])
            let cardW = min(280, max(195, hSize.width + 54))
            contentW = max(contentW, cardW)
            let baseH: CGFloat = task.dueDate != nil ? 46 : 30
            contentH += baseH + (hasExtraTaskMeta ? 18 : 0) + 6
        } else if showRollupStrip {
            contentW = max(contentW, 185)
            contentH += 26
        }

        // 5. Distinct Calendar event cards (28pt icon left + title + date/time next line)
        if !node.calendarEvents.isEmpty {
            let maxEventW = node.calendarEvents.map { ev in
                let tw = (ev.title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .semibold)]).width
                return min(280, max(215, tw + 56))
            }.max() ?? 215
            contentW = max(contentW, maxEventW)
            contentH += CGFloat(node.calendarEvents.count) * 52
        }

        // 5b. Tags row (#tag / @person pills)
        if !node.tags.isEmpty {
            let tagFont = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
            let totalTagW = node.tags.reduce(CGFloat(0)) { acc, tag in
                acc + ceil((tag as NSString).size(withAttributes: [.font: tagFont]).width) + 16
            }
            contentW = max(contentW, min(320, totalTagW))
            contentH += 22
        }

        // 5c. Custom Properties mini-table (4.4, 4.5, 4.6)
        if !propDisplays.isEmpty {
            let nameFont = NSFont.systemFont(ofSize: 10, weight: .medium)
            let valFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
            let maxRowW = propDisplays.map { pair -> CGFloat in
                let nw = ceil((pair.0.name as NSString).size(withAttributes: [.font: nameFont]).width)
                let vw = ceil((pair.1 as NSString).size(withAttributes: [.font: valFont]).width)
                let badgeExtra: CGFloat = (pair.0.type == .formula || pair.0.formula != nil || pair.0.rollupOp != .none) ? 18 : 0
                return nw + vw + 32 + badgeExtra
            }.max() ?? 160
            contentW = max(contentW, min(300, max(160, maxRowW)))
            contentH += CGFloat(propDisplays.count) * 18 + 10
        }

        // 6. Compact footer strip (notes & web/topic links only)
        let showFooter = hasNotes(node) || !node.links.isEmpty
        if showFooter {
            var footerW: CGFloat = 0
            if hasNotes(node) { footerW += 20 }
            if !node.links.isEmpty { footerW += 20 }
            contentW = max(contentW, footerW)
            contentH += 19
        }

        // Embedded hero banner image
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

        if let fixedWidth {
            w = fixedWidth
        }

        let size = Size2D(width: Double(w), height: Double(h))
        if cache.count > 2500 { cache.removeAll() }
        cache[key] = size
        return size
    }
}
