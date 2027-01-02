import Foundation
import SwiftData

/// 将旧版单文件 SwiftData 本地库 (`Essays.store`) 无损迁移到分片仓库格式
@MainActor
enum LocalVaultMigrator {
    static func needsMigration(in directory: URL) -> Bool {
        let fm = FileManager.default
        let legacyStoreURL = directory.appendingPathComponent("Essays.store")
        let metaURL = ShardedVaultStore.metaURL(in: directory)
        return fm.fileExists(atPath: legacyStoreURL.path) && !fm.fileExists(atPath: metaURL.path)
    }

    @discardableResult
    static func migrateLegacyStoreIfNeeded(in directory: URL, vaultID: UUID) throws -> Int {
        guard needsMigration(in: directory) else { return 0 }

        let fm = FileManager.default
        let legacyStoreURL = directory.appendingPathComponent("Essays.store")

        // 1. 迁移前先完整备份原始 SQLite 三件套，确保可回滚
        var backupDir = directory.appendingPathComponent("Essays.store.pre-v2-migration.bak", isDirectory: true)
        if fm.fileExists(atPath: backupDir.path) {
            let stamp = Int(Date().timeIntervalSince1970)
            backupDir = directory.appendingPathComponent("Essays.store.pre-v2-migration-\(stamp).bak", isDirectory: true)
        }
        try ShardedVaultStore.ensureRestrictedDirectory(at: backupDir)

        let sqliteFiles = ["Essays.store", "Essays.store-wal", "Essays.store-shm"]
        for filename in sqliteFiles {
            let src = directory.appendingPathComponent(filename)
            if fm.fileExists(atPath: src.path) {
                let dst = backupDir.appendingPathComponent(filename)
                try fm.copyItem(at: src, to: dst)
            }
        }

        // 2. 在独立作用域内读取旧库并写入分片，确保清理旧 SQLite 文件前释放 ModelContainer 与文件句柄
        let legacyCount = try extractAndWriteShards(
            from: legacyStoreURL,
            into: directory,
            vaultID: vaultID
        )

        // 3. 校验分片数量一致后再清理活跃目录中的旧 SQLite 文件（保留 .bak 备份目录）
        let verified = try ShardedVaultStore.loadAll(in: directory, key: nil)
        guard verified.shards.count == legacyCount else {
            throw ShardedVaultError.migrationVerificationFailed(
                expected: legacyCount,
                actual: verified.shards.count
            )
        }

        for filename in sqliteFiles {
            let src = directory.appendingPathComponent(filename)
            if fm.fileExists(atPath: src.path) {
                try? fm.removeItem(at: src)
            }
        }

        return legacyCount
    }

    private static func extractAndWriteShards(
        from legacyStoreURL: URL,
        into directory: URL,
        vaultID: UUID
    ) throws -> Int {
        let config = ModelConfiguration(url: legacyStoreURL)
        let container = try ModelContainer(
            for: Memo.self,
            Attachment.self,
            Relation.self,
            Location.self,
            OutboxTask.self,
            configurations: config
        )
        let context = container.mainContext
        let descriptor = FetchDescriptor<Memo>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        let legacyMemos = try context.fetch(descriptor)

        let meta = try ShardedVaultStore.ensureInitialized(in: directory, vaultID: vaultID)

        for memo in legacyMemos {
            var attachmentRefs: [VaultAttachmentRef] = []
            for attachment in memo.attachments {
                var resolvedBlobHash = attachment.blobHash
                if resolvedBlobHash == nil, let rawData = attachment.embeddedContentData {
                    resolvedBlobHash = try ShardedVaultStore.writeBlob(
                        rawData,
                        in: directory,
                        key: nil,
                        keyVersion: meta.keyVersion
                    )
                }
                attachmentRefs.append(
                    VaultAttachmentRef(
                        name: attachment.name,
                        filename: attachment.filename,
                        type: attachment.type,
                        size: attachment.size,
                        blobHash: resolvedBlobHash,
                        externalLink: Attachment.sanitizedExternalLink(attachment.externalLink),
                        createTime: attachment.createTime,
                        memoName: attachment.memoName ?? memo.name
                    )
                )
            }

            let locationRecord = memo.location.map {
                VaultLocationRecord(
                    placeholder: $0.placeholder,
                    latitude: $0.latitude,
                    longitude: $0.longitude
                )
            }

            let relationRecords = memo.relations.map {
                VaultRelationRecord(
                    memo: $0.memo,
                    relatedMemo: $0.relatedMemo,
                    typeRaw: $0.typeRaw
                )
            }

            let shard = VaultMemoShard(
                name: memo.name,
                numericID: memo.numericID,
                content: memo.content,
                createdAt: memo.createdAt,
                updatedAt: memo.updatedAt,
                visibilityRaw: memo.visibilityRaw,
                pinned: memo.pinned,
                tags: memo.tags,
                stateRaw: memo.stateRaw,
                spaceName: memo.spaceName,
                parentName: memo.parentName,
                remoteCommentCount: memo.remoteCommentCount,
                attachments: attachmentRefs,
                location: locationRecord,
                relations: relationRecords
            )
            _ = try ShardedVaultStore.writeMemoShard(
                shard,
                in: directory,
                key: nil,
                keyVersion: meta.keyVersion
            )
        }

        return legacyMemos.count
    }
}
