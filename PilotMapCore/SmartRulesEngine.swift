import Foundation

public struct SmartRulesResult: Equatable, Sendable {
    public var styleOverrides: [UUID: TopicStyle]
    public var addedIcons: [UUID: [String]]
    public var addedTags: [UUID: [String]]
    public var matchedRuleIDsByNode: [UUID: [UUID]]
    public var matchedNodeIDsByRule: [UUID: Set<UUID>]

    public static let empty = SmartRulesResult(
        styleOverrides: [:],
        addedIcons: [:],
        addedTags: [:],
        matchedRuleIDsByNode: [:],
        matchedNodeIDsByRule: [:]
    )

    public init(
        styleOverrides: [UUID: TopicStyle],
        addedIcons: [UUID: [String]],
        addedTags: [UUID: [String]],
        matchedRuleIDsByNode: [UUID: [UUID]],
        matchedNodeIDsByRule: [UUID: Set<UUID>]
    ) {
        self.styleOverrides = styleOverrides
        self.addedIcons = addedIcons
        self.addedTags = addedTags
        self.matchedRuleIDsByNode = matchedRuleIDsByNode
        self.matchedNodeIDsByRule = matchedNodeIDsByRule
    }

    /// Returns a non-destructive copy of `node` with matching SmartRule style, icon, and tag overrides merged in.
    public func effectiveNode(_ node: TopicNode) -> TopicNode {
        let sOverride = styleOverrides[node.id]
        let extraIcons = addedIcons[node.id]
        let extraTags = addedTags[node.id]
        guard sOverride != nil || extraIcons != nil || extraTags != nil else {
            return node
        }
        var copy = node
        if let ov = sOverride {
            var merged = copy.style ?? TopicStyle()
            if let v = ov.fillHex { merged.fillHex = v }
            if let v = ov.strokeHex { merged.strokeHex = v }
            if let v = ov.textHex { merged.textHex = v }
            if let v = ov.borderWidth { merged.borderWidth = v }
            if let v = ov.shape { merged.shape = v }
            if let v = ov.isBold { merged.isBold = v }
            if let v = ov.isItalic { merged.isItalic = v }
            if let v = ov.isStrikethrough { merged.isStrikethrough = v }
            copy.style = merged
        }
        if let extraIcons {
            for icon in extraIcons where !copy.icons.contains(icon) {
                copy.icons.append(icon)
            }
        }
        if let extraTags {
            for tag in extraTags where !copy.tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                copy.tags.append(tag)
            }
        }
        return copy
    }
}

public enum SmartRulesEngine {
    public static func evaluate(
        map: MindMapData,
        evaluation: MapEvaluationResult,
        now: Date = Date()
    ) -> SmartRulesResult {
        guard !map.smartRules.isEmpty else { return .empty }
        let enabledRules = map.smartRules.filter(\.isEnabled)
        guard !enabledRules.isEmpty else { return .empty }

        var styleOverrides: [UUID: TopicStyle] = [:]
        var addedIcons: [UUID: [String]] = [:]
        var addedTags: [UUID: [String]] = [:]
        var matchedRuleIDsByNode: [UUID: [UUID]] = [:]
        var matchedNodeIDsByRule: [UUID: Set<UUID>] = [:]

        for rule in enabledRules {
            guard !rule.conditions.isEmpty else { continue }
            var ruleMatches = Set<UUID>()
            for (nodeID, node) in map.nodes {
                let isMatch: Bool
                switch rule.matchMode {
                case .all:
                    isMatch = rule.conditions.allSatisfy { evaluateCondition($0, on: node, in: map, evaluation: evaluation, now: now) }
                case .any:
                    isMatch = rule.conditions.contains { evaluateCondition($0, on: node, in: map, evaluation: evaluation, now: now) }
                }
                guard isMatch else { continue }
                ruleMatches.insert(nodeID)
                matchedRuleIDsByNode[nodeID, default: []].append(rule.id)

                for action in rule.actions {
                    applyAction(action, nodeID: nodeID, styleOverrides: &styleOverrides, addedIcons: &addedIcons, addedTags: &addedTags)
                }
            }
            matchedNodeIDsByRule[rule.id] = ruleMatches
        }

        return SmartRulesResult(
            styleOverrides: styleOverrides,
            addedIcons: addedIcons,
            addedTags: addedTags,
            matchedRuleIDsByNode: matchedRuleIDsByNode,
            matchedNodeIDsByRule: matchedNodeIDsByRule
        )
    }

    public static func evaluateCondition(
        _ condition: SmartRuleCondition,
        on node: TopicNode,
        in map: MindMapData,
        evaluation: MapEvaluationResult,
        now: Date = Date()
    ) -> Bool {
        switch condition.field {
        case .title:
            return compareText(node.title, op: condition.op, target: condition.value)

        case .tag:
            let normTarget = condition.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch condition.op {
            case .isEmpty: return node.tags.isEmpty
            case .isNotEmpty: return !node.tags.isEmpty
            case .equals:
                return node.tags.contains { $0.lowercased() == normTarget || $0.dropFirst().lowercased() == normTarget }
            case .notEquals:
                return !node.tags.contains { $0.lowercased() == normTarget || $0.dropFirst().lowercased() == normTarget }
            case .contains:
                return node.tags.contains { $0.lowercased().contains(normTarget) }
            case .notContains:
                return !node.tags.contains { $0.lowercased().contains(normTarget) }
            default:
                return false
            }

        case .icon:
            let normTarget = condition.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            switch condition.op {
            case .isEmpty: return node.icons.isEmpty
            case .isNotEmpty: return !node.icons.isEmpty
            case .equals:
                return node.icons.contains { $0.lowercased() == normTarget }
            case .notEquals:
                return !node.icons.contains { $0.lowercased() == normTarget }
            case .contains:
                return node.icons.contains { $0.lowercased().contains(normTarget) }
            case .notContains:
                return !node.icons.contains { $0.lowercased().contains(normTarget) }
            default:
                return false
            }

        case .taskStatus:
            let status: String
            if let task = node.task {
                if task.isDone {
                    status = "done"
                } else if let due = task.dueDate, due < now {
                    status = "overdue"
                } else {
                    status = "open"
                }
            } else {
                status = "none"
            }
            if condition.op == .isEmpty { return node.task == nil }
            if condition.op == .isNotEmpty { return node.task != nil }
            return compareText(status, op: condition.op, target: condition.value)

        case .taskPriority:
            guard let p = node.task?.priority else {
                return condition.op == .isEmpty
            }
            if condition.op == .isNotEmpty { return true }
            if condition.op == .isEmpty { return false }
            return compareNumber(Double(p), op: condition.op, target: condition.value)

        case .taskProgress:
            guard let task = node.task else {
                return condition.op == .isEmpty
            }
            let pct = Double(task.progress ?? (task.isDone ? 100 : 0))
            if condition.op == .isNotEmpty { return true }
            if condition.op == .isEmpty { return false }
            return compareNumber(pct, op: condition.op, target: condition.value)

        case .propertyValue:
            let key = (condition.propertyName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { return false }
            let evalVal = evaluation.value(nodeID: node.id, propertyName: key)
            guard let val = evalVal, !val.isEmpty else {
                return condition.op == .isEmpty || condition.op == .isFalse
            }
            if condition.op == .isNotEmpty { return true }
            if condition.op == .isEmpty { return false }
            if condition.op == .isTrue { return val.boolValue }
            if condition.op == .isFalse { return !val.boolValue }
            if let num = val.numericValue, let targetNum = FormulaEngine.parseNumericString(condition.value) {
                return compareNumericValues(num, op: condition.op, target: targetNum)
            }
            return compareText(val.stringValue, op: condition.op, target: condition.value)

        case .depth:
            return compareNumber(Double(map.depth(of: node.id)), op: condition.op, target: condition.value)

        case .childCount:
            let count = node.childIDs.filter { cid in
                guard let c = map.nodes[cid] else { return false }
                return !c.isCallout && !c.isSummary
            }.count
            return compareNumber(Double(count), op: condition.op, target: condition.value)

        case .hasNotes:
            let flag = !(node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            return compareBool(flag, op: condition.op, target: condition.value)

        case .hasAttachments:
            return compareBool(!node.attachments.isEmpty, op: condition.op, target: condition.value)

        case .hasEmails:
            return compareBool(!node.emails.isEmpty, op: condition.op, target: condition.value)
        }
    }

    private static func applyAction(
        _ action: SmartRuleAction,
        nodeID: UUID,
        styleOverrides: inout [UUID: TopicStyle],
        addedIcons: inout [UUID: [String]],
        addedTags: inout [UUID: [String]]
    ) {
        switch action.kind {
        case .setFillColor:
            let hex = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !hex.isEmpty else { return }
            var st = styleOverrides[nodeID] ?? TopicStyle()
            st.fillHex = hex
            styleOverrides[nodeID] = st
        case .setBorderColor:
            let hex = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !hex.isEmpty else { return }
            var st = styleOverrides[nodeID] ?? TopicStyle()
            st.strokeHex = hex
            styleOverrides[nodeID] = st
        case .setTextColor:
            let hex = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !hex.isEmpty else { return }
            var st = styleOverrides[nodeID] ?? TopicStyle()
            st.textHex = hex
            styleOverrides[nodeID] = st
        case .setShape:
            if let shape = TopicShape(rawValue: action.value) {
                var st = styleOverrides[nodeID] ?? TopicStyle()
                st.shape = shape
                styleOverrides[nodeID] = st
            }
        case .setBold:
            let lower = action.value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isBold = lower.isEmpty || ["true", "yes", "1"].contains(lower)
            var st = styleOverrides[nodeID] ?? TopicStyle()
            st.isBold = isBold
            styleOverrides[nodeID] = st
        case .addIcon:
            let icon = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !icon.isEmpty else { return }
            if !(addedIcons[nodeID]?.contains(icon) ?? false) {
                addedIcons[nodeID, default: []].append(icon)
            }
        case .addTag:
            let raw = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return }
            let norm = (raw.hasPrefix("#") || raw.hasPrefix("@")) ? raw : "#\(raw)"
            if !(addedTags[nodeID]?.contains(where: { $0.caseInsensitiveCompare(norm) == .orderedSame }) ?? false) {
                addedTags[nodeID, default: []].append(norm)
            }
        case .setProperty:
            break // Applied only when user chooses "Bake Into Topics" permanently
        }
    }

    public static func compareText(_ lhs: String, op: SmartRuleOperator, target: String) -> Bool {
        let a = lhs.lowercased()
        let b = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch op {
        case .equals: return a == b
        case .notEquals: return a != b
        case .contains: return b.isEmpty ? true : a.contains(b)
        case .notContains: return b.isEmpty ? true : !a.contains(b)
        case .isEmpty: return a.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .isNotEmpty: return !a.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .isTrue: return ["true", "yes", "1"].contains(a)
        case .isFalse: return ["false", "no", "0", ""].contains(a)
        case .greaterThan:
            if let an = FormulaEngine.parseNumericString(lhs), let bn = FormulaEngine.parseNumericString(target) { return an > bn }
            return a > b
        case .greaterOrEqual:
            if let an = FormulaEngine.parseNumericString(lhs), let bn = FormulaEngine.parseNumericString(target) { return an >= bn }
            return a >= b
        case .lessThan:
            if let an = FormulaEngine.parseNumericString(lhs), let bn = FormulaEngine.parseNumericString(target) { return an < bn }
            return a < b
        case .lessOrEqual:
            if let an = FormulaEngine.parseNumericString(lhs), let bn = FormulaEngine.parseNumericString(target) { return an <= bn }
            return a <= b
        }
    }

    private static func compareNumber(_ lhs: Double, op: SmartRuleOperator, target: String) -> Bool {
        guard let rhs = FormulaEngine.parseNumericString(target) else { return false }
        return compareNumericValues(lhs, op: op, target: rhs)
    }

    private static func compareNumericValues(_ lhs: Double, op: SmartRuleOperator, target: Double) -> Bool {
        switch op {
        case .equals: return abs(lhs - target) < 1e-9
        case .notEquals: return abs(lhs - target) >= 1e-9
        case .greaterThan: return lhs > target
        case .greaterOrEqual: return lhs >= target - 1e-9
        case .lessThan: return lhs < target
        case .lessOrEqual: return lhs <= target + 1e-9
        case .contains: return FormulaEngine.formatPlainNumber(lhs).contains(FormulaEngine.formatPlainNumber(target))
        case .notContains: return !FormulaEngine.formatPlainNumber(lhs).contains(FormulaEngine.formatPlainNumber(target))
        case .isEmpty: return false
        case .isNotEmpty: return true
        case .isTrue: return abs(lhs) > 1e-9
        case .isFalse: return abs(lhs) <= 1e-9
        }
    }

    private static func compareBool(_ lhs: Bool, op: SmartRuleOperator, target: String) -> Bool {
        switch op {
        case .isTrue: return lhs
        case .isFalse: return !lhs
        case .isEmpty: return !lhs
        case .isNotEmpty: return lhs
        case .equals:
            let lower = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rhs = ["true", "yes", "1"].contains(lower)
            return lhs == rhs
        case .notEquals:
            let lower = target.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rhs = ["true", "yes", "1"].contains(lower)
            return lhs != rhs
        default:
            return lhs
        }
    }

    // MARK: - Starter Presets

    public static let starterPresets: [SmartRule] = [
        SmartRule(
            name: "Highlight Overdue Tasks",
            isEnabled: true,
            matchMode: .all,
            conditions: [
                SmartRuleCondition(field: .taskStatus, op: .equals, value: "overdue")
            ],
            actions: [
                SmartRuleAction(kind: .setFillColor, value: "#FEE2E2"),
                SmartRuleAction(kind: .setBorderColor, value: "#DC2626"),
                SmartRuleAction(kind: .addIcon, value: "flag.red")
            ]
        ),
        SmartRule(
            name: "Celebrate Completed Tasks",
            isEnabled: true,
            matchMode: .all,
            conditions: [
                SmartRuleCondition(field: .taskStatus, op: .equals, value: "done")
            ],
            actions: [
                SmartRuleAction(kind: .setFillColor, value: "#DCFCE7"),
                SmartRuleAction(kind: .setBorderColor, value: "#16A34A"),
                SmartRuleAction(kind: .addIcon, value: "check")
            ]
        ),
        SmartRule(
            name: "Flag Priority 1 Topics",
            isEnabled: true,
            matchMode: .all,
            conditions: [
                SmartRuleCondition(field: .icon, op: .contains, value: "p1")
            ],
            actions: [
                SmartRuleAction(kind: .setBorderColor, value: "#F59E0B"),
                SmartRuleAction(kind: .setBold, value: "true")
            ]
        ),
        SmartRule(
            name: "Budget Over $1,000 Alert",
            isEnabled: true,
            matchMode: .all,
            conditions: [
                SmartRuleCondition(field: .propertyValue, propertyName: "Budget", op: .greaterThan, value: "1000")
            ],
            actions: [
                SmartRuleAction(kind: .setFillColor, value: "#FFEDD5"),
                SmartRuleAction(kind: .setBorderColor, value: "#EA580C"),
                SmartRuleAction(kind: .addIcon, value: "warning")
            ]
        )
    ]
}
