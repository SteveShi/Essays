import Testing
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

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

    @Test("Timeline builder emits deterministic row IDs, aggregates comments/relations in batch, and tracks pagination")
    func testTimelineBuilderDeterministicIDsAndBatchAggregation() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day1 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 10))!
        let day2 = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 15))!

        let pinned = Memo(
            name: "memos/1",
            numericID: "1",
            content: "Pinned thought #focus",
            createdAt: day1,
            updatedAt: day1,
            pinned: true,
            state: .normal,
            tags: ["focus"],
            accountID: "acct-1"
        )
        let latest = Memo(
            name: "memos/2",
            numericID: "2",
            content: "Latest note referencing [Memo](memos/3)",
            createdAt: day1.addingTimeInterval(-60),
            updatedAt: day1.addingTimeInterval(-60),
            pinned: false,
            state: .normal,
            accountID: "acct-1",
            remoteCommentCount: 1
        )
        let older = Memo(
            name: "memos/3",
            numericID: "3",
            content: "Older target note",
            createdAt: day2,
            updatedAt: day2,
            pinned: false,
            state: .normal,
            accountID: "acct-1"
        )
        let childComment1 = Memo(
            name: "local_comment_1",
            numericID: "",
            content: "First comment",
            createdAt: day1,
            updatedAt: day1,
            state: .normal,
            accountID: "acct-1",
            parentName: "memos/2"
        )
        let childComment2 = Memo(
            name: "local_comment_2",
            numericID: "",
            content: "Second comment",
            createdAt: day1,
            updatedAt: day1,
            state: .normal,
            accountID: "acct-1",
            parentName: "memos/2"
        )

        let refRelation = Relation(memo: "memos/2", relatedMemo: "memos/3", type: .reference)
        let commentRelation = Relation(memo: "memos/3", relatedMemo: "memos/99", type: .comment)

        let allMemos = [pinned, latest, older, childComment1, childComment2]
        let allRelations = [refRelation, commentRelation]
        let memosByName = Dictionary(uniqueKeysWithValues: allMemos.map { ($0.name, $0) })

        let first = MemoTimelineBuilder.build(
            allMemos: allMemos,
            allRelations: allRelations,
            sidebarSelection: .all,
            searchText: "",
            displayedMemoCount: 2,
            isLocalMode: false,
            serverURL: "https://memos.example.com",
            canOpenAI: false,
            memosByName: memosByName,
            matchesActiveAccount: { accountID, _ in accountID == "acct-1" },
            calendar: calendar
        )
        let second = MemoTimelineBuilder.build(
            allMemos: allMemos,
            allRelations: allRelations,
            sidebarSelection: .all,
            searchText: "",
            displayedMemoCount: 2,
            isLocalMode: false,
            serverURL: "https://memos.example.com",
            canOpenAI: false,
            memosByName: memosByName,
            matchesActiveAccount: { accountID, _ in accountID == "acct-1" },
            calendar: calendar
        )

        // Row IDs must be strictly deterministic across rebuilds (no random UUID day groups).
        #expect(first.rows.map(\.id) == second.rows.map(\.id))
        #expect(first.totalFilteredCount == 3)
        #expect(first.hasMore == true)
        #expect(first.filteredMemoIndexByID["memos/3"] == 2)

        // Verify batched commentCount and outgoing relation on memos/2.
        let latestRow = first.rows.compactMap { row -> (MemoCardSnapshot, Int?)? in
            if case .memo(let snapshot, _, let idx) = row, snapshot.id == "memos/2" {
                return (snapshot, idx)
            }
            return nil
        }.first
        #expect(latestRow?.0.commentCount == 2)
        #expect(latestRow?.0.outgoingRelations.count == 1)
        #expect(latestRow?.0.outgoingRelations.first?.targetName == "memos/3")
        #expect(latestRow?.0.outgoingRelations.first?.previewText == "Older target note")
        #expect(latestRow?.1 == 0)
    }

    @Test("ImageStorageHelper downsamples large PNG thumbnails and DecodedImageCache caches by key")
    func testThumbnailDownsamplingAndMemoryCache() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("essays-thumb-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let width = 800
        let height = 600
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let sourceImage = ctx.makeImage() else {
            Issue.record("Failed to create test CGImage")
            return
        }

        guard let destination = CGImageDestinationCreateWithURL(
            tempURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            Issue.record("Failed to create PNG image destination")
            return
        }
        CGImageDestinationAddImage(destination, sourceImage, nil)
        #expect(CGImageDestinationFinalize(destination))

        let thumb = try #require(ImageStorageHelper.decodeCGImageSync(from: tempURL, maxPixelSize: 240))
        #expect(max(thumb.width, thumb.height) <= 240)
        #expect(thumb.width == 240)
        #expect(thumb.height == 180)

        let cacheKey = "test-thumb-\(UUID().uuidString)"
        DecodedImageCache.shared.setImage(thumb, forKey: cacheKey)
        let cached = DecodedImageCache.shared.image(forKey: cacheKey)
        #expect(cached?.width == 240)
        #expect(cached?.height == 180)
    }
}
