import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) var appState: AppState
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var quickActionService = QuickActionService.shared
    @State private var selectedTab: CompactTab = .timeline
    #endif
    @State private var showComposeSheet = false
    @State private var showWhatsNewSheet = false
    @State private var showInspector = false

    #if os(iOS)
    private enum CompactTab: Hashable {
        case timeline
        case library
        case attachments
        case settings
    }
    #endif

    var body: some View {
        Group {
            if appState.isLoggedIn {
                mainView
            } else {
                LoginView()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .createNewMemo)) { _ in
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
        #if os(iOS)
        .onChange(of: quickActionService.pendingAction) { _, action in
            guard let action = action else { return }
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
