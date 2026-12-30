import SwiftUI
import PilotMapCore

struct MobileSyncSheet: View {
    @Bindable var store: MobileLibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var sync = DropboxSyncEngine.shared
    @State private var appKeyDraft: String = DropboxSyncAuth.shared.appKey
    @State private var isConnecting = false
    @State private var pastedCode = ""
    @State private var showCodePaste = false
    @State private var message: String?
    @State private var isError = false
    @State private var backups: [MapPackageStore.MapSnapshotBackup] = []
    @State private var confirmRestoreBackup: MapPackageStore.MapSnapshotBackup?

    var body: some View {
        NavigationStack {
            Form {
                Section("Dropbox Sync") {
                    if sync.isConnected {
                        HStack {
                            Label(sync.accountEmail ?? "Connected", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Spacer()
                            Button("Disconnect", role: .destructive) {
                                sync.disconnect()
                            }
                        }
                        Toggle("Auto-Sync", isOn: $sync.isEnabled)
                        HStack {
                            if sync.isSyncing {
                                ProgressView()
                                Text("Syncing…")
                            } else if let err = sync.lastError {
                                Label(err, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            } else {
                                VStack(alignment: .leading) {
                                    Text(sync.lastSummary)
                                    if let date = sync.lastSyncDate {
                                        Text(date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                            Button("Sync Now") {
                                Task {
                                    await store.syncNow()
                                    refreshBackups()
                                }
                            }
                            .disabled(sync.isSyncing)
                        }
                    } else {
                        Text("Use the same Dropbox App Key as PilotMap on your Mac. Redirect URI: pilotmap-dropbox://auth")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Dropbox app key", text: $appKeyDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: appKeyDraft) { _, newValue in
                                DropboxSyncAuth.shared.appKey = newValue
                            }
                        Button {
                            connectDropbox()
                        } label: {
                            if isConnecting {
                                ProgressView()
                            } else {
                                Text("Connect Dropbox…")
                            }
                        }
                        .disabled(isConnecting || appKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        DisclosureGroup("Connect with a code instead", isExpanded: $showCodePaste) {
                            Button("Get a Code") {
                                do {
                                    DropboxSyncAuth.shared.appKey = appKeyDraft
                                    _ = try DropboxSyncAuth.shared.startCodePasteFlow()
                                } catch {
                                    message = error.localizedDescription
                                    isError = true
                                }
                            }
                            .disabled(appKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            TextField("Paste code", text: $pastedCode)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Finish") {
                                finishCodePaste()
                            }
                            .disabled(isConnecting || pastedCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }

                if let message {
                    Section {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(isError ? .red : .green)
                    }
                }

                if !sync.connectedDevices.isEmpty {
                    Section("Connected Devices") {
                        ForEach(sync.connectedDevices) { dev in
                            HStack {
                                Image(systemName: dev.platform == "iOS" ? "iphone" : "laptopcomputer")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading) {
                                    Text(dev.name)
                                    Text("\(dev.platform) · \(dev.lastSeenAt.formatted(.relative(presentation: .named)))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if let activeMap = store.activeMap, let activeURL = store.activeURL {
                    Section("Snapshot Backups — \(activeMap.title)") {
                        Button {
                            do {
                                store.saveActiveMap()
                                _ = try MapPackageStore.createSnapshotBackup(of: activeURL, reason: "manual")
                                refreshBackups()
                                message = "Saved snapshot backup."
                                isError = false
                            } catch {
                                message = error.localizedDescription
                                isError = true
                            }
                        } label: {
                            Label("Save Snapshot Now", systemImage: "clock.badge.checkmark")
                        }

                        if backups.isEmpty {
                            Text("No snapshot backups yet for this map.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(backups) { backup in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(backup.createdAt.formatted(date: .abbreviated, time: .shortened))
                                            .font(.subheadline)
                                        Text("\(backup.reason) · \(ByteCountFormatter.string(fromByteCount: Int64(backup.byteCount), countStyle: .file))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Restore") {
                                        confirmRestoreBackup = backup
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }

                Section("Troubleshooting") {
                    Button {
                        UIPasteboard.general.string = PilotMapLog.exportDiagnostics()
                        message = "Copied diagnostic log to clipboard."
                        isError = false
                    } label: {
                        Label("Copy Diagnostics", systemImage: "doc.on.clipboard")
                    }
                }
            }
            .navigationTitle("Sync & Backups")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Restore Snapshot Backup?", isPresented: Binding(
                get: { confirmRestoreBackup != nil },
                set: { if !$0 { confirmRestoreBackup = nil } }
            )) {
                Button("Cancel", role: .cancel) { confirmRestoreBackup = nil }
                Button("Restore") {
                    if let backup = confirmRestoreBackup {
                        store.restoreBackup(backup)
                        refreshBackups()
                    }
                    confirmRestoreBackup = nil
                }
            } message: {
                Text("PilotMap will automatically save a safety backup of your current map before restoring this snapshot.")
            }
            .onAppear {
                appKeyDraft = DropboxSyncAuth.shared.appKey
                refreshBackups()
            }
        }
    }

    private func refreshBackups() {
        guard let url = store.activeURL else { backups = []; return }
        backups = MapPackageStore.listSnapshotBackups(in: url)
    }

    private func connectDropbox() {
        isConnecting = true
        message = nil
        DropboxSyncAuth.shared.appKey = appKeyDraft
        Task {
            defer { isConnecting = false }
            do {
                try await sync.connect()
                refreshBackups()
                message = "Connected to Dropbox!"
                isError = false
            } catch DropboxSyncError.cancelled {
                // ignore
            } catch {
                message = error.localizedDescription
                isError = true
            }
        }
    }

    private func finishCodePaste() {
        isConnecting = true
        message = nil
        DropboxSyncAuth.shared.appKey = appKeyDraft
        let code = pastedCode
        Task {
            defer { isConnecting = false }
            do {
                try await sync.finishCodePasteFlow(code)
                pastedCode = ""
                refreshBackups()
                message = "Connected to Dropbox!"
                isError = false
            } catch {
                message = error.localizedDescription
                isError = true
            }
        }
    }
}
