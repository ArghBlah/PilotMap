import SwiftUI
import UIKit
import PilotMapCore

struct MobileCanvasView: View {
    let map: MindMapData
    @Binding var selectedNodeID: UUID?
    let fitRequestID: Int
    let onEditTopic: (UUID) -> Void
    let onToggleCollapse: (UUID) -> Void

    @State private var scale: CGFloat = 0.85
    @State private var offset: CGSize = .zero
    @State private var lastViewportSize: CGSize = CGSize(width: 390, height: 640)

    private var theme: MapTheme { map.resolvedTheme() }

    private var layout: MapLayoutResult {
        LayoutEngine.computeLayout(for: map, theme: theme)
    }

    var body: some View {
        let currentLayout = layout
        GeometryReader { geo in
            ZStack {
                canvasBackgroundColor
                    .ignoresSafeArea()

                Canvas { ctx, size in
                    ctx.translateBy(x: size.width / 2 + offset.width, y: size.height / 2 + offset.height)
                    ctx.scaleBy(x: scale, y: scale)

                    // Swim lanes
                    for lane in currentLayout.swimLanes {
                        let rect = CGRect(x: lane.laneRect.x, y: lane.laneRect.y, width: lane.laneRect.width, height: lane.laneRect.height)
                        let color = colorFromHex(lane.colorHex ?? theme.branchHex(at: 0)).opacity(0.08)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 8), with: .color(color))
                        ctx.stroke(Path(roundedRect: rect, cornerRadius: 8), with: .color(color.opacity(0.5)), lineWidth: 1)
                    }

                    // Venn circles
                    for circle in currentLayout.vennCircles {
                        let rect = CGRect(
                            x: circle.center.x - circle.radius,
                            y: circle.center.y - circle.radius,
                            width: circle.radius * 2,
                            height: circle.radius * 2
                        )
                        let color = colorFromHex(circle.colorHex ?? theme.branchHex(at: 0))
                        ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.10)))
                        ctx.stroke(Path(ellipseIn: rect), with: .color(color.opacity(0.55)), lineWidth: 1.5)
                    }

                    // Boundaries
                    for b in currentLayout.boundaries {
                        let rect = CGRect(x: b.frame.x, y: b.frame.y, width: b.frame.width, height: b.frame.height)
                        let color = colorFromHex(b.colorHex ?? theme.branchHex(at: 0))
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 12), with: .color(color.opacity(0.08)))
                        ctx.stroke(
                            Path(roundedRect: rect, cornerRadius: 12),
                            with: .color(color.opacity(0.5)),
                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                        )
                    }

                    // Branch edges
                    for edge in currentLayout.edges {
                        var path = Path()
                        path.move(to: CGPoint(x: edge.from.x, y: edge.from.y))
                        if edge.lineStyle == .straight {
                            path.addLine(to: CGPoint(x: edge.to.x, y: edge.to.y))
                        } else {
                            path.addCurve(
                                to: CGPoint(x: edge.to.x, y: edge.to.y),
                                control1: CGPoint(x: edge.control1.x, y: edge.control1.y),
                                control2: CGPoint(x: edge.control2.x, y: edge.control2.y)
                            )
                        }
                        let hex = edge.colorHex ?? theme.branchHex(at: edge.branchColorIndex)
                        let strokeWidth: CGFloat = edge.depth <= 1 ? 2.6 : 1.7
                        let style = StrokeStyle(lineWidth: strokeWidth, lineCap: .round, dash: edge.isDashed ? [6, 4] : [])
                        ctx.stroke(path, with: .color(colorFromHex(hex)), style: style)
                    }

                    // Relationship arrows
                    for rel in currentLayout.relationships {
                        var path = Path()
                        path.move(to: CGPoint(x: rel.start.x, y: rel.start.y))
                        path.addQuadCurve(
                            to: CGPoint(x: rel.end.x, y: rel.end.y),
                            control: CGPoint(x: rel.control.x, y: rel.control.y)
                        )
                        let color = colorFromHex(rel.colorHex ?? "#FF6B6B")
                        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, dash: rel.isDashed ? [5, 4] : []))
                    }

                    // Nodes
                    for nl in currentLayout.orderedNodes {
                        guard let node = map.nodes[nl.id] else { continue }
                        let rect = CGRect(x: nl.frame.x, y: nl.frame.y, width: nl.frame.width, height: nl.frame.height)
                        let isSelected = (nl.id == selectedNodeID)
                        let isRoot = (nl.id == map.rootID)
                        let branchColor = colorFromHex(map.effectiveBranchHex(of: nl.id, theme: theme))
                        let fillHex = node.style?.fillHex ?? (isRoot ? theme.rootFillHex : theme.nodeFillHex)
                        let textHex = node.style?.textHex ?? (isRoot ? theme.rootTextHex : theme.nodeTextHex)
                        let shape = node.style?.shape ?? (isRoot ? .roundedRect : .roundedRect)
                        let cornerRadius: CGFloat = (shape == .pill) ? rect.height / 2 : (shape == .rectangle ? 2 : 10)
                        let nodePath = Path(roundedRect: rect, cornerRadius: cornerRadius)

                        ctx.fill(nodePath, with: .color(colorFromHex(fillHex)))
                        ctx.stroke(
                            nodePath,
                            with: .color(isSelected ? Color.accentColor : branchColor.opacity(isRoot ? 0.9 : 0.65)),
                            lineWidth: isSelected ? 3 : 1.5
                        )

                        // Title text
                        let fontSize = CGFloat(node.style?.fontSize ?? (isRoot ? 15 : (nl.depth == 1 ? 13.5 : 12.5)))
                        let isBold = node.style?.isBold ?? (isRoot || nl.depth == 1)
                        let weight: Font.Weight = isBold ? (isRoot ? .bold : .semibold) : .regular
                        var text = Text(node.title)
                            .font(.system(size: fontSize, weight: weight))
                            .foregroundColor(colorFromHex(textHex))
                        if node.style?.isItalic == true { text = text.italic() }
                        if node.style?.isStrikethrough == true { text = text.strikethrough() }
                        ctx.draw(text, in: rect.insetBy(dx: 8, dy: 4))

                        // Badges (task / email / file count)
                        let hasIndicators = (node.task != nil) || !node.emails.isEmpty || !node.attachments.isEmpty || !(node.notesMarkdown?.isEmpty ?? true)
                        if hasIndicators {
                            var bx = rect.minX + 6
                            let by = rect.maxY - 6
                            if let task = node.task {
                                let dot = CGRect(x: bx, y: by - 6, width: 7, height: 7)
                                ctx.fill(Path(ellipseIn: dot), with: .color(task.isDone ? .green : .orange))
                                bx += 10
                            }
                            if !node.emails.isEmpty {
                                let dot = CGRect(x: bx, y: by - 6, width: 7, height: 7)
                                ctx.fill(Path(roundedRect: dot, cornerRadius: 2), with: .color(.indigo))
                                bx += 10
                            }
                            if !node.attachments.isEmpty {
                                let dot = CGRect(x: bx, y: by - 6, width: 7, height: 7)
                                ctx.fill(Path(roundedRect: dot, cornerRadius: 2), with: .color(.blue))
                            }
                        }

                        // Collapse badge
                        if nl.hasChildren, let badge = nl.collapseBadgeRect {
                            let bRect = CGRect(x: badge.x, y: badge.y, width: badge.width, height: badge.height)
                            ctx.fill(Path(ellipseIn: bRect), with: .color(branchColor))
                            let label = nl.isCollapsed ? "\(nl.hiddenDescendantCount)" : "−"
                            ctx.draw(
                                Text(label).font(.system(size: 10, weight: .bold)).foregroundColor(.white),
                                at: CGPoint(x: bRect.midX, y: bRect.midY)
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
            .onAppear {
                lastViewportSize = geo.size
                fitToScreen(layout: currentLayout, viewport: geo.size)
            }
            .onChange(of: geo.size) { _, newSize in
                lastViewportSize = newSize
            }
            .onChange(of: fitRequestID) { _, _ in
                withAnimation(.easeInOut(duration: 0.25)) {
                    fitToScreen(layout: currentLayout, viewport: lastViewportSize)
                }
            }
        }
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
        for nl in layout.orderedNodes.reversed() {
            if nl.frame.insetBy(dx: -6, dy: -6).contains(p) {
                return nl.id
            }
        }
        return nil
    }

    private func hitTestCollapseBadge(at screenPoint: CGPoint, in viewport: CGSize, layout: MapLayoutResult) -> UUID? {
        let p = canvasPoint(from: screenPoint, viewport: viewport)
        for nl in layout.orderedNodes.reversed() {
            if let badge = nl.collapseBadgeRect, badge.insetBy(dx: -8, dy: -8).contains(p) {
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
            guard recognizer.state == .changed, let view = recognizer.view else { return }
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
