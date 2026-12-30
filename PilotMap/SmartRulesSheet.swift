import SwiftUI
import PilotMapCore

struct SmartRulesSheet: View {
    @Bindable var controller: MapDocumentController
    @Environment(\.dismiss) private var dismiss
    @State private var selectedRuleID: UUID?
    @State private var showBakeConfirm: Bool = false

    private var selectedRule: SmartRule? {
        guard let id = selectedRuleID else { return controller.map.smartRules.first }
        return controller.map.smartRules.first(where: { $0.id == id }) ?? controller.map.smartRules.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Image(systemName: "wand.and.stars")
                    .font(.title3)
                    .foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 1) {
                    Text("SmartRules")
                        .font(.headline)
                    Text("Automatically style, flag, or tag topics whenever conditions match.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            // Master-detail split
            HSplitView {
                // Left rule list
                VStack(spacing: 0) {
                    if controller.map.smartRules.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 28))
                                .foregroundStyle(.secondary)
                            Text("No rules yet")
                                .font(.subheadline.weight(.medium))
                            Text("Create a custom rule or start with a preset.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(selection: $selectedRuleID) {
                            ForEach(controller.map.smartRules) { rule in
                                let matchCount = controller.smartRulesResult.matchedNodeIDsByRule[rule.id]?.count ?? 0
                                HStack(spacing: 8) {
                                    Toggle("", isOn: Binding(
                                        get: { rule.isEnabled },
                                        set: { _ in controller.toggleSmartRule(id: rule.id) }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.checkbox)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(rule.name)
                                            .font(.system(size: 12.5, weight: .medium))
                                            .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                                            .lineLimit(1)
                                        Text("\(rule.conditions.count) cond · \(rule.actions.count) action\(rule.actions.count == 1 ? "" : "s")")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                    if rule.isEnabled {
                                        Text("\(matchCount)")
                                            .font(.caption2.weight(.semibold).monospacedDigit())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(matchCount > 0 ? Color.indigo.opacity(0.18) : Color.primary.opacity(0.06), in: Capsule())
                                            .foregroundStyle(matchCount > 0 ? Color.indigo : Color.secondary)
                                    }
                                }
                                .tag(rule.id)
                            }
                        }
                        .listStyle(.sidebar)
                    }

                    Divider()

                    HStack(spacing: 6) {
                        Button {
                            let newRule = SmartRule(
                                name: "Rule \(controller.map.smartRules.count + 1)",
                                isEnabled: true,
                                matchMode: .all,
                                conditions: [SmartRuleCondition(field: .title, op: .contains, value: "")],
                                actions: [SmartRuleAction(kind: .setFillColor, value: "#FEF3C7")]
                            )
                            controller.addSmartRule(newRule)
                            selectedRuleID = newRule.id
                        } label: {
                            Label("New Rule", systemImage: "plus")
                        }
                        .controlSize(.small)

                        Menu("Presets") {
                            ForEach(SmartRulesEngine.starterPresets) { preset in
                                Button(preset.name) {
                                    var copy = preset
                                    copy.id = UUID()
                                    copy.conditions = copy.conditions.map {
                                        var c = $0; c.id = UUID(); return c
                                    }
                                    copy.actions = copy.actions.map {
                                        var a = $0; a.id = UUID(); return a
                                    }
                                    controller.addSmartRule(copy)
                                    selectedRuleID = copy.id
                                }
                            }
                        }
                        .controlSize(.small)

                        Spacer()
                    }
                    .padding(10)
                    .background(.bar)
                }
                .frame(minWidth: 230, idealWidth: 260, maxWidth: 320)

                // Right detail editor
                if let rule = selectedRule {
                    SmartRuleEditorPane(
                        controller: controller,
                        rule: rule,
                        onUpdate: { controller.updateSmartRule($0) },
                        onDelete: {
                            controller.removeSmartRule(id: rule.id)
                            selectedRuleID = controller.map.smartRules.first?.id
                        }
                    )
                } else {
                    ContentUnavailableView(
                        "Select or Create a Rule",
                        systemImage: "slider.horizontal.3",
                        description: Text("Rules apply live without overwriting your original topic styling.")
                    )
                }
            }

            Divider()

            // Footer
            HStack {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                Text("Rules apply live and non-destructively. Turn a rule off anytime to restore original appearance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Bake Into Topics…") {
                    showBakeConfirm = true
                }
                .disabled(controller.smartRulesResult.matchedRuleIDsByNode.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .frame(minWidth: 780, minHeight: 520)
        .onAppear {
            if selectedRuleID == nil {
                selectedRuleID = controller.map.smartRules.first?.id
            }
        }
        .confirmationDialog(
            "Bake matching SmartRules permanently into topic styles, icons, tags, and properties?",
            isPresented: $showBakeConfirm,
            titleVisibility: .visible
        ) {
            Button("Bake Into Topics") {
                controller.applySmartRulesPermanently()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can be undone with ⌘Z.")
        }
    }
}

private struct SmartRuleEditorPane: View {
    @Bindable var controller: MapDocumentController
    let rule: SmartRule
    let onUpdate: (SmartRule) -> Void
    let onDelete: () -> Void

    private var allPropNames: [String] { controller.map.allPropertyNames() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    TextField("Rule name", text: Binding(
                        get: { rule.name },
                        set: { var copy = rule; copy.name = $0; onUpdate(copy) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.headline)

                    Toggle("Enabled", isOn: Binding(
                        get: { rule.isEnabled },
                        set: { var copy = rule; copy.isEnabled = $0; onUpdate(copy) }
                    ))

                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .help("Delete Rule")
                }

                // Conditions
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("IF").font(.caption.weight(.bold)).foregroundStyle(.indigo)
                        Picker("Match Mode", selection: Binding(
                            get: { rule.matchMode },
                            set: { var copy = rule; copy.matchMode = $0; onUpdate(copy) }
                        )) {
                            ForEach(SmartRuleMatchMode.allCases) { m in
                                Text(m.displayName).tag(m)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 145)
                        Text("match:").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            var copy = rule
                            copy.conditions.append(SmartRuleCondition(field: .title, op: .contains, value: ""))
                            onUpdate(copy)
                        } label: {
                            Label("Add Condition", systemImage: "plus")
                                .font(.caption)
                        }
                        .controlSize(.small)
                    }

                    ForEach(rule.conditions) { cond in
                        conditionRow(cond)
                    }
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

                // Actions
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("THEN").font(.caption.weight(.bold)).foregroundStyle(.teal)
                        Text("apply these actions:").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button {
                            var copy = rule
                            copy.actions.append(SmartRuleAction(kind: .addIcon, value: "star"))
                            onUpdate(copy)
                        } label: {
                            Label("Add Action", systemImage: "plus")
                                .font(.caption)
                        }
                        .controlSize(.small)
                    }

                    ForEach(rule.actions) { action in
                        actionRow(action)
                    }
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

                // Live preview count
                let matchCount = controller.smartRulesResult.matchedNodeIDsByRule[rule.id]?.count ?? 0
                HStack {
                    Image(systemName: matchCount > 0 ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(matchCount > 0 ? .green : .secondary)
                    Text(rule.isEnabled
                         ? "Currently matches \(matchCount) topic\(matchCount == 1 ? "" : "s") in this map."
                         : "Rule is currently paused.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(18)
        }
    }

    @ViewBuilder
    private func conditionRow(_ cond: SmartRuleCondition) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Picker("Field", selection: Binding(
                    get: { cond.field },
                    set: { f in
                        updateCondition(cond.id) { c in
                            c.field = f
                            if f.isBooleanField { c.op = .isTrue }
                            if f == .taskStatus && c.value.isEmpty { c.value = "overdue" }
                        }
                    }
                )) {
                    ForEach(SmartRuleConditionField.allCases) { f in
                        Text(f.displayName).tag(f)
                    }
                }
                .labelsHidden()
                .frame(width: 132)

                if cond.field == .propertyValue {
                    TextField("Property", text: Binding(
                        get: { cond.propertyName ?? "" },
                        set: { name in updateCondition(cond.id) { $0.propertyName = name } }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)

                    if !allPropNames.isEmpty {
                        Menu {
                            ForEach(allPropNames, id: \.self) { k in
                                Button(k) { updateCondition(cond.id) { $0.propertyName = k } }
                            }
                        } label: {
                            Image(systemName: "chevron.down.circle")
                        }
                        .menuStyle(.borderlessButton)
                        .frame(width: 18)
                    }
                }

                Picker("Op", selection: Binding(
                    get: { cond.op },
                    set: { op in updateCondition(cond.id) { $0.op = op } }
                )) {
                    ForEach(SmartRuleOperator.allCases) { op in
                        Text(op.displayName).tag(op)
                    }
                }
                .labelsHidden()
                .frame(width: 118)

                if cond.op.requiresValue {
                    if cond.field == .taskStatus {
                        Picker("Status", selection: Binding(
                            get: { cond.value.isEmpty ? "overdue" : cond.value },
                            set: { v in updateCondition(cond.id) { $0.value = v } }
                        )) {
                            Text("open").tag("open")
                            Text("done").tag("done")
                            Text("overdue").tag("overdue")
                            Text("none").tag("none")
                        }
                        .labelsHidden()
                    } else if cond.field == .icon {
                        Picker("Icon", selection: Binding(
                            get: { cond.value.isEmpty ? "p1" : cond.value },
                            set: { v in updateCondition(cond.id) { $0.value = v } }
                        )) {
                            ForEach(TopicIconCatalog.all) { item in
                                Text(item.label).tag(item.id)
                            }
                        }
                        .labelsHidden()
                    } else {
                        TextField("Value", text: Binding(
                            get: { cond.value },
                            set: { v in updateCondition(cond.id) { $0.value = v } }
                        ))
                        .textFieldStyle(.roundedBorder)
                    }
                }

                Button {
                    var copy = rule
                    copy.conditions.removeAll { $0.id == cond.id }
                    onUpdate(copy)
                } label: {
                    Image(systemName: "minus.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private func actionRow(_ action: SmartRuleAction) -> some View {
        HStack(spacing: 8) {
            Picker("Action", selection: Binding(
                get: { action.kind },
                set: { k in
                    updateAction(action.id) { a in
                        a.kind = k
                        switch k {
                        case .setFillColor: if !a.value.hasPrefix("#") { a.value = "#FEE2E2" }
                        case .setBorderColor: if !a.value.hasPrefix("#") { a.value = "#DC2626" }
                        case .setTextColor: if !a.value.hasPrefix("#") { a.value = "#1F2937" }
                        case .setShape: a.value = TopicShape.roundedRect.rawValue
                        case .setBold: a.value = "true"
                        case .addIcon: a.value = "star"
                        case .addTag: a.value = "#flagged"
                        case .setProperty: a.propertyName = a.propertyName ?? "Status"
                        }
                    }
                }
            )) {
                ForEach(SmartRuleActionKind.allCases) { k in
                    Text(k.displayName).tag(k)
                }
            }
            .labelsHidden()
            .frame(width: 150)

            switch action.kind {
            case .setFillColor, .setBorderColor, .setTextColor:
                ColorPicker("", selection: Binding(
                    get: { Color(hex: action.value) },
                    set: { c in updateAction(action.id) { $0.value = c.toHexString() } }
                ))
                .labelsHidden()
                Text(action.value)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Spacer()
            case .setShape:
                Picker("Shape", selection: Binding(
                    get: { TopicShape(rawValue: action.value) ?? .roundedRect },
                    set: { s in updateAction(action.id) { $0.value = s.rawValue } }
                )) {
                    ForEach(TopicShape.allCases) { s in
                        Text(s.displayName).tag(s)
                    }
                }
                .labelsHidden()
                Spacer()
            case .setBold:
                Toggle("Bold", isOn: Binding(
                    get: { action.value != "false" },
                    set: { b in updateAction(action.id) { $0.value = b ? "true" : "false" } }
                ))
                Spacer()
            case .addIcon:
                Picker("Icon", selection: Binding(
                    get: { TopicIconCatalog.item(for: action.value) != nil ? action.value : "star" },
                    set: { v in updateAction(action.id) { $0.value = v } }
                )) {
                    ForEach(TopicIconCatalog.all) { item in
                        Label(item.label, systemImage: item.symbolName).tag(item.id)
                    }
                }
                .labelsHidden()
                Spacer()
            case .addTag:
                TextField("#tag or @person", text: Binding(
                    get: { action.value },
                    set: { v in updateAction(action.id) { $0.value = v } }
                ))
                .textFieldStyle(.roundedBorder)
            case .setProperty:
                TextField("Property", text: Binding(
                    get: { action.propertyName ?? "" },
                    set: { k in updateAction(action.id) { $0.propertyName = k } }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(width: 110)
                TextField("Value", text: Binding(
                    get: { action.value },
                    set: { v in updateAction(action.id) { $0.value = v } }
                ))
                .textFieldStyle(.roundedBorder)
            }

            Button {
                var copy = rule
                copy.actions.removeAll { $0.id == action.id }
                onUpdate(copy)
            } label: {
                Image(systemName: "minus.circle")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
    }

    private func updateCondition(_ id: UUID, _ block: (inout SmartRuleCondition) -> Void) {
        var copy = rule
        guard let idx = copy.conditions.firstIndex(where: { $0.id == id }) else { return }
        block(&copy.conditions[idx])
        onUpdate(copy)
    }

    private func updateAction(_ id: UUID, _ block: (inout SmartRuleAction) -> Void) {
        var copy = rule
        guard let idx = copy.actions.firstIndex(where: { $0.id == id }) else { return }
        block(&copy.actions[idx])
        onUpdate(copy)
    }
}
