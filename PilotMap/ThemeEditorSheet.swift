import SwiftUI
import PilotMapCore

struct ThemeEditorSheet: View {
    @Bindable var controller: MapDocumentController
    @State private var themeStore = ThemeStore.shared
    @State private var draft: MapTheme
    @Environment(\.dismiss) private var dismiss

    init(controller: MapDocumentController) {
        self.controller = controller
        self._draft = State(initialValue: controller.activeTheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Map Themes & Theme Editor")
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            HStack(spacing: 0) {
                // Preset & custom list
                List {
                    Section("Built-In Themes") {
                        ForEach(MapTheme.presets) { theme in
                            themeRow(theme, deletable: false)
                        }
                    }
                    if !themeStore.customThemes.isEmpty {
                        Section("Your Custom Themes") {
                            ForEach(themeStore.customThemes) { theme in
                                themeRow(theme, deletable: true)
                            }
                        }
                    }
                }
                .frame(width: 220)

                Divider()

                // Editor
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Theme Name").font(.caption).foregroundStyle(.secondary)
                            TextField("My Theme", text: $draft.name)
                                .textFieldStyle(.roundedBorder)
                        }

                        Toggle("Follow Mac Light / Dark Mode", isOn: $draft.isAdaptive)
                        Toggle("Dark Theme", isOn: $draft.isDarkAppearance)
                            .disabled(draft.isAdaptive)
                        Toggle("Show Dot Grid", isOn: $draft.showGrid)

                        Divider()

                        Text("Core Colors").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            colorField("Canvas", hex: $draft.canvasBgHex)
                            colorField("Root Fill", hex: $draft.rootFillHex)
                            colorField("Root Text", hex: $draft.rootTextHex)
                            colorField("Node Fill", hex: $draft.nodeFillHex)
                            colorField("Node Text", hex: $draft.nodeTextHex)
                            colorField("Border", hex: $draft.nodeBorderHex)
                        }

                        Divider()

                        Text("Defaults").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Picker("Shape", selection: $draft.defaultShape) {
                                ForEach(TopicShape.allCases) { s in
                                    Text(s.displayName).tag(s)
                                }
                            }
                            Picker("Branch Line", selection: $draft.defaultBranchStyle) {
                                ForEach(BranchLineStyle.allCases) { s in
                                    Text(s.displayName).tag(s)
                                }
                            }
                        }

                        Divider()

                        Text("Branch Palette").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        HStack(spacing: 10) {
                            ForEach(draft.branchPaletteHex.indices, id: \.self) { idx in
                                ColorPicker("", selection: Binding(
                                    get: { Color(hex: draft.branchPaletteHex[idx]) },
                                    set: {
                                        draft.branchPaletteHex[idx] = $0.toHexString()
                                        draft.isAdaptive = false
                                    }
                                ))
                                .labelsHidden()
                            }
                        }

                        Divider()

                        CanvasBackgroundEditorSection(controller: controller)

                        Spacer(minLength: 10)

                        HStack {
                            Button("Save as Custom Preset") {
                                var saved = draft
                                if MapTheme.presets.contains(where: { $0.id == saved.id }) {
                                    saved.id = "custom-\(UUID().uuidString.prefix(8))"
                                }
                                saved.isAdaptive = false
                                themeStore.saveCustomTheme(saved)
                                draft = saved
                                controller.applyTheme(saved)
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            Button("Apply to Map") {
                                var applied = draft
                                if MapTheme.presets.contains(where: { $0.id == applied.id }) && MapTheme.presets.first(where: { $0.id == applied.id }) != applied {
                                    applied.id = "custom-\(UUID().uuidString.prefix(8))"
                                }
                                controller.applyTheme(applied)
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 640, height: 470)
    }

    @ViewBuilder
    private func themeRow(_ theme: MapTheme, deletable: Bool) -> some View {
        let isActive = draft.id == theme.id
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Circle().fill(Color(hex: theme.canvasBgHex)).frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5))
                Circle().fill(Color(hex: theme.rootFillHex)).frame(width: 10, height: 10)
                Circle().fill(Color(hex: theme.branchHex(at: 1))).frame(width: 10, height: 10)
            }
            Text(theme.name)
                .font(.system(size: 12.5, weight: isActive ? .semibold : .regular))
                .lineLimit(1)
            Spacer()
            if deletable {
                Button {
                    themeStore.deleteCustomTheme(id: theme.id)
                } label: {
                    Image(systemName: "trash").font(.caption2).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture {
            draft = theme
            controller.applyTheme(theme)
        }
    }

    private func colorField(_ label: String, hex: Binding<String>) -> some View {
        HStack(spacing: 6) {
            ColorPicker("", selection: Binding(
                get: { Color(hex: hex.wrappedValue) },
                set: {
                    hex.wrappedValue = $0.toHexString()
                    draft.isAdaptive = false
                }
            ))
            .labelsHidden()
            Text(label).font(.caption)
            Spacer()
        }
    }
}

private struct CanvasBackgroundEditorSection: View {
    @Bindable var controller: MapDocumentController

    private var bg: CanvasBackground {
        controller.map.background ?? CanvasBackground(
            colorHex: nil,
            gridStyle: controller.activeTheme.showGrid ? .dots : .none,
            gridOpacity: 1.0
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Canvas Background & Grid").font(.caption.weight(.semibold)).foregroundStyle(.secondary)

            HStack(spacing: 10) {
                ColorPicker("Color", selection: Binding(
                    get: { Color(hex: bg.colorHex ?? controller.activeTheme.canvasBgHex) },
                    set: { c in
                        var next = bg
                        next.colorHex = c.toHexString()
                        controller.setBackground(next)
                    }
                ))
                .font(.caption)
                if bg.colorHex != nil {
                    Button("Reset") {
                        var next = bg
                        next.colorHex = nil
                        controller.setBackground(next)
                    }
                    .controlSize(.small)
                }
                Spacer()
            }

            Picker("Grid", selection: Binding(
                get: { bg.gridStyle },
                set: { s in
                    var next = bg
                    next.gridStyle = s
                    controller.setBackground(next)
                }
            )) {
                ForEach(CanvasGridStyle.allCases) { s in
                    Text(s.displayName).tag(s)
                }
            }
            .pickerStyle(.segmented)

            if bg.gridStyle != .none {
                HStack {
                    Text("Grid Opacity").font(.caption).foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { bg.gridOpacity },
                        set: { v in
                            var next = bg
                            next.gridOpacity = v
                            controller.setBackground(next)
                        }
                    ), in: 0.15...1.0)
                }
            }

            HStack(spacing: 8) {
                Button("Choose Background Image…") {
                    controller.attachCanvasBackgroundImagePanel()
                }
                .controlSize(.small)
                if bg.imageAssetFileName != nil {
                    Button("Clear Image") {
                        var next = bg
                        next.imageAssetFileName = nil
                        controller.setBackground(next)
                    }
                    .controlSize(.small)
                }
            }

            if bg.imageAssetFileName != nil {
                Picker("Fit", selection: Binding(
                    get: { bg.imageMode },
                    set: { m in
                        var next = bg
                        next.imageMode = m
                        controller.setBackground(next)
                    }
                )) {
                    ForEach(CanvasImageMode.allCases) { m in
                        Text(m.displayName).tag(m)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("Image Opacity").font(.caption).foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { bg.imageOpacity },
                        set: { v in
                            var next = bg
                            next.imageOpacity = v
                            controller.setBackground(next)
                        }
                    ), in: 0.05...1.0)
                }
            }
        }
    }
}
