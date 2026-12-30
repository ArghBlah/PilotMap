import SwiftUI
import AppKit
import Quartz
import PilotMapCore

struct ActiveDocumentWorkbench: Identifiable {
    let id = UUID()
    let attachment: TopicAttachment
    let nodeID: UUID
    let resolvedURL: URL
    let startInEditMode: Bool
    var isOfflineSnapshot: Bool = false
}

// MARK: - Quick Look Preview (AppKit QLPreviewView)

struct QuickLookPreviewRepresentable: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.autostarts = true
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ nsView: QLPreviewView, context: Context) {
        if (nsView.previewItem as? URL) != url {
            nsView.previewItem = url as NSURL
        }
    }
}

// MARK: - RTF Inline Editor (AppKit NSTextView)

struct RTFEditorRepresentable: NSViewRepresentable {
    @Binding var attributedText: NSAttributedString
    let onDirty: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor

        let tv = NSTextView(frame: .zero)
        tv.isRichText = true
        tv.allowsUndo = true
        tv.isEditable = true
        tv.isSelectable = true
        tv.usesFontPanel = true
        tv.textContainerInset = NSSize(width: 14, height: 14)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.delegate = context.coordinator
        tv.textStorage?.setAttributedString(attributedText)
        scroll.documentView = tv
        context.coordinator.textView = tv
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if !context.coordinator.isEditingFromTextView,
           let tv = context.coordinator.textView,
           let storage = tv.textStorage,
           !storage.isEqual(attributedText) {
            let selected = tv.selectedRanges
            storage.setAttributedString(attributedText)
            tv.selectedRanges = selected
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RTFEditorRepresentable
        weak var textView: NSTextView?
        var isEditingFromTextView: Bool = false

        init(parent: RTFEditorRepresentable) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView, let storage = tv.textStorage else { return }
            isEditingFromTextView = true
            parent.attributedText = NSAttributedString(attributedString: storage)
            parent.onDirty()
            isEditingFromTextView = false
        }
    }
}

// MARK: - Document Workbench Sheet

private enum WorkbenchMode: String, CaseIterable {
    case preview = "Quick Look"
    case edit = "Edit"
}

struct DocumentWorkbenchSheet: View {
    let workbench: ActiveDocumentWorkbench
    let packageURL: URL?
    @Environment(\.dismiss) private var dismiss

    @State private var mode: WorkbenchMode
    @State private var loadedModDate: Date?
    @State private var isDirty: Bool = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var showConflictAlert: Bool = false

    // Text / Markdown
    @State private var textContent: String = ""
    @State private var markdownPreview: Bool = false

    // RTF
    @State private var rtfContent: NSAttributedString = NSAttributedString()

    // CSV
    @State private var csvRows: [[String]] = [[""]]
    @State private var csvRawMode: Bool = false
    @State private var csvRawText: String = ""

    // Word (.docx)
    @State private var docxModel: DocxDocumentModel?
    @State private var docxLoaded: Bool = false

    // Excel (.xlsx)
    @State private var xlsxModel: XlsxWorkbookModel?
    @State private var selectedSheetIndex: Int = 0
    @State private var selectedCellAddress: String?
    @State private var formulaBarText: String = ""
    @State private var xlsxLoaded: Bool = false

    private var ext: String { workbench.resolvedURL.pathExtension.lowercased() }
    private var canEdit: Bool { !workbench.isOfflineSnapshot && DocumentLinkResolver.supportsInlineEditing(ext) }

    init(workbench: ActiveDocumentWorkbench, packageURL: URL?) {
        self.workbench = workbench
        self.packageURL = packageURL
        let canEditInitial = !workbench.isOfflineSnapshot && DocumentLinkResolver.supportsInlineEditing(workbench.resolvedURL.pathExtension)
        self._mode = State(initialValue: (workbench.startInEditMode && canEditInitial) ? .edit : .preview)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if workbench.isOfflineSnapshot {
                let captured = workbench.attachment.cachedPreviewCapturedAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "earlier"
                banner(text: "Offline — viewing cached snapshot captured \(captured). Connect the drive to edit or open the original.", color: .orange, onClose: nil)
            } else if let errorMessage {
                banner(text: errorMessage, color: .red) { self.errorMessage = nil }
            } else if let statusMessage {
                banner(text: statusMessage, color: .green) { self.statusMessage = nil }
            }

            Group {
                if mode == .preview || !canEdit {
                    QuickLookPreviewRepresentable(url: workbench.resolvedURL)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    editorContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 820, idealWidth: 980, minHeight: 580, idealHeight: 680)
        .onAppear { loadFile() }
        .alert("File Changed Outside PilotMap", isPresented: $showConflictAlert) {
            Button("Reload from Disk") { loadFile() }
            Button("Overwrite Disk Copy", role: .destructive) { performSave() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("“\(workbench.attachment.displayName)” was modified by another app since you opened it here.")
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(nsImage: DocumentLinkResolver.icon(for: workbench.attachment, resolvedURL: workbench.resolvedURL))
                .resizable()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(workbench.attachment.displayName)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(DocumentLinkResolver.volumeBadgeLabel(for: workbench.attachment, isOffline: workbench.isOfflineSnapshot))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                    if let sz = DocumentLinkResolver.formattedSize(workbench.attachment.fileSizeBytes) {
                        Text(sz).font(.caption2).foregroundStyle(.secondary)
                    }
                    if isDirty {
                        Text("· Unsaved changes").font(.caption2.weight(.medium)).foregroundStyle(.orange)
                    }
                }
            }

            Spacer()

            if canEdit {
                Picker("Mode", selection: $mode) {
                    ForEach(WorkbenchMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 170)
            }

            Button {
                DocumentLinkResolver.revealInFinder(workbench.resolvedURL)
            } label: {
                Label("Finder", systemImage: "folder")
            }
            .help("Reveal in Finder")

            Button {
                DocumentLinkResolver.openInHostApp(workbench.resolvedURL)
            } label: {
                Label("Open in App", systemImage: "arrow.up.forward.app")
            }
            .help("Open in default host application")

            if canEdit && mode == .edit {
                Button("Save") {
                    attemptSave()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("s", modifiers: .command)
                .disabled(!isDirty)
            }

            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private func banner(text: String, color: Color, onClose: (() -> Void)?) -> some View {
        HStack(spacing: 8) {
            Text(text).font(.caption)
            Spacer()
            if let onClose {
                Button { onClose() } label: {
                    Image(systemName: "xmark").font(.caption2)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(color.opacity(0.14))
        .foregroundStyle(color)
    }

    // MARK: - Editors Switch

    @ViewBuilder
    private var editorContent: some View {
        if DocumentLinkResolver.isEditableTextExtension(ext) {
            textEditorView
        } else if DocumentLinkResolver.isEditableRTFExtension(ext) {
            rtfEditorView
        } else if DocumentLinkResolver.isEditableCSVExtension(ext) {
            csvEditorView
        } else if DocumentLinkResolver.isDocxExtension(ext) {
            docxEditorView
        } else if DocumentLinkResolver.isXlsxExtension(ext) {
            xlsxEditorView
        } else {
            QuickLookPreviewRepresentable(url: workbench.resolvedURL)
        }
    }

    // MARK: - Text / Markdown Editor

    private var textEditorView: some View {
        VStack(spacing: 0) {
            if ext == "md" || ext == "markdown" {
                HStack {
                    Text("Markdown Document").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Toggle("Preview", isOn: $markdownPreview)
                        .toggleStyle(.button)
                        .controlSize(.small)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                Divider()
            }

            if markdownPreview {
                ScrollView {
                    if let attr = try? AttributedString(markdown: textContent, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                        Text(attr)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .textSelection(.enabled)
                    } else {
                        Text(textContent).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                TextEditor(text: Binding(
                    get: { textContent },
                    set: { textContent = $0; isDirty = true }
                ))
                .font(.system(size: 13, design: ["json", "xml", "yaml", "yml", "swift", "py", "js", "ts", "html", "css", "sh"].contains(ext) ? .monospaced : .default))
                .padding(8)
            }
        }
    }

    // MARK: - RTF Editor

    private var rtfEditorView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("Rich Text (.rtf)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Bold") { toggleRTFFontTrait(.boldFontMask) }
                    .controlSize(.small)
                Button("Italic") { toggleRTFFontTrait(.italicFontMask) }
                    .controlSize(.small)
                Button("Underline") { NSApp.sendAction(#selector(NSText.underline(_:)), to: nil, from: nil) }
                    .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            Divider()
            RTFEditorRepresentable(attributedText: $rtfContent) {
                isDirty = true
            }
        }
    }

    // MARK: - CSV Grid Editor

    private var csvEditorView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("+ Row") {
                    let cols = csvRows.first?.count ?? 1
                    csvRows.append(Array(repeating: "", count: max(1, cols)))
                    isDirty = true
                }
                .controlSize(.small)

                Button("+ Column") {
                    for i in csvRows.indices { csvRows[i].append("") }
                    isDirty = true
                }
                .controlSize(.small)

                Spacer()

                Toggle("Raw CSV", isOn: Binding(
                    get: { csvRawMode },
                    set: { raw in
                        if raw { csvRawText = CSVCodec.serialize(csvRows) }
                        else { csvRows = CSVCodec.parse(csvRawText) }
                        csvRawMode = raw
                    }
                ))
                .toggleStyle(.button)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            Divider()

            if csvRawMode {
                TextEditor(text: Binding(
                    get: { csvRawText },
                    set: { csvRawText = $0; isDirty = true }
                ))
                .font(.system(size: 12.5, design: .monospaced))
                .padding(8)
            } else {
                let colCount = max(1, csvRows.map(\.count).max() ?? 1)
                ScrollView([.horizontal, .vertical]) {
                    Grid(horizontalSpacing: 1, verticalSpacing: 1) {
                        // Column headers
                        GridRow {
                            Text("#").font(.caption2.weight(.semibold)).foregroundStyle(.secondary).frame(width: 34)
                            ForEach(0..<colCount, id: \.self) { c in
                                Text(OfficeDocumentCodec.columnLetters(for: c + 1))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 128, height: 22)
                                    .background(Color.primary.opacity(0.05))
                            }
                            Text("").frame(width: 26)
                        }
                        ForEach(csvRows.indices, id: \.self) { r in
                            GridRow {
                                Text("\(r + 1)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 34, height: 26)
                                    .background(Color.primary.opacity(0.03))
                                ForEach(0..<colCount, id: \.self) { c in
                                    TextField("", text: Binding(
                                        get: { c < csvRows[r].count ? csvRows[r][c] : "" },
                                        set: { val in
                                            while csvRows[r].count <= c { csvRows[r].append("") }
                                            csvRows[r][c] = val
                                            isDirty = true
                                        }
                                    ))
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 6)
                                    .frame(width: 128, height: 26)
                                    .background(Color(nsColor: .textBackgroundColor))
                                }
                                Button {
                                    if csvRows.count > 1 {
                                        csvRows.remove(at: r)
                                        isDirty = true
                                    }
                                } label: {
                                    Image(systemName: "minus.circle")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .frame(width: 26)
                            }
                        }
                    }
                    .padding(10)
                    .background(Color.primary.opacity(0.08))
                }
            }
        }
    }

    // MARK: - Surgical Word (.docx) Editor

    private var docxEditorView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "shield.checkmark.fill").foregroundStyle(.blue)
                Text("Safe paragraph editing: only edited paragraphs are updated; styles, headers, and images are preserved. A safety backup is saved automatically before every write.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("+ Add Paragraph") {
                    docxModel?.appendedParagraphs.append("")
                    isDirty = true
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.blue.opacity(0.08))

            Divider()

            if !docxLoaded {
                ProgressView("Reading Word document…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let model = docxModel {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(model.paragraphs.indices, id: \.self) { idx in
                            let para = model.paragraphs[idx]
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(para.isTableCell ? "Table Cell" : para.styleHint)
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                        .foregroundStyle(.secondary)
                                    if para.isModified {
                                        Text("Edited")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.orange)
                                    }
                                    Spacer()
                                }
                                TextField("Paragraph text", text: Binding(
                                    get: { docxModel?.paragraphs[idx].text ?? "" },
                                    set: { val in
                                        docxModel?.paragraphs[idx].text = val
                                        docxModel?.paragraphs[idx].isModified = true
                                        isDirty = true
                                    }
                                ), axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.system(size: para.styleHint.lowercased().contains("heading") ? 15 : 13, weight: para.styleHint.lowercased().contains("heading") ? .semibold : .regular))
                                .padding(8)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(para.isModified ? Color.orange.opacity(0.6) : Color.primary.opacity(0.1), lineWidth: 1))
                            }
                        }

                        ForEach(model.appendedParagraphs.indices, id: \.self) { idx in
                            VStack(alignment: .leading, spacing: 4) {
                                Text("New Paragraph")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.accentColor)
                                TextField("Type new paragraph…", text: Binding(
                                    get: { docxModel?.appendedParagraphs[idx] ?? "" },
                                    set: { val in
                                        docxModel?.appendedParagraphs[idx] = val
                                        isDirty = true
                                    }
                                ), axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13))
                                .padding(8)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.accentColor.opacity(0.5), lineWidth: 1))
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
    }

    // MARK: - Surgical Excel (.xlsx) Editor

    private var xlsxEditorView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "shield.checkmark.fill").foregroundStyle(.green)
                Text("Safe cell editing: only edited cells are updated; untouched styles, charts, and formulas stay intact. A safety backup is saved automatically before every write.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color.green.opacity(0.08))

            Divider()

            if !xlsxLoaded {
                ProgressView("Reading Excel workbook…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let workbook = xlsxModel, !workbook.sheets.isEmpty {
                let sheetIdx = min(selectedSheetIndex, workbook.sheets.count - 1)
                let sheet = workbook.sheets[sheetIdx]
                let rowsCount = max(12, min(120, sheet.maxRow + 5))
                let colsCount = max(6, min(26, sheet.maxCol + 3))

                if sheet.maxRow > 120 || sheet.maxCol > 26 {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text("Showing first 120 rows and 26 columns (A–Z). Cells beyond this range remain intact on disk.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.08))
                    Divider()
                }

                // Formula Bar
                HStack(spacing: 8) {
                    Text(selectedCellAddress ?? "—")
                        .font(.system(size: 12, weight: .semibold).monospaced())
                        .frame(width: 48)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 5))
                    Text("fx")
                        .font(.system(size: 12, design: .serif).italic())
                        .foregroundStyle(.secondary)
                    TextField("Select a cell to edit value or =FORMULA", text: $formulaBarText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5, design: .monospaced))
                        .onSubmit {
                            applyFormulaBarEdit(sheetIndex: sheetIdx)
                        }
                    Button("Set") {
                        applyFormulaBarEdit(sheetIndex: sheetIdx)
                    }
                    .controlSize(.small)
                    .disabled(selectedCellAddress == nil)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)

                Divider()

                // Grid
                ScrollView([.horizontal, .vertical]) {
                    Grid(horizontalSpacing: 1, verticalSpacing: 1) {
                        GridRow {
                            Text("").frame(width: 38, height: 22).background(Color.primary.opacity(0.05))
                            ForEach(1...colsCount, id: \.self) { c in
                                Text(OfficeDocumentCodec.columnLetters(for: c))
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 112, height: 22)
                                    .background(Color.primary.opacity(0.05))
                            }
                        }
                        ForEach(1...rowsCount, id: \.self) { r in
                            GridRow {
                                Text("\(r)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 38, height: 24)
                                    .background(Color.primary.opacity(0.03))
                                ForEach(1...colsCount, id: \.self) { c in
                                    let addr = "\(OfficeDocumentCodec.columnLetters(for: c))\(r)"
                                    let cell = sheet.cells[addr]
                                    let isSelected = selectedCellAddress == addr
                                    HStack(spacing: 2) {
                                        if cell?.formula != nil {
                                            Text("ƒ").font(.caption2.italic()).foregroundStyle(Color.accentColor)
                                        }
                                        Text(cell?.displayValue ?? "")
                                            .font(.system(size: 11.5))
                                            .lineLimit(1)
                                            .frame(maxWidth: .infinity, alignment: (cell?.isNumber == true) ? .trailing : .leading)
                                    }
                                    .padding(.horizontal, 5)
                                    .frame(width: 112, height: 24)
                                    .background(cell?.isModified == true ? Color.orange.opacity(0.16) : Color(nsColor: .textBackgroundColor))
                                    .overlay(Rectangle().strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.8))
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        selectedCellAddress = addr
                                        formulaBarText = cell?.formula ?? cell?.displayValue ?? ""
                                    }
                                }
                            }
                        }
                    }
                    .padding(6)
                    .background(Color.primary.opacity(0.08))
                }

                // Sheet Tabs
                Divider()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(workbook.sheets.enumerated()), id: \.element.id) { idx, sh in
                            Button(sh.name) {
                                selectedSheetIndex = idx
                                selectedCellAddress = nil
                                formulaBarText = ""
                            }
                            .buttonStyle(.bordered)
                            .tint(idx == sheetIdx ? .accentColor : nil)
                            .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                }
                .background(.bar)
            }
        }
    }

    private func applyFormulaBarEdit(sheetIndex: Int) {
        guard let addr = selectedCellAddress,
              let parsed = OfficeDocumentCodec.parseCellAddress(addr),
              xlsxModel?.sheets.indices.contains(sheetIndex) == true else { return }
        let raw = formulaBarText
        let isFormula = raw.trimmingCharacters(in: .whitespaces).hasPrefix("=")
        let isNum = !isFormula && Double(raw.trimmingCharacters(in: .whitespaces)) != nil
        let cell = XlsxCell(
            col: parsed.col,
            row: parsed.row,
            address: addr,
            displayValue: raw,
            formula: isFormula ? raw : nil,
            isNumber: isNum,
            isModified: true
        )
        xlsxModel?.sheets[sheetIndex].cells[addr] = cell
        xlsxModel?.sheets[sheetIndex].maxRow = max(xlsxModel?.sheets[sheetIndex].maxRow ?? 1, parsed.row)
        xlsxModel?.sheets[sheetIndex].maxCol = max(xlsxModel?.sheets[sheetIndex].maxCol ?? 1, parsed.col)
        isDirty = true
    }

    // MARK: - Loading & Saving with Conflict Detection

    private func currentDiskModDate() -> Date? {
        try? workbench.resolvedURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private func toggleRTFFontTrait(_ trait: NSFontTraitMask) {
        guard let tv = NSApp.keyWindow?.firstResponder as? NSTextView,
              let storage = tv.textStorage else { return }
        let range = tv.selectedRange()
        let fm = NSFontManager.shared
        guard range.length > 0 else {
            var attrs = tv.typingAttributes
            let current = (attrs[.font] as? NSFont) ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            let hasTrait = fm.traits(of: current).contains(trait)
            attrs[.font] = hasTrait ? fm.convert(current, toNotHaveTrait: trait) : fm.convert(current, toHaveTrait: trait)
            tv.typingAttributes = attrs
            return
        }
        let sample = (storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont) ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let removing = fm.traits(of: sample).contains(trait)
        storage.beginEditing()
        storage.enumerateAttribute(.font, in: range, options: []) { value, subRange, _ in
            let font = (value as? NSFont) ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            let next = removing ? fm.convert(font, toNotHaveTrait: trait) : fm.convert(font, toHaveTrait: trait)
            storage.addAttribute(.font, value: next, range: subRange)
        }
        storage.endEditing()
        tv.didChangeText()
    }

    private func loadFile() {
        loadedModDate = currentDiskModDate()
        isDirty = false
        errorMessage = nil
        statusMessage = nil

        do {
            if DocumentLinkResolver.isEditableTextExtension(ext) {
                textContent = try String(contentsOf: workbench.resolvedURL, encoding: .utf8)
            } else if DocumentLinkResolver.isEditableRTFExtension(ext) {
                let data = try Data(contentsOf: workbench.resolvedURL)
                rtfContent = try NSAttributedString(
                    data: data,
                    options: [.documentType: NSAttributedString.DocumentType.rtf],
                    documentAttributes: nil
                )
            } else if DocumentLinkResolver.isEditableCSVExtension(ext) {
                let raw = try String(contentsOf: workbench.resolvedURL, encoding: .utf8)
                csvRows = CSVCodec.parse(raw)
                csvRawText = raw
            } else if DocumentLinkResolver.isDocxExtension(ext) {
                docxModel = try OfficeDocumentCodec.loadDocx(from: workbench.resolvedURL)
                docxLoaded = true
            } else if DocumentLinkResolver.isXlsxExtension(ext) {
                xlsxModel = try OfficeDocumentCodec.loadXlsx(from: workbench.resolvedURL)
                xlsxLoaded = true
            }
        } catch {
            if DocumentLinkResolver.isDocxExtension(ext) { docxLoaded = true }
            if DocumentLinkResolver.isXlsxExtension(ext) { xlsxLoaded = true }
            errorMessage = error.localizedDescription
        }
    }

    private func attemptSave() {
        if let loaded = loadedModDate, let disk = currentDiskModDate(), abs(disk.timeIntervalSince(loaded)) > 1.5 {
            showConflictAlert = true
            return
        }
        performSave()
    }

    private func performSave() {
        errorMessage = nil
        do {
            if DocumentLinkResolver.isEditableTextExtension(ext) {
                try textContent.write(to: workbench.resolvedURL, atomically: true, encoding: .utf8)
                statusMessage = "Saved."
            } else if DocumentLinkResolver.isEditableRTFExtension(ext) {
                let range = NSRange(location: 0, length: rtfContent.length)
                let data = try rtfContent.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
                try data.write(to: workbench.resolvedURL, options: .atomic)
                statusMessage = "Saved."
            } else if DocumentLinkResolver.isEditableCSVExtension(ext) {
                let serialized = csvRawMode ? csvRawText : CSVCodec.serialize(csvRows)
                try serialized.write(to: workbench.resolvedURL, atomically: true, encoding: .utf8)
                csvRows = CSVCodec.parse(serialized)
                statusMessage = "Saved."
            } else if DocumentLinkResolver.isDocxExtension(ext), let model = docxModel {
                let backup = try OfficeDocumentCodec.saveDocx(model, updating: workbench.resolvedURL, backupPackageURL: packageURL)
                docxModel = try OfficeDocumentCodec.loadDocx(from: workbench.resolvedURL)
                statusMessage = "Saved safely. Backup created: \(backup.lastPathComponent)"
            } else if DocumentLinkResolver.isXlsxExtension(ext), let model = xlsxModel {
                let backup = try OfficeDocumentCodec.saveXlsx(model, updating: workbench.resolvedURL, backupPackageURL: packageURL)
                xlsxModel = try OfficeDocumentCodec.loadXlsx(from: workbench.resolvedURL)
                statusMessage = "Saved safely. Backup created: \(backup.lastPathComponent)"
            }
            loadedModDate = currentDiskModDate()
            isDirty = false
        } catch {
            errorMessage = "Save failed: \(error.localizedDescription)"
        }
    }
}
