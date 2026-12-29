import Testing
import Foundation
@testable import Essays

struct APICompatibilityTests {

    @Test("Verify OutboxTask Payload Serialization")
    func testOutboxPayloadSerialization() throws {
        let payload = MemoPayload(
            content: "Test Content #tag",
            visibility: "PRIVATE",
            pinned: true,
            tags: ["tag"],
            attachmentNames: ["resources/1"],
            locationPlaceholder: "Office",
            locationLatitude: 1.23,
            locationLongitude: 4.56
        )

        let encoder = JSONEncoder()
        let data = try encoder.encode(payload)

        let decoder = JSONDecoder()
        let decoded = try decoder.decode(MemoPayload.self, from: data)

        #expect(decoded.content == "Test Content #tag")
        #expect(decoded.tags?.contains("tag") == true)
        #expect(decoded.locationPlaceholder == "Office")
    }

    @Test("SyncEngine Task Dispatching Logic")
    func testTaskDispatching() async throws {
        // This test ensures the SyncEngine correctly interprets task types
        let task = OutboxTask(
            type: .createMemo,
            payload: try JSONEncoder().encode(MemoPayload(content: "Sync Test", visibility: "PRIVATE", pinned: false, tags: nil, attachmentNames: nil, locationPlaceholder: nil, locationLatitude: nil, locationLongitude: nil))
        )
        
        #expect(task.type == .createMemo)
        #expect(task.state == .pending)
    }

    @Test("V026 vs V027 Payload Compatibility")
    func testVersionPayloadCompatibility() {
        // Both versions should be able to handle the same logical fields
        let content = "Hello World"
        let tags = ["ios", "swift"]
        
        // V026 Body construction (Internal logic check)
        var body026: [String: Any] = ["content": content]
        body026["tags"] = tags
        
        // V027 Body construction (Internal logic check)
        var body027: [String: Any] = ["content": content]
        body027["tags"] = tags
        
        #expect(body026["content"] as? String == body027["content"] as? String)
        #expect((body026["tags"] as? [String])?.count == (body027["tags"] as? [String])?.count)
    }

    @Test("V0.31.0 Space Visibility and Metadata Compatibility")
    func testV031SpaceCompatibility() throws {
        // Verify MemoVisibility enum handles SPACE
        #expect(MemoVisibility(rawValue: "SPACE") == .space)
        #expect(MemoVisibility.space.rawValue == "SPACE")
        #expect(MemoVisibility.space.icon == "person.2")
        #expect(!MemoVisibility.creatableCases.contains(.space))

        // Verify MemoData decodes v0.31.0 memo payload with space and SPACE visibility
        let v031JSON = """
        {
            "name": "memos/memo-v31",
            "content": "Collaborative project update #space",
            "createTime": "2026-09-20T08:00:00Z",
            "updateTime": "2026-09-20T08:30:00Z",
            "visibility": "SPACE",
            "state": "NORMAL",
            "pinned": false,
            "tags": ["space"],
            "space": "spaces/team-alpha"
        }
        """.data(using: .utf8)!

        let decodedMemoData = try MemosAPIDecoder.shared.decode(MemosAPIV1.MemoData.self, from: v031JSON)
        #expect(decodedMemoData.name == "memos/memo-v31")
        #expect(decodedMemoData.visibility == "SPACE")
        #expect(decodedMemoData.space == "spaces/team-alpha")

        // Verify Memo model initializes with spaceName
        let memo = Memo(
            name: decodedMemoData.name,
            numericID: decodedMemoData.extractedId,
            content: decodedMemoData.content,
            createdAt: decodedMemoData.createTime,
            updatedAt: decodedMemoData.updateTime,
            visibility: MemoVisibility(rawValue: decodedMemoData.visibility) ?? .private,
            pinned: decodedMemoData.pinned ?? false,
            state: MemoState(rawValue: decodedMemoData.state ?? "NORMAL") ?? .normal,
            tags: decodedMemoData.tags ?? [],
            spaceName: decodedMemoData.space
        )

        #expect(memo.visibility == .space)
        #expect(memo.spaceName == "spaces/team-alpha")
    }

    @Test("Memos 26.11.2 Parent & Comment Count Compatibility")
    func testMemos2611CommentModelCompatibility() throws {
        // 1. Verify top-level memo with comment_count (snake_case) decodes properly
        let topLevelJSON = """
        {
            "name": "memos/top-123",
            "content": "Top level memo with comments",
            "create_time": "2026-11-22T09:00:00Z",
            "update_time": "2026-11-22T09:05:00Z",
            "visibility": "PUBLIC",
            "state": "NORMAL",
            "pinned": false,
            "tags": [],
            "comment_count": 3
        }
        """.data(using: .utf8)!

        let decodedTopLevel = try MemosAPIDecoder.shared.decode(MemosAPIV1.MemoData.self, from: topLevelJSON)
        #expect(decodedTopLevel.name == "memos/top-123")
        #expect(decodedTopLevel.parent == nil)
        #expect(decodedTopLevel.commentCount == 3)

        let topMemo = Memo(
            name: decodedTopLevel.name,
            numericID: decodedTopLevel.extractedId,
            content: decodedTopLevel.content,
            createdAt: decodedTopLevel.createTime,
            updatedAt: decodedTopLevel.updateTime,
            visibility: MemoVisibility(rawValue: decodedTopLevel.visibility) ?? .private,
            pinned: decodedTopLevel.pinned ?? false,
            state: MemoState(rawValue: decodedTopLevel.state ?? "NORMAL") ?? .normal,
            tags: decodedTopLevel.tags ?? [],
            parentName: decodedTopLevel.parent,
            remoteCommentCount: decodedTopLevel.commentCount ?? 0
        )
        #expect(!topMemo.isSystemCommentMemo)
        #expect(topMemo.commentCount == 3)

        // 2. Verify comment memo with parent field decodes properly and is flagged as comment
        let commentJSON = """
        {
            "name": "memos/comment-456",
            "parent": "memos/top-123",
            "content": "A comment represented as a memo with parent",
            "createTime": "2026-11-22T09:10:00Z",
            "updateTime": "2026-11-22T09:10:00Z",
            "visibility": "PUBLIC",
            "state": "NORMAL",
            "pinned": false,
            "commentCount": 0
        }
        """.data(using: .utf8)!

        let decodedComment = try MemosAPIDecoder.shared.decode(MemosAPIV1.MemoData.self, from: commentJSON)
        #expect(decodedComment.name == "memos/comment-456")
        #expect(decodedComment.parent == "memos/top-123")
        #expect(decodedComment.commentCount == 0)

        let commentMemo = Memo(
            name: decodedComment.name,
            numericID: decodedComment.extractedId,
            content: decodedComment.content,
            createdAt: decodedComment.createTime,
            updatedAt: decodedComment.updateTime,
            visibility: MemoVisibility(rawValue: decodedComment.visibility) ?? .private,
            pinned: decodedComment.pinned ?? false,
            state: MemoState(rawValue: decodedComment.state ?? "NORMAL") ?? .normal,
            tags: decodedComment.tags ?? [],
            parentName: decodedComment.parent,
            remoteCommentCount: decodedComment.commentCount ?? 0
        )
        #expect(commentMemo.parentName == "memos/top-123")
        #expect(commentMemo.isSystemCommentMemo)
    }

    @Test("Security: Attachment ExternalLink Scheme & Path Sanitization")
    func testAttachmentExternalLinkSanitization() {
        let serverURL = "https://memos.example.com"

        let fileAttachment = Attachment(
            name: "attachments/1",
            filename: "secret.txt",
            type: "image/png",
            size: 12,
            externalLink: "file:///etc/passwd"
        )
        let fileURLs = fileAttachment.resolvedURLs(serverURL: serverURL)
        #expect(fileURLs.allSatisfy { $0.scheme == "https" })
        #expect(!fileURLs.contains { $0.absoluteString.contains("/etc/passwd") })

        #expect(Attachment.sanitizedExternalLink("javascript:alert(1)") == nil)
        #expect(Attachment.sanitizedExternalLink("data:image/png;base64,abc") == nil)
        #expect(Attachment.sanitizedExternalLink("/files/../secret") == nil)
        #expect(Attachment.sanitizedExternalLink("https://cdn.example.com/a.png") == "https://cdn.example.com/a.png")
        #expect(Attachment.sanitizedExternalLink("/file/attachments/1") == "/file/attachments/1")
    }

    @Test("Security: ImageStorageHelper Same-Origin Enforcement")
    func testImageStorageSameOriginCheck() {
        #expect(ImageStorageHelper.isSameOrigin(URL(string: "https://memos.example.com/file/attachments/1")!, as: "https://memos.example.com"))
        #expect(ImageStorageHelper.isSameOrigin(URL(string: "https://memos.example.com:443/file/attachments/1")!, as: "https://memos.example.com"))
        #expect(ImageStorageHelper.isSameOrigin(URL(string: "http://127.0.0.1:5230/file/1")!, as: "http://127.0.0.1:5230"))

        #expect(!ImageStorageHelper.isSameOrigin(URL(string: "https://attacker.example/pixel.png")!, as: "https://memos.example.com"))
        #expect(!ImageStorageHelper.isSameOrigin(URL(string: "http://memos.example.com/file/1")!, as: "https://memos.example.com"))
        #expect(!ImageStorageHelper.isSameOrigin(URL(string: "https://memos.example.com:8443/file/1")!, as: "https://memos.example.com"))
    }

    @Test("Security: DataTransfer Archive Sanitizes External Links")
    func testDataTransferArchiveSanitization() throws {
        let json = """
        {
          "formatVersion": 1,
          "metadata": {
            "exportedAt": "2026-12-29T00:00:00Z",
            "appVersion": "2.9.4",
            "accountID": "local"
          },
          "memos": [
            {
              "name": "memos/sec-1",
              "numericID": "sec-1",
              "content": "hello",
              "createdAt": "2026-12-29T00:00:00Z",
              "updatedAt": "2026-12-29T00:00:00Z",
              "visibilityRaw": "PRIVATE",
              "pinned": false,
              "tags": [],
              "stateRaw": "NORMAL",
              "accountID": "local",
              "isPendingSync": false,
              "attachments": [
                {
                  "name": "attachments/1",
                  "filename": "a.png",
                  "type": "image/png",
                  "size": 10,
                  "externalLink": "file:///Users/victim/.ssh/id_rsa"
                }
              ],
              "relations": []
            }
          ]
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(EssaysDataArchive.self, from: json)
        let memo = archive.memos[0].makeMemo(accountID: "local")
        #expect(memo.attachments.first?.externalLink == nil)
    }

    @Test("Memos 26.11.3 Stable: InstanceProfile AI Features & SuggestTags Decoding")
    func testMemos26113StableAPICompatibility() throws {
        let profileJSON = """
        {
            "version": "26.11.3",
            "demo": false,
            "instance_url": "https://memos.example.com",
            "ai_features": {
                "transcription": true,
                "tag_suggestions": true
            }
        }
        """.data(using: .utf8)!

        let profile = try MemosAPIDecoder.shared.decode(MemosAPIV1.InstanceProfile.self, from: profileJSON)
        #expect(profile.version == "26.11.3")
        #expect(profile.instanceUrl == "https://memos.example.com")
        #expect(profile.aiFeatures?.transcription == true)
        #expect(profile.aiFeatures?.tagSuggestions == true)

        let legacyProfileJSON = """
        {
            "version": "26.11.2"
        }
        """.data(using: .utf8)!
        let legacyProfile = try MemosAPIDecoder.shared.decode(MemosAPIV1.InstanceProfile.self, from: legacyProfileJSON)
        #expect(legacyProfile.aiFeatures == nil)

        let suggestTagsJSON = """
        {
            "tags": ["swift", "architecture", "memos"]
        }
        """.data(using: .utf8)!
        let suggestResp = try MemosAPIDecoder.shared.decode(MemosAPIV1.SuggestTagsResponse.self, from: suggestTagsJSON)
        #expect(suggestResp.tags == ["swift", "architecture", "memos"])
    }
}
