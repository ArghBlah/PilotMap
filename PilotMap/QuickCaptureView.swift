import SwiftUI
import AppKit
import PilotMapCore

// MARK: - 8.8 Global Quick Capture / Menu Bar Clipper

enum QuickCaptureTopicLoader {
    static func loadTargetTopics(
        for url: URL?,
        activeURL: URL?,
        activeMap: MindMapData
    ) async -> [DropdownOption<UUID>] {
        guard let url else { return [] }
        let isCurrent = url.standardizedFileURL == activeURL?.standardizedFileURL
        let loadedMap: MindMapData?
        if isCurrent {
            loadedMap = activeMap
        } else {
            loadedMap = await Task.detached(priority: .userInitiated) {
                try? MapPackageStore.load(from: url)
            }.value
        }
        guard let map = loadedMap else { return [] }
        var list: [DropdownOption<UUID>] = []
        var visited = Set<UUID>()
        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let n = map.nodes[id], !n.isCallout, !n.isSummary else { return }
            visited.insert(id)
            let prefix = depth == 0 ? "" : String(repeating: "  ", count: min(depth, 4)) + "↳ "
            list.append(DropdownOption(id, title: prefix + n.title))
            for cid in n.childIDs { walk(cid, depth: depth + 1) }
        }
        walk(map.rootID, depth: 0)
        return list
    }
}

struct QuickCapturePopoverView: View {
    @Bindable var library: LibraryManager
    let isSheet: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var linkURL: String = ""
    @State private var asTask: Bool = false
    @State private var selectedMapURL: URL?
    @State private var selectedParentID: UUID?
    @State private var targetTopics: [DropdownOption<UUID>] = []
    @State private var statusMessage: String?

    private var activeMapURL: URL? {
        selectedMapURL ?? library.activeURL ?? library.entries.first?.url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .foregroundStyle(Color.accentColor)
                Text("Quick Capture")
                    .font(.headline)
                Spacer()
                Button("Paste") {
                    pasteFromClipboard()
                }
                .controlSize(.small)
                .buttonStyle(.bordered)
                .help("Fill from clipboard (URL or text)")
                if isSheet {
                    Button("Close") { dismiss() }
                        .controlSize(.small)
                }
            }

            TextField("Topic title (supports #tag / @person)", text: $title)
                .textFieldStyle(.roundedBorder)

            TextEditor(text: $notes)
                .font(.system(size: 12))
                .frame(height: 68)
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.8))

            TextField("Optional web link (https://…)", text: $linkURL)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)

            VStack(alignment: .leading, spacing: 6) {
                Text("Target Map").font(.caption2).foregroundStyle(.secondary)
                if !library.entries.isEmpty {
                    DropdownPicker(
                        selection: Binding(
                            get: { activeMapURL ?? library.entries[0].url },
                            set: { url in
                                selectedMapURL = url
                                selectedParentID = nil
                            }
                        ),
                        options: library.entries.map { DropdownOption($0.url, title: $0.meta.title) },
                        fullWidth: true
                    )
                }

                let topics = targetTopics
                if !topics.isEmpty {
                    Text("Add Under").font(.caption2).foregroundStyle(.secondary)
                    DropdownPicker(
                        selection: Binding(
                            get: { selectedParentID ?? topics[0].value },
                            set: { selectedParentID = $0 }
                        ),
                        options: topics,
                        fullWidth: true
                    )
                }
            }

            Toggle("Create as To-Do Task", isOn: $asTask)
                .controlSize(.small)

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.green)
            }

            HStack {
                Button("Open PilotMap") {
                    if !NSApp.windows.contains(where: { $0.canBecomeMain && $0.isVisible }) {
                        openWindow(id: "main")
                    }
                    NSApp.activate()
                    if let win = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        win.makeKeyAndOrderFront(nil)
                    }
                    if isSheet { dismiss() }
                }
                .controlSize(.small)
                Spacer()
                Button("Capture") {
                    performCapture()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || activeMapURL == nil)
            }

            if !isSheet {
                Divider()
                HStack {
                    Text("PilotMap v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.8.2")")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Button {
                        library.document.flushSaveNow()
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Label("Quit PilotMap", systemImage: "power")
                    }
                    .controlSize(.small)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Save your work and quit PilotMap completely")
                }
            }
        }
        .padding(14)
        .frame(width: 344)
        .onAppear {
            if selectedMapURL == nil {
                selectedMapURL = library.activeURL ?? library.entries.first?.url
            }
            if selectedParentID == nil {
                selectedParentID = library.document.primarySelectedID
            }
        }
        .task(id: activeMapURL) {
            let topics = await QuickCaptureTopicLoader.loadTargetTopics(
                for: activeMapURL,
                activeURL: library.activeURL,
                activeMap: library.document.map
            )
            guard !Task.isCancelled else { return }
            targetTopics = topics
            if let current = selectedParentID, topics.contains(where: { $0.value == current }) {
                return
            }
            if activeMapURL?.standardizedFileURL == library.activeURL?.standardizedFileURL,
               let primary = library.document.primarySelectedID,
               topics.contains(where: { $0.value == primary }) {
                selectedParentID = primary
            } else {
                selectedParentID = topics.first?.value
            }
        }
    }

    private func pasteFromClipboard() {
        guard let str = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty else { return }
        if str.lowercased().hasPrefix("http://") || str.lowercased().hasPrefix("https://") {
            linkURL = str
            if title.isEmpty {
                title = URL(string: str)?.host ?? "Saved Link"
            }
        } else {
            let lines = str.components(separatedBy: .newlines)
            if title.isEmpty, let first = lines.first {
                title = first
                if lines.count > 1 {
                    notes = lines.dropFirst().joined(separator: "\n")
                }
            } else {
                notes = notes.isEmpty ? str : "\(notes)\n\(str)"
            }
        }
    }

    private func performCapture() {
        guard let url = activeMapURL else { return }
        let ok = library.captureQuickNote(
            title: title,
            notes: notes.isEmpty ? nil : notes,
            linkURL: linkURL.isEmpty ? nil : linkURL,
            asTask: asTask,
            targetMapURL: url,
            parentTopicID: selectedParentID
        )
        if ok {
            title = ""
            notes = ""
            linkURL = ""
            statusMessage = "Captured to map!"
            if isSheet {
                dismiss()
            }
        }
    }
}

// MARK: - 8.7 Incoming Email Capture Sheet (from PilotMail "Send to PilotMap…")

struct IncomingEmailCaptureSheet: View {
    @Bindable var library: LibraryManager
    let payload: IncomingEmailCapturePayload
    @Environment(\.dismiss) private var dismiss

    @State private var selectedMapURL: URL?
    @State private var selectedParentID: UUID?
    @State private var targetTopics: [DropdownOption<UUID>] = []
    @State private var createNewSubtopic: Bool = true
    @State private var isWorking: Bool = false
    @State private var errorMessage: String?

    private var activeMapURL: URL? {
        selectedMapURL ?? library.activeURL ?? library.entries.first?.url
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "envelope.badge.person.crop")
                    .font(.title3)
                    .foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Send Email to Mind Map")
                        .font(.headline)
                    Text(payload.subject)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }

            if !payload.fromName.isEmpty || !payload.fromAddress.isEmpty {
                Text("From: \(payload.fromName.isEmpty ? payload.fromAddress : payload.fromName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Target Map").font(.caption).foregroundStyle(.secondary)
                if !library.entries.isEmpty {
                    DropdownPicker(
                        selection: Binding(
                            get: { activeMapURL ?? library.entries[0].url },
                            set: { url in selectedMapURL = url; selectedParentID = nil }
                        ),
                        options: library.entries.map { DropdownOption($0.url, title: $0.meta.title) },
                        fullWidth: true
                    )
                }

                let topics = targetTopics
                if !topics.isEmpty {
                    Text("Topic").font(.caption).foregroundStyle(.secondary)
                    DropdownPicker(
                        selection: Binding(
                            get: { selectedParentID ?? topics[0].value },
                            set: { selectedParentID = $0 }
                        ),
                        options: topics,
                        fullWidth: true
                    )
                }

                Toggle("Create a new subtopic titled with the email subject", isOn: $createNewSubtopic)
                    .controlSize(.small)
                    .padding(.top, 4)
            }

            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    Task { await attachEmail() }
                } label: {
                    if isWorking {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Add to Map", systemImage: "plus.circle.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isWorking || activeMapURL == nil)
            }
        }
        .padding(18)
        .frame(width: 440)
        .onAppear {
            selectedMapURL = library.activeURL ?? library.entries.first?.url
            selectedParentID = library.document.primarySelectedID
        }
        .task(id: activeMapURL) {
            let topics = await QuickCaptureTopicLoader.loadTargetTopics(
                for: activeMapURL,
                activeURL: library.activeURL,
                activeMap: library.document.map
            )
            guard !Task.isCancelled else { return }
            targetTopics = topics
            if let current = selectedParentID, topics.contains(where: { $0.value == current }) {
                return
            }
            if activeMapURL?.standardizedFileURL == library.activeURL?.standardizedFileURL,
               let primary = library.document.primarySelectedID,
               topics.contains(where: { $0.value == primary }) {
                selectedParentID = primary
            } else {
                selectedParentID = topics.first?.value
            }
        }
    }

    private func attachEmail() async {
        guard let url = activeMapURL else { return }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }

        if library.activeURL?.standardizedFileURL != url.standardizedFileURL {
            library.openMap(at: url)
        }
        let doc = library.document
        let baseTopicID = selectedParentID ?? doc.map.rootID
        let targetNodeID: UUID
        if createNewSubtopic, let created = doc.addChild(to: baseTopicID, beginEdit: false) {
            doc.commitEdit(created, newTitle: payload.subject)
            targetNodeID = created
        } else {
            targetNodeID = baseTopicID
        }

        // Try fetching the full offline snapshot from PilotMail bridge; fall back gracefully to header metadata
        let dto = PilotMailEmailSummaryDTO(
            key: payload.conversationKey,
            account: payload.account,
            threadID: payload.conversationKey,
            subject: payload.subject,
            fromName: payload.fromName,
            fromAddress: payload.fromAddress,
            snippet: "",
            date: Date(),
            unread: false,
            messageCount: 1,
            messageIDHeader: payload.messageIDHeader,
            folderHint: nil
        )
        await doc.embedEmailFromPilotMail(dto, to: targetNodeID)
        doc.focusTopic(targetNodeID)
        doc.showInspector = true
        doc.inspectorTab = .files
        dismiss()
    }
}
