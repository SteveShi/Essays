import Foundation
import SwiftUI
import Observation
import SwiftData
import OSLog
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
@Observable
class AppState {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.essays.app",
        category: "AppState"
    )

    private static let sidebarDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    enum SidebarSelection: Hashable {
        case all
        case today
        case past7Days
        case archived
        case attachments
        case publicMemos
        case protectedMemos
        case privateMemos
        case spaceMemos
        case tag(String)
        case date(Date)
        case outbox
    }

    enum AccountConnectionState: Equatable {
        case local
        case checking
        case online
        case authExpired
        case serverError
        case serverOffline
        case offline
    }

    var serverURL: String = ""
    var accessToken: String = ""
    var isOnline: Bool { NetworkMonitor.shared.isConnected }
    var isServerReachable: Bool = false
    var connectionState: AccountConnectionState = .checking
    var lastConnectionError: String? = nil
    var serverVersion: String? = nil
    var serverAIFeatures = InstanceAIFeaturesDTO()
    var avatarRevision: Int = 0
    var accountReauthNeeded: Account? = nil

    func hasValidCredentials(for account: Account) -> Bool {
        switch account.mode {
        case .local:
            return true
        case .remote:
            let url = account.serverURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let token = (try? KeychainManager.getToken(for: account.id))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !url.isEmpty && !token.isEmpty
        }
    }

    var supportsAITagSuggestions: Bool {
        !isLocalMode && serverAIFeatures.tagSuggestions
    }

    var supportsAITranscription: Bool {
        !isLocalMode && serverAIFeatures.transcription
    }

    /// 当前活跃账户
    var activeAccount: Account? {
        AccountManager.shared.activeAccount
    }

    /// 是否处于本地模式
    var isLocalMode: Bool {
        AccountManager.shared.isLocalMode
    }

    /// 账户唯一标识，用于数据库隔离（多本地仓库按 account.id 独立标识）
    var activeAccountID: String {
        if let account = activeAccount {
            return Self.accountIdentifier(for: account)
        }
        if isLocalMode { return "local" }
        return Self.normalizedRemoteAccountID(from: serverURL)
    }


    
    /// Returns true if either the network monitor reports a connection OR we successfully reached the server.
    var isConnected: Bool {
        if isLocalMode {
            return true // Local Mode is offline-first, always logically connected to local DB
        }
        return isOnline || isServerReachable
    }

    static func accountIdentifier(for account: Account) -> String {
        switch account.mode {
        case .local:
            return "local:\(account.id.uuidString)"
        case .remote:
            return normalizedRemoteAccountID(from: account.serverURL ?? "")
        }
    }

    static func normalizedRemoteAccountID(from rawServerURL: String) -> String {
        var trimmed = rawServerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        // Backward compatibility:
        // Older builds might persist server URLs without scheme, e.g. "example.com".
        // Normalize them to the same canonical form as network configuration.
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            if trimmed.lowercased().contains("localhost")
                || trimmed.range(of: "^[0-9.]+$", options: .regularExpression) != nil {
                trimmed = "http://" + trimmed
            } else {
                trimmed = "https://" + trimmed
            }
        }

        let fallback = trimmed.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased()
        else {
            return fallback
        }

        var normalized = "\(scheme)://\(host)"
        if let port = components.port {
            normalized += ":\(port)"
        }

        let path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !path.isEmpty {
            normalized += "/\(path)"
        }
        return normalized
    }

    func matchesActiveAccount(accountID: String?, memoName: String? = nil) -> Bool {
        if isLocalMode {
            if let accountID {
                let normalized = accountID.trimmingCharacters(in: .whitespacesAndNewlines)
                if normalized.isEmpty || normalized == "local" || normalized == activeAccountID {
                    return true
                }
                if normalized.hasPrefix("local:") {
                    return normalized == activeAccountID
                }
            }
            if let memoName, memoName.hasPrefix("local_") {
                return true
            }
            return accountID == nil
        }

        if let memoName, memoName.hasPrefix("local_") {
            return false
        }
        if let accountID {
            let normalized = accountID.trimmingCharacters(in: .whitespacesAndNewlines)
            if normalized == "local" || normalized.hasPrefix("local:") {
                return false
            }
            return Self.normalizedRemoteAccountID(from: normalized) == activeAccountID
        }
        return false
    }
    var appVersion: String {
        let version =
            Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    // App Data - Reactive Selection State
    var searchText: String = ""
    var selectedTag: String?
    var isGalleryMode: Bool = false
    var isLoading: Bool = false
    var errorMessage: String?
    var isLoggedIn: Bool = false
    var currentUser: User?
    var user: User? { currentUser }
    
    var scrollToMemoID: String?
    var selectedMemo: Memo?
    var selectedMemoForDetail: Memo?

    // Data source and derived states
    var memos: [Memo] = [] {
        didSet {
            updateRawDataDerivedStates()
        }
    }
    var memosByName: [String: Memo] = [:]
    var tags: [Tag] = []

    var memoDateComponents: Set<DateComponents> = []
    var todayMemosCount: Int = 0
    var recentWeekMemosCount: Int = 0
    var publicMemosCount: Int = 0
    var protectedMemosCount: Int = 0
    var privateMemosCount: Int = 0
    var spaceMemosCount: Int = 0
    var archivedMemosCount: Int = 0
    var imageAttachmentMemosCount: Int = 0

    // For NavigationSplitView column control (iPhone navigation)
    var columnVisibility: NavigationSplitViewVisibility = .all
    
    var sidebarSelection: SidebarSelection? = .all {
        didSet {
            updateFiltersFromSelection()
        }
    }

    private func updateFiltersFromSelection() {
        guard let selection = sidebarSelection else { return }
        isGalleryMode = false
        switch selection {
        case .all:
            searchText = ""
            selectedTag = nil
        case .today:
            searchText = "created:today"
            selectedTag = nil
        case .past7Days:
            searchText = "created:7d"
            selectedTag = nil
        case .archived:
            searchText = "is:archived"
            selectedTag = nil
        case .attachments:
            searchText = ""
            selectedTag = nil
            isGalleryMode = true
        case .publicMemos:
            searchText = "visibility:public"
            selectedTag = nil
        case .protectedMemos:
            searchText = "visibility:workspace"
            selectedTag = nil
        case .privateMemos:
            searchText = "visibility:private"
            selectedTag = nil
        case .spaceMemos:
            searchText = "visibility:space"
            selectedTag = nil
        case .tag(let tagName):
            searchText = ""
            selectedTag = tagName
        case .date(let date):
            searchText = "created:\(Self.sidebarDateFormatter.string(from: date))"
            selectedTag = nil
        case .outbox:
            searchText = ""
            selectedTag = nil
        }
    }

    private let userDefaults = UserDefaults.standard
    private let serverURLKey = "memos_server_url"
    private let accessTokenKey = "memos_access_token"
    private let currentUserKey = "memos_current_user"

    private static var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }
    
    init() {
        guard !Self.isRunningUnitTests else { return }
        loadSavedCredentials()
        let resolvedActive = LocalDatabase.shared.activateStore(for: AccountManager.shared.activeAccount)
        if let resolvedActive {
            AccountManager.shared.setActiveAccount(resolvedActive)
        }
        loadLocalCachedMemos()
        setupVaultSessionObservers()
        setupConnectivityActions()
        checkServerReachability()
        startServerStatusTimer()
    }

    private func setupVaultSessionObservers() {
        NotificationCenter.default.addObserver(
            forName: .vaultDidLock,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.memos = []
                self.tags = []
                self.selectedMemoForDetail = nil
            }
        }

        NotificationCenter.default.addObserver(
            forName: .vaultDidUnlock,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.loadLocalCachedMemos()
            }
        }
    }

    private func setupConnectivityActions() {
        NetworkMonitor.shared.onConnectedChange = { [weak self] isConnected in
            Task { @MainActor in
                guard let self, !self.isLocalMode else { return }
                self.checkServerReachability()
                if isConnected {
                    SyncEngine.shared.triggerSync()
                }
            }
        }
    }

    private func startServerStatusTimer() {
        // Check connectivity and trigger background sync every 5 minutes
        Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.isLocalMode else { return }
                self.checkServerReachability()
                if self.isServerReachable {
                    SyncEngine.shared.triggerSync()
                }
            }
        }
    }

    @MainActor
    func reportRemoteFailure(_ error: Error) {
        guard !isLocalMode else { return }
        if error.isCancellationLike { return }

        let description = error.localizedDescription
        if Self.isAuthenticationFailure(error) {
            self.connectionState = .authExpired
            self.isServerReachable = false
            self.lastConnectionError = MemosAPIError.unauthorized.errorDescription ?? description
            return
        }

        switch error {
        case MemosAPIError.serverError, MemosAPIError.httpError, MemosAPIError.decodingError, MemosAPIError.unsupportedVersion:
            self.connectionState = .serverError
            self.isServerReachable = false
            self.lastConnectionError = description
        default:
            self.connectionState = isOnline ? .serverOffline : .offline
            self.isServerReachable = false
            self.lastConnectionError = description
        }
    }

    private static func isAuthenticationFailure(_ error: Error) -> Bool {
        if case MemosAPIError.unauthorized = error {
            return true
        }
        if case MemosAPIError.httpError(let code) = error, code == 401 || code == 403 {
            return true
        }
        if case MemosAPIError.serverError(let payload) = error {
            let lower = payload.lowercased()
            if lower.contains("unauthenticated") || lower.contains("unauthorized") || lower.contains("\"code\":16") || lower.contains("\"code\": 16") {
                return true
            }
        }
        return false
    }

    @MainActor
    func checkServerReachability() {
        if isLocalMode {
            self.connectionState = .local
            self.isServerReachable = true
            self.lastConnectionError = nil
            self.serverVersion = nil
            self.serverAIFeatures = InstanceAIFeaturesDTO()
            return
        }

        guard !serverURL.isEmpty, let _ = URL(string: serverURL) else {
            self.connectionState = .serverError
            self.isServerReachable = false
            self.lastConnectionError = String(localized: "Server URL not configured or invalid")
            self.serverVersion = nil
            self.serverAIFeatures = InstanceAIFeaturesDTO()
            return
        }

        if !isOnline {
            self.connectionState = .offline
            self.isServerReachable = false
            return
        }

        let targetAccountID = activeAccountID
        let targetServerURL = serverURL
        let targetToken = accessToken
        let targetAPIVersion = activeAccount?.apiVersion ?? .v1
        self.connectionState = .checking

        Task {
            do {
                MemosAPIClient.shared.configure(
                    serverURL: targetServerURL,
                    accessToken: targetToken,
                    apiVersion: targetAPIVersion
                )
                let profile = try await MemosAPIClient.shared.fetchInstanceProfile()
                let verifiedUser = try await MemosAPIClient.shared.getCurrentUser()
                await MainActor.run {
                    guard self.activeAccountID == targetAccountID, !self.isLocalMode else { return }
                    self.connectionState = .online
                    self.isServerReachable = true
                    self.lastConnectionError = nil
                    self.serverVersion = profile.version
                    self.serverAIFeatures = profile.aiFeatures
                    self.currentUser = verifiedUser
                }
            } catch {
                if error.isCancellationLike {
                    return
                }
                Self.logger.error("Server health & auth check failed: \(error.localizedDescription, privacy: .private)")
                await MainActor.run {
                    guard self.activeAccountID == targetAccountID, !self.isLocalMode else { return }
                    self.reportRemoteFailure(error)
                }
            }
        }
    }

    @MainActor
    func loadLocalCachedMemos() {
        if isLocalMode && VaultSessionManager.shared.requiresUnlockToAccess {
            self.memos = []
            self.tags = []
            self.selectedMemoForDetail = nil
            return
        }
        // Fetch fresh from context every time, bypassing any stale AppState array cache
        LocalDatabase.shared.context.processPendingChanges()
        let fetched = LocalDatabase.shared.fetchAllMemos()
        migrateLegacyLocalMemosIfNeeded(fetched)
        let scoped = fetched.filter { memo in
            matchesActiveAccount(accountID: memo.accountID, memoName: memo.name)
                && !memo.isSystemCommentMemo
        }
        for memo in scoped {
            memo.extractTagsFromContent()
        }
        self.memos = scoped
    }

    @MainActor
    private func migrateLegacyLocalMemosIfNeeded(_ memos: [Memo]) {
        guard isLocalMode else { return }
        let targetAccountID = activeAccountID
        var didChange = false
        for memo in memos {
            let current = memo.accountID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if current.isEmpty || current == "local" || (memo.name.hasPrefix("local_") && current != targetAccountID) {
                memo.accountID = targetAccountID
                didChange = true
            }
        }
        if didChange {
            try? LocalDatabase.shared.context.save()
        }
    }

    private func normalizeSelectionForActiveMode() {
        guard isLocalMode else { return }
        switch sidebarSelection {
        case .publicMemos, .protectedMemos, .privateMemos, .spaceMemos:
            sidebarSelection = .all
            updateFiltersFromSelection()
        default:
            break
        }
    }

    /// 仅在 memos 原始数据改变时调用的昂贵计算（日历点位、字典索引、全局计数）
    @MainActor
    private func updateRawDataDerivedStates() {
        // 更新以 Name 为索引的快速查找字典
        var byName: [String: Memo] = [:]
        var tagCounts: [String: Int] = [:]

        for memo in memos {
            byName[memo.name] = memo
            for tag in memo.tags {
                tagCounts[tag, default: 0] += 1
            }
        }
        self.memosByName = byName
        self.tags = tagCounts.map { Tag(name: $0.key, count: $0.value) }
            .sorted { $0.count > $1.count || ($0.count == $1.count && $0.name < $1.name) }

        let calendar = Calendar.current

        // Date components for the sidebar calendar (耗时操作，仅在数据变动时执行一次)
        let components = memos.map {
            calendar.dateComponents([.year, .month, .day], from: $0.createdAt)
        }
        self.memoDateComponents = Set(components)

        // Pre-compute quick action counts
        self.todayMemosCount = memos.filter { calendar.isDateInToday($0.createdAt) }.count

        if let startOfRecentWeek = calendar.date(byAdding: .day, value: -7, to: Date()) {
            self.recentWeekMemosCount = memos.filter { $0.createdAt >= startOfRecentWeek }.count
        } else {
            self.recentWeekMemosCount = 0
        }
        
        // 统计公开和私有数量 (仅统计 NORMAL 状态)
        let normalMemos = memos.filter { $0.state == .normal }
        self.publicMemosCount = normalMemos.filter { $0.visibility == MemoVisibility.`public` }.count
        self.protectedMemosCount = normalMemos.filter { $0.visibility == MemoVisibility.protected }.count
        self.privateMemosCount = normalMemos.filter { $0.visibility == MemoVisibility.`private` }.count
        self.spaceMemosCount = normalMemos.filter { $0.visibility == MemoVisibility.space }.count
        self.archivedMemosCount = memos.filter { $0.state == .archived }.count
        self.imageAttachmentMemosCount = memos.reduce(0) { count, memo in
            count + memo.attachments.filter { $0.isImage }.count
        }
        WidgetSnapshotService.sync(memos: memos)
    }

    func loadSavedCredentials() {
        // 优先从 AccountManager 加载活跃账户
        if let account = AccountManager.shared.activeAccount {
            // 确保遗留明文令牌从 UserDefaults 彻底清除
            userDefaults.removeObject(forKey: accessTokenKey)
            switch account.mode {
            case .local:
                serverURL = ""
                accessToken = (try? KeychainManager.getToken(for: account.id)) ?? ""
                currentUser = User.localUser(displayName: account.displayName, avatarUrl: account.avatarPath)
                accountReauthNeeded = nil
                isLoggedIn = true
                normalizeSelectionForActiveMode()
            case .remote:
                serverURL = account.serverURL ?? ""
                accessToken = (try? KeychainManager.getToken(for: account.id)) ?? ""
                if !serverURL.isEmpty, !accessToken.isEmpty {
                    currentUser = User(
                        name: "users/\(account.id.uuidString)",
                        role: .user,
                        username: account.username ?? account.displayName,
                        email: nil,
                        displayName: account.displayName,
                        avatarUrl: nil,
                        description: nil,
                        state: "NORMAL",
                        createTime: nil,
                        updateTime: nil
                    )
                    accountReauthNeeded = nil
                    isLoggedIn = true
                } else {
                    currentUser = nil
                    accountReauthNeeded = account
                    isLoggedIn = false
                }
            }
        } else {
            // 一次性迁移旧版 UserDefaults 凭据到 Keychain，随后立即删除明文键
            let legacyServerURL = userDefaults.string(forKey: serverURLKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let legacyToken = userDefaults.string(forKey: accessTokenKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            userDefaults.removeObject(forKey: accessTokenKey)

            if let userData = userDefaults.data(forKey: currentUserKey),
               let user = try? JSONDecoder().decode(User.self, from: userData) as User,
               !legacyServerURL.isEmpty,
               !legacyToken.isEmpty {
                let migrated = Account.remoteAccount(
                    displayName: user.displayNameResolved,
                    serverURL: legacyServerURL,
                    apiVersion: .v1,
                    username: user.username
                )
                let saved = AccountManager.shared.addAccount(migrated, accessToken: legacyToken)
                AccountManager.shared.setActiveAccount(saved)
                serverURL = legacyServerURL
                accessToken = legacyToken
                currentUser = user
                isLoggedIn = true
            } else {
                serverURL = ""
                accessToken = ""
                currentUser = nil
                isLoggedIn = false
            }
        }
    }
    
    func saveCredentials() {
        // 严禁将访问令牌写入 UserDefaults；始终清理历史明文键并仅依赖 Keychain 存储
        userDefaults.set(serverURL, forKey: serverURLKey)
        userDefaults.removeObject(forKey: accessTokenKey)
        if let activeAccount = AccountManager.shared.activeAccount,
           activeAccount.mode == .remote,
           !accessToken.isEmpty {
            try? KeychainManager.saveToken(accessToken, for: activeAccount.id)
        }
        
        if let user = currentUser,
           let userData = try? JSONEncoder().encode(user) {
            userDefaults.set(userData, forKey: currentUserKey)
        }
        
        Task { @MainActor in
            checkServerReachability()
        }
    }
    
    func clearCredentials() {
        userDefaults.removeObject(forKey: serverURLKey)
        userDefaults.removeObject(forKey: accessTokenKey)
        userDefaults.removeObject(forKey: currentUserKey)

        // 从 AccountManager 退出当前账户
        AccountManager.shared.signOutCurrentAccount()
        _ = LocalDatabase.shared.activateStore(for: nil)
        Task {
            await ImageStorageHelper.shared.clearCache()
        }
        
        serverURL = ""
        accessToken = ""
        currentUser = nil
        accountReauthNeeded = nil
        isLoggedIn = false
        serverVersion = nil
        serverAIFeatures = InstanceAIFeaturesDTO()
        memos = []
        tags = []
        selectedMemoForDetail = nil
        WidgetSnapshotService.clear()
    }
    
    /// 切换到指定账户
    func switchToAccount(_ account: Account) {
        let resolvedAccount = LocalDatabase.shared.activateStore(for: account) ?? account
        AccountManager.shared.setActiveAccount(resolvedAccount)
        if resolvedAccount.mode == .remote {
            LocalDatabase.shared.purgeLocalOutboxTasks()
        }
        serverVersion = nil
        serverAIFeatures = InstanceAIFeaturesDTO()
        memos = []
        tags = []
        selectedMemoForDetail = nil
        loadSavedCredentials()
        guard isLoggedIn else {
            return
        }
        if resolvedAccount.mode == .remote {
            let token = (try? KeychainManager.getToken(for: resolvedAccount.id)) ?? ""
            MemosAPIClient.shared.configure(
                serverURL: resolvedAccount.serverURL ?? "",
                accessToken: token,
                apiVersion: resolvedAccount.apiVersion ?? .v1
            )
        }
        loadLocalCachedMemos()
        checkServerReachability()
        SyncEngine.shared.triggerSync()
    }

    /// 直接删除指定账户（无需先切入该账户；若删除的是当前活跃账户则自动切回其他可用账户或返回登录页）
    func removeAccount(_ account: Account) {
        let wasActive = (AccountManager.shared.activeAccountID == account.id)
        if accountReauthNeeded?.id == account.id {
            accountReauthNeeded = nil
        }

        AccountManager.shared.removeAccount(account)

        guard wasActive else {
            return
        }

        userDefaults.removeObject(forKey: serverURLKey)
        userDefaults.removeObject(forKey: accessTokenKey)
        userDefaults.removeObject(forKey: currentUserKey)
        Task {
            await ImageStorageHelper.shared.clearCache()
        }

        let remaining = AccountManager.shared.accounts
        if let fallback = remaining.first(where: { hasValidCredentials(for: $0) }) ?? remaining.first {
            switchToAccount(fallback)
        } else {
            _ = LocalDatabase.shared.activateStore(for: nil)
            serverURL = ""
            accessToken = ""
            currentUser = nil
            accountReauthNeeded = nil
            isLoggedIn = false
            serverVersion = nil
            serverAIFeatures = InstanceAIFeaturesDTO()
            memos = []
            tags = []
            selectedMemoForDetail = nil
        }
    }

    func updateLocalDataFolder(_ folderURL: URL, bookmarkData: Data? = nil) {
        guard var account = AccountManager.shared.activeAccount, account.mode == .local else { return }
        account.dataDirectoryPath = folderURL.path
        account.bookmarkData = bookmarkData ?? VaultSessionManager.makeFolderBookmark(for: folderURL)
        let resolvedAccount = LocalDatabase.shared.activateStore(for: account) ?? account
        AccountManager.shared.updateAccount(resolvedAccount)
        AccountManager.shared.setActiveAccount(resolvedAccount)
        memos = []
        tags = []
        selectedMemoForDetail = nil
        loadSavedCredentials()
        loadLocalCachedMemos()
        checkServerReachability()
    }

    enum LocalProfileError: Error, LocalizedError {
        case emptyNickname
        case imageTooLarge
        case invalidImageData

        var errorDescription: String? {
            switch self {
            case .emptyNickname:
                return String(localized: "Nickname cannot be empty.", comment: "Error when local nickname is empty")
            case .imageTooLarge:
                return String(localized: "Avatar image exceeds the 10 MB limit.", comment: "Error when avatar image is too large")
            case .invalidImageData:
                return String(localized: "Unsupported or corrupted image file.", comment: "Error when avatar image cannot be decoded")
            }
        }
    }

    func updateLocalAccountNickname(_ nickname: String) throws {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LocalProfileError.emptyNickname
        }
        guard var account = AccountManager.shared.activeAccount, account.mode == .local else {
            return
        }
        account.displayName = trimmed
        AccountManager.shared.updateAccount(account)
        currentUser = User.localUser(displayName: account.displayName, avatarUrl: account.avatarPath)
        saveCredentials()
    }

    func updateLocalAccountAvatar(imageData: Data) throws {
        let maxAvatarBytes = 10 * 1024 * 1024
        guard imageData.count <= maxAvatarBytes else {
            throw LocalProfileError.imageTooLarge
        }
        guard var account = AccountManager.shared.activeAccount, account.mode == .local else {
            return
        }
        guard let processedData = Self.normalizedAvatarJPEGData(from: imageData) else {
            throw LocalProfileError.invalidImageData
        }
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            throw LocalProfileError.invalidImageData
        }
        let avatarsDir = appSupport
            .appendingPathComponent("Essays", isDirectory: true)
            .appendingPathComponent("Avatars", isDirectory: true)
        try FileManager.default.createDirectory(at: avatarsDir, withIntermediateDirectories: true)

        let destinationURL = avatarsDir.appendingPathComponent("\(account.id.uuidString).jpg")
        try processedData.write(to: destinationURL, options: .atomic)

        account.avatarPath = destinationURL.path
        AccountManager.shared.updateAccount(account)
        currentUser = User.localUser(displayName: account.displayName, avatarUrl: account.avatarPath)
        avatarRevision += 1
        saveCredentials()
    }

    func removeLocalAccountAvatar() {
        guard var account = AccountManager.shared.activeAccount, account.mode == .local else {
            return
        }
        if let existingPath = account.avatarPath, !existingPath.isEmpty {
            let fileURL = URL(fileURLWithPath: existingPath)
            try? FileManager.default.removeItem(at: fileURL)
        }
        account.avatarPath = nil
        AccountManager.shared.updateAccount(account)
        currentUser = User.localUser(displayName: account.displayName, avatarUrl: nil)
        avatarRevision += 1
        saveCredentials()
    }

    private static func normalizedAvatarJPEGData(from data: Data, maxDimension: CGFloat = 512) -> Data? {
        #if os(macOS)
        guard let image = NSImage(data: data) else { return nil }
        let originalSize = image.size
        guard originalSize.width > 0, originalSize.height > 0 else { return nil }
        let scale = min(1.0, maxDimension / max(originalSize.width, originalSize.height))
        let targetSize = NSSize(
            width: max(1, floor(originalSize.width * scale)),
            height: max(1, floor(originalSize.height * scale))
        )
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(targetSize.width),
            pixelsHigh: Int(targetSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(
            in: NSRect(origin: .zero, size: targetSize),
            from: NSRect(origin: .zero, size: originalSize),
            operation: .copy,
            fraction: 1.0
        )
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.88])
        #else
        guard let image = UIImage(data: data) else { return nil }
        let originalSize = image.size
        guard originalSize.width > 0, originalSize.height > 0 else { return nil }
        let scale = min(1.0, maxDimension / max(originalSize.width, originalSize.height))
        let targetSize = CGSize(
            width: max(1, floor(originalSize.width * scale)),
            height: max(1, floor(originalSize.height * scale))
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: 0.88)
        #endif
    }
    
    @MainActor
    func archiveMemo(_ memo: Memo) async {
        guard matchesActiveAccount(accountID: memo.accountID, memoName: memo.name) else { return }
        // Optimistic UI update: change state immediately
        let previousState = memo.state
        memo.state = .archived
        
        do {
            if isLocalMode {
                try LocalDatabase.shared.saveContext()
                WidgetSnapshotService.syncFromDatabase(accountID: activeAccountID)
                return
            }

            // Enqueue outbox task only; SyncEngine will execute network request.
            let payload = SimpleMemoPayload(
                contentSummary: memo.truncatedContent,
                accountID: activeAccountID
            )
            let payloadData = (try? JSONEncoder().encode(payload)) ?? Data()
            let task = OutboxTask(type: .archiveMemo, payload: payloadData, memoId: memo.name)
            LocalDatabase.shared.context.insert(task)
            try LocalDatabase.shared.context.save()
            WidgetSnapshotService.syncFromDatabase(accountID: activeAccountID)
            SyncEngine.shared.triggerSync()
        } catch {
            // Revert on failure
            memo.state = previousState
            self.errorMessage = error.localizedDescription
        }
    }
    
    @MainActor
    func unarchiveMemo(_ memo: Memo) async {
        guard matchesActiveAccount(accountID: memo.accountID, memoName: memo.name) else { return }
        // Optimistic UI update: change state immediately
        let previousState = memo.state
        memo.state = .normal
        
        do {
            if isLocalMode {
                try LocalDatabase.shared.saveContext()
                WidgetSnapshotService.syncFromDatabase(accountID: activeAccountID)
                return
            }

            // Enqueue outbox task only; SyncEngine will execute network request.
            let payload = SimpleMemoPayload(
                contentSummary: memo.truncatedContent,
                accountID: activeAccountID
            )
            let payloadData = (try? JSONEncoder().encode(payload)) ?? Data()
            let task = OutboxTask(type: .unarchiveMemo, payload: payloadData, memoId: memo.name)
            LocalDatabase.shared.context.insert(task)
            try LocalDatabase.shared.context.save()
            WidgetSnapshotService.syncFromDatabase(accountID: activeAccountID)
            SyncEngine.shared.triggerSync()
        } catch {
            // Revert on failure
            memo.state = previousState
            self.errorMessage = error.localizedDescription
        }
    }
}
