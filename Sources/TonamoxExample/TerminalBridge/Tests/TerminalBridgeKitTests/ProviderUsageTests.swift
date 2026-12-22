import Foundation
import Testing
@testable import TerminalBridgeKit

/// feat-057: header parsing, the usage line, the card texts and the limit errors, from doc-derived fixtures.
@Suite struct ProviderUsageTests {
    /// 2025-12-01 01:00:00 UTC, 40 s before the Venice fixture's request reset.
    let veniceNow = Date(timeIntervalSince1970: 1_764_550_800)
    /// 2025-12-01 00:00:00 UTC.
    let anthropicNow = Date(timeIntervalSince1970: 1_764_547_200)

    // MARK: Venice headers

    @Test func veniceBalanceAndLimitsComeFromTheHeaders() throws {
        let headers = try fixture("Venice", "headers-200")
        let balance = VeniceHeaderParser.balanceBefore(headers)
        #expect(balance == ProviderBalance(usd: Decimal(string: "4.5742"), diem: Decimal(string: "1.2")))
        let limits = VeniceHeaderParser.rateLimits(headers, now: veniceNow)
        #expect(limits.count == 2)
        let requests = try #require(limits.first { $0.metric == .requests })
        #expect(requests.limit == 50)
        #expect(requests.remaining == 3)
        #expect(requests.resetsAt == veniceNow.addingTimeInterval(40))
        #expect(requests.isLow)
        #expect(ProviderRateLimit.tightest(limits) == requests)
    }

    @Test func malformedVeniceValuesReadAsMissing() {
        let headers = [
            "x-venice-balance-usd": "4,57", "x-venice-balance-diem": "12abc",
            "x-ratelimit-remaining-requests": "many",
        ]
        #expect(VeniceHeaderParser.balanceBefore(headers).isEmpty)
        #expect(VeniceHeaderParser.rateLimits(headers, now: veniceNow).isEmpty)
        #expect(VeniceHeaderParser.balanceBefore([:]).isEmpty)
    }

    @Test func aResetInSecondsOrInThePastIsRejected() {
        let seconds = ["x-ratelimit-remaining-requests": "3", "x-ratelimit-reset-requests": "1764550840"]
        #expect(VeniceHeaderParser.rateLimits(seconds, now: veniceNow).first?.resetsAt == nil)
        let farAhead = ["x-ratelimit-remaining-requests": "3", "x-ratelimit-reset-requests": "1864550840000"]
        #expect(VeniceHeaderParser.rateLimits(farAhead, now: veniceNow).first?.resetsAt == nil)
    }

    @Test func openAIStyleHeadersOnAnotherPresetAreNotParsedAsVenice() {
        // The app only applies VeniceHeaderParser to Venice; OpenAI's duration resets would not parse anyway.
        let openAI = ["x-ratelimit-remaining-requests": "3", "x-ratelimit-reset-requests": "6m0s"]
        #expect(VeniceHeaderParser.rateLimits(openAI, now: veniceNow).first?.resetsAt == nil)
    }

    // MARK: Anthropic headers

    @Test func anthropicLimitsParseBothRFC3339Forms() throws {
        let headers = try fixture("Anthropic", "headers-200")
        let limits = AnthropicHeaderParser.rateLimits(headers, now: anthropicNow)
        #expect(limits.map(\.metric) == [.requests, .tokens, .inputTokens, .outputTokens])
        let tokens = try #require(limits.first { $0.metric == .tokens })
        #expect(tokens.resetsAt == anthropicNow.addingTimeInterval(12.5))
        #expect(tokens.isLow)
        #expect(ProviderRateLimit.tightest(limits)?.metric == .tokens)
        #expect(AnthropicHeaderParser.retryAfter(["retry-after": "30"]) == 30)
        #expect(AnthropicHeaderParser.retryAfter([:]) == nil)
    }

    // MARK: Balance after a turn

    @Test func balanceAfterIsPerCurrency() {
        let before = ProviderBalance(usd: 5, diem: 2)
        #expect(ProviderBalance.after(before: before, costUSD: Decimal(string: "0.25"), costDiem: 0)
            == ProviderBalance(usd: Decimal(string: "4.75"), diem: 2))
        #expect(ProviderBalance.after(before: before, costUSD: 0, costDiem: Decimal(string: "0.5"))
            == ProviderBalance(usd: 5, diem: Decimal(string: "1.5")), "a DIEM-paid turn still shows both")
        #expect(ProviderBalance.after(before: ProviderBalance(usd: 5, diem: nil), costUSD: nil, costDiem: 1)
            == ProviderBalance(usd: nil, diem: nil))
        #expect(ProviderBalance.after(before: ProviderBalance(usd: Decimal(string: "0.01"), diem: nil),
                                      costUSD: Decimal(string: "0.02"), costDiem: nil).usd == 0)
    }

    @Test func aTurnWithoutBalanceHeadersKeepsThePreviousSnapshot() {
        let previous = ProviderAccountSnapshot(balance: ProviderBalance(usd: 3, diem: nil),
                                               observedAt: veniceNow, launchID: "a")
        let kept = ProviderAccountSnapshot.afterVeniceTurn(
            previous: previous, headers: [:], costUSD: 1, costDiem: 0, succeeded: true,
            now: veniceNow.addingTimeInterval(60), launchID: "a")
        #expect(kept == previous)
        let exhausted = ProviderAccountSnapshot.exhausted(previous: previous, now: veniceNow, launchID: "a")
        #expect(exhausted.balance == previous.balance)
        #expect(exhausted.isExhausted)
    }

    @Test func headersWithoutACostKeepTheHeaderBalanceForStorageAndWarning() {
        let previous = ProviderAccountSnapshot(balance: ProviderBalance(usd: 9, diem: 3),
                                               observedAt: veniceNow, launchID: "a")
        let snapshot = ProviderAccountSnapshot.afterVeniceTurn(
            previous: previous, headers: ["x-venice-balance-usd": "0.57"], costUSD: nil, costDiem: nil,
            succeeded: true, now: veniceNow, launchID: "a")
        #expect(snapshot?.balance == ProviderBalance(usd: Decimal(string: "0.57"), diem: nil))
        let remembered = ProviderBalance.remembered(
            before: ProviderBalance(usd: Decimal(string: "0.57"), diem: nil),
            after: ProviderBalance(usd: nil, diem: nil))
        #expect(LowBalanceRule.shouldWarn(balanceAfter: remembered, thresholdUSD: 1, alreadyWarned: false))
        #expect(ProviderBalance.remembered(before: ProviderBalance(usd: 5, diem: 2),
                                           after: ProviderBalance(usd: 4, diem: nil))
            == ProviderBalance(usd: 4, diem: 2))
    }

    @Test func aSuccessfulTurnWithoutBalanceHeadersClearsExhausted() {
        let exhausted = ProviderAccountSnapshot.exhausted(
            previous: ProviderAccountSnapshot(balance: ProviderBalance(usd: 0, diem: nil), observedAt: veniceNow,
                                              launchID: "a"),
            now: veniceNow, launchID: "a")
        let ok = ProviderAccountSnapshot.afterVeniceTurn(
            previous: exhausted, headers: [:], costUSD: 1, costDiem: nil, succeeded: true, now: veniceNow,
            launchID: "a")
        #expect(ok?.isExhausted == false)
        let failed = ProviderAccountSnapshot.afterVeniceTurn(
            previous: exhausted, headers: [:], costUSD: nil, costDiem: nil, succeeded: false, now: veniceNow,
            launchID: "a")
        #expect(failed?.isExhausted == true)
    }

    @Test func theStoredSnapshotHoldsNoRequestOrSupportIDs() throws {
        let headers = try fixture("Venice", "headers-200").merging(["request-id": "req_secret"]) { $1 }
        let snapshot = try #require(ProviderAccountSnapshot.afterVeniceTurn(
            previous: nil, headers: headers, costUSD: Decimal(string: "0.0042"), costDiem: 0, succeeded: true,
            now: veniceNow, launchID: "launch"))
        let json = try #require(snapshot.encoded().flatMap { String(data: $0, encoding: .utf8) })
        #expect(!json.contains("8f0000000000abcd"))
        #expect(!json.contains("req_secret"))
        #expect(ProviderAccountSnapshot.decoded(snapshot.encoded()) == snapshot)
        #expect(ProviderAccountSnapshot.decoded(Data("garbage".utf8)) == nil)
    }

    // MARK: Usage line

    @Test func veniceLineNamesTheReportedCostTheBalanceAndALowLimit() throws {
        let headers = try fixture("Venice", "headers-200")
        let facts = RemoteUsageFacts(
            inputTokens: 1240, outputTokens: 380, cachedInputTokens: 900, costUSD: Decimal(string: "0.0042"),
            costDiem: 0, costOrigin: .reported(providerName: "Venice"),
            balanceAfter: .after(before: VeniceHeaderParser.balanceBefore(headers),
                                 costUSD: Decimal(string: "0.0042"), costDiem: 0),
            rateLimits: VeniceHeaderParser.rateLimits(headers, now: veniceNow))
        #expect(RemoteUsageLine.text(facts, now: veniceNow)
            == "1240 → 380 tokens · 900 en caché · 0,0042 $ (Venice) · saldo ≈ 4,57 $ y 1,20 DIEM · "
                + "quedan 3 peticiones (se reponen en 40 s)")
        #expect(RemoteUsageLine.spoken(facts, now: veniceNow).hasPrefix(
            "Uso: 1240 tokens de entrada y 380 de salida; 900 en caché; 0,0042 $ (Venice); saldo unos 4,57 $"))
    }

    @Test func claudeLineSaysPriceTableAndBucketRefillOnlyWhenLow() throws {
        let limits = AnthropicHeaderParser.rateLimits(try fixture("Anthropic", "headers-200"), now: anthropicNow)
        let facts = RemoteUsageFacts(
            inputTokens: 12_400, outputTokens: 503, costUSD: Decimal(string: "0.0298"), costOrigin: .priceTable,
            rateLimits: limits, resetIsBucketRefill: true)
        #expect(RemoteUsageLine.text(facts, now: anthropicNow)
            == "12.400 → 503 tokens · 0,0298 $ (precio de tabla) · quedan 9000 tokens (se reponen del todo en 13 s)")
        let roomy = RemoteUsageFacts(inputTokens: 1, outputTokens: 1, costUSD: 1, costOrigin: .priceTable,
                                     rateLimits: [ProviderRateLimit(metric: .requests, limit: 50, remaining: 48,
                                                                    resetsAt: nil)])
        #expect(RemoteUsageLine.text(roomy, now: anthropicNow) == "1 → 1 tokens · 1,00 $ (precio de tabla)")
        var throttled = roomy
        throttled.statusCode = 429
        #expect(RemoteUsageLine.text(throttled, now: anthropicNow).hasSuffix("quedan 48 peticiones"))
    }

    @Test func provenanceEdgeCases() {
        #expect(RemoteUsageLine.text(RemoteUsageFacts(fromCache: true), now: veniceNow) == RemoteUsageLine.cacheHit)
        #expect(RemoteUsageLine.text(RemoteUsageFacts(costOrigin: .unknown), now: veniceNow) == "coste desconocido")
        #expect(RemoteUsageLine.text(RemoteUsageFacts(costUSD: Decimal(string: "0.02"), costOrigin: .estimate),
                                     now: veniceNow) == "≈ 0,02 $ (estimado)")
        #expect(RemoteUsageLine.text(RemoteUsageFacts(costUSD: Decimal(string: "0.00004"),
                                                      costOrigin: .reported(providerName: "Venice")),
                                     now: veniceNow) == "< 0,0001 $ (Venice)")
        #expect(RemoteUsageLine.text(RemoteUsageFacts(costUSD: 0, costDiem: Decimal(string: "0.12"),
                                                      costOrigin: .reported(providerName: "Venice")),
                                     now: veniceNow) == "0,00 $ (Venice) · 0,12 DIEM")
        #expect(RemoteUsageLine.text(RemoteUsageFacts(costUSD: 0, costOrigin: .localNetwork), now: veniceNow)
            == "0 $ (tu red)")
        #expect(RemoteUsageLine.text(RemoteUsageFacts(costUSD: 0, costDiem: 0,
                                                      costOrigin: .reported(providerName: "Venice"),
                                                      balanceAfter: ProviderBalance(usd: 0, diem: 0)),
                                     now: veniceNow) == "0,00 $ (Venice) · saldo ≈ 0,00 $")
    }

    // MARK: Cards and low balance

    @Test func veniceCardTextsByAgeAndState() {
        #expect(ProviderAccountText.venice(nil, now: veniceNow, launchID: "a") == ProviderAccountText.veniceNotSeen)
        let fresh = ProviderAccountSnapshot(balance: ProviderBalance(usd: Decimal(string: "4.5742"), diem: 0),
                                            observedAt: veniceNow.addingTimeInterval(-300), launchID: "a")
        #expect(ProviderAccountText.venice(fresh, now: veniceNow, launchID: "a")
            == "Saldo ≈ 4,57 $ · 0,00 DIEM · tras el mensaje de hace 5 min.")
        #expect(ProviderAccountText.venice(fresh, now: veniceNow, launchID: "b")
            == "Último saldo visto hace 5 min: ≈ 4,57 $ · 0,00 DIEM.")
        var old = fresh
        old.observedAt = veniceNow.addingTimeInterval(-3 * 86_400)
        #expect(ProviderAccountText.venice(old, now: veniceNow, launchID: "a")
            == "Último saldo visto hace 3 días: ≈ 4,57 $ · 0,00 DIEM.")
        var exhausted = fresh
        exhausted.isExhausted = true
        #expect(ProviderAccountText.venice(exhausted, now: veniceNow, launchID: "a")
            == "Saldo agotado según la última respuesta (hace 5 min).")
    }

    @Test func claudeCardSaysThereIsNoBalanceAndShowsSessionSpend() {
        let snapshot = ProviderAccountSnapshot(
            balance: ProviderBalance(usd: nil, diem: nil), observedAt: anthropicNow, launchID: "a",
            rateLimits: [ProviderRateLimit(metric: .requests, limit: 50, remaining: 48, resetsAt: nil)])
        #expect(ProviderAccountText.claude(sessionCostUSD: Decimal(string: "0.031")!, snapshot: snapshot,
                                           now: anthropicNow, launchID: "a")
            == "Anthropic no da el saldo a una clave normal. Esta sesión (incluye el juez): 0,031 $ · quedan 48 de "
                + "50 peticiones.")
        #expect(ProviderAccountText.claude(sessionCostUSD: 0, snapshot: nil, now: anthropicNow, launchID: "a")
            == "Anthropic no da el saldo a una clave normal. Esta sesión (incluye el juez): 0,00 $.")
    }

    @Test func claudeCardDropsARequestsCountFromAnotherLaunchOrAfterItsRefill() {
        let noCount = "Anthropic no da el saldo a una clave normal. Esta sesión (incluye el juez): 0,00 $."
        let drained = ProviderAccountSnapshot(
            balance: ProviderBalance(usd: nil, diem: nil), observedAt: anthropicNow, launchID: "a",
            rateLimits: [ProviderRateLimit(metric: .requests, limit: 50, remaining: 1,
                                           resetsAt: anthropicNow.addingTimeInterval(60))])
        #expect(ProviderAccountText.claude(sessionCostUSD: 0, snapshot: drained,
                                           now: anthropicNow.addingTimeInterval(3 * 3600), launchID: "b") == noCount)
        #expect(ProviderAccountText.claude(sessionCostUSD: 0, snapshot: drained,
                                           now: anthropicNow.addingTimeInterval(120), launchID: "a") == noCount)
        #expect(ProviderAccountText.claude(sessionCostUSD: 0, snapshot: drained, now: anthropicNow, launchID: "a")
            .hasSuffix("quedan 1 de 50 peticiones."))
    }

    @Test func lowBalanceWarnsOnceBelowTheThreshold() {
        let low = ProviderBalance(usd: Decimal(string: "0.8"), diem: 50)
        #expect(LowBalanceRule.shouldWarn(balanceAfter: low, thresholdUSD: 1, alreadyWarned: false))
        #expect(!LowBalanceRule.shouldWarn(balanceAfter: low, thresholdUSD: 1, alreadyWarned: true))
        #expect(!LowBalanceRule.shouldWarn(balanceAfter: ProviderBalance(usd: nil, diem: 0), thresholdUSD: 1,
                                           alreadyWarned: false), "DIEM is not watched")
        #expect(!LowBalanceRule.shouldWarn(balanceAfter: ProviderBalance(usd: 2, diem: nil), thresholdUSD: 1,
                                           alreadyWarned: false))
        #expect(LowBalanceRule.threshold(stored: nil) == 1)
        #expect(LowBalanceRule.threshold(stored: -3) == 1)
        #expect(LowBalanceRule.threshold(stored: 5) == 5)
        #expect(LowBalanceRule.notice(providerName: "Venice AI", balanceUSD: Decimal(string: "0.8")!, thresholdUSD: 1)
            == "Saldo bajo en Venice AI: quedan ≈ 0,80 $ (avisas por debajo de 1,00 $).")
    }

    // MARK: Limit errors

    @Test func veniceLimitCodesAreNamed() throws {
        let bodies = try fixture("Venice", "body-402-variants")
        let console = URL(string: "https://venice.ai/settings/api")
        func failure(_ key: String) -> RemoteHTTPFailure {
            RemoteHTTPFailure(status: 402, providerName: "Venice AI", consoleURL: console, body: bodies[key] ?? "")
        }
        #expect(failure("INSUFFICIENT_BALANCE").limit == .insufficientBalance)
        #expect(failure("INSUFFICIENT_BALANCE").message.hasPrefix(
            "Saldo agotado en Venice AI (código 402). Añade créditos para seguir. Consola: https://venice.ai/"))
        #expect(failure("API_KEY_USD_SPEND_LIMIT_EXCEEDED").limit == .keyUSDSpendLimit)
        #expect(failure("API_KEY_DIEM_SPEND_LIMIT_EXCEEDED").limit == .keyDiemSpendLimit)
        #expect(failure("missing-credentials").limit == .missingCredentials)
        #expect(RemoteHTTPFailure(status: 402, body: #"{"error":"Insufficient balance"}"#).limit == nil)
    }

    @Test func anthropicLimitCodesAreNamed() throws {
        let bodies = try fixture("Anthropic", "body-limit-errors")
        let cap = RemoteHTTPFailure(status: 429, providerName: "Claude (Anthropic)", body: bodies["429-spend-cap"] ?? "")
        #expect(cap.limit == .monthlySpendCap)
        #expect(cap.message.hasPrefix("Claude (Anthropic) alcanzó el límite de gasto mensual de tu nivel (código 429)."))
        #expect(RemoteHTTPFailure(status: 429, body: bodies["429-ramp"] ?? "").limit == .rampLimit)
        let user = RemoteHTTPFailure(status: 400, body: bodies["400-user-limit"] ?? "")
        #expect(user.limit == .userSpendLimit)
        #expect(user.message.hasPrefix("Alcanzaste el límite de gasto que pusiste en el servidor (código 400)."))
        #expect(RemoteHTTPFailure(status: 429, body: #"{"error":{"message":"slow down"}}"#).limit == nil)
    }

    // MARK: Helpers

    private func fixture(_ folder: String, _ name: String) throws -> [String: String] {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "json",
                                                 subdirectory: "Fixtures/" + folder))
        return try JSONDecoder().decode([String: String].self, from: Data(contentsOf: url))
    }
}

@Suite struct CustomModelListTests {
    @Test func trimsDedupesAndSkipsBuiltInIDs() {
        let list = CustomModelList().adding("  my-model ", builtIn: ["default"])
            .adding("my-model", builtIn: [])
            .adding("default", builtIn: ["default"])
            .adding("", builtIn: [])
        #expect(list.ids == ["my-model"])
    }

    @Test func capsAtTheLimitDroppingTheOldest() {
        var list = CustomModelList()
        for index in 0..<(CustomModelList.limit + 2) {
            list = list.adding("m\(index)", builtIn: [])
        }
        #expect(list.ids.count == CustomModelList.limit)
        #expect(list.ids.first == "m2")
        #expect(list.ids.last == "m21")
    }

    @Test func roundTripsAndCorruptDataIsEmpty() {
        let list = CustomModelList(["a", "b"])
        #expect(CustomModelList.decoded(list.encoded()) == list)
        #expect(CustomModelList.decoded(Data("{".utf8)).ids.isEmpty)
        #expect(CustomModelList.decoded(nil).ids.isEmpty)
        #expect(CustomModelList.defaultsKey(for: .venice) == "remote.venice.customModels")
    }

    @Test func overLongSpacedOrKeyShapedIDsAreNotSaved() {
        let long = String(repeating: "m", count: CustomModelList.maximumLength + 1)
        let key = "sk-ant-api03-" + String(repeating: "x", count: 95)
        for rejected in [long, key, "xai-abc", "AIzaSyExample", "two words", "tab\tid"] {
            #expect(!CustomModelList.isSavable(rejected), "\(rejected.prefix(16))")
            #expect(CustomModelList().adding(rejected, builtIn: []).ids.isEmpty)
        }
        #expect(CustomModelList.isSavable(String(repeating: "m", count: CustomModelList.maximumLength)))
        #expect(CustomModelList([key, "ok-model"]).ids == ["ok-model"], "decoding drops a stored key too")
    }

    @Test func deletingTheSelectedIDFallsBackToTheDefault() {
        #expect(CustomModelList(["a", "b"]).removing("a").ids == ["b"])
        #expect(CustomModelList.selection(afterDeleting: "a", selected: "a") == "")
        #expect(CustomModelList.selection(afterDeleting: "a", selected: "b") == "b")
    }

    @Test func storedPricesKeepTheListDecimals() throws {
        let entry = ProviderModelEntry(id: "m", inputUSDPerMillion: 0.7, outputUSDPerMillion: 2.8)
        let price = try #require(StoredModelPrice(entry))
        #expect(price.inputUSDPerMillion == Decimal(string: "0.7"))
        #expect(StoredModelPrice(ProviderModelEntry(id: "free")) == nil)
        let stored = ["m": price]
        #expect(StoredModelPrice.decoded(StoredModelPrice.encoded(stored)) == stored)
        #expect(StoredModelPrice.decoded(Data("x".utf8)).isEmpty)
    }
}

@Suite struct ClaudePriceTableTests {
    @Test func everyClaudeSuggestionAndTheDefaultArePriced() {
        let ids = [ProviderPreset.anthropic.defaultModel].compactMap { $0 } + ProviderPreset.anthropic.suggestions
        for id in ids {
            #expect(ClaudeJudgePrices.knownPrice(for: id) != nil, "\(id)")
        }
        #expect(ProviderPreset.anthropic.defaultModel == "claude-sonnet-5-5")
    }

    @Test func theCeilingIsTheDearestEntryAndAllKnownListsTheTable() {
        #expect(ClaudeJudgePrices.ceiling == ClaudeTokenPrice(inputUSDPerMillion: 10, outputUSDPerMillion: 50))
        #expect(ClaudeJudgePrices.allKnown.count == ClaudeJudgePrices.table.count)
        #expect(ClaudeJudgePrices.allKnown.allSatisfy {
            $0.price.inputUSDPerMillion <= ClaudeJudgePrices.ceiling.inputUSDPerMillion
                && $0.price.outputUSDPerMillion <= ClaudeJudgePrices.ceiling.outputUSDPerMillion
        })
        #expect(ClaudeJudgePrices.knownPrice(for: "claude-fable-5-2")
            == ClaudeTokenPrice(inputUSDPerMillion: 8, outputUSDPerMillion: 40))
    }

    @Test func claudeAndVeniceFootersNameTheirCostSource() {
        #expect(ProvidersFormText.presetFooter(.anthropic).contains("precio de tabla"))
        #expect(ProvidersFormText.presetFooter(.venice).contains("Venice indica el coste"))
        #expect(ProvidersFormText.costNote(.openAI) == ProvidersFormText.pricedNote)
        #expect(ProvidersFormText.costNote(.gemini) == ProvidersFormText.unpricedNote)
    }
}
