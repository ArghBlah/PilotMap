import SwiftUI
import AppKit
import PilotMapCore

struct InspectorView: View {
    @Bindable var controller: MapDocumentController
    @Bindable var library: LibraryManager

    var body: some View {
        VStack(spacing: 0) {
            if let rel = controller.selectedRelationship {
                relationshipEditor(rel)
            } else if let node = controller.primaryNode {
                Picker("Inspector", selection: $controller.inspectorTab) {
                    ForEach(InspectorTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider()

                switch controller.inspectorTab {
                case .style:
                    ScrollView {
                        StyleInspectorTab(controller: controller, node: node)
                            .padding(12)
                    }
                case .data:
                    ScrollView {
                        PropertiesInspectorTab(controller: controller, node: node)
                            .padding(12)
                    }
                case .notes:
                    NotesInspectorTab(controller: controller, node: node)
                case .files:
                    ScrollView {
                        FilesInspectorTab(controller: controller, node: node)
                            .padding(12)
                    }
                case .task:
                    ScrollView {
                        TaskAndLinksInspectorTab(controller: controller, library: library, node: node)
                            .padding(12)
                    }
                }
            } else {
                ContentUnavailableView("No Topic Selected", systemImage: "cursorarrow.click", description: Text("Select a topic or relationship arrow to edit its properties."))
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Relationship Editor

    @ViewBuilder
    private func relationshipEditor(_ rel: MapRelationship) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Relationship", systemImage: "arrow.triangle.swap")
                    .font(.headline)
                Spacer()
                Button {
                    controller.selectedRelationshipID = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Label").font(.caption).foregroundStyle(.secondary)
                TextField(
                    "Optional label",
                    text: Binding(
                        get: { rel.label ?? "" },
                        set: { controller.updateRelationship(rel.id, label: $0, colorHex: rel.colorHex, isDashed: rel.isDashed, arrowStyle: rel.arrowStyle) }
                    )
                )
                .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Arrows").font(.caption).foregroundStyle(.secondary)
                Picker("Arrows", selection: Binding(
                    get: { rel.arrowStyle },
                    set: { controller.updateRelationship(rel.id, label: rel.label, colorHex: rel.colorHex, isDashed: rel.isDashed, arrowStyle: $0) }
                )) {
                    ForEach(RelationshipArrowStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .labelsHidden()
            }

            Toggle("Dashed Line", isOn: Binding(
                get: { rel.isDashed },
                set: { controller.updateRelationship(rel.id, label: rel.label, colorHex: rel.colorHex, isDashed: $0, arrowStyle: rel.arrowStyle) }
            ))

            VStack(alignment: .leading, spacing: 6) {
                Text("Color").font(.caption).foregroundStyle(.secondary)
                swatchRow(selectedHex: rel.colorHex ?? "#E05752") { hex in
                    controller.updateRelationship(rel.id, label: rel.label, colorHex: hex, isDashed: rel.isDashed, arrowStyle: rel.arrowStyle)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Tip: Drag the start, midpoint, or tip handles on the canvas to adjust arrow angles and avoid overlaps.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button {
                    controller.resetRelationshipGeometry(rel.id)
                } label: {
                    Label("Reset Curve & Angles", systemImage: "arrow.counterclockwise")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!rel.hasCustomGeometry)
            }

            Spacer()

            Button(role: .destructive) {
                controller.deleteRelationship(rel.id)
            } label: {
                Label("Delete Relationship", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .padding(14)
    }
}

// MARK: - Style Tab

private struct StyleInspectorTab: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode

    private var style: TopicStyle { node.style ?? TopicStyle() }
    private var boundary: MapBoundary? { controller.map.boundary(for: node.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Format Painter quick bar
            HStack(spacing: 6) {
                Button {
                    controller.toggleFormatPainter()
                } label: {
                    Label(controller.isFormatPainterActive ? "Cancel Painter" : "Format Painter", systemImage: "paintbrush.pointed")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .tint(controller.isFormatPainterActive ? .accentColor : nil)

                Spacer()

                Button("Reset") {
                    controller.resetSelectedStyle()
                }
                .font(.caption)
                .buttonStyle(.bordered)
                .disabled(node.style == nil)
            }

            // Shape
            section("Topic Shape") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 6)], spacing: 6) {
                    ForEach(TopicShape.allCases) { shape in
                        let active = style.shape == shape
                        Button {
                            controller.updateSelectedStyle(actionName: "Change Shape") { $0.shape = shape }
                        } label: {
                            Text(shape.displayName)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .background(active ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Colors
            section("Colors") {
                HStack(spacing: 12) {
                    colorPickerItem("Fill", hex: style.fillHex, fallback: node.parentID == nil ? controller.activeTheme.rootFillHex : controller.activeTheme.nodeFillHex) { hex in
                        controller.updateSelectedStyle(actionName: "Change Fill") { $0.fillHex = hex }
                    }
                    colorPickerItem("Border", hex: style.strokeHex, fallback: controller.activeTheme.nodeBorderHex) { hex in
                        controller.updateSelectedStyle(actionName: "Change Border") { $0.strokeHex = hex }
                    }
                    colorPickerItem("Text", hex: style.textHex, fallback: node.parentID == nil ? controller.activeTheme.rootTextHex : controller.activeTheme.nodeTextHex) { hex in
                        controller.updateSelectedStyle(actionName: "Change Text Color") { $0.textHex = hex }
                    }
                }
                HStack {
                    Text("Border Width").font(.caption).foregroundStyle(.secondary)
                    Slider(
                        value: Binding(
                            get: { style.borderWidth ?? 1.2 },
                            set: { v in controller.updateSelectedStyle(actionName: "Border Width") { $0.borderWidth = v } }
                        ),
                        in: 0...5,
                        step: 0.5
                    )
                    Text(String(format: "%.1f", style.borderWidth ?? 1.2))
                        .font(.caption.monospacedDigit())
                        .frame(width: 24)
                }
            }

            // Font
            section("Font") {
                Picker("Family", selection: Binding(
                    get: { style.fontFamily ?? .system },
                    set: { f in controller.updateSelectedStyle(actionName: "Change Font") { $0.fontFamily = f } }
                )) {
                    ForEach(TopicFontFamily.allCases) { fam in
                        Text(fam.displayName).tag(fam)
                    }
                }
                .labelsHidden()

                HStack {
                    Stepper(
                        value: Binding(
                            get: { style.fontSize ?? (node.parentID == nil ? 16 : 13) },
                            set: { sz in controller.updateSelectedStyle(actionName: "Font Size") { $0.fontSize = sz } }
                        ),
                        in: 10...28,
                        step: 1
                    ) {
                        Text("\(Int(style.fontSize ?? (node.parentID == nil ? 16 : 13))) pt")
                            .font(.caption.monospacedDigit())
                    }
                    Spacer()
                    HStack(spacing: 5) {
                        Toggle(isOn: Binding(
                            get: { style.isBold ?? (node.parentID == nil) },
                            set: { b in controller.updateSelectedStyle(actionName: "Bold") { $0.isBold = b } }
                        )) {
                            Text("B").font(.system(size: 12, weight: .bold))
                        }
                        .toggleStyle(.button)
                        .help("Bold")

                        Toggle(isOn: Binding(
                            get: { style.isItalic ?? false },
                            set: { i in controller.updateSelectedStyle(actionName: "Italic") { $0.isItalic = i } }
                        )) {
                            Text("I").font(.system(size: 12).italic())
                        }
                        .toggleStyle(.button)
                        .help("Italic")

                        Toggle(isOn: Binding(
                            get: { style.isStrikethrough ?? false },
                            set: { s in controller.updateSelectedStyle(actionName: "Strikethrough") { $0.isStrikethrough = s } }
                        )) {
                            Text("S").font(.system(size: 12)).strikethrough()
                        }
                        .toggleStyle(.button)
                        .help("Strikethrough")
                    }
                }
            }

            // Branch line
            if node.parentID != nil {
                section("Branch Line") {
                    Picker("Style", selection: Binding(
                        get: { style.branchLineStyle ?? controller.activeTheme.defaultBranchStyle },
                        set: { ls in controller.updateSelectedStyle(actionName: "Branch Style") { $0.branchLineStyle = ls } }
                    )) {
                        ForEach(BranchLineStyle.allCases) { ls in
                            Text(ls.displayName).tag(ls)
                        }
                    }
                    .labelsHidden()

                    HStack {
                        Toggle("Dashed", isOn: Binding(
                            get: { style.branchDashed ?? false },
                            set: { d in controller.updateSelectedStyle(actionName: "Dashed Branch") { $0.branchDashed = d } }
                        ))
                        Spacer()
                        ColorPicker("", selection: Binding(
                            get: { Color(hex: style.branchColorHex ?? controller.map.effectiveBranchHex(of: node.id, theme: controller.activeTheme)) },
                            set: { c in controller.updateSelectedStyle(actionName: "Branch Color") { $0.branchColorHex = c.toHexString() } }
                        ))
                        .labelsHidden()
                    }
                }

                section("Branch Layout (Mixed)") {
                    Picker("Sub-Layout", selection: Binding(
                        get: { node.subLayout },
                        set: { next in controller.setSubLayout(next, on: controller.selectedIDs) }
                    )) {
                        Text("Inherit Map Layout").tag(Optional<MapLayoutKind>.none)
                        Divider()
                        ForEach(MapLayoutKind.mixedSubLayoutOptions) { kind in
                            Label(kind.displayName, systemImage: kind.symbolName).tag(Optional(kind))
                        }
                    }
                    .labelsHidden()
                    Text("Override how this branch's subtopics are arranged inside any map.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // Boundary
            section("Boundary") {
                Toggle("Show Boundary Around Branch", isOn: Binding(
                    get: { boundary != nil },
                    set: { enabled in
                        if enabled && boundary == nil {
                            controller.toggleBoundaryOnSelected()
                        } else if !enabled, let b = boundary {
                            controller.removeBoundary(b.id)
                        }
                    }
                ))
                if let b = boundary {
                    TextField(
                        "Boundary label",
                        text: Binding(
                            get: { b.label ?? "" },
                            set: { controller.updateBoundary(b.id, label: $0, colorHex: b.colorHex, shape: b.shape) }
                        )
                    )
                    .textFieldStyle(.roundedBorder)

                    Picker("Shape", selection: Binding(
                        get: { b.shape },
                        set: { controller.updateBoundary(b.id, label: b.label, colorHex: b.colorHex, shape: $0) }
                    )) {
                        ForEach(BoundaryShape.allCases) { s in
                            Text(s.displayName).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)

                    swatchRow(selectedHex: b.colorHex ?? controller.map.effectiveBranchHex(of: node.id, theme: controller.activeTheme)) { hex in
                        controller.updateBoundary(b.id, label: b.label, colorHex: hex, shape: b.shape)
                    }
                }
            }

            // Icons & Markers
            section("Icons & Markers") {
                if !node.icons.isEmpty {
                    HStack {
                        Spacer()
                        Button("Clear Markers") {
                            controller.clearIconsOnSelected()
                        }
                        .font(.caption)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 5), spacing: 6) {
                    ForEach(TopicIconCatalog.all) { icon in
                        let active = node.icons.contains(icon.id)
                        Button {
                            controller.toggleIconOnSelected(icon.id)
                        } label: {
                            Image(systemName: icon.symbolName)
                                .font(.system(size: 14))
                                .foregroundStyle(Color(hex: icon.tintHex))
                                .frame(width: 34, height: 28)
                                .background(active ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 1.2))
                        }
                        .buttonStyle(.plain)
                        .help(icon.label)
                    }
                }
            }

            // Tags (#tag / @person)
            TagsInspectorSection(controller: controller, node: node)

            // Embedded Image
            section("Embedded Image") {
                if let img = node.image {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Width").font(.caption).foregroundStyle(.secondary)
                            Slider(
                                value: Binding(
                                    get: { img.displayWidth },
                                    set: { w in
                                        var copy = img
                                        copy.displayWidth = w
                                        controller.updateImage(copy, on: node.id)
                                    }
                                ),
                                in: 60...300
                            )
                            Text("\(Int(img.displayWidth))")
                                .font(.caption.monospacedDigit())
                                .frame(width: 28)
                        }
                        Picker("Placement", selection: Binding(
                            get: { img.placement },
                            set: { p in
                                var copy = img
                                copy.placement = p
                                controller.updateImage(copy, on: node.id)
                            }
                        )) {
                            ForEach(ImagePlacement.allCases) { p in
                                Text(p.displayName).tag(p)
                            }
                        }
                        .pickerStyle(.segmented)

                        Button(role: .destructive) {
                            controller.updateImage(nil, on: node.id)
                        } label: {
                            Label("Remove Image", systemImage: "trash")
                                .font(.caption)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }
                } else {
                    HStack(spacing: 8) {
                        Button {
                            controller.attachImagePanel(to: node.id)
                        } label: {
                            Label("Add Image…", systemImage: "photo")
                                .font(.caption)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            if let img = NSImage(pasteboard: .general) {
                                controller.attachImage(nsImage: img, to: node.id)
                            }
                        } label: {
                            Text("Paste")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            content()
        }
    }

    private func colorPickerItem(_ label: String, hex: String?, fallback: String, onChange: @escaping (String) -> Void) -> some View {
        VStack(spacing: 4) {
            ColorPicker("", selection: Binding(
                get: { Color(hex: hex ?? fallback) },
                set: { onChange($0.toHexString()) }
            ))
            .labelsHidden()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Notes Tab (Rich Markdown Editor + Preview)

private struct NotesInspectorTab: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode
    @State private var draft: String = ""
    @State private var isPreview: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack(spacing: 6) {
                Button { insert("**", "**") } label: { Text("B").font(.system(size: 12, weight: .bold)) }
                    .buttonStyle(.borderless).help("Bold")
                Button { insert("*", "*") } label: { Text("I").font(.system(size: 12).italic()) }
                    .buttonStyle(.borderless).help("Italic")
                Button { insertLinePrefix("## ") } label: { Text("H").font(.system(size: 12, weight: .semibold)) }
                    .buttonStyle(.borderless).help("Heading")
                Button { insertLinePrefix("- ") } label: { Image(systemName: "list.bullet") }
                    .buttonStyle(.borderless).help("Bullet List")
                Button { insertLinePrefix("- [ ] ") } label: { Image(systemName: "checklist") }
                    .buttonStyle(.borderless).help("Checklist")
                Button { insert("`", "`") } label: { Image(systemName: "chevron.left.forwardslash.chevron.right") }
                    .buttonStyle(.borderless).help("Code")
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
                        controller.updateNotes(for: node.id, markdown: newValue)
                    }
            }
        }
        .onAppear { draft = node.notesMarkdown ?? "" }
        .onChange(of: node.id) { _, _ in
            draft = node.notesMarkdown ?? ""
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

// MARK: - Files & Documents Tab (Milestone 3)

private struct FilesInspectorTab: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Button {
                    controller.attachFilesPanel(mode: .linked, to: node.id)
                } label: {
                    Label("Link…", systemImage: "link")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    controller.attachFilesPanel(mode: .embedded, to: node.id)
                } label: {
                    Label("Embed…", systemImage: "tray.and.arrow.down")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            Button {
                controller.showPilotMailPicker = true
            } label: {
                Label("Attach from PilotMail…", systemImage: "envelope.badge.person.crop")
                    .font(.caption)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            if node.attachments.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 26))
                        .foregroundStyle(.tertiary)
                    Text("No attached files yet")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("Drag files from Finder directly onto this topic, or use Link / Embed above.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                let anyOffline = node.attachments.contains {
                    !DocumentAvailabilityCache.shared.availability(for: $0, packageURL: controller.packageURL).isAvailable
                }
                HStack {
                    Text("Tip: Click a thumbnail on the map & press Space for Quick Look.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if anyOffline {
                        Spacer()
                        Button {
                            controller.refreshDriveLinks()
                        } label: {
                            Label("Refresh Drives", systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                ForEach(node.attachments) { att in
                    attachmentCard(att)
                }
            }

            // PilotMail Emails Section
            if !node.emails.isEmpty {
                Divider()
                Text("EMBEDDED EMAILS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(node.emails) { email in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "envelope.fill")
                                .foregroundStyle(.indigo)
                                .font(.system(size: 14))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(email.subject)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(2)
                                HStack(spacing: 4) {
                                    if !email.fromName.isEmpty { Text(email.fromName).lineLimit(1) }
                                    if let d = email.date {
                                        Text("·")
                                        Text(d.formatted(date: .abbreviated, time: .omitted))
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 6) {
                            Button {
                                controller.openEmailReader(for: email, on: node.id)
                            } label: {
                                Label("Read", systemImage: "eye").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                controller.openEmailInPilotMail(email)
                            } label: {
                                Label("PilotMail", systemImage: "arrow.up.forward.app").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            Button {
                                controller.removeEmail(email.id, from: node.id)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(9)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            // PilotMail Folders Section
            if !node.mailFolders.isEmpty {
                Divider()
                Text("LINKED MAIL FOLDERS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(node.mailFolders) { folder in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: folder.isLabel ? "tag.fill" : "folder.fill")
                                .foregroundStyle(.teal)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(folder.path).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                                Text(folder.account).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                        }
                        HStack(spacing: 6) {
                            Button {
                                controller.openMailFolderBrowser(for: folder, on: node.id)
                            } label: {
                                Label("Browse", systemImage: "tray").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                controller.openMailFolderInPilotMail(folder)
                            } label: {
                                Label("PilotMail", systemImage: "arrow.up.forward.app").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            Button {
                                controller.removeMailFolder(folder.id, from: node.id)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(9)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    @ViewBuilder
    private func attachmentCard(_ att: TopicAttachment) -> some View {
        let avail = DocumentLinkResolver.resolve(att, packageURL: controller.packageURL).availability
        let resolvedURL: URL? = {
            if case .available(let u) = avail { return u }
            return nil
        }()
        let isOffline = !avail.isAvailable
        let canInlineEdit = resolvedURL != nil && DocumentLinkResolver.supportsInlineEditing(att.fileExtension)

        let cachedPreview = isOffline ? DocumentLinkResolver.cachedPreviewURL(for: att, packageURL: controller.packageURL) : nil

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(nsImage: AttachmentThumbnailCache.shared.thumbnail(for: att, resolvedURL: resolvedURL, cachedPreviewURL: cachedPreview))
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(alignment: .topTrailing) {
                        if att.storageMode == .linked {
                            Image(systemName: "paperclip")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(2.5)
                                .background(isOffline ? Color.orange : Color.blue, in: Circle())
                                .offset(x: 4, y: -4)
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(att.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        Text(DocumentLinkResolver.volumeBadgeLabel(for: att, isOffline: isOffline))
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background((isOffline ? Color.orange : (att.storageMode == .embedded ? Color.green : Color.blue)).opacity(0.16), in: Capsule())
                            .foregroundStyle(isOffline ? Color.orange : (att.storageMode == .embedded ? Color.green : Color.blue))
                        if let sz = DocumentLinkResolver.formattedSize(att.fileSizeBytes) {
                            Text(sz).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            switch avail {
            case .available:
                HStack(spacing: 6) {
                    Button {
                        controller.openDocumentWorkbench(for: att, on: node.id, editMode: false)
                    } label: {
                        Label("Preview", systemImage: "eye").font(.caption2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if canInlineEdit {
                        Button {
                            controller.openDocumentWorkbench(for: att, on: node.id, editMode: true)
                        } label: {
                            Label("Edit", systemImage: "pencil").font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Spacer()

                    Button {
                        controller.openAttachmentInHostApp(att, on: node.id)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .buttonStyle(.plain)
                    .help("Open in host app")

                    Button {
                        controller.revealAttachmentInFinder(att, on: node.id)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.plain)
                    .help("Reveal in Finder")

                    Menu {
                        if att.storageMode == .linked && att.kind != .folder {
                            Button("Copy into Map (Embed)") {
                                controller.convertAttachmentToEmbedded(att, on: node.id)
                            }
                            Button(att.cachedPreviewRelativePath != nil ? "Refresh Offline Snapshot" : "Cache Offline Snapshot") {
                                controller.refreshOfflinePreview(for: att.id, on: node.id)
                            }
                        }
                        if att.storageMode == .linked {
                            Button("Relocate Link…") {
                                controller.relocateLinkedAttachment(att, on: node.id)
                            }
                        }
                        Divider()
                        Button("Remove from Topic", role: .destructive) {
                            controller.removeAttachment(att, from: node.id)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 18)
                }

            case .offlineVolume(let name, _, let serverURL):
                Text(cachedPreview != nil ? "Drive “\(name)” is offline — cached snapshot available." : "Drive “\(name)” is currently offline.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                HStack(spacing: 6) {
                    if let cachedPreview {
                        Button {
                            controller.activeWorkbench = ActiveDocumentWorkbench(attachment: att, nodeID: node.id, resolvedURL: cachedPreview, startInEditMode: false, isOfflineSnapshot: true)
                        } label: {
                            Label("View Snapshot", systemImage: "eye").font(.caption2)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    if let serverURL {
                        Button("Reconnect Share") {
                            DocumentLinkResolver.reconnectShare(serverURL)
                        }
                        .controlSize(.small)
                    }
                    Button("Relocate…") {
                        controller.relocateLinkedAttachment(att, on: node.id)
                    }
                    .controlSize(.small)
                    Spacer()
                    Button {
                        controller.removeAttachment(att, from: node.id)
                    } label: {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

            case .missing(let lastPath):
                Text("Missing: \(lastPath)")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Button("Relocate…") {
                        controller.relocateLinkedAttachment(att, on: node.id)
                    }
                    .controlSize(.small)
                    Spacer()
                    Button {
                        controller.removeAttachment(att, from: node.id)
                    } label: {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isOffline ? Color.orange.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1))
    }
}

// MARK: - Task & Links Tab

private struct TaskAndLinksInspectorTab: View {
    @Bindable var controller: MapDocumentController
    @Bindable var library: LibraryManager
    let node: TopicNode

    @State private var newLinkTitle: String = ""
    @State private var newLinkURL: String = ""
    @State private var showTopicLinkPicker: Bool = false
    @State private var targetMapID: UUID?
    @State private var targetTopicID: UUID?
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
                                .onSubmit {
                                    let trimmed = assigneeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                    guard !trimmed.isEmpty, !task.assignees.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
                                    var t = task
                                    t.assignees.append(trimmed)
                                    controller.updateTask(t, on: [node.id], actionName: "Add Assignee")
                                    assigneeDraft = ""
                                }
                            Button("Add") {
                                let trimmed = assigneeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmed.isEmpty, !task.assignees.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
                                var t = task
                                t.assignees.append(trimmed)
                                controller.updateTask(t, on: [node.id], actionName: "Add Assignee")
                                assigneeDraft = ""
                            }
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

    private var topicLinkPickerSheet: some View {
        let selectedMapEntry = library.entries.first { $0.meta.id == targetMapID }
        let targetMap: MindMapData? = {
            if targetMapID == controller.map.id { return controller.map }
            if let url = selectedMapEntry?.url { return try? MapPackageStore.load(from: url) }
            return nil
        }()
        let topics: [TopicNode] = targetMap.map { m in
            var list: [TopicNode] = []
            func walk(_ id: UUID) {
                guard let n = m.nodes[id] else { return }
                list.append(n)
                for c in n.childIDs { walk(c) }
            }
            walk(m.rootID)
            return list
        } ?? []

        return VStack(alignment: .leading, spacing: 14) {
            Text("Link to a Map or Topic").font(.headline)

            Picker("Map", selection: $targetMapID) {
                ForEach(library.entries) { entry in
                    Text(entry.meta.title).tag(Optional(entry.meta.id))
                }
            }

            Picker("Topic", selection: $targetTopicID) {
                ForEach(topics) { t in
                    Text(t.title).tag(Optional(t.id))
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { showTopicLinkPicker = false }
                Button("Add Link") {
                    if let m = targetMap, let tid = targetTopicID, let t = m.nodes[tid] {
                        let label = m.id == controller.map.id ? t.title : "\(m.title) → \(t.title)"
                        controller.addTopicLink(title: label, mapID: m.id, topicID: tid, to: node.id)
                    }
                    showTopicLinkPicker = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(targetTopicID == nil || targetMap == nil)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}

private struct TagsInspectorSection: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode
    @State private var draftTag: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("TAGS (#TAG / @PERSON)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            if !node.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(node.tags, id: \.self) { tag in
                            let isPerson = tag.hasPrefix("@")
                            let tint: Color = isPerson ? .blue : .teal
                            HStack(spacing: 3) {
                                Text(tag).font(.caption2.weight(.semibold))
                                Button {
                                    controller.removeTag(tag, from: node.id)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8, weight: .bold))
                                }
                                .buttonStyle(.plain)
                            }
                            .foregroundStyle(tint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(tint.opacity(0.14), in: Capsule())
                        }
                    }
                }
            }

            HStack(spacing: 6) {
                TextField("Add #tag or @person", text: $draftTag)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onSubmit(commitTag)
                Button("Add", action: commitTag)
                    .controlSize(.small)
                    .disabled(draftTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text("Tip: Type #tag or @name directly in any topic title to auto-tag it.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func commitTag() {
        let trimmed = draftTag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        controller.addTag(trimmed, to: node.id)
        draftTag = ""
    }
}

private func swatchRow(selectedHex: String, onSelect: @escaping (String) -> Void) -> some View {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 6), spacing: 5) {
        ForEach(MapPalette.quickSwatchHexes, id: \.self) { hex in
            let isSelected = selectedHex.uppercased() == hex.uppercased()
            Button {
                onSelect(hex)
            } label: {
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(isSelected ? Color.primary : Color.primary.opacity(0.2), lineWidth: isSelected ? 2 : 0.8))
            }
            .buttonStyle(.plain)
        }
    }
}
