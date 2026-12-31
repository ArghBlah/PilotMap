import Foundation

// MARK: - Layout & Geometry

public enum MapLayoutKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case radial
    case logicRight
    case logicLeft
    case orgChartDown
    case orgChartUp
    case timelineHorizontal
    case timelineVertical
    case flowchart
    case swimlane
    case fishbone
    case venn

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .radial: return "Radial Mind Map"
        case .logicRight: return "Logic Tree (Right)"
        case .logicLeft: return "Logic Tree (Left)"
        case .orgChartDown: return "Org Chart (Down)"
        case .orgChartUp: return "Org Chart (Up)"
        case .timelineHorizontal: return "Timeline (Horizontal)"
        case .timelineVertical: return "Timeline (Vertical)"
        case .flowchart: return "Flowchart"
        case .swimlane: return "Swim Lanes"
        case .fishbone: return "Fishbone (Ishikawa)"
        case .venn: return "Venn / Onion"
        }
    }

    public var shortName: String {
        switch self {
        case .radial: return "Radial"
        case .logicRight: return "Right"
        case .logicLeft: return "Left"
        case .orgChartDown: return "Org ↓"
        case .orgChartUp: return "Org ↑"
        case .timelineHorizontal: return "Time →"
        case .timelineVertical: return "Time ↓"
        case .flowchart: return "Flow"
        case .swimlane: return "Lanes"
        case .fishbone: return "Fishbone"
        case .venn: return "Venn"
        }
    }

    public var symbolName: String {
        switch self {
        case .radial: return "point.3.connected.trianglepath.dotted"
        case .logicRight: return "list.bullet.indent"
        case .logicLeft: return "text.alignright"
        case .orgChartDown: return "rectangle.connected.to.line.below"
        case .orgChartUp: return "arrow.up.square"
        case .timelineHorizontal: return "calendar.day.timeline.left"
        case .timelineVertical: return "timeline.selection"
        case .flowchart: return "flowchart"
        case .swimlane: return "rectangle.split.1x2"
        case .fishbone: return "arrow.triangle.branch"
        case .venn: return "circle.grid.cross"
        }
    }

    public var isOrgChart: Bool {
        self == .orgChartDown || self == .orgChartUp || self == .flowchart
    }

    public static var mixedSubLayoutOptions: [MapLayoutKind] {
        [.logicRight, .logicLeft, .orgChartDown, .orgChartUp, .timelineHorizontal, .timelineVertical, .flowchart]
    }
}

public enum CanvasGridStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case dots
    case lines
    case crosshatch

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .none: return "None"
        case .dots: return "Dots"
        case .lines: return "Lines"
        case .crosshatch: return "Graph"
        }
    }
}

public enum CanvasImageMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fill
    case fit
    case tile

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .fill: return "Fill"
        case .fit: return "Fit"
        case .tile: return "Tile"
        }
    }
}

public struct CanvasBackground: Codable, Equatable, Sendable {
    public var colorHex: String?
    public var gridStyle: CanvasGridStyle
    public var gridOpacity: Double
    public var imageAssetFileName: String?
    public var imageOpacity: Double
    public var imageMode: CanvasImageMode

    public init(
        colorHex: String? = nil,
        gridStyle: CanvasGridStyle = .dots,
        gridOpacity: Double = 1.0,
        imageAssetFileName: String? = nil,
        imageOpacity: Double = 0.25,
        imageMode: CanvasImageMode = .fill
    ) {
        self.colorHex = colorHex
        self.gridStyle = gridStyle
        self.gridOpacity = gridOpacity
        self.imageAssetFileName = imageAssetFileName
        self.imageOpacity = imageOpacity
        self.imageMode = imageMode
    }
}

public enum BranchSide: String, Codable, Sendable {
    case left
    case right
}

public struct Point2D: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public static let zero = Point2D(x: 0, y: 0)

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct Size2D: Codable, Equatable, Hashable, Sendable {
    public var width: Double
    public var height: Double

    public static let zero = Size2D(width: 0, height: 0)

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct Rect2D: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public static let zero = Rect2D(x: 0, y: 0, width: 0, height: 0)

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(origin: Point2D, size: Size2D) {
        self.x = origin.x
        self.y = origin.y
        self.width = size.width
        self.height = size.height
    }

    public var minX: Double { x }
    public var maxX: Double { x + width }
    public var minY: Double { y }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2.0 }
    public var midY: Double { y + height / 2.0 }
    public var origin: Point2D { Point2D(x: x, y: y) }
    public var size: Size2D { Size2D(width: width, height: height) }
    public var center: Point2D { Point2D(x: midX, y: midY) }

    public func intersects(_ other: Rect2D) -> Bool {
        minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
    }

    public func contains(_ point: Point2D) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    public func insetBy(dx: Double, dy: Double) -> Rect2D {
        Rect2D(x: x + dx, y: y + dy, width: max(0, width - dx * 2), height: max(0, height - dy * 2))
    }

    public func union(_ other: Rect2D) -> Rect2D {
        let nx = min(minX, other.minX)
        let ny = min(minY, other.minY)
        let mx = max(maxX, other.maxX)
        let my = max(maxY, other.maxY)
        return Rect2D(x: nx, y: ny, width: mx - nx, height: my - ny)
    }
}

// MARK: - Styling, Shapes, Lines & Themes

public enum TopicShape: String, Codable, CaseIterable, Sendable, Identifiable {
    case roundedRect
    case pill
    case rectangle
    case diamond
    case underline

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .roundedRect: return "Rounded"
        case .pill: return "Pill"
        case .rectangle: return "Rectangle"
        case .diamond: return "Diamond"
        case .underline: return "Underline"
        }
    }
}

public enum BranchLineStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case curved
    case tapered
    case straight
    case elbow

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .curved: return "Curved"
        case .tapered: return "Tapered"
        case .straight: return "Straight"
        case .elbow: return "Elbow"
        }
    }
}

public enum TopicFontFamily: String, Codable, CaseIterable, Sendable, Identifiable {
    case system
    case serif
    case rounded
    case monospaced

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .serif: return "Serif"
        case .rounded: return "Rounded"
        case .monospaced: return "Mono"
        }
    }
}

public enum ImagePlacement: String, Codable, CaseIterable, Sendable, Identifiable {
    case above
    case leading

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .above: return "Above"
        case .leading: return "Left"
        }
    }
}

public struct TopicImage: Codable, Equatable, Sendable {
    public var assetFileName: String
    public var displayWidth: Double
    public var aspectRatio: Double
    public var placement: ImagePlacement

    public var displayHeight: Double {
        let ratio = max(0.2, min(5.0, aspectRatio))
        return max(24, displayWidth / ratio)
    }

    public init(
        assetFileName: String,
        displayWidth: Double = 140,
        aspectRatio: Double = 1.5,
        placement: ImagePlacement = .above
    ) {
        self.assetFileName = assetFileName
        self.displayWidth = displayWidth
        self.aspectRatio = aspectRatio
        self.placement = placement
    }
}

public enum BoundaryShape: String, Codable, CaseIterable, Sendable, Identifiable {
    case roundedBox
    case cloud
    case dashedBox

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .roundedBox: return "Rounded"
        case .cloud: return "Cloud"
        case .dashedBox: return "Dashed"
        }
    }
}

public enum RelationshipArrowStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case end
    case both
    case none

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .end: return "One-Way →"
        case .both: return "Two-Way ↔"
        case .none: return "No Arrows"
        }
    }
}

public enum TopicLinkKind: String, Codable, Sendable {
    case web
    case mapTopic
}

public struct TopicStyle: Codable, Equatable, Sendable {
    public var fillHex: String?
    public var strokeHex: String?
    public var textHex: String?
    public var borderWidth: Double?
    public var shape: TopicShape?
    public var fontSize: Double?
    public var fontFamily: TopicFontFamily?
    public var isBold: Bool?
    public var isItalic: Bool?
    public var isStrikethrough: Bool?
    public var branchColorIndex: Int?
    public var branchColorHex: String?
    public var branchLineStyle: BranchLineStyle?
    public var branchDashed: Bool?

    public init(
        fillHex: String? = nil,
        strokeHex: String? = nil,
        textHex: String? = nil,
        borderWidth: Double? = nil,
        shape: TopicShape? = nil,
        fontSize: Double? = nil,
        fontFamily: TopicFontFamily? = nil,
        isBold: Bool? = nil,
        isItalic: Bool? = nil,
        isStrikethrough: Bool? = nil,
        branchColorIndex: Int? = nil,
        branchColorHex: String? = nil,
        branchLineStyle: BranchLineStyle? = nil,
        branchDashed: Bool? = nil
    ) {
        self.fillHex = fillHex
        self.strokeHex = strokeHex
        self.textHex = textHex
        self.borderWidth = borderWidth
        self.shape = shape
        self.fontSize = fontSize
        self.fontFamily = fontFamily
        self.isBold = isBold
        self.isItalic = isItalic
        self.isStrikethrough = isStrikethrough
        self.branchColorIndex = branchColorIndex
        self.branchColorHex = branchColorHex
        self.branchLineStyle = branchLineStyle
        self.branchDashed = branchDashed
    }

    enum CodingKeys: String, CodingKey {
        case fillHex, strokeHex, textHex, borderWidth, shape, fontSize, fontFamily
        case isBold, isItalic, isStrikethrough, branchColorIndex, branchColorHex, branchLineStyle, branchDashed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fillHex = try c.decodeIfPresent(String.self, forKey: .fillHex)
        strokeHex = try c.decodeIfPresent(String.self, forKey: .strokeHex)
        textHex = try c.decodeIfPresent(String.self, forKey: .textHex)
        borderWidth = try c.decodeIfPresent(Double.self, forKey: .borderWidth)
        if let rawShape = try c.decodeIfPresent(String.self, forKey: .shape) {
            shape = TopicShape(rawValue: rawShape)
        } else {
            shape = nil
        }
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize)
        fontFamily = try c.decodeIfPresent(TopicFontFamily.self, forKey: .fontFamily)
        isBold = try c.decodeIfPresent(Bool.self, forKey: .isBold)
        isItalic = try c.decodeIfPresent(Bool.self, forKey: .isItalic)
        isStrikethrough = try c.decodeIfPresent(Bool.self, forKey: .isStrikethrough)
        branchColorIndex = try c.decodeIfPresent(Int.self, forKey: .branchColorIndex)
        branchColorHex = try c.decodeIfPresent(String.self, forKey: .branchColorHex)
        branchLineStyle = try c.decodeIfPresent(BranchLineStyle.self, forKey: .branchLineStyle)
        branchDashed = try c.decodeIfPresent(Bool.self, forKey: .branchDashed)
    }

    public var isEmpty: Bool {
        fillHex == nil && strokeHex == nil && textHex == nil && borderWidth == nil &&
        shape == nil && fontSize == nil && fontFamily == nil && isBold == nil &&
        isItalic == nil && isStrikethrough == nil && branchColorIndex == nil && branchColorHex == nil &&
        branchLineStyle == nil && branchDashed == nil
    }
}

public struct MapTheme: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var isAdaptive: Bool
    public var isDarkAppearance: Bool
    public var canvasBgHex: String
    public var gridColorHex: String
    public var showGrid: Bool
    public var rootFillHex: String
    public var rootTextHex: String
    public var nodeFillHex: String
    public var nodeTextHex: String
    public var nodeBorderHex: String
    public var defaultShape: TopicShape
    public var defaultBranchStyle: BranchLineStyle
    public var branchPaletteHex: [String]

    public init(
        id: String,
        name: String,
        isAdaptive: Bool = false,
        isDarkAppearance: Bool = false,
        canvasBgHex: String,
        gridColorHex: String,
        showGrid: Bool = true,
        rootFillHex: String,
        rootTextHex: String = "#FFFFFF",
        nodeFillHex: String,
        nodeTextHex: String,
        nodeBorderHex: String,
        defaultShape: TopicShape = .roundedRect,
        defaultBranchStyle: BranchLineStyle = .curved,
        branchPaletteHex: [String]
    ) {
        self.id = id
        self.name = name
        self.isAdaptive = isAdaptive
        self.isDarkAppearance = isDarkAppearance
        self.canvasBgHex = canvasBgHex
        self.gridColorHex = gridColorHex
        self.showGrid = showGrid
        self.rootFillHex = rootFillHex
        self.rootTextHex = rootTextHex
        self.nodeFillHex = nodeFillHex
        self.nodeTextHex = nodeTextHex
        self.nodeBorderHex = nodeBorderHex
        self.defaultShape = defaultShape
        self.defaultBranchStyle = defaultBranchStyle
        self.branchPaletteHex = branchPaletteHex
    }

    public func branchHex(at index: Int) -> String {
        guard !branchPaletteHex.isEmpty else { return "#5761E0" }
        let count = branchPaletteHex.count
        return branchPaletteHex[((index % count) + count) % count]
    }

    public static let classic = MapTheme(
        id: "default",
        name: "Adaptive Classic",
        isAdaptive: true,
        isDarkAppearance: false,
        canvasBgHex: "#F8F9FC",
        gridColorHex: "#1E2430",
        showGrid: true,
        rootFillHex: "#4F46E5",
        rootTextHex: "#FFFFFF",
        nodeFillHex: "#FFFFFF",
        nodeTextHex: "#1F2430",
        nodeBorderHex: "#DCE1EB",
        defaultShape: .roundedRect,
        defaultBranchStyle: .curved,
        branchPaletteHex: ["#5761E0", "#149EA3", "#DB8F14", "#E05752", "#9457D1", "#24A36B"]
    )

    public static let paper = MapTheme(
        id: "paper",
        name: "Crisp Paper",
        isAdaptive: false,
        isDarkAppearance: false,
        canvasBgHex: "#FAF8F2",
        gridColorHex: "#8C8270",
        showGrid: true,
        rootFillHex: "#2C2824",
        rootTextHex: "#FAF8F2",
        nodeFillHex: "#FFFFFF",
        nodeTextHex: "#2B2621",
        nodeBorderHex: "#DFD7C8",
        defaultShape: .roundedRect,
        defaultBranchStyle: .tapered,
        branchPaletteHex: ["#C2593F", "#3A6B7C", "#B0842A", "#5B7C59", "#7C5268", "#4A5A8C"]
    )

    public static let midnight = MapTheme(
        id: "midnight",
        name: "Midnight Studio",
        isAdaptive: false,
        isDarkAppearance: true,
        canvasBgHex: "#141720",
        gridColorHex: "#E2E8F0",
        showGrid: true,
        rootFillHex: "#6366F1",
        rootTextHex: "#FFFFFF",
        nodeFillHex: "#1F2433",
        nodeTextHex: "#EEF1F8",
        nodeBorderHex: "#313A52",
        defaultShape: .roundedRect,
        defaultBranchStyle: .curved,
        branchPaletteHex: ["#818CF8", "#2DD4BF", "#FBBF24", "#FB7185", "#C084FC", "#34D399"]
    )

    public static let oceanic = MapTheme(
        id: "oceanic",
        name: "Oceanic",
        isAdaptive: false,
        isDarkAppearance: false,
        canvasBgHex: "#F1F7FA",
        gridColorHex: "#6E9BB3",
        showGrid: true,
        rootFillHex: "#0B556B",
        rootTextHex: "#FFFFFF",
        nodeFillHex: "#FFFFFF",
        nodeTextHex: "#14303B",
        nodeBorderHex: "#CBE0EA",
        defaultShape: .pill,
        defaultBranchStyle: .curved,
        branchPaletteHex: ["#0E7490", "#0284C7", "#0D9488", "#2563EB", "#4F46E5", "#059669"]
    )

    public static let botanical = MapTheme(
        id: "botanical",
        name: "Botanical",
        isAdaptive: false,
        isDarkAppearance: false,
        canvasBgHex: "#F3F7F2",
        gridColorHex: "#6F8A6B",
        showGrid: false,
        rootFillHex: "#2F5D46",
        rootTextHex: "#FFFFFF",
        nodeFillHex: "#FFFFFF",
        nodeTextHex: "#1F3329",
        nodeBorderHex: "#D1E0D2",
        defaultShape: .roundedRect,
        defaultBranchStyle: .tapered,
        branchPaletteHex: ["#3B7A57", "#6B8E23", "#B5893D", "#2E7D8C", "#8F5A4F", "#5F7A61"]
    )

    public static let minimal = MapTheme(
        id: "minimal",
        name: "Minimal Monochrome",
        isAdaptive: false,
        isDarkAppearance: false,
        canvasBgHex: "#FFFFFF",
        gridColorHex: "#9CA3AF",
        showGrid: false,
        rootFillHex: "#111827",
        rootTextHex: "#FFFFFF",
        nodeFillHex: "#FFFFFF",
        nodeTextHex: "#111827",
        nodeBorderHex: "#D1D5DB",
        defaultShape: .underline,
        defaultBranchStyle: .straight,
        branchPaletteHex: ["#374151", "#4B5563", "#1F2937", "#6B7280", "#334155", "#475569"]
    )

    public static let presets: [MapTheme] = [classic, paper, midnight, oceanic, botanical, minimal]

    public static func resolve(themeID: String, customTheme: MapTheme?, savedCustomThemes: [MapTheme] = []) -> MapTheme {
        if let customTheme, customTheme.id == themeID {
            return customTheme
        }
        if let saved = savedCustomThemes.first(where: { $0.id == themeID }) {
            return saved
        }
        if let preset = presets.first(where: { $0.id == themeID }) {
            return preset
        }
        return customTheme ?? classic
    }
}

// MARK: - Curated Icons & Markers Catalog

public struct TopicIconItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let symbolName: String
    public let label: String
    public let tintHex: String
    public let category: String

    public init(id: String, symbolName: String, label: String, tintHex: String, category: String) {
        self.id = id
        self.symbolName = symbolName
        self.label = label
        self.tintHex = tintHex
        self.category = category
    }
}

public enum TopicIconCatalog {
    public static let all: [TopicIconItem] = [
        // Priority
        TopicIconItem(id: "p1", symbolName: "1.circle.fill", label: "Priority 1", tintHex: "#DC2626", category: "Priority"),
        TopicIconItem(id: "p2", symbolName: "2.circle.fill", label: "Priority 2", tintHex: "#EA580C", category: "Priority"),
        TopicIconItem(id: "p3", symbolName: "3.circle.fill", label: "Priority 3", tintHex: "#CA8A04", category: "Priority"),
        TopicIconItem(id: "p4", symbolName: "4.circle.fill", label: "Priority 4", tintHex: "#2563EB", category: "Priority"),
        TopicIconItem(id: "p5", symbolName: "5.circle.fill", label: "Priority 5", tintHex: "#6B7280", category: "Priority"),
        // Flags
        TopicIconItem(id: "flag.red", symbolName: "flag.fill", label: "Red Flag", tintHex: "#DC2626", category: "Flags"),
        TopicIconItem(id: "flag.orange", symbolName: "flag.fill", label: "Orange Flag", tintHex: "#EA580C", category: "Flags"),
        TopicIconItem(id: "flag.yellow", symbolName: "flag.fill", label: "Yellow Flag", tintHex: "#CA8A04", category: "Flags"),
        TopicIconItem(id: "flag.green", symbolName: "flag.fill", label: "Green Flag", tintHex: "#16A34A", category: "Flags"),
        TopicIconItem(id: "flag.blue", symbolName: "flag.fill", label: "Blue Flag", tintHex: "#2563EB", category: "Flags"),
        // Symbols
        TopicIconItem(id: "star", symbolName: "star.fill", label: "Star", tintHex: "#EAB308", category: "Symbols"),
        TopicIconItem(id: "check", symbolName: "checkmark.seal.fill", label: "Approved", tintHex: "#16A34A", category: "Symbols"),
        TopicIconItem(id: "warning", symbolName: "exclamationmark.triangle.fill", label: "Warning", tintHex: "#D97706", category: "Symbols"),
        TopicIconItem(id: "question", symbolName: "questionmark.circle.fill", label: "Question", tintHex: "#7C3AED", category: "Symbols"),
        TopicIconItem(id: "idea", symbolName: "lightbulb.fill", label: "Idea", tintHex: "#F59E0B", category: "Symbols"),
        TopicIconItem(id: "bolt", symbolName: "bolt.fill", label: "Urgent", tintHex: "#EF4444", category: "Symbols"),
        TopicIconItem(id: "clock", symbolName: "clock.fill", label: "Waiting", tintHex: "#0891B2", category: "Symbols"),
        TopicIconItem(id: "person", symbolName: "person.fill", label: "Person", tintHex: "#4F46E5", category: "Symbols"),
        TopicIconItem(id: "heart", symbolName: "heart.fill", label: "Favorite", tintHex: "#EC4899", category: "Symbols"),
        TopicIconItem(id: "pin", symbolName: "pin.fill", label: "Pinned", tintHex: "#DC2626", category: "Symbols")
    ]

    public static let byID: [String: TopicIconItem] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })

    public static func item(for id: String) -> TopicIconItem? {
        byID[id]
    }

    public static let categories: [String] = ["Priority", "Flags", "Symbols"]
}

// MARK: - Project Planning, Dependencies, Resources & Cost Models (Phase L3)

public enum TaskDependencyType: String, Codable, CaseIterable, Identifiable, Sendable {
    case finishToStart
    case startToStart
    case finishToFinish
    case startToFinish

    public var id: String { rawValue }

    public var shortCode: String {
        switch self {
        case .finishToStart: return "FS"
        case .startToStart: return "SS"
        case .finishToFinish: return "FF"
        case .startToFinish: return "SF"
        }
    }

    public var displayName: String {
        switch self {
        case .finishToStart: return "Finish → Start (FS)"
        case .startToStart: return "Start → Start (SS)"
        case .finishToFinish: return "Finish → Finish (FF)"
        case .startToFinish: return "Start → Finish (SF)"
        }
    }
}

public struct TaskDependency: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var predecessorID: UUID
    public var type: TaskDependencyType
    public var lagDays: Int

    public init(
        id: UUID = UUID(),
        predecessorID: UUID,
        type: TaskDependencyType = .finishToStart,
        lagDays: Int = 0
    ) {
        self.id = id
        self.predecessorID = predecessorID
        self.type = type
        self.lagDays = lagDays
    }

    enum CodingKeys: String, CodingKey {
        case id, predecessorID, type, lagDays
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        predecessorID = try c.decode(UUID.self, forKey: .predecessorID)
        type = try c.decodeIfPresent(TaskDependencyType.self, forKey: .type) ?? .finishToStart
        lagDays = try c.decodeIfPresent(Int.self, forKey: .lagDays) ?? 0
    }
}

public struct ProjectResource: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var role: String
    public var hourlyRate: Double
    public var dailyCapacityHours: Double
    public var colorHex: String?

    public init(
        id: UUID = UUID(),
        name: String,
        role: String = "",
        hourlyRate: Double = 0,
        dailyCapacityHours: Double = 8.0,
        colorHex: String? = "#4F46E5"
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.hourlyRate = max(0, hourlyRate)
        self.dailyCapacityHours = max(0.5, dailyCapacityHours)
        self.colorHex = colorHex
    }

    enum CodingKeys: String, CodingKey {
        case id, name, role, hourlyRate, dailyCapacityHours, colorHex
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Resource"
        role = try c.decodeIfPresent(String.self, forKey: .role) ?? ""
        hourlyRate = max(0, try c.decodeIfPresent(Double.self, forKey: .hourlyRate) ?? 0)
        dailyCapacityHours = max(0.5, try c.decodeIfPresent(Double.self, forKey: .dailyCapacityHours) ?? 8.0)
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)
    }
}

public struct ProjectSettings: Codable, Equatable, Sendable {
    public var currencySymbol: String
    public var totalBudget: Double?
    public var workHoursPerDay: Double
    public var skipWeekends: Bool
    public var autoRollupTasks: Bool
    public var highlightCriticalPath: Bool

    public init(
        currencySymbol: String = "$",
        totalBudget: Double? = nil,
        workHoursPerDay: Double = 8.0,
        skipWeekends: Bool = true,
        autoRollupTasks: Bool = true,
        highlightCriticalPath: Bool = true
    ) {
        self.currencySymbol = currencySymbol.isEmpty ? "$" : currencySymbol
        self.totalBudget = totalBudget
        self.workHoursPerDay = max(1.0, workHoursPerDay)
        self.skipWeekends = skipWeekends
        self.autoRollupTasks = autoRollupTasks
        self.highlightCriticalPath = highlightCriticalPath
    }

    enum CodingKeys: String, CodingKey {
        case currencySymbol, totalBudget, workHoursPerDay, skipWeekends, autoRollupTasks, highlightCriticalPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let sym = try c.decodeIfPresent(String.self, forKey: .currencySymbol) ?? "$"
        currencySymbol = sym.isEmpty ? "$" : sym
        totalBudget = try c.decodeIfPresent(Double.self, forKey: .totalBudget)
        workHoursPerDay = max(1.0, try c.decodeIfPresent(Double.self, forKey: .workHoursPerDay) ?? 8.0)
        skipWeekends = try c.decodeIfPresent(Bool.self, forKey: .skipWeekends) ?? true
        autoRollupTasks = try c.decodeIfPresent(Bool.self, forKey: .autoRollupTasks) ?? true
        highlightCriticalPath = try c.decodeIfPresent(Bool.self, forKey: .highlightCriticalPath) ?? true
    }
}

// MARK: - Tasks, Attachments, Links, Boundaries & Relationships

public struct TaskRepeatRule: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case daily = "Every day"
        case everyNDays = "Every few days"
        case weekly = "On certain weekdays"
        case monthlyNth = "Certain weeks of the month"
        case monthlyDays = "Certain days of the month"
        public var id: String { rawValue }
    }

    public var kind: Kind
    public var interval: Int
    public var weekdays: Set<Int>       // 1 = Sunday ... 7 = Saturday
    public var ordinals: Set<Int>       // 1st...4th, and -1 = last
    public var monthDays: Set<Int>      // 1...31
    public var anchor: Date
    public var fromLastDone: Bool

    public init(
        kind: Kind = .daily,
        interval: Int = 1,
        weekdays: Set<Int> = [],
        ordinals: Set<Int> = [],
        monthDays: Set<Int> = [],
        anchor: Date = Calendar.current.startOfDay(for: Date()),
        fromLastDone: Bool = false
    ) {
        self.kind = kind
        self.interval = max(1, interval)
        self.weekdays = weekdays
        self.ordinals = ordinals
        self.monthDays = monthDays
        self.anchor = anchor
        self.fromLastDone = fromLastDone
    }

    public static var daily: TaskRepeatRule { TaskRepeatRule(kind: .daily) }

    public static func everyNDays(_ n: Int, fromLastDone: Bool = false) -> TaskRepeatRule {
        TaskRepeatRule(kind: n == 1 ? .daily : .everyNDays, interval: max(1, n), fromLastDone: fromLastDone)
    }

    public static func weekly(_ days: Set<Int>, everyNWeeks: Int = 1) -> TaskRepeatRule {
        TaskRepeatRule(kind: .weekly, interval: max(1, everyNWeeks), weekdays: days)
    }

    public static func monthlyDays(_ days: Set<Int>) -> TaskRepeatRule {
        TaskRepeatRule(kind: .monthlyDays, monthDays: days)
    }

    public static func monthlyNth(ordinals: Set<Int>, weekdays: Set<Int>) -> TaskRepeatRule {
        TaskRepeatRule(kind: .monthlyNth, weekdays: weekdays, ordinals: ordinals)
    }

    public func occurs(on day: Date, lastDone: Date? = nil, calendar cal: Calendar = .current) -> Bool {
        let d = cal.startOfDay(for: day)
        let weekday = cal.component(.weekday, from: d)
        switch kind {
        case .daily:
            return true
        case .everyNDays:
            let n = max(1, interval)
            if fromLastDone, let last = lastDone {
                let since = cal.dateComponents([.day], from: cal.startOfDay(for: last), to: d).day ?? 0
                return since >= n
            }
            let diff = cal.dateComponents([.day], from: cal.startOfDay(for: anchor), to: d).day ?? 0
            return diff >= 0 ? diff % n == 0 : (-diff) % n == 0
        case .weekly:
            guard weekdays.contains(weekday) else { return false }
            let n = max(1, interval)
            if n == 1 { return true }
            let startWeek = cal.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor
            let thisWeek = cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
            let weeks = (cal.dateComponents([.day], from: startWeek, to: thisWeek).day ?? 0) / 7
            return weeks % n == 0
        case .monthlyNth:
            guard weekdays.contains(weekday) else { return false }
            let dayOfMonth = cal.component(.day, from: d)
            let nth = (dayOfMonth - 1) / 7 + 1
            let daysInMonth = cal.range(of: .day, in: .month, for: d)?.count ?? 30
            let isLast = dayOfMonth + 7 > daysInMonth
            return ordinals.contains(nth) || (isLast && ordinals.contains(-1))
        case .monthlyDays:
            let dayOfMonth = cal.component(.day, from: d)
            let daysInMonth = cal.range(of: .day, in: .month, for: d)?.count ?? 30
            return monthDays.contains(dayOfMonth) || (dayOfMonth == daysInMonth && monthDays.contains { $0 > daysInMonth })
        }
    }

    public func next(onOrAfter from: Date, lastDone: Date? = nil, calendar cal: Calendar = .current) -> Date? {
        var d = cal.startOfDay(for: from)
        for _ in 0..<400 {
            if occurs(on: d, lastDone: lastDone, calendar: cal) { return d }
            guard let nextDay = cal.date(byAdding: .day, value: 1, to: d) else { return nil }
            d = nextDay
        }
        return nil
    }

    public func next(after day: Date, lastDone: Date? = nil, calendar cal: Calendar = .current) -> Date? {
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day)) else { return nil }
        return next(onOrAfter: tomorrow, lastDone: lastDone, calendar: cal)
    }

    public func nextDueDate(
        after base: Date,
        timeSource: Date? = nil,
        now: Date = Date(),
        calendar cal: Calendar = .current
    ) -> Date? {
        guard let nextDay = next(after: base, lastDone: now, calendar: cal) else { return nil }
        let comps = timeSource.map { cal.dateComponents([.hour, .minute], from: $0) }
        let hour = comps?.hour ?? 9
        let minute = comps?.minute ?? 0
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: nextDay) ?? nextDay
    }

    public var summary: String {
        let names = Calendar.current.weekdaySymbols
        func formatDays(_ s: Set<Int>) -> String {
            let sorted = s.sorted { ($0 + 5) % 7 < ($1 + 5) % 7 }
            let daySet = Set(sorted)
            if daySet == [2, 3, 4, 5, 6] { return "Weekdays" }
            if daySet == [1, 7] { return "Weekends" }
            let mapped = sorted.compactMap { ($0 >= 1 && $0 <= 7) ? names[$0 - 1] : nil }
            return Self.formatList(mapped)
        }
        switch kind {
        case .daily:
            return "Every day"
        case .everyNDays:
            let base = interval == 2 ? "Every other day" : "Every \(interval) days"
            return fromLastDone ? "\(base) after done" : base
        case .weekly:
            if weekdays.isEmpty { return "Pick weekdays" }
            let daysText = formatDays(weekdays)
            if interval == 1 {
                if weekdays == [2, 3, 4, 5, 6] || weekdays == [1, 7] {
                    return daysText
                }
                return "Every \(daysText)"
            }
            if interval == 2 {
                return "Every 2 weeks on \(daysText)"
            }
            return "Every \(interval) weeks on \(daysText)"
        case .monthlyNth:
            if weekdays.isEmpty || ordinals.isEmpty { return "Pick weeks & weekdays" }
            let ords = ordinals.sorted { ($0 == -1 ? 9 : $0) < ($1 == -1 ? 9 : $1) }.map { Self.ordinal($0) }
            return "The \(Self.formatList(ords)) \(formatDays(weekdays))"
        case .monthlyDays:
            if monthDays.isEmpty { return "Pick days" }
            return "Monthly on the \(Self.formatList(monthDays.sorted().map { Self.ordinal($0) }))"
        }
    }

    public static func ordinal(_ n: Int) -> String {
        if n == -1 { return "last" }
        let suffix: String
        switch n % 100 {
        case 11, 12, 13: suffix = "th"
        default: suffix = [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        }
        return "\(n)\(suffix)"
    }

    private static func formatList(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) & \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + " & " + (items.last ?? "")
        }
    }
}

public struct TaskInfo: Codable, Equatable, Sendable {
    public var isDone: Bool
    public var priority: Int?
    public var progress: Int?
    public var startDate: Date?
    public var dueDate: Date?
    public var pilotMailTodoID: String?
    public var pilotMailTodoTitle: String?
    public var syncWithPilotMail: Bool?
    public var notes: String?
    // Phase L3 fields (all defaulted for backward compatibility)
    public var isMilestone: Bool
    public var durationDays: Double?
    public var effortHours: Double?
    public var assignees: [String]
    public var dependencies: [TaskDependency]
    public var fixedCost: Double?
    public var budget: Double?
    public var actualCost: Double?
    // v1.9.0 ongoing / recurring to-do fields
    public var repeatRule: TaskRepeatRule?
    public var lastCompletedAt: Date?

    public init(
        isDone: Bool = false,
        priority: Int? = nil,
        progress: Int? = nil,
        startDate: Date? = nil,
        dueDate: Date? = nil,
        pilotMailTodoID: String? = nil,
        pilotMailTodoTitle: String? = nil,
        syncWithPilotMail: Bool? = nil,
        notes: String? = nil,
        isMilestone: Bool = false,
        durationDays: Double? = nil,
        effortHours: Double? = nil,
        assignees: [String] = [],
        dependencies: [TaskDependency] = [],
        fixedCost: Double? = nil,
        budget: Double? = nil,
        actualCost: Double? = nil,
        repeatRule: TaskRepeatRule? = nil,
        lastCompletedAt: Date? = nil
    ) {
        self.isDone = isDone
        self.priority = priority
        self.progress = progress
        self.startDate = startDate
        self.dueDate = dueDate
        self.pilotMailTodoID = pilotMailTodoID
        self.pilotMailTodoTitle = pilotMailTodoTitle
        self.syncWithPilotMail = syncWithPilotMail
        self.notes = notes
        self.isMilestone = isMilestone
        self.durationDays = durationDays
        self.effortHours = effortHours
        self.assignees = assignees
        self.dependencies = dependencies
        self.fixedCost = fixedCost
        self.budget = budget
        self.actualCost = actualCost
        self.repeatRule = repeatRule
        self.lastCompletedAt = lastCompletedAt
    }

    enum CodingKeys: String, CodingKey {
        case isDone, priority, progress, startDate, dueDate, pilotMailTodoID, pilotMailTodoTitle, syncWithPilotMail, notes
        case isMilestone, durationDays, effortHours, assignees, dependencies, fixedCost, budget, actualCost
        case repeatRule, lastCompletedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isDone = try c.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        priority = try c.decodeIfPresent(Int.self, forKey: .priority)
        progress = try c.decodeIfPresent(Int.self, forKey: .progress)
        startDate = try c.decodeIfPresent(Date.self, forKey: .startDate)
        dueDate = try c.decodeIfPresent(Date.self, forKey: .dueDate)
        pilotMailTodoID = try c.decodeIfPresent(String.self, forKey: .pilotMailTodoID)
        pilotMailTodoTitle = try c.decodeIfPresent(String.self, forKey: .pilotMailTodoTitle)
        syncWithPilotMail = try c.decodeIfPresent(Bool.self, forKey: .syncWithPilotMail)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        isMilestone = try c.decodeIfPresent(Bool.self, forKey: .isMilestone) ?? false
        durationDays = try c.decodeIfPresent(Double.self, forKey: .durationDays)
        effortHours = try c.decodeIfPresent(Double.self, forKey: .effortHours)
        assignees = try c.decodeIfPresent([String].self, forKey: .assignees) ?? []
        dependencies = try c.decodeIfPresent([TaskDependency].self, forKey: .dependencies) ?? []
        fixedCost = try c.decodeIfPresent(Double.self, forKey: .fixedCost)
        budget = try c.decodeIfPresent(Double.self, forKey: .budget)
        actualCost = try c.decodeIfPresent(Double.self, forKey: .actualCost)
        repeatRule = try c.decodeIfPresent(TaskRepeatRule.self, forKey: .repeatRule)
        lastCompletedAt = try c.decodeIfPresent(Date.self, forKey: .lastCompletedAt)
    }
}

// MARK: - PilotMail Integration Models

public struct EmbeddedEmailRef: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var conversationKey: String
    public var account: String
    public var subject: String
    public var fromName: String
    public var fromAddress: String
    public var date: Date?
    public var snippet: String
    public var snapshotRelativePath: String?
    public var messageIDHeader: String?
    public var folderHint: String?
    public var messageCount: Int
    public var hasAttachments: Bool
    public var addedAt: Date

    public init(
        id: UUID = UUID(),
        conversationKey: String,
        account: String = "",
        subject: String,
        fromName: String = "",
        fromAddress: String = "",
        date: Date? = nil,
        snippet: String = "",
        snapshotRelativePath: String? = nil,
        messageIDHeader: String? = nil,
        folderHint: String? = nil,
        messageCount: Int = 1,
        hasAttachments: Bool = false,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.conversationKey = conversationKey
        self.account = account
        self.subject = subject
        self.fromName = fromName
        self.fromAddress = fromAddress
        self.date = date
        self.snippet = snippet
        self.snapshotRelativePath = snapshotRelativePath
        self.messageIDHeader = messageIDHeader
        self.folderHint = folderHint
        self.messageCount = max(1, messageCount)
        self.hasAttachments = hasAttachments
        self.addedAt = addedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, conversationKey, account, subject, fromName, fromAddress, date, snippet
        case snapshotRelativePath, messageIDHeader, folderHint, messageCount, hasAttachments, addedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        conversationKey = try c.decodeIfPresent(String.self, forKey: .conversationKey) ?? ""
        account = try c.decodeIfPresent(String.self, forKey: .account) ?? ""
        subject = try c.decodeIfPresent(String.self, forKey: .subject) ?? "(No Subject)"
        fromName = try c.decodeIfPresent(String.self, forKey: .fromName) ?? ""
        fromAddress = try c.decodeIfPresent(String.self, forKey: .fromAddress) ?? ""
        date = try c.decodeIfPresent(Date.self, forKey: .date)
        snippet = try c.decodeIfPresent(String.self, forKey: .snippet) ?? ""
        snapshotRelativePath = try c.decodeIfPresent(String.self, forKey: .snapshotRelativePath)
        messageIDHeader = try c.decodeIfPresent(String.self, forKey: .messageIDHeader)
        folderHint = try c.decodeIfPresent(String.self, forKey: .folderHint)
        messageCount = max(1, try c.decodeIfPresent(Int.self, forKey: .messageCount) ?? 1)
        hasAttachments = try c.decodeIfPresent(Bool.self, forKey: .hasAttachments) ?? false
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
    }
}

public struct EmailSnapshotMessage: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var from: String
    public var to: String
    public var cc: String
    public var date: Date?
    public var subject: String
    public var textBody: String
    public var htmlBody: String
    public var attachmentNames: [String]
    public var messageIDHeader: String?

    public init(
        id: String,
        from: String,
        to: String = "",
        cc: String = "",
        date: Date? = nil,
        subject: String = "",
        textBody: String = "",
        htmlBody: String = "",
        attachmentNames: [String] = [],
        messageIDHeader: String? = nil
    ) {
        self.id = id
        self.from = from
        self.to = to
        self.cc = cc
        self.date = date
        self.subject = subject
        self.textBody = textBody
        self.htmlBody = htmlBody
        self.attachmentNames = attachmentNames
        self.messageIDHeader = messageIDHeader
    }
}

public struct EmailSnapshotPackage: Codable, Equatable, Sendable {
    public var conversationKey: String
    public var account: String
    public var subject: String
    public var capturedAt: Date
    public var messages: [EmailSnapshotMessage]

    public init(
        conversationKey: String,
        account: String = "",
        subject: String,
        capturedAt: Date = Date(),
        messages: [EmailSnapshotMessage]
    ) {
        self.conversationKey = conversationKey
        self.account = account
        self.subject = subject
        self.capturedAt = capturedAt
        self.messages = messages
    }
}

public struct LinkedMailFolderRef: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var account: String
    public var name: String
    public var path: String
    public var isLabel: Bool
    public var addedAt: Date
    public var iconSize: Double?

    public var resolvedIconSize: Double {
        max(20.0, min(96.0, iconSize ?? 32.0))
    }

    public init(
        id: UUID = UUID(),
        account: String,
        name: String,
        path: String,
        isLabel: Bool = false,
        addedAt: Date = Date(),
        iconSize: Double? = nil
    ) {
        self.id = id
        self.account = account
        self.name = name
        self.path = path
        self.isLabel = isLabel
        self.addedAt = addedAt
        self.iconSize = iconSize
    }

    enum CodingKeys: String, CodingKey {
        case id, account, name, path, isLabel, addedAt, iconSize
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        account = try c.decodeIfPresent(String.self, forKey: .account) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Folder"
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? name
        isLabel = try c.decodeIfPresent(Bool.self, forKey: .isLabel) ?? false
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize)
    }
}

public struct LinkedCalendarEventRef: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var eventID: String
    public var seriesKey: String?
    public var linkWholeSeries: Bool
    public var account: String
    public var calendarID: String
    public var calendarName: String
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    public var location: String?
    public var addedAt: Date

    public init(
        id: UUID = UUID(),
        eventID: String,
        seriesKey: String? = nil,
        linkWholeSeries: Bool = false,
        account: String = "",
        calendarID: String = "",
        calendarName: String = "",
        title: String,
        start: Date,
        end: Date,
        allDay: Bool = false,
        location: String? = nil,
        addedAt: Date = Date()
    ) {
        self.id = id
        self.eventID = eventID
        self.seriesKey = seriesKey
        self.linkWholeSeries = linkWholeSeries
        self.account = account
        self.calendarID = calendarID
        self.calendarName = calendarName
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.location = location
        self.addedAt = addedAt
    }
}

public enum AttachmentKind: String, Codable, Sendable {
    case document
    case email
    case folder
}

public enum AttachmentStorageMode: String, Codable, Sendable {
    case linked
    case embedded
}

public enum VolumeKind: String, Codable, Sendable {
    case local
    case usb
    case network
    case unknown
}

public struct TopicAttachment: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: AttachmentKind
    public var storageMode: AttachmentStorageMode
    public var displayName: String
    public var fileExtension: String
    public var relativePath: String?
    public var externalPath: String?
    public var bookmarkBase64: String?
    public var volumeName: String?
    public var volumeKind: VolumeKind
    public var networkServerURL: String?
    public var fileSizeBytes: Int64?
    public var addedAt: Date
    public var displayWidth: Double?
    public var aspectRatio: Double?
    // Phase L4: Cached offline preview snapshot for linked USB/network files
    public var cachedPreviewRelativePath: String?
    public var cachedPreviewCapturedAt: Date?

    public var resolvedWidth: Double {
        max(24.0, min(320.0, displayWidth ?? 38.0))
    }

    public var resolvedHeight: Double {
        let ratio = max(0.35, min(3.0, aspectRatio ?? 1.0))
        return max(24.0, resolvedWidth / ratio)
    }

    public init(
        id: UUID = UUID(),
        kind: AttachmentKind = .document,
        storageMode: AttachmentStorageMode = .linked,
        displayName: String,
        fileExtension: String = "",
        relativePath: String? = nil,
        externalPath: String? = nil,
        bookmarkBase64: String? = nil,
        volumeName: String? = nil,
        volumeKind: VolumeKind = .local,
        networkServerURL: String? = nil,
        fileSizeBytes: Int64? = nil,
        addedAt: Date = Date(),
        displayWidth: Double? = nil,
        aspectRatio: Double? = nil,
        cachedPreviewRelativePath: String? = nil,
        cachedPreviewCapturedAt: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.storageMode = storageMode
        self.displayName = displayName
        self.fileExtension = fileExtension.isEmpty ? (displayName as NSString).pathExtension.lowercased() : fileExtension.lowercased()
        self.relativePath = relativePath
        self.externalPath = externalPath
        self.bookmarkBase64 = bookmarkBase64
        self.volumeName = volumeName
        self.volumeKind = volumeKind
        self.networkServerURL = networkServerURL
        self.fileSizeBytes = fileSizeBytes
        self.addedAt = addedAt
        self.displayWidth = displayWidth
        self.aspectRatio = aspectRatio
        self.cachedPreviewRelativePath = cachedPreviewRelativePath
        self.cachedPreviewCapturedAt = cachedPreviewCapturedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, storageMode, displayName, fileExtension, relativePath, externalPath
        case bookmarkBase64, volumeName, volumeKind, networkServerURL, fileSizeBytes, addedAt
        case displayWidth, aspectRatio, cachedPreviewRelativePath, cachedPreviewCapturedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        if let rawKind = try c.decodeIfPresent(String.self, forKey: .kind),
           let parsed = AttachmentKind(rawValue: rawKind) {
            kind = parsed
        } else {
            kind = .document
        }
        relativePath = try c.decodeIfPresent(String.self, forKey: .relativePath)
        externalPath = try c.decodeIfPresent(String.self, forKey: .externalPath)
        storageMode = try c.decodeIfPresent(AttachmentStorageMode.self, forKey: .storageMode) ?? (relativePath != nil ? .embedded : .linked)
        let name = try c.decodeIfPresent(String.self, forKey: .displayName) ?? "Attachment"
        displayName = name
        let ext = try c.decodeIfPresent(String.self, forKey: .fileExtension) ?? ""
        fileExtension = ext.isEmpty ? (name as NSString).pathExtension.lowercased() : ext.lowercased()
        bookmarkBase64 = try c.decodeIfPresent(String.self, forKey: .bookmarkBase64)
        volumeName = try c.decodeIfPresent(String.self, forKey: .volumeName)
        volumeKind = try c.decodeIfPresent(VolumeKind.self, forKey: .volumeKind) ?? .local
        networkServerURL = try c.decodeIfPresent(String.self, forKey: .networkServerURL)
        fileSizeBytes = try c.decodeIfPresent(Int64.self, forKey: .fileSizeBytes)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? Date()
        displayWidth = try c.decodeIfPresent(Double.self, forKey: .displayWidth)
        aspectRatio = try c.decodeIfPresent(Double.self, forKey: .aspectRatio)
        cachedPreviewRelativePath = try c.decodeIfPresent(String.self, forKey: .cachedPreviewRelativePath)
        cachedPreviewCapturedAt = try c.decodeIfPresent(Date.self, forKey: .cachedPreviewCapturedAt)
    }
}

public struct TopicLink: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var urlString: String
    public var kind: TopicLinkKind
    public var targetMapID: UUID?
    public var targetTopicID: UUID?

    public init(
        id: UUID = UUID(),
        title: String,
        urlString: String,
        kind: TopicLinkKind = .web,
        targetMapID: UUID? = nil,
        targetTopicID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.urlString = urlString
        self.kind = kind
        self.targetMapID = targetMapID
        self.targetTopicID = targetTopicID
    }

    enum CodingKeys: String, CodingKey {
        case id, title, urlString, kind, targetMapID, targetTopicID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Link"
        urlString = try c.decodeIfPresent(String.self, forKey: .urlString) ?? ""
        kind = try c.decodeIfPresent(TopicLinkKind.self, forKey: .kind) ?? .web
        targetMapID = try c.decodeIfPresent(UUID.self, forKey: .targetMapID)
        targetTopicID = try c.decodeIfPresent(UUID.self, forKey: .targetTopicID)
    }
}

public struct MapBoundary: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var topicID: UUID
    public var label: String?
    public var colorHex: String?
    public var shape: BoundaryShape

    public init(
        id: UUID = UUID(),
        topicID: UUID,
        label: String? = nil,
        colorHex: String? = nil,
        shape: BoundaryShape = .roundedBox
    ) {
        self.id = id
        self.topicID = topicID
        self.label = label
        self.colorHex = colorHex
        self.shape = shape
    }

    enum CodingKeys: String, CodingKey {
        case id, topicID, label, colorHex, shape
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        topicID = try c.decode(UUID.self, forKey: .topicID)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)
        shape = try c.decodeIfPresent(BoundaryShape.self, forKey: .shape) ?? .roundedBox
    }
}

public struct MapRelationship: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var fromID: UUID
    public var toID: UUID
    public var label: String?
    public var colorHex: String?
    public var isDashed: Bool
    public var arrowStyle: RelationshipArrowStyle
    public var startAnchor: Point2D?
    public var endAnchor: Point2D?
    public var controlOffset: Point2D?

    public init(
        id: UUID = UUID(),
        fromID: UUID,
        toID: UUID,
        label: String? = nil,
        colorHex: String? = nil,
        isDashed: Bool = true,
        arrowStyle: RelationshipArrowStyle = .end,
        startAnchor: Point2D? = nil,
        endAnchor: Point2D? = nil,
        controlOffset: Point2D? = nil
    ) {
        self.id = id
        self.fromID = fromID
        self.toID = toID
        self.label = label
        self.colorHex = colorHex
        self.isDashed = isDashed
        self.arrowStyle = arrowStyle
        self.startAnchor = startAnchor
        self.endAnchor = endAnchor
        self.controlOffset = controlOffset
    }

    enum CodingKeys: String, CodingKey {
        case id, fromID, toID, label, colorHex, isDashed, arrowStyle
        case startAnchor, endAnchor, controlOffset
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        fromID = try c.decode(UUID.self, forKey: .fromID)
        toID = try c.decode(UUID.self, forKey: .toID)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        colorHex = try c.decodeIfPresent(String.self, forKey: .colorHex)
        isDashed = try c.decodeIfPresent(Bool.self, forKey: .isDashed) ?? true
        arrowStyle = try c.decodeIfPresent(RelationshipArrowStyle.self, forKey: .arrowStyle) ?? .end
        startAnchor = try c.decodeIfPresent(Point2D.self, forKey: .startAnchor)
        endAnchor = try c.decodeIfPresent(Point2D.self, forKey: .endAnchor)
        controlOffset = try c.decodeIfPresent(Point2D.self, forKey: .controlOffset)
    }

    public var hasCustomGeometry: Bool {
        startAnchor != nil || endAnchor != nil || controlOffset != nil
    }
}

public struct MapSummary: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var parentID: UUID
    public var childIDs: [UUID]
    public var summaryTopicID: UUID
    public var colorHex: String?

    public init(
        id: UUID = UUID(),
        parentID: UUID,
        childIDs: [UUID],
        summaryTopicID: UUID,
        colorHex: String? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.childIDs = childIDs
        self.summaryTopicID = summaryTopicID
        self.colorHex = colorHex
    }
}

// MARK: - Custom Properties, Roll-Ups & Formulas (Phase L2)

public enum PropertyValueType: String, Codable, CaseIterable, Identifiable, Sendable {
    case text
    case number
    case currency
    case percent
    case date
    case boolean
    case formula

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .text: return "Text"
        case .number: return "Number"
        case .currency: return "Currency"
        case .percent: return "Percent"
        case .date: return "Date"
        case .boolean: return "Yes / No"
        case .formula: return "Formula"
        }
    }

    public var supportsRollup: Bool {
        self == .number || self == .currency || self == .percent
    }
}

public enum PropertyRollupOp: String, Codable, CaseIterable, Identifiable, Sendable {
    case none
    case sum
    case average
    case min
    case max
    case count

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "Manual"
        case .sum: return "Sum (Σ)"
        case .average: return "Average"
        case .min: return "Min"
        case .max: return "Max"
        case .count: return "Count"
        }
    }

    public var shortLabel: String {
        switch self {
        case .none: return ""
        case .sum: return "Σ"
        case .average: return "Avg"
        case .min: return "Min"
        case .max: return "Max"
        case .count: return "#"
        }
    }
}

public enum PropertyRollupScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case directChildren
    case allDescendants

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .directChildren: return "Direct Subtopics"
        case .allDescendants: return "All Descendants"
        }
    }
}

public struct TopicProperty: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var type: PropertyValueType
    public var value: String
    public var formula: String?
    public var rollupOp: PropertyRollupOp
    public var rollupScope: PropertyRollupScope
    public var rollupSourceKey: String?
    public var currencySymbol: String?
    public var showOnTopic: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        type: PropertyValueType = .text,
        value: String = "",
        formula: String? = nil,
        rollupOp: PropertyRollupOp = .none,
        rollupScope: PropertyRollupScope = .directChildren,
        rollupSourceKey: String? = nil,
        currencySymbol: String? = nil,
        showOnTopic: Bool = true
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.value = value
        self.formula = formula
        self.rollupOp = rollupOp
        self.rollupScope = rollupScope
        self.rollupSourceKey = rollupSourceKey
        self.currencySymbol = currencySymbol
        self.showOnTopic = showOnTopic
    }

    enum CodingKeys: String, CodingKey {
        case id, name, type, value, formula, rollupOp, rollupScope
        case rollupSourceKey, currencySymbol, showOnTopic
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Property"
        type = try c.decodeIfPresent(PropertyValueType.self, forKey: .type) ?? .text
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
        formula = try c.decodeIfPresent(String.self, forKey: .formula)
        rollupOp = try c.decodeIfPresent(PropertyRollupOp.self, forKey: .rollupOp) ?? .none
        rollupScope = try c.decodeIfPresent(PropertyRollupScope.self, forKey: .rollupScope) ?? .directChildren
        rollupSourceKey = try c.decodeIfPresent(String.self, forKey: .rollupSourceKey)
        currencySymbol = try c.decodeIfPresent(String.self, forKey: .currencySymbol)
        showOnTopic = try c.decodeIfPresent(Bool.self, forKey: .showOnTopic) ?? true
    }
}

// MARK: - SmartRules (Phase L2)

public enum SmartRuleMatchMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case any

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "ALL conditions"
        case .any: return "ANY condition"
        }
    }
}

public enum SmartRuleConditionField: String, Codable, CaseIterable, Identifiable, Sendable {
    case title
    case tag
    case icon
    case taskStatus
    case taskPriority
    case taskProgress
    case propertyValue
    case depth
    case childCount
    case hasNotes
    case hasAttachments
    case hasEmails

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .title: return "Title"
        case .tag: return "Tag"
        case .icon: return "Icon / Marker"
        case .taskStatus: return "Task Status"
        case .taskPriority: return "Task Priority"
        case .taskProgress: return "Task Progress (%)"
        case .propertyValue: return "Property"
        case .depth: return "Topic Depth"
        case .childCount: return "Subtopic Count"
        case .hasNotes: return "Has Notes"
        case .hasAttachments: return "Has Files"
        case .hasEmails: return "Has Emails"
        }
    }

    public var isBooleanField: Bool {
        self == .hasNotes || self == .hasAttachments || self == .hasEmails
    }
}

public enum SmartRuleOperator: String, Codable, CaseIterable, Identifiable, Sendable {
    case equals
    case notEquals
    case contains
    case notContains
    case greaterThan
    case greaterOrEqual
    case lessThan
    case lessOrEqual
    case isEmpty
    case isNotEmpty
    case isTrue
    case isFalse

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .equals: return "is"
        case .notEquals: return "is not"
        case .contains: return "contains"
        case .notContains: return "does not contain"
        case .greaterThan: return ">"
        case .greaterOrEqual: return "≥"
        case .lessThan: return "<"
        case .lessOrEqual: return "≤"
        case .isEmpty: return "is empty"
        case .isNotEmpty: return "is not empty"
        case .isTrue: return "is true"
        case .isFalse: return "is false"
        }
    }

    public var requiresValue: Bool {
        switch self {
        case .isEmpty, .isNotEmpty, .isTrue, .isFalse: return false
        default: return true
        }
    }
}

public struct SmartRuleCondition: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var field: SmartRuleConditionField
    public var propertyName: String?
    public var op: SmartRuleOperator
    public var value: String

    public init(
        id: UUID = UUID(),
        field: SmartRuleConditionField = .title,
        propertyName: String? = nil,
        op: SmartRuleOperator = .contains,
        value: String = ""
    ) {
        self.id = id
        self.field = field
        self.propertyName = propertyName
        self.op = op
        self.value = value
    }

    enum CodingKeys: String, CodingKey {
        case id, field, propertyName, op, value
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        field = try c.decodeIfPresent(SmartRuleConditionField.self, forKey: .field) ?? .title
        propertyName = try c.decodeIfPresent(String.self, forKey: .propertyName)
        op = try c.decodeIfPresent(SmartRuleOperator.self, forKey: .op) ?? .equals
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
    }
}

public enum SmartRuleActionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case setFillColor
    case setBorderColor
    case setTextColor
    case setShape
    case setBold
    case addIcon
    case addTag
    case setProperty

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .setFillColor: return "Set Fill Color"
        case .setBorderColor: return "Set Border Color"
        case .setTextColor: return "Set Text Color"
        case .setShape: return "Set Shape"
        case .setBold: return "Set Bold Text"
        case .addIcon: return "Add Icon / Marker"
        case .addTag: return "Add Tag"
        case .setProperty: return "Set Property"
        }
    }
}

public struct SmartRuleAction: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: SmartRuleActionKind
    public var value: String
    public var propertyName: String?

    public init(
        id: UUID = UUID(),
        kind: SmartRuleActionKind = .setFillColor,
        value: String = "#FEE2E2",
        propertyName: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.value = value
        self.propertyName = propertyName
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, value, propertyName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = try c.decodeIfPresent(SmartRuleActionKind.self, forKey: .kind) ?? .setFillColor
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
        propertyName = try c.decodeIfPresent(String.self, forKey: .propertyName)
    }
}

public struct SmartRule: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public var matchMode: SmartRuleMatchMode
    public var conditions: [SmartRuleCondition]
    public var actions: [SmartRuleAction]

    public init(
        id: UUID = UUID(),
        name: String = "New Rule",
        isEnabled: Bool = true,
        matchMode: SmartRuleMatchMode = .all,
        conditions: [SmartRuleCondition] = [],
        actions: [SmartRuleAction] = []
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.matchMode = matchMode
        self.conditions = conditions
        self.actions = actions
    }

    enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, matchMode, conditions, actions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "New Rule"
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        matchMode = try c.decodeIfPresent(SmartRuleMatchMode.self, forKey: .matchMode) ?? .all
        conditions = try c.decodeIfPresent([SmartRuleCondition].self, forKey: .conditions) ?? []
        actions = try c.decodeIfPresent([SmartRuleAction].self, forKey: .actions) ?? []
    }
}

// MARK: - Nodes & Map

public struct TopicNode: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var parentID: UUID?
    public var childIDs: [UUID]
    public var title: String
    public var isCollapsed: Bool
    public var side: BranchSide?
    public var branchColorIndex: Int?
    public var manualOffset: Point2D?
    public var style: TopicStyle?
    public var image: TopicImage?
    public var notesMarkdown: String?
    public var task: TaskInfo?
    public var icons: [String]
    public var attachments: [TopicAttachment]
    public var links: [TopicLink]
    public var emails: [EmbeddedEmailRef]
    public var mailFolders: [LinkedMailFolderRef]
    public var calendarEvents: [LinkedCalendarEventRef]
    public var isCallout: Bool
    public var isSummary: Bool
    public var floatingOrigin: Point2D?
    public var tags: [String]
    public var subLayout: MapLayoutKind?
    public var properties: [TopicProperty]
    public var customWidth: Double?

    public init(
        id: UUID = UUID(),
        parentID: UUID? = nil,
        childIDs: [UUID] = [],
        title: String,
        isCollapsed: Bool = false,
        side: BranchSide? = nil,
        branchColorIndex: Int? = nil,
        manualOffset: Point2D? = nil,
        style: TopicStyle? = nil,
        image: TopicImage? = nil,
        notesMarkdown: String? = nil,
        task: TaskInfo? = nil,
        icons: [String] = [],
        attachments: [TopicAttachment] = [],
        links: [TopicLink] = [],
        emails: [EmbeddedEmailRef] = [],
        mailFolders: [LinkedMailFolderRef] = [],
        calendarEvents: [LinkedCalendarEventRef] = [],
        isCallout: Bool = false,
        isSummary: Bool = false,
        floatingOrigin: Point2D? = nil,
        tags: [String] = [],
        subLayout: MapLayoutKind? = nil,
        properties: [TopicProperty] = [],
        customWidth: Double? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.childIDs = childIDs
        self.title = title
        self.isCollapsed = isCollapsed
        self.side = side
        self.branchColorIndex = branchColorIndex
        self.manualOffset = manualOffset
        self.style = style
        self.image = image
        self.notesMarkdown = notesMarkdown
        self.task = task
        self.icons = icons
        self.attachments = attachments
        self.links = links
        self.emails = emails
        self.mailFolders = mailFolders
        self.calendarEvents = calendarEvents
        self.isCallout = isCallout
        self.isSummary = isSummary
        self.floatingOrigin = floatingOrigin
        self.tags = tags
        self.subLayout = subLayout
        self.properties = properties
        self.customWidth = customWidth
    }

    enum CodingKeys: String, CodingKey {
        case id, parentID, childIDs, title, isCollapsed, side, branchColorIndex
        case manualOffset, style, image, notesMarkdown, task, icons, attachments, links
        case emails, mailFolders, calendarEvents
        case isCallout, isSummary, floatingOrigin, tags, subLayout, properties, customWidth
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        parentID = try c.decodeIfPresent(UUID.self, forKey: .parentID)
        childIDs = try c.decodeIfPresent([UUID].self, forKey: .childIDs) ?? []
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled Topic"
        isCollapsed = try c.decodeIfPresent(Bool.self, forKey: .isCollapsed) ?? false
        side = try c.decodeIfPresent(BranchSide.self, forKey: .side)
        branchColorIndex = try c.decodeIfPresent(Int.self, forKey: .branchColorIndex)
        manualOffset = try c.decodeIfPresent(Point2D.self, forKey: .manualOffset)
        style = try c.decodeIfPresent(TopicStyle.self, forKey: .style)
        image = try c.decodeIfPresent(TopicImage.self, forKey: .image)
        notesMarkdown = try c.decodeIfPresent(String.self, forKey: .notesMarkdown)
        task = try c.decodeIfPresent(TaskInfo.self, forKey: .task)
        icons = try c.decodeIfPresent([String].self, forKey: .icons) ?? []
        attachments = try c.decodeIfPresent([TopicAttachment].self, forKey: .attachments) ?? []
        links = try c.decodeIfPresent([TopicLink].self, forKey: .links) ?? []
        emails = try c.decodeIfPresent([EmbeddedEmailRef].self, forKey: .emails) ?? []
        mailFolders = try c.decodeIfPresent([LinkedMailFolderRef].self, forKey: .mailFolders) ?? []
        calendarEvents = try c.decodeIfPresent([LinkedCalendarEventRef].self, forKey: .calendarEvents) ?? []
        isCallout = try c.decodeIfPresent(Bool.self, forKey: .isCallout) ?? false
        isSummary = try c.decodeIfPresent(Bool.self, forKey: .isSummary) ?? false
        floatingOrigin = try c.decodeIfPresent(Point2D.self, forKey: .floatingOrigin)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        subLayout = try c.decodeIfPresent(MapLayoutKind.self, forKey: .subLayout)
        properties = try c.decodeIfPresent([TopicProperty].self, forKey: .properties) ?? []
        customWidth = try c.decodeIfPresent(Double.self, forKey: .customWidth)
    }
}

public struct MindMapData: Codable, Equatable, Identifiable, Sendable {
    public static let currentSchemaVersion = 2
    public static let branchPaletteCount = 6

    public var schemaVersion: Int
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var layout: MapLayoutKind
    public var themeID: String
    public var customTheme: MapTheme?
    public var rootID: UUID
    public var nodes: [UUID: TopicNode]
    public var boundaries: [MapBoundary]
    public var relationships: [MapRelationship]
    public var floatingRootIDs: [UUID]
    public var summaries: [MapSummary]
    public var background: CanvasBackground?
    public var smartRules: [SmartRule]
    public var projectResources: [ProjectResource]
    public var projectSettings: ProjectSettings
    public var syncRevision: Int?
    public var lastEditedByDeviceID: String?
    public var lastEditedByDeviceName: String?

    public init(
        schemaVersion: Int = MindMapData.currentSchemaVersion,
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        modifiedAt: Date = Date(),
        layout: MapLayoutKind = .radial,
        themeID: String = "default",
        customTheme: MapTheme? = nil,
        rootID: UUID,
        nodes: [UUID: TopicNode],
        boundaries: [MapBoundary] = [],
        relationships: [MapRelationship] = [],
        floatingRootIDs: [UUID] = [],
        summaries: [MapSummary] = [],
        background: CanvasBackground? = nil,
        smartRules: [SmartRule] = [],
        projectResources: [ProjectResource] = [],
        projectSettings: ProjectSettings = ProjectSettings(),
        syncRevision: Int? = nil,
        lastEditedByDeviceID: String? = nil,
        lastEditedByDeviceName: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.layout = layout
        self.themeID = themeID
        self.customTheme = customTheme
        self.rootID = rootID
        self.nodes = nodes
        self.boundaries = boundaries
        self.relationships = relationships
        self.floatingRootIDs = floatingRootIDs
        self.summaries = summaries
        self.background = background
        self.smartRules = smartRules
        self.projectResources = projectResources
        self.projectSettings = projectSettings
        self.syncRevision = syncRevision
        self.lastEditedByDeviceID = lastEditedByDeviceID
        self.lastEditedByDeviceName = lastEditedByDeviceName
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion, id, title, createdAt, modifiedAt, layout, themeID, customTheme
        case rootID, nodes, boundaries, relationships, floatingRootIDs, summaries, background
        case smartRules, projectResources, projectSettings
        case syncRevision, lastEditedByDeviceID, lastEditedByDeviceName
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled Map"
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt) ?? createdAt
        layout = try c.decodeIfPresent(MapLayoutKind.self, forKey: .layout) ?? .radial
        themeID = try c.decodeIfPresent(String.self, forKey: .themeID) ?? "default"
        customTheme = try c.decodeIfPresent(MapTheme.self, forKey: .customTheme)
        rootID = try c.decode(UUID.self, forKey: .rootID)
        if let stringKeyed = try? c.decode([String: TopicNode].self, forKey: .nodes) {
            var map: [UUID: TopicNode] = [:]
            for (k, v) in stringKeyed {
                if let uuid = UUID(uuidString: k) {
                    map[uuid] = v
                } else {
                    map[v.id] = v
                }
            }
            nodes = map
        } else {
            nodes = try c.decode([UUID: TopicNode].self, forKey: .nodes)
        }
        boundaries = try c.decodeIfPresent([MapBoundary].self, forKey: .boundaries) ?? []
        relationships = try c.decodeIfPresent([MapRelationship].self, forKey: .relationships) ?? []
        floatingRootIDs = try c.decodeIfPresent([UUID].self, forKey: .floatingRootIDs) ?? []
        summaries = try c.decodeIfPresent([MapSummary].self, forKey: .summaries) ?? []
        background = try c.decodeIfPresent(CanvasBackground.self, forKey: .background)
        smartRules = try c.decodeIfPresent([SmartRule].self, forKey: .smartRules) ?? []
        projectResources = try c.decodeIfPresent([ProjectResource].self, forKey: .projectResources) ?? []
        projectSettings = try c.decodeIfPresent(ProjectSettings.self, forKey: .projectSettings) ?? ProjectSettings()
        syncRevision = try c.decodeIfPresent(Int.self, forKey: .syncRevision)
        lastEditedByDeviceID = try c.decodeIfPresent(String.self, forKey: .lastEditedByDeviceID)
        lastEditedByDeviceName = try c.decodeIfPresent(String.self, forKey: .lastEditedByDeviceName)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(modifiedAt, forKey: .modifiedAt)
        try c.encode(layout, forKey: .layout)
        try c.encode(themeID, forKey: .themeID)
        try c.encodeIfPresent(customTheme, forKey: .customTheme)
        try c.encode(rootID, forKey: .rootID)
        var stringKeyed: [String: TopicNode] = [:]
        stringKeyed.reserveCapacity(nodes.count)
        for (k, v) in nodes {
            stringKeyed[k.uuidString] = v
        }
        try c.encode(stringKeyed, forKey: .nodes)
        try c.encode(boundaries, forKey: .boundaries)
        try c.encode(relationships, forKey: .relationships)
        try c.encode(floatingRootIDs, forKey: .floatingRootIDs)
        try c.encode(summaries, forKey: .summaries)
        try c.encodeIfPresent(background, forKey: .background)
        try c.encode(smartRules, forKey: .smartRules)
        try c.encode(projectResources, forKey: .projectResources)
        try c.encode(projectSettings, forKey: .projectSettings)
        try c.encodeIfPresent(syncRevision, forKey: .syncRevision)
        try c.encodeIfPresent(lastEditedByDeviceID, forKey: .lastEditedByDeviceID)
        try c.encodeIfPresent(lastEditedByDeviceName, forKey: .lastEditedByDeviceName)
    }

    // MARK: - Helpers

    public var rootNode: TopicNode? { nodes[rootID] }
    public func node(_ id: UUID) -> TopicNode? { nodes[id] }
    public func children(of id: UUID) -> [TopicNode] {
        guard let node = nodes[id] else { return [] }
        return node.childIDs.compactMap { nodes[$0] }
    }

    public func depth(of id: UUID) -> Int {
        var d = 0
        var current = id
        var visited = Set<UUID>()
        while let parent = nodes[current]?.parentID, !visited.contains(current) {
            visited.insert(current)
            d += 1
            current = parent
        }
        return d
    }

    public func breadcrumb(to id: UUID) -> [String] {
        var titles: [String] = []
        var current: UUID? = id
        var visited = Set<UUID>()
        while let cid = current, !visited.contains(cid), let node = nodes[cid] {
            visited.insert(cid)
            titles.append(node.title)
            current = node.parentID
        }
        return titles.reversed()
    }

    public func isDescendant(_ candidate: UUID, of ancestor: UUID) -> Bool {
        var current = nodes[candidate]?.parentID
        var visited = Set<UUID>()
        while let parent = current, !visited.contains(parent) {
            if parent == ancestor { return true }
            visited.insert(parent)
            current = nodes[parent]?.parentID
        }
        return false
    }

    public func allDescendants(of id: UUID) -> [UUID] {
        var result: [UUID] = []
        var stack: [UUID] = nodes[id]?.childIDs.reversed() ?? []
        var visited = Set<UUID>([id])
        while let next = stack.popLast() {
            if visited.contains(next) { continue }
            visited.insert(next)
            result.append(next)
            if let children = nodes[next]?.childIDs {
                stack.append(contentsOf: children.reversed())
            }
        }
        return result
    }

    public func hiddenDescendantCount(of id: UUID) -> Int {
        guard let node = nodes[id], node.isCollapsed else { return 0 }
        return allDescendants(of: id).count
    }

    public func effectiveBranchColorIndex(of id: UUID) -> Int {
        if id == rootID { return 0 }
        var current = id
        var visited = Set<UUID>()
        while let node = nodes[current], !visited.contains(current) {
            visited.insert(current)
            if let idx = node.style?.branchColorIndex ?? node.branchColorIndex {
                return abs(idx) % Self.branchPaletteCount
            }
            guard let parent = node.parentID, parent != rootID else {
                if let rootChildren = nodes[rootID]?.childIDs,
                   let pos = rootChildren.firstIndex(of: current) {
                    return pos % Self.branchPaletteCount
                }
                return 0
            }
            current = parent
        }
        return 0
    }

    public func effectiveBranchHex(of id: UUID, theme: MapTheme) -> String {
        var current = id
        var visited = Set<UUID>()
        while let node = nodes[current], !visited.contains(current) {
            visited.insert(current)
            if let hex = node.style?.branchColorHex, !hex.isEmpty {
                return hex
            }
            if node.parentID == rootID { break }
            guard let parent = node.parentID else { break }
            current = parent
        }
        return theme.branchHex(at: effectiveBranchColorIndex(of: id))
    }

    public func effectiveBranchLineStyle(of id: UUID, theme: MapTheme) -> BranchLineStyle {
        if let explicit = nodes[id]?.style?.branchLineStyle { return explicit }
        return theme.defaultBranchStyle
    }

    public func effectiveBranchDashed(of id: UUID) -> Bool {
        nodes[id]?.style?.branchDashed ?? false
    }

    public func effectiveSide(of id: UUID) -> BranchSide {
        if id == rootID { return .right }
        switch layout {
        case .logicLeft, .fishbone: return .left
        case .logicRight, .orgChartDown, .orgChartUp, .flowchart, .swimlane, .timelineHorizontal, .timelineVertical, .venn: return .right
        case .radial:
            var current = id
            var visited = Set<UUID>()
            while let node = nodes[current], !visited.contains(current) {
                visited.insert(current)
                if node.parentID == rootID {
                    return node.side ?? .right
                }
                guard let parent = node.parentID else { break }
                current = parent
            }
            return .right
        }
    }

    public func visibleNodeIDs() -> [UUID] {
        var result: [UUID] = []
        var visited = Set<UUID>()
        func walk(_ id: UUID) {
            guard !visited.contains(id), let node = nodes[id] else { return }
            visited.insert(id)
            result.append(id)
            guard !node.isCollapsed else { return }
            for cid in node.childIDs {
                walk(cid)
            }
        }
        walk(rootID)
        for fid in floatingRootIDs {
            walk(fid)
        }
        for s in summaries {
            walk(s.summaryTopicID)
        }
        return result
    }

    public func resolvedTheme(savedCustomThemes: [MapTheme] = []) -> MapTheme {
        MapTheme.resolve(themeID: themeID, customTheme: customTheme, savedCustomThemes: savedCustomThemes)
    }

    public func boundary(for topicID: UUID) -> MapBoundary? {
        boundaries.first { $0.topicID == topicID }
    }

    // MARK: - Factories

    public static func blank(title: String = "Central Topic", layout: MapLayoutKind = .radial) -> MindMapData {
        let now = Date()
        let rootID = UUID()
        let root = TopicNode(id: rootID, parentID: nil, childIDs: [], title: title)
        return MindMapData(
            title: title,
            createdAt: now,
            modifiedAt: now,
            layout: layout,
            rootID: rootID,
            nodes: [rootID: root]
        )
    }

    public static func welcomeSample() -> MindMapData {
        var map = MindMapData.blank(title: "Welcome to PilotMap", layout: .radial)

        if let getStarted = map.addChild(to: map.rootID, title: "Getting Started", preferredSide: .right) {
            map.toggleIcon("idea", on: [getStarted])
            if let t1 = map.addChild(to: getStarted, title: "Press Tab to add a subtopic") {
                map.setNotes("Quickly build deep branches with **Tab** and siblings with **Return**.", on: t1)
            }
            map.addChild(to: getStarted, title: "Press Return to add a sibling")
            map.addChild(to: getStarted, title: "Mousewheel zooms toward pointer")
        }

        if let organize = map.addChild(to: map.rootID, title: "Organize Fast", preferredSide: .right) {
            let tDrag = map.addChild(to: organize, title: "Drag topics onto another to reparent")
            map.addChild(to: organize, title: "Drag empty space to multi-select")
            map.addChild(to: organize, title: "Switch to Split, Outline, or Gantt view")
            map.toggleBoundary(on: organize, label: "Workflow Tips", shape: .roundedBox)
            if let firstIdea = map.nodes[map.rootID]?.childIDs.first, let tDrag {
                map.addRelationship(from: firstIdea, to: tDrag, label: "Try next")
            }
        }

        if let layouts = map.addChild(to: map.rootID, title: "Layouts & Navigation", preferredSide: .left) {
            map.addChild(to: layouts, title: "11 layouts incl. Timeline, Flowchart & Venn")
            map.addChild(to: layouts, title: "Hold both mouse buttons to pan")
            if let more = map.addChild(to: layouts, title: "Collapsed example branch") {
                map.addChild(to: more, title: "Click the badge to expand me!")
                map.addChild(to: more, title: "Dragging a collapsed topic moves everything inside")
                map.setCollapsed([more], collapsed: true)
            }
        }

        if let roadmap = map.addChild(to: map.rootID, title: "Explore More", preferredSide: .left) {
            if let f1 = map.addChild(to: roadmap, title: "Themes, Notes, Properties & SmartRules") {
                map.setTask(TaskInfo(isDone: false, priority: 2, progress: 0), on: [f1])
            }
            map.addChild(to: roadmap, title: "Link Documents, Drives & PilotMail")
            map.addChild(to: roadmap, title: "Sync with Dropbox & PilotMap for iPhone")
        }

        map.modifiedAt = Date()
        return map
    }
}

public struct MapPackageMeta: Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var modifiedAt: Date
    public var nodeCount: Int
    public var layout: MapLayoutKind
    public var syncRevision: Int?

    public init(id: UUID, title: String, modifiedAt: Date, nodeCount: Int, layout: MapLayoutKind, syncRevision: Int? = nil) {
        self.id = id
        self.title = title
        self.modifiedAt = modifiedAt
        self.nodeCount = nodeCount
        self.layout = layout
        self.syncRevision = syncRevision
    }

    public init(from map: MindMapData) {
        self.id = map.id
        self.title = map.title
        self.modifiedAt = map.modifiedAt
        self.nodeCount = map.nodes.count
        self.layout = map.layout
        self.syncRevision = map.syncRevision
    }

    enum CodingKeys: String, CodingKey {
        case id, title, modifiedAt, nodeCount, layout, syncRevision
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "Untitled Map"
        modifiedAt = try c.decodeIfPresent(Date.self, forKey: .modifiedAt) ?? Date()
        nodeCount = try c.decodeIfPresent(Int.self, forKey: .nodeCount) ?? 1
        layout = try c.decodeIfPresent(MapLayoutKind.self, forKey: .layout) ?? .radial
        syncRevision = try c.decodeIfPresent(Int.self, forKey: .syncRevision)
    }
}

public struct LibraryMapEntry: Identifiable, Equatable, Sendable {
    public var id: UUID { meta.id }
    public var url: URL
    public var meta: MapPackageMeta

    public init(url: URL, meta: MapPackageMeta) {
        self.url = url
        self.meta = meta
    }
}
