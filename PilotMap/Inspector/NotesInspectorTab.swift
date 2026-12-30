import SwiftUI
import PilotMapCore

// MARK: - Notes Tab (Rich Markdown Editor + Preview)

struct NotesInspectorTab: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode
    @State private var draft: String = ""
    @State private var isPreview: Bool = false
    @State private var lastSyncedNodeID: UUID?
    @State private var suppressNotesPush: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 6) {
                Button { insert("**", "**") } label: { Text("B").font(.system(size: 12, weight: .bold)) }
                    .buttonStyle(.borderless).help("Bold").accessibilityLabel("Bold")
                Button { insert("*", "*") } label: { Text("I").font(.system(size: 12).italic()) }
                    .buttonStyle(.borderless).help("Italic").accessibilityLabel("Italic")
                Button { insertLinePrefix("## ") } label: { Text("H").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(.borderless).help("Heading").accessibilityLabel("Heading")
                Button { insertLinePrefix("- ") } label: { Image(systemName: "list.bullet") }
                    .buttonStyle(.borderless).help("Bullet List").accessibilityLabel("Bullet List")
                Button { insertLinePrefix("- [ ] ") } label: { Image(systemName: "checklist") }
                    .buttonStyle(.borderless).help("Checklist").accessibilityLabel("Checklist")
                Button { insert("`", "`") } label: { Image(systemName: "chevron.left.forwardslash.chevron.right") }
                    .buttonStyle(.borderless).help("Code").accessibilityLabel("Inline Code")
                Spacer()
                Button(isPreview ? "Edit" : "Preview") {
                    isPreview.toggle()
                }
                .font(.caption)
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)

            Divider()

            if isPreview {
                ScrollView {
                    if let attributed = try? AttributedString(markdown: draft, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                        Text(attributed)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .textSelection(.enabled)
                    } else {
                        Text(draft.isEmpty ? "No notes yet." : draft)
                            .foregroundStyle(draft.isEmpty ? .secondary : .primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .textSelection(.enabled)
                    }
                }
            } else {
                TextEditor(text: $draft)
                    .font(.system(size: 13))
                    .padding(6)
                    .onChange(of: draft) { _, newValue in
                        if suppressNotesPush {
                            suppressNotesPush = false
                            return
                        }
                        controller.updateNotes(for: node.id, markdown: newValue)
                    }
            }
        }
        .onAppear {
            lastSyncedNodeID = node.id
            let incoming = node.notesMarkdown ?? ""
            if draft != incoming {
                suppressNotesPush = true
                draft = incoming
            }
        }
        .onChange(of: node.id) { _, newID in
            lastSyncedNodeID = newID
            let incoming = node.notesMarkdown ?? ""
            if draft != incoming {
                suppressNotesPush = true
                draft = incoming
            }
        }
        .onChange(of: node.notesMarkdown) { _, newNotes in
            guard lastSyncedNodeID == node.id else { return }
            let incoming = newNotes ?? ""
            if draft != incoming {
                suppressNotesPush = true
                draft = incoming
            }
        }
    }

    private func insert(_ prefix: String, _ suffix: String) {
        draft += "\(prefix)text\(suffix)"
        controller.updateNotes(for: node.id, markdown: draft)
    }

    private func insertLinePrefix(_ prefix: String) {
        if !draft.isEmpty && !draft.hasSuffix("\n") {
            draft += "\n"
        }
        draft += prefix
        controller.updateNotes(for: node.id, markdown: draft)
    }
}

