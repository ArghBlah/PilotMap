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
                            SafeEmailHTMLView(html: msg.htmlBody)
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

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.isOpaque = false
        view.backgroundColor = .systemBackground
        return view
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let wrapped = """
        <!doctype html>
        <html>
        <head>
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <style>
          body { font-family: -apple-system, sans-serif; font-size: 15px; padding: 12px; color: #111; }
          @media (prefers-color-scheme: dark) { body { color: #eee; background: #1c1c1e; } a { color: #64a8ff; } }
          img { max-width: 100%; height: auto; }
        </style>
        </head>
        <body>\(html)</body>
        </html>
        """
        uiView.loadHTMLString(wrapped, baseURL: nil)
    }
}

// MARK: - 10.4 Quick Look Preview for Embedded Files & Cached Snapshots

struct MobileQuickLookPreview: UIViewControllerRepresentable {
    let fileURL: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(fileURL: fileURL)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let fileURL: URL
        init(fileURL: URL) { self.fileURL = fileURL }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            fileURL as NSURL
        }
    }
}
