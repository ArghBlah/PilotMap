import SwiftUI
import AppKit
import PilotMapCore

// MARK: - Files & Documents Tab (Milestone 3)

struct FilesInspectorTab: View {
    @Bindable var controller: MapDocumentController
    let node: TopicNode

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Button {
                    controller.attachFilesPanel(mode: .linked, to: node.id)
                } label: {
                    Label("Link…", systemImage: "link")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    controller.attachFilesPanel(mode: .embedded, to: node.id)
                } label: {
                    Label("Embed…", systemImage: "tray.and.arrow.down")
                        .font(.caption)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }

            Button {
                controller.showPilotMailPicker = true
            } label: {
                Label("Attach from PilotMail…", systemImage: "envelope.badge.person.crop")
                    .font(.caption)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            if node.attachments.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 26))
                        .foregroundStyle(.tertiary)
                    Text("No attached files yet")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text("Drag files from Finder directly onto this topic, or use Link / Embed above.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                let anyOffline = node.attachments.contains {
                    !DocumentAvailabilityCache.shared.availability(for: $0, packageURL: controller.packageURL).isAvailable
                }
                HStack {
                    Text("Tip: Click a thumbnail on the map & press Space for Quick Look.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if anyOffline {
                        Spacer()
                        Button {
                            controller.refreshDriveLinks()
                        } label: {
                            Label("Refresh Drives", systemImage: "arrow.clockwise")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
                ForEach(node.attachments) { att in
                    attachmentCard(att)
                }
            }

            // PilotMail Emails Section
            if !node.emails.isEmpty {
                Divider()
                Text("EMBEDDED EMAILS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(node.emails) { email in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "envelope.fill")
                                .foregroundStyle(.indigo)
                                .font(.system(size: 14))
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(email.subject)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(2)
                                HStack(spacing: 4) {
                                    if !email.fromName.isEmpty { Text(email.fromName).lineLimit(1) }
                                    if let d = email.date {
                                        Text("·")
                                        Text(d.formatted(date: .abbreviated, time: .omitted))
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        HStack(spacing: 6) {
                            Button {
                                controller.openEmailReader(for: email, on: node.id)
                            } label: {
                                Label("Read", systemImage: "eye").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                controller.openEmailInPilotMail(email)
                            } label: {
                                Label("PilotMail", systemImage: "arrow.up.forward.app").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            Button {
                                controller.removeEmail(email.id, from: node.id)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(9)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            // PilotMail Folders Section
            if !node.mailFolders.isEmpty {
                Divider()
                Text("LINKED MAIL FOLDERS").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(node.mailFolders) { folder in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: folder.isLabel ? "tag.fill" : "folder.fill")
                                .foregroundStyle(.teal)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(folder.path).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                                Text(folder.account).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                        }
                        HStack(spacing: 6) {
                            Button {
                                controller.openMailFolderBrowser(for: folder, on: node.id)
                            } label: {
                                Label("Browse", systemImage: "tray").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                controller.openMailFolderInPilotMail(folder)
                            } label: {
                                Label("PilotMail", systemImage: "arrow.up.forward.app").font(.caption2)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Spacer()

                            Button {
                                controller.removeMailFolder(folder.id, from: node.id)
                            } label: {
                                Image(systemName: "trash").foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(9)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                }
            }
        }
    }

    @ViewBuilder
    private func attachmentCard(_ att: TopicAttachment) -> some View {
        let avail = DocumentAvailabilityCache.shared.availability(for: att, packageURL: controller.packageURL)
        let resolvedURL: URL? = {
            if case .available(let u) = avail { return u }
            return nil
        }()
        let isOffline = !avail.isAvailable
        let canInlineEdit = resolvedURL != nil && DocumentLinkResolver.supportsInlineEditing(att.fileExtension)

        let cachedPreview = isOffline ? DocumentLinkResolver.cachedPreviewURL(for: att, packageURL: controller.packageURL) : nil

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Image(nsImage: AttachmentThumbnailCache.shared.thumbnail(for: att, resolvedURL: resolvedURL, cachedPreviewURL: cachedPreview))
                    .resizable()
                    .scaledToFill()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(alignment: .topTrailing) {
                        if att.storageMode == .linked {
                            Image(systemName: "paperclip")
                                .font(.system(size: 7, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(2.5)
                                .background(isOffline ? Color.orange : Color.blue, in: Circle())
                                .offset(x: 4, y: -4)
                        }
                    }
                VStack(alignment: .leading, spacing: 3) {
                    Text(att.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(2)
                    HStack(spacing: 5) {
                        Text(DocumentLinkResolver.volumeBadgeLabel(for: att, isOffline: isOffline))
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background((isOffline ? Color.orange : (att.storageMode == .embedded ? Color.green : Color.blue)).opacity(0.16), in: Capsule())
                            .foregroundStyle(isOffline ? Color.orange : (att.storageMode == .embedded ? Color.green : Color.blue))
                        if let sz = DocumentLinkResolver.formattedSize(att.fileSizeBytes) {
                            Text(sz).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            switch avail {
            case .available:
                HStack(spacing: 6) {
                    Button {
                        controller.openDocumentWorkbench(for: att, on: node.id, editMode: false)
                    } label: {
                        Label("Preview", systemImage: "eye").font(.caption2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    if canInlineEdit {
                        Button {
                            controller.openDocumentWorkbench(for: att, on: node.id, editMode: true)
                        } label: {
                            Label("Edit", systemImage: "pencil").font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Spacer()

                    Button {
                        controller.openAttachmentInHostApp(att, on: node.id)
                    } label: {
                        Image(systemName: "arrow.up.forward.app")
                    }
                    .buttonStyle(.plain)
                    .help("Open in host app")

                    Button {
                        controller.revealAttachmentInFinder(att, on: node.id)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.plain)
                    .help("Reveal in Finder")

                    Menu {
                        if att.storageMode == .linked && att.kind != .folder {
                            Button("Copy into Map (Embed)") {
                                controller.convertAttachmentToEmbedded(att, on: node.id)
                            }
                            Button(att.cachedPreviewRelativePath != nil ? "Refresh Offline Snapshot" : "Cache Offline Snapshot") {
                                controller.refreshOfflinePreview(for: att.id, on: node.id)
                            }
                        }
                        if att.storageMode == .linked {
                            Button("Relocate Link…") {
                                controller.relocateLinkedAttachment(att, on: node.id)
                            }
                        }
                        Divider()
                        Button("Remove from Topic", role: .destructive) {
                            controller.removeAttachment(att, from: node.id)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 18)
                }

            case .offlineVolume(let name, _, let serverURL):
                Text(cachedPreview != nil ? "Drive “\(name)” is offline — cached snapshot available." : "Drive “\(name)” is currently offline.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                HStack(spacing: 6) {
                    if let cachedPreview {
                        Button {
                            controller.activeWorkbench = ActiveDocumentWorkbench(attachment: att, nodeID: node.id, resolvedURL: cachedPreview, startInEditMode: false, isOfflineSnapshot: true)
                        } label: {
                            Label("View Snapshot", systemImage: "eye").font(.caption2)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    if let serverURL {
                        Button("Reconnect Share") {
                            DocumentLinkResolver.reconnectShare(serverURL)
                        }
                        .controlSize(.small)
                    }
                    Button("Relocate…") {
                        controller.relocateLinkedAttachment(att, on: node.id)
                    }
                    .controlSize(.small)
                    Spacer()
                    Button {
                        controller.removeAttachment(att, from: node.id)
                    } label: {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

            case .missing(let lastPath):
                Text("Missing: \(lastPath)")
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Button("Relocate…") {
                        controller.relocateLinkedAttachment(att, on: node.id)
                    }
                    .controlSize(.small)
                    Spacer()
                    Button {
                        controller.removeAttachment(att, from: node.id)
                    } label: {
                        Image(systemName: "trash").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(9)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(isOffline ? Color.orange.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1))
    }
}

