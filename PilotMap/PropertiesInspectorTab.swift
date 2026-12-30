import SwiftUI
import PilotMapCore

struct PropertiesInspectorTab: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode

    @State private var newPropName: String = ""
    @State private var newPropType: PropertyValueType = .number
    @State private var showRollupQuickMenu: Bool = false
    @State private var activeFormulaInsertPropID: UUID?

    private var allMapPropNames: [String] {
        controller.map.allPropertyNames()
    }

    private var unusedMapPropNames: [String] {
        let existing = Set(node.properties.map { $0.name.lowercased() })
        return allMapPropNames.filter { !existing.contains($0.lowercased()) }
    }

    private var descendantNumericKeys: [String] {
        let descIDs = controller.map.allDescendants(of: node.id)
        var seen = Set<String>()
        var result: [String] = []
        for did in descIDs {
            guard let dn = controller.map.nodes[did] else { continue }
            for p in dn.properties where p.type.supportsRollup || p.type == .formula {
                let lower = p.name.lowercased()
                if !seen.contains(lower) {
                    seen.insert(lower)
                    result.append(p.name)
                }
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var matchedRulesForNode: [SmartRule] {
        let ids = Set(controller.smartRulesResult.matchedRuleIDsByNode[node.id] ?? [])
        return controller.map.smartRules.filter { ids.contains($0.id) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Section 1: Custom Properties, Roll-Ups & Formulas
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("PROPERTIES & FORMULAS")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !node.properties.isEmpty {
                        Text("\(node.properties.count)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.primary.opacity(0.08), in: Capsule())
                    }
                }

                if node.properties.isEmpty {
                    Text("Add custom key-value fields like Budget, Hours, Status, or spreadsheet formulas.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(node.properties) { prop in
                        propertyCard(prop)
                    }
                }

                // Quick-add new property
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        TextField("Field name (e.g. Budget)", text: $newPropName)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)
                            .onSubmit(addNewProperty)
                        DropdownPicker(
                            selection: $newPropType,
                            options: PropertyValueType.allCases.map { DropdownOption($0, title: $0.displayName) },
                            minWidth: 96
                        )
                    }

                    HStack(spacing: 6) {
                        Button(action: addNewProperty) {
                            Label("Add Property", systemImage: "plus.circle.fill")
                                .font(.caption)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        if !node.childIDs.isEmpty && !descendantNumericKeys.isEmpty {
                            DropdownActionPopover(
                                title: "Roll-Up",
                                systemImage: "sum",
                                isPresented: $showRollupQuickMenu
                            ) {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 8) {
                                        ForEach(descendantNumericKeys, id: \.self) { key in
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(key)
                                                    .font(.system(size: 10.5, weight: .semibold))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 8)
                                                ForEach([PropertyRollupOp.sum, .average, .min, .max, .count], id: \.self) { op in
                                                    Button {
                                                        let inferredType = inferPropertyType(forKey: key)
                                                        controller.addRollupProperty(
                                                            name: key,
                                                            op: op,
                                                            scope: .directChildren,
                                                            type: op == .count ? .number : inferredType,
                                                            to: node.id
                                                        )
                                                        showRollupQuickMenu = false
                                                    } label: {
                                                        Text(op.displayName)
                                                            .font(.system(size: 12))
                                                            .frame(maxWidth: .infinity, alignment: .leading)
                                                            .padding(.horizontal, 8)
                                                            .padding(.vertical, 4)
                                                            .contentShape(Rectangle())
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                        }
                                    }
                                    .padding(8)
                                }
                                .frame(minWidth: 168, maxHeight: 300)
                            }
                        }
                    }
                }
                .padding(.top, 2)

                // Quick-add chips for property keys already used elsewhere in this map
                if !unusedMapPropNames.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Reuse from this map:")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(unusedMapPropNames, id: \.self) { key in
                                    Button {
                                        let inferred = inferPropertyType(forKey: key)
                                        let prop = TopicProperty(
                                            name: key,
                                            type: inferred,
                                            value: "",
                                            currencySymbol: inferred == .currency ? "$" : nil
                                        )
                                        controller.addProperty(prop, to: node.id)
                                    } label: {
                                        Label(key, systemImage: "plus")
                                            .font(.caption2)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(Color.accentColor.opacity(0.12), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }

            Divider()

            // Section 2: Active SmartRules on this topic
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("SMARTRULES")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    let enabledCount = controller.map.smartRules.filter(\.isEnabled).count
                    if enabledCount > 0 {
                        Text("\(enabledCount) active")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if matchedRulesForNode.isEmpty {
                    Text(controller.map.smartRules.isEmpty
                         ? "No SmartRules yet. Automatically color, flag, or tag topics based on conditions."
                         : "No enabled SmartRules currently match this topic.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(matchedRulesForNode) { rule in
                            HStack(spacing: 6) {
                                Image(systemName: "wand.and.stars")
                                    .font(.caption2)
                                    .foregroundStyle(.indigo)
                                Text(rule.name)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                Spacer()
                                Text("Matched")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Color.indigo.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }

                Button {
                    controller.showSmartRulesSheet = true
                } label: {
                    Label("Manage SmartRules…", systemImage: "wand.and.stars")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    @ViewBuilder
    private func propertyCard(_ prop: TopicProperty) -> some View {
        let evalRes = controller.propertyEvaluation.result(nodeID: node.id, propertyID: prop.id)
        let isComputed = evalRes?.isComputed ?? (prop.rollupOp != .none || prop.type == .formula)
        let isError = evalRes?.isError ?? false

        VStack(alignment: .leading, spacing: 7) {
            // Header row: Name, Show-on-topic toggle, Delete
            HStack(spacing: 6) {
                if prop.rollupOp != .none {
                    Text(prop.rollupOp.shortLabel)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.indigo)
                        .frame(minWidth: 16)
                } else if prop.type == .formula || prop.value.hasPrefix("=") {
                    Text("fx")
                        .font(.system(size: 10, weight: .bold, design: .serif).italic())
                        .foregroundStyle(.teal)
                        .frame(minWidth: 16)
                }

                TextField("Name", text: Binding(
                    get: { prop.name },
                    set: { next in
                        var copy = prop
                        copy.name = next
                        controller.updateProperty(copy, on: node.id)
                    }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 12, weight: .semibold))

                Button {
                    var copy = prop
                    copy.showOnTopic.toggle()
                    controller.updateProperty(copy, on: node.id, actionName: "Toggle Property Visibility")
                } label: {
                    Image(systemName: prop.showOnTopic ? "eye" : "eye.slash")
                        .font(.system(size: 11))
                        .foregroundStyle(prop.showOnTopic ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(prop.showOnTopic ? "Shown on topic bubble (click to hide)" : "Hidden from topic bubble (click to show)")

                Button {
                    controller.removeProperty(prop.id, from: node.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Delete property")
            }

            // Type picker row
            HStack(spacing: 6) {
                DropdownPicker(
                    selection: Binding(
                        get: { prop.type },
                        set: { next in
                            var copy = prop
                            copy.type = next
                            if next == .currency && (copy.currencySymbol?.isEmpty ?? true) {
                                copy.currencySymbol = "$"
                            }
                            if next == .formula && copy.formula == nil && !copy.value.isEmpty {
                                copy.formula = copy.value.hasPrefix("=") ? copy.value : "=\(copy.value)"
                            }
                            if !next.supportsRollup {
                                copy.rollupOp = .none
                            }
                            controller.updateProperty(copy, on: node.id, actionName: "Change Property Type")
                        }
                    ),
                    options: PropertyValueType.allCases.map { DropdownOption($0, title: $0.displayName) },
                    fullWidth: true
                )

                if prop.type == .currency {
                    TextField("$", text: Binding(
                        get: { prop.currencySymbol ?? "$" },
                        set: { sym in
                            var copy = prop
                            copy.currencySymbol = sym
                            controller.updateProperty(copy, on: node.id, actionName: "Currency Symbol")
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 40)
                }
            }

            // Value / Formula editor
            if prop.type == .formula {
                VStack(alignment: .leading, spacing: 5) {
                    TextField("=[Cost] * [Qty]", text: Binding(
                        get: { prop.formula ?? prop.value },
                        set: { expr in
                            var copy = prop
                            copy.formula = expr
                            copy.value = expr
                            controller.updateProperty(copy, on: node.id, actionName: "Edit Formula")
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11.5, design: .monospaced))
                    .controlSize(.small)

                    HStack(spacing: 6) {
                        DropdownActionPopover(
                            title: "Insert…",
                            isPresented: Binding(
                                get: { activeFormulaInsertPropID == prop.id },
                                set: { show in
                                    activeFormulaInsertPropID = show ? prop.id : nil
                                }
                            )
                        ) {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 8) {
                                    formulaMenuSection("Functions") {
                                        formulaInsertButton("SUM(CHILDREN.[Cost])", prop: prop)
                                        formulaInsertButton("AVG(CHILDREN.[Score])", prop: prop)
                                        formulaInsertButton("MIN(CHILDREN.[Cost])", prop: prop)
                                        formulaInsertButton("MAX(CHILDREN.[Cost])", prop: prop)
                                        formulaInsertButton("COUNT(CHILDREN)", prop: prop)
                                        formulaInsertButton("IF([Progress] >= 100, \"Done\", \"Open\")", prop: prop)
                                        formulaInsertButton("ROUND([Value], 2)", prop: prop)
                                    }
                                    Divider()
                                    formulaMenuSection("Built-Ins") {
                                        formulaAppendButton("[Progress]", prop: prop)
                                        formulaAppendButton("[ChildrenCount]", prop: prop)
                                        formulaAppendButton("[DescendantsCount]", prop: prop)
                                        formulaAppendButton("[Priority]", prop: prop)
                                    }
                                    if !allMapPropNames.isEmpty {
                                        Divider()
                                        formulaMenuSection("Map Properties") {
                                            ForEach(allMapPropNames, id: \.self) { key in
                                                formulaAppendButton("[\(key)]", prop: prop)
                                            }
                                        }
                                    }
                                }
                                .padding(8)
                            }
                            .frame(minWidth: 260, maxHeight: 340)
                        }

                        Spacer()

                        if let evalRes {
                            Text("= \(evalRes.displayText)")
                                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                .foregroundStyle(isError ? Color.red : Color.accentColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background((isError ? Color.red : Color.accentColor).opacity(0.12), in: Capsule())
                        }
                    }
                }
            } else if prop.rollupOp != .none {
                HStack {
                    Text("Auto-calculated")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("= \(evalRes?.displayText ?? "0")")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(isError ? Color.red : Color.indigo)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background((isError ? Color.red : Color.indigo).opacity(0.14), in: Capsule())
                }
            } else if prop.type == .boolean {
                Toggle("Value", isOn: Binding(
                    get: { evalRes?.value.boolValue ?? false },
                    set: { b in
                        var copy = prop
                        copy.value = b ? "true" : "false"
                        controller.updateProperty(copy, on: node.id)
                    }
                ))
                .controlSize(.small)
            } else if prop.type == .date {
                let parsed = parseSimpleDate(prop.value)
                HStack {
                    DatePicker("", selection: Binding(
                        get: { parsed ?? Date() },
                        set: { d in
                            var copy = prop
                            copy.value = Self.isoDayFormatter.string(from: d)
                            controller.updateProperty(copy, on: node.id)
                        }
                    ), displayedComponents: .date)
                    .labelsHidden()
                    .controlSize(.small)
                    Spacer()
                    if !prop.value.isEmpty {
                        Button("Clear") {
                            var copy = prop
                            copy.value = ""
                            controller.updateProperty(copy, on: node.id)
                        }
                        .font(.caption2)
                        .buttonStyle(.borderless)
                    }
                }
            } else {
                HStack(spacing: 6) {
                    TextField(prop.type == .text ? "Value" : "0", text: Binding(
                        get: { prop.value },
                        set: { val in
                            var copy = prop
                            copy.value = val
                            controller.updateProperty(copy, on: node.id)
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)

                    if isComputed, let evalRes {
                        Text("= \(evalRes.displayText)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(isError ? .red : .accentColor)
                    }
                }
            }

            // Auto-Calc Roll-Up options (for numeric / currency / percent fields)
            if prop.type.supportsRollup {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("Roll-Up").font(.caption2).foregroundStyle(.secondary)
                        DropdownPicker(
                            selection: Binding(
                                get: { prop.rollupOp },
                                set: { op in
                                    var copy = prop
                                    copy.rollupOp = op
                                    controller.updateProperty(copy, on: node.id, actionName: "Change Roll-Up")
                                }
                            ),
                            options: PropertyRollupOp.allCases.map { DropdownOption($0, title: $0.displayName) },
                            fullWidth: true
                        )
                    }

                    if prop.rollupOp != .none {
                        HStack(spacing: 6) {
                            Text("Scope").font(.caption2).foregroundStyle(.secondary)
                            DropdownPicker(
                                selection: Binding(
                                    get: { prop.rollupScope },
                                    set: { sc in
                                        var copy = prop
                                        copy.rollupScope = sc
                                        controller.updateProperty(copy, on: node.id, actionName: "Change Roll-Up Scope")
                                    }
                                ),
                                options: PropertyRollupScope.allCases.map { DropdownOption($0, title: $0.displayName) },
                                fullWidth: true
                            )
                        }
                    }
                }
            }
        }
        .padding(9)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isError ? Color.red.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func formulaMenuSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.bottom, 2)
            content()
        }
    }

    private func formulaInsertButton(_ snippet: String, prop: TopicProperty) -> some View {
        Button {
            var copy = prop
            copy.formula = "=\(snippet)"
            copy.value = "=\(snippet)"
            controller.updateProperty(copy, on: node.id, actionName: "Insert Formula")
            activeFormulaInsertPropID = nil
        } label: {
            Text(snippet)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func formulaAppendButton(_ token: String, prop: TopicProperty) -> some View {
        Button {
            var copy = prop
            let existing = (copy.formula ?? copy.value).trimmingCharacters(in: .whitespaces)
            let updated = existing.isEmpty ? "=\(token)" : "\(existing) \(token)"
            copy.formula = updated
            copy.value = updated
            controller.updateProperty(copy, on: node.id, actionName: "Insert Reference")
            activeFormulaInsertPropID = nil
        } label: {
            Text(token)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func addNewProperty() {
        let trimmed = newPropName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Field \(node.properties.count + 1)" : trimmed
        let prop = TopicProperty(
            name: name,
            type: newPropType,
            value: newPropType == .boolean ? "false" : "",
            formula: newPropType == .formula ? "=" : nil,
            currencySymbol: newPropType == .currency ? "$" : nil,
            showOnTopic: true
        )
        controller.addProperty(prop, to: node.id)
        newPropName = ""
    }

    private func inferPropertyType(forKey key: String) -> PropertyValueType {
        for n in controller.map.nodes.values {
            if let match = n.properties.first(where: { $0.name.caseInsensitiveCompare(key) == .orderedSame }) {
                return match.type == .formula ? .number : match.type
            }
        }
        return .number
    }

    private static let isoDayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df
    }()

    private func parseSimpleDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return Self.isoDayFormatter.date(from: trimmed)
    }
}
