import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif

struct WidgetMemoPreview: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let content: String
    let createdAt: Date
}

struct WidgetMemoSnapshot: Codable, Equatable, Sendable {
    let memoCount: Int
    let recentMemos: [WidgetMemoPreview]
    let isEncryptedLocked: Bool

    init(memoCount: Int, recentMemos: [WidgetMemoPreview], isEncryptedLocked: Bool = false) {
        self.memoCount = memoCount
        self.recentMemos = recentMemos
        self.isEncryptedLocked = isEncryptedLocked
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.memoCount = try container.decodeIfPresent(Int.self, forKey: .memoCount) ?? 0
        self.recentMemos = try container.decodeIfPresent([WidgetMemoPreview].self, forKey: .recentMemos) ?? []
        self.isEncryptedLocked = try container.decodeIfPresent(Bool.self, forKey: .isEncryptedLocked) ?? false
    }
}

@MainActor
enum WidgetSnapshotService {
    static let suiteName = "group.com.essays.app"
    static let snapshotKey = "essays_widget_snapshot"

    static func makeSnapshot(from memos: [Memo], maxRecent: Int = 5) -> WidgetMemoSnapshot {
        let visibleMemos = memos
            .filter { $0.state == .normal && !$0.isSystemCommentMemo }
            .sorted { $0.createdAt > $1.createdAt }

        let recent = visibleMemos.prefix(maxRecent).map { memo in
            let condensed = memo.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            let clipped = condensed.count > 160 ? String(condensed.prefix(160)) + "…" : condensed
            return WidgetMemoPreview(
                id: memo.name,
                content: clipped,
                createdAt: memo.createdAt
            )
        }

        return WidgetMemoSnapshot(
            memoCount: visibleMemos.count,
            recentMemos: recent,
            isEncryptedLocked: false
        )
    }

    static func sync(
        memos: [Memo],
        defaults: UserDefaults? = UserDefaults(suiteName: suiteName)
    ) {
        // 严格隐私模式：加密本地仓库严禁向 App Group 写入任何明文快照
        if AccountManager.shared.isLocalMode && VaultSessionManager.shared.isActiveVaultEncrypted {
            setEncryptedLockedState(defaults: defaults)
            return
        }
        let snapshot = makeSnapshot(from: memos)
        guard let defaults,
              let data = try? JSONEncoder().encode(snapshot) else {
            return
        }
        defaults.set(data, forKey: snapshotKey)
        reloadTimelines()
    }

    static func setEncryptedLockedState(
        defaults: UserDefaults? = UserDefaults(suiteName: suiteName)
    ) {
        let lockedSnapshot = WidgetMemoSnapshot(
            memoCount: 0,
            recentMemos: [],
            isEncryptedLocked: true
        )
        guard let defaults,
              let data = try? JSONEncoder().encode(lockedSnapshot) else {
            return
        }
        defaults.set(data, forKey: snapshotKey)
        reloadTimelines()
    }

    static func syncFromDatabase(
        accountID: String,
        defaults: UserDefaults? = UserDefaults(suiteName: suiteName)
    ) {
        if AccountManager.shared.isLocalMode && VaultSessionManager.shared.isActiveVaultEncrypted {
            setEncryptedLockedState(defaults: defaults)
            return
        }
        let memos = LocalDatabase.shared.fetchMemos(forAccountID: accountID)
        sync(memos: memos, defaults: defaults)
    }

    static func clear(defaults: UserDefaults? = UserDefaults(suiteName: suiteName)) {
        defaults?.removeObject(forKey: snapshotKey)
        reloadTimelines()
    }

    private static func reloadTimelines() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }
}
