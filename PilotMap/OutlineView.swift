import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PilotMapCore

private struct OutlineRowData: Identifiable {
    let id: UUID
    let node: TopicNode
    let depth: Int
    let colorIndex: Int
    let hasChildren: Bool
    let hiddenCount: Int
}

struct OutlineView: View {
    @Bindable var controller: MapDocumentController
    @State private var dropTargetID: UUID?
    @FocusState private var focusedEditID: UUID?
    @State private var draftText: String = ""

    private var rows: [OutlineRowData] {
        var result: [OutlineRowData] = []
        var visited = Set<UUID>()
        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let rawNode = controller.map.nodes[id] else { return }
            if id != controller.map.rootID && controller.filterResult.hiddenIDs.contains(id) { return }
            visited.insert(id)
            let node = controller.smartRulesResult.effectiveNode(rawNode)
            let hasKids = !node.childIDs.isEmpty
            let hidden = controller.map.hiddenDescendantCount(of: id)
            let colorIdx = controller.map.effectiveBranchColorIndex(of: id)
            result.append(OutlineRowData(id: id, node: node, depth: depth, colorIndex: colorIdx, hasChildren: hasKids, hiddenCount: hidden))
            guard !node.isCollapsed else { return }
            for cid in node.childIDs {
                walk(cid, depth: depth + 1)
            }
        }
        walk(controller.map.rootID, depth: 0)
        return result
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows) { row in
                        outlineRow(row)
                            .id(row.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: controller.editingNodeID) { _, newValue in
                if let id = newValue, let title = controller.map.nodes[id]?.title {
                    draftText = title
                    DispatchQueue.main.async {
                        focusedEditID = id
                    }
                } else {
                    focusedEditID = nil
                }
            }
            .onChange(of: controller.primarySelectedID) { _, newValue in
                if let id = newValue {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.tab) {
            guard controller.editingNodeID == nil else { return .ignored }
            controller.addChild(beginEdit: true)
            return .handled
        }
        .onKeyPress(.return) {
            guard controller.editingNodeID == nil else { return .ignored }
            controller.addSibling(beginEdit: true)
            return .handled
        }
        .onKeyPress(.space) {
            guard controller.editingNodeID == nil else { return .ignored }
            controller.beginEditing()
            return .handled
        }
        .onKeyPress(.delete) {
            guard controller.editingNodeID == nil else { return .ignored }
            controller.deleteSelected()
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard controller.editingNodeID == nil else { return .ignored }
            moveLinearSelection(by: -1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard controller.editingNodeID == nil else { return .ignored }
            moveLinearSelection(by: 1)
            return .handled
        }
    }

    private func moveLinearSelection(by delta: Int) {
        let list = rows
        guard !list.isEmpty else { return }
        let current = controller.primarySelectedID ?? controller.map.rootID
        guard let idx = list.firstIndex(where: { $0.id == current }) else {
            controller.select(list[0].id)
            return
        }
        let next = min(max(0, idx + delta), list.count - 1)
        controller.select(list[next].id)
    }

    @ViewBuilder
    private func outlineRow(_ row: OutlineRowData) -> some View {
        let isSelected = controller.selectedIDs.contains(row.id)
        let isEditing = controller.editingNodeID == row.id
        let isDropTarget = dropTargetID == row.id
        let branchColor = row.depth == 0 ? Color.accentColor : MapPalette.swiftUIColor(for: row.colorIndex)

        HStack(spacing: 6) {
            // Indentation guides
            if row.depth > 0 {
                Color.clear
                    .frame(width: CGFloat(row.depth) * 18)
            }

            // Disclosure chevron
            if row.hasChildren && row.depth > 0 {
                Button {
                    controller.toggleCollapse([row.id])
                } label: {
                    Image(systemName: row.node.isCollapsed ? "chevron.right" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.node.isCollapsed ? "Expand \(row.node.title)" : "Collapse \(row.node.title)")
            } else {
                Circle()
                    .fill(branchColor)
                    .frame(width: row.depth == 0 ? 9 : 6, height: row.depth == 0 ? 9 : 6)
                    .frame(width: 16, height: 16)
            }

            // Task completion toggle
            if let task = row.node.task, !isEditing {
                Button {
                    controller.toggleTaskDone(for: row.id)
                } label: {
                    Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 13))
                        .foregroundStyle(task.isDone ? Color.green : branchColor)
                }
                .buttonStyle(.plain)
                .help(task.isDone ? "Mark Not Done" : "Mark Done")
                .accessibilityLabel(task.isDone ? "Mark \(row.node.title) not done" : "Mark \(row.node.title) done")
            }

            // Title or inline TextField
            if isEditing {
                TextField("Topic title", text: $draftText)
                    .textFieldStyle(.plain)
                    .font(.system(size: row.depth == 0 ? 15 : 13, weight: row.depth <= 1 ? .semibold : .regular))
                    .focused($focusedEditID, equals: row.id)
                    .onSubmit {
                        controller.commitEdit(row.id, newTitle: draftText)
                    }
                    .onExitCommand {
                        controller.cancelEdit()
                    }
                    .onChange(of: focusedEditID) { oldVal, newVal in
                        if oldVal == row.id && newVal != row.id && controller.editingNodeID == row.id {
                            controller.commitEdit(row.id, newTitle: draftText)
                        }
                    }
            } else {
                Text(row.node.title)
                    .font(.system(size: row.depth == 0 ? 15 : 13, weight: row.depth == 0 ? .bold : (row.depth == 1 ? .semibold : .regular)))
                    .strikethrough(row.node.task?.isDone == true || row.node.style?.isStrikethrough == true)
                    .foregroundStyle(row.node.task?.isDone == true ? .secondary : .primary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Subtle content indicators
            if !isEditing {
                let hasNotes = !(row.node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                HStack(spacing: 4) {
                    if hasNotes {
                        Image(systemName: "doc.text").help("Has notes")
                    }
                    if !row.node.attachments.isEmpty {
                        Image(systemName: "paperclip").help("\(row.node.attachments.count) attached file(s)")
                    }
                    if !row.node.emails.isEmpty {
                        Image(systemName: "envelope.fill").foregroundStyle(.indigo).help("\(row.node.emails.count) embedded email(s)")
                    }
                    if !row.node.mailFolders.isEmpty {
                        Image(systemName: "folder.fill").foregroundStyle(.teal).help("\(row.node.mailFolders.count) linked mail folder(s)")
                    }
                    if !row.node.calendarEvents.isEmpty {
                        Image(systemName: "calendar").foregroundStyle(.purple).help("\(row.node.calendarEvents.count) linked calendar event(s)")
                    }
                    if !row.node.properties.isEmpty {
                        let firstText = row.node.properties.first.flatMap { p in
                            controller.propertyEvaluation.result(nodeID: row.id, propertyID: p.id)?.displayText
                        }
                        HStack(spacing: 2) {
                            Image(systemName: "tablecells")
                            if row.node.properties.count == 1, let firstText, !firstText.isEmpty {
                                Text(firstText).lineLimit(1)
                            } else {
                                Text("\(row.node.properties.count)")
                            }
                        }
                        .foregroundStyle(.teal)
                        .help("\(row.node.properties.count) custom propert\(row.node.properties.count == 1 ? "y" : "ies")")
                    }
                }
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            }

            if row.node.isCollapsed && row.hiddenCount > 0 {
                Text("+\(row.hiddenCount)")
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(branchColor.opacity(0.18), in: Capsule())
                    .foregroundStyle(branchColor)
            }

            if isSelected && !isEditing {
                Button {
                    controller.addChild(to: row.id, beginEdit: true)
                } label: {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Add Subtopic (Tab)")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, row.depth == 0 ? 7 : 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isDropTarget ? Color.accentColor.opacity(0.22) : (isSelected ? Color.accentColor.opacity(0.13) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(isDropTarget ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .opacity(controller.filterResult.dimmedIDs.contains(row.id) ? 0.28 : 1.0)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            controller.beginEditing(row.id)
        }
        .onTapGesture(count: 1) {
            let flags = NSEvent.modifierFlags
            let extending = flags.contains(.command) || flags.contains(.shift)
            controller.select(row.id, extending: extending)
        }
        .draggable(row.id.uuidString) {
            HStack(spacing: 6) {
                Circle().fill(branchColor).frame(width: 7, height: 7)
                Text(row.node.title).font(.system(size: 12, weight: .medium))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        }
        .dropDestination(for: String.self) { items, _ in
            guard let first = items.first, let draggedID = UUID(uuidString: first) else { return false }
            let movingIDs: [UUID]
            if controller.selectedIDs.contains(draggedID) {
                movingIDs = controller.map.topLevelIDs(from: controller.selectedIDs)
            } else {
                movingIDs = [draggedID]
            }
            return controller.reparent(ids: movingIDs, to: row.id)
        } isTargeted: { targeted in
            if targeted {
                dropTargetID = row.id
            } else if dropTargetID == row.id {
                dropTargetID = nil
            }
        }
        .contextMenu {
            Button("Add Subtopic") { controller.addChild(to: row.id, beginEdit: true) }
            if row.depth > 0 {
                Button("Add Sibling") { controller.addSibling(of: row.id, beginEdit: true) }
            }
            Button("Edit Title") { controller.beginEditing(row.id) }
            if row.hasChildren && row.depth > 0 {
                Button(row.node.isCollapsed ? "Expand Branch" : "Collapse Branch") {
                    controller.toggleCollapse([row.id])
                }
            }
            if row.depth > 0 {
                Divider()
                Button("Duplicate") {
                    controller.select(row.id)
                    controller.duplicateSelected()
                }
                Button("Copy") {
                    controller.select(row.id)
                    controller.copySelectedToPasteboard()
                }
                Button("Paste as Subtopic") {
                    controller.select(row.id)
                    controller.pasteFromPasteboard()
                }
                Divider()
                Button("Delete", role: .destructive) {
                    controller.deleteNode(row.id)
                }
            } else {
                Divider()
                Button("Paste as Subtopic") {
                    controller.select(row.id)
                    controller.pasteFromPasteboard()
                }
            }
        }
    }
}
