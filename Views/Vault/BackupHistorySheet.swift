import SwiftUI
import UniformTypeIdentifiers

/// 本地仓库备份历史管理、完整性校验与安全恢复面板（macOS / iOS 双端通用）
struct BackupHistorySheet: View {
    let account: Account
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var snapshots: [BackupSnapshotSummary] = []
    @State private var statusMessage: String?
    @State private var errorMessage: String?
    @State private var isWorking: Bool = false

    @State private var pendingRestoreData: Data?
    @State private var pendingRestoreHeader: BackupHeader?
    @State private var pendingRestoreTitle: String = ""
    @State private var restorePasswordInput: String = ""
    @State private var restoreReplaceExisting: Bool = true
    @State private var showRestoreConfirmation: Bool = false

    @State private var snapshotPendingDeletion: BackupSnapshotSummary?
    @State private var showExternalFileImporter: Bool = false

    private static let byteFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()

    var body: some View {
        NavigationStack {
            List {
                if let statusMessage {
                    Section {
                        Label(statusMessage, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(LiquidGlassTheme.typography.footnote)
                    }
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(LiquidGlassTheme.colors.error)
                            .font(LiquidGlassTheme.typography.footnote)
                    }
                }

                Section {
                    if snapshots.isEmpty {
                        ContentUnavailableView(
                            String(localized: "No Backup Snapshots Yet", comment: "Empty state in backup history"),
                            systemImage: "externaldrive.badge.timemachine",
                            description: Text(
                                String(
                                    localized: "Create a backup now or import an external .essaysbackup file to restore.",
                                    comment: "Empty state description in backup history"
                                )
                            )
                        )
                    } else {
                        ForEach(snapshots) { snapshot in
                            snapshotRow(snapshot)
                        }
                    }
                } header: {
                    Text(String(localized: "Backup Snapshots", comment: "Header for backup snapshot list"))
                } footer: {
                    Text(
                        String(
                            localized: "Before every restore, Essays automatically creates a Pre-Restore safety snapshot so you can roll back if needed.",
                            comment: "Footer explaining pre-restore safety snapshots"
                        )
                    )
                }
            }
            .navigationTitle(String(localized: "Backup History & Restore", comment: "Title for backup history sheet"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Done", comment: "Close backup history button")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 8) {
                        Button {
                            showExternalFileImporter = true
                        } label: {
                            Label(
                                String(localized: "Restore File…", comment: "Button to restore from an external backup file"),
                                systemImage: "square.and.arrow.down"
                            )
                        }
                        .disabled(isWorking)

                        Button {
                            createManualBackupNow()
                        } label: {
                            Label(
                                String(localized: "Back Up Now", comment: "Button to create immediate backup"),
                                systemImage: "plus.circle"
                            )
                        }
                        .disabled(isWorking)
                    }
                }
            }
            .onAppear {
                reloadSnapshots()
            }
            .fileImporter(
                isPresented: $showExternalFileImporter,
                allowedContentTypes: [.essaysBackup, .json],
                allowsMultipleSelection: false
            ) { result in
                handleExternalBackupSelection(result)
            }
            .sheet(isPresented: $showRestoreConfirmation) {
                restorePromptSheet
            }
            .confirmationDialog(
                String(localized: "Delete Backup Snapshot?", comment: "Confirmation title for deleting backup"),
                isPresented: Binding(
                    get: { snapshotPendingDeletion != nil },
                    set: { if !$0 { snapshotPendingDeletion = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = snapshotPendingDeletion {
                    Button(String(localized: "Delete", comment: "Confirm delete button"), role: .destructive) {
                        deleteSnapshot(target)
                        snapshotPendingDeletion = nil
                    }
                }
                Button(String(localized: "Cancel", comment: "Cancel button"), role: .cancel) {
                    snapshotPendingDeletion = nil
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 420)
        #endif
    }

    private func snapshotRow(_ snapshot: BackupSnapshotSummary) -> some View {
        HStack(spacing: 12) {
            Image(systemName: snapshot.header?.isEncrypted == true ? "lock.doc.fill" : "doc.zipper")
                .font(.title3)
                .foregroundStyle(snapshot.isPreRestore ? .orange : Color.accentColor)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(snapshot.header?.createdAt.formatted(date: .abbreviated, time: .shortened) ?? snapshot.filename)
                        .font(LiquidGlassTheme.typography.body.weight(.medium))

                    if snapshot.isPreRestore {
                        badge(String(localized: "Pre-Restore", comment: "Pre-restore backup badge"), color: .orange)
                    } else if snapshot.isAutomatic {
                        badge(String(localized: "Auto", comment: "Automatic backup badge"), color: .blue)
                    } else {
                        badge(String(localized: "Manual", comment: "Manual backup badge"), color: .secondary)
                    }

                    if snapshot.header?.isEncrypted == true {
                        badge(String(localized: "Encrypted", comment: "Encrypted backup badge"), color: .green)
                    }
                }

                if let header = snapshot.header {
                    Text(
                        String(
                            format: String(
                                localized: "%lld memos · %lld attachments · %@",
                                comment: "Backup snapshot stats line"
                            ),
                            Int64(header.memoCount),
                            Int64(header.attachmentCount),
                            Self.byteFormatter.string(fromByteCount: snapshot.fileSize)
                        )
                    )
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                } else {
                    Text(Self.byteFormatter.string(fromByteCount: snapshot.fileSize))
                        .font(LiquidGlassTheme.typography.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Button(String(localized: "Verify", comment: "Verify backup integrity button")) {
                verifySnapshot(snapshot)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(isWorking)

            Button(String(localized: "Restore", comment: "Restore backup button")) {
                prepareRestore(from: snapshot)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(isWorking)

            Button(role: .destructive) {
                snapshotPendingDeletion = snapshot
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.red)
            .disabled(isWorking)
            .accessibilityLabel(String(localized: "Delete Backup", comment: "Accessibility label for deleting a backup"))
        }
        .padding(.vertical, 4)
    }

    private func badge(_ title: String, color: Color) -> some View {
        Text(title)
            .font(LiquidGlassTheme.typography.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.14)))
    }

    private var restorePromptSheet: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(String(localized: "Source", comment: "Backup restore source label"), value: pendingRestoreTitle)
                    if let header = pendingRestoreHeader {
                        LabeledContent(
                            String(localized: "Created", comment: "Backup creation time label"),
                            value: header.createdAt.formatted(date: .abbreviated, time: .shortened)
                        )
                        LabeledContent(
                            String(localized: "Contents", comment: "Backup contents summary label"),
                            value: String(
                                format: String(localized: "%lld memos, %lld attachments", comment: "Backup contents count"),
                                Int64(header.memoCount),
                                Int64(header.attachmentCount)
                            )
                        )
                    }
                }

                Section {
                    Picker(String(localized: "Restore Mode", comment: "Picker for backup restore mode"), selection: $restoreReplaceExisting) {
                        Text(String(localized: "Replace Current Vault", comment: "Replace entire vault on restore")).tag(true)
                        Text(String(localized: "Merge with Current Vault", comment: "Merge backup into current vault")).tag(false)
                    }

                    if pendingRestoreHeader?.isEncrypted == true {
                        SecureField(
                            String(localized: "Backup Password or Recovery Key (leave blank to try current vault key)", comment: "Password field for encrypted backup restore"),
                            text: $restorePasswordInput
                        )
                    }
                } footer: {
                    Text(
                        String(
                            localized: "A Pre-Restore safety snapshot of your current vault will be saved automatically before restoring.",
                            comment: "Safety note in restore confirmation sheet"
                        )
                    )
                }
            }
            .formStyle(.grouped)
            .navigationTitle(String(localized: "Confirm Restore", comment: "Title for restore confirmation sheet"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String(localized: "Cancel", comment: "Cancel button")) {
                        showRestoreConfirmation = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Restore Now", comment: "Confirm restore button")) {
                        executePendingRestore()
                    }
                    .disabled(isWorking)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 300)
        #endif
    }

    private func reloadSnapshots() {
        snapshots = LocalBackupService.shared.listSnapshots(for: account)
    }

    private func createManualBackupNow() {
        isWorking = true
        errorMessage = nil
        statusMessage = nil
        do {
            let created = try LocalBackupService.shared.performBackupToConfiguredFolder(
                for: account,
                isAutomatic: false
            )
            reloadSnapshots()
            statusMessage = String(
                format: String(localized: "Backup created: %@", comment: "Status after manual backup created"),
                created.filename
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isWorking = false
    }

    private func verifySnapshot(_ snapshot: BackupSnapshotSummary) {
        isWorking = true
        errorMessage = nil
        statusMessage = nil
        let (_, stopAccessing) = LocalBackupService.shared.resolveBackupDirectory(for: account)
        defer {
            stopAccessing()
            isWorking = false
        }
        do {
            let data = try ShardedVaultStore.coordinatedRead(at: snapshot.fileURL)
            let verified = try LocalBackupService.verifyBackup(
                data: data,
                sessionDEK: VaultSessionManager.shared.currentDEK
            )
            statusMessage = String(
                format: String(localized: "Integrity verified (%lld memos, SHA-256 OK).", comment: "Status when backup verification passes"),
                Int64(verified.memoCount)
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func prepareRestore(from snapshot: BackupSnapshotSummary) {
        errorMessage = nil
        statusMessage = nil
        let (_, stopAccessing) = LocalBackupService.shared.resolveBackupDirectory(for: account)
        defer { stopAccessing() }
        do {
            let data = try ShardedVaultStore.coordinatedRead(at: snapshot.fileURL)
            let header = try LocalBackupService.inspectBackup(data: data)
            pendingRestoreData = data
            pendingRestoreHeader = header
            pendingRestoreTitle = snapshot.filename
            restorePasswordInput = ""
            restoreReplaceExisting = true
            showRestoreConfirmation = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func handleExternalBackupSelection(_ result: Result<[URL], Error>) {
        errorMessage = nil
        statusMessage = nil
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                if url.pathExtension.lowercased() == DataTransferService.archiveFileExtension {
                    let count = try DataTransferService.importArchive(
                        from: data,
                        intoAccountID: appState.activeAccountID,
                        replaceExisting: false
                    )
                    appState.loadLocalCachedMemos()
                    statusMessage = String(
                        format: String(localized: "Imported legacy JSON archive: %lld memos.", comment: "Status after importing legacy JSON backup"),
                        Int64(count)
                    )
                } else {
                    let header = try LocalBackupService.inspectBackup(data: data)
                    pendingRestoreData = data
                    pendingRestoreHeader = header
                    pendingRestoreTitle = url.lastPathComponent
                    restorePasswordInput = ""
                    restoreReplaceExisting = true
                    showRestoreConfirmation = true
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func executePendingRestore() {
        guard let data = pendingRestoreData else { return }
        isWorking = true
        errorMessage = nil
        statusMessage = nil

        let secret = restorePasswordInput.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result: BackupRestoreResult
            if secret.isEmpty {
                result = try LocalBackupService.shared.restoreBackup(
                    from: data,
                    into: account,
                    replaceExisting: restoreReplaceExisting
                )
            } else {
                // 先尝试作密码，失败再尝试作恢复密钥
                do {
                    result = try LocalBackupService.shared.restoreBackup(
                        from: data,
                        into: account,
                        password: secret,
                        replaceExisting: restoreReplaceExisting
                    )
                } catch {
                    result = try LocalBackupService.shared.restoreBackup(
                        from: data,
                        into: account,
                        recoveryKey: secret,
                        replaceExisting: restoreReplaceExisting
                    )
                }
            }
            appState.loadLocalCachedMemos()
            reloadSnapshots()
            showRestoreConfirmation = false
            pendingRestoreData = nil
            statusMessage = String(
                format: String(localized: "Restored %lld memos (%lld attachments). A Pre-Restore safety snapshot was saved.", comment: "Status after successful restore"),
                Int64(result.restoredMemoCount),
                Int64(result.restoredBlobCount)
            )
        } catch {
            showRestoreConfirmation = false
            errorMessage = error.localizedDescription
        }
        isWorking = false
    }

    private func deleteSnapshot(_ snapshot: BackupSnapshotSummary) {
        errorMessage = nil
        do {
            try LocalBackupService.shared.deleteSnapshot(snapshot, for: account)
            reloadSnapshots()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
