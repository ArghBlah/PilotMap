import SwiftUI
import PilotMapCore

struct MapIndexSidebarView: View {
    @Bindable var controller: MapDocumentController
    @State private var searchQuery: String = ""

    @State private var expandIcons = true
    @State private var expandTags = true
    @State private var expandProperties = true
    @State private var expandRules = false
    @State private var expandTasks = true
    @State private var expandNotes = false
    @State private var expandFiles = false
    @State private var expandPilotMail = false
    @State private var expandElements = false

    private var q: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var effectiveNodes: [TopicNode] {
        controller.map.nodes.values
            .map { controller.smartRulesResult.effectiveNode($0) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private func matchesQuery(_ text: String) -> Bool {
        q.isEmpty || text.lowercased().contains(q)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                TextField("Filter index…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                if !searchQuery.isEmpty {
                    Button { searchQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Divider()

            List {
                projectOverviewSection
                iconsSection
                tagsSection
                propertiesSection
                smartRulesSection
                tasksSection
                notesSection
                filesSection
                pilotMailSection
                elementsSection
            }
            .listStyle(.sidebar)
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var projectOverviewSection: some View {
        let plan = controller.projectPlan
        if !plan.orderedTaskNodeIDs.isEmpty || !controller.map.projectResources.isEmpty {
            Section("Project") {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(Int(plan.overallProgress.rounded()))% complete")
                            .font(.caption.weight(.semibold).monospacedDigit())
                        Spacer()
                        if plan.milestoneCount > 0 {
                            Label("\(plan.completedMilestoneCount)/\(plan.milestoneCount)", systemImage: "diamond.fill")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.orange)
                        }
                    }
                    HStack(spacing: 8) {
                        if !plan.criticalPathNodeIDs.isEmpty {
                            Label("\(plan.criticalPathNodeIDs.count) critical", systemImage: "flame.fill")
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                        if plan.totalPlannedCost > 0 {
                            Text(FormulaEngine.formatCurrency(plan.totalPlannedCost, symbol: controller.map.projectSettings.currencySymbol))
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(.teal)
                        }
                    }
                    Button {
                        controller.viewMode = .gantt
                    } label: {
                        Label("Open Gantt Chart", systemImage: "chart.bar.xaxis")
                            .font(.caption)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private var iconsSection: some View {
        let groups: [(TopicIconItem, [TopicNode])] = TopicIconCatalog.all.compactMap { icon in
            let nodes = effectiveNodes.filter {
                $0.icons.contains(icon.id) && (matchesQuery(icon.label) || matchesQuery($0.title))
            }
            return nodes.isEmpty ? nil : (icon, nodes)
        }
        if !groups.isEmpty {
            DisclosureGroup(isExpanded: $expandIcons) {
                ForEach(groups, id: \.0.id) { icon, nodes in
                    DisclosureGroup {
                        ForEach(nodes) { node in
                            topicRow(node)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: icon.symbolName)
                                .foregroundStyle(Color(hex: icon.tintHex))
                            Text(icon.label).font(.system(size: 12)).lineLimit(1)
                            Spacer()
                            countBadge(nodes.count)
                            Button {
                                controller.quickFilterByIcon(icon.id)
                            } label: {
                                Image(systemName: "line.3.horizontal.decrease.circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Filter map by \(icon.label)")
                        }
                    }
                }
            } label: {
                sectionHeader("Icons & Markers", icon: "star.fill", count: groups.count)
            }
        }
    }

    @ViewBuilder
    private var tagsSection: some View {
        let allTags = controller.map.allTags(smartRulesResult: controller.smartRulesResult)
        let groups: [(String, [TopicNode])] = allTags.compactMap { tag in
            let nodes = effectiveNodes.filter { n in
                n.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame } &&
                (matchesQuery(tag) || matchesQuery(n.title))
            }
            return nodes.isEmpty ? nil : (tag, nodes)
        }
        if !groups.isEmpty {
            DisclosureGroup(isExpanded: $expandTags) {
                ForEach(groups, id: \.0) { tag, nodes in
                    DisclosureGroup {
                        ForEach(nodes) { node in
                            topicRow(node)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(tag)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(tag.hasPrefix("@") ? .blue : .teal)
                                .lineLimit(1)
                            Spacer()
                            countBadge(nodes.count)
                            Button {
                                controller.quickFilterByTag(tag)
                            } label: {
                                Image(systemName: "line.3.horizontal.decrease.circle")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Filter map by \(tag)")
                        }
                    }
                }
            } label: {
                sectionHeader("Tags", icon: "tag.fill", count: groups.count)
            }
        }
    }

    @ViewBuilder
    private var propertiesSection: some View {
        let keys = controller.map.allPropertyNames()
        let groups: [(String, [(TopicNode, PropertyEvalResult?)], String?)] = keys.compactMap { key in
            var entries: [(TopicNode, PropertyEvalResult?)] = []
            var numericSum: Double = 0
            var numCount = 0
            var currencySym: String?
            for node in effectiveNodes {
                guard let prop = node.properties.first(where: { $0.name.caseInsensitiveCompare(key) == .orderedSame }) else { continue }
                let eval = controller.propertyEvaluation.result(nodeID: node.id, propertyID: prop.id)
                let disp = eval?.displayText ?? prop.value
                if matchesQuery(key) || matchesQuery(node.title) || matchesQuery(disp) {
                    entries.append((node, eval))
                }
                if prop.rollupOp == .none, let num = eval?.value.numericValue {
                    numericSum += num
                    numCount += 1
                    if prop.type == .currency { currencySym = prop.currencySymbol ?? "$" }
                }
            }
            guard !entries.isEmpty else { return nil }
            let sumLabel: String?
            if numCount > 1 {
                if let sym = currencySym {
                    sumLabel = "Σ \(FormulaEngine.formatCurrency(numericSum, symbol: sym))"
                } else {
                    sumLabel = "Σ \(FormulaEngine.formatGroupedNumber(numericSum, maxDecimals: 2))"
                }
            } else {
                sumLabel = nil
            }
            return (key, entries, sumLabel)
        }
        if !groups.isEmpty {
            DisclosureGroup(isExpanded: $expandProperties) {
                ForEach(groups, id: \.0) { key, entries, sumLabel in
                    DisclosureGroup {
                        ForEach(entries, id: \.0.id) { node, eval in
                            Button {
                                jumpTo(node.id)
                            } label: {
                                HStack {
                                    Text(node.title).font(.system(size: 11.5)).lineLimit(1)
                                    Spacer()
                                    Text(eval?.displayText ?? "")
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(eval?.isError == true ? .red : .secondary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(key).font(.system(size: 12, weight: .medium)).lineLimit(1)
                            Spacer()
                            if let sumLabel {
                                Text(sumLabel)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.indigo)
                            } else {
                                countBadge(entries.count)
                            }
                        }
                    }
                }
            } label: {
                sectionHeader("Properties", icon: "tablecells", count: groups.count)
            }
        }
    }

    @ViewBuilder
    private var smartRulesSection: some View {
        let rules = controller.map.smartRules.filter { matchesQuery($0.name) }
        DisclosureGroup(isExpanded: $expandRules) {
            ForEach(rules) { rule in
                let ids = controller.smartRulesResult.matchedNodeIDsByRule[rule.id] ?? []
                let matched = effectiveNodes.filter { ids.contains($0.id) }
                DisclosureGroup {
                    ForEach(matched) { node in
                        topicRow(node)
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(rule.isEnabled ? Color.green : Color.secondary.opacity(0.4))
                            .frame(width: 6, height: 6)
                        Text(rule.name).font(.system(size: 12)).lineLimit(1)
                        Spacer()
                        countBadge(matched.count)
                    }
                }
            }
            Button {
                controller.showSmartRulesSheet = true
            } label: {
                Label("Manage SmartRules…", systemImage: "wand.and.stars")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
        } label: {
            sectionHeader("SmartRules", icon: "wand.and.stars", count: controller.map.smartRules.count)
        }
    }

    @ViewBuilder
    private var tasksSection: some View {
        let taskNodes = effectiveNodes.filter { $0.task != nil && matchesQuery($0.title) }
        if !taskNodes.isEmpty {
            DisclosureGroup(isExpanded: $expandTasks) {
                ForEach(taskNodes) { node in
                    if let task = node.task {
                        let isOverdue = !task.isDone && (task.dueDate.map { $0 < Date() } ?? false)
                        let isCrit = controller.map.projectSettings.highlightCriticalPath && controller.projectPlan.criticalPathNodeIDs.contains(node.id)
                        HStack(spacing: 6) {
                            Button {
                                controller.toggleTaskDone(for: node.id)
                            } label: {
                                Image(systemName: task.isMilestone ? "diamond.fill" : (task.isDone ? "checkmark.circle.fill" : "circle"))
                                    .font(.system(size: task.isMilestone ? 10.5 : 12))
                                    .foregroundStyle(task.isDone ? .green : (task.isMilestone ? .orange : (isOverdue || isCrit ? .red : .secondary)))
                            }
                            .buttonStyle(.plain)
                            Button {
                                jumpTo(node.id)
                            } label: {
                                Text(node.title)
                                    .font(.system(size: 11.5))
                                    .strikethrough(task.isDone)
                                    .foregroundStyle(isOverdue ? .red : (task.isDone ? .secondary : .primary))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            if isCrit && !task.isDone {
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.red)
                            }
                        }
                    }
                }
            } label: {
                sectionHeader("Tasks", icon: "checkmark.circle", count: taskNodes.count)
            }
        }
    }

    @ViewBuilder
    private var notesSection: some View {
        let noteNodes = effectiveNodes.filter {
            let n = $0.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !n.isEmpty && (matchesQuery($0.title) || matchesQuery(n))
        }
        if !noteNodes.isEmpty {
            DisclosureGroup(isExpanded: $expandNotes) {
                ForEach(noteNodes) { node in
                    topicRow(node)
                }
            } label: {
                sectionHeader("Notes", icon: "doc.text", count: noteNodes.count)
            }
        }
    }

    @ViewBuilder
    private var filesSection: some View {
        let fileNodes = effectiveNodes.filter {
            (!$0.attachments.isEmpty || !$0.links.isEmpty) && matchesQuery($0.title)
        }
        if !fileNodes.isEmpty {
            DisclosureGroup(isExpanded: $expandFiles) {
                ForEach(fileNodes) { node in
                    topicRow(node, subtitle: "\(node.attachments.count) file · \(node.links.count) link")
                }
            } label: {
                sectionHeader("Files & Links", icon: "paperclip", count: fileNodes.count)
            }
        }
    }

    @ViewBuilder
    private var pilotMailSection: some View {
        let mailNodes = effectiveNodes.filter {
            (!$0.emails.isEmpty || !$0.mailFolders.isEmpty || !$0.calendarEvents.isEmpty) && matchesQuery($0.title)
        }
        if !mailNodes.isEmpty {
            DisclosureGroup(isExpanded: $expandPilotMail) {
                ForEach(mailNodes) { node in
                    let total = node.emails.count + node.mailFolders.count + node.calendarEvents.count
                    topicRow(node, subtitle: "\(total) linked")
                }
            } label: {
                sectionHeader("PilotMail", icon: "envelope.fill", count: mailNodes.count)
            }
        }
    }

    @ViewBuilder
    private var elementsSection: some View {
        let bCount = controller.map.boundaries.count
        let cCount = controller.map.nodes.values.filter(\.isCallout).count
        let sCount = controller.map.summaries.count
        let fCount = controller.map.floatingRootIDs.count
        let rCount = controller.map.relationships.count
        let total = bCount + cCount + sCount + fCount + rCount

        if total > 0 {
            DisclosureGroup(isExpanded: $expandElements) {
                ForEach(controller.map.boundaries) { b in
                    if let n = controller.map.nodes[b.topicID] {
                        topicRow(n, subtitle: "Boundary: \(b.label ?? b.shape.displayName)")
                    }
                }
                ForEach(controller.map.relationships) { rel in
                    Button {
                        controller.selectRelationship(rel.id)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.triangle.swap").font(.caption2).foregroundStyle(.secondary)
                            Text(rel.label?.isEmpty == false ? rel.label! : "Relationship Arrow")
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
                ForEach(effectiveNodes.filter(\.isCallout)) { n in
                    topicRow(n, subtitle: "Callout")
                }
                ForEach(effectiveNodes.filter(\.isSummary)) { n in
                    topicRow(n, subtitle: "Summary")
                }
                ForEach(controller.map.floatingRootIDs, id: \.self) { fid in
                    if let n = controller.map.nodes[fid] {
                        topicRow(n, subtitle: "Floating Topic")
                    }
                }
            } label: {
                sectionHeader("Map Elements", icon: "square.on.square", count: total)
            }
        }
    }

    // MARK: - Helpers

    private func topicRow(_ node: TopicNode, subtitle: String? = nil) -> some View {
        Button {
            jumpTo(node.id)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(node.title)
                    .font(.system(size: 11.5))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func sectionHeader(_ title: String, icon: String, count: Int) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(Color.accentColor)
                .frame(width: 14)
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
            Spacer()
            countBadge(count)
        }
    }

    private func countBadge(_ count: Int) -> some View {
        Text("\(count)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Color.primary.opacity(0.06), in: Capsule())
    }

    private func jumpTo(_ nodeID: UUID) {
        if controller.viewMode == .map || controller.viewMode == .split {
            controller.focusTopic(nodeID)
        } else {
            controller.select(nodeID)
        }
    }
}
