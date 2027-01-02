import CryptoKit
import Foundation
import Observation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// 自动锁定超时选项（秒）；-1 表示永不自动锁定，0 表示切后台/休眠立即锁定
enum VaultAutoLockDuration: Int, CaseIterable, Identifiable, Sendable {
    case immediate = 0
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case thirtyMinutes = 1800
    case never = -1

    var id: Int { rawValue }

    var localizedTitle: String {
        switch self {
        case .immediate:
            return String(localized: "Immediately", comment: "Auto-lock duration: immediately")
        case .oneMinute:
            return String(localized: "1 Minute", comment: "Auto-lock duration: 1 minute")
        case .fiveMinutes:
            return String(localized: "5 Minutes", comment: "Auto-lock duration: 5 minutes")
        case .fifteenMinutes:
            return String(localized: "15 Minutes", comment: "Auto-lock duration: 15 minutes")
        case .thirtyMinutes:
            return String(localized: "30 Minutes", comment: "Auto-lock duration: 30 minutes")
        case .never:
            return String(localized: "Never", comment: "Auto-lock duration: never")
        }
    }
}

/// 管理多本地分片仓库的激活、书签访问、加密锁屏状态、内存 DEK 与附件解密缓存
@MainActor
@Observable
final class VaultSessionManager {
    static let shared = VaultSessionManager()

    private static let autoLockDurationKey = "Essays.vault.autoLockDuration"

    private(set) var activeAccount: Account?
    private(set) var activeVaultURL: URL?
    private(set) var activeMeta: VaultMeta?
    private(set) var isLocked: Bool = false
    private(set) var lastVaultError: String?

    /// 解锁态内存中保存的 256-bit DEK；锁定或切出账户时立即清零置空
    private var sessionDEK: SymmetricKey?
    private var activeSecurityScopedURL: URL?

    /// 解密后的附件内存缓存（仅在进程内存中存在，锁定时清空）
    private let blobMemoryCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 120
        cache.totalCostLimit = 96 * 1024 * 1024
        return cache
    }()

    /// 受限 0700 临时预览目录（供 QuickLook 预览附件，锁定时立即销毁）
    private var previewScratchDirectory: URL?

    private var lastActivityAt: Date = Date()
    private var backgroundEnteredAt: Date?
    private var idleCheckTimer: Timer?
    private var systemObservers: [NSObjectProtocol] = []

    var autoLockDuration: VaultAutoLockDuration {
        get {
            let raw = UserDefaults.standard.object(forKey: Self.autoLockDurationKey) as? Int
                ?? VaultAutoLockDuration.fifteenMinutes.rawValue
            return VaultAutoLockDuration(rawValue: raw) ?? .fifteenMinutes
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Self.autoLockDurationKey)
        }
    }

    var isActiveVaultEncrypted: Bool {
        activeMeta?.isEncrypted ?? (activeAccount?.isVaultEncrypted ?? false)
    }

    var currentDEK: SymmetricKey? {
        isLocked ? nil : sessionDEK
    }

    var currentKeyVersion: UInt32 {
        activeMeta?.keyVersion ?? 1
    }

    /// 严格隐私模式：判断当前活跃仓库是否处于加密且锁定状态
    var requiresUnlockToAccess: Bool {
        activeAccount?.mode == .local && isActiveVaultEncrypted && isLocked
    }

    var isBiometricUnlockEnabledForActiveVault: Bool {
        guard let account = activeAccount, account.mode == .local, isActiveVaultEncrypted else {
            return false
        }
        return KeychainManager.hasVaultKey(for: account.id)
    }

    private init() {
        setupSystemLifecycleObservers()
        startIdleLockTimer()
    }

    // MARK: - Bookmark Helpers (macOS & iOS)

    static func makeFolderBookmark(for url: URL) -> Data? {
        #if os(macOS)
        if let scoped = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            return scoped
        }
        return try? url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #else
        return try? url.bookmarkData(
            options: [.minimalBookmark],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        #endif
    }

    static func resolveFolderBookmark(_ data: Data) -> (url: URL, refreshedBookmark: Data?)? {
        var isStale = false
        #if os(macOS)
        if let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) {
            let refreshed = isStale ? makeFolderBookmark(for: url) : nil
            return (url, refreshed)
        }
        if let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) {
            let refreshed = isStale ? makeFolderBookmark(for: url) : nil
            return (url, refreshed)
        }
        return nil
        #else
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }
        let refreshed = isStale ? makeFolderBookmark(for: url) : nil
        return (url, refreshed)
        #endif
    }

    // MARK: - Vault Activation & Deactivation

    /// 激活一个本地仓库：解析目录书签、执行旧库迁移、读取 vault.meta；若已加密则进入锁定态
    @discardableResult
    func activateLocalVault(for account: Account, directoryURL: URL) -> (account: Account, unlockedImmediately: Bool) {
        releaseCurrentVaultSession()

        var updatedAccount = account
        var targetURL = directoryURL

        if let bookmark = account.bookmarkData,
           let resolved = Self.resolveFolderBookmark(bookmark) {
            targetURL = resolved.url
            updatedAccount.dataDirectoryPath = targetURL.path
            if let refreshed = resolved.refreshedBookmark {
                updatedAccount.bookmarkData = refreshed
            }
        }

        if targetURL.startAccessingSecurityScopedResource() {
            activeSecurityScopedURL = targetURL
        }

        do {
            // 若旧版 Essays.store 存在，自动无损迁移到分片仓库
            _ = try LocalVaultMigrator.migrateLegacyStoreIfNeeded(in: targetURL, vaultID: updatedAccount.id)
            let meta = try ShardedVaultStore.ensureInitialized(in: targetURL, vaultID: updatedAccount.id)

            activeAccount = updatedAccount
            activeVaultURL = targetURL
            activeMeta = meta
            lastVaultError = nil
            lastActivityAt = Date()

            if updatedAccount.isVaultEncrypted != meta.isEncrypted {
                updatedAccount.isVaultEncrypted = meta.isEncrypted
                AccountManager.shared.updateAccount(updatedAccount)
            }

            if meta.isEncrypted {
                sessionDEK = nil
                isLocked = true
                // 严格模式：加密仓库立即清空明文 Widget 快照
                WidgetSnapshotService.setEncryptedLockedState()
                return (updatedAccount, false)
            } else {
                sessionDEK = nil
                isLocked = false
                return (updatedAccount, true)
            }
        } catch {
            activeAccount = updatedAccount
            activeVaultURL = targetURL
            activeMeta = nil
            isLocked = updatedAccount.isVaultEncrypted
            lastVaultError = error.localizedDescription
            return (updatedAccount, !updatedAccount.isVaultEncrypted)
        }
    }

    /// 切换到远程账户或登出时释放当前本地仓库会话与全部敏感内存
    func deactivateLocalVault() {
        releaseCurrentVaultSession()
    }

    private func releaseCurrentVaultSession() {
        sessionDEK = nil
        isLocked = false
        activeAccount = nil
        activeVaultURL = nil
        activeMeta = nil
        lastVaultError = nil
        purgeDecryptedCaches()
        if let scoped = activeSecurityScopedURL {
            scoped.stopAccessingSecurityScopedResource()
            activeSecurityScopedURL = nil
        }
    }

    // MARK: - Lock / Unlock

    func recordUserActivity() {
        lastActivityAt = Date()
    }

    func lockCurrentVault() {
        guard let account = activeAccount, account.mode == .local, isActiveVaultEncrypted else {
            return
        }
        guard !isLocked || sessionDEK != nil else { return }

        sessionDEK = nil
        isLocked = true
        purgeDecryptedCaches()
        WidgetSnapshotService.setEncryptedLockedState()
        LocalDatabase.shared.clearInMemoryLocalVaultProjection()
        NotificationCenter.default.post(name: .vaultDidLock, object: account.id)
    }

    func unlockWithPassword(_ password: String) throws {
        guard let meta = activeMeta, let account = activeAccount else {
            throw VaultCryptoError.invalidMetadata
        }
        guard meta.isEncrypted, let slot = meta.passwordSlot else {
            isLocked = false
            return
        }
        let dek = try VaultCrypto.unwrapDEK(
            slot: slot,
            secret: password,
            iterations: meta.kdfIterations,
            slotLabel: "password"
        )
        completeUnlock(with: dek, for: account)
    }

    func unlockWithRecoveryKey(_ rawRecoveryKey: String) throws {
        guard let meta = activeMeta, let account = activeAccount else {
            throw VaultCryptoError.invalidMetadata
        }
        guard meta.isEncrypted, let slot = meta.recoverySlot else {
            throw VaultCryptoError.invalidRecoveryKey
        }
        let normalized = VaultCrypto.normalizeRecoveryKey(rawRecoveryKey)
        let dek = try VaultCrypto.unwrapDEK(
            slot: slot,
            secret: normalized,
            iterations: meta.kdfIterations,
            slotLabel: "recovery"
        )
        completeUnlock(with: dek, for: account)
    }

    func unlockWithBiometrics() async throws {
        guard let account = activeAccount, account.mode == .local, isActiveVaultEncrypted else {
            return
        }
        let reason = String(
            localized: "Unlock your encrypted Essays local vault",
            comment: "Touch ID / Face ID prompt to unlock local vault"
        )
        guard let dekData = try await KeychainManager.loadVaultKey(for: account.id, localizedReason: reason),
              dekData.count == 32 else {
            throw VaultCryptoError.decryptionFailed
        }
        let dek = SymmetricKey(data: dekData)
        // 验证 DEK 与当前仓库可读性一致
        if let vaultURL = activeVaultURL {
            _ = try ShardedVaultStore.loadAll(in: vaultURL, key: dek)
        }
        completeUnlock(with: dek, for: account)
    }

    private func completeUnlock(with dek: SymmetricKey, for account: Account) {
        sessionDEK = dek
        isLocked = false
        lastActivityAt = Date()
        lastVaultError = nil
        LocalDatabase.shared.reloadActiveLocalVaultFromDisk()
        NotificationCenter.default.post(name: .vaultDidUnlock, object: account.id)
    }

    // MARK: - Enable / Disable / Rotate Encryption

    /// 为当前活跃的未加密本地仓库启用 AES-256-GCM 静态加密，返回一次性恢复密钥供用户妥善保管
    func enableEncryption(password: String, enableBiometrics: Bool) throws -> String {
        guard var account = activeAccount, account.mode == .local, let vaultURL = activeVaultURL else {
            throw VaultCryptoError.invalidMetadata
        }
        guard !password.isEmpty else {
            throw VaultCryptoError.invalidPassword
        }

        // 先将内存改动全部刷盘
        LocalDatabase.shared.flushActiveLocalVaultToDisk()

        let dek = VaultCrypto.generateDEK()
        let recoveryKey = try VaultCrypto.generateRecoveryKey()
        let normalizedRecovery = VaultCrypto.normalizeRecoveryKey(recoveryKey)

        let passwordSlot = try VaultCrypto.wrapDEK(
            dek,
            secret: password,
            iterations: VaultCrypto.defaultKDFIterations,
            slotLabel: "password"
        )
        let recoverySlot = try VaultCrypto.wrapDEK(
            dek,
            secret: normalizedRecovery,
            iterations: VaultCrypto.defaultKDFIterations,
            slotLabel: "recovery"
        )

        let now = Date()
        let newMeta = VaultMeta(
            schemaVersion: 1,
            vaultID: activeMeta?.vaultID ?? account.id,
            createdAt: activeMeta?.createdAt ?? now,
            updatedAt: now,
            encryptionMode: .aes256GCM,
            keyVersion: (activeMeta?.keyVersion ?? 0) + 1,
            kdfIterations: VaultCrypto.defaultKDFIterations,
            passwordSlot: passwordSlot,
            recoverySlot: recoverySlot
        )

        try ShardedVaultStore.rewriteVaultEncryption(
            in: vaultURL,
            oldKey: nil,
            newKey: dek,
            newMeta: newMeta
        )

        activeMeta = newMeta
        sessionDEK = dek
        isLocked = false
        account.isVaultEncrypted = true
        activeAccount = account
        AccountManager.shared.updateAccount(account)

        if enableBiometrics {
            try? KeychainManager.saveVaultKey(VaultCrypto.symmetricKeyData(dek), for: account.id)
        } else {
            try? KeychainManager.deleteVaultKey(for: account.id)
        }

        // 严格模式：开启加密立即清空明文 Widget 快照
        WidgetSnapshotService.setEncryptedLockedState()
        return recoveryKey
    }

    /// 更改主密码（仅重包 DEK，无需重加密全库分片）
    func changePassword(currentPassword: String, newPassword: String) throws {
        guard let vaultURL = activeVaultURL, var meta = activeMeta, meta.isEncrypted else {
            throw VaultCryptoError.invalidMetadata
        }
        guard !newPassword.isEmpty, let slot = meta.passwordSlot else {
            throw VaultCryptoError.invalidPassword
        }

        let dek = try VaultCrypto.unwrapDEK(
            slot: slot,
            secret: currentPassword,
            iterations: meta.kdfIterations,
            slotLabel: "password"
        )
        let nextSlot = try VaultCrypto.wrapDEK(
            dek,
            secret: newPassword,
            iterations: meta.kdfIterations,
            slotLabel: "password"
        )
        meta.passwordSlot = nextSlot
        meta.updatedAt = Date()
        try ShardedVaultStore.writeMeta(meta, in: vaultURL)
        activeMeta = meta
        sessionDEK = dek
    }

    /// 使用恢复密钥重置主密码（并轮换生成新恢复密钥）
    func resetPasswordWithRecoveryKey(_ rawRecoveryKey: String, newPassword: String) throws -> String {
        guard let vaultURL = activeVaultURL, var meta = activeMeta, meta.isEncrypted,
              let recoverySlot = meta.recoverySlot, let account = activeAccount else {
            throw VaultCryptoError.invalidMetadata
        }
        guard !newPassword.isEmpty else {
            throw VaultCryptoError.invalidPassword
        }

        let normalized = VaultCrypto.normalizeRecoveryKey(rawRecoveryKey)
        let dek = try VaultCrypto.unwrapDEK(
            slot: recoverySlot,
            secret: normalized,
            iterations: meta.kdfIterations,
            slotLabel: "recovery"
        )
        let nextRecoveryKey = try VaultCrypto.generateRecoveryKey()
        meta.passwordSlot = try VaultCrypto.wrapDEK(
            dek,
            secret: newPassword,
            iterations: meta.kdfIterations,
            slotLabel: "password"
        )
        meta.recoverySlot = try VaultCrypto.wrapDEK(
            dek,
            secret: VaultCrypto.normalizeRecoveryKey(nextRecoveryKey),
            iterations: meta.kdfIterations,
            slotLabel: "recovery"
        )
        meta.updatedAt = Date()
        try ShardedVaultStore.writeMeta(meta, in: vaultURL)
        activeMeta = meta
        completeUnlock(with: dek, for: account)
        return nextRecoveryKey
    }

    /// 重新生成恢复密钥（需验证当前主密码）
    func regenerateRecoveryKey(currentPassword: String) throws -> String {
        guard let vaultURL = activeVaultURL, var meta = activeMeta, meta.isEncrypted,
              let passwordSlot = meta.passwordSlot else {
            throw VaultCryptoError.invalidMetadata
        }
        let dek = try VaultCrypto.unwrapDEK(
            slot: passwordSlot,
            secret: currentPassword,
            iterations: meta.kdfIterations,
            slotLabel: "password"
        )
        let nextRecoveryKey = try VaultCrypto.generateRecoveryKey()
        meta.recoverySlot = try VaultCrypto.wrapDEK(
            dek,
            secret: VaultCrypto.normalizeRecoveryKey(nextRecoveryKey),
            iterations: meta.kdfIterations,
            slotLabel: "recovery"
        )
        meta.updatedAt = Date()
        try ShardedVaultStore.writeMeta(meta, in: vaultURL)
        activeMeta = meta
        return nextRecoveryKey
    }

    /// 关闭加密，将整个本地仓库安全转换回未加密分片格式
    func disableEncryption(currentPassword: String) throws {
        guard var account = activeAccount, account.mode == .local,
              let vaultURL = activeVaultURL, let meta = activeMeta, meta.isEncrypted,
              let slot = meta.passwordSlot else {
            throw VaultCryptoError.invalidMetadata
        }

        let dek = try VaultCrypto.unwrapDEK(
            slot: slot,
            secret: currentPassword,
            iterations: meta.kdfIterations,
            slotLabel: "password"
        )

        LocalDatabase.shared.flushActiveLocalVaultToDisk()

        let now = Date()
        let plainMeta = VaultMeta(
            schemaVersion: 1,
            vaultID: meta.vaultID,
            createdAt: meta.createdAt,
            updatedAt: now,
            encryptionMode: .none,
            keyVersion: meta.keyVersion + 1,
            kdfIterations: meta.kdfIterations,
            passwordSlot: nil,
            recoverySlot: nil
        )

        try ShardedVaultStore.rewriteVaultEncryption(
            in: vaultURL,
            oldKey: dek,
            newKey: nil,
            newMeta: plainMeta
        )

        try? KeychainManager.deleteVaultKey(for: account.id)
        activeMeta = plainMeta
        sessionDEK = nil
        isLocked = false
        account.isVaultEncrypted = false
        activeAccount = account
        AccountManager.shared.updateAccount(account)

        WidgetSnapshotService.syncFromDatabase(accountID: AppState.accountIdentifier(for: account))
    }

    func setBiometricUnlockEnabled(_ enabled: Bool) throws {
        guard let account = activeAccount, account.mode == .local, isActiveVaultEncrypted else {
            return
        }
        if enabled {
            guard let dek = currentDEK else { throw VaultCryptoError.keyRequired }
            try KeychainManager.saveVaultKey(VaultCrypto.symmetricKeyData(dek), for: account.id)
        } else {
            try KeychainManager.deleteVaultKey(for: account.id)
        }
    }

    // MARK: - Decrypted Blob Access & Ephemeral Preview

    func readBlobData(sha256: String) -> Data? {
        guard !requiresUnlockToAccess, let vaultURL = activeVaultURL else { return nil }
        let normalized = sha256.lowercased()
        if let cached = blobMemoryCache.object(forKey: normalized as NSString) {
            return Data(referencing: cached)
        }
        guard let raw = try? ShardedVaultStore.readBlob(sha256: normalized, in: vaultURL, key: currentDEK) else {
            return nil
        }
        blobMemoryCache.setObject(raw as NSData, forKey: normalized as NSString, cost: raw.count)
        return raw
    }

    /// 为 QuickLook 写入 0600 临时预览文件（锁定/切账户/退出时自动清空）
    func materializePreviewFile(sha256: String, filename: String) -> URL? {
        guard let data = readBlobData(sha256: sha256) else { return nil }
        let dir = ensurePreviewScratchDirectory()
        let safeName = filename.replacingOccurrences(of: "/", with: "_")
        let targetURL = dir.appendingPathComponent("\(sha256.prefix(12))-\(safeName)")
        if FileManager.default.fileExists(atPath: targetURL.path) {
            return targetURL
        }
        do {
            try data.write(to: targetURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: targetURL.path)
            return targetURL
        } catch {
            return nil
        }
    }

    private func ensurePreviewScratchDirectory() -> URL {
        if let existing = previewScratchDirectory,
           FileManager.default.fileExists(atPath: existing.path) {
            return existing
        }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("EssaysVaultPreview-\(UUID().uuidString)", isDirectory: true)
        try? ShardedVaultStore.ensureRestrictedDirectory(at: dir)
        previewScratchDirectory = dir
        return dir
    }

    func purgeDecryptedCaches() {
        blobMemoryCache.removeAllObjects()
        DecodedImageCache.shared.removeAll()
        if let dir = previewScratchDirectory {
            try? FileManager.default.removeItem(at: dir)
            previewScratchDirectory = nil
        }
    }

    // MARK: - Scene / System Lifecycle Auto-Lock

    func handleBackgroundTransition() {
        backgroundEnteredAt = Date()
        if isActiveVaultEncrypted && autoLockDuration == .immediate {
            lockCurrentVault()
        }
    }

    func handleForegroundTransition() {
        defer { backgroundEnteredAt = nil }
        guard isActiveVaultEncrypted, !isLocked else { return }
        let limit = autoLockDuration.rawValue
        guard limit >= 0 else { return }
        if let entered = backgroundEnteredAt, Date().timeIntervalSince(entered) >= TimeInterval(limit) {
            lockCurrentVault()
        }
    }

    private func startIdleLockTimer() {
        idleCheckTimer?.invalidate()
        idleCheckTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluateIdleAutoLock()
            }
        }
    }

    private func evaluateIdleAutoLock() {
        guard isActiveVaultEncrypted, !isLocked else { return }
        let limit = autoLockDuration.rawValue
        guard limit > 0 else { return }
        if Date().timeIntervalSince(lastActivityAt) >= TimeInterval(limit) {
            lockCurrentVault()
        }
    }

    private func setupSystemLifecycleObservers() {
        #if os(macOS)
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        let lockNames: [Notification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification
        ]
        for name in lockNames {
            let observer = workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.lockCurrentVault()
                }
            }
            systemObservers.append(observer)
        }
        let terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.purgeDecryptedCaches()
            }
        }
        systemObservers.append(terminateObserver)
        #elseif os(iOS)
        let bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleBackgroundTransition()
            }
        }
        let fgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleForegroundTransition()
            }
        }
        let terminateObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.purgeDecryptedCaches()
            }
        }
        systemObservers.append(contentsOf: [bgObserver, fgObserver, terminateObserver])
        #endif
    }
}

extension Notification.Name {
    static let vaultDidLock = Notification.Name("Essays.vaultDidLock")
    static let vaultDidUnlock = Notification.Name("Essays.vaultDidUnlock")
    static let openBackupSettings = Notification.Name("Essays.openBackupSettings")
}
