import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What a parent asks for when they write a personalised story.
public struct StoryRequest: Sendable, Hashable {
    /// The child's first name, or nil to keep it out of the prompt ("the reader" instead).
    public var childName: String?
    public var childID: UUID
    public var age: Int
    public var level: Int
    public var interests: [String]
    /// Optional idea from the parent: "a trip to the aquarium", "how volcanoes work".
    public var topic: String
    public var genre: Genre

    public init(childName: String?, childID: UUID, age: Int, level: Int, interests: [String], topic: String, genre: Genre) {
        self.childName = childName
        self.childID = childID
        self.age = age
        self.level = level
        self.interests = interests
        self.topic = topic
        self.genre = genre
    }
}

public enum StoryGenerationError: Error, LocalizedError, Equatable {
    case notConfigured
    case badURL
    case http(Int, String)
    case emptyResponse
    case unreadable(String)
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured: "Add an API key in Story Studio settings first."
        case .badURL: "The server address isn't a valid URL."
        case .http(let code, let body): "The server answered \(code). \(body.prefix(200))"
        case .emptyResponse: "The server sent back an empty answer."
        case .unreadable(let why): "The story came back in a form Pagewing couldn't read (\(why))."
        case .rejected(let why): "The story didn't pass Pagewing's safety check (\(why)). Try again or change the idea."
        }
    }
}

/// Anything that can write a story. The app works fully without one.
public protocol StoryGenerator: Sendable {
    func generate(_ request: StoryRequest) async throws -> Story
}

public enum StoryPrompt {
    public static let system = """
    You write short original read-aloud stories and articles for a children's reading app. A child reads \
    your text out loud, so it must be easy to say and fun to read.

    Rules you must always follow:
    - Kid-safe only: no violence, weapons, injuries, death, scary or horror themes, romance or kissing, \
    bullying, insults, crude humour, alcohol, drugs, smoking, gambling, brands or real living people.
    - Never mention pork or pig-derived food in any form: no pork, ham, bacon, sausage, pepperoni, salami, \
    hot dogs, lard, gelatin, marshmallows or gummy sweets. Leave pigs out of the story entirely. Food that \
    appears should be things like fruit, vegetables, rice, bread, pasta, eggs, cheese, chicken, fish, beef or lamb.
    - Positive, kind and encouraging. Problems are small and solved by curiosity, teamwork or kindness.
    - No questions to the reader inside the story, no instructions to go anywhere or contact anyone.
    - Write numbers as words. Use plain punctuation. No emoji inside the text.
    - Facts in nonfiction must be accurate and well known.

    Reply with only a JSON object, no other text:
    {"title": string, "summary": one sentence, "emoji": one emoji for the cover, \
    "pages": [string, ...], "questions": [{"prompt": string, "choices": [string, string, string], "answer": index of the right choice}]}
    Questions check understanding of the text. Exactly one choice is right, and the right answer's position varies.
    """

    public static func user(for r: StoryRequest) -> String {
        let level = Level.number(r.level)
        let who = r.childName.map { "The main character is a child named \($0), age \(r.age)." }
            ?? "The main character is a child (call them \"our reader\"), age \(r.age)."
        let interests = r.interests.isEmpty ? "" : "They love: \(r.interests.joined(separator: ", ")). Work one or two of these in."
        let topic = r.topic.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind: String
        switch r.genre {
        case .fiction: kind = "an original story"
        case .nonfiction: kind = "a true, factual article written in a friendly voice (the child can appear as an explorer or guide)"
        case .poem: kind = "a rhyming poem told in short verses"
        }
        return """
        Write \(kind) for reading level \(level.number) of 12 (\(level.name), \(level.ageLabel)).
        \(who) \(interests)
        \(topic.isEmpty ? "" : "Idea from the parent: \(topic)")
        Length: \(level.pageCount.lowerBound) to \(level.pageCount.upperBound) pages, each page \(level.wordsPerPage.lowerBound) to \(level.wordsPerPage.upperBound) words.
        Vocabulary and style: \(level.guidance)
        Write \(level.questionCount) multiple-choice questions with three choices each.
        """
    }
}

public enum StoryResponseParser {
    struct Payload: Decodable {
        var title: String
        var summary: String?
        var emoji: String?
        var pages: [String]
        var questions: [Question]
    }

    static let palette = ["#F28C6B", "#F6B73C", "#7BC47F", "#5B8DEF", "#B57EDC", "#4CC3C7", "#F06C9B", "#8D9DF5"]

    /// Pulls the JSON object out of a model reply (code fences and chatter are tolerated),
    /// checks it, and returns a story waiting for a parent's approval.
    public static func story(from content: String, request: StoryRequest, now: Date = Date()) throws -> Story {
        guard let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), start < end else {
            throw StoryGenerationError.unreadable("no JSON object")
        }
        let json = Data(content[start...end].utf8)
        let p: Payload
        do {
            p = try JSONDecoder().decode(Payload.self, from: json)
        } catch {
            throw StoryGenerationError.unreadable("missing fields")
        }
        let pages = p.pages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard (2...10).contains(pages.count) else { throw StoryGenerationError.unreadable("\(pages.count) pages") }
        let questions = p.questions.filter(\.isValid)
        guard questions.count >= 2 else { throw StoryGenerationError.unreadable("not enough usable questions") }
        let title = p.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw StoryGenerationError.unreadable("no title") }
        let emoji = p.emoji.flatMap { $0.first.map(String.init) } ?? "✨"
        let colorIndex = abs(title.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % palette.count
        let story = Story(
            id: "ai-" + UUID().uuidString.lowercased(), title: title, level: request.level, genre: request.genre,
            emoji: emoji, color: palette[colorIndex], summary: p.summary ?? "", pages: pages, questions: questions,
            tags: ["personalised"], names: request.childName.map { [$0] } ?? [], childID: request.childID,
            approved: false, createdAt: now)
        let findings = ContentFilter.findings(in: story)
        if !findings.isEmpty {
            throw StoryGenerationError.rejected(findings.map(\.word).joined(separator: ", "))
        }
        return story
    }
}

/// Talks to any OpenAI-compatible chat completions API (OpenAI, OpenRouter, a local Ollama or LM Studio).
/// Only the prompt is sent: first name (if the parent allows), age, level, interests and the idea.
/// The child's voice and reading history never leave the device.
public struct OpenAICompatibleGenerator: StoryGenerator {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    public var baseURL: String
    public var model: String
    public var apiKey: String
    public var attempts: Int
    let transport: Transport

    public init(baseURL: String, model: String, apiKey: String, attempts: Int = 2, transport: Transport? = nil) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.attempts = attempts
        self.transport = transport ?? { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    public func generate(_ request: StoryRequest) async throws -> Story {
        guard !apiKey.trimmingCharacters(in: .whitespaces).isEmpty || isLocal else { throw StoryGenerationError.notConfigured }
        var lastError: Error = StoryGenerationError.emptyResponse
        var useJSONMode = true
        for _ in 0..<max(1, attempts) {
            do {
                let content = try await complete(request, jsonMode: useJSONMode)
                return try StoryResponseParser.story(from: content, request: request)
            } catch StoryGenerationError.http(400, let body) where useJSONMode {
                // Some servers don't support response_format; ask again without it.
                useJSONMode = false
                lastError = StoryGenerationError.http(400, body)
            } catch let e as StoryGenerationError {
                lastError = e
                if case .http = e { throw e }
                if case .notConfigured = e { throw e }
                if case .badURL = e { throw e }
            }
        }
        throw lastError
    }

    var isLocal: Bool {
        guard let host = URL(string: baseURL)?.host else { return false }
        return host == "localhost" || host == "127.0.0.1" || host.hasSuffix(".local")
    }

    func makeRequest(_ request: StoryRequest, jsonMode: Bool) throws -> URLRequest {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + "/chat/completions"), url.scheme == "https" || url.scheme == "http" else {
            throw StoryGenerationError.badURL
        }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.timeoutInterval = 120
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty { r.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        var body: [String: Any] = [
            "model": model,
            "temperature": 0.8,
            "messages": [
                ["role": "system", "content": StoryPrompt.system],
                ["role": "user", "content": StoryPrompt.user(for: request)]
            ]
        ]
        if jsonMode { body["response_format"] = ["type": "json_object"] }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }

    func complete(_ request: StoryRequest, jsonMode: Bool) async throws -> String {
        let (data, status) = try await transport(try makeRequest(request, jsonMode: jsonMode))
        guard (200..<300).contains(status) else {
            throw StoryGenerationError.http(status, String(decoding: data, as: UTF8.self))
        }
        struct Reply: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable { var content: String? }
                var message: Message
            }
            var choices: [Choice]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              let content = reply.choices.first?.message.content, !content.isEmpty else {
            throw StoryGenerationError.emptyResponse
        }
        return content
    }
}
