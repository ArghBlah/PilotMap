import SwiftUI
import PilotMapCore

enum MobileWorkspaceMode: String, CaseIterable, Identifiable {
    case map = "Map"
    case outline = "Outline"
    var id: String { rawValue }
}

struct MobileMapWorkspaceView: View {
    @Bindable var store: MobileLibraryStore
    @State private var mode: MobileWorkspaceMode = .map
    @State private var editingNodeID: UUID?
    @State private var fitRequestID: Int = 0
    @State private var showAddAlert = false
    @State private var newTopicTitle = ""

    var body: some View {
        Group {
            if let map = store.activeMap, let packageURL = store.activeURL {
                VStack(spacing: 0) {
                    Picker("View Mode", selection: $mode) {
                        ForEach(MobileWorkspaceMode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 8)

                    Divider()

                    switch mode {
                    case .map:
                        MobileCanvasView(
                            map: map,
                            selectedNodeID: $store.selectedNodeID,
                            fitRequestID: fitRequestID,
                            onEditTopic: { id in editingNodeID = id },
                            onToggleCollapse: { id in
                                store.mutateActiveMap { m in
                                    m.toggleCollapse([id])
                                }
                            }
                        )
                    case .outline:
                        MobileOutlineView(
                            map: map,
                            selectedNodeID: $store.selectedNodeID,
                            onEditTopic: { id in editingNodeID = id },
                            onToggleDone: { id in
                                store.mutateActiveMap { m in
                                    guard var node = m.nodes[id] else { return }
                                    var t = node.task ?? TaskInfo()
                                    t.isDone.toggle()
                                    t.progress = t.isDone ? 100 : 0
                                    node.task = t
                                    m.nodes[id] = node
                                }
                            },
                            onToggleCollapse: { id in
                                store.mutateActiveMap { m in
                                    m.toggleCollapse([id])
                                }
                            },
                            onAddChild: { parentID in
                                store.selectedNodeID = parentID
                                newTopicTitle = ""
                                showAddAlert = true
                            },
                            onDelete: { id in
                                store.mutateActiveMap { m in
                                    guard id != m.rootID else { return }
                                    m.deleteNodes([id])
                                }
                            }
                        )
                    }
                }
                .navigationTitle(map.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if mode == .map {
                            Button {
                                fitRequestID += 1
                            } label: {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                            }
                            .accessibilityLabel("Fit Map")
                        }
                        Button {
                            store.showSyncSheet = true
                        } label: {
                            Image(systemName: DropboxSyncEngine.shared.isConnected ? "checkmark.icloud" : "icloud")
                        }
                    }
                    ToolbarItemGroup(placement: .bottomBar) {
                        Button {
                            newTopicTitle = ""
                            showAddAlert = true
                        } label: {
                            Label("Add Subtopic", systemImage: "plus.circle")
                        }
                        Spacer()
                        Button {
                            editingNodeID = store.selectedNodeID ?? map.rootID
                        } label: {
                            Label("Edit Topic", systemImage: "pencil.circle")
                        }
                        Spacer()
                        if let sel = store.selectedNodeID, sel != map.rootID {
                            Button(role: .destructive) {
                                store.mutateActiveMap { m in
                                    m.deleteNodes([sel])
                                }
                                store.selectedNodeID = map.rootID
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .sheet(isPresented: Binding(
                    get: { editingNodeID != nil },
                    set: { if !$0 { editingNodeID = nil } }
                )) {
                    if let nodeID = editingNodeID {
                        MobileTopicDetailSheet(
                            store: store,
                            nodeID: nodeID,
                            packageURL: packageURL
                        )
                    }
                }
                .alert("New Subtopic", isPresented: $showAddAlert) {
                    TextField("Topic title", text: $newTopicTitle)
                    Button("Cancel", role: .cancel) { newTopicTitle = "" }
                    Button("Add") {
                        let parentID = store.selectedNodeID ?? map.rootID
                        let raw = newTopicTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        newTopicTitle = ""
                        guard !raw.isEmpty else { return }
                        store.mutateActiveMap { m in
                            let parsed = MindMapData.extractInlineTags(from: raw)
                            if let created = m.addChild(to: parentID, title: parsed.cleanTitle) {
                                for tag in parsed.tags {
                                    m.addTag(tag, to: [created])
                                }
                                store.selectedNodeID = created
                            }
                        }
                    }
                }
            } else {
                ContentUnavailableView("Select a Map", systemImage: "point.3.connected.trianglepath.dotted")
            }
        }
    }
}
