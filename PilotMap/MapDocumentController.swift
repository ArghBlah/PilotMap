import Foundation
import AppKit
import UniformTypeIdentifiers
import Observation
import PilotMapCore

enum WorkspaceViewMode: String, CaseIterable, Identifiable {
    case map = "Map"
    case split = "Split"
    case outline = "Outline"
    case gantt = "Gantt"
    case iconView = "Icons"
    case tagView = "Tags"
    var id: String { rawValue }
    var symbolName: String {
        switch self {
        case .map: return "point.3.connected.trianglepath.dotted"
        case .split: return "rectangle.split.2x1"
        case .outline: return "list.bullet.indent"
        case .gantt: return "chart.bar.xaxis"
        case .iconView: return "square.grid.2x2"
        case .tagView: return "tag"
        }
    }
}

enum SidebarMode: String, CaseIterable, Identifiable {
    case maps = "Maps"
    case index = "Index"
    var id: String { rawValue }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case style = "Style"
    case data = "Data"
    case notes = "Notes"
    case files = "Files"
    case task = "Tasks"
    var id: String { rawValue }
}

enum SaveStatus: Equatable {
    case saved
    case unsaved
    case saving
    case error(String)

    var label: String {
        switch self {
        case .saved: return "Saved"
        case .unsaved: return "Unsaved"
        case .saving: return "Saving…"
        case .error(let msg): return "Error: \(msg)"
        }
    }
}

@MainActor
@Observable
final class MapDocumentController {
    var map: MindMapData
    var packageURL: URL?
    var selectedIDs: Set<UUID>
    var primarySelectedID: UUID?
    var selectedRelationshipID: UUID?
    var editingNodeID: UUID?
    var pendingEditIsNewNode: Bool = false

    // Workspace & panels
    var sidebarMode: SidebarMode = .maps
    var viewMode: WorkspaceViewMode = .map
    var showMiniMap: Bool = true
    var showInspector: Bool = true
    var inspectorTab: InspectorTab = .style
    var showThemeEditor: Bool = false
    var showTemplatePicker: Bool = false
    var showGlobalSearch: Bool = false
    var searchCurrentMapOnly: Bool = false
    var pendingFileDrop: PendingFileDrop?
    var activeWorkbench: ActiveDocumentWorkbench?
    var showPilotMailPicker: Bool = false
    var pilotMailPickerInitialTab: PilotMailPickerSheet.Tab = .emails
    var syncingPilotMailNodeIDs: Set<UUID> = []
    @ObservationIgnored private var pendingPilotMailPushNodeIDs: Set<UUID> = []
    @ObservationIgnored private var pendingPilotMailPushTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var recentPilotMailPushDates: [UUID: Date] = [:]
    var activeEmailReader: ActiveEmailReader?
    var activeMailFolderBrowser: ActiveMailFolderBrowser?
    var activeTodoEditor: ActiveTodoEditor?
    var showSmartRulesSheet: Bool = false
    var showFilterPopover: Bool = false
    var showProjectResourcesSheet: Bool = false
    var showSanitizedExportSheet: Bool = false

    // Phase L2 & L3 live evaluation state
    var propertyEvaluation: MapEvaluationResult = .empty
    var smartRulesResult: SmartRulesResult = .empty
    var projectPlan: ProjectPlanResult = .empty
    var filterMode: MapFilterMode = .fade
    var filterCriteria: MapFilterCriteria = MapFilterCriteria()
    var filterEnabled: Bool = false
    var filterResult: MapFilterResult = .inactive

    // Unified selection for inline topic elements (1-click select, double-click / Space open, Delete removes ONLY this item)
    var selectedTopicItem: SelectedTopicItem?
    var focusedBranchRootID: UUID?

    // Interactive modes
    var isConnectingRelationship: Bool = false
    var relationshipSourceID: UUID?
    var formatPainterStyle: TopicStyle?
    var isFormatPainterActive: Bool = false
    var formatPainterLocked: Bool = false

    // Camera
    var zoomScale: CGFloat = 1.0
    var panOffset: CGPoint = .zero
    var viewportSize: CGSize = CGSize(width: 900, height: 600)
    var saveStatus: SaveStatus = .saved
    var undoHistory = UndoHistory<MindMapData>()

    // One-shot canvas triggers
    var fitRequestID: Int = 0
    var centerSelectionRequestID: Int = 0
    var focusCanvasRequestID: Int = 0
    var layoutVersion: Int = 0

    // Cached layout shared across Canvas, Overlay Editor, and MiniMap
    var latestLayout: MapLayoutResult = .empty

    // Callbacks into LibraryManager
    var onMapSaved: ((URL, MapPackageMeta) -> Void)?
    var onOpenMapAndTopic: ((UUID, UUID) -> Void)?
    var onError: ((String) -> Void)?

    private var saveTask: Task<Void, Never>?
    private var documentTasks: [Task<Void, Never>] = []
    @ObservationIgnored private nonisolated(unsafe) var bridgeObserverID: UUID?
    private var isDirty: Bool = false
    static let pasteboardType = NSPasteboard.PasteboardType("com.ErikSebellinRoss.pilotmap.subtrees")

    init(map: MindMapData = MindMapData.blank(title: "Untitled Map"), packageURL: URL? = nil) {
        self.map = map
        self.packageURL = packageURL
        self.selectedIDs = [map.rootID]
        self.primarySelectedID = map.rootID
        self.recomputeLayout()
        self.bridgeObserverID = PilotMailBridgeClient.shared.addBridgeChangeObserver { [weak self] in
            Task { @MainActor in
                await self?.syncLinkedTodosWithPilotMail()
            }
        }
    }

    deinit {
        if let bridgeObserverID {
            let id = bridgeObserverID
            Task { @MainActor in
                PilotMailBridgeClient.shared.removeBridgeChangeObserver(id)
            }
        }
    }

    var activeTheme: MapTheme {
        map.resolvedTheme(savedCustomThemes: ThemeStore.shared.customThemes)
    }

    var primaryNode: TopicNode? {
        guard let id = primarySelectedID else { return nil }
        return map.nodes[id]
    }

    var selectedRelationship: MapRelationship? {
        guard let id = selectedRelationshipID else { return nil }
        return map.relationships.first { $0.id == id }
    }

    func recomputeLayout() {
        let eval = FormulaEngine.evaluateAll(map: map)
        let rules = SmartRulesEngine.evaluate(map: map, evaluation: eval)
        let plan = ProjectPlanningEngine.analyze(map: map)
        let filter = MapFilterEngine.evaluate(
            map: map,
            criteria: filterCriteria,
            mode: filterMode,
            enabled: filterEnabled,
            evaluation: eval,
            smartRules: rules
        )
        propertyEvaluation = eval
        smartRulesResult = rules
        projectPlan = plan
        filterResult = filter
        latestLayout = LayoutEngine.computeLayout(
            for: map,
            theme: activeTheme,
            focusRootID: focusedBranchRootID,
            hiddenNodeIDs: filter.hiddenIDs,
            measure: { node, depth in
                TopicTextMeasurer.measure(node, depth: depth, evaluation: eval, smartRules: rules, projectPlan: plan)
            }
        )
    }

    func recomputeLayoutOnly() {
        let eval = propertyEvaluation
        let rules = smartRulesResult
        let plan = projectPlan
        let hidden = filterResult.hiddenIDs
        latestLayout = LayoutEngine.computeLayout(
            for: map,
            theme: activeTheme,
            focusRootID: focusedBranchRootID,
            hiddenNodeIDs: hidden,
            measure: { node, depth in
                TopicTextMeasurer.measure(node, depth: depth, evaluation: eval, smartRules: rules, projectPlan: plan)
            }
        )
    }

    // MARK: - Loading

    func load(map newMap: MindMapData, from url: URL, selectTopicID: UUID? = nil) {
        flushSaveNow()
        saveTask?.cancel()
        saveTask = nil
        for task in documentTasks { task.cancel() }
        documentTasks.removeAll()
        for task in pendingPilotMailPushTasks.values { task.cancel() }
        pendingPilotMailPushTasks.removeAll()
        syncingPilotMailNodeIDs.removeAll()
        pendingPilotMailPushNodeIDs.removeAll()
        recentPilotMailPushDates.removeAll()
        MapCanvasRenderer.clearImageCache()
        isDirty = false
        undoHistory.clear()
        map = newMap
        packageURL = url
        selectedRelationshipID = nil
        selectedTopicItem = nil
        focusedBranchRootID = nil
        filterCriteria = MapFilterCriteria()
        filterEnabled = false
        filterResult = .inactive
        isConnectingRelationship = false
        relationshipSourceID = nil
        editingNodeID = nil
        pendingEditIsNewNode = false
        saveStatus = .saved

        if let tid = selectTopicID, map.nodes[tid] != nil {
            map.expandAncestors(of: tid)
            selectedIDs = [tid]
            primarySelectedID = tid
            recomputeLayout()
            layoutVersion &+= 1
            requestCenterOnSelection()
        } else {
            selectedIDs = [newMap.rootID]
            primarySelectedID = newMap.rootID
            recomputeLayout()
            layoutVersion &+= 1
            requestFitToWindow()
        }
        let syncTask = Task { await syncLinkedTodosWithPilotMail() }
        documentTasks.append(syncTask)
    }

    // MARK: - Undo / Redo Core

    private func performMutation(actionName: String, coalesceKey: String? = nil, _ block: (inout MindMapData) -> Void) {
        let before = map
        var working = map
        block(&working)
        guard working != before else { return }
        undoHistory.record(previousState: before, label: actionName, coalesceKey: coalesceKey)
        map = working
        recomputeLayout()
        layoutVersion &+= 1
        scheduleAutoSave()
    }

    var canUndo: Bool { undoHistory.canUndo }
    var canRedo: Bool { undoHistory.canRedo }
    var undoLabel: String { undoHistory.undoActionName.map { "Undo \($0)" } ?? "Undo" }
    var redoLabel: String { undoHistory.redoActionName.map { "Redo \($0)" } ?? "Redo" }

    func undo() {
        editingNodeID = nil
        pendingEditIsNewNode = false
        guard let result = undoHistory.undo(current: map) else { return }
        map = result.state
        sanitizeSelection()
        recomputeLayout()
        layoutVersion &+= 1
        focusCanvasRequestID &+= 1
        scheduleAutoSave()
    }

    func redo() {
        editingNodeID = nil
        pendingEditIsNewNode = false
        guard let result = undoHistory.redo(current: map) else { return }
        map = result.state
        sanitizeSelection()
        recomputeLayout()
        layoutVersion &+= 1
        focusCanvasRequestID &+= 1
        scheduleAutoSave()
    }

    private func sanitizeSelection() {
        selectedIDs = selectedIDs.filter { map.nodes[$0] != nil }
        if let p = primarySelectedID, map.nodes[p] == nil {
            primarySelectedID = selectedIDs.first ?? map.rootID
        }
        if selectedIDs.isEmpty {
            selectedIDs = [map.rootID]
            primarySelectedID = map.rootID
        }
        if let rid = selectedRelationshipID, !map.relationships.contains(where: { $0.id == rid }) {
            selectedRelationshipID = nil
        }
    }

    // MARK: - Selection

    func select(_ id: UUID, extending: Bool = false) {
        guard map.nodes[id] != nil else { return }
        selectedRelationshipID = nil
        selectedTopicItem = nil
        if extending {
            if selectedIDs.contains(id) {
                if selectedIDs.count > 1 {
                    selectedIDs.remove(id)
                    if primarySelectedID == id {
                        primarySelectedID = selectedIDs.first
                    }
                }
            } else {
                selectedIDs.insert(id)
                primarySelectedID = id
            }
        } else {
            selectedIDs = [id]
            primarySelectedID = id
        }
    }

    func selectRelationship(_ id: UUID) {
        guard map.relationships.contains(where: { $0.id == id }) else { return }
        selectedTopicItem = nil
        selectedRelationshipID = id
        showInspector = true
    }

    func selectTopicItem(_ item: SelectedTopicItem) {
        selectedTopicItem = item
        selectedRelationshipID = nil
        let ownerID = item.nodeID
        selectedIDs = [ownerID]
        primarySelectedID = ownerID
    }

    func clearPreviewSelection() {
        selectedTopicItem = nil
    }

    /// Opens the currently selected inline topic item.
    /// Returns a file URL if macOS Quick Look should be toggled; otherwise performs the open action directly.
    func openSelectedTopicItem() -> URL? {
        guard let item = selectedTopicItem else { return nil }
        switch item {
        case .heroImage(let nodeID):
            guard let fileName = map.nodes[nodeID]?.image?.assetFileName, let pkg = packageURL else { return nil }
            let url = MapPackageStore.assetURL(for: fileName, in: pkg)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        case .attachment(let nodeID, let attID):
            guard let att = map.nodes[nodeID]?.attachments.first(where: { $0.id == attID }) else { return nil }
            if let live = DocumentLinkResolver.resolve(att, packageURL: packageURL).availability.url {
                return live
            }
            return DocumentLinkResolver.cachedPreviewURL(for: att, packageURL: packageURL)
        case .email(let nodeID, let emailID):
            if let em = map.nodes[nodeID]?.emails.first(where: { $0.id == emailID }) {
                openEmailReader(for: em, on: nodeID)
            }
            return nil
        case .mailFolder(let nodeID, let folderID):
            if let folder = map.nodes[nodeID]?.mailFolders.first(where: { $0.id == folderID }) {
                openMailFolderBrowser(for: folder, on: nodeID)
            }
            return nil
        case .todo(let nodeID):
            if map.nodes[nodeID]?.task != nil {
                activeTodoEditor = ActiveTodoEditor(nodeID: nodeID)
            }
            return nil
        case .calendarEvent(let nodeID, let eventID):
            if let ev = map.nodes[nodeID]?.calendarEvents.first(where: { $0.id == eventID }) {
                openCalendarEventInPilotMail(ev)
            }
            return nil
        }
    }

    func previewItemResize(_ item: SelectedTopicItem, newPrimarySize: Double) {
        var working = map
        switch item {
        case .heroImage(let nodeID):
            guard var node = working.nodes[nodeID], var img = node.image else { return }
            img.displayWidth = max(48.0, min(420.0, newPrimarySize))
            node.image = img
            working.nodes[nodeID] = node
        case .attachment(let nodeID, let attID):
            guard var node = working.nodes[nodeID],
                  let idx = node.attachments.firstIndex(where: { $0.id == attID }) else { return }
            node.attachments[idx].displayWidth = max(24.0, min(320.0, newPrimarySize))
            working.nodes[nodeID] = node
        case .mailFolder(let nodeID, let folderID):
            guard var node = working.nodes[nodeID],
                  let idx = node.mailFolders.firstIndex(where: { $0.id == folderID }) else { return }
            node.mailFolders[idx].iconSize = max(20.0, min(96.0, newPrimarySize))
            working.nodes[nodeID] = node
        default:
            return
        }
        map = working
        recomputeLayoutOnly()
    }

    func commitItemResize(beforeMap: MindMapData, actionName: String = "Resize Item") {
        guard map != beforeMap else { return }
        undoHistory.record(previousState: beforeMap, label: actionName)
        map.modifiedAt = Date()
        recomputeLayout()
        layoutVersion &+= 1
        scheduleAutoSave()
    }

    func previewNodeWidth(_ id: UUID, width: Double) {
        guard var node = map.nodes[id] else { return }
        node.customWidth = max(80.0, min(900.0, width))
        map.nodes[id] = node
        recomputeLayoutOnly()
    }

    func commitNodeWidth(beforeMap: MindMapData) {
        guard map != beforeMap else { return }
        undoHistory.record(previousState: beforeMap, label: "Resize Bubble")
        map.modifiedAt = Date()
        recomputeLayout()
        layoutVersion &+= 1
        scheduleAutoSave()
    }

    func resetNodeWidth(on ids: Set<UUID>? = nil) {
        let targets = ids ?? selectedIDs
        guard !targets.isEmpty else { return }
        performMutation(actionName: "Reset Bubble Width") { m in
            m.setCustomWidth(nil, on: targets)
        }
    }

    func focusTopic(_ id: UUID) {
        guard map.nodes[id] != nil else { return }
        var changed = false
        var working = map
        let before = working
        working.expandAncestors(of: id)
        if working != before {
            map = working
            recomputeLayout()
            layoutVersion &+= 1
            changed = true
        }
        selectedRelationshipID = nil
        selectedIDs = [id]
        primarySelectedID = id
        centerSelectionRequestID &+= 1
        if changed { scheduleAutoSave() }
    }

    func setSelection(_ ids: Set<UUID>, primary: UUID? = nil) {
        selectedRelationshipID = nil
        selectedTopicItem = nil
        let valid = ids.filter { map.nodes[$0] != nil }
        if valid.isEmpty {
            selectedIDs = [map.rootID]
            primarySelectedID = map.rootID
        } else {
            selectedIDs = valid
            if let primary, valid.contains(primary) {
                primarySelectedID = primary
            } else if let current = primarySelectedID, valid.contains(current) {
                primarySelectedID = current
            } else {
                primarySelectedID = valid.first
            }
        }
    }

    func selectAll() {
        selectedRelationshipID = nil
        selectedTopicItem = nil
        let visible = Set(map.visibleNodeIDs())
        selectedIDs = visible
        if let primary = primarySelectedID, visible.contains(primary) {
            // Keep existing primary selection.
        } else {
            primarySelectedID = map.rootID
        }
    }

    func clearExtraSelection() {
        cancelConnectingRelationship()
        cancelFormatPainter()
        selectedRelationshipID = nil
        selectedTopicItem = nil
        if let primary = primarySelectedID, map.nodes[primary] != nil {
            selectedIDs = [primary]
        } else {
            selectedIDs = [map.rootID]
            primarySelectedID = map.rootID
        }
    }

    // MARK: - Topic Creation & Editing

    @discardableResult
    func addChild(to parentID: UUID? = nil, preferredSide: BranchSide? = nil, beginEdit: Bool = true) -> UUID? {
        let target = parentID ?? primarySelectedID ?? map.rootID
        var newID: UUID?
        performMutation(actionName: "Add Subtopic") { m in
            newID = m.addChild(to: target, title: "New Topic", preferredSide: preferredSide)
        }
        guard let created = newID else { return nil }
        selectedRelationshipID = nil
        selectedIDs = [created]
        primarySelectedID = created
        if beginEdit {
            editingNodeID = created
            pendingEditIsNewNode = true
        }
        centerSelectionRequestID &+= 1
        return created
    }

    @discardableResult
    func addSibling(of nodeID: UUID? = nil, after: Bool = true, beginEdit: Bool = true) -> UUID? {
        let target = nodeID ?? primarySelectedID ?? map.rootID
        var newID: UUID?
        performMutation(actionName: target == map.rootID ? "Add Subtopic" : "Add Sibling") { m in
            newID = m.addSibling(of: target, after: after, title: "New Topic")
        }
        guard let created = newID else { return nil }
        selectedRelationshipID = nil
        selectedIDs = [created]
        primarySelectedID = created
        if beginEdit {
            editingNodeID = created
            pendingEditIsNewNode = true
        }
        centerSelectionRequestID &+= 1
        return created
    }

    func beginEditing(_ id: UUID? = nil) {
        let target = id ?? primarySelectedID ?? map.rootID
        guard map.nodes[target] != nil else { return }
        selectedRelationshipID = nil
        selectedIDs = [target]
        primarySelectedID = target
        editingNodeID = target
        pendingEditIsNewNode = false
    }

    func commitEdit(_ id: UUID, newTitle: String, addChildAfter: Bool = false) {
        guard editingNodeID == id || map.nodes[id] != nil else { return }
        let existingTitle = map.nodes[id]?.title ?? ""
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        editingNodeID = nil
        pendingEditIsNewNode = false

        if !trimmed.isEmpty {
            let parsed = MindMapData.extractInlineTags(from: trimmed)
            if parsed.cleanTitle != existingTitle || !parsed.tags.isEmpty {
                performMutation(actionName: "Edit Topic") { m in
                    if parsed.cleanTitle != existingTitle {
                        m.renameNode(id, to: parsed.cleanTitle)
                        if var task = m.nodes[id]?.task,
                           task.pilotMailTodoTitle == nil || task.pilotMailTodoTitle == existingTitle {
                            task.pilotMailTodoTitle = parsed.cleanTitle
                            m.nodes[id]?.task = task
                        }
                    }
                    for tag in parsed.tags {
                        m.addTag(tag, to: [id])
                    }
                }
                if parsed.cleanTitle != existingTitle,
                   let task = map.nodes[id]?.task,
                   (task.pilotMailTodoID?.isEmpty == false) || task.syncWithPilotMail == true {
                    schedulePushTaskToPilotMail(nodeID: id)
                }
            }
        }
        if addChildAfter {
            addChild(to: id, beginEdit: true)
        } else {
            focusCanvasRequestID &+= 1
        }
    }

    // MARK: - Phase L1a: Floating Topics, Focus/Drill-Down, Callouts, Summaries, Split/Merge, Balance & Tags

    func focusOnSelectedBranch() {
        guard let id = primarySelectedID, id != map.rootID, map.nodes[id] != nil else { return }
        focusedBranchRootID = id
        recomputeLayout()
        layoutVersion &+= 1
        requestFitToWindow()
    }

    func focusBranch(_ id: UUID) {
        if id == map.rootID {
            exitBranchFocus()
            return
        }
        guard map.nodes[id] != nil else { return }
        focusedBranchRootID = id
        recomputeLayout()
        layoutVersion &+= 1
        requestFitToWindow()
    }

    func exitBranchFocus() {
        guard focusedBranchRootID != nil else { return }
        focusedBranchRootID = nil
        recomputeLayout()
        layoutVersion &+= 1
        requestFitToWindow()
    }

    func addFloatingTopic(at origin: Point2D, beginEdit: Bool = true) {
        var newID: UUID?
        performMutation(actionName: "Add Floating Topic") { m in
            newID = m.addFloatingTopic(at: origin)
        }
        if let newID {
            select(newID)
            if beginEdit {
                self.beginEditing(newID)
            }
        }
    }

    func previewMoveFloatingTopic(_ id: UUID, to origin: Point2D) {
        guard map.floatingRootIDs.contains(id) else { return }
        map.moveFloatingTopic(id, to: origin)
        recomputeLayoutOnly()
    }

    func commitMoveFloatingTopic(beforeMap: MindMapData) {
        guard map != beforeMap else { return }
        undoHistory.record(previousState: beforeMap, label: "Move Floating Topic")
        map.modifiedAt = Date()
        recomputeLayout()
        layoutVersion &+= 1
        scheduleAutoSave()
    }

    func previewMoveCallout(_ id: UUID, offset: Point2D) {
        guard map.nodes[id]?.isCallout == true else { return }
        map.moveCallout(id, offsetFromParent: offset)
        recomputeLayoutOnly()
    }

    func commitMoveCallout(beforeMap: MindMapData) {
        guard map != beforeMap else { return }
        undoHistory.record(previousState: beforeMap, label: "Move Callout")
        map.modifiedAt = Date()
        recomputeLayout()
        layoutVersion &+= 1
        scheduleAutoSave()
    }

    func resetCalloutPosition(_ id: UUID) {
        guard map.nodes[id]?.isCallout == true else { return }
        performMutation(actionName: "Reset Callout Position") { m in
            m.resetCalloutOffset(id)
        }
    }

    func deleteSummary(id: UUID) {
        guard let summary = map.summaries.first(where: { $0.id == id }) else { return }
        let removedTopic = summary.summaryTopicID
        performMutation(actionName: "Delete Summary Bracket") { m in
            m.removeSummary(id: id)
        }
        if selectedIDs.contains(removedTopic) {
            selectedIDs = [map.rootID]
            primarySelectedID = map.rootID
        }
    }

    func setSubLayout(_ subLayout: MapLayoutKind?, on ids: Set<UUID>) {
        performMutation(actionName: "Change Branch Layout") { m in
            m.setSubLayout(subLayout, on: ids)
        }
    }

    func setBackground(_ background: CanvasBackground?) {
        performMutation(actionName: "Change Canvas Background") { m in
            m.setBackground(background)
        }
    }

    func attachCanvasBackgroundImagePanel() {
        guard let packageURL else {
            onError?("Save the map before choosing a background image.")
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Choose Canvas Background Image"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            guard let payload = loadImagePayload(from: url) else {
                onError?("Could not read image “\(url.lastPathComponent)”.")
                return
            }
            do {
                let fileName = try MapPackageStore.saveAsset(data: payload.data, fileExtension: payload.ext, in: packageURL)
                var bg = map.background ?? CanvasBackground(
                    colorHex: nil,
                    gridStyle: activeTheme.showGrid ? .dots : .none,
                    gridOpacity: 1.0
                )
                bg.imageAssetFileName = fileName
                setBackground(bg)
            } catch {
                onError?("Could not save background image: \(error.localizedDescription)")
            }
        }
    }

    func addCalloutOnSelected() {
        let parentID = primarySelectedID ?? map.rootID
        var newID: UUID?
        performMutation(actionName: "Add Callout") { m in
            newID = m.addCallout(to: parentID)
        }
        if let newID {
            select(newID)
            beginEditing(newID)
        }
    }

    func addSummaryBracketOnSelected() {
        let ids = map.topLevelIDs(from: selectedIDs)
        var newID: UUID?
        performMutation(actionName: "Add Summary Bracket") { m in
            newID = m.addSummary(for: ids)
        }
        if let newID {
            select(newID)
            beginEditing(newID)
        } else {
            onError?("Select one or more sibling topics (not the central topic) to wrap with a summary bracket.")
        }
    }

    func splitSelectedTopic() {
        guard let id = primarySelectedID else { return }
        var created: [UUID] = []
        performMutation(actionName: "Split Topic") { m in
            created = m.splitNode(id)
        }
        if created.isEmpty {
            onError?("Add a comma, semicolon, line break, or multiple words to split this topic into subtopics.")
        } else {
            setSelection(Set(created), primary: created.first)
        }
    }

    func mergeSelectedTopics() {
        guard selectedIDs.count >= 2, let primary = primarySelectedID else {
            onError?("Select at least two topics to merge them together.")
            return
        }
        let ids = selectedIDs
        var kept: UUID?
        performMutation(actionName: "Merge Topics") { m in
            kept = m.mergeNodes(ids, into: primary)
        }
        if let kept {
            select(kept)
        }
    }

    func balanceMap() {
        performMutation(actionName: "Balance Map") { m in
            m.balanceMap()
        }
        requestFitToWindow()
    }

    func addTag(_ tag: String, to nodeID: UUID) {
        performMutation(actionName: "Add Tag") { m in
            m.addTag(tag, to: [nodeID])
        }
    }

    func removeTag(_ tag: String, from nodeID: UUID) {
        performMutation(actionName: "Remove Tag") { m in
            m.removeTag(tag, from: [nodeID])
        }
    }

    // MARK: - Phase L2: Properties, Roll-Ups, Formulas, SmartRules, Filtering, Icon & Tag Boards

    func addProperty(_ property: TopicProperty, to nodeID: UUID) {
        performMutation(actionName: "Add Property") { m in
            m.addProperty(property, to: nodeID)
        }
    }

    func updateProperty(_ property: TopicProperty, on nodeID: UUID, actionName: String = "Edit Property") {
        performMutation(actionName: actionName) { m in
            m.updateProperty(property, on: nodeID)
        }
    }

    func removeProperty(_ propertyID: UUID, from nodeID: UUID) {
        performMutation(actionName: "Remove Property") { m in
            m.removeProperty(propertyID, from: nodeID)
        }
    }

    func addRollupProperty(
        name: String,
        op: PropertyRollupOp,
        scope: PropertyRollupScope = .directChildren,
        type: PropertyValueType = .number,
        to nodeID: UUID
    ) {
        let prop = TopicProperty(
            name: name,
            type: type,
            value: "",
            rollupOp: op,
            rollupScope: scope,
            rollupSourceKey: name,
            currencySymbol: type == .currency ? "$" : nil,
            showOnTopic: true
        )
        performMutation(actionName: "Add Roll-Up") { m in
            m.addProperty(prop, to: nodeID)
        }
    }

    func addSmartRule(_ rule: SmartRule) {
        performMutation(actionName: "Add SmartRule") { m in
            m.addSmartRule(rule)
        }
    }

    func updateSmartRule(_ rule: SmartRule) {
        performMutation(actionName: "Edit SmartRule") { m in
            m.updateSmartRule(rule)
        }
    }

    func removeSmartRule(id: UUID) {
        performMutation(actionName: "Delete SmartRule") { m in
            m.removeSmartRule(id: id)
        }
    }

    func toggleSmartRule(id: UUID) {
        performMutation(actionName: "Toggle SmartRule") { m in
            m.toggleSmartRule(id: id)
        }
    }

    func applySmartRulesPermanently() {
        let eval = propertyEvaluation
        performMutation(actionName: "Bake SmartRules into Topics") { m in
            m.applySmartRulesPermanently(evaluation: eval)
        }
    }

    func updateFilter(criteria: MapFilterCriteria? = nil, mode: MapFilterMode? = nil, enabled: Bool? = nil) {
        if let criteria { filterCriteria = criteria }
        if let mode { filterMode = mode }
        if let enabled {
            filterEnabled = enabled
        } else if criteria != nil {
            filterEnabled = !filterCriteria.isEmpty
        }
        recomputeLayout()
        layoutVersion &+= 1
    }

    func clearFilter() {
        filterCriteria = MapFilterCriteria()
        filterEnabled = false
        recomputeLayout()
        layoutVersion &+= 1
    }

    func quickFilterByIcon(_ iconID: String) {
        var c = MapFilterCriteria()
        c.selectedIcons = [iconID]
        filterCriteria = c
        filterMode = .fade
        filterEnabled = true
        recomputeLayout()
        layoutVersion &+= 1
    }

    func quickFilterByTag(_ tag: String) {
        var c = MapFilterCriteria()
        c.selectedTags = [tag]
        filterCriteria = c
        filterMode = .fade
        filterEnabled = true
        recomputeLayout()
        layoutVersion &+= 1
    }

    func moveNodeIcon(_ nodeID: UUID, from oldIconID: String?, to newIconID: String?) {
        guard oldIconID != newIconID, map.nodes[nodeID] != nil else { return }
        performMutation(actionName: "Move Icon") { m in
            guard var node = m.nodes[nodeID] else { return }
            if let old = oldIconID {
                node.icons.removeAll { $0 == old }
            }
            if let next = newIconID, !node.icons.contains(next) {
                if next.hasPrefix("p") && next.count == 2 {
                    node.icons.removeAll { $0.hasPrefix("p") && $0.count == 2 }
                }
                node.icons.append(next)
            }
            m.nodes[nodeID] = node
            m.modifiedAt = Date()
        }
    }

    func moveNodeTag(_ nodeID: UUID, from oldTag: String?, to newTag: String?) {
        guard oldTag?.lowercased() != newTag?.lowercased(), map.nodes[nodeID] != nil else { return }
        performMutation(actionName: "Move Tag") { m in
            if let old = oldTag {
                m.removeTag(old, from: [nodeID])
            }
            if let next = newTag {
                m.addTag(next, to: [nodeID])
            }
        }
    }

    func addTopicWithIcon(_ iconID: String?) {
        let parentID = map.rootID
        var created: UUID?
        performMutation(actionName: "Add Topic") { m in
            if let id = m.addChild(to: parentID, title: "New Topic") {
                if let iconID { m.toggleIcon(iconID, on: [id]) }
                created = id
            }
        }
        if let created {
            select(created)
            showInspector = true
        }
    }

    func addTopicWithTag(_ tag: String?) {
        let parentID = map.rootID
        var created: UUID?
        performMutation(actionName: "Add Topic") { m in
            if let id = m.addChild(to: parentID, title: "New Topic") {
                if let tag { m.addTag(tag, to: [id]) }
                created = id
            }
        }
        if let created {
            select(created)
            showInspector = true
        }
    }

    // MARK: - Phase L3: Project Planning, Dependencies, Resources, Cost & Gantt

    @discardableResult
    func addTaskDependency(
        predecessorID: UUID,
        to successorID: UUID,
        type: TaskDependencyType = .finishToStart,
        lagDays: Int = 0
    ) -> Bool {
        var added = false
        performMutation(actionName: "Add Task Dependency") { m in
            let dep = TaskDependency(predecessorID: predecessorID, type: type, lagDays: lagDays)
            added = m.addDependency(dep, to: successorID)
        }
        if !added {
            onError?("Could not add that dependency because it already exists or would create a circular loop.")
        }
        return added
    }

    func removeTaskDependency(_ depID: UUID, from nodeID: UUID) {
        performMutation(actionName: "Remove Task Dependency") { m in
            m.removeDependency(depID, from: nodeID)
        }
    }

    func addProjectResource(_ resource: ProjectResource) {
        performMutation(actionName: "Add Resource") { m in
            m.addProjectResource(resource)
        }
    }

    func updateProjectResource(_ resource: ProjectResource) {
        performMutation(actionName: "Edit Resource") { m in
            m.updateProjectResource(resource)
        }
    }

    func removeProjectResource(id: UUID) {
        performMutation(actionName: "Remove Resource") { m in
            m.removeProjectResource(id: id)
        }
    }

    func updateProjectSettings(_ settings: ProjectSettings) {
        performMutation(actionName: "Update Project Settings") { m in
            m.updateProjectSettings(settings)
        }
    }

    func toggleCriticalPathHighlight() {
        var s = map.projectSettings
        s.highlightCriticalPath.toggle()
        updateProjectSettings(s)
    }

    func autoScheduleTasks() {
        var count = 0
        performMutation(actionName: "Auto-Schedule Tasks") { m in
            count = m.autoScheduleTasks()
        }
        if count == 0 {
            // No error — everything already satisfies dependencies
        }
    }

    func rescheduleTask(_ nodeID: UUID, startDate: Date?, dueDate: Date?) {
        guard var node = map.nodes[nodeID] else { return }
        performMutation(actionName: "Reschedule Task") { m in
            var task = node.task ?? TaskInfo()
            task.startDate = startDate
            task.dueDate = dueDate
            if task.isMilestone {
                task.durationDays = 0
            } else if let s = startDate, let e = dueDate {
                task.durationDays = max(1, ProjectPlanningEngine.dayDifference(from: s, to: e) + 1)
            }
            node.task = task
            m.nodes[nodeID] = node
            m.modifiedAt = Date()
        }
        if let task = map.nodes[nodeID]?.task,
           (task.pilotMailTodoID?.isEmpty == false) || task.syncWithPilotMail == true {
            schedulePushTaskToPilotMail(nodeID: nodeID)
        }
    }

    func addScheduledTask(under parentID: UUID? = nil, title: String = "New Task") {
        let targetParent = parentID ?? primarySelectedID ?? map.rootID
        let today = ProjectPlanningEngine.startOfDay(Date())
        let end = ProjectPlanningEngine.addDays(2, to: today)
        var created: UUID?
        performMutation(actionName: "Add Scheduled Task") { m in
            if let id = m.addChild(to: targetParent, title: title) {
                m.setTask(TaskInfo(isDone: false, progress: 0, startDate: today, dueDate: end, durationDays: 3), on: [id])
                created = id
            }
        }
        if let created {
            select(created)
            showInspector = true
            inspectorTab = .task
        }
    }

    func addSampleProjectSchedule() {
        let today = ProjectPlanningEngine.startOfDay(Date())
        var res = map.projectResources
        if res.isEmpty {
            res = [
                ProjectResource(name: "Alex", role: "Lead", hourlyRate: 120, dailyCapacityHours: 8, colorHex: "#4F46E5"),
                ProjectResource(name: "Sam", role: "Designer", hourlyRate: 95, dailyCapacityHours: 8, colorHex: "#149EA3")
            ]
        }
        performMutation(actionName: "Add Sample Project Schedule") { m in
            m.projectResources = res
            if m.projectSettings.totalBudget == nil { m.projectSettings.totalBudget = 12000 }
            guard let phase = m.addChild(to: m.rootID, title: "Launch Plan"),
                  let t1 = m.addChild(to: phase, title: "Discovery & Scope"),
                  let t2 = m.addChild(to: phase, title: "Design Mockups"),
                  let t3 = m.addChild(to: phase, title: "Build & QA"),
                  let m1 = m.addChild(to: phase, title: "Launch Day") else { return }
            m.setTask(TaskInfo(progress: 100, startDate: today, dueDate: ProjectPlanningEngine.addDays(2, to: today), durationDays: 3, effortHours: 16, assignees: ["Alex"], fixedCost: 200, budget: 2500, actualCost: 2100), on: [t1])
            m.setTask(TaskInfo(isDone: false, progress: 50, startDate: ProjectPlanningEngine.addDays(3, to: today), dueDate: ProjectPlanningEngine.addDays(6, to: today), durationDays: 4, effortHours: 24, assignees: ["Sam"], budget: 2800), on: [t2])
            m.setTask(TaskInfo(isDone: false, progress: 0, startDate: ProjectPlanningEngine.addDays(7, to: today), dueDate: ProjectPlanningEngine.addDays(11, to: today), durationDays: 5, effortHours: 36, assignees: ["Alex"], budget: 5000), on: [t3])
            m.setTask(TaskInfo(isDone: false, progress: 0, startDate: ProjectPlanningEngine.addDays(12, to: today), dueDate: ProjectPlanningEngine.addDays(12, to: today), isMilestone: true, durationDays: 0, assignees: ["Alex", "Sam"]), on: [m1])
            m.nodes[t1]?.task?.isDone = true
            _ = m.addDependency(TaskDependency(predecessorID: t1, type: .finishToStart), to: t2)
            _ = m.addDependency(TaskDependency(predecessorID: t2, type: .finishToStart), to: t3)
            _ = m.addDependency(TaskDependency(predecessorID: t3, type: .finishToStart), to: m1)
        }
    }

    func cancelEdit() {
        editingNodeID = nil
        pendingEditIsNewNode = false
        focusCanvasRequestID &+= 1
    }

    // MARK: - Deleting & Reparenting

    func deleteSelected() {
        // Delete ONLY the selected inline item (never the enclosing bubble, subtopics, flags, or colors!)
        if let item = selectedTopicItem {
            selectedTopicItem = nil
            switch item {
            case .heroImage(let nodeID):
                updateImage(nil, on: nodeID)
            case .attachment(let nodeID, let attID):
                if let att = map.nodes[nodeID]?.attachments.first(where: { $0.id == attID }) {
                    removeAttachment(att, from: nodeID)
                }
            case .email(let nodeID, let emailID):
                removeEmail(emailID, from: nodeID)
            case .mailFolder(let nodeID, let folderID):
                removeMailFolder(folderID, from: nodeID)
            case .todo(let nodeID):
                removeTodo(from: nodeID)
            case .calendarEvent(let nodeID, let eventID):
                if let ev = map.nodes[nodeID]?.calendarEvents.first(where: { $0.id == eventID }) {
                    removeCalendarEvent(ev, from: nodeID)
                }
            }
            return
        }
        if let rid = selectedRelationshipID {
            deleteRelationship(rid)
            return
        }
        let targets = selectedIDs.filter { $0 != map.rootID }
        guard !targets.isEmpty else { return }
        var removedBackLinks: [(UUID, String)] = []
        var visitedForCleanup = Set<UUID>()
        for targetID in targets {
            let subtree = [targetID] + map.allDescendants(of: targetID)
            for id in subtree where visitedForCleanup.insert(id).inserted {
                if let todoID = map.nodes[id]?.task?.pilotMailTodoID, !todoID.isEmpty {
                    removedBackLinks.append((id, todoID))
                }
            }
        }
        editingNodeID = nil
        var nextID: UUID?
        performMutation(actionName: targets.count == 1 ? "Delete Topic" : "Delete Topics") { m in
            nextID = m.deleteNodes(targets)
        }
        if !removedBackLinks.isEmpty {
            Task {
                for (id, todoID) in removedBackLinks {
                    await PilotMailBridgeClient.shared.removeBackLink(kind: "todo", targetID: todoID, topicID: id.uuidString)
                }
            }
        }
        let sel = nextID ?? map.rootID
        selectedIDs = [sel]
        primarySelectedID = sel
    }

    func deleteNode(_ id: UUID) {
        guard id != map.rootID else { return }
        selectedIDs = [id]
        primarySelectedID = id
        deleteSelected()
    }

    @discardableResult
    func reparent(ids: [UUID], to newParentID: UUID, atIndex: Int? = nil, side: BranchSide? = nil) -> Bool {
        var moved = false
        performMutation(actionName: ids.count == 1 ? "Move Topic" : "Move Topics") { m in
            moved = m.reparent(nodeIDs: ids, to: newParentID, atIndex: atIndex, side: side)
        }
        if moved {
            let valid = Set(ids.filter { map.nodes[$0] != nil })
            if !valid.isEmpty {
                selectedIDs = valid
                if let first = ids.first(where: { valid.contains($0) }) {
                    primarySelectedID = first
                }
            }
        }
        return moved
    }

    // MARK: - Collapse / Expand

    func toggleCollapse(_ ids: Set<UUID>? = nil) {
        let targets = (ids ?? selectedIDs).filter { id in
            guard let node = map.nodes[id] else { return false }
            return id != map.rootID && !node.childIDs.isEmpty
        }
        guard !targets.isEmpty else { return }
        performMutation(actionName: "Toggle Collapse") { m in
            m.toggleCollapse(targets)
        }
    }

    func expandAll() {
        performMutation(actionName: "Expand All") { m in
            m.setCollapsed(Set(m.nodes.keys), collapsed: false)
        }
    }

    func collapseLevel1() {
        guard let root = map.rootNode else { return }
        performMutation(actionName: "Collapse Branches") { m in
            m.setCollapsed(Set(root.childIDs), collapsed: true)
        }
    }

    // MARK: - Styling, Themes & Format Painter

    func updateSelectedStyle(actionName: String = "Change Style", _ transform: (inout TopicStyle) -> Void) {
        let targets = selectedIDs
        guard !targets.isEmpty else { return }
        let sortedIDs = targets.map(\.uuidString).sorted().joined(separator: ",")
        performMutation(actionName: actionName, coalesceKey: "style|\(actionName)|\(sortedIDs)") { m in
            m.updateStyle(for: targets, transform)
        }
    }

    func resetSelectedStyle() {
        let targets = selectedIDs
        guard !targets.isEmpty else { return }
        performMutation(actionName: "Reset Style") { m in
            m.applyStyle(nil, to: targets)
        }
    }

    func copyStyleFromSelected() {
        guard let node = primaryNode else { return }
        formatPainterStyle = node.style ?? TopicStyle()
    }

    func pasteStyleToSelected() {
        guard let style = formatPainterStyle else { return }
        let targets = selectedIDs
        guard !targets.isEmpty else { return }
        performMutation(actionName: "Apply Style") { m in
            m.applyStyle(style, to: targets)
        }
    }

    func toggleFormatPainter(locked: Bool = false) {
        if isFormatPainterActive {
            cancelFormatPainter()
            return
        }
        guard let node = primaryNode else { return }
        formatPainterStyle = node.style ?? TopicStyle()
        formatPainterLocked = locked
        isFormatPainterActive = true
        isConnectingRelationship = false
        relationshipSourceID = nil
    }

    func applyFormatPainter(to nodeID: UUID) {
        guard isFormatPainterActive, let style = formatPainterStyle else { return }
        performMutation(actionName: "Format Painter") { m in
            m.applyStyle(style, to: [nodeID])
        }
        select(nodeID)
        if !formatPainterLocked {
            cancelFormatPainter()
        }
    }

    func cancelFormatPainter() {
        isFormatPainterActive = false
        formatPainterLocked = false
    }

    func applyTheme(_ theme: MapTheme) {
        performMutation(actionName: "Change Theme") { m in
            m.setTheme(theme)
        }
    }

    // MARK: - Boundaries

    func toggleBoundaryOnSelected() {
        guard let target = primarySelectedID ?? Optional(map.rootID) else { return }
        performMutation(actionName: "Toggle Boundary") { m in
            m.toggleBoundary(on: target)
        }
    }

    func updateBoundary(_ id: UUID, label: String?, colorHex: String?, shape: BoundaryShape) {
        performMutation(actionName: "Edit Boundary") { m in
            m.updateBoundary(id, label: label, colorHex: colorHex, shape: shape)
        }
    }

    func removeBoundary(_ id: UUID) {
        performMutation(actionName: "Remove Boundary") { m in
            m.removeBoundary(id: id)
        }
    }

    // MARK: - Relationships

    func beginConnectingRelationship() {
        if selectedIDs.count == 2 {
            let ordered = map.topLevelIDs(from: selectedIDs)
            if ordered.count == 2 {
                var newID: UUID?
                performMutation(actionName: "Add Relationship") { m in
                    newID = m.addRelationship(from: ordered[0], to: ordered[1])
                }
                if let newID {
                    selectedRelationshipID = newID
                    showInspector = true
                }
                return
            }
        }
        guard let source = primarySelectedID ?? Optional(map.rootID) else { return }
        cancelFormatPainter()
        relationshipSourceID = source
        isConnectingRelationship = true
    }

    func completeRelationship(to targetID: UUID) {
        guard isConnectingRelationship, let source = relationshipSourceID, source != targetID else {
            cancelConnectingRelationship()
            return
        }
        isConnectingRelationship = false
        relationshipSourceID = nil
        var newID: UUID?
        performMutation(actionName: "Add Relationship") { m in
            newID = m.addRelationship(from: source, to: targetID)
        }
        if let newID {
            selectedRelationshipID = newID
            showInspector = true
        }
    }

    func cancelConnectingRelationship() {
        isConnectingRelationship = false
        relationshipSourceID = nil
    }

    func updateRelationship(_ id: UUID, label: String?, colorHex: String?, isDashed: Bool, arrowStyle: RelationshipArrowStyle) {
        performMutation(actionName: "Edit Relationship") { m in
            m.updateRelationship(id, label: label, colorHex: colorHex, isDashed: isDashed, arrowStyle: arrowStyle)
        }
    }

    func deleteRelationship(_ id: UUID) {
        performMutation(actionName: "Delete Relationship") { m in
            m.removeRelationship(id: id)
        }
        if selectedRelationshipID == id {
            selectedRelationshipID = nil
        }
    }

    func previewRelationshipGeometry(_ id: UUID, startAnchor: Point2D?, endAnchor: Point2D?, controlOffset: Point2D?) {
        map.updateRelationshipGeometry(id, startAnchor: startAnchor, endAnchor: endAnchor, controlOffset: controlOffset)
        recomputeLayoutOnly()
    }

    func commitRelationshipGeometry(beforeMap: MindMapData, label: String = "Adjust Relationship Arrow") {
        guard map != beforeMap else { return }
        undoHistory.record(previousState: beforeMap, label: label)
        scheduleAutoSave()
    }

    func resetRelationshipGeometry(_ id: UUID) {
        performMutation(actionName: "Reset Arrow Angles") { m in
            m.resetRelationshipGeometry(id)
        }
    }

    // MARK: - Documents & Files (Linked / Embedded / Quick Look / Editing)

    func promptAttachFiles(urls: [URL], to nodeID: UUID) {
        guard !urls.isEmpty, let node = map.nodes[nodeID] else { return }
        pendingFileDrop = PendingFileDrop(urls: urls, targetNodeID: nodeID, targetNodeTitle: node.title)
    }

    func attachFilesPanel(mode: AttachmentStorageMode, to nodeID: UUID? = nil) {
        let target = nodeID ?? primarySelectedID ?? map.rootID
        let panel = NSOpenPanel()
        panel.title = mode == .embedded ? "Embed File(s) in Map" : "Link File(s) or Folder"
        panel.canChooseFiles = true
        panel.canChooseDirectories = (mode == .linked)
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            attachFiles(panel.urls, mode: mode, to: target)
        }
    }

    func attachFiles(_ urls: [URL], mode: AttachmentStorageMode, to nodeID: UUID) {
        guard let packageURL else {
            onError?("Save the map before attaching files.")
            return
        }
        var created: [TopicAttachment] = []
        for url in urls {
            do {
                let att = try DocumentLinkResolver.createAttachment(from: url, mode: mode, packageURL: packageURL)
                created.append(att)
            } catch {
                onError?("Could not attach “\(url.lastPathComponent)”: \(error.localizedDescription)")
            }
        }
        guard !created.isEmpty else { return }
        DocumentAvailabilityCache.shared.invalidate()
        performMutation(actionName: created.count == 1 ? "Attach File" : "Attach Files") { m in
            for att in created {
                m.addAttachment(att, to: nodeID)
            }
        }
        select(nodeID)
        showInspector = true
        inspectorTab = .files
        // Auto-capture offline preview snapshots for linked files (7.8)
        for att in created where att.storageMode == .linked && att.kind != .folder {
            refreshOfflinePreview(for: att.id, on: nodeID)
        }
    }

    func refreshOfflinePreview(for attachmentID: UUID, on nodeID: UUID) {
        guard let packageURL,
              let att = map.nodes[nodeID]?.attachments.first(where: { $0.id == attachmentID }),
              att.storageMode == .linked, att.kind != .folder,
              case .available(let resolvedURL) = DocumentLinkResolver.resolve(att, packageURL: packageURL).availability else {
            return
        }
        Task { [weak self] in
            guard let snap = await DocumentLinkResolver.captureOfflinePreview(for: att, resolvedURL: resolvedURL, packageURL: packageURL) else { return }
            guard let self, var current = self.map.nodes[nodeID]?.attachments.first(where: { $0.id == attachmentID }) else { return }
            current.cachedPreviewRelativePath = snap.relativePath
            current.cachedPreviewCapturedAt = snap.capturedAt
            self.map.updateAttachment(current, on: nodeID)
            self.scheduleAutoSave()
            NotificationCenter.default.post(name: .pilotMapThumbnailDidLoad, object: attachmentID.uuidString)
        }
    }

    func resolveAttachment(_ attachment: TopicAttachment, on nodeID: UUID) -> DocumentAvailability {
        let res = DocumentLinkResolver.resolve(attachment, packageURL: packageURL)
        if let refreshed = res.refreshedBookmark {
            var updated = attachment
            updated.bookmarkBase64 = refreshed
            map.updateAttachment(updated, on: nodeID)
            scheduleAutoSave()
        }
        return res.availability
    }

    func openDocumentWorkbench(for attachment: TopicAttachment, on nodeID: UUID, editMode: Bool = false) {
        let avail = resolveAttachment(attachment, on: nodeID)
        switch avail {
        case .available(let url):
            activeWorkbench = ActiveDocumentWorkbench(attachment: attachment, nodeID: nodeID, resolvedURL: url, startInEditMode: editMode)
        case .offlineVolume(let name, _, let serverURL):
            if let cached = DocumentLinkResolver.cachedPreviewURL(for: attachment, packageURL: packageURL) {
                activeWorkbench = ActiveDocumentWorkbench(attachment: attachment, nodeID: nodeID, resolvedURL: cached, startInEditMode: false, isOfflineSnapshot: true)
            } else if let serverURL {
                onError?("“\(attachment.displayName)” is on offline drive “\(name)”. Use Reconnect Share (\(serverURL)) to bring it back online.")
            } else {
                onError?("“\(attachment.displayName)” is on offline drive “\(name)”. Connect the drive and try again.")
            }
        case .missing(let path):
            onError?("Could not find “\(attachment.displayName)” at \(path).")
        }
    }

    func openAttachmentInHostApp(_ attachment: TopicAttachment, on nodeID: UUID) {
        let avail = resolveAttachment(attachment, on: nodeID)
        if case .available(let url) = avail {
            DocumentLinkResolver.openInHostApp(url)
        } else {
            openDocumentWorkbench(for: attachment, on: nodeID)
        }
    }

    func revealAttachmentInFinder(_ attachment: TopicAttachment, on nodeID: UUID) {
        let avail = resolveAttachment(attachment, on: nodeID)
        if case .available(let url) = avail {
            DocumentLinkResolver.revealInFinder(url)
        } else {
            openDocumentWorkbench(for: attachment, on: nodeID)
        }
    }

    func convertAttachmentToEmbedded(_ attachment: TopicAttachment, on nodeID: UUID) {
        guard let packageURL else { return }
        do {
            let embedded = try DocumentLinkResolver.convertLinkedToEmbedded(attachment, packageURL: packageURL)
            DocumentAvailabilityCache.shared.invalidate()
            performMutation(actionName: "Embed Linked File") { m in
                m.updateAttachment(embedded, on: nodeID)
            }
        } catch {
            onError?(error.localizedDescription)
        }
    }

    func relocateLinkedAttachment(_ attachment: TopicAttachment, on nodeID: UUID) {
        guard let packageURL else { return }
        let panel = NSOpenPanel()
        panel.title = "Locate “\(attachment.displayName)”"
        panel.canChooseFiles = (attachment.kind != .folder)
        panel.canChooseDirectories = (attachment.kind == .folder)
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                var updated = try DocumentLinkResolver.createAttachment(from: url, mode: .linked, packageURL: packageURL)
                updated.id = attachment.id
                updated.addedAt = attachment.addedAt
                DocumentAvailabilityCache.shared.invalidate()
                performMutation(actionName: "Relocate File Link") { m in
                    m.updateAttachment(updated, on: nodeID)
                }
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }

    func removeAttachment(_ attachment: TopicAttachment, from nodeID: UUID) {
        DocumentAvailabilityCache.shared.invalidate()
        performMutation(actionName: "Remove Attachment") { m in
            m.removeAttachment(attachment.id, from: nodeID)
        }
    }

    func refreshDriveLinks() {
        DocumentAvailabilityCache.shared.invalidate()
        layoutVersion &+= 1
        NotificationCenter.default.post(name: .pilotMapVolumeStatusDidChange, object: nil)
    }

    // MARK: - Icons & Images

    func toggleIconOnSelected(_ iconID: String) {
        let targets = selectedIDs
        guard !targets.isEmpty else { return }
        performMutation(actionName: "Toggle Marker") { m in
            m.toggleIcon(iconID, on: targets)
        }
    }

    func clearIconsOnSelected() {
        let targets = selectedIDs
        guard !targets.isEmpty else { return }
        performMutation(actionName: "Clear Markers") { m in
            m.clearIcons(on: targets)
        }
    }

    func attachImagePanel(to nodeID: UUID? = nil) {
        let target = nodeID ?? primarySelectedID ?? map.rootID
        let panel = NSOpenPanel()
        panel.title = "Choose Image to Embed"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK, let url = panel.url {
            attachImage(from: url, to: target)
        }
    }

    func attachImage(from fileURL: URL, to nodeID: UUID) {
        guard packageURL != nil else {
            onError?("Save the map before embedding images.")
            return
        }
        guard let payload = loadImagePayload(from: fileURL) else {
            onError?("Could not read image “\(fileURL.lastPathComponent)”.")
            return
        }
        embedImageData(payload.data, ext: payload.ext, image: payload.image, on: nodeID)
    }

    private func loadImagePayload(from url: URL) -> (data: Data, ext: String, image: NSImage)? {
        guard let nsImage = NSImage(contentsOf: url),
              let rawData = try? Data(contentsOf: url) else {
            return nil
        }
        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
        let supportedExt = ["png", "jpg", "jpeg", "gif", "webp", "heic"].contains(ext) ? ext : "png"
        let saveData: Data
        if supportedExt == ext {
            saveData = rawData
        } else if let png = nsImage.pngData() {
            saveData = png
        } else {
            saveData = rawData
        }
        return (saveData, supportedExt, nsImage)
    }

    func attachImage(nsImage: NSImage, to nodeID: UUID) {
        guard let png = nsImage.pngData() else {
            onError?("Could not encode pasted image.")
            return
        }
        embedImageData(png, ext: "png", image: nsImage, on: nodeID)
    }

    private func embedImageData(_ data: Data, ext: String, image: NSImage, on nodeID: UUID) {
        guard let packageURL else { return }
        do {
            let fileName = try MapPackageStore.saveAsset(data: data, fileExtension: ext, in: packageURL)
            let w = max(1, image.size.width)
            let h = max(1, image.size.height)
            let ratio = Double(w / h)
            let displayW = min(190.0, max(90.0, Double(w)))
            let meta = TopicImage(assetFileName: fileName, displayWidth: displayW, aspectRatio: ratio, placement: .above)
            performMutation(actionName: "Embed Image") { m in
                m.setImage(meta, on: nodeID)
            }
        } catch {
            onError?("Could not embed image: \(error.localizedDescription)")
        }
    }

    func updateImage(_ meta: TopicImage?, on nodeID: UUID) {
        performMutation(actionName: meta == nil ? "Remove Image" : "Update Image") { m in
            m.setImage(meta, on: nodeID)
        }
    }

    // MARK: - Notes, Tasks & Links

    func updateNotes(for nodeID: UUID, markdown: String?) {
        performMutation(actionName: "Edit Notes", coalesceKey: "notes|\(nodeID.uuidString)") { m in
            m.setNotes(markdown, on: nodeID)
        }
    }

    func openPilotMailPicker(tab: PilotMailPickerSheet.Tab = .emails) {
        pilotMailPickerInitialTab = tab
        showPilotMailPicker = true
    }

    func updateTask(_ task: TaskInfo?, on ids: Set<UUID>? = nil, actionName: String = "Update Task") {
        let targets = ids ?? selectedIDs
        guard !targets.isEmpty else { return }
        var removedBackLinks: [(UUID, String)] = []
        if task == nil {
            for id in targets {
                if let todoID = map.nodes[id]?.task?.pilotMailTodoID, !todoID.isEmpty {
                    removedBackLinks.append((id, todoID))
                }
            }
        }
        let key = actionName == "Toggle Completed" ? nil : "task|\(actionName)|\(targets.map(\.uuidString).sorted().joined(separator: ","))"
        performMutation(actionName: actionName, coalesceKey: key) { m in
            m.setTask(task, on: targets)
        }
        if !removedBackLinks.isEmpty {
            Task {
                for (id, todoID) in removedBackLinks {
                    await PilotMailBridgeClient.shared.removeBackLink(kind: "todo", targetID: todoID, topicID: id.uuidString)
                }
            }
            return
        }
        if let task {
            for id in targets {
                if let todoID = task.pilotMailTodoID, !todoID.isEmpty {
                    if actionName == "Toggle Completed" {
                        Task { await pushTaskToPilotMail(nodeID: id) }
                    } else {
                        schedulePushTaskToPilotMail(nodeID: id)
                    }
                } else if task.syncWithPilotMail == true {
                    Task { await syncOrCreatePilotMailTodo(for: id, reportErrors: false) }
                }
            }
        }
    }

    func toggleTaskDone(for nodeID: UUID) {
        let wasRepeating = (map.nodes[nodeID]?.task?.repeatRule != nil)
        let linkedTodoID = map.nodes[nodeID]?.task?.pilotMailTodoID
        let expectedMapID = map.id
        performMutation(actionName: wasRepeating ? "Complete Occurrence" : "Toggle Task") { m in
            m.toggleTaskDone(on: nodeID)
        }
        guard let task = map.nodes[nodeID]?.task else { return }
        if wasRepeating, let todoID = linkedTodoID, !todoID.isEmpty {
            recentPilotMailPushDates[nodeID] = Date()
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let resp = try? await PilotMailBridgeClient.shared.upsertTodo(
                    id: todoID,
                    done: true
                ),
                   self.map.id == expectedMapID,
                   var node = self.map.nodes[nodeID],
                   var curTask = node.task,
                   let next = resp.spawnedNext {
                    curTask.pilotMailTodoID = next.id
                    if let nextDue = next.dueDate { curTask.dueDate = nextDue }
                    if let nextRule = next.repeatRule { curTask.repeatRule = nextRule }
                    curTask.isDone = next.done
                    curTask.progress = next.done ? 100 : 0
                    node.task = curTask
                    self.map.nodes[nodeID] = node
                    self.map.modifiedAt = Date()
                    self.recomputeLayout()
                    self.layoutVersion &+= 1
                    self.scheduleAutoSave()
                }
            }
        } else if let todoID = task.pilotMailTodoID, !todoID.isEmpty {
            Task { await pushTaskToPilotMail(nodeID: nodeID) }
        } else if task.syncWithPilotMail == true {
            Task { await syncOrCreatePilotMailTodo(for: nodeID, reportErrors: false) }
        }
    }

    func endTaskRepeat(for nodeID: UUID, markDone: Bool = false) {
        performMutation(actionName: "End Repeat") { m in
            m.endTaskRepeat(on: nodeID, markDone: markDone)
        }
        if let task = map.nodes[nodeID]?.task {
            if let todoID = task.pilotMailTodoID, !todoID.isEmpty {
                Task { await pushTaskToPilotMail(nodeID: nodeID) }
            } else if task.syncWithPilotMail == true {
                Task { await syncOrCreatePilotMailTodo(for: nodeID, reportErrors: false) }
            }
        }
    }

    // MARK: - PilotMail Integration

    private func deepLinkURLString(for topicID: UUID) -> String {
        "pilotmap://open?map=\(map.id.uuidString)&topic=\(topicID.uuidString)"
    }

    func embedEmailFromPilotMail(_ summary: PilotMailEmailSummaryDTO, to nodeID: UUID) async {
        do {
            let snapshot = try await PilotMailBridgeClient.shared.fetchEmailSnapshot(key: summary.key, messageID: summary.messageIDHeader)
            var relPath: String? = nil
            if let pkg = packageURL {
                relPath = try MapPackageStore.saveEmailSnapshot(snapshot, in: pkg)
            }
            let ref = EmbeddedEmailRef(
                conversationKey: snapshot.conversationKey,
                account: snapshot.account,
                subject: summary.subject.isEmpty ? snapshot.subject : summary.subject,
                fromName: summary.fromName,
                fromAddress: summary.fromAddress,
                date: summary.date,
                snippet: summary.snippet,
                snapshotRelativePath: relPath,
                messageIDHeader: snapshot.messages.last?.messageIDHeader ?? summary.messageIDHeader,
                folderHint: summary.folderHint,
                messageCount: max(summary.messageCount, snapshot.messages.count),
                hasAttachments: snapshot.messages.contains { !$0.attachmentNames.isEmpty }
            )
            performMutation(actionName: "Embed Email") { m in
                m.addEmail(ref, to: nodeID)
            }
        } catch {
            onError?("Could not embed email snapshot: \(error.localizedDescription)")
        }
    }

    func embedEmailAsNewChild(_ summary: PilotMailEmailSummaryDTO, parentID: UUID) async {
        let expectedMapID = map.id
        do {
            let snapshot = try await PilotMailBridgeClient.shared.fetchEmailSnapshot(key: summary.key, messageID: summary.messageIDHeader)
            guard map.id == expectedMapID, map.nodes[parentID] != nil else { return }
            var relPath: String? = nil
            if let pkg = packageURL {
                relPath = try MapPackageStore.saveEmailSnapshot(snapshot, in: pkg)
            }
            let title = summary.subject.isEmpty ? "(No Subject)" : summary.subject
            let ref = EmbeddedEmailRef(
                conversationKey: snapshot.conversationKey,
                account: snapshot.account,
                subject: summary.subject.isEmpty ? snapshot.subject : summary.subject,
                fromName: summary.fromName,
                fromAddress: summary.fromAddress,
                date: summary.date,
                snippet: summary.snippet,
                snapshotRelativePath: relPath,
                messageIDHeader: snapshot.messages.last?.messageIDHeader ?? summary.messageIDHeader,
                folderHint: summary.folderHint,
                messageCount: max(summary.messageCount, snapshot.messages.count),
                hasAttachments: snapshot.messages.contains { !$0.attachmentNames.isEmpty }
            )
            performMutation(actionName: "Add Email Subtopic") { m in
                if let newID = m.addChild(to: parentID, title: title) {
                    m.addEmail(ref, to: newID)
                }
            }
        } catch {
            onError?("Could not embed email snapshot: \(error.localizedDescription)")
        }
    }

    func openEmailReader(for email: EmbeddedEmailRef, on nodeID: UUID) {
        activeEmailReader = ActiveEmailReader(emailRef: email, nodeID: nodeID)
    }

    func openEmailInPilotMail(_ email: EmbeddedEmailRef) {
        Task {
            let ok = await PilotMailBridgeClient.shared.openInPilotMail(
                kind: "email",
                key: email.conversationKey,
                messageIDHeader: email.messageIDHeader,
                title: email.subject
            )
            if !ok {
                onError?("Could not open email in PilotMail. Make sure PilotMail is running with the latest build.")
            }
        }
    }

    func removeEmail(_ emailID: UUID, from nodeID: UUID) {
        performMutation(actionName: "Remove Email") { m in
            m.removeEmail(emailID, from: nodeID)
        }
    }

    func attachMailFolder(_ dto: PilotMailFolderDTO, to nodeID: UUID) {
        let ref = LinkedMailFolderRef(
            account: dto.account,
            name: dto.name,
            path: dto.path,
            isLabel: dto.isLabel
        )
        performMutation(actionName: "Link Mail Folder") { m in
            m.addMailFolder(ref, to: nodeID)
        }
    }

    func openMailFolderBrowser(for folder: LinkedMailFolderRef, on nodeID: UUID) {
        activeMailFolderBrowser = ActiveMailFolderBrowser(folder: folder, nodeID: nodeID)
    }

    func openMailFolderInPilotMail(_ folder: LinkedMailFolderRef) {
        Task {
            let ok = await PilotMailBridgeClient.shared.openInPilotMail(kind: "folder", account: folder.account, folderPath: folder.path)
            if !ok {
                onError?("Could not reach PilotMail. Make sure PilotMail is running.")
            }
        }
    }

    func removeMailFolder(_ folderID: UUID, from nodeID: UUID) {
        performMutation(actionName: "Remove Mail Folder") { m in
            m.removeMailFolder(folderID, from: nodeID)
        }
    }

    func createAndLinkPilotMailTodo(title: String, to nodeID: UUID) async {
        let existingTask = map.nodes[nodeID]?.task
        let priorityNum: Int = {
            switch existingTask?.priority {
            case 1: return 2 // high
            case 3: return 0 // low
            default: return 1 // normal
            }
        }()
        let initialNotes = existingTask?.notes ?? map.nodes[nodeID]?.notesMarkdown ?? ""
        do {
            let created = try await PilotMailBridgeClient.shared.upsertTodo(
                title: title,
                notes: initialNotes,
                priority: priorityNum,
                dueDate: existingTask?.dueDate,
                done: existingTask?.isDone ?? false,
                repeatRule: existingTask?.repeatRule,
                clearRepeatRule: existingTask?.repeatRule == nil
            )
            var t = existingTask ?? TaskInfo(isDone: created.done, progress: created.done ? 100 : 0)
            t.pilotMailTodoID = created.id
            t.pilotMailTodoTitle = created.title
            t.syncWithPilotMail = true
            t.notes = created.notes.isEmpty ? nil : created.notes
            t.isDone = created.done
            t.progress = created.done ? 100 : (t.progress ?? 0)
            if let due = created.dueDate { t.dueDate = due }
            if let rule = created.repeatRule { t.repeatRule = rule }
            recentPilotMailPushDates[nodeID] = Date()
            performMutation(actionName: "Link PilotMail To-Do") { m in
                m.setTask(t, on: [nodeID])
            }
            let topicTitle = map.nodes[nodeID]?.title ?? title
            await PilotMailBridgeClient.shared.registerBackLink(PilotMailBackLinkDTO(
                kind: "todo",
                targetID: created.id,
                seriesKey: nil,
                mapTitle: map.title,
                topicID: nodeID.uuidString,
                topicTitle: topicTitle,
                deepLinkURL: deepLinkURLString(for: nodeID)
            ))
        } catch {
            onError?("Could not create PilotMail to-do: \(error.localizedDescription)")
        }
    }

    func linkExistingPilotMailTodo(_ dto: PilotMailTodoDTO, to nodeID: UUID) {
        var t = map.nodes[nodeID]?.task ?? TaskInfo()
        t.pilotMailTodoID = dto.id
        t.pilotMailTodoTitle = dto.title
        t.syncWithPilotMail = true
        t.notes = dto.notes.isEmpty ? nil : dto.notes
        t.isDone = dto.done
        t.progress = dto.done ? 100 : (t.progress == 100 ? 0 : (t.progress ?? 0))
        if let due = dto.dueDate { t.dueDate = due }
        t.repeatRule = dto.repeatRule
        t.priority = Self.mapPriority(from: dto.priority)
        performMutation(actionName: "Link PilotMail To-Do") { m in
            m.setTask(t, on: [nodeID])
        }
        let topicTitle = map.nodes[nodeID]?.title ?? dto.title
        Task {
            await PilotMailBridgeClient.shared.registerBackLink(PilotMailBackLinkDTO(
                kind: "todo",
                targetID: dto.id,
                seriesKey: nil,
                mapTitle: map.title,
                topicID: nodeID.uuidString,
                topicTitle: topicTitle,
                deepLinkURL: deepLinkURLString(for: nodeID)
            ))
        }
    }

    func saveEditedTodo(
        nodeID: UUID,
        title: String,
        notes: String,
        isDone: Bool,
        priority: Int?,
        dueDate: Date?,
        progress: Int?,
        repeatRule: TaskRepeatRule? = nil,
        updateRepeatRule: Bool = false
    ) {
        guard let node = map.nodes[nodeID] else { return }
        var t = node.task ?? TaskInfo()
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        t.pilotMailTodoTitle = trimmed.isEmpty ? node.title : trimmed
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        t.notes = trimmedNotes.isEmpty ? nil : notes
        t.isDone = isDone
        t.priority = priority
        t.dueDate = dueDate
        t.progress = progress ?? (isDone ? 100 : 0)
        if updateRepeatRule {
            t.repeatRule = repeatRule
            if let rule = repeatRule, t.dueDate == nil {
                t.dueDate = rule.nextDueDate(
                    after: Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date(),
                    timeSource: nil,
                    now: Date()
                )
            }
        }
        performMutation(actionName: "Edit To-Do") { m in
            m.setTask(t, on: [nodeID])
        }
        if t.pilotMailTodoID != nil {
            Task { await pushTaskToPilotMail(nodeID: nodeID) }
        } else if t.syncWithPilotMail == true {
            Task { await syncOrCreatePilotMailTodo(for: nodeID, reportErrors: false) }
        }
    }

    func removeTodo(from nodeID: UUID) {
        let todoID = map.nodes[nodeID]?.task?.pilotMailTodoID
        performMutation(actionName: "Remove To-Do") { m in
            m.setTask(nil, on: [nodeID])
        }
        if let todoID, !todoID.isEmpty {
            Task {
                await PilotMailBridgeClient.shared.removeBackLink(kind: "todo", targetID: todoID, topicID: nodeID.uuidString)
            }
        }
    }

    func openTodosInPilotMail() {
        Task {
            let ok = await PilotMailBridgeClient.shared.openInPilotMail(kind: "todos")
            if !ok {
                onError?("Could not reach PilotMail. Make sure PilotMail is running.")
            }
        }
    }

    func unlinkPilotMailTodo(on nodeID: UUID) {
        guard var task = map.nodes[nodeID]?.task, let todoID = task.pilotMailTodoID else { return }
        task.pilotMailTodoID = nil
        task.syncWithPilotMail = false
        performMutation(actionName: "Unlink PilotMail To-Do") { m in
            m.setTask(task, on: [nodeID])
        }
        Task {
            await PilotMailBridgeClient.shared.removeBackLink(kind: "todo", targetID: todoID, topicID: nodeID.uuidString)
        }
    }

    func syncTaskWithPilotMailNow(nodeID: UUID) {
        guard let node = map.nodes[nodeID], var task = node.task else { return }
        if task.syncWithPilotMail != true {
            task.syncWithPilotMail = true
            performMutation(actionName: "Enable PilotMail Sync") { m in
                m.setTask(task, on: [nodeID])
            }
        }
        Task { await syncOrCreatePilotMailTodo(for: nodeID, reportErrors: true) }
    }

    func cancelPendingPilotMailSync(on nodeID: UUID) {
        guard var task = map.nodes[nodeID]?.task else { return }
        task.syncWithPilotMail = false
        pendingPilotMailPushTasks[nodeID]?.cancel()
        pendingPilotMailPushTasks[nodeID] = nil
        pendingPilotMailPushNodeIDs.remove(nodeID)
        performMutation(actionName: "Stop PilotMail Sync") { m in
            m.setTask(task, on: [nodeID])
        }
    }

    private func schedulePushTaskToPilotMail(nodeID: UUID) {
        pendingPilotMailPushTasks[nodeID]?.cancel()
        pendingPilotMailPushTasks[nodeID] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.pendingPilotMailPushTasks[nodeID] = nil
            guard let task = self.map.nodes[nodeID]?.task else { return }
            if let todoID = task.pilotMailTodoID, !todoID.isEmpty {
                await self.pushTaskToPilotMail(nodeID: nodeID)
            } else if task.syncWithPilotMail == true {
                await self.syncOrCreatePilotMailTodo(for: nodeID, reportErrors: false)
            }
        }
    }

    func syncOrCreatePilotMailTodo(for nodeID: UUID, reportErrors: Bool) async {
        guard let node = map.nodes[nodeID], let task = node.task else { return }
        if let existingID = task.pilotMailTodoID, !existingID.isEmpty {
            await pushTaskToPilotMail(nodeID: nodeID)
            return
        }
        if syncingPilotMailNodeIDs.contains(nodeID) {
            pendingPilotMailPushNodeIDs.insert(nodeID)
            return
        }
        let expectedMapID = map.id
        syncingPilotMailNodeIDs.insert(nodeID)
        defer { syncingPilotMailNodeIDs.remove(nodeID) }

        let trimmedHeadline = task.pilotMailTodoTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let initialTitle = trimmedHeadline.isEmpty ? node.title : trimmedHeadline
        let initialNotes = task.notes ?? node.notesMarkdown ?? ""
        let initialPriority = Self.pilotMailPriority(from: task.priority)
        let initialDue = task.dueDate
        let initialDone = task.isDone

        do {
            let created = try await PilotMailBridgeClient.shared.upsertTodo(
                title: initialTitle,
                notes: initialNotes,
                priority: initialPriority,
                dueDate: initialDue,
                done: initialDone,
                repeatRule: task.repeatRule,
                clearRepeatRule: task.repeatRule == nil
            )
            guard map.id == expectedMapID, var currentNode = map.nodes[nodeID], var currentTask = currentNode.task else { return }
            let effectiveCurrentTitle = currentTask.pilotMailTodoTitle.flatMap {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
            } ?? currentNode.title
            let localChangedInFlight =
                effectiveCurrentTitle != initialTitle ||
                (currentTask.notes ?? currentNode.notesMarkdown ?? "") != initialNotes ||
                Self.pilotMailPriority(from: currentTask.priority) != initialPriority ||
                currentTask.dueDate != initialDue ||
                currentTask.isDone != initialDone ||
                currentTask.repeatRule != task.repeatRule

            currentTask.pilotMailTodoID = created.id
            currentTask.syncWithPilotMail = true
            if currentTask.pilotMailTodoTitle == nil {
                currentTask.pilotMailTodoTitle = created.title
            }
            if currentTask.dueDate == nil, let remoteDue = created.dueDate {
                currentTask.dueDate = remoteDue
            }
            currentNode.task = currentTask
            map.nodes[nodeID] = currentNode
            map.modifiedAt = Date()
            recentPilotMailPushDates[nodeID] = Date()
            recomputeLayout()
            layoutVersion &+= 1
            scheduleAutoSave()

            await PilotMailBridgeClient.shared.registerBackLink(PilotMailBackLinkDTO(
                kind: "todo",
                targetID: created.id,
                seriesKey: nil,
                mapTitle: map.title,
                topicID: nodeID.uuidString,
                topicTitle: currentNode.title,
                deepLinkURL: deepLinkURLString(for: nodeID)
            ))

            if pendingPilotMailPushNodeIDs.remove(nodeID) != nil || localChangedInFlight {
                await pushTaskToPilotMail(nodeID: nodeID)
            }
        } catch {
            pendingPilotMailPushNodeIDs.remove(nodeID)
            if reportErrors {
                onError?("Could not sync to-do to PilotMail. Make sure PilotMail is running.")
            }
        }
    }

    private static func pilotMailPriority(from mapPriority: Int?) -> Int {
        switch mapPriority {
        case 1: return 2
        case 3: return 0
        default: return 1
        }
    }

    private static func mapPriority(from pilotMailPriority: Int) -> Int {
        switch pilotMailPriority {
        case 2: return 1
        case 0: return 3
        default: return 2
        }
    }

    func pushTaskToPilotMail(nodeID: UUID) async {
        guard let node = map.nodes[nodeID], let task = node.task, let todoID = task.pilotMailTodoID else { return }
        recentPilotMailPushDates[nodeID] = Date()
        let priorityNum = Self.pilotMailPriority(from: task.priority)
        _ = try? await PilotMailBridgeClient.shared.upsertTodo(
            id: todoID,
            title: (task.pilotMailTodoTitle?.isEmpty == false ? task.pilotMailTodoTitle : nil) ?? node.title,
            notes: task.notes ?? "",
            priority: priorityNum,
            dueDate: task.dueDate,
            clearDueDate: task.dueDate == nil,
            done: task.isDone,
            repeatRule: task.repeatRule,
            clearRepeatRule: task.repeatRule == nil
        )
    }

    func syncLinkedTodosWithPilotMail() async {
        let expectedMapID = map.id
        let pendingNodeIDs = map.nodes.compactMap { id, node -> UUID? in
            guard let task = node.task,
                  task.syncWithPilotMail == true,
                  (task.pilotMailTodoID?.isEmpty ?? true),
                  !syncingPilotMailNodeIDs.contains(id) else { return nil }
            return id
        }
        if !pendingNodeIDs.isEmpty {
            let connected = await PilotMailBridgeClient.shared.checkStatus()
            guard connected, map.id == expectedMapID else { return }
            for nodeID in pendingNodeIDs {
                guard map.id == expectedMapID else { return }
                await syncOrCreatePilotMailTodo(for: nodeID, reportErrors: false)
            }
        }

        guard map.id == expectedMapID else { return }
        let linkedNodeIDs = map.nodes.compactMap { id, node -> (UUID, String)? in
            guard let tid = node.task?.pilotMailTodoID, !tid.isEmpty else { return nil }
            return (id, tid)
        }
        guard !linkedNodeIDs.isEmpty else { return }
        guard let remoteTodos = try? await PilotMailBridgeClient.shared.fetchTodos() else { return }
        guard map.id == expectedMapID else { return }
        let byID = Dictionary(uniqueKeysWithValues: remoteTodos.map { ($0.id, $0) })

        var updatedMap = map
        var changed = false
        for (nodeID, todoID) in linkedNodeIDs {
            if syncingPilotMailNodeIDs.contains(nodeID) || pendingPilotMailPushTasks[nodeID] != nil {
                continue
            }
            if let pushedAt = recentPilotMailPushDates[nodeID], Date().timeIntervalSince(pushedAt) < 1.5 {
                continue
            }
            guard var remote = byID[todoID], var node = updatedMap.nodes[nodeID], var task = node.task else { continue }
            // Follow recurring chains when an occurrence was ticked off in PilotMail.
            var visited: Set<String> = [remote.id]
            while remote.done, let nextID = remote.nextRepeatID, !visited.contains(nextID), let nextRemote = byID[nextID] {
                visited.insert(nextID)
                remote = nextRemote
            }
            let mappedPriority = Self.mapPriority(from: remote.priority)
            let remoteNotes: String? = remote.notes.isEmpty ? nil : remote.notes
            if task.pilotMailTodoID != remote.id ||
                task.isDone != remote.done ||
                task.dueDate != remote.dueDate ||
                task.priority != mappedPriority ||
                task.pilotMailTodoTitle != remote.title ||
                task.notes != remoteNotes ||
                task.repeatRule != remote.repeatRule {
                if task.pilotMailTodoID != remote.id {
                    task.lastCompletedAt = Date()
                }
                task.pilotMailTodoID = remote.id
                task.isDone = remote.done
                task.progress = remote.done ? 100 : (task.progress == 100 ? 0 : task.progress)
                task.dueDate = remote.dueDate
                task.priority = mappedPriority
                task.pilotMailTodoTitle = remote.title
                task.notes = remoteNotes
                task.repeatRule = remote.repeatRule
                node.task = task
                updatedMap.nodes[nodeID] = node
                changed = true
            }
        }
        if changed {
            map = updatedMap
            recomputeLayout()
            layoutVersion &+= 1
            scheduleAutoSave()
        }
    }

    func attachCalendarEvent(_ dto: PilotMailCalEventDTO, linkWholeSeries: Bool, to nodeID: UUID) {
        let ref = LinkedCalendarEventRef(
            eventID: dto.eventID,
            seriesKey: dto.seriesKey,
            linkWholeSeries: linkWholeSeries && dto.seriesKey != nil,
            account: dto.account,
            calendarID: dto.calendarID,
            calendarName: dto.calendarName,
            title: dto.title,
            start: dto.start,
            end: dto.end,
            allDay: dto.allDay,
            location: dto.location.isEmpty ? nil : dto.location
        )
        performMutation(actionName: "Link Calendar Event") { m in
            m.addCalendarEvent(ref, to: nodeID)
        }
        let targetID = (linkWholeSeries ? dto.seriesKey : nil) ?? dto.id
        let topicTitle = map.nodes[nodeID]?.title ?? dto.title
        Task {
            await PilotMailBridgeClient.shared.registerBackLink(PilotMailBackLinkDTO(
                kind: "calendar",
                targetID: targetID,
                seriesKey: dto.seriesKey,
                mapTitle: map.title,
                topicID: nodeID.uuidString,
                topicTitle: topicTitle,
                deepLinkURL: deepLinkURLString(for: nodeID)
            ))
        }
    }

    func openCalendarEventInPilotMail(_ event: LinkedCalendarEventRef) {
        Task {
            let ok = await PilotMailBridgeClient.shared.openInPilotMail(kind: "calendar", title: event.title)
            if !ok {
                onError?("Could not reach PilotMail. Make sure PilotMail is running.")
            }
        }
    }

    func removeCalendarEvent(_ event: LinkedCalendarEventRef, from nodeID: UUID) {
        performMutation(actionName: "Remove Calendar Event") { m in
            m.removeCalendarEvent(event.id, from: nodeID)
        }
        let targetID = (event.linkWholeSeries ? event.seriesKey : nil) ?? "\(event.account)|\(event.calendarID)|\(event.eventID)"
        Task {
            await PilotMailBridgeClient.shared.removeBackLink(kind: "calendar", targetID: targetID, topicID: nodeID.uuidString)
        }
    }

    func addWebLink(title: String, urlString: String, to nodeID: UUID) {
        var clean = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if !clean.contains("://") {
            clean = "https://\(clean)"
        }
        let label = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? clean : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = TopicLink(title: label, urlString: clean, kind: .web)
        performMutation(actionName: "Add Link") { m in
            m.addLink(link, to: nodeID)
        }
    }

    func addTopicLink(title: String, mapID: UUID, topicID: UUID, to nodeID: UUID) {
        let urlString = "pilotmap://open?map=\(mapID.uuidString)&topic=\(topicID.uuidString)"
        let link = TopicLink(title: title, urlString: urlString, kind: .mapTopic, targetMapID: mapID, targetTopicID: topicID)
        performMutation(actionName: "Add Topic Link") { m in
            m.addLink(link, to: nodeID)
        }
    }

    func removeLink(_ linkID: UUID, from nodeID: UUID) {
        performMutation(actionName: "Remove Link") { m in
            m.removeLink(linkID, from: nodeID)
        }
    }

    func openLink(_ link: TopicLink) {
        if link.kind == .mapTopic, let topicID = link.targetTopicID {
            let mapID = link.targetMapID ?? map.id
            if mapID == map.id {
                focusTopic(topicID)
            } else {
                onOpenMapAndTopic?(mapID, topicID)
            }
            return
        }
        if let url = URL(string: link.urlString),
           let scheme = url.scheme?.lowercased(),
           ["http", "https", "mailto", "pilotmap"].contains(scheme) {
            NSWorkspace.shared.open(url)
        } else {
            PilotMapLog.security.warning("Blocked unsafe link scheme in topic link")
            onError?("Cannot open this link because its type is not supported for security reasons.")
        }
    }

    // MARK: - Duplicate, Copy & Paste

    func duplicateSelected() {
        let targets = selectedIDs.filter { $0 != map.rootID }
        guard !targets.isEmpty else { return }
        var created: [UUID] = []
        performMutation(actionName: targets.count == 1 ? "Duplicate Topic" : "Duplicate Topics") { m in
            created = m.duplicateNodes(targets)
        }
        if !created.isEmpty {
            selectedIDs = Set(created)
            primarySelectedID = created.first
        }
    }

    func copySelectedToPasteboard() {
        let targets = selectedIDs.filter { $0 != map.rootID }
        guard !targets.isEmpty else {
            if let rootTitle = map.rootNode?.title {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(rootTitle, forType: .string)
            }
            return
        }
        let ordered = map.topLevelIDs(from: targets)
        let plainText = ordered.compactMap { map.nodes[$0]?.title }.joined(separator: "\n")
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(plainText, forType: .string)
        if let data = map.copySubtrees(targets) {
            pb.setData(data, forType: Self.pasteboardType)
        }
    }

    func pasteFromPasteboard() {
        let targetParent = primarySelectedID ?? map.rootID
        let pb = NSPasteboard.general
        if let data = pb.data(forType: Self.pasteboardType) {
            var pasted: [UUID] = []
            performMutation(actionName: "Paste") { m in
                pasted = m.pasteSubtrees(data, into: targetParent)
            }
            if !pasted.isEmpty {
                selectedIDs = Set(pasted)
                primarySelectedID = pasted.first
                centerSelectionRequestID &+= 1
            }
            return
        }
        // Check if clipboard holds an image
        if let img = NSImage(pasteboard: pb), pb.string(forType: .string) == nil {
            attachImage(nsImage: img, to: targetParent)
            return
        }
        if let text = pb.string(forType: .string) {
            let lines = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { return }
            var created: [UUID] = []
            performMutation(actionName: "Paste Topics") { m in
                for line in lines {
                    if let cid = m.addChild(to: targetParent, title: line) {
                        created.append(cid)
                    }
                }
            }
            if !created.isEmpty {
                selectedIDs = Set(created)
                primarySelectedID = created.first
                centerSelectionRequestID &+= 1
            }
        }
    }

    // MARK: - Layout & Viewport

    func setLayout(_ layout: MapLayoutKind) {
        guard map.layout != layout else { return }
        performMutation(actionName: "Change Layout") { m in
            m.setLayout(layout)
        }
        requestFitToWindow()
    }

    func navigate(_ direction: NavDirection) {
        let current = primarySelectedID ?? map.rootID
        if let next = LayoutEngine.navigate(from: current, direction: direction, in: map, layout: latestLayout) {
            selectedRelationshipID = nil
            selectedIDs = [next]
            primarySelectedID = next
            centerSelectionRequestID &+= 1
        }
    }

    func setZoom(_ newScale: CGFloat) {
        zoomScale = min(max(newScale, 0.2), 3.0)
    }

    func zoomIn() { setZoom(zoomScale * 1.2) }
    func zoomOut() { setZoom(zoomScale / 1.2) }
    func resetZoom() { zoomScale = 1.0; panOffset = .zero }
    func requestFitToWindow() { fitRequestID &+= 1 }
    func requestCenterOnSelection() { centerSelectionRequestID &+= 1 }

    func ensureNodeVisible(_ id: UUID) {
        guard let nl = latestLayout.nodes[id], viewportSize.width > 40, viewportSize.height > 40 else { return }
        let z = max(zoomScale, 0.05)
        let minX = CGFloat(nl.frame.minX) * z + panOffset.x + viewportSize.width / 2
        let maxX = CGFloat(nl.frame.maxX) * z + panOffset.x + viewportSize.width / 2
        let minY = CGFloat(nl.frame.minY) * z + panOffset.y + viewportSize.height / 2
        let maxY = CGFloat(nl.frame.maxY) * z + panOffset.y + viewportSize.height / 2
        let pad: CGFloat = 64
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        if minX < pad { dx = pad - minX }
        else if maxX > viewportSize.width - pad { dx = (viewportSize.width - pad) - maxX }
        if minY < pad { dy = pad - minY }
        else if maxY > viewportSize.height - pad { dy = (viewportSize.height - pad) - maxY }
        if dx != 0 || dy != 0 {
            panOffset = CGPoint(x: panOffset.x + dx, y: panOffset.y + dy)
        }
    }

    // MARK: - Export (PDF / PNG / SVG)

    func exportPDFPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as PDF"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).pdf"
        panel.allowedContentTypes = [.pdf]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try MapCanvasRenderer.exportPDF(
                    map: map,
                    layout: latestLayout,
                    theme: activeTheme,
                    packageURL: packageURL,
                    evaluation: propertyEvaluation,
                    smartRules: smartRulesResult,
                    projectPlan: projectPlan,
                    to: url
                )
            } catch {
                onError?("PDF export failed: \(error.localizedDescription)")
            }
        }
    }

    func exportPNGPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as High-Res PNG"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).png"
        panel.allowedContentTypes = [.png]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try MapCanvasRenderer.exportPNG(
                    map: map,
                    layout: latestLayout,
                    theme: activeTheme,
                    packageURL: packageURL,
                    scale: 2.0,
                    transparentBackground: false,
                    evaluation: propertyEvaluation,
                    smartRules: smartRulesResult,
                    projectPlan: projectPlan,
                    to: url
                )
            } catch {
                onError?("PNG export failed: \(error.localizedDescription)")
            }
        }
    }

    func exportSVGPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as SVG"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).svg"
        panel.allowedContentTypes = [.svg]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let pkg = packageURL
                let svg = SVGExporter.export(
                    map: map,
                    layout: latestLayout,
                    theme: activeTheme,
                    evaluation: propertyEvaluation,
                    smartRules: smartRulesResult,
                    projectPlan: projectPlan
                ) { fileName in
                    guard let pkg else { return nil }
                    return try? Data(contentsOf: MapPackageStore.assetURL(for: fileName, in: pkg))
                }
                try svg.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                onError?("SVG export failed: \(error.localizedDescription)")
            }
        }
    }

    func exportMarkdownPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as Markdown"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            let md = OutlineExporter.exportMarkdown(map: map, evaluation: propertyEvaluation, smartRules: smartRulesResult, projectPlan: projectPlan)
            do { try md.write(to: url, atomically: true, encoding: .utf8) }
            catch { onError?("Markdown export failed: \(error.localizedDescription)") }
        }
    }

    func exportPlainTextPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as Plain Text Outline"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).txt"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            let txt = OutlineExporter.exportPlainText(map: map, evaluation: propertyEvaluation, smartRules: smartRulesResult, projectPlan: projectPlan)
            do { try txt.write(to: url, atomically: true, encoding: .utf8) }
            catch { onError?("Text export failed: \(error.localizedDescription)") }
        }
    }

    func exportOPMLPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as OPML Outline"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).opml"
        panel.allowedContentTypes = [UTType(filenameExtension: "opml") ?? .xml]
        if panel.runModal() == .OK, let url = panel.url {
            let opml = OutlineExporter.exportOPML(map: map, evaluation: propertyEvaluation, smartRules: smartRulesResult, projectPlan: projectPlan)
            do { try opml.write(to: url, atomically: true, encoding: .utf8) }
            catch { onError?("OPML export failed: \(error.localizedDescription)") }
        }
    }

    func exportDocxPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as Microsoft Word (.docx)"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).docx"
        panel.allowedContentTypes = [UTType(filenameExtension: "docx") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            do { try OfficeExporter.exportDocx(map: map, evaluation: propertyEvaluation, smartRules: smartRulesResult, projectPlan: projectPlan, to: url) }
            catch { onError?("Word export failed: \(error.localizedDescription)") }
        }
    }

    func exportPptxPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Map as Microsoft PowerPoint (.pptx)"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).pptx"
        panel.allowedContentTypes = [UTType(filenameExtension: "pptx") ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            do { try OfficeExporter.exportPptx(map: map, evaluation: propertyEvaluation, smartRules: smartRulesResult, projectPlan: projectPlan, to: url) }
            catch { onError?("PowerPoint export failed: \(error.localizedDescription)") }
        }
    }

    func exportHTML5Panel() {
        let panel = NSSavePanel()
        panel.title = "Export Interactive HTML5 Map"
        panel.nameFieldStringValue = "\(MapPackageStore.sanitizeFileName(map.title)).html"
        panel.allowedContentTypes = [.html]
        if panel.runModal() == .OK, let url = panel.url {
            let pkg = packageURL
            let html = HTML5Exporter.exportInteractiveHTML(
                map: map,
                layout: latestLayout,
                theme: activeTheme,
                evaluation: propertyEvaluation,
                smartRules: smartRulesResult,
                projectPlan: projectPlan
            ) { fileName in
                guard let pkg else { return nil }
                return try? Data(contentsOf: MapPackageStore.assetURL(for: fileName, in: pkg))
            }
            do { try html.write(to: url, atomically: true, encoding: .utf8) }
            catch { onError?("HTML5 export failed: \(error.localizedDescription)") }
        }
    }

    // MARK: - Auto-Save

    func scheduleAutoSave() {
        guard packageURL != nil else { return }
        isDirty = true
        saveStatus = .unsaved
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 800_000_000)
            guard !Task.isCancelled else { return }
            self?.flushSaveNow()
        }
    }

    func flushSaveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard isDirty, let url = packageURL else { return }
        let snapshot = map
        saveStatus = .saving
        do {
            try MapPackageStore.save(snapshot, to: url)
            isDirty = false
            saveStatus = .saved
            onMapSaved?(url, MapPackageMeta(from: snapshot))
        } catch {
            saveStatus = .error(error.localizedDescription)
        }
    }

    func forceSave() {
        guard let url = packageURL else { return }
        saveTask?.cancel()
        saveTask = nil
        saveStatus = .saving
        do {
            try MapPackageStore.save(map, to: url)
            isDirty = false
            saveStatus = .saved
            onMapSaved?(url, MapPackageMeta(from: map))
        } catch {
            saveStatus = .error(error.localizedDescription)
        }
    }
}

private extension NSImage {
    func pngData() -> Data? {
        guard let tiff = tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
