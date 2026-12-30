import SwiftUI
import AppKit
import PilotMapCore

// MARK: - 10.1 & 10.7 Dropbox Sync & Automatic Snapshot Backups Sheet

struct DropboxSyncSheet: View {
    @Bindable var library: LibraryManager
    @Environment(\.dismiss) private var dismiss

    @State private var sync = DropboxSyncEngine.shared
    @State private var appKeyDraft: String = DropboxSyncAuth.shared.appKey
    @State private var isConnecting = false
    @State private var showCodePaste = false
    @State private var pastedCode = ""
    @State private var actionMessage: String?
    @State private var actionIsError = false
    @State private var backups: [MapPackageStore.MapSnapshotBackup] = []
    @State private var confirmRestoreBackup: MapPackageStore.MapSnapshotBackup?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Image(systemName: syncIconName)
                    .font(.title2)
                    .foregroundStyle(syncIconColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Dropbox Sync & Snapshot Backups")
                        .font(.headline)
                    Text(sync.isConnected ? (sync.accountEmail ?? "Connected to Dropbox") : "Sync maps, files, and embedded emails between your Macs and iPhone")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(PilotMapLog.exportDiagnostics(), forType: .string)
                    actionMessage = "Copied diagnostic log to clipboard."
                    actionIsError = false
                } label: {
                    Label("Copy Diagnostics", systemImage: "doc.on.clipboard")
                }
                .controlSize(.small)
                .help("Copy recent diagnostic log entries for troubleshooting")
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    connectionSection
                    if sync.isConnected {
                        statusSection
                        devicesSection
                    }
                    if let msg = actionMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(actionIsError ? Color.red : Color.green)
                    }
                    Divider()
                    backupsSection
                }
                .padding(16)
            }
        }
        .frame(minWidth: 500, idealWidth: 580, minHeight: 520, idealHeight: 620)
        .onAppear {
            appKeyDraft = DropboxSyncAuth.shared.appKey
            refreshBackups()
        }
        .alert("Restore Snapshot Backup?", isPresented: Binding(
            get: { confirmRestoreBackup != nil },
            set: { if !$0 { confirmRestoreBackup = nil } }
        )) {
            Button("Cancel", role: .cancel) { confirmRestoreBackup = nil }
            Button("Restore") {
                if let backup = confirmRestoreBackup {
                    restoreBackup(backup)
                }
                confirmRestoreBackup = nil
            }
        } message: {
            Text("PilotMap will automatically save a safety backup of your current map before restoring this snapshot.")
        }
    }

    private var syncIconName: String {
        if sync.isSyncing { return "arrow.triangle.2.circlepath.circle.fill" }
        if sync.lastError != nil { return "exclamationmark.icloud.fill" }
        if sync.isConnected && sync.isEnabled { return "checkmark.icloud.fill" }
        return "icloud"
    }

    private var syncIconColor: Color {
        if sync.lastError != nil { return .orange }
        if sync.isConnected && sync.isEnabled { return .blue }
        return .secondary
    }

    // MARK: - Connection Section

    private var connectionSection: some View {
        GroupBox("Dropbox Account") {
            VStack(alignment: .leading, spacing: 10) {
                if sync.isConnected {
                    HStack {
                        Label(sync.accountEmail.map { "Connected to \($0)" } ?? "Connected", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Spacer()
                        Toggle("Auto-Sync", isOn: $sync.isEnabled)
                            .controlSize(.small)
                        Button("Disconnect") {
                            sync.disconnect()
                            actionMessage = "Disconnected. Your local maps and Dropbox copies were kept untouched."
                            actionIsError = false
                        }
                        .controlSize(.small)
                    }
                    Text("Files are stored inside Dropbox → Apps → your app's folder. Unchanged attachments and emails are skipped automatically, and conflicting edits are saved as separate copies so nothing is ever lost.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Use the free Dropbox App Console to create an App Folder key (the same way PilotMail does). Add redirect URI pilotmap-dropbox://auth and enable files.metadata.read, files.content.read, and files.content.write.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("Dropbox app key", text: $appKeyDraft)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: appKeyDraft) { _, newValue in
                            DropboxSyncAuth.shared.appKey = newValue
                        }

                    HStack {
                        Link("Open Dropbox App Console", destination: URL(string: "https://www.dropbox.com/developers/apps")!)
                            .font(.caption)
                        Spacer()
                        Button {
                            connectDropbox()
                        } label: {
                            if isConnecting {
                                ProgressView().controlSize(.small)
                            } else {
                                Text("Connect Dropbox…")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(isConnecting || appKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    DisclosureGroup("Connect with a code instead", isExpanded: $showCodePaste) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("If Dropbox doesn't return straight to PilotMap, click Get a Code, allow access in your browser, paste the code here, and click Finish.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            HStack {
                                Button("Get a Code") {
                                    do {
                                        DropboxSyncAuth.shared.appKey = appKeyDraft
                                        _ = try DropboxSyncAuth.shared.startCodePasteFlow()
                                        actionMessage = nil
                                    } catch {
                                        actionMessage = error.localizedDescription
                                        actionIsError = true
                                    }
                                }
                                .controlSize(.small)
                                .disabled(appKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                TextField("Paste authorization code", text: $pastedCode)
                                    .textFieldStyle(.roundedBorder)
                                    .controlSize(.small)

                                Button("Finish") {
                                    finishCodePaste()
                                }
                                .controlSize(.small)
                                .disabled(isConnecting || pastedCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .font(.caption)
                }
            }
            .padding(6)
        }
    }

    // MARK: - Live Status

    private var statusSection: some View {
        GroupBox("Sync Status") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    if sync.isSyncing {
                        ProgressView().controlSize(.small)
                        Text("Syncing maps and files…")
                            .font(.callout)
                    } else if let err = sync.lastError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .lineLimit(3)
                    } else {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(sync.lastSummary)
                                .font(.callout.weight(.medium))
                            if let date = sync.lastSyncDate {
                                Text("Last synced \(date.formatted(date: .abbreviated, time: .shortened))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Spacer()
                    Button("Sync Now") {
                        Task {
                            await library.syncWithDropboxNow()
                            refreshBackups()
                        }
                    }
                    .controlSize(.small)
                    .disabled(sync.isSyncing)
                }

                Text("Syncs automatically every 2 minutes, 15 seconds after saving a map, and whenever you bring PilotMap to the front.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if !sync.recentEvents.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recent Activity")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(sync.recentEvents.prefix(5)) { event in
                            HStack(spacing: 6) {
                                Image(systemName: event.isWarning ? "exclamationmark.triangle.fill" : "circle.fill")
                                    .font(.system(size: event.isWarning ? 9 : 5))
                                    .foregroundStyle(event.isWarning ? Color.orange : Color.secondary)
                                Text(event.message)
                                    .font(.caption2)
                                    .foregroundStyle(event.isWarning ? .primary : .secondary)
                                    .lineLimit(2)
                                Spacer()
                                Text(event.timestamp.formatted(date: .omitted, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - Devices

    private var devicesSection: some View {
        GroupBox("Connected Devices") {
            VStack(alignment: .leading, spacing: 6) {
                if sync.connectedDevices.isEmpty {
                    Text("This Mac (\(DropboxSyncEngine.deviceName)) is ready. Sign in with the same Dropbox app key on your other Macs or iPhone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sync.connectedDevices) { dev in
                        HStack(spacing: 8) {
                            Image(systemName: dev.platform == "iOS" ? "iphone" : "laptopcomputer")
                                .foregroundStyle(dev.id == DropboxSyncEngine.deviceID ? Color.accentColor : Color.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Text(dev.name)
                                        .font(.caption.weight(.medium))
                                    if dev.id == DropboxSyncEngine.deviceID {
                                        Text("(This device)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text("\(dev.platform) · Last seen \(dev.lastSeenAt.formatted(.relative(presentation: .named)))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - Automatic Snapshot Backups (10.7)

    private var backupsSection: some View {
        GroupBox("Snapshot Backups — \(library.document.map.title)") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("PilotMap keeps automatic snapshot backups before sync updates and conflicts inside this map's backups/ folder (up to 20 kept).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        saveManualSnapshot()
                    } label: {
                        Label("Save Snapshot Now", systemImage: "clock.badge.checkmark")
                    }
                    .controlSize(.small)
                    .disabled(library.activeURL == nil)
                }

                if backups.isEmpty {
                    Text("No snapshot backups yet for this map. Click Save Snapshot Now to create one.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.vertical, 6)
                } else {
                    ForEach(backups) { backup in
                        HStack(spacing: 8) {
                            Image(systemName: "clock.arrow.circlepath")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(backup.createdAt.formatted(date: .abbreviated, time: .standard))
                                    .font(.caption.weight(.medium))
                                Text("\(formattedReason(backup.reason)) · \(ByteCountFormatter.string(fromByteCount: Int64(backup.byteCount), countStyle: .file))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Restore") {
                                confirmRestoreBackup = backup
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .padding(6)
        }
    }

    // MARK: - Actions

    private func formattedReason(_ reason: String) -> String {
        switch reason {
        case "manual": return "Manual snapshot"
        case "pre-sync": return "Saved before sync"
        case "pre-conflict": return "Saved before conflict merge"
        case "before-restore": return "Saved before restore"
        default: return reason.replacingOccurrences(of: "-", with: " ").capitalized
        }
    }

    private func refreshBackups() {
        guard let url = library.activeURL else { backups = []; return }
        backups = MapPackageStore.listSnapshotBackups(in: url)
    }

    private func saveManualSnapshot() {
        guard let url = library.activeURL else { return }
        library.document.flushSaveNow()
        do {
            _ = try MapPackageStore.createSnapshotBackup(of: url, reason: "manual")
            refreshBackups()
            actionMessage = "Saved a snapshot backup of “\(library.document.map.title)”."
            actionIsError = false
        } catch {
            actionMessage = error.localizedDescription
            actionIsError = true
        }
    }

    private func restoreBackup(_ backup: MapPackageStore.MapSnapshotBackup) {
        guard let url = library.activeURL else { return }
        do {
            let restored = try MapPackageStore.restoreSnapshotBackup(backup, into: url)
            library.document.load(map: restored, from: url)
            library.refresh()
            refreshBackups()
            actionMessage = "Restored snapshot from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))."
            actionIsError = false
        } catch {
            actionMessage = error.localizedDescription
            actionIsError = true
        }
    }

    private func connectDropbox() {
        isConnecting = true
        actionMessage = nil
        DropboxSyncAuth.shared.appKey = appKeyDraft
        Task {
            defer { isConnecting = false }
            do {
                try await sync.connect()
                refreshBackups()
                actionMessage = "Connected to Dropbox!"
                actionIsError = false
            } catch DropboxSyncError.cancelled {
                // Silent on user cancel
            } catch {
                actionMessage = error.localizedDescription
                actionIsError = true
            }
        }
    }

    private func finishCodePaste() {
        isConnecting = true
        actionMessage = nil
        DropboxSyncAuth.shared.appKey = appKeyDraft
        let code = pastedCode
        Task {
            defer { isConnecting = false }
            do {
                try await sync.finishCodePasteFlow(code)
                pastedCode = ""
                refreshBackups()
                actionMessage = "Connected to Dropbox!"
                actionIsError = false
            } catch {
                actionMessage = error.localizedDescription
                actionIsError = true
            }
        }
    }
}
