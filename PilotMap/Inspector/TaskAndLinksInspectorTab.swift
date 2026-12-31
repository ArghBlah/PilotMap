import SwiftUI
import PilotMapCore

// MARK: - Task & Links Tab

struct TaskAndLinksInspectorTab: View {
    @Bindable var controller: MapDocumentController
    @Bindable var library: LibraryManager
    let node: TopicNode

    @State private var newLinkTitle: String = ""
    @State private var newLinkURL: String = ""
    @State private var showTopicLinkPicker: Bool = false
    @State private var targetMapID: UUID?
    @State private var targetTopicID: UUID?
    @State private var pickerTargetMap: MindMapData?
    @State private var pickerTopics: [TopicNode] = []
    @State private var isLoadingPickerTopics: Bool = false
    @State private var assigneeDraft: String = ""
    @State private var showAddDependencyPopover: Bool = false
    @State private var newDepType: TaskDependencyType = .finishToStart
    @State private var newDepLag: Int = 0

    private var task: TaskInfo { node.task ?? TaskInfo() }
    private var metrics: ComputedTaskMetrics? { controller.projectPlan.metrics(for: node.id) }
    private var settings: ProjectSettings { controller.map.projectSettings }

    private var candidatePredecessors: [TopicNode] {
        controller.map.nodes.values
            .filter { cand in
                cand.id != node.id &&
                !cand.isCallout &&
                !cand.isSummary &&
                !ProjectPlanningEngine.wouldCreateCycle(predecessorID: cand.id, successorID: node.id, in: controller.map) &&
                !task.dependencies.contains(where: { $0.predecessorID == cand.id })
            }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Task Section
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("TASK FIELDS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { node.task != nil },
                        set: { enabled in
                            if enabled {
                                controller.updateTask(TaskInfo(isDone: false, progress: 0, syncWithPilotMail: true), on: [node.id], actionName: "Enable Task")
                            } else {
                                controller.removeTodo(from: node.id)
                            }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                if let m = metrics, m.isRollupParent {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Label("Auto-Roll-Up Summary", systemImage: "folder.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                            Spacer()
                            Text("\(m.completedChildTaskCount)/\(m.childTaskCount) done")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 10) {
                            Text("\(Int(m.effectiveProgress.rounded()))%")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                            if m.effectiveEffortHours > 0 {
                                Text(String(format: "%.1f h", m.effectiveEffortHours))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            if m.totalPlannedCost > 0 {
                                Text(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: settings.currencySymbol))
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(m.isOverBudget ? .red : .secondary)
                            }
                            Spacer()
                            if m.isCritical && settings.highlightCriticalPath {
                                Text("Critical").font(.caption2.weight(.semibold)).foregroundStyle(.red)
                            }
                        }
                    }
                    .padding(8)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }

                if node.task != nil {
                    TextField(
                        "To-do headline",
                        text: Binding(
                            get: { task.pilotMailTodoTitle ?? node.title },
                            set: { newTitle in
                                var t = task
                                t.pilotMailTodoTitle = newTitle
                                controller.updateTask(t, on: [node.id], actionName: "Edit To-Do Headline")
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)

                    Button {
                        controller.activeTodoEditor = ActiveTodoEditor(nodeID: node.id)
                    } label: {
                        Label("Edit Full To-Do…", systemImage: "square.and.pencil")
                            .font(.caption)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Toggle("Completed", isOn: Binding(
                        get: { task.isDone },
                        set: { done in
                            var t = task
                            t.isDone = done
                            t.progress = done ? 100 : (t.progress == 100 ? 0 : t.progress)
                            controller.updateTask(t, on: [node.id], actionName: "Toggle Completed")
                        }
                    ))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Progress").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text("\(task.progress ?? 0)%").font(.caption.monospacedDigit())
                        }
                        Slider(
                            value: Binding(
                                get: { Double(task.progress ?? 0) },
                                set: { v in
                                    var t = task
                                    let pct = Int(v.rounded())
                                    t.progress = pct
                                    t.isDone = (pct >= 100)
                                    controller.updateTask(t, on: [node.id], actionName: "Update Progress")
                                }
                            ),
                            in: 0...100,
                            step: 25
                        )
                    }

                    HStack {
                        Toggle("Milestone (◆)", isOn: Binding(
                            get: { task.isMilestone },
                            set: { flag in
                                var t = task
                                t.isMilestone = flag
                                if flag {
                                    t.durationDays = 0
                                    if t.dueDate == nil { t.dueDate = t.startDate ?? Date() }
                                    t.startDate = t.dueDate
                                }
                                controller.updateTask(t, on: [node.id], actionName: "Toggle Milestone")
                            }
                        ))
                        Spacer()
                        if metrics?.isCritical == true && settings.highlightCriticalPath {
                            Label("Critical Path", systemImage: "flame.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.red)
                        }
                    }

                    HStack {
                        Text("Priority").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        DropdownPicker(
                            selection: Binding(
                                get: { task.priority ?? 0 },
                                set: { p in
                                    var t = task
                                    t.priority = p == 0 ? nil : p
                                    controller.updateTask(t, on: [node.id], actionName: "Task Priority")
                                }
                            ),
                            options: [
                                DropdownOption(0, title: "None"),
                                DropdownOption(1, title: "High"),
                                DropdownOption(2, title: "Medium"),
                                DropdownOption(3, title: "Low")
                            ],
                            minWidth: 112
                        )
                    }

                    optionalDateRow("Start Date", date: task.startDate) { d in
                        var t = task
                        t.startDate = d
                        if let s = d, let e = t.dueDate, e >= s {
                            t.durationDays = t.isMilestone ? 0 : max(1, ProjectPlanningEngine.dayDifference(from: s, to: e) + 1)
                        }
                        controller.updateTask(t, on: [node.id], actionName: "Start Date")
                    }

                    optionalDateRow("Due Date", date: task.dueDate) { d in
                        var t = task
                        t.dueDate = d
                        if t.isMilestone { t.startDate = d }
                        if let s = t.startDate, let e = d, e >= s {
                            t.durationDays = t.isMilestone ? 0 : max(1, ProjectPlanningEngine.dayDifference(from: s, to: e) + 1)
                        }
                        controller.updateTask(t, on: [node.id], actionName: "Due Date")
                    }

                    TaskRepeatControl(
                        repeatRule: Binding(
                            get: { task.repeatRule },
                            set: { newRule in
                                if newRule == nil && task.repeatRule != nil {
                                    controller.endTaskRepeat(for: node.id)
                                } else {
                                    var t = task
                                    t.repeatRule = newRule
                                    if let r = newRule, t.dueDate == nil {
                                        let cal = Calendar.current
                                        let yesterday = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
                                        t.dueDate = r.nextDueDate(after: yesterday, timeSource: nil, now: Date(), calendar: cal)
                                    }
                                    controller.updateTask(t, on: [node.id], actionName: newRule == nil ? "End Repeat" : "Set Repeat")
                                }
                            }
                        ),
                        referenceDate: task.dueDate ?? Date(),
                        onAutoSetDueDate: { autoDue in
                            guard task.dueDate == nil else { return }
                            var t = task
                            t.dueDate = autoDue
                            controller.updateTask(t, on: [node.id], actionName: "Set Repeat Due Date")
                        }
                    )

                    // Duration & Effort
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Duration (days)").font(.caption2).foregroundStyle(.secondary)
                            TextField("1", value: Binding(
                                get: { task.durationDays ?? (task.isMilestone ? 0 : (metrics?.effectiveDurationDays ?? 1)) },
                                set: { v in
                                    var t = task
                                    let clamped = max(t.isMilestone ? 0 : 1, v)
                                    t.durationDays = clamped
                                    if !t.isMilestone, let s = t.startDate {
                                        t.dueDate = ProjectPlanningEngine.addDays(Int(clamped.rounded()) - 1, to: s)
                                    }
                                    controller.updateTask(t, on: [node.id], actionName: "Edit Duration")
                                }
                            ), format: .number)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .disabled(task.isMilestone)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Effort (hours)").font(.caption2).foregroundStyle(.secondary)
                            TextField("0", value: Binding(
                                get: { task.effortHours ?? 0 },
                                set: { v in
                                    var t = task
                                    t.effortHours = v > 0 ? v : nil
                                    controller.updateTask(t, on: [node.id], actionName: "Edit Effort")
                                }
                            ), format: .number)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                        }
                    }

                    // Assignees / Resources (6.5)
                    Divider().padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("ASSIGNEES").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Button("Resources…") {
                                controller.showProjectResourcesSheet = true
                            }
                            .font(.caption2)
                            .buttonStyle(.borderless)
                        }
                        if !task.assignees.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    ForEach(task.assignees, id: \.self) { name in
                                        HStack(spacing: 3) {
                                            Text(name).font(.caption2.weight(.medium))
                                            Button {
                                                var t = task
                                                t.assignees.removeAll { $0 == name }
                                                controller.updateTask(t, on: [node.id], actionName: "Remove Assignee")
                                            } label: {
                                                Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    }
                                }
                            }
                        }
                        HStack(spacing: 5) {
                            TextField("Add person…", text: $assigneeDraft)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .onSubmit { addAssignee() }
                            Button("Add") { addAssignee() }
                                .controlSize(.small)
                        }
                        if !controller.map.projectResources.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    ForEach(controller.map.projectResources.filter { r in !task.assignees.contains(where: { $0.caseInsensitiveCompare(r.name) == .orderedSame }) }) { res in
                                        Button("+ \(res.name)") {
                                            var t = task
                                            t.assignees.append(res.name)
                                            controller.updateTask(t, on: [node.id], actionName: "Assign Resource")
                                        }
                                        .font(.caption2)
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                }
                            }
                        }
                    }

                    // Cost & Budget (6.6)
                    Divider().padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("COST & BUDGET (\(settings.currencySymbol))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                            Spacer()
                            if let m = metrics, m.totalPlannedCost > 0 {
                                Text(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: settings.currencySymbol))
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(m.isOverBudget ? .red : .teal)
                            }
                        }
                        HStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Fixed").font(.caption2).foregroundStyle(.secondary)
                                TextField("0", value: Binding(
                                    get: { task.fixedCost ?? 0 },
                                    set: { v in var t = task; t.fixedCost = v > 0 ? v : nil; controller.updateTask(t, on: [node.id], actionName: "Fixed Cost") }
                                ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Actual").font(.caption2).foregroundStyle(.secondary)
                                TextField("0", value: Binding(
                                    get: { task.actualCost ?? 0 },
                                    set: { v in var t = task; t.actualCost = v > 0 ? v : nil; controller.updateTask(t, on: [node.id], actionName: "Actual Cost") }
                                ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Budget").font(.caption2).foregroundStyle(.secondary)
                                TextField("0", value: Binding(
                                    get: { task.budget ?? 0 },
                                    set: { v in var t = task; t.budget = v > 0 ? v : nil; controller.updateTask(t, on: [node.id], actionName: "Task Budget") }
                                ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                            }
                        }
                        if let m = metrics, m.laborCost > 0 {
                            Text("Labor cost from assignees: \(FormulaEngine.formatCurrency(m.laborCost, symbol: settings.currencySymbol))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if metrics?.isOverBudget == true {
                            Label("Over budget!", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.red)
                        }
                    }

                    // Dependencies / Predecessors (6.3)
                    Divider().padding(.vertical, 2)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("DEPENDENCIES").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
                            Spacer()
                            DropdownActionPopover(
                                title: "Add",
                                systemImage: "plus",
                                isPresented: $showAddDependencyPopover
                            ) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        DropdownPicker(
                                            selection: $newDepType,
                                            options: TaskDependencyType.allCases.map { DropdownOption($0, title: $0.displayName) },
                                            minWidth: 165
                                        )
                                        TextField("Lag", value: $newDepLag, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                            .controlSize(.small)
                                            .frame(width: 44)
                                        Text("d").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Divider()
                                    if candidatePredecessors.isEmpty {
                                        Text("No available predecessor topics.")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        ScrollView {
                                            VStack(alignment: .leading, spacing: 2) {
                                                ForEach(candidatePredecessors) { cand in
                                                    Button {
                                                        _ = controller.addTaskDependency(
                                                            predecessorID: cand.id,
                                                            to: node.id,
                                                            type: newDepType,
                                                            lagDays: newDepLag
                                                        )
                                                        showAddDependencyPopover = false
                                                    } label: {
                                                        Text(cand.title)
                                                            .font(.system(size: 12))
                                                            .lineLimit(1)
                                                            .frame(maxWidth: .infinity, alignment: .leading)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 4)
                                                            .contentShape(Rectangle())
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                        }
                                        .frame(maxHeight: 220)
                                    }
                                }
                                .padding(10)
                                .frame(width: 260)
                            }
                        }

                        if task.dependencies.isEmpty {
                            Text("No predecessor tasks.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        } else {
                            ForEach(task.dependencies) { dep in
                                let resolved = controller.projectPlan.dependencies.first(where: { $0.id == dep.id })
                                HStack(spacing: 6) {
                                    Image(systemName: resolved?.isViolated == true ? "exclamationmark.triangle.fill" : "arrow.turn.down.right")
                                        .font(.caption2)
                                        .foregroundStyle(resolved?.isViolated == true ? .orange : (resolved?.isCritical == true ? .red : .secondary))
                                    Text(controller.map.nodes[dep.predecessorID]?.title ?? "Removed")
                                        .font(.caption)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(dep.type.shortCode)\(dep.lagDays != 0 ? (dep.lagDays > 0 ? "+\(dep.lagDays)d" : "\(dep.lagDays)d") : "")")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Button {
                                        controller.removeTaskDependency(dep.id, from: node.id)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(5)
                                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                            }
                        }
                    }

                    // PilotMail Two-Way To-Do Sync
                    Divider().padding(.vertical, 2)
                    if let todoID = task.pilotMailTodoID, !todoID.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .foregroundStyle(.indigo)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Synced with PilotMail").font(.caption.weight(.semibold))
                                if let ttl = task.pilotMailTodoTitle, !ttl.isEmpty {
                                    Text(ttl).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                            Button("Sync") {
                                Task { await controller.syncLinkedTodosWithPilotMail() }
                            }
                            .controlSize(.small)
                            Button {
                                controller.openTodosInPilotMail()
                            } label: {
                                Image(systemName: "arrow.up.forward.app")
                            }
                            .buttonStyle(.plain)
                            .help("Open To-Dos in PilotMail")
                            Button {
                                controller.unlinkPilotMailTodo(on: node.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Unlink from PilotMail")
                        }
                    } else if controller.syncingPilotMailNodeIDs.contains(node.id) {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Syncing with PilotMail…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    } else if task.syncWithPilotMail == true {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Waiting for PilotMail").font(.caption.weight(.semibold))
                                Text("Will sync automatically when PilotMail is open")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer()
                            Button("Retry") {
                                controller.syncTaskWithPilotMailNow(nodeID: node.id)
                            }
                            .controlSize(.small)
                            Button {
                                controller.cancelPendingPilotMailSync(on: node.id)
                            } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Stop syncing this task to PilotMail")
                        }
                    } else {
                        HStack(spacing: 6) {
                            Button {
                                controller.syncTaskWithPilotMailNow(nodeID: node.id)
                            } label: {
                                Label("Sync to PilotMail", systemImage: "arrow.triangle.2.circlepath")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)

                            Button {
                                controller.openPilotMailPicker(tab: .todos)
                            } label: {
                                Text("Link Existing…")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }

            Divider()

            // Linked Calendar Events
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("CALENDAR EVENTS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button("+ Link") {
                        controller.openPilotMailPicker(tab: .calendar)
                    }
                    .font(.caption2)
                    .buttonStyle(.borderless)
                }

                if node.calendarEvents.isEmpty {
                    Text("No linked calendar events.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(node.calendarEvents) { ev in
                        HStack(spacing: 8) {
                            Image(systemName: ev.linkWholeSeries ? "repeat.circle.fill" : "calendar")
                                .foregroundStyle(.purple)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(ev.title).font(.caption.weight(.semibold)).lineLimit(1)
                                Text("\(ev.start.formatted(date: .abbreviated, time: ev.allDay ? .omitted : .shortened)) · \(ev.linkWholeSeries ? "Whole Series" : ev.calendarName)")
                                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button {
                                controller.openCalendarEventInPilotMail(ev)
                            } label: {
                                Image(systemName: "arrow.up.forward.app")
                            }
                            .buttonStyle(.plain)
                            .help("Open Calendar in PilotMail")
                            Button {
                                controller.removeCalendarEvent(ev, from: node.id)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(6)
                        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }

            Divider()

            // Links Section
            VStack(alignment: .leading, spacing: 10) {
                Text("LINKS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)

                ForEach(node.links) { link in
                    HStack(spacing: 6) {
                        Image(systemName: link.kind == .mapTopic ? "arrow.up.forward.app" : "globe")
                            .foregroundStyle(Color.accentColor)
                            .font(.caption)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(link.title).font(.caption).lineLimit(1)
                            if link.kind == .web {
                                Text(link.urlString).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            } else {
                                Text("Map / Topic Link").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button {
                            controller.openLink(link)
                        } label: {
                            Image(systemName: "arrow.up.right.square")
                        }
                        .buttonStyle(.plain)
                        .help("Open Link")
                        Button {
                            controller.removeLink(link.id, from: node.id)
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(6)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
                }

                // Add Web Link
                VStack(alignment: .leading, spacing: 6) {
                    TextField("Link label (optional)", text: $newLinkTitle)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                    HStack {
                        TextField("https://example.com", text: $newLinkURL)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                        Button("Add") {
                            controller.addWebLink(title: newLinkTitle, urlString: newLinkURL, to: node.id)
                            newLinkTitle = ""
                            newLinkURL = ""
                        }
                        .controlSize(.small)
                        .disabled(newLinkURL.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Button {
                    targetMapID = controller.map.id
                    targetTopicID = controller.map.rootID
                    showTopicLinkPicker = true
                } label: {
                    Label("Link to Map or Topic…", systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .sheet(isPresented: $showTopicLinkPicker) {
                    topicLinkPickerSheet
                }
            }
        }
    }

    @ViewBuilder
    private func optionalDateRow(_ label: String, date: Date?, onChange: @escaping (Date?) -> Void) -> some View {
        HStack {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Spacer()
            if let date {
                DatePicker("", selection: Binding(get: { date }, set: { onChange($0) }), displayedComponents: .date)
                    .labelsHidden()
                    .controlSize(.small)
                Button {
                    onChange(nil)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            } else {
                Button("Set") {
                    onChange(Date())
                }
                .controlSize(.small)
            }
        }
    }

    private func addAssignee() {
        let trimmed = assigneeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !task.assignees.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        var t = task
        t.assignees.append(trimmed)
        controller.updateTask(t, on: [node.id], actionName: "Add Assignee")
        assigneeDraft = ""
    }

    private var topicLinkPickerSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Link to a Map or Topic").font(.headline)

            Picker("Map", selection: $targetMapID) {
                ForEach(library.entries) { entry in
                    Text(entry.meta.title).tag(Optional(entry.meta.id))
                }
            }

            if isLoadingPickerTopics {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading topics…").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Picker("Topic", selection: $targetTopicID) {
                    ForEach(pickerTopics) { t in
                        Text(t.title).tag(Optional(t.id))
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { showTopicLinkPicker = false }
                Button("Add Link") {
                    if let m = pickerTargetMap, let tid = targetTopicID, let t = m.nodes[tid] {
                        let label = m.id == controller.map.id ? t.title : "\(m.title) → \(t.title)"
                        controller.addTopicLink(title: label, mapID: m.id, topicID: tid, to: node.id)
                    }
                    showTopicLinkPicker = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(targetTopicID == nil || pickerTargetMap == nil || isLoadingPickerTopics)
            }
        }
        .padding(20)
        .frame(width: 380)
        .task(id: targetMapID) {
            isLoadingPickerTopics = true
            let mapID = targetMapID
            let loaded: MindMapData?
            if mapID == controller.map.id {
                loaded = controller.map
            } else if let url = library.entries.first(where: { $0.meta.id == mapID })?.url {
                loaded = await Task.detached(priority: .userInitiated) {
                    try? MapPackageStore.load(from: url)
                }.value
            } else {
                loaded = nil
            }
            guard !Task.isCancelled else { return }
            pickerTargetMap = loaded
            var list: [TopicNode] = []
            if let m = loaded {
                var visited = Set<UUID>()
                func walk(_ id: UUID) {
                    guard !visited.contains(id), let n = m.nodes[id] else { return }
                    visited.insert(id)
                    list.append(n)
                    for c in n.childIDs { walk(c) }
                }
                walk(m.rootID)
            }
            pickerTopics = list
            if let current = targetTopicID, list.contains(where: { $0.id == current }) {
                // keep existing selection
            } else {
                targetTopicID = list.first?.id
            }
            isLoadingPickerTopics = false
        }
    }
}

