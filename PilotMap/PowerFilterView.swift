import SwiftUI
import PilotMapCore

struct ActiveFilterBanner: View {
    @Bindable var controller: MapDocumentController

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal.decrease.circle.fill")
                .foregroundStyle(.orange)
            Text("Filter: \(controller.filterResult.matchingIDs.count) of \(controller.filterResult.totalCount) topics match")
                .font(.system(size: 11.5, weight: .semibold))

            Picker("Mode", selection: Binding(
                get: { controller.filterMode },
                set: { controller.updateFilter(mode: $0) }
            )) {
                ForEach(MapFilterMode.allCases) { m in
                    Text(m.shortName).tag(m)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 156)
            .controlSize(.small)

            Spacer()

            Button("Edit…") {
                controller.showFilterPopover = true
            }
            .controlSize(.small)
            .buttonStyle(.bordered)

            Button("Clear") {
                controller.clearFilter()
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .tint(.orange)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.14))
    }
}

struct PowerFilterPopover: View {
    @Bindable var controller: MapDocumentController

    private var allTags: [String] {
        controller.map.allTags(smartRulesResult: controller.smartRulesResult)
    }

    private var allPropNames: [String] {
        controller.map.allPropertyNames()
    }

    private var criteria: MapFilterCriteria {
        controller.filterCriteria
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Power Filter", systemImage: "line.3.horizontal.decrease.circle")
                    .font(.headline)
                Spacer()
                if controller.filterResult.isActive {
                    Text("\(controller.filterResult.matchingIDs.count)/\(controller.filterResult.totalCount)")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }

            // Show / Fade / Hide
            Picker("Filter Mode", selection: Binding(
                get: { controller.filterMode },
                set: { controller.updateFilter(mode: $0) }
            )) {
                ForEach(MapFilterMode.allCases) { m in
                    Text(m.displayName).tag(m)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)

            // Quick Filter presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    presetChip("Open Tasks") {
                        var c = MapFilterCriteria()
                        c.taskFilter = .open
                        controller.updateFilter(criteria: c, enabled: true)
                    }
                    presetChip("Overdue") {
                        var c = MapFilterCriteria()
                        c.taskFilter = .overdue
                        controller.updateFilter(criteria: c, enabled: true)
                    }
                    presetChip("Priority 1") {
                        var c = MapFilterCriteria()
                        c.selectedIcons = ["p1"]
                        controller.updateFilter(criteria: c, enabled: true)
                    }
                    presetChip("Has Notes") {
                        var c = MapFilterCriteria()
                        c.hasNotesOnly = true
                        controller.updateFilter(criteria: c, enabled: true)
                    }
                    presetChip("Has Files") {
                        var c = MapFilterCriteria()
                        c.hasFilesOrEmailsOnly = true
                        controller.updateFilter(criteria: c, enabled: true)
                    }
                }
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Text search
                    TextField("Contains text…", text: Binding(
                        get: { criteria.searchText },
                        set: { val in
                            var c = criteria
                            c.searchText = val
                            controller.updateFilter(criteria: c)
                        }
                    ))
                    .textFieldStyle(.roundedBorder)

                    // Match mode & Task status
                    HStack {
                        Text("Match").font(.caption).foregroundStyle(.secondary)
                        Picker("Match", selection: Binding(
                            get: { criteria.matchMode },
                            set: { m in
                                var c = criteria
                                c.matchMode = m
                                controller.updateFilter(criteria: c)
                            }
                        )) {
                            Text("ALL").tag(SmartRuleMatchMode.all)
                            Text("ANY").tag(SmartRuleMatchMode.any)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 96)

                        Spacer()

                        Picker("Tasks", selection: Binding(
                            get: { criteria.taskFilter },
                            set: { t in
                                var c = criteria
                                c.taskFilter = t
                                controller.updateFilter(criteria: c)
                            }
                        )) {
                            ForEach(TaskFilterOption.allCases) { opt in
                                Text(opt.displayName).tag(opt)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 120)
                    }

                    // Icons filter
                    VStack(alignment: .leading, spacing: 5) {
                        Text("ICONS & MARKERS").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                            ForEach(TopicIconCatalog.all) { icon in
                                let active = criteria.selectedIcons.contains(icon.id)
                                Button {
                                    var c = criteria
                                    if active { c.selectedIcons.remove(icon.id) }
                                    else { c.selectedIcons.insert(icon.id) }
                                    controller.updateFilter(criteria: c)
                                } label: {
                                    Image(systemName: icon.symbolName)
                                        .font(.system(size: 13))
                                        .foregroundStyle(Color(hex: icon.tintHex))
                                        .frame(width: 30, height: 26)
                                        .background(active ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
                                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 1.2))
                                }
                                .buttonStyle(.plain)
                                .help(icon.label)
                            }
                        }
                    }

                    // Tags filter
                    if !allTags.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("TAGS").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                            FlowTagChips(tags: allTags, selected: criteria.selectedTags) { tag in
                                var c = criteria
                                if c.selectedTags.contains(tag) { c.selectedTags.remove(tag) }
                                else { c.selectedTags.insert(tag) }
                                controller.updateFilter(criteria: c)
                            }
                        }
                    }

                    // Property filter
                    VStack(alignment: .leading, spacing: 5) {
                        Text("PROPERTY CONDITION").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                        HStack(spacing: 5) {
                            TextField("Field", text: Binding(
                                get: { criteria.propertyKey },
                                set: { k in
                                    var c = criteria
                                    c.propertyKey = k
                                    controller.updateFilter(criteria: c)
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)

                            if !allPropNames.isEmpty {
                                Menu {
                                    ForEach(allPropNames, id: \.self) { k in
                                        Button(k) {
                                            var c = criteria
                                            c.propertyKey = k
                                            controller.updateFilter(criteria: c)
                                        }
                                    }
                                } label: {
                                    Image(systemName: "chevron.down.circle")
                                }
                                .menuStyle(.borderlessButton)
                                .frame(width: 18)
                            }

                            Picker("Op", selection: Binding(
                                get: { criteria.propertyOp },
                                set: { op in
                                    var c = criteria
                                    c.propertyOp = op
                                    controller.updateFilter(criteria: c)
                                }
                            )) {
                                ForEach(SmartRuleOperator.allCases) { op in
                                    Text(op.displayName).tag(op)
                                }
                            }
                            .labelsHidden()
                            .controlSize(.small)
                            .frame(width: 90)

                            if criteria.propertyOp.requiresValue {
                                TextField("Val", text: Binding(
                                    get: { criteria.propertyValue },
                                    set: { v in
                                        var c = criteria
                                        c.propertyValue = v
                                        controller.updateFilter(criteria: c)
                                    }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .controlSize(.small)
                                .frame(width: 70)
                            }
                        }
                    }

                    // Toggles
                    HStack(spacing: 14) {
                        Toggle("Has Notes", isOn: Binding(
                            get: { criteria.hasNotesOnly },
                            set: { b in
                                var c = criteria
                                c.hasNotesOnly = b
                                controller.updateFilter(criteria: c)
                            }
                        ))
                        .controlSize(.small)

                        Toggle("Has Files / Emails", isOn: Binding(
                            get: { criteria.hasFilesOrEmailsOnly },
                            set: { b in
                                var c = criteria
                                c.hasFilesOrEmailsOnly = b
                                controller.updateFilter(criteria: c)
                            }
                        ))
                        .controlSize(.small)
                    }
                }
            }
            .frame(maxHeight: 340)

            Divider()

            HStack {
                Button("Clear Filter") {
                    controller.clearFilter()
                }
                .controlSize(.small)
                .disabled(criteria.isEmpty && !controller.filterEnabled)

                Spacer()

                Button("Done") {
                    controller.showFilterPopover = false
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 356)
    }

    private func presetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.primary.opacity(0.07), in: Capsule())
            .buttonStyle(.plain)
    }
}

private struct FlowTagChips: View {
    let tags: [String]
    let selected: Set<String>
    let onToggle: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 5)], alignment: .leading, spacing: 5) {
            ForEach(tags, id: \.self) { tag in
                let isSelected = selected.contains(tag)
                let tint: Color = tag.hasPrefix("@") ? .blue : .teal
                Button {
                    onToggle(tag)
                } label: {
                    Text(tag)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(isSelected ? tint.opacity(0.28) : tint.opacity(0.10), in: Capsule())
                        .overlay(Capsule().strokeBorder(isSelected ? tint : Color.clear, lineWidth: 1.2))
                        .foregroundStyle(tint)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
