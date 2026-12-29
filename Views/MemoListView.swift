import SwiftUI
import CoreLocation
import QuickLook
import MapKit
import UniformTypeIdentifiers
import SwiftData
#if os(macOS)
import AppKit
#endif

// MARK: - Timeline Data Snapshots & Pure Builder

struct MemoAttachmentSnapshot: Identifiable, Equatable, Sendable {
    let id: String
    let filename: String
    let isImage: Bool
    let resolvedURLs: [URL]
}

struct MemoLocationSnapshot: Equatable, Sendable {
    let placeholder: String?
    let latitude: Double
    let longitude: Double
}

struct MemoRelationPreview: Identifiable, Equatable, Sendable {
    let id: String
    let targetName: String
    let shortId: String
    let previewText: String?
}

struct MemoCardSnapshot: Identifiable, Equatable, Sendable {
    let id: String
    let truncatedContent: String
    let relativeCreatedAt: String
    let pinned: Bool
    let state: MemoState
    let visibility: MemoVisibility
    let isPendingSync: Bool
    let isLocalMode: Bool
    let canOpenAI: Bool
    let commentCount: Int
    let tags: [String]
    let attachments: [MemoAttachmentSnapshot]
    let location: MemoLocationSnapshot?
    let outgoingRelations: [MemoRelationPreview]
    let incomingRelations: [MemoRelationPreview]
}

enum TimelineRow: Identifiable {
    case pinnedHeader
    case timelineHeader(hasPinnedAbove: Bool)
    case dayHeader(date: Date, isFirst: Bool)
    case memo(snapshot: MemoCardSnapshot, memo: Memo, visibleIndex: Int?)
    case loadMore

    var id: String {
        switch self {
        case .pinnedHeader:
            return "header_pinned"
        case .timelineHeader:
            return "header_timeline"
        case .dayHeader(let date, _):
            return "day_\(Int(date.timeIntervalSince1970))"
        case .memo(let snapshot, _, _):
            return snapshot.id
        case .loadMore:
            return "footer_load_more"
        }
    }
}

struct MemoTimelineResult {
    let rows: [TimelineRow]
    let totalFilteredCount: Int
    let visibleTimelineCount: Int
    let filteredMemoIndexByID: [String: Int]
    let hasMore: Bool
    let isEmpty: Bool
}

@MainActor
enum MemoTimelineBuilder {
    static func build(
        allMemos: [Memo],
        allRelations: [Relation],
        sidebarSelection: AppState.SidebarSelection?,
        searchText: String,
        displayedMemoCount: Int,
        isLocalMode: Bool,
        serverURL: String,
        canOpenAI: Bool,
        memosByName: [String: Memo],
        matchesActiveAccount: (String?, String?) -> Bool,
        calendar: Calendar = .current
    ) -> MemoTimelineResult {
        let base = allMemos.filter {
            !$0.isDeleted
                && matchesActiveAccount($0.accountID, $0.name)
                && !$0.isSystemCommentMemo
        }
        let sidebarFiltered = applySidebarSelectionFilter(
            base,
            selection: sidebarSelection,
            calendar: calendar
        )
        let terms = keywordTerms(from: searchText)
        let allFiltered = applyKeywordFilter(sidebarFiltered, terms: terms)

        var filteredMemoIndexByID: [String: Int] = [:]
        filteredMemoIndexByID.reserveCapacity(allFiltered.count)
        for (idx, memo) in allFiltered.enumerated() {
            filteredMemoIndexByID[memo.name] = idx
        }

        let visible = Array(allFiltered.prefix(max(0, displayedMemoCount)))
        let hasMore = allFiltered.count > visible.count

        guard !visible.isEmpty else {
            return MemoTimelineResult(
                rows: [],
                totalFilteredCount: allFiltered.count,
                visibleTimelineCount: 0,
                filteredMemoIndexByID: filteredMemoIndexByID,
                hasMore: false,
                isEmpty: true
            )
        }

        let visibleNames = Set(visible.map(\.name))

        // Batch-aggregate comment counts and reference relations once per snapshot
        // to avoid per-card synchronous SwiftData fetches during scrolling.
        var childCommentCounts: [String: Int] = [:]
        var fallbackMemosByName: [String: Memo] = [:]
        for memo in allMemos where !memo.isDeleted {
            if let parent = memo.parentName, !parent.isEmpty, visibleNames.contains(parent) {
                childCommentCounts[parent, default: 0] += 1
            }
            if memosByName[memo.name] == nil {
                fallbackMemosByName[memo.name] = memo
            }
        }

        var relationCommentCounts: [String: Int] = [:]
        var outgoingByMemo: [String: [MemoRelationPreview]] = [:]
        var incomingByMemo: [String: [MemoRelationPreview]] = [:]

        for relation in allRelations where !relation.isDeleted {
            let sourceName = relation.memo
            let targetName = relation.relatedMemo
            let sourceVisible = visibleNames.contains(sourceName)
            let targetVisible = visibleNames.contains(targetName)
            guard sourceVisible || targetVisible else { continue }

            if relation.type == .comment {
                if sourceVisible {
                    relationCommentCounts[sourceName, default: 0] += 1
                }
                if targetVisible && targetName != sourceName {
                    relationCommentCounts[targetName, default: 0] += 1
                }
            } else {
                if sourceVisible {
                    outgoingByMemo[sourceName, default: []].append(
                        makeRelationPreview(
                            relationID: relation.id,
                            targetName: targetName,
                            memosByName: memosByName,
                            fallbackMemosByName: fallbackMemosByName
                        )
                    )
                }
                if targetVisible {
                    incomingByMemo[targetName, default: []].append(
                        makeRelationPreview(
                            relationID: relation.id,
                            targetName: sourceName,
                            memosByName: memosByName,
                            fallbackMemosByName: fallbackMemosByName
                        )
                    )
                }
            }
        }

        func makeSnapshot(for memo: Memo) -> MemoCardSnapshot {
            let commentCount = max(
                memo.remoteCommentCount,
                max(
                    relationCommentCounts[memo.name] ?? 0,
                    childCommentCounts[memo.name] ?? 0
                )
            )

            let tags: [String]
            let attachmentSnapshots: [MemoAttachmentSnapshot]
            let locationSnapshot: MemoLocationSnapshot?

            if !memo.isDeleted {
                tags = memo.tags
                attachmentSnapshots = memo.attachments.map { attachment in
                    MemoAttachmentSnapshot(
                        id: attachment.id,
                        filename: attachment.filename,
                        isImage: attachment.isImage,
                        resolvedURLs: attachment.isImage
                            ? attachment.resolvedURLs(serverURL: serverURL)
                            : []
                    )
                }
                if let loc = memo.location {
                    locationSnapshot = MemoLocationSnapshot(
                        placeholder: loc.placeholder,
                        latitude: loc.latitude,
                        longitude: loc.longitude
                    )
                } else {
                    locationSnapshot = nil
                }
            } else {
                tags = []
                attachmentSnapshots = []
                locationSnapshot = nil
            }

            return MemoCardSnapshot(
                id: memo.name,
                truncatedContent: memo.content.isEmpty ? "" : memo.truncatedContent,
                relativeCreatedAt: memo.relativeCreatedAtDescription,
                pinned: memo.pinned,
                state: memo.state,
                visibility: memo.visibility,
                isPendingSync: memo.isPendingSync,
                isLocalMode: isLocalMode,
                canOpenAI: canOpenAI,
                commentCount: commentCount,
                tags: tags,
                attachments: attachmentSnapshots,
                location: locationSnapshot,
                outgoingRelations: outgoingByMemo[memo.name] ?? [],
                incomingRelations: incomingByMemo[memo.name] ?? []
            )
        }

        let showingArchivedOnly = sidebarSelection == .archived
        let pinned = showingArchivedOnly
            ? []
            : visible.filter { $0.pinned && $0.state == .normal }
        let unpinned = showingArchivedOnly
            ? visible.filter { $0.state == .archived }
            : visible.filter { !$0.pinned && $0.state == .normal }

        var rows: [TimelineRow] = []
        rows.reserveCapacity(visible.count + 16)

        if !pinned.isEmpty {
            rows.append(.pinnedHeader)
            for memo in pinned {
                rows.append(.memo(snapshot: makeSnapshot(for: memo), memo: memo, visibleIndex: nil))
            }
        }

        if !unpinned.isEmpty {
            rows.append(.timelineHeader(hasPinnedAbove: !pinned.isEmpty))

            let grouped = Dictionary(grouping: unpinned) { memo in
                calendar.startOfDay(for: memo.createdAt)
            }
            let sortedDays = grouped.keys.sorted(by: >)

            var timelineIndex = 0
            for (dayIdx, dayDate) in sortedDays.enumerated() {
                rows.append(.dayHeader(date: dayDate, isFirst: dayIdx == 0))
                if let dayMemos = grouped[dayDate] {
                    for memo in dayMemos {
                        rows.append(
                            .memo(
                                snapshot: makeSnapshot(for: memo),
                                memo: memo,
                                visibleIndex: timelineIndex
                            )
                        )
                        timelineIndex += 1
                    }
                }
            }
        }

        if hasMore {
            rows.append(.loadMore)
        }

        return MemoTimelineResult(
            rows: rows,
            totalFilteredCount: allFiltered.count,
            visibleTimelineCount: unpinned.count,
            filteredMemoIndexByID: filteredMemoIndexByID,
            hasMore: hasMore,
            isEmpty: false
        )
    }

    private static func makeRelationPreview(
        relationID: String,
        targetName: String,
        memosByName: [String: Memo],
        fallbackMemosByName: [String: Memo]
    ) -> MemoRelationPreview {
        let shortId = targetName.split(separator: "/").last.map(String.init) ?? targetName
        let targetMemo = memosByName[targetName] ?? fallbackMemosByName[targetName]
        let previewText: String?
        if let targetMemo, !targetMemo.isDeleted {
            let preview = targetMemo.relationPreviewContent
            if preview.count > 100 {
                previewText = String(preview.prefix(100)) + "..."
            } else {
                previewText = preview
            }
        } else {
            previewText = nil
        }
        return MemoRelationPreview(
            id: "\(relationID)->\(targetName)",
            targetName: targetName,
            shortId: shortId,
            previewText: previewText
        )
    }

    private static func applySidebarSelectionFilter(
        _ memos: [Memo],
        selection: AppState.SidebarSelection?,
        calendar: Calendar
    ) -> [Memo] {
        guard let selection else { return memos }
        switch selection {
        case .all:
            return memos.filter { $0.state == .normal }
        case .today:
            let today = calendar.startOfDay(for: Date())
            return memos.filter { $0.state == .normal && $0.createdAt >= today }
        case .past7Days:
            let weekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
            return memos.filter { $0.state == .normal && $0.createdAt >= weekAgo }
        case .archived:
            return memos.filter { $0.state == .archived }
        case .attachments:
            return memos.filter { $0.state == .normal && !$0.attachments.isEmpty }
        case .publicMemos:
            return memos.filter { $0.state == .normal && $0.visibility == .public }
        case .protectedMemos:
            return memos.filter { $0.state == .normal && $0.visibility == .protected }
        case .privateMemos:
            return memos.filter { $0.state == .normal && $0.visibility == .private }
        case .spaceMemos:
            return memos.filter { $0.state == .normal && $0.visibility == .space }
        case .tag(let tagName):
            return memos.filter { memo in
                memo.state == .normal && memo.tags.contains(tagName)
            }
        case .date(let date):
            let start = calendar.startOfDay(for: date)
            guard let end = calendar.date(byAdding: .day, value: 1, to: start) else {
                return memos
            }
            return memos.filter { $0.createdAt >= start && $0.createdAt < end }
        case .outbox:
            return memos.filter { $0.state == .normal }
        }
    }

    private static func keywordTerms(from searchText: String) -> [String] {
        let search = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !search.isEmpty else { return [] }
        return search
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .map { $0.lowercased() }
            .filter { term in
                !term.hasPrefix("is:")
                    && !term.hasPrefix("visibility:")
                    && !term.hasPrefix("pinned:")
                    && !term.hasPrefix("created:")
            }
    }

    private static func applyKeywordFilter(_ memos: [Memo], terms: [String]) -> [Memo] {
        guard !terms.isEmpty else { return memos }
        return memos.filter { memo in
            terms.allSatisfy { term in
                memo.content.localizedCaseInsensitiveContains(term)
                    || memo.tags.contains { $0.localizedCaseInsensitiveContains(term) }
            }
        }
    }
}

// MARK: - MemoListView

struct MemoListView: View {
    @Environment(AppState.self) var appState: AppState
    @State private var showComposeSheet = false
    @State private var showSyncQueue = false
    @State private var showAIAssistant = false
    @State private var aiMemoTarget: Memo?
    @State private var isSearchPresented = false
    @State private var memoToEdit: Memo?

    @AppStorage("enableAIFeatures") private var enableAIFeatures = true
    @State private var aiAvailabilityState: AIAssistantAvailabilityState = .currentSync
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isCompact: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
    }

    private var canOpenAI: Bool {
        enableAIFeatures && aiAvailabilityState.isAvailable
    }

    var body: some View {
        @Bindable var appState = appState
        VStack(spacing: 0) {
            if appState.isGalleryMode {
                AttachmentsGridView()
                    .toolbar {
                        ToolbarItem(placement: .navigation) {
                            Button {
                                appState.isGalleryMode = false
                            } label: {
                                Image(systemName: "chevron.left")
                            }
                            .accessibilityLabel(String(localized: "Back to Timeline", comment: "Accessibility label for back button"))
                        }
                    }
            } else {
                // Isolated Quick Capture bar so typing never re-evaluates the timeline list.
                VStack(spacing: 0) {
                    QuickCaptureBar()
                        .padding(.horizontal, isCompact ? 16 : 20)
                        .padding(.vertical, isCompact ? 10 : 12)

                    Divider()
                        .opacity(0.35)
                }
                .zIndex(1)

                MemoTimelineDataView(
                    isCompact: isCompact,
                    canOpenAI: canOpenAI,
                    onOpenCompose: { showComposeSheet = true },
                    onEditMemo: { memoToEdit = $0 },
                    onOpenAI: { aiMemoTarget = $0 },
                    onRefresh: { await refreshMemos() }
                )
            }
        }
        .searchable(
            text: $appState.searchText,
            isPresented: $isSearchPresented,
            prompt: String(localized: "Search ideas, tags, keywords...", comment: "Search bar placeholder")
        )
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in
            isSearchPresented = true
        }
        .navigationTitle(String(localized: "Timeline", comment: "Navigation title for the main list view"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if canOpenAI {
                    Button {
                        showAIAssistant.toggle()
                    } label: {
                        Image(systemName: AIAssistantAvailabilityState.standardIconName)
                    }
                    .help(String(localized: "Apple Intelligence", comment: "Help text for AI assistant button"))
                    .accessibilityLabel(String(localized: "Apple Intelligence", comment: "Accessibility label for AI assistant button"))
                    .popover(isPresented: $showAIAssistant, arrowEdge: .bottom) {
                        if let target = appState.selectedMemoForDetail
                            ?? appState.selectedMemo
                            ?? appState.memos.first(where: { !$0.isDeleted && !$0.isSystemCommentMemo && $0.state == .normal })
                        {
                            AIAssistantView(memo: target)
                                .environment(appState)
                        } else {
                            ContentUnavailableView {
                                Label(
                                    String(localized: "No Memo Selected", comment: "AI assistant empty state"),
                                    systemImage: "note.text"
                                )
                            } description: {
                                Text(String(localized: "Create or select a memo to use Apple Intelligence.", comment: "AI assistant empty state description"))
                            }
                            .frame(width: 260, height: 150)
                        }
                    }
                }

                if !appState.isLocalMode {
                    Button {
                        showSyncQueue.toggle()
                    } label: {
                        Image(systemName: SyncEngine.shared.isSyncing ? "arrow.triangle.2.circlepath.icloud.fill" : "icloud.and.arrow.up")
                            .symbolEffect(.bounce, value: SyncEngine.shared.isSyncing)
                    }
                    .help(String(localized: "Sync Queue", comment: "Help text for sync queue button"))
                    .accessibilityLabel(String(localized: "Sync Queue", comment: "Accessibility label for sync queue button"))
                    .popover(isPresented: $showSyncQueue, arrowEdge: .bottom) {
                        SyncQueueView()
                            .frame(width: 350, height: 450)
                    }

                    Button {
                        Task {
                            await refreshMemos()
                        }
                    } label: {
                        if appState.isLoading {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .disabled(appState.isLoading)
                    .help(String(localized: "Refresh", comment: "Help text for refresh button"))
                    .accessibilityLabel(String(localized: "Refresh Memos", comment: "Accessibility label for refresh button"))
                }

                Button {
                    showComposeSheet = true
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .help(String(localized: "Compose (⌘N)", comment: "Help text for compose button"))
                .accessibilityLabel(String(localized: "New Memo", comment: "Accessibility label for compose button"))

                #if os(macOS)
                Button {
                    NotificationCenter.default.post(name: .toggleInspector, object: nil)
                } label: {
                    Image(systemName: "sidebar.trailing")
                }
                .help(String(localized: "Toggle Calendar & Tag Inspector", comment: "Help text for inspector toggle"))
                .accessibilityLabel(String(localized: "Toggle Inspector", comment: "Accessibility label for inspector toggle"))
                #endif
            }
        }
        .background(LiquidGlassTheme.colors.background)
        .sheet(item: $memoToEdit) { memo in
            ComposeMemoView(editingMemo: memo)
        }
        .sheet(item: $aiMemoTarget) { memo in
            AIAssistantView(memo: memo)
                .environment(appState)
        }
        .sheet(isPresented: $showComposeSheet) {
            ComposeMemoView()
        }
        .task {
            aiAvailabilityState = await AIAssistantAvailabilityState.current()
        }
    }

    private func refreshMemos() async {
        if appState.isLocalMode { return }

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
            appState.reportRemoteFailure(error)
            appState.errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Timeline Data Layer (Isolated from Selection Changes)

/// Owns SwiftData queries and builds the flattened timeline snapshot without observing
/// `appState.selectedMemoForDetail`, so clicking a card never recomputes filters or groups.
private struct MemoTimelineDataView: View {
    @Environment(AppState.self) private var appState: AppState
    @Query(sort: \Memo.createdAt, order: .reverse) private var allMemos: [Memo]
    @Query private var allRelations: [Relation]

    let isCompact: Bool
    let canOpenAI: Bool
    let onOpenCompose: () -> Void
    let onEditMemo: (Memo) -> Void
    let onOpenAI: (Memo) -> Void
    let onRefresh: () async -> Void

    @State private var displayedMemoCount: Int = 50
    private let pageSize: Int = 50
    private let preloadThreshold: Int = 15

    var body: some View {
        let timeline = MemoTimelineBuilder.build(
            allMemos: allMemos,
            allRelations: allRelations,
            sidebarSelection: appState.sidebarSelection,
            searchText: appState.searchText,
            displayedMemoCount: displayedMemoCount,
            isLocalMode: appState.isLocalMode,
            serverURL: appState.serverURL,
            canOpenAI: canOpenAI,
            memosByName: appState.memosByName,
            matchesActiveAccount: { accountID, memoName in
                appState.matchesActiveAccount(accountID: accountID, memoName: memoName)
            }
        )

        MemoTimelineListView(
            timeline: timeline,
            isCompact: isCompact,
            preloadThreshold: preloadThreshold,
            onOpenCompose: onOpenCompose,
            onEditMemo: onEditMemo,
            onOpenAI: onOpenAI,
            onRefresh: onRefresh,
            onLoadMore: {
                displayedMemoCount = min(timeline.totalFilteredCount, displayedMemoCount + pageSize)
            },
            onExpandWindowToInclude: { requiredIndex in
                let targetCount = min(timeline.totalFilteredCount, max(displayedMemoCount, requiredIndex + 1))
                if targetCount > displayedMemoCount {
                    displayedMemoCount = targetCount
                }
            }
        )
        .onChange(of: appState.sidebarSelection) { _, _ in
            displayedMemoCount = pageSize
        }
        .onChange(of: appState.searchText) { _, _ in
            displayedMemoCount = pageSize
        }
        .onAppear {
            if displayedMemoCount < pageSize {
                displayedMemoCount = pageSize
            }
        }
    }
}

// MARK: - Timeline Scroll Layer (True Flat LazyVStack)

private struct MemoTimelineListView: View {
    @Environment(AppState.self) private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let timeline: MemoTimelineResult
    let isCompact: Bool
    let preloadThreshold: Int
    let onOpenCompose: () -> Void
    let onEditMemo: (Memo) -> Void
    let onOpenAI: (Memo) -> Void
    let onRefresh: () async -> Void
    let onLoadMore: () -> Void
    let onExpandWindowToInclude: (Int) -> Void

    var body: some View {
        let selectedMemoID = appState.selectedMemoForDetail?.id

        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if timeline.isEmpty {
                        emptyStateView
                            .padding(.top, 40)
                    } else {
                        ForEach(timeline.rows) { row in
                            switch row {
                            case .pinnedHeader:
                                SectionHeader(
                                    title: String(
                                        localized: "Pinned Inspiration",
                                        comment: "Section header for pinned memos"
                                    )
                                )
                            case .timelineHeader(let hasPinnedAbove):
                                SectionHeader(
                                    title: String(
                                        localized: "Timeline",
                                        comment: "Section header for the timeline of memos"
                                    )
                                )
                                .padding(.top, hasPinnedAbove ? 12 : 0)
                            case .dayHeader(let date, let isFirst):
                                DaySectionHeader(date: date)
                                    .padding(.top, isFirst ? 2 : 12)
                            case .memo(let snapshot, let memo, let visibleIndex):
                                MemoCard(
                                    memo: memo,
                                    snapshot: snapshot,
                                    isSelected: selectedMemoID == snapshot.id,
                                    onSelect: {
                                        withAnimation(
                                            LiquidGlassTheme.animation.adaptive(
                                                LiquidGlassTheme.animation.spring,
                                                reduceMotion: reduceMotion
                                            )
                                        ) {
                                            appState.selectedMemoForDetail = memo
                                        }
                                    },
                                    onJumpToMemo: { targetName in
                                        appState.scrollToMemoID = targetName
                                    },
                                    onEdit: { onEditMemo(memo) },
                                    onOpenAI: snapshot.canOpenAI ? { onOpenAI(memo) } : nil
                                )
                                .equatable()
                                .id(snapshot.id)
                                .onAppear {
                                    guard timeline.hasMore, let index = visibleIndex else { return }
                                    let triggerIndex = max(0, timeline.visibleTimelineCount - preloadThreshold)
                                    if index >= triggerIndex {
                                        onLoadMore()
                                    }
                                }
                            case .loadMore:
                                HStack {
                                    Spacer()
                                    Button {
                                        onLoadMore()
                                    } label: {
                                        Text(String(localized: "Load More", comment: "Button to load next page of memos"))
                                            .font(LiquidGlassTheme.typography.caption)
                                    }
                                    .buttonStyle(.borderless)
                                    .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.top, 8)
                            }
                        }
                    }
                }
                .padding(isCompact ? 16 : 20)
            }
            .refreshable {
                await onRefresh()
            }
            .onChange(of: appState.scrollToMemoID) { _, newValue in
                guard let id = newValue else { return }
                if let targetIndex = timeline.filteredMemoIndexByID[id] {
                    onExpandWindowToInclude(targetIndex)
                }
                let animation = LiquidGlassTheme.animation.adaptive(
                    LiquidGlassTheme.animation.easeInOut,
                    reduceMotion: reduceMotion
                )
                DispatchQueue.main.async {
                    withAnimation(animation) {
                        proxy.scrollTo(id, anchor: .top)
                    }
                }
                appState.scrollToMemoID = nil
            }
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label(
                String(localized: "No Memos Yet", comment: "Title for empty state view"),
                systemImage: "note.text"
            )
        } description: {
            Text(String(localized: "Capture your thoughts first, organize later", comment: "Description for empty state view"))
        } actions: {
            Button {
                onOpenCompose()
            } label: {
                Label(String(localized: "Open Full Editor", comment: "Button text to open full compose view"), systemImage: "square.and.pencil")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }
}

// MARK: - Quick Capture Bar (State Isolated from Timeline)

private struct QuickCaptureBar: View {
    @Environment(AppState.self) private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var quickCaptureText: String = ""
    @State private var quickCaptureVisibility: MemoVisibility = .private
    @State private var isQuickCaptureSaving = false
    @State private var quickCaptureRequestID: UUID?
    @State private var quickCaptureAttachments: [Attachment] = []
    @State private var quickCaptureLocation: Location? = nil
    @State private var showQuickMemoPicker = false
    @State private var showQuickCamera = false
    @State private var showQuickFilePicker = false
    @State private var isQuickUploading = false
    @FocusState private var isQuickCaptureEditorFocused: Bool
    @AppStorage("editorFontSize") private var editorFontSize: Double = 14

    private var locationManager = LocationManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(String(localized: "Quick Capture", comment: "Label for quick capture box"))
                .font(LiquidGlassTheme.typography.callout)
                .foregroundColor(LiquidGlassTheme.colors.secondaryText)

            VStack(spacing: 10) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $quickCaptureText)
                        .font(.system(size: editorFontSize))
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                        .frame(minHeight: 110, maxHeight: 110)
                        .focused($isQuickCaptureEditorFocused)

                    if quickCaptureText.isEmpty && !isQuickCaptureEditorFocused {
                        Text(String(localized: "Write a thought, press ⌘S to save...", comment: "Placeholder for quick capture text field"))
                            .font(.system(size: editorFontSize))
                            .foregroundColor(LiquidGlassTheme.colors.tertiaryText)
                            .padding(.top, 0)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }

                if !quickCaptureAttachments.isEmpty || quickCaptureLocation != nil {
                    HStack(spacing: 8) {
                        if let location = quickCaptureLocation {
                            HStack(spacing: 4) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.system(size: 10))
                                if let placeholder = location.placeholder, !placeholder.isEmpty {
                                    Text(placeholder)
                                        .font(LiquidGlassTheme.typography.caption)
                                } else {
                                    Text(String(format: "%.4f, %.4f", location.latitude, location.longitude))
                                        .font(LiquidGlassTheme.typography.caption)
                                }
                                Button {
                                    quickCaptureLocation = nil
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 10))
                                }
                                .buttonStyle(.plain)
                            }
                            .foregroundColor(LiquidGlassTheme.colors.secondaryText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(LiquidGlassTheme.colors.tertiaryBackground))
                        }

                        ForEach(quickCaptureAttachments) { attachment in
                            ZStack(alignment: .topTrailing) {
                                if attachment.isImage {
                                    let attachmentURLs = attachment.resolvedURLs(
                                        serverURL: appState.serverURL)
                                    AuthAsyncImage(
                                        urls: attachmentURLs,
                                        targetPixelSize: CGSize(width: 120, height: 120)
                                    ) { image in
                                        image
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                    } placeholder: {
                                        Rectangle()
                                            .fill(LiquidGlassTheme.colors.tertiaryBackground)
                                    }
                                    .frame(width: 60, height: 60)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                                }

                                Button {
                                    quickCaptureAttachments.removeAll { $0.id == attachment.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 8))
                                        .foregroundColor(.white)
                                }
                                .buttonStyle(.plain)
                                .offset(x: 4, y: -4)
                            }
                        }
                    }
                    .padding(.top, 4)
                }

                HStack(spacing: 12) {
                    Menu {
                        Button {
                            showQuickCamera = true
                        } label: {
                            Label(
                                String(localized: "Take Photo", comment: "Take photo menu item"),
                                systemImage: "camera")
                        }

                        Button {
                            selectQuickImages()
                        } label: {
                            Label(
                                String(localized: "Upload", comment: "Upload menu item"),
                                systemImage: "doc")
                        }

                        Button {
                            showQuickMemoPicker = true
                        } label: {
                            Label(
                                String(localized: "Link Memo", comment: "Link memo menu item"),
                                systemImage: "link")
                        }

                        Button {
                            let id = UUID()
                            quickCaptureRequestID = id
                            locationManager.requestLocation(id: id)
                        } label: {
                            if locationManager.isFetching && locationManager.lastRequestID == quickCaptureRequestID {
                                Label(
                                    String(
                                        localized: "Fetching Location...",
                                        comment: "Location fetching menu item"),
                                    systemImage: "location.fill"
                                )
                            } else {
                                Label(
                                    String(localized: "Location", comment: "Location menu item"),
                                    systemImage: "mappin.and.ellipse")
                            }
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(LiquidGlassTheme.colors.tertiaryBackground)
                            )
                    }
                    .menuStyle(.borderlessButton)
                    #if os(macOS)
                    .menuIndicator(.hidden)
                    #endif
                    .popover(isPresented: $showQuickMemoPicker) {
                        MemoPicker(onSelect: { memo in
                            quickCaptureText += " [Memo](\(memo.name))"
                            showQuickMemoPicker = false
                        })
                        .frame(width: 300, height: 400)
                    }

                    if !appState.isLocalMode {
                        Menu {
                            ForEach(MemoVisibility.creatableCases, id: \.self) { vis in
                                Button {
                                    quickCaptureVisibility = vis
                                } label: {
                                    Label(vis.displayName, systemImage: vis.icon)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: quickCaptureVisibility.icon)
                                Text(quickCaptureVisibility.displayName)
                            }
                            .font(LiquidGlassTheme.typography.caption)
                            .foregroundColor(LiquidGlassTheme.colors.secondaryText)
                        }
                        .menuStyle(.borderlessButton)
                    }

                    Spacer()

                    Button {
                        quickCaptureMemo()
                    } label: {
                        Group {
                            if isQuickCaptureSaving {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text(
                                    String(
                                        localized: "Save",
                                        comment: "Button text for quick capture save"))
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .disabled(quickCaptureText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isQuickCaptureSaving)
                    .keyboardShortcut("s", modifiers: .command)
                    .accessibilityLabel(String(localized: "Save Memo", comment: "Accessibility label for quick capture save"))
                }
            }
            .padding(14)
            .adaptiveControlSurface(cornerRadius: 14)
        }
        .onReceive(NotificationCenter.default.publisher(for: .focusQuickCapture)) { _ in
            isQuickCaptureEditorFocused = true
        }
        .fileImporter(
            isPresented: $showQuickFilePicker,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                handleQuickSelectedURLs(urls)
            case .failure(let error):
                self.appState.errorMessage = error.localizedDescription
            }
        }
        .onChange(of: locationManager.location, initial: false) { _, newLocation in
            if let newLocation = newLocation, locationManager.lastRequestID == quickCaptureRequestID {
                withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.spring, reduceMotion: reduceMotion)) {
                    quickCaptureLocation = newLocation
                }
            }
        }
    }

    @MainActor
    private func quickCaptureMemo() {
        let trimmed = quickCaptureText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isQuickCaptureSaving = true

        let extractedTags = MemoUtility.extractTags(from: trimmed)
        let attachmentNames = quickCaptureAttachments.map { $0.name }

        let effectiveVisibility: MemoVisibility = appState.isLocalMode ? .private : quickCaptureVisibility

        do {
            let tempId = "local_\(UUID().uuidString)"
            let newMemo = Memo(
                name: tempId,
                numericID: "",
                content: trimmed,
                createdAt: Date(),
                updatedAt: Date(),
                visibility: effectiveVisibility,
                pinned: false,
                state: .normal,
                tags: extractedTags,
                attachments: quickCaptureAttachments,
                location: quickCaptureLocation,
                relations: [],
                accountID: appState.activeAccountID
            )
            LocalDatabase.shared.context.insert(newMemo)
            LocalDatabase.shared.syncReferenceRelations(for: newMemo, content: trimmed)

            if !appState.isLocalMode {
                let payload = MemoPayload(
                    content: trimmed,
                    visibility: effectiveVisibility.rawValue,
                    pinned: false,
                    tags: extractedTags,
                    attachmentNames: attachmentNames,
                    locationPlaceholder: quickCaptureLocation?.placeholder,
                    locationLatitude: quickCaptureLocation?.latitude,
                    locationLongitude: quickCaptureLocation?.longitude,
                    accountID: appState.activeAccountID
                )
                let payloadData = try JSONEncoder().encode(payload)
                let task = OutboxTask(type: .createMemo, payload: payloadData, memoId: tempId)
                LocalDatabase.shared.context.insert(task)
            }
            try LocalDatabase.shared.context.save()
            WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)

            SyncEngine.shared.triggerSync()

            #if os(iOS)
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
            #endif

            quickCaptureText = ""
            quickCaptureAttachments = []
            quickCaptureLocation = nil
            quickCaptureRequestID = nil
            locationManager.clear()
            isQuickCaptureSaving = false
        } catch {
            appState.errorMessage = error.localizedDescription
            isQuickCaptureSaving = false
        }
    }

    private func selectQuickImages() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [UTType.image]

        if panel.runModal() == .OK {
            handleQuickSelectedURLs(panel.urls)
        }
        #else
        showQuickFilePicker = true
        #endif
    }

    private func handleQuickSelectedURLs(_ urls: [URL]) {
        if appState.isLocalMode {
            let localAttachments = urls.compactMap { url -> Attachment? in
                let _ = url.startAccessingSecurityScopedResource()
                defer { url.stopAccessingSecurityScopedResource() }

                guard let data = try? Data(contentsOf: url) else { return nil }
                let ext = url.pathExtension.lowercased()
                let mimeType =
                    (ext == "jpg" || ext == "jpeg")
                    ? "image/jpeg"
                    : (ext == "gif"
                        ? "image/gif" : (ext == "webp" ? "image/webp" : "image/png"))

                return Attachment(
                    name: "local/attachments/\(UUID().uuidString)",
                    filename: url.lastPathComponent,
                    type: mimeType,
                    size: Int64(data.count),
                    content: data.base64EncodedString(),
                    externalLink: url.absoluteString
                )
            }
            quickCaptureAttachments.append(contentsOf: localAttachments)
            isQuickUploading = false
            return
        }

        isQuickUploading = true
        Task {
            for url in urls {
                let _ = url.startAccessingSecurityScopedResource()
                defer { url.stopAccessingSecurityScopedResource() }

                do {
                    let data = try Data(contentsOf: url)
                    let filename = url.lastPathComponent
                    let ext = url.pathExtension.lowercased()
                    let mimeType =
                        (ext == "jpg" || ext == "jpeg")
                        ? "image/jpeg"
                        : (ext == "gif"
                            ? "image/gif" : (ext == "webp" ? "image/webp" : "image/png"))
                    let attachment = try await MemosAPIClient.shared.uploadAttachment(
                        data: data,
                        filename: filename,
                        mimeType: mimeType
                    )
                    await MainActor.run {
                        self.quickCaptureAttachments.append(attachment)
                    }
                } catch {
                    await MainActor.run {
                        self.appState.errorMessage = error.localizedDescription
                    }
                }
            }
            await MainActor.run {
                self.isQuickUploading = false
            }
        }
    }

    private func uploadQuickPhoto(data: Data) {
        if appState.isLocalMode {
            let attachment = Attachment(
                name: "local/attachments/\(UUID().uuidString)",
                filename: "photo_\(Int(Date().timeIntervalSince1970)).jpg",
                type: "image/jpeg",
                size: Int64(data.count),
                content: data.base64EncodedString()
            )
            quickCaptureAttachments.append(attachment)
            isQuickUploading = false
            return
        }

        isQuickUploading = true
        Task {
            do {
                let attachment = try await MemosAPIClient.shared.uploadAttachment(
                    data: data,
                    filename: "photo_\(Int(Date().timeIntervalSince1970)).jpg",
                    mimeType: "image/jpeg"
                )
                self.quickCaptureAttachments.append(attachment)
                self.isQuickUploading = false
            } catch {
                self.appState.errorMessage = error.localizedDescription
                self.isQuickUploading = false
            }
        }
    }
}

// MARK: - DaySectionHeader

private struct DaySectionHeader: View, Equatable {
    let date: Date

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.date == rhs.date
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(dayTitle(for: date))
                .font(LiquidGlassTheme.typography.callout)
                .foregroundColor(LiquidGlassTheme.colors.secondaryText)

            Text(date.formatted(date: .abbreviated, time: .omitted))
                .font(LiquidGlassTheme.typography.caption)
                .foregroundColor(LiquidGlassTheme.colors.tertiaryText)

            Spacer()
        }
        .padding(.top, 2)
    }

    private func dayTitle(for date: Date) -> String {
        let calendar = Self.sharedCalendar
        if calendar.isDateInToday(date) {
            return String(localized: "Today", comment: "Day title for today")
        }
        if calendar.isDateInYesterday(date) {
            return String(localized: "Yesterday", comment: "Day title for yesterday")
        }
        return Self.weekdayFormatter.string(from: date)
    }

    private static let weekdayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE"
        return formatter
    }()

    private static let sharedCalendar = Calendar.current
}

// MARK: - MemoCard

struct MemoCard: View, Equatable {
    /// Accessed exclusively inside imperative menu actions so SwiftUI Observation
    /// never subscribes every visible card to `AppState` changes during scrolling.
    @Environment(AppState.self) private var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let memo: Memo
    let snapshot: MemoCardSnapshot
    let isSelected: Bool
    var onSelect: () -> Void
    var onJumpToMemo: (String) -> Void
    var onEdit: () -> Void
    var onOpenAI: (() -> Void)? = nil

    @State private var isHovered = false
    @State private var showDeleteConfirmation = false
    @State private var quickLookURL: URL?
    @State private var showMapPopover = false

    nonisolated static func == (lhs: MemoCard, rhs: MemoCard) -> Bool {
        lhs.snapshot == rhs.snapshot && lhs.isSelected == rhs.isSelected
    }

    var body: some View {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            NavigationLink(destination: MemoDetailView(memo: memo)) {
                cardContent
            }
            .buttonStyle(.plain)
            .contextMenu { memoActionButtons }
        } else {
            cardContent
                .onTapGesture {
                    onSelect()
                }
                .contextMenu { memoActionButtons }
        }
        #else
        cardContent
            .onTapGesture(count: 2) {
                onEdit()
            }
            .onTapGesture {
                onSelect()
            }
            .contextMenu { memoActionButtons }
        #endif
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerView

            if !snapshot.truncatedContent.isEmpty {
                MemoMarkdownContent(content: snapshot.truncatedContent)
                    .equatable()
            }

            if !snapshot.tags.isEmpty {
                tagsView
            }

            if !snapshot.attachments.isEmpty {
                attachmentsView
            }

            if let location = snapshot.location {
                locationView(location)
            }

            if !snapshot.outgoingRelations.isEmpty || !snapshot.incomingRelations.isEmpty {
                relationsView
            }
        }
        .padding(16)
        .contentCardSurface(isSelected: isSelected, isHovered: isHovered, cornerRadius: 12)
        #if os(macOS)
        .onHover { hovering in
            withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.easeOut, reduceMotion: reduceMotion)) {
                isHovered = hovering
            }
        }
        #endif
        .quickLookPreview($quickLookURL)
        .confirmationDialog(
            String(localized: "Delete Memo?", comment: "Delete memo confirmation title"),
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(String(localized: "Delete", comment: "Confirm delete memo action"), role: .destructive) {
                deleteMemo()
            }
            Button(String(localized: "Cancel", comment: "Cancel delete memo"), role: .cancel) {}
        } message: {
            Text(String(localized: "This memo and its comments will be permanently deleted.", comment: "Delete memo confirmation message"))
        }
    }

    @ViewBuilder
    private var memoActionButtons: some View {
        Button {
            togglePin()
        } label: {
            Label(
                snapshot.pinned
                    ? String(localized: "Unpin", comment: "Context menu item to unpin memo")
                    : String(localized: "Pin", comment: "Context menu item to pin memo"),
                systemImage: snapshot.pinned ? "pin.slash" : "pin")
        }

        Button {
            onEdit()
        } label: {
            Label(
                String(localized: "Edit", comment: "Context menu item to edit memo"),
                systemImage: "pencil")
        }

        if let onOpenAI {
            Button {
                onOpenAI()
            } label: {
                Label(
                    String(localized: "Apple Intelligence", comment: "Context menu item to open AI assistant"),
                    systemImage: AIAssistantAvailabilityState.standardIconName)
            }
        }

        Button {
            Task {
                if snapshot.state == .archived {
                    await appState.unarchiveMemo(memo)
                } else {
                    await appState.archiveMemo(memo)
                }
            }
        } label: {
            Label(
                snapshot.state == .archived
                    ? String(localized: "Restore", comment: "Context menu item to restore memo")
                    : String(localized: "Archive", comment: "Context menu item to archive memo"),
                systemImage: snapshot.state == .archived ? "arrow.up.bin" : "archivebox")
        }

        Button {
            copyContent()
        } label: {
            Label(
                String(
                    localized: "Copy Content",
                    comment: "Context menu item to copy memo content"),
                systemImage: "doc.on.doc")
        }

        if !snapshot.isLocalMode {
            Button {
                copyLink()
            } label: {
                Label(
                    String(
                        localized: "Copy Link",
                        comment: "Context menu item to copy memo link"),
                    systemImage: "link")
            }
        }

        Divider()

        Button(role: .destructive) {
            showDeleteConfirmation = true
        } label: {
            Label(
                String(localized: "Delete", comment: "Context menu item to delete memo"),
                systemImage: "trash")
        }
    }

    private var headerView: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(snapshot.relativeCreatedAt)
                .font(LiquidGlassTheme.typography.caption)
                .monospacedDigit()
                .foregroundStyle(LiquidGlassTheme.colors.secondaryText)

            if snapshot.pinned {
                Image(systemName: "pin.fill")
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundStyle(LiquidGlassTheme.colors.warning)
                    .accessibilityLabel(String(localized: "Pinned", comment: "Accessibility label for pinned icon"))
            }

            if !snapshot.isLocalMode {
                Image(systemName: snapshot.visibility.icon)
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
                    .accessibilityLabel(snapshot.visibility.displayName)
            }

            if snapshot.isPendingSync {
                Image(systemName: "icloud.and.arrow.up")
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundStyle(LiquidGlassTheme.colors.accent)
                    .help(String(localized: "Pending Sync", comment: "Tooltip for pending sync status"))
                    .accessibilityLabel(String(localized: "Pending Sync", comment: "Accessibility label for pending sync"))
            }

            if snapshot.commentCount > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "bubble.left")
                        .font(LiquidGlassTheme.typography.caption2)
                    Text(snapshot.commentCount, format: .number)
                        .font(LiquidGlassTheme.typography.caption2.weight(.medium))
                        .monospacedDigit()
                }
                .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    Capsule()
                        .fill(LiquidGlassTheme.colors.tertiaryBackground)
                )
                .accessibilityElement(children: .combine)
                .accessibilityLabel(String(localized: "\(snapshot.commentCount) comments", comment: "Accessibility label for comment count"))
            }

            Spacer()

            Menu {
                memoActionButtons
            } label: {
                Image(systemName: "ellipsis")
                    .font(LiquidGlassTheme.typography.caption.weight(.semibold))
                    .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                    .frame(minWidth: 28, minHeight: 28)
                    .contentShape(Rectangle())
            }
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .opacity(isHovered || isSelected ? 1 : 0.72)
            #endif
            .accessibilityLabel(String(localized: "Memo Actions", comment: "Accessibility label for memo action menu"))
        }
    }

    private var tagsView: some View {
        FlowLayout(spacing: 6) {
            ForEach(snapshot.tags.prefix(5), id: \.self) { tag in
                Text("#\(tag)")
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundColor(LiquidGlassTheme.colors.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(LiquidGlassTheme.colors.tagBackground)
                    )
            }

            if snapshot.tags.count > 5 {
                Text("+\(snapshot.tags.count - 5)")
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundColor(LiquidGlassTheme.colors.tertiaryText)
            }
        }
    }

    private var attachmentsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "paperclip")
                    .font(.system(size: 11))
                Text(
                    String(
                        localized: "Attachments (\(snapshot.attachments.count))",
                        comment: "Label for attachments section")
                )
                .font(LiquidGlassTheme.typography.caption)
            }
            .foregroundColor(LiquidGlassTheme.colors.secondaryText)
            .padding(.horizontal, 10)
            .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(snapshot.attachments) { attachment in
                        if attachment.isImage {
                            AuthAsyncImage(
                                urls: attachment.resolvedURLs,
                                targetPixelSize: CGSize(width: 240, height: 240)
                            ) { image in
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } placeholder: {
                                Rectangle()
                                    .fill(LiquidGlassTheme.colors.tertiaryBackground)
                            }
                            .frame(width: 120, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                            .onTapGesture {
                                let urls = attachment.resolvedURLs
                                Task {
                                    if let local = await ImageStorageHelper.shared.ensureLocalImage(for: urls) {
                                        quickLookURL = local
                                    }
                                }
                            }
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "doc.fill")
                                    .font(.system(size: 14))
                                Text(attachment.filename)
                                    .font(LiquidGlassTheme.typography.caption)
                                    .lineLimit(1)
                            }
                            .padding(10)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(LiquidGlassTheme.colors.tertiaryBackground)
                            )
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.black.opacity(0.15))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(LiquidGlassTheme.colors.border.opacity(0.2), lineWidth: 0.5)
                )
        )
    }

    private func locationView(_ location: MemoLocationSnapshot) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 11, weight: .medium))

            if let placeholder = location.placeholder, !placeholder.isEmpty {
                Text(placeholder)
                    .font(LiquidGlassTheme.typography.caption)
                    .lineLimit(1)
            } else {
                let coordStr =
                    "[\(String(format: "%.2f°", location.latitude)), \(String(format: "%.2f°", location.longitude))]"
                Text(coordStr)
                    .font(LiquidGlassTheme.typography.caption)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundColor(LiquidGlassTheme.colors.secondaryText)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(LiquidGlassTheme.colors.tertiaryBackground)
        )
        .onTapGesture {
            showMapPopover = true
        }
        .popover(isPresented: $showMapPopover) {
            VStack {
                let coordinate = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.01, longitudeDelta: 0.01)
                ))) {
                    Marker(location.placeholder ?? String(localized: "Location", comment: "Map marker label"), coordinate: coordinate)
                }
                .frame(width: 300, height: 250)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .padding(8)
        }
        .padding(.bottom, 12)
        .padding(.leading, 16)
    }

    private var relationsView: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !snapshot.outgoingRelations.isEmpty {
                relationBlock(
                    title: String(localized: "References", comment: "Reference section"),
                    icon: "link",
                    items: snapshot.outgoingRelations
                )
            }

            if !snapshot.incomingRelations.isEmpty {
                relationBlock(
                    title: String(localized: "Referenced By", comment: "Referenced by section"),
                    icon: "arrow.uturn.left",
                    items: snapshot.incomingRelations
                )
            }
        }
    }

    private func relationBlock(title: String, icon: String, items: [MemoRelationPreview]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                Text(title)
                Text(items.count, format: .number)
            }
            .font(LiquidGlassTheme.typography.caption)
            .foregroundColor(LiquidGlassTheme.colors.tertiaryText)
            .padding(.horizontal, 10)
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(items) { item in
                    if let previewText = item.previewText {
                        HStack(alignment: .top, spacing: 6) {
                            Text(item.shortId)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(LiquidGlassTheme.colors.secondaryBackground)
                                )
                            Text(previewText)
                                .font(LiquidGlassTheme.typography.caption)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6).fill(
                                LiquidGlassTheme.colors.tertiaryBackground)
                        )
                        .onTapGesture {
                            onJumpToMemo(item.targetName)
                        }
                        .help(String(localized: "Jump to this memo", comment: "Tooltip for jumping to referenced memo"))
                    } else {
                        HStack {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10))
                            Text(item.targetName)
                                .font(LiquidGlassTheme.typography.caption)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 4).fill(
                                LiquidGlassTheme.colors.tertiaryBackground))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.black.opacity(0.1))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(LiquidGlassTheme.colors.border.opacity(0.15), lineWidth: 0.5)
                )
        )
    }

    private func togglePin() {
        do {
            guard appState.matchesActiveAccount(accountID: memo.accountID, memoName: memo.name) else {
                return
            }

            let newPinnedStatus = !memo.pinned
            memo.pinned = newPinnedStatus

            if appState.isLocalMode {
                try LocalDatabase.shared.context.save()
                WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)
                return
            }

            let payload = TogglePinPayload(
                pinned: newPinnedStatus,
                contentSummary: memo.truncatedContent,
                accountID: appState.activeAccountID
            )
            let payloadData = try JSONEncoder().encode(payload)
            let task = OutboxTask(type: .togglePinMemo, payload: payloadData, memoId: memo.name)

            LocalDatabase.shared.context.insert(task)
            try LocalDatabase.shared.context.save()

            SyncEngine.shared.triggerSync()
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }

    private func copyContent() {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(memo.content, forType: .string)
        #else
        UIPasteboard.general.string = memo.content
        #endif
    }

    private func copyLink() {
        let base = appState.serverURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let link = "\(base)/m/\(memo.name)"
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(link, forType: .string)
        #else
        UIPasteboard.general.string = link
        #endif
    }

    private func deleteMemo() {
        do {
            guard appState.matchesActiveAccount(accountID: memo.accountID, memoName: memo.name) else {
                return
            }

            if memo.name.hasPrefix("local_") {
                LocalDatabase.shared.deletePendingOutboxTasks(forMemoId: memo.name)
                LocalDatabase.shared.deleteMemo(memo)
                try LocalDatabase.shared.context.save()
                WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)
                return
            }

            if appState.isLocalMode {
                LocalDatabase.shared.deleteMemo(memo)
                try LocalDatabase.shared.context.save()
                WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)
                return
            }

            let payload = SimpleMemoPayload(
                contentSummary: memo.truncatedContent,
                accountID: appState.activeAccountID
            )
            let payloadData = (try? JSONEncoder().encode(payload)) ?? Data()
            let task = OutboxTask(type: .deleteMemo, payload: payloadData, memoId: memo.name)
            LocalDatabase.shared.context.insert(task)

            LocalDatabase.shared.deleteMemo(memo)

            try LocalDatabase.shared.context.save()
            WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)
            SyncEngine.shared.triggerSync()
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }
}
