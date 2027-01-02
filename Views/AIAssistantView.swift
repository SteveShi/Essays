import SwiftUI
import SwiftData
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

struct AIAssistantView: View {
    let memo: Memo
    var onMemoUpdated: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    enum AIAction: String, CaseIterable, Hashable {
        case summarize
        case improve
        case expand
        case generateTags
        case relatedIdeas
        case translate

        var title: String {
            switch self {
            case .summarize:
                return String(localized: "Summarize", comment: "AI action: summarize memo")
            case .improve:
                return String(localized: "Improve Writing", comment: "AI action: improve writing")
            case .expand:
                return String(localized: "Expand", comment: "AI action: expand memo")
            case .generateTags:
                return String(localized: "Generate Tags", comment: "AI action: generate tags")
            case .relatedIdeas:
                return String(localized: "Related Ideas", comment: "AI action: related ideas")
            case .translate:
                return String(localized: "Translate", comment: "AI action: translate memo")
            }
        }

        var icon: String {
            switch self {
            case .summarize: return "text.quote"
            case .improve: return "pencil.and.outline"
            case .expand: return "text.append"
            case .generateTags: return "tag"
            case .relatedIdeas: return "lightbulb"
            case .translate: return "globe"
            }
        }

        var description: String {
            switch self {
            case .summarize:
                return String(localized: "Generate a brief summary", comment: "AI action description")
            case .improve:
                return String(localized: "Polish grammar and clarity", comment: "AI action description")
            case .expand:
                return String(localized: "Add more details and examples", comment: "AI action description")
            case .generateTags:
                return String(localized: "Suggest relevant tags", comment: "AI action description")
            case .relatedIdeas:
                return String(localized: "Discover related topics", comment: "AI action description")
            case .translate:
                return String(localized: "Translate to another language", comment: "AI action description")
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                headerBar
                Divider()
                memoPreviewCard
                Divider()
                actionList
            }
            .background(LiquidGlassTheme.colors.windowBackground)
            .navigationDestination(for: AIAction.self) { action in
                AIAssistantDetailView(
                    memo: memo,
                    action: action,
                    onMemoUpdated: onMemoUpdated
                )
            }
        }
        #if os(macOS)
        .frame(width: 340, height: 460)
        #endif
    }

    private var headerBar: some View {
        HStack(spacing: LiquidGlassTheme.spacing.small) {
            Image(systemName: AIAssistantAvailabilityState.standardIconName)
                .font(LiquidGlassTheme.typography.headline)
                .foregroundStyle(LiquidGlassTheme.colors.accent)
                .accessibilityHidden(true)

            Text(String(localized: "Apple Intelligence", comment: "AI assistant panel title"))
                .font(LiquidGlassTheme.typography.headline)
                .foregroundStyle(LiquidGlassTheme.colors.text)

            Spacer()

            #if os(iOS)
            Button(String(localized: "Done", comment: "Dismiss AI assistant sheet")) {
                dismiss()
            }
            .font(LiquidGlassTheme.typography.subheadline)
            #endif
        }
        .padding(.horizontal, LiquidGlassTheme.spacing.standard)
        .padding(.vertical, LiquidGlassTheme.spacing.medium)
    }

    private var memoPreviewCard: some View {
        HStack(alignment: .top, spacing: LiquidGlassTheme.spacing.small) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(LiquidGlassTheme.colors.accent.opacity(0.6))
                .frame(width: 3)

            Text(memo.content)
                .font(LiquidGlassTheme.typography.footnote)
                .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(LiquidGlassTheme.spacing.medium)
        .contentCardSurface(cornerRadius: 10)
        .padding(.horizontal, LiquidGlassTheme.spacing.standard)
        .padding(.vertical, LiquidGlassTheme.spacing.medium)
    }

    private var actionList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(AIAction.allCases, id: \.self) { action in
                    NavigationLink(value: action) {
                        HStack(spacing: LiquidGlassTheme.spacing.medium) {
                            Image(systemName: action.icon)
                                .font(LiquidGlassTheme.typography.callout)
                                .foregroundStyle(LiquidGlassTheme.colors.accent)
                                .frame(width: 24)
                                .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(action.title)
                                    .font(LiquidGlassTheme.typography.subheadline.weight(.medium))
                                    .foregroundStyle(LiquidGlassTheme.colors.text)

                                Text(action.description)
                                    .font(LiquidGlassTheme.typography.caption)
                                    .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                            }

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(LiquidGlassTheme.typography.caption)
                                .foregroundStyle(LiquidGlassTheme.colors.tertiaryText)
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, LiquidGlassTheme.spacing.standard)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if action != AIAction.allCases.last {
                        Divider()
                            .padding(.leading, 52)
                    }
                }
            }
            .padding(.vertical, LiquidGlassTheme.spacing.extraSmall)
        }
    }
}

struct AIAssistantDetailView: View {
    let memo: Memo
    let action: AIAssistantView.AIAction
    var onMemoUpdated: (() -> Void)? = nil

    @Environment(AppState.self) private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @AppStorage("targetTranslationLanguage") private var targetTranslationLanguage = "auto"

    @State private var result: String = ""
    @State private var resultTags: [String] = []
    @State private var isProcessing = true
    @State private var isApplying = false
    @State private var errorMessage: String?
    @State private var feedbackMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: LiquidGlassTheme.spacing.standard) {
                    if isProcessing {
                        VStack(spacing: LiquidGlassTheme.spacing.medium) {
                            ProgressView()
                                .controlSize(.regular)
                            Text(String(localized: "AI is thinking...", comment: "AI processing indicator"))
                                .font(LiquidGlassTheme.typography.subheadline)
                                .foregroundStyle(LiquidGlassTheme.colors.secondaryText)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                    } else if let error = errorMessage {
                        HStack(alignment: .top, spacing: LiquidGlassTheme.spacing.small) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(LiquidGlassTheme.colors.error)
                                .accessibilityHidden(true)
                            Text(error)
                                .font(LiquidGlassTheme.typography.subheadline)
                                .foregroundStyle(LiquidGlassTheme.colors.error)
                        }
                        .padding(LiquidGlassTheme.spacing.medium)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentCardSurface(cornerRadius: 10)
                    } else {
                        resultContent
                    }

                    if let feedbackMessage {
                        Label(feedbackMessage, systemImage: "checkmark.circle.fill")
                            .font(LiquidGlassTheme.typography.caption)
                            .foregroundStyle(LiquidGlassTheme.colors.success)
                    }
                }
                .padding(LiquidGlassTheme.spacing.standard)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !isProcessing && errorMessage == nil {
                Divider()
                actionFooter
            }
        }
        .background(LiquidGlassTheme.colors.windowBackground)
        .navigationTitle(action.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if !isProcessing && errorMessage == nil {
                    Button {
                        copyResultToClipboard()
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel(String(localized: "Copy to Clipboard", comment: "Copy AI result"))
                    #if os(macOS)
                    .help(String(localized: "Copy to Clipboard", comment: "Copy AI result"))
                    #endif
                }
            }
        }
        .task {
            await runAction()
        }
    }

    @ViewBuilder
    private var resultContent: some View {
        if !resultTags.isEmpty {
            FlowLayout(spacing: LiquidGlassTheme.spacing.small) {
                ForEach(resultTags, id: \.self) { tag in
                    Text("#\(tag)")
                        .font(LiquidGlassTheme.typography.subheadline.weight(.medium))
                        .foregroundStyle(LiquidGlassTheme.colors.tagText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(LiquidGlassTheme.colors.tagBackground)
                        )
                }
            }
            .padding(LiquidGlassTheme.spacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentCardSurface(cornerRadius: 12)
        } else {
            Text(result)
                .font(LiquidGlassTheme.typography.body)
                .lineSpacing(4)
                .foregroundStyle(LiquidGlassTheme.colors.text)
                .textSelection(.enabled)
                .padding(LiquidGlassTheme.spacing.medium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentCardSurface(cornerRadius: 12)
        }
    }

    private var actionFooter: some View {
        HStack(spacing: LiquidGlassTheme.spacing.small) {
            Button {
                copyResultToClipboard()
            } label: {
                Label(String(localized: "Copy", comment: "Copy button"), systemImage: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Spacer()

            switch action {
            case .improve, .expand:
                Button {
                    applyReplacementToMemo()
                } label: {
                    Label(String(localized: "Replace Memo", comment: "Replace memo content with AI output"), systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isApplying || result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            case .generateTags:
                Button {
                    applyTagsToMemo()
                } label: {
                    Label(String(localized: "Add Tags to Memo", comment: "Append generated tags to memo"), systemImage: "tag")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isApplying || resultTags.isEmpty)

            case .summarize, .translate, .relatedIdeas:
                Button {
                    Task { await saveResultAsComment() }
                } label: {
                    Label(String(localized: "Save as Comment", comment: "Save AI result as memo comment"), systemImage: "bubble.left")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(isApplying || result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, LiquidGlassTheme.spacing.standard)
        .padding(.vertical, LiquidGlassTheme.spacing.medium)
    }

    private func runAction() async {
        isProcessing = true
        result = ""
        resultTags = []
        errorMessage = nil
        feedbackMessage = nil

        #if canImport(FoundationModels)
        if #available(macOS 26.0, iOS 26.0, *) {
            do {
                switch action {
                case .summarize:
                    result = try await MemosAIAssistant.shared.summarize(memo.content)
                case .improve:
                    result = try await MemosAIAssistant.shared.improve(memo.content)
                case .expand:
                    result = try await MemosAIAssistant.shared.expand(memo.content)
                case .generateTags:
                    resultTags = try await MemosAIAssistant.shared.generateTags(for: memo.content)
                case .relatedIdeas:
                    let ideas = try await MemosAIAssistant.shared.generateRelatedIdeas(for: memo.content)
                    result = ideas.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
                case .translate:
                    result = try await MemosAIAssistant.shared.translate(memo.content, to: targetTranslationLanguage)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        } else {
            errorMessage = AIAssistantAvailabilityState.unsupportedOS.localizedDescription
        }
        #else
        errorMessage = AIAssistantAvailabilityState.unsupportedOS.localizedDescription
        #endif

        isProcessing = false
    }

    private func copyResultToClipboard() {
        let text = resultTags.isEmpty ? result : resultTags.map { "#\($0)" }.joined(separator: " ")
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
        feedbackMessage = String(localized: "Copied to clipboard.", comment: "Confirmation after copying AI output")
    }

    private func applyReplacementToMemo() {
        let updated = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !updated.isEmpty else { return }
        persistUpdatedMemoContent(updated)
        feedbackMessage = String(localized: "Memo updated.", comment: "Confirmation after replacing memo content")
    }

    private func applyTagsToMemo() {
        let existingLowercased = Set(memo.tags.map { $0.lowercased() })
        let missing = resultTags.filter { !existingLowercased.contains($0.lowercased()) }
        guard !missing.isEmpty else {
            feedbackMessage = String(localized: "All suggested tags are already present.", comment: "Status when memo already has all suggested tags")
            return
        }

        let tagSuffix = missing.map { "#\($0)" }.joined(separator: " ")
        let separator = memo.content.hasSuffix("\n") ? "" : "\n\n"
        let updated = memo.content + separator + tagSuffix
        persistUpdatedMemoContent(updated)
        feedbackMessage = String(localized: "Tags added to memo.", comment: "Confirmation after adding AI tags to memo")
    }

    private func persistUpdatedMemoContent(_ updatedContent: String) {
        isApplying = true
        defer { isApplying = false }

        do {
            let extractedTags = MemoUtility.extractTags(from: updatedContent)
            memo.content = updatedContent
            memo.tags = extractedTags
            memo.updatedAt = Date()
            LocalDatabase.shared.syncReferenceRelations(for: memo, content: updatedContent)

            if !appState.isLocalMode {
                memo.isPendingSync = true
                let payload = MemoPayload(
                    content: updatedContent,
                    visibility: memo.visibility.rawValue,
                    pinned: memo.pinned,
                    tags: extractedTags,
                    attachmentNames: memo.attachments.map(\.name),
                    locationPlaceholder: memo.location?.placeholder,
                    locationLatitude: memo.location?.latitude,
                    locationLongitude: memo.location?.longitude,
                    accountID: appState.activeAccountID
                )
                let payloadData = try JSONEncoder().encode(payload)
                let task = OutboxTask(type: .updateMemo, payload: payloadData, memoId: memo.name)
                LocalDatabase.shared.context.insert(task)
            }

            try LocalDatabase.shared.context.save()
            WidgetSnapshotService.syncFromDatabase(accountID: appState.activeAccountID)
            if !appState.isLocalMode {
                SyncEngine.shared.triggerSync()
            }
            appState.loadLocalCachedMemos()
            onMemoUpdated?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func saveResultAsComment() async {
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        isApplying = true
        defer { isApplying = false }

        let commentBody = "**\(action.title)**\n\(trimmed)"

        if appState.isLocalMode {
            let newComment = Memo(
                name: "local_comment_\(UUID().uuidString)",
                numericID: "",
                content: commentBody,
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
            do {
                try LocalDatabase.shared.context.save()
                feedbackMessage = String(localized: "Saved as comment.", comment: "Confirmation after saving AI result as comment")
                onMemoUpdated?()
            } catch {
                errorMessage = error.localizedDescription
            }
            return
        }

        do {
            _ = try await MemosAPIClient.shared.createComment(parentId: memo.name, content: commentBody)
            let fetched = try await MemosAPIClient.shared.fetchMemos()
            appState.memos = fetched
            feedbackMessage = String(localized: "Saved as comment.", comment: "Confirmation after saving AI result as comment")
            onMemoUpdated?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
