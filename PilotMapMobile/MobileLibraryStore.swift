import Foundation
import SwiftUI
import UIKit
import Observation
import PilotMapCore

struct MobilePendingEmail: Identifiable, Equatable {
    let id = UUID()
    let emailRef: EmbeddedEmailRef
    let packageURL: URL
}

struct MobilePendingFile: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let title: String
}

struct MobileTodoEntry: Identifiable, Equatable {
    let id: UUID
    let mapID: UUID
    let mapURL: URL
    let mapTitle: String
    let nodeID: UUID
    let title: String
    let isDone: Bool
    let dueDate: Date?
    let priority: Int?
    let isMilestone: Bool
}

@MainActor
@Observable
final class MobileLibraryStore {
    let libraryURL: URL
    var entries: [LibraryMapEntry] = []
    var activeURL: URL?
    var activeMap: MindMapData?
    var selectedNodeID: UUID?
    var showSyncSheet: Bool = false
    var lastError: String?
    var lastToast: String?
    var pendingDeepLinkMapID: UUID?
    var isEditingTopic: Bool = false
    var undoHistory = UndoHistory<MindMapData>(maxSteps: 60)
    private var deferredReloadAfterSync: Bool = false

    var canUndo: Bool { undoHistory.canUndo }
    var undoLabel: String { undoHistory.undoActionName.map { "Undo \($0)" } ?? "Undo" }

    init() {
        self.libraryURL = MapPackageStore.sharedLibraryURL()
        bootstrap()
        DropboxSyncEngine.shared.bind(
            libraryURL: libraryURL,
            activeMapID: { [weak self] in self?.activeMap?.id },
            onLibraryChanged: { [weak self] in self?.reloadAfterSync() }
        )
    }

    func bootstrap() {
        _ = MapPackageStore.ingestPendingShareCaptures(in: libraryURL)
        refresh()
        if entries.isEmpty {
            let sample = MindMapData.welcomeSample()
            _ = try? MapPackageStore.createNewMap(named: "Welcome to PilotMap", in: libraryURL, initialData: sample)
            refresh()
        }
    }

    func handleBecomeActive() {
        let modified = MapPackageStore.ingestPendingShareCaptures(in: libraryURL)
        if !modified.isEmpty {
            refresh()
            if let activeID = activeMap?.id, modified.contains(activeID), let url = activeURL,
               let reloaded = try? MapPackageStore.load(from: url) {
                activeMap = reloaded
            }
            lastToast = "Added \(modified.count == 1 ? "shared item" : "shared items") to your maps"
            DropboxSyncEngine.shared.scheduleSyncSoon(delay: 2)
        }
        if DropboxSyncEngine.shared.isEnabled && DropboxSyncEngine.shared.isConnected {
            Task { await syncNow() }
        }
    }

    func handleEnterBackground() {
        saveActiveMap()
        guard DropboxSyncEngine.shared.isEnabled && DropboxSyncEngine.shared.isConnected else { return }
        final class BackgroundTaskBox: @unchecked Sendable {
            var id: UIBackgroundTaskIdentifier = .invalid
        }
        let box = BackgroundTaskBox()
        box.id = UIApplication.shared.beginBackgroundTask(withName: "PilotMapSync") {
            Task { @MainActor in
                if box.id != .invalid {
                    UIApplication.shared.endBackgroundTask(box.id)
                    box.id = .invalid
                }
            }
        }
        Task { [weak self] in
            defer {
                if box.id != .invalid {
                    UIApplication.shared.endBackgroundTask(box.id)
                    box.id = .invalid
                }
            }
            await self?.syncNow()
        }
    }

    func refresh() {
        entries = MapPackageStore.listMaps(in: libraryURL)
    }

    func reloadAfterSync() {
        let prevID = activeMap?.id
        refresh()
        if isEditingTopic {
            deferredReloadAfterSync = true
            return
        }
        if let prevID, let entry = entries.first(where: { $0.meta.id == prevID }),
           let reloaded = try? MapPackageStore.load(from: entry.url) {
            activeURL = entry.url
            activeMap = reloaded
        }
    }

    func finishEditingTopic() {
        isEditingTopic = false
        if deferredReloadAfterSync {
            deferredReloadAfterSync = false
            reloadAfterSync()
        }
    }

    func syncNow() async {
        saveActiveMap()
        await DropboxSyncEngine.shared.syncNow(
            libraryURL: libraryURL,
            activeMapID: activeMap?.id,
            onLibraryChanged: { [weak self] in
                self?.reloadAfterSync()
            }
        )
    }

    func openMap(_ entry: LibraryMapEntry, selectTopicID: UUID? = nil) {
        saveActiveMap()
        do {
            let loaded = try MapPackageStore.load(from: entry.url)
            activeURL = entry.url
            activeMap = loaded
            selectedNodeID = selectTopicID ?? loaded.rootID
            undoHistory.clear()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func createMap(title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let (url, map) = try MapPackageStore.createNewMap(named: trimmed, in: libraryURL)
            refresh()
            activeURL = url
            activeMap = map
            selectedNodeID = map.rootID
            undoHistory.clear()
            DropboxSyncEngine.shared.scheduleSyncSoon(delay: 5)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func deleteMap(_ entry: LibraryMapEntry) {
        do {
            try FileManager.default.removeItem(at: entry.url)
            DropboxSyncEngine.shared.markMapDeleted(mapID: entry.meta.id, in: libraryURL)
            if activeURL?.standardizedFileURL == entry.url.standardizedFileURL {
                activeURL = nil
                activeMap = nil
                selectedNodeID = nil
            }
            refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func mutateActiveMap(label: String = "Edit", _ block: (inout MindMapData) -> Void) {
        guard var map = activeMap else { return }
        let before = map
        block(&map)
        guard map != before else { return }
        undoHistory.record(previousState: before, label: label)
        map.modifiedAt = Date()
        map.syncRevision = (map.syncRevision ?? 0) + 1
        map.lastEditedByDeviceID = DropboxSyncEngine.deviceID
        map.lastEditedByDeviceName = DropboxSyncEngine.deviceName
        activeMap = map
        saveActiveMap()
        DropboxSyncEngine.shared.scheduleSyncSoon(delay: 10)
    }

    func undo() {
        guard let current = activeMap,
              let result = undoHistory.undo(current: current) else { return }
        var restored = result.state
        restored.modifiedAt = Date()
        restored.syncRevision = (current.syncRevision ?? 0) + 1
        restored.lastEditedByDeviceID = DropboxSyncEngine.deviceID
        restored.lastEditedByDeviceName = DropboxSyncEngine.deviceName
        activeMap = restored
        if let sel = selectedNodeID, restored.nodes[sel] == nil {
            selectedNodeID = restored.rootID
        }
        saveActiveMap()
        DropboxSyncEngine.shared.scheduleSyncSoon(delay: 10)
    }

    func saveActiveMap() {
        guard let map = activeMap, let url = activeURL else { return }
        do {
            try MapPackageStore.save(map, to: url)
            let meta = MapPackageMeta(from: map)
            if let idx = entries.firstIndex(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
                entries[idx].meta = meta
            }
            entries.sort { $0.meta.modifiedAt > $1.meta.modifiedAt }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func restoreBackup(_ backup: MapPackageStore.MapSnapshotBackup) {
        guard let url = activeURL else { return }
        do {
            let restored = try MapPackageStore.restoreSnapshotBackup(backup, into: url)
            activeMap = restored
            undoHistory.clear()
            refresh()
            lastToast = "Snapshot restored"
            DropboxSyncEngine.shared.scheduleSyncSoon(delay: 5)
        } catch {
            lastError = error.localizedDescription
        }
    }

    func loadAllTodos() async -> [MobileTodoEntry] {
        let entriesSnapshot = entries
        let activeURLStd = activeURL?.standardizedFileURL
        let activeMapSnapshot = activeMap
        return await Task.detached(priority: .userInitiated) {
            var result: [MobileTodoEntry] = []
            for entry in entriesSnapshot {
                let loaded: MindMapData?
                if entry.url.standardizedFileURL == activeURLStd {
                    loaded = activeMapSnapshot
                } else {
                    loaded = try? MapPackageStore.load(from: entry.url)
                }
                guard let map = loaded else { continue }
                for node in map.nodes.values {
                    guard let task = node.task else { continue }
                    result.append(MobileTodoEntry(
                        id: node.id,
                        mapID: map.id,
                        mapURL: entry.url,
                        mapTitle: map.title,
                        nodeID: node.id,
                        title: node.title,
                        isDone: task.isDone,
                        dueDate: task.dueDate,
                        priority: task.priority,
                        isMilestone: task.isMilestone
                    ))
                }
            }
            return result.sorted {
                if $0.isDone != $1.isDone { return !$0.isDone }
                switch ($0.dueDate, $1.dueDate) {
                case (let a?, let b?): return a < b
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return $0.title < $1.title
                }
            }
        }.value
    }

    func allTodos() -> [MobileTodoEntry] {
        var result: [MobileTodoEntry] = []
        for entry in entries {
            let loaded: MindMapData?
            if entry.url.standardizedFileURL == activeURL?.standardizedFileURL {
                loaded = activeMap
            } else {
                loaded = try? MapPackageStore.load(from: entry.url)
            }
            guard let map = loaded else { continue }
            for node in map.nodes.values {
                guard let task = node.task else { continue }
                result.append(MobileTodoEntry(
                    id: node.id,
                    mapID: map.id,
                    mapURL: entry.url,
                    mapTitle: map.title,
                    nodeID: node.id,
                    title: node.title,
                    isDone: task.isDone,
                    dueDate: task.dueDate,
                    priority: task.priority,
                    isMilestone: task.isMilestone
                ))
            }
        }
        return result.sorted {
            if $0.isDone != $1.isDone { return !$0.isDone }
            switch ($0.dueDate, $1.dueDate) {
            case (let a?, let b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return $0.title < $1.title
            }
        }
    }

    func toggleTodo(_ item: MobileTodoEntry) {
        if item.mapURL.standardizedFileURL == activeURL?.standardizedFileURL {
            mutateActiveMap { map in
                if var node = map.nodes[item.nodeID], var task = node.task {
                    task.isDone.toggle()
                    task.progress = task.isDone ? 100 : 0
                    node.task = task
                    map.nodes[item.nodeID] = node
                }
            }
            return
        }
        guard var map = try? MapPackageStore.load(from: item.mapURL),
              var node = map.nodes[item.nodeID],
              var task = node.task else { return }
        task.isDone.toggle()
        task.progress = task.isDone ? 100 : 0
        node.task = task
        map.nodes[item.nodeID] = node
        map.modifiedAt = Date()
        map.syncRevision = (map.syncRevision ?? 0) + 1
        map.lastEditedByDeviceID = DropboxSyncEngine.deviceID
        map.lastEditedByDeviceName = DropboxSyncEngine.deviceName
        try? MapPackageStore.save(map, to: item.mapURL)
        refresh()
        DropboxSyncEngine.shared.scheduleSyncSoon(delay: 5)
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "pilotmap",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = comps.queryItems ?? []
        let mapID = items.first(where: { $0.name == "map" })?.value.flatMap(UUID.init(uuidString:))
        let topicID = items.first(where: { $0.name == "topic" })?.value.flatMap(UUID.init(uuidString:))
        if let mapID, let entry = entries.first(where: { $0.meta.id == mapID }) {
            openMap(entry, selectTopicID: topicID)
            pendingDeepLinkMapID = entry.meta.id
        }
    }

    func resolvedAttachmentURL(_ att: TopicAttachment, in packageURL: URL) -> URL? {
        if let rel = att.relativePath {
            let url = MapPackageStore.resolveEmbeddedFile(relativePath: rel, in: packageURL)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        if let previewRel = att.cachedPreviewRelativePath {
            let url = MapPackageStore.resolvePreviewSnapshot(relativePath: previewRel, in: packageURL)
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return nil
    }
}
