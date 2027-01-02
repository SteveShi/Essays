import CryptoKit
import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let essaysBackup = UTType(exportedAs: "com.essays.app.backup", conformingTo: .data)
}

// MARK: - Backup Models

struct BackupHeader: Codable, Equatable, Sendable {
    let formatVersion: Int
    let createdAt: Date
    let appVersion: String
    let vaultID: UUID
    let vaultName: String
    let memoCount: Int
    let attachmentCount: Int
    let isEncrypted: Bool
    let kdfIterations: Int
    let passwordSlot: WrappedKeySlot?
    let recoverySlot: WrappedKeySlot?
    let payloadSHA256: String
}

private struct BackupPayloadManifest: Codable, Sendable {
    let shards: [VaultMemoShard]
    let tombstones: [VaultTombstone]
    let blobHashesInOrder: [String]
    let blobSizesInOrder: [Int]
}

struct BackupSnapshotSummary: Identifiable, Equatable, Sendable {
    let id: String
    let fileURL: URL
    let filename: String
    let fileSize: Int64
    let isAutomatic: Bool
    let isPreRestore: Bool
    let header: BackupHeader?
}

struct BackupRestoreResult: Sendable {
    let restoredMemoCount: Int
    let restoredBlobCount: Int
    let preRestoreSnapshotURL: URL?
}

enum BackupAutoFrequency: String, CaseIterable, Identifiable, Codable, Sendable {
    case off
    case onChange
    case daily
    case weekly

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .off:
            return String(localized: "Off", comment: "Auto-backup frequency: off")
        case .onChange:
            return String(localized: "After Changes", comment: "Auto-backup frequency: debounced after edits")
        case .daily:
            return String(localized: "Daily", comment: "Auto-backup frequency: daily")
        case .weekly:
            return String(localized: "Weekly", comment: "Auto-backup frequency: weekly")
        }
    }
}

enum LocalBackupError: Error, LocalizedError, Sendable {
    case invalidBackupFormat
    case unsupportedVersion
    case passwordRequired
    case integrityCheckFailed
    case vaultLockedWithoutKey
    case backupDirectoryUnavailable(String)

    var errorDescription: String? {
        switch self {
        case .invalidBackupFormat:
            return String(localized: "This file is not a valid Essays backup archive.", comment: "Backup error: invalid format")
        case .unsupportedVersion:
            return String(localized: "This backup was created by a newer version of Essays.", comment: "Backup error: unsupported version")
        case .passwordRequired:
            return String(localized: "This backup is encrypted. Enter its password or recovery key to continue.", comment: "Backup error: password required")
        case .integrityCheckFailed:
            return String(localized: "Backup integrity verification failed. The file may be corrupted.", comment: "Backup error: SHA-256 mismatch")
        case .vaultLockedWithoutKey:
            return String(localized: "Unlock this local vault before creating a backup.", comment: "Backup error: vault locked")
        case .backupDirectoryUnavailable(let path):
            return String(
                format: String(localized: "Backup folder is unavailable: %@", comment: "Backup error: target folder unreachable"),
                path
            )
        }
    }
}

// MARK: - Local Backup Service

@MainActor
final class LocalBackupService {
    static let shared = LocalBackupService()

    nonisolated static let fileExtension = "essaysbackup"
    nonisolated static let magic = Data([0x45, 0x53, 0x42, 0x31]) // "ESB1"
    static let autoBackupPrefix = "Essays-AutoBackup-"
    static let manualBackupPrefix = "Essays-Backup-"
    static let preRestorePrefix = "Essays-PreRestore-"
    static let maxPreRestoreSnapshots = 3
    static let retentionOptions = [5, 10, 20, 30]

    private static let autoFrequencyPrefix = "Essays.backup.autoFrequency."
    private static let retentionPrefix = "Essays.backup.retentionCount."

    private var debouncedAutoBackupTasks: [UUID: Task<Void, Never>] = [:]

    private init() {}

    // MARK: Preferences per Local Vault

    func autoBackupFrequency(for accountID: UUID) -> BackupAutoFrequency {
        guard let raw = UserDefaults.standard.string(forKey: Self.autoFrequencyPrefix + accountID.uuidString),
              let freq = BackupAutoFrequency(rawValue: raw) else {
            return .daily
        }
        return freq
    }

    func setAutoBackupFrequency(_ frequency: BackupAutoFrequency, for accountID: UUID) {
        UserDefaults.standard.set(frequency.rawValue, forKey: Self.autoFrequencyPrefix + accountID.uuidString)
    }

    func retentionCount(for accountID: UUID) -> Int {
        let stored = UserDefaults.standard.integer(forKey: Self.retentionPrefix + accountID.uuidString)
        return stored > 0 ? stored : 10
    }

    func setRetentionCount(_ count: Int, for accountID: UUID) {
        UserDefaults.standard.set(max(1, count), forKey: Self.retentionPrefix + accountID.uuidString)
    }

    // MARK: Default & Custom Directories

    static func defaultBackupDirectoryURL(for accountID: UUID) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport
            .appendingPathComponent("Essays", isDirectory: true)
            .appendingPathComponent("Backups", isDirectory: true)
            .appendingPathComponent(accountID.uuidString, isDirectory: true)
    }

    static func preRestoreDirectoryURL(for accountID: UUID) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport
            .appendingPathComponent("Essays", isDirectory: true)
            .appendingPathComponent("PreRestoreSnapshots", isDirectory: true)
            .appendingPathComponent(accountID.uuidString, isDirectory: true)
    }

    func resolveBackupDirectory(for account: Account) -> (url: URL, stopAccessing: () -> Void) {
        if let bookmark = account.backupDirectoryBookmark,
           let resolved = VaultSessionManager.resolveFolderBookmark(bookmark) {
            let accessed = resolved.url.startAccessingSecurityScopedResource()
            return (resolved.url, {
                if accessed { resolved.url.stopAccessingSecurityScopedResource() }
            })
        }
        if let path = account.backupDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty {
            return (URL(fileURLWithPath: path, isDirectory: true), {})
        }
        return (Self.defaultBackupDirectoryURL(for: account.id), {})
    }

    // MARK: Pack / Inspect / Verify

    /// 生成版本化压缩备份数据（`.essaysbackup`）。
    /// - 加密仓库默认复用仓库 `DEK` 并在头中携带 `vault.meta` 的主密码与恢复密钥槽，支持无人值守自动备份且异机仅凭主密码或恢复密钥可还原。
    /// - 若显式传入 `customPassword`，则以该独立密码派生密钥包裹新 DEK。
    func buildBackupArchive(
        for account: Account,
        vaultDirectory: URL,
        vaultMeta: VaultMeta,
        sessionDEK: SymmetricKey?,
        customPassword: String? = nil
    ) throws -> (data: Data, header: BackupHeader) {
        if vaultMeta.isEncrypted && sessionDEK == nil {
            throw LocalBackupError.vaultLockedWithoutKey
        }

        let loaded = try ShardedVaultStore.loadAll(in: vaultDirectory, key: sessionDEK)
        var referencedHashes = Set<String>()
        var attachmentCount = 0
        for shard in loaded.shards {
            attachmentCount += shard.attachments.count
            for attr in shard.attachments {
                if let hash = attr.blobHash, !hash.isEmpty {
                    referencedHashes.insert(hash.lowercased())
                }
            }
        }

        let sortedHashes = referencedHashes.sorted()
        var blobDatas: [Data] = []
        var blobSizes: [Int] = []
        for hash in sortedHashes {
            let raw = try ShardedVaultStore.readBlob(sha256: hash, in: vaultDirectory, key: sessionDEK)
            blobDatas.append(raw)
            blobSizes.append(raw.count)
        }

        let manifest = BackupPayloadManifest(
            shards: loaded.shards,
            tombstones: loaded.tombstones,
            blobHashesInOrder: sortedHashes,
            blobSizesInOrder: blobSizes
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let manifestJSON = try encoder.encode(manifest)

        // 拼接无 Base64 膨胀的二进制 payload: 4B manifestLen + manifestJSON + raw blobs
        var rawPayload = Data()
        var manifestLenBE = UInt32(manifestJSON.count).bigEndian
        rawPayload.append(contentsOf: withUnsafeBytes(of: &manifestLenBE) { Data($0) })
        rawPayload.append(manifestJSON)
        for blob in blobDatas {
            rawPayload.append(blob)
        }

        let payloadSHA256 = VaultCrypto.sha256Hex(rawPayload)
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"

        var encryptionKey: SymmetricKey? = nil
        var passwordSlot: WrappedKeySlot? = nil
        var recoverySlot: WrappedKeySlot? = nil
        var isEncrypted = false
        var kdfIterations = VaultCrypto.defaultKDFIterations

        if let customPassword, !customPassword.isEmpty {
            let backupDEK = VaultCrypto.generateDEK()
            encryptionKey = backupDEK
            passwordSlot = try VaultCrypto.wrapDEK(
                backupDEK,
                secret: customPassword,
                iterations: kdfIterations,
                slotLabel: "backup-password"
            )
            isEncrypted = true
        } else if vaultMeta.isEncrypted, let sessionDEK {
            encryptionKey = sessionDEK
            passwordSlot = vaultMeta.passwordSlot
            recoverySlot = vaultMeta.recoverySlot
            kdfIterations = vaultMeta.kdfIterations
            isEncrypted = true
        }

        let header = BackupHeader(
            formatVersion: 1,
            createdAt: Date(),
            appVersion: appVersion,
            vaultID: vaultMeta.vaultID,
            vaultName: account.displayName,
            memoCount: loaded.shards.count,
            attachmentCount: attachmentCount,
            isEncrypted: isEncrypted,
            kdfIterations: kdfIterations,
            passwordSlot: passwordSlot,
            recoverySlot: recoverySlot,
            payloadSHA256: payloadSHA256
        )

        let headerData = try encoder.encode(header)
        let sealedBody = try VaultCrypto.sealEnvelope(
            rawPayload,
            key: encryptionKey,
            keyVersion: 1,
            compress: true,
            aad: headerData
        )

        var archive = Data()
        archive.append(Self.magic)
        var headerLenBE = UInt32(headerData.count).bigEndian
        archive.append(contentsOf: withUnsafeBytes(of: &headerLenBE) { Data($0) })
        archive.append(headerData)
        archive.append(sealedBody)

        return (archive, header)
    }

    nonisolated static func inspectBackup(data: Data) throws -> BackupHeader {
        guard data.count >= 8 else { throw LocalBackupError.invalidBackupFormat }
        guard data.prefix(4) == magic else { throw LocalBackupError.invalidBackupFormat }

        let headerLen = data[4..<8].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let headerEnd = 8 + Int(headerLen)
        guard headerLen > 0, headerEnd <= data.count else {
            throw LocalBackupError.invalidBackupFormat
        }

        let headerData = data[8..<headerEnd]
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let header = try decoder.decode(BackupHeader.self, from: headerData)
        guard header.formatVersion <= 1 else {
            throw LocalBackupError.unsupportedVersion
        }
        return header
    }

    private nonisolated static func unpackBackup(
        data: Data,
        password: String?,
        recoveryKey: String?,
        sessionDEK: SymmetricKey?
    ) throws -> (header: BackupHeader, manifest: BackupPayloadManifest, blobs: [String: Data]) {
        guard data.count >= 8, data.prefix(4) == magic else {
            throw LocalBackupError.invalidBackupFormat
        }
        let headerLen = data[4..<8].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let headerEnd = 8 + Int(headerLen)
        guard headerLen > 0, headerEnd <= data.count else {
            throw LocalBackupError.invalidBackupFormat
        }
        let headerData = Data(data[8..<headerEnd])
        let bodyData = Data(data[headerEnd...])

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let header = try decoder.decode(BackupHeader.self, from: headerData)
        guard header.formatVersion <= 1 else {
            throw LocalBackupError.unsupportedVersion
        }

        let resolvedKey: SymmetricKey?
        if header.isEncrypted {
            if let sessionDEK,
               (try? VaultCrypto.openEnvelope(bodyData, key: sessionDEK, aad: headerData)) != nil {
                resolvedKey = sessionDEK
            } else if let password, !password.isEmpty, let slot = header.passwordSlot {
                // 兼容 vault 复用槽 ("password") 与自定义备份密码槽 ("backup-password")
                if let dek = try? VaultCrypto.unwrapDEK(
                    slot: slot,
                    secret: password,
                    iterations: header.kdfIterations,
                    slotLabel: "password"
                ) {
                    resolvedKey = dek
                } else {
                    resolvedKey = try VaultCrypto.unwrapDEK(
                        slot: slot,
                        secret: password,
                        iterations: header.kdfIterations,
                        slotLabel: "backup-password"
                    )
                }
            } else if let recoveryKey, !recoveryKey.isEmpty, let slot = header.recoverySlot {
                resolvedKey = try VaultCrypto.unwrapDEK(
                    slot: slot,
                    secret: VaultCrypto.normalizeRecoveryKey(recoveryKey),
                    iterations: header.kdfIterations,
                    slotLabel: "recovery"
                )
            } else {
                throw LocalBackupError.passwordRequired
            }
        } else {
            resolvedKey = nil
        }

        let rawPayload = try VaultCrypto.openEnvelope(bodyData, key: resolvedKey, aad: headerData)
        guard VaultCrypto.sha256Hex(rawPayload) == header.payloadSHA256 else {
            throw LocalBackupError.integrityCheckFailed
        }

        guard rawPayload.count >= 4 else { throw LocalBackupError.invalidBackupFormat }
        let manifestLen = rawPayload[0..<4].reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        let manifestEnd = 4 + Int(manifestLen)
        guard manifestEnd <= rawPayload.count else { throw LocalBackupError.invalidBackupFormat }

        let manifestData = rawPayload[4..<manifestEnd]
        let manifest = try decoder.decode(BackupPayloadManifest.self, from: manifestData)
        guard manifest.blobHashesInOrder.count == manifest.blobSizesInOrder.count else {
            throw LocalBackupError.invalidBackupFormat
        }

        var blobs: [String: Data] = [:]
        var cursor = manifestEnd
        for (hash, size) in zip(manifest.blobHashesInOrder, manifest.blobSizesInOrder) {
            guard size >= 0, cursor + size <= rawPayload.count else {
                throw LocalBackupError.invalidBackupFormat
            }
            let slice = Data(rawPayload[cursor..<(cursor + size)])
            blobs[hash.lowercased()] = slice
            cursor += size
        }

        return (header, manifest, blobs)
    }

    nonisolated static func verifyBackup(
        data: Data,
        password: String? = nil,
        recoveryKey: String? = nil,
        sessionDEK: SymmetricKey? = nil
    ) throws -> BackupHeader {
        let unpacked = try unpackBackup(
            data: data,
            password: password,
            recoveryKey: recoveryKey,
            sessionDEK: sessionDEK
        )
        return unpacked.header
    }

    // MARK: Write Backup to Folder + Rolling Retention

    @discardableResult
    func performBackupToConfiguredFolder(
        for account: Account,
        isAutomatic: Bool,
        customPassword: String? = nil
    ) throws -> BackupSnapshotSummary {
        guard let vaultURL = VaultSessionManager.shared.activeVaultURL,
              let meta = VaultSessionManager.shared.activeMeta,
              VaultSessionManager.shared.activeAccount?.id == account.id else {
            throw LocalBackupError.vaultLockedWithoutKey
        }

        LocalDatabase.shared.flushActiveLocalVaultToDisk()

        let built = try buildBackupArchive(
            for: account,
            vaultDirectory: vaultURL,
            vaultMeta: meta,
            sessionDEK: VaultSessionManager.shared.currentDEK,
            customPassword: customPassword
        )

        let (backupDir, stopAccessing) = resolveBackupDirectory(for: account)
        defer { stopAccessing() }

        do {
            try ShardedVaultStore.ensureRestrictedDirectory(at: backupDir)
        } catch {
            throw LocalBackupError.backupDirectoryUnavailable(backupDir.path)
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let prefix = isAutomatic ? Self.autoBackupPrefix : Self.manualBackupPrefix
        let filename = "\(prefix)\(formatter.string(from: Date())).\(Self.fileExtension)"
        let targetURL = backupDir.appendingPathComponent(filename)

        try ShardedVaultStore.coordinatedWrite(built.data, to: targetURL)

        if isAutomatic {
            pruneRollingBackups(
                in: backupDir,
                prefix: Self.autoBackupPrefix,
                keepCount: retentionCount(for: account.id)
            )
        }

        LocalBackupReminderService.shared.recordBackupSuccess(for: account.id, isAutomatic: isAutomatic)

        return BackupSnapshotSummary(
            id: targetURL.path,
            fileURL: targetURL,
            filename: filename,
            fileSize: Int64(built.data.count),
            isAutomatic: isAutomatic,
            isPreRestore: false,
            header: built.header
        )
    }

    // MARK: Pre-Restore Snapshot & Safe Restore

    @discardableResult
    func restoreBackup(
        from data: Data,
        into account: Account,
        password: String? = nil,
        recoveryKey: String? = nil,
        replaceExisting: Bool
    ) throws -> BackupRestoreResult {
        guard let vaultURL = VaultSessionManager.shared.activeVaultURL,
              let meta = VaultSessionManager.shared.activeMeta,
              VaultSessionManager.shared.activeAccount?.id == account.id,
              !VaultSessionManager.shared.requiresUnlockToAccess else {
            throw LocalBackupError.vaultLockedWithoutKey
        }

        let sessionDEK = VaultSessionManager.shared.currentDEK
        let unpacked = try Self.unpackBackup(
            data: data,
            password: password,
            recoveryKey: recoveryKey,
            sessionDEK: sessionDEK
        )

        // 1. 恢复前强制自动生成 Pre-Restore 安全快照，最多保留 3 份，支持误恢复一键回退
        LocalDatabase.shared.flushActiveLocalVaultToDisk()
        var preRestoreURL: URL?
        if let preBuilt = try? buildBackupArchive(
            for: account,
            vaultDirectory: vaultURL,
            vaultMeta: meta,
            sessionDEK: sessionDEK
        ) {
            let preDir = Self.preRestoreDirectoryURL(for: account.id)
            try? ShardedVaultStore.ensureRestrictedDirectory(at: preDir)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let url = preDir.appendingPathComponent("\(Self.preRestorePrefix)\(formatter.string(from: Date())).\(Self.fileExtension)")
            if (try? ShardedVaultStore.coordinatedWrite(preBuilt.data, to: url)) != nil {
                preRestoreURL = url
                pruneRollingBackups(in: preDir, prefix: Self.preRestorePrefix, keepCount: Self.maxPreRestoreSnapshots)
            }
        }

        // 2. 写入全部去重 Blob
        for (_, rawBlob) in unpacked.blobs {
            _ = try ShardedVaultStore.writeBlob(
                rawBlob,
                in: vaultURL,
                key: sessionDEK,
                keyVersion: meta.keyVersion
            )
        }

        // 3. 按替换或智能合并（LWW + 冲突副本）写回分片
        if replaceExisting {
            let existing = try ShardedVaultStore.loadAll(in: vaultURL, key: sessionDEK)
            for oldShard in existing.shards {
                try? ShardedVaultStore.removeMemoShard(for: oldShard.name, in: vaultURL)
            }
            for oldTomb in existing.tombstones {
                try? ShardedVaultStore.removeTombstone(for: oldTomb.memoName, in: vaultURL)
            }
            for shard in unpacked.manifest.shards {
                _ = try ShardedVaultStore.writeMemoShard(
                    shard,
                    in: vaultURL,
                    key: sessionDEK,
                    keyVersion: meta.keyVersion
                )
            }
        } else {
            let existing = try ShardedVaultStore.loadAll(in: vaultURL, key: sessionDEK)
            let existingByName = Dictionary(existing.shards.map { ($0.name, $0) }, uniquingKeysWith: { a, b in
                a.updatedAt >= b.updatedAt ? a : b
            })
            for incoming in unpacked.manifest.shards {
                if let local = existingByName[incoming.name] {
                    if local.contentFingerprint() == incoming.contentFingerprint() {
                        continue
                    }
                    if incoming.updatedAt > local.updatedAt {
                        _ = try ShardedVaultStore.writeMemoShard(incoming, in: vaultURL, key: sessionDEK, keyVersion: meta.keyVersion)
                        var conflict = local
                        conflict.name = "local_conflict_\(UUID().uuidString)"
                        if !conflict.tags.contains("restore-conflict") {
                            conflict.tags.append("restore-conflict")
                        }
                        _ = try ShardedVaultStore.writeMemoShard(conflict, in: vaultURL, key: sessionDEK, keyVersion: meta.keyVersion)
                    }
                } else {
                    _ = try ShardedVaultStore.writeMemoShard(incoming, in: vaultURL, key: sessionDEK, keyVersion: meta.keyVersion)
                    try? ShardedVaultStore.removeTombstone(for: incoming.name, in: vaultURL)
                }
            }
        }

        // 4. 重置账本并刷新内存 SwiftData 投影
        ShardedVaultStore.deleteLedger(for: account.id)
        LocalDatabase.shared.reloadActiveLocalVaultFromDisk()

        return BackupRestoreResult(
            restoredMemoCount: unpacked.manifest.shards.count,
            restoredBlobCount: unpacked.blobs.count,
            preRestoreSnapshotURL: preRestoreURL
        )
    }

    // MARK: History Listing & Deletion

    func listSnapshots(for account: Account) -> [BackupSnapshotSummary] {
        var results: [BackupSnapshotSummary] = []

        let (backupDir, stopAccessing) = resolveBackupDirectory(for: account)
        defer { stopAccessing() }
        results.append(contentsOf: scanBackupDirectory(backupDir, isPreRestore: false))

        let preDir = Self.preRestoreDirectoryURL(for: account.id)
        results.append(contentsOf: scanBackupDirectory(preDir, isPreRestore: true))

        return results.sorted {
            let d1 = $0.header?.createdAt ?? .distantPast
            let d2 = $1.header?.createdAt ?? .distantPast
            return d1 > d2
        }
    }

    func deleteSnapshot(_ snapshot: BackupSnapshotSummary, for account: Account) throws {
        let (_, stopAccessing) = resolveBackupDirectory(for: account)
        defer { stopAccessing() }
        try ShardedVaultStore.coordinatedRemove(at: snapshot.fileURL)
    }

    private func scanBackupDirectory(_ dir: URL, isPreRestore: Bool) -> [BackupSnapshotSummary] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return urls.compactMap { url in
            guard url.pathExtension == Self.fileExtension else { return nil }
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            let header: BackupHeader? = {
                guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
                defer { try? handle.close() }
                // 仅读取头部最多 32 KB，避免扫描列表时把整个几十 MB 备份加载进内存
                guard let chunk = try? handle.read(upToCount: 32 * 1024) else { return nil }
                return try? Self.inspectBackup(data: chunk)
            }()
            return BackupSnapshotSummary(
                id: url.path,
                fileURL: url,
                filename: url.lastPathComponent,
                fileSize: size,
                isAutomatic: url.lastPathComponent.hasPrefix(Self.autoBackupPrefix),
                isPreRestore: isPreRestore,
                header: header
            )
        }
    }

    private func pruneRollingBackups(in directory: URL, prefix: String, keepCount: Int) {
        guard keepCount > 0,
              let urls = try? FileManager.default.contentsOfDirectory(
                  at: directory,
                  includingPropertiesForKeys: [.contentModificationDateKey],
                  options: [.skipsHiddenFiles]
              ) else {
            return
        }

        let matching = urls
            .filter { $0.pathExtension == Self.fileExtension && $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { a, b in
                let d1 = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let d2 = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return d1 > d2
            }

        guard matching.count > keepCount else { return }
        for stale in matching.dropFirst(keepCount) {
            try? ShardedVaultStore.coordinatedRemove(at: stale)
        }
    }

    // MARK: Debounced & Periodic Auto-Backup Scheduling

    func scheduleDebouncedAutoBackupIfNeeded(for account: Account) {
        guard account.mode == .local else { return }
        let freq = autoBackupFrequency(for: account.id)
        guard freq == .onChange else { return }

        debouncedAutoBackupTasks[account.id]?.cancel()
        debouncedAutoBackupTasks[account.id] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000) // 5 秒防抖
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.runAutoBackupIfDue(for: account, forceOnChange: true)
            }
        }
    }

    func runAutoBackupIfDue(for account: Account, forceOnChange: Bool = false) {
        guard account.mode == .local,
              VaultSessionManager.shared.activeAccount?.id == account.id,
              !VaultSessionManager.shared.requiresUnlockToAccess else {
            return
        }

        let freq = autoBackupFrequency(for: account.id)
        guard freq != .off else { return }

        let status = LocalBackupReminderService.shared.status(for: account.id)
        guard status.mutationsSinceLastBackup > 0 else { return }

        let isDue: Bool
        switch freq {
        case .off:
            isDue = false
        case .onChange:
            isDue = forceOnChange
        case .daily:
            if let last = status.lastBackupAt {
                isDue = Date().timeIntervalSince(last) >= 86_400
            } else {
                isDue = true
            }
        case .weekly:
            if let last = status.lastBackupAt {
                isDue = Date().timeIntervalSince(last) >= 7 * 86_400
            } else {
                isDue = true
            }
        }

        guard isDue else { return }

        do {
            _ = try performBackupToConfiguredFolder(for: account, isAutomatic: true)
        } catch {
            LocalBackupReminderService.shared.recordAutoBackupFailure(for: account.id, reason: error.localizedDescription)
        }
    }
}
