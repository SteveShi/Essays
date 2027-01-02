import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var quickActionService = QuickActionService.shared
    @State private var selectedTab: CompactTab = .timeline
    #endif
    @State private var showComposeSheet = false
    @State private var showWhatsNewSheet = false
    @State private var showInspector = false
    @State private var showBackupHistorySheet = false

    private var vaultSession: VaultSessionManager { VaultSessionManager.shared }
    private var reminderService: LocalBackupReminderService { LocalBackupReminderService.shared }

    #if os(iOS)
    private enum CompactTab: Hashable {
        case timeline
        case library
        case attachments
        case settings
    }
    #endif

    var body: some View {
        ZStack {
            Group {
                if appState.isLoggedIn {
                    if vaultSession.requiresUnlockToAccess {
                        VaultLockView()
                    } else {
                        mainView
                    }
                } else {
                    LoginView()
                }
            }

            // 严格隐私模式：iOS 退到后台或多任务切换时叠加不透明隐私遮罩，防止截屏泄露
            #if os(iOS)
            if appState.isLoggedIn
                && appState.isLocalMode
                && vaultSession.isActiveVaultEncrypted
                && scenePhase != .active
            {
                ZStack {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .ignoresSafeArea()
                    VStack(spacing: 12) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(String(localized: "Essays Vault Protected", comment: "Privacy shield title in iOS app switcher"))
                            .font(LiquidGlassTheme.typography.headline)
                    }
                }
                .transition(.opacity)
            }
            #endif
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard appState.isLoggedIn && appState.isLocalMode else { return }
            switch newPhase {
            case .active:
                vaultSession.recordUserActivity()
                if !vaultSession.requiresUnlockToAccess {
                    _ = LocalDatabase.shared.reconcileActiveLocalVaultWithDisk()
                    appState.loadLocalCachedMemos()
                    if let active = appState.activeAccount {
                        LocalBackupService.shared.runAutoBackupIfDue(for: active)
                    }
                }
            case .background:
                if let active = appState.activeAccount, !vaultSession.requiresUnlockToAccess {
                    LocalBackupService.shared.runAutoBackupIfDue(for: active)
                }
            default:
                break
            }
        }
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard appState.isLoggedIn && appState.isLocalMode && !vaultSession.requiresUnlockToAccess else { return }
            vaultSession.recordUserActivity()
            _ = LocalDatabase.shared.reconcileActiveLocalVaultWithDisk()
            appState.loadLocalCachedMemos()
            if let active = appState.activeAccount {
                LocalBackupService.shared.runAutoBackupIfDue(for: active)
            }
        }
        #endif
        .onReceive(NotificationCenter.default.publisher(for: .createNewMemo)) { _ in
            guard !vaultSession.requiresUnlockToAccess else { return }
            vaultSession.recordUserActivity()
            showComposeSheet = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .showWhatsNew)) { _ in
            showWhatsNewSheet = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .toggleInspector)) { _ in
            showInspector.toggle()
        }
        .onReceive(NotificationCenter.default.publisher(for: .syncCompleted)) { _ in
            appState.loadLocalCachedMemos()
        }
        .onReceive(NotificationCenter.default.publisher(for: .openBackupSettings)) { _ in
            guard appState.isLoggedIn && appState.isLocalMode && !vaultSession.requiresUnlockToAccess else { return }
            showBackupHistorySheet = true
        }
        #if os(iOS)
        .onChange(of: quickActionService.pendingAction) { _, action in
            guard let action = action else { return }
            guard !vaultSession.requiresUnlockToAccess else {
                quickActionService.clearPendingAction()
                return
            }
            handleQuickAction(action)
            quickActionService.clearPendingAction()
        }
        #endif
        .environment(appState)
        .sheet(isPresented: $showComposeSheet) {
            ComposeMemoView()
        }
        .sheet(isPresented: $showWhatsNewSheet) {
            WhatsNewSheetView()
        }
        .sheet(isPresented: $showBackupHistorySheet) {
            if let active = appState.activeAccount, active.mode == .local {
                BackupHistorySheet(account: active)
                    .environment(appState)
            }
        }
        .alert(
            String(localized: "Unable to Complete Action", comment: "Error alert title"),
            isPresented: Binding(
                get: { appState.errorMessage != nil },
                set: { shouldShow in
                    if !shouldShow {
                        appState.errorMessage = nil
                    }
                }
            )
        ) {
            Button(String(localized: "OK", comment: "Dismiss error alert button"), role: .cancel) {
                appState.errorMessage = nil
            }
        } message: {
            Text(appState.errorMessage ?? "")
        }
    }

    @ViewBuilder
    private var mainView: some View {
        let _ = reminderService.revision
        let activeBanner: BackupReminderBannerState? = {
            guard appState.isLocalMode,
                  !vaultSession.requiresUnlockToAccess,
                  let active = appState.activeAccount else {
                return nil
            }
            return reminderService.bannerState(for: active, memoCount: appState.memos.count)
        }()

        VStack(spacing: 0) {
            if let banner = activeBanner, let active = appState.activeAccount {
                BackupReminderBanner(
                    state: banner,
                    onBackupNow: {
                        do {
                            _ = try LocalBackupService.shared.performBackupToConfiguredFolder(
                                for: active,
                                isAutomatic: false
                            )
                        } catch {
                            appState.errorMessage = error.localizedDescription
                        }
                    },
                    onSnoozeDays: { days in
                        reminderService.snoozeReminder(for: active, days: days)
                    },
                    onOpenSettings: {
                        showBackupHistorySheet = true
                    }
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }

            Group {
                #if os(iOS)
                if horizontalSizeClass == .compact {
                    compactTabView
                } else {
                    splitNavigationView
                }
                #else
                splitNavigationView
                #endif
            }
        }
    }

    #if os(iOS)
    private var compactTabView: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                MemoListView()
            }
            .tabItem {
                Label(String(localized: "Timeline", comment: "iPhone tab: timeline"), systemImage: "note.text")
            }
            .tag(CompactTab.timeline)

            NavigationStack {
                SidebarView(onCompactSelection: {
                    selectedTab = .timeline
                })
            }
            .tabItem {
                Label(String(localized: "Library", comment: "iPhone tab: library filters and tags"), systemImage: "books.vertical")
            }
            .tag(CompactTab.library)

            NavigationStack {
                AttachmentsGridView()
            }
            .tabItem {
                Label(String(localized: "Attachments", comment: "iPhone tab: attachments gallery"), systemImage: "photo.on.rectangle.angled")
            }
            .tag(CompactTab.attachments)

            NavigationStack {
                SettingsView()
            }
            .tabItem {
                Label(String(localized: "Settings", comment: "iPhone tab: settings"), systemImage: "gear")
            }
            .tag(CompactTab.settings)
        }
        .task {
            await refreshMemos()
        }
    }
    #endif

    private var splitNavigationView: some View {
        @Bindable var appState = appState
        return NavigationSplitView(columnVisibility: $appState.columnVisibility) {
            SidebarView()
                #if os(macOS)
                .navigationSplitViewColumnWidth(
                    min: LiquidGlassTheme.spacing.sidebarMinWidth,
                    ideal: LiquidGlassTheme.spacing.sidebarIdealWidth,
                    max: LiquidGlassTheme.spacing.sidebarMaxWidth
                )
                #endif
        } content: {
            MemoListView()
                #if os(macOS)
                .navigationSplitViewColumnWidth(
                    min: LiquidGlassTheme.spacing.contentMinWidth,
                    ideal: LiquidGlassTheme.spacing.contentIdealWidth
                )
                #endif
        } detail: {
            detailColumn
                #if os(macOS)
                .frame(minWidth: LiquidGlassTheme.spacing.detailMinWidth)
                #endif
        }
        .navigationSplitViewStyle(.balanced)
        .inspector(isPresented: $showInspector) {
            EssaysInspectorView()
                .inspectorColumnWidth(min: 240, ideal: 280, max: 340)
        }
        .task {
            await refreshMemos()
        }
    }

    @ViewBuilder
    private var detailColumn: some View {
        if let memo = appState.selectedMemoForDetail {
            MemoDetailView(memo: memo)
                .id(memo.id)
        } else {
            ContentUnavailableView {
                Label(String(localized: "Select a Memo", comment: "Placeholder when no memo is selected"), systemImage: "note.text")
            } description: {
                Text(String(localized: "Choose a memo from the list to view its details.", comment: "Instructional text under the placeholder"))
            }
        }
    }

    @MainActor
    private func refreshMemos() async {
        if appState.isLocalMode {
            return
        }

        appState.isLoading = true
        defer { appState.isLoading = false }

        do {
            MemosAPIClient.shared.configure(
                serverURL: appState.serverURL,
                accessToken: appState.accessToken,
                apiVersion: appState.activeAccount?.apiVersion ?? .v1
            )

            _ = try await MemosAPIClient.shared.fetchMemos()
        } catch {
            if error.isCancellationLike {
                return
            }
            appState.reportRemoteFailure(error)
            appState.errorMessage = error.localizedDescription
        }
    }

    #if os(iOS)
    private func handleQuickAction(_ action: QuickActionService.QuickAction) {
        switch action {
        case .newMemo:
            showComposeSheet = true
        case .search:
            selectedTab = .timeline
            NotificationCenter.default.post(name: .focusSearch, object: nil)
        case .quickCapture:
            selectedTab = .timeline
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                NotificationCenter.default.post(name: .focusQuickCapture, object: nil)
            }
        }
    }
    #endif
}
