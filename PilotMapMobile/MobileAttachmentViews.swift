import SwiftUI
import QuickLook
import WebKit
import PilotMapCore

// MARK: - 10.4 Mobile Embedded Email Reader + 10.5 Deep-Link to PilotPhone

struct MobileEmailReaderSheet: View {
    let emailRef: EmbeddedEmailRef
    let packageURL: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var snapshot: EmailSnapshotPackage?
    @State private var selectedIndex: Int = 0
    @State private var allowRemoteImages: Bool = false

    var body: some View {
        NavigationStack {
            Group {
                if let snapshot, !snapshot.messages.isEmpty {
                    let msg = snapshot.messages[min(selectedIndex, snapshot.messages.count - 1)]
                    VStack(spacing: 0) {
                        if snapshot.messages.count > 1 {
                            Picker("Message", selection: $selectedIndex) {
                                ForEach(Array(snapshot.messages.enumerated()), id: \.offset) { idx, m in
                                    Text("\(idx + 1). \(m.from.isEmpty ? "Message" : m.from)").tag(idx)
                                }
                            }
                            .pickerStyle(.segmented)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(msg.subject.isEmpty ? emailRef.subject : msg.subject)
                                .font(.headline)
                            Text("From: \(msg.from)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if !msg.to.isEmpty {
                                Text("To: \(msg.to)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let d = msg.date {
                                Text(d.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            if !msg.attachmentNames.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(msg.attachmentNames, id: \.self) { name in
                                            Label(name, systemImage: "paperclip")
                                                .font(.caption2)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color.secondary.opacity(0.14), in: Capsule())
                                        }
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()

                        Divider()

                        if !msg.htmlBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            SafeEmailHTMLView(html: msg.htmlBody, allowRemoteImages: allowRemoteImages)
                        } else {
                            ScrollView {
                                Text(msg.textBody.isEmpty ? emailRef.snippet : msg.textBody)
                                    .font(.body)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding()
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(emailRef.subject)
                            .font(.title3.bold())
                        Text("From: \(emailRef.fromName.isEmpty ? emailRef.fromAddress : emailRef.fromName)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let date = emailRef.date {
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Divider()
                        Text(emailRef.snippet.isEmpty ? "No offline message body stored for this email." : emailRef.snippet)
                            .font(.body)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
            }
            .navigationTitle("Embedded Email")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let url = PilotPhoneDeepLink.emailURL(
                        account: emailRef.account,
                        conversationKey: emailRef.conversationKey,
                        subject: emailRef.subject,
                        messageIDHeader: emailRef.messageIDHeader
                    ) {
                        Button {
                            openURL(url)
                        } label: {
                            Label("PilotMail", systemImage: "arrow.up.forward.app")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        allowRemoteImages.toggle()
                    } label: {
                        Image(systemName: allowRemoteImages ? "eye.slash" : "photo")
                    }
                    .accessibilityLabel(allowRemoteImages ? "Hide remote images" : "Load remote images")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if let rel = emailRef.snapshotRelativePath {
                    snapshot = try? MapPackageStore.loadEmailSnapshot(relativePath: rel, in: packageURL)
                }
            }
        }
    }
}

private struct SafeEmailHTMLView: UIViewRepresentable {
    let html: String
    let allowRemoteImages: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = .systemBackground
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let imgPolicy = allowRemoteImages ? "data: https:" : "data:"
        let wrapped = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <meta name="color-scheme" content="light dark">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(imgPolicy); style-src 'unsafe-inline'; font-src data:; form-action 'none';">
        <style>
          :root { color-scheme: light dark; }
          body { font-family: -apple-system, sans-serif; font-size: 15px; padding: 12px; color: #111; word-wrap: break-word; }
          @media (prefers-color-scheme: dark) { body { color: #eee; background: #1c1c1e; } a { color: #64a8ff; } }
          img { max-width: 100%; height: auto; }
        </style>
        </head>
        <body>\(html)</body>
        </html>
        """
        if context.coordinator.lastHTML != wrapped {
            context.coordinator.lastHTML = wrapped
            uiView.loadHTMLString(wrapped, baseURL: nil)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastHTML: String = ""
        private static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            let url = navigationAction.request.url
            if navigationAction.navigationType == .linkActivated {
                if let url, let scheme = url.scheme?.lowercased(), Self.allowedSchemes.contains(scheme) {
                    UIApplication.shared.open(url)
                }
                decisionHandler(.cancel)
                return
            }
            if url == nil || url?.absoluteString == "about:blank" {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }
    }
}

// MARK: - 10.4 Quick Look Preview for Embedded Files & Cached Snapshots

struct MobileQuickLookPreview: UIViewControllerRepresentable {
    let fileURL: URL
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL, dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        controller.navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: context.coordinator,
            action: #selector(Coordinator.doneTapped)
        )
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {
        context.coordinator.dismiss = dismiss
        if context.coordinator.fileURL != fileURL {
            context.coordinator.fileURL = fileURL
            if let ql = uiViewController.viewControllers.first as? QLPreviewController {
                ql.reloadData()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var fileURL: URL
        var dismiss: DismissAction

        init(fileURL: URL, dismiss: DismissAction) {
            self.fileURL = fileURL
            self.dismiss = dismiss
        }

        @objc func doneTapped() {
            dismiss()
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            fileURL as NSURL
        }
    }
}
