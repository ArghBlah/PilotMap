import SwiftUI
import UIKit
import PilotMapCore

struct MobileCanvasView: View {
    let map: MindMapData
    @Binding var selectedNodeID: UUID?
    let fitRequestID: Int
    let onEditTopic: (UUID) -> Void
    let onToggleCollapse: (UUID) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scale: CGFloat = 0.85
    @State private var offset: CGSize = .zero
    @State private var lastViewportSize: CGSize = CGSize(width: 390, height: 640)

    @State private var cachedLayout: MapLayoutResult = .empty
    @State private var cachedEvaluation: MapEvaluationResult = .empty
    @State private var cachedSmartRules: SmartRulesResult = .empty

    private var theme: MapTheme { map.resolvedTheme() }

    private func recomputeCache() {
        let eval = FormulaEngine.evaluateAll(map: map)
        let rules = SmartRulesEngine.evaluate(map: map, evaluation: eval)
        cachedEvaluation = eval
        cachedSmartRules = rules
        cachedLayout = LayoutEngine.computeLayout(for: map, theme: theme)
    }

    var body: some View {
        let currentLayout = cachedLayout
        let currentRules = cachedSmartRules
        let currentTheme = theme

        GeometryReader { geo in
            ZStack {
                canvasBackgroundColor
                    .ignoresSafeArea()

                Canvas { ctx, size in
                    ctx.translateBy(x: size.width / 2 + offset.width, y: size.height / 2 + offset.height)
                    ctx.scaleBy(x: scale, y: scale)

                    let safeScale = max(scale, 0.25)
                    let minX = (-size.width / 2 - offset.width) / safeScale
                    let maxX = (size.width / 2 - offset.width) / safeScale
                    let minY = (-size.height / 2 - offset.height) / safeScale
                    let maxY = (size.height / 2 - offset.height) / safeScale
                    let pad = 160.0 / safeScale
                    let cullRect = CGRect(
                        x: minX - pad,
                        y: minY - pad,
                        width: (maxX - minX) + pad * 2,
                        height: (maxY - minY) + pad * 2
                    )

                    // Swim lanes (background + header strips & titles)
                    for lane in currentLayout.swimLanes {
                        let laneRect = lane.laneRect.cgRect
                        let headerRect = lane.headerRect.cgRect
                        if !laneRect.union(headerRect).intersects(cullRect) { continue }
                        let color = colorFromHex(lane.colorHex ?? currentTheme.branchHex(at: 0))
                        ctx.fill(Path(roundedRect: laneRect, cornerRadius: 8), with: .color(color.opacity(0.08)))
                        ctx.stroke(Path(roundedRect: laneRect, cornerRadius: 8), with: .color(color.opacity(0.45)), lineWidth: 1)
                        if headerRect.width > 1 && headerRect.height > 1 {
                            ctx.fill(Path(roundedRect: headerRect, cornerRadius: 6), with: .color(color.opacity(0.22)))
                            ctx.draw(
                                Text(lane.title)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(color),
                                at: CGPoint(x: headerRect.midX, y: headerRect.midY)
                            )
                        }
                    }

                    // Venn circles
                    for circle in currentLayout.vennCircles {
                        let rect = CGRect(
                            x: circle.center.x - circle.radius,
                            y: circle.center.y - circle.radius,
                            width: circle.radius * 2,
                            height: circle.radius * 2
                        )
                        if !rect.intersects(cullRect) { continue }
                        let color = colorFromHex(circle.colorHex ?? currentTheme.branchHex(at: 0))
                        ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.10)))
                        ctx.stroke(Path(ellipseIn: rect), with: .color(color.opacity(0.55)), lineWidth: 1.5)
                    }

                    // Boundaries (with pill labels)
                    for b in currentLayout.boundaries {
                        let rect = b.frame.cgRect
                        if !rect.intersects(cullRect) { continue }
                        let color = colorFromHex(b.colorHex ?? currentTheme.branchHex(at: 0))
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 12), with: .color(color.opacity(0.08)))
                        ctx.stroke(
                            Path(roundedRect: rect, cornerRadius: 12),
                            with: .color(color.opacity(0.55)),
                            style: StrokeStyle(lineWidth: 1.5, dash: b.shape == .dashedBox ? [6, 4] : [])
                        )
                        if let label = b.label, !label.isEmpty {
                            let pillW = max(44.0, Double(label.count) * 6.8 + 16.0)
                            let pillRect = CGRect(x: rect.minX + 12, y: rect.minY - 10, width: pillW, height: 18)
                            ctx.fill(Path(roundedRect: pillRect, cornerRadius: 9), with: .color(color))
                            ctx.draw(
                                Text(label).font(.system(size: 10, weight: .semibold)).foregroundColor(.white),
                                at: CGPoint(x: pillRect.midX, y: pillRect.midY)
                            )
                        }
                    }

                    // Diagram axis spines (Timeline & Fishbone)
                    for spine in currentLayout.spines {
                        let sMinX = min(spine.from.x, spine.to.x) - 16
                        let sMaxX = max(spine.from.x, spine.to.x) + 16
                        let sMinY = min(spine.from.y, spine.to.y) - 16
                        let sMaxY = max(spine.from.y, spine.to.y) + 16
                        let sBox = CGRect(x: sMinX, y: sMinY, width: max(32, sMaxX - sMinX), height: max(32, sMaxY - sMinY))
                        if !sBox.intersects(cullRect) { continue }
                        let color = colorFromHex(spine.colorHex ?? currentTheme.rootFillHex)
                        var path = Path()
                        path.move(to: CGPoint(x: spine.from.x, y: spine.from.y))
                        path.addLine(to: CGPoint(x: spine.to.x, y: spine.to.y))
                        ctx.stroke(path, with: .color(color.opacity(0.75)), style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
                        if spine.hasArrowhead {
                            drawArrowhead(
                                ctx: &ctx,
                                from: CGPoint(x: spine.from.x, y: spine.from.y),
                                to: CGPoint(x: spine.to.x, y: spine.to.y),
                                color: color,
                                size: 10
                            )
                        }
                    }

                    // Branch edges (bezier, straight, orthogonal + arrowhead)
                    for edge in currentLayout.edges {
                        let eMinX = min(min(edge.from.x, edge.to.x), min(edge.control1.x, edge.control2.x))
                        let eMaxX = max(max(edge.from.x, edge.to.x), max(edge.control1.x, edge.control2.x))
                        let eMinY = min(min(edge.from.y, edge.to.y), min(edge.control1.y, edge.control2.y))
                        let eMaxY = max(max(edge.from.y, edge.to.y), max(edge.control1.y, edge.control2.y))
                        let edgeBox = CGRect(x: eMinX - 8, y: eMinY - 8, width: max(16, eMaxX - eMinX + 16), height: max(16, eMaxY - eMinY + 16))
                        if !edgeBox.intersects(cullRect) { continue }

                        var path = Path()
                        path.move(to: CGPoint(x: edge.from.x, y: edge.from.y))
                        var arrowFrom = CGPoint(x: edge.control2.x, y: edge.control2.y)
                        switch edge.lineStyle {
                        case .straight:
                            path.addLine(to: CGPoint(x: edge.to.x, y: edge.to.y))
                            arrowFrom = CGPoint(x: edge.from.x, y: edge.from.y)
                        case .elbow:
                            let midX = (edge.from.x + edge.to.x) / 2
                            path.addLine(to: CGPoint(x: midX, y: edge.from.y))
                            path.addLine(to: CGPoint(x: midX, y: edge.to.y))
                            path.addLine(to: CGPoint(x: edge.to.x, y: edge.to.y))
                            arrowFrom = CGPoint(x: midX, y: edge.to.y)
                        default:
                            path.addCurve(
                                to: CGPoint(x: edge.to.x, y: edge.to.y),
                                control1: CGPoint(x: edge.control1.x, y: edge.control1.y),
                                control2: CGPoint(x: edge.control2.x, y: edge.control2.y)
                            )
                        }
                        let hex = edge.colorHex ?? currentTheme.branchHex(at: edge.branchColorIndex)
                        let edgeColor = colorFromHex(hex)
                        let strokeWidth: CGFloat = edge.depth <= 1 ? 2.6 : 1.7
                        let style = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, dash: edge.isDashed ? [6, 4] : [])
                        ctx.stroke(path, with: .color(edgeColor), style: style)
                        if edge.hasArrowhead {
                            drawArrowhead(
                                ctx: &ctx,
                                from: arrowFrom,
                                to: CGPoint(x: edge.to.x, y: edge.to.y),
                                color: edgeColor,
                                size: 8
                            )
                        }
                    }

                    // Summary brackets
                    for sb in currentLayout.summaryBrackets {
                        let bRect = sb.bracketRect.cgRect
                        let tipPt = CGPoint(x: sb.tip.x, y: sb.tip.y)
                        if !bRect.union(CGRect(x: tipPt.x - 4, y: tipPt.y - 4, width: 8, height: 8)).intersects(cullRect) { continue }
                        let color = colorFromHex(sb.colorHex ?? currentTheme.branchHex(at: 0))
                        let x0 = sb.side == .left ? bRect.maxX : bRect.minX
                        let xMid = tipPt.x
                        let yTop = bRect.minY
                        let yBot = bRect.maxY
                        var p = Path()
                        p.move(to: CGPoint(x: x0, y: yTop))
                        p.addLine(to: CGPoint(x: xMid, y: yTop))
                        p.addLine(to: CGPoint(x: xMid, y: yBot))
                        p.addLine(to: CGPoint(x: x0, y: yBot))
                        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                    }

                    // Callout pointer tails
                    for cl in currentLayout.callouts {
                        let frame = cl.frame.cgRect
                        let anchor = CGPoint(x: cl.anchor.x, y: cl.anchor.y)
                        if !frame.union(CGRect(x: anchor.x - 4, y: anchor.y - 4, width: 8, height: 8)).intersects(cullRect) { continue }
                        let cx = min(max(anchor.x, frame.minX + 14), frame.maxX - 14)
                        let cy = anchor.y < frame.midY ? frame.minY : frame.maxY
                        var p = Path()
                        p.move(to: CGPoint(x: cx - 7, y: cy))
                        p.addLine(to: anchor)
                        p.addLine(to: CGPoint(x: cx + 7, y: cy))
                        p.closeSubpath()
                        let fill = colorFromHex(currentTheme.nodeFillHex)
                        ctx.fill(p, with: .color(fill))
                        ctx.stroke(p, with: .color(colorFromHex(currentTheme.branchHex(at: 0)).opacity(0.6)), lineWidth: 1.4)
                    }

                    // Nodes
                    for nl in currentLayout.orderedNodes {
                        let rect = nl.frame.cgRect
                        if !rect.intersects(cullRect) { continue }
                        guard let rawNode = map.nodes[nl.id] else { continue }
                        let node = currentRules.effectiveNode(rawNode)
                        let isSelected = (nl.id == selectedNodeID)
                        let isRoot = (nl.id == map.rootID)
                        let branchColor = colorFromHex(map.effectiveBranchHex(of: nl.id, theme: currentTheme))
                        let fillHex = node.style?.fillHex ?? (isRoot ? currentTheme.rootFillHex : currentTheme.nodeFillHex)
                        let textHex = node.style?.textHex ?? (isRoot ? currentTheme.rootTextHex : currentTheme.nodeTextHex)
                        let shape = node.style?.shape ?? .roundedRect

                        switch shape {
                        case .underline:
                            var line = Path()
                            line.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                            line.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                            ctx.stroke(line, with: .color(isSelected ? Color.accentColor : branchColor), lineWidth: isSelected ? 3.2 : 2.0)
                            if isSelected {
                                ctx.stroke(Path(roundedRect: rect.insetBy(dx: -2, dy: -2), cornerRadius: 6), with: .color(Color.accentColor.opacity(0.65)), lineWidth: 1.5)
                            }
                        case .diamond:
                            var d = Path()
                            d.move(to: CGPoint(x: rect.midX, y: rect.minY))
                            d.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                            d.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                            d.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
                            d.closeSubpath()
                            ctx.fill(d, with: .color(colorFromHex(fillHex)))
                            ctx.stroke(d, with: .color(isSelected ? Color.accentColor : branchColor.opacity(0.8)), lineWidth: isSelected ? 3 : 1.5)
                        default:
                            let cornerRadius: CGFloat = (shape == .pill) ? rect.height / 2 : (shape == .rectangle ? 2 : 10)
                            let nodePath = Path(roundedRect: rect, cornerRadius: cornerRadius)
                            ctx.fill(nodePath, with: .color(colorFromHex(fillHex)))
                            ctx.stroke(
                                nodePath,
                                with: .color(isSelected ? Color.accentColor : branchColor.opacity(isRoot ? 0.9 : 0.65)),
                                lineWidth: isSelected ? 3 : 1.5
                            )
                        }

                        let hasIndicators = (node.task != nil) || !node.emails.isEmpty || !node.attachments.isEmpty || !(node.notesMarkdown?.isEmpty ?? true)
                        let bottomInset: CGFloat = hasIndicators ? 13 : 4
                        let textRect = CGRect(
                            x: rect.minX + 8,
                            y: rect.minY + 4,
                            width: max(12, rect.width - 16),
                            height: max(12, rect.height - 4 - bottomInset)
                        )

                        let fontSize = CGFloat(node.style?.fontSize ?? (isRoot ? 15 : (nl.depth == 1 ? 13.5 : 12.5)))
                        let isBold = node.style?.isBold ?? (isRoot || nl.depth == 1)
                        let weight: Font.Weight = isBold ? (isRoot ? .bold : .semibold) : .regular
                        var text = Text(node.title)
                            .font(.system(size: fontSize, weight: weight))
                            .foregroundColor(colorFromHex(textHex))
                        if node.style?.isItalic == true { text = text.italic() }
                        if node.style?.isStrikethrough == true { text = text.strikethrough() }
                        ctx.draw(text, in: textRect)

                        // Clean non-overlapping indicator dots along bottom-left padding
                        if hasIndicators {
                            var bx = rect.minX + 8
                            let by = rect.maxY - 9
                            if let task = node.task {
                                let dot = CGRect(x: bx, y: by, width: 6, height: 6)
                                ctx.fill(Path(ellipseIn: dot), with: .color(task.isDone ? .green : .orange))
                                bx += 9
                            }
                            if !node.emails.isEmpty {
                                let dot = CGRect(x: bx, y: by, width: 6, height: 6)
                                ctx.fill(Path(roundedRect: dot, cornerRadius: 1.5), with: .color(.indigo))
                                bx += 9
                            }
                            if !node.attachments.isEmpty {
                                let dot = CGRect(x: bx, y: by, width: 6, height: 6)
                                ctx.fill(Path(roundedRect: dot, cornerRadius: 1.5), with: .color(.blue))
                                bx += 9
                            }
                            if !(node.notesMarkdown?.isEmpty ?? true) {
                                let dot = CGRect(x: bx, y: by, width: 6, height: 6)
                                ctx.fill(Path(roundedRect: dot, cornerRadius: 1.5), with: .color(.teal))
                            }
                        }

                        // Collapse badge
                        if nl.hasChildren, let badge = nl.collapseBadgeRect {
                            let bRect = badge.cgRect
                            ctx.fill(Path(ellipseIn: bRect), with: .color(branchColor))
                            let label = nl.isCollapsed ? "\(nl.hiddenDescendantCount)" : "−"
                            ctx.draw(
                                Text(label).font(.system(size: 10, weight: .bold)).foregroundColor(.white),
                                at: CGPoint(x: bRect.midX, y: bRect.midY)
                            )
                        }
                    }

                    // Relationship arrows + arrowheads + labels
                    for rel in currentLayout.relationships {
                        let rMinX = min(min(rel.start.x, rel.end.x), rel.control.x) - 40
                        let rMaxX = max(max(rel.start.x, rel.end.x), rel.control.x) + 40
                        let rMinY = min(min(rel.start.y, rel.end.y), rel.control.y) - 40
                        let rMaxY = max(max(rel.start.y, rel.end.y), rel.control.y) + 40
                        let rBox = CGRect(x: rMinX, y: rMinY, width: max(80, rMaxX - rMinX), height: max(80, rMaxY - rMinY))
                        if !rBox.intersects(cullRect) { continue }

                        var path = Path()
                        path.move(to: CGPoint(x: rel.start.x, y: rel.start.y))
                        path.addQuadCurve(
                            to: CGPoint(x: rel.end.x, y: rel.end.y),
                            control: CGPoint(x: rel.control.x, y: rel.control.y)
                        )
                        let color = colorFromHex(rel.colorHex ?? "#FF6B6B")
                        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, dash: rel.isDashed ? [5, 4] : []))

                        let ctrlPt = CGPoint(x: rel.control.x, y: rel.control.y)
                        let startPt = CGPoint(x: rel.start.x, y: rel.start.y)
                        let endPt = CGPoint(x: rel.end.x, y: rel.end.y)
                        switch rel.arrowStyle {
                        case .end:
                            drawArrowhead(ctx: &ctx, from: ctrlPt, to: endPt, color: color, size: 8)
                        case .both:
                            drawArrowhead(ctx: &ctx, from: ctrlPt, to: endPt, color: color, size: 8)
                            drawArrowhead(ctx: &ctx, from: ctrlPt, to: startPt, color: color, size: 8)
                        case .none:
                            break
                        }

                        if let label = rel.label, !label.isEmpty {
                            let mid = CGPoint(x: rel.midpoint.x, y: rel.midpoint.y)
                            let pillW = max(36.0, Double(label.count) * 6.2 + 12.0)
                            let pillRect = CGRect(x: mid.x - pillW / 2, y: mid.y - 9, width: pillW, height: 18)
                            ctx.fill(Path(roundedRect: pillRect, cornerRadius: 9), with: .color(color))
                            ctx.draw(
                                Text(label).font(.system(size: 9.5, weight: .semibold)).foregroundColor(.white),
                                at: mid
                            )
                        }
                    }
                }
                .overlay {
                    MobileCanvasGestureOverlay(
                        onPanDelta: { delta in
                            offset = CGSize(
                                width: offset.width + delta.width,
                                height: offset.height + delta.height
                            )
                        },
                        onPinch: { anchor, factor in
                            let res = CanvasViewportMath.zoomAroundAnchor(
                                anchor: Point2D(x: Double(anchor.x), y: Double(anchor.y)),
                                viewportSize: Size2D(width: Double(geo.size.width), height: Double(geo.size.height)),
                                currentScale: Double(scale),
                                currentOffset: Point2D(x: Double(offset.width), y: Double(offset.height)),
                                scaleFactor: Double(factor),
                                minScale: 0.25,
                                maxScale: 3.5
                            )
                            scale = CGFloat(res.scale)
                            offset = CGSize(width: res.offset.x, height: res.offset.y)
                        },
                        onSingleTap: { location in
                            if let badgeID = hitTestCollapseBadge(at: location, in: geo.size, layout: currentLayout) {
                                onToggleCollapse(badgeID)
                            } else if let hitID = hitTestNode(at: location, in: geo.size, layout: currentLayout) {
                                selectedNodeID = hitID
                            }
                        },
                        onDoubleTap: { location in
                            if let hitID = hitTestNode(at: location, in: geo.size, layout: currentLayout) {
                                selectedNodeID = hitID
                                onEditTopic(hitID)
                            }
                        }
                    )
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(map.title)
            .accessibilityChildren {
                ForEach(currentLayout.orderedNodes.prefix(200), id: \.id) { nl in
                    if let node = map.nodes[nl.id] {
                        Button(node.title) {
                            selectedNodeID = nl.id
                        }
                        .accessibilityAddTraits(nl.id == selectedNodeID ? .isSelected : [])
                    }
                }
            }
            .onAppear {
                lastViewportSize = geo.size
                recomputeCache()
                fitToScreen(layout: cachedLayout, viewport: geo.size)
            }
            .onChange(of: map.id) { _, _ in
                recomputeCache()
                fitToScreen(layout: cachedLayout, viewport: lastViewportSize)
            }
            .onChange(of: map.modifiedAt) { _, _ in
                recomputeCache()
            }
            .onChange(of: geo.size) { _, newSize in
                lastViewportSize = newSize
            }
            .onChange(of: fitRequestID) { _, _ in
                if reduceMotion {
                    fitToScreen(layout: cachedLayout, viewport: lastViewportSize)
                } else {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        fitToScreen(layout: cachedLayout, viewport: lastViewportSize)
                    }
                }
            }
        }
    }

    private func drawArrowhead(ctx: inout GraphicsContext, from: CGPoint, to: CGPoint, color: Color, size: CGFloat) {
        let angle = atan2(to.y - from.y, to.x - from.x)
        let p1 = CGPoint(x: to.x - size * cos(angle - .pi / 6), y: to.y - size * sin(angle - .pi / 6))
        let p2 = CGPoint(x: to.x - size * cos(angle + .pi / 6), y: to.y - size * sin(angle + .pi / 6))
        var arrow = Path()
        arrow.move(to: to)
        arrow.addLine(to: p1)
        arrow.addLine(to: p2)
        arrow.closeSubpath()
        ctx.fill(arrow, with: .color(color))
    }

    private var canvasBackgroundColor: Color {
        if let hex = map.background?.colorHex {
            return colorFromHex(hex)
        }
        return colorFromHex(theme.canvasBgHex)
    }

    private func fitToScreen(layout: MapLayoutResult, viewport: CGSize) {
        let bounds = layout.bounds
        guard bounds.width > 10, bounds.height > 10, viewport.width > 20, viewport.height > 20 else { return }
        let pad: CGFloat = 48
        let sx = (viewport.width - pad) / CGFloat(bounds.width)
        let sy = (viewport.height - pad) / CGFloat(bounds.height)
        let fit = min(1.3, max(0.25, min(sx, sy)))
        scale = fit
        offset = CGSize(
            width: -CGFloat(bounds.midX) * fit,
            height: -CGFloat(bounds.midY) * fit
        )
    }

    private func canvasPoint(from screenPoint: CGPoint, viewport: CGSize) -> Point2D {
        let cx = (screenPoint.x - viewport.width / 2 - offset.width) / scale
        let cy = (screenPoint.y - viewport.height / 2 - offset.height) / scale
        return Point2D(x: Double(cx), y: Double(cy))
    }

    private func hitTestNode(at screenPoint: CGPoint, in viewport: CGSize, layout: MapLayoutResult) -> UUID? {
        let p = canvasPoint(from: screenPoint, viewport: viewport)
        let nodeSlop = max(6.0, 14.0 / Double(max(scale, 0.25)))
        for nl in layout.orderedNodes.reversed() {
            if nl.frame.insetBy(dx: -nodeSlop, dy: -nodeSlop).contains(p) {
                return nl.id
            }
        }
        return nil
    }

    private func hitTestCollapseBadge(at screenPoint: CGPoint, in viewport: CGSize, layout: MapLayoutResult) -> UUID? {
        let p = canvasPoint(from: screenPoint, viewport: viewport)
        let badgeSlop = max(8.0, 22.0 / Double(max(scale, 0.25)))
        for nl in layout.orderedNodes.reversed() {
            if let badge = nl.collapseBadgeRect, badge.insetBy(dx: -badgeSlop, dy: -badgeSlop).contains(p) {
                return nl.id
            }
        }
        return nil
    }

    private func colorFromHex(_ hex: String) -> Color {
        var clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.hasPrefix("#") { clean.removeFirst() }
        guard clean.count == 6, let val = UInt64(clean, radix: 16) else { return .blue }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }
}

private extension Rect2D {
    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

private struct MobileCanvasGestureOverlay: UIViewRepresentable {
    let onPanDelta: (CGSize) -> Void
    let onPinch: (CGPoint, CGFloat) -> Void
    let onSingleTap: (CGPoint) -> Void
    let onDoubleTap: (CGPoint) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onPanDelta: onPanDelta,
            onPinch: onPinch,
            onSingleTap: onSingleTap,
            onDoubleTap: onDoubleTap
        )
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        view.addGestureRecognizer(pan)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        view.addGestureRecognizer(singleTap)

        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onPanDelta = onPanDelta
        context.coordinator.onPinch = onPinch
        context.coordinator.onSingleTap = onSingleTap
        context.coordinator.onDoubleTap = onDoubleTap
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onPanDelta: (CGSize) -> Void
        var onPinch: (CGPoint, CGFloat) -> Void
        var onSingleTap: (CGPoint) -> Void
        var onDoubleTap: (CGPoint) -> Void

        init(
            onPanDelta: @escaping (CGSize) -> Void,
            onPinch: @escaping (CGPoint, CGFloat) -> Void,
            onSingleTap: @escaping (CGPoint) -> Void,
            onDoubleTap: @escaping (CGPoint) -> Void
        ) {
            self.onPanDelta = onPanDelta
            self.onPinch = onPinch
            self.onSingleTap = onSingleTap
            self.onDoubleTap = onDoubleTap
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            (gestureRecognizer is UIPinchGestureRecognizer && otherGestureRecognizer is UIPanGestureRecognizer) ||
            (gestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer is UIPinchGestureRecognizer)
        }

        @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
            guard recognizer.state == .changed, let view = recognizer.view else { return }
            let t = recognizer.translation(in: view)
            if t.x != 0 || t.y != 0 {
                onPanDelta(CGSize(width: t.x, height: t.y))
                recognizer.setTranslation(.zero, in: view)
            }
        }

        @objc func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
            guard recognizer.state == .changed,
                  recognizer.numberOfTouches >= 2,
                  let view = recognizer.view else { return }
            let anchor = recognizer.location(in: view)
            let factor = recognizer.scale
            if abs(factor - 1.0) > 0.0001 {
                onPinch(anchor, factor)
                recognizer.scale = 1.0
            }
        }

        @objc func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            onSingleTap(recognizer.location(in: view))
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended, let view = recognizer.view else { return }
            onDoubleTap(recognizer.location(in: view))
        }
    }
}
