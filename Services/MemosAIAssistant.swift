import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

#if canImport(FoundationModels)
@available(macOS 26.0, iOS 26.0, *)
actor MemosAIAssistant {
    static let shared = MemosAIAssistant()

    private init() {}

    func availabilityState() -> AIAssistantAvailabilityState {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .appleIntelligenceNotEnabled:
                return .appleIntelligenceNotEnabled
            case .modelNotReady:
                return .modelNotReady
            case .deviceNotEligible:
                return .deviceNotEligible
            @unknown default:
                return .unavailable
            }
        @unknown default:
            return .unavailable
        }
    }

    func initialize() async {
        _ = availabilityState()
    }

    func generateTags(for content: String) async throws -> [String] {
        let session = try makeSession()

        let prompt = """
        Generate 3-5 relevant tags for the following memo content.
        Return only the tags as a comma-separated list, without the # symbol or numbering.
        IMPORTANT: Respond in the same language as the content.

        Content:
        \(content)
        """

        let response = try await session.respond(to: prompt)
        let separators = CharacterSet(charactersIn: ",，\n")
        var seen = Set<String>()
        var results: [String] = []

        for raw in response.content.components(separatedBy: separators) {
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "#•-* "))
                .replacingOccurrences(of: " ", with: "-")
            guard !cleaned.isEmpty else { continue }
            let key = cleaned.lowercased()
            if seen.insert(key).inserted {
                results.append(cleaned)
            }
            if results.count >= 5 { break }
        }

        return results
    }

    func summarize(_ content: String) async throws -> String {
        let session = try makeSession()

        let prompt = """
        Summarize the following memo in 1-2 concise sentences.
        IMPORTANT: Respond in the same language as the content.

        \(content)
        """

        let response = try await session.respond(to: prompt)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func improve(_ content: String) async throws -> String {
        let session = try makeSession()

        let prompt = """
        Improve the following memo for clarity, flow, and readability.
        Keep the original meaning, Markdown formatting, and style. Return only the improved text.
        IMPORTANT: Respond in the same language as the original content.

        Original:
        \(content)
        """

        let response = try await session.respond(to: prompt)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func expand(_ content: String) async throws -> String {
        let session = try makeSession()

        let prompt = """
        Expand on the following memo idea with helpful details and concrete examples.
        Keep the same tone and style. Return only the expanded text.
        IMPORTANT: Respond in the same language as the original content.

        Original:
        \(content)
        """

        let response = try await session.respond(to: prompt)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func generateRelatedIdeas(for content: String) async throws -> [String] {
        let session = try makeSession()

        let prompt = """
        Based on the following memo, suggest 3 related ideas or follow-up topics worth exploring.
        Return each idea on a new line without extra preamble.
        IMPORTANT: Respond in the same language as the memo.

        Memo:
        \(content)
        """

        let response = try await session.respond(to: prompt)
        let ideas = response.content
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return Array(ideas.prefix(3))
    }

    func answerQuestion(_ question: String, context: [String]) async throws -> String {
        let session = try makeSession()
        let contextText = context.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")

        let prompt = """
        Based on the following memos, answer the question concisely.
        If the answer cannot be found in the memos, state that clearly.

        Memos:
        \(contextText)

        Question: \(question)
        """

        let response = try await session.respond(to: prompt)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func translate(_ content: String, to language: String) async throws -> String {
        let session = try makeSession()
        let languageName = Self.languageDisplayName(for: language)

        let prompt: String
        if language == "auto" {
            prompt = """
            Translate the following text to a different language.
            If the text is in Chinese, translate it to English.
            If the text is in English, translate it to Simplified Chinese.
            For other languages, translate to English.
            Return only the translated text without any explanation.

            Text:
            \(content)
            """
        } else {
            prompt = """
            Translate the following text to \(languageName).
            Return only the translated text without any explanation.

            Text:
            \(content)
            """
        }

        let response = try await session.respond(to: prompt)
        return response.content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func languageDisplayName(for code: String) -> String {
        switch code {
        case "en": return "English"
        case "zh-Hans": return "Simplified Chinese"
        case "zh-Hant": return "Traditional Chinese"
        case "ja": return "Japanese"
        case "es": return "Spanish"
        case "fr": return "French"
        default: return "English"
        }
    }

    /// Use a fresh session per request to prevent cross-memo contamination and context window exhaustion.
    private func makeSession() throws -> LanguageModelSession {
        let state = availabilityState()
        guard state.isAvailable else {
            throw AIError.unavailable(state.localizedDescription)
        }
        return LanguageModelSession(instructions: Self.instructions)
    }

    private static let instructions = """
    You are a focused on-device writing assistant for Essays, a native note-taking app.
    Always detect the language of the user's memo and respond in the SAME language (unless translating).
    Keep outputs concise, accurate, and directly usable in a personal notebook.
    """
}
#else
actor MemosAIAssistant {
    static let shared = MemosAIAssistant()
    private init() {}

    func availabilityState() -> AIAssistantAvailabilityState { .unsupportedOS }
    func initialize() async {}
    func generateTags(for content: String) async throws -> [String] {
        throw AIError.unavailable(AIAssistantAvailabilityState.unsupportedOS.localizedDescription)
    }
    func summarize(_ content: String) async throws -> String {
        throw AIError.unavailable(AIAssistantAvailabilityState.unsupportedOS.localizedDescription)
    }
    func improve(_ content: String) async throws -> String {
        throw AIError.unavailable(AIAssistantAvailabilityState.unsupportedOS.localizedDescription)
    }
    func expand(_ content: String) async throws -> String {
        throw AIError.unavailable(AIAssistantAvailabilityState.unsupportedOS.localizedDescription)
    }
    func generateRelatedIdeas(for content: String) async throws -> [String] {
        throw AIError.unavailable(AIAssistantAvailabilityState.unsupportedOS.localizedDescription)
    }
    func answerQuestion(_ question: String, context: [String]) async throws -> String {
        throw AIError.unavailable(AIAssistantAvailabilityState.unsupportedOS.localizedDescription)
    }
    func translate(_ content: String, to language: String) async throws -> String {
        throw AIError.unavailable(AIAssistantAvailabilityState.unsupportedOS.localizedDescription)
    }
}
#endif

enum AIError: Error, LocalizedError, Sendable {
    case notInitialized
    case generationFailed(String)
    case unavailable(String)

    var errorDescription: String? {
        switch self {
        case .notInitialized:
            return String(localized: "AI assistant not initialized", comment: "Error when AI assistant is not initialized")
        case .generationFailed(let message):
            return String(format: String(localized: "AI generation failed: %@", comment: "Error format when AI generation fails"), message)
        case .unavailable(let message):
            return message
        }
    }
}

enum AIAssistantAvailabilityState: Equatable, Sendable {
    case checking
    case available
    case appleIntelligenceNotEnabled
    case modelNotReady
    case deviceNotEligible
    case unsupportedOS
    case unavailable

    /// Standard Apple Intelligence SF Symbol name.
    static let standardIconName = "apple.intelligence"

    var isAvailable: Bool {
        self == .available
    }

    var localizedTitle: String {
        switch self {
        case .checking:
            return String(localized: "Checking AI availability...", comment: "AI availability status")
        case .available:
            return String(localized: "AI Ready", comment: "AI ready status")
        case .appleIntelligenceNotEnabled:
            return String(localized: "Apple Intelligence Disabled", comment: "AI availability status")
        case .modelNotReady:
            return String(localized: "Apple Intelligence Preparing", comment: "AI availability status")
        case .deviceNotEligible:
            return String(localized: "Apple Intelligence Unavailable", comment: "AI availability status")
        case .unsupportedOS:
            return String(localized: "Unsupported OS Version", comment: "AI availability status")
        case .unavailable:
            return String(localized: "Apple Intelligence Unavailable", comment: "AI availability status")
        }
    }

    var localizedDescription: String {
        switch self {
        case .checking:
            return String(localized: "Checking whether Apple Intelligence is available.", comment: "AI availability description")
        case .available:
            return String(localized: "Apple Intelligence is available.", comment: "AI availability description")
        case .appleIntelligenceNotEnabled:
            return String(localized: "Enable Apple Intelligence in System Settings > Apple Intelligence & Siri.", comment: "AI availability description")
        case .modelNotReady:
            return String(localized: "On-device Apple Intelligence model is downloading or preparing.", comment: "AI availability description")
        case .deviceNotEligible:
            return String(localized: "Apple Intelligence is not available for third-party apps on this device or region.", comment: "AI availability description for ineligible device or region")
        case .unsupportedOS:
            return String(localized: "AI Assistant requires macOS 26.0+ or iOS 26.0+.", comment: "AI availability description for unsupported OS")
        case .unavailable:
            return String(localized: "Apple Intelligence is not available for third-party apps on this device or region.", comment: "AI availability description")
        }
    }

    /// Synchronous availability probe for immediate UI gating without flicker.
    static var currentSync: AIAssistantAvailabilityState {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .appleIntelligenceNotEnabled:
                    return .appleIntelligenceNotEnabled
                case .modelNotReady:
                    return .modelNotReady
                case .deviceNotEligible:
                    return .deviceNotEligible
                @unknown default:
                    return .unavailable
                }
            @unknown default:
                return .unavailable
            }
        }
        return .unsupportedOS
        #else
        return .unsupportedOS
        #endif
    }

    @MainActor
    static func current() async -> AIAssistantAvailabilityState {
        currentSync
    }
}
