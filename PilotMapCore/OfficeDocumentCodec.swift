import Foundation
import os

// MARK: - Word (.docx) Models

public struct DocxParagraph: Identifiable, Equatable, Sendable {
    public let id: Int
    public var text: String
    public var styleHint: String
    public var isTableCell: Bool
    public var isModified: Bool

    public init(id: Int, text: String, styleHint: String = "Body", isTableCell: Bool = false, isModified: Bool = false) {
        self.id = id
        self.text = text
        self.styleHint = styleHint
        self.isTableCell = isTableCell
        self.isModified = isModified
    }
}

public struct DocxDocumentModel: Equatable, Sendable {
    public var paragraphs: [DocxParagraph]
    public var appendedParagraphs: [String]
    public var hasComplexElements: Bool

    public init(paragraphs: [DocxParagraph], appendedParagraphs: [String] = [], hasComplexElements: Bool = false) {
        self.paragraphs = paragraphs
        self.appendedParagraphs = appendedParagraphs
        self.hasComplexElements = hasComplexElements
    }
}

// MARK: - Excel (.xlsx) Models

public struct XlsxCell: Equatable, Sendable {
    public let col: Int
    public let row: Int
    public let address: String
    public var displayValue: String
    public var formula: String?
    public var isNumber: Bool
    public var isModified: Bool

    public init(col: Int, row: Int, address: String, displayValue: String, formula: String? = nil, isNumber: Bool = false, isModified: Bool = false) {
        self.col = col
        self.row = row
        self.address = address
        self.displayValue = displayValue
        self.formula = formula
        self.isNumber = isNumber
        self.isModified = isModified
    }
}

public struct XlsxSheet: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let sheetPath: String
    public var maxRow: Int
    public var maxCol: Int
    public var cells: [String: XlsxCell]

    public init(id: String, name: String, sheetPath: String, maxRow: Int, maxCol: Int, cells: [String: XlsxCell]) {
        self.id = id
        self.name = name
        self.sheetPath = sheetPath
        self.maxRow = maxRow
        self.maxCol = maxCol
        self.cells = cells
    }
}

public struct XlsxWorkbookModel: Equatable, Sendable {
    public var sheets: [XlsxSheet]

    public init(sheets: [XlsxSheet]) {
        self.sheets = sheets
    }
}

public enum OfficeCodecError: LocalizedError, Sendable {
    case unzipFailed(String)
    case zipFailed(String)
    case missingPart(String)
    case invalidXML(String)
    case unsupportedPlatform

    public var errorDescription: String? {
        switch self {
        case .unzipFailed(let m): return "Could not open Office document: \(m)"
        case .zipFailed(let m): return "Could not repackage Office document: \(m)"
        case .missingPart(let p): return "Missing expected document part: \(p)"
        case .invalidXML(let m): return "Could not read document XML: \(m)"
        case .unsupportedPlatform: return "Editing or creating Office files directly requires PilotMap on macOS."
        }
    }
}

// MARK: - Surgical Office XML Codec (macOS Foundation XMLDocument + unzip/zip)

public enum OfficeDocumentCodec {
    // MARK: - Address Helpers

    public static func columnLetters(for index: Int) -> String {
        var n = max(1, index)
        var out = ""
        while n > 0 {
            let rem = (n - 1) % 26
            if let scalar = UnicodeScalar(65 + rem) {
                out.insert(Character(scalar), at: out.startIndex)
            }
            n = (n - 1) / 26
        }
        return out
    }

    public static func parseCellAddress(_ address: String) -> (col: Int, row: Int)? {
        let upper = address.uppercased()
        var letters = ""
        var digits = ""
        for ch in upper {
            if ch.isLetter && digits.isEmpty { letters.append(ch) }
            else if ch.isNumber { digits.append(ch) }
            else { return nil }
        }
        guard !letters.isEmpty, let row = Int(digits), row > 0 else { return nil }
        var col = 0
        for scalar in letters.unicodeScalars {
            col = col * 26 + Int(scalar.value - 64)
        }
        return col > 0 ? (col, row) : nil
    }

    #if os(macOS)
    // MARK: - Shared ZIP Utility (avoids >64KB Pipe deadlocks)

    enum OfficeZipUtility {
        static func unzip(_ archiveURL: URL, to dirURL: URL) throws {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            proc.arguments = ["-q", "-o", archiveURL.path, "-d", dirURL.path]
            try runDrainingPipes(proc, errorBuilder: { OfficeCodecError.unzipFailed($0) })
        }

        static func zip(directory dirURL: URL, to archiveURL: URL) throws {
            let fm = FileManager.default
            if fm.fileExists(atPath: archiveURL.path) {
                try fm.removeItem(at: archiveURL)
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            proc.currentDirectoryURL = dirURL
            proc.arguments = ["-q", "-r", archiveURL.path, "--", "."]
            try runDrainingPipes(proc, errorBuilder: { OfficeCodecError.zipFailed($0) })
        }

        private static func runDrainingPipes(_ proc: Process, errorBuilder: (String) -> OfficeCodecError) throws {
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe
            try proc.run()
            let group = DispatchGroup()
            let errBox = OSAllocatedUnfairLock<Data>(initialState: Data())
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                _ = outPipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let data = errPipe.fileHandleForReading.readDataToEndOfFile()
                errBox.withLock { $0 = data }
                group.leave()
            }
            group.wait()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else {
                let errData = errBox.withLock { $0 }
                let msg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit code \(proc.terminationStatus)"
                throw errorBuilder(msg.isEmpty ? "exit code \(proc.terminationStatus)" : msg)
            }
        }
    }

    private static let safeXMLOptions: XMLNode.Options = [.nodePreserveAll, .nodeLoadExternalEntitiesNever]

    private static func addAttribute(named name: String, value: String, to element: XMLElement) {
        if let existing = element.attribute(forName: name) {
            existing.stringValue = value
        } else if let attr = XMLNode.attribute(withName: name, stringValue: value) as? XMLNode {
            element.addAttribute(attr)
        }
    }

    private static func unzip(_ archiveURL: URL, to dirURL: URL) throws {
        try OfficeZipUtility.unzip(archiveURL, to: dirURL)
    }

    private static func zip(directory dirURL: URL, to archiveURL: URL) throws {
        try OfficeZipUtility.zip(directory: dirURL, to: archiveURL)
    }

    private static func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func localName(of element: XMLElement) -> String {
        let name = element.name ?? ""
        if let idx = name.firstIndex(of: ":") {
            return String(name[name.index(after: idx)...])
        }
        return name
    }

    private static func childElements(of element: XMLElement, localName target: String? = nil) -> [XMLElement] {
        (element.children ?? []).compactMap { node -> XMLElement? in
            guard let el = node as? XMLElement else { return nil }
            if let target { return localName(of: el) == target ? el : nil }
            return el
        }
    }

    private static func collectElements(in root: XMLElement, localName target: String, result: inout [XMLElement]) {
        for child in childElements(of: root) {
            if localName(of: child) == target {
                result.append(child)
            }
            collectElements(in: child, localName: target, result: &result)
        }
    }

    private static func isInsideTableCell(_ node: XMLNode) -> Bool {
        var parent = node.parent
        while let p = parent {
            if let el = p as? XMLElement, localName(of: el) == "tc" { return true }
            parent = p.parent
        }
        return false
    }

    // MARK: - Word (.docx)

    public static func loadDocx(from url: URL) throws -> DocxDocumentModel {
        let tempDir = try makeTempDir("PilotMapDocxLoad")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try unzip(url, to: tempDir)

        let docXMLURL = tempDir.appendingPathComponent("word/document.xml")
        guard FileManager.default.fileExists(atPath: docXMLURL.path) else {
            throw OfficeCodecError.missingPart("word/document.xml")
        }
        let xmlData = try Data(contentsOf: docXMLURL)
        let xmlDoc = try XMLDocument(data: xmlData, options: safeXMLOptions)
        guard let root = xmlDoc.rootElement() else {
            throw OfficeCodecError.invalidXML("Empty word/document.xml")
        }

        var pNodes: [XMLElement] = []
        collectElements(in: root, localName: "p", result: &pNodes)

        var complex: [XMLElement] = []
        collectElements(in: root, localName: "drawing", result: &complex)
        collectElements(in: root, localName: "tbl", result: &complex)

        var paragraphs: [DocxParagraph] = []
        for (idx, pEl) in pNodes.enumerated() {
            var tNodes: [XMLElement] = []
            collectElements(in: pEl, localName: "t", result: &tNodes)
            let text = tNodes.map { $0.stringValue ?? "" }.joined()

            var styleHint = "Body"
            if let pPr = childElements(of: pEl, localName: "pPr").first,
               let pStyle = childElements(of: pPr, localName: "pStyle").first,
               let val = pStyle.attribute(forName: "w:val")?.stringValue ?? pStyle.attribute(forName: "val")?.stringValue {
                styleHint = val
            }

            let inTable = isInsideTableCell(pEl)
            paragraphs.append(DocxParagraph(id: idx, text: text, styleHint: styleHint, isTableCell: inTable, isModified: false))
        }

        return DocxDocumentModel(paragraphs: paragraphs, appendedParagraphs: [], hasComplexElements: !complex.isEmpty)
    }

    @discardableResult
    public static func saveDocx(_ model: DocxDocumentModel, updating originalURL: URL, backupPackageURL: URL?) throws -> URL {
        let backupURL = try MapPackageStore.createSafetyBackup(of: originalURL, in: backupPackageURL)
        let tempDir = try makeTempDir("PilotMapDocxSave")
        let outZip = FileManager.default.temporaryDirectory.appendingPathComponent("docx-\(UUID().uuidString).docx")
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            try? FileManager.default.removeItem(at: outZip)
        }

        try unzip(originalURL, to: tempDir)
        let docXMLURL = tempDir.appendingPathComponent("word/document.xml")
        guard FileManager.default.fileExists(atPath: docXMLURL.path) else {
            throw OfficeCodecError.missingPart("word/document.xml")
        }
        let xmlData = try Data(contentsOf: docXMLURL)
        let xmlDoc = try XMLDocument(data: xmlData, options: safeXMLOptions)
        guard let root = xmlDoc.rootElement() else {
            throw OfficeCodecError.invalidXML("Empty word/document.xml")
        }

        var pNodes: [XMLElement] = []
        collectElements(in: root, localName: "p", result: &pNodes)

        // Surgically modify only changed paragraphs, preserving <w:pPr> & <w:rPr>
        for para in model.paragraphs where para.isModified && pNodes.indices.contains(para.id) {
            let pEl = pNodes[para.id]
            var tNodes: [XMLElement] = []
            collectElements(in: pEl, localName: "t", result: &tNodes)

            if let firstT = tNodes.first {
                firstT.stringValue = para.text
                addAttribute(named: "xml:space", value: "preserve", to: firstT)
                for extra in tNodes.dropFirst() {
                    extra.stringValue = ""
                }
            } else {
                let rEl = XMLElement(name: "w:r")
                let tEl = XMLElement(name: "w:t", stringValue: para.text)
                addAttribute(named: "xml:space", value: "preserve", to: tEl)
                rEl.addChild(tEl)
                pEl.addChild(rEl)
            }
        }

        // Append any new paragraphs before <w:sectPr>
        if !model.appendedParagraphs.isEmpty,
           let body = childElements(of: root, localName: "body").first {
            let sectIdx = (body.children ?? []).firstIndex { node in
                guard let el = node as? XMLElement else { return false }
                return localName(of: el) == "sectPr"
            } ?? (body.children?.count ?? 0)

            var insertAt = sectIdx
            for newText in model.appendedParagraphs {
                let pEl = XMLElement(name: "w:p")
                let rEl = XMLElement(name: "w:r")
                let tEl = XMLElement(name: "w:t", stringValue: newText)
                addAttribute(named: "xml:space", value: "preserve", to: tEl)
                rEl.addChild(tEl)
                pEl.addChild(rEl)
                body.insertChild(pEl, at: insertAt)
                insertAt += 1
            }
        }

        let updatedXML = xmlDoc.xmlData(options: [.nodePreserveAll])
        try updatedXML.write(to: docXMLURL, options: .atomic)

        try zip(directory: tempDir, to: outZip)
        _ = try FileManager.default.replaceItemAt(originalURL, withItemAt: outZip)
        return backupURL
    }

    // MARK: - Excel (.xlsx)

    public static func loadXlsx(from url: URL) throws -> XlsxWorkbookModel {
        let tempDir = try makeTempDir("PilotMapXlsxLoad")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try unzip(url, to: tempDir)

        let sharedStrings = loadSharedStrings(in: tempDir)
        let sheetRefs = try loadSheetReferences(in: tempDir)

        var sheets: [XlsxSheet] = []
        for ref in sheetRefs {
            guard let sheetURL = try? MapPackageStore.safeSubpathURL(relativePath: ref.path, inside: tempDir) else { continue }
            guard FileManager.default.fileExists(atPath: sheetURL.path) else { continue }
            let xmlData = try Data(contentsOf: sheetURL)
            let xmlDoc = try XMLDocument(data: xmlData, options: safeXMLOptions)
            guard let root = xmlDoc.rootElement() else { continue }

            var cells: [String: XlsxCell] = [:]
            var maxRow = 1
            var maxCol = 1

            if let sheetData = childElements(of: root, localName: "sheetData").first {
                for rowEl in childElements(of: sheetData, localName: "row") {
                    for cEl in childElements(of: rowEl, localName: "c") {
                        guard let addr = cEl.attribute(forName: "r")?.stringValue,
                              let parsed = parseCellAddress(addr) else { continue }
                        let typeAttr = cEl.attribute(forName: "t")?.stringValue ?? ""
                        let formulaEl = childElements(of: cEl, localName: "f").first
                        let valueEl = childElements(of: cEl, localName: "v").first
                        let formula = formulaEl?.stringValue.map { $0.hasPrefix("=") ? $0 : "=\($0)" }

                        var display = ""
                        var isNum = false
                        if typeAttr == "s", let rawIdx = valueEl?.stringValue, let idx = Int(rawIdx), sharedStrings.indices.contains(idx) {
                            display = sharedStrings[idx]
                        } else if typeAttr == "inlineStr", let isEl = childElements(of: cEl, localName: "is").first {
                            var tNodes: [XMLElement] = []
                            collectElements(in: isEl, localName: "t", result: &tNodes)
                            display = tNodes.map { $0.stringValue ?? "" }.joined()
                        } else if typeAttr == "str" {
                            display = valueEl?.stringValue ?? ""
                        } else if typeAttr == "b" {
                            display = (valueEl?.stringValue == "1") ? "TRUE" : "FALSE"
                        } else if let v = valueEl?.stringValue {
                            display = v
                            isNum = Double(v) != nil
                        }

                        if let formula, display.isEmpty {
                            display = formula
                        }

                        maxRow = max(maxRow, parsed.row)
                        maxCol = max(maxCol, parsed.col)
                        cells[addr.uppercased()] = XlsxCell(
                            col: parsed.col,
                            row: parsed.row,
                            address: addr.uppercased(),
                            displayValue: display,
                            formula: formula,
                            isNumber: isNum,
                            isModified: false
                        )
                    }
                }
            }

            sheets.append(XlsxSheet(id: ref.id, name: ref.name, sheetPath: ref.path, maxRow: maxRow, maxCol: maxCol, cells: cells))
        }

        return XlsxWorkbookModel(sheets: sheets)
    }

    @discardableResult
    public static func saveXlsx(_ model: XlsxWorkbookModel, updating originalURL: URL, backupPackageURL: URL?) throws -> URL {
        let backupURL = try MapPackageStore.createSafetyBackup(of: originalURL, in: backupPackageURL)
        let tempDir = try makeTempDir("PilotMapXlsxSave")
        let outZip = FileManager.default.temporaryDirectory.appendingPathComponent("xlsx-\(UUID().uuidString).xlsx")
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            try? FileManager.default.removeItem(at: outZip)
        }

        try unzip(originalURL, to: tempDir)

        for sheet in model.sheets {
            let modified = sheet.cells.values.filter { $0.isModified }
            guard !modified.isEmpty else { continue }

            let sheetURL = try MapPackageStore.safeSubpathURL(relativePath: sheet.sheetPath, inside: tempDir)
            guard FileManager.default.fileExists(atPath: sheetURL.path) else { continue }
            let xmlData = try Data(contentsOf: sheetURL)
            let xmlDoc = try XMLDocument(data: xmlData, options: safeXMLOptions)
            guard let root = xmlDoc.rootElement(),
                  let sheetData = childElements(of: root, localName: "sheetData").first else { continue }

            for cell in modified {
                let rowEl = findOrInsertRow(cell.row, in: sheetData)
                let cEl = findOrInsertCell(address: cell.address, col: cell.col, row: cell.row, in: rowEl)
                applyCellValue(cell, to: cEl)
            }

            let updatedXML = xmlDoc.xmlData(options: [.nodePreserveAll])
            try updatedXML.write(to: sheetURL, options: .atomic)
        }

        try zip(directory: tempDir, to: outZip)
        _ = try FileManager.default.replaceItemAt(originalURL, withItemAt: outZip)
        return backupURL
    }

    private static func findOrInsertRow(_ rowNum: Int, in sheetData: XMLElement) -> XMLElement {
        let existingRows = childElements(of: sheetData, localName: "row")
        var insertIndex = sheetData.childCount
        for rowEl in existingRows {
            let r = Int(rowEl.attribute(forName: "r")?.stringValue ?? "") ?? 0
            if r == rowNum { return rowEl }
            if r > rowNum {
                insertIndex = rowEl.index
                break
            }
        }
        let newRow = XMLElement(name: "row")
        addAttribute(named: "r", value: "\(rowNum)", to: newRow)
        sheetData.insertChild(newRow, at: insertIndex)
        return newRow
    }

    private static func findOrInsertCell(address: String, col: Int, row: Int, in rowEl: XMLElement) -> XMLElement {
        let existingCells = childElements(of: rowEl, localName: "c")
        var insertIndex = rowEl.childCount
        for cEl in existingCells {
            if let r = cEl.attribute(forName: "r")?.stringValue?.uppercased() {
                if r == address.uppercased() { return cEl }
                if let p = parseCellAddress(r), p.col > col {
                    insertIndex = cEl.index
                    break
                }
            }
        }
        let newCell = XMLElement(name: "c")
        addAttribute(named: "r", value: address.uppercased(), to: newCell)
        rowEl.insertChild(newCell, at: insertIndex)
        return newCell
    }

    private static func applyCellValue(_ cell: XlsxCell, to cEl: XMLElement) {
        // Keep `r` and `s` (style!) attributes intact; remove existing <f>, <v>, <is> children
        for child in childElements(of: cEl) {
            let name = localName(of: child)
            if name == "f" || name == "v" || name == "is" {
                child.detach()
            }
        }
        cEl.removeAttribute(forName: "t")

        if let formula = cell.formula, !formula.isEmpty {
            let stripped = formula.hasPrefix("=") ? String(formula.dropFirst()) : formula
            let fEl = XMLElement(name: "f", stringValue: stripped)
            cEl.addChild(fEl)
            return
        }

        let trimmed = cell.displayValue.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return
        }

        if let num = Double(trimmed), cell.displayValue == trimmed, !trimmed.hasPrefix("0") || trimmed == "0" || trimmed.hasPrefix("0.") {
            // Write as numeric value
            _ = num
            let vEl = XMLElement(name: "v", stringValue: trimmed)
            cEl.addChild(vEl)
        } else {
            // Write safely as inlineStr so sharedStrings.xml indices for untouched cells never break!
            addAttribute(named: "t", value: "inlineStr", to: cEl)
            let isEl = XMLElement(name: "is")
            let tEl = XMLElement(name: "t", stringValue: cell.displayValue)
            addAttribute(named: "xml:space", value: "preserve", to: tEl)
            isEl.addChild(tEl)
            cEl.addChild(isEl)
        }
    }

    private static func loadSharedStrings(in dir: URL) -> [String] {
        let ssURL = dir.appendingPathComponent("xl/sharedStrings.xml")
        guard FileManager.default.fileExists(atPath: ssURL.path),
              let data = try? Data(contentsOf: ssURL),
              let doc = try? XMLDocument(data: data, options: safeXMLOptions),
              let root = doc.rootElement() else {
            return []
        }
        return childElements(of: root, localName: "si").map { si in
            var tNodes: [XMLElement] = []
            collectElements(in: si, localName: "t", result: &tNodes)
            return tNodes.map { $0.stringValue ?? "" }.joined()
        }
    }

    private static func loadSheetReferences(in dir: URL) throws -> [(id: String, name: String, path: String)] {
        let wbURL = dir.appendingPathComponent("xl/workbook.xml")
        let relsURL = dir.appendingPathComponent("xl/_rels/workbook.xml.rels")
        guard FileManager.default.fileExists(atPath: wbURL.path) else {
            throw OfficeCodecError.missingPart("xl/workbook.xml")
        }

        var relTargets: [String: String] = [:]
        if let relData = try? Data(contentsOf: relsURL),
           let relDoc = try? XMLDocument(data: relData, options: safeXMLOptions),
           let relRoot = relDoc.rootElement() {
            for rel in childElements(of: relRoot, localName: "Relationship") {
                if let rid = rel.attribute(forName: "Id")?.stringValue,
                   let target = rel.attribute(forName: "Target")?.stringValue {
                    let clean = target.hasPrefix("/") ? String(target.dropFirst()) : (target.hasPrefix("xl/") ? target : "xl/\(target)")
                    if (try? MapPackageStore.safeSubpathURL(relativePath: clean, inside: dir)) != nil {
                        relTargets[rid] = clean
                    } else {
                        PilotMapLog.security.warning("Rejected unsafe worksheet target path in xlsx rels")
                    }
                }
            }
        }

        let wbData = try Data(contentsOf: wbURL)
        let wbDoc = try XMLDocument(data: wbData, options: safeXMLOptions)
        guard let wbRoot = wbDoc.rootElement(),
              let sheetsEl = childElements(of: wbRoot, localName: "sheets").first else {
            return []
        }

        var refs: [(id: String, name: String, path: String)] = []
        for (idx, sEl) in childElements(of: sheetsEl, localName: "sheet").enumerated() {
            let name = sEl.attribute(forName: "name")?.stringValue ?? "Sheet \(idx + 1)"
            let rid = sEl.attribute(forName: "r:id")?.stringValue ?? sEl.attribute(forName: "id")?.stringValue ?? "rId\(idx + 1)"
            let path = relTargets[rid] ?? "xl/worksheets/sheet\(idx + 1).xml"
            refs.append((id: rid, name: name, path: path))
        }
        return refs
    }
    #else
    public static func loadDocx(from url: URL) throws -> DocxDocumentModel {
        throw OfficeCodecError.unsupportedPlatform
    }

    public static func saveDocx(_ model: DocxDocumentModel, updating originalURL: URL, backupPackageURL: URL?) throws -> URL {
        throw OfficeCodecError.unsupportedPlatform
    }

    public static func loadXlsx(from url: URL) throws -> XlsxWorkbookModel {
        throw OfficeCodecError.unsupportedPlatform
    }

    public static func saveXlsx(_ model: XlsxWorkbookModel, updating originalURL: URL, backupPackageURL: URL?) throws -> URL {
        throw OfficeCodecError.unsupportedPlatform
    }
    #endif
}
