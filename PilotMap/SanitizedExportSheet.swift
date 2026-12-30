import SwiftUI
import AppKit
import UniformTypeIdentifiers
import PilotMapCore

enum SanitizedExportFormat: String, CaseIterable, Identifiable {
    case pilotmap = "PilotMap Package (.pilotmap)"
    case html5 = "Interactive HTML5 (.html)"
    case pdf = "PDF Document (.pdf)"
    case png = "High-Res PNG (.png)"
    case svg = "Vector SVG (.svg)"
    case markdown = "Markdown (.md)"
    case docx = "Microsoft Word (.docx)"
    case pptx = "PowerPoint (.pptx)"

    var id: String { rawValue }
}

struct SanitizedExportSheet: View {
    @Bindable var controller: MapDocumentController
    @Environment(\.dismiss) private var dismiss
    @State private var options = SanitizeOptions()
    @State private var format: SanitizedExportFormat = .html5
    @State private var privateTagsText: String = "#private, #confidential"
    @State private var errorMessage: String?
    @State private var previewResult: (map: MindMapData, summary: SanitizeSummary)?

    private var previewTaskKey: String {
        "\(options)|\(privateTagsText)|\(controller.map.modifiedAt.timeIntervalSince1970)"
    }

    var body: some View {
        let preview = previewResult ?? (map: controller.map, summary: SanitizeSummary())
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.title3)
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Private / Sanitized Share Export")
                        .font(.headline)
                    Text("Export a clean copy with sensitive items removed — your original map stays untouched.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Format selector
                    VStack(alignment: .leading, spacing: 6) {
                        Text("EXPORT FORMAT").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        DropdownPicker(
                            selection: $format,
                            options: SanitizedExportFormat.allCases.map { DropdownOption($0, title: $0.rawValue) },
                            fullWidth: true
                        )
                    }

                    // Removal & redaction toggles
                    VStack(alignment: .leading, spacing: 9) {
                        Text("REMOVE OR REDACT").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        Toggle("Strip embedded emails & linked mail folders", isOn: $options.stripEmails)
                        Toggle("Strip attached files & drive links", isOn: $options.stripAttachments)
                        Toggle("Strip linked calendar events", isOn: $options.stripCalendarEvents)
                        Toggle("Strip all topic notes", isOn: $options.stripNotes)
                        Toggle("Strip custom properties & formulas", isOn: $options.stripProperties)
                        Toggle("Strip task costs, hourly rates & budgets", isOn: $options.stripCostsAndBudget)
                        Toggle("Redact email addresses & phone numbers in text", isOn: $options.redactEmailsAndPhones)

                        Divider().padding(.vertical, 2)

                        Toggle("Exclude branches tagged as private:", isOn: $options.excludePrivateTaggedBranches)
                        if options.excludePrivateTaggedBranches {
                            TextField("#private, #confidential", text: $privateTagsText)
                                .textFieldStyle(.roundedBorder)
                                .font(.caption)
                        }
                    }
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))

                    // Live summary preview
                    VStack(alignment: .leading, spacing: 6) {
                        Text("WHAT WILL BE REMOVED").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        let s = preview.summary
                        HStack(spacing: 14) {
                            summaryPill("Branches", s.removedBranches)
                            summaryPill("Emails", s.removedEmails + s.removedMailFolders)
                            summaryPill("Files", s.removedAttachments)
                            summaryPill("Events", s.removedCalendarEvents)
                            summaryPill("Notes", s.strippedNotes)
                            summaryPill("Redacted", s.redactedStrings)
                        }
                        if s.totalChanges == 0 {
                            Text("Nothing matched the selected filters in this map.")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    if let errorMessage {
                        Text(errorMessage).font(.caption).foregroundStyle(.red)
                    }
                }
                .padding(18)
            }

            Divider()

            HStack {
                Text("Exports \(preview.map.nodes.count) of \(controller.map.nodes.count) \(controller.map.nodes.count == 1 ? "topic" : "topics")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Export Clean Copy…") {
                    exportCleanCopy(sanitizedMap: preview.map)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.bar)
        }
        .frame(minWidth: 480, idealWidth: 540, minHeight: 460, idealHeight: 540)
        .task(id: previewTaskKey) {
            let sourceMap = controller.map
            let opts = options
            let tags = privateTagsText
            let result = await Task.detached(priority: .userInitiated) {
                var resolved = opts
                resolved.privateTags = tags
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                return MapSanitizer.sanitize(sourceMap, options: resolved)
            }.value
            guard !Task.isCancelled else { return }
            previewResult = result
        }
    }

    private func summaryPill(_ label: String, _ count: Int) -> some View {
        VStack(spacing: 1) {
            Text("\(count)").font(.system(size: 14, weight: .bold).monospacedDigit()).foregroundStyle(count > 0 ? .teal : .secondary)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }

    private func exportCleanCopy(sanitizedMap: MindMapData) {
        let baseName = "\(MapPackageStore.sanitizeFileName(sanitizedMap.title)) (Shared)"
        let theme = sanitizedMap.resolvedTheme(savedCustomThemes: ThemeStore.shared.customThemes)
        let eval = FormulaEngine.evaluateAll(map: sanitizedMap)
        let rules = SmartRulesEngine.evaluate(map: sanitizedMap, evaluation: eval)
        let plan = ProjectPlanningEngine.analyze(map: sanitizedMap)
        let layout = LayoutEngine.computeLayout(
            for: sanitizedMap,
            theme: theme,
            measure: { node, depth in
                TopicTextMeasurer.measure(node, depth: depth, evaluation: eval, smartRules: rules, projectPlan: plan)
            }
        )

        let panel = NSSavePanel()
        panel.title = "Export Sanitized Copy"
        switch format {
        case .pilotmap:
            panel.nameFieldStringValue = "\(baseName).pilotmap"
            panel.allowedContentTypes = [UTType(filenameExtension: MapPackageStore.fileExtension) ?? .package]
        case .html5:
            panel.nameFieldStringValue = "\(baseName).html"
            panel.allowedContentTypes = [.html]
        case .pdf:
            panel.nameFieldStringValue = "\(baseName).pdf"
            panel.allowedContentTypes = [.pdf]
        case .png:
            panel.nameFieldStringValue = "\(baseName).png"
            panel.allowedContentTypes = [.png]
        case .svg:
            panel.nameFieldStringValue = "\(baseName).svg"
            panel.allowedContentTypes = [.svg]
        case .markdown:
            panel.nameFieldStringValue = "\(baseName).md"
            panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        case .docx:
            panel.nameFieldStringValue = "\(baseName).docx"
            panel.allowedContentTypes = [UTType(filenameExtension: "docx") ?? .data]
        case .pptx:
            panel.nameFieldStringValue = "\(baseName).pptx"
            panel.allowedContentTypes = [UTType(filenameExtension: "pptx") ?? .data]
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let pkg = controller.packageURL
            let loader: (String) -> Data? = { name in
                guard !options.stripAttachments, let pkg else { return nil }
                return try? Data(contentsOf: MapPackageStore.assetURL(for: name, in: pkg))
            }
            switch format {
            case .pilotmap:
                try MapPackageStore.save(sanitizedMap, to: url)
            case .html5:
                let html = HTML5Exporter.exportInteractiveHTML(map: sanitizedMap, layout: layout, theme: theme, evaluation: eval, smartRules: rules, projectPlan: plan, assetLoader: loader)
                try html.write(to: url, atomically: true, encoding: .utf8)
            case .pdf:
                try MapCanvasRenderer.exportPDF(map: sanitizedMap, layout: layout, theme: theme, packageURL: options.stripAttachments ? nil : pkg, evaluation: eval, smartRules: rules, projectPlan: plan, to: url)
            case .png:
                try MapCanvasRenderer.exportPNG(map: sanitizedMap, layout: layout, theme: theme, packageURL: options.stripAttachments ? nil : pkg, scale: 2.0, transparentBackground: false, evaluation: eval, smartRules: rules, projectPlan: plan, to: url)
            case .svg:
                let svg = SVGExporter.export(map: sanitizedMap, layout: layout, theme: theme, evaluation: eval, smartRules: rules, projectPlan: plan, assetLoader: loader)
                try svg.write(to: url, atomically: true, encoding: .utf8)
            case .markdown:
                let md = OutlineExporter.exportMarkdown(map: sanitizedMap, evaluation: eval, smartRules: rules, projectPlan: plan)
                try md.write(to: url, atomically: true, encoding: .utf8)
            case .docx:
                try OfficeExporter.exportDocx(map: sanitizedMap, evaluation: eval, smartRules: rules, projectPlan: plan, to: url)
            case .pptx:
                try OfficeExporter.exportPptx(map: sanitizedMap, evaluation: eval, smartRules: rules, projectPlan: plan, to: url)
            }
            dismiss()
        } catch {
            errorMessage = "Export failed: \(error.localizedDescription)"
        }
    }
}
