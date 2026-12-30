import SwiftUI
import PilotMapCore

struct ActiveMailFolderBrowser: Identifiable {
    let id = UUID()
    let folder: LinkedMailFolderRef
    let nodeID: UUID
}

struct MailFolderBrowserSheet: View {
    @Bindable var controller: MapDocumentController
    let browser: ActiveMailFolderBrowser
    @Environment(\.dismiss) private var dismiss

    @State private var emails: [PilotMailEmailSummaryDTO] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var busyIDs: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: browser.folder.isLabel ? "tag.fill" : "folder.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text(browser.folder.path).font(.headline)
                    Text(browser.folder.account).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    Task {
                        let ok = await PilotMailBridgeClient.shared.openInPilotMail(
                            kind: "folder",
                            account: browser.folder.account,
                            folderPath: browser.folder.path
                        )
                        if !ok {
                            controller.onError?("Could not reach PilotMail. Make sure PilotMail is open.")
                        }
                    }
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

            if isLoading {
                ProgressView("Loading emails in “\(browser.folder.name)”…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 28)).foregroundStyle(.orange)
                    Text(errorMessage).font(.callout).foregroundStyle(.secondary)
                    Button("Open in PilotMail") {
                        PilotMailBridgeClient.shared.launchPilotMail()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if emails.isEmpty {
                ContentUnavailableView("Folder is empty", systemImage: "tray")
            } else {
                List(emails) { em in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(em.subject.isEmpty ? "(No Subject)" : em.subject)
                                .font(.system(size: 12.5, weight: em.unread ? .bold : .semibold))
                                .lineLimit(1)
                            Text("\(em.fromName) · \(em.date.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if busyIDs.contains(em.key) {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Add as Subtopic") {
                                busyIDs.insert(em.key)
                                Task {
                                    await controller.embedEmailAsNewChild(em, parentID: browser.nodeID)
                                    busyIDs.remove(em.key)
                                }
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
        .frame(minWidth: 540, idealWidth: 620, minHeight: 420, idealHeight: 500)
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            emails = try await PilotMailBridgeClient.shared.fetchEmails(
                folder: browser.folder.path,
                account: browser.folder.account,
                limit: 60
            )
        } catch {
            errorMessage = "Could not load folder from PilotMail (is PilotMail running?)."
        }
        isLoading = false
    }
}
