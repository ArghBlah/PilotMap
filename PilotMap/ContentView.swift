import SwiftUI
import PilotMapCore

private enum ActiveContentSheet: Identifiable {
    case rename
    case themeEditor
    case templatePicker
    case smartRules
    case projectResources
    case sanitizedExport
    case emailCapture(IncomingEmailCapturePayload)
    case quickCapture
    case sync
    case globalSearch
    case fileDrop(PendingFileDrop)
    case workbench(ActiveDocumentWorkbench)
    case pilotMailPicker
    case emailReader(ActiveEmailReader)
    case mailFolderBrowser(ActiveMailFolderBrowser)
    case todoEditor(ActiveTodoEditor)

    var id: String {
        switch self {
        case .rename: return "rename"
        case .themeEditor: return "themeEditor"
        case .templatePicker: return "templatePicker"
        case .smartRules: return "smartRules"
        case .projectResources: return "projectResources"
        case .sanitizedExport: return "sanitizedExport"
        case .emailCapture(let p): return "emailCapture-\(p.id)"
        case .quickCapture: return "quickCapture"
        case .sync: return "sync"
        case .globalSearch: return "globalSearch"
        case .fileDrop(let d): return "fileDrop-\(d.id)"
        case .workbench(let w): return "workbench-\(w.id)"
        case .pilotMailPicker: return "pilotMailPicker"
        case .emailReader(let r): return "emailReader-\(r.id)"
        case .mailFolderBrowser(let b): return "mailFolderBrowser-\(b.id)"
        case .todoEditor(let e): return "todoEditor-\(e.id)"
        }
    }
}

struct ContentView: View {
    @Bindable var library: LibraryManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var renamingEntry: LibraryMapEntry?
    @State private var renameDraft: String = ""
    @State private var showRenameSheet: Bool = false
    @FocusState private var renameFocused: Bool

    private var doc: MapDocumentController { library.document }

    private var activeSheetBinding: Binding<ActiveContentSheet?> {
        Binding(
            get: {
                if showRenameSheet { return .rename }
                if let p = library.pendingEmailCapture { return .emailCapture(p) }
                if library.showQuickCaptureSheet { return .quickCapture }
                if library.showSyncSheet { return .sync }
                if let drop = doc.pendingFileDrop { return .fileDrop(drop) }
                if let wb = doc.activeWorkbench { return .workbench(wb) }
                if let reader = doc.activeEmailReader { return .emailReader(reader) }
                if let browser = doc.activeMailFolderBrowser { return .mailFolderBrowser(browser) }
                if let editor = doc.activeTodoEditor { return .todoEditor(editor) }
                if doc.showPilotMailPicker { return .pilotMailPicker }
                if doc.showGlobalSearch { return .globalSearch }
                if doc.showSanitizedExportSheet { return .sanitizedExport }
                if doc.showProjectResourcesSheet { return .projectResources }
                if doc.showSmartRulesSheet { return .smartRules }
                if doc.showTemplatePicker { return .templatePicker }
                if doc.showThemeEditor { return .themeEditor }
                return nil
            },
            set: { next in
                guard next == nil else { return }
                showRenameSheet = false
                library.pendingEmailCapture = nil
                library.showQuickCaptureSheet = false
                library.showSyncSheet = false
                doc.pendingFileDrop = nil
                doc.activeWorkbench = nil
                doc.activeEmailReader = nil
                doc.activeMailFolderBrowser = nil
                doc.activeTodoEditor = nil
                doc.showPilotMailPicker = false
                doc.showGlobalSearch = false
                doc.showSanitizedExportSheet = false
                doc.showProjectResourcesSheet = false
                doc.showSmartRulesSheet = false
                doc.showTemplatePicker = false
                doc.showThemeEditor = false
            }
        )
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 195, ideal: 225, max: 300)
        } detail: {
            VStack(spacing: 0) {
                // Active mode banner (Focus Breadcrumb, Filter Banner, Format Painter, or Connecting Relationship)
                if let focusID = doc.focusedBranchRootID {
                    focusBreadcrumbBar(focusID: focusID)
                }
                if doc.filterResult.isActive {
                    ActiveFilterBanner(controller: doc)
                }
                if doc.isConnectingRelationship {
                    modeBanner(
                        icon: "arrow.triangle.swap",
                        text: "Click another topic to connect a relationship arrow (press Esc to cancel).",
                        color: .accentColor
                    ) { doc.cancelConnectingRelationship() }
                } else if doc.isFormatPainterActive {
                    modeBanner(
                        icon: "paintbrush.pointed.fill",
                        text: "Format Painter active — click any topic to apply copied style (press Esc to cancel).",
                        color: .orange
                    ) { doc.cancelFormatPainter() }
                }

                HStack(spacing: 0) {
                    workspace
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if doc.showInspector {
                        Divider()
                        InspectorView(controller: doc, library: library)
                            .frame(width: 304)
                            .transition(.move(edge: .trailing))
                    }
                }
                Divider()
                statusBar
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    library.createNewMap()
                } label: {
                    Label("New Map", systemImage: "plus")
                }
                .help("Create a new mind map (⌘N)")

                Button {
                    doc.showTemplatePicker = true
                } label: {
                    Label("Templates", systemImage: "doc.badge.plus")
                }
                .help("Create a new map from a template (⇧⌘N)")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button { doc.undo() } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .disabled(!doc.canUndo)
                .help("\(doc.undoLabel) (⌘Z)")

                Button { doc.redo() } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .disabled(!doc.canRedo)
                .help("\(doc.redoLabel) (⇧⌘Z)")

                Divider()

                Button { doc.addChild(beginEdit: true) } label: {
                    Label("Subtopic", systemImage: "plus.rectangle.on.rectangle")
                }
                .help("Add Subtopic (Tab)")

                Button { doc.toggleBoundaryOnSelected() } label: {
                    Label("Boundary", systemImage: "rectangle.dashed")
                }
                .help("Toggle Boundary around selected branch")

                Button { doc.beginConnectingRelationship() } label: {
                    Label("Relate", systemImage: "arrow.triangle.swap")
                }
                .tint(doc.isConnectingRelationship ? .accentColor : nil)
                .help("Connect a Relationship Arrow between two topics")

                Button { doc.toggleFormatPainter() } label: {
                    Label("Painter", systemImage: "paintbrush.pointed")
                }
                .tint(doc.isFormatPainterActive ? .orange : nil)
                .help("Format Painter — copy and stamp topic style")

                Button { doc.showThemeEditor = true } label: {
                    Label("Themes", systemImage: "paintpalette")
                }
                .help("Choose Map Theme or open Theme Editor")

                Button { doc.showPilotMailPicker = true } label: {
                    Label("PilotMail", systemImage: "envelope.badge.person.crop")
                }
                .help("Embed emails, link folders, sync to-dos & calendar events from PilotMail")

                Button { doc.balanceMap() } label: {
                    Label("Balance", systemImage: "scale.3d")
                }
                .help("Auto-Balance branches evenly around the central topic")

                Button { doc.showSmartRulesSheet = true } label: {
                    Label("Rules", systemImage: "wand.and.stars")
                }
                .tint(doc.map.smartRules.contains(where: \.isEnabled) ? .indigo : nil)
                .help("SmartRules — Conditional Automation (⇧⌘R)")

                Button { doc.showFilterPopover.toggle() } label: {
                    Label("Filter", systemImage: doc.filterResult.isActive ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                .tint(doc.filterResult.isActive ? .orange : nil)
                .help("Power Filter — Show / Fade / Hide (⌥⌘F)")
                .popover(isPresented: Bindable(doc).showFilterPopover, arrowEdge: .bottom) {
                    PowerFilterPopover(controller: doc)
                }

                Divider()

                Menu {
                    ForEach(MapLayoutKind.allCases) { kind in
                        Button {
                            doc.setLayout(kind)
                        } label: {
                            HStack {
                                Label(kind.displayName, systemImage: kind.symbolName)
                                if doc.map.layout == kind {
                                    Spacer()
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    Label(doc.map.layout.shortName, systemImage: doc.map.layout.symbolName)
                }
                .help("Switch Map Layout")

                Picker("View", selection: Bindable(doc).viewMode) {
                    ForEach(WorkspaceViewMode.allCases) { mode in
                        Image(systemName: mode.symbolName)
                            .help(mode.rawValue)
                            .tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 268)
                .help("Switch between Map, Split, Outline, Gantt, Icon, and Tag views")

                Button {
                    doc.searchCurrentMapOnly = false
                    doc.showGlobalSearch = true
                } label: {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .help("Global Search Across All Maps (⌘⇧F)")

                Button { doc.requestFitToWindow() } label: {
                    Label("Fit", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .help("Fit map to window (⌘1)")

                Button { doc.showMiniMap.toggle() } label: {
                    Label("Mini-Map", systemImage: doc.showMiniMap ? "map.fill" : "map")
                }
                .help("Toggle Mini-Map Navigator")

                Button {
                    if reduceMotion {
                        doc.showInspector.toggle()
                    } else {
                        withAnimation(.easeOut(duration: 0.16)) {
                            doc.showInspector.toggle()
                        }
                    }
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .accessibilityLabel(doc.showInspector ? "Hide Inspector" : "Show Inspector")
                .help("Toggle Inspector Panel (⌥⌘I)")

                Button {
                    library.showSyncSheet = true
                } label: {
                    let sync = DropboxSyncEngine.shared
                    Label(
                        "Sync",
                        systemImage: sync.isSyncing
                            ? "arrow.triangle.2.circlepath.circle"
                            : (sync.lastError != nil
                               ? "exclamationmark.icloud"
                               : (sync.isConnected && sync.isEnabled ? "checkmark.icloud" : "icloud"))
                    )
                }
                .tint(DropboxSyncEngine.shared.lastError != nil ? .orange : (DropboxSyncEngine.shared.isConnected && DropboxSyncEngine.shared.isEnabled ? .blue : nil))
                .help("Dropbox Sync & Snapshot Backups (⌥⌘S)")
            }
        }
        .navigationTitle(doc.map.title)
        .sheet(item: activeSheetBinding) { sheet in
            switch sheet {
            case .rename:
                renameSheet
            case .themeEditor:
                ThemeEditorSheet(controller: doc)
            case .templatePicker:
                TemplatePickerSheet(library: library)
            case .smartRules:
                SmartRulesSheet(controller: doc)
            case .projectResources:
                ProjectResourcesBudgetSheet(controller: doc)
            case .sanitizedExport:
                SanitizedExportSheet(controller: doc)
            case .emailCapture(let payload):
                IncomingEmailCaptureSheet(library: library, payload: payload)
            case .quickCapture:
                QuickCapturePopoverView(library: library, isSheet: true)
            case .sync:
                DropboxSyncSheet(library: library)
            case .globalSearch:
                GlobalSearchSheet(controller: doc, library: library)
            case .fileDrop(let drop):
                AttachFilePromptSheet(
                    drop: drop,
                    onChoose: { mode in
                        doc.attachFiles(drop.urls, mode: mode, to: drop.targetNodeID)
                    },
                    onEmbedAsThumbnail: {
                        if let first = drop.urls.first {
                            doc.attachImage(from: first, to: drop.targetNodeID)
                        }
                    }
                )
            case .workbench(let wb):
                DocumentWorkbenchSheet(workbench: wb, packageURL: doc.packageURL)
            case .pilotMailPicker:
                PilotMailPickerSheet(controller: doc, initialTab: doc.pilotMailPickerInitialTab)
            case .emailReader(let reader):
                EmailReaderSheet(reader: reader, packageURL: doc.packageURL) {
                    doc.openEmailInPilotMail(reader.emailRef)
                }
            case .mailFolderBrowser(let browser):
                MailFolderBrowserSheet(controller: doc, browser: browser)
            case .todoEditor(let editor):
                TodoEditorSheet(controller: doc, nodeID: editor.nodeID)
            }
        }
        .alert("Something Went Wrong", isPresented: Binding(
            get: { library.lastError != nil },
            set: { if !$0 { library.lastError = nil } }
        )) {
            Button("OK") { library.lastError = nil }
        } message: {
            Text(library.lastError ?? "")
        }
    }

    private func focusBreadcrumbBar(focusID: UUID) -> some View {
        let trail: [(UUID, String)] = {
            var items: [(UUID, String)] = []
            var cur: UUID? = focusID
            var visited = Set<UUID>()
            while let cid = cur, !visited.contains(cid), let n = doc.map.nodes[cid] {
                visited.insert(cid)
                items.append((cid, n.title))
                cur = n.parentID
            }
            return items.reversed()
        }()
        return HStack(spacing: 6) {
            Image(systemName: "scope").foregroundStyle(.indigo)
            Text("Focus:")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(trail.enumerated()), id: \.element.0) { idx, pair in
                if idx > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
                Button(pair.1) {
                    doc.focusBranch(pair.0)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: idx == trail.count - 1 ? .bold : .regular))
                .foregroundStyle(idx == trail.count - 1 ? .primary : Color.accentColor)
                .lineLimit(1)
            }
            Spacer()
            Button("Exit Focus") {
                doc.exitBranchFocus()
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.indigo.opacity(0.12))
    }

    private func modeBanner(icon: String, text: String, color: Color, onCancel: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            Text(text).font(.system(size: 12, weight: .medium))
            Spacer()
            Button("Cancel", action: onCancel)
                .font(.system(size: 11, weight: .semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(color.opacity(0.14))
        .foregroundStyle(color)
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            Picker("Sidebar", selection: Bindable(doc).sidebarMode) {
                ForEach(SidebarMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Divider()

            if doc.sidebarMode == .index {
                MapIndexSidebarView(controller: doc)
            } else {
                mapsSidebarContent
            }
        }
    }

    private var mapsSidebarContent: some View {
        VStack(spacing: 0) {
            if library.entries.isEmpty {
                ContentUnavailableView {
                    Label("No Mind Maps", systemImage: "point.3.connected.trianglepath.dotted")
                } description: {
                    Text("Create your first map to get started.")
                } actions: {
                    Button("New Map") {
                        library.createNewMap()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(selection: Binding(
                    get: { library.activeURL },
                    set: { url in
                        if let url, url.standardizedFileURL != library.activeURL?.standardizedFileURL {
                            library.openMap(at: url)
                        }
                    }
                )) {
                    Section("Mind Maps") {
                        ForEach(library.entries) { entry in
                            HStack(spacing: 8) {
                                Image(systemName: entry.meta.layout.symbolName)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 20)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.meta.title)
                                        .font(.system(size: 13, weight: .medium))
                                        .lineLimit(1)
                                    HStack(spacing: 6) {
                                        Text("\(entry.meta.nodeCount) \(entry.meta.nodeCount == 1 ? "topic" : "topics")")
                                        Text("·")
                                        Text(entry.meta.modifiedAt, style: .relative)
                                    }
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                }
                            }
                            .padding(.vertical, 2)
                            .tag(entry.url)
                            .contextMenu {
                                Button("Rename…") {
                                    renamingEntry = entry
                                    renameDraft = entry.meta.title
                                    showRenameSheet = true
                                }
                                Button("Duplicate") { library.duplicateMap(entry) }
                                Button("Reveal in Finder") { library.revealInFinder(entry) }
                                Divider()
                                Button("Move to Trash", role: .destructive) { library.deleteMap(entry) }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }

            Divider()

            VStack(spacing: 4) {
                Button { library.openExternalMapPanel() } label: {
                    HStack {
                        Image(systemName: "folder")
                        Text("Open .pilotmap…")
                        Spacer()
                    }
                    .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)

                Button { library.chooseLibraryFolder() } label: {
                    HStack {
                        Image(systemName: "externaldrive")
                        Text("Library: \(library.libraryURL.lastPathComponent)")
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .help(library.libraryURL.path)
            }
            .padding(.top, 6)
            .background(.bar)
        }
    }

    // MARK: - Workspace

    @ViewBuilder
    private var workspace: some View {
        switch doc.viewMode {
        case .map:
            canvasWithMiniMap
        case .outline:
            OutlineView(controller: doc)
        case .gantt:
            GanttChartView(controller: doc)
        case .split:
            HSplitView {
                OutlineView(controller: doc)
                    .frame(minWidth: 200, idealWidth: 250, maxWidth: 380)
                canvasWithMiniMap
                    .frame(minWidth: 360)
            }
        case .iconView:
            IconBoardView(controller: doc)
        case .tagView:
            TagBoardView(controller: doc)
        }
    }

    private var canvasWithMiniMap: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack(alignment: .topLeading) {
                MindMapCanvasView(controller: doc)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if let editID = doc.editingNodeID,
                   let nl = doc.latestLayout.nodes[editID] {
                    InlineTopicEditorOverlay(controller: doc, nodeID: editID, nodeLayout: nl)
                        .id(editID)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if doc.showMiniMap {
                MiniMapView(controller: doc)
                    .padding(14)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: doc.showMiniMap)
    }

    // MARK: - Status Bar

    private var statusBar: some View {
        HStack(spacing: 12) {
            if case .error = doc.saveStatus {
                Button {
                    doc.forceSave()
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(saveDotColor)
                            .frame(width: 7, height: 7)
                        Text("\(doc.saveStatus.label) — Retry")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.red)
                    }
                }
                .buttonStyle(.plain)
                .help("Click to retry saving this map")
            } else {
                HStack(spacing: 5) {
                    Circle()
                        .fill(saveDotColor)
                        .frame(width: 7, height: 7)
                    Text(doc.saveStatus.label)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            Divider().frame(height: 12)

            Text("\(doc.map.nodes.count) \(doc.map.nodes.count == 1 ? "topic" : "topics")")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)

            if doc.selectedIDs.count > 1 {
                Text("· \(doc.selectedIDs.count) selected")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.accentColor)
            }

            Spacer()

            Text("Tab: Child · Return: Sibling · Wheel: Zoom · L+R Drag: Pan")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer()

            if doc.viewMode == .map || doc.viewMode == .split {
                HStack(spacing: 4) {
                    Button { doc.zoomOut() } label: {
                        Image(systemName: "minus").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zoom Out")
                    .help("Zoom Out (⌘-)")

                    Button { doc.resetZoom() } label: {
                        Text("\(Int((doc.zoomScale * 100).rounded()))%")
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .frame(minWidth: 38)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Reset Zoom to 100 percent")
                    .help("Reset Zoom to 100% (⌘0)")

                    Button { doc.zoomIn() } label: {
                        Image(systemName: "plus").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Zoom In")
                    .help("Zoom In (⌘+)")
                }
            }

            Divider().frame(height: 12)

            Text("v\(appVersion)")
                .font(.system(size: 10.5).monospacedDigit())
                .foregroundStyle(.tertiary)
                .help("PilotMap \(appVersion) (\(appBuild))")
        }
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(.bar)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.8.1"
    }

    private var appBuild: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "17"
    }

    private var saveDotColor: Color {
        switch doc.saveStatus {
        case .saved: return .green
        case .unsaved, .saving: return .orange
        case .error: return .red
        }
    }

    private var renameSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Rename Mind Map").font(.headline)
            TextField("Map title", text: $renameDraft)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .focused($renameFocused)
                .onSubmit { commitRename() }
            HStack {
                Spacer()
                Button("Cancel") { showRenameSheet = false }
                    .keyboardShortcut(.cancelAction)
                Button("Rename") { commitRename() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .onAppear { renameFocused = true }
    }

    private func commitRename() {
        if let entry = renamingEntry {
            library.renameMap(entry, to: renameDraft)
        }
        showRenameSheet = false
        renamingEntry = nil
    }
}
