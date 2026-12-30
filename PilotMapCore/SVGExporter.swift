import Foundation

public enum SVGExporter {
    public static func export(
        map: MindMapData,
        layout: MapLayoutResult,
        theme: MapTheme,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty,
        assetLoader: ((String) -> Data?)? = nil
    ) -> String {
        let pad = 48.0
        let b = layout.orderedNodes.isEmpty ? Rect2D(x: -100, y: -100, width: 200, height: 200) : layout.bounds
        let vx = b.minX - pad
        let vy = b.minY - pad
        let vw = max(100, b.width + pad * 2)
        let vh = max(100, b.height + pad * 2)

        var out: [String] = []
        out.append(#"<?xml version="1.0" encoding="UTF-8"?>"#)
        out.append(String(
            format: #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="%.1f %.1f %.1f %.1f" width="%.0f" height="%.0f" font-family="-apple-system, BlinkMacSystemFont, 'Helvetica Neue', sans-serif">"#,
            vx, vy, vw, vh, vw, vh
        ))

        // Background
        out.append(String(
            format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%@"/>"#,
            vx, vy, vw, vh, escapeAttr(theme.canvasBgHex)
        ))

        // Boundaries
        for bl in layout.boundaries {
            let color = bl.colorHex ?? theme.branchHex(at: 0)
            let dash = bl.shape == .dashedBox ? #" stroke-dasharray="6,4""# : ""
            out.append(String(
                format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="14" ry="14" fill="%@" fill-opacity="0.10" stroke="%@" stroke-width="1.8"%@/>"#,
                bl.frame.x, bl.frame.y, bl.frame.width, bl.frame.height,
                escapeAttr(color), escapeAttr(color), dash
            ))
            if let label = bl.label, !label.isEmpty {
                let lw = max(44.0, Double(label.count) * 7.0 + 18.0)
                out.append(String(
                    format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="19" rx="9.5" fill="%@"/>"#,
                    bl.frame.x + 12, bl.frame.y - 9, lw, escapeAttr(color)
                ))
                out.append(String(
                    format: "  <text x=\"%.1f\" y=\"%.1f\" font-size=\"11\" font-weight=\"600\" fill=\"#FFFFFF\">%@</text>",
                    bl.frame.x + 21, bl.frame.y + 4, escapeText(label)
                ))
            }
        }

        // Branch Edges
        for edge in layout.edges {
            let color = edge.colorHex ?? theme.branchHex(at: edge.branchColorIndex)
            let strokeW = edge.depth == 1 ? 2.6 : (edge.depth == 2 ? 1.8 : 1.4)
            let dash = edge.isDashed ? #" stroke-dasharray="6,4""# : ""
            let d: String
            switch edge.lineStyle {
            case .straight:
                d = String(format: "M %.1f %.1f L %.1f %.1f", edge.from.x, edge.from.y, edge.to.x, edge.to.y)
            case .elbow:
                d = String(
                    format: "M %.1f %.1f L %.1f %.1f L %.1f %.1f L %.1f %.1f",
                    edge.from.x, edge.from.y, edge.control1.x, edge.control1.y, edge.control2.x, edge.control2.y, edge.to.x, edge.to.y
                )
            case .curved, .tapered:
                d = String(
                    format: "M %.1f %.1f C %.1f %.1f, %.1f %.1f, %.1f %.1f",
                    edge.from.x, edge.from.y, edge.control1.x, edge.control1.y, edge.control2.x, edge.control2.y, edge.to.x, edge.to.y
                )
            }
            out.append(String(
                format: #"  <path d="%@" fill="none" stroke="%@" stroke-width="%.1f" stroke-linecap="round"%@/>"#,
                d, escapeAttr(color), strokeW, dash
            ))
        }

        // Nodes
        for nl in layout.orderedNodes {
            guard let rawNode = map.nodes[nl.id] else { continue }
            let node = smartRules.effectiveNode(rawNode)
            let r = nl.frame
            let isRoot = nl.depth == 0
            let isMain = nl.depth == 1
            let branchHex = map.effectiveBranchHex(of: nl.id, theme: theme)
            let shape = node.style?.shape ?? (isRoot ? .roundedRect : theme.defaultShape)
            let fill = node.style?.fillHex ?? (isRoot ? theme.rootFillHex : theme.nodeFillHex)
            let isCritical = map.projectSettings.highlightCriticalPath && projectPlan.criticalPathNodeIDs.contains(nl.id)
            let stroke = isCritical ? "#DC2626" : (node.style?.strokeHex ?? (isRoot ? fill : (isMain ? branchHex : theme.nodeBorderHex)))
            let strokeW = isCritical ? max(2.4, node.style?.borderWidth ?? 2.4) : (node.style?.borderWidth ?? (isMain ? 1.6 : 1.0))
            let textColor = node.style?.textHex ?? (isRoot ? theme.rootTextHex : theme.nodeTextHex)
            let fontSize = node.style?.fontSize ?? (isRoot ? 16.0 : (isMain ? 13.5 : 12.5))
            let fontWeight = (node.style?.isBold == true || isRoot) ? "700" : (isMain ? "600" : "400")
            let fontStyle = (node.style?.isItalic == true) ? #" font-style="italic""# : ""
            let textDecoration = (node.style?.isStrikethrough == true) ? #" text-decoration="line-through""# : ""

            switch shape {
            case .diamond:
                let pts = String(
                    format: "%.1f,%.1f %.1f,%.1f %.1f,%.1f %.1f,%.1f",
                    r.midX, r.minY, r.maxX, r.midY, r.midX, r.maxY, r.minX, r.midY
                )
                out.append(String(
                    format: #"  <polygon points="%@" fill="%@" stroke="%@" stroke-width="%.1f"/>"#,
                    pts, escapeAttr(fill), escapeAttr(stroke), strokeW
                ))
            case .underline:
                out.append(String(
                    format: #"  <line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%@" stroke-width="2.0"/>"#,
                    r.minX, r.maxY, r.maxX, r.maxY, escapeAttr(branchHex)
                ))
            case .pill:
                let cr = r.height / 2.0
                out.append(String(
                    format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" ry="%.1f" fill="%@" stroke="%@" stroke-width="%.1f"/>"#,
                    r.x, r.y, r.width, r.height, cr, cr, escapeAttr(fill), escapeAttr(stroke), strokeW
                ))
            case .rectangle:
                out.append(String(
                    format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="2" ry="2" fill="%@" stroke="%@" stroke-width="%.1f"/>"#,
                    r.x, r.y, r.width, r.height, escapeAttr(fill), escapeAttr(stroke), strokeW
                ))
            case .roundedRect:
                let cr = isRoot ? 14.0 : (isMain ? 10.0 : 8.0)
                out.append(String(
                    format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%.1f" ry="%.1f" fill="%@" stroke="%@" stroke-width="%.1f"/>"#,
                    r.x, r.y, r.width, r.height, cr, cr, escapeAttr(fill), escapeAttr(stroke), strokeW
                ))
            }

            // Embedded image
            var titleOffsetY = 0.0
            if let img = node.image, let loader = assetLoader, let data = loader(img.assetFileName) {
                let b64 = data.base64EncodedString()
                let ext = (img.assetFileName as NSString).pathExtension.lowercased()
                let mime = (ext == "jpg" || ext == "jpeg") ? "image/jpeg" : "image/png"
                let iw = img.displayWidth
                let ih = img.displayHeight
                let ix = r.midX - iw / 2.0
                let iy = r.minY + 8.0
                out.append(String(
                    format: #"  <image x="%.1f" y="%.1f" width="%.1f" height="%.1f" href="data:%@;base64,%@" preserveAspectRatio="xMidYMid slice"/>"#,
                    ix, iy, iw, ih, mime, b64
                ))
                if img.placement == .above {
                    titleOffsetY = (ih + 8.0) / 2.0
                }
            }

            // Title text (multi-line safe)
            let visibleProps = node.properties.filter(\.showOnTopic)
            let propsH = visibleProps.isEmpty ? 0.0 : Double(visibleProps.count) * 16.0 + 8.0
            let lines = node.title.components(separatedBy: .newlines)
            let lineH = fontSize * 1.25
            let startY = r.midY + titleOffsetY - propsH / 2.0 - (Double(lines.count - 1) * lineH) / 2.0 + fontSize * 0.35
            for (li, line) in lines.enumerated() {
                let ly = startY + Double(li) * lineH
                out.append(String(
                    format: #"  <text x="%.1f" y="%.1f" text-anchor="middle" font-size="%.1f" font-weight="%@"%@%@ fill="%@">%@</text>"#,
                    r.midX, ly, fontSize, fontWeight, fontStyle, textDecoration, escapeAttr(textColor), escapeText(line)
                ))
            }

            // Visible custom properties
            if !visibleProps.isEmpty {
                let boxX = r.x + 12.0
                let boxW = max(20.0, r.width - 24.0)
                let boxY = r.maxY - propsH - 8.0
                out.append(String(
                    format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="4" fill="%@" fill-opacity="0.08"/>"#,
                    boxX, boxY, boxW, propsH, escapeAttr(textColor)
                ))
                for (pi, prop) in visibleProps.enumerated() {
                    let res = evaluation.result(nodeID: nl.id, propertyID: prop.id)
                    let disp = res?.displayText ?? prop.value
                    let py = boxY + 14.0 + Double(pi) * 16.0
                    let valColor = (res?.isError == true) ? "#DC2626" : textColor
                    out.append(String(
                        format: #"  <text x="%.1f" y="%.1f" font-size="10" fill="%@" fill-opacity="0.8">%@</text>"#,
                        boxX + 6.0, py, escapeAttr(textColor), escapeText(prop.name)
                    ))
                    out.append(String(
                        format: #"  <text x="%.1f" y="%.1f" text-anchor="end" font-size="10" font-weight="600" fill="%@">%@</text>"#,
                        boxX + boxW - 6.0, py, escapeAttr(valColor), escapeText(disp)
                    ))
                }
            }
        }

        // Relationships
        if !layout.relationships.isEmpty {
            out.append("  <defs>")
            for rl in layout.relationships {
                let color = escapeAttr(rl.colorHex ?? "#E05752")
                out.append(String(
                    format: #"    <marker id="arrow-%@" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="%@"/></marker>"#,
                    rl.id.uuidString, color
                ))
            }
            out.append("  </defs>")

            for rl in layout.relationships {
                let color = escapeAttr(rl.colorHex ?? "#E05752")
                let dash = rl.isDashed ? " stroke-dasharray=\"6,4\"" : ""
                let mEnd = (rl.arrowStyle == .end || rl.arrowStyle == .both) ? " marker-end=\"url(#arrow-\(rl.id.uuidString))\"" : ""
                let mStart = (rl.arrowStyle == .both) ? " marker-start=\"url(#arrow-\(rl.id.uuidString))\"" : ""
                out.append(String(
                    format: #"  <path d="M %.1f %.1f Q %.1f %.1f, %.1f %.1f" fill="none" stroke="%@" stroke-width="1.8"%@%@%@/>"#,
                    rl.start.x, rl.start.y, rl.control.x, rl.control.y, rl.end.x, rl.end.y, color, dash, mStart, mEnd
                ))
                if let label = rl.label, !label.isEmpty {
                    let lw = max(36.0, Double(label.count) * 6.5 + 14.0)
                    out.append(String(
                        format: #"  <rect x="%.1f" y="%.1f" width="%.1f" height="18" rx="9" fill="%@"/>"#,
                        rl.midpoint.x - lw / 2.0, rl.midpoint.y - 9.0, lw, color
                    ))
                    out.append(String(
                        format: "  <text x=\"%.1f\" y=\"%.1f\" text-anchor=\"middle\" font-size=\"10.5\" font-weight=\"600\" fill=\"#FFFFFF\">%@</text>",
                        rl.midpoint.x, rl.midpoint.y + 3.5, escapeText(label)
                    ))
                }
            }
        }

        out.append("</svg>")
        return out.joined(separator: "\n")
    }

    private static func escapeText(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func escapeAttr(_ s: String) -> String {
        escapeText(s).replacingOccurrences(of: "\"", with: "&quot;")
    }
}
