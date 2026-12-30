import Foundation

public enum OfficeExporter {
    // MARK: - Microsoft Word (.docx) Export (9.3)

    public static func exportDocx(
        map: MindMapData,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty,
        to url: URL
    ) throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("PilotMapDocx-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        try fm.createDirectory(at: tempDir.appendingPathComponent("_rels"), withIntermediateDirectories: true)
        try fm.createDirectory(at: tempDir.appendingPathComponent("word/_rels"), withIntermediateDirectories: true)

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
          <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
        </Types>
        """

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """

        let docRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
        </Relationships>
        """

        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
            <w:name w:val="Normal"/>
            <w:rPr><w:sz w:val="22"/><w:color w:val="1F2937"/></w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading1">
            <w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>
            <w:pPr><w:spacing w:before="240" w:after="120"/></w:pPr>
            <w:rPr><w:b/><w:sz w:val="44"/><w:color w:val="1E1B4B"/></w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading2">
            <w:name w:val="heading 2"/><w:basedOn w:val="Normal"/>
            <w:pPr><w:spacing w:before="220" w:after="80"/></w:pPr>
            <w:rPr><w:b/><w:sz w:val="32"/><w:color w:val="3730A3"/></w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading3">
            <w:name w:val="heading 3"/><w:basedOn w:val="Normal"/>
            <w:pPr><w:spacing w:before="140" w:after="60"/></w:pPr>
            <w:rPr><w:b/><w:sz w:val="26"/><w:color w:val="0F766E"/></w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading4">
            <w:name w:val="heading 4"/><w:basedOn w:val="Normal"/>
            <w:pPr><w:spacing w:before="100" w:after="40"/></w:pPr>
            <w:rPr><w:b/><w:sz w:val="23"/><w:color w:val="374151"/></w:rPr>
          </w:style>
        </w:styles>
        """

        var paras: [String] = []
        var visited = Set<UUID>()
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "yyyy-MM-dd"

        func makePara(_ text: String, style: String? = nil, indentTwips: Int = 0, italic: Bool = false, colorHex: String? = nil) -> String {
            var pPr = ""
            if let style { pPr += "<w:pStyle w:val=\"\(style)\"/>" }
            if indentTwips > 0 { pPr += "<w:ind w:left=\"\(indentTwips)\"/>" }
            var rPr = ""
            if italic { rPr += "<w:i/>" }
            if let colorHex { rPr += "<w:color w:val=\"\(colorHex)\"/>" }
            let escaped = OutlineExporter.escapeXML(text)
            let pPrXML = pPr.isEmpty ? "" : "<w:pPr>\(pPr)</w:pPr>"
            let rPrXML = rPr.isEmpty ? "" : "<w:rPr>\(rPr)</w:rPr>"
            return "    <w:p>\(pPrXML)<w:r>\(rPrXML)<w:t xml:space=\"preserve\">\(escaped)</w:t></w:r></w:p>"
        }

        func walk(_ id: UUID, depth: Int) {
            guard !visited.contains(id), let raw = map.nodes[id] else { return }
            visited.insert(id)
            let node = smartRules.effectiveNode(raw)
            let taskMark: String = {
                guard let t = node.task else { return "" }
                return t.isMilestone ? "◆ " : (t.isDone ? "☑ " : "☐ ")
            }()
            let tagText = node.tags.isEmpty ? "" : "  [\(node.tags.joined(separator: " "))]"
            let titleLine = "\(taskMark)\(node.title)\(tagText)"

            if depth <= 3 {
                paras.append(makePara(titleLine, style: "Heading\(depth + 1)"))
            } else {
                paras.append(makePara("• \(titleLine)", indentTwips: (depth - 2) * 320))
            }

            let metaIndent = depth <= 3 ? 120 : (depth - 1) * 320
            if let t = node.task {
                var bits: [String] = []
                if t.isMilestone { bits.append("Milestone") }
                if let d = t.dueDate { bits.append("Due \(dayFmt.string(from: d))") }
                if !t.assignees.isEmpty { bits.append("Assignees: \(t.assignees.joined(separator: ", "))") }
                if let m = projectPlan.metrics(for: id), m.totalPlannedCost > 0 {
                    bits.append("Cost: \(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol))")
                }
                if !bits.isEmpty {
                    paras.append(makePara(bits.joined(separator: " · "), indentTwips: metaIndent, italic: true, colorHex: "6B7280"))
                }
            }
            if !node.properties.isEmpty {
                let pStr = node.properties.map { p in
                    "\(p.name): \(evaluation.result(nodeID: id, propertyID: p.id)?.displayText ?? p.value)"
                }.joined(separator: "  ·  ")
                paras.append(makePara(pStr, indentTwips: metaIndent, colorHex: "0F766E"))
            }
            if let notes = node.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                for nline in notes.components(separatedBy: .newlines) where !nline.isEmpty {
                    paras.append(makePara(nline, indentTwips: metaIndent))
                }
            }
            for link in node.links {
                paras.append(makePara("Link: \(link.title) — \(link.urlString)", indentTwips: metaIndent, italic: true, colorHex: "2563EB"))
            }
            for cid in node.childIDs {
                walk(cid, depth: depth + 1)
            }
        }

        walk(map.rootID, depth: 0)
        if !map.floatingRootIDs.isEmpty {
            paras.append(makePara("Floating Topics", style: "Heading2"))
            for fid in map.floatingRootIDs {
                walk(fid, depth: 2)
            }
        }

        let documentXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body>
        \(paras.joined(separator: "\n"))
            <w:sectPr><w:pgSz w:w="12240" w:h="15840"/></w:sectPr>
          </w:body>
        </w:document>
        """

        try contentTypes.write(to: tempDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)
        try rootRels.write(to: tempDir.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)
        try docRels.write(to: tempDir.appendingPathComponent("word/_rels/document.xml.rels"), atomically: true, encoding: .utf8)
        try stylesXML.write(to: tempDir.appendingPathComponent("word/styles.xml"), atomically: true, encoding: .utf8)
        try documentXML.write(to: tempDir.appendingPathComponent("word/document.xml"), atomically: true, encoding: .utf8)

        try zipDirectory(tempDir, to: url)
    }

    // MARK: - Microsoft PowerPoint (.pptx) Export (9.3)

    public static func exportPptx(
        map: MindMapData,
        evaluation: MapEvaluationResult = .empty,
        smartRules: SmartRulesResult = .empty,
        projectPlan: ProjectPlanResult = .empty,
        to url: URL
    ) throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("PilotMapPptx-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        let dirs = [
            "_rels",
            "ppt/_rels",
            "ppt/slides/_rels",
            "ppt/slideMasters/_rels",
            "ppt/slideLayouts/_rels",
            "ppt/theme"
        ]
        for d in dirs {
            try fm.createDirectory(at: tempDir.appendingPathComponent(d), withIntermediateDirectories: true)
        }

        // Build slides: Slide 1 = Title slide; Slides 2..N = one slide per main branch
        let root = map.nodes[map.rootID]
        let mainBranches = (root?.childIDs ?? []).compactMap { cid -> TopicNode? in
            guard let n = map.nodes[cid], !n.isCallout, !n.isSummary else { return nil }
            return smartRules.effectiveNode(n)
        }

        var slideSpecs: [(title: String, subtitle: String?, bullets: [String], isTitleSlide: Bool)] = []
        let subtitle = mainBranches.isEmpty
            ? "Exported from PilotMap"
            : "\(mainBranches.count) main branch\(mainBranches.count == 1 ? "" : "es") · \(map.nodes.count) topics"
        slideSpecs.append((map.title, subtitle, [], true))

        for branch in mainBranches {
            var bullets: [String] = []
            func gather(_ id: UUID, depth: Int) {
                guard let raw = map.nodes[id], !raw.isCallout else { return }
                let n = smartRules.effectiveNode(raw)
                let pad = String(repeating: "  ", count: max(0, depth - 1))
                let mark = n.task.map { $0.isMilestone ? "◆ " : ($0.isDone ? "✓ " : "○ ") } ?? "• "
                var line = "\(pad)\(mark)\(n.title)"
                if !n.properties.isEmpty {
                    let pStr = n.properties.map { p in
                        "\(p.name): \(evaluation.result(nodeID: id, propertyID: p.id)?.displayText ?? p.value)"
                    }.joined(separator: ", ")
                    line += "  (\(pStr))"
                }
                bullets.append(line)
                for cid in n.childIDs {
                    gather(cid, depth: depth + 1)
                }
            }
            for cid in branch.childIDs {
                gather(cid, depth: 1)
            }
            if bullets.isEmpty, let note = branch.notesMarkdown?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                bullets.append(contentsOf: note.components(separatedBy: .newlines).prefix(8))
            }
            var metaSub: String? = nil
            if let m = projectPlan.metrics(for: branch.id), m.isRollupParent || m.totalPlannedCost > 0 {
                var bits = ["\(Int(m.effectiveProgress.rounded()))% done"]
                if m.totalPlannedCost > 0 {
                    bits.append(FormulaEngine.formatCurrency(m.totalPlannedCost, symbol: map.projectSettings.currencySymbol))
                }
                metaSub = bits.joined(separator: " · ")
            }
            slideSpecs.append((branch.title, metaSub, Array(bullets.prefix(16)), false))
        }

        // Write [Content_Types].xml
        let slideOverrides = slideSpecs.indices.map { i in
            "  <Override PartName=\"/ppt/slides/slide\(i + 1).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.presentationml.slide+xml\"/>"
        }.joined(separator: "\n")
        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>
          <Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>
          <Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>
          <Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>
        \(slideOverrides)
        </Types>
        """
        try contentTypes.write(to: tempDir.appendingPathComponent("[Content_Types].xml"), atomically: true, encoding: .utf8)

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>
        </Relationships>
        """
        try rootRels.write(to: tempDir.appendingPathComponent("_rels/.rels"), atomically: true, encoding: .utf8)

        // Presentation & Rels
        var presRels = ["  <Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster\" Target=\"slideMasters/slideMaster1.xml\"/>"]
        var sldIds: [String] = []
        for i in slideSpecs.indices {
            let rid = "rId\(i + 2)"
            presRels.append("  <Relationship Id=\"\(rid)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide\" Target=\"slides/slide\(i + 1).xml\"/>")
            sldIds.append("    <p:sldId id=\"\(256 + i)\" r:id=\"\(rid)\"/>")
        }
        let presentationXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
                        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
                        xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
          <p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>
          <p:sldIdLst>
        \(sldIds.joined(separator: "\n"))
          </p:sldIdLst>
          <p:sldSz cx="12192000" cy="6858000"/>
          <p:notesSz cx="6858000" cy="9144000"/>
        </p:presentation>
        """
        let presRelsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        \(presRels.joined(separator: "\n"))
        </Relationships>
        """
        try presentationXML.write(to: tempDir.appendingPathComponent("ppt/presentation.xml"), atomically: true, encoding: .utf8)
        try presRelsXML.write(to: tempDir.appendingPathComponent("ppt/_rels/presentation.xml.rels"), atomically: true, encoding: .utf8)

        // Minimal Master, Layout & Theme
        let masterXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
                     xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
                     xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
          <p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>
          <p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>
          <p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>
        </p:sldMaster>
        """
        let masterRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
          <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>
        </Relationships>
        """
        let layoutXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
                     xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
                     xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank">
          <p:cSld name="Blank"><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr/></p:spTree></p:cSld>
        </p:sldLayout>
        """
        let layoutRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>
        </Relationships>
        """
        let themeXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="PilotMap">
          <a:themeElements>
            <a:clrScheme name="PilotMap">
              <a:dk1><a:srgbClr val="111827"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>
              <a:dk2><a:srgbClr val="1E1B4B"/></a:dk2><a:lt2><a:srgbClr val="F3F4F6"/></a:lt2>
              <a:accent1><a:srgbClr val="4F46E5"/></a:accent1><a:accent2><a:srgbClr val="149EA3"/></a:accent2>
              <a:accent3><a:srgbClr val="DB8F14"/></a:accent3><a:accent4><a:srgbClr val="E05752"/></a:accent4>
              <a:accent5><a:srgbClr val="9457D1"/></a:accent5><a:accent6><a:srgbClr val="24A36B"/></a:accent6>
              <a:hlink><a:srgbClr val="2563EB"/></a:hlink><a:folHlink><a:srgbClr val="7C3AED"/></a:folHlink>
            </a:clrScheme>
            <a:fontScheme name="PilotMap">
              <a:majorFont><a:latin typeface="Helvetica Neue"/></a:majorFont>
              <a:minorFont><a:latin typeface="Helvetica Neue"/></a:minorFont>
            </a:fontScheme>
            <a:fmtScheme name="PilotMap"><a:fillStyleLst><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill></a:fillStyleLst><a:lnStyleLst><a:ln w="9525"><a:solidFill><a:srgbClr val="111827"/></a:solidFill></a:ln></a:lnStyleLst><a:effectStyleLst><a:effectStyle><a:effectLst/></a:effectStyle></a:effectStyleLst><a:bgFillStyleLst><a:solidFill><a:srgbClr val="FFFFFF"/></a:solidFill></a:bgFillStyleLst></a:fmtScheme>
          </a:themeElements>
        </a:theme>
        """
        try masterXML.write(to: tempDir.appendingPathComponent("ppt/slideMasters/slideMaster1.xml"), atomically: true, encoding: .utf8)
        try masterRels.write(to: tempDir.appendingPathComponent("ppt/slideMasters/_rels/slideMaster1.xml.rels"), atomically: true, encoding: .utf8)
        try layoutXML.write(to: tempDir.appendingPathComponent("ppt/slideLayouts/slideLayout1.xml"), atomically: true, encoding: .utf8)
        try layoutRels.write(to: tempDir.appendingPathComponent("ppt/slideLayouts/_rels/slideLayout1.xml.rels"), atomically: true, encoding: .utf8)
        try themeXML.write(to: tempDir.appendingPathComponent("ppt/theme/theme1.xml"), atomically: true, encoding: .utf8)

        let slideRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>
        </Relationships>
        """

        for (i, spec) in slideSpecs.enumerated() {
            let titleEsc = OutlineExporter.escapeXML(spec.title)
            let bgHex = spec.isTitleSlide ? "1E1B4B" : "F8FAFC"
            let titleColor = spec.isTitleSlide ? "FFFFFF" : "1E1B4B"
            let subColor = spec.isTitleSlide ? "C7D2FE" : "64748B"

            var extraShapes = ""
            if let sub = spec.subtitle, !sub.isEmpty {
                let subY = spec.isTitleSlide ? 3600000 : 1280000
                extraShapes += """
                <p:sp>
                  <p:nvSpPr><p:cNvPr id="3" name="Subtitle"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>
                  <p:spPr><a:xfrm><a:off x="760000" y="\(subY)"/><a:ext cx="10672000" cy="600000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                  <p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:pPr algn="\(spec.isTitleSlide ? "ctr" : "l")"/><a:r><a:rPr lang="en-US" sz="\(spec.isTitleSlide ? 2200 : 1400)"><a:solidFill><a:srgbClr val="\(subColor)"/></a:solidFill></a:rPr><a:t>\(OutlineExporter.escapeXML(sub))</a:t></a:r></a:p></p:txBody>
                </p:sp>
                """
            }
            if !spec.bullets.isEmpty {
                let parasXML = spec.bullets.map { line in
                    "      <a:p><a:pPr><a:spcAft><a:spcPts val=\"600\"/></a:spcAft></a:pPr><a:r><a:rPr lang=\"en-US\" sz=\"1800\"><a:solidFill><a:srgbClr val=\"1F2937\"/></a:solidFill></a:rPr><a:t>\(OutlineExporter.escapeXML(line))</a:t></a:r></a:p>"
                }.joined(separator: "\n")
                extraShapes += """
                <p:sp>
                  <p:nvSpPr><p:cNvPr id="4" name="Content"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>
                  <p:spPr><a:xfrm><a:off x="760000" y="1850000"/><a:ext cx="10672000" cy="4500000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                  <p:txBody><a:bodyPr wrap="square"/><a:lstStyle/>
                \(parasXML)
                  </p:txBody>
                </p:sp>
                """
            }

            let titleY = spec.isTitleSlide ? 2400000 : 480000
            let titleSz = spec.isTitleSlide ? 4400 : 3000
            let slideXML = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
                   xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"
                   xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">
              <p:cSld>
                <p:bg><p:bgPr><a:solidFill><a:srgbClr val="\(bgHex)"/></a:solidFill></p:bgPr></p:bg>
                <p:spTree>
                  <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>
                  <p:grpSpPr/>
                  <p:sp>
                    <p:nvSpPr><p:cNvPr id="2" name="Title"/><p:cNvSpPr txBox="1"/><p:nvPr/></p:nvSpPr>
                    <p:spPr><a:xfrm><a:off x="760000" y="\(titleY)"/><a:ext cx="10672000" cy="1000000"/></a:xfrm><a:prstGeom prst="rect"><a:avLst/></a:prstGeom></p:spPr>
                    <p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:pPr algn="\(spec.isTitleSlide ? "ctr" : "l")"/><a:r><a:rPr lang="en-US" sz="\(titleSz)" b="1"><a:solidFill><a:srgbClr val="\(titleColor)"/></a:solidFill></a:rPr><a:t>\(titleEsc)</a:t></a:r></a:p></p:txBody>
                  </p:sp>
                  \(extraShapes)
                </p:spTree>
              </p:cSld>
            </p:sld>
            """
            try slideXML.write(to: tempDir.appendingPathComponent("ppt/slides/slide\(i + 1).xml"), atomically: true, encoding: .utf8)
            try slideRels.write(to: tempDir.appendingPathComponent("ppt/slides/_rels/slide\(i + 1).xml.rels"), atomically: true, encoding: .utf8)
        }

        try zipDirectory(tempDir, to: url)
    }

    // MARK: - Zip Helper

    private static func zipDirectory(_ dir: URL, to destURL: URL) throws {
        #if os(macOS)
        let fm = FileManager.default
        let tempZip = fm.temporaryDirectory.appendingPathComponent("pilotmap-export-\(UUID().uuidString).zip")
        defer { try? fm.removeItem(at: tempZip) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        proc.currentDirectoryURL = dir
        proc.arguments = ["-r", "-q", tempZip.path, "."]
        let errPipe = Pipe()
        proc.standardError = errPipe
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "zip failed"
            throw OfficeCodecError.zipFailed(errText)
        }
        if fm.fileExists(atPath: destURL.path) {
            try fm.removeItem(at: destURL)
        }
        try fm.moveItem(at: tempZip, to: destURL)
        #else
        throw OfficeCodecError.unsupportedPlatform
        #endif
    }
}
