import Testing
import Foundation

@testable import Essays

@MainActor
struct EssaysTests {
    @Test("Widget snapshot filters archived/comment memos and round-trips with default JSONDecoder")
    func testWidgetSnapshotEncodingCompatibility() throws {
        let now = Date()
        let normalOlder = Memo(
            name: "local_1",
            numericID: "",
            content: "Older note #test",
            createdAt: now.addingTimeInterval(-300),
            updatedAt: now.addingTimeInterval(-300),
            visibility: .private,
            state: .normal,
            accountID: "local"
        )
        let normalNewer = Memo(
            name: "local_2",
            numericID: "",
            content: "Newer note\nSecond line",
            createdAt: now,
            updatedAt: now,
            visibility: .private,
            state: .normal,
            accountID: "local"
        )
        let archived = Memo(
            name: "local_3",
            numericID: "",
            content: "Archived note",
            createdAt: now.addingTimeInterval(-100),
            updatedAt: now.addingTimeInterval(-100),
            visibility: .private,
            state: .archived,
            accountID: "local"
        )
        let comment = Memo(
            name: "local_comment_1",
            numericID: "",
            content: "Comment body",
            createdAt: now.addingTimeInterval(-50),
            updatedAt: now.addingTimeInterval(-50),
            visibility: .private,
            state: .normal,
            accountID: "local",
            parentName: "local_2"
        )

        let suiteName = "com.essays.tests.widget.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        WidgetSnapshotService.sync(
            memos: [normalOlder, normalNewer, archived, comment],
            defaults: defaults
        )

        let data = try #require(defaults.data(forKey: WidgetSnapshotService.snapshotKey))
        let decoded = try JSONDecoder().decode(WidgetMemoSnapshot.self, from: data)
        #expect(decoded.memoCount == 2)
        #expect(decoded.recentMemos.count == 2)
        #expect(decoded.recentMemos[0].id == "local_2")
        #expect(decoded.recentMemos[0].content == "Newer note Second line")
        #expect(decoded.recentMemos[1].id == "local_1")
    }

    @Test("Markdown renderer omits visibility in local mode and formats comments and attachments")
    func testMarkdownRenderingLocalVsRemote() {
        let memo = Memo(
            name: "local_abc",
            numericID: "",
            content: "Hello local world #swift",
            visibility: .private,
            pinned: true,
            state: .normal,
            tags: ["swift"],
            accountID: "local"
        )
        let comment = Memo(
            name: "local_comment_1",
            numericID: "",
            content: "Follow-up note",
            visibility: .private,
            accountID: "local",
            parentName: "local_abc"
        )

        let localMD = DataTransferService.renderMarkdown(
            for: memo,
            comments: [comment],
            attachmentLinks: ["![photo.jpg](attachments/photo.jpg)"],
            includeVisibility: false
        )
        #expect(!localMD.contains("visibility:"))
        #expect(localMD.contains("pinned: true"))
        #expect(localMD.contains("tags: [\"swift\"]"))
        #expect(localMD.contains("## Attachments"))
        #expect(localMD.contains("![photo.jpg](attachments/photo.jpg)"))
        #expect(localMD.contains("## Comments"))
        #expect(localMD.contains("Follow-up note"))

        let remoteMD = DataTransferService.renderMarkdown(
            for: memo,
            includeVisibility: true
        )
        #expect(remoteMD.contains("visibility: PRIVATE"))
    }

    @Test("AI availability states use standard apple.intelligence icon and non-empty localized metadata")
    func testAIAvailabilityStateMetadata() {
        #expect(AIAssistantAvailabilityState.standardIconName == "apple.intelligence")

        let states: [AIAssistantAvailabilityState] = [
            .checking,
            .available,
            .appleIntelligenceNotEnabled,
            .modelNotReady,
            .deviceNotEligible,
            .unsupportedOS,
            .unavailable
        ]
        for state in states {
            #expect(!state.localizedTitle.isEmpty)
            #expect(!state.localizedDescription.isEmpty)
            #expect(state.isAvailable == (state == .available))
        }
    }
}
