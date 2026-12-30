import Foundation

// MARK: - Evaluated Value & Results

public enum EvaluatedValue: Equatable, Sendable {
    case number(Double)
    case text(String)
    case bool(Bool)
    case empty
    case error(String)

    public var numericValue: Double? {
        switch self {
        case .number(let d):
            return d.isFinite ? d : nil
        case .bool(let b):
            return b ? 1.0 : 0.0
        case .text(let s):
            return FormulaEngine.parseNumericString(s)
        case .empty, .error:
            return nil
        }
    }

    public var boolValue: Bool {
        switch self {
        case .bool(let b):
            return b
        case .number(let d):
            return abs(d) > 1e-12
        case .text(let s):
            let lower = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.isEmpty || lower == "false" || lower == "no" || lower == "0" { return false }
            return true
        case .empty, .error:
            return false
        }
    }

    public var stringValue: String {
        switch self {
        case .number(let d):
            return FormulaEngine.formatPlainNumber(d)
        case .text(let s):
            return s
        case .bool(let b):
            return b ? "Yes" : "No"
        case .empty:
            return ""
        case .error(let msg):
            return msg
        }
    }

    public var isError: Bool {
        if case .error = self { return true }
        return false
    }

    public var isEmpty: Bool {
        if case .empty = self { return true }
        if case .text(let s) = self { return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return false
    }

    public func formatted(type: PropertyValueType, currencySymbol: String? = nil) -> String {
        switch self {
        case .error(let msg):
            return msg
        case .empty:
            return ""
        case .bool(let b):
            return b ? "Yes" : "No"
        case .text(let s):
            if let num = FormulaEngine.parseNumericString(s) {
                if type == .currency { return FormulaEngine.formatCurrency(num, symbol: currencySymbol ?? "$") }
                if type == .percent { return "\(FormulaEngine.formatGroupedNumber(num, maxDecimals: 2))%" }
                if type == .number { return FormulaEngine.formatGroupedNumber(num, maxDecimals: 2) }
            }
            if type == .boolean {
                return boolValue ? "Yes" : "No"
            }
            return s
        case .number(let d):
            switch type {
            case .currency:
                return FormulaEngine.formatCurrency(d, symbol: currencySymbol ?? "$")
            case .percent:
                return "\(FormulaEngine.formatGroupedNumber(d, maxDecimals: 2))%"
            case .boolean:
                return abs(d) > 1e-12 ? "Yes" : "No"
            case .text, .date, .number, .formula:
                return FormulaEngine.formatGroupedNumber(d, maxDecimals: 2)
            }
        }
    }
}

public struct PropertyEvalResult: Equatable, Sendable {
    public var propertyID: UUID
    public var name: String
    public var value: EvaluatedValue
    public var displayText: String
    public var isComputed: Bool
    public var isError: Bool

    public init(
        propertyID: UUID,
        name: String,
        value: EvaluatedValue,
        displayText: String,
        isComputed: Bool,
        isError: Bool
    ) {
        self.propertyID = propertyID
        self.name = name
        self.value = value
        self.displayText = displayText
        self.isComputed = isComputed
        self.isError = isError
    }
}

public struct MapEvaluationResult: Equatable, Sendable {
    public var byNode: [UUID: [UUID: PropertyEvalResult]]
    public var byNodeAndName: [UUID: [String: PropertyEvalResult]]

    public static let empty = MapEvaluationResult(byNode: [:], byNodeAndName: [:])

    public init(
        byNode: [UUID: [UUID: PropertyEvalResult]],
        byNodeAndName: [UUID: [String: PropertyEvalResult]]
    ) {
        self.byNode = byNode
        self.byNodeAndName = byNodeAndName
    }

    public func result(nodeID: UUID, propertyID: UUID) -> PropertyEvalResult? {
        byNode[nodeID]?[propertyID]
    }

    public func value(nodeID: UUID, propertyName: String) -> EvaluatedValue? {
        let key = propertyName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return byNodeAndName[nodeID]?[key]?.value
    }

    public func result(nodeID: UUID, propertyName: String) -> PropertyEvalResult? {
        let key = propertyName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return byNodeAndName[nodeID]?[key]
    }
}

// MARK: - Formula & Roll-Up Engine

public enum FormulaEngine {
    public static func evaluateAll(map: MindMapData) -> MapEvaluationResult {
        var evaluator = Evaluator(map: map)
        var byNode: [UUID: [UUID: PropertyEvalResult]] = [:]
        var byNodeAndName: [UUID: [String: PropertyEvalResult]] = [:]

        for (nodeID, node) in map.nodes {
            guard !node.properties.isEmpty else { continue }
            var idMap: [UUID: PropertyEvalResult] = [:]
            var nameMap: [String: PropertyEvalResult] = [:]
            for prop in node.properties {
                let res = evaluator.evaluateProperty(nodeID: nodeID, prop: prop)
                idMap[prop.id] = res
                let norm = prop.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !norm.isEmpty {
                    nameMap[norm] = res
                }
            }
            byNode[nodeID] = idMap
            byNodeAndName[nodeID] = nameMap
        }

        return MapEvaluationResult(byNode: byNode, byNodeAndName: byNodeAndName)
    }

    // MARK: - Number Parsing & Locale-Independent Formatting

    public static func parseNumericString(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let isParenNegative = s.hasPrefix("(") && s.hasSuffix(")")
        if isParenNegative {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        let stripChars = ["$", "€", "£", "¥", "₹", "CHF", "USD", "EUR", "GBP", "CAD", "AUD", ",", "%", " "]
        for tok in stripChars {
            s = s.replacingOccurrences(of: tok, with: "")
        }
        guard !s.isEmpty, let num = Double(s), num.isFinite else { return nil }
        return isParenNegative ? -num : num
    }

    public static func formatPlainNumber(_ d: Double) -> String {
        guard d.isFinite else { return "#NUM!" }
        if abs(d) < 1e-12 { return "0" }
        let rounded = (d * 1_000_000.0).rounded() / 1_000_000.0
        if abs(rounded - rounded.rounded()) < 1e-9, abs(rounded) < 1e15 {
            return String(format: "%.0f", rounded.rounded())
        }
        var str = String(format: "%.6f", rounded)
        while str.hasSuffix("0") { str.removeLast() }
        if str.hasSuffix(".") { str.removeLast() }
        return str
    }

    public static func formatGroupedNumber(_ d: Double, maxDecimals: Int = 2) -> String {
        guard d.isFinite else { return "#NUM!" }
        let neg = d < -1e-12
        let mag = abs(d)
        let scale = pow(10.0, Double(maxDecimals))
        let rounded = (mag * scale).rounded() / scale
        let intPart = Int64(floor(rounded + 1e-12))
        let fracVal = max(0.0, rounded - Double(intPart))

        // Group integer part with commas (locale-independent)
        let intStr = String(intPart)
        var grouped = ""
        for (idx, ch) in intStr.reversed().enumerated() {
            if idx > 0 && idx % 3 == 0 { grouped.append(",") }
            grouped.append(ch)
        }
        let intFormatted = String(grouped.reversed())

        var fracFormatted = ""
        if maxDecimals > 0 && fracVal > 1e-9 {
            var raw = String(format: "%.\(maxDecimals)f", fracVal)
            if let dot = raw.firstIndex(of: ".") {
                raw = String(raw[raw.index(after: dot)...])
                while raw.hasSuffix("0") { raw.removeLast() }
                if !raw.isEmpty { fracFormatted = ".\(raw)" }
            }
        }
        let sign = (neg && !(intPart == 0 && fracFormatted.isEmpty)) ? "-" : ""
        return "\(sign)\(intFormatted)\(fracFormatted)"
    }

    public static func formatCurrency(_ d: Double, symbol: String = "$") -> String {
        guard d.isFinite else { return "#NUM!" }
        let sym = symbol.isEmpty ? "$" : symbol
        let neg = d < -1e-12
        let mag = abs(d)
        let rounded = (mag * 100.0).rounded() / 100.0
        let intPart = Int64(floor(rounded + 1e-12))
        let cents = Int(((rounded - Double(intPart)) * 100.0).rounded())

        let intStr = String(intPart)
        var grouped = ""
        for (idx, ch) in intStr.reversed().enumerated() {
            if idx > 0 && idx % 3 == 0 { grouped.append(",") }
            grouped.append(ch)
        }
        let intFormatted = String(grouped.reversed())
        let sign = (neg && !(intPart == 0 && cents == 0)) ? "-" : ""
        if cents == 0 {
            return "\(sign)\(sym)\(intFormatted)"
        }
        return "\(sign)\(sym)\(intFormatted).\(String(format: "%02d", cents))"
    }

    // MARK: - Recursive Evaluator with Cycle Protection

    private struct PropKey: Hashable {
        let nodeID: UUID
        let propertyID: UUID
    }

    private struct Evaluator {
        let map: MindMapData
        var cache: [PropKey: PropertyEvalResult] = [:]
        var stack: Set<PropKey> = []

        mutating func evaluateProperty(nodeID: UUID, prop: TopicProperty) -> PropertyEvalResult {
            let key = PropKey(nodeID: nodeID, propertyID: prop.id)
            if let cached = cache[key] { return cached }
            if stack.contains(key) {
                return PropertyEvalResult(
                    propertyID: prop.id,
                    name: prop.name,
                    value: .error("#CYCLE!"),
                    displayText: "#CYCLE!",
                    isComputed: true,
                    isError: true
                )
            }

            stack.insert(key)
            defer { stack.remove(key) }

            let val: EvaluatedValue
            let isComputed: Bool

            if prop.rollupOp != .none {
                isComputed = true
                val = evaluateRollup(nodeID: nodeID, prop: prop)
            } else if let expr = formulaExpression(for: prop) {
                isComputed = true
                val = evaluateFormula(expr, nodeID: nodeID)
            } else {
                isComputed = false
                val = evaluateManualValue(prop)
            }

            let display = val.formatted(type: prop.type, currencySymbol: prop.currencySymbol)
            let result = PropertyEvalResult(
                propertyID: prop.id,
                name: prop.name,
                value: val,
                displayText: display,
                isComputed: isComputed,
                isError: val.isError
            )
            cache[key] = result
            return result
        }

        private func formulaExpression(for prop: TopicProperty) -> String? {
            if let f = prop.formula?.trimmingCharacters(in: .whitespacesAndNewlines), !f.isEmpty {
                return f.hasPrefix("=") ? String(f.dropFirst()) : f
            }
            let rawVal = prop.value.trimmingCharacters(in: .whitespacesAndNewlines)
            if rawVal.hasPrefix("=") && rawVal.count > 1 {
                return String(rawVal.dropFirst())
            }
            if prop.type == .formula && !rawVal.isEmpty {
                return rawVal
            }
            return nil
        }

        private func evaluateManualValue(_ prop: TopicProperty) -> EvaluatedValue {
            let trimmed = prop.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .empty }
            switch prop.type {
            case .number, .currency, .percent:
                if let num = FormulaEngine.parseNumericString(trimmed) {
                    return .number(num)
                }
                return .text(trimmed)
            case .boolean:
                let lower = trimmed.lowercased()
                if ["true", "yes", "1", "y", "on"].contains(lower) { return .bool(true) }
                if ["false", "no", "0", "n", "off"].contains(lower) { return .bool(false) }
                return .bool(false)
            case .text, .date, .formula:
                return .text(trimmed)
            }
        }

        private func targetNodeIDs(for nodeID: UUID, scope: PropertyRollupScope) -> [UUID] {
            guard let node = map.nodes[nodeID] else { return [] }
            switch scope {
            case .directChildren:
                return node.childIDs.filter { cid in
                    guard let c = map.nodes[cid] else { return false }
                    return !c.isCallout && !c.isSummary
                }
            case .allDescendants:
                var result: [UUID] = []
                var queue: [UUID] = node.childIDs
                var visited = Set<UUID>([nodeID])
                while !queue.isEmpty {
                    let cid = queue.removeFirst()
                    guard !visited.contains(cid), let c = map.nodes[cid] else { continue }
                    visited.insert(cid)
                    if !c.isCallout && !c.isSummary {
                        result.append(cid)
                    }
                    queue.append(contentsOf: c.childIDs)
                }
                return result
            }
        }

        mutating func evaluatePropertyByName(nodeID: UUID, name: String) -> EvaluatedValue? {
            guard let node = map.nodes[nodeID] else { return nil }
            let target = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let prop = node.properties.first(where: { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == target }) {
                return evaluateProperty(nodeID: nodeID, prop: prop).value
            }
            return nil
        }

        mutating func evaluateBuiltIn(nodeID: UUID, name: String) -> EvaluatedValue? {
            guard let node = map.nodes[nodeID] else { return nil }
            switch name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "title":
                return .text(node.title)
            case "progress":
                return .number(Double(node.task?.progress ?? (node.task?.isDone == true ? 100 : 0)))
            case "priority":
                return node.task?.priority.map { .number(Double($0)) } ?? .empty
            case "isdone", "done":
                return .bool(node.task?.isDone ?? false)
            case "children", "childrencount":
                return .number(Double(targetNodeIDs(for: nodeID, scope: .directChildren).count))
            case "descendants", "descendantscount":
                return .number(Double(targetNodeIDs(for: nodeID, scope: .allDescendants).count))
            default:
                return nil
            }
        }

        private mutating func evaluateRollup(nodeID: UUID, prop: TopicProperty) -> EvaluatedValue {
            let explicitKey = prop.rollupSourceKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let sourceKey = explicitKey.isEmpty ? prop.name : explicitKey
            let targets = targetNodeIDs(for: nodeID, scope: prop.rollupScope)

            var values: [EvaluatedValue] = []
            for tid in targets {
                if let val = evaluatePropertyByName(nodeID: tid, name: sourceKey) {
                    if val.isError { return val }
                    values.append(val)
                }
            }

            if prop.rollupOp == .count {
                if values.isEmpty && explicitKey.isEmpty {
                    return .number(Double(targets.count))
                }
                return .number(Double(values.filter { !$0.isEmpty }.count))
            }

            let numbers = values.compactMap { $0.numericValue }
            switch prop.rollupOp {
            case .none:
                return .empty
            case .sum:
                return .number(numbers.reduce(0.0, +))
            case .average:
                guard !numbers.isEmpty else { return .number(0) }
                return .number(numbers.reduce(0.0, +) / Double(numbers.count))
            case .min:
                guard let m = numbers.min() else { return .empty }
                return .number(m)
            case .max:
                guard let m = numbers.max() else { return .empty }
                return .number(m)
            case .count:
                return .number(Double(values.count))
            }
        }

        mutating func evaluateFormula(_ expr: String, nodeID: UUID) -> EvaluatedValue {
            let tokens: [Token]
            do {
                tokens = try Lexer.tokenize(expr)
            } catch let err as FormulaError {
                return .error(err.code)
            } catch {
                return .error("#ERR!")
            }
            guard !tokens.isEmpty else { return .empty }
            var parser = Parser(tokens: tokens, nodeID: nodeID, evaluator: self)
            let result = parser.parseExpressionTop()
            self = parser.evaluator
            return result
        }
    }

    // MARK: - Lexer & Recursive-Descent Parser

    private struct FormulaError: Error {
        let code: String
    }

    private enum Token: Equatable {
        case number(Double)
        case string(String)
        case bool(Bool)
        case identifier(String)
        case bracketProp(String) // [Property Name]
        case dot
        case comma
        case lparen
        case rparen
        case op(String)
    }

    private enum Lexer {
        static func tokenize(_ input: String) throws -> [Token] {
            var tokens: [Token] = []
            let chars = Array(input)
            var i = 0

            while i < chars.count {
                let ch = chars[i]
                if ch.isWhitespace { i += 1; continue }

                if ch == "(" { tokens.append(.lparen); i += 1; continue }
                if ch == ")" { tokens.append(.rparen); i += 1; continue }
                if ch == "," { tokens.append(.comma); i += 1; continue }
                if ch == "." { tokens.append(.dot); i += 1; continue }

                // Bracketed property name: [Unit Cost]
                if ch == "[" {
                    i += 1
                    var name = ""
                    while i < chars.count && chars[i] != "]" {
                        name.append(chars[i])
                        i += 1
                    }
                    guard i < chars.count else { throw FormulaError(code: "#SYNTAX!") }
                    i += 1
                    tokens.append(.bracketProp(name))
                    continue
                }

                // String literal
                if ch == "\"" || ch == "'" {
                    let quote = ch
                    i += 1
                    var str = ""
                    while i < chars.count && chars[i] != quote {
                        if chars[i] == "\\" && i + 1 < chars.count {
                            i += 1
                        }
                        str.append(chars[i])
                        i += 1
                    }
                    guard i < chars.count else { throw FormulaError(code: "#SYNTAX!") }
                    i += 1
                    tokens.append(.string(str))
                    continue
                }

                // Number literal
                if ch.isNumber || (ch == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                    var numStr = ""
                    while i < chars.count && (chars[i].isNumber || chars[i] == ".") {
                        numStr.append(chars[i])
                        i += 1
                    }
                    guard let d = Double(numStr) else { throw FormulaError(code: "#NUM!") }
                    tokens.append(.number(d))
                    continue
                }

                // Multi-char operators
                if i + 1 < chars.count {
                    let two = String([ch, chars[i + 1]])
                    if ["==", "!=", "<>", "<=", ">="].contains(two) {
                        tokens.append(.op(two))
                        i += 2
                        continue
                    }
                }

                // Single-char operators
                if "+-*/^&=< >!".contains(ch) && ch != " " {
                    tokens.append(.op(String(ch)))
                    i += 1
                    continue
                }

                // Identifier or boolean keyword
                if ch.isLetter || ch == "_" {
                    var ident = ""
                    while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") {
                        ident.append(chars[i])
                        i += 1
                    }
                    let upper = ident.uppercased()
                    if upper == "TRUE" {
                        tokens.append(.bool(true))
                    } else if upper == "FALSE" {
                        tokens.append(.bool(false))
                    } else {
                        tokens.append(.identifier(ident))
                    }
                    continue
                }

                throw FormulaError(code: "#SYNTAX!")
            }
            return tokens
        }
    }

    private struct Parser {
        let tokens: [Token]
        let nodeID: UUID
        var evaluator: Evaluator
        var pos: Int = 0

        private var current: Token? { pos < tokens.count ? tokens[pos] : nil }
        private mutating func advance() -> Token? {
            guard pos < tokens.count else { return nil }
            let t = tokens[pos]
            pos += 1
            return t
        }

        mutating func parseExpressionTop() -> EvaluatedValue {
            let val = parseComparison()
            if pos < tokens.count {
                return .error("#SYNTAX!")
            }
            return val
        }

        private mutating func parseComparison() -> EvaluatedValue {
            var left = parseConcat()
            while case .op(let op) = current, ["=", "==", "!=", "<>", "<", "<=", ">", ">="].contains(op) {
                _ = advance()
                let right = parseConcat()
                if left.isError { return left }
                if right.isError { return right }
                left = applyComparison(op, left, right)
            }
            return left
        }

        private mutating func parseConcat() -> EvaluatedValue {
            var left = parseAdditive()
            while case .op("&") = current {
                _ = advance()
                let right = parseAdditive()
                if left.isError { return left }
                if right.isError { return right }
                left = .text(left.stringValue + right.stringValue)
            }
            return left
        }

        private mutating func parseAdditive() -> EvaluatedValue {
            var left = parseMultiplicative()
            while case .op(let op) = current, op == "+" || op == "-" {
                _ = advance()
                let right = parseMultiplicative()
                if left.isError { return left }
                if right.isError { return right }
                let l = left.numericValue ?? (left.isEmpty ? 0 : nil)
                let r = right.numericValue ?? (right.isEmpty ? 0 : nil)
                guard let lv = l, let rv = r else { return .error("#VALUE!") }
                left = .number(op == "+" ? lv + rv : lv - rv)
            }
            return left
        }

        private mutating func parseMultiplicative() -> EvaluatedValue {
            var left = parsePower()
            while case .op(let op) = current, op == "*" || op == "/" {
                _ = advance()
                let right = parsePower()
                if left.isError { return left }
                if right.isError { return right }
                let l = left.numericValue ?? (left.isEmpty ? 0 : nil)
                let r = right.numericValue ?? (right.isEmpty ? 0 : nil)
                guard let lv = l, let rv = r else { return .error("#VALUE!") }
                if op == "/" {
                    if abs(rv) < 1e-15 { return .error("#DIV/0!") }
                    left = .number(lv / rv)
                } else {
                    left = .number(lv * rv)
                }
            }
            return left
        }

        private mutating func parsePower() -> EvaluatedValue {
            let base = parseUnary()
            if case .op("^") = current {
                _ = advance()
                let exp = parsePower()
                if base.isError { return base }
                if exp.isError { return exp }
                guard let bv = base.numericValue, let ev = exp.numericValue else { return .error("#VALUE!") }
                let res = pow(bv, ev)
                return res.isFinite ? .number(res) : .error("#NUM!")
            }
            return base
        }

        private mutating func parseUnary() -> EvaluatedValue {
            if case .op(let op) = current {
                if op == "-" {
                    _ = advance()
                    let inner = parseUnary()
                    if inner.isError { return inner }
                    guard let n = inner.numericValue else { return .error("#VALUE!") }
                    return .number(-n)
                }
                if op == "+" {
                    _ = advance()
                    return parseUnary()
                }
                if op == "!" {
                    _ = advance()
                    let inner = parseUnary()
                    if inner.isError { return inner }
                    return .bool(!inner.boolValue)
                }
            }
            return parsePrimary()
        }

        private mutating func parsePrimary() -> EvaluatedValue {
            guard let tok = advance() else { return .error("#SYNTAX!") }
            switch tok {
            case .number(let d):
                return .number(d)
            case .string(let s):
                return .text(s)
            case .bool(let b):
                return .bool(b)
            case .lparen:
                let val = parseComparison()
                guard case .rparen = advance() else { return .error("#SYNTAX!") }
                return val
            case .bracketProp(let name):
                return resolveCurrentRef(name)
            case .identifier(let ident):
                let upper = ident.uppercased()
                // Function call: SUM(...), IF(...), etc.
                if case .lparen = current {
                    _ = advance()
                    return parseFunctionCall(name: upper)
                }
                // Scoped reference: PARENT.[Prop] or PARENT.Prop
                if upper == "PARENT", case .dot = current {
                    _ = advance()
                    guard let propName = consumePropertyName() else { return .error("#SYNTAX!") }
                    guard let parentID = evaluator.map.nodes[nodeID]?.parentID else { return .empty }
                    return resolveRef(on: parentID, name: propName)
                }
                // Single-value fallback if CHILDREN.[Prop] used outside aggregate
                if upper == "CHILDREN" || upper == "DESCENDANTS" {
                    if case .dot = current {
                        _ = advance()
                        guard let propName = consumePropertyName() else { return .error("#SYNTAX!") }
                        let scope: PropertyRollupScope = upper == "CHILDREN" ? .directChildren : .allDescendants
                        let vals = resolveScopeValues(scope: scope, propName: propName)
                        if let err = vals.first(where: \.isError) { return err }
                        return vals.first ?? .empty
                    }
                    let scope: PropertyRollupScope = upper == "CHILDREN" ? .directChildren : .allDescendants
                    return .number(Double(scopeTargetIDs(scope: scope).count))
                }
                // Bare identifier resolves against current node properties or built-ins
                return resolveCurrentRef(ident)
            default:
                return .error("#SYNTAX!")
            }
        }

        private mutating func consumePropertyName() -> String? {
            guard let t = advance() else { return nil }
            switch t {
            case .bracketProp(let name), .identifier(let name):
                return name
            default:
                return nil
            }
        }

        private func scopeTargetIDs(scope: PropertyRollupScope) -> [UUID] {
            guard let node = evaluator.map.nodes[nodeID] else { return [] }
            switch scope {
            case .directChildren:
                return node.childIDs.filter { cid in
                    guard let c = evaluator.map.nodes[cid] else { return false }
                    return !c.isCallout && !c.isSummary
                }
            case .allDescendants:
                var result: [UUID] = []
                var queue: [UUID] = node.childIDs
                var visited = Set<UUID>([nodeID])
                while !queue.isEmpty {
                    let cid = queue.removeFirst()
                    guard !visited.contains(cid), let c = evaluator.map.nodes[cid] else { continue }
                    visited.insert(cid)
                    if !c.isCallout && !c.isSummary {
                        result.append(cid)
                    }
                    queue.append(contentsOf: c.childIDs)
                }
                return result
            }
        }

        private mutating func resolveScopeValues(scope: PropertyRollupScope, propName: String) -> [EvaluatedValue] {
            let ids = scopeTargetIDs(scope: scope)
            var out: [EvaluatedValue] = []
            for tid in ids {
                if let val = evaluator.evaluatePropertyByName(nodeID: tid, name: propName) {
                    out.append(val)
                } else if let built = evaluator.evaluateBuiltIn(nodeID: tid, name: propName) {
                    out.append(built)
                }
            }
            return out
        }

        private mutating func resolveCurrentRef(_ name: String) -> EvaluatedValue {
            resolveRef(on: nodeID, name: name)
        }

        private mutating func resolveRef(on targetID: UUID, name: String) -> EvaluatedValue {
            if let propVal = evaluator.evaluatePropertyByName(nodeID: targetID, name: name) {
                return propVal
            }
            if let built = evaluator.evaluateBuiltIn(nodeID: targetID, name: name) {
                return built
            }
            return .empty
        }

        /// Parses a single argument, expanding `CHILDREN.[Prop]` / `DESCENDANTS.[Prop]` into an array of values.
        private mutating func parseArgValues(countBareScope: Bool = false) -> [EvaluatedValue] {
            if case .identifier(let ident) = current {
                let upper = ident.uppercased()
                if upper == "CHILDREN" || upper == "DESCENDANTS" {
                    let savedPos = pos
                    _ = advance()
                    let scope: PropertyRollupScope = upper == "CHILDREN" ? .directChildren : .allDescendants
                    if case .dot = current {
                        _ = advance()
                        if let propName = consumePropertyName() {
                            return resolveScopeValues(scope: scope, propName: propName)
                        }
                        return [.error("#SYNTAX!")]
                    } else if countBareScope && (current == .comma || current == .rparen) {
                        let count = scopeTargetIDs(scope: scope).count
                        return Array(repeating: .number(1), count: count)
                    } else {
                        pos = savedPos
                    }
                }
            }
            return [parseComparison()]
        }

        private mutating func parseFunctionCall(name: String) -> EvaluatedValue {
            // Fast path for lazy IF(cond, thenVal, elseVal)
            if name == "IF" {
                let cond = parseComparison()
                if cond.isError {
                    skipToClosingParen()
                    return cond
                }
                guard case .comma = advance() else { return .error("#ARGS!") }
                let thenRange = collectBalancedArgTokens()
                let hasElse: Bool
                var elseRange: [Token] = []
                if case .comma = current {
                    _ = advance()
                    hasElse = true
                    elseRange = collectBalancedArgTokens()
                } else {
                    hasElse = false
                }
                guard case .rparen = advance() else { return .error("#SYNTAX!") }
                let chosen = cond.boolValue ? thenRange : (hasElse ? elseRange : [.bool(false)])
                var sub = Parser(tokens: chosen, nodeID: nodeID, evaluator: evaluator)
                let out = sub.parseExpressionTop()
                evaluator = sub.evaluator
                return out
            }

            // Collect expanded argument lists
            var argGroups: [[EvaluatedValue]] = []
            if current != .rparen {
                while true {
                    let isCount = (name == "COUNT" || name == "COUNTA")
                    argGroups.append(parseArgValues(countBareScope: isCount))
                    if case .comma = current {
                        _ = advance()
                        continue
                    }
                    break
                }
            }
            guard case .rparen = advance() else { return .error("#SYNTAX!") }
            let flat = argGroups.flatMap { $0 }
            if let err = flat.first(where: \.isError) { return err }

            switch name {
            case "SUM":
                let nums = flat.compactMap(\.numericValue)
                return .number(nums.reduce(0.0, +))
            case "AVG", "AVERAGE":
                let nums = flat.compactMap(\.numericValue)
                guard !nums.isEmpty else { return .number(0) }
                return .number(nums.reduce(0.0, +) / Double(nums.count))
            case "MIN":
                guard let m = flat.compactMap(\.numericValue).min() else { return .empty }
                return .number(m)
            case "MAX":
                guard let m = flat.compactMap(\.numericValue).max() else { return .empty }
                return .number(m)
            case "COUNT":
                return .number(Double(flat.filter { $0.numericValue != nil }.count))
            case "COUNTA":
                return .number(Double(flat.filter { !$0.isEmpty }.count))
            case "ROUND":
                guard let val = flat.first?.numericValue else { return .error("#ARGS!") }
                let digits = flat.count >= 2 ? Int((flat[1].numericValue ?? 0).rounded()) : 0
                let factor = pow(10.0, Double(max(0, min(10, digits))))
                return .number((val * factor).rounded() / factor)
            case "ABS":
                guard let val = flat.first?.numericValue else { return .error("#ARGS!") }
                return .number(abs(val))
            case "FLOOR":
                guard let val = flat.first?.numericValue else { return .error("#ARGS!") }
                return .number(floor(val))
            case "CEIL", "CEILING":
                guard let val = flat.first?.numericValue else { return .error("#ARGS!") }
                return .number(ceil(val))
            case "SQRT":
                guard let val = flat.first?.numericValue, val >= 0 else { return .error("#NUM!") }
                return .number(sqrt(val))
            case "POW", "POWER":
                guard flat.count >= 2, let a = flat[0].numericValue, let b = flat[1].numericValue else { return .error("#ARGS!") }
                let res = pow(a, b)
                return res.isFinite ? .number(res) : .error("#NUM!")
            case "CONCAT", "CONCATENATE":
                return .text(flat.map(\.stringValue).joined())
            case "LEN":
                guard let first = flat.first else { return .error("#ARGS!") }
                return .number(Double(first.stringValue.count))
            case "AND":
                return .bool(flat.allSatisfy(\.boolValue))
            case "OR":
                return .bool(flat.contains(where: \.boolValue))
            case "NOT":
                guard let first = flat.first else { return .error("#ARGS!") }
                return .bool(!first.boolValue)
            default:
                return .error("#NAME?")
            }
        }

        private mutating func collectBalancedArgTokens() -> [Token] {
            var depth = 0
            var collected: [Token] = []
            while let t = current {
                if t == .lparen {
                    depth += 1
                } else if t == .rparen {
                    if depth == 0 { break }
                    depth -= 1
                } else if t == .comma && depth == 0 {
                    break
                }
                collected.append(t)
                _ = advance()
            }
            return collected
        }

        private mutating func skipToClosingParen() {
            var depth = 0
            while let t = advance() {
                if t == .lparen { depth += 1 }
                else if t == .rparen {
                    if depth == 0 { return }
                    depth -= 1
                }
            }
        }

        private func applyComparison(_ op: String, _ l: EvaluatedValue, _ r: EvaluatedValue) -> EvaluatedValue {
            if let ln = l.numericValue, let rn = r.numericValue {
                switch op {
                case "=", "==": return .bool(abs(ln - rn) < 1e-9)
                case "!=", "<>": return .bool(abs(ln - rn) >= 1e-9)
                case "<": return .bool(ln < rn)
                case "<=": return .bool(ln <= rn + 1e-9)
                case ">": return .bool(ln > rn)
                case ">=": return .bool(ln >= rn - 1e-9)
                default: return .bool(false)
                }
            }
            let ls = l.stringValue.lowercased()
            let rs = r.stringValue.lowercased()
            switch op {
            case "=", "==": return .bool(ls == rs)
            case "!=", "<>": return .bool(ls != rs)
            case "<": return .bool(ls < rs)
            case "<=": return .bool(ls <= rs)
            case ">": return .bool(ls > rs)
            case ">=": return .bool(ls >= rs)
            default: return .bool(false)
            }
        }
    }
}
