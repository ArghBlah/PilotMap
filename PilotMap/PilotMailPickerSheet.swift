import SwiftUI
import PilotMapCore

struct PilotMailPickerSheet: View {
    @Bindable var controller: MapDocumentController
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable {
        case emails = "Emails"
        case folders = "Folders"
        case todos = "To-Dos"
        case calendar = "Calendar"
        var id: String { rawValue }
    }

    @State private var selectedTab: Tab
    @State private var bridge = PilotMailBridgeClient.shared

    init(controller: MapDocumentController, initialTab: Tab = .emails) {
        self.controller = controller
        self._selectedTab = State(initialValue: initialTab)
    }
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    @State private var emailQuery: String = ""
    @State private var emails: [PilotMailEmailSummaryDTO] = []
    @State private var folders: [PilotMailFolderDTO] = []
    @State private var todos: [PilotMailTodoDTO] = []
    @State private var events: [PilotMailCalEventDTO] = []
    @State private var calendarSearch: String = ""
    @State private var newTodoTitle: String = ""
    @State private var busyID: String?
    @State private var isCreatingTodo: Bool = false

    private var targetNodeID: UUID { controller.primarySelectedID ?? controller.map.rootID }
    private var targetNodeTitle: String { controller.map.nodes[targetNodeID]?.title ?? "Topic" }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "envelope.badge.person.crop")
                    .font(.system(size: 19))
                    .foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Attach from PilotMail").font(.headline)
                    Text("Target topic: \(targetNodeTitle)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                connectionPill
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            Picker("", selection: $selectedTab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            if !bridge.isConnected {
                offlineView
            } else {
                switch selectedTab {
                case .emails: emailsTab
                case .folders: foldersTab
                case .todos: todosTab
                case .calendar: calendarTab
                }
            }
        }
        .frame(minWidth: 560, idealWidth: 660, minHeight: 440, idealHeight: 540)
        .onAppear {
            if newTodoTitle.isEmpty {
                newTodoTitle = targetNodeTitle
            }
        }
        .task(id: selectedTab) {
            if !bridge.isConnected {
                let ok = await bridge.checkStatus()
                guard ok, !Task.isCancelled else { return }
            }
            await loadCurrentTab()
        }
    }

    private var connectionPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(bridge.isConnected ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(bridge.isConnected ? "Connected" : "Offline")
                .font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background((bridge.isConnected ? Color.green : Color.orange).opacity(0.14), in: Capsule())
    }

    private var offlineView: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.slash.circle")
                .font(.system(size: 36))
                .foregroundStyle(.orange)
            Text("PilotMail Isn't Connected")
                .font(.headline)
            Text("Open PilotMail (with the latest build) to browse emails, folders, to-dos, and calendar events directly inside PilotMap.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            HStack(spacing: 10) {
                Button("Launch PilotMail") {
                    bridge.launchPilotMail()
                }
                .buttonStyle(.borderedProminent)
                Button("Retry Connection") {
                    Task { await connectAndLoad() }
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    // MARK: - Emails Tab

    private var emailsTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Search emails (subject, sender, text)…", text: $emailQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await loadEmails() } }
                Button("Search") { Task { await loadEmails() } }
                    .controlSize(.small)
            }
            .padding(12)
            Divider()

            if isLoading {
                ProgressView("Loading emails…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.orange).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if emails.isEmpty {
                ContentUnavailableView("No emails found", systemImage: "envelope")
            } else {
                List(emails) { em in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(em.subject.isEmpty ? "(No Subject)" : em.subject)
                                    .font(.system(size: 12.5, weight: em.unread ? .bold : .semibold))
                                    .lineLimit(1)
                                if em.messageCount > 1 {
                                    Text("\(em.messageCount)")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .background(Color.primary.opacity(0.08), in: Capsule())
                                }
                            }
                            Text("\(em.fromName) · \(em.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            if !em.snippet.isEmpty {
                                Text(em.snippet).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                            }
                        }
                        Spacer()
                        if busyID == em.key {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Embed") {
                                embedEmail(em)
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Folders Tab

    private var foldersTab: some View {
        Group {
            if isLoading {
                ProgressView("Loading folders…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.orange).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if folders.isEmpty {
                ContentUnavailableView("No folders loaded", systemImage: "folder")
            } else {
                List(folders) { f in
                    HStack(spacing: 10) {
                        Image(systemName: f.isLabel ? "tag.fill" : "folder.fill")
                            .foregroundStyle(f.isLabel ? .teal : .blue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.path).font(.system(size: 12.5, weight: .medium))
                            Text(f.account).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Link Folder") {
                            controller.attachMailFolder(f, to: targetNodeID)
                            dismiss()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - To-Dos Tab

    private var todosTab: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Create new PilotMail to-do linked to this topic…", text: $newTodoTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { createLinkedTodo() }
                Button("Create & Link") { createLinkedTodo() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(isCreatingTodo || (newTodoTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && targetNodeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
            .padding(12)
            Divider()

            if isLoading {
                ProgressView("Loading to-dos…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.orange).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if todos.isEmpty {
                ContentUnavailableView("No active to-dos in PilotMail", systemImage: "checklist")
            } else {
                List(todos) { todo in
                    HStack(spacing: 10) {
                        Image(systemName: todo.done ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(todo.done ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(todo.title)
                                .font(.system(size: 12.5, weight: .medium))
                                .strikethrough(todo.done)
                            if let due = todo.dueDate {
                                Text("Due \(due.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.orange)
                            }
                        }
                        Spacer()
                        Button("Link") {
                            controller.linkExistingPilotMailTodo(todo, to: targetNodeID)
                            dismiss()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    // MARK: - Calendar Tab

    private var calendarTab: some View {
        let filtered = events.filter { ev in
            let q = calendarSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if q.isEmpty { return true }
            return ev.title.lowercased().contains(q) || ev.calendarName.lowercased().contains(q) || ev.location.lowercased().contains(q)
        }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Filter events…", text: $calendarSearch)
                    .textFieldStyle(.roundedBorder)
                Button("Refresh") { Task { await loadCalendar() } }
                    .controlSize(.small)
            }
            .padding(12)
            Divider()

            if isLoading {
                ProgressView("Loading calendar events…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.orange).padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                ContentUnavailableView("No calendar events found", systemImage: "calendar")
            } else {
                List(filtered) { ev in
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: ev.calendarColor))
                            .frame(width: 4, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(ev.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                                if ev.seriesKey != nil {
                                    Text("Repeating")
                                        .font(.caption2)
                                        .padding(.horizontal, 5)
                                        .background(Color.purple.opacity(0.14), in: Capsule())
                                        .foregroundStyle(.purple)
                                }
                            }
                            Text("\(ev.calendarName) · \(ev.start.formatted(date: .abbreviated, time: ev.allDay ? .omitted : .shortened))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if ev.seriesKey != nil {
                            Button("This Date") {
                                controller.attachCalendarEvent(ev, linkWholeSeries: false, to: targetNodeID)
                                dismiss()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("Series") {
                                controller.attachCalendarEvent(ev, linkWholeSeries: true, to: targetNodeID)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        } else {
                            Button("Link") {
                                controller.attachCalendarEvent(ev, linkWholeSeries: false, to: targetNodeID)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: - Actions

    private func connectAndLoad() async {
        newTodoTitle = targetNodeTitle
        let ok = await bridge.checkStatus()
        if ok { await loadCurrentTab() }
    }

    private func loadCurrentTab() async {
        guard bridge.isConnected else { return }
        switch selectedTab {
        case .emails: await loadEmails()
        case .folders: await loadFolders()
        case .todos: await loadTodos()
        case .calendar: await loadCalendar()
        }
    }

    private func loadEmails() async {
        isLoading = true; errorMessage = nil
        do {
            let result = try await bridge.fetchEmails(query: emailQuery, limit: 60)
            guard !Task.isCancelled else { return }
            emails = result
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = "Could not load emails: \(error.localizedDescription)"
        }
        isLoading = false
    }

    private func loadFolders() async {
        isLoading = true; errorMessage = nil
        do {
            let result = try await bridge.fetchFolders()
            guard !Task.isCancelled else { return }
            folders = result
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadTodos() async {
        isLoading = true; errorMessage = nil
        do {
            let result = try await bridge.fetchTodos()
            guard !Task.isCancelled else { return }
            todos = result
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadCalendar() async {
        isLoading = true; errorMessage = nil
        do {
            let result = try await bridge.fetchCalendarEvents()
            guard !Task.isCancelled else { return }
            events = result
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func embedEmail(_ summary: PilotMailEmailSummaryDTO) {
        busyID = summary.key
        Task {
            await controller.embedEmailFromPilotMail(summary, to: targetNodeID)
            busyID = nil
            dismiss()
        }
    }

    private func createLinkedTodo() {
        guard !isCreatingTodo else { return }
        let title = newTodoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = title.isEmpty ? targetNodeTitle.trimmingCharacters(in: .whitespacesAndNewlines) : title
        guard !finalTitle.isEmpty else { return }
        isCreatingTodo = true
        Task {
            await controller.createAndLinkPilotMailTodo(title: finalTitle, to: targetNodeID)
            isCreatingTodo = false
            dismiss()
        }
    }
}
