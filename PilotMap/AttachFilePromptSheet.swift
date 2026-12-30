import SwiftUI
import UniformTypeIdentifiers
import PilotMapCore

struct PendingFileDrop: Identifiable {
    let id = UUID()
    let urls: [URL]
    let targetNodeID: UUID
    let targetNodeTitle: String
}

struct AttachFilePromptSheet: View {
    let drop: PendingFileDrop
    let onChoose: (AttachmentStorageMode) -> Void
    let onEmbedAsThumbnail: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isSingleImage: Bool = false
    @State private var containsDirectory: Bool = false
    @State private var primaryVolumeLabel: String = "Local Mac"
    @State private var volumeIcon: String = "internaldrive"
    @State private var totalSizeText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: drop.urls.count == 1 ? "doc.badge.plus" : "doc.on.doc")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(drop.urls.count == 1 ? "Attach “\(drop.urls[0].lastPathComponent)”" : "Attach \(drop.urls.count) Files")
                        .font(.headline)
                        .lineLimit(1)
                    Text("To topic: \(drop.targetNodeTitle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 10) {
                Label(primaryVolumeLabel, systemImage: volumeIcon)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.06), in: Capsule())
                if let size = totalSizeText {
                    Text(size)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(spacing: 10) {
                optionButton(
                    title: "Link File\(drop.urls.count > 1 ? "s" : "") (Keep in Place)",
                    subtitle: "Shows a small thumbnail with a paperclip badge indicating a link. Ideal for large files or USB/network drives (won't open on iPhone when away from home).",
                    icon: "paperclip",
                    tint: .blue
                ) {
                    dismiss()
                    onChoose(.linked)
                }

                if !containsDirectory {
                    optionButton(
                        title: "Embed in Map Folder",
                        subtitle: "Copies the file inside this .pilotmap bundle and shows a small thumbnail (no paperclip). Travels with Dropbox to iPhone.",
                        icon: "tray.and.arrow.down.fill",
                        tint: .green
                    ) {
                        dismiss()
                        onChoose(.embedded)
                    }
                }

                if isSingleImage {
                    optionButton(
                        title: "Embed as Large Banner Image",
                        subtitle: "Displays this image large above/beside the topic title. Click it and press Space for Quick Look.",
                        icon: "photo",
                        tint: .purple
                    ) {
                        dismiss()
                        onEmbedAsThumbnail()
                    }
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .task(id: drop.id) {
            let urls = drop.urls
            let singleImg = urls.count == 1 && (UTType(filenameExtension: urls[0].pathExtension)?.conforms(to: .image) == true)
            let stats = await Task.detached(priority: .userInitiated) { () -> (Bool, String, String, String?) in
                let hasDir = urls.contains { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                var volLabel = "Local Mac"
                var volIcon = "internaldrive"
                if let first = urls.first {
                    let info = DocumentLinkResolver.detectVolumeInfo(for: first)
                    switch info.kind {
                    case .local:
                        volLabel = "Local Mac"
                        volIcon = "internaldrive"
                    case .usb:
                        volLabel = "USB Drive (\(info.name ?? "External"))"
                        volIcon = "externaldrive"
                    case .network:
                        volLabel = "Network Share (\(info.name ?? "SMB/NFS"))"
                        volIcon = "server.rack"
                    case .unknown:
                        volLabel = info.name ?? "External Volume"
                        volIcon = "externaldrive.badge.questionmark"
                    }
                }
                let total = urls.reduce(Int64(0)) { $0 + (DocumentLinkResolver.fileSize(at: $1) ?? 0) }
                let sizeStr = total > 0 ? ByteCountFormatter.string(fromByteCount: total, countStyle: .file) : nil
                return (hasDir, volLabel, volIcon, sizeStr)
            }.value
            guard !Task.isCancelled else { return }
            isSingleImage = singleImg
            containsDirectory = stats.0
            primaryVolumeLabel = stats.1
            volumeIcon = stats.2
            totalSizeText = stats.3
        }
    }

    private func optionButton(title: String, subtitle: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 24, height: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
