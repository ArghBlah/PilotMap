import SwiftUI
import PilotMapCore

struct MiniMapView: View {
    @Bindable var controller: MapDocumentController

    private let width: CGFloat = 176
    private let height: CGFloat = 118
    private let padding: CGFloat = 10

    var body: some View {
        let layout = controller.latestLayout
        let viewport = controller.viewportSize
        let zoom = max(controller.zoomScale, 0.05)

        // Visible region in canvas coordinates
        let visWidth = viewport.width / zoom
        let visHeight = viewport.height / zoom
        let visMinX = (-viewport.width / 2 - controller.panOffset.x) / zoom
        let visMinY = (-viewport.height / 2 - controller.panOffset.y) / zoom
        let visibleCanvasRect = Rect2D(x: Double(visMinX), y: Double(visMinY), width: Double(visWidth), height: Double(visHeight))

        let worldBounds: Rect2D = {
            if layout.orderedNodes.isEmpty {
                return Rect2D(x: -200, y: -150, width: 400, height: 300)
            }
            let padded = layout.bounds.insetBy(dx: -40, dy: -40)
            return padded.union(visibleCanvasRect)
        }()

        let scale = min(
            (width - padding * 2) / CGFloat(max(worldBounds.width, 1)),
            (height - padding * 2) / CGFloat(max(worldBounds.height, 1))
        )
        let contentW = CGFloat(worldBounds.width) * scale
        let contentH = CGFloat(worldBounds.height) * scale
        let offsetX = (width - contentW) / 2 - CGFloat(worldBounds.minX) * scale
        let offsetY = (height - contentH) / 2 - CGFloat(worldBounds.minY) * scale

        func mapPoint(_ pt: Point2D) -> CGPoint {
            CGPoint(x: CGFloat(pt.x) * scale + offsetX, y: CGFloat(pt.y) * scale + offsetY)
        }

        func unmapPoint(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: (pt.x - offsetX) / scale, y: (pt.y - offsetY) / scale)
        }

        return Canvas { ctx, _ in
            // Edges
            for edge in layout.edges {
                var path = Path()
                let p0 = mapPoint(edge.from)
                let p3 = mapPoint(edge.to)
                path.move(to: p0)
                if edge.isOrthogonal {
                    let c1 = mapPoint(edge.control1)
                    let c2 = mapPoint(edge.control2)
                    path.addLine(to: c1)
                    path.addLine(to: c2)
                    path.addLine(to: p3)
                } else {
                    path.addCurve(to: p3, control1: mapPoint(edge.control1), control2: mapPoint(edge.control2))
                }
                ctx.stroke(path, with: .color(MapPalette.swiftUIColor(for: edge.branchColorIndex).opacity(0.65)), lineWidth: 1.0)
            }

            // Nodes
            for node in layout.orderedNodes {
                let r = CGRect(
                    x: CGFloat(node.frame.minX) * scale + offsetX,
                    y: CGFloat(node.frame.minY) * scale + offsetY,
                    width: max(4, CGFloat(node.frame.width) * scale),
                    height: max(2.5, CGFloat(node.frame.height) * scale)
                )
                let rounded = Path(roundedRect: r, cornerRadius: 2)
                if node.depth == 0 {
                    ctx.fill(rounded, with: .color(Color.accentColor))
                } else if controller.selectedIDs.contains(node.id) {
                    ctx.fill(rounded, with: .color(MapPalette.swiftUIColor(for: node.branchColorIndex)))
                } else {
                    ctx.fill(rounded, with: .color(MapPalette.swiftUIColor(for: node.branchColorIndex).opacity(0.5)))
                }
            }

            // Viewport rect
            let vr = CGRect(
                x: CGFloat(visibleCanvasRect.minX) * scale + offsetX,
                y: CGFloat(visibleCanvasRect.minY) * scale + offsetY,
                width: max(6, CGFloat(visibleCanvasRect.width) * scale),
                height: max(6, CGFloat(visibleCanvasRect.height) * scale)
            )
            let vPath = Path(roundedRect: vr, cornerRadius: 3)
            ctx.fill(vPath, with: .color(Color.accentColor.opacity(0.10)))
            ctx.stroke(vPath, with: .color(Color.accentColor.opacity(0.85)), lineWidth: 1.25)
        }
        .frame(width: width, height: height)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let targetCanvas = unmapPoint(value.location)
                    controller.panOffset = CGPoint(
                        x: -targetCanvas.x * zoom,
                        y: -targetCanvas.y * zoom
                    )
                }
        )
        .help("Mini-Map Navigator — click or drag to jump around your map")
    }
}
