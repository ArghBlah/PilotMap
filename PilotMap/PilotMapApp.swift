import SwiftUI
import AppKit
import PilotMapCore

final class PilotMapAppDelegate: NSObject, NSApplicationDelegate {
    weak var library: LibraryManager?
    private var pendingURLs: [URL] = []
    private var lastHandledURL: (url: URL, at: Date)?

    @MainActor
    func attach(library: LibraryManager) {
        self.library = library
        if !pendingURLs.isEmpty {
            let queued = pendingURLs
            pendingURLs.removeAll()
            for url in queued {
                handleIncoming(url: url)
            }
        }
    }

    @MainActor
    func handleIncoming(url: URL) {
        if let last = lastHandledURL,
           last.url == url,
           Date().timeIntervalSince(last.at) < 0.5 {
            return
        }
        guard let library else {
            pendingURLs.append(url)
            return
        }
        lastHandledURL = (url, Date())
        if url.scheme?.lowercased() == "pilotmap" {
            library.handleDeepLink(url)
        } else if url.pathExtension.lowercased() == MapPackageStore.fileExtension {
            library.openMap(at: url)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor [weak self] in
            for url in urls {
                self?.handleIncoming(url: url)
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            NSApp.setActivationPolicy(.regular)
            applyDockIcon()
        }
    }

    @MainActor
    private func applyDockIcon() {
        guard let source = NSImage(named: "DockIcon") ?? NSImage(named: "AppIcon") else { return }
        let canvasSize = NSSize(width: 512, height: 512)
        let rendered = NSImage(size: canvasSize)
        rendered.lockFocus()
        defer { rendered.unlockFocus() }

        let iconRect = NSRect(x: 50, y: 50, width: 412, height: 412)
        let squirclePath = NSBezierPath(roundedRect: iconRect, xRadius: 92, yRadius: 92)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        shadow.set()
        NSColor.black.setFill()
        squirclePath.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        squirclePath.addClip()
        source.draw(
            in: iconRect,
            from: NSRect(origin: .zero, size: source.size),
            operation: .sourceOver,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()

        NSApp.applicationIconImage = rendered
        NSApp.dockTile.display()
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            library?.document.flushSaveNow()
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            library?.document.flushSaveNow()
        }
    }
}

@main
struct PilotMapApp: App {
    @NSApplicationDelegateAdaptor(PilotMapAppDelegate.self) private var appDelegate
    @State private var library = LibraryManager()

    private var doc: MapDocumentController { library.document }

    private var isEditingText: Bool {
        doc.editingNodeID != nil || (NSApp.keyWindow?.firstResponder is NSTextView)
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView(library: library)
                .frame(minWidth: 880, minHeight: 540)
                .onAppear { appDelegate.attach(library: library) }
                .onOpenURL { url in
                    appDelegate.handleIncoming(url: url)
                }
        }
        .defaultSize(width: 1320, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Mind Map") { library.createNewMap() }
                    .keyboardShortcut("n", modifiers: .command)
                Button("New from Template…") { doc.showTemplatePicker = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Button("Open .pilotmap…") { library.openExternalMapPanel() }
                    .keyboardShortcut("o", modifiers: .command)
                Divider()
                Button("Save Now") { doc.forceSave() }
                    .keyboardShortcut("s", modifiers: .command)
                Divider()
                Menu("Export") {
                    Button("Export as PDF…") { doc.exportPDFPanel() }
                        .keyboardShortcut("e", modifiers: [.command, .shift])
                    Button("Export as High-Res PNG…") { doc.exportPNGPanel() }
                    Button("Export as SVG…") { doc.exportSVGPanel() }
                    Divider()
                    Button("Export as Markdown (.md)…") { doc.exportMarkdownPanel() }
                    Button("Export as Plain Text (.txt)…") { doc.exportPlainTextPanel() }
                    Button("Export as OPML Outline (.opml)…") { doc.exportOPMLPanel() }
                    Divider()
                    Button("Export as Microsoft Word (.docx)…") { doc.exportDocxPanel() }
                    Button("Export as PowerPoint (.pptx)…") { doc.exportPptxPanel() }
                    Button("Export as Interactive HTML5 (.html)…") { doc.exportHTML5Panel() }
                    Divider()
                    Button("Private / Sanitized Share Export…") { doc.showSanitizedExportSheet = true }
                        .keyboardShortcut("e", modifiers: [.command, .option])
                }
                Divider()
                Button("Dropbox Sync & Backups…") { library.showSyncSheet = true }
                    .keyboardShortcut("s", modifiers: [.command, .option])
                Button("Sync Now") {
                    Task { await library.syncWithDropboxNow() }
                }
                .keyboardShortcut("s", modifiers: [.command, .option, .shift])
                .disabled(!DropboxSyncEngine.shared.isConnected || DropboxSyncEngine.shared.isSyncing)
                Divider()
                Button("Reveal Library in Finder") { library.revealLibraryInFinder() }
            }

            CommandGroup(replacing: .undoRedo) {
                Button(doc.undoLabel) { doc.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!doc.canUndo)
                Button(doc.redoLabel) { doc.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!doc.canRedo)
            }

            CommandGroup(replacing: .pasteboard) {
                Button("Copy") {
                    if isEditingText { NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil) }
                    else { doc.copySelectedToPasteboard() }
                }
                .keyboardShortcut("c", modifiers: .command)

                Button("Paste") {
                    if isEditingText { NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil) }
                    else { doc.pasteFromPasteboard() }
                }
                .keyboardShortcut("v", modifiers: .command)

                Button("Duplicate Topic") {
                    if !isEditingText { doc.duplicateSelected() }
                }
                .keyboardShortcut("d", modifiers: .command)

                Divider()

                Button("Copy Style (Format Painter)") { doc.copyStyleFromSelected() }
                    .keyboardShortcut("c", modifiers: [.command, .option])
                Button("Paste Style") { doc.pasteStyleToSelected() }
                    .keyboardShortcut("v", modifiers: [.command, .option])
                    .disabled(doc.formatPainterStyle == nil)

                Divider()

                Button("Find in This Map…") {
                    doc.searchCurrentMapOnly = true
                    doc.showGlobalSearch = true
                }
                .keyboardShortcut("f", modifiers: .command)

                Button("Search All Maps…") {
                    doc.searchCurrentMapOnly = false
                    doc.showGlobalSearch = true
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Divider()

                Button("Select All Topics") {
                    if isEditingText { NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil) }
                    else { doc.selectAll() }
                }
                .keyboardShortcut("a", modifiers: .command)
            }

            CommandMenu("Topic") {
                Button("Add Subtopic") { doc.addChild(beginEdit: true) }
                Button("Add Sibling") { doc.addSibling(beginEdit: true) }
                Button("Edit Title") { doc.beginEditing() }
                Divider()
                Button("Toggle Boundary") { doc.toggleBoundaryOnSelected() }
                Button("Add Callout") { doc.addCalloutOnSelected() }
                Button("Add Summary Bracket") { doc.addSummaryBracketOnSelected() }
                Button("Add Floating Topic") { doc.addFloatingTopic(at: Point2D(x: 240, y: -160), beginEdit: true) }
                Button("Quick Capture…") { library.showQuickCaptureSheet = true }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                Button("Connect Relationship…") { doc.beginConnectingRelationship() }
                Divider()
                Button("Focus on Branch") { doc.focusOnSelectedBranch() }
                    .keyboardShortcut("d", modifiers: [.command, .shift])
                Button("Split Topic") { doc.splitSelectedTopic() }
                Button("Merge Selected Topics") { doc.mergeSelectedTopics() }
                    .disabled(doc.selectedIDs.count < 2)
                Button("Balance Map") { doc.balanceMap() }
                Divider()
                Button("Toggle Task / Done") {
                    if let id = doc.primarySelectedID { doc.toggleTaskDone(for: id) }
                }
                Button("Properties & Formulas…") {
                    doc.showInspector = true
                    doc.inspectorTab = .data
                }
                .keyboardShortcut("p", modifiers: [.command, .option])
                Button("SmartRules…") {
                    doc.showSmartRulesSheet = true
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Resources & Budget…") {
                    doc.showProjectResourcesSheet = true
                }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                Button("Auto-Schedule Dependencies") {
                    doc.autoScheduleTasks()
                }
                Button(doc.map.projectSettings.highlightCriticalPath ? "Hide Critical Path" : "Highlight Critical Path") {
                    doc.toggleCriticalPathHighlight()
                }
                Button("Embed Image…") { doc.attachImagePanel() }
                Divider()
                Button("Collapse / Expand Branch") { doc.toggleCollapse() }
                    .keyboardShortcut("/", modifiers: .command)
                Button("Expand All Branches") { doc.expandAll() }
                Button("Collapse Level 1 Branches") { doc.collapseLevel1() }
                Divider()
                Button("Delete Selected") {
                    if !isEditingText { doc.deleteSelected() }
                }
            }

            CommandMenu("Layout") {
                ForEach(MapLayoutKind.allCases) { kind in
                    Button(kind.displayName) { doc.setLayout(kind) }
                }
                Divider()
                Button("Themes & Theme Editor…") { doc.showThemeEditor = true }
            }

            CommandMenu("View") {
                Picker("Mode", selection: Binding(
                    get: { doc.viewMode },
                    set: { doc.viewMode = $0 }
                )) {
                    ForEach(WorkspaceViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                Divider()
                Button("Zoom In") { doc.zoomIn() }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out") { doc.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Actual Size (100%)") { doc.resetZoom() }
                    .keyboardShortcut("0", modifiers: .command)
                Button("Fit to Window") { doc.requestFitToWindow() }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Center Selection") { doc.requestCenterOnSelection() }
                    .keyboardShortcut("2", modifiers: .command)
                Divider()
                Button(doc.showMiniMap ? "Hide Mini-Map" : "Show Mini-Map") { doc.showMiniMap.toggle() }
                Button(doc.showInspector ? "Hide Inspector" : "Show Inspector") { doc.showInspector.toggle() }
                    .keyboardShortcut("i", modifiers: [.command, .option])
                Button(doc.sidebarMode == .index ? "Show Maps Sidebar" : "Show Map Index Sidebar") {
                    doc.sidebarMode = (doc.sidebarMode == .index) ? .maps : .index
                }
                .keyboardShortcut("m", modifiers: [.command, .option])
                Button("Gantt Chart View") {
                    doc.viewMode = .gantt
                }
                .keyboardShortcut("g", modifiers: [.command, .option])
                Divider()
                Button("Power Filter…") { doc.showFilterPopover = true }
                    .keyboardShortcut("f", modifiers: [.command, .option])
                Button("Clear Power Filter") { doc.clearFilter() }
                    .disabled(!doc.filterResult.isActive)
            }
        }

        MenuBarExtra("PilotMap", systemImage: "point.3.connected.trianglepath.dotted") {
            QuickCapturePopoverView(library: library, isSheet: false)
        }
        .menuBarExtraStyle(.window)
    }
}
