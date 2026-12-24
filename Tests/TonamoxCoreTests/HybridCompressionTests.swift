import XCTest
@testable import TonamoxCore

final class HybridCompressionTests: XCTestCase {

    // MARK: - PII redaction

    func testRedactsSecrets() {
        let r = PIIRedactor().redact("Mail me at john.doe@example.com with key sk-ABCDEFGHIJKLMNOP1234.")
        XCTAssertTrue(r.redacted.contains("[REDACTED_EMAIL]"))
        XCTAssertTrue(r.redacted.contains("[REDACTED_KEY]"))
        XCTAssertFalse(r.redacted.contains("john.doe@example.com"))
        XCTAssertEqual(r.count, 2)
    }

    func testLeavesCodeAlone() {
        // High-precision patterns must not mangle source code (the security domain sends code).
        let code = "func add(a: Int, b: Int) -> Int { return a + b }  // id 12345, ratio 3.14"
        let r = PIIRedactor().redact(code)
        XCTAssertEqual(r.redacted, code)
        XCTAssertEqual(r.count, 0)
    }

    // MARK: - Pluggable scorer

    func testCompressorUsesInjectedScorer() {
        struct KeepScorer: SelfInfoScorer {
            func scores(for sentences: [String], question: String) -> [Double] {
                sentences.map { $0.contains("keep") ? 100 : 0 }
            }
        }
        let compressor = ContextCompressor(scorer: KeepScorer())
        let ctx = "drop this one. keep this important sentence. drop that too."
        let result = compressor.compress(context: ctx, question: "x", budgetTokens: 8)
        XCTAssertLessThan(result.compressedTokens, result.originalTokens)
        XCTAssertTrue(result.keptText.contains("keep"))
        XCTAssertFalse(result.keptText.contains("drop that"))
    }

    func testHeuristicScorerRanksRelevantHigher() {
        let scores = HeuristicScorer().scores(
            for: ["bananas are yellow fruit", "the capital of france is paris"],
            question: "what is the capital of france")
        XCTAssertGreaterThan(scores[1], scores[0])
    }

    // MARK: - Korean and Chinese

    func testTheChineseSentenceAboutTheQuestionIsKeptWithItsPeriod() {
        let context = "网络连接正常，延迟很低。今天的天气很好，适合散步！我们下周去北京开会。午饭吃了米饭和鱼。"
        let result = ContextCompressor().compress(context: context, question: "网络为什么很慢？", budgetTokens: 12)
        XCTAssertEqual(result.keptText, "网络连接正常，延迟很低。")
        XCTAssertLessThanOrEqual(result.compressedTokens, 12)
    }

    func testKeptChineseSentencesAreJoinedWithNothingBetweenThem() {
        let context = "网络断开了！天气很好。服务器的网络正常吗？Restart the server now. 完成"
        let result = ContextCompressor().compress(context: context, question: "网络 server", budgetTokens: 19)
        XCTAssertEqual(result.keptText, "网络断开了！服务器的网络正常吗？Restart the server now. 完成")
    }

    func testTheKoreanSentenceAboutTheQuestionIsKeptDespiteItsParticle() {
        let context = "네트워크가 자주 끊어집니다. 오늘은 날씨가 아주 좋습니다. 점심으로 김밥을 먹었습니다. 내일은 회의가 있습니다."
        for question in ["네트워크 문제는 왜 생깁니까?", "네트워크는 정상입니까?", "왜 네트워크에 연결되지 않습니까?"] {
            for text in [context, context.decomposedStringWithCanonicalMapping] {
                let result = ContextCompressor().compress(context: text, question: question, budgetTokens: 14)
                XCTAssertEqual(result.keptText, "네트워크가 자주 끊어집니다", question)
            }
        }
    }

    func testSentencesKeepOnlyFullWidthTerminators() {
        XCTAssertEqual(ContextCompressor.sentences("你好。真的吗？！\n。好！ Fine. OK? "), ["你好。", "真的吗？！", "好！", "Fine", "OK"])
        XCTAssertEqual(ContextCompressor.sentences("One. Two! Three?\nFour\r\nfive"), ["One", "Two", "Three", "Four\r\nfive"])
    }

    func testKeywordsOfKoreanAndChineseAreTheirFirstOrEveryPair() {
        XCTAssertEqual(ContextCompressor.keywords("网络连接，好"), ["网络", "络连", "连接"])
        XCTAssertEqual(ContextCompressor.keywords("네트워크가 연결을 확인합니다"), ["네트", "연결", "확인"])
        XCTAssertEqual(ContextCompressor.keywords("docker컨테이너와 git저장소"), ["docker", "컨테", "저장"])
        XCTAssertEqual(ContextCompressor.keywords("The Capital of España, 2026 foo"), ["capital", "españa", "2026"])
        XCTAssertEqual(ContextCompressor.keywords("ネットワークの問題"), ["ネットワークの", "問題"])
    }

    func testPoliteKoreanEndingsAreNotKeywords() {
        for word in ["합니다", "있습니다", "있습니까", "않습니다", "없습니까", "입니까", "됩니다"] {
            XCTAssertEqual(ContextCompressor.keywords(word), [], word)
        }
        XCTAssertEqual(ContextCompressor.keywords("응답했습니다 서버입니다 습니다"), ["응답", "서버"])
    }

    // MARK: - Response cache

    @MainActor
    func testResponseCacheHitAndMiss() {
        let cache = ResponseCache(capacity: 4)
        XCTAssertNil(cache.lookup(provider: "p", model: "m", prompt: "hi"))
        cache.insert("hello", provider: "p", model: "m", prompt: "hi")
        XCTAssertEqual(cache.lookup(provider: "p", model: "m", prompt: "hi"), "hello")
        XCTAssertNil(cache.lookup(provider: "p", model: "m", prompt: "other"))
        XCTAssertNil(cache.lookup(provider: "p2", model: "m", prompt: "hi"))  // different key
    }

    @MainActor
    func testResponseCacheEviction() {
        let cache = ResponseCache(capacity: 2)
        cache.insert("a", provider: "p", model: "m", prompt: "1")
        cache.insert("b", provider: "p", model: "m", prompt: "2")
        cache.insert("c", provider: "p", model: "m", prompt: "3")   // evicts "1"
        XCTAssertNil(cache.lookup(provider: "p", model: "m", prompt: "1"))
        XCTAssertEqual(cache.lookup(provider: "p", model: "m", prompt: "3"), "c")
        XCTAssertEqual(cache.count, 2)
    }

    @MainActor
    func testResponseCacheKeysOnSystemPromptAndMaxTokens() {
        let target = RemoteTarget(provider: AnthropicProvider(apiKey: "unused"), modelID: "m", origin: .cloud)
        let escalator = HybridEscalator()
        func payload(_ system: String?, _ maxTokens: Int) -> EscalationPayload {
            escalator.preparePayload(
                for: target, systemPrompt: system, context: "", question: "hi", maxTokens: maxTokens)
        }
        let cache = ResponseCache(capacity: 8)
        cache.insert("bonjour", provider: "p", model: "m", payload: payload("Answer in French.", 8))

        XCTAssertEqual(cache.lookup(provider: "p", model: "m", payload: payload("Answer in French.", 8)), "bonjour")
        XCTAssertNil(cache.lookup(provider: "p", model: "m", payload: payload("Answer in English.", 8)))
        XCTAssertNil(cache.lookup(provider: "p", model: "m", payload: payload("Answer in French.", 512)))
        XCTAssertNil(cache.lookup(provider: "p", model: "m", payload: payload(nil, 8)))
        XCTAssertNil(cache.lookup(provider: "p", model: "m", payload: payload("", 8)))
        XCTAssertNil(cache.lookup(provider: "p", model: "m", prompt: "hi"))
    }
}
