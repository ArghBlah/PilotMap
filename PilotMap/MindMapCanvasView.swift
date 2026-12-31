import SwiftUI
import AppKit
import UniformTypeIdentifiers
@preconcurrency import Quartz
import QuickLookUI
import PilotMapCore

struct MindMapCanvasView: NSViewRepresentable {
    @Bindable var controller: MapDocumentController

    func makeNSView(context: Context) -> MindMapCanvasNSView {
        let view = MindMapCanvasNSView()
        view.controller = controller
        view.syncFromController()
        return view
    }

    func updateNSView(_ nsView: MindMapCanvasNSView, context: Context) {
        nsView.controller = controller
        nsView.syncFromController()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MindMapCanvasNSView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

// MARK: - Canvas Drag State

private enum RelationshipHandleKind {
    case start, midpoint, end
}

private enum BubbleResizeEdge {
    case left, right
}

private enum CanvasInteraction {
    case none
    case panning(startPoint: CGPoint, startPan: CGPoint)
    case marquee(startCanvas: CGPoint, currentCanvas: CGPoint, initialSelection: Set<UUID>)
    case potentialNodeDrag(nodeID: UUID, startView: CGPoint, startCanvas: CGPoint, movingIDs: [UUID])
    case draggingNodes(movingIDs: [UUID], currentCanvas: CGPoint, dropTarget: DropTarget?)
    case draggingFloatingTopic(nodeID: UUID, startCanvas: CGPoint, initialOrigin: Point2D, beforeMap: MindMapData)
    case draggingCallout(nodeID: UUID, parentID: UUID, startCanvas: CGPoint, initialOffset: Point2D, beforeMap: MindMapData)
    case draggingRelationshipHandle(relID: UUID, handle: RelationshipHandleKind, beforeMap: MindMapData)
    case resizingItem(target: SelectedTopicItem, startCanvas: CGPoint, initialSize: Double, aspectRatio: Double, beforeMap: MindMapData)
    case resizingNodeWidth(nodeID: UUID, edge: BubbleResizeEdge, startCanvas: CGPoint, initialWidth: Double, isCentered: Bool, beforeMap: MindMapData)
}

private struct DropTarget: Equatable {
    let parentID: UUID
    let insertIndex: Int?
    let side: BranchSide?
    let highlightParentRect: Rect2D
}

// MARK: - AppKit Mind Map Canvas

final class MindMapCanvasNSView: NSView {
    weak var controller: MapDocumentController?

    private var lastFitRequestID: Int = 0
    private var lastCenterRequestID: Int = 0
    private var lastFocusRequestID: Int = 0
    private var lastViewportReported: CGSize = .zero

    private var hoveredNodeID: UUID?
    private var hoveredBadgeID: UUID?
    private var lastMouseCanvasPoint: CGPoint = .zero
    private var interaction: CanvasInteraction = .none
    private var nodeHitZones: [UUID: NodeHitZones] = [:]

    // Both-mouse-buttons panning (Left + Right in either press order)
    private var isLeftButtonDown: Bool = false
    private var isRightButtonDown: Bool = false
    private var rightDownViewPoint: CGPoint = .zero
    private var chordPanActive: Bool = false
    private var chordPanDraining: Bool = false
    private var preMarqueeSelection: Set<UUID>? = nil

    private var trackingArea: NSTrackingArea?
    private nonisolated(unsafe) var thumbnailObserver: NSObjectProtocol?
    private nonisolated(unsafe) var volumeObserver: NSObjectProtocol?
    private var quickLookPreviewURL: URL?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        registerForDraggedTypes([.fileURL, .tiff, .png])
        registerObservers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        registerForDraggedTypes([.fileURL, .tiff, .png])
        registerObservers()
    }

    private func registerObservers() {
        thumbnailObserver = NotificationCenter.default.addObserver(
            forName: .pilotMapThumbnailDidLoad,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.needsDisplay = true
            }
        }
        volumeObserver = NotificationCenter.default.addObserver(
            forName: .pilotMapVolumeStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.needsDisplay = true
            }
        }
    }

    deinit {
        if let obs = thumbnailObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = volumeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        reportViewportIfNeeded()
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reportViewportIfNeeded()
        DispatchQueue.main.async { [weak self] in
            guard let self, self.controller?.editingNodeID == nil else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    private func reportViewportIfNeeded() {
        guard controller != nil else { return }
        let sz = bounds.size
        guard sz.width > 10, sz.height > 10 else { return }
        if abs(sz.width - lastViewportReported.width) > 1 || abs(sz.height - lastViewportReported.height) > 1 {
            lastViewportReported = sz
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.controller?.viewportSize = sz
            }
        }
    }

    // MARK: - Sync from Controller (read-only during updateNSView)

    func syncFromController() {
        guard let controller else { return }
        reportViewportIfNeeded()

        if controller.fitRequestID != lastFitRequestID {
            lastFitRequestID = controller.fitRequestID
            DispatchQueue.main.async { [weak self] in self?.fitToWindow() }
        }

        if controller.centerSelectionRequestID != lastCenterRequestID {
            lastCenterRequestID = controller.centerSelectionRequestID
            let targetID = controller.primarySelectedID
            DispatchQueue.main.async { [weak self] in
                guard let self, let targetID else { return }
                self.controller?.ensureNodeVisible(targetID)
                self.needsDisplay = true
            }
        }

        if controller.focusCanvasRequestID != lastFocusRequestID {
            lastFocusRequestID = controller.focusCanvasRequestID
            DispatchQueue.main.async { [weak self] in
                guard let self, self.controller?.editingNodeID == nil else { return }
                self.window?.makeFirstResponder(self)
            }
        }

        needsDisplay = true
    }

    private var layoutResult: MapLayoutResult { controller?.latestLayout ?? .empty }
    private var zoom: CGFloat { controller?.zoomScale ?? 1.0 }
    private var pan: CGPoint { controller?.panOffset ?? .zero }

    private func viewToCanvas(_ pt: CGPoint) -> CGPoint {
        CGPoint(
            x: (pt.x - bounds.width / 2 - pan.x) / zoom,
            y: (pt.y - bounds.height / 2 - pan.y) / zoom
        )
    }

    func fitToWindow() {
        guard let controller, bounds.width > 40, bounds.height > 40 else { return }
        let b = layoutResult.bounds
        guard b.width > 1, b.height > 1 else {
            controller.zoomScale = 1.0
            controller.panOffset = .zero
            needsDisplay = true
            return
        }
        let margin: CGFloat = 72
        let availW = max(100, bounds.width - margin * 2)
        let availH = max(100, bounds.height - margin * 2)
        let rawScale = min(availW / CGFloat(b.width), availH / CGFloat(b.height))
        let clamped = min(max(rawScale, 0.25), 1.35)
        controller.zoomScale = clamped
        controller.panOffset = CGPoint(
            x: -CGFloat(b.midX) * clamped,
            y: -CGFloat(b.midY) * clamped
        )
        needsDisplay = true
    }

    // MARK: - Hit Testing

    private func hitTestBadge(at canvasPt: CGPoint) -> UUID? {
        let p = Point2D(canvasPt)
        for nl in layoutResult.orderedNodes.reversed() {
            guard let badge = nl.collapseBadgeRect else { continue }
            let showBadge = nl.isCollapsed || hoveredNodeID == nl.id || hoveredBadgeID == nl.id || (controller?.selectedIDs.contains(nl.id) ?? false)
            guard showBadge else { continue }
            if badge.insetBy(dx: -4, dy: -4).contains(p) { return nl.id }
        }
        return nil
    }

    private func hitTestNode(at canvasPt: CGPoint) -> UUID? {
        let p = Point2D(canvasPt)
        for nl in layoutResult.orderedNodes.reversed() {
            if nl.frame.contains(p) { return nl.id }
        }
        return nil
    }

    private func hitTestSummaryBracket(at canvasPt: CGPoint) -> SummaryBracketLayout? {
        let p = Point2D(canvasPt)
        for sb in layoutResult.summaryBrackets.reversed() {
            if sb.bracketRect.insetBy(dx: -8, dy: -4).contains(p) {
                return sb
            }
        }
        return nil
    }

    private func hitTestSelectedRelationshipHandle(at canvasPt: CGPoint) -> (UUID, RelationshipHandleKind)? {
        guard let selID = controller?.selectedRelationshipID,
              let rl = layoutResult.relationships.first(where: { $0.id == selID }) else { return nil }
        let hitRadius = Double(10 / max(zoom, 0.45))
        let p = Point2D(canvasPt)

        // Midpoint handle (offset slightly above pill when a label is present)
        let midHandleCenter: Point2D
        if let label = rl.label, !label.isEmpty {
            midHandleCenter = Point2D(x: rl.midpoint.x, y: rl.midpoint.y - 16)
        } else {
            midHandleCenter = rl.midpoint
        }
        if hypot(p.x - midHandleCenter.x, p.y - midHandleCenter.y) <= hitRadius {
            return (selID, .midpoint)
        }
        if hypot(p.x - rl.start.x, p.y - rl.start.y) <= hitRadius {
            return (selID, .start)
        }
        if hypot(p.x - rl.end.x, p.y - rl.end.y) <= hitRadius {
            return (selID, .end)
        }
        return nil
    }

    private func hitTestRelationship(at canvasPt: CGPoint) -> UUID? {
        for rl in layoutResult.relationships.reversed() {
            // Check label pill area around midpoint first
            if let label = rl.label, !label.isEmpty {
                let halfW = max(24.0, Double(label.count) * 3.8 + 10.0)
                let rect = Rect2D(x: rl.midpoint.x - halfW, y: rl.midpoint.y - 13, width: halfW * 2, height: 26)
                if rect.contains(Point2D(canvasPt)) { return rl.id }
            }
            // Sample along quadratic Bezier curve
            let p0 = rl.start.cgPoint
            let p1 = rl.control.cgPoint
            let p2 = rl.end.cgPoint
            for i in 0...20 {
                let t = CGFloat(i) / 20.0
                let mt = 1 - t
                let x = mt*mt*p0.x + 2*mt*t*p1.x + t*t*p2.x
                let y = mt*mt*p0.y + 2*mt*t*p1.y + t*t*p2.y
                if hypot(canvasPt.x - x, canvasPt.y - y) < 8 / max(zoom, 0.4) {
                    return rl.id
                }
            }
        }
        return nil
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext, let controller else { return }
        let systemIsDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let colors = ResolvedThemeColors.resolve(theme: controller.activeTheme, systemIsDark: systemIsDark)

        // 1. Background (color, optional image, and grid pattern)
        MapCanvasRenderer.drawCanvasBackground(
            ctx: ctx,
            bounds: bounds,
            pan: pan,
            zoom: zoom,
            background: controller.map.background,
            colors: colors,
            packageURL: controller.packageURL
        )

        // 2. Camera transform
        ctx.saveGState()
        ctx.translateBy(x: bounds.width / 2 + pan.x, y: bounds.height / 2 + pan.y)
        ctx.scaleBy(x: zoom, y: zoom)

        // 4. Drag drop target highlight underneath nodes
        if case .draggingNodes(_, _, let dropTarget?) = interaction {
            drawDropTarget(ctx: ctx, target: dropTarget)
        }

        let draggingSet: Set<UUID> = {
            if case .draggingNodes(let moving, _, _) = interaction {
                var all = Set<UUID>()
                for id in moving {
                    all.insert(id)
                    all.formUnion(controller.map.allDescendants(of: id))
                }
                return all
            }
            return []
        }()

        // 5. Render map via shared renderer (with viewport culling for large maps)
        let visibleCanvasRect = CGRect(
            x: (-bounds.width / 2 - pan.x) / max(zoom, 0.01),
            y: (-bounds.height / 2 - pan.y) / max(zoom, 0.01),
            width: bounds.width / max(zoom, 0.01),
            height: bounds.height / max(zoom, 0.01)
        )
        nodeHitZones = MapCanvasRenderer.draw(
            ctx: ctx,
            map: controller.map,
            layout: layoutResult,
            colors: colors,
            packageURL: controller.packageURL,
            selectedIDs: controller.selectedIDs,
            primarySelectedID: controller.primarySelectedID,
            selectedRelationshipID: controller.selectedRelationshipID,
            selectedTopicItem: controller.selectedTopicItem,
            hoveredNodeID: hoveredNodeID,
            hoveredBadgeID: hoveredBadgeID,
            editingNodeID: controller.editingNodeID,
            dimmedIDs: draggingSet.union(controller.filterResult.dimmedIDs),
            evaluation: controller.propertyEvaluation,
            smartRules: controller.smartRulesResult,
            projectPlan: controller.projectPlan,
            isExport: false,
            visibleCanvasRect: visibleCanvasRect
        )

        // 6. Live relationship creation preview arrow
        if controller.isConnectingRelationship,
           let srcID = controller.relationshipSourceID,
           let srcLayout = layoutResult.nodes[srcID] {
            let start = srcLayout.frame.center.cgPoint
            let end = lastMouseCanvasPoint
            ctx.saveGState()
            ctx.beginPath()
            ctx.move(to: start)
            ctx.addLine(to: end)
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(2.0)
            ctx.setLineDash(phase: 0, lengths: [6, 4])
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            MapCanvasRenderer.drawArrowHead(ctx: ctx, tip: end, from: start, color: .controlAccentColor)
            ctx.restoreGState()
        }

        // 7. Drag ghost
        if case .draggingNodes(let moving, let currentCanvas, _) = interaction {
            drawDragGhost(ctx: ctx, movingIDs: moving, at: currentCanvas, isDark: colors.isDark)
        }

        // 8. Marquee selection rectangle
        if case .marquee(let start, let current, _) = interaction {
            let r = CGRect(
                x: min(start.x, current.x),
                y: min(start.y, current.y),
                width: abs(current.x - start.x),
                height: abs(current.y - start.y)
            )
            ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor)
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor)
            ctx.setLineWidth(1.2 / zoom)
            ctx.fill(r)
            ctx.stroke(r)
        }

        ctx.restoreGState()
    }

    private func drawDropTarget(ctx: CGContext, target: DropTarget) {
        let hr = target.highlightParentRect.cgRect.insetBy(dx: -5, dy: -5)
        let hp = CGPath(roundedRect: hr, cornerWidth: 14, cornerHeight: 14, transform: nil)
        ctx.addPath(hp)
        ctx.setFillColor(NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor)
        ctx.fillPath()
        ctx.addPath(hp)
        ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(2.2)
        ctx.setLineDash(phase: 0, lengths: [6, 4])
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
    }

    private func drawDragGhost(ctx: CGContext, movingIDs: [UUID], at canvasPt: CGPoint, isDark: Bool) {
        guard let first = movingIDs.first, let title = controller?.map.nodes[first]?.title else { return }
        let label = movingIDs.count > 1 ? "\(title) (+\(movingIDs.count - 1))" : title
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: isDark ? NSColor.white : NSColor.black
        ]
        let sz = (label as NSString).size(withAttributes: attrs)
        let r = CGRect(x: canvasPt.x + 12, y: canvasPt.y - sz.height / 2 - 6, width: sz.width + 20, height: sz.height + 12)
        let path = CGPath(roundedRect: r, cornerWidth: 8, cornerHeight: 8, transform: nil)
        ctx.saveGState()
        ctx.setAlpha(0.88)
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: NSColor.black.withAlphaComponent(0.22).cgColor)
        ctx.addPath(path)
        ctx.setFillColor((isDark ? NSColor(white: 0.22, alpha: 1.0) : NSColor.white).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        (label as NSString).draw(at: CGPoint(x: r.minX + 10, y: r.minY + 6), withAttributes: attrs)
        ctx.restoreGState()
    }

    // MARK: - Drop Target Computation

    private func computeDropTarget(at canvasPt: CGPoint, movingIDs: [UUID]) -> DropTarget? {
        guard let controller else { return nil }
        let map = controller.map

        func isInvalidParent(_ candidate: UUID) -> Bool {
            for m in movingIDs {
                if candidate == m || map.isDescendant(candidate, of: m) { return true }
            }
            return false
        }

        for nl in layoutResult.orderedNodes.reversed() {
            if nl.frame.insetBy(dx: -12, dy: -8).contains(Point2D(canvasPt)) {
                guard !isInvalidParent(nl.id) else { continue }
                let side: BranchSide? = (nl.id == map.rootID && map.layout == .radial) ? (canvasPt.x >= nl.frame.midX ? .right : .left) : nil
                return DropTarget(parentID: nl.id, insertIndex: nil, side: side, highlightParentRect: nl.frame)
            }
        }

        var best: (nl: NodeLayout, dist: Double)? = nil
        for nl in layoutResult.orderedNodes {
            guard !isInvalidParent(nl.id) else { continue }
            let dx = max(0, max(nl.frame.minX - Double(canvasPt.x), Double(canvasPt.x) - nl.frame.maxX))
            let dy = max(0, max(nl.frame.minY - Double(canvasPt.y), Double(canvasPt.y) - nl.frame.maxY))
            let d = hypot(dx, dy)
            if d < 120, (best.map { d < $0.dist } ?? true) {
                best = (nl, d)
            }
        }

        guard let target = best?.nl else { return nil }
        let side: BranchSide? = (target.id == map.rootID && map.layout == .radial) ? (canvasPt.x >= target.frame.midX ? .right : .left) : nil
        return DropTarget(parentID: target.id, insertIndex: nil, side: side, highlightParentRect: target.frame)
    }

    // MARK: - Finder Image Drag & Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        let vp = convert(sender.draggingLocation, from: nil)
        let cp = viewToCanvas(vp)
        hoveredNodeID = hitTestNode(at: cp)
        needsDisplay = true
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        let vp = convert(sender.draggingLocation, from: nil)
        let cp = viewToCanvas(vp)
        hoveredNodeID = hitTestNode(at: cp)
        needsDisplay = true
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        hoveredNodeID = nil
        needsDisplay = true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let controller else { return false }
        let vp = convert(sender.draggingLocation, from: nil)
        let cp = viewToCanvas(vp)
        let targetID = hitTestNode(at: cp) ?? controller.primarySelectedID ?? controller.map.rootID
        hoveredNodeID = nil

        let pb = sender.draggingPasteboard
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            controller.promptAttachFiles(urls: urls, to: targetID)
            controller.select(targetID)
            return true
        }
        if let img = NSImage(pasteboard: pb) {
            controller.attachImage(nsImage: img, to: targetID)
            controller.select(targetID)
            return true
        }
        return false
    }

    // MARK: - Mouse Events & Both-Button Panning

    private func beginChordPan(at viewPoint: CGPoint) {
        if case .marquee = interaction, let prev = preMarqueeSelection {
            controller?.setSelection(prev)
        }
        preMarqueeSelection = nil
        chordPanActive = true
        interaction = .panning(startPoint: viewPoint, startPan: pan)
        NSCursor.closedHand.set()
        needsDisplay = true
    }

    private func endChordPanIfNeeded(otherButtonStillDown: Bool) {
        guard chordPanActive else { return }
        chordPanActive = false
        interaction = .none
        NSCursor.arrow.set()
        if otherButtonStillDown { chordPanDraining = true }
        needsDisplay = true
    }

    private func hitTestResizeHandle(at canvasPt: CGPoint) -> ResizeHandleHitZone? {
        for (_, zones) in nodeHitZones {
            if let handle = zones.activeResizeHandle, handle.rect.insetBy(dx: -5, dy: -5).contains(canvasPt) {
                return handle
            }
        }
        return nil
    }

    private func hitTestBubbleEdge(at canvasPt: CGPoint) -> (nodeID: UUID, edge: BubbleResizeEdge)? {
        for nl in layoutResult.orderedNodes.reversed() {
            guard let zones = nodeHitZones[nl.id] else { continue }
            if let left = zones.leftEdgeResizeRect, left.contains(canvasPt) {
                return (nl.id, .left)
            }
            if let right = zones.rightEdgeResizeRect, right.contains(canvasPt) {
                return (nl.id, .right)
            }
        }
        return nil
    }

    override func mouseMoved(with event: NSEvent) {
        let vp = convert(event.locationInWindow, from: nil)
        let cp = viewToCanvas(vp)
        lastMouseCanvasPoint = cp
        let newBadge = hitTestBadge(at: cp)
        let newHover = newBadge ?? hitTestNode(at: cp)
        if newHover != hoveredNodeID || newBadge != hoveredBadgeID || (controller?.isConnectingRelationship == true) {
            hoveredNodeID = newHover
            hoveredBadgeID = newBadge
            needsDisplay = true
        }
        if chordPanActive {
            NSCursor.closedHand.set()
        } else if hitTestResizeHandle(at: cp) != nil {
            NSCursor.frameResize(position: .bottomRight, directions: .all).set()
        } else if controller?.isConnectingRelationship == true {
            NSCursor.crosshair.set()
        } else if controller?.isFormatPainterActive == true {
            NSCursor.pointingHand.set()
        } else if newBadge != nil {
            NSCursor.pointingHand.set()
        } else if hitTestBubbleEdge(at: cp) != nil {
            NSCursor.resizeLeftRight.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        hoveredNodeID = nil
        hoveredBadgeID = nil
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard let controller else { return }
        isLeftButtonDown = true
        let vp = convert(event.locationInWindow, from: nil)

        if isRightButtonDown || (NSEvent.pressedMouseButtons & 2) != 0 {
            beginChordPan(at: vp)
            return
        }
        if chordPanDraining { return }

        window?.makeFirstResponder(self)
        let cp = viewToCanvas(vp)
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Format Painter stamp mode
        if controller.isFormatPainterActive {
            if let nodeID = hitTestNode(at: cp) {
                controller.applyFormatPainter(to: nodeID)
            } else {
                controller.cancelFormatPainter()
            }
            return
        }

        // Relationship connection mode
        if controller.isConnectingRelationship {
            if let nodeID = hitTestNode(at: cp) {
                controller.completeRelationship(to: nodeID)
            } else {
                controller.cancelConnectingRelationship()
            }
            needsDisplay = true
            return
        }

        // Selected inline item bottom-right resize handle (checked BEFORE node hit-testing!)
        if let handle = hitTestResizeHandle(at: cp) {
            interaction = .resizingItem(
                target: handle.target,
                startCanvas: cp,
                initialSize: handle.currentSize,
                aspectRatio: handle.aspectRatio,
                beforeMap: controller.map
            )
            NSCursor.frameResize(position: .bottomRight, directions: .all).set()
            return
        }

        // Selected relationship angle handles (checked BEFORE node hit-testing!)
        if let (relID, handle) = hitTestSelectedRelationshipHandle(at: cp) {
            interaction = .draggingRelationshipHandle(relID: relID, handle: handle, beforeMap: controller.map)
            NSCursor.crosshair.set()
            return
        }

        // Collapse / Expand badge
        if let badgeID = hitTestBadge(at: cp) {
            controller.toggleCollapse([badgeID])
            return
        }

        // Bubble left/right edge width resize (double-click resets to Auto)
        if let (edgeNodeID, edge) = hitTestBubbleEdge(at: cp),
           let nl = layoutResult.nodes[edgeNodeID] {
            if !controller.selectedIDs.contains(edgeNodeID) {
                controller.select(edgeNodeID)
            } else {
                controller.primarySelectedID = edgeNodeID
                controller.selectedTopicItem = nil
            }
            if event.clickCount == 2 {
                controller.resetNodeWidth(on: [edgeNodeID])
                needsDisplay = true
                return
            }
            let isCentered = (edgeNodeID == controller.map.rootID || controller.map.layout.isOrgChart || controller.map.layout == .venn)
            interaction = .resizingNodeWidth(
                nodeID: edgeNodeID,
                edge: edge,
                startCanvas: cp,
                initialWidth: nl.frame.width,
                isCentered: isCentered,
                beforeMap: controller.map
            )
            NSCursor.resizeLeftRight.set()
            needsDisplay = true
            return
        }

        // Node hit (check inline interactive badges first!)
        if let nodeID = hitTestNode(at: cp) {
            if let zones = nodeHitZones[nodeID] {
                if let cb = zones.taskCheckboxRect, cb.contains(cp) {
                    controller.toggleTaskDone(for: nodeID)
                    return
                }
                if let nb = zones.notesBadgeRect, nb.contains(cp) {
                    controller.select(nodeID)
                    controller.showInspector = true
                    controller.inspectorTab = .notes
                    return
                }
                // Hero banner image: single-click selects (with resize handle), double-click toggles Quick Look
                if let hr = zones.heroImageRect, hr.contains(cp) {
                    controller.selectTopicItem(.heroImage(nodeID: nodeID))
                    if event.clickCount == 2, let url = controller.openSelectedTopicItem() {
                        toggleQuickLookPanel(for: url)
                    }
                    needsDisplay = true
                    return
                }
                // Attachment thumbnails: single-click selects (no auto Quick Look; shows resize handle), double-click opens workbench
                if let (attID, _) = zones.attachmentThumbRects.first(where: { $0.value.contains(cp) }),
                   let node = controller.map.nodes[nodeID],
                   let att = node.attachments.first(where: { $0.id == attID }) {
                    controller.selectTopicItem(.attachment(nodeID: nodeID, attachmentID: attID))
                    if event.clickCount == 2 {
                        if controller.resolveAttachment(att, on: nodeID).isAvailable {
                            controller.openDocumentWorkbench(for: att, on: nodeID)
                        } else {
                            controller.showInspector = true
                            controller.inspectorTab = .files
                        }
                    }
                    needsDisplay = true
                    return
                }
                if let ov = zones.overflowFilesRect, ov.contains(cp) {
                    controller.select(nodeID)
                    controller.showInspector = true
                    controller.inspectorTab = .files
                    return
                }
                // Embedded email card: single-click selects, double-click opens reader
                if let (emailID, _) = zones.emailRects.first(where: { $0.value.contains(cp) }),
                   let email = controller.map.nodes[nodeID]?.emails.first(where: { $0.id == emailID }) {
                    controller.selectTopicItem(.email(nodeID: nodeID, emailID: emailID))
                    if event.clickCount == 2 {
                        controller.openEmailReader(for: email, on: nodeID)
                    }
                    needsDisplay = true
                    return
                }
                // Embedded mail folder: single-click selects (with resize handle), double-click opens folder browser
                if let (folderID, _) = zones.folderRects.first(where: { $0.value.contains(cp) }),
                   let folder = controller.map.nodes[nodeID]?.mailFolders.first(where: { $0.id == folderID }) {
                    controller.selectTopicItem(.mailFolder(nodeID: nodeID, folderID: folderID))
                    if event.clickCount == 2 {
                        controller.openMailFolderBrowser(for: folder, on: nodeID)
                    }
                    needsDisplay = true
                    return
                }
                // Cream To-Do card: single-click selects, double-click opens full To-Do editor
                if let tr = zones.todoCardRect, tr.contains(cp), controller.map.nodes[nodeID]?.task != nil {
                    controller.selectTopicItem(.todo(nodeID: nodeID))
                    if event.clickCount == 2 {
                        controller.activeTodoEditor = ActiveTodoEditor(nodeID: nodeID)
                    }
                    needsDisplay = true
                    return
                }
                // Calendar event card: single-click selects, double-click opens Calendar in PilotMail
                if let (eventID, _) = zones.calendarRects.first(where: { $0.value.contains(cp) }),
                   let ev = controller.map.nodes[nodeID]?.calendarEvents.first(where: { $0.id == eventID }) {
                    controller.selectTopicItem(.calendarEvent(nodeID: nodeID, eventID: eventID))
                    if event.clickCount == 2 {
                        controller.openCalendarEventInPilotMail(ev)
                    }
                    needsDisplay = true
                    return
                }
                if let lb = zones.linksBadgeRect, lb.contains(cp), let node = controller.map.nodes[nodeID], !node.links.isEmpty {
                    if node.links.count == 1 {
                        controller.openLink(node.links[0])
                    } else {
                        let m = NSMenu()
                        for link in node.links {
                            let item = m.addItem(withTitle: link.title, action: #selector(openMenuLink(_:)), keyEquivalent: "")
                            item.target = self
                            item.representedObject = link
                        }
                        NSMenu.popUpContextMenu(m, with: event, for: self)
                    }
                    return
                }
            }

            if event.clickCount == 2 {
                controller.beginEditing(nodeID)
                return
            }
            let extending = mods.contains(.command) || mods.contains(.shift)
            if extending {
                controller.select(nodeID, extending: true)
            } else if !controller.selectedIDs.contains(nodeID) {
                controller.select(nodeID, extending: false)
            } else {
                controller.primarySelectedID = nodeID
                controller.selectedRelationshipID = nil
                controller.clearPreviewSelection()
            }

            if nodeID != controller.map.rootID {
                let moving = controller.map.topLevelIDs(from: controller.selectedIDs)
                interaction = .potentialNodeDrag(nodeID: nodeID, startView: vp, startCanvas: cp, movingIDs: moving)
            }
            needsDisplay = true
            return
        }

        // Summary bracket hit (single-click selects its summary topic so Delete removes bracket + topic)
        if let sb = hitTestSummaryBracket(at: cp) {
            controller.select(sb.summaryTopicID)
            needsDisplay = true
            return
        }

        // Relationship hit
        if let relID = hitTestRelationship(at: cp) {
            controller.selectRelationship(relID)
            needsDisplay = true
            return
        }

        // Empty canvas → double-click creates a Floating Topic; drag draws marquee selection
        if event.clickCount == 2 {
            controller.addFloatingTopic(at: Point2D(cp), beginEdit: true)
            needsDisplay = true
            return
        }
        let initial: Set<UUID> = (mods.contains(.command) || mods.contains(.shift)) ? controller.selectedIDs : []
        preMarqueeSelection = controller.selectedIDs
        interaction = .marquee(startCanvas: cp, currentCanvas: cp, initialSelection: initial)
        needsDisplay = true
    }

    @objc private func openMenuLink(_ sender: NSMenuItem) {
        if let link = sender.representedObject as? TopicLink {
            controller?.openLink(link)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let controller else { return }
        let vp = convert(event.locationInWindow, from: nil)
        let cp = viewToCanvas(vp)

        if chordPanDraining && !chordPanActive { return }

        switch interaction {
        case .none:
            break
        case .panning(let startPt, let startPan):
            controller.panOffset = CGPoint(x: startPan.x + (vp.x - startPt.x), y: startPan.y + (vp.y - startPt.y))
            needsDisplay = true
        case .marquee(let startCanvas, _, let initial):
            interaction = .marquee(startCanvas: startCanvas, currentCanvas: cp, initialSelection: initial)
            let rect = Rect2D(
                x: Double(min(startCanvas.x, cp.x)),
                y: Double(min(startCanvas.y, cp.y)),
                width: Double(abs(cp.x - startCanvas.x)),
                height: Double(abs(cp.y - startCanvas.y))
            )
            var sel = initial
            for nl in layoutResult.orderedNodes {
                if nl.frame.intersects(rect) { sel.insert(nl.id) }
            }
            if !sel.isEmpty { controller.setSelection(sel) }
            needsDisplay = true
        case .potentialNodeDrag(let nodeID, let startView, let startCanvas, let movingIDs):
            if hypot(vp.x - startView.x, vp.y - startView.y) > 5 {
                if movingIDs.count == 1,
                   controller.map.floatingRootIDs.contains(nodeID),
                   let origin = controller.map.nodes[nodeID]?.floatingOrigin {
                    interaction = .draggingFloatingTopic(
                        nodeID: nodeID,
                        startCanvas: startCanvas,
                        initialOrigin: origin,
                        beforeMap: controller.map
                    )
                } else if movingIDs.count == 1,
                          let node = controller.map.nodes[nodeID],
                          node.isCallout,
                          let parentID = node.parentID,
                          let pFrame = layoutResult.nodes[parentID]?.frame,
                          let cFrame = layoutResult.nodes[nodeID]?.frame {
                    let initialOffset = node.manualOffset ?? Point2D(
                        x: cFrame.midX - pFrame.midX,
                        y: cFrame.midY - pFrame.midY
                    )
                    interaction = .draggingCallout(
                        nodeID: nodeID,
                        parentID: parentID,
                        startCanvas: startCanvas,
                        initialOffset: initialOffset,
                        beforeMap: controller.map
                    )
                } else {
                    let drop = computeDropTarget(at: cp, movingIDs: movingIDs)
                    interaction = .draggingNodes(movingIDs: movingIDs, currentCanvas: cp, dropTarget: drop)
                }
                needsDisplay = true
            }
        case .draggingFloatingTopic(let nodeID, let startCanvas, let initialOrigin, _):
            let newOrigin = Point2D(
                x: initialOrigin.x + Double(cp.x - startCanvas.x),
                y: initialOrigin.y + Double(cp.y - startCanvas.y)
            )
            controller.previewMoveFloatingTopic(nodeID, to: newOrigin)
            needsDisplay = true
        case .draggingCallout(let nodeID, _, let startCanvas, let initialOffset, _):
            let newOffset = Point2D(
                x: initialOffset.x + Double(cp.x - startCanvas.x),
                y: initialOffset.y + Double(cp.y - startCanvas.y)
            )
            controller.previewMoveCallout(nodeID, offset: newOffset)
            needsDisplay = true
        case .draggingNodes(let movingIDs, _, _):
            let drop = computeDropTarget(at: cp, movingIDs: movingIDs)
            interaction = .draggingNodes(movingIDs: movingIDs, currentCanvas: cp, dropTarget: drop)
            needsDisplay = true
        case .draggingRelationshipHandle(let relID, let handle, _):
            guard let rel = controller.map.relationships.first(where: { $0.id == relID }),
                  let rl = layoutResult.relationships.first(where: { $0.id == relID }),
                  let fromNode = layoutResult.nodes[rel.fromID],
                  let toNode = layoutResult.nodes[rel.toID] else { break }
            let dragPt = Point2D(cp)
            switch handle {
            case .start:
                let newAnchor = LayoutEngine.normalizedAnchor(for: dragPt, on: fromNode.frame)
                controller.previewRelationshipGeometry(relID, startAnchor: newAnchor, endAnchor: rel.endAnchor, controlOffset: rel.controlOffset)
            case .end:
                let newAnchor = LayoutEngine.normalizedAnchor(for: dragPt, on: toNode.frame)
                controller.previewRelationshipGeometry(relID, startAnchor: rel.startAnchor, endAnchor: newAnchor, controlOffset: rel.controlOffset)
            case .midpoint:
                let chordMidX = (rl.start.x + rl.end.x) / 2.0
                let chordMidY = (rl.start.y + rl.end.y) / 2.0
                let adjustedY = (rl.label?.isEmpty == false) ? dragPt.y + 16.0 : dragPt.y
                let newOffset = Point2D(x: dragPt.x - chordMidX, y: adjustedY - chordMidY)
                controller.previewRelationshipGeometry(relID, startAnchor: rel.startAnchor, endAnchor: rel.endAnchor, controlOffset: newOffset)
            }
            needsDisplay = true
        case .resizingItem(let target, let startCanvas, let initialSize, let aspectRatio, _):
            let dx = Double(cp.x - startCanvas.x)
            let dy = Double(cp.y - startCanvas.y)
            let delta = abs(dx) >= abs(dy) ? dx : dy * aspectRatio
            controller.previewItemResize(target, newPrimarySize: initialSize + delta)
            needsDisplay = true
        case .resizingNodeWidth(let nodeID, let edge, let startCanvas, let initialWidth, let isCentered, _):
            let signedDx = (edge == .right) ? Double(cp.x - startCanvas.x) : Double(startCanvas.x - cp.x)
            let delta = isCentered ? signedDx * 2.0 : signedDx
            controller.previewNodeWidth(nodeID, width: initialWidth + delta)
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let controller else { return }
        isLeftButtonDown = false

        if chordPanActive {
            endChordPanIfNeeded(otherButtonStillDown: isRightButtonDown)
            if !isLeftButtonDown && !isRightButtonDown { chordPanDraining = false }
            return
        }
        if chordPanDraining {
            if !isLeftButtonDown && !isRightButtonDown { chordPanDraining = false }
            return
        }

        switch interaction {
        case .panning:
            NSCursor.arrow.set()
        case .draggingNodes(let movingIDs, _, let dropTarget):
            if let drop = dropTarget {
                controller.reparent(ids: movingIDs, to: drop.parentID, atIndex: drop.insertIndex, side: drop.side)
            }
        case .draggingFloatingTopic(_, _, _, let beforeMap):
            controller.commitMoveFloatingTopic(beforeMap: beforeMap)
        case .draggingCallout(_, _, _, _, let beforeMap):
            controller.commitMoveCallout(beforeMap: beforeMap)
        case .draggingRelationshipHandle(_, _, let beforeMap):
            controller.commitRelationshipGeometry(beforeMap: beforeMap)
            NSCursor.arrow.set()
        case .resizingItem(_, _, _, _, let beforeMap):
            controller.commitItemResize(beforeMap: beforeMap, actionName: "Resize Item")
            NSCursor.arrow.set()
        case .resizingNodeWidth(_, _, _, _, _, let beforeMap):
            controller.commitNodeWidth(beforeMap: beforeMap)
            NSCursor.arrow.set()
        case .marquee(let start, let current, _):
            if hypot(current.x - start.x, current.y - start.y) < 3 {
                controller.select(controller.map.rootID)
            }
        default:
            break
        }
        preMarqueeSelection = nil
        interaction = .none
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        isRightButtonDown = true
        let vp = convert(event.locationInWindow, from: nil)
        rightDownViewPoint = vp
        if isLeftButtonDown || (NSEvent.pressedMouseButtons & 1) != 0 {
            beginChordPan(at: vp)
        }
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard case .panning(let startPt, let startPan) = interaction, let controller else { return }
        let vp = convert(event.locationInWindow, from: nil)
        controller.panOffset = CGPoint(x: startPan.x + (vp.x - startPt.x), y: startPan.y + (vp.y - startPt.y))
        needsDisplay = true
    }

    override func rightMouseUp(with event: NSEvent) {
        isRightButtonDown = false
        let vp = convert(event.locationInWindow, from: nil)

        if chordPanActive {
            endChordPanIfNeeded(otherButtonStillDown: isLeftButtonDown)
            if !isLeftButtonDown && !isRightButtonDown { chordPanDraining = false }
            return
        }
        if chordPanDraining {
            if !isLeftButtonDown && !isRightButtonDown { chordPanDraining = false }
            return
        }

        if hypot(vp.x - rightDownViewPoint.x, vp.y - rightDownViewPoint.y) < 6,
           let menu = buildContextMenu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 {
            let vp = convert(event.locationInWindow, from: nil)
            interaction = .panning(startPoint: vp, startPan: pan)
            NSCursor.closedHand.set()
        }
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard case .panning(let startPt, let startPan) = interaction, let controller else { return }
        let vp = convert(event.locationInWindow, from: nil)
        controller.panOffset = CGPoint(x: startPan.x + (vp.x - startPt.x), y: startPan.y + (vp.y - startPt.y))
        needsDisplay = true
    }

    override func otherMouseUp(with event: NSEvent) {
        if case .panning = interaction {
            interaction = .none
            NSCursor.arrow.set()
        }
    }

    // MARK: - Mousewheel Zoom Toward Pointer & Trackpad Two-Finger Pan

    override func scrollWheel(with event: NSEvent) {
        guard let controller else { return }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if !event.hasPreciseScrollingDeltas {
            // Physical mouse wheel: roll UP zooms IN toward pointer, roll DOWN zooms OUT away from pointer
            let normalized = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
            let clamped = max(-4.0, min(4.0, normalized))
            guard abs(clamped) > 0.001 else { return }
            let vp = convert(event.locationInWindow, from: nil)
            applyZoom(factor: pow(1.12, clamped), anchorViewPoint: vp)
            return
        }

        if mods.contains(.command) || mods.contains(.option) {
            let vp = convert(event.locationInWindow, from: nil)
            let factor = exp(event.scrollingDeltaY * 0.012)
            applyZoom(factor: factor, anchorViewPoint: vp)
            return
        }

        // Trackpad two-finger scroll pans smoothly
        controller.panOffset = CGPoint(
            x: pan.x + event.scrollingDeltaX,
            y: pan.y + event.scrollingDeltaY
        )
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        let vp = convert(event.locationInWindow, from: nil)
        applyZoom(factor: 1.0 + event.magnification, anchorViewPoint: vp)
    }

    private func applyZoom(factor: CGFloat, anchorViewPoint vp: CGPoint) {
        guard let controller else { return }
        let oldZoom = zoom
        let newZoom = min(max(oldZoom * factor, 0.2), 3.0)
        guard abs(newZoom - oldZoom) > 0.0001 else { return }
        let anchorCanvas = viewToCanvas(vp)
        controller.zoomScale = newZoom
        controller.panOffset = CGPoint(
            x: vp.x - bounds.width / 2 - anchorCanvas.x * newZoom,
            y: vp.y - bounds.height / 2 - anchorCanvas.y * newZoom
        )
        needsDisplay = true
    }

    // MARK: - Keyboard Handling (layout-independent)

    override func keyDown(with event: NSEvent) {
        guard let controller, controller.editingNodeID == nil else {
            super.keyDown(with: event)
            return
        }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers ?? ""

        if chars == " " {
            if mods.contains(.option) { controller.toggleCollapse(); return }
            if !mods.contains(.command) && !mods.contains(.control) {
                if controller.selectedTopicItem != nil {
                    if let url = controller.openSelectedTopicItem() {
                        toggleQuickLookPanel(for: url)
                    }
                    return
                }
                controller.beginEditing()
                return
            }
        }

        if let scalar = chars.unicodeScalars.first {
            switch Int(scalar.value) {
            case 9: // Tab
                controller.addChild(beginEdit: true)
            case 13, 3: // Return / Enter
                controller.addSibling(beginEdit: true)
            case NSF2FunctionKey:
                controller.beginEditing()
            case 127, 8, NSDeleteFunctionKey: // Backspace / Delete
                controller.deleteSelected()
            case 27: // Escape
                controller.clearExtraSelection()
            case NSLeftArrowFunctionKey:
                controller.navigate(.left)
            case NSRightArrowFunctionKey:
                controller.navigate(.right)
            case NSDownArrowFunctionKey:
                controller.navigate(.down)
            case NSUpArrowFunctionKey:
                controller.navigate(.up)
            case 47: // "/"
                controller.toggleCollapse()
            default:
                super.keyDown(with: event)
            }
        } else {
            super.keyDown(with: event)
        }
    }

    // MARK: - VoiceOver / Accessibility Support

    override func isAccessibilityElement() -> Bool { false }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityLabel() -> String? {
        controller?.map.title ?? "Mind Map Canvas"
    }

    override func accessibilityChildren() -> [Any]? {
        guard let controller else { return nil }
        let viewVisible = bounds
        var elements: [CanvasNodeAccessibilityElement] = []
        elements.reserveCapacity(min(layoutResult.orderedNodes.count, 120))
        for nl in layoutResult.orderedNodes {
            guard let node = controller.map.nodes[nl.id] else { continue }
            let viewRect = CGRect(
                x: CGFloat(nl.frame.x) * zoom + pan.x + bounds.width / 2,
                y: CGFloat(nl.frame.y) * zoom + pan.y + bounds.height / 2,
                width: CGFloat(nl.frame.width) * zoom,
                height: CGFloat(nl.frame.height) * zoom
            )
            if !viewRect.intersects(viewVisible) { continue }
            let elem = CanvasNodeAccessibilityElement(
                parent: self,
                onPress: { [weak self, weak controller] in
                    Task { @MainActor in
                        controller?.select(nl.id)
                        self?.needsDisplay = true
                    }
                }
            )
            elem.setAccessibilityRole(.button)
            var parts = [node.title]
            if let task = node.task {
                parts.append(task.isDone ? "completed task" : "task")
            }
            if !(node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                parts.append("has notes")
            }
            if !node.attachments.isEmpty {
                let n = node.attachments.count
                parts.append("\(n) \(n == 1 ? "file" : "files")")
            }
            if !node.emails.isEmpty {
                let n = node.emails.count
                parts.append("\(n) \(n == 1 ? "email" : "emails")")
            }
            elem.setAccessibilityLabel(parts.joined(separator: ", "))
            elem.setAccessibilitySelected(controller.selectedIDs.contains(nl.id))
            let winRect = convert(viewRect, to: nil)
            let screenRect = window?.convertToScreen(winRect) ?? winRect
            elem.setAccessibilityFrame(screenRect)
            elements.append(elem)
            if elements.count >= 250 { break }
        }
        return elements
    }

    // MARK: - Context Menu

    private func buildContextMenu(for event: NSEvent) -> NSMenu? {
        guard let controller else { return nil }
        let vp = convert(event.locationInWindow, from: nil)
        let cp = viewToCanvas(vp)
        let menu = NSMenu()

        if let nodeID = hitTestNode(at: cp) {
            if !controller.selectedIDs.contains(nodeID) {
                controller.select(nodeID)
                needsDisplay = true
            }
            let isRoot = (nodeID == controller.map.rootID)
            let node = controller.map.nodes[nodeID]
            let hasKids = !(node?.childIDs.isEmpty ?? true)

            let addItem = menu.addItem(withTitle: "Add Subtopic", action: #selector(ctxAddChild), keyEquivalent: "")
            addItem.target = self
            if !isRoot {
                let sibItem = menu.addItem(withTitle: "Add Sibling", action: #selector(ctxAddSibling), keyEquivalent: "")
                sibItem.target = self
            }
            let editItem = menu.addItem(withTitle: "Edit Title", action: #selector(ctxEditTitle), keyEquivalent: "")
            editItem.target = self
            if hasKids && !isRoot {
                let colItem = menu.addItem(withTitle: (node?.isCollapsed == true) ? "Expand Branch" : "Collapse Branch", action: #selector(ctxToggleCollapse), keyEquivalent: "")
                colItem.target = self
            }

            menu.addItem(.separator())
            let bItem = menu.addItem(withTitle: controller.map.boundary(for: nodeID) != nil ? "Remove Boundary" : "Add Boundary", action: #selector(ctxToggleBoundary), keyEquivalent: "")
            bItem.target = self
            let relItem = menu.addItem(withTitle: "Connect Relationship →", action: #selector(ctxConnectRel), keyEquivalent: "")
            relItem.target = self
            let fpItem = menu.addItem(withTitle: "Copy Style (Format Painter)", action: #selector(ctxFormatPainter), keyEquivalent: "")
            fpItem.target = self
            if node?.customWidth != nil {
                let resetWItem = menu.addItem(withTitle: "Reset Bubble Width to Auto", action: #selector(ctxResetBubbleWidth), keyEquivalent: "")
                resetWItem.target = self
            }
            let taskItem = menu.addItem(withTitle: (node?.task?.isDone == true) ? "Mark Task Not Done" : "Toggle Task / Done", action: #selector(ctxToggleTask), keyEquivalent: "")
            taskItem.target = self
            let noteItem = menu.addItem(withTitle: "Open Notes", action: #selector(ctxOpenNotes), keyEquivalent: "")
            noteItem.target = self
            let propsItem = menu.addItem(withTitle: "Properties & Formulas…", action: #selector(ctxOpenProperties), keyEquivalent: "")
            propsItem.target = self
            let mailItem = menu.addItem(withTitle: "Attach from PilotMail…", action: #selector(ctxAttachPilotMail), keyEquivalent: "")
            mailItem.target = self

            menu.addItem(.separator())
            if node?.isCallout == true {
                let resetCallout = menu.addItem(withTitle: "Reset Callout Position", action: #selector(ctxResetCallout(_:)), keyEquivalent: "")
                resetCallout.target = self
                resetCallout.representedObject = nodeID
            }
            if node?.isSummary == true,
               let summary = controller.map.summaries.first(where: { $0.summaryTopicID == nodeID }) {
                let delSum = menu.addItem(withTitle: "Delete Summary Bracket", action: #selector(ctxDeleteSummary(_:)), keyEquivalent: "")
                delSum.target = self
                delSum.representedObject = summary.id
            }
            let calloutItem = menu.addItem(withTitle: "Add Callout", action: #selector(ctxAddCallout), keyEquivalent: "")
            calloutItem.target = self
            if !isRoot {
                let sumItem = menu.addItem(withTitle: "Add Summary Bracket", action: #selector(ctxAddSummary), keyEquivalent: "")
                sumItem.target = self
                let focusItem = menu.addItem(withTitle: "Focus on Branch (Drill Down)", action: #selector(ctxFocusBranch), keyEquivalent: "")
                focusItem.target = self
            }
            let splitItem = menu.addItem(withTitle: "Split Topic into Subtopics", action: #selector(ctxSplit), keyEquivalent: "")
            splitItem.target = self
            if controller.selectedIDs.count >= 2 {
                let mergeItem = menu.addItem(withTitle: "Merge Selected Topics", action: #selector(ctxMerge), keyEquivalent: "")
                mergeItem.target = self
            }

            menu.addItem(.separator())
            if !isRoot {
                let dupItem = menu.addItem(withTitle: "Duplicate", action: #selector(ctxDuplicate), keyEquivalent: "")
                dupItem.target = self
            }
            let copyItem = menu.addItem(withTitle: "Copy", action: #selector(ctxCopy), keyEquivalent: "")
            copyItem.target = self
            let pasteItem = menu.addItem(withTitle: "Paste", action: #selector(ctxPaste), keyEquivalent: "")
            pasteItem.target = self

            if !isRoot {
                menu.addItem(.separator())
                let delItem = menu.addItem(
                    withTitle: controller.selectedIDs.count > 1 ? "Delete Selected Topics" : "Delete Topic",
                    action: #selector(ctxDelete),
                    keyEquivalent: ""
                )
                delItem.target = self
            }
        } else if let sb = hitTestSummaryBracket(at: cp) {
            controller.select(sb.summaryTopicID)
            let delSum = menu.addItem(withTitle: "Delete Summary Bracket", action: #selector(ctxDeleteSummary(_:)), keyEquivalent: "")
            delSum.target = self
            delSum.representedObject = sb.id
        } else if let relID = hitTestRelationship(at: cp) {
            controller.selectRelationship(relID)
            let delItem = menu.addItem(withTitle: "Delete Relationship", action: #selector(ctxDeleteRel), keyEquivalent: "")
            delItem.target = self
        } else {
            let addMain = menu.addItem(withTitle: "Add Main Topic", action: #selector(ctxAddMainTopic), keyEquivalent: "")
            addMain.target = self
            let addFloat = menu.addItem(withTitle: "Add Floating Topic Here", action: #selector(ctxAddFloating), keyEquivalent: "")
            addFloat.target = self
            addFloat.representedObject = NSValue(point: cp)
            let balItem = menu.addItem(withTitle: "Balance Map", action: #selector(ctxBalance), keyEquivalent: "")
            balItem.target = self
            menu.addItem(.separator())
            let fitItem = menu.addItem(withTitle: "Fit to Window", action: #selector(ctxFit), keyEquivalent: "")
            fitItem.target = self
            let resetItem = menu.addItem(withTitle: "Reset Zoom (100%)", action: #selector(ctxResetZoom), keyEquivalent: "")
            resetItem.target = self
        }
        return menu
    }

    @objc private func ctxAddChild() { controller?.addChild(beginEdit: true) }
    @objc private func ctxAddSibling() { controller?.addSibling(beginEdit: true) }
    @objc private func ctxAddMainTopic() { controller?.addChild(to: controller?.map.rootID, beginEdit: true) }
    @objc private func ctxEditTitle() { controller?.beginEditing() }
    @objc private func ctxToggleCollapse() { controller?.toggleCollapse() }
    @objc private func ctxToggleBoundary() { controller?.toggleBoundaryOnSelected() }
    @objc private func ctxConnectRel() { controller?.beginConnectingRelationship() }
    @objc private func ctxFormatPainter() { controller?.toggleFormatPainter() }
    @objc private func ctxResetBubbleWidth() { controller?.resetNodeWidth() }
    @objc private func ctxToggleTask() { if let id = controller?.primarySelectedID { controller?.toggleTaskDone(for: id) } }
    @objc private func ctxOpenNotes() { controller?.showInspector = true; controller?.inspectorTab = .notes }
    @objc private func ctxOpenProperties() { controller?.showInspector = true; controller?.inspectorTab = .data }
    @objc private func ctxAttachPilotMail() { controller?.showPilotMailPicker = true }
    @objc private func ctxAddCallout() { controller?.addCalloutOnSelected() }
    @objc private func ctxResetCallout(_ sender: NSMenuItem) {
        if let nid = sender.representedObject as? UUID {
            controller?.resetCalloutPosition(nid)
        }
    }
    @objc private func ctxDeleteSummary(_ sender: NSMenuItem) {
        if let sid = sender.representedObject as? UUID {
            controller?.deleteSummary(id: sid)
        }
    }
    @objc private func ctxAddSummary() { controller?.addSummaryBracketOnSelected() }
    @objc private func ctxFocusBranch() { controller?.focusOnSelectedBranch() }
    @objc private func ctxSplit() { controller?.splitSelectedTopic() }
    @objc private func ctxMerge() { controller?.mergeSelectedTopics() }
    @objc private func ctxBalance() { controller?.balanceMap() }
    @objc private func ctxAddFloating(_ sender: NSMenuItem) {
        if let ptVal = sender.representedObject as? NSValue {
            controller?.addFloatingTopic(at: Point2D(ptVal.pointValue), beginEdit: true)
        }
    }
    @objc private func ctxDuplicate() { controller?.duplicateSelected() }
    @objc private func ctxCopy() { controller?.copySelectedToPasteboard() }
    @objc private func ctxPaste() { controller?.pasteFromPasteboard() }
    @objc private func ctxDelete() { controller?.deleteSelected() }
    @objc private func ctxDeleteRel() { if let rid = controller?.selectedRelationshipID { controller?.deleteRelationship(rid) } }
    @objc private func ctxFit() { fitToWindow() }
    @objc private func ctxResetZoom() { controller?.resetZoom(); needsDisplay = true }

    // MARK: - Quick Look Preview Panel (Spacebar on Selected Thumbnail)

    private func toggleQuickLookPanel(for url: URL) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible && quickLookPreviewURL == url {
            panel.orderOut(nil)
            return
        }
        quickLookPreviewURL = url
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = self
            panel.delegate = self
        }
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = nil
            panel.delegate = nil
        }
    }
}

extension MindMapCanvasNSView: @preconcurrency QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        quickLookPreviewURL != nil ? 1 : 0
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        quickLookPreviewURL as NSURL?
    }
}

private final class CanvasNodeAccessibilityElement: NSAccessibilityElement, @unchecked Sendable {
    private let onPress: @Sendable () -> Void

    init(parent: MindMapCanvasNSView, onPress: @escaping @Sendable () -> Void) {
        self.onPress = onPress
        super.init()
        setAccessibilityParent(parent)
    }

    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }
}
