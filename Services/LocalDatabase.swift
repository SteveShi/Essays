import Foundation
import SwiftData

@MainActor
final class LocalDatabase {
    static let shared = LocalDatabase()
    
    private static let storesRootDirectoryName = "Essays"
    
    private(set) var container: ModelContainer
    private(set) var context: ModelContext
    private(set) var activeStoreDirectory: URL
    private(set) var activeLocalAccount: Account?
    private var localVaultFingerprints: [String: String] = [:]
    private var isActivatingStore = false

    /// 本地分片仓库写入变更后的回调（供备份提醒与自动备份防抖调度接入）
    var onLocalVaultMutationsRecorded: ((Account, Int) -> Void)?
    
    private init() {
        let initialDirectory = Self.defaultDirectoryForNoAccount()
        self.activeStoreDirectory = initialDirectory

        do {
            let loadedContainer = try Self.openContainer(storeDirectory: initialDirectory)
            self.container = loadedContainer
            self.context = loadedContainer.mainContext
            cleanDuplicateRelations()
        } catch {
            print("SwiftData init failed for \(initialDirectory.path): \(error)")
            do {
                let config = ModelConfiguration(isStoredInMemoryOnly: true)
                let fallbackContainer = try ModelContainer(
                    for: Memo.self,
                    Attachment.self,
                    Relation.self,
                    Location.self,
                    OutboxTask.self,
                    configurations: config
                )
                self.container = fallbackContainer
                self.context = fallbackContainer.mainContext
                print("Falling back to in-memory store")
            } catch {
                fatalError("Failed to initialize SwiftData completely: \(error)")
            }
        }
    }

    @discardableResult
    func activateStore(for account: Account?) -> Account? {
        if isActivatingStore {
            return account
        }
        var resolved = account

        if var account = resolved {
            let trimmed = account.dataDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                let anotherLocalUsesLegacy = AccountManager.shared.accounts.contains {
                    $0.mode == .local && $0.id != account.id && $0.normalizedDataDirectoryPath == Self.legacyStoreDirectoryURL().standardizedFileURL.path
                }
                if account.mode == .local, !anotherLocalUsesLegacy, Self.legacyStoreFileExists() {
                    account.dataDirectoryPath = Self.legacyStoreDirectoryURL().path
                } else {
                    let defaultDirectory = Self.defaultDirectory(for: account)
                    account.dataDirectoryPath = defaultDirectory.path
                }
                AccountManager.shared.updateAccount(account)
                resolved = account
            } else if account.mode == .remote,
                      let migratedPath = Self.migratedRemoteStorePathIfNeeded(for: account, currentPath: trimmed)
            {
                account.dataDirectoryPath = migratedPath
                AccountManager.shared.updateAccount(account)
                resolved = account
            }
        }

        // 本地模式：使用分片仓库 + 纯内存 SwiftData 投影（零明文 SQLite 落盘）
        if let localAccount = resolved, localAccount.mode == .local {
            let targetDirectory = Self.storeDirectory(for: localAccount)
            if activeLocalAccount?.id == localAccount.id,
               activeStoreDirectory == targetDirectory,
               VaultSessionManager.shared.activeAccount?.id == localAccount.id {
                return VaultSessionManager.shared.activeAccount ?? localAccount
            }

            do {
                isActivatingStore = true
                defer { isActivatingStore = false }

                let activation = VaultSessionManager.shared.activateLocalVault(
                    for: localAccount,
                    directoryURL: targetDirectory
                )
                resolved = activation.account

                let memContainer = try Self.openInMemoryContainer()
                self.container = memContainer
                self.context = memContainer.mainContext
                self.activeLocalAccount = activation.account
                self.activeStoreDirectory = VaultSessionManager.shared.activeVaultURL ?? targetDirectory
                self.localVaultFingerprints = [:]

                if activation.unlockedImmediately {
                    loadActiveLocalVaultIntoCurrentContext()
                }

                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .databaseContainerDidChange, object: nil)
                }
                print("Activated sharded local vault: \(self.activeStoreDirectory.path) (unlocked: \(activation.unlockedImmediately))")
            } catch {
                isActivatingStore = false
                print("Failed to activate sharded local vault: \(error)")
            }

            return resolved
        }

        // 远程模式或无账户：释放本地仓库会话并切回磁盘 SwiftData 缓存库
        VaultSessionManager.shared.deactivateLocalVault()
        activeLocalAccount = nil
        localVaultFingerprints = [:]

        let targetDirectory = Self.storeDirectory(for: resolved)
        guard targetDirectory != activeStoreDirectory else {
            return resolved
        }

        do {
            isActivatingStore = true
            defer { isActivatingStore = false }
            let loadedContainer = try Self.openContainer(storeDirectory: targetDirectory)
            self.container = loadedContainer
            self.context = loadedContainer.mainContext
            self.activeStoreDirectory = targetDirectory
            cleanDuplicateRelations()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .databaseContainerDidChange, object: nil)
            }
            print("Switched SwiftData store: \(targetDirectory.path)")
        } catch {
            isActivatingStore = false
            print("Failed to switch SwiftData store: \(error)")
        }

        return resolved
    }

    private static func openInMemoryContainer() throws -> ModelContainer {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        return try ModelContainer(
            for: Memo.self,
            Attachment.self,
            Relation.self,
            Location.self,
            OutboxTask.self,
            configurations: config
        )
    }

    /// 统一保存入口：远程模式写 SwiftData，本地模式同时写穿到分片仓库并记录变更计数
    func saveContext() throws {
        try context.save()
        if activeLocalAccount != nil {
            flushActiveLocalVaultToDisk()
        }
    }

    /// 解锁或前台同步时从磁盘分片仓库重新装载并协调合并变更
    func reloadActiveLocalVaultFromDisk() {
        guard activeLocalAccount != nil, !VaultSessionManager.shared.requiresUnlockToAccess else {
            return
        }
        do {
            let memContainer = try Self.openInMemoryContainer()
            self.container = memContainer
            self.context = memContainer.mainContext
            self.localVaultFingerprints = [:]
            loadActiveLocalVaultIntoCurrentContext()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .databaseContainerDidChange, object: nil)
                NotificationCenter.default.post(name: .syncCompleted, object: nil)
            }
        } catch {
            print("Failed to reload local vault from disk: \(error)")
        }
    }

    /// 在不重建窗口的情况下协调同步盘中的外部增量变更
    @discardableResult
    func reconcileActiveLocalVaultWithDisk() -> Int {
        guard let account = activeLocalAccount,
              let vaultURL = VaultSessionManager.shared.activeVaultURL,
              !VaultSessionManager.shared.requiresUnlockToAccess else {
            return 0
        }

        flushActiveLocalVaultToDisk()

        let currentMemos = fetchAllMemos()
        var currentShards: [String: VaultMemoShard] = [:]
        for memo in currentMemos {
            currentShards[memo.name] = makeVaultShard(from: memo)
        }

        let ledger = ShardedVaultStore.readLedger(for: account.id)
        let key = VaultSessionManager.shared.currentDEK
        let keyVersion = VaultSessionManager.shared.currentKeyVersion

        do {
            let result = try ShardedVaultStore.reconcileDiskChanges(
                currentShards: currentShards,
                ledger: ledger,
                in: vaultURL,
                key: key,
                keyVersion: keyVersion
            )
            ShardedVaultStore.saveLedger(result.updatedLedger, for: account.id)

            let nextFingerprints = Dictionary(
                uniqueKeysWithValues: result.resolvedShards.map { ($0.name, $0.contentFingerprint()) }
            )
            if nextFingerprints != localVaultFingerprints {
                let memContainer = try Self.openInMemoryContainer()
                self.container = memContainer
                self.context = memContainer.mainContext
                let accountIdentifier = AppState.accountIdentifier(for: account)
                populateContext(with: result.resolvedShards, accountID: accountIdentifier)
                self.localVaultFingerprints = nextFingerprints
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: .databaseContainerDidChange, object: nil)
                    NotificationCenter.default.post(name: .syncCompleted, object: nil)
                }
                return result.resolvedShards.count
            }
        } catch {
            print("Failed to reconcile local vault with disk: \(error)")
        }
        return 0
    }

    /// 锁定时立即清空内存投影容器，防止任何明文驻留内存
    func clearInMemoryLocalVaultProjection() {
        guard activeLocalAccount != nil else { return }
        do {
            let emptyContainer = try Self.openInMemoryContainer()
            self.container = emptyContainer
            self.context = emptyContainer.mainContext
            self.localVaultFingerprints = [:]
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .databaseContainerDidChange, object: nil)
            }
        } catch {
            print("Failed to clear in-memory local vault projection: \(error)")
        }
    }

    /// 将当前内存投影中的所有增量修改、新增与删除写穿到磁盘分片仓库
    func flushActiveLocalVaultToDisk() {
        guard let account = activeLocalAccount,
              let vaultURL = VaultSessionManager.shared.activeVaultURL,
              !VaultSessionManager.shared.requiresUnlockToAccess else {
            return
        }

        let key = VaultSessionManager.shared.currentDEK
        let keyVersion = VaultSessionManager.shared.currentKeyVersion
        context.processPendingChanges()

        let currentMemos = fetchAllMemos()
        var currentByName: [String: Memo] = [:]
        var ledger = ShardedVaultStore.readLedger(for: account.id)
        var mutationCount = 0
        var didExtractInlineBlob = false

        for memo in currentMemos {
            currentByName[memo.name] = memo

            // 将新粘贴/选择的 Base64 附件提取为内容寻址去重 blob，并清空内存 Base64 避免膨胀
            for attachment in memo.attachments {
                if attachment.blobHash == nil, let rawData = attachment.embeddedContentData {
                    if let sha256 = try? ShardedVaultStore.writeBlob(
                        rawData,
                        in: vaultURL,
                        key: key,
                        keyVersion: keyVersion
                    ) {
                        attachment.blobHash = sha256
                        attachment.content = nil
                        if let extLink = attachment.externalLink, extLink.lowercased().hasPrefix("file://") {
                            attachment.externalLink = nil
                        }
                        didExtractInlineBlob = true
                    }
                }
            }

            let shard = makeVaultShard(from: memo)
            let fingerprint = shard.contentFingerprint()
            if localVaultFingerprints[memo.name] != fingerprint {
                do {
                    let written = try ShardedVaultStore.writeMemoShard(
                        shard,
                        in: vaultURL,
                        key: key,
                        keyVersion: keyVersion
                    )
                    try? ShardedVaultStore.removeTombstone(for: memo.name, in: vaultURL)
                    localVaultFingerprints[memo.name] = fingerprint
                    ledger.items[memo.name] = VaultSyncEntry(
                        shardFilename: written.filename,
                        updatedAt: shard.updatedAt,
                        contentHash: written.contentHash
                    )
                    ledger.tombstones.removeValue(forKey: memo.name)
                    mutationCount += 1
                } catch {
                    print("Failed to write memo shard \(memo.name): \(error)")
                }
            }
        }

        let removedNames = Set(localVaultFingerprints.keys).subtracting(currentByName.keys)
        for removedName in removedNames {
            let tombstone = VaultTombstone(
                memoName: removedName,
                deletedAt: Date(),
                deviceID: ledger.deviceID
            )
            try? ShardedVaultStore.writeTombstone(tombstone, in: vaultURL, key: key, keyVersion: keyVersion)
            try? ShardedVaultStore.removeMemoShard(for: removedName, in: vaultURL)
            localVaultFingerprints.removeValue(forKey: removedName)
            ledger.items.removeValue(forKey: removedName)
            ledger.tombstones[removedName] = tombstone.deletedAt
            mutationCount += 1
        }

        if didExtractInlineBlob {
            try? context.save()
        }

        if mutationCount > 0 {
            ShardedVaultStore.saveLedger(ledger, for: account.id)
            onLocalVaultMutationsRecorded?(account, mutationCount)
        }
    }

    private func loadActiveLocalVaultIntoCurrentContext() {
        guard let account = activeLocalAccount,
              let vaultURL = VaultSessionManager.shared.activeVaultURL,
              !VaultSessionManager.shared.requiresUnlockToAccess else {
            return
        }

        let key = VaultSessionManager.shared.currentDEK
        let keyVersion = VaultSessionManager.shared.currentKeyVersion
        let ledger = ShardedVaultStore.readLedger(for: account.id)

        do {
            let result = try ShardedVaultStore.reconcileDiskChanges(
                currentShards: [:],
                ledger: ledger,
                in: vaultURL,
                key: key,
                keyVersion: keyVersion
            )
            ShardedVaultStore.saveLedger(result.updatedLedger, for: account.id)

            let accountIdentifier = AppState.accountIdentifier(for: account)
            populateContext(with: result.resolvedShards, accountID: accountIdentifier)
            localVaultFingerprints = Dictionary(
                uniqueKeysWithValues: result.resolvedShards.map { ($0.name, $0.contentFingerprint()) }
            )
        } catch {
            print("Failed to load local vault shards: \(error)")
        }
    }

    private func populateContext(with shards: [VaultMemoShard], accountID: String) {
        var insertedAttachments = Set<String>()
        var insertedRelations = Set<String>()

        for shard in shards {
            let memo = Memo(
                name: shard.name,
                numericID: shard.numericID,
                content: shard.content,
                createdAt: shard.createdAt,
                updatedAt: shard.updatedAt,
                visibility: MemoVisibility(rawValue: shard.visibilityRaw) ?? .private,
                pinned: shard.pinned,
                state: MemoState(rawValue: shard.stateRaw) ?? .normal,
                tags: shard.tags,
                attachments: [],
                location: nil,
                relations: [],
                accountID: accountID,
                isPendingSync: false,
                spaceName: shard.spaceName,
                parentName: shard.parentName,
                remoteCommentCount: shard.remoteCommentCount
            )
            context.insert(memo)

            if let loc = shard.location {
                let managedLoc = Location(
                    placeholder: loc.placeholder,
                    latitude: loc.latitude,
                    longitude: loc.longitude,
                    parentMemo: memo
                )
                memo.location = managedLoc
            }

            for attr in shard.attachments where insertedAttachments.insert(attr.name).inserted {
                let managedAttr = Attachment(
                    name: attr.name,
                    filename: attr.filename,
                    type: attr.type,
                    size: attr.size,
                    content: nil,
                    blobHash: attr.blobHash,
                    externalLink: Attachment.sanitizedExternalLink(attr.externalLink),
                    createTime: attr.createTime,
                    memoName: attr.memoName ?? shard.name,
                    parentMemo: memo
                )
                memo.attachments.append(managedAttr)
            }

            for rel in shard.relations {
                let relType = Relation.RelationType(rawValue: rel.typeRaw) ?? .unspecified
                let relID = Relation.identifier(memo: rel.memo, relatedMemo: rel.relatedMemo, type: relType)
                guard insertedRelations.insert(relID).inserted else { continue }
                let managedRel = Relation(
                    memo: rel.memo,
                    relatedMemo: rel.relatedMemo,
                    type: relType,
                    parentMemo: memo
                )
                memo.relations.append(managedRel)
            }
        }

        context.processPendingChanges()
        try? context.save()
    }

    private func makeVaultShard(from memo: Memo) -> VaultMemoShard {
        let attachmentRefs = memo.attachments.map { attr in
            VaultAttachmentRef(
                name: attr.name,
                filename: attr.filename,
                type: attr.type,
                size: attr.size,
                blobHash: attr.blobHash,
                externalLink: Attachment.sanitizedExternalLink(attr.externalLink),
                createTime: attr.createTime,
                memoName: attr.memoName ?? memo.name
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
        return VaultMemoShard(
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
    }

    private static func openContainer(storeDirectory: URL) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
        let storeURL = storeDirectory.appendingPathComponent("Essays.store")
        let config = ModelConfiguration(url: storeURL)
        return try ModelContainer(
            for: Memo.self,
            Attachment.self,
            Relation.self,
            Location.self,
            OutboxTask.self,
            configurations: config
        )
    }

    private static func storeDirectory(for account: Account?) -> URL {
        if let account {
            let trimmed = account.dataDirectoryPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty {
                let url = URL(fileURLWithPath: trimmed, isDirectory: true)

                // 安全验证：阻止明显危险的系统路径
                let canonical = url.standardized.path
                let dangerousPaths = [
                    "/System",
                    "/Library/System",
                    "/private/var/db",
                    "/private/var/root",
                    "/bin",
                    "/sbin",
                    "/usr/bin",
                    "/usr/sbin"
                ]

                for dangerousPath in dangerousPaths {
                    if canonical.hasPrefix(dangerousPath) {
                        print("⚠️ Security: Rejected dangerous system path: \(canonical)")
                        print("   System directories are not allowed for database storage")
                        return defaultDirectory(for: account)
                    }
                }

                return url
            }
            return defaultDirectory(for: account)
        }
        return defaultDirectoryForNoAccount()
    }

    private static func defaultDirectory(for account: Account) -> URL {
        let root = storesRootDirectoryURL()
        if account.mode == .local {
            return root
                .appendingPathComponent("local", isDirectory: true)
                .appendingPathComponent(account.id.uuidString, isDirectory: true)
        }

        let folderName = remoteAccountFolderName(for: account)
        return root.appendingPathComponent(folderName, isDirectory: true)
    }

    private static func defaultDirectoryForNoAccount() -> URL {
        storesRootDirectoryURL()
            .appendingPathComponent("anonymous", isDirectory: true)
    }

    private static func storesRootDirectoryURL() -> URL {
        let appSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupportURL.appendingPathComponent(storesRootDirectoryName, isDirectory: true)
    }

    private static func remoteAccountFolderName(for account: Account) -> String {
        let rawName = account.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let sanitizedScalars = rawName.unicodeScalars.map { invalid.contains($0) ? "_" : Character($0) }
        let sanitized = String(sanitizedScalars)
            .replacingOccurrences(of: "\n", with: "_")
            .replacingOccurrences(of: "\r", with: "_")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))

        if !sanitized.isEmpty {
            return sanitized
        }
        return account.id.uuidString
    }

    private static func migratedRemoteStorePathIfNeeded(for account: Account, currentPath: String) -> String? {
        let legacyRemoteRoot = storesRootDirectoryURL()
            .appendingPathComponent("remote", isDirectory: true).path
        guard currentPath.hasPrefix(legacyRemoteRoot) else {
            return nil
        }

        let targetURL = defaultDirectory(for: account)
        let targetPath = targetURL.path
        guard currentPath != targetPath else {
            return nil
        }

        let currentURL = URL(fileURLWithPath: currentPath, isDirectory: true)
        do {
            if FileManager.default.fileExists(atPath: currentURL.path),
               !FileManager.default.fileExists(atPath: targetURL.path) {
                try FileManager.default.createDirectory(
                    at: targetURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try FileManager.default.moveItem(at: currentURL, to: targetURL)
            }
            return targetPath
        } catch {
            print("Failed to migrate remote store path from \(currentPath) to \(targetPath): \(error)")
            return nil
        }
    }

    private static func legacyStoreDirectoryURL() -> URL {
        let appSupportURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupportURL.appendingPathComponent("Essays", isDirectory: true)
    }

    private static func legacyStoreFileExists() -> Bool {
        let legacyStore = legacyStoreDirectoryURL().appendingPathComponent("Essays.store")
        return FileManager.default.fileExists(atPath: legacyStore.path)
    }
    
    /// Deletes the Essays directory and all its contents (Essays.store, Essays.store-shm, etc.)
    static func hardReset(databaseURL: URL) {
        do {
            try FileManager.default.removeItem(at: databaseURL)
            print("Database hard reset successful.")
        } catch {
            print("Failed to perform database hard reset: \(error)")
        }
    }
    
    /// Scans for and removes duplicate Relation records that might violate unique constraints
    private func cleanDuplicateRelations() {
        print("Starting Relation cleanup...")
        do {
            let descriptor = FetchDescriptor<Relation>()
            let allRelations = try context.fetch(descriptor)
            
            var seenIDs = Set<String>()
            var duplicatesFound = 0
            
            for relation in allRelations {
                if seenIDs.contains(relation.relationID) {
                    // Explicitly remove from parent relationship to avoid zombie references in memory
                    if let parent = relation.parentMemo {
                        parent.relations.removeAll { $0 === relation }
                    }
                    context.delete(relation)
                    duplicatesFound += 1
                } else {
                    seenIDs.insert(relation.relationID)
                }
            }
            
            if duplicatesFound > 0 {
                print("Cleaned up \(duplicatesFound) duplicate relations")
                try context.save()
                // Force SwiftData to process the deletions and update the relationship graph
                context.processPendingChanges()
            }
        } catch {
            print("Cleanup error: \(error)")
            // If this fails due to unique constraint crash, we'll likely hit the crash loop handler next boot.
        }
    }
    
    /// Full snapshot sync from server.
    /// Deletes local memos that are no longer in incoming list.
    func syncMemosSnapshot(_ incomingMemos: [Memo]) -> [Memo] {
        return syncMemos(incomingMemos, removeMissingLocalMemos: true)
    }

    /// Account-scoped full snapshot sync from server.
    /// Only deletes memos belonging to the specific account.
    func syncMemosSnapshot(_ incomingMemos: [Memo], forAccountID accountID: String) -> [Memo] {
        let normalizedAccountID = accountID.trimmingCharacters(in: .whitespacesAndNewlines)
        let incomingNames = Set(incomingMemos.map { $0.name })
        let allLocalMemos = fetchAllMemos()

        for localMemo in allLocalMemos
            where localMemo.accountID == normalizedAccountID && !incomingNames.contains(localMemo.name)
        {
            context.delete(localMemo)
        }

        context.processPendingChanges()
        _ = syncMemos(incomingMemos, removeMissingLocalMemos: false)
        if activeLocalAccount != nil {
            flushActiveLocalVaultToDisk()
        }
        return fetchMemos(forAccountID: normalizedAccountID)
    }
    
    /// Incremental upsert.
    /// Only creates/updates incoming memos and never deletes other local data.
    func upsertMemos(_ incomingMemos: [Memo]) -> [Memo] {
        return syncMemos(incomingMemos, removeMissingLocalMemos: false)
    }

    @discardableResult
    func importMemos(_ incomingMemos: [Memo], forAccountID accountID: String, replaceExisting: Bool) -> [Memo] {
        let normalizedAccountID = accountID.trimmingCharacters(in: .whitespacesAndNewlines)

        if replaceExisting {
            for memo in fetchMemos(forAccountID: normalizedAccountID) {
                context.delete(memo)
            }
            context.processPendingChanges()
        }

        for memo in incomingMemos {
            memo.accountID = normalizedAccountID
            for attachment in memo.attachments {
                attachment.parentMemo = memo
                attachment.memoName = memo.name
            }
            memo.location?.parentMemo = memo
            for relation in memo.relations {
                relation.parentMemo = memo
            }
        }

        _ = syncMemos(incomingMemos, removeMissingLocalMemos: false)
        if activeLocalAccount != nil {
            flushActiveLocalVaultToDisk()
        }
        return fetchMemos(forAccountID: normalizedAccountID)
    }
    
    /// Backward-compatible wrapper.
    /// Keep old callsites working while avoiding accidental behavior change.
    func saveMemos(_ incomingMemos: [Memo]) -> [Memo] {
        return syncMemosSnapshot(incomingMemos)
    }
    
    private func syncMemos(_ incomingMemos: [Memo], removeMissingLocalMemos: Bool) -> [Memo] {
        if removeMissingLocalMemos {
            let incomingNames = Set(incomingMemos.map { $0.name })
            let allLocalMemos = fetchAllMemos()
            
            for localMemo in allLocalMemos where !incomingNames.contains(localMemo.name) {
                context.delete(localMemo)
            }
            
            // Process deletes before rebuilding maps.
            context.processPendingChanges()
        }
        
        // Build maps from current state.
        let remainingMemos = fetchAllMemos()
        let allLocalAttachments = (try? context.fetch(FetchDescriptor<Attachment>())) ?? []
        let allLocalRelations = (try? context.fetch(FetchDescriptor<Relation>())) ?? []
        
        var localMemosByName = Dictionary(remainingMemos.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var localAttachmentsByName = Dictionary(allLocalAttachments.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        var localRelationsByID = Dictionary(allLocalRelations.map { ($0.relationID, $0) }, uniquingKeysWith: { first, _ in first })
        
        // 3. Upsert incoming memos
        for incomingMemo in incomingMemos {
            if let existing = localMemosByName[incomingMemo.name] {
                // Update existing
                transferData(to: existing, 
                            from: incomingMemo, 
                            attachments: incomingMemo.attachments, 
                            relations: incomingMemo.relations, 
                            location: incomingMemo.location, 
                            attachmentsMap: &localAttachmentsByName, 
                            relationsMap: &localRelationsByID)
            } else {
                // 🚨 CRITICAL: Use 'Naked Insertion' to prevent bulk insert of unmanaged trees.
                let unmanagedAttachments = incomingMemo.attachments
                let unmanagedRelations = incomingMemo.relations
                let unmanagedLocation = incomingMemo.location
                
                // Strip to make it naked before insertion
                incomingMemo.attachments = []
                incomingMemo.relations = []
                incomingMemo.location = nil
                
                context.insert(incomingMemo)
                localMemosByName[incomingMemo.name] = incomingMemo
                
                // Use a dedicated helper that takes the naked managed object and the unmanaged data
                transferData(to: incomingMemo, 
                            from: incomingMemo, // still source of simple properties
                            attachments: unmanagedAttachments, 
                            relations: unmanagedRelations, 
                            location: unmanagedLocation,
                            attachmentsMap: &localAttachmentsByName,
                            relationsMap: &localRelationsByID)
            }
        }
        
        // Finalize state
        context.processPendingChanges()
        try? context.save()
        
        // Return the final state from the database
        return fetchAllMemos()
    }
    
    /// Core logic to transfer data from a template (managed or unmanaged) to a target managed memo.
    /// This ensures we only use managed instances from our maps or create new ones from scratch.
    private func transferData(to target: Memo, 
                            from source: Memo,
                            attachments: [Attachment],
                            relations: [Relation],
                            location: Location?,
                            attachmentsMap: inout [String: Attachment],
                            relationsMap: inout [String: Relation]) {
        target.content = source.content
        target.numericID = source.numericID
        target.createdAt = source.createdAt
        target.updatedAt = source.updatedAt
        target.pinned = source.pinned
        target.visibility = source.visibility
        target.state = source.state
        target.tags = source.tags
        target.accountID = source.accountID
        target.isPendingSync = source.isPendingSync
        target.spaceName = source.spaceName
        target.parentName = source.parentName
        target.remoteCommentCount = source.remoteCommentCount
        
        // Update Location (1-to-1)
        if let incomingLoc = location {
            if let targetLoc = target.location {
                targetLoc.latitude = incomingLoc.latitude
                targetLoc.longitude = incomingLoc.longitude
                targetLoc.placeholder = incomingLoc.placeholder
            } else {
                // Create a completely new managed Location instance
                let newLoc = Location(placeholder: incomingLoc.placeholder, 
                                     latitude: incomingLoc.latitude, 
                                     longitude: incomingLoc.longitude,
                                     parentMemo: target)
                target.location = newLoc
            }
        } else {
            target.location = nil
        }
        
        // Update Attachments (Global Upsert)
        var finalAttachments: [Attachment] = []
        for incomingAttr in attachments {
            if let existingAttr = attachmentsMap[incomingAttr.name] {
                // Reuse existing object
                existingAttr.filename = incomingAttr.filename
                existingAttr.type = incomingAttr.type
                existingAttr.size = incomingAttr.size
                existingAttr.content = incomingAttr.content
                existingAttr.blobHash = incomingAttr.blobHash
                existingAttr.externalLink = incomingAttr.externalLink
                existingAttr.createTime = incomingAttr.createTime
                existingAttr.memoName = target.name
                existingAttr.parentMemo = target
                finalAttachments.append(existingAttr)
            } else {
                // Create a completely new managed Attachment instance
                let newAttr = Attachment(name: incomingAttr.name, 
                                       filename: incomingAttr.filename, 
                                       type: incomingAttr.type, 
                                       size: incomingAttr.size, 
                                       content: incomingAttr.content, 
                                       blobHash: incomingAttr.blobHash,
                                       externalLink: incomingAttr.externalLink, 
                                       createTime: incomingAttr.createTime, 
                                       memoName: target.name,
                                       parentMemo: target)
                attachmentsMap[incomingAttr.name] = newAttr
                finalAttachments.append(newAttr)
            }
        }
        target.attachments = finalAttachments
        
        // Update Relations (Global Upsert)
        var finalRelations: [Relation] = []
        for incomingRel in relations {
            if let existingRel = relationsMap[incomingRel.relationID] {
                existingRel.memo = incomingRel.memo
                existingRel.relatedMemo = incomingRel.relatedMemo
                existingRel.type = incomingRel.type
                existingRel.parentMemo = target
                finalRelations.append(existingRel)
            } else {
                // Create a completely new managed Relation instance
                let newRel = Relation(memo: incomingRel.memo, 
                                    relatedMemo: incomingRel.relatedMemo, 
                                    type: incomingRel.type, 
                                    parentMemo: target)
                relationsMap[incomingRel.relationID] = newRel
                finalRelations.append(newRel)
            }
        }
        target.relations = finalRelations
    }

    func syncReferenceRelations(for memo: Memo, content: String) {
        guard memo.modelContext != nil else { return }
        let referencedMemoNames = Set(MemoUtility.extractReferencedMemoNames(from: content))
        let memoName = memo.name
        let referenceType = Relation.RelationType.reference.rawValue
        let descriptor = FetchDescriptor<Relation>(
            predicate: #Predicate<Relation> { relation in
                relation.typeRaw == referenceType && relation.memo == memoName
            }
        )
        let existingOutgoingReferences = (try? context.fetch(descriptor)) ?? []
        let existingRelatedNames = Set(existingOutgoingReferences.map(\.relatedMemo))

        for relation in existingOutgoingReferences where !referencedMemoNames.contains(relation.relatedMemo) {
            relation.parentMemo?.relations.removeAll { $0 === relation }
            context.delete(relation)
        }

        for relatedMemoName in referencedMemoNames
        where relatedMemoName != memoName && !existingRelatedNames.contains(relatedMemoName) {
            let relation = Relation(
                memo: memoName,
                relatedMemo: relatedMemoName,
                type: .reference,
                parentMemo: memo
            )
            context.insert(relation)
            memo.relations.append(relation)
        }
    }
    
    func fetchAllMemos() -> [Memo] {
        let descriptor = FetchDescriptor<Memo>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    func fetchMemos(forAccountID accountID: String) -> [Memo] {
        let normalized = accountID.trimmingCharacters(in: .whitespacesAndNewlines)
        let allMemos = fetchAllMemos()

        if normalized == "local" || normalized.hasPrefix("local:") {
            return allMemos.filter { memo in
                let memoAcc = memo.accountID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return memo.name.hasPrefix("local_")
                    || memoAcc == "local"
                    || memoAcc == normalized
                    || memoAcc.isEmpty
            }
        }

        return allMemos.filter { memo in
            guard let memoAccountID = memo.accountID?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !memoAccountID.isEmpty,
                  memoAccountID != "local",
                  !memoAccountID.hasPrefix("local:")
            else {
                return false
            }

            return AppState.normalizedRemoteAccountID(from: memoAccountID)
                == AppState.normalizedRemoteAccountID(from: normalized)
        }
    }
    
    func deleteMemo(_ memo: Memo) {
        context.delete(memo)
        try? context.save()
        if activeLocalAccount != nil {
            flushActiveLocalVaultToDisk()
        }
    }

    func deleteMemo(named memoName: String) {
        let descriptor = FetchDescriptor<Memo>(
            predicate: #Predicate<Memo> { memo in
                memo.name == memoName
            }
        )
        guard let memo = try? context.fetch(descriptor).first else { return }
        deleteMemo(memo)
    }
    
    // MARK: - Outbox Tasks
    
    @MainActor
    func fetchOutboxTasks() throws -> [OutboxTask] {
        let descriptor = FetchDescriptor<OutboxTask>(sortBy: [SortDescriptor(\.createdAt)])
        return try context.fetch(descriptor)
    }
    
    @MainActor
    func deleteOutboxTask(_ task: OutboxTask) {
        context.delete(task)
        try? context.save()
    }
    
    @MainActor
    func replaceLocalMemoId(oldId: String, newMemo: Memo) {
        // Find by name (since numericID might be empty for pending)
        let descriptor = FetchDescriptor<Memo>(predicate: #Predicate { $0.name == oldId })
        if let existing = try? context.fetch(descriptor).first {
            existing.numericID = newMemo.numericID
            existing.name = newMemo.name
            existing.createdAt = newMemo.createdAt
            existing.updatedAt = newMemo.updatedAt
            existing.spaceName = newMemo.spaceName
            existing.parentName = newMemo.parentName
            existing.remoteCommentCount = newMemo.remoteCommentCount
            if existing.accountID == nil || existing.accountID?.isEmpty == true {
                existing.accountID = AccountManager.shared.activeAccount.map {
                    AppState.accountIdentifier(for: $0)
                } ?? "local"
            }
            existing.isPendingSync = false
            for attachment in existing.attachments {
                attachment.memoName = newMemo.name
            }

            updateRelationsReplacingMemoName(oldId: oldId, newId: newMemo.name, parentMemo: existing)
            
            // Keep pending outbox tasks pointing to the new server ID.
            let taskDescriptor = FetchDescriptor<OutboxTask>(predicate: #Predicate<OutboxTask> { $0.memoId == oldId })
            if let relatedTasks = try? context.fetch(taskDescriptor) {
                for task in relatedTasks where task.state != .completed {
                    task.memoId = newMemo.name
                }
            }
            
            // Critical: Ensure the update is pushed to the persistent store immediately
            try? context.save()
            
            // Notify UI that an ID has changed
            NotificationCenter.default.post(name: .syncCompleted, object: nil)
        }
    }

    private func updateRelationsReplacingMemoName(oldId: String, newId: String, parentMemo: Memo) {
        let descriptor = FetchDescriptor<Relation>(
            predicate: #Predicate<Relation> { relation in
                relation.memo == oldId || relation.relatedMemo == oldId
            }
        )
        let affectedRelations = (try? context.fetch(descriptor)) ?? []

        for relation in affectedRelations {
            let nextMemo = relation.memo == oldId ? newId : relation.memo
            let nextRelatedMemo = relation.relatedMemo == oldId ? newId : relation.relatedMemo
            let nextID = Relation.identifier(
                memo: nextMemo,
                relatedMemo: nextRelatedMemo,
                type: relation.type
            )

            let duplicateDescriptor = FetchDescriptor<Relation>(
                predicate: #Predicate<Relation> { candidate in
                    candidate.relationID == nextID
                }
            )
            let duplicate = (try? context.fetch(duplicateDescriptor))?
                .first { $0 !== relation }

            if let duplicate {
                relation.parentMemo?.relations.removeAll { $0 === relation }
                context.delete(relation)
                if duplicate.memo == newId {
                    duplicate.parentMemo = parentMemo
                    if !parentMemo.relations.contains(where: { $0 === duplicate }) {
                        parentMemo.relations.append(duplicate)
                    }
                }
                continue
            }

            relation.memo = nextMemo
            relation.relatedMemo = nextRelatedMemo
            relation.relationID = nextID
            if nextMemo == newId {
                relation.parentMemo = parentMemo
                if !parentMemo.relations.contains(where: { $0 === relation }) {
                    parentMemo.relations.append(relation)
                }
            }
        }
    }
    
    @MainActor
    func deletePendingOutboxTasks(forMemoId memoId: String) {
        let descriptor = FetchDescriptor<OutboxTask>(predicate: #Predicate<OutboxTask> { $0.memoId == memoId })
        guard let tasks = try? context.fetch(descriptor) else { return }
        for task in tasks where task.state != .completed {
            context.delete(task)
        }
        try? context.save()
    }

    @MainActor
    func purgeLocalOutboxTasks() {
        let descriptor = FetchDescriptor<OutboxTask>()
        guard let tasks = try? context.fetch(descriptor) else { return }
        for task in tasks {
            if let memoId = task.memoId, memoId.hasPrefix("local_") {
                context.delete(task)
                continue
            }

            if task.type == .createMemo,
               let payload = try? JSONDecoder().decode(MemoPayload.self, from: task.payload),
               payload.accountID == "local"
            {
                context.delete(task)
                continue
            }

            if task.type == .updateMemo,
               let payload = try? JSONDecoder().decode(MemoPayload.self, from: task.payload),
               payload.accountID == "local"
            {
                context.delete(task)
                continue
            }

            if task.type == .togglePinMemo,
               let payload = try? JSONDecoder().decode(TogglePinPayload.self, from: task.payload),
               payload.accountID == "local"
            {
                context.delete(task)
                continue
            }

            if let payload = try? JSONDecoder().decode(SimpleMemoPayload.self, from: task.payload),
               payload.accountID == "local"
            {
                context.delete(task)
                continue
            }

            // No account marker and no resolvable memo: treat as orphan task and drop.
            if task.memoId == nil {
                let memoPayload = try? JSONDecoder().decode(MemoPayload.self, from: task.payload)
                let togglePayload = try? JSONDecoder().decode(TogglePinPayload.self, from: task.payload)
                let simplePayload = try? JSONDecoder().decode(SimpleMemoPayload.self, from: task.payload)
                let hasAccountHint = memoPayload?.accountID != nil
                    || togglePayload?.accountID != nil
                    || simplePayload?.accountID != nil
                if !hasAccountHint {
                    context.delete(task)
                }
            }
        }
        try? context.save()
    }
}
