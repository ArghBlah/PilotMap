import SwiftUI
import PilotMapCore

struct ActiveTodoEditor: Identifiable {
    let id = UUID()
    let nodeID: UUID
}

struct TodoEditorSheet: View {
    @Bindable var controller: MapDocumentController
    let nodeID: UUID
    @Environment(\.dismiss) private var dismiss

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var isDone: Bool = false
    @State private var priority: Int = 0
    @State private var hasDueDate: Bool = false
    @State private var dueDate: Date = Date().addingTimeInterval(3600)
    @State private var repeatRule: TaskRepeatRule?
    @State private var progress: Double = 0
    @State private var isLinkedToPilotMail: Bool = false
    @State private var isWaitingForPilotMail: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Subtle warm amber top accent bar for To-Do visual identity (keeps Dark/Light Mode legible)
            Rectangle()
                .fill(Color(hex: "#D4A43C"))
                .frame(height: 3)

            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack(spacing: 10) {
                Button {
                    isDone.toggle()
                    progress = isDone ? 100 : (progress == 100 ? 0 : progress)
                } label: {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(isDone ? Color.green : Color.orange)
                }
                .buttonStyle(.plain)
                .help(isDone ? "Mark Not Done" : "Mark Done")

                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit To-Do")
                        .font(.headline)
                    if isLinkedToPilotMail {
                        Label("Synced with PilotMail", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption2)
                            .foregroundStyle(.indigo)
                    } else if isWaitingForPilotMail {
                        Label("Waiting for PilotMail…", systemImage: "clock.arrow.circlepath")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    } else {
                        Text("Topic task (not linked to PilotMail)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isLinkedToPilotMail {
                    Button {
                        controller.openTodosInPilotMail()
                    } label: {
                        Label("Open in PilotMail", systemImage: "arrow.up.forward.app")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        controller.saveEditedTodo(
                            nodeID: nodeID,
                            title: title,
                            notes: notes,
                            isDone: isDone,
                            priority: priority == 0 ? nil : priority,
                            dueDate: hasDueDate ? dueDate : nil,
                            progress: Int(progress.rounded()),
                            repeatRule: repeatRule,
                            updateRepeatRule: true
                        )
                        controller.syncTaskWithPilotMailNow(nodeID: nodeID)
                        isWaitingForPilotMail = true
                    } label: {
                        Label("Sync to PilotMail", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Headline").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextField("To-do headline", text: $title)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Priority").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Picker("", selection: $priority) {
                        Text("None").tag(0)
                        Text("High").tag(1)
                        Text("Medium").tag(2)
                        Text("Low").tag(3)
                    }
                    .labelsHidden()
                    .frame(width: 120)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Progress: \(Int(progress))%").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Slider(value: $progress, in: 0...100, step: 25)
                        .onChange(of: progress) { _, newVal in
                            isDone = (newVal >= 100)
                        }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Toggle("Deadline", isOn: $hasDueDate)
                    .font(.caption.weight(.semibold))
                if hasDueDate {
                    DatePicker("", selection: $dueDate, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                }
            }

            TaskRepeatControl(
                repeatRule: $repeatRule,
                referenceDate: hasDueDate ? dueDate : Date(),
                onAutoSetDueDate: { autoDue in
                    if !hasDueDate {
                        hasDueDate = true
                        dueDate = autoDue
                    }
                }
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("Notes").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                TextEditor(text: $notes)
                    .font(.system(size: 12.5))
                    .frame(minHeight: 90, maxHeight: 140)
                    .padding(4)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
            }

            Divider()

            HStack {
                Button(role: .destructive) {
                    controller.removeTodo(from: nodeID)
                    dismiss()
                } label: {
                    Label("Remove To-Do", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button("Save") {
                    controller.saveEditedTodo(
                        nodeID: nodeID,
                        title: title,
                        notes: notes,
                        isDone: isDone,
                        priority: priority == 0 ? nil : priority,
                        dueDate: hasDueDate ? dueDate : nil,
                        progress: Int(progress.rounded()),
                        repeatRule: repeatRule,
                        updateRepeatRule: true
                    )
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            }
            .padding(20)
        }
        .frame(width: 460)
        .onAppear {
            guard let node = controller.map.nodes[nodeID] else { return }
            let t = node.task ?? TaskInfo()
            title = t.pilotMailTodoTitle.flatMap { $0.isEmpty ? nil : $0 } ?? node.title
            notes = t.notes ?? ""
            isDone = t.isDone
            priority = t.priority ?? 0
            if let due = t.dueDate {
                hasDueDate = true
                dueDate = due
            } else {
                hasDueDate = false
            }
            repeatRule = t.repeatRule
            progress = Double(t.progress ?? (t.isDone ? 100 : 0))
            isLinkedToPilotMail = !(t.pilotMailTodoID?.isEmpty ?? true)
            isWaitingForPilotMail = !isLinkedToPilotMail && (t.syncWithPilotMail == true)
        }
    }
}

struct TaskRepeatControl: View {
    @Binding var repeatRule: TaskRepeatRule?
    var referenceDate: Date
    var onAutoSetDueDate: (Date) -> Void

    @State private var showCustom = false
    @State private var customInterval: Int = 1
    @State private var customWeekdays: Set<Int> = [1]

    private let weekdayItems: [(id: Int, short: String, full: String)] = [
        (1, "S", "Sunday"),
        (2, "M", "Monday"),
        (3, "T", "Tuesday"),
        (4, "W", "Wednesday"),
        (5, "T", "Thursday"),
        (6, "F", "Friday"),
        (7, "S", "Saturday")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Repeat", systemImage: "repeat")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Menu(repeatRule?.summary ?? "Never") {
                    Button("Never") { apply(nil) }
                    Divider()
                    Button("Every Day") { apply(.daily) }
                    Button("Weekdays (Mon–Fri)") { apply(.weekly([2, 3, 4, 5, 6])) }
                    Menu("Every Week On…") {
                        ForEach(weekdayItems, id: \.id) { item in
                            Button("Every \(item.full)") {
                                apply(.weekly([item.id]))
                            }
                        }
                    }
                    Button("Every 2 Weeks on \(weekdayName)") {
                        apply(.weekly([referenceWeekday], everyNWeeks: 2))
                    }
                    Button("Monthly on the \(TaskRepeatRule.ordinal(referenceDayOfMonth))") {
                        apply(.monthlyDays([referenceDayOfMonth]))
                    }
                    Divider()
                    Button("Custom Weekdays…") {
                        if let existing = repeatRule, existing.kind == .weekly {
                            customInterval = max(1, existing.interval)
                            customWeekdays = existing.weekdays.isEmpty ? [referenceWeekday] : existing.weekdays
                        } else {
                            customInterval = 1
                            customWeekdays = [referenceWeekday]
                        }
                        showCustom.toggle()
                    }
                }
                .controlSize(.small)
                .fixedSize()

                if repeatRule != nil {
                    Button("End Repeat") {
                        apply(nil)
                        showCustom = false
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
            }

            if showCustom {
                VStack(alignment: .leading, spacing: 8) {
                    Stepper("Every \(customInterval) week\(customInterval == 1 ? "" : "s")", value: $customInterval, in: 1...12)
                        .font(.caption)
                    HStack(spacing: 4) {
                        ForEach(weekdayItems, id: \.id) { item in
                            let on = customWeekdays.contains(item.id)
                            Button {
                                if on {
                                    if customWeekdays.count > 1 { customWeekdays.remove(item.id) }
                                } else {
                                    customWeekdays.insert(item.id)
                                }
                            } label: {
                                Text(item.short)
                                    .font(.caption2.weight(.semibold))
                                    .frame(width: 24, height: 24)
                                    .background(on ? Color.accentColor : Color.primary.opacity(0.08), in: Circle())
                                    .foregroundStyle(on ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.full)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("Cancel") { showCustom = false }
                            .controlSize(.small)
                        Button("Apply") {
                            apply(.weekly(customWeekdays, everyNWeeks: customInterval))
                            showCustom = false
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(8)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
            }

            if repeatRule != nil {
                Text("Ongoing — checking it off schedules the next occurrence automatically until you click End Repeat.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var referenceWeekday: Int { Calendar.current.component(.weekday, from: referenceDate) }
    private var weekdayName: String { Calendar.current.weekdaySymbols[referenceWeekday - 1] }
    private var referenceDayOfMonth: Int { Calendar.current.component(.day, from: referenceDate) }

    private func apply(_ rule: TaskRepeatRule?) {
        var nextRule = rule
        nextRule?.anchor = Calendar.current.startOfDay(for: referenceDate)
        repeatRule = nextRule
        if let nextRule {
            let cal = Calendar.current
            let yesterday = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            if let autoDue = nextRule.nextDueDate(after: yesterday, timeSource: nil, now: Date(), calendar: cal) {
                onAutoSetDueDate(autoDue)
            }
        }
    }
}
