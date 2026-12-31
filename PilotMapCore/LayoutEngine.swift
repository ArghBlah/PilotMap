import Foundation

public enum NavDirection: Sendable {
    case up, down, left, right
}

public struct NodeLayout: Equatable, Sendable {
    public var id: UUID
    public var frame: Rect2D
    public var depth: Int
    public var side: BranchSide
    public var branchColorIndex: Int
    public var isCollapsed: Bool
    public var hiddenDescendantCount: Int
    public var hasChildren: Bool
    public var parentID: UUID?
    public var collapseBadgeRect: Rect2D?

    public init(
        id: UUID,
        frame: Rect2D,
        depth: Int,
        side: BranchSide,
        branchColorIndex: Int,
        isCollapsed: Bool,
        hiddenDescendantCount: Int,
        hasChildren: Bool,
        parentID: UUID?,
        collapseBadgeRect: Rect2D?
    ) {
        self.id = id
        self.frame = frame
        self.depth = depth
        self.side = side
        self.branchColorIndex = branchColorIndex
        self.isCollapsed = isCollapsed
        self.hiddenDescendantCount = hiddenDescendantCount
        self.hasChildren = hasChildren
        self.parentID = parentID
        self.collapseBadgeRect = collapseBadgeRect
    }
}

public struct EdgeLayout: Equatable, Sendable {
    public var parentID: UUID
    public var childID: UUID
    public var from: Point2D
    public var to: Point2D
    public var control1: Point2D
    public var control2: Point2D
    public var isOrthogonal: Bool
    public var lineStyle: BranchLineStyle
    public var isDashed: Bool
    public var colorHex: String?
    public var branchColorIndex: Int
    public var depth: Int
    public var hasArrowhead: Bool

    public init(
        parentID: UUID,
        childID: UUID,
        from: Point2D,
        to: Point2D,
        control1: Point2D,
        control2: Point2D,
        isOrthogonal: Bool,
        lineStyle: BranchLineStyle = .curved,
        isDashed: Bool = false,
        colorHex: String? = nil,
        branchColorIndex: Int,
        depth: Int,
        hasArrowhead: Bool = false
    ) {
        self.parentID = parentID
        self.childID = childID
        self.from = from
        self.to = to
        self.control1 = control1
        self.control2 = control2
        self.isOrthogonal = isOrthogonal
        self.lineStyle = lineStyle
        self.isDashed = isDashed
        self.colorHex = colorHex
        self.branchColorIndex = branchColorIndex
        self.depth = depth
        self.hasArrowhead = hasArrowhead
    }
}

public struct BoundaryLayout: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var topicID: UUID
    public var frame: Rect2D
    public var label: String?
    public var colorHex: String?
    public var shape: BoundaryShape

    public init(id: UUID, topicID: UUID, frame: Rect2D, label: String?, colorHex: String?, shape: BoundaryShape) {
        self.id = id
        self.topicID = topicID
        self.frame = frame
        self.label = label
        self.colorHex = colorHex
        self.shape = shape
    }
}

public struct RelationshipLayout: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var fromID: UUID
    public var toID: UUID
    public var start: Point2D
    public var end: Point2D
    public var control: Point2D
    public var midpoint: Point2D
    public var label: String?
    public var colorHex: String?
    public var isDashed: Bool
    public var arrowStyle: RelationshipArrowStyle

    public init(
        id: UUID,
        fromID: UUID,
        toID: UUID,
        start: Point2D,
        end: Point2D,
        control: Point2D,
        midpoint: Point2D,
        label: String?,
        colorHex: String?,
        isDashed: Bool,
        arrowStyle: RelationshipArrowStyle
    ) {
        self.id = id
        self.fromID = fromID
        self.toID = toID
        self.start = start
        self.end = end
        self.control = control
        self.midpoint = midpoint
        self.label = label
        self.colorHex = colorHex
        self.isDashed = isDashed
        self.arrowStyle = arrowStyle
    }
}

public struct CalloutLayout: Equatable, Sendable {
    public var nodeID: UUID
    public var parentID: UUID
    public var anchor: Point2D
    public var frame: Rect2D

    public init(nodeID: UUID, parentID: UUID, anchor: Point2D, frame: Rect2D) {
        self.nodeID = nodeID
        self.parentID = parentID
        self.anchor = anchor
        self.frame = frame
    }
}

public struct SummaryBracketLayout: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var side: BranchSide
    public var bracketRect: Rect2D
    public var tip: Point2D
    public var summaryTopicID: UUID
    public var colorHex: String?

    public init(id: UUID, side: BranchSide, bracketRect: Rect2D, tip: Point2D, summaryTopicID: UUID, colorHex: String?) {
        self.id = id
        self.side = side
        self.bracketRect = bracketRect
        self.tip = tip
        self.summaryTopicID = summaryTopicID
        self.colorHex = colorHex
    }
}

public struct DiagramSpineLayout: Equatable, Sendable {
    public var from: Point2D
    public var to: Point2D
    public var hasArrowhead: Bool
    public var colorHex: String?

    public init(from: Point2D, to: Point2D, hasArrowhead: Bool = true, colorHex: String? = nil) {
        self.from = from
        self.to = to
        self.hasArrowhead = hasArrowhead
        self.colorHex = colorHex
    }
}

public struct SwimLaneLayout: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var headerRect: Rect2D
    public var laneRect: Rect2D
    public var colorHex: String?

    public init(id: UUID, title: String, headerRect: Rect2D, laneRect: Rect2D, colorHex: String? = nil) {
        self.id = id
        self.title = title
        self.headerRect = headerRect
        self.laneRect = laneRect
        self.colorHex = colorHex
    }
}

public struct VennCircleLayout: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var center: Point2D
    public var radius: Double
    public var colorHex: String?

    public init(id: UUID, center: Point2D, radius: Double, colorHex: String? = nil) {
        self.id = id
        self.center = center
        self.radius = radius
        self.colorHex = colorHex
    }
}

public struct MapLayoutResult: Equatable, Sendable {
    public var nodes: [UUID: NodeLayout]
    public var orderedNodes: [NodeLayout]
    public var edges: [EdgeLayout]
    public var boundaries: [BoundaryLayout]
    public var relationships: [RelationshipLayout]
    public var callouts: [CalloutLayout]
    public var summaryBrackets: [SummaryBracketLayout]
    public var spines: [DiagramSpineLayout]
    public var swimLanes: [SwimLaneLayout]
    public var vennCircles: [VennCircleLayout]
    public var bounds: Rect2D

    public static let empty = MapLayoutResult(nodes: [:], orderedNodes: [], edges: [], boundaries: [], relationships: [], callouts: [], summaryBrackets: [], spines: [], swimLanes: [], vennCircles: [], bounds: .zero)

    public init(
        nodes: [UUID: NodeLayout],
        orderedNodes: [NodeLayout],
        edges: [EdgeLayout],
        boundaries: [BoundaryLayout] = [],
        relationships: [RelationshipLayout] = [],
        callouts: [CalloutLayout] = [],
        summaryBrackets: [SummaryBracketLayout] = [],
        spines: [DiagramSpineLayout] = [],
        swimLanes: [SwimLaneLayout] = [],
        vennCircles: [VennCircleLayout] = [],
        bounds: Rect2D
    ) {
        self.nodes = nodes
        self.orderedNodes = orderedNodes
        self.edges = edges
        self.boundaries = boundaries
        self.relationships = relationships
        self.callouts = callouts
        self.summaryBrackets = summaryBrackets
        self.spines = spines
        self.swimLanes = swimLanes
        self.vennCircles = vennCircles
        self.bounds = bounds
    }
}

public struct LayoutConfig: Sendable {
    public var horizontalGap: Double = 54
    public var verticalGap: Double = 18
    public var orgHorizontalGap: Double = 26
    public var orgVerticalGap: Double = 56
    public var badgeSize: Double = 18
    public var badgeOffset: Double = 8

    public init() {}
}

public struct LayoutEngine {
    public static func estimatedSize(for node: TopicNode, depth: Int) -> Size2D {
        let isRoot = depth == 0
        let fixedWidth = node.customWidth.map { max(80.0, min(900.0, $0)) }
        let fontScale = (node.style?.fontSize ?? (isRoot ? 16.0 : (depth == 1 ? 13.5 : 12.5))) / (isRoot ? 16.0 : (depth == 1 ? 13.5 : 12.5))
        let charWidth = (isRoot ? 8.8 : (depth == 1 ? 7.6 : 7.0)) * fontScale
        let hPad = isRoot ? 36.0 : 26.0
        let vPad = isRoot ? 22.0 : (depth == 1 ? 16.0 : 12.0)
        let lineHeight = (isRoot ? 22.0 : (depth == 1 ? 18.0 : 16.0)) * fontScale
        let maxWidth = fixedWidth ?? (isRoot ? 260.0 : 220.0)
        let diamondExtraX = node.style?.shape == .diamond ? 34.0 : 0.0
        let iconExtraX = node.icons.isEmpty ? 0.0 : Double(min(node.icons.count, 5)) * 18.0
        let leadingImgExtraX = (node.image?.placement == .leading) ? ((node.image?.displayWidth ?? 0) + 10.0) : 0.0
        let textAvailW = max(36.0, maxWidth - hPad - diamondExtraX - iconExtraX - leadingImgExtraX)

        let rawLines = node.title.components(separatedBy: .newlines)
        var longest = 0
        var totalLines = 0
        let maxCharsPerLine = max(6, Int(textAvailW / max(4, charWidth)))
        for line in rawLines {
            let count = max(1, line.count)
            longest = max(longest, min(count, maxCharsPerLine))
            totalLines += max(1, Int(ceil(Double(count) / Double(maxCharsPerLine))))
        }
        var w = min(maxWidth, max(isRoot ? 130 : 76, Double(longest) * charWidth + hPad))
        var h = max(isRoot ? 46 : (depth == 1 ? 34 : 28), Double(totalLines) * lineHeight + vPad)

        if !node.icons.isEmpty {
            w += iconExtraX
        }
        let hasNotes = !(node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if !node.attachments.isEmpty {
            let visible = node.attachments.prefix(4)
            let stripW = visible.reduce(0.0) { $0 + $1.resolvedWidth + 8.0 } + (node.attachments.count > 4 ? 28.0 : 0.0)
            let stripH = (visible.map(\.resolvedHeight).max() ?? 34.0) + 8.0
            w = max(w, stripW + hPad)
            h += stripH
        }
        if !node.emails.isEmpty {
            w = max(w, 200.0 + hPad)
            h += Double(node.emails.count) * 44.0
        }
        if !node.mailFolders.isEmpty {
            let rowW = node.mailFolders.reduce(0.0) { acc, f in
                let labelW = min(110.0, Double(f.name.count) * 6.5 + 10.0)
                return acc + max(f.resolvedIconSize + 14.0, labelW) + 8.0
            }
            let maxH = (node.mailFolders.map { $0.resolvedIconSize + 20.0 }.max() ?? 52.0) + 6.0
            w = max(w, rowW + hPad)
            h += maxH
        }
        if let task = node.task {
            w = max(w, 195.0 + hPad)
            h += (task.dueDate != nil ? 46.0 : 30.0) + 6.0
        }
        if !node.calendarEvents.isEmpty {
            w = max(w, 205.0 + hPad)
            h += Double(node.calendarEvents.count) * 52.0
        }
        if !node.tags.isEmpty {
            let tagW = node.tags.reduce(0.0) { $0 + Double($1.count) * 6.5 + 18.0 }
            w = max(w, tagW + hPad)
            h += 22.0
        }
        let visibleProps = node.properties.filter(\.showOnTopic)
        if !visibleProps.isEmpty {
            w = max(w, 168.0 + hPad)
            h += Double(visibleProps.count) * 18.0 + 10.0
        }
        if hasNotes || !node.links.isEmpty {
            h += 19.0
        }
        if let img = node.image {
            switch img.placement {
            case .above:
                w = max(w, img.displayWidth + hPad)
                h += img.displayHeight + 8.0
            case .leading:
                w += img.displayWidth + 10.0
                h = max(h, img.displayHeight + vPad)
            }
        }
        if node.style?.shape == .diamond {
            w += 34.0
            h += 22.0
        }
        if let fixedWidth {
            w = fixedWidth
        }
        return Size2D(width: w, height: h)
    }

    public static func computeLayout(
        for map: MindMapData,
        config: LayoutConfig = LayoutConfig(),
        theme: MapTheme = .classic,
        focusRootID: UUID? = nil,
        hiddenNodeIDs: Set<UUID> = [],
        measure: (TopicNode, Int) -> Size2D = LayoutEngine.estimatedSize
    ) -> MapLayoutResult {
        let effectiveRootID = (focusRootID.flatMap { map.nodes[$0] != nil ? $0 : nil }) ?? map.rootID
        guard let root = map.nodes[effectiveRootID] else { return .empty }

        var nodeLayouts: [UUID: NodeLayout] = [:]
        var orderedNodes: [NodeLayout] = []
        var edges: [EdgeLayout] = []
        var callouts: [CalloutLayout] = []
        var summaryBrackets: [SummaryBracketLayout] = []
        var spines: [DiagramSpineLayout] = []
        var swimLanes: [SwimLaneLayout] = []
        var vennCircles: [VennCircleLayout] = []
        var sizeCache: [UUID: Size2D] = [:]

        func nodeSize(_ node: TopicNode, depth: Int) -> Size2D {
            if let s = sizeCache[node.id] { return s }
            let s = measure(node, depth)
            sizeCache[node.id] = s
            return s
        }

        func visibleChildren(_ node: TopicNode) -> [TopicNode] {
            guard !node.isCollapsed else { return [] }
            return node.childIDs.compactMap { cid in
                guard !hiddenNodeIDs.contains(cid),
                      let child = map.nodes[cid], !child.isCallout, !child.isSummary else { return nil }
                return child
            }
        }

        func makeEdge(parentID: UUID, child: TopicNode, from: Point2D, to: Point2D, defaultOrtho: Bool, colorIndex: Int, depth: Int, hasArrowhead: Bool = false) -> EdgeLayout {
            let lineStyle = child.style?.branchLineStyle ?? (defaultOrtho ? .elbow : theme.defaultBranchStyle)
            let isOrtho = (lineStyle == .elbow)
            let c1: Point2D
            let c2: Point2D
            if isOrtho {
                if defaultOrtho {
                    let midY = (from.y + to.y) / 2.0
                    c1 = Point2D(x: from.x, y: midY)
                    c2 = Point2D(x: to.x, y: midY)
                } else {
                    let midX = from.x + (to.x - from.x) * 0.48
                    c1 = Point2D(x: midX, y: from.y)
                    c2 = Point2D(x: midX, y: to.y)
                }
            } else {
                let dx = (to.x - from.x) * 0.52
                c1 = Point2D(x: from.x + dx, y: from.y)
                c2 = Point2D(x: to.x - dx, y: to.y)
            }
            return EdgeLayout(
                parentID: parentID,
                childID: child.id,
                from: from,
                to: to,
                control1: c1,
                control2: c2,
                isOrthogonal: isOrtho,
                lineStyle: lineStyle,
                isDashed: map.effectiveBranchDashed(of: child.id),
                colorHex: map.effectiveBranchHex(of: child.id, theme: theme),
                branchColorIndex: colorIndex,
                depth: depth,
                hasArrowhead: hasArrowhead
            )
        }

        func badgeRect(for frame: Rect2D, hasChildren: Bool, isCollapsed: Bool, side: BranchSide, layout: MapLayoutKind, isRoot: Bool) -> Rect2D? {
            guard hasChildren, !isRoot else { return nil }
            let size = config.badgeSize
            let width = isCollapsed ? max(size, 24.0) : size
            switch layout {
            case .orgChartDown, .flowchart:
                return Rect2D(x: frame.midX - width / 2, y: frame.maxY + 3, width: width, height: size)
            case .orgChartUp:
                return Rect2D(x: frame.midX - width / 2, y: frame.minY - size - 3, width: width, height: size)
            case .radial, .logicRight, .logicLeft, .timelineHorizontal, .timelineVertical, .swimlane, .fishbone, .venn:
                if side == .right {
                    return Rect2D(x: frame.maxX + config.badgeOffset - width / 2, y: frame.midY - size / 2, width: width, height: size)
                } else {
                    return Rect2D(x: frame.minX - config.badgeOffset - width / 2, y: frame.midY - size / 2, width: width, height: size)
                }
            }
        }

        func recordNode(_ node: TopicNode, frame: Rect2D, depth: Int, side: BranchSide, colorIndex: Int) {
            let hasChildren = !node.childIDs.isEmpty
            let hidden = map.hiddenDescendantCount(of: node.id)
            let bRect = badgeRect(for: frame, hasChildren: hasChildren, isCollapsed: node.isCollapsed, side: side, layout: map.layout, isRoot: depth == 0)
            let nl = NodeLayout(
                id: node.id,
                frame: frame,
                depth: depth,
                side: side,
                branchColorIndex: colorIndex,
                isCollapsed: node.isCollapsed,
                hiddenDescendantCount: hidden,
                hasChildren: hasChildren,
                parentID: node.parentID,
                collapseBadgeRect: bRect
            )
            nodeLayouts[node.id] = nl
            orderedNodes.append(nl)
        }

        // Extra vertical margin when a child branch carries a boundary so adjacent branches don't collide with boundary box
        func extraBoundaryPad(for node: TopicNode) -> Double {
            if let b = map.boundary(for: node.id) {
                return b.label != nil ? 28.0 : 18.0
            }
            return 0.0
        }

        // Reusable recursive horizontal & vertical subtree layout helpers (handles arbitrary depth cleanly)
        var hHeightCache: [UUID: Double] = [:]
        var hWidthCache: [UUID: Double] = [:]
        var vWidthCache: [UUID: Double] = [:]
        var vHeightCache: [UUID: Double] = [:]

        func subtreeHeightH(_ node: TopicNode, depth: Int) -> Double {
            if let cached = hHeightCache[node.id] { return cached }
            let selfH = nodeSize(node, depth: depth).height
            let kids = visibleChildren(node)
            let bPad = extraBoundaryPad(for: node)
            if kids.isEmpty {
                let total = selfH + bPad
                hHeightCache[node.id] = total
                return total
            }
            var sum = 0.0
            for (i, kid) in kids.enumerated() {
                sum += subtreeHeightH(kid, depth: depth + 1)
                if i < kids.count - 1 { sum += config.verticalGap }
            }
            let total = max(selfH, sum) + bPad
            hHeightCache[node.id] = total
            return total
        }

        func subtreeWidthH(_ node: TopicNode, depth: Int) -> Double {
            if let cached = hWidthCache[node.id] { return cached }
            let selfW = nodeSize(node, depth: depth).width
            let kids = visibleChildren(node)
            if kids.isEmpty {
                hWidthCache[node.id] = selfW
                return selfW
            }
            let maxKidW = kids.map { subtreeWidthH($0, depth: depth + 1) }.max() ?? 0.0
            let total = selfW + config.horizontalGap + maxKidW
            hWidthCache[node.id] = total
            return total
        }

        func placeHorizontalTree(node: TopicNode, depth: Int, side: BranchSide, anchorX: Double, centerY: Double, colorIndex: Int) {
            let s = nodeSize(node, depth: depth)
            let x = (side == .right) ? anchorX : (anchorX - s.width)
            let y = centerY - s.height / 2.0
            let frame = Rect2D(x: x, y: y, width: s.width, height: s.height)
            recordNode(node, frame: frame, depth: depth, side: side, colorIndex: colorIndex)

            let kids = visibleChildren(node)
            guard !kids.isEmpty else { return }

            let childHeights = kids.map { subtreeHeightH($0, depth: depth + 1) }
            let totalKidsH = childHeights.reduce(0, +) + Double(max(0, kids.count - 1)) * config.verticalGap
            var curY = centerY - totalKidsH / 2.0
            let nextAnchorX = (side == .right) ? (frame.maxX + config.horizontalGap) : (frame.minX - config.horizontalGap)

            for (i, kid) in kids.enumerated() {
                let h = childHeights[i]
                let kidCenterY = curY + h / 2.0
                let kidColor = (depth == 0) ? map.effectiveBranchColorIndex(of: kid.id) : colorIndex
                placeHorizontalTree(node: kid, depth: depth + 1, side: side, anchorX: nextAnchorX, centerY: kidCenterY, colorIndex: kidColor)

                if let kidLayout = nodeLayouts[kid.id] {
                    let from = Point2D(x: side == .right ? frame.maxX : frame.minX, y: frame.midY)
                    let to = Point2D(x: side == .right ? kidLayout.frame.minX : kidLayout.frame.maxX, y: kidLayout.frame.midY)
                    edges.append(makeEdge(parentID: node.id, child: kid, from: from, to: to, defaultOrtho: false, colorIndex: kidColor, depth: depth + 1))
                }
                curY += h + config.verticalGap
            }
        }

        func subtreeWidthV(_ node: TopicNode, depth: Int) -> Double {
            if let cached = vWidthCache[node.id] { return cached }
            let selfW = nodeSize(node, depth: depth).width
            let kids = visibleChildren(node)
            let bPad = map.boundary(for: node.id) != nil ? 28.0 : 0.0
            if kids.isEmpty {
                let total = selfW + bPad
                vWidthCache[node.id] = total
                return total
            }
            var sum = 0.0
            for (i, kid) in kids.enumerated() {
                sum += subtreeWidthV(kid, depth: depth + 1)
                if i < kids.count - 1 { sum += config.orgHorizontalGap }
            }
            let total = max(selfW, sum) + bPad
            vWidthCache[node.id] = total
            return total
        }

        func subtreeHeightV(_ node: TopicNode, depth: Int) -> Double {
            if let cached = vHeightCache[node.id] { return cached }
            let selfH = nodeSize(node, depth: depth).height
            let kids = visibleChildren(node)
            if kids.isEmpty {
                vHeightCache[node.id] = selfH
                return selfH
            }
            let maxKidH = kids.map { subtreeHeightV($0, depth: depth + 1) }.max() ?? 0.0
            let total = selfH + config.orgVerticalGap + maxKidH
            vHeightCache[node.id] = total
            return total
        }

        func placeVerticalTree(node: TopicNode, depth: Int, goingDown: Bool, centerX: Double, anchorY: Double, colorIndex: Int, hasArrowhead: Bool) {
            let s = nodeSize(node, depth: depth)
            let x = centerX - s.width / 2.0
            let y = goingDown ? anchorY : (anchorY - s.height)
            let frame = Rect2D(x: x, y: y, width: s.width, height: s.height)
            recordNode(node, frame: frame, depth: depth, side: .right, colorIndex: colorIndex)

            let kids = visibleChildren(node)
            guard !kids.isEmpty else { return }

            let widths = kids.map { subtreeWidthV($0, depth: depth + 1) }
            let totalW = widths.reduce(0, +) + Double(max(0, kids.count - 1)) * config.orgHorizontalGap
            var curX = centerX - totalW / 2.0
            let nextAnchorY = goingDown ? (frame.maxY + config.orgVerticalGap) : (frame.minY - config.orgVerticalGap)

            for (i, kid) in kids.enumerated() {
                let w = widths[i]
                let kidCenterX = curX + w / 2.0
                let kidColor = (depth == 0) ? map.effectiveBranchColorIndex(of: kid.id) : colorIndex
                placeVerticalTree(node: kid, depth: depth + 1, goingDown: goingDown, centerX: kidCenterX, anchorY: nextAnchorY, colorIndex: kidColor, hasArrowhead: hasArrowhead)

                if let kidLayout = nodeLayouts[kid.id] {
                    let from = Point2D(x: frame.midX, y: goingDown ? frame.maxY : frame.minY)
                    let to = Point2D(x: kidLayout.frame.midX, y: goingDown ? kidLayout.frame.minY : kidLayout.frame.maxY)
                    edges.append(makeEdge(parentID: node.id, child: kid, from: from, to: to, defaultOrtho: true, colorIndex: kidColor, depth: depth + 1, hasArrowhead: hasArrowhead))
                }
                curX += w + config.orgHorizontalGap
            }
        }

        switch map.layout {
        case .radial, .logicRight, .logicLeft:
            let rootSize = nodeSize(root, depth: 0)
            let rootFrame = Rect2D(x: -rootSize.width / 2.0, y: -rootSize.height / 2.0, width: rootSize.width, height: rootSize.height)
            recordNode(root, frame: rootFrame, depth: 0, side: .right, colorIndex: 0)

            let rootKids = visibleChildren(root)
            let rightKids: [TopicNode]
            let leftKids: [TopicNode]
            switch map.layout {
            case .radial:
                rightKids = rootKids.filter { $0.side != .left }
                leftKids = rootKids.filter { $0.side == .left }
            case .logicRight:
                rightKids = rootKids
                leftKids = []
            case .logicLeft:
                rightKids = []
                leftKids = rootKids
            default:
                rightKids = []
                leftKids = []
            }

            func layoutSide(_ kids: [TopicNode], side: BranchSide) {
                guard !kids.isEmpty else { return }
                let heights = kids.map { subtreeHeightH($0, depth: 1) }
                let totalH = heights.reduce(0, +) + Double(max(0, kids.count - 1)) * config.verticalGap
                var curY = -totalH / 2.0
                let gap = config.horizontalGap + 14
                let anchorX = (side == .right) ? (rootFrame.maxX + gap) : (rootFrame.minX - gap)

                for (i, kid) in kids.enumerated() {
                    let h = heights[i]
                    let kidCenterY = curY + h / 2.0
                    let kidColor = map.effectiveBranchColorIndex(of: kid.id)
                    placeHorizontalTree(node: kid, depth: 1, side: side, anchorX: anchorX, centerY: kidCenterY, colorIndex: kidColor)

                    if let kidLayout = nodeLayouts[kid.id] {
                        let from = Point2D(x: side == .right ? rootFrame.maxX : rootFrame.minX, y: rootFrame.midY)
                        let to = Point2D(x: side == .right ? kidLayout.frame.minX : kidLayout.frame.maxX, y: kidLayout.frame.midY)
                        edges.append(makeEdge(parentID: root.id, child: kid, from: from, to: to, defaultOrtho: false, colorIndex: kidColor, depth: 1))
                    }
                    curY += h + config.verticalGap
                }
            }

            layoutSide(rightKids, side: .right)
            layoutSide(leftKids, side: .left)

        case .orgChartDown, .orgChartUp, .flowchart:
            let goingDown = (map.layout != .orgChartUp)
            let isFlow = (map.layout == .flowchart)
            let rootSize = nodeSize(root, depth: 0)
            let startY = goingDown ? (-rootSize.height / 2.0) : (rootSize.height / 2.0)
            placeVerticalTree(node: root, depth: 0, goingDown: goingDown, centerX: 0, anchorY: startY, colorIndex: 0, hasArrowhead: isFlow)

        case .timelineHorizontal:
            let rootSize = nodeSize(root, depth: 0)
            let rootFrame = Rect2D(x: -rootSize.width - 44, y: -rootSize.height / 2.0, width: rootSize.width, height: rootSize.height)
            recordNode(root, frame: rootFrame, depth: 0, side: .right, colorIndex: 0)
            let milestones = visibleChildren(root)
            var curX = rootFrame.maxX + 64
            let stepGap = 48.0
            for (i, ms) in milestones.enumerated() {
                let above = (i % 2 == 0)
                let colorIdx = map.effectiveBranchColorIndex(of: ms.id)
                let w = subtreeWidthV(ms, depth: 1)
                let anchorY = above ? -70.0 : 70.0
                placeVerticalTree(node: ms, depth: 1, goingDown: !above, centerX: curX + w / 2.0, anchorY: anchorY, colorIndex: colorIdx, hasArrowhead: false)
                if let msFrame = nodeLayouts[ms.id]?.frame {
                    let stemFrom = Point2D(x: msFrame.midX, y: 0)
                    let stemTo = Point2D(x: msFrame.midX, y: above ? msFrame.maxY : msFrame.minY)
                    edges.append(makeEdge(parentID: root.id, child: ms, from: stemFrom, to: stemTo, defaultOrtho: false, colorIndex: colorIdx, depth: 1))
                }
                curX += w + stepGap
            }
            let spineEndX = max(rootFrame.maxX + 180, curX + 24)
            spines.append(DiagramSpineLayout(from: Point2D(x: rootFrame.maxX, y: 0), to: Point2D(x: spineEndX, y: 0), hasArrowhead: true, colorHex: theme.rootFillHex))

        case .timelineVertical:
            let rootSize = nodeSize(root, depth: 0)
            let rootFrame = Rect2D(x: -rootSize.width / 2.0, y: -rootSize.height - 40, width: rootSize.width, height: rootSize.height)
            recordNode(root, frame: rootFrame, depth: 0, side: .right, colorIndex: 0)
            let milestones = visibleChildren(root)
            var curY = rootFrame.maxY + 54
            for (i, ms) in milestones.enumerated() {
                let rightSide = (i % 2 == 0)
                let colorIdx = map.effectiveBranchColorIndex(of: ms.id)
                let h = subtreeHeightH(ms, depth: 1)
                let anchorX = rightSide ? 64.0 : -64.0
                placeHorizontalTree(node: ms, depth: 1, side: rightSide ? .right : .left, anchorX: anchorX, centerY: curY + h / 2.0, colorIndex: colorIdx)
                if let msFrame = nodeLayouts[ms.id]?.frame {
                    edges.append(makeEdge(parentID: root.id, child: ms, from: Point2D(x: 0, y: msFrame.midY), to: Point2D(x: rightSide ? msFrame.minX : msFrame.maxX, y: msFrame.midY), defaultOrtho: false, colorIndex: colorIdx, depth: 1))
                }
                curY += h + 34
            }
            let spineEndY = max(rootFrame.maxY + 180, curY + 24)
            spines.append(DiagramSpineLayout(from: Point2D(x: 0, y: rootFrame.maxY), to: Point2D(x: 0, y: spineEndY), hasArrowhead: true, colorHex: theme.rootFillHex))

        case .fishbone:
            let rootSize = nodeSize(root, depth: 0)
            let cats = visibleChildren(root)
            let pairCount = (cats.count + 1) / 2
            let rootFrame = Rect2D(x: 0, y: -rootSize.height / 2.0, width: rootSize.width, height: rootSize.height)
            recordNode(root, frame: rootFrame, depth: 0, side: .left, colorIndex: 0)

            let ribDx = -95.0
            let causeGap = max(14.0, config.verticalGap * 0.7)
            let spineMargin = 32.0
            var curRightBoundary = rootFrame.minX - 56.0
            var leftmostX = rootFrame.minX - 240.0

            for col in 0..<pairCount {
                let colCats: [(node: TopicNode, top: Bool)] = {
                    var list: [(TopicNode, Bool)] = [(cats[col * 2], true)]
                    if col * 2 + 1 < cats.count {
                        list.append((cats[col * 2 + 1], false))
                    }
                    return list
                }()

                let maxCatHalfW = colCats.map { nodeSize($0.node, depth: 1).width / 2.0 }.max() ?? 60.0
                let attachX = curRightBoundary - max(0.0, maxCatHalfW + ribDx)
                var colMinX = attachX

                for (cat, top) in colCats {
                    let catSize = nodeSize(cat, depth: 1)
                    let colorIdx = map.effectiveBranchColorIndex(of: cat.id)
                    let colorHex = map.effectiveBranchHex(of: cat.id, theme: theme)
                    let causes = visibleChildren(cat)
                    let causeHeights = causes.map { subtreeHeightH($0, depth: 2) }
                    let causesTotalH = causeHeights.reduce(0, +) + Double(max(0, causes.count - 1)) * causeGap
                    let ribMag = max(120.0, causesTotalH + spineMargin * 2.0)
                    let ribDy = top ? -ribMag : ribMag

                    let catFrame = Rect2D(
                        x: attachX + ribDx - catSize.width / 2.0,
                        y: top ? (ribDy - catSize.height) : ribDy,
                        width: catSize.width,
                        height: catSize.height
                    )
                    colMinX = min(colMinX, catFrame.minX)
                    recordNode(cat, frame: catFrame, depth: 1, side: .left, colorIndex: colorIdx)

                    let ribEnd = Point2D(x: catFrame.midX, y: top ? catFrame.maxY : catFrame.minY)
                    let ribStart = Point2D(x: attachX, y: 0)
                    edges.append(EdgeLayout(parentID: root.id, childID: cat.id, from: ribEnd, to: ribStart, control1: ribEnd, control2: ribStart, isOrthogonal: false, lineStyle: .straight, isDashed: false, colorHex: colorHex, branchColorIndex: colorIdx, depth: 1))

                    if !causes.isEmpty {
                        var curY = top ? (-ribMag + spineMargin) : spineMargin
                        for (j, cause) in causes.enumerated() {
                            let h = causeHeights[j]
                            let causeCenterY = curY + h / 2.0
                            let frac = max(0.1, min(0.92, causeCenterY / ribEnd.y))
                            let px = ribStart.x + (ribEnd.x - ribStart.x) * frac
                            let py = causeCenterY
                            let anchorX = px - 28.0
                            placeHorizontalTree(node: cause, depth: 2, side: .left, anchorX: anchorX, centerY: causeCenterY, colorIndex: colorIdx)
                            if let cf = nodeLayouts[cause.id]?.frame {
                                edges.append(EdgeLayout(parentID: cat.id, childID: cause.id, from: Point2D(x: cf.maxX, y: cf.midY), to: Point2D(x: px, y: py), control1: Point2D(x: cf.maxX, y: cf.midY), control2: Point2D(x: px, y: py), isOrthogonal: false, lineStyle: .straight, isDashed: false, colorHex: colorHex, branchColorIndex: colorIdx, depth: 2))
                                colMinX = min(colMinX, px - 28.0 - subtreeWidthH(cause, depth: 2))
                            }
                            curY += h + causeGap
                        }
                    }
                }

                leftmostX = min(leftmostX, colMinX)
                curRightBoundary = min(attachX, colMinX) - 44.0
            }

            let spineStartX = min(rootFrame.minX - 200.0, leftmostX - 48.0)
            spines.append(DiagramSpineLayout(from: Point2D(x: spineStartX, y: 0), to: Point2D(x: rootFrame.minX, y: 0), hasArrowhead: true, colorHex: theme.rootFillHex))

        case .swimlane:
            let lanePadY = 20.0
            let stepGapX = 44.0
            let lanes = visibleChildren(root)
            let headerW = max(148.0, (lanes.map { nodeSize($0, depth: 1).width }.max() ?? 0.0) + 36.0)
            var curY = 24.0
            var laneRows: [(laneNode: TopicNode, rect: Rect2D, height: Double, colorHex: String, colorIdx: Int)] = []
            var maxLaneWidth = headerW + 312.0

            for lane in lanes {
                let kids = visibleChildren(lane)
                let colorIdx = map.effectiveBranchColorIndex(of: lane.id)
                let colorHex = map.effectiveBranchHex(of: lane.id, theme: theme)
                var curX = headerW + 28.0
                var maxH = max(72.0, nodeSize(lane, depth: 1).height + 20.0)
                var prevFrame: Rect2D? = nil
                var prevID: UUID = lane.id

                for kid in kids {
                    let stepW = subtreeWidthV(kid, depth: 2)
                    let stepH = subtreeHeightV(kid, depth: 2)
                    maxH = max(maxH, stepH + lanePadY * 2)
                    placeVerticalTree(node: kid, depth: 2, goingDown: true, centerX: curX + stepW / 2.0, anchorY: curY + lanePadY, colorIndex: colorIdx, hasArrowhead: true)
                    if let kf = nodeLayouts[kid.id]?.frame {
                        if let pf = prevFrame {
                            edges.append(makeEdge(parentID: prevID, child: kid, from: Point2D(x: pf.maxX, y: pf.midY), to: Point2D(x: kf.minX, y: kf.midY), defaultOrtho: false, colorIndex: colorIdx, depth: 2, hasArrowhead: true))
                        }
                        prevFrame = kf
                    }
                    prevID = kid.id
                    curX += stepW + stepGapX
                }
                maxLaneWidth = max(maxLaneWidth, curX + 24.0)
                let lRect = Rect2D(x: 0, y: curY, width: maxLaneWidth, height: maxH)
                laneRows.append((lane, lRect, maxH, colorHex, colorIdx))
                curY += maxH + 10.0
            }

            let rootSize = nodeSize(root, depth: 0)
            let rootFrame = Rect2D(x: maxLaneWidth / 2.0 - rootSize.width / 2.0, y: -rootSize.height - 20.0, width: rootSize.width, height: rootSize.height)
            recordNode(root, frame: rootFrame, depth: 0, side: .right, colorIndex: 0)

            for row in laneRows {
                let fullRect = Rect2D(x: 0, y: row.rect.minY, width: maxLaneWidth, height: row.height)
                let hdrRect = Rect2D(x: 0, y: row.rect.minY, width: headerW, height: row.height)
                swimLanes.append(SwimLaneLayout(id: row.laneNode.id, title: row.laneNode.title, headerRect: hdrRect, laneRect: fullRect, colorHex: row.colorHex))
                let lSize = nodeSize(row.laneNode, depth: 1)
                let lFrame = Rect2D(x: hdrRect.midX - lSize.width / 2.0, y: hdrRect.midY - lSize.height / 2.0, width: lSize.width, height: lSize.height)
                recordNode(row.laneNode, frame: lFrame, depth: 1, side: .right, colorIndex: row.colorIdx)
            }

        case .venn:
            let circles = visibleChildren(root)
            let count = max(1, circles.count)
            let itemGap = 8.0

            struct VennCirclePlan {
                let node: TopicNode
                let items: [(node: TopicNode, depth: Int)]
                let blockW: Double
                let blockH: Double
            }

            var plans: [VennCirclePlan] = []
            for cNode in circles {
                var items: [(TopicNode, Int)] = []
                func collectDFS(_ n: TopicNode, depth: Int) {
                    items.append((n, depth))
                    for kid in visibleChildren(n) {
                        collectDFS(kid, depth: depth + 1)
                    }
                }
                collectDFS(cNode, depth: 1)
                let blockW = items.map { nodeSize($0.0, depth: $0.1).width }.max() ?? 100.0
                let blockH = items.reduce(0.0) { $0 + nodeSize($1.0, depth: $1.1).height } + Double(max(0, items.count - 1)) * itemGap
                plans.append(VennCirclePlan(node: cNode, items: items, blockW: blockW, blockH: blockH))
            }

            let maxDiag = max(160.0, plans.map { hypot($0.blockW, $0.blockH) }.max() ?? 160.0)
            let ringDist: Double = count == 1 ? 0.0 : max(110.0, (maxDiag + 32.0) / (2.0 * sin(Double.pi / Double(count))))
            let circleRadius = max(145.0, maxDiag * 0.56)

            let rootSize = nodeSize(root, depth: 0)
            let rootFrame = Rect2D(x: -rootSize.width / 2.0, y: -(ringDist + circleRadius + rootSize.height + 36.0), width: rootSize.width, height: rootSize.height)
            recordNode(root, frame: rootFrame, depth: 0, side: .right, colorIndex: 0)

            for (i, plan) in plans.enumerated() {
                let angle = -Double.pi / 2.0 + Double(i) * (2.0 * Double.pi / Double(count))
                let cx = cos(angle) * ringDist
                let cy = sin(angle) * ringDist
                let colorIdx = map.effectiveBranchColorIndex(of: plan.node.id)
                let colorHex = map.effectiveBranchHex(of: plan.node.id, theme: theme)
                vennCircles.append(VennCircleLayout(id: plan.node.id, center: Point2D(x: cx, y: cy), radius: circleRadius, colorHex: colorHex))

                var ky = cy - plan.blockH / 2.0
                let side: BranchSide = cx >= 0 ? .right : .left
                for (itemNode, depth) in plan.items {
                    let s = nodeSize(itemNode, depth: depth)
                    let frame = Rect2D(x: cx - s.width / 2.0, y: ky, width: s.width, height: s.height)
                    recordNode(itemNode, frame: frame, depth: depth, side: side, colorIndex: colorIdx)
                    ky += s.height + itemGap
                }
            }
        }

        // Mixed Layouts (2.13): if any non-root node sets `subLayout`, reflow its visible descendants neatly using that sub-layout
        let overrideCandidates = orderedNodes.filter { $0.id != effectiveRootID && (map.nodes[$0.id]?.subLayout != nil) }
        for host in overrideCandidates {
            guard let hostNode = map.nodes[host.id], let subKind = hostNode.subLayout, !hostNode.isCollapsed else { continue }
            let kids = visibleChildren(hostNode)
            guard !kids.isEmpty else { continue }
            // Remove default edges emanating from host's subtree before re-placing
            let descSet = Set(map.allDescendants(of: host.id))
            edges.removeAll { descSet.contains($0.childID) }

            let subResult = Self.computeLayout(
                for: MindMapData(
                    title: hostNode.title,
                    layout: subKind,
                    themeID: map.themeID,
                    customTheme: map.customTheme,
                    rootID: host.id,
                    nodes: map.nodes
                ),
                config: config,
                theme: theme,
                focusRootID: host.id,
                hiddenNodeIDs: hiddenNodeIDs,
                measure: measure
            )
            if let subRoot = subResult.nodes[host.id] {
                let dx = host.frame.midX - subRoot.frame.midX
                let dy = host.frame.midY - subRoot.frame.midY
                for subNL in subResult.orderedNodes where subNL.id != host.id {
                    var shifted = subNL
                    shifted.frame = Rect2D(x: subNL.frame.x + dx, y: subNL.frame.y + dy, width: subNL.frame.width, height: subNL.frame.height)
                    if let b = subNL.collapseBadgeRect {
                        shifted.collapseBadgeRect = Rect2D(x: b.x + dx, y: b.y + dy, width: b.width, height: b.height)
                    }
                    nodeLayouts[shifted.id] = shifted
                    if let idx = orderedNodes.firstIndex(where: { $0.id == shifted.id }) {
                        orderedNodes[idx] = shifted
                    }
                }
                for e in subResult.edges {
                    edges.append(EdgeLayout(
                        parentID: e.parentID,
                        childID: e.childID,
                        from: Point2D(x: e.from.x + dx, y: e.from.y + dy),
                        to: Point2D(x: e.to.x + dx, y: e.to.y + dy),
                        control1: Point2D(x: e.control1.x + dx, y: e.control1.y + dy),
                        control2: Point2D(x: e.control2.x + dx, y: e.control2.y + dy),
                        isOrthogonal: e.isOrthogonal,
                        lineStyle: e.lineStyle,
                        isDashed: e.isDashed,
                        colorHex: e.colorHex,
                        branchColorIndex: e.branchColorIndex,
                        depth: e.depth,
                        hasArrowhead: e.hasArrowhead
                    ))
                }
            }
        }

        // Place floating topics (only when not focused on a single branch)
        if focusRootID == nil {
            for fid in map.floatingRootIDs {
                guard !hiddenNodeIDs.contains(fid), let fNode = map.nodes[fid] else { continue }
                let origin = fNode.floatingOrigin ?? Point2D(x: 260, y: -180)
                let fColor = fNode.branchColorIndex ?? 0

                var fHeightCache: [UUID: Double] = [:]
                func fSubtreeH(_ node: TopicNode, depth: Int) -> Double {
                    if let cached = fHeightCache[node.id] { return cached }
                    let selfH = nodeSize(node, depth: depth).height
                    let kids = visibleChildren(node)
                    let result: Double
                    if kids.isEmpty {
                        result = selfH
                    } else {
                        let sum = kids.enumerated().reduce(0.0) { acc, pair in
                            acc + fSubtreeH(pair.element, depth: depth + 1) + (pair.offset < kids.count - 1 ? config.verticalGap : 0)
                        }
                        result = max(selfH, sum)
                    }
                    fHeightCache[node.id] = result
                    return result
                }

                func placeFloating(_ node: TopicNode, depth: Int, anchorX: Double, centerY: Double) {
                    let s = nodeSize(node, depth: depth)
                    let frame = Rect2D(x: anchorX, y: centerY - s.height / 2.0, width: s.width, height: s.height)
                    recordNode(node, frame: frame, depth: depth == 0 ? 1 : depth + 1, side: .right, colorIndex: fColor)
                    let kids = visibleChildren(node)
                    guard !kids.isEmpty else { return }
                    let heights = kids.map { fSubtreeH($0, depth: depth + 1) }
                    let totalH = heights.reduce(0, +) + Double(max(0, kids.count - 1)) * config.verticalGap
                    var curY = centerY - totalH / 2.0
                    for (i, kid) in kids.enumerated() {
                        let h = heights[i]
                        placeFloating(kid, depth: depth + 1, anchorX: frame.maxX + config.horizontalGap, centerY: curY + h / 2.0)
                        if let kl = nodeLayouts[kid.id] {
                            let from = Point2D(x: frame.maxX, y: frame.midY)
                            let to = Point2D(x: kl.frame.minX, y: kl.frame.midY)
                            edges.append(makeEdge(parentID: node.id, child: kid, from: from, to: to, defaultOrtho: false, colorIndex: fColor, depth: depth + 1))
                        }
                        curY += h + config.verticalGap
                    }
                }
                placeFloating(fNode, depth: 0, anchorX: origin.x, centerY: origin.y)
            }
        }

        // Place callouts neatly above each parent topic that has callout children
        for nl in orderedNodes {
            guard let parent = map.nodes[nl.id], !parent.isCollapsed else { continue }
            let calloutKids = parent.childIDs.compactMap { cid -> TopicNode? in
                guard !hiddenNodeIDs.contains(cid), let c = map.nodes[cid], c.isCallout else { return nil }
                return c
            }
            guard !calloutKids.isEmpty else { continue }
            var curY = nl.frame.minY - 14.0
            for cNode in calloutKids {
                let s = nodeSize(cNode, depth: 2)
                let frame: Rect2D
                if let off = cNode.manualOffset {
                    frame = Rect2D(
                        x: nl.frame.midX + off.x - s.width / 2.0,
                        y: nl.frame.midY + off.y - s.height / 2.0,
                        width: s.width,
                        height: s.height
                    )
                } else {
                    frame = Rect2D(
                        x: nl.frame.midX - s.width / 2.0 + 18.0,
                        y: curY - s.height,
                        width: s.width,
                        height: s.height
                    )
                    curY = frame.minY - 12.0
                }
                let anchor = Self.perimeterPoint(on: nl.frame, normalized: Self.normalizedAnchor(for: frame.center, on: nl.frame))
                recordNode(cNode, frame: frame, depth: nl.depth + 1, side: nl.side, colorIndex: nl.branchColorIndex)
                callouts.append(CalloutLayout(
                    nodeID: cNode.id,
                    parentID: nl.id,
                    anchor: anchor,
                    frame: frame
                ))
            }
        }

        // Place summary brackets and their attached summary topics
        for s in map.summaries {
            guard !hiddenNodeIDs.contains(s.summaryTopicID), let summaryNode = map.nodes[s.summaryTopicID] else { continue }
            var combined: Rect2D? = nil
            var side: BranchSide = .right
            for cid in s.childIDs {
                guard let cl = nodeLayouts[cid] else { continue }
                side = cl.side
                var box = cl.frame
                for descID in map.allDescendants(of: cid) {
                    if let dl = nodeLayouts[descID] { box = box.union(dl.frame) }
                }
                combined = combined?.union(box) ?? box
            }
            guard let span = combined else { continue }
            let bracketX = side == .right ? span.maxX + 14.0 : span.minX - 24.0
            let bracketRect = Rect2D(x: bracketX, y: span.minY + 4.0, width: 10.0, height: max(24.0, span.height - 8.0))
            let tip = Point2D(x: side == .right ? bracketRect.maxX : bracketRect.minX, y: bracketRect.midY)
            let sSize = nodeSize(summaryNode, depth: 2)
            let sX = side == .right ? tip.x + 12.0 : tip.x - 12.0 - sSize.width
            let sFrame = Rect2D(x: sX, y: tip.y - sSize.height / 2.0, width: sSize.width, height: sSize.height)
            recordNode(summaryNode, frame: sFrame, depth: 2, side: side, colorIndex: map.effectiveBranchColorIndex(of: s.parentID))
            summaryBrackets.append(SummaryBracketLayout(
                id: s.id,
                side: side,
                bracketRect: bracketRect,
                tip: tip,
                summaryTopicID: summaryNode.id,
                colorHex: s.colorHex ?? map.effectiveBranchHex(of: s.parentID, theme: theme)
            ))
        }

        // Compute boundary boxes enclosing each boundary topic + visible descendants
        var boundaryLayouts: [BoundaryLayout] = []
        for b in map.boundaries {
            guard let topNode = nodeLayouts[b.topicID] else { continue }
            var box = topNode.frame
            if !topNode.isCollapsed {
                for descID in map.allDescendants(of: b.topicID) {
                    if let dLayout = nodeLayouts[descID] {
                        box = box.union(dLayout.frame)
                    }
                }
            }
            let topPad = (b.label?.isEmpty == false) ? 26.0 : 14.0
            let padded = Rect2D(
                x: box.minX - 16.0,
                y: box.minY - topPad,
                width: box.width + 32.0,
                height: box.height + topPad + 14.0
            )
            boundaryLayouts.append(BoundaryLayout(
                id: b.id,
                topicID: b.topicID,
                frame: padded,
                label: b.label,
                colorHex: b.colorHex ?? map.effectiveBranchHex(of: b.topicID, theme: theme),
                shape: b.shape
            ))
        }

        // Compute curved relationship arrows between visible nodes
        var relationshipLayouts: [RelationshipLayout] = []
        for rel in map.relationships {
            guard let a = nodeLayouts[rel.fromID], let b = nodeLayouts[rel.toID] else { continue }
            let auto = closestAnchorPoints(from: a.frame, to: b.frame)
            let start = rel.startAnchor.map { Self.perimeterPoint(on: a.frame, normalized: $0) } ?? auto.0
            let end = rel.endAnchor.map { Self.perimeterPoint(on: b.frame, normalized: $0) } ?? auto.1

            let control: Point2D
            let mid: Point2D
            if let offset = rel.controlOffset {
                let chordMidX = (start.x + end.x) / 2.0
                let chordMidY = (start.y + end.y) / 2.0
                mid = Point2D(x: chordMidX + offset.x, y: chordMidY + offset.y)
                // Quadratic Bezier passes through `mid` at t = 0.5 when control = 2*mid - chordMid
                control = Point2D(x: 2.0 * mid.x - chordMidX, y: 2.0 * mid.y - chordMidY)
            } else {
                let dx = end.x - start.x
                let dy = end.y - start.y
                let dist = max(1.0, hypot(dx, dy))
                let nx = -dy / dist
                let ny = dx / dist
                let bend = min(92.0, max(36.0, dist * 0.24))
                let sign: Double = (ny > 0.15) ? -1.0 : 1.0
                let midBaseX = (start.x + end.x) / 2.0
                let midBaseY = (start.y + end.y) / 2.0
                control = Point2D(x: midBaseX + nx * bend * sign, y: midBaseY + ny * bend * sign)
                mid = Point2D(
                    x: 0.25 * start.x + 0.5 * control.x + 0.25 * end.x,
                    y: 0.25 * start.y + 0.5 * control.y + 0.25 * end.y
                )
            }

            relationshipLayouts.append(RelationshipLayout(
                id: rel.id,
                fromID: rel.fromID,
                toID: rel.toID,
                start: start,
                end: end,
                control: control,
                midpoint: mid,
                label: rel.label,
                colorHex: rel.colorHex ?? "#E05752",
                isDashed: rel.isDashed,
                arrowStyle: rel.arrowStyle
            ))
        }

        // Compute overall bounds including badges, boundaries & relationship curves
        var bounds = orderedNodes.first?.frame ?? .zero
        for nl in orderedNodes {
            bounds = bounds.union(nl.frame)
            if let badge = nl.collapseBadgeRect {
                bounds = bounds.union(badge)
            }
        }
        for bl in boundaryLayouts {
            bounds = bounds.union(bl.frame)
        }
        for sb in summaryBrackets {
            bounds = bounds.union(sb.bracketRect)
        }
        for sl in swimLanes {
            bounds = bounds.union(sl.laneRect)
        }
        for vc in vennCircles {
            bounds = bounds.union(Rect2D(x: vc.center.x - vc.radius, y: vc.center.y - vc.radius, width: vc.radius * 2, height: vc.radius * 2))
        }
        for rl in relationshipLayouts {
            bounds = bounds.union(Rect2D(x: rl.start.x - 8, y: rl.start.y - 8, width: 16, height: 16))
            bounds = bounds.union(Rect2D(x: rl.end.x - 8, y: rl.end.y - 8, width: 16, height: 16))
            bounds = bounds.union(Rect2D(x: rl.midpoint.x - 24, y: rl.midpoint.y - 14, width: 48, height: 28))
        }

        return MapLayoutResult(
            nodes: nodeLayouts,
            orderedNodes: orderedNodes,
            edges: edges,
            boundaries: boundaryLayouts,
            relationships: relationshipLayouts,
            callouts: callouts,
            summaryBrackets: summaryBrackets,
            spines: spines,
            swimLanes: swimLanes,
            vennCircles: vennCircles,
            bounds: bounds
        )
    }

    /// Projects a ray from `rect.center` in direction `normalized` onto the exact perimeter of `rect`.
    public static func perimeterPoint(on rect: Rect2D, normalized: Point2D) -> Point2D {
        let hw = max(1.0, rect.width / 2.0)
        let hh = max(1.0, rect.height / 2.0)
        let dx = normalized.x
        let dy = normalized.y
        if abs(dx) < 0.0001 && abs(dy) < 0.0001 {
            return Point2D(x: rect.maxX, y: rect.midY)
        }
        let scale = max(abs(dx), abs(dy))
        let px = dx / scale
        let py = dy / scale
        return Point2D(x: rect.midX + px * hw, y: rect.midY + py * hh)
    }

    /// Converts an arbitrary canvas point into a normalized perimeter direction vector in [-1, 1].
    public static func normalizedAnchor(for point: Point2D, on rect: Rect2D) -> Point2D {
        let hw = max(1.0, rect.width / 2.0)
        let hh = max(1.0, rect.height / 2.0)
        let rx = (point.x - rect.midX) / hw
        let ry = (point.y - rect.midY) / hh
        let m = max(abs(rx), abs(ry))
        guard m > 0.0001 else { return Point2D(x: 1, y: 0) }
        return Point2D(x: rx / m, y: ry / m)
    }

    private static func closestAnchorPoints(from a: Rect2D, to b: Rect2D) -> (Point2D, Point2D) {
        let dx = b.midX - a.midX
        let dy = b.midY - a.midY
        if abs(dx) > abs(dy) * 1.1 {
            if dx >= 0 {
                return (Point2D(x: a.maxX, y: a.midY), Point2D(x: b.minX, y: b.midY))
            } else {
                return (Point2D(x: a.minX, y: a.midY), Point2D(x: b.maxX, y: b.midY))
            }
        } else {
            if dy >= 0 {
                return (Point2D(x: a.midX, y: a.maxY), Point2D(x: b.midX, y: b.minY))
            } else {
                return (Point2D(x: a.midX, y: a.minY), Point2D(x: b.midX, y: b.maxY))
            }
        }
    }

    // MARK: - Keyboard Navigation

    public static func navigate(
        from id: UUID,
        direction: NavDirection,
        in map: MindMapData,
        layout: MapLayoutResult
    ) -> UUID? {
        guard let current = layout.nodes[id], let currentNode = map.nodes[id] else {
            return map.rootID
        }

        switch map.layout {
        case .radial, .logicRight, .logicLeft, .timelineVertical, .swimlane, .fishbone, .venn:
            return navigateHorizontal(current: current, currentNode: currentNode, direction: direction, map: map, layout: layout)
        case .orgChartDown, .orgChartUp, .timelineHorizontal, .flowchart:
            return navigateVertical(current: current, currentNode: currentNode, direction: direction, map: map, layout: layout)
        }
    }

    private static func navigateHorizontal(
        current: NodeLayout,
        currentNode: TopicNode,
        direction: NavDirection,
        map: MindMapData,
        layout: MapLayoutResult
    ) -> UUID? {
        let visibleKids = currentNode.isCollapsed ? [] : currentNode.childIDs.compactMap { layout.nodes[$0] }

        if current.id == map.rootID {
            switch direction {
            case .right:
                return middle(of: visibleKids.filter { $0.side == .right })?.id
            case .left:
                return middle(of: visibleKids.filter { $0.side == .left })?.id
            case .up, .down:
                return nil
            }
        }

        let isRight = (current.side == .right)
        switch direction {
        case .right:
            return isRight ? middle(of: visibleKids)?.id : current.parentID
        case .left:
            return isRight ? current.parentID : middle(of: visibleKids)?.id
        case .up, .down:
            if let parentID = current.parentID, let parent = map.nodes[parentID] {
                let siblingIDs = parent.childIDs.filter { layout.nodes[$0]?.side == current.side }
                if let idx = siblingIDs.firstIndex(of: current.id) {
                    let target = direction == .up ? idx - 1 : idx + 1
                    if siblingIDs.indices.contains(target) { return siblingIDs[target] }
                }
            }
            let candidates = layout.orderedNodes.filter { other in
                other.id != current.id &&
                other.side == current.side &&
                other.depth == current.depth &&
                (direction == .up ? other.frame.midY < current.frame.midY - 2 : other.frame.midY > current.frame.midY + 2)
            }
            return candidates.min(by: {
                hypot($0.frame.midX - current.frame.midX, $0.frame.midY - current.frame.midY) <
                hypot($1.frame.midX - current.frame.midX, $1.frame.midY - current.frame.midY)
            })?.id
        }
    }

    private static func navigateVertical(
        current: NodeLayout,
        currentNode: TopicNode,
        direction: NavDirection,
        map: MindMapData,
        layout: MapLayoutResult
    ) -> UUID? {
        let goingDown = (map.layout == .orgChartDown || map.layout == .flowchart || map.layout == .timelineHorizontal)
        let visibleKids = currentNode.isCollapsed ? [] : currentNode.childIDs.compactMap { layout.nodes[$0] }
        let towardsChildren: NavDirection = goingDown ? .down : .up
        let towardsParent: NavDirection = goingDown ? .up : .down

        if direction == towardsChildren { return middle(of: visibleKids)?.id }
        if direction == towardsParent { return current.parentID }

        if let parentID = current.parentID, let parent = map.nodes[parentID] {
            let siblingIDs = parent.childIDs.filter { layout.nodes[$0] != nil }
            if let idx = siblingIDs.firstIndex(of: current.id) {
                let target = direction == .left ? idx - 1 : idx + 1
                if siblingIDs.indices.contains(target) { return siblingIDs[target] }
            }
        }
        let candidates = layout.orderedNodes.filter { other in
            other.id != current.id &&
            other.depth == current.depth &&
            (direction == .left ? other.frame.midX < current.frame.midX - 2 : other.frame.midX > current.frame.midX + 2)
        }
        return candidates.min(by: {
            hypot($0.frame.midX - current.frame.midX, $0.frame.midY - current.frame.midY) <
            hypot($1.frame.midX - current.frame.midX, $1.frame.midY - current.frame.midY)
        })?.id
    }

    private static func middle(of nodes: [NodeLayout]) -> NodeLayout? {
        guard !nodes.isEmpty else { return nil }
        return nodes[nodes.count / 2]
    }
}
