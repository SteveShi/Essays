import CryptoKit
import Foundation

// MARK: - Shard Models

struct VaultAttachmentRef: Codable, Equatable, Sendable {
    var name: String
    var filename: String
    var type: String
    var size: Int64
    var blobHash: String?
    var externalLink: String?
    var createTime: Date?
    var memoName: String?
}

struct VaultLocationRecord: Codable, Equatable, Sendable {
    var placeholder: String?
    var latitude: Double
    var longitude: Double
}

struct VaultRelationRecord: Codable, Equatable, Sendable {
    var memo: String
    var relatedMemo: String
    var typeRaw: String
}

struct VaultMemoShard: Codable, Equatable, Sendable {
    var name: String
    var numericID: String
    var content: String
    var createdAt: Date
    var updatedAt: Date
    var visibilityRaw: String
    var pinned: Bool
    var tags: [String]
    var stateRaw: String
    var spaceName: String?
    var parentName: String?
    var remoteCommentCount: Int
    var attachments: [VaultAttachmentRef]
    var location: VaultLocationRecord?
    var relations: [VaultRelationRecord]

    func contentFingerprint() -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let encoded = try? encoder.encode(self) else {
            return "\(name)|\(updatedAt.timeIntervalSince1970)|\(content.count)"
        }
        return VaultCrypto.sha256Hex(encoded)
    }
}

struct VaultTombstone: Codable, Equatable, Sendable {
    var memoName: String
    var deletedAt: Date
    var deviceID: String
}

struct VaultSyncEntry: Codable, Equatable, Sendable {
    var shardFilename: String
    var updatedAt: Date
    var contentHash: String
}

struct VaultSyncLedger: Codable, Equatable, Sendable {
    var deviceID: String
    var items: [String: VaultSyncEntry]
    var tombstones: [String: Date]

    static func empty(deviceID: String = UUID().uuidString) -> VaultSyncLedger {
        VaultSyncLedger(deviceID: deviceID, items: [:], tombstones: [:])
    }
}

struct VaultReconcileResult: Sendable {
    let resolvedShards: [VaultMemoShard]
    let conflictCopies: [VaultMemoShard]
    let deletedMemoNames: [String]
    let updatedLedger: VaultSyncLedger
}

enum ShardedVaultError: Error, LocalizedError, Sendable {
    case directoryUnavailable(String)
    case coordinatedIOFailed(String)
    case blobNotFound(String)
    case migrationVerificationFailed(expected: Int, actual: Int)

    var errorDescription: String? {
        switch self {
        case .directoryUnavailable(let path):
            return String(
                format: String(
                    localized: "Local vault folder is unavailable: %@",
                    comment: "Error when vault directory cannot be accessed"
                ),
                path
            )
        case .coordinatedIOFailed(let reason):
            return String(
                format: String(
                    localized: "Vault file operation failed: %@",
                    comment: "Error when coordinated vault file IO fails"
                ),
                reason
            )
        case .blobNotFound(let hash):
            return String(
                format: String(
                    localized: "Attachment data could not be found (%@).",
                    comment: "Error when vault attachment blob is missing"
                ),
                String(hash.prefix(8))
            )
        case .migrationVerificationFailed(let expected, let actual):
            return String(
                format: String(
                    localized: "Vault migration verification failed (expected %lld memos, wrote %lld).",
                    comment: "Error when legacy store migration count mismatches"
                ),
                Int64(expected),
                Int64(actual)
            )
        }
    }
}

// MARK: - Sharded Vault Disk Engine

enum ShardedVaultStore {
    static let metaFilename = "vault.meta"
    static let itemsDirectoryName = "items"
    static let blobsDirectoryName = "blobs"
    static let tombstonesDirectoryName = "tombstones"
    static let shardExtension = "ev1"

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // MARK: Paths & Permissions

    static func metaURL(in directory: URL) -> URL {
        directory.appendingPathComponent(metaFilename)
    }

    static func itemsDirectoryURL(in directory: URL) -> URL {
        directory.appendingPathComponent(itemsDirectoryName, isDirectory: true)
    }

    static func blobsDirectoryURL(in directory: URL) -> URL {
        directory.appendingPathComponent(blobsDirectoryName, isDirectory: true)
    }

    static func tombstonesDirectoryURL(in directory: URL) -> URL {
        directory.appendingPathComponent(tombstonesDirectoryName, isDirectory: true)
    }

    static func shardFilename(for memoName: String) -> String {
        let digest = VaultCrypto.sha256Hex(Data(memoName.utf8))
        return "\(digest.prefix(32)).\(shardExtension)"
    }

    static func blobFilename(for sha256: String) -> String {
        "\(sha256.lowercased()).\(shardExtension)"
    }

    static func ensureRestrictedDirectory(at url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
        try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    // MARK: Coordinated File IO & iCloud Drive Support

    private static func ensureDownloadedIfUbiquitous(_ url: URL) {
        let fm = FileManager.default
        let isPlaceholder = url.lastPathComponent.hasPrefix(".") && url.pathExtension == "icloud"
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey])
        if isPlaceholder || (values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus != .current) {
            try? fm.startDownloadingUbiquitousItem(at: url)
        }
    }

    static func coordinatedRead(at url: URL) throws -> Data {
        ensureDownloadedIfUbiquitous(url)
        var coordinatorError: NSError?
        var readResult: Result<Data, Error> = .failure(ShardedVaultError.coordinatedIOFailed(url.lastPathComponent))

        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { coordinatedURL in
            do {
                readResult = .success(try Data(contentsOf: coordinatedURL))
            } catch {
                readResult = .failure(error)
            }
        }

        if let coordinatorError {
            throw coordinatorError
        }
        return try readResult.get()
    }

    static func coordinatedWrite(_ data: Data, to url: URL) throws {
        let parent = url.deletingLastPathComponent()
        try ensureRestrictedDirectory(at: parent)

        var coordinatorError: NSError?
        var writeError: Error?

        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { coordinatedURL in
            do {
                let tempURL = parent.appendingPathComponent(".\(coordinatedURL.lastPathComponent).tmp-\(UUID().uuidString)")
                try data.write(to: tempURL, options: .atomic)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempURL.path)
                if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                    _ = try FileManager.default.replaceItemAt(coordinatedURL, withItemAt: tempURL)
                } else {
                    try FileManager.default.moveItem(at: tempURL, to: coordinatedURL)
                }
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: coordinatedURL.path)
            } catch {
                writeError = error
            }
        }

        if let coordinatorError {
            throw coordinatorError
        }
        if let writeError {
            throw writeError
        }
    }

    static func coordinatedRemove(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        var coordinatorError: NSError?
        var removeError: Error?

        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: url, options: .forDeleting, error: &coordinatorError) { coordinatedURL in
            do {
                if FileManager.default.fileExists(atPath: coordinatedURL.path) {
                    try FileManager.default.removeItem(at: coordinatedURL)
                }
            } catch {
                removeError = error
            }
        }

        if let coordinatorError {
            throw coordinatorError
        }
        if let removeError {
            throw removeError
        }
    }

    // MARK: Metadata

    static func vaultExists(in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: metaURL(in: directory).path)
    }

    static func readMeta(in directory: URL) throws -> VaultMeta? {
        let url = metaURL(in: directory)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try coordinatedRead(at: url)
        let meta = try makeDecoder().decode(VaultMeta.self, from: data)
        guard meta.schemaVersion <= 1 else {
            throw VaultCryptoError.unsupportedVersion
        }
        return meta
    }

    static func writeMeta(_ meta: VaultMeta, in directory: URL) throws {
        try ensureRestrictedDirectory(at: directory)
        let encoder = makeEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(meta)
        try coordinatedWrite(data, to: metaURL(in: directory))
    }

    @discardableResult
    static func ensureInitialized(in directory: URL, vaultID: UUID) throws -> VaultMeta {
        try ensureRestrictedDirectory(at: directory)
        try ensureRestrictedDirectory(at: itemsDirectoryURL(in: directory))
        try ensureRestrictedDirectory(at: blobsDirectoryURL(in: directory))
        try ensureRestrictedDirectory(at: tombstonesDirectoryURL(in: directory))

        if let existing = try readMeta(in: directory) {
            return existing
        }

        let now = Date()
        let meta = VaultMeta(
            schemaVersion: 1,
            vaultID: vaultID,
            createdAt: now,
            updatedAt: now,
            encryptionMode: .none,
            keyVersion: 1,
            kdfIterations: VaultCrypto.defaultKDFIterations,
            passwordSlot: nil,
            recoverySlot: nil
        )
        try writeMeta(meta, in: directory)
        return meta
    }

    // MARK: Memo Shards

    @discardableResult
    static func writeMemoShard(
        _ shard: VaultMemoShard,
        in directory: URL,
        key: SymmetricKey?,
        keyVersion: UInt32
    ) throws -> (filename: String, contentHash: String) {
        let filename = shardFilename(for: shard.name)
        let relativePath = "\(itemsDirectoryName)/\(filename)"
        let raw = try makeEncoder().encode(shard)
        let envelope = try VaultCrypto.sealEnvelope(
            raw,
            key: key,
            keyVersion: keyVersion,
            compress: true,
            aad: Data(relativePath.utf8)
        )
        let targetURL = itemsDirectoryURL(in: directory).appendingPathComponent(filename)
        try coordinatedWrite(envelope, to: targetURL)
        return (filename, VaultCrypto.sha256Hex(raw))
    }

    static func readMemoShard(
        filename: String,
        in directory: URL,
        key: SymmetricKey?
    ) throws -> VaultMemoShard {
        let relativePath = "\(itemsDirectoryName)/\(filename)"
        let fileURL = itemsDirectoryURL(in: directory).appendingPathComponent(filename)
        let envelope = try coordinatedRead(at: fileURL)
        let raw = try VaultCrypto.openEnvelope(envelope, key: key, aad: Data(relativePath.utf8))
        return try makeDecoder().decode(VaultMemoShard.self, from: raw)
    }

    static func removeMemoShard(for memoName: String, in directory: URL) throws {
        let filename = shardFilename(for: memoName)
        let fileURL = itemsDirectoryURL(in: directory).appendingPathComponent(filename)
        try coordinatedRemove(at: fileURL)
    }

    // MARK: Tombstones

    static func writeTombstone(
        _ tombstone: VaultTombstone,
        in directory: URL,
        key: SymmetricKey?,
        keyVersion: UInt32
    ) throws {
        let filename = shardFilename(for: tombstone.memoName)
        let relativePath = "\(tombstonesDirectoryName)/\(filename)"
        let raw = try makeEncoder().encode(tombstone)
        let envelope = try VaultCrypto.sealEnvelope(
            raw,
            key: key,
            keyVersion: keyVersion,
            compress: true,
            aad: Data(relativePath.utf8)
        )
        let targetURL = tombstonesDirectoryURL(in: directory).appendingPathComponent(filename)
        try coordinatedWrite(envelope, to: targetURL)
    }

    static func readTombstone(
        filename: String,
        in directory: URL,
        key: SymmetricKey?
    ) throws -> VaultTombstone {
        let relativePath = "\(tombstonesDirectoryName)/\(filename)"
        let fileURL = tombstonesDirectoryURL(in: directory).appendingPathComponent(filename)
        let envelope = try coordinatedRead(at: fileURL)
        let raw = try VaultCrypto.openEnvelope(envelope, key: key, aad: Data(relativePath.utf8))
        return try makeDecoder().decode(VaultTombstone.self, from: raw)
    }

    static func removeTombstone(for memoName: String, in directory: URL) throws {
        let filename = shardFilename(for: memoName)
        let fileURL = tombstonesDirectoryURL(in: directory).appendingPathComponent(filename)
        try coordinatedRemove(at: fileURL)
    }

    // MARK: Content-Addressed Blobs

    @discardableResult
    static func writeBlob(
        _ rawData: Data,
        in directory: URL,
        key: SymmetricKey?,
        keyVersion: UInt32
    ) throws -> String {
        let sha256 = VaultCrypto.sha256Hex(rawData)
        let filename = blobFilename(for: sha256)
        let targetURL = blobsDirectoryURL(in: directory).appendingPathComponent(filename)
        if FileManager.default.fileExists(atPath: targetURL.path) {
            return sha256
        }
        let relativePath = "\(blobsDirectoryName)/\(filename)"
        let envelope = try VaultCrypto.sealEnvelope(
            rawData,
            key: key,
            keyVersion: keyVersion,
            compress: true,
            aad: Data(relativePath.utf8)
        )
        try coordinatedWrite(envelope, to: targetURL)
        return sha256
    }

    static func readBlob(
        sha256: String,
        in directory: URL,
        key: SymmetricKey?
    ) throws -> Data {
        let normalized = sha256.lowercased()
        let filename = blobFilename(for: normalized)
        let fileURL = blobsDirectoryURL(in: directory).appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw ShardedVaultError.blobNotFound(normalized)
        }
        let relativePath = "\(blobsDirectoryName)/\(filename)"
        let envelope = try coordinatedRead(at: fileURL)
        return try VaultCrypto.openEnvelope(envelope, key: key, aad: Data(relativePath.utf8))
    }

    static func blobExists(sha256: String, in directory: URL) -> Bool {
        let fileURL = blobsDirectoryURL(in: directory).appendingPathComponent(blobFilename(for: sha256))
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    static func listBlobHashes(in directory: URL) -> Set<String> {
        let dir = blobsDirectoryURL(in: directory)
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return Set(entries.compactMap { url in
            guard url.pathExtension == shardExtension else { return nil }
            return url.deletingPathExtension().lastPathComponent.lowercased()
        })
    }

    // MARK: Bulk Load & Sync Reconciliation

    static func loadAll(
        in directory: URL,
        key: SymmetricKey?
    ) throws -> (shards: [VaultMemoShard], tombstones: [VaultTombstone]) {
        let fm = FileManager.default
        var shards: [VaultMemoShard] = []
        var tombstones: [VaultTombstone] = []

        let itemsDir = itemsDirectoryURL(in: directory)
        if let itemURLs = try? fm.contentsOfDirectory(at: itemsDir, includingPropertiesForKeys: nil, options: []) {
            for url in itemURLs {
                if url.lastPathComponent.hasPrefix(".") && url.pathExtension == "icloud" {
                    ensureDownloadedIfUbiquitous(url)
                    continue
                }
                guard !url.lastPathComponent.hasPrefix("."), url.pathExtension == shardExtension else { continue }
                let shard = try readMemoShard(filename: url.lastPathComponent, in: directory, key: key)
                shards.append(shard)
            }
        }

        let tombsDir = tombstonesDirectoryURL(in: directory)
        if let tombURLs = try? fm.contentsOfDirectory(at: tombsDir, includingPropertiesForKeys: nil, options: []) {
            for url in tombURLs {
                if url.lastPathComponent.hasPrefix(".") && url.pathExtension == "icloud" {
                    ensureDownloadedIfUbiquitous(url)
                    continue
                }
                guard !url.lastPathComponent.hasPrefix("."), url.pathExtension == shardExtension else { continue }
                let tombstone = try readTombstone(filename: url.lastPathComponent, in: directory, key: key)
                tombstones.append(tombstone)
            }
        }

        return (shards, tombstones)
    }

    /// 多端文件夹同步协调：按条 LWW 合并 + 离线双端并发编辑自动保留 `#sync-conflict` 冲突副本 + 墓碑胜负裁决
    static func reconcileDiskChanges(
        currentShards: [String: VaultMemoShard],
        ledger: VaultSyncLedger,
        in directory: URL,
        key: SymmetricKey?,
        keyVersion: UInt32
    ) throws -> VaultReconcileResult {
        let loaded = try loadAll(in: directory, key: key)
        let diskShardsByName = Dictionary(loaded.shards.map { ($0.name, $0) }, uniquingKeysWith: { a, b in
            a.updatedAt >= b.updatedAt ? a : b
        })
        let diskTombsByName = Dictionary(loaded.tombstones.map { ($0.memoName, $0.deletedAt) }, uniquingKeysWith: max)

        var resolved: [String: VaultMemoShard] = [:]
        var conflictCopies: [VaultMemoShard] = []
        var deletedNames: [String] = []
        var nextLedger = ledger

        let allNames = Set(currentShards.keys)
            .union(diskShardsByName.keys)
            .union(diskTombsByName.keys)

        for name in allNames {
            let localShard = currentShards[name]
            let diskShard = diskShardsByName[name]
            let diskDeletedAt = diskTombsByName[name]
            let baseline = ledger.items[name]

            // 墓碑检查：若存在删除墓碑，判断最新编辑是否晚于删除时间
            if let deletedAt = diskDeletedAt {
                let latestEdit = max(localShard?.updatedAt ?? .distantPast, diskShard?.updatedAt ?? .distantPast)
                if deletedAt >= latestEdit {
                    deletedNames.append(name)
                    nextLedger.items.removeValue(forKey: name)
                    nextLedger.tombstones[name] = deletedAt
                    if diskShard != nil {
                        try? removeMemoShard(for: name, in: directory)
                    }
                    continue
                } else {
                    try? removeTombstone(for: name, in: directory)
                    nextLedger.tombstones.removeValue(forKey: name)
                }
            }

            switch (localShard, diskShard) {
            case let (local?, disk?):
                let localHash = local.contentFingerprint()
                let diskHash = disk.contentFingerprint()
                if localHash == diskHash {
                    resolved[name] = disk
                    nextLedger.items[name] = VaultSyncEntry(
                        shardFilename: shardFilename(for: name),
                        updatedAt: disk.updatedAt,
                        contentHash: diskHash
                    )
                } else if let baseHash = baseline?.contentHash, baseHash == localHash {
                    // 仅远端修改：直接采纳磁盘版本
                    resolved[name] = disk
                    nextLedger.items[name] = VaultSyncEntry(
                        shardFilename: shardFilename(for: name),
                        updatedAt: disk.updatedAt,
                        contentHash: diskHash
                    )
                } else if let baseHash = baseline?.contentHash, baseHash == diskHash {
                    // 仅本地修改：写回磁盘
                    let written = try writeMemoShard(local, in: directory, key: key, keyVersion: keyVersion)
                    resolved[name] = local
                    nextLedger.items[name] = VaultSyncEntry(
                        shardFilename: written.filename,
                        updatedAt: local.updatedAt,
                        contentHash: written.contentHash
                    )
                } else {
                    // 双方均已修改（并发冲突）：较新版本胜出，较旧版本存为冲突副本
                    let (winner, loser) = local.updatedAt >= disk.updatedAt ? (local, disk) : (disk, local)
                    let writtenWinner = try writeMemoShard(winner, in: directory, key: key, keyVersion: keyVersion)
                    resolved[name] = winner
                    nextLedger.items[name] = VaultSyncEntry(
                        shardFilename: writtenWinner.filename,
                        updatedAt: winner.updatedAt,
                        contentHash: writtenWinner.contentHash
                    )

                    var copy = loser
                    copy.name = "local_conflict_\(UUID().uuidString)"
                    if !copy.tags.contains("sync-conflict") {
                        copy.tags.append("sync-conflict")
                    }
                    if !copy.content.contains("#sync-conflict") {
                        copy.content = copy.content.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n#sync-conflict"
                    }
                    let writtenCopy = try writeMemoShard(copy, in: directory, key: key, keyVersion: keyVersion)
                    resolved[copy.name] = copy
                    conflictCopies.append(copy)
                    nextLedger.items[copy.name] = VaultSyncEntry(
                        shardFilename: writtenCopy.filename,
                        updatedAt: copy.updatedAt,
                        contentHash: writtenCopy.contentHash
                    )
                }

            case let (nil, disk?):
                resolved[name] = disk
                nextLedger.items[name] = VaultSyncEntry(
                    shardFilename: shardFilename(for: name),
                    updatedAt: disk.updatedAt,
                    contentHash: disk.contentFingerprint()
                )

            case let (local?, nil):
                if baseline != nil {
                    // 曾同步过但磁盘文件被另一端删除
                    deletedNames.append(name)
                    nextLedger.items.removeValue(forKey: name)
                } else {
                    // 纯本地新建尚未落盘
                    let written = try writeMemoShard(local, in: directory, key: key, keyVersion: keyVersion)
                    resolved[name] = local
                    nextLedger.items[name] = VaultSyncEntry(
                        shardFilename: written.filename,
                        updatedAt: local.updatedAt,
                        contentHash: written.contentHash
                    )
                }

            case (nil, nil):
                break
            }
        }

        return VaultReconcileResult(
            resolvedShards: Array(resolved.values).sorted { $0.createdAt > $1.createdAt },
            conflictCopies: conflictCopies,
            deletedMemoNames: deletedNames,
            updatedLedger: nextLedger
        )
    }

    // MARK: Encryption State Rewrite (None <-> AES-256-GCM)

    /// 原子切换整个分片仓库的加密状态：先在临时目录完整重写并验证，再一次性替换
    static func rewriteVaultEncryption(
        in directory: URL,
        oldKey: SymmetricKey?,
        newKey: SymmetricKey?,
        newMeta: VaultMeta
    ) throws {
        let fm = FileManager.default
        let stagingDir = directory.appendingPathComponent(".vault-rewrite-\(UUID().uuidString)", isDirectory: true)
        try ensureRestrictedDirectory(at: stagingDir)
        defer { try? fm.removeItem(at: stagingDir) }

        try ensureRestrictedDirectory(at: itemsDirectoryURL(in: stagingDir))
        try ensureRestrictedDirectory(at: blobsDirectoryURL(in: stagingDir))
        try ensureRestrictedDirectory(at: tombstonesDirectoryURL(in: stagingDir))

        let loaded = try loadAll(in: directory, key: oldKey)
        for shard in loaded.shards {
            _ = try writeMemoShard(shard, in: stagingDir, key: newKey, keyVersion: newMeta.keyVersion)
        }
        for tombstone in loaded.tombstones {
            try writeTombstone(tombstone, in: stagingDir, key: newKey, keyVersion: newMeta.keyVersion)
        }

        let blobHashes = listBlobHashes(in: directory)
        for hash in blobHashes {
            let raw = try readBlob(sha256: hash, in: directory, key: oldKey)
            _ = try writeBlob(raw, in: stagingDir, key: newKey, keyVersion: newMeta.keyVersion)
        }

        try writeMeta(newMeta, in: stagingDir)

        // 验证新目录可读且条数一致
        let verified = try loadAll(in: stagingDir, key: newKey)
        guard verified.shards.count == loaded.shards.count,
              verified.tombstones.count == loaded.tombstones.count else {
            throw ShardedVaultError.migrationVerificationFailed(
                expected: loaded.shards.count,
                actual: verified.shards.count
            )
        }

        // 用已验证的 staging 子目录原子替换原目录中的 items / blobs / tombstones / vault.meta
        for subdir in [itemsDirectoryName, blobsDirectoryName, tombstonesDirectoryName] {
            let targetSub = directory.appendingPathComponent(subdir, isDirectory: true)
            let stagedSub = stagingDir.appendingPathComponent(subdir, isDirectory: true)
            if fm.fileExists(atPath: targetSub.path) {
                _ = try fm.replaceItemAt(targetSub, withItemAt: stagedSub)
            } else {
                try fm.moveItem(at: stagedSub, to: targetSub)
            }
        }
        try writeMeta(newMeta, in: directory)
    }

    // MARK: Local-Only Sync Ledger Storage

    private static func ledgerURL(for accountID: UUID) -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport
            .appendingPathComponent("Essays", isDirectory: true)
            .appendingPathComponent("vault-ledgers", isDirectory: true)
            .appendingPathComponent("\(accountID.uuidString).json")
    }

    static func readLedger(for accountID: UUID) -> VaultSyncLedger {
        let url = ledgerURL(for: accountID)
        guard let data = try? Data(contentsOf: url),
              let ledger = try? makeDecoder().decode(VaultSyncLedger.self, from: data) else {
            return .empty()
        }
        return ledger
    }

    static func saveLedger(_ ledger: VaultSyncLedger, for accountID: UUID) {
        let url = ledgerURL(for: accountID)
        try? ensureRestrictedDirectory(at: url.deletingLastPathComponent())
        if let data = try? makeEncoder().encode(ledger) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func deleteLedger(for accountID: UUID) {
        try? FileManager.default.removeItem(at: ledgerURL(for: accountID))
    }
}
