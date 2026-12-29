import Foundation
import Observation

@MainActor
@Observable
class MemosAPIClient {
    static let shared = MemosAPIClient()

    private var strategy: (any MemosAPIProtocol)?
    private var configGeneration: UInt64 = 0
    private(set) var serverURL: String = ""
    private(set) var accessToken: String = ""

    private init() {}

    func configure(serverURL: String, accessToken: String, apiVersion: MemosAPIVersion = .v1) {
        configGeneration &+= 1
        self.serverURL = serverURL
        self.accessToken = accessToken
        self.strategy = MemosAPIV1(baseURL: serverURL, accessToken: accessToken)
    }

    private func isCurrentRequest(generation: UInt64, accountID: String) -> Bool {
        generation == configGeneration && accountID == activeAccountID
    }

    private var activeStrategy: any MemosAPIProtocol {
        get throws {
            guard let strategy = strategy else {
                throw MemosAPIError.invalidURL
            }
            return strategy
        }
    }

    private var activeAccountID: String {
        AccountManager.shared.activeAccount.map {
            AppState.accountIdentifier(for: $0)
        } ?? "local"
    }

    /// Tag the memo with the current account, persist it locally, and return the managed copy.
    private func persistLocally(_ memo: Memo) -> Memo {
        memo.accountID = activeAccountID
        return LocalDatabase.shared.upsertMemos([memo]).first(where: { $0.name == memo.name }) ?? memo
    }

    func checkServerStatus() async throws -> String {
        return try await activeStrategy.checkServerStatus()
    }

    func fetchInstanceProfile() async throws -> InstanceProfileDTO {
        return try await activeStrategy.fetchInstanceProfile()
    }

    func signIn(username: String, password: String) async throws -> User {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let result = try await activeStrategy.signIn(username: username, password: password)
        if isCurrentRequest(generation: requestGeneration, accountID: requestAccountID),
           let token = result.accessToken, !token.isEmpty {
            self.accessToken = token
        }
        return result.user
    }

    func getCurrentUser() async throws -> User {
        return try await activeStrategy.getCurrentUser()
    }

    func fetchMemos() async throws -> [Memo] {
        let strategy = try activeStrategy
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let memos = try await strategy.fetchMemos()

        // If account or config switched while request was in flight, drop stale response
        // to avoid flashing memos from another account.
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return LocalDatabase.shared.fetchMemos(forAccountID: activeAccountID)
        }

        for memo in memos {
            memo.accountID = requestAccountID
        }

        return LocalDatabase.shared.syncMemosSnapshot(memos, forAccountID: requestAccountID)
    }

    func fetchTags() async throws -> [Tag] {
        return try await activeStrategy.fetchTags()
    }

    func createMemo(
        content: String, visibility: MemoVisibility? = nil, tags: [String]? = nil,
        pinned: Bool? = nil, attachmentNames: [String]? = nil, location: Location? = nil
    ) async throws -> Memo {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let memo = try await activeStrategy.createMemo(
            content: content,
            visibility: visibility,
            tags: tags,
            pinned: pinned,
            attachmentNames: attachmentNames,
            location: location.map { LocationDTO(placeholder: $0.placeholder, latitude: $0.latitude, longitude: $0.longitude) }
        )
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return memo
        }
        return persistLocally(memo)
    }

    func updateMemo(
        memoName: String, content: String, visibility: MemoVisibility? = nil,
        tags: [String]? = nil, pinned: Bool? = nil, attachmentNames: [String]? = nil, location: Location? = nil
    ) async throws -> Memo {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let memo = try await activeStrategy.updateMemo(
            memoName: memoName,
            content: content,
            visibility: visibility,
            tags: tags,
            pinned: pinned,
            attachmentNames: attachmentNames,
            location: location.map { LocationDTO(placeholder: $0.placeholder, latitude: $0.latitude, longitude: $0.longitude) }
        )
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return memo
        }
        return persistLocally(memo)
    }

    func deleteMemo(memoName: String) async throws {
        try await activeStrategy.deleteMemo(memoId: memoName)
    }

    func togglePinMemo(pinned: Bool, memoName: String) async throws -> Memo {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let memo = try await activeStrategy.togglePinMemo(pinned: pinned, memoName: memoName)
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return memo
        }
        return persistLocally(memo)
    }

    func archiveMemo(memoName: String) async throws -> Memo {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let memo = try await activeStrategy.archiveMemo(memoName: memoName)
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return memo
        }
        return persistLocally(memo)
    }

    func unarchiveMemo(memoName: String) async throws -> Memo {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let memo = try await activeStrategy.unarchiveMemo(memoName: memoName)
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return memo
        }
        return persistLocally(memo)
    }

    func uploadAttachment(data: Data, filename: String, mimeType: String) async throws -> Attachment {
        return try await activeStrategy.uploadAttachment(data: data, filename: filename, mimeType: mimeType)
    }

    func deleteAttachment(attachmentName: String) async throws {
        try await activeStrategy.deleteAttachment(attachmentName: attachmentName)
    }

    func suggestTags(content: String, candidateTags: [String]) async throws -> [String] {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let tags = try await activeStrategy.suggestTags(content: content, candidateTags: candidateTags)
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return []
        }
        return tags
    }


    func fetchComments(parentId: String) async throws -> [Memo] {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let comments = try await activeStrategy.fetchComments(parentId: parentId)
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return comments
        }
        for comment in comments {
            comment.accountID = requestAccountID
        }
        return comments
    }

    func createComment(parentId: String, content: String, visibility: MemoVisibility = .private) async throws -> Memo {
        let requestGeneration = configGeneration
        let requestAccountID = activeAccountID
        let memo = try await activeStrategy.createComment(parentId: parentId, content: content, visibility: visibility)
        guard isCurrentRequest(generation: requestGeneration, accountID: requestAccountID) else {
            return memo
        }
        return persistLocally(memo)
    }
}
