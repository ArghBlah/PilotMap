import SwiftUI
import WebKit
import PilotMapCore

struct ActiveEmailReader: Identifiable {
    let id = UUID()
    let emailRef: EmbeddedEmailRef
    let nodeID: UUID
}

struct EmailReaderSheet: View {
    let reader: ActiveEmailReader
    let packageURL: URL?
    let onOpenInPilotMail: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var snapshot: EmailSnapshotPackage?
    @State private var selectedMessageIndex: Int = 0
    @State private var loadError: String?
    @State private var allowRemoteImages: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 12) {
                Image(systemName: "envelope.open.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.indigo)
                VStack(alignment: .leading, spacing: 2) {
                    Text(reader.emailRef.subject)
                        .font(.headline)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        if !reader.emailRef.fromName.isEmpty {
                            Text(reader.emailRef.fromName)
                        }
                        if let date = reader.emailRef.date {
                            Text("·")
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                        }
                        Text("·")
                        Text("Offline Snapshot")
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Color.green.opacity(0.16), in: Capsule())
                            .foregroundStyle(.green)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    allowRemoteImages.toggle()
                } label: {
                    Label(allowRemoteImages ? "Hide Images" : "Load Images", systemImage: allowRemoteImages ? "eye.slash" : "photo")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Remote images are blocked by default to protect your privacy")

                Button {
                    onOpenInPilotMail()
                } label: {
                    Label("Open in PilotMail", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            if let snapshot, !snapshot.messages.isEmpty {
                if snapshot.messages.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(snapshot.messages.indices, id: \.self) { idx in
                                let m = snapshot.messages[idx]
                                Button {
                                    selectedMessageIndex = idx
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(m.from.components(separatedBy: "<").first?.trimmingCharacters(in: .whitespaces) ?? m.from)
                                            .font(.caption.weight(.semibold))
                                            .lineLimit(1)
                                        if let d = m.date {
                                            Text(d.formatted(date: .abbreviated, time: .shortened))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(selectedMessageIndex == idx ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7))
                                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(selectedMessageIndex == idx ? Color.accentColor : Color.clear, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    Divider()
                }

                let msg = snapshot.messages[min(selectedMessageIndex, snapshot.messages.count - 1)]
                VStack(alignment: .leading, spacing: 6) {
                    Text("From: \(msg.from)").font(.caption)
                    if !msg.to.isEmpty { Text("To: \(msg.to)").font(.caption).foregroundStyle(.secondary) }
                    if !msg.cc.isEmpty { Text("Cc: \(msg.cc)").font(.caption).foregroundStyle(.secondary) }
                    if !msg.attachmentNames.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(msg.attachmentNames, id: \.self) { name in
                                    Label(name, systemImage: "paperclip")
                                        .font(.caption2)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.primary.opacity(0.06), in: Capsule())
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.02))

                Divider()

                if !msg.htmlBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    SafeEmailWebView(html: msg.htmlBody, allowRemoteImages: allowRemoteImages)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        Text(msg.textBody.isEmpty ? reader.emailRef.snippet : msg.textBody)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .textSelection(.enabled)
                    }
                }
            } else if let loadError {
                VStack(spacing: 10) {
                    Image(systemName: "envelope.badge.shield.half.filled")
                        .font(.system(size: 32))
                        .foregroundStyle(.orange)
                    Text(loadError).font(.callout).foregroundStyle(.secondary)
                    Text(reader.emailRef.snippet)
                        .font(.caption)
                        .padding(12)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                        .frame(maxWidth: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ProgressView("Loading email snapshot…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 680, idealWidth: 780, minHeight: 500, idealHeight: 580)
        .task(id: reader.id) {
            loadSnapshot()
        }
    }

    private func loadSnapshot() {
        guard let packageURL, let rel = reader.emailRef.snapshotRelativePath else {
            loadError = "No offline snapshot saved yet for this email."
            return
        }
        do {
            let snap = try MapPackageStore.loadEmailSnapshot(relativePath: rel, in: packageURL)
            snapshot = snap
            selectedMessageIndex = max(0, snap.messages.count - 1)
        } catch {
            loadError = "Could not load offline snapshot: \(error.localizedDescription)"
        }
    }
}

private struct SafeEmailWebView: NSViewRepresentable {
    let html: String
    let allowRemoteImages: Bool

    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        cfg.defaultWebpagePreferences.allowsContentJavaScript = false
        let prefs = WKPreferences()
        prefs.javaScriptCanOpenWindowsAutomatically = false
        cfg.preferences = prefs
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        return wv
    }

    func updateNSView(_ nsView: WKWebView, context: Context) {
        let imgPolicy = allowRemoteImages ? "data: https:" : "data:"
        let wrapped = """
        <!doctype html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="color-scheme" content="light dark">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(imgPolicy); style-src 'unsafe-inline'; font-src data:; form-action 'none';">
        <style>
          :root { color-scheme: light dark; }
          body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; font-size: 13px; line-height: 1.48; margin: 16px; color: #1d1d1f; word-wrap: break-word; }
          @media (prefers-color-scheme: dark) { body { color: #ececf1; background: #1e1e20; } a { color: #7aa7ff; } blockquote { border-left-color: #4b5563; color: #9ca3af; } }
          img { max-width: 100%; height: auto; }
          pre, code { white-space: pre-wrap; font-family: ui-monospace, monospace; font-size: 12px; }
          blockquote { border-left: 3px solid #d1d5db; margin: 8px 0; padding-left: 10px; color: #555; }
        </style>
        </head>
        <body>\(html)</body>
        </html>
        """
        if context.coordinator.lastHTML != wrapped {
            context.coordinator.lastHTML = wrapped
            nsView.loadHTMLString(wrapped, baseURL: nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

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
                    NSWorkspace.shared.open(url)
                } else {
                    PilotMapLog.security.warning("Blocked unsafe link scheme in email viewer")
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
