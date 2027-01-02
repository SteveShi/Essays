import CryptoKit
import Foundation
import SwiftData
import XCTest
@testable import Essays

@MainActor
final class LocalVaultTests: XCTestCase {

    private func makeTempDirectory(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    // MARK: - VaultCrypto Tests

    func testVaultCryptoEnvelopeCompressionAndEncryptionRoundTrip() throws {
        let dek = VaultCrypto.generateDEK()
        let plaintext = Data(String(repeating: "Essays sharded local vault test content. ", count: 200).utf8)
        let aad = Data("items/test-shard.ev1".utf8)

        let encryptedEnvelope = try VaultCrypto.sealEnvelope(
            plaintext,
            key: dek,
            keyVersion: 2,
            compress: true,
            aad: aad
        )
        // LZFSE 压缩高重复文本应显著小于明文
        XCTAssertLessThan(encryptedEnvelope.count, plaintext.count / 2)

        let decrypted = try VaultCrypto.openEnvelope(encryptedEnvelope, key: dek, aad: aad)
        XCTAssertEqual(decrypted, plaintext)

        // 缺少密钥应报错
        XCTAssertThrowsError(try VaultCrypto.openEnvelope(encryptedEnvelope, key: nil, aad: aad))

        // 篡改 AAD（如将分片文件改名替换）必须解密失败
        XCTAssertThrowsError(
            try VaultCrypto.openEnvelope(encryptedEnvelope, key: dek, aad: Data("items/other.ev1".utf8))
        )

        // 明文分片模式也应正常读写
        let plainEnvelope = try VaultCrypto.sealEnvelope(plaintext, key: nil, keyVersion: 1, compress: true, aad: aad)
        let openedPlain = try VaultCrypto.openEnvelope(plainEnvelope, key: nil, aad: aad)
        XCTAssertEqual(openedPlain, plaintext)
    }

    func testVaultCryptoKeyWrappingAndRecoveryKeyNormalization() throws {
        let dek = VaultCrypto.generateDEK()
        let iterations = 10_000 // 单测使用较小迭代数加快执行，生产使用 600_000

        let passwordSlot = try VaultCrypto.wrapDEK(
            dek,
            secret: "correct-horse-battery",
            iterations: iterations,
            slotLabel: "password"
        )
        let unwrappedByPassword = try VaultCrypto.unwrapDEK(
            slot: passwordSlot,
            secret: "correct-horse-battery",
            iterations: iterations,
            slotLabel: "password"
        )
        XCTAssertEqual(VaultCrypto.symmetricKeyData(unwrappedByPassword), VaultCrypto.symmetricKeyData(dek))

        XCTAssertThrowsError(
            try VaultCrypto.unwrapDEK(
                slot: passwordSlot,
                secret: "wrong-password",
                iterations: iterations,
                slotLabel: "password"
            )
        )

        let recoveryKey = try VaultCrypto.generateRecoveryKey()
        XCTAssertEqual(recoveryKey.split(separator: "-").count, 6)

        let normalized = VaultCrypto.normalizeRecoveryKey(recoveryKey)
        let recoverySlot = try VaultCrypto.wrapDEK(
            dek,
            secret: normalized,
            iterations: iterations,
            slotLabel: "recovery"
        )

        // 忽略大小写、空格和连字符均可恢复
        let messyInput = "  " + recoveryKey.lowercased().replacingOccurrences(of: "-", with: " ") + " "
        let unwrappedByRecovery = try VaultCrypto.unwrapDEK(
            slot: recoverySlot,
            secret: VaultCrypto.normalizeRecoveryKey(messyInput),
            iterations: iterations,
            slotLabel: "recovery"
        )
        XCTAssertEqual(VaultCrypto.symmetricKeyData(unwrappedByRecovery), VaultCrypto.symmetricKeyData(dek))
    }

    // MARK: - ShardedVaultStore & Sync Reconciliation Tests

    func testShardedVaultSyncReconciliationConflictAndTombstone() throws {
        let vaultDir = try makeTempDirectory(prefix: "EssaysVaultSync")
        let vaultID = UUID()
        let meta = try ShardedVaultStore.ensureInitialized(in: vaultDir, vaultID: vaultID)

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let t1 = t0.addingTimeInterval(60)
        let t2 = t0.addingTimeInterval(120)

        let baseMemo = VaultMemoShard(
            name: "local_memo_1",
            numericID: "",
            content: "Original line",
            createdAt: t0,
            updatedAt: t0,
            visibilityRaw: MemoVisibility.private.rawValue,
            pinned: false,
            tags: [],
            stateRaw: MemoState.normal.rawValue,
            spaceName: nil,
            parentName: nil,
            remoteCommentCount: 0,
            attachments: [],
            location: nil,
            relations: []
        )

        let writtenBase = try ShardedVaultStore.writeMemoShard(baseMemo, in: vaultDir, key: nil, keyVersion: meta.keyVersion)
        let ledger = VaultSyncLedger(
            deviceID: "device-A",
            items: [
                baseMemo.name: VaultSyncEntry(
                    shardFilename: writtenBase.filename,
                    updatedAt: t0,
                    contentHash: writtenBase.contentHash
                )
            ],
            tombstones: [:]
        )

        // 模拟另一台设备离线改了磁盘上的同一条笔记 (t1)
        var diskEdited = baseMemo
        diskEdited.content = "Edited on Device B"
        diskEdited.updatedAt = t1
        _ = try ShardedVaultStore.writeMemoShard(diskEdited, in: vaultDir, key: nil, keyVersion: meta.keyVersion)

        // 同时本机也离线改了同一条笔记 (t2 > t1)
        var localEdited = baseMemo
        localEdited.content = "Edited on Device A"
        localEdited.updatedAt = t2

        let result = try ShardedVaultStore.reconcileDiskChanges(
            currentShards: [localEdited.name: localEdited],
            ledger: ledger,
            in: vaultDir,
            key: nil,
            keyVersion: meta.keyVersion
        )

        // 较新版本胜出，较旧版本保留为带 #sync-conflict 的冲突副本，绝不静默丢数据
        XCTAssertEqual(result.conflictCopies.count, 1)
        XCTAssertEqual(result.resolvedShards.count, 2)
        let winner = result.resolvedShards.first { $0.name == "local_memo_1" }
        XCTAssertEqual(winner?.content, "Edited on Device A")
        XCTAssertTrue(result.conflictCopies[0].tags.contains("sync-conflict"))
        XCTAssertTrue(result.conflictCopies[0].content.contains("Edited on Device B"))

        // 写入更晚的删除墓碑后，协调应移除该条
        let tombstone = VaultTombstone(memoName: "local_memo_1", deletedAt: t2.addingTimeInterval(60), deviceID: "device-B")
        try ShardedVaultStore.writeTombstone(tombstone, in: vaultDir, key: nil, keyVersion: meta.keyVersion)
        let afterDelete = try ShardedVaultStore.reconcileDiskChanges(
            currentShards: Dictionary(uniqueKeysWithValues: result.resolvedShards.map { ($0.name, $0) }),
            ledger: result.updatedLedger,
            in: vaultDir,
            key: nil,
            keyVersion: meta.keyVersion
        )
        XCTAssertTrue(afterDelete.deletedMemoNames.contains("local_memo_1"))
        XCTAssertFalse(afterDelete.resolvedShards.contains { $0.name == "local_memo_1" })
    }

    func testShardedVaultEncryptionRewriteRoundTrip() throws {
        let vaultDir = try makeTempDirectory(prefix: "EssaysVaultRewrite")
        let vaultID = UUID()
        let plainMeta = try ShardedVaultStore.ensureInitialized(in: vaultDir, vaultID: vaultID)

        let rawAttachment = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02, 0x03])
        let blobHash = try ShardedVaultStore.writeBlob(rawAttachment, in: vaultDir, key: nil, keyVersion: 1)

        let shard = VaultMemoShard(
            name: "local_secret_1",
            numericID: "",
            content: "Top secret local note #private",
            createdAt: Date(),
            updatedAt: Date(),
            visibilityRaw: MemoVisibility.private.rawValue,
            pinned: true,
            tags: ["private"],
            stateRaw: MemoState.normal.rawValue,
            spaceName: nil,
            parentName: nil,
            remoteCommentCount: 0,
            attachments: [
                VaultAttachmentRef(
                    name: "local/attachments/1",
                    filename: "photo.png",
                    type: "image/png",
                    size: Int64(rawAttachment.count),
                    blobHash: blobHash,
                    externalLink: nil,
                    createTime: Date(),
                    memoName: "local_secret_1"
                )
            ],
            location: VaultLocationRecord(placeholder: "Shanghai", latitude: 31.23, longitude: 121.47),
            relations: []
        )
        _ = try ShardedVaultStore.writeMemoShard(shard, in: vaultDir, key: nil, keyVersion: plainMeta.keyVersion)

        // 升级为 AES-256-GCM 静态加密
        let dek = VaultCrypto.generateDEK()
        let slot = try VaultCrypto.wrapDEK(dek, secret: "vault-pass-123", iterations: 10_000, slotLabel: "password")
        let encryptedMeta = VaultMeta(
            schemaVersion: 1,
            vaultID: vaultID,
            createdAt: plainMeta.createdAt,
            updatedAt: Date(),
            encryptionMode: .aes256GCM,
            keyVersion: 2,
            kdfIterations: 10_000,
            passwordSlot: slot,
            recoverySlot: nil
        )
        try ShardedVaultStore.rewriteVaultEncryption(in: vaultDir, oldKey: nil, newKey: dek, newMeta: encryptedMeta)

        // 无密钥读取必须失败，有正确 DEK 读取完全一致
        XCTAssertThrowsError(try ShardedVaultStore.loadAll(in: vaultDir, key: nil))
        let loadedEncrypted = try ShardedVaultStore.loadAll(in: vaultDir, key: dek)
        XCTAssertEqual(loadedEncrypted.shards.count, 1)
        XCTAssertEqual(loadedEncrypted.shards[0].content, shard.content)
        XCTAssertEqual(try ShardedVaultStore.readBlob(sha256: blobHash, in: vaultDir, key: dek), rawAttachment)

        // 降级回明文分片
        var decryptedMeta = encryptedMeta
        decryptedMeta.encryptionMode = .none
        decryptedMeta.keyVersion = 3
        decryptedMeta.passwordSlot = nil
        try ShardedVaultStore.rewriteVaultEncryption(in: vaultDir, oldKey: dek, newKey: nil, newMeta: decryptedMeta)

        let loadedPlain = try ShardedVaultStore.loadAll(in: vaultDir, key: nil)
        XCTAssertEqual(loadedPlain.shards.count, 1)
        XCTAssertEqual(try ShardedVaultStore.readBlob(sha256: blobHash, in: vaultDir, key: nil), rawAttachment)
    }

    // MARK: - Legacy SwiftData Store Migration Tests

    func testLegacyStoreMigrationExtractsBase64AttachmentsToBlobs() throws {
        let legacyDir = try makeTempDirectory(prefix: "EssaysLegacyMigration")
        let storeURL = legacyDir.appendingPathComponent("Essays.store")

        let config = ModelConfiguration(url: storeURL)
        let container = try ModelContainer(
            for: Memo.self,
            Attachment.self,
            Relation.self,
            Location.self,
            OutboxTask.self,
            configurations: config
        )
        let ctx = container.mainContext

        let pngPayload = Data("fake-png-binary-content-12345".utf8)
        let memo = Memo(
            name: "local_legacy_1",
            content: "Migrated memo #legacy",
            tags: ["legacy"],
            accountID: "local"
        )
        let attachment = Attachment(
            name: "local/attachments/legacy1",
            filename: "legacy.png",
            type: "image/png",
            size: Int64(pngPayload.count),
            content: pngPayload.base64EncodedString(),
            externalLink: "file:///tmp/legacy.png",
            memoName: memo.name,
            parentMemo: memo
        )
        memo.attachments.append(attachment)
        ctx.insert(memo)
        try ctx.save()

        XCTAssertTrue(LocalVaultMigrator.needsMigration(in: legacyDir))
        let migratedCount = try LocalVaultMigrator.migrateLegacyStoreIfNeeded(in: legacyDir, vaultID: UUID())
        XCTAssertEqual(migratedCount, 1)
        XCTAssertFalse(LocalVaultMigrator.needsMigration(in: legacyDir))

        // 验证旧库备份目录存在，且活跃目录已切换到分片格式
        let backupDir = legacyDir.appendingPathComponent("Essays.store.pre-v2-migration.bak")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupDir.path))
        XCTAssertTrue(ShardedVaultStore.vaultExists(in: legacyDir))

        let loaded = try ShardedVaultStore.loadAll(in: legacyDir, key: nil)
        XCTAssertEqual(loaded.shards.count, 1)
        let migratedHash = try XCTUnwrap(loaded.shards[0].attachments.first?.blobHash)
        XCTAssertEqual(try ShardedVaultStore.readBlob(sha256: migratedHash, in: legacyDir, key: nil), pngPayload)
    }

    // MARK: - Backup Archive & Integrity Verification Tests

    func testEncryptedBackupBuildInspectVerifyAndTamperDetection() throws {
        let vaultDir = try makeTempDirectory(prefix: "EssaysBackupTest")
        let account = Account.localAccount(displayName: "Work Vault", dataDirectoryPath: vaultDir.path, isVaultEncrypted: true)
        let dek = VaultCrypto.generateDEK()
        let recoveryKey = try VaultCrypto.generateRecoveryKey()
        let meta = VaultMeta(
            schemaVersion: 1,
            vaultID: account.id,
            createdAt: Date(),
            updatedAt: Date(),
            encryptionMode: .aes256GCM,
            keyVersion: 1,
            kdfIterations: 10_000,
            passwordSlot: try VaultCrypto.wrapDEK(dek, secret: "master-pass", iterations: 10_000, slotLabel: "password"),
            recoverySlot: try VaultCrypto.wrapDEK(
                dek,
                secret: VaultCrypto.normalizeRecoveryKey(recoveryKey),
                iterations: 10_000,
                slotLabel: "recovery"
            )
        )
        try ShardedVaultStore.ensureRestrictedDirectory(at: ShardedVaultStore.itemsDirectoryURL(in: vaultDir))
        try ShardedVaultStore.ensureRestrictedDirectory(at: ShardedVaultStore.blobsDirectoryURL(in: vaultDir))
        try ShardedVaultStore.ensureRestrictedDirectory(at: ShardedVaultStore.tombstonesDirectoryURL(in: vaultDir))
        try ShardedVaultStore.writeMeta(meta, in: vaultDir)

        let rawBlob = Data("attachment-bytes".utf8)
        let hash = try ShardedVaultStore.writeBlob(rawBlob, in: vaultDir, key: dek, keyVersion: 1)
        let shard = VaultMemoShard(
            name: "local_bk_1",
            numericID: "",
            content: "Backup test memo",
            createdAt: Date(),
            updatedAt: Date(),
            visibilityRaw: MemoVisibility.private.rawValue,
            pinned: false,
            tags: [],
            stateRaw: MemoState.normal.rawValue,
            spaceName: nil,
            parentName: nil,
            remoteCommentCount: 0,
            attachments: [
                VaultAttachmentRef(
                    name: "local/att/1",
                    filename: "doc.txt",
                    type: "text/plain",
                    size: Int64(rawBlob.count),
                    blobHash: hash,
                    externalLink: nil,
                    createTime: Date(),
                    memoName: "local_bk_1"
                )
            ],
            location: nil,
            relations: []
        )
        _ = try ShardedVaultStore.writeMemoShard(shard, in: vaultDir, key: dek, keyVersion: 1)

        let built = try LocalBackupService.shared.buildBackupArchive(
            for: account,
            vaultDirectory: vaultDir,
            vaultMeta: meta,
            sessionDEK: dek
        )

        // 免解密读取头信息
        let header = try LocalBackupService.inspectBackup(data: built.data)
        XCTAssertTrue(header.isEncrypted)
        XCTAssertEqual(header.memoCount, 1)
        XCTAssertEqual(header.attachmentCount, 1)
        XCTAssertEqual(header.vaultName, "Work Vault")

        // 分别用主密码、恢复密钥和 sessionDEK 均可验签通过
        _ = try LocalBackupService.verifyBackup(data: built.data, password: "master-pass")
        _ = try LocalBackupService.verifyBackup(data: built.data, recoveryKey: recoveryKey)
        _ = try LocalBackupService.verifyBackup(data: built.data, sessionDEK: dek)

        // 错密码必须失败
        XCTAssertThrowsError(try LocalBackupService.verifyBackup(data: built.data, password: "wrong"))

        // 篡改密文末字节必须校验失败
        var tampered = built.data
        tampered[tampered.count - 1] ^= 0xFF
        XCTAssertThrowsError(try LocalBackupService.verifyBackup(data: tampered, sessionDEK: dek))
    }

    // MARK: - Backup Reminder Rules & Multi-Local-Vault Tests

    func testBackupReminderGatingAndSnoozeLogic() {
        let account = Account.localAccount(displayName: "Journal", dataDirectoryPath: "/tmp/journal-vault")
        let service = LocalBackupReminderService.shared
        defer { service.removeStatus(for: account.id) }

        let now = Date()

        // 空仓库不提醒
        XCTAssertNil(service.bannerState(for: account, memoCount: 0, now: now))

        // 刚备份且无变更不提醒
        service.recordBackupSuccess(for: account.id, isAutomatic: false)
        XCTAssertNil(service.bannerState(for: account, memoCount: 10, now: now.addingTimeInterval(10 * 86_400)))

        // 存在未备份变更且超过 7 天周期 → 触发温和提醒
        service.updateStatus(for: account.id) { status in
            status.lastBackupAt = now.addingTimeInterval(-9 * 86_400)
            status.mutationsSinceLastBackup = 5
            status.reminderIntervalDays = 7
        }
        let overdue = service.bannerState(for: account, memoCount: 10, now: now)
        XCTAssertNotNil(overdue)
        XCTAssertEqual(overdue?.level, .attention)

        // 稍后提醒 3 天后，当前时间不再弹出
        service.snoozeReminder(for: account, days: 3)
        XCTAssertNil(service.bannerState(for: account, memoCount: 10, now: now))

        // 自动备份失败 → 立即触发红色 warning 提醒（需先清除 snooze）
        service.updateStatus(for: account.id) { $0.snoozedUntil = nil }
        service.recordAutoBackupFailure(for: account.id, reason: "External drive disconnected")
        let errBanner = service.bannerState(for: account, memoCount: 10, now: now)
        XCTAssertEqual(errBanner?.level, .warning)
        XCTAssertEqual(errBanner?.isError, true)
    }

    func testMultiLocalVaultAccountIdentityAndStrictWidgetState() throws {
        let vaultA = Account.localAccount(displayName: "Personal", dataDirectoryPath: "/tmp/vault-a")
        let vaultB = Account.localAccount(displayName: "Work", dataDirectoryPath: "/tmp/vault-b")
        let duplicatePath = Account.localAccount(displayName: "Personal Copy", dataDirectoryPath: "/tmp/vault-a/")

        XCTAssertFalse(vaultA.isSameAccount(as: vaultB))
        XCTAssertTrue(vaultA.isSameAccount(as: duplicatePath))
        XCTAssertNotEqual(AppState.accountIdentifier(for: vaultA), AppState.accountIdentifier(for: vaultB))
        XCTAssertTrue(AppState.accountIdentifier(for: vaultA).hasPrefix("local:"))

        // 严格隐私模式 Widget 快照验证
        let suiteName = "com.essays.tests.strictWidget.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        WidgetSnapshotService.setEncryptedLockedState(defaults: defaults)
        let data = try XCTUnwrap(defaults.data(forKey: WidgetSnapshotService.snapshotKey))
        let decoded = try JSONDecoder().decode(WidgetMemoSnapshot.self, from: data)
        XCTAssertTrue(decoded.isEncryptedLocked)
        XCTAssertEqual(decoded.memoCount, 0)
        XCTAssertTrue(decoded.recentMemos.isEmpty)
    }
}
