import Foundation

public enum OutlineExporter {
    private static func makeDayFormatter() -> DateFormatter {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df
    }

    // MARK: - Markdown Export (9.2)

    public static func exportMarkdown(
        map: MindMapData,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty
    ) -> String {
        var lines: [String] = []
        var visited = Set<UUID>()

        func appendMeta(for node: TopicNode, indent: String) {
            // Properties
            if !node.properties.isEmpty {
                let pairs = node.properties.map { p in
                    let val = evaluation.result(nodeID: node.id, propertyID: p.id)?.displayText ?? p.value
                    return "**\(p.name):** \(val)"
                }
                lines.append("\(indent)> " + pairs.joined(separator: " · "))
            }
            // Task details
            if let t = node.task {
                var bits: [String] = []
                if t.isMilestone { bits.append("Milestone") }
                let dayFmt = makeDayFormatter()
                if let s = t.startDate { bits.append("Start: \(dayFmt.string(from: s))") }
                if let d = t.dueDate { bits.append("Due: \(dayFmt.string(from: d))") }
                if !t.assignees.isEmpty { bits.append("Assignees: \(t.assignees.joined(separator: ", "))") }
                if let m = projectPlan.metrics(for: node.id), m.totalPlannedCost > 0 {
                    bits.append("Cost: \(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol))")
                }
                if !bits.isEmpty {
                    lines.append("\(indent)> " + bits.joined(separator: " · "))
                }
            }
            // Links
            for link in node.links {
                lines.append("\(indent)> Link: [\(link.title)](\(link.urlString))")
            }
            // Emails
            for em in node.emails {
                let from = em.fromName.isEmpty ? em.fromAddress : em.fromName
                lines.append("\(indent)> Email: \(em.subject)\(from.isEmpty ? "" : " (from \(from))")")
            }
            // Notes
            if let notes = node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                for nline in notes.components(separatedBy: .newlines) {
                    lines.append("\(indent)> \(nline)")
                }
            }
        }

        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let raw = map.nodes[id] else { return }
            visited.insert(id)
            let node = smartRules.effectiveNode(raw)
            let tagSuffix = node.tags.isEmpty ? "" : " " + node.tags.joined(separator: " ")
            let taskPrefix: String = {
                guard let t = node.task else { return "" }
                if t.isMilestone { return "◆ " }
                return t.isDone ? "[x] " : "[ ] "
            }()

            if depth == 0 {
                lines.append("# \(node.title)\(tagSuffix)")
                lines.append("")
                appendMeta(for: node, indent: "")
                if !node.properties.isEmpty || node.notesMarkdown != nil { lines.append("") }
            } else if depth == 1 {
                lines.append("## \(taskPrefix)\(node.title)\(tagSuffix)")
                appendMeta(for: node, indent: "")
                lines.append("")
            } else {
                let indent = String(repeating: "  ", count: depth - 2)
                lines.append("\(indent)- \(taskPrefix)\(node.title)\(tagSuffix)")
                appendMeta(for: node, indent: indent + "  ")
            }

            for cid in node.childIDs {
                walk(cid, depth: depth + 1)
            }
            if depth == 1 { lines.append("") }
        }

        walk(map.rootID, depth: 0)
        if !map.floatingRootIDs.isEmpty {
            lines.append("## Floating Topics")
            for fid in map.floatingRootIDs {
                walk(fid, depth: 2)
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    // MARK: - Plain Text Outline Export (9.2)

    public static func exportPlainText(
        map: MindMapData,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty
    ) -> String {
        var lines: [String] = []
        var visited = Set<UUID>()

        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let raw = map.nodes[id] else { return }
            visited.insert(id)
            let node = smartRules.effectiveNode(raw)
            let indent = String(repeating: "  ", count: depth)
            var prefix = ""
            if let t = node.task {
                prefix = t.isMilestone ? "◆ " : (t.isDone ? "[x] " : "[ ] ")
            }
            let tags = node.tags.isEmpty ? "" : " " + node.tags.joined(separator: " ")
            lines.append("\(indent)\(depth > 0 ? "- " : "")\(prefix)\(node.title)\(tags)")

            if !node.properties.isEmpty {
                let pStr = node.properties.map { p in
                    "\(p.name)=\(evaluation.result(nodeID: id, propertyID: p.id)?.displayText ?? p.value)"
                }.joined(separator: ", ")
                lines.append("\(indent)  [\(pStr)]")
            }
            if let notes = node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                for nline in notes.components(separatedBy: .newlines) {
                    lines.append("\(indent)  \(nline)")
                }
            }
            if let m = projectPlan.metrics(for: id), m.totalPlannedCost > 0 && node.task != nil {
                lines.append("\(indent)  Cost: \(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol))")
            }
            for cid in node.childIDs {
                walk(cid, depth: depth + 1)
            }
        }

        walk(map.rootID, depth: 0)
        for fid in map.floatingRootIDs {
            walk(fid, depth: 1)
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - OPML 2.0 Export (9.2)

    public static func exportOPML(
        map: MindMapData,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty
    ) -> String {
        var out: [String] = []
        let rfcFmt = ISO8601DateFormatter()
        out.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        out.append(#"<opml version="2.0">"#)
        out.append("  <head>")
        out.append("    <title>\(escapeXML(map.title))</title>")
        out.append("    <dateModified>\(rfcFmt.string(from: map.modifiedAt))</dateModified>")
        out.append("    <docs>https://opml.org/spec2.opml</docs>")
        out.append("  </head>")
        out.append("  <body>")

        var visited = Set<UUID>()

        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let raw = map.nodes[id] else { return }
            visited.insert(id)
            let node = smartRules.effectiveNode(raw)
            let indent = String(repeating: "  ", count: depth + 2)
            var attrs: [String] = ["text=\"\(escapeXMLAttr(node.title))\""]

            var noteParts: [String] = []
            if let notes = node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                noteParts.append(notes)
            }
            if !node.properties.isEmpty {
                let pStr = node.properties.map { p in
                    "\(p.name): \(evaluation.result(nodeID: id, propertyID: p.id)?.displayText ?? p.value)"
                }.joined(separator: " | ")
                noteParts.append(pStr)
            }
            if let m = projectPlan.metrics(for: id), m.totalPlannedCost > 0 {
                noteParts.append("Cost: \(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol))")
            }
            if !noteParts.isEmpty {
                attrs.append("_note=\"\(escapeXMLAttr(noteParts.joined(separator: "\n")))\"")
            }
            if let t = node.task {
                attrs.append("_complete=\"\(t.isDone ? "true" : "false")\"")
                if t.isMilestone { attrs.append("_milestone=\"true\"") }
            }
            if !node.tags.isEmpty {
                attrs.append("_tags=\"\(escapeXMLAttr(node.tags.joined(separator: ", ")))\"")
            }
            if let firstLink = node.links.first {
                attrs.append("url=\"\(escapeXMLAttr(firstLink.urlString))\"")
            }

            let children = node.childIDs.filter { !visited.contains($0) && map.nodes[$0] != nil }
            if children.isEmpty {
                out.append("\(indent)<outline \(attrs.joined(separator: " "))/>")
            } else {
                out.append("\(indent)<outline \(attrs.joined(separator: " "))>")
                for cid in children {
                    walk(cid, depth: depth + 1)
                }
                out.append("\(indent)</outline>")
            }
        }

        walk(map.rootID, depth: 0)
        for fid in map.floatingRootIDs {
            walk(fid, depth: 0)
        }
        out.append("  </body>")
        out.append("</opml>")
        return out.joined(separator: "\n") + "\n"
    }

    static func escapeXML(_ s: String) -> String {
        let cleaned = String(s.unicodeScalars.filter { sc in
            let v = sc.value
            if v == 0x09 || v == 0x0A || v == 0x0D { return true }
            return v >= 0x20
        })
        return cleaned.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    static func escapeXMLAttr(_ s: String) -> String {
        escapeXML(s)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "\n", with: "&#10;")
    }
}
