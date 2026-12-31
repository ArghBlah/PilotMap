import Foundation
import AppKit
import Observation
import PilotMapCore

struct IncomingEmailCapturePayload: Identifiable, Equatable {
    let id = UUID()
    let conversationKey: String
    let account: String
    let subject: String
    let fromName: String
    let fromAddress: String
    let messageIDHeader: String?
}

@MainActor
@Observable
final class LibraryManager {
    private static let libraryPathKey = "PilotMap.LibraryFolderPath"

    var libraryURL: URL
    var entries: [LibraryMapEntry] = []
    var activeURL: URL?
    var lastError: String?
    var pendingEmailCapture: IncomingEmailCapturePayload?
    var showQuickCaptureSheet: Bool = false
    var showSyncSheet: Bool = false

    let document = MapDocumentController()

    init() {
        if let saved = UserDefaults.standard.string(forKey: Self.libraryPathKey),
           !saved.isEmpty {
            self.libraryURL = URL(fileURLWithPath: saved, isDirectory: true)
        } else {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
            self.libraryURL = docs.appendingPathComponent("PilotMaps", isDirectory: true)
        }

        document.onMapSaved = { [weak self] url, meta in
            self?.updateEntryMeta(url: url, meta: meta)
        }
        document.onOpenMapAndTopic = { [weak self] mapID, topicID in
            self?.openMapAndSelectTopic(mapID: mapID, topicID: topicID)
        }
        document.onError = { [weak self] message in
            self?.lastError = message
        }

        bootstrap()
        DropboxSyncEngine.shared.bind(
            libraryURL: libraryURL,
            activeMapID: { [weak self] in self?.document.map.id },
            onLibraryChanged: { [weak self] in self?.reloadAfterSync() }
        )
        if DropboxSyncEngine.shared.isEnabled && DropboxSyncEngine.shared.isConnected {
            Task { [weak self] in
                await self?.syncWithDropboxNow()
            }
        }
    }

    func syncWithDropboxNow() async {
        document.flushSaveNow()
        await DropboxSyncEngine.shared.syncNow(
            libraryURL: libraryURL,
            activeMapID: document.map.id,
            onLibraryChanged: { [weak self] in
                self?.reloadAfterSync()
            }
        )
    }

    func reloadAfterSync() {
        let previousActiveID = document.map.id
        refresh()
        if let entry = entries.first(where: { $0.meta.id == previousActiveID }) {
            if let reloaded = try? MapPackageStore.load(from: entry.url) {
                activeURL = entry.url
                document.load(map: reloaded, from: entry.url)
            }
        } else if let first = entries.first {
            openMap(at: first.url)
        }
    }

    private func bootstrap() {
        do {
            try FileManager.default.createDirectory(at: libraryURL, withIntermediateDirectories: true)
        } catch {
            lastError = "Couldn't create PilotMaps folder: \(error.localizedDescription)"
        }
        refresh()
        if entries.isEmpty {
            do {
                let sample = MindMapData.welcomeSample()
                let (url, map) = try MapPackageStore.createNewMap(named: "Welcome to PilotMap", in: libraryURL, initialData: sample)
                refresh()
                activeURL = url
                document.load(map: map, from: url)
            } catch {
                lastError = "Couldn't create sample map: \(error.localizedDescription)"
            }
        } else if let first = entries.first {
            openMap(at: first.url)
        }
    }

    func refresh() {
        entries = MapPackageStore.listMaps(in: libraryURL)
    }

    private func updateEntryMeta(url: URL, meta: MapPackageMeta) {
        if let idx = entries.firstIndex(where: { $0.url.standardizedFileURL == url.standardizedFileURL }) {
            entries[idx].meta = meta
        } else {
            entries.insert(LibraryMapEntry(url: url, meta: meta), at: 0)
        }
        entries.sort { $0.meta.modifiedAt > $1.meta.modifiedAt }
        DropboxSyncEngine.shared.scheduleSyncSoon()
    }

    func createNewMap(title: String = "Untitled Map") {
        document.flushSaveNow()
        do {
            let (url, map) = try MapPackageStore.createNewMap(named: title, in: libraryURL)
            refresh()
            activeURL = url
            document.load(map: map, from: url)
            document.beginEditing(map.rootID)
        } catch {
            lastError = "Couldn't create map: \(error.localizedDescription)"
        }
    }

    func createMapFromTemplate(_ template: MapTemplate) {
        document.flushSaveNow()
        do {
            let initial = template.makeMap()
            let (url, map) = try MapPackageStore.createNewMap(named: template.title, in: libraryURL, initialData: initial)
            refresh()
            activeURL = url
            document.load(map: map, from: url)
            document.requestFitToWindow()
        } catch {
            lastError = "Couldn't create map from template: \(error.localizedDescription)"
        }
    }

    func openMap(at url: URL, selectTopicID: UUID? = nil) {
        document.flushSaveNow()
        do {
            let map = try MapPackageStore.load(from: url)
            activeURL = url
            document.load(map: map, from: url, selectTopicID: selectTopicID)
            if !entries.contains(where: { $0.url.standardizedFileURL == url.standardizedFileURL }),
               url.deletingLastPathComponent().standardizedFileURL == libraryURL.standardizedFileURL {
                refresh()
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func openMapAndSelectTopic(mapID: UUID, topicID: UUID) {
        if document.map.id == mapID {
            document.focusTopic(topicID)
            return
        }
        if let entry = entries.first(where: { $0.meta.id == mapID }) {
            openMap(at: entry.url, selectTopicID: topicID)
        } else {
            lastError = "Could not find the linked map in your library."
        }
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "pilotmap",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let items = comps.queryItems ?? []
        if comps.host?.lowercased() == "pair-bridge" {
            if let token = items.first(where: { $0.name == "token" })?.value {
                PilotMailBridgeClient.shared.receivePairedToken(token)
            }
            return
        }
        NSApp.activate()
        if let mainWin = NSApp.windows.first(where: { $0.canBecomeMain }) {
            mainWin.makeKeyAndOrderFront(nil)
        }
        if comps.host?.lowercased() == "capture-email" {
            if let bridgeToken = items.first(where: { $0.name == "bridgeToken" })?.value, !bridgeToken.isEmpty {
                PilotMailBridgeClient.shared.receivePairedToken(bridgeToken)
            }
            let key = items.first(where: { $0.name == "key" })?.value ?? ""
            let account = items.first(where: { $0.name == "account" })?.value ?? ""
            let subject = items.first(where: { $0.name == "subject" })?.value ?? "Email"
            let fromName = items.first(where: { $0.name == "fromName" })?.value ?? ""
            let fromAddress = items.first(where: { $0.name == "fromAddress" })?.value ?? ""
            let messageID = items.first(where: { $0.name == "messageID" })?.value
            pendingEmailCapture = IncomingEmailCapturePayload(
                conversationKey: key,
                account: account,
                subject: subject,
                fromName: fromName,
                fromAddress: fromAddress,
                messageIDHeader: messageID
            )
            return
        }
        let mapID = items.first(where: { $0.name == "map" })?.value.flatMap(UUID.init(uuidString:))
        let topicID = items.first(where: { $0.name == "topic" })?.value.flatMap(UUID.init(uuidString:))
        if let mapID, let topicID {
            openMapAndSelectTopic(mapID: mapID, topicID: topicID)
        } else if let mapID {
            if document.map.id == mapID {
                document.focusTopic(document.map.rootID)
            } else if let entry = entries.first(where: { $0.meta.id == mapID }) {
                openMap(at: entry.url)
            } else {
                lastError = "Could not find the linked map in your library."
            }
        } else if let topicID {
            document.focusTopic(topicID)
        }
    }

    func openExternalMapPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open PilotMap Document"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        if #available(macOS 11.0, *) {
            panel.allowedContentTypes = [.init(filenameExtension: MapPackageStore.fileExtension) ?? .package]
        }
        if panel.runModal() == .OK, let url = panel.url {
            openMap(at: url)
        }
    }

    func chooseLibraryFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose PilotMaps Library Folder"
        panel.prompt = "Use Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = libraryURL
        if panel.runModal() == .OK, let url = panel.url {
            document.flushSaveNow()
            libraryURL = url
            UserDefaults.standard.set(url.path, forKey: Self.libraryPathKey)
            refresh()
            if let first = entries.first {
                openMap(at: first.url)
            }
        }
    }

    func renameMap(_ entry: LibraryMapEntry, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if activeURL?.standardizedFileURL == entry.url.standardizedFileURL {
            document.flushSaveNow()
        }
        do {
            let newURL = try MapPackageStore.renameMap(at: entry.url, to: trimmed)
            let wasActive = activeURL?.standardizedFileURL == entry.url.standardizedFileURL
            refresh()
            if wasActive {
                activeURL = newURL
                document.packageURL = newURL
                document.map.title = trimmed
                if var root = document.map.nodes[document.map.rootID] {
                    root.title = trimmed
                    document.map.nodes[document.map.rootID] = root
                    document.layoutVersion &+= 1
                }
            }
        } catch {
            lastError = "Couldn't rename map: \(error.localizedDescription)"
        }
    }

    func duplicateMap(_ entry: LibraryMapEntry) {
        if activeURL?.standardizedFileURL == entry.url.standardizedFileURL {
            document.flushSaveNow()
        }
        do {
            let copyURL = try MapPackageStore.duplicateMap(at: entry.url)
            refresh()
            openMap(at: copyURL)
        } catch {
            lastError = "Couldn't duplicate map: \(error.localizedDescription)"
        }
    }

    func deleteMap(_ entry: LibraryMapEntry) {
        let wasActive = activeURL?.standardizedFileURL == entry.url.standardizedFileURL
        do {
            var trashed: NSURL?
            try FileManager.default.trashItem(at: entry.url, resultingItemURL: &trashed)
            DropboxSyncEngine.shared.markMapDeleted(mapID: entry.meta.id, in: libraryURL)
            refresh()
            if wasActive {
                if let next = entries.first {
                    openMap(at: next.url)
                } else {
                    createNewMap(title: "Central Topic")
                }
            }
        } catch {
            lastError = "Couldn't move map to Trash: \(error.localizedDescription)"
        }
    }

    func revealInFinder(_ entry: LibraryMapEntry) {
        NSWorkspace.shared.activateFileViewerSelecting([entry.url])
    }

    func revealLibraryInFinder() {
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: libraryURL.path)
    }

    @discardableResult
    func captureQuickNote(
        title: String,
        notes: String?,
        linkURL: String?,
        asTask: Bool,
        targetMapURL: URL,
        parentTopicID: UUID?
    ) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let parsed = MindMapData.extractInlineTags(from: trimmed)

        if targetMapURL.standardizedFileURL == activeURL?.standardizedFileURL {
            let doc = document
            let parentID = (parentTopicID.flatMap { doc.map.nodes[$0] != nil ? $0 : nil }) ?? doc.map.rootID
            guard let created = doc.addChild(to: parentID, beginEdit: false) else { return false }
            doc.commitEdit(created, newTitle: trimmed)
            if let notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                doc.updateNotes(for: created, markdown: notes)
            }
            if let linkURL, !linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let titleHint = URL(string: linkURL)?.host ?? "Link"
                doc.addWebLink(title: titleHint, urlString: linkURL, to: created)
            }
            if asTask {
                doc.updateTask(TaskInfo(isDone: false, progress: 0, syncWithPilotMail: true), on: [created])
            }
            return true
        }

        do {
            var map = try MapPackageStore.load(from: targetMapURL)
            let parentID = (parentTopicID.flatMap { map.nodes[$0] != nil ? $0 : nil }) ?? map.rootID
            guard let created = map.addChild(to: parentID, title: parsed.cleanTitle) else { return false }
            for tag in parsed.tags { map.addTag(tag, to: [created]) }
            if let notes, !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                map.setNotes(notes, on: created)
            }
            if let linkURL, !linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let host = URL(string: linkURL)?.host ?? "Link"
                map.addLink(TopicLink(title: host, urlString: linkURL, kind: .web), to: created)
            }
            if asTask {
                map.setTask(TaskInfo(isDone: false, progress: 0, syncWithPilotMail: true), on: [created])
            }
            try MapPackageStore.save(map, to: targetMapURL)
            updateEntryMeta(url: targetMapURL, meta: MapPackageMeta(from: map))
            return true
        } catch {
            lastError = "Couldn't capture note: \(error.localizedDescription)"
            return false
        }
    }
}
