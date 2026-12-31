import AppKit
import CoreGraphics
import PilotMapCore

enum SelectedTopicItem: Equatable {
    case heroImage(nodeID: UUID)
    case attachment(nodeID: UUID, attachmentID: UUID)
    case email(nodeID: UUID, emailID: UUID)
    case mailFolder(nodeID: UUID, folderID: UUID)
    case todo(nodeID: UUID)
    case calendarEvent(nodeID: UUID, eventID: UUID)

    var nodeID: UUID {
        switch self {
        case .heroImage(let id), .todo(let id): return id
        case .attachment(let id, _), .email(let id, _), .mailFolder(let id, _), .calendarEvent(let id, _): return id
        }
    }
}

struct ResizeHandleHitZone {
    var target: SelectedTopicItem
    var rect: CGRect
    var currentSize: Double
    var aspectRatio: Double
}

struct NodeHitZones {
    var taskCheckboxRect: CGRect?
    var todoCardRect: CGRect?
    var notesBadgeRect: CGRect?
    var linksBadgeRect: CGRect?
    var heroImageRect: CGRect?
    var attachmentThumbRects: [UUID: CGRect] = [:]
    var overflowFilesRect: CGRect?
    var emailRects: [UUID: CGRect] = [:]
    var folderRects: [UUID: CGRect] = [:]
    var calendarRects: [UUID: CGRect] = [:]
    var activeResizeHandle: ResizeHandleHitZone?
    var leftEdgeResizeRect: CGRect?
    var rightEdgeResizeRect: CGRect?
}

@MainActor
final class MapCanvasRenderer {
    private static let imageCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 80
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()

    private static func hexColor(_ hex: String, fallback: NSColor = .labelColor) -> NSColor {
        NSColor(hex: hex) ?? fallback
    }

    static func cachedImage(fileName: String, packageURL: URL?) -> NSImage? {
        guard let packageURL else { return nil }
        let url = MapPackageStore.assetURL(for: fileName, in: packageURL)
        let key = url.path as NSString
        if let img = imageCache.object(forKey: key) { return img }
        guard let img = NSImage(contentsOf: url) else { return nil }
        let estBytes = Int(max(1, img.size.width * img.size.height * 4))
        imageCache.setObject(img, forKey: key, cost: estBytes)
        return img
    }

    static func clearImageCache() {
        imageCache.removeAllObjects()
    }

    private static let dueDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d, yyyy"
        return df
    }()

    private static let dueDateTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM d, yyyy · h:mm a"
        return df
    }()

    private static let eventTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "h:mm a"
        return df
    }()

    // MARK: - Main Draw Routine (Shared by Canvas + PDF + PNG Export)

    @discardableResult
    static func draw(
        ctx: CGContext,
        map: MindMapData,
        layout: MapLayoutResult,
        colors: ResolvedThemeColors,
        packageURL: URL?,
        selectedIDs: Set<UUID> = [],
        primarySelectedID: UUID? = nil,
        selectedRelationshipID: UUID? = nil,
        selectedTopicItem: SelectedTopicItem? = nil,
        hoveredNodeID: UUID? = nil,
        hoveredBadgeID: UUID? = nil,
        editingNodeID: UUID? = nil,
        dimmedIDs: Set<UUID> = [],
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty,
        isExport: Bool = false,
        visibleCanvasRect: CGRect? = nil
    ) -> [UUID: NodeHitZones] {
        var hitZones: [UUID: NodeHitZones] = [:]
        let cullRect = (!isExport ? visibleCanvasRect?.insetBy(dx: -160, dy: -160) : nil)

        // 0. Diagram background decorations (Swim Lanes & Venn Circles behind boundaries/edges/nodes)
        for sl in layout.swimLanes {
            if let cullRect, !sl.laneRect.cgRect.union(sl.headerRect.cgRect).intersects(cullRect) { continue }
            drawSwimLane(ctx: ctx, lane: sl, colors: colors)
        }
        for vc in layout.vennCircles {
            if let cullRect {
                let vcRect = CGRect(x: vc.center.x - vc.radius, y: vc.center.y - vc.radius, width: vc.radius * 2, height: vc.radius * 2)
                if !vcRect.intersects(cullRect) { continue }
            }
            drawVennCircle(ctx: ctx, circle: vc, colors: colors)
        }

        // 1. Boundaries (behind edges & nodes)
        for bl in layout.boundaries {
            if let cullRect, !bl.frame.cgRect.intersects(cullRect) { continue }
            drawBoundary(ctx: ctx, bl: bl, colors: colors)
        }

        // 1b. Diagram axis spines (Timelines & Fishbone)
        for spine in layout.spines {
            if let cullRect {
                let minX = min(spine.from.x, spine.to.x)
                let maxX = max(spine.from.x, spine.to.x)
                let minY = min(spine.from.y, spine.to.y)
                let maxY = max(spine.from.y, spine.to.y)
                let spineBox = CGRect(x: minX - 16, y: minY - 16, width: max(32, maxX - minX + 32), height: max(32, maxY - minY + 32))
                if !spineBox.intersects(cullRect) { continue }
            }
            drawSpine(ctx: ctx, spine: spine, colors: colors)
        }

        // 2. Branch edges
        for edge in layout.edges {
            if let cullRect {
                let minX = min(min(edge.from.x, edge.to.x), min(edge.control1.x, edge.control2.x))
                let maxX = max(max(edge.from.x, edge.to.x), max(edge.control1.x, edge.control2.x))
                let minY = min(min(edge.from.y, edge.to.y), min(edge.control1.y, edge.control2.y))
                let maxY = max(max(edge.from.y, edge.to.y), max(edge.control1.y, edge.control2.y))
                let edgeBox = CGRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
                if !edgeBox.intersects(cullRect) { continue }
            }
            let edgeDimmed = dimmedIDs.contains(edge.childID) || dimmedIDs.contains(edge.parentID)
            if edgeDimmed { ctx.saveGState(); ctx.setAlpha(0.20) }
            drawEdge(ctx: ctx, edge: edge, colors: colors)
            if edgeDimmed { ctx.restoreGState() }
        }

        // 2b. Summary curly brackets (connecting covered sibling branches to their summary topic)
        for sb in layout.summaryBrackets {
            if let cullRect {
                let tipRect = CGRect(x: sb.tip.x - 4, y: sb.tip.y - 4, width: 8, height: 8)
                if !sb.bracketRect.cgRect.union(tipRect).intersects(cullRect) { continue }
            }
            drawSummaryBracket(ctx: ctx, sb: sb, colors: colors)
        }

        // 2c. Callout pointer tails (connecting callout speech bubbles to their parent topic)
        for cl in layout.callouts {
            if let cullRect {
                let anchorRect = CGRect(x: cl.anchor.x - 4, y: cl.anchor.y - 4, width: 8, height: 8)
                if !cl.frame.cgRect.union(anchorRect).intersects(cullRect) { continue }
            }
            drawCalloutTail(ctx: ctx, callout: cl, colors: colors)
        }

        // 3. Nodes
        for nl in layout.orderedNodes {
            if let cullRect, !nl.frame.cgRect.intersects(cullRect) { continue }
            guard let rawNode = map.nodes[nl.id] else { continue }
            let node = smartRules.effectiveNode(rawNode)
            let dimmed = dimmedIDs.contains(nl.id)
            if dimmed { ctx.saveGState(); ctx.setAlpha(0.28) }
            let zones = drawNode(
                ctx: ctx,
                node: node,
                nl: nl,
                map: map,
                colors: colors,
                packageURL: packageURL,
                selected: !isExport && selectedIDs.contains(nl.id),
                isPrimary: !isExport && primarySelectedID == nl.id,
                selectedTopicItem: isExport ? nil : selectedTopicItem,
                isHovered: !isExport && hoveredNodeID == nl.id,
                isBadgeHovered: !isExport && hoveredBadgeID == nl.id,
                isEditing: !isExport && editingNodeID == nl.id,
                evaluation: evaluation,
                projectPlan: projectPlan,
                isExport: isExport
            )
            hitZones[nl.id] = zones
            if dimmed { ctx.restoreGState() }
        }

        // 4. Relationship arrows (above edges & nodes)
        for rl in layout.relationships {
            if let cullRect {
                let minX = min(min(rl.start.x, rl.end.x), rl.control.x)
                let maxX = max(max(rl.start.x, rl.end.x), rl.control.x)
                let minY = min(min(rl.start.y, rl.end.y), rl.control.y)
                let maxY = max(max(rl.start.y, rl.end.y), rl.control.y)
                let relBox = CGRect(x: minX - 40, y: minY - 40, width: max(80, maxX - minX + 80), height: max(80, maxY - minY + 80))
                if !relBox.intersects(cullRect) { continue }
            }
            drawRelationship(
                ctx: ctx,
                rl: rl,
                isSelected: !isExport && selectedRelationshipID == rl.id,
                isDark: colors.isDark
            )
        }

        return hitZones
    }

    // MARK: - Boundaries

    private static func drawBoundary(ctx: CGContext, bl: BoundaryLayout, colors: ResolvedThemeColors) {
        let color = bl.colorHex.flatMap { NSColor(hex: $0) } ?? colors.branchColor(at: 0)
        let r = bl.frame.cgRect
        let path: CGPath
        switch bl.shape {
        case .roundedBox, .dashedBox:
            path = CGPath(roundedRect: r, cornerWidth: 16, cornerHeight: 16, transform: nil)
        case .cloud:
            path = makeCloudPath(in: r)
        }

        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(color.withAlphaComponent(colors.isDark ? 0.14 : 0.08).cgColor)
        ctx.fillPath()

        ctx.addPath(path)
        ctx.setStrokeColor(color.withAlphaComponent(colors.isDark ? 0.65 : 0.55).cgColor)
        ctx.setLineWidth(1.8)
        if bl.shape == .dashedBox {
            ctx.setLineDash(phase: 0, lengths: [7, 5])
        }
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])

        if let label = bl.label, !label.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let sz = (label as NSString).size(withAttributes: attrs)
            let pill = CGRect(x: r.minX + 14, y: r.minY - 10, width: sz.width + 16, height: 19)
            let pp = CGPath(roundedRect: pill, cornerWidth: 9.5, cornerHeight: 9.5, transform: nil)
            ctx.addPath(pp)
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
            (label as NSString).draw(at: CGPoint(x: pill.minX + 8, y: pill.midY - sz.height / 2), withAttributes: attrs)
        }
        ctx.restoreGState()
    }

    private static func makeCloudPath(in rect: CGRect) -> CGPath {
        let p = CGMutablePath()
        let bumpSize: CGFloat = 22
        let cols = max(2, Int((rect.width / bumpSize).rounded()))
        let rows = max(2, Int((rect.height / bumpSize).rounded()))
        let dx = rect.width / CGFloat(cols)
        let dy = rect.height / CGFloat(rows)

        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Top edge
        for i in 0..<cols {
            let x0 = rect.minX + CGFloat(i) * dx
            let x1 = x0 + dx
            let cx = (x0 + x1) / 2
            p.addQuadCurve(to: CGPoint(x: x1, y: rect.minY), control: CGPoint(x: cx, y: rect.minY - 10))
        }
        // Right edge
        for i in 0..<rows {
            let y0 = rect.minY + CGFloat(i) * dy
            let y1 = y0 + dy
            let cy = (y0 + y1) / 2
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: y1), control: CGPoint(x: rect.maxX + 10, y: cy))
        }
        // Bottom edge
        for i in (0..<cols).reversed() {
            let x1 = rect.minX + CGFloat(i) * dx
            let x0 = x1 + dx
            let cx = (x0 + x1) / 2
            p.addQuadCurve(to: CGPoint(x: x1, y: rect.maxY), control: CGPoint(x: cx, y: rect.maxY + 10))
        }
        // Left edge
        for i in (0..<rows).reversed() {
            let y1 = rect.minY + CGFloat(i) * dy
            let y0 = y1 + dy
            let cy = (y0 + y1) / 2
            p.addQuadCurve(to: CGPoint(x: rect.minX, y: y1), control: CGPoint(x: rect.minX - 10, y: cy))
        }
        p.closeSubpath()
        return p
    }

    // MARK: - Branch Edges

    private static func drawEdge(ctx: CGContext, edge: EdgeLayout, colors: ResolvedThemeColors) {
        let baseColor = edge.colorHex.flatMap { NSColor(hex: $0) } ?? colors.branchColor(at: edge.branchColorIndex)
        let color = baseColor.withAlphaComponent(colors.isDark ? 0.88 : 0.82)

        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if edge.lineStyle == .tapered && !edge.isDashed {
            drawTaperedBranch(ctx: ctx, edge: edge, color: color)
            ctx.restoreGState()
            return
        }

        ctx.setStrokeColor(color.cgColor)
        let lineWidth: CGFloat = edge.depth == 1 ? 2.6 : (edge.depth == 2 ? 1.8 : 1.4)
        ctx.setLineWidth(lineWidth)
        if edge.isDashed {
            ctx.setLineDash(phase: 0, lengths: [6, 4])
        }

        ctx.beginPath()
        ctx.move(to: edge.from.cgPoint)
        switch edge.lineStyle {
        case .straight:
            ctx.addLine(to: edge.to.cgPoint)
        case .elbow:
            ctx.addLine(to: edge.control1.cgPoint)
            ctx.addLine(to: edge.control2.cgPoint)
            ctx.addLine(to: edge.to.cgPoint)
        case .curved, .tapered:
            ctx.addCurve(to: edge.to.cgPoint, control1: edge.control1.cgPoint, control2: edge.control2.cgPoint)
        }
        ctx.strokePath()
        if edge.hasArrowhead {
            let fromPt = edge.lineStyle == .straight ? edge.from.cgPoint : edge.control2.cgPoint
            drawArrowHead(ctx: ctx, tip: edge.to.cgPoint, from: fromPt, color: color)
        }
        ctx.restoreGState()
    }

    private static func drawTaperedBranch(ctx: CGContext, edge: EdgeLayout, color: NSColor) {
        let startHalfW: CGFloat = edge.depth == 1 ? 5.2 : (edge.depth == 2 ? 3.2 : 2.1)
        let endHalfW: CGFloat = edge.depth == 1 ? 1.3 : 0.9
        let p0 = edge.from.cgPoint
        let p1 = edge.control1.cgPoint
        let p2 = edge.control2.cgPoint
        let p3 = edge.to.cgPoint

        let steps = 20
        var leftPts: [CGPoint] = []
        var rightPts: [CGPoint] = []

        func bez(_ t: CGFloat) -> CGPoint {
            let mt = 1 - t
            let x = mt*mt*mt*p0.x + 3*mt*mt*t*p1.x + 3*mt*t*t*p2.x + t*t*t*p3.x
            let y = mt*mt*mt*p0.y + 3*mt*mt*t*p1.y + 3*mt*t*t*p2.y + t*t*t*p3.y
            return CGPoint(x: x, y: y)
        }

        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let pt = bez(t)
            let next = bez(min(1, t + 0.02))
            let prev = bez(max(0, t - 0.02))
            let dx = next.x - prev.x
            let dy = next.y - prev.y
            let len = max(0.001, hypot(dx, dy))
            let nx = -dy / len
            let ny = dx / len
            let hw = startHalfW + (endHalfW - startHalfW) * t
            leftPts.append(CGPoint(x: pt.x + nx * hw, y: pt.y + ny * hw))
            rightPts.append(CGPoint(x: pt.x - nx * hw, y: pt.y - ny * hw))
        }

        ctx.beginPath()
        ctx.move(to: leftPts[0])
        for pt in leftPts.dropFirst() { ctx.addLine(to: pt) }
        for pt in rightPts.reversed() { ctx.addLine(to: pt) }
        ctx.closePath()
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
    }

    // MARK: - Nodes

    private static func makeShapePath(rect: CGRect, shape: TopicShape, isRoot: Bool, isMain: Bool) -> CGPath {
        switch shape {
        case .roundedRect:
            let radius: CGFloat = isRoot ? 14 : (isMain ? 10 : 8)
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .pill:
            let radius = rect.height / 2.0
            return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        case .rectangle:
            return CGPath(roundedRect: rect, cornerWidth: 2, cornerHeight: 2, transform: nil)
        case .diamond:
            let p = CGMutablePath()
            p.move(to: CGPoint(x: rect.midX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
            p.closeSubpath()
            return p
        case .underline:
            return CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        }
    }

    private static func drawNode(
        ctx: CGContext,
        node: TopicNode,
        nl: NodeLayout,
        map: MindMapData,
        colors: ResolvedThemeColors,
        packageURL: URL?,
        selected: Bool,
        isPrimary: Bool,
        selectedTopicItem: SelectedTopicItem?,
        isHovered: Bool,
        isBadgeHovered: Bool,
        isEditing: Bool,
        evaluation: MapEvaluationResult,
        projectPlan: ProjectPlanResult,
        isExport: Bool
    ) -> NodeHitZones {
        var zones = NodeHitZones()
        let rect = nl.frame.cgRect
        let isRoot = nl.depth == 0
        let isMain = nl.depth == 1
        let branchHex = map.effectiveBranchHex(of: nl.id, theme: map.resolvedTheme())
        let branchColor = NSColor(hex: branchHex) ?? colors.branchColor(at: nl.branchColorIndex)
        let shape = node.style?.shape ?? (isRoot ? .roundedRect : colors.defaultShape)
        let path = makeShapePath(rect: rect, shape: shape, isRoot: isRoot, isMain: isMain)

        // Shadow
        if (isRoot || isMain || selected) && shape != .underline {
            ctx.saveGState()
            let shadowAlpha: CGFloat = colors.isDark ? 0.36 : (isRoot ? 0.22 : 0.10)
            ctx.setShadow(
                offset: CGSize(width: 0, height: isRoot ? 4 : 2),
                blur: isRoot ? 12 : 6,
                color: NSColor.black.withAlphaComponent(shadowAlpha).cgColor
            )
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }

        // Fill
        let customFill = node.style?.fillHex.flatMap { NSColor(hex: $0) }
        if shape != .underline || customFill != nil {
            let fillColor: NSColor
            if let customFill {
                fillColor = customFill
            } else if isRoot {
                fillColor = colors.rootFill
            } else if isMain {
                fillColor = colors.mainFill(for: branchColor)
            } else {
                fillColor = colors.nodeFill
            }
            ctx.addPath(path)
            ctx.setFillColor(fillColor.cgColor)
            ctx.fillPath()
        }

        // Border / Accent Bar
        let customStroke = node.style?.strokeHex.flatMap { NSColor(hex: $0) }
        let borderW = CGFloat(node.style?.borderWidth ?? (isMain ? 1.6 : 1.0))

        if shape == .underline && customStroke == nil {
            ctx.setStrokeColor(branchColor.cgColor)
            ctx.setLineWidth(isMain ? 2.6 : 1.8)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            ctx.strokePath()
        } else if isRoot && customStroke == nil {
            ctx.addPath(path)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.24).cgColor)
            ctx.setLineWidth(borderW)
            ctx.strokePath()
        } else if isMain || customStroke != nil {
            ctx.addPath(path)
            ctx.setStrokeColor((customStroke ?? branchColor.withAlphaComponent(colors.isDark ? 0.78 : 0.62)).cgColor)
            ctx.setLineWidth(borderW)
            ctx.strokePath()
        } else {
            ctx.addPath(path)
            ctx.setStrokeColor(colors.nodeBorder.cgColor)
            ctx.setLineWidth(borderW)
            ctx.strokePath()

            if shape == .roundedRect || shape == .rectangle {
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                ctx.setFillColor(branchColor.cgColor)
                if map.layout.isOrgChart {
                    let barY = map.layout == .orgChartDown ? rect.minY : rect.maxY - 3
                    ctx.fill(CGRect(x: rect.minX, y: barY, width: rect.width, height: 3))
                } else {
                    let barX = nl.side == .right ? rect.minX : rect.maxX - 3.5
                    ctx.fill(CGRect(x: barX, y: rect.minY, width: 3.5, height: rect.height))
                }
                ctx.restoreGState()
            }
        }

        // Hover ring
        if isHovered && !selected {
            ctx.addPath(path)
            ctx.setStrokeColor(branchColor.withAlphaComponent(0.6).cgColor)
            ctx.setLineWidth(1.8)
            ctx.strokePath()
        }

        // Critical Path highlight ring (6.4)
        if map.projectSettings.highlightCriticalPath && projectPlan.criticalPathNodeIDs.contains(nl.id) {
            let cpRect = rect.insetBy(dx: -2.0, dy: -2.0)
            let cpPath = makeShapePath(rect: cpRect, shape: shape == .underline ? .roundedRect : shape, isRoot: isRoot, isMain: isMain)
            ctx.addPath(cpPath)
            ctx.setStrokeColor(hexColor("#DC2626", fallback: .systemRed).withAlphaComponent(selected ? 0.65 : 0.92).cgColor)
            ctx.setLineWidth(2.2)
            ctx.strokePath()
        }

        // Selection ring
        if selected {
            let ringRect = rect.insetBy(dx: -3.5, dy: -3.5)
            let ringPath = makeShapePath(rect: ringRect, shape: shape == .underline ? .roundedRect : shape, isRoot: isRoot, isMain: isMain)
            ctx.addPath(ringPath)
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(isPrimary ? 0.95 : 0.65).cgColor)
            ctx.setLineWidth(isPrimary ? 2.4 : 1.7)
            ctx.strokePath()
        }

        // Inner content layout (skip drawing title if SwiftUI inline editor covers this node)
        if !isEditing {
            ctx.saveGState()
            if node.customWidth != nil && shape != .underline {
                ctx.addPath(path)
                ctx.clip()
            }
            let pad = TopicTextMeasurer.padding(for: nl.depth)
            let extraDiamondX: CGFloat = shape == .diamond ? 19 : 0
            let extraDiamondY: CGFloat = shape == .diamond ? 12 : 0
            var contentRect = CGRect(
                x: rect.minX + pad.h + extraDiamondX,
                y: rect.minY + pad.v + extraDiamondY,
                width: max(12, rect.width - (pad.h + extraDiamondX) * 2),
                height: max(12, rect.height - (pad.v + extraDiamondY) * 2)
            )

            // Embedded hero banner image
            if let imgMeta = node.image {
                let iw = CGFloat(imgMeta.displayWidth)
                let ih = CGFloat(imgMeta.displayHeight)
                let imgRect: CGRect
                if imgMeta.placement == .above {
                    imgRect = CGRect(x: contentRect.midX - iw / 2, y: contentRect.minY, width: iw, height: ih)
                    contentRect.origin.y += ih + 8
                    contentRect.size.height = max(12, contentRect.size.height - (ih + 8))
                } else {
                    imgRect = CGRect(x: contentRect.minX, y: contentRect.midY - ih / 2, width: iw, height: ih)
                    contentRect.origin.x += iw + 10
                    contentRect.size.width = max(12, contentRect.size.width - (iw + 10))
                }
                let heroSelected = (selectedTopicItem == .heroImage(nodeID: nl.id))
                drawImageThumbnail(
                    ctx: ctx,
                    fileName: imgMeta.assetFileName,
                    packageURL: packageURL,
                    in: imgRect,
                    isDark: colors.isDark,
                    isSelected: heroSelected
                )
                zones.heroImageRect = imgRect
                if heroSelected && !isExport {
                    let hr = drawResizeHandle(ctx: ctx, atBottomRightOf: imgRect)
                    zones.activeResizeHandle = ResizeHandleHitZone(
                        target: .heroImage(nodeID: nl.id),
                        rect: hr,
                        currentSize: imgMeta.displayWidth,
                        aspectRatio: max(0.2, min(5.0, imgMeta.aspectRatio))
                    )
                }
            }

            // Compute heights for every stacked section below title
            let hasNotes = TopicTextMeasurer.hasNotes(node)
            let hasLinks = !node.links.isEmpty
            let hasFiles = !node.attachments.isEmpty
            let hasEmails = !node.emails.isEmpty
            let hasFolders = !node.mailFolders.isEmpty
            let hasEvents = !node.calendarEvents.isEmpty
            let hasTodo = node.task != nil
            let hasTags = !node.tags.isEmpty
            let visibleProps = node.properties.filter(\.showOnTopic)
            let metrics = projectPlan.metrics(for: nl.id)
            let hasExtraTaskMeta = node.task.map { t in
                t.repeatRule != nil || t.isMilestone || !t.assignees.isEmpty || (metrics?.totalPlannedCost ?? 0) > 0 || (metrics?.isCritical ?? false) || (metrics?.isRollupParent ?? false) || (t.progress ?? 0) > 0
            } ?? false
            let showRollupStrip = (node.task == nil && (metrics?.isRollupParent == true))
            let hasProps = !visibleProps.isEmpty
            let hasFooter = hasNotes || hasLinks

            let thumbStripH: CGFloat = hasFiles ? ((node.attachments.prefix(4).map { CGFloat($0.resolvedHeight) }.max() ?? 34) + 8) : 0
            let emailsH: CGFloat = hasEmails ? CGFloat(node.emails.count) * 44 : 0
            let foldersH: CGFloat = hasFolders ? ((node.mailFolders.map { CGFloat($0.resolvedIconSize) + 20 }.max() ?? 52) + 6) : 0
            let todoH: CGFloat = hasTodo ? (((node.task?.dueDate != nil ? 46 : 30) + (hasExtraTaskMeta ? 18 : 0)) + 6) : (showRollupStrip ? 26 : 0)
            let eventsH: CGFloat = hasEvents ? CGFloat(node.calendarEvents.count) * 52 : 0
            let tagsH: CGFloat = hasTags ? 22 : 0
            let propsH: CGFloat = hasProps ? (CGFloat(visibleProps.count) * 18 + 10) : 0
            let footerH: CGFloat = hasFooter ? 19 : 0

            let totalExtrasH = thumbStripH + emailsH + foldersH + todoH + eventsH + tagsH + propsH + footerH
            let titleRowRect = CGRect(
                x: contentRect.minX,
                y: contentRect.minY,
                width: contentRect.width,
                height: max(16, contentRect.height - totalExtrasH)
            )

            var cursorX = titleRowRect.minX

            // Icons & markers (crisp vector SF Symbols)
            for iconID in node.icons.prefix(5) {
                guard let info = TopicIconCatalog.item(for: iconID) else { continue }
                let iconSize: CGFloat = 14
                let ir = CGRect(x: cursorX, y: titleRowRect.midY - iconSize / 2, width: iconSize, height: iconSize)
                let tint = NSColor(hex: info.tintHex) ?? branchColor
                VectorIconDrawer.drawVectorSFSymbol(info.symbolName, in: ir, pointSize: 12, weight: .semibold, color: tint)
                cursorX += iconSize + 3
            }

            // Title text
            let f = TopicTextMeasurer.font(for: nl.depth, style: node.style)
            let textColor = node.style?.textHex.flatMap { NSColor(hex: $0) } ?? (isRoot ? colors.rootText : colors.nodeText)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = (isRoot && cursorX == titleRowRect.minX) ? .center : .left
            paragraph.lineBreakMode = .byWordWrapping

            var attrs: [NSAttributedString.Key: Any] = [
                .font: f,
                .foregroundColor: textColor,
                .paragraphStyle: paragraph
            ]
            if node.style?.isStrikethrough == true {
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attrs[.strikethroughColor] = textColor
            }
            let textW = max(10, titleRowRect.maxX - cursorX)
            let measured = (node.title as NSString).boundingRect(
                with: CGSize(width: textW, height: titleRowRect.height + 20),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attrs
            )
            let textRect = CGRect(
                x: cursorX,
                y: titleRowRect.midY - measured.height / 2,
                width: textW,
                height: measured.height + 2
            )
            (node.title as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)

            var sectionY = titleRowRect.maxY + 4

            // 1. Resizable Attachment Thumbnail Strip (embedded = clean; linked = paperclip badge)
            if hasFiles {
                var tx = contentRect.minX
                let rowMaxH = node.attachments.prefix(4).map { CGFloat($0.resolvedHeight) }.max() ?? 34
                let visible = Array(node.attachments.prefix(4))
                for att in visible {
                    let tw = CGFloat(att.resolvedWidth)
                    let th = CGFloat(att.resolvedHeight)
                    let tr = CGRect(x: tx, y: sectionY + (rowMaxH - th) / 2, width: tw, height: th)
                    let avail = DocumentAvailabilityCache.shared.availability(for: att, packageURL: packageURL)
                    let isSelected = (selectedTopicItem == .attachment(nodeID: nl.id, attachmentID: att.id))
                    let clip = CGPath(roundedRect: tr, cornerWidth: 6, cornerHeight: 6, transform: nil)

                    ctx.saveGState()
                    ctx.addPath(clip)
                    ctx.setFillColor((colors.isDark ? NSColor(white: 0.22, alpha: 1.0) : NSColor.white).cgColor)
                    ctx.fillPath()
                    ctx.addPath(clip)
                    ctx.clip()
                    let cachedURL = avail.isAvailable ? nil : DocumentLinkResolver.cachedPreviewURL(for: att, packageURL: packageURL)
                    let thumb = AttachmentThumbnailCache.shared.thumbnail(for: att, resolvedURL: avail.url, cachedPreviewURL: cachedURL)
                    drawAspectFit(image: thumb, in: tr, alpha: (avail.isAvailable || cachedURL != nil) ? 1.0 : 0.45)
                    ctx.restoreGState()

                    ctx.addPath(clip)
                    if isSelected {
                        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
                        ctx.setLineWidth(2.4)
                    } else {
                        ctx.setStrokeColor((avail.isAvailable ? NSColor.black.withAlphaComponent(0.16) : NSColor.systemOrange).cgColor)
                        ctx.setLineWidth(avail.isAvailable ? 0.9 : 1.4)
                    }
                    ctx.strokePath()

                    // Linked files show a paperclip badge in the top-right corner; embedded files show NO paperclip
                    if att.storageMode == .linked {
                        let br: CGFloat = min(18, max(13, tw * 0.26))
                        let badgeRect = CGRect(x: tr.maxX - br + 3, y: tr.minY - 3, width: br, height: br)
                        let bp = CGPath(ellipseIn: badgeRect, transform: nil)
                        ctx.addPath(bp)
                        ctx.setFillColor((avail.isAvailable ? NSColor.systemBlue : NSColor.systemOrange).cgColor)
                        ctx.fillPath()
                        ctx.addPath(bp)
                        ctx.setStrokeColor((colors.isDark ? NSColor(white: 0.14, alpha: 1.0) : NSColor.white).cgColor)
                        ctx.setLineWidth(1.2)
                        ctx.strokePath()
                        VectorIconDrawer.drawPaperclip(ctx: ctx, in: badgeRect.insetBy(dx: br * 0.16, dy: br * 0.16), color: .white)
                    }

                    if isSelected && !isExport {
                        let hr = drawResizeHandle(ctx: ctx, atBottomRightOf: tr)
                        zones.activeResizeHandle = ResizeHandleHitZone(
                            target: .attachment(nodeID: nl.id, attachmentID: att.id),
                            rect: hr,
                            currentSize: att.resolvedWidth,
                            aspectRatio: max(0.35, min(3.0, att.aspectRatio ?? 1.0))
                        )
                    }

                    zones.attachmentThumbRects[att.id] = tr.insetBy(dx: -2, dy: -2)
                    tx += tw + 8
                }

                if node.attachments.count > 4 {
                    let extra = "+\(node.attachments.count - 4)"
                    let eAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 10, weight: .bold),
                        .foregroundColor: isRoot ? NSColor.white : NSColor.secondaryLabelColor
                    ]
                    let esz = (extra as NSString).size(withAttributes: eAttrs)
                    let er = CGRect(x: tx, y: sectionY + (rowMaxH - 20) / 2, width: max(22, esz.width + 8), height: 20)
                    let ep = CGPath(roundedRect: er, cornerWidth: 10, cornerHeight: 10, transform: nil)
                    ctx.addPath(ep)
                    ctx.setFillColor((isRoot ? NSColor.white.withAlphaComponent(0.24) : NSColor.black.withAlphaComponent(0.08)).cgColor)
                    ctx.fillPath()
                    (extra as NSString).draw(at: CGPoint(x: er.midX - esz.width / 2, y: er.midY - esz.height / 2), withAttributes: eAttrs)
                    zones.overflowFilesRect = er.insetBy(dx: -2, dy: -2)
                }
                sectionY += rowMaxH + 8
            }

            // 2. Embedded Email Cards (bigger 28x28pt envelope icon — >250% larger!)
            for email in node.emails {
                let er = CGRect(x: contentRect.minX, y: sectionY, width: contentRect.width, height: 38)
                let isSelected = (selectedTopicItem == .email(nodeID: nl.id, emailID: email.id))
                let ep = CGPath(roundedRect: er, cornerWidth: 7, cornerHeight: 7, transform: nil)
                ctx.addPath(ep)
                let emailFill = isRoot
                    ? NSColor.white.withAlphaComponent(0.18)
                    : (colors.isDark ? hexColor("#1E223B", fallback: .windowBackgroundColor) : hexColor("#EEF2FF", fallback: .controlBackgroundColor))
                let emailStroke: NSColor = isSelected
                    ? .controlAccentColor
                    : (isRoot ? NSColor.white.withAlphaComponent(0.4) : (colors.isDark ? hexColor("#434B78", fallback: .separatorColor) : hexColor("#C7D2FE", fallback: .separatorColor)))
                ctx.setFillColor(emailFill.cgColor)
                ctx.fillPath()
                ctx.addPath(ep)
                ctx.setStrokeColor(emailStroke.cgColor)
                ctx.setLineWidth(isSelected ? 2.2 : 1.0)
                ctx.strokePath()

                let iconRect = CGRect(x: er.minX + 7, y: er.midY - 12, width: 28, height: 24)
                VectorIconDrawer.drawEnvelope(ctx: ctx, in: iconRect, color: isRoot ? .white : .systemIndigo)

                let textX = iconRect.maxX + 8
                let maxTW = max(20, er.maxX - textX - 8)
                let titlePara = NSMutableParagraphStyle()
                titlePara.lineBreakMode = .byTruncatingTail
                let emailTitleColor: NSColor = isRoot
                    ? .white
                    : (colors.isDark ? hexColor("#E8ECFF", fallback: .labelColor) : hexColor("#1E1B4B", fallback: .labelColor))
                let tAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                    .foregroundColor: emailTitleColor,
                    .paragraphStyle: titlePara
                ]
                (email.subject as NSString).draw(in: CGRect(x: textX, y: er.minY + 6, width: maxTW, height: 14), withAttributes: tAttrs)

                var metaParts: [String] = []
                if !email.fromName.isEmpty { metaParts.append(email.fromName) }
                if let d = email.date { metaParts.append(dueDateFormatter.string(from: d)) }
                let metaText = metaParts.joined(separator: " · ")
                let emailMetaColor: NSColor = isRoot
                    ? NSColor.white.withAlphaComponent(0.8)
                    : (colors.isDark ? hexColor("#A5B4FC", fallback: .secondaryLabelColor) : hexColor("#4F46E5", fallback: .secondaryLabelColor))
                let mAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 9.5, weight: .regular),
                    .foregroundColor: emailMetaColor,
                    .paragraphStyle: titlePara
                ]
                (metaText as NSString).draw(in: CGRect(x: textX, y: er.minY + 21, width: maxTW, height: 12), withAttributes: mAttrs)

                zones.emailRects[email.id] = er
                sectionY += 44
            }

            // 3. Embedded Mail Folders (horizontal row: resizable folder icon + folder name label)
            if hasFolders {
                var fx = contentRect.minX
                let maxFolderH = node.mailFolders.map { CGFloat($0.resolvedIconSize) + 20 }.max() ?? 52
                for folder in node.mailFolders {
                    let iconSz = CGFloat(folder.resolvedIconSize)
                    let labelAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 10, weight: .medium),
                        .foregroundColor: isRoot ? NSColor.white : colors.nodeText
                    ]
                    let nameW = min(110, ceil((folder.name as NSString).size(withAttributes: labelAttrs).width) + 10)
                    let tileW = max(iconSz + 14, nameW)
                    let tileH = iconSz + 20
                    let fr = CGRect(x: fx, y: sectionY, width: tileW, height: tileH)
                    let isSelected = (selectedTopicItem == .mailFolder(nodeID: nl.id, folderID: folder.id))

                    if isSelected {
                        let selPath = CGPath(roundedRect: fr, cornerWidth: 6, cornerHeight: 6, transform: nil)
                        ctx.addPath(selPath)
                        ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.10).cgColor)
                        ctx.fillPath()
                        ctx.addPath(selPath)
                        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
                        ctx.setLineWidth(2.0)
                        ctx.strokePath()
                    }

                    let iconRect = CGRect(x: fr.midX - iconSz / 2, y: fr.minY + 2, width: iconSz, height: iconSz)
                    let tint: NSColor = isRoot ? .white : (folder.isLabel ? .systemTeal : .systemBlue)
                    VectorIconDrawer.drawFolder(ctx: ctx, in: iconRect, color: tint, isTag: folder.isLabel)

                    let lPara = NSMutableParagraphStyle()
                    lPara.alignment = .center
                    lPara.lineBreakMode = .byTruncatingTail
                    var centeredAttrs = labelAttrs
                    centeredAttrs[.paragraphStyle] = lPara
                    (folder.name as NSString).draw(
                        in: CGRect(x: fr.minX + 3, y: iconRect.maxY + 2, width: fr.width - 6, height: 14),
                        withAttributes: centeredAttrs
                    )

                    if isSelected && !isExport {
                        let hr = drawResizeHandle(ctx: ctx, atBottomRightOf: fr)
                        zones.activeResizeHandle = ResizeHandleHitZone(
                            target: .mailFolder(nodeID: nl.id, folderID: folder.id),
                            rect: hr,
                            currentSize: folder.resolvedIconSize,
                            aspectRatio: 1.0
                        )
                    }

                    zones.folderRects[folder.id] = fr
                    fx += tileW + 8
                }
                sectionY += maxFolderH + 6
            }

            // 4. Cream To-Do Card (checkbox or milestone diamond + headline + deadline + optional Phase L3 meta/progress)
            if let task = node.task {
                let cardH: CGFloat = (task.dueDate != nil ? 46 : 30) + (hasExtraTaskMeta ? 18 : 0)
                let tr = CGRect(x: contentRect.minX, y: sectionY, width: contentRect.width, height: cardH)
                let isSelected = (selectedTopicItem == .todo(nodeID: nl.id))
                let tp = CGPath(roundedRect: tr, cornerWidth: 7, cornerHeight: 7, transform: nil)
                ctx.addPath(tp)
                let todoFillHex = colors.isDark
                    ? (task.isMilestone ? "#3B2E12" : "#2D2719")
                    : (task.isMilestone ? "#FEF3C7" : "#FBF3DC")
                ctx.setFillColor(hexColor(todoFillHex, fallback: .controlBackgroundColor).cgColor)
                ctx.fillPath()
                ctx.addPath(tp)
                let strokeHex = colors.isDark
                    ? (task.isMilestone ? "#D97706" : "#6E5E3D")
                    : (task.isMilestone ? "#D97706" : "#DECFA8")
                let strokeCol: NSColor = isSelected ? .controlAccentColor : hexColor(strokeHex, fallback: .separatorColor)
                ctx.setStrokeColor(strokeCol.cgColor)
                ctx.setLineWidth(isSelected ? 2.2 : 1.1)
                ctx.strokePath()

                let cbSize: CGFloat = 15
                let cbRect = CGRect(x: tr.minX + 8, y: tr.minY + ((task.dueDate != nil || hasExtraTaskMeta) ? 8 : (cardH - cbSize) / 2), width: cbSize, height: cbSize)
                if task.isMilestone {
                    // Gold/green diamond for Milestone (still clickable to toggle done)
                    let dm = CGMutablePath()
                    dm.move(to: CGPoint(x: cbRect.midX, y: cbRect.minY))
                    dm.addLine(to: CGPoint(x: cbRect.maxX, y: cbRect.midY))
                    dm.addLine(to: CGPoint(x: cbRect.midX, y: cbRect.maxY))
                    dm.addLine(to: CGPoint(x: cbRect.minX, y: cbRect.midY))
                    dm.closeSubpath()
                    ctx.addPath(dm)
                    ctx.setFillColor(hexColor(task.isDone ? "#16A34A" : "#D97706", fallback: task.isDone ? .systemGreen : .systemOrange).cgColor)
                    ctx.fillPath()
                } else {
                    drawTaskCheckbox(
                        ctx: ctx,
                        task: task,
                        in: cbRect,
                        accent: hexColor(colors.isDark ? "#D4AF5A" : "#8A6D2F", fallback: .systemOrange),
                        isRoot: false
                    )
                }
                zones.taskCheckboxRect = cbRect.insetBy(dx: -4, dy: -4)

                let textX = cbRect.maxX + 7
                let syncSpace: CGFloat = (task.pilotMailTodoID?.isEmpty == false) ? 18 : 6
                let maxTW = max(20, tr.maxX - textX - syncSpace)
                let headline = task.pilotMailTodoTitle.flatMap { $0.isEmpty ? nil : $0 } ?? node.title
                let para = NSMutableParagraphStyle()
                para.alignment = .left
                para.lineBreakMode = .byTruncatingTail
                let titleHex = colors.isDark
                    ? (task.isDone ? "#9D927B" : "#F5EBD4")
                    : (task.isDone ? "#7A705A" : "#262015")
                let hAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                    .foregroundColor: hexColor(titleHex, fallback: .labelColor),
                    .paragraphStyle: para,
                    .strikethroughStyle: task.isDone ? NSUnderlineStyle.single.rawValue : 0
                ]
                (headline as NSString).draw(in: CGRect(x: textX, y: cbRect.minY, width: maxTW, height: 15), withAttributes: hAttrs)

                if task.pilotMailTodoID?.isEmpty == false {
                    VectorIconDrawer.drawSync(ctx: ctx, in: CGRect(x: tr.maxX - 18, y: cbRect.minY + 1, width: 12, height: 12), color: .systemIndigo)
                }

                if let due = task.dueDate {
                    let isOverdue = !task.isDone && due < Date()
                    let comps = Calendar.current.dateComponents([.hour, .minute], from: due)
                    let hasTime = (comps.hour ?? 0) != 0 || (comps.minute ?? 0) != 0
                    let dueStr = hasTime ? dueDateTimeFormatter.string(from: due) : dueDateFormatter.string(from: due)
                    let dAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 10, weight: isOverdue ? .semibold : .regular),
                        .foregroundColor: isOverdue ? NSColor.systemRed : hexColor(colors.isDark ? "#C6B692" : "#6B5B3E", fallback: .secondaryLabelColor),
                        .paragraphStyle: para
                    ]
                    (dueStr as NSString).draw(in: CGRect(x: textX, y: cbRect.maxY + 3, width: max(20, tr.maxX - textX - 8), height: 14), withAttributes: dAttrs)
                }

                if hasExtraTaskMeta {
                    let metaY = tr.maxY - 16
                    var parts: [String] = []
                    if let rule = task.repeatRule { parts.append("↻ \(rule.summary)") }
                    if task.isMilestone { parts.append("Milestone") }
                    if let m = metrics, m.isCritical && map.projectSettings.highlightCriticalPath { parts.append("Critical") }
                    if !task.assignees.isEmpty { parts.append(task.assignees.joined(separator: ", ")) }
                    if let m = metrics, m.totalPlannedCost > 0 {
                        parts.append(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol))
                    }
                    let metaText = parts.joined(separator: " · ")
                    let mColor: NSColor = (metrics?.isOverBudget == true)
                        ? .systemRed
                        : hexColor(colors.isDark ? "#C6B692" : "#5C4E32", fallback: .secondaryLabelColor)
                    let mAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 9.2, weight: .medium),
                        .foregroundColor: mColor,
                        .paragraphStyle: para
                    ]
                    (metaText as NSString).draw(in: CGRect(x: tr.minX + 8, y: metaY, width: max(20, tr.width - 56), height: 12), withAttributes: mAttrs)

                    // Thin progress bar on bottom-right of metadata row
                    let barW: CGFloat = 40
                    let barRect = CGRect(x: tr.maxX - barW - 8, y: metaY + 3, width: barW, height: 5)
                    let bgP = CGPath(roundedRect: barRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
                    ctx.addPath(bgP)
                    ctx.setFillColor((colors.isDark ? NSColor.white.withAlphaComponent(0.18) : NSColor.black.withAlphaComponent(0.12)).cgColor)
                    ctx.fillPath()
                    let pct = CGFloat(max(0, min(100, metrics?.effectiveProgress ?? Double(task.progress ?? 0))) / 100.0)
                    if pct > 0.01 {
                        let fillRect = CGRect(x: barRect.minX, y: barRect.minY, width: max(4, barRect.width * pct), height: barRect.height)
                        let fp = CGPath(roundedRect: fillRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
                        ctx.addPath(fp)
                        ctx.setFillColor((task.isDone ? NSColor.systemGreen : hexColor("#D97706", fallback: .systemOrange)).cgColor)
                        ctx.fillPath()
                    }
                }

                zones.todoCardRect = tr
                sectionY += cardH + 6
            } else if showRollupStrip, let m = metrics {
                // Compact roll-up progress strip on parent topics with subtask trees
                let rr = CGRect(x: contentRect.minX, y: sectionY + 1, width: contentRect.width, height: 20)
                let rp = CGPath(roundedRect: rr, cornerWidth: 5, cornerHeight: 5, transform: nil)
                ctx.addPath(rp)
                ctx.setFillColor((isRoot ? NSColor.white.withAlphaComponent(0.16) : (colors.isDark ? NSColor.white.withAlphaComponent(0.08) : NSColor.black.withAlphaComponent(0.05))).cgColor)
                ctx.fillPath()

                let pct = Int(m.effectiveProgress.rounded())
                var parts = ["\(m.completedChildTaskCount)/\(m.childTaskCount) done · \(pct)%"]
                if m.totalPlannedCost > 0 {
                    parts.append(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol))
                }
                let text = parts.joined(separator: " · ")
                let rAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold),
                    .foregroundColor: m.isOverBudget ? NSColor.systemRed : (isRoot ? NSColor.white : NSColor.secondaryLabelColor)
                ]
                (text as NSString).draw(in: CGRect(x: rr.minX + 6, y: rr.minY + 4, width: max(20, rr.width - 54), height: 13), withAttributes: rAttrs)

                let barW: CGFloat = 38
                let barRect = CGRect(x: rr.maxX - barW - 6, y: rr.midY - 2.5, width: barW, height: 5)
                ctx.addPath(CGPath(roundedRect: barRect, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
                ctx.setFillColor((isRoot ? NSColor.white.withAlphaComponent(0.25) : NSColor.black.withAlphaComponent(0.12)).cgColor)
                ctx.fillPath()
                let frac = CGFloat(max(0, min(100, m.effectiveProgress)) / 100.0)
                if frac > 0.01 {
                    let fr = CGRect(x: barRect.minX, y: barRect.minY, width: max(4, barRect.width * frac), height: barRect.height)
                    ctx.addPath(CGPath(roundedRect: fr, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
                    ctx.setFillColor((m.effectiveIsDone ? NSColor.systemGreen : branchColor).cgColor)
                    ctx.fillPath()
                }
                sectionY += 26
            }

            // 5. Distinct Calendar Event Cards (icon left + title + date/time next line, left-aligned)
            for ev in node.calendarEvents {
                let cr = CGRect(x: contentRect.minX, y: sectionY, width: contentRect.width, height: 46)
                let isSelected = (selectedTopicItem == .calendarEvent(nodeID: nl.id, eventID: ev.id))
                let cp = CGPath(roundedRect: cr, cornerWidth: 7, cornerHeight: 7, transform: nil)
                ctx.addPath(cp)
                let calFillHex = colors.isDark ? "#23253A" : "#EEF0FB"
                let calStrokeHex = colors.isDark ? "#4D5380" : "#CBD0EC"
                ctx.setFillColor(hexColor(calFillHex, fallback: .controlBackgroundColor).cgColor)
                ctx.fillPath()
                ctx.addPath(cp)
                ctx.setStrokeColor((isSelected ? NSColor.controlAccentColor : hexColor(calStrokeHex, fallback: .separatorColor)).cgColor)
                ctx.setLineWidth(isSelected ? 2.2 : 1.1)
                ctx.strokePath()

                let iconRect = CGRect(x: cr.minX + 7, y: cr.midY - 14, width: 28, height: 28)
                VectorIconDrawer.drawCalendar(ctx: ctx, in: iconRect, color: .systemPurple, isRepeating: ev.linkWholeSeries)

                let textX = iconRect.maxX + 8
                let maxTW = max(20, cr.maxX - textX - 8)
                let para = NSMutableParagraphStyle()
                para.alignment = .left
                para.lineBreakMode = .byTruncatingTail
                let tAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 11.5, weight: .semibold),
                    .foregroundColor: hexColor(colors.isDark ? "#ECEEFE" : "#1C1F33", fallback: .labelColor),
                    .paragraphStyle: para
                ]
                (ev.title as NSString).draw(in: CGRect(x: textX, y: cr.minY + 7, width: maxTW, height: 15), withAttributes: tAttrs)

                let datePart = dueDateFormatter.string(from: ev.start)
                let timePart: String
                if ev.allDay {
                    timePart = "All Day"
                } else {
                    timePart = "\(eventTimeFormatter.string(from: ev.start)) – \(eventTimeFormatter.string(from: ev.end))"
                }
                let fullWhen = "\(datePart) · \(timePart)\(ev.linkWholeSeries ? " · Series" : "")"
                let wAttrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 10, weight: .regular),
                    .foregroundColor: hexColor(colors.isDark ? "#B0B5E0" : "#4C4E78", fallback: .secondaryLabelColor),
                    .paragraphStyle: para
                ]
                (fullWhen as NSString).draw(in: CGRect(x: textX, y: cr.minY + 25, width: maxTW, height: 14), withAttributes: wAttrs)

                zones.calendarRects[ev.id] = cr
                sectionY += 52
            }

            // 5b. Tag pills (#tag / @person)
            if hasTags {
                var tx = contentRect.minX
                let tagFont = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
                for tag in node.tags {
                    let isPerson = tag.hasPrefix("@")
                    let fg = isPerson ? NSColor.systemBlue : NSColor.systemTeal
                    let tAttrs: [NSAttributedString.Key: Any] = [
                        .font: tagFont,
                        .foregroundColor: isRoot ? NSColor.white : fg
                    ]
                    let sz = (tag as NSString).size(withAttributes: tAttrs)
                    let pillW = sz.width + 12
                    if tx + pillW > contentRect.maxX + 4 { break }
                    let pr = CGRect(x: tx, y: sectionY + 2, width: pillW, height: 16)
                    let pp = CGPath(roundedRect: pr, cornerWidth: 8, cornerHeight: 8, transform: nil)
                    ctx.addPath(pp)
                    ctx.setFillColor((isRoot ? NSColor.white.withAlphaComponent(0.24) : fg.withAlphaComponent(0.16)).cgColor)
                    ctx.fillPath()
                    (tag as NSString).draw(at: CGPoint(x: pr.minX + 6, y: pr.midY - sz.height / 2), withAttributes: tAttrs)
                    tx += pillW + 4
                }
                sectionY += 22
            }

            // 5c. Custom Properties mini-table (4.4, 4.5, 4.6)
            if hasProps {
                let boxH = CGFloat(visibleProps.count) * 18 + 4
                let boxRect = CGRect(x: contentRect.minX, y: sectionY + 2, width: contentRect.width, height: boxH)
                let boxPath = CGPath(roundedRect: boxRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
                ctx.addPath(boxPath)
                let boxFill: NSColor = isRoot
                    ? NSColor.white.withAlphaComponent(0.14)
                    : (colors.isDark ? NSColor.white.withAlphaComponent(0.06) : NSColor.black.withAlphaComponent(0.04))
                ctx.setFillColor(boxFill.cgColor)
                ctx.fillPath()
                ctx.addPath(boxPath)
                let boxStroke: NSColor = isRoot
                    ? NSColor.white.withAlphaComponent(0.24)
                    : (colors.isDark ? NSColor.white.withAlphaComponent(0.12) : NSColor.black.withAlphaComponent(0.08))
                ctx.setStrokeColor(boxStroke.cgColor)
                ctx.setLineWidth(0.8)
                ctx.strokePath()

                let nameFont = NSFont.systemFont(ofSize: 10, weight: .medium)
                let valFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
                let badgeFont = NSFont.systemFont(ofSize: 8.5, weight: .bold)

                for (pi, prop) in visibleProps.enumerated() {
                    let rowY = boxRect.minY + 2 + CGFloat(pi) * 18
                    if pi > 0 {
                        ctx.setStrokeColor(boxStroke.cgColor)
                        ctx.setLineWidth(0.5)
                        ctx.beginPath()
                        ctx.move(to: CGPoint(x: boxRect.minX + 6, y: rowY))
                        ctx.addLine(to: CGPoint(x: boxRect.maxX - 6, y: rowY))
                        ctx.strokePath()
                    }
                    let evalRes = evaluation.result(nodeID: nl.id, propertyID: prop.id)
                    let displayVal = evalRes?.displayText ?? prop.value
                    let isError = evalRes?.isError ?? false
                    let isRollup = prop.rollupOp != .none
                    let isFormula = !isRollup && (prop.type == .formula || (prop.formula?.isEmpty == false) || prop.value.hasPrefix("="))

                    var leftX = boxRect.minX + 7
                    if isRollup || isFormula {
                        let badgeText = isRollup ? prop.rollupOp.shortLabel : "fx"
                        let bColor: NSColor = isRoot ? NSColor.white.withAlphaComponent(0.9) : (isRollup ? .systemIndigo : .systemTeal)
                        let bAttrs: [NSAttributedString.Key: Any] = [.font: badgeFont, .foregroundColor: bColor]
                        let bsz = (badgeText as NSString).size(withAttributes: bAttrs)
                        (badgeText as NSString).draw(at: CGPoint(x: leftX, y: rowY + (18 - bsz.height) / 2), withAttributes: bAttrs)
                        leftX += bsz.width + 5
                    }

                    let vColor: NSColor = isError ? .systemRed : (isRoot ? .white : colors.nodeText)
                    let vAttrs: [NSAttributedString.Key: Any] = [.font: valFont, .foregroundColor: vColor]
                    let vsz = (displayVal as NSString).size(withAttributes: vAttrs)
                    let maxValW = min(vsz.width, boxRect.width * 0.56)
                    let vPara = NSMutableParagraphStyle()
                    vPara.alignment = .right
                    vPara.lineBreakMode = .byTruncatingTail
                    var vDrawAttrs = vAttrs
                    vDrawAttrs[.paragraphStyle] = vPara
                    (displayVal as NSString).draw(
                        in: CGRect(x: boxRect.maxX - 7 - maxValW, y: rowY + (18 - vsz.height) / 2, width: maxValW, height: 15),
                        withAttributes: vDrawAttrs
                    )

                    let nColor: NSColor = isRoot ? NSColor.white.withAlphaComponent(0.84) : NSColor.secondaryLabelColor
                    let nPara = NSMutableParagraphStyle()
                    nPara.lineBreakMode = .byTruncatingTail
                    let nAttrs: [NSAttributedString.Key: Any] = [.font: nameFont, .foregroundColor: nColor, .paragraphStyle: nPara]
                    let maxNameW = max(16, (boxRect.maxX - 14 - maxValW) - leftX)
                    (prop.name as NSString).draw(
                        in: CGRect(x: leftX, y: rowY + 3, width: maxNameW, height: 14),
                        withAttributes: nAttrs
                    )
                }
                sectionY += propsH
            }

            // 6. Compact Footer badges (notes & web/topic links only — crisp vector icons)
            if hasFooter {
                let fy = contentRect.maxY - 16
                var fx = contentRect.minX

                if hasNotes {
                    let nr = CGRect(x: fx, y: fy, width: 15, height: 15)
                    let tint = isRoot ? NSColor.white.withAlphaComponent(0.85) : NSColor.secondaryLabelColor
                    VectorIconDrawer.drawNotes(ctx: ctx, in: nr.insetBy(dx: 0.5, dy: 0.5), color: tint)
                    zones.notesBadgeRect = nr.insetBy(dx: -3, dy: -3)
                    fx += 19
                }

                if hasLinks {
                    let lr = CGRect(x: fx, y: fy, width: 15, height: 15)
                    let tint = isRoot ? NSColor.white.withAlphaComponent(0.9) : NSColor.controlAccentColor
                    VectorIconDrawer.drawLink(ctx: ctx, in: lr.insetBy(dx: 0.5, dy: 0.5), color: tint)
                    zones.linksBadgeRect = lr.insetBy(dx: -3, dy: -3)
                }
            }
            ctx.restoreGState()
        }

        // Bubble horizontal width resize hit strips & subtle visual grabbers
        if !isExport {
            let edgeH = max(12, rect.height - 8)
            zones.leftEdgeResizeRect = CGRect(x: rect.minX - 6, y: rect.minY + 4, width: 12, height: edgeH)
            zones.rightEdgeResizeRect = CGRect(x: rect.maxX - 6, y: rect.minY + 4, width: 12, height: edgeH)

            if selected && isPrimary && selectedTopicItem == nil {
                let pillW: CGFloat = 5
                let pillH: CGFloat = min(18, max(10, rect.height - 14))
                let edges = [rect.minX - pillW / 2, rect.maxX - pillW / 2]
                for ex in edges {
                    let pillRect = CGRect(x: ex, y: rect.midY - pillH / 2, width: pillW, height: pillH)
                    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillW / 2, cornerHeight: pillW / 2, transform: nil)
                    ctx.addPath(pillPath)
                    ctx.setFillColor(NSColor.controlAccentColor.cgColor)
                    ctx.fillPath()
                    ctx.addPath(pillPath)
                    ctx.setStrokeColor(NSColor.white.cgColor)
                    ctx.setLineWidth(1.0)
                    ctx.strokePath()
                }
            }
        }

        // Collapse / Expand badge (hidden during export)
        if !isExport, let badge = nl.collapseBadgeRect {
            let shouldShow = nl.isCollapsed || isHovered || selected || isBadgeHovered
            if shouldShow {
                let br = badge.cgRect
                let bp = CGPath(roundedRect: br, cornerWidth: br.height / 2, cornerHeight: br.height / 2, transform: nil)
                ctx.addPath(bp)
                if nl.isCollapsed {
                    ctx.setFillColor(branchColor.cgColor)
                    ctx.fillPath()
                    let label = "\(nl.hiddenDescendantCount)"
                    let bAttrs: [NSAttributedString.Key: Any] = [
                        .font: NSFont.systemFont(ofSize: 10.5, weight: .bold),
                        .foregroundColor: NSColor.white
                    ]
                    let sz = (label as NSString).size(withAttributes: bAttrs)
                    (label as NSString).draw(at: CGPoint(x: br.midX - sz.width / 2, y: br.midY - sz.height / 2), withAttributes: bAttrs)
                } else {
                    ctx.setFillColor((colors.isDark ? NSColor(white: 0.22, alpha: 1.0) : NSColor.white).cgColor)
                    ctx.fillPath()
                    ctx.addPath(bp)
                    ctx.setStrokeColor(branchColor.cgColor)
                    ctx.setLineWidth(1.3)
                    ctx.strokePath()
                    ctx.setStrokeColor(branchColor.cgColor)
                    ctx.setLineWidth(1.6)
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: br.midX - 4, y: br.midY))
                    ctx.addLine(to: CGPoint(x: br.midX + 4, y: br.midY))
                    ctx.strokePath()
                }
            }
        }

        return zones
    }

    private static func drawTaskCheckbox(ctx: CGContext, task: TaskInfo, in rect: CGRect, accent: NSColor, isRoot: Bool) {
        let color = isRoot ? NSColor.white : accent
        let circle = CGPath(ellipseIn: rect, transform: nil)
        if task.isDone {
            ctx.addPath(circle)
            ctx.setFillColor(NSColor.systemGreen.cgColor)
            ctx.fillPath()
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.8)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.beginPath()
            ctx.move(to: CGPoint(x: rect.minX + 3.5, y: rect.midY + 0.2))
            ctx.addLine(to: CGPoint(x: rect.midX - 0.5, y: rect.maxY - 3.5))
            ctx.addLine(to: CGPoint(x: rect.maxX - 3.2, y: rect.minY + 3.8))
            ctx.strokePath()
        } else if let progress = task.progress, progress > 0 && progress < 100 {
            ctx.addPath(circle)
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(1.4)
            ctx.strokePath()
            let r = rect.width / 2 - 1.5
            let start = -CGFloat.pi / 2
            let end = start + (CGFloat(progress) / 100.0) * CGFloat.pi * 2
            ctx.beginPath()
            ctx.move(to: CGPoint(x: rect.midX, y: rect.midY))
            ctx.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: r, startAngle: start, endAngle: end, clockwise: false)
            ctx.closePath()
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
        } else {
            ctx.addPath(circle)
            ctx.setStrokeColor(color.withAlphaComponent(0.85).cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
        }
    }

    private static func drawAspectFit(image: NSImage, in rect: CGRect, alpha: CGFloat) {
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0 else {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
            return
        }
        let scale = min(rect.width / imgSize.width, rect.height / imgSize.height)
        let drawW = imgSize.width * scale
        let drawH = imgSize.height * scale
        let dest = CGRect(
            x: rect.midX - drawW / 2,
            y: rect.midY - drawH / 2,
            width: drawW,
            height: drawH
        )
        image.draw(in: dest, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
    }

    @discardableResult
    private static func drawResizeHandle(ctx: CGContext, atBottomRightOf rect: CGRect) -> CGRect {
        let size: CGFloat = 11
        let hr = CGRect(x: rect.maxX - size / 2 - 1, y: rect.maxY - size / 2 - 1, width: size, height: size)
        let hp = CGPath(roundedRect: hr, cornerWidth: 3, cornerHeight: 3, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.addPath(hp)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.addPath(hp)
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.8)
        ctx.strokePath()

        // Classic diagonal resize grip lines inside bottom-right handle
        ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(1.1)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: hr.minX + 3.2, y: hr.maxY - 2.6))
        ctx.addLine(to: CGPoint(x: hr.maxX - 2.6, y: hr.minY + 3.2))
        ctx.move(to: CGPoint(x: hr.minX + 6.0, y: hr.maxY - 2.6))
        ctx.addLine(to: CGPoint(x: hr.maxX - 2.6, y: hr.minY + 6.0))
        ctx.strokePath()
        return hr
    }

    private static func drawImageThumbnail(ctx: CGContext, fileName: String, packageURL: URL?, in rect: CGRect, isDark: Bool, isSelected: Bool) {
        let clip = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        if let img = cachedImage(fileName: fileName, packageURL: packageURL) {
            img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: nil)
        } else {
            ctx.setFillColor((isDark ? NSColor(white: 0.25, alpha: 1.0) : NSColor(white: 0.9, alpha: 1.0)).cgColor)
            ctx.fill(rect)
        }
        ctx.restoreGState()
        ctx.addPath(clip)
        if isSelected {
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(2.6)
        } else {
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.1).cgColor)
            ctx.setLineWidth(0.75)
        }
        ctx.strokePath()
    }

    // MARK: - Relationship Arrows

    private static func drawRelationship(ctx: CGContext, rl: RelationshipLayout, isSelected: Bool, isDark: Bool) {
        let color = rl.colorHex.flatMap { NSColor(hex: $0) } ?? NSColor.systemCoralCompatible
        let start = rl.start.cgPoint
        let end = rl.end.cgPoint
        let ctrl = rl.control.cgPoint

        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        if isSelected {
            ctx.beginPath()
            ctx.move(to: start)
            ctx.addQuadCurve(to: end, control: ctrl)
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(7.0)
            ctx.strokePath()
        }

        ctx.beginPath()
        ctx.move(to: start)
        ctx.addQuadCurve(to: end, control: ctrl)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(isSelected ? 2.4 : 1.9)
        if rl.isDashed {
            ctx.setLineDash(phase: 0, lengths: [6, 4])
        }
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])

        // Arrow heads
        if rl.arrowStyle == .end || rl.arrowStyle == .both {
            drawArrowHead(ctx: ctx, tip: end, from: ctrl, color: color)
        }
        if rl.arrowStyle == .both {
            drawArrowHead(ctx: ctx, tip: start, from: ctrl, color: color)
        }

        // Midpoint label pill
        if let label = rl.label, !label.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                .foregroundColor: NSColor.white
            ]
            let sz = (label as NSString).size(withAttributes: attrs)
            let mid = rl.midpoint.cgPoint
            let pill = CGRect(x: mid.x - sz.width / 2 - 7, y: mid.y - 9.5, width: sz.width + 14, height: 19)
            let pp = CGPath(roundedRect: pill, cornerWidth: 9.5, cornerHeight: 9.5, transform: nil)
            ctx.addPath(pp)
            ctx.setFillColor((isSelected ? NSColor.controlAccentColor : color).cgColor)
            ctx.fillPath()
            (label as NSString).draw(at: CGPoint(x: pill.minX + 7, y: pill.midY - sz.height / 2), withAttributes: attrs)
        }

        // MindManager-style 3 draggable angle handles when selected (root, midpoint, tip)
        if isSelected {
            let handlePts: [(CGPoint, Bool)] = [
                (start, false),
                (rl.midpoint.cgPoint, true),
                (end, false)
            ]
            // Subtle guide lines from start/end to Bezier control point
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.32).cgColor)
            ctx.setLineWidth(1.0)
            ctx.setLineDash(phase: 0, lengths: [3, 3])
            ctx.beginPath()
            ctx.move(to: start)
            ctx.addLine(to: ctrl)
            ctx.addLine(to: end)
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])

            for (pt, isMid) in handlePts {
                let r: CGFloat = isMid ? 6.0 : 5.5
                let hr = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                if isMid && (rl.label == nil || rl.label?.isEmpty == true) {
                    let hp = CGPath(ellipseIn: hr, transform: nil)
                    ctx.addPath(hp)
                    ctx.setFillColor(NSColor.controlAccentColor.cgColor)
                    ctx.fillPath()
                    ctx.addPath(hp)
                    ctx.setStrokeColor(NSColor.white.cgColor)
                    ctx.setLineWidth(2.0)
                    ctx.strokePath()
                } else if isMid {
                    // Place small crisp handle dot right on top edge of label pill
                    let dotR: CGFloat = 5.0
                    let dr = CGRect(x: pt.x - dotR, y: pt.y - 16 - dotR, width: dotR * 2, height: dotR * 2)
                    let hp = CGPath(ellipseIn: dr, transform: nil)
                    ctx.addPath(hp)
                    ctx.setFillColor(NSColor.controlAccentColor.cgColor)
                    ctx.fillPath()
                    ctx.addPath(hp)
                    ctx.setStrokeColor(NSColor.white.cgColor)
                    ctx.setLineWidth(1.8)
                    ctx.strokePath()
                } else {
                    let hp = CGPath(ellipseIn: hr, transform: nil)
                    ctx.addPath(hp)
                    ctx.setFillColor(NSColor.white.cgColor)
                    ctx.fillPath()
                    ctx.addPath(hp)
                    ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
                    ctx.setLineWidth(2.2)
                    ctx.strokePath()
                }
            }
        }
        ctx.restoreGState()
    }

    static func drawArrowHead(ctx: CGContext, tip: CGPoint, from: CGPoint, color: NSColor) {
        let angle = atan2(tip.y - from.y, tip.x - from.x)
        let len: CGFloat = 10
        let spread: CGFloat = 0.45
        let p1 = CGPoint(x: tip.x - len * cos(angle - spread), y: tip.y - len * sin(angle - spread))
        let p2 = CGPoint(x: tip.x - len * cos(angle + spread), y: tip.y - len * sin(angle + spread))
        ctx.beginPath()
        ctx.move(to: tip)
        ctx.addLine(to: p1)
        ctx.addLine(to: p2)
        ctx.closePath()
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
    }

    // MARK: - PDF & PNG Export

    static func exportPDF(
        map: MindMapData,
        layout: MapLayoutResult,
        theme: MapTheme,
        packageURL: URL?,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty,
        to url: URL
    ) throws {
        let pad: CGFloat = 48
        let b = layout.orderedNodes.isEmpty ? Rect2D(x: -100, y: -100, width: 200, height: 200) : layout.bounds
        var mediaBox = CGRect(x: 0, y: 0, width: CGFloat(b.width) + pad * 2, height: CGFloat(b.height) + pad * 2)

        guard let pdfCtx = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else {
            throw MapPackageError.fileWriteFailed("Could not create PDF context.")
        }
        let colors = ResolvedThemeColors.resolve(theme: theme, systemIsDark: theme.isDarkAppearance)
        pdfCtx.beginPDFPage(nil)
        pdfCtx.setFillColor(colors.canvasBg.cgColor)
        pdfCtx.fill(mediaBox)

        // Flip to match AppKit isFlipped=true coordinates
        pdfCtx.translateBy(x: 0, y: mediaBox.height)
        pdfCtx.scaleBy(x: 1, y: -1)
        pdfCtx.translateBy(x: pad - CGFloat(b.minX), y: pad - CGFloat(b.minY))

        let nsCtx = NSGraphicsContext(cgContext: pdfCtx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        draw(ctx: pdfCtx, map: map, layout: layout, colors: colors, packageURL: packageURL, evaluation: evaluation, smartRules: smartRules, projectPlan: projectPlan, isExport: true)
        NSGraphicsContext.restoreGraphicsState()

        pdfCtx.endPDFPage()
        pdfCtx.closePDF()
    }

    static func exportPNG(
        map: MindMapData,
        layout: MapLayoutResult,
        theme: MapTheme,
        packageURL: URL?,
        scale: CGFloat = 2.0,
        transparentBackground: Bool = false,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty,
        to url: URL
    ) throws {
        let pad: CGFloat = 48
        let b = layout.orderedNodes.isEmpty ? Rect2D(x: -100, y: -100, width: 200, height: 200) : layout.bounds
        let logicalW = max(100, CGFloat(b.width) + pad * 2)
        let logicalH = max(100, CGFloat(b.height) + pad * 2)
        let pixelW = Int((logicalW * scale).rounded())
        let pixelH = Int((logicalH * scale).rounded())

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw MapPackageError.fileWriteFailed("Could not allocate PNG bitmap.")
        }
        rep.size = NSSize(width: logicalW, height: logicalH)

        guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
            throw MapPackageError.fileWriteFailed("Could not create graphics context for PNG.")
        }
        let colors = ResolvedThemeColors.resolve(theme: theme, systemIsDark: theme.isDarkAppearance)
        let cg = nsCtx.cgContext

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = nsCtx
        if !transparentBackground {
            cg.setFillColor(colors.canvasBg.cgColor)
            cg.fill(CGRect(x: 0, y: 0, width: logicalW, height: logicalH))
        }
        cg.translateBy(x: 0, y: logicalH)
        cg.scaleBy(x: 1, y: -1)
        cg.translateBy(x: pad - CGFloat(b.minX), y: pad - CGFloat(b.minY))
        draw(ctx: cg, map: map, layout: layout, colors: colors, packageURL: packageURL, evaluation: evaluation, smartRules: smartRules, projectPlan: projectPlan, isExport: true)
        NSGraphicsContext.restoreGraphicsState()

        guard let pngData = rep.representation(using: .png, properties: [:]) else {
            throw MapPackageError.fileWriteFailed("Could not encode PNG data.")
        }
        try pngData.write(to: url, options: .atomic)
    }
}

private extension NSColor {
    static var systemCoralCompatible: NSColor {
        NSColor(srgbRed: 0.88, green: 0.34, blue: 0.32, alpha: 1.0)
    }
}

private extension MapCanvasRenderer {
    static func drawSummaryBracket(ctx: CGContext, sb: SummaryBracketLayout, colors: ResolvedThemeColors) {
        let color = sb.colorHex.flatMap { NSColor(hex: $0) } ?? colors.branchColor(at: 0)
        let r = sb.bracketRect.cgRect
        let isRight = (sb.side == .right)
        let xBase = isRight ? r.minX : r.maxX
        let xTip = isRight ? r.maxX : r.minX
        let xMid = (xBase + xTip) / 2.0
        let h = r.height
        let curve = min(14.0, h * 0.22)

        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(2.2)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.beginPath()
        ctx.move(to: CGPoint(x: xBase, y: r.minY))
        ctx.addQuadCurve(to: CGPoint(x: xMid, y: r.minY + curve), control: CGPoint(x: xMid, y: r.minY))
        ctx.addLine(to: CGPoint(x: xMid, y: r.midY - curve * 0.7))
        ctx.addQuadCurve(to: CGPoint(x: xTip, y: r.midY), control: CGPoint(x: xMid, y: r.midY))
        ctx.addQuadCurve(to: CGPoint(x: xMid, y: r.midY + curve * 0.7), control: CGPoint(x: xMid, y: r.midY))
        ctx.addLine(to: CGPoint(x: xMid, y: r.maxY - curve))
        ctx.addQuadCurve(to: CGPoint(x: xBase, y: r.maxY), control: CGPoint(x: xMid, y: r.maxY))
        ctx.strokePath()

        // Short horizontal connector from brace tip to summary topic
        let endX = isRight ? xTip + 12.0 : xTip - 12.0
        ctx.beginPath()
        ctx.move(to: CGPoint(x: xTip, y: r.midY))
        ctx.addLine(to: CGPoint(x: endX, y: r.midY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func drawCalloutTail(ctx: CGContext, callout: CalloutLayout, colors: ResolvedThemeColors) {
        let cf = callout.frame.cgRect
        let anchor = callout.anchor.cgPoint
        let dx = anchor.x - cf.midX
        let dy = anchor.y - cf.midY
        let p = CGMutablePath()

        if abs(dx) / max(1, cf.width) > abs(dy) / max(1, cf.height) {
            let baseY = max(cf.minY + 12, min(cf.maxY - 12, cf.midY))
            if dx > 0 {
                p.move(to: CGPoint(x: cf.maxX - 2, y: baseY - 8))
                p.addLine(to: anchor)
                p.addLine(to: CGPoint(x: cf.maxX - 2, y: baseY + 8))
            } else {
                p.move(to: CGPoint(x: cf.minX + 2, y: baseY - 8))
                p.addLine(to: anchor)
                p.addLine(to: CGPoint(x: cf.minX + 2, y: baseY + 8))
            }
        } else {
            let baseX = max(cf.minX + 14, min(cf.maxX - 14, cf.midX))
            if dy >= 0 {
                p.move(to: CGPoint(x: baseX - 8, y: cf.maxY - 2))
                p.addLine(to: anchor)
                p.addLine(to: CGPoint(x: baseX + 8, y: cf.maxY - 2))
            } else {
                p.move(to: CGPoint(x: baseX - 8, y: cf.minY + 2))
                p.addLine(to: anchor)
                p.addLine(to: CGPoint(x: baseX + 8, y: cf.minY + 2))
            }
        }
        p.closeSubpath()

        ctx.saveGState()
        ctx.addPath(p)
        ctx.setFillColor(colors.nodeFill.cgColor)
        ctx.fillPath()
        ctx.addPath(p)
        ctx.setStrokeColor(colors.nodeBorder.cgColor)
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func drawSpine(ctx: CGContext, spine: DiagramSpineLayout, colors: ResolvedThemeColors) {
        let color = spine.colorHex.flatMap { NSColor(hex: $0) } ?? colors.rootFill
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(4.5)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: spine.from.cgPoint)
        ctx.addLine(to: spine.to.cgPoint)
        ctx.strokePath()
        if spine.hasArrowhead {
            drawArrowHead(ctx: ctx, tip: spine.to.cgPoint, from: spine.from.cgPoint, color: color)
        }
        ctx.restoreGState()
    }

    static func drawSwimLane(ctx: CGContext, lane: SwimLaneLayout, colors: ResolvedThemeColors) {
        let color = lane.colorHex.flatMap { NSColor(hex: $0) } ?? colors.branchColor(at: 0)
        let lr = lane.laneRect.cgRect
        let hr = lane.headerRect.cgRect
        let lp = CGPath(roundedRect: lr, cornerWidth: 10, cornerHeight: 10, transform: nil)
        let hp = CGPath(roundedRect: hr, cornerWidth: 10, cornerHeight: 10, transform: nil)

        ctx.saveGState()
        ctx.addPath(lp)
        ctx.setFillColor(color.withAlphaComponent(colors.isDark ? 0.12 : 0.06).cgColor)
        ctx.fillPath()
        ctx.addPath(lp)
        ctx.setStrokeColor(color.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1.3)
        ctx.strokePath()

        ctx.addPath(hp)
        ctx.setFillColor(color.withAlphaComponent(colors.isDark ? 0.25 : 0.14).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
    }

    static func drawVennCircle(ctx: CGContext, circle: VennCircleLayout, colors: ResolvedThemeColors) {
        let color = circle.colorHex.flatMap { NSColor(hex: $0) } ?? colors.branchColor(at: 0)
        let r = CGFloat(circle.radius)
        let rect = CGRect(x: CGFloat(circle.center.x) - r, y: CGFloat(circle.center.y) - r, width: r * 2, height: r * 2)
        let path = CGPath(ellipseIn: rect, transform: nil)
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor(color.withAlphaComponent(colors.isDark ? 0.22 : 0.13).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(color.withAlphaComponent(0.65).cgColor)
        ctx.setLineWidth(2.0)
        ctx.strokePath()
        ctx.restoreGState()
    }
}

extension MapCanvasRenderer {
    static func drawCanvasBackground(
        ctx: CGContext,
        bounds: CGRect,
        pan: CGPoint,
        zoom: CGFloat,
        background: CanvasBackground?,
        colors: ResolvedThemeColors,
        packageURL: URL?
    ) {
        let bgColor = background?.colorHex.flatMap { NSColor(hex: $0) } ?? colors.canvasBg
        ctx.setFillColor(bgColor.cgColor)
        ctx.fill(bounds)

        // Optional canvas background image
        if let fileName = background?.imageAssetFileName,
           let img = cachedImage(fileName: fileName, packageURL: packageURL) {
            ctx.saveGState()
            ctx.setAlpha(CGFloat(max(0.05, min(1.0, background?.imageOpacity ?? 0.25))))
            let mode = background?.imageMode ?? .fill
            switch mode {
            case .fill:
                let scale = max(bounds.width / max(1, img.size.width), bounds.height / max(1, img.size.height))
                let w = img.size.width * scale
                let h = img.size.height * scale
                img.draw(in: CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h))
            case .fit:
                let scale = min(bounds.width / max(1, img.size.width), bounds.height / max(1, img.size.height))
                let w = img.size.width * scale
                let h = img.size.height * scale
                img.draw(in: CGRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h))
            case .tile:
                let tw = max(48, img.size.width)
                let th = max(48, img.size.height)
                var x: CGFloat = 0
                while x < bounds.width {
                    var y: CGFloat = 0
                    while y < bounds.height {
                        img.draw(in: CGRect(x: x, y: y, width: tw, height: th))
                        y += th
                    }
                    x += tw
                }
            }
            ctx.restoreGState()
        }

        // Optional grid pattern (dots / lines / crosshatch)
        let style = background?.gridStyle ?? (colors.showGrid ? .dots : .none)
        guard style != .none else { return }
        let scaled = 28 * zoom
        guard scaled >= 9 else { return }
        let opacity = CGFloat(max(0.1, min(1.0, background?.gridOpacity ?? 1.0)))
        let gridColor = colors.gridColor.withAlphaComponent(colors.gridColor.alphaComponent * opacity)
        let originX = (bounds.width / 2 + pan.x).truncatingRemainder(dividingBy: scaled)
        let originY = (bounds.height / 2 + pan.y).truncatingRemainder(dividingBy: scaled)
        let startX = originX < 0 ? originX + scaled : originX
        let startY = originY < 0 ? originY + scaled : originY

        ctx.saveGState()
        switch style {
        case .none:
            break
        case .dots:
            let r: CGFloat = min(1.3, max(0.75, zoom * 1.1))
            final class DotPatternInfo {
                let color: CGColor
                let radius: CGFloat
                let cell: CGFloat
                init(color: CGColor, radius: CGFloat, cell: CGFloat) {
                    self.color = color
                    self.radius = radius
                    self.cell = cell
                }
            }
            let info = DotPatternInfo(color: gridColor.cgColor, radius: r, cell: scaled)
            let infoPtr = Unmanaged.passRetained(info).toOpaque()
            var callbacks = CGPatternCallbacks(
                version: 0,
                drawPattern: { ptr, pCtx in
                    guard let ptr else { return }
                    let info = Unmanaged<DotPatternInfo>.fromOpaque(ptr).takeUnretainedValue()
                    pCtx.setFillColor(info.color)
                    let center = info.cell * 0.5
                    pCtx.fillEllipse(in: CGRect(x: center - info.radius, y: center - info.radius, width: info.radius * 2, height: info.radius * 2))
                },
                releaseInfo: { ptr in
                    guard let ptr else { return }
                    Unmanaged<DotPatternInfo>.fromOpaque(ptr).release()
                }
            )
            if let patternSpace = CGColorSpace(patternBaseSpace: nil),
               let pattern = CGPattern(
                   info: infoPtr,
                   bounds: CGRect(x: 0, y: 0, width: scaled, height: scaled),
                   matrix: .identity,
                   xStep: scaled,
                   yStep: scaled,
                   tiling: .constantSpacing,
                   isColored: true,
                   callbacks: &callbacks
               ) {
                ctx.setFillColorSpace(patternSpace)
                var alpha: CGFloat = 1.0
                ctx.setFillPattern(pattern, colorComponents: &alpha)
                ctx.setPatternPhase(CGSize(width: startX - scaled * 0.5, height: startY - scaled * 0.5))
                ctx.fill(bounds)
            } else {
                Unmanaged<DotPatternInfo>.fromOpaque(infoPtr).release()
            }
        case .lines:
            ctx.setStrokeColor(gridColor.cgColor)
            ctx.setLineWidth(0.75)
            var y = startY
            while y < bounds.height {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: bounds.width, y: y))
                ctx.strokePath()
                y += scaled
            }
        case .crosshatch:
            ctx.setStrokeColor(gridColor.cgColor)
            ctx.setLineWidth(0.7)
            var x = startX
            while x < bounds.width {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: x, y: 0))
                ctx.addLine(to: CGPoint(x: x, y: bounds.height))
                ctx.strokePath()
                x += scaled
            }
            var y = startY
            while y < bounds.height {
                ctx.beginPath()
                ctx.move(to: CGPoint(x: 0, y: y))
                ctx.addLine(to: CGPoint(x: bounds.width, y: y))
                ctx.strokePath()
                y += scaled
            }
        }
        ctx.restoreGState()
    }
}
