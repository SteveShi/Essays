import Foundation
import AppIntents

struct MemoIntent: AppIntent {
    static let title: LocalizedStringResource = "Create Memo"
    static let description: IntentDescription = "Create a new memo in Essays"
    
    @Parameter(title: "Content", description: "The content of the memo")
    var content: String
    
    @Parameter(title: "Tags", description: "Tags for the memo (comma-separated)")
    var tags: String?
    
    static var parameterSummary: some ParameterSummary {
        Summary("Create a memo with \(\.$content)") {
            \.$tags
        }
    }
    
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        var memoContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if let tags = tags, !tags.isEmpty {
            let tagList = tags
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { $0.hasPrefix("#") ? $0 : "#\($0)" }
            if !tagList.isEmpty {
                memoContent += "\n\n" + tagList.joined(separator: " ")
            }
        }

        let activeAccount = AccountManager.shared.activeAccount
        let resolvedAccount = LocalDatabase.shared.activateStore(for: activeAccount) ?? activeAccount

        if resolvedAccount?.mode == .local || AccountManager.shared.isLocalMode {
            // 严格隐私模式：加密仓库锁定时禁止快捷指令绕过写库
            if VaultSessionManager.shared.requiresUnlockToAccess {
                throw MemoIntentError.vaultLocked
            }
            let localAccountID = resolvedAccount.map { AppState.accountIdentifier(for: $0) } ?? "local"
            let extractedTags = MemoUtility.extractTags(from: memoContent)
            let tempId = "local_\(UUID().uuidString)"
            let newMemo = Memo(
                name: tempId,
                numericID: "",
                content: memoContent,
                visibility: .private,
                tags: extractedTags,
                attachments: [],
                location: nil,
                accountID: localAccountID,
                isPendingSync: false
            )
            LocalDatabase.shared.context.insert(newMemo)
            LocalDatabase.shared.syncReferenceRelations(for: newMemo, content: memoContent)
            try LocalDatabase.shared.saveContext()
            WidgetSnapshotService.syncFromDatabase(accountID: localAccountID)
            return .result(value: String(localized: "Saved memo locally.", comment: "App Intent result for local mode"))
        }

        let serverURL = resolvedAccount?.serverURL?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let accessToken = AccountManager.shared.activeAccessToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        guard !serverURL.isEmpty, !accessToken.isEmpty else {
            throw MemoIntentError.missingCredentials
        }

        MemosAPIClient.shared.configure(
            serverURL: serverURL,
            accessToken: accessToken,
            apiVersion: resolvedAccount?.apiVersion ?? .v1
        )

        do {
            let memo = try await MemosAPIClient.shared.createMemo(content: memoContent)
            if let resolvedAccount {
                WidgetSnapshotService.syncFromDatabase(accountID: AppState.accountIdentifier(for: resolvedAccount))
            }
            return .result(value: "Memo created successfully: \(memo.name)")
        } catch {
            throw error
        }
    }
}

enum MemoIntentError: Error, LocalizedError {
    case missingCredentials
    case vaultLocked
    
    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return String(localized: "Please sign in within the app first")
        case .vaultLocked:
            return String(
                localized: "Your encrypted local vault is locked. Open Essays to unlock it before creating memos.",
                comment: "App Intent error when encrypted local vault is locked"
            )
        }
    }
}
