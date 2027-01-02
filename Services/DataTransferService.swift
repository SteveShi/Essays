import Foundation

@MainActor
enum DataTransferService {
    static let archiveFileExtension = "json"
    static let maxArchiveBytes = 100 * 1024 * 1024

    enum DataTransferError: Error, LocalizedError {
        case archiveTooLarge

        var errorDescription: String? {
            switch self {
            case .archiveTooLarge:
                return String(localized: "Archive file exceeds the maximum allowed size (100 MB).", comment: "Error when imported archive exceeds size limit")
            }
        }
    }

    static func exportArchive(forAccountID accountID: String) throws -> Data {
        let memos = LocalDatabase.shared.fetchMemos(forAccountID: accountID)
        let archive = EssaysDataArchive(
            metadata: .init(
                exportedAt: Date(),
                appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                accountID: accountID
            ),
            memos: memos.map { EssaysDataArchive.MemoRecord(memo: $0) }
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }

    @discardableResult
    static func importArchive(
        from data: Data,
        intoAccountID accountID: String,
        replaceExisting: Bool
    ) throws -> Int {
        guard data.count <= maxArchiveBytes else {
            throw DataTransferError.archiveTooLarge
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(EssaysDataArchive.self, from: data)
        let memos = archive.memos.map { $0.makeMemo(accountID: accountID) }
        LocalDatabase.shared.importMemos(memos, forAccountID: accountID, replaceExisting: replaceExisting)
        WidgetSnapshotService.syncFromDatabase(accountID: accountID)
        return memos.count
    }

    struct MarkdownExportResult: Sendable {
        let directoryURL: URL
        let memoCount: Int
        let attachmentCount: Int
    }

    static func exportMarkdownBundle(
        forAccountID accountID: String,
        isLocalMode: Bool,
        into parentDirectoryURL: URL
    ) throws -> MarkdownExportResult {
        let allMemos = LocalDatabase.shared.fetchMemos(forAccountID: accountID)
        let fileManager = FileManager.default

        let bundleNameFormatter = DateFormatter()
        bundleNameFormatter.locale = Locale(identifier: "en_US_POSIX")
        bundleNameFormatter.dateFormat = "yyyyMMdd-HHmmss"
        let baseFolderName = "Essays-Markdown-\(bundleNameFormatter.string(from: Date()))"
        var bundleURL = parentDirectoryURL.appendingPathComponent(baseFolderName, isDirectory: true)
        var duplicateIndex = 2
        while fileManager.fileExists(atPath: bundleURL.path) {
            bundleURL = parentDirectoryURL.appendingPathComponent("\(baseFolderName)-\(duplicateIndex)", isDirectory: true)
            duplicateIndex += 1
        }
        try fileManager.createDirectory(at: bundleURL, withIntermediateDirectories: true)

        // Separate top-level memos from comment memos using both parentName and comment relations.
        var commentNames = Set<String>()
        var commentsByParent: [String: [Memo]] = [:]
        let memosByName = Dictionary(uniqueKeysWithValues: allMemos.map { ($0.name, $0) })

        for memo in allMemos {
            for relation in memo.relations where relation.type == .comment {
                commentNames.insert(relation.relatedMemo)
                if let commentMemo = memosByName[relation.relatedMemo] {
                    commentsByParent[relation.memo, default: []].append(commentMemo)
                }
            }
            if let parentName = memo.parentName, !parentName.isEmpty {
                commentNames.insert(memo.name)
                commentsByParent[parentName, default: []].append(memo)
            }
        }

        let topLevelMemos = allMemos
            .filter { !$0.isSystemCommentMemo && !commentNames.contains($0.name) }
            .sorted { $0.createdAt > $1.createdAt }

        let attachmentsDir = bundleURL.appendingPathComponent("attachments", isDirectory: true)
        var createdAttachmentsDir = false
        var exportedAttachments = 0
        var usedAttachmentNames = Set<String>()
        var usedFileNames = Set<String>()

        let fileDateFormatter = DateFormatter()
        fileDateFormatter.locale = Locale(identifier: "en_US_POSIX")
        fileDateFormatter.dateFormat = "yyyy-MM-dd_HHmmss"

        let indexDateFormatter = DateFormatter()
        indexDateFormatter.locale = Locale(identifier: "en_US_POSIX")
        indexDateFormatter.dateFormat = "yyyy-MM-dd HH:mm"

        var indexEntries: [String] = []

        for memo in topLevelMemos {
            var seenComments = Set<String>()
            let memoComments = (commentsByParent[memo.name] ?? [])
                .filter { seenComments.insert($0.name).inserted }
                .sorted { $0.createdAt < $1.createdAt }

            var attachmentLinks: [String] = []
            for attachment in memo.attachments {
                let resolvedRawData: Data? = {
                    if let hash = attachment.blobHash, !hash.isEmpty,
                       let blobData = VaultSessionManager.shared.readBlobData(sha256: hash) {
                        return blobData
                    }
                    if let base64 = attachment.content, !base64.isEmpty {
                        return decodeAttachmentBase64(base64)
                    }
                    return nil
                }()

                if let data = resolvedRawData {
                    if !createdAttachmentsDir {
                        try fileManager.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)
                        createdAttachmentsDir = true
                    }
                    let safeName = uniqueFilename(
                        preferred: sanitizeFilename(attachment.filename.isEmpty ? "attachment" : attachment.filename),
                        used: &usedAttachmentNames
                    )
                    let targetURL = attachmentsDir.appendingPathComponent(safeName)
                    try data.write(to: targetURL, options: .atomic)
                    exportedAttachments += 1
                    let relativePath = "attachments/\(safeName)"
                    if attachment.isImage {
                        attachmentLinks.append("![\(attachment.filename)](\(relativePath))")
                    } else {
                        attachmentLinks.append("[\(attachment.filename)](\(relativePath))")
                    }
                } else if let external = Attachment.sanitizedExternalLink(attachment.externalLink) {
                    if attachment.isImage {
                        attachmentLinks.append("![\(attachment.filename)](\(external))")
                    } else {
                        attachmentLinks.append("[\(attachment.filename)](\(external))")
                    }
                }
            }

            let markdown = renderMarkdown(
                for: memo,
                comments: memoComments,
                attachmentLinks: attachmentLinks,
                includeVisibility: !isLocalMode
            )

            let shortID = sanitizeFilename(String(memo.name.split(separator: "/").last ?? Substring(memo.name)))
            let suffix = shortID.isEmpty ? UUID().uuidString.prefix(8) : shortID.prefix(12)
            let baseFilename = "\(fileDateFormatter.string(from: memo.createdAt))_\(suffix).md"
            let finalFilename = uniqueFilename(preferred: baseFilename, used: &usedFileNames)
            let memoFileURL = bundleURL.appendingPathComponent(finalFilename)
            try markdown.write(to: memoFileURL, atomically: true, encoding: .utf8)

            let firstLine = memo.content
                .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: true)
                .first
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? "(Empty)"
            let summary = firstLine.count > 80 ? String(firstLine.prefix(80)) + "…" : firstLine
            let tagPart = memo.tags.isEmpty ? "" : " " + memo.tags.map { "`#\($0)`" }.joined(separator: " ")
            indexEntries.append("- **\(indexDateFormatter.string(from: memo.createdAt))** — [\(summary)](./\(finalFilename))\(tagPart)")
        }

        let indexContent = """
        # Essays Markdown Export

        - Exported: \(ISO8601DateFormatter().string(from: Date()))
        - Memos: \(topLevelMemos.count)
        - Attachments: \(exportedAttachments)

        ---

        \(indexEntries.joined(separator: "\n"))
        """
        try indexContent.write(
            to: bundleURL.appendingPathComponent("INDEX.md"),
            atomically: true,
            encoding: .utf8
        )

        return MarkdownExportResult(
            directoryURL: bundleURL,
            memoCount: topLevelMemos.count,
            attachmentCount: exportedAttachments
        )
    }

    static func renderMarkdown(
        for memo: Memo,
        comments: [Memo] = [],
        attachmentLinks: [String] = [],
        includeVisibility: Bool = true
    ) -> String {
        let iso = ISO8601DateFormatter()
        var frontmatter: [String] = [
            "---",
            "created: \(iso.string(from: memo.createdAt))",
            "updated: \(iso.string(from: memo.updatedAt))",
            "pinned: \(memo.pinned)",
            "archived: \(memo.state == .archived)"
        ]
        if includeVisibility {
            frontmatter.append("visibility: \(memo.visibility.rawValue)")
        }
        if !memo.tags.isEmpty {
            let escapedTags = memo.tags.map { "\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ", ")
            frontmatter.append("tags: [\(escapedTags)]")
        }
        if let location = memo.location {
            let label = location.placeholder?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !label.isEmpty {
                frontmatter.append("location: \"\(label.replacingOccurrences(of: "\"", with: "\\\""))\"")
            }
            frontmatter.append("coordinates: [\(location.latitude), \(location.longitude)]")
        }
        frontmatter.append("---")

        var sections: [String] = [
            frontmatter.joined(separator: "\n"),
            memo.content
        ]

        if !attachmentLinks.isEmpty {
            sections.append("## Attachments\n\n" + attachmentLinks.joined(separator: "\n\n"))
        }

        if !comments.isEmpty {
            let commentBlocks = comments.map { comment in
                "### \(iso.string(from: comment.createdAt))\n\n\(comment.content)"
            }
            sections.append("## Comments\n\n" + commentBlocks.joined(separator: "\n\n"))
        }

        return sections.joined(separator: "\n\n") + "\n"
    }

    private static func decodeAttachmentBase64(_ raw: String) -> Data? {
        if let commaIndex = raw.firstIndex(of: ","), raw[..<commaIndex].contains("base64") {
            let payload = String(raw[raw.index(after: commaIndex)...])
            return Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
        }
        return Data(base64Encoded: raw, options: .ignoreUnknownCharacters)
    }

    private static func sanitizeFilename(_ raw: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = raw.components(separatedBy: invalid).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "item" : cleaned
    }

    private static func uniqueFilename(preferred: String, used: inout Set<String>) -> String {
        if used.insert(preferred.lowercased()).inserted {
            return preferred
        }
        let ns = preferred as NSString
        let ext = ns.pathExtension
        let stem = ns.deletingPathExtension
        var index = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem)-\(index)" : "\(stem)-\(index).\(ext)"
            if used.insert(candidate.lowercased()).inserted {
                return candidate
            }
            index += 1
        }
    }
}

struct EssaysDataArchive: Codable {
    let formatVersion: Int
    let metadata: Metadata
    let memos: [MemoRecord]

    init(formatVersion: Int = 1, metadata: Metadata, memos: [MemoRecord]) {
        self.formatVersion = formatVersion
        self.metadata = metadata
        self.memos = memos
    }

    struct Metadata: Codable {
        let exportedAt: Date
        let appVersion: String?
        let accountID: String
    }

    struct MemoRecord: Codable {
        let name: String
        let numericID: String
        let content: String
        let createdAt: Date
        let updatedAt: Date
        let visibilityRaw: String
        let pinned: Bool
        let tags: [String]
        let stateRaw: String
        let accountID: String?
        let isPendingSync: Bool
        let spaceName: String?
        let parentName: String?
        let remoteCommentCount: Int?
        let attachments: [AttachmentRecord]
        let location: LocationRecord?
        let relations: [RelationRecord]

        @MainActor
        init(memo: Memo) {
            self.name = memo.name
            self.numericID = memo.numericID
            self.content = memo.content
            self.createdAt = memo.createdAt
            self.updatedAt = memo.updatedAt
            self.visibilityRaw = memo.visibilityRaw
            self.pinned = memo.pinned
            self.tags = memo.tags
            self.stateRaw = memo.stateRaw
            self.accountID = memo.accountID
            self.isPendingSync = memo.isPendingSync
            self.spaceName = memo.spaceName
            self.parentName = memo.parentName
            self.remoteCommentCount = memo.remoteCommentCount
            self.attachments = memo.attachments.map { AttachmentRecord(attachment: $0) }
            self.location = memo.location.map { LocationRecord(location: $0) }
            self.relations = memo.relations.map { RelationRecord(relation: $0) }
        }

        func makeMemo(accountID: String) -> Memo {
            let memo = Memo(
                name: name,
                numericID: numericID,
                content: content,
                createdAt: createdAt,
                updatedAt: updatedAt,
                visibility: MemoVisibility(rawValue: visibilityRaw) ?? .private,
                pinned: pinned,
                state: MemoState(rawValue: stateRaw) ?? .normal,
                tags: tags,
                attachments: [],
                location: nil,
                relations: [],
                accountID: accountID,
                isPendingSync: false,
                spaceName: spaceName,
                parentName: parentName,
                remoteCommentCount: remoteCommentCount ?? 0
            )

            memo.attachments = attachments.map { $0.makeAttachment(parentMemo: memo) }
            memo.location = location?.makeLocation(parentMemo: memo)
            memo.relations = relations.map { $0.makeRelation(parentMemo: memo) }
            return memo
        }
    }

    struct AttachmentRecord: Codable {
        let name: String
        let filename: String
        let type: String
        let size: Int64
        let content: String?
        let externalLink: String?
        let createTime: Date?
        let memoName: String?

        @MainActor
        init(attachment: Attachment) {
            self.name = attachment.name
            self.filename = attachment.filename
            self.type = attachment.type
            self.size = attachment.size
            if let existingContent = attachment.content, !existingContent.isEmpty {
                self.content = existingContent
            } else if let blobHash = attachment.blobHash, !blobHash.isEmpty,
                      let raw = VaultSessionManager.shared.readBlobData(sha256: blobHash) {
                self.content = raw.base64EncodedString()
            } else {
                self.content = nil
            }
            self.externalLink = attachment.externalLink
            self.createTime = attachment.createTime
            self.memoName = attachment.memoName
        }

        func makeAttachment(parentMemo: Memo) -> Attachment {
            Attachment(
                name: name,
                filename: filename,
                type: type,
                size: size,
                content: content,
                externalLink: Attachment.sanitizedExternalLink(externalLink),
                createTime: createTime,
                memoName: memoName ?? parentMemo.name,
                parentMemo: parentMemo
            )
        }
    }

    struct LocationRecord: Codable {
        let placeholder: String?
        let latitude: Double
        let longitude: Double

        init(location: Location) {
            self.placeholder = location.placeholder
            self.latitude = location.latitude
            self.longitude = location.longitude
        }

        func makeLocation(parentMemo: Memo) -> Location {
            Location(
                placeholder: placeholder,
                latitude: latitude,
                longitude: longitude,
                parentMemo: parentMemo
            )
        }
    }

    struct RelationRecord: Codable {
        let memo: String
        let relatedMemo: String
        let typeRaw: String

        init(relation: Relation) {
            self.memo = relation.memo
            self.relatedMemo = relation.relatedMemo
            self.typeRaw = relation.typeRaw
        }

        func makeRelation(parentMemo: Memo) -> Relation {
            Relation(
                memo: memo,
                relatedMemo: relatedMemo,
                type: Relation.RelationType(rawValue: typeRaw) ?? .unspecified,
                parentMemo: parentMemo
            )
        }
    }
}
