import SwiftUI
import PilotMapCore

// MARK: - 5.4 Icon Board View

struct IconBoardView: View {
    @Bindable var controller: MapDocumentController
    @State private var selectedCategory: String = "All"
    @State private var showUnmarked: Bool = true
    @State private var targetedColumnID: String?

    private var filteredNodes: [TopicNode] {
        controller.map.nodes.values
            .filter { !controller.filterResult.hiddenIDs.contains($0.id) }
            .map { controller.smartRulesResult.effectiveNode($0) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var columns: [TopicIconItem] {
        let base = selectedCategory == "All"
            ? TopicIconCatalog.all
            : TopicIconCatalog.all.filter { $0.category == selectedCategory }
        let usedIDs = Set(filteredNodes.flatMap(\.icons))
        // Show all icons in the selected category (so users can drag into empty columns) or all used icons when "All"
        if selectedCategory == "All" {
            let used = base.filter { usedIDs.contains($0.id) }
            return used.isEmpty ? Array(base.prefix(5)) : used
        }
        return base
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                Label("Icon View", systemImage: "square.grid.2x2")
                    .font(.headline)

                Picker("Category", selection: $selectedCategory) {
                    Text("Active").tag("All")
                    ForEach(TopicIconCatalog.categories, id: \.self) { cat in
                        Text(cat).tag(cat)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 260)

                Toggle("Show Unmarked", isOn: $showUnmarked)
                    .controlSize(.small)

                Spacer()

                Text("Drag cards between columns to change icons")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.bar)

            Divider()

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(columns) { icon in
                        let items = filteredNodes.filter { $0.icons.contains(icon.id) }
                        boardColumn(
                            columnKey: icon.id,
                            title: icon.label,
                            symbol: icon.symbolName,
                            tint: Color(hex: icon.tintHex),
                            items: items,
                            sourceIcon: icon.id
                        )
                    }

                    if showUnmarked {
                        let unmarked = filteredNodes.filter { node in
                            if selectedCategory == "All" { return node.icons.isEmpty }
                            let catIDs = Set(columns.map(\.id))
                            return node.icons.allSatisfy { !catIDs.contains($0) }
                        }
                        boardColumn(
                            columnKey: "__unmarked__",
                            title: "Unmarked",
                            symbol: "circle.dashed",
                            tint: .secondary,
                            items: unmarked,
                            sourceIcon: nil
                        )
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
        }
    }

    @ViewBuilder
    private func boardColumn(
        columnKey: String,
        title: String,
        symbol: String,
        tint: Color,
        items: [TopicNode],
        sourceIcon: String?
    ) -> some View {
        let isTargeted = (targetedColumnID == columnKey)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text("\(items.count)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    controller.addTopicWithIcon(sourceIcon)
                } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Add topic to \(title)")
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 8) {
                    ForEach(items) { node in
                        BoardTopicCard(
                            controller: controller,
                            node: node,
                            dragPayload: "ICON|\(node.id.uuidString)|\(sourceIcon ?? "")"
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 248)
        .frame(minHeight: 260, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isTargeted ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isTargeted ? 2 : 1)
        )
        .dropDestination(for: String.self) { payloads, _ in
            guard let raw = payloads.first else { return false }
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, parts[0] == "ICON", let nodeID = UUID(uuidString: parts[1]) else { return false }
            let oldIcon = parts[2].isEmpty ? nil : parts[2]
            controller.moveNodeIcon(nodeID, from: oldIcon, to: sourceIcon)
            return true
        } isTargeted: { targeted in
            if targeted { targetedColumnID = columnKey }
            else if targetedColumnID == columnKey { targetedColumnID = nil }
        }
    }
}

// MARK: - 5.4 Tag Board View

struct TagBoardView: View {
    @Bindable var controller: MapDocumentController
    @State private var tagScope: Int = 0 // 0=All, 1=#Tags, 2=@People
    @State private var showUntagged: Bool = true
    @State private var newTagDraft: String = ""
    @State private var extraColumns: [String] = []
    @State private var targetedColumnID: String?

    private var filteredNodes: [TopicNode] {
        controller.map.nodes.values
            .filter { !controller.filterResult.hiddenIDs.contains($0.id) }
            .map { controller.smartRulesResult.effectiveNode($0) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var allColumns: [String] {
        var seen = Set<String>()
        var combined: [String] = []
        for tag in controller.map.allTags(smartRulesResult: controller.smartRulesResult) + extraColumns {
            let lower = tag.lowercased()
            guard !seen.contains(lower) else { continue }
            seen.insert(lower)
            if tagScope == 1 && !tag.hasPrefix("#") { continue }
            if tagScope == 2 && !tag.hasPrefix("@") { continue }
            combined.append(tag)
        }
        return combined.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label("Tag View", systemImage: "tag")
                    .font(.headline)

                Picker("Scope", selection: $tagScope) {
                    Text("All").tag(0)
                    Text("#Tags").tag(1)
                    Text("@People").tag(2)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 200)

                Toggle("Show Untagged", isOn: $showUntagged)
                    .controlSize(.small)

                Spacer()

                HStack(spacing: 5) {
                    TextField("New #tag / @person", text: $newTagDraft)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .frame(width: 150)
                        .onSubmit(addColumn)
                    Button("Add Column", action: addColumn)
                        .controlSize(.small)
                        .disabled(newTagDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.bar)

            Divider()

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(allColumns, id: \.self) { tag in
                        let items = filteredNodes.filter { n in
                            n.tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
                        }
                        tagColumn(
                            columnKey: tag.lowercased(),
                            title: tag,
                            tint: tag.hasPrefix("@") ? .blue : .teal,
                            symbol: tag.hasPrefix("@") ? "person.crop.circle" : "number",
                            items: items,
                            targetTag: tag
                        )
                    }

                    if showUntagged {
                        let untagged = filteredNodes.filter { n in
                            if tagScope == 0 { return n.tags.isEmpty }
                            if tagScope == 1 { return !n.tags.contains { $0.hasPrefix("#") } }
                            return !n.tags.contains { $0.hasPrefix("@") }
                        }
                        tagColumn(
                            columnKey: "__untagged__",
                            title: "Untagged",
                            tint: .secondary,
                            symbol: "tag.slash",
                            items: untagged,
                            targetTag: nil
                        )
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))
        }
    }

    private func addColumn() {
        let trimmed = newTagDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let norm = (trimmed.hasPrefix("#") || trimmed.hasPrefix("@")) ? trimmed : "#\(trimmed)"
        if !extraColumns.contains(where: { $0.caseInsensitiveCompare(norm) == .orderedSame }) {
            extraColumns.append(norm)
        }
        newTagDraft = ""
    }

    @ViewBuilder
    private func tagColumn(
        columnKey: String,
        title: String,
        tint: Color,
        symbol: String,
        items: [TopicNode],
        targetTag: String?
    ) -> some View {
        let isTargeted = (targetedColumnID == columnKey)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(tint == .secondary ? .primary : tint)
                    .lineLimit(1)
                Text("\(items.count)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    controller.addTopicWithTag(targetTag)
                } label: {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Add topic with \(title)")
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 8) {
                    ForEach(items) { node in
                        BoardTopicCard(
                            controller: controller,
                            node: node,
                            dragPayload: "TAG|\(node.id.uuidString)|\(targetTag ?? "")"
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 248)
        .frame(minHeight: 260, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.9), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isTargeted ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: isTargeted ? 2 : 1)
        )
        .dropDestination(for: String.self) { payloads, _ in
            guard let raw = payloads.first else { return false }
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3, parts[0] == "TAG", let nodeID = UUID(uuidString: parts[1]) else { return false }
            let oldTag = parts[2].isEmpty ? nil : parts[2]
            controller.moveNodeTag(nodeID, from: oldTag, to: targetTag)
            return true
        } isTargeted: { targeted in
            if targeted { targetedColumnID = columnKey }
            else if targetedColumnID == columnKey { targetedColumnID = nil }
        }
    }
}

// MARK: - Shared Board Topic Card

private struct BoardTopicCard: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode
    let dragPayload: String

    private var isSelected: Bool { controller.selectedIDs.contains(node.id) }
    private var isDimmed: Bool { controller.filterResult.dimmedIDs.contains(node.id) }
    private var branchColor: Color {
        Color(hex: controller.map.effectiveBranchHex(of: node.id, theme: controller.activeTheme))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 6) {
                if let task = node.task {
                    Button {
                        controller.toggleTaskDone(for: node.id)
                    } label: {
                        Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 13))
                            .foregroundStyle(task.isDone ? .green : branchColor)
                    }
                    .buttonStyle(.plain)
                }
                Text(node.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .strikethrough(node.task?.isDone == true)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            let crumb = controller.map.breadcrumb(to: node.id).dropLast()
            if !crumb.isEmpty {
                Text(crumb.joined(separator: " › "))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            if !node.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(node.tags, id: \.self) { tag in
                            Text(tag)
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(tag.hasPrefix("@") ? .blue : .teal)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background((tag.hasPrefix("@") ? Color.blue : Color.teal).opacity(0.14), in: Capsule())
                        }
                    }
                }
            }

            let visibleProps = node.properties.filter(\.showOnTopic)
            if !visibleProps.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(visibleProps.prefix(3)) { prop in
                        let disp = controller.propertyEvaluation.result(nodeID: node.id, propertyID: prop.id)?.displayText ?? prop.value
                        HStack {
                            Text(prop.name).foregroundStyle(.secondary)
                            Spacer()
                            Text(disp).fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.system(size: 10))
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(branchColor)
                .frame(width: 3)
                .padding(.vertical, 5)
                .padding(.leading, 1)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.10), lineWidth: isSelected ? 2 : 0.8)
        )
        .opacity(isDimmed ? 0.28 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            controller.viewMode = .map
            controller.focusTopic(node.id)
        }
        .onTapGesture(count: 1) {
            controller.select(node.id)
        }
        .draggable(dragPayload)
    }
}
