import SwiftUI
import PilotMapCore

struct MobileTopicDetailSheet: View {
    @Bindable var store: MobileLibraryStore
    let nodeID: UUID
    let packageURL: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var tagsText: String = ""
    @State private var isTask: Bool = false
    @State private var isDone: Bool = false
    @State private var isMilestone: Bool = false
    @State private var hasDueDate: Bool = false
    @State private var dueDate: Date = Date()
    @State private var repeatRule: TaskRepeatRule?
    @State private var progress: Double = 0
    @State private var previewNotes: Bool = false
    @State private var activeEmail: MobilePendingEmail?
    @State private var activeFile: MobilePendingFile?

    private var node: TopicNode? {
        store.activeMap?.nodes[nodeID]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    TextField("Topic title", text: $title)
                }

                Section("Tags") {
                    TextField("Comma-separated tags (e.g. work, urgent)", text: $tagsText)
                        .textInputAutocapitalization(.never)
                }

                Section {
                    Toggle("Track as To-Do Task", isOn: $isTask)
                    if isTask {
                        Toggle("Completed", isOn: $isDone)
                        Toggle("Milestone", isOn: $isMilestone)
                        HStack {
                            Text("Progress")
                            Spacer()
                            Text("\(Int(progress))%")
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $progress, in: 0...100, step: 5)
                        Toggle("Due Date", isOn: $hasDueDate)
                        if hasDueDate {
                            DatePicker("Due", selection: $dueDate, displayedComponents: .date)
                        }
                        HStack {
                            Label("Repeat", systemImage: "repeat")
                            Spacer()
                            Menu(repeatRule?.summary ?? "Never") {
                                Button("Never") { repeatRule = nil }
                                Divider()
                                Button("Every Day") { applyMobileRepeat(.daily) }
                                Button("Weekdays (Mon–Fri)") { applyMobileRepeat(.weekly([2, 3, 4, 5, 6])) }
                                Menu("Every Week On…") {
                                    ForEach(1...7, id: \.self) { wd in
                                        Button("Every \(Calendar.current.weekdaySymbols[wd - 1])") {
                                            applyMobileRepeat(.weekly([wd]))
                                        }
                                    }
                                }
                                Button("Monthly on the \(TaskRepeatRule.ordinal(Calendar.current.component(.day, from: dueDate)))") {
                                    let dom = Calendar.current.component(.day, from: dueDate)
                                    applyMobileRepeat(.monthlyDays([dom]))
                                }
                            }
                        }
                        if repeatRule != nil {
                            Button("End Repeat", role: .destructive) {
                                repeatRule = nil
                            }
                        }
                    }
                } header: {
                    Text("Task")
                }

                Section {
                    Picker("Notes Mode", selection: $previewNotes) {
                        Text("Edit").tag(false)
                        Text("Preview").tag(true)
                    }
                    .pickerStyle(.segmented)

                    if previewNotes {
                        if let attributed = try? AttributedString(markdown: notes.isEmpty ? "_No notes yet_" : notes) {
                            Text(attributed)
                                .padding(.vertical, 4)
                        } else {
                            Text(notes)
                        }
                    } else {
                        TextEditor(text: $notes)
                            .frame(minHeight: 110)
                    }
                } header: {
                    Text("Notes")
                }

                if let node, !node.emails.isEmpty {
                    Section("Embedded Emails") {
                        ForEach(node.emails) { email in
                            HStack(spacing: 10) {
                                Button {
                                    activeEmail = MobilePendingEmail(emailRef: email, packageURL: packageURL)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "envelope.fill")
                                            .foregroundStyle(.indigo)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(email.subject)
                                                .font(.subheadline.weight(.medium))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text(email.fromName.isEmpty ? email.fromAddress : email.fromName)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if let deepURL = PilotPhoneDeepLink.emailURL(
                                    account: email.account,
                                    conversationKey: email.conversationKey,
                                    subject: email.subject,
                                    messageIDHeader: email.messageIDHeader
                                ) {
                                    Button {
                                        openURL(deepURL)
                                    } label: {
                                        Image(systemName: "arrow.up.forward.app")
                                            .foregroundStyle(.blue)
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityLabel("Open in PilotMail")
                                }
                            }
                        }
                    }
                }

                if let node, !node.attachments.isEmpty {
                    Section("Files & Previews") {
                        ForEach(node.attachments) { att in
                            if let fileURL = store.resolvedAttachmentURL(att, in: packageURL) {
                                Button {
                                    activeFile = MobilePendingFile(url: fileURL, title: att.displayName)
                                } label: {
                                    HStack {
                                        Image(systemName: att.storageMode == .embedded ? "doc.fill" : "clock.arrow.circlepath")
                                            .foregroundStyle(att.storageMode == .embedded ? Color.blue : Color.orange)
                                        VStack(alignment: .leading) {
                                            Text(att.displayName)
                                                .foregroundStyle(.primary)
                                            Text(att.storageMode == .embedded ? "Embedded file" : "Cached offline preview")
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "eye")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            } else {
                                HStack {
                                    Image(systemName: "link")
                                        .foregroundStyle(.secondary)
                                    VStack(alignment: .leading) {
                                        Text(att.displayName)
                                        Text("Linked on Mac (no cached preview)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }

                if let node, !node.links.isEmpty {
                    Section("Links") {
                        ForEach(node.links) { link in
                            if let url = URL(string: link.urlString) {
                                Link(destination: url) {
                                    Label(link.title, systemImage: "safari")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Topic Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveChanges()
                        dismiss()
                    }
                }
            }
            .onAppear {
                store.isEditingTopic = true
                loadInitial()
            }
            .onDisappear {
                store.finishEditingTopic()
            }
            .sheet(item: $activeEmail) { item in
                MobileEmailReaderSheet(emailRef: item.emailRef, packageURL: item.packageURL)
            }
            .sheet(item: $activeFile) { item in
                MobileQuickLookPreview(fileURL: item.url)
                    .ignoresSafeArea()
            }
        }
    }

    private func loadInitial() {
        guard let node else { return }
        title = node.title
        notes = node.notesMarkdown ?? ""
        tagsText = node.tags.joined(separator: ", ")
        if let t = node.task {
            isTask = true
            isDone = t.isDone
            isMilestone = t.isMilestone
            progress = Double(t.progress ?? 0)
            if let d = t.dueDate {
                hasDueDate = true
                dueDate = d
            }
            repeatRule = t.repeatRule
        }
    }

    private func applyMobileRepeat(_ rule: TaskRepeatRule) {
        var r = rule
        r.anchor = Calendar.current.startOfDay(for: hasDueDate ? dueDate : Date())
        repeatRule = r
        if !hasDueDate {
            let cal = Calendar.current
            let yesterday = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            if let autoDue = r.nextDueDate(after: yesterday, timeSource: nil, now: Date(), calendar: cal) {
                hasDueDate = true
                dueDate = autoDue
            }
        }
    }

    private func saveChanges() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedTags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        store.mutateActiveMap { m in
            guard var n = m.nodes[nodeID] else { return }
            if !trimmedTitle.isEmpty {
                n.title = trimmedTitle
            }
            n.notesMarkdown = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes
            n.tags = parsedTags
            if isTask {
                var t = n.task ?? TaskInfo(syncWithPilotMail: true)
                t.isDone = isDone
                t.isMilestone = isMilestone
                t.progress = isDone ? 100 : Int(progress.rounded())
                t.dueDate = hasDueDate ? dueDate : nil
                t.repeatRule = repeatRule
                n.task = t
            } else {
                n.task = nil
            }
            m.nodes[nodeID] = n
            if nodeID == m.rootID {
                m.title = n.title
            }
        }
    }
}
