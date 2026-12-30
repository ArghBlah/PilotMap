import SwiftUI
import PilotMapCore

struct MobileOutlineView: View {
    let map: MindMapData
    @Binding var selectedNodeID: UUID?
    let onEditTopic: (UUID) -> Void
    let onToggleDone: (UUID) -> Void
    let onToggleCollapse: (UUID) -> Void
    let onAddChild: (UUID) -> Void
    let onDelete: (UUID) -> Void

    private struct Row: Identifiable {
        let id: UUID
        let node: TopicNode
        let depth: Int
        let hasChildren: Bool
    }

    private var rows: [Row] {
        var result: [Row] = []
        var visited = Set<UUID>()
        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let node = map.nodes[id] else { return }
            visited.insert(id)
            result.append(Row(id: id, node: node, depth: depth, hasChildren: !node.childIDs.isEmpty))
            if !node.isCollapsed {
                for cid in node.childIDs {
                    walk(cid, depth: depth + 1)
                }
            }
        }
        walk(map.rootID, depth: 0)
        for fid in map.floatingRootIDs {
            walk(fid, depth: 0)
        }
        return result
    }

    var body: some View {
        List {
            ForEach(rows) { row in
                HStack(spacing: 8) {
                    Spacer()
                        .frame(width: CGFloat(min(row.depth, 6)) * 18)

                    if row.hasChildren {
                        Button {
                            onToggleCollapse(row.id)
                        } label: {
                            Image(systemName: row.node.isCollapsed ? "chevron.right" : "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 22, height: 22)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Circle()
                            .fill(Color.secondary.opacity(0.35))
                            .frame(width: 5, height: 5)
                            .frame(width: 22, height: 22)
                    }

                    if let task = row.node.task {
                        Button {
                            onToggleDone(row.id)
                        } label: {
                            Image(systemName: task.isDone ? "checkmark.circle.fill" : (task.isMilestone ? "diamond" : "circle"))
                                .foregroundStyle(task.isDone ? Color.green : (task.isMilestone ? Color.orange : Color.secondary))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        selectedNodeID = row.id
                        onEditTopic(row.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.node.title)
                                .font(row.depth == 0 ? .headline : .body)
                                .strikethrough(row.node.task?.isDone == true || row.node.style?.isStrikethrough == true)
                                .foregroundStyle(row.node.task?.isDone == true ? .secondary : .primary)
                            if hasMeta(row.node) {
                                HStack(spacing: 8) {
                                    if !(row.node.notesMarkdown?.isEmpty ?? true) {
                                        Label("Note", systemImage: "doc.text")
                                    }
                                    if !row.node.attachments.isEmpty {
                                        Label("\(row.node.attachments.count)", systemImage: "paperclip")
                                    }
                                    if !row.node.emails.isEmpty {
                                        Label("\(row.node.emails.count)", systemImage: "envelope")
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    .buttonStyle(.plain)
                }
                .listRowBackground(selectedNodeID == row.id ? Color.accentColor.opacity(0.10) : Color.clear)
                .swipeActions(edge: .leading) {
                    Button {
                        onAddChild(row.id)
                    } label: {
                        Label("Subtopic", systemImage: "plus")
                    }
                    .tint(.blue)
                }
                .swipeActions(edge: .trailing) {
                    if row.id != map.rootID {
                        Button(role: .destructive) {
                            onDelete(row.id)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private func hasMeta(_ node: TopicNode) -> Bool {
        !(node.notesMarkdown?.isEmpty ?? true) || !node.attachments.isEmpty || !node.emails.isEmpty
    }
}
