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


@MainActor
func swatchRow(selectedHex: String, onSelect: @escaping @MainActor (String) -> Void) -> some View {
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
            .accessibilityLabel("Color \(hex)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}
