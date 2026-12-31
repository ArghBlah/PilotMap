import SwiftUI
import PilotMapCore

// MARK: - Style Tab

struct StyleInspectorTab: View {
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

            // Bubble Width (drag left/right edge on canvas or adjust here)
            section("Width") {
                HStack {
                    Text(node.customWidth.map { "\(Int($0.rounded())) pt" } ?? "Auto")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(node.customWidth == nil ? .secondary : .primary)
                    Spacer()
                    if node.customWidth != nil {
                        Button("Reset to Auto") {
                            controller.resetNodeWidth(on: [node.id])
                        }
                        .controlSize(.small)
                        .buttonStyle(.bordered)
                    }
                }
                Text("Drag the left or right edge of any bubble on the canvas to set a fixed width. Double-click the edge to reset.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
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
                        .help("Bold").accessibilityLabel("Bold")

                        Toggle(isOn: Binding(
                            get: { style.isItalic ?? false },
                            set: { i in controller.updateSelectedStyle(actionName: "Italic") { $0.isItalic = i } }
                        )) {
                            Text("I").font(.system(size: 12).italic())
                        }
                        .toggleStyle(.button)
                        .help("Italic").accessibilityLabel("Italic")

                        Toggle(isOn: Binding(
                            get: { style.isStrikethrough ?? false },
                            set: { s in controller.updateSelectedStyle(actionName: "Strikethrough") { $0.isStrikethrough = s } }
                        )) {
                            Text("S").font(.system(size: 12)).strikethrough()
                        }
                        .toggleStyle(.button)
                        .help("Strikethrough").accessibilityLabel("Strikethrough")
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


struct TagsInspectorSection: View {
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

