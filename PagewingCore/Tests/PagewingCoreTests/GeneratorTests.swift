import XCTest
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import PagewingCore

final class GeneratorTests: XCTestCase {
    let childID = UUID()
    var request: StoryRequest {
        StoryRequest(childName: "Ava", childID: childID, age: 7, level: 5, interests: ["dinosaurs", "baking"], topic: "a museum trip", genre: .fiction)
    }

    func testPromptCarriesRulesAndLevel() {
        XCTAssertTrue(StoryPrompt.system.contains("pork"))
        XCTAssertTrue(StoryPrompt.system.contains("Kid-safe"))
        let user = StoryPrompt.user(for: request)
        XCTAssertTrue(user.contains("Ava"))
        XCTAssertTrue(user.contains("dinosaurs"))
        XCTAssertTrue(user.contains("level 5"))
        XCTAssertTrue(user.contains("a museum trip"))
        var anon = request
        anon.childName = nil
        XCTAssertFalse(StoryPrompt.user(for: anon).contains("Ava"))
    }

    static let good = """
    Here you go:
    ```json
    {"title": "Ava and the Dinosaur Cake", "summary": "Ava bakes.", "emoji": "🦕",
     "pages": ["Ava loved dinosaurs.", "She baked a cake shaped like one."],
     "questions": [{"prompt": "What did Ava bake?", "choices": ["A cake", "Bread", "Soup"], "answer": 0},
                   {"prompt": "What does Ava love?", "choices": ["Cars", "Dinosaurs", "Boats"], "answer": 1}]}
    ```
    """

    func testParsesFencedJSON() throws {
        let s = try StoryResponseParser.story(from: Self.good, request: request)
        XCTAssertEqual(s.title, "Ava and the Dinosaur Cake")
        XCTAssertEqual(s.pages.count, 2)
        XCTAssertEqual(s.questions.count, 2)
        XCTAssertEqual(s.childID, childID)
        XCTAssertEqual(s.approved, false, "AI stories wait for a parent")
        XCTAssertEqual(s.names, ["Ava"])
        XCTAssertEqual(s.level, 5)
    }

    func testRejectsPork() {
        let bad = Self.good.replacingOccurrences(of: "baked a cake", with: "cooked bacon")
        XCTAssertThrowsError(try StoryResponseParser.story(from: bad, request: request)) { e in
            guard case StoryGenerationError.rejected = e else { return XCTFail("\(e)") }
        }
    }

    func testRejectsGarbage() {
        XCTAssertThrowsError(try StoryResponseParser.story(from: "Sorry, I can't.", request: request))
        XCTAssertThrowsError(try StoryResponseParser.story(from: "{\"title\": \"x\"}", request: request))
    }

    func testGeneratorSendsOpenAIRequest() async throws {
        let reply = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": Self.good]]]])
        let seen = Box()
        let gen = OpenAICompatibleGenerator(baseURL: "https://example.com/v1/", model: "test-model", apiKey: "sk-test") { req in
            seen.request = req
            return (reply, 200)
        }
        let story = try await gen.generate(request)
        XCTAssertEqual(story.title, "Ava and the Dinosaur Cake")
        XCTAssertEqual(seen.request?.url?.absoluteString, "https://example.com/v1/chat/completions")
        XCTAssertEqual(seen.request?.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")
        let body = try JSONSerialization.jsonObject(with: seen.request?.httpBody ?? Data()) as? [String: Any]
        XCTAssertEqual(body?["model"] as? String, "test-model")
    }

    func testFallsBackWithoutJSONMode() async throws {
        let reply = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": Self.good]]]])
        let calls = Box()
        let gen = OpenAICompatibleGenerator(baseURL: "https://example.com/v1", model: "m", apiKey: "k") { req in
            calls.count += 1
            let body = try JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any]
            if body?["response_format"] != nil { return (Data("unsupported".utf8), 400) }
            return (reply, 200)
        }
        _ = try await gen.generate(request)
        XCTAssertEqual(calls.count, 2)
    }

    func testNeedsKey() async {
        let gen = OpenAICompatibleGenerator(baseURL: "https://api.openai.com/v1", model: "m", apiKey: " ") { _ in (Data(), 200) }
        do {
            _ = try await gen.generate(request)
            XCTFail("should need a key")
        } catch {
            XCTAssertEqual(error as? StoryGenerationError, .notConfigured)
        }
    }

    func testRetriesAfterUnsafeStory() async throws {
        let bad = Self.good.replacingOccurrences(of: "baked a cake", with: "ate ham")
        let calls = Box()
        let gen = OpenAICompatibleGenerator(baseURL: "https://example.com/v1", model: "m", apiKey: "k", attempts: 2) { _ in
            calls.count += 1
            let content = calls.count == 1 ? bad : Self.good
            return (try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": content]]]]), 200)
        }
        let s = try await gen.generate(request)
        XCTAssertEqual(calls.count, 2)
        XCTAssertTrue(ContentFilter.isAcceptable(s))
    }
}

final class Box: @unchecked Sendable {
    var request: URLRequest?
    var count = 0
}
