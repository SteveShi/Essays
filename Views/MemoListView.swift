import SwiftUI
import CoreLocation
import QuickLook
import MapKit
import UniformTypeIdentifiers
import SwiftData
#if os(macOS)
import AppKit
#endif

struct MemoListView: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showComposeSheet = false
    @State private var showSyncQueue = false
    @State private var showAIAssistant = false
    @State private var aiMemoTarget: Memo?
    @State private var isSearchPresented = false
    @State private var memoToEdit: Memo?

    @State private var quickCaptureText: String = ""
    @State private var quickCaptureVisibility: MemoVisibility = .private
    @State private var isQuickCaptureSaving = false
    @State private var quickCaptureRequestID: UUID?
    @State private var quickCaptureAttachments: [Attachment] = []
    @State private var quickCaptureLocation: Location? = nil
    @State private var showQuickMemoPicker = false
    @State private var showQuickCamera = false
    @State private var isQuickUploading = false
    @FocusState private var isQuickCaptureEditorFocused: Bool
    @AppStorage("enableAIFeatures") private var enableAIFeatures = true
    @AppStorage("editorFontSize") private var editorFontSize: Double = 14
    @State private var aiAvailabilityState: AIAssistantAvailabilityState = .currentSync

    @Query(sort: \Memo.createdAt, order: .reverse) private var allMemos: [Memo]

    // 渐进式分页加载（无硬上限）
    @State private var displayedMemoCount: Int = 50
    private let pageSize: Int = 50
    private let preloadThreshold: Int = 15

    private var locationManager = LocationManager.shared

    private func computeAllFilteredMemos() -> [Memo] {
        let base = baseMemosForActiveAccount()
        let sidebarFiltered = applySidebarSelectionFilter(base, selection: appState.sidebarSelection)
        let keywordTerms = keywordTerms(from: appState.searchText)
        return applyKeywordFilter(sidebarFiltered, terms: keywordTerms)
    }

    /// 滚动接近底部且确有更多未加载条目时，递增分页窗口
    private func loadMoreMemosIfNeeded(currentMemo memo: Memo, visibleMemos: [Memo], totalCount: Int) {
        guard totalCount > displayedMemoCount else { return }
        guard let index = visibleMemos.firstIndex(where: { $0.id == memo.id }) else { return }
        let triggerIndex = max(0, visibleMemos.count - preloadThreshold)
        if index >= triggerIndex {
            displayedMemoCount = min(totalCount, displayedMemoCount + pageSize)
        }
    }

    private func baseMemosForActiveAccount() -> [Memo] {
        allMemos.filter {
            appState.matchesActiveAccount(accountID: $0.accountID, memoName: $0.name)
                && !$0.isSystemCommentMemo
        }
    }

    private func applySidebarSelectionFilter(_ memos: [Memo], selection: AppState.SidebarSelection?) -> [Memo] {
        guard let selection else { return memos }
        switch selection {
        case .all:
            return memos.filter { $0.state == .normal }
        case .today:
            let today = Calendar.current.startOfDay(for: Date())
            return memos.filter { $0.state == .normal && $0.createdAt >= today }
        case .past7Days:
            let weekAgo = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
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
            let start = Calendar.current.startOfDay(for: date)
            guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else {
                return memos
            }
            return memos.filter { $0.createdAt >= start && $0.createdAt < end }
        case .outbox:
            return memos.filter { $0.state == .normal }
        }
    }

    private func keywordTerms(from searchText: String) -> [String] {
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

    private func applyKeywordFilter(_ memos: [Memo], terms: [String]) -> [Memo] {
        guard !terms.isEmpty else { return memos }
        return memos.filter { memo in
            terms.allSatisfy { term in
                memo.content.localizedCaseInsensitiveContains(term)
                    || memo.tags.contains { $0.localizedCaseInsensitiveContains(term) }
            }
        }
    }
    
    private struct MemoDayGroup: Identifiable {
        let id = UUID()
        let date: Date
        let memos: [Memo]
    }
    
    private func groupMemosByDate(_ memos: [Memo]) -> [MemoDayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: memos) { memo in
            calendar.startOfDay(for: memo.createdAt)
        }
        return grouped.map { MemoDayGroup(date: $0.key, memos: $0.value) }
            .sorted { $0.date > $1.date }
    }
    @State private var hoveredMemoId: String? = nil
    @Environment(\.colorScheme) private var colorScheme
    @State private var showQuickFilePicker = false
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    private var isCompact: Bool {
        #if os(iOS)
        return horizontalSizeClass == .compact
        #else
        return false
        #endif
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
                // Quick Capture Control Bar
                VStack(spacing: 0) {
                    quickCaptureView
                        .padding(.horizontal, isCompact ? 16 : 20)
                        .padding(.vertical, isCompact ? 10 : 12)
                    
                    Divider()
                        .opacity(0.35)
                }
                .zIndex(1)
                
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            let allFiltered = computeAllFilteredMemos()
                            let visible = Array(allFiltered.prefix(displayedMemoCount))
                            let hasMoreMemos = allFiltered.count > visible.count
                            
                            if visible.isEmpty {
                                emptyStateView
                                    .padding(.top, 40)
                            } else {
                                let showingArchivedOnly = appState.sidebarSelection == .archived
                                let pinned = showingArchivedOnly
                                    ? []
                                    : visible.filter { $0.pinned && $0.state == .normal }
                                let unpinned = showingArchivedOnly
                                    ? visible.filter { $0.state == .archived }
                                    : visible.filter { !$0.pinned && $0.state == .normal }
                                
                                if !pinned.isEmpty {
                                    pinnedSection(pinned)
                                }

                                if !unpinned.isEmpty {
                                    memosSection(unpinned, totalFilteredCount: allFiltered.count, hasMore: hasMoreMemos)
                                }
                            }
                        }
                        .padding(isCompact ? 16 : 20)
                    }
                    .refreshable {
                        await refreshMemos()
                    }
                    .onChange(of: appState.scrollToMemoID) { _, newValue in
                        if let id = newValue {
                            withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.easeInOut, reduceMotion: reduceMotion)) {
                                proxy.scrollTo(id, anchor: .top)
                            }
                            appState.scrollToMemoID = nil
                        }
                    }
                }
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
        .navigationTitle(String(localized: "Timeline", comment: "Navigation title for the main list view"))
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if enableAIFeatures && aiAvailabilityState.isAvailable {
                    Button {
                        showAIAssistant.toggle()
                    } label: {
                        Image(systemName: AIAssistantAvailabilityState.standardIconName)
                    }
                    .help(String(localized: "Apple Intelligence", comment: "Help text for AI assistant button"))
                    .accessibilityLabel(String(localized: "Apple Intelligence", comment: "Accessibility label for AI assistant button"))
                    .popover(isPresented: $showAIAssistant, arrowEdge: .bottom) {
                        if let target = appState.selectedMemoForDetail ?? appState.selectedMemo ?? computeAllFilteredMemos().first {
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

    private var quickCaptureView: some View {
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
                                    AuthAsyncImage(urls: attachmentURLs) { image in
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
        .onChange(of: locationManager.location, initial: false) { _, newLocation in
            if let newLocation = newLocation, locationManager.lastRequestID == quickCaptureRequestID {
                withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.spring, reduceMotion: reduceMotion)) {
                    quickCaptureLocation = newLocation
                }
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
                showComposeSheet = true
            } label: {
                Label(String(localized: "Open Full Editor", comment: "Button text to open full compose view"), systemImage: "square.and.pencil")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
    }

    private func pinnedSection(_ pinned: [Memo]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: String(localized: "Pinned Inspiration", comment: "Section header for pinned memos"))

            VStack(spacing: 12) {
                ForEach(pinned) { memo in
                    NavigationLink(value: memo) {
                        MemoCard(
                            memo: memo,
                            onEdit: { memoToEdit = memo },
                            onOpenAI: (enableAIFeatures && aiAvailabilityState.isAvailable)
                                ? { aiMemoTarget = memo }
                                : nil
                        )
                    }
                    .buttonStyle(.plain)
                    .id(memo.name)
                }
            }
        }
    }

    private func memosSection(_ memos: [Memo], totalFilteredCount: Int, hasMore: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: String(localized: "Timeline", comment: "Section header for the timeline of memos"))

            let groups = groupMemosByDate(memos)
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 10) {
                    DaySectionHeader(date: group.date)

                    VStack(spacing: 12) {
                        ForEach(group.memos) { memo in
                            NavigationLink(value: memo) {
                                MemoCard(
                                    memo: memo,
                                    onEdit: { memoToEdit = memo },
                                    onOpenAI: (enableAIFeatures && aiAvailabilityState.isAvailable)
                                        ? { aiMemoTarget = memo }
                                        : nil
                                )
                            }
                            .buttonStyle(.plain)
                            .id(memo.name)
                            .onAppear {
                                loadMoreMemosIfNeeded(
                                    currentMemo: memo,
                                    visibleMemos: memos,
                                    totalCount: totalFilteredCount
                                )
                            }
                        }
                    }
                }
            }

            if hasMore {
                HStack {
                    Spacer()
                    Button {
                        displayedMemoCount = min(totalFilteredCount, displayedMemoCount + pageSize)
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

    @MainActor
    private func quickCaptureMemo() {
        let trimmed = quickCaptureText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isQuickCaptureSaving = true

        let extractedTags = MemoUtility.extractTags(from: trimmed)
        let attachmentNames = quickCaptureAttachments.map { $0.name }

        let effectiveVisibility: MemoVisibility = appState.isLocalMode ? .private : quickCaptureVisibility

        do {
            // 1. Create locally with temporary ID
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

            // 2. Enqueue OutboxTask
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

            // Trigger background sync
            SyncEngine.shared.triggerSync()

            #if os(iOS)
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
            #endif

            // UI cleanup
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
            // In SwiftData, we don't manually assign to an array. 
            // We just let the Query refresh.
        } catch {
            appState.reportRemoteFailure(error)
            appState.errorMessage = error.localizedDescription
        }
    }
}

private struct DaySectionHeader: View {
    let date: Date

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

struct MemoCard: View {
    @Environment(AppState.self) var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let memo: Memo
    var onEdit: () -> Void
    var onOpenAI: (() -> Void)? = nil

    @State private var isHovered = false
    @State private var showDeleteConfirmation = false
    @State private var quickLookURL: URL?
    @State private var showMapPopover = false

    private var isSelected: Bool {
        appState.selectedMemoForDetail?.id == memo.id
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
                    withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.spring, reduceMotion: reduceMotion)) {
                        appState.selectedMemoForDetail = memo
                    }
                }
                .contextMenu { memoActionButtons }
        }
        #else
        cardContent
            .onTapGesture(count: 2) {
                onEdit()
            }
            .onTapGesture {
                withAnimation(LiquidGlassTheme.animation.adaptive(LiquidGlassTheme.animation.spring, reduceMotion: reduceMotion)) {
                    appState.selectedMemoForDetail = memo
                }
            }
            .contextMenu { memoActionButtons }
        #endif
    }
    
    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerView

            if !memo.content.isEmpty {
                // Truncated content safe access
                MemoMarkdownContent(content: memo.truncatedContent)
            }

            // Defensive access to collections
            if memo.modelContext != nil && !memo.isDeleted {
                let tags = memo.tags
                if !tags.isEmpty {
                    tagsView
                }

                let attachments = memo.attachments
                if !attachments.isEmpty {
                    attachmentsView
                }

                if let location = memo.location {
                    locationView(location)
                }

                let relations = memo.validRelations.filter { $0.type != .comment }
                if !relations.isEmpty {
                    relationsView
                }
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
                memo.pinned
                    ? String(localized: "Unpin", comment: "Context menu item to unpin memo")
                    : String(localized: "Pin", comment: "Context menu item to pin memo"),
                systemImage: memo.pinned ? "pin.slash" : "pin")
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
                if memo.state == .archived {
                    await appState.unarchiveMemo(memo)
                } else {
                    await appState.archiveMemo(memo)
                }
            }
        } label: {
            Label(
                memo.state == .archived
                    ? String(localized: "Restore", comment: "Context menu item to restore memo")
                    : String(localized: "Archive", comment: "Context menu item to archive memo"),
                systemImage: memo.state == .archived ? "arrow.up.bin" : "archivebox")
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

        if !appState.isLocalMode {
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
            Text(memo.relativeCreatedAtDescription)
                .font(LiquidGlassTheme.typography.caption)
                .monospacedDigit()
                .foregroundStyle(LiquidGlassTheme.colors.secondaryText)

            if memo.pinned {
                Image(systemName: "pin.fill")
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundStyle(LiquidGlassTheme.colors.warning)
                    .accessibilityLabel(String(localized: "Pinned", comment: "Accessibility label for pinned icon"))
            }

            if !appState.isLocalMode {
                Image(systemName: memo.visibility.icon)
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
                    .accessibilityLabel(memo.visibility.displayName)
            }

            if memo.isPendingSync {
                Image(systemName: "icloud.and.arrow.up")
                    .font(LiquidGlassTheme.typography.caption2)
                    .foregroundStyle(LiquidGlassTheme.colors.accent)
                    .help(String(localized: "Pending Sync", comment: "Tooltip for pending sync status"))
                    .accessibilityLabel(String(localized: "Pending Sync", comment: "Accessibility label for pending sync"))
            }

            if memo.commentCount > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "bubble.left")
                        .font(LiquidGlassTheme.typography.caption2)
                    Text(memo.commentCount, format: .number)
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
                .accessibilityLabel(String(localized: "\(memo.commentCount) comments", comment: "Accessibility label for comment count"))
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

    // Truncation logic moved to Memo model extension

    private var tagsView: some View {
        FlowLayout(spacing: 6) {
            ForEach(memo.tags.prefix(5), id: \.self) { tag in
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

            if memo.tags.count > 5 {
                Text("+\(memo.tags.count - 5)")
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
                        localized: "Attachments (\(memo.attachments.count))",
                        comment: "Label for attachments section")
                )
                .font(LiquidGlassTheme.typography.caption)
            }
            .foregroundColor(LiquidGlassTheme.colors.secondaryText)
            .padding(.horizontal, 10)
            .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(memo.attachments) { attachment in
                        if attachment.isImage {
                            let attachmentURLs = attachment.resolvedURLs(
                                serverURL: appState.serverURL)
                            AuthAsyncImage(urls: attachmentURLs) { image in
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
                                Task {
                                    if let local = await ImageStorageHelper.shared.ensureLocalImage(for: attachmentURLs) {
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

    private func locationView(_ location: Location) -> some View {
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
        let relations = memo.validRelations
        return VStack(alignment: .leading, spacing: 8) {
            let outgoing = relations.filter { $0.memo == memo.name && $0.type != .comment }
            let incoming = relations.filter { $0.relatedMemo == memo.name && $0.type != .comment }

            if !outgoing.isEmpty {
                relationBlock(
                    title: String(localized: "References", comment: "Reference section"),
                    icon: "link", items: outgoing)
            }

            if !incoming.isEmpty {
                relationBlock(
                    title: String(localized: "Referenced By", comment: "Referenced by section"),
                    icon: "arrow.uturn.left", items: incoming)
            }
        }
    }

    private func relationBlock(title: String, icon: String, items: [Relation]) -> some View {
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
                ForEach(items) { relation in
                    let targetName =
                        relation.memo == memo.name ? relation.relatedMemo : relation.memo
                    let shortId =
                        targetName.split(separator: "/").last.map(String.init) ?? targetName

                    if let targetMemo = appState.memosByName[targetName] {
                        HStack(alignment: .top, spacing: 6) {
                            Text(shortId)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(LiquidGlassTheme.colors.secondaryBackground)
                                )
                            Text(
                                targetMemo.relationPreviewContent.prefix(100)
                                    + (targetMemo.relationPreviewContent.count > 100 ? "..." : "")
                            )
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
                            appState.scrollToMemoID = targetName
                        }
                        .help(String(localized: "Jump to this memo", comment: "Tooltip for jumping to referenced memo"))
                    } else {
                        HStack {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10))
                            Text(targetName)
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
            // 1. Update locally
            memo.pinned = newPinnedStatus

            if appState.isLocalMode {
                try LocalDatabase.shared.context.save()
                WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)
                return
            }
            
            // 2. Enqueue Outbox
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
                // Local-only memo: cancel queued tasks and remove it locally.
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
            
            // 1. Enqueue Outbox FIRST (while we still have memo name)
            let payload = SimpleMemoPayload(
                contentSummary: memo.truncatedContent,
                accountID: appState.activeAccountID
            )
            let payloadData = (try? JSONEncoder().encode(payload)) ?? Data()
            let task = OutboxTask(type: .deleteMemo, payload: payloadData, memoId: memo.name)
            LocalDatabase.shared.context.insert(task)
            
            // 2. Delete locally
            LocalDatabase.shared.deleteMemo(memo)
            
            try LocalDatabase.shared.context.save()
            WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)
            SyncEngine.shared.triggerSync()
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }
}
