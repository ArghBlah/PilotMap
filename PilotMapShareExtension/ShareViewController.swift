import UIKit
import SwiftUI
import UniformTypeIdentifiers
import PilotMapCore

final class ShareViewController: UIViewController {
    private var hostingController: UIHostingController<ShareCaptureView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        let rootView = ShareCaptureView(
            extensionContext: extensionContext,
            onFinish: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            },
            onCancel: { [weak self] in
                let err = NSError(domain: "com.ErikSebellinRoss.PilotMap.Share", code: 0, userInfo: [NSLocalizedDescriptionKey: "Cancelled"])
                self?.extensionContext?.cancelRequest(withError: err)
            }
        )
        let host = UIHostingController(rootView: rootView)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }
}

struct ShareCaptureView: View {
    weak var extensionContext: NSExtensionContext?
    let onFinish: () -> Void
    let onCancel: () -> Void

    @State private var title: String = ""
    @State private var notes: String = ""
    @State private var linkURL: String = ""
    @State private var asTask: Bool = false
    @State private var maps: [LibraryMapEntry] = []
    @State private var selectedMapID: UUID?
    @State private var attachmentData: Data?
    @State private var attachmentFileName: String?
    @State private var attachmentIsImage: Bool = false
    @State private var errorMessage: String?

    private let libraryURL = MapPackageStore.sharedLibraryURL()

    var body: some View {
        NavigationStack {
            Form {
                Section("Capture") {
                    TextField("Topic title (#tag / @person)", text: $title)
                    TextEditor(text: $notes)
                        .frame(minHeight: 72)
                    TextField("Web link (optional)", text: $linkURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Add as To-Do Task", isOn: $asTask)
                }

                if !maps.isEmpty {
                    Section("Target Map") {
                        Picker("Map", selection: $selectedMapID) {
                            ForEach(maps) { entry in
                                Text(entry.meta.title).tag(Optional(entry.meta.id))
                            }
                        }
                    }
                } else {
                    Section {
                        Text("This will be saved to a new “Quick Captures” map in PilotMap.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let fileName = attachmentFileName {
                    Section("Attachment") {
                        Label(fileName, systemImage: attachmentIsImage ? "photo" : "doc")
                            .font(.subheadline)
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Send to PilotMap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { saveItem() }
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .task {
                maps = MapPackageStore.listMaps(in: libraryURL)
                selectedMapID = maps.first?.meta.id
                await extractSharedContent()
            }
        }
    }

    private func extractSharedContent() async {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else { return }
        for item in items {
            if let text = item.attributedContentText?.string, !text.isEmpty, title.isEmpty {
                title = text
            }
            guard let providers = item.attachments else { continue }
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    if let url = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                        linkURL = url.absoluteString
                        if title.isEmpty { title = url.host ?? url.lastPathComponent }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let text = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                        let lines = text.components(separatedBy: .newlines)
                        if title.isEmpty {
                            title = lines.first ?? text
                            if lines.count > 1 {
                                notes = lines.dropFirst().joined(separator: "\n")
                            }
                        } else if notes.isEmpty {
                            notes = text
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    if let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.image.identifier) {
                        if let imgURL = loaded as? URL, let data = try? Data(contentsOf: imgURL) {
                            attachmentData = data
                            attachmentFileName = imgURL.lastPathComponent
                            attachmentIsImage = true
                        } else if let uiImage = loaded as? UIImage, let data = uiImage.jpegData(compressionQuality: 0.85) {
                            attachmentData = data
                            attachmentFileName = "shared-image.jpg"
                            attachmentIsImage = true
                        }
                        if title.isEmpty { title = "Shared Image" }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    if let fileURL = try? await provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) as? URL,
                       let data = try? Data(contentsOf: fileURL) {
                        attachmentData = data
                        attachmentFileName = fileURL.lastPathComponent
                        attachmentIsImage = false
                        if title.isEmpty { title = fileURL.deletingPathExtension().lastPathComponent }
                    }
                }
            }
        }
    }

    private func saveItem() {
        let item = MapPackageStore.ShareCaptureItem(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes,
            linkURL: linkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : linkURL,
            asTask: asTask,
            targetMapID: selectedMapID,
            attachmentFileName: attachmentFileName,
            attachmentBase64: attachmentData?.base64EncodedString(),
            isImage: attachmentIsImage
        )
        do {
            _ = try MapPackageStore.enqueueShareCapture(item, in: libraryURL)
            // Try immediate ingestion so it's in the package even before opening PilotMapMobile
            _ = MapPackageStore.ingestPendingShareCaptures(in: libraryURL)
            onFinish()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
