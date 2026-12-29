import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#else
import UIKit
import PhotosUI
#endif

struct SidebarView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Memo.createdAt, order: .reverse) private var allMemos: [Memo]
    @AppStorage("showSidebarCalendar") private var showSidebarCalendar = true
    @State private var showAddAccountSheet = false
    @State private var showEditLocalProfileSheet = false
    @State private var showSignOutConfirmation = false
    @State private var accountPendingDeletion: Account?
    @State private var showSettingsSheet = false
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 30

    var onCompactSelection: (() -> Void)? = nil

    struct SidebarMetrics {
        let allCount: Int
        let todayCount: Int
        let past7DaysCount: Int
        let archivedCount: Int
        let attachmentCount: Int
        let publicCount: Int
        let protectedCount: Int
        let privateCount: Int
        let spaceCount: Int
        let tags: [Tag]
        let memoDateComponents: Set<DateComponents>
    }

    static func computeMetrics(from memos: [Memo], appState: AppState) -> SidebarMetrics {
        let currentAccountMemos = memos.filter {
            appState.matchesActiveAccount(accountID: $0.accountID, memoName: $0.name)
                && !$0.isSystemCommentMemo
        }

        var allCount = 0
        var todayCount = 0
        var past7DaysCount = 0
        var archivedCount = 0
        var attachmentCount = 0
        var publicCount = 0
        var protectedCount = 0
        var privateCount = 0
        var spaceCount = 0
        var tagDict: [String: Int] = [:]
        var memoDateComponents = Set<DateComponents>()

        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? .distantPast

        for memo in currentAccountMemos {
            memoDateComponents.insert(calendar.dateComponents([.year, .month, .day], from: memo.createdAt))

            if memo.state == .archived {
                archivedCount += 1
                continue
            }
            guard memo.state == .normal else { continue }

            allCount += 1
            if memo.createdAt >= today {
                todayCount += 1
            }
            if memo.createdAt >= weekAgo {
                past7DaysCount += 1
            }
            if !memo.attachments.isEmpty {
                attachmentCount += 1
            }

            switch memo.visibility {
            case .public:
                publicCount += 1
            case .protected:
                protectedCount += 1
            case .private:
                privateCount += 1
            case .space:
                spaceCount += 1
            }

            for tag in memo.tags {
                tagDict[tag, default: 0] += 1
            }
        }

        let tags = tagDict
            .map { Tag(name: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count == rhs.count {
                    return lhs.name < rhs.name
                }
                return lhs.count > rhs.count
            }

        return SidebarMetrics(
            allCount: allCount,
            todayCount: todayCount,
            past7DaysCount: past7DaysCount,
            archivedCount: archivedCount,
            attachmentCount: attachmentCount,
            publicCount: publicCount,
            protectedCount: protectedCount,
            privateCount: privateCount,
            spaceCount: spaceCount,
            tags: tags,
            memoDateComponents: memoDateComponents
        )
    }

    var body: some View {
        @Bindable var appState = appState
        let metrics = Self.computeMetrics(from: allMemos, appState: appState)

        List(selection: Binding(
            get: { appState.sidebarSelection },
            set: { newValue in
                appState.sidebarSelection = newValue
                onCompactSelection?()
            }
        )) {
            Section(String(localized: "Inbox", comment: "Sidebar section header for main actions")) {
                sidebarRow(.all, icon: "note.text", title: String(localized: "All Memos", comment: "Sidebar item for all memos"), count: metrics.allCount)
                sidebarRow(.today, icon: "sun.max", title: String(localized: "Today", comment: "Sidebar item for today's memos"), count: metrics.todayCount)
                sidebarRow(.past7Days, icon: "clock.arrow.circlepath", title: String(localized: "Past 7 Days", comment: "Sidebar item for memos in the last week"), count: metrics.past7DaysCount)
                sidebarRow(.archived, icon: "archivebox", title: String(localized: "Archived", comment: "Sidebar item for archived memos"), count: metrics.archivedCount)
                sidebarRow(.attachments, icon: "photo.on.rectangle.angled", title: String(localized: "Attachments", comment: "Sidebar item for image gallery"), count: metrics.attachmentCount)
            }

            if !appState.isLocalMode {
                Section(String(localized: "Visibility", comment: "Sidebar section header for visibility filters")) {
                    sidebarRow(.publicMemos, icon: "globe", title: String(localized: "Public", comment: "Sidebar item for public memos"), count: metrics.publicCount)
                    sidebarRow(.protectedMemos, icon: MemoVisibility.protected.icon, title: MemoVisibility.protected.displayName, count: metrics.protectedCount)
                    sidebarRow(.privateMemos, icon: "lock", title: String(localized: "Private", comment: "Sidebar item for private memos"), count: metrics.privateCount)
                    if metrics.spaceCount > 0 {
                        sidebarRow(.spaceMemos, icon: MemoVisibility.space.icon, title: MemoVisibility.space.displayName, count: metrics.spaceCount)
                    }
                }
            }

            if !metrics.tags.isEmpty {
                Section(String(localized: "Tags", comment: "Sidebar section header for tags")) {
                    ForEach(metrics.tags.prefix(30)) { tag in
                        sidebarRow(.tag(tag.name), icon: "tag", title: tag.name, count: tag.count)
                    }
                }
            }

            #if os(iOS)
            if onCompactSelection != nil {
                Section(String(localized: "Calendar", comment: "Library calendar section header")) {
                    SidebarCalendarView(
                        memoDateComponents: metrics.memoDateComponents,
                        onSelectDate: { onCompactSelection?() }
                    )
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }
            }
            #endif
        }
        .listStyle(.sidebar)
        .navigationTitle(
            onCompactSelection != nil
                ? String(localized: "Library", comment: "iPhone tab: library filters and tags")
                : String(localized: "Essays", comment: "Application name")
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if onCompactSelection == nil {
                VStack(spacing: 0) {
                    sidebarCalendarDrawer(metrics: metrics)
                    accountFooterBar
                }
            }
        }
        .sheet(isPresented: $showAddAccountSheet, onDismiss: {
            if appState.isLoggedIn {
                appState.accountReauthNeeded = nil
            }
        }) {
            LoginView()
                .environment(appState)
        }
        .sheet(isPresented: $showEditLocalProfileSheet) {
            LocalProfileEditorSheet()
                .environment(appState)
        }
        #if os(iOS)
        .sheet(isPresented: $showSettingsSheet) {
            NavigationStack {
                SettingsView()
                    .environment(appState)
            }
        }
        #endif
        .confirmationDialog(
            appState.isLocalMode
                ? String(localized: "Exit Local Mode?", comment: "Exit local mode confirmation title")
                : String(localized: "Sign Out of Current Account?", comment: "Sign out confirmation title"),
            isPresented: $showSignOutConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                appState.isLocalMode
                    ? String(localized: "Exit Local Mode", comment: "Confirm exiting local mode action")
                    : String(localized: "Sign Out", comment: "Confirm sign out action"),
                role: .destructive
            ) {
                appState.clearCredentials()
            }
            Button(String(localized: "Cancel", comment: "Cancel button"), role: .cancel) {}
        } message: {
            Text(
                appState.isLocalMode
                    ? String(localized: "Your local memos and attachments remain saved on this device. You can switch back to your local account at any time.", comment: "Exit local mode confirmation message")
                    : String(localized: "Local cached images will be cleared. You can sign in again at any time.", comment: "Sign out confirmation message")
            )
        }
        .confirmationDialog(
            String(localized: "Delete Account?", comment: "Confirmation title for deleting a saved account"),
            isPresented: Binding(
                get: { accountPendingDeletion != nil },
                set: { if !$0 { accountPendingDeletion = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = accountPendingDeletion {
                Button(String(localized: "Delete", comment: "Confirm delete account action"), role: .destructive) {
                    appState.removeAccount(target)
                    accountPendingDeletion = nil
                }
            }
            Button(String(localized: "Cancel", comment: "Cancel button"), role: .cancel) {
                accountPendingDeletion = nil
            }
        } message: {
            if let target = accountPendingDeletion {
                Text(
                    String(
                        localized: "Remove \"\(target.displayName)\" and its saved credentials from this device?",
                        comment: "Confirmation message for deleting a saved account"
                    )
                )
            }
        }
    }

    private func sidebarRow(
        _ selection: AppState.SidebarSelection,
        icon: String,
        title: String,
        count: Int
    ) -> some View {
        Label(title, systemImage: icon)
            .badge(count)
            .monospacedDigit()
            .tag(selection)
    }

    private var connectionStatusInfo: (icon: String, text: String, color: Color) {
        switch appState.connectionState {
        case .local:
            return ("internaldrive.fill", String(localized: "Local Mode", comment: "Status label for local server mode"), .green)
        case .checking:
            return ("arrow.triangle.2.circlepath", String(localized: "Checking…", comment: "Network status: Checking connection"), .secondary)
        case .online:
            return ("checkmark.circle.fill", String(localized: "Online", comment: "Network status: Online"), .green)
        case .authExpired:
            return ("exclamationmark.shield.fill", String(localized: "Auth Expired", comment: "Network status: Authentication expired or invalid"), .red)
        case .serverError:
            return ("exclamationmark.triangle.fill", String(localized: "Server Error", comment: "Network status: Server returned an error"), .orange)
        case .serverOffline:
            return ("icloud.slash", String(localized: "Server Offline", comment: "Network status: Server unreachable"), .orange)
        case .offline:
            return ("wifi.slash", String(localized: "Offline", comment: "Network status: Offline"), .secondary)
        }
    }

    private func sidebarCalendarDrawer(metrics: SidebarMetrics) -> some View {
        VStack(spacing: 0) {
            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.easeInOut, reduceMotion: reduceMotion)) {
                            showSidebarCalendar.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: showSidebarCalendar ? "chevron.down" : "chevron.right")
                                .font(LiquidGlassTheme.typography.caption2.weight(.semibold))
                                .frame(width: 12)
                            Text(String(localized: "Calendar", comment: "Sidebar calendar drawer header"))
                                .font(LiquidGlassTheme.typography.footnote.weight(.semibold))
                        }
                        .foregroundStyle(.secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        showSidebarCalendar
                            ? String(localized: "Collapse Calendar", comment: "Accessibility label to collapse sidebar calendar")
                            : String(localized: "Expand Calendar", comment: "Accessibility label to expand sidebar calendar")
                    )

                    Spacer()

                    if case .date = appState.sidebarSelection {
                        Button {
                            appState.sidebarSelection = .all
                        } label: {
                            Text(String(localized: "Clear", comment: "Clear active date filter"))
                                .font(LiquidGlassTheme.typography.caption2)
                                .foregroundStyle(LiquidGlassTheme.colors.accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if showSidebarCalendar {
                    SidebarCalendarView(
                        memoDateComponents: metrics.memoDateComponents,
                        isBorderless: true
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }

    private var accountFooterBar: some View {
        let status = connectionStatusInfo
        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                AccountAvatarView(
                    displayName: appState.currentUser?.displayNameResolved ?? String(localized: "Me", comment: "Fallback for user avatar if name is missing"),
                    avatarPath: appState.activeAccount?.avatarPath ?? appState.currentUser?.avatarUrl,
                    isLocalMode: appState.isLocalMode,
                    size: avatarSize,
                    revision: appState.avatarRevision
                )
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(
                        appState.currentUser?.displayNameResolved
                            ?? String(localized: "Guest", comment: "Fallback for user display name")
                    )
                    .font(LiquidGlassTheme.typography.subheadline.weight(.medium))
                    .foregroundStyle(LiquidGlassTheme.colors.text)
                    .lineLimit(1)

                    HStack(spacing: 4) {
                        Image(systemName: status.icon)
                            .font(LiquidGlassTheme.typography.caption2)
                        Text(status.text)
                            .font(LiquidGlassTheme.typography.caption)
                            .lineLimit(1)
                    }
                    .foregroundStyle(status.color)
                }
                .fixedSize(horizontal: false, vertical: true)
                .help(
                    appState.isLocalMode
                        ? String(localized: "Local Mode — stored on this device", comment: "Tooltip for local mode indicator")
                        : (appState.lastConnectionError ?? String(localized: "Connection Status", comment: "Tooltip for connection status label"))
                )
                .accessibilityElement(children: .combine)

                Spacer()

                Menu {
                    if !appState.isLocalMode && (appState.connectionState == .authExpired || appState.connectionState == .serverError) {
                        Button {
                            appState.accountReauthNeeded = appState.activeAccount
                            showAddAccountSheet = true
                        } label: {
                            Label(String(localized: "Re-authenticate This Account…", comment: "Menu item to re-sign in current broken remote account"), systemImage: "key.fill")
                        }
                    }

                    if !appState.isLocalMode {
                        Button {
                            appState.checkServerReachability()
                        } label: {
                            Label(String(localized: "Recheck Connection", comment: "Menu item to recheck server health"), systemImage: "arrow.clockwise")
                        }
                    }

                    if appState.isLocalMode {
                        Button {
                            showEditLocalProfileSheet = true
                        } label: {
                            Label(String(localized: "Edit Profile…", comment: "Menu item for editing local account profile"), systemImage: "person.crop.circle")
                        }
                    }

                    Button {
                        showAddAccountSheet = true
                    } label: {
                        Label(String(localized: "Add Account", comment: "Menu item for adding account"), systemImage: "person.badge.plus")
                    }

                    let accounts = AccountManager.shared.accounts
                    if accounts.count > 1 {
                        Menu {
                            ForEach(accounts) { account in
                                Button {
                                    appState.switchToAccount(account)
                                } label: {
                                    if account.id == AccountManager.shared.activeAccountID {
                                        Label(account.displayName, systemImage: "checkmark")
                                    } else if !appState.hasValidCredentials(for: account) {
                                        Label(account.displayName, systemImage: "exclamationmark.triangle")
                                    } else {
                                        Text(account.displayName)
                                    }
                                }
                            }
                        } label: {
                            Label(String(localized: "Switch Account", comment: "Menu item for switching account"), systemImage: "arrow.left.arrow.right")
                        }

                        Menu {
                            ForEach(accounts) { account in
                                Button(role: .destructive) {
                                    accountPendingDeletion = account
                                } label: {
                                    Label(account.displayName, systemImage: "trash")
                                }
                            }
                        } label: {
                            Label(String(localized: "Delete Account", comment: "Menu item for deleting a saved account"), systemImage: "trash")
                        }
                    }

                    #if os(iOS)
                    Button {
                        showSettingsSheet = true
                    } label: {
                        Label(String(localized: "Settings", comment: "Menu item for settings"), systemImage: "gear")
                    }
                    #endif

                    Divider()

                    Button(role: .destructive) {
                        showSignOutConfirmation = true
                    } label: {
                        Label(
                            appState.isLocalMode
                                ? String(localized: "Exit Local Mode", comment: "Menu item for exiting local mode")
                                : String(localized: "Sign Out", comment: "Menu item for signing out"),
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                #endif
                .accessibilityLabel(String(localized: "Account Options", comment: "Accessibility label for account menu button"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

/// Right-hand Inspector hosting Overview Metrics & Tag Cloud on macOS / iPadOS.
struct EssaysInspectorView: View {
    @Environment(AppState.self) var appState: AppState
    @Query(sort: \Memo.createdAt, order: .reverse) private var allMemos: [Memo]

    private let statColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    var body: some View {
        let metrics = SidebarView.computeMetrics(from: allMemos, appState: appState)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: String(localized: "Overview", comment: "Inspector section header for overview stats"))

                    LazyVGrid(columns: statColumns, spacing: 8) {
                        inspectorStatTile(
                            title: String(localized: "All Memos", comment: "Sidebar item for all memos"),
                            count: metrics.allCount,
                            icon: "note.text",
                            tint: LiquidGlassTheme.colors.accent,
                            selection: .all
                        )
                        inspectorStatTile(
                            title: String(localized: "Today", comment: "Sidebar item for today's memos"),
                            count: metrics.todayCount,
                            icon: "sun.max",
                            tint: .orange,
                            selection: .today
                        )
                        inspectorStatTile(
                            title: String(localized: "Past 7 Days", comment: "Sidebar item for memos in the last week"),
                            count: metrics.past7DaysCount,
                            icon: "clock.arrow.circlepath",
                            tint: .blue,
                            selection: .past7Days
                        )
                        inspectorStatTile(
                            title: String(localized: "Archived", comment: "Sidebar item for archived memos"),
                            count: metrics.archivedCount,
                            icon: "archivebox",
                            tint: .secondary,
                            selection: .archived
                        )
                    }

                    VStack(spacing: 0) {
                        inspectorMetricRow(
                            title: String(localized: "Attachments", comment: "Sidebar item for image gallery"),
                            icon: "photo.on.rectangle.angled",
                            count: metrics.attachmentCount
                        )
                        Divider()
                            .padding(.horizontal, 10)
                        inspectorMetricRow(
                            title: String(localized: "Tags", comment: "Sidebar section header for tags"),
                            icon: "tag",
                            count: metrics.tags.count
                        )
                    }
                    .contentCardSurface(cornerRadius: 10)
                }

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: String(localized: "Tag Cloud", comment: "Inspector section header for tags"))

                    if metrics.tags.isEmpty {
                        Text(String(localized: "No tags yet", comment: "Message shown when no tags are available"))
                            .font(LiquidGlassTheme.typography.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        FlowLayout(spacing: 6) {
                            ForEach(metrics.tags.prefix(50)) { tag in
                                TagLinkChip(tag: tag)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .navigationTitle(String(localized: "Inspector", comment: "Inspector panel title"))
    }

    private func inspectorStatTile(
        title: String,
        count: Int,
        icon: String,
        tint: Color,
        selection: AppState.SidebarSelection
    ) -> some View {
        let isSelected = appState.sidebarSelection == selection
        return Button {
            appState.sidebarSelection = selection
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: icon)
                        .font(LiquidGlassTheme.typography.callout)
                        .foregroundStyle(tint)
                    Spacer()
                    Text(count, format: .number)
                        .font(LiquidGlassTheme.typography.title3)
                        .monospacedDigit()
                        .foregroundStyle(LiquidGlassTheme.colors.text)
                }

                Text(title)
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentCardSurface(isSelected: isSelected, cornerRadius: 10)
        }
        .buttonStyle(.plain)
    }

    private func inspectorMetricRow(title: String, icon: String, count: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(LiquidGlassTheme.typography.caption)
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(title)
                .font(LiquidGlassTheme.typography.callout)
                .foregroundStyle(LiquidGlassTheme.colors.text)
            Spacer()
            Text(count, format: .number)
                .font(LiquidGlassTheme.typography.callout.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
    }
}

struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(LiquidGlassTheme.typography.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

struct TagLinkChip: View {
    let tag: Tag
    @Environment(AppState.self) var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    private var selection: AppState.SidebarSelection {
        .tag(tag.name)
    }

    private var isSelected: Bool {
        appState.sidebarSelection == selection
    }

    var body: some View {
        Button {
            appState.sidebarSelection = selection
        } label: {
            HStack(spacing: 4) {
                Text("#\(tag.name)")
                    .font(LiquidGlassTheme.typography.caption)

                if tag.count > 0 {
                    Text(tag.count, format: .number)
                        .font(LiquidGlassTheme.typography.caption2)
                        .monospacedDigit()
                        .opacity(0.75)
                }
            }
            .foregroundStyle(isSelected ? .white : LiquidGlassTheme.colors.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(
                        isSelected
                            ? LiquidGlassTheme.colors.accent
                            : (isHovered ? LiquidGlassTheme.colors.accent.opacity(0.22) : LiquidGlassTheme.colors.tagBackground)
                    )
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "Tag \(tag.name), \(tag.count) memos", comment: "Accessibility label for tag chip"))
        #if os(macOS)
        .onHover { hovering in
            withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.easeOut, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        #endif
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    struct Cache {
        var sizes: [CGSize] = []
        var maxWidth: CGFloat = -1
        var result: FlowResult?
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) })
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews) {
        cache.sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        cache.maxWidth = -1
        cache.result = nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.width ?? 0
        if let cached = cache.result, cache.maxWidth == width {
            return cached.size
        }
        let result = FlowResult(in: width, sizes: cache.sizes, spacing: spacing)
        cache.maxWidth = width
        cache.result = result
        return result.size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache
    ) {
        let width = bounds.width
        let result: FlowResult
        if let cached = cache.result, cache.maxWidth == width {
            result = cached
        } else {
            result = FlowResult(in: width, sizes: cache.sizes, spacing: spacing)
            cache.maxWidth = width
            cache.result = result
        }

        for (index, subview) in subviews.enumerated() where index < result.positions.count {
            let pos = result.positions[index]
            let size = index < cache.sizes.count ? cache.sizes[index] : subview.sizeThatFits(.unspecified)
            subview.place(
                at: CGPoint(x: bounds.minX + pos.x, y: bounds.minY + pos.y),
                proposal: ProposedViewSize(size)
            )
        }
    }

    struct FlowResult {
        var size: CGSize = .zero
        var positions: [CGPoint] = []

        init(in maxWidth: CGFloat, sizes: [CGSize], spacing: CGFloat) {
            var currentX: CGFloat = 0
            var currentY: CGFloat = 0
            var lineHeight: CGFloat = 0

            for size in sizes {
                if currentX + size.width > maxWidth, currentX > 0 {
                    currentX = 0
                    currentY += lineHeight + spacing
                    lineHeight = 0
                }

                positions.append(CGPoint(x: currentX, y: currentY))
                currentX += size.width + spacing
                lineHeight = max(lineHeight, size.height)
            }

            self.size = CGSize(width: maxWidth, height: currentY + lineHeight)
        }
    }
}

struct SidebarCalendarView: View {
    let memoDateComponents: Set<DateComponents>
    var isBorderless: Bool = false
    var onSelectDate: (() -> Void)? = nil

    @Environment(AppState.self) var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentMonth: Date = Date()
    @State private var days: [Date] = []
    @State private var showDateJumpPopover = false
    @State private var jumpDate: Date = Date()

    private var calendar: Calendar { Calendar.current }

    private var availableYears: [Int] {
        let currentYear = calendar.component(.year, from: Date())
        let earliestMemoYear = memoDateComponents.compactMap(\.year).min() ?? currentYear
        let startYear = min(earliestMemoYear, currentYear - 10)
        let endYear = max(currentYear + 2, calendar.component(.year, from: currentMonth))
        return Array(startYear...endYear).reversed()
    }

    private var selectedYearBinding: Binding<Int> {
        Binding(
            get: { calendar.component(.year, from: currentMonth) },
            set: { newYear in
                let month = calendar.component(.month, from: currentMonth)
                if let updated = calendar.date(from: DateComponents(year: newYear, month: month, day: 1)) {
                    withAnimation(LiquidGlassTheme.animation.adaptive(.easeInOut, reduceMotion: reduceMotion)) {
                        currentMonth = updated
                        jumpDate = updated
                    }
                }
            }
        )
    }

    private var selectedMonthBinding: Binding<Int> {
        Binding(
            get: { calendar.component(.month, from: currentMonth) },
            set: { newMonth in
                let year = calendar.component(.year, from: currentMonth)
                if let updated = calendar.date(from: DateComponents(year: year, month: newMonth, day: 1)) {
                    withAnimation(LiquidGlassTheme.animation.adaptive(.easeInOut, reduceMotion: reduceMotion)) {
                        currentMonth = updated
                        jumpDate = updated
                    }
                }
            }
        )
    }

    private var localizedWeekdayHeaders: [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let startIndex = max(0, calendar.firstWeekday - 1)
        return Array(symbols[startIndex...] + symbols[..<startIndex])
    }

    private func computeDays() {
        guard let monthInterval = calendar.dateInterval(of: .month, for: currentMonth),
              let monthFirstWeek = calendar.dateInterval(of: .weekOfMonth, for: monthInterval.start),
              let monthLastWeek = calendar.dateInterval(of: .weekOfMonth, for: monthInterval.end.addingTimeInterval(-1)) else {
            self.days = []
            return
        }
        var dates: [Date] = []
        var date = monthFirstWeek.start
        while date < monthLastWeek.end {
            dates.append(date)
            guard let nextDate = calendar.date(byAdding: .day, value: 1, to: date) else {
                break
            }
            date = nextDate
        }
        self.days = dates
    }

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("yLLLL")
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: isBorderless ? 6 : 10) {
            headerView
            if isBorderless {
                calendarGrid
            } else {
                calendarGrid
                    .padding(10)
                    .contentCardSurface(cornerRadius: 12)
            }
        }
        .onAppear {
            computeDays()
        }
        .onChange(of: currentMonth) { _, _ in
            computeDays()
        }
    }

    private var headerView: some View {
        HStack(spacing: 4) {
            Button {
                if case .date(let selected) = appState.sidebarSelection {
                    jumpDate = selected
                } else {
                    jumpDate = currentMonth
                }
                showDateJumpPopover.toggle()
            } label: {
                HStack(spacing: 3) {
                    Text(Self.monthFormatter.string(from: currentMonth))
                        .font(LiquidGlassTheme.typography.subheadline.weight(.semibold))
                        .foregroundStyle(LiquidGlassTheme.colors.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Image(systemName: "chevron.down")
                        .font(LiquidGlassTheme.typography.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(String(localized: "Jump to Date", comment: "Tooltip for calendar month/year jump button"))
            .accessibilityLabel(String(localized: "Jump to Date", comment: "Accessibility label for calendar jump button"))
            .popover(isPresented: $showDateJumpPopover, arrowEdge: .trailing) {
                dateJumpPopoverContent
            }

            Spacer(minLength: 4)

            HStack(spacing: isBorderless ? 2 : 4) {
                Button {
                    changeMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(LiquidGlassTheme.typography.caption.weight(.semibold))
                        .frame(minWidth: isBorderless ? 22 : 28, minHeight: 24)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "Previous Month", comment: "Accessibility label for previous month button"))

                Button {
                    withAnimation(LiquidGlassTheme.animation.adaptive(.easeInOut, reduceMotion: reduceMotion)) {
                        currentMonth = Date()
                    }
                } label: {
                    Text(String(localized: "Today", comment: "Button to jump calendar to current month"))
                        .font(LiquidGlassTheme.typography.caption)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, isBorderless ? 4 : 6)
                        .frame(minHeight: 24)
                }
                .accessibilityLabel(String(localized: "Jump to Today", comment: "Accessibility label for today button"))

                Button {
                    changeMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(LiquidGlassTheme.typography.caption.weight(.semibold))
                        .frame(minWidth: isBorderless ? 22 : 28, minHeight: 24)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "Next Month", comment: "Accessibility label for next month button"))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
    }

    private var calendarGrid: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

        return LazyVGrid(columns: columns, spacing: isBorderless ? 3 : 6) {
            ForEach(Array(localizedWeekdayHeaders.enumerated()), id: \.offset) { _, day in
                Text(day)
                    .font(LiquidGlassTheme.typography.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }

            ForEach(days, id: \.timeIntervalSince1970) { date in
                let comps = calendar.dateComponents([.year, .month, .day], from: date)
                DayButton(
                    date: date,
                    currentMonth: currentMonth,
                    calendar: calendar,
                    hasMemo: memoDateComponents.contains(comps),
                    isCompact: isBorderless,
                    onSelectDate: onSelectDate
                )
            }
        }
    }

    private var dateJumpPopoverContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(String(localized: "Jump to Date", comment: "Popover title for jumping to a specific year, month, or day"))
                .font(LiquidGlassTheme.typography.headline)

            HStack(spacing: 8) {
                Picker(String(localized: "Year", comment: "Year picker label"), selection: selectedYearBinding) {
                    ForEach(availableYears, id: \.self) { year in
                        Text(String(year)).tag(year)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)

                Picker(String(localized: "Month", comment: "Month picker label"), selection: selectedMonthBinding) {
                    ForEach(1...12, id: \.self) { month in
                        Text(calendar.monthSymbols[month - 1]).tag(month)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text(String(localized: "Exact Date", comment: "Label for exact date picker in calendar popover"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    DatePicker(
                        String(localized: "Exact Date", comment: "Label for exact date picker in calendar popover"),
                        selection: $jumpDate,
                        displayedComponents: [.date]
                    )
                    .labelsHidden()
                    #if os(macOS)
                    .datePickerStyle(.stepperField)
                    #else
                    .datePickerStyle(.compact)
                    #endif

                    Spacer(minLength: 4)

                    Button(String(localized: "Go", comment: "Button to jump to selected date")) {
                        jumpToExactDate(jumpDate)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                }
            }

            HStack {
                Button(String(localized: "Jump to Today", comment: "Accessibility label for today button")) {
                    jumpToExactDate(Date())
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer()

                Button(String(localized: "Done", comment: "Dismiss popover button")) {
                    showDateJumpPopover = false
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }
        }
        .padding(16)
        #if os(macOS)
        .frame(width: 260)
        #endif
    }

    private func jumpToExactDate(_ date: Date) {
        withAnimation(LiquidGlassTheme.animation.adaptive(.easeInOut, reduceMotion: reduceMotion)) {
            currentMonth = date
            appState.sidebarSelection = .date(date)
        }
        onSelectDate?()
        showDateJumpPopover = false
    }

    private func changeMonth(by value: Int) {
        if let newMonth = calendar.date(byAdding: .month, value: value, to: currentMonth) {
            withAnimation(LiquidGlassTheme.animation.adaptive(.easeInOut, reduceMotion: reduceMotion)) {
                currentMonth = newMonth
            }
        }
    }
}

struct DayButton: View {
    let date: Date
    let currentMonth: Date
    let calendar: Calendar
    let hasMemo: Bool
    var isCompact: Bool = false
    var onSelectDate: (() -> Void)? = nil

    @Environment(AppState.self) var appState: AppState
    @ScaledMetric(relativeTo: .caption) private var dayBadgeSize: CGFloat = 24

    private var selection: AppState.SidebarSelection {
        .date(date)
    }

    var body: some View {
        let isCurrentMonth = calendar.isDate(date, equalTo: currentMonth, toGranularity: .month)
        let isSelected = appState.sidebarSelection == selection
        let isToday = calendar.isDateInToday(date)

        Button {
            appState.sidebarSelection = selection
            onSelectDate?()
        } label: {
            VStack(spacing: isCompact ? 1 : 2) {
                Text(calendar.component(.day, from: date), format: .number)
                    .font(LiquidGlassTheme.typography.caption.weight(isSelected || isToday ? .semibold : .regular))
                    .monospacedDigit()
                    .frame(minWidth: isCompact ? 22 : dayBadgeSize, minHeight: isCompact ? 22 : dayBadgeSize)
                    .foregroundStyle(
                        isCurrentMonth
                            ? (isSelected ? .white : (isToday ? LiquidGlassTheme.colors.accent : LiquidGlassTheme.colors.text))
                            : LiquidGlassTheme.colors.tertiaryText.opacity(0.45)
                    )
                    .background {
                        if isSelected {
                            Circle().fill(LiquidGlassTheme.colors.accent)
                        } else if isToday {
                            Circle().stroke(LiquidGlassTheme.colors.accent, lineWidth: 1)
                        }
                    }

                Circle()
                    .fill(
                        hasMemo
                            ? (isSelected
                                ? .white
                                : (isCurrentMonth ? LiquidGlassTheme.colors.accent : LiquidGlassTheme.colors.accent.opacity(0.35)))
                            : Color.clear
                    )
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: isCompact ? 27 : 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityDateLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityDateLabel: String {
        let formattedDate = date.formatted(date: .long, time: .omitted)
        if hasMemo {
            return String(localized: "\(formattedDate), has memos", comment: "Accessibility label for calendar day with memos")
        }
        return formattedDate
    }
}

/// 共用圆形账户头像组件：优先展示本地自定义图片，未设置时回退首字母渐变头像
struct AccountAvatarView: View {
    let displayName: String
    let avatarPath: String?
    let isLocalMode: Bool
    let size: CGFloat
    let revision: Int

    var body: some View {
        Group {
            if let image = loadedImage {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(isLocalMode ? Color.green.gradient : LiquidGlassTheme.colors.accent.gradient)
                    .frame(width: size, height: size)
                    .overlay(
                        Text(displayName.prefix(1).uppercased())
                            .font(.system(size: max(12, size * 0.44), weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                    )
            }
        }
        .id("\(avatarPath ?? "")-\(revision)")
    }

    private var loadedImage: Image? {
        guard let avatarPath, !avatarPath.isEmpty, FileManager.default.fileExists(atPath: avatarPath) else {
            return nil
        }
        #if os(macOS)
        guard let nsImage = NSImage(contentsOfFile: avatarPath) else { return nil }
        return Image(nsImage: nsImage)
        #else
        guard let uiImage = UIImage(contentsOfFile: avatarPath) else { return nil }
        return Image(uiImage: uiImage)
        #endif
    }
}

/// 本地账户资料编辑弹窗（昵称 + 头像）
struct LocalProfileEditorSheet: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var nickname: String = ""
    @State private var errorMessage: String?
    #if os(iOS)
    @State private var selectedPhotoItem: PhotosPickerItem?
    #endif

    private var hasCustomAvatar: Bool {
        !(appState.activeAccount?.avatarPath?.isEmpty ?? true)
    }

    var body: some View {
        VStack(spacing: 20) {
            Text(String(localized: "Edit Local Profile", comment: "Sheet title for editing local account profile"))
                .font(LiquidGlassTheme.typography.headline)

            VStack(spacing: 12) {
                AccountAvatarView(
                    displayName: nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? (appState.currentUser?.displayNameResolved ?? String(localized: "Local Account", comment: "Default local account name"))
                        : nickname,
                    avatarPath: appState.activeAccount?.avatarPath,
                    isLocalMode: true,
                    size: 72,
                    revision: appState.avatarRevision
                )

                HStack(spacing: 10) {
                    #if os(macOS)
                    Button(String(localized: "Change Avatar…", comment: "Button to pick local account avatar")) {
                        pickMacAvatar()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    #else
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Text(String(localized: "Change Avatar…", comment: "Button to pick local account avatar"))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    #endif

                    if hasCustomAvatar {
                        Button(String(localized: "Remove Avatar", comment: "Button to remove custom avatar"), role: .destructive) {
                            appState.removeLocalAccountAvatar()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(String(localized: "Nickname", comment: "Label for local account nickname"))
                    .font(LiquidGlassTheme.typography.footnote.weight(.medium))
                    .foregroundStyle(.secondary)

                TextField(
                    String(localized: "Enter nickname", comment: "Placeholder for local account nickname"),
                    text: $nickname
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    saveProfile()
                }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Button(String(localized: "Cancel", comment: "Cancel button"), role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(String(localized: "Save", comment: "Save button text")) {
                    saveProfile()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(nickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 340)
        #endif
        .onAppear {
            nickname = appState.activeAccount?.displayName
                ?? appState.currentUser?.displayNameResolved
                ?? String(localized: "Local Account", comment: "Default local account name")
        }
        #if os(iOS)
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                do {
                    if let data = try await newItem.loadTransferable(type: Data.self) {
                        try appState.updateLocalAccountAvatar(imageData: data)
                        errorMessage = nil
                    }
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        }
        #endif
    }

    private func saveProfile() {
        do {
            try appState.updateLocalAccountNickname(nickname)
            errorMessage = nil
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    #if os(macOS)
    private func pickMacAvatar() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = String(localized: "Choose", comment: "Confirm button for avatar image picker")
        panel.message = String(localized: "Choose an image for your local account avatar.", comment: "Message for avatar picker panel")

        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            try appState.updateLocalAccountAvatar(imageData: data)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    #endif
}
