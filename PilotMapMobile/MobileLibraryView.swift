import SwiftUI
import PilotMapCore

struct MobileLibraryView: View {
    @Bindable var store: MobileLibraryStore
    @State private var searchText = ""
    @State private var selectedTab = 0
    @State private var showNewMapAlert = false
    @State private var newMapTitle = ""
    @State private var navPath = NavigationPath()
    @State private var todoItems: [MobileTodoEntry] = []
    @State private var mapPendingDelete: LibraryMapEntry?

    private var todoReloadKey: String {
        "\(selectedTab)|\(store.entries.count)|\(store.activeMap?.modifiedAt.timeIntervalSince1970 ?? 0)"
    }

    private var filteredEntries: [LibraryMapEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.entries }
        return store.entries.filter { $0.meta.title.lowercased().contains(q) }
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack(path: $navPath) {
                mapsList
                    .navigationDestination(for: UUID.self) { _ in
                        MobileMapWorkspaceView(store: store)
                    }
            }
            .tabItem { Label("Maps", systemImage: "point.3.connected.trianglepath.dotted") }
            .tag(0)

            NavigationStack {
                todosList
            }
            .tabItem { Label("To-Dos", systemImage: "checklist") }
            .tag(1)
        }
        .sheet(isPresented: $store.showSyncSheet) {
            MobileSyncSheet(store: store)
        }
        .alert("New Mind Map", isPresented: $showNewMapAlert) {
            TextField("Map title", text: $newMapTitle)
            Button("Cancel", role: .cancel) { newMapTitle = "" }
            Button("Create") {
                let title = newMapTitle
                newMapTitle = ""
                store.createMap(title: title)
                if let id = store.activeMap?.id {
                    navPath.append(id)
                }
            }
        }
        .alert("PilotMap", isPresented: Binding(
            get: { store.lastError != nil },
            set: { if !$0 { store.lastError = nil } }
        )) {
            Button("OK") { store.lastError = nil }
        } message: {
            Text(store.lastError ?? "")
        }
        .overlay(alignment: .bottom) {
            if let toast = store.lastToast {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .safeAreaPadding(.bottom, 12)
                    .padding(.bottom, 52)
                    .task(id: toast) {
                        try? await Task.sleep(for: .seconds(2.5))
                        if store.lastToast == toast { store.lastToast = nil }
                    }
            }
        }
        .onChange(of: store.pendingDeepLinkMapID) { _, mapID in
            guard let mapID else { return }
            selectedTab = 0
            navPath = NavigationPath()
            navPath.append(mapID)
            store.pendingDeepLinkMapID = nil
        }
        .task(id: todoReloadKey) {
            let loaded = await store.loadAllTodos()
            guard !Task.isCancelled else { return }
            todoItems = loaded
        }
        .confirmationDialog(
            "Delete Mind Map?",
            isPresented: Binding(
                get: { mapPendingDelete != nil },
                set: { if !$0 { mapPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let entry = mapPendingDelete {
                    store.deleteMap(entry)
                }
                mapPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                mapPendingDelete = nil
            }
        } message: {
            Text("This removes “\(mapPendingDelete?.meta.title ?? "this map")” from this iPhone and syncs the deletion to Dropbox.")
        }
    }

    private var mapsList: some View {
        List {
            if filteredEntries.isEmpty {
                ContentUnavailableView(
                    searchText.isEmpty ? "No Maps Yet" : "No Matching Maps",
                    systemImage: "point.3.connected.trianglepath.dotted",
                    description: Text(searchText.isEmpty ? "Tap + to create a map or connect Dropbox Sync." : "Try a different search.")
                )
            } else {
                ForEach(filteredEntries) { entry in
                    Button {
                        store.openMap(entry)
                        navPath.append(entry.meta.id)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: entry.meta.layout.symbolName)
                                .font(.title3)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 34, height: 34)
                                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.meta.title)
                                    .font(.headline)
                                    .foregroundStyle(.primary)
                                Text("\(entry.meta.nodeCount) \(entry.meta.nodeCount == 1 ? "topic" : "topics") · \(entry.meta.modifiedAt.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            mapPendingDelete = entry
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search maps")
        .refreshable {
            if DropboxSyncEngine.shared.isConnected {
                await store.syncNow()
            } else {
                store.refresh()
            }
        }
        .navigationTitle("PilotMap")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                syncToolbarButton
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newMapTitle = ""
                    showNewMapAlert = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("New Mind Map")
            }
        }
    }

    private var todosList: some View {
        let items = todoItems
        return List {
            if items.isEmpty {
                ContentUnavailableView(
                    "No To-Dos",
                    systemImage: "checklist",
                    description: Text("Tasks from your mind maps will appear here so you can check them off on the go.")
                )
            } else {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            store.toggleTodo(item)
                            Task {
                                let loaded = await store.loadAllTodos()
                                todoItems = loaded
                            }
                        } label: {
                            Image(systemName: item.isDone ? "checkmark.circle.fill" : (item.isMilestone ? "diamond" : "circle"))
                                .font(.title3)
                                .foregroundStyle(item.isDone ? Color.green : (item.isMilestone ? Color.orange : Color.secondary))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.isDone ? "Mark \(item.title) not done" : "Mark \(item.title) done")

                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .strikethrough(item.isDone)
                                .foregroundStyle(item.isDone ? .secondary : .primary)
                            HStack(spacing: 6) {
                                Text(item.mapTitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let due = item.dueDate {
                                    Text("· \(due.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption)
                                        .foregroundStyle(!item.isDone && due < Date() ? .red : .secondary)
                                }
                            }
                        }
                        Spacer()
                        Button {
                            if let entry = store.entries.first(where: { $0.meta.id == item.mapID }) {
                                store.openMap(entry, selectTopicID: item.nodeID)
                                selectedTab = 0
                                navPath = NavigationPath()
                                navPath.append(entry.meta.id)
                            }
                        } label: {
                            Image(systemName: "arrow.up.right.square")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(item.title) in \(item.mapTitle)")
                    }
                }
            }
        }
        .navigationTitle("To-Dos")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                syncToolbarButton
            }
            if let calURL = PilotPhoneDeepLink.calendarURL() {
                ToolbarItem(placement: .topBarTrailing) {
                    Link(destination: calURL) {
                        Label("Calendar", systemImage: "calendar")
                    }
                }
            }
        }
    }

    private var syncToolbarButton: some View {
        let sync = DropboxSyncEngine.shared
        return Button {
            store.showSyncSheet = true
        } label: {
            if sync.isSyncing {
                ProgressView()
            } else {
                Image(systemName: sync.lastError != nil
                    ? "exclamationmark.icloud"
                    : (sync.isConnected && sync.isEnabled ? "checkmark.icloud" : "icloud"))
                    .foregroundStyle(sync.lastError != nil ? Color.orange : (sync.isConnected ? Color.blue : Color.primary))
            }
        }
        .accessibilityLabel("Sync and Backups")
    }
}
