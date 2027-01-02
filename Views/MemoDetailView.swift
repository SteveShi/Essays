import SwiftUI
import MapKit
import CoreLocation
import QuickLook
import SwiftData
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct MemoDetailView: View {
    let memo: Memo
    @Environment(AppState.self) var appState: AppState
    @State private var commentText = ""
    @State private var isSubmitting = false
    @Environment(\.colorScheme) var colorScheme
    @FocusState private var isCommentFocused: Bool

    @State private var comments: [Memo] = []
    @State private var isLoadingComments = false
    @AppStorage("enableAIFeatures") private var enableAIFeatures = true
    @State private var aiAvailabilityState: AIAssistantAvailabilityState = .currentSync
    @State private var showAIAssistant = false
    
    // API logic to fetch specific comments for this memo
    private func loadComments() {
        if appState.isLocalMode {
            loadLocalComments()
            return
        }
        isLoadingComments = true
        Task {
            do {
                let fetched = try await MemosAPIClient.shared.fetchComments(parentId: memo.name)
                await MainActor.run {
                    self.comments = fetched.sorted { $0.createdAt < $1.createdAt }
                    self.isLoadingComments = false
                }
            } catch {
                print("Failed to fetch comments: \(error)")
                await MainActor.run {
                    self.isLoadingComments = false
                }
            }
        }
    }

    private func loadLocalComments() {
        isLoadingComments = true
        let context = LocalDatabase.shared.context
        let parentName = memo.name
        let relationDescriptor = FetchDescriptor<Relation>()
        let allRelations = (try? context.fetch(relationDescriptor)) ?? []
        let commentRelations = allRelations.filter {
            $0.memo == parentName && $0.type == .comment
        }
        let commentNames = Set(commentRelations.map(\.relatedMemo))

        let allMemos = LocalDatabase.shared.fetchAllMemos()
        let localComments = allMemos
            .filter { $0.parentName == parentName || commentNames.contains($0.name) }
            .filter { appState.matchesActiveAccount(accountID: $0.accountID, memoName: $0.name) }
            .sorted { $0.createdAt < $1.createdAt }

        comments = localComments
        isLoadingComments = false
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                originalMemoCard
                Divider()
                    .padding(.horizontal, 20)
                commentsSection
            }
            .frame(maxWidth: LiquidGlassTheme.spacing.readingMaxWidth)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            loadComments()
        }
        .task {
            aiAvailabilityState = await AIAssistantAvailabilityState.current()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            commentInputView
        }
        .navigationTitle(String(localized: "Memo Details", comment: "Detail view title"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if enableAIFeatures && aiAvailabilityState.isAvailable {
                    Button {
                        showAIAssistant.toggle()
                    } label: {
                        Image(systemName: AIAssistantAvailabilityState.standardIconName)
                    }
                    .help(String(localized: "Apple Intelligence", comment: "Help text for detail AI assistant button"))
                    .accessibilityLabel(String(localized: "Apple Intelligence", comment: "Accessibility label for detail AI assistant button"))
                    #if os(macOS)
                    .popover(isPresented: $showAIAssistant, arrowEdge: .bottom) {
                        AIAssistantView(memo: memo) {
                            loadComments()
                        }
                        .environment(appState)
                    }
                    #else
                    .sheet(isPresented: $showAIAssistant) {
                        AIAssistantView(memo: memo) {
                            loadComments()
                        }
                        .environment(appState)
                    }
                    #endif
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .syncCompleted)) { _ in
            loadComments()
        }
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @State private var quickLookURL: URL?
    @State private var showMapPopover = false

    private var originalMemoCard: some View {
        Group {
            if (memo.modelContext != nil && !memo.isDeleted) || memo.isPendingSync {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(memo.createdAt, style: .date)
                            .font(LiquidGlassTheme.typography.caption)
                            .monospacedDigit()
                            .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                        Text(memo.createdAt, style: .time)
                            .font(LiquidGlassTheme.typography.caption)
                            .monospacedDigit()
                            .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
                        
                        Spacer()
                        
                        if memo.pinned {
                            Image(systemName: "pin.fill")
                                .font(LiquidGlassTheme.typography.caption)
                                .foregroundStyle(LiquidGlassTheme.colors.warning)
                                .accessibilityLabel(String(localized: "Pinned", comment: "Accessibility label for pinned icon"))
                        }
                    }

                    MemoMarkdownContent(content: memo.contentWithoutTags)

                    let tags = memo.tags
                    if !tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(tags, id: \.self) { tag in
                                Text("#\(tag)")
                                    .font(LiquidGlassTheme.typography.caption)
                                    .foregroundColor(LiquidGlassTheme.colors.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(
                                        Capsule()
                                            .fill(LiquidGlassTheme.colors.accent.opacity(0.1))
                                    )
                            }
                        }
                    }

                    let attachments = memo.attachments
                    if !attachments.isEmpty {
                        attachmentsView(for: memo)
                    }

                    if let location = memo.location {
                        locationView(location)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 200)
            }
        }
        .padding(.vertical, 8)
    }

    private var commentInputView: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(String(localized: "Write a comment...", comment: "Placeholder for comment input"), text: $commentText, axis: .vertical)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(LiquidGlassTheme.colors.tertiaryBackground)
                )
                .lineLimit(1...5)
                .focused($isCommentFocused)
            
            Button {
                submitComment()
            } label: {
                if isSubmitting {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 28, height: 28)
                } else {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(commentText.isEmpty ? LiquidGlassTheme.colors.tertiaryText : LiquidGlassTheme.colors.accent)
                        .frame(minWidth: 32, minHeight: 32)
                }
            }
            .buttonStyle(.plain)
            .disabled(commentText.isEmpty || isSubmitting)
            .accessibilityLabel(String(localized: "Send Comment", comment: "Accessibility label for send comment button"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .adaptiveControlSurface(cornerRadius: 16)
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
        .frame(maxWidth: LiquidGlassTheme.spacing.readingMaxWidth)
    }

    private func submitComment() {
        guard !commentText.isEmpty else { return }
        isSubmitting = true

        if appState.isLocalMode {
            let content = commentText
            let newComment = Memo(
                name: "local_comment_\(UUID().uuidString)",
                numericID: "",
                content: content,
                createdAt: Date(),
                updatedAt: Date(),
                visibility: .private,
                pinned: false,
                state: .normal,
                tags: [],
                attachments: [],
                location: nil,
                relations: [],
                accountID: appState.activeAccountID,
                parentName: memo.name
            )

            let relation = Relation(
                memo: memo.name,
                relatedMemo: newComment.name,
                type: .comment,
                parentMemo: memo
            )

            LocalDatabase.shared.context.insert(newComment)
            LocalDatabase.shared.context.insert(relation)
            memo.relations.append(relation)
            try? LocalDatabase.shared.saveContext()

            comments.append(newComment)
            comments.sort { $0.createdAt < $1.createdAt }
            commentText = ""
            isSubmitting = false
            isCommentFocused = false
            return
        }
        
        Task {
            do {
                _ = try await MemosAPIClient.shared.createComment(parentId: memo.name, content: commentText)
                
                // Refresh memos to see the new comment
                let fetchedMemos = try await MemosAPIClient.shared.fetchMemos()
                await MainActor.run {
                    appState.memos = fetchedMemos
                    commentText = ""
                    isSubmitting = false
                    isCommentFocused = false
                    loadComments() // Refresh specific comments
                }
            } catch {
                await MainActor.run {
                    appState.errorMessage = error.localizedDescription
                    isSubmitting = false
                }
            }
        }
    }
}

struct CommentCard: View {
    let memo: Memo
    let onCommentChanged: () -> Void
    @Environment(AppState.self) var appState: AppState
    @Environment(\.colorScheme) var colorScheme
    @State private var isHovered = false
    @State private var showEditSheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(memo.createdAt, style: .time)
                    .font(LiquidGlassTheme.typography.caption)
                    .foregroundColor(LiquidGlassTheme.colors.secondaryText)
                
                Spacer()

                Menu {
                    Button {
                        showEditSheet = true
                    } label: {
                        Label(
                            String(localized: "Edit", comment: "Context menu item to edit memo"),
                            systemImage: "pencil"
                        )
                    }

                    Button {
                        copyContent()
                    } label: {
                        Label(
                            String(
                                localized: "Copy Content",
                                comment: "Context menu item to copy memo content"
                            ),
                            systemImage: "doc.on.doc"
                        )
                    }

                    Divider()

                    Button(role: .destructive) {
                        deleteComment()
                    } label: {
                        Label(
                            String(localized: "Delete", comment: "Context menu item to delete memo"),
                            systemImage: "trash"
                        )
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(LiquidGlassTheme.colors.tertiaryText)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .opacity(isHovered ? 1 : 0.6)
            }
            
            MemoMarkdownContent(content: memo.contentWithoutTags)

            if !nonCommentRelations.isEmpty {
                commentRelationsView
            }

            if !memo.attachments.isEmpty {
                attachmentsView(for: memo)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(LiquidGlassTheme.colors.secondaryBackground.opacity(0.2))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(LiquidGlassTheme.colors.border.opacity(0.1), lineWidth: 0.5)
                )
        )
        .onHover { hovering in
            withAnimation(LiquidGlassTheme.animation.easeOut) {
                isHovered = hovering
            }
        }
        .sheet(isPresented: $showEditSheet, onDismiss: onCommentChanged) {
            ComposeMemoView(editingMemo: memo, isCommentEditor: true)
        }
    }

    private func attachmentsView(for memo: Memo) -> some View {
        // Reuse attachment logic from detail view but simpler
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(memo.attachments) { attachment in
                    if attachment.isImage {
                        AuthAsyncImage(urls: attachment.resolvedURLs(serverURL: appState.serverURL)) { image in
                            image.resizable().aspectRatio(contentMode: .fill)
                        } placeholder: {
                            Color.gray.opacity(0.2)
                        }
                        .frame(width: 80, height: 80)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: "doc.fill")
                            .frame(width: 40, height: 40)
                            .background(Color.gray.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }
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

    private func deleteComment() {
        do {
            guard appState.matchesActiveAccount(accountID: memo.accountID, memoName: memo.name) else {
                return
            }

            let context = LocalDatabase.shared.context

            // Keep comment counters and relation graph consistent when removing a comment memo.
            let relationDescriptor = FetchDescriptor<Relation>()
            let relatedCommentRelations = (try? context.fetch(relationDescriptor))?.filter {
                $0.type == .comment && ($0.relatedMemo == memo.name || $0.memo == memo.name)
            } ?? []
            for relation in relatedCommentRelations {
                context.delete(relation)
            }

            if memo.name.hasPrefix("local_") || memo.name.hasPrefix("local_comment_") {
                LocalDatabase.shared.deletePendingOutboxTasks(forMemoId: memo.name)
                LocalDatabase.shared.deleteMemo(memo)
                try LocalDatabase.shared.saveContext()
                onCommentChanged()
                return
            }

            if appState.isLocalMode {
                LocalDatabase.shared.deleteMemo(memo)
                try LocalDatabase.shared.saveContext()
                onCommentChanged()
                return
            }

            let payload = SimpleMemoPayload(
                contentSummary: memo.truncatedContent,
                accountID: appState.activeAccountID
            )
            let payloadData = (try? JSONEncoder().encode(payload)) ?? Data()
            let task = OutboxTask(type: .deleteMemo, payload: payloadData, memoId: memo.name)
            context.insert(task)
            LocalDatabase.shared.deleteMemo(memo)
            try context.save()
            SyncEngine.shared.triggerSync()
            onCommentChanged()
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }

    private var nonCommentRelations: [Relation] {
        let sourceRelations: [Relation]
        if memo.modelContext != nil {
            sourceRelations = memo.validRelations
        } else {
            sourceRelations = memo.relations
        }
        return sourceRelations.filter { $0.type != .comment }
    }

    private var commentRelationsView: some View {
        let outgoing = nonCommentRelations.filter { $0.memo == memo.name }
        let incoming = nonCommentRelations.filter { $0.relatedMemo == memo.name }

        return VStack(alignment: .leading, spacing: 8) {
            if !outgoing.isEmpty {
                relationBlock(
                    title: String(localized: "References", comment: "Reference section"),
                    icon: "link",
                    items: outgoing
                )
            }

            if !incoming.isEmpty {
                relationBlock(
                    title: String(localized: "Referenced By", comment: "Referenced by section"),
                    icon: "arrow.uturn.left",
                    items: incoming
                )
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

            VStack(alignment: .leading, spacing: 6) {
                ForEach(items) { relation in
                    let targetName = relation.memo == memo.name ? relation.relatedMemo : relation.memo

                    if let targetMemo = appState.memosByName[targetName] {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10))
                                .foregroundColor(LiquidGlassTheme.colors.tertiaryText)

                            Text(
                                targetMemo.relationPreviewContent.prefix(80)
                                    + (targetMemo.relationPreviewContent.count > 80 ? "..." : "")
                            )
                            .font(LiquidGlassTheme.typography.caption)
                            .lineLimit(2)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(LiquidGlassTheme.colors.tertiaryBackground)
                        )
                        .onTapGesture {
                            appState.scrollToMemoID = targetName
                        }
                        .help(String(localized: "Jump to this memo", comment: "Tooltip for jumping to referenced memo"))
                    } else {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10))
                                .foregroundColor(LiquidGlassTheme.colors.tertiaryText)
                            Text(targetName)
                                .font(LiquidGlassTheme.typography.caption)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(LiquidGlassTheme.colors.tertiaryBackground)
                        )
                    }
                }
            }
        }
        .padding(.top, 4)
    }
}

extension MemoDetailView {
    private func attachmentsView(for memo: Memo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "paperclip")
                    .font(.system(size: 11))
                Text(String(localized: "Attachments (\(memo.attachments.count))", comment: "Label for attachments section"))
                    .font(LiquidGlassTheme.typography.caption)
            }
            .foregroundColor(LiquidGlassTheme.colors.secondaryText)
            .padding(.horizontal, 10)
            .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(memo.attachments) { attachment in
                        if attachment.isImage {
                            let attachmentURLs = attachment.resolvedURLs(serverURL: appState.serverURL)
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
        .quickLookPreview($quickLookURL)
    }

    private func locationView(_ location: Location) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: 11, weight: .medium))

            let coordStr = "[\(String(format: "%.2f°", location.latitude)), \(String(format: "%.2f°", location.longitude))]"
            if let placeholder = location.placeholder, !placeholder.isEmpty {
                Text("\(coordStr) \(placeholder)")
                    .font(LiquidGlassTheme.typography.caption)
                    .lineLimit(1)
            } else {
                Text(coordStr)
                    .font(LiquidGlassTheme.typography.caption)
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
    }
}

extension MemoDetailView {
    var commentsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(String(localized: "Comments", comment: "Section title for comments"))
                    .font(LiquidGlassTheme.typography.headline)
                    .foregroundColor(LiquidGlassTheme.colors.text)
                Text("(\(comments.count))")
                    .font(LiquidGlassTheme.typography.headline)
                    .foregroundColor(LiquidGlassTheme.colors.secondaryText)
                
                if isLoadingComments {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.leading, 8)
                }
                
                Spacer()
            }
            .padding(.horizontal, 4)
            
            if comments.isEmpty && !isLoadingComments {
                VStack(spacing: 12) {
                    Image(systemName: "bubble.left")
                        .font(.system(size: 32))
                        .foregroundColor(LiquidGlassTheme.colors.tertiaryText)
                    Text(String(localized: "No comments yet", comment: "Empty state text for comments"))
                        .font(LiquidGlassTheme.typography.body)
                        .foregroundColor(LiquidGlassTheme.colors.secondaryText)
                }
                .padding(.vertical, 40)
                .frame(maxWidth: .infinity)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(comments) { comment in
                        CommentCard(memo: comment) {
                            loadComments()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 24)
    }
}
