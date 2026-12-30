import Foundation
import AppKit
import UniformTypeIdentifiers
import Observation
import PilotMapCore

enum WorkspaceViewMode: String, CaseIterable, Identifiable {
    case map = "Map"
    case split = "Split"
    case outline = "Outline"
    var id: String { rawValue }
    var symbolName: String {
        switch self {
        case .map: return "point.3.connected.trianglepath.dotted"
        case .split: return "rectangle.split.2x1"
        case .outline: return "list.bullet.indent"
        }
    }
}

enum InspectorTab: String, CaseIterable, Identifiable {
    case style = "Style"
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
    var viewMode: WorkspaceViewMode = .map
    var showMiniMap: Bool = true
    var showInspector: Bool = true
    var inspectorTab: InspectorTab = .style
    var showThemeEditor: Bool = false
    var showGlobalSearch: Bool = false
    var searchCurrentMapOnly: Bool = false
    var pendingFileDrop: PendingFileDrop?
    var activeWorkbench: ActiveDocumentWorkbench?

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
    private var isDirty: Bool = false
    static let pasteboardType = NSPasteboard.PasteboardType("com.ErikSebellinRoss.pilotmap.subtrees")

    init(map: MindMapData = MindMapData.blank(title: "Untitled Map"), packageURL: URL? = nil) {
        self.map = map
        self.packageURL = packageURL
        self.selectedIDs = [map.rootID]
        self.primarySelectedID = map.rootID
        self.recomputeLayout()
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
        latestLayout = LayoutEngine.computeLayout(
            for: map,
            theme: activeTheme,
            measure: TopicTextMeasurer.measure
        )
    }

    // MARK: - Loading

    func load(map newMap: MindMapData, from url: URL, selectTopicID: UUID? = nil) {
        flushSaveNow()
        saveTask?.cancel()
        saveTask = nil
        isDirty = false
        undoHistory.clear()
        map = newMap
        packageURL = url
        selectedRelationshipID = nil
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
    }

    // MARK: - Undo / Redo Core

    private func performMutation(actionName: String, _ block: (inout MindMapData) -> Void) {
        let before = map
        var working = map
        block(&working)
        guard working != before else { return }
        undoHistory.record(previousState: before, label: actionName)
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
        selectedRelationshipID = id
        showInspector = true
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
        let visible = Set(map.visibleNodeIDs())
        selectedIDs = visible
        if primarySelectedID == nil || !visible.contains(primarySelectedID!) {
            primarySelectedID = map.rootID
        }
    }

    func clearExtraSelection() {
        cancelConnectingRelationship()
        cancelFormatPainter()
        selectedRelationshipID = nil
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

        if !trimmed.isEmpty && trimmed != existingTitle {
            performMutation(actionName: "Edit Topic") { m in
                m.renameNode(id, to: trimmed)
            }
        }
        if addChildAfter {
            addChild(to: id, beginEdit: true)
        } else {
            focusCanvasRequestID &+= 1
        }
    }

    func cancelEdit() {
        editingNodeID = nil
        pendingEditIsNewNode = false
        focusCanvasRequestID &+= 1
    }

    // MARK: - Deleting & Reparenting

    func deleteSelected() {
        if let rid = selectedRelationshipID {
            deleteRelationship(rid)
            return
        }
        let targets = selectedIDs.filter { $0 != map.rootID }
        guard !targets.isEmpty else { return }
        editingNodeID = nil
        var nextID: UUID?
        performMutation(actionName: targets.count == 1 ? "Delete Topic" : "Delete Topics") { m in
            nextID = m.deleteNodes(targets)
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
        performMutation(actionName: actionName) { m in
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
        recomputeLayout()
        layoutVersion &+= 1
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
        performMutation(actionName: created.count == 1 ? "Attach File" : "Attach Files") { m in
            for att in created {
                m.addAttachment(att, to: nodeID)
            }
        }
        select(nodeID)
        showInspector = true
        inspectorTab = .files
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
            if let serverURL {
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
                performMutation(actionName: "Relocate File Link") { m in
                    m.updateAttachment(updated, on: nodeID)
                }
            } catch {
                onError?(error.localizedDescription)
            }
        }
    }

    func removeAttachment(_ attachment: TopicAttachment, from nodeID: UUID) {
        performMutation(actionName: "Remove Attachment") { m in
            m.removeAttachment(attachment.id, from: nodeID)
        }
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
        guard let nsImage = NSImage(contentsOf: fileURL),
              let rawData = try? Data(contentsOf: fileURL) else {
            onError?("Could not read image “\(fileURL.lastPathComponent)”.")
            return
        }
        let ext = fileURL.pathExtension.isEmpty ? "png" : fileURL.pathExtension.lowercased()
        let supportedExt = ["png", "jpg", "jpeg", "gif", "webp", "heic"].contains(ext) ? ext : "png"
        let saveData: Data
        if supportedExt == ext {
            saveData = rawData
        } else if let png = nsImage.pngData() {
            saveData = png
        } else {
            saveData = rawData
        }
        embedImageData(saveData, ext: supportedExt, image: nsImage, on: nodeID)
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
        performMutation(actionName: "Edit Notes") { m in
            m.setNotes(markdown, on: nodeID)
        }
    }

    func updateTask(_ task: TaskInfo?, on ids: Set<UUID>? = nil, actionName: String = "Update Task") {
        let targets = ids ?? selectedIDs
        guard !targets.isEmpty else { return }
        performMutation(actionName: actionName) { m in
            m.setTask(task, on: targets)
        }
    }

    func toggleTaskDone(for nodeID: UUID) {
        performMutation(actionName: "Toggle Task") { m in
            m.toggleTaskDone(on: nodeID)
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
        if let url = URL(string: link.urlString) {
            NSWorkspace.shared.open(url)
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
                try MapCanvasRenderer.exportPDF(map: map, layout: latestLayout, theme: activeTheme, packageURL: packageURL, to: url)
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
                try MapCanvasRenderer.exportPNG(map: map, layout: latestLayout, theme: activeTheme, packageURL: packageURL, scale: 2.0, transparentBackground: false, to: url)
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
                let svg = SVGExporter.export(map: map, layout: latestLayout, theme: activeTheme) { fileName in
                    guard let pkg else { return nil }
                    return try? Data(contentsOf: MapPackageStore.assetURL(for: fileName, in: pkg))
                }
                try svg.write(to: url, atomically: true, encoding: .utf8)
            } catch {
                onError?("SVG export failed: \(error.localizedDescription)")
            }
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
