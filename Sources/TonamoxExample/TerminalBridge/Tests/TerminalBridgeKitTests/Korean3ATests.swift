import Foundation
import Testing
@testable import TerminalBridgeKit

private func korean(_ body: () -> String) -> String { AppLanguage.$override.withValue(.ko) { body() } }
private func chinese(_ body: () -> String) -> String { AppLanguage.$override.withValue(.zhHans) { body() } }

private func hasHangul(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
}

private func hasHan(_ text: String) -> Bool {
    text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
}

/// Korean and Chinese texts of group 3A: tasks and providers.
@Suite struct Korean3ATests {
    /// Files with texts still in English. `LanguageCoverageTests` fails when a finished one stays here.
    static let pendingFiles: [String] = []

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func everyTitleIsTranslated() {
        let presets = ProviderPreset.all
        let titles: [() -> [String]] = [
            { TaskChatText.Template.allCases.map(TaskChatText.name) },
            { TaskStepPrompt.Step.allCases.map(TaskChatText.name) },
            { TaskChatText.StepState.allCases.map(TaskChatText.name) },
            { TaskChatText.ChipBlock.allCases.map(TaskChatText.chipBlocked) },
            { ProviderModelBadge.allCases.filter { $0 != .beta }.map(\.title) },
            { [.connected, .configured, .noKey, .notConfigured, .keyForOtherAddress].map(\ProviderCardState.title) },
            { presets.map(\.retentionNote) + presets.compactMap(\.behaviourNote) },
            { presets.map(ProvidersFormText.costNote) + presets.map(ProvidersFormText.savedMessage) },
            { [CustomModelList.saveTitle, CustomModelList.savedHeader, CustomModelList.deleteTitle] },
        ]
        for list in titles {
            #expect(AppLanguage.$override.withValue(.ko) { list() }.filter { !hasHangul($0) } == [])
            #expect(AppLanguage.$override.withValue(.zhHans) { list() }.filter { !hasHan($0) } == [])
        }
    }

    // MARK: Tasks

    @Test func theComposerChipAndItsSpokenLabelStayInOneLanguage() {
        let chips = AppLanguage.allCases.map { language in
            AppLanguage.$override.withValue(language) {
                [TaskChatText.chipLabel(isOn: true, destination: .device),
                 TaskChatText.chipAccessibilityLabel(isOn: false, destination: .device),
                 TaskChatText.chipAccessibilityLabel(isOn: true, destination: .claude)]
            }
        }
        #expect(chips == [["Tarea · iPhone", "Tarea, desactivada", "Tarea, activada, segundo paso: Claude"],
                          ["Task · iPhone", "Task, off", "Task, on, second step: Claude"],
                          ["작업 · iPhone", "작업, 끔", "작업, 켬, 두 번째 단계: Claude"],
                          ["任务 · iPhone", "任务，关闭", "任务，打开，第二步：Claude"]])
    }

    @Test func theChipOnThisIPhoneSpeaksWholeSentences() {
        let label = { TaskChatText.chipAccessibilityLabel(isOn: true, destination: .device) }
        #expect(korean(label) == "작업, 켬, 이 iPhone에서만 실행. 초안은 검토하지 않으며, 붙여넣은 출력은 이 iPhone에서 진단합니다.")
        #expect(chinese(label) == "任务，打开，仅在此iPhone上运行。草稿不会经过审阅；粘贴的输出会在此iPhone上诊断。")
    }

    @Test func summariesCountStepsAndSends() {
        func summary(_ steps: Int, _ sends: Int) -> String {
            TaskChatText.summary(.finished, finishedSteps: steps, sendCount: sends, destination: "Claude")
        }
        #expect(korean { summary(0, 0) } == "작업: 완료된 단계 없음, 전송 없음")
        #expect(korean { summary(1, 1) } == "작업: 1개 단계, Claude에 1회 전송")
        #expect(korean { summary(2, 3) } == "작업: 2개 단계, Claude에 3회 전송")
        #expect(chinese { summary(0, 0) } == "任务：没有完成的步骤，未发送内容")
        #expect(chinese { summary(1, 1) } == "任务：1个步骤，向Claude发送1次")
        #expect(chinese { summary(2, 3) } == "任务：2个步骤，向Claude发送3次")
    }

    @Test func aKeptAnswerSaysWhyAndWhatWasDoneInstead() {
        let notice = {
            TaskOutcomeFigures(plan: .draftAndReview, completion: .finished, destination: .claude, isReviewed: false,
                               steps: [], keptCause: .declined).notice(now: Self.now)
        }
        #expect(korean(notice).hasSuffix("\n보내지 않음: 사용자가 거부했습니다. 검토하지 않은 초안을 표시합니다."))
        #expect(chinese(notice).hasSuffix("\n未发送：你已拒绝。显示的是未经审阅的草稿。"))
    }

    @Test func approvalNamesTheLimitAndTheUnknownCost() {
        let unpriced = TaskAllowanceFigures(approvedTokens: 10_000, approvedCostUSD: nil)
        #expect(korean { TaskModeText.approval(unpriced, destination: "Claude") }
            == "이 작업에서 Claude에 대한 전송을 최대 ≈ 10,000토큰까지 허용합니다. 한도에 도달하면 다시 묻습니다. "
                + "비용을 알 수 없으므로 토큰 한도만 적용됩니다.")
        #expect(chinese { TaskModeText.approval(unpriced, destination: "Claude") }
            == "你允许在此任务中向Claude发送内容，上限为≈ 10,000个token。达到上限时会再次询问。费用未知：只有token上限有效。")
        let used = TaskAllowanceFigures(approvedTokens: 10_000, usedTokens: 1, approvedCostUSD: Decimal(5) / 100,
                                        usedCostUSD: Decimal(4) / 100)
        #expect(korean { TaskModeText.limitReached(used, destination: "Claude") }
            == "Claude에 대한 다음 호출은 허용한 한도를 초과합니다. 사용: ≈ 1토큰 및 $0.04, 허용: ≈ 10,000토큰 및 $0.05. "
                + "다시 허용하지 않으면 더 이상 아무것도 전송되지 않습니다.")
        #expect(chinese { TaskModeText.limitReached(used, destination: "Claude") }
            == "对Claude的下一次调用超出了你允许的范围：已使用≈ 1个token和$0.04，已允许≈ 10,000个token和$0.05。"
                + "除非你再次允许，否则不会再发送任何内容。")
    }

    @Test func consentLinesNameTheDestinationAndEachItem() {
        let item = TaskConsentItem(producer: .tool("pastedOutput"), isUntrusted: true, isPrivate: true, isFramed: true,
                                   originalTokens: 12_000, sentTokens: 900, redactedCount: 2, disposition: .shortened)
        let summary = TaskConsentSummary(
            destination: "Claude", modelID: "m-1", isLocalNetwork: false, redactionEnabled: true, questionTokens: 1,
            questionRedactedCount: 0, systemPromptTokens: 50, items: [item], totalTokens: 951)
        let koreanLines = AppLanguage.$override.withValue(.ko) { TaskConsentText.lines(summary) }
        let chineseLines = AppLanguage.$override.withValue(.zhHans) { TaskConsentText.lines(summary) }
        #expect(koreanLines.contains("로컬 네트워크를 벗어나 인터넷 서버로 전송됩니다. 전송 대상: Claude(m-1)."))
        #expect(koreanLines.contains("붙여넣은 터미널 출력 · 신뢰 불가 · 비공개 · ≈ 900토큰, 줄임(원본: ≈ 12,000) · "
            + "구분자 사이에 넣음 · 항목 2개 대치됨"))
        #expect(koreanLines.contains("합계: ≈ 951토큰."))
        #expect(chineseLines.contains("将离开你的网络，发送到Claude（m-1），这是一台互联网服务器。"))
        #expect(chineseLines.contains("粘贴的终端输出 · 不可信 · 私密 · ≈ 900个token，已缩短（原文：≈ 12,000） · "
            + "置于分隔符之间 · 已替换2项"))
        #expect(chineseLines.contains("总计：≈ 951个token。"))
        #expect(koreanLines.allSatisfy(hasHangul) && chineseLines.allSatisfy(hasHan))
    }

    // MARK: Remote turns

    @Test func theDisclosureOfARemoteTurnIsInTheAppLanguage() {
        func lines(_ language: AppLanguage, isCloud: Bool) -> [String] {
            AppLanguage.$override.withValue(language) {
                RemoteTurnDisclosure.lines(pastedOutputBytes: 812, isCloud: isCloud, includesCapturedCommand: true)
            }
        }
        #expect(lines(.en, isCloud: true) == [
            "Leaves your network for an internet server.",
            "This message includes pasted terminal output (812 bytes), sent as data between delimiters.",
            "Includes the last captured command. Only this message is sent: neither the history nor other commands.",
            "It may contain paths, usernames or secrets from your terminal. Automatic redaction is best effort.",
            "The reply only suggests commands: nothing is typed on the computer unless you tap a channel.",
        ])
        #expect(lines(.ko, isCloud: true) == [
            "로컬 네트워크를 벗어나 인터넷 서버로 전송됩니다.",
            "이 메시지에는 붙여넣은 터미널 출력(812바이트)이 포함되며, 구분자 사이에 데이터로 전송됩니다.",
            "마지막으로 캡처한 명령어가 포함됩니다. 이 메시지만 전송됩니다. 대화 기록이나 다른 명령어는 전송되지 않습니다.",
            "터미널의 경로, 사용자 이름 또는 비밀 정보가 포함될 수 있습니다. 자동 가림 처리는 보조 수단일 뿐입니다.",
            "답변은 명령어를 제안하기만 합니다. 사용자가 전송 방법을 탭하지 않으면 컴퓨터에 아무것도 입력되지 않습니다.",
        ])
        #expect(lines(.zhHans, isCloud: true) == [
            "将离开你的网络，发送到互联网服务器。",
            "此消息包含粘贴的终端输出（812字节），置于分隔符之间，作为数据发送。",
            "包含上一条捕获的命令。仅发送此消息：不会发送历史记录或其他命令。",
            "其中可能包含你终端中的路径、用户名或机密信息。自动脱敏只能起到辅助作用。",
            "回答仅提供命令建议：除非你轻点某种发送方式，否则不会在电脑上输入任何内容。",
        ])
        #expect(lines(.en, isCloud: false).first
            == "Goes to a server on your local network; it was not checked to be yours.")
        #expect(lines(.ko, isCloud: false).first
            == "로컬 네트워크에 있는 서버로 전송됩니다. 사용자의 서버인지는 확인하지 않았습니다.")
        #expect(lines(.zhHans, isCloud: false).first == "将发送到你本地网络上的服务器；未核实它是否属于你。")
    }

    @Test func httpFailuresAreWholeSentences() {
        let unnamed = RemoteHTTPFailure(status: 401)
        #expect(korean { unnamed.message } == "서버의 키가 유효하지 않거나 이 요청에 대한 권한이 없습니다(코드 401).")
        #expect(chinese { unnamed.message } == "服务器的密钥无效，或没有执行此请求的权限（代码401）。")
        let detailed = RemoteHTTPFailure(status: 500, providerName: "Venice AI", body: #"{"error":"Boom"}"#)
        #expect(korean { detailed.message }
            == "제공업체 Venice AI 오류(코드 500). 나중에 다시 시도하십시오. 세부 정보: ‘Boom’.")
        #expect(chinese { detailed.message } == "提供商Venice AI出错（代码500）。请稍后再试。详细信息：“Boom”。")
    }

    @Test func theConsoleAddressClosesItsSentence() {
        let console = URL(string: "https://e.test/k")
        let unpaid = RemoteHTTPFailure(status: 402, providerName: "Venice AI", consoleURL: console, body: #"{"error":"Boom"}"#)
        #expect(korean { unpaid.message } == "Venice AI에 잔액이 없거나 결제가 필요합니다(코드 402). "
            + "콘솔에서 크레딧을 충전하십시오(https://e.test/k). 세부 정보: ‘Boom’.")
        #expect(chinese { unpaid.message }
            == "你在Venice AI的余额不足，或需要付款（代码402）。请在其控制台充值（https://e.test/k）。详细信息：“Boom”。")
    }

    @Test func theVeniceCostNoteNamesTheListButton() {
        let button = { ProviderModelListText.showAll(.venice) }
        #expect(korean { ProvidersFormText.venicePricedNote }.contains("‘\(korean(button))’"))
        #expect(chinese { ProvidersFormText.venicePricedNote }.contains("“\(chinese(button))”"))
    }

    @Test func everyLimitSentenceIsTranslatedAndKeepsTheConsole() {
        let bodies = [(402, "INSUFFICIENT_BALANCE"), (402, "API_KEY_USD_SPEND_LIMIT_EXCEEDED"),
                      (402, "API_KEY_DIEM_SPEND_LIMIT_EXCEEDED"), (402, "x402Version"),
                      (429, "enforced_spend_limit_reached"), (429, "ramp_limit_exceeded"),
                      (400, "reached your specified API usage limits")]
        let console = URL(string: "https://e.test/k")
        let failures = bodies.map { status, body in
            RemoteHTTPFailure(status: status, providerName: "Venice AI", consoleURL: console, body: body)
        }
        for failure in failures {
            let limit = String(describing: failure.limit)
            let texts = [korean { failure.message }, chinese { failure.message }]
            let english = AppLanguage.$override.withValue(.en) { failure.message }
            #expect(failure.limit != nil)
            #expect(hasHangul(texts[0]) && hasHan(texts[1]), "\(limit)")
            for text in texts {
                #expect(text.contains("Venice AI") && text.contains("\(failure.status)"), "\(limit)")
                #expect(text.contains("https://e.test/k") == english.contains("https://e.test/k"), "\(limit)")
            }
        }
    }

    // MARK: Providers

    @Test func presetNotesNameTheControlsAsTheScreenDoes() {
        for language in [AppLanguage.ko, .zhHans] {
            AppLanguage.$override.withValue(language) {
                let thinking = language.quoted(ReasoningControlText.chipTitle)
                let low = language.quoted(ReasoningControlText.levelName("low"))
                for preset in [ProviderPreset.deepSeek, .silkCompute, .zAI, .morse, .bedrock] {
                    #expect(preset.behaviourNote?.contains(thinking) == true, "\(preset.id) \(language)")
                }
                for preset in [ProviderPreset.zAI, .morse, .bedrock] {
                    #expect(preset.behaviourNote?.contains(low) == true, "\(preset.id) \(language)")
                }
                let other = language.quoted(ProvidersFormText.otherTitle)
                #expect(ProviderPreset.bedrock.behaviourNote?.contains(other) == true)
            }
        }
        #expect(korean { ProviderPreset.silkCompute.behaviourNote ?? "" }.contains("‘모델 최소’"))
        #expect(chinese { ProviderPreset.silkCompute.behaviourNote ?? "" }.contains("“模型最低”"))
    }

    @Test func footersJoinSentencesWithoutASpaceInChinese() {
        let footer = { ProvidersFormText.presetFooter(.openAI) }
        #expect(korean(footer) == "OpenAI API로 전송됩니다. OpenAI의 데이터 보관 정책을 확인하십시오. 기본 모델의 가격만 알려져 있습니다. "
            + "다른 모델을 사용하면 승인 화면에 ‘비용 알 수 없음’ 문구가 표시됩니다.")
        #expect(chinese(footer) == "将发送到OpenAI API。请查看其数据保留政策。只有默认模型的价格是已知的；使用其他模型时，"
            + "批准页面会显示“费用未知”。")
    }

    @Test func deletionTextsSayTheOtherAppsLoseTheKey() {
        #expect(korean { ProvidersFormText.deleteKeyConfirmation("Venice AI") }
            == "Venice AI의 키를 삭제하겠습니까? 키체인에서 삭제되며, 다른 Tonamox 앱에서도 삭제됩니다.")
        #expect(chinese { ProvidersFormText.deleteKeyConfirmation("Venice AI") }
            == "要删除Venice AI的密钥吗？密钥将从钥匙串中删除，其他Tonamox App也会一并失去该密钥。")
    }

    @Test func savedCountsHaveOneFormPerLanguage() {
        #expect([0, 1, 4].map { count in korean { ProvidersFormText.savedCount(count) } }
            == ["저장된 항목 없음", "1개 저장됨", "4개 저장됨"])
        #expect([0, 1, 4].map { count in chinese { ProvidersFormText.savedCount(count) } }
            == ["无已保存项", "已保存1个", "已保存4个"])
    }

    // MARK: Usage

    @Test func theUsageLineAndItsSpokenForm() {
        let facts = RemoteUsageFacts(
            inputTokens: 1240, outputTokens: 380, cachedInputTokens: 900, costUSD: Decimal(42) / 10_000,
            costOrigin: .estimate,
            rateLimits: [.init(metric: .requests, limit: 50, remaining: 3, resetsAt: Self.now + 40)])
        #expect(korean { RemoteUsageLine.text(facts, now: Self.now) }
            == "1,240 → 380토큰 · 캐시 900 · ≈ $0.0042(추정) · 요청 3회 남음(40초 후 다시 채워짐)")
        #expect(chinese { RemoteUsageLine.text(facts, now: Self.now) }
            == "1,240 → 380个token · 缓存900 · ≈ $0.0042（估算） · 剩余3次请求（40秒后恢复）")
        #expect(korean { RemoteUsageLine.spoken(facts, now: Self.now) }
            == "사용량: 입력 1,240토큰, 출력 380토큰; 캐시 900; 약 $0.0042(추정); 요청 3회 남음(40초 후 다시 채워짐)")
        #expect(chinese { RemoteUsageLine.spoken(facts, now: Self.now) }
            == "用量：输入1,240个token，输出380个token；缓存900；约 $0.0042（估算）；剩余3次请求（40秒后恢复）")
    }

    @Test func agesHaveOneFormPerUnit() {
        let ages: [TimeInterval] = [5, 60, 7200, 86_400, 200_000]
        func text(_ language: AppLanguage) -> [String] {
            AppLanguage.$override.withValue(language) {
                ages.map { ProviderAccountText.age(since: Self.now - $0, now: Self.now) }
            }
        }
        #expect(text(.ko) == ["방금 전", "1분 전", "2시간 전", "1일 전", "2일 전"])
        #expect(text(.zhHans) == ["刚刚", "1分钟前", "2小时前", "1天前", "2天前"])
    }

    @Test func modelRowsReadPriceContextAndRemoval() {
        let entry = ProviderModelEntry(
            id: "id-1", privacy: .privateInference, inputUSDPerMillion: 1.75, outputUSDPerMillion: 5.5,
            contextTokens: 128_000, removalDate: Date(timeIntervalSince1970: 1_800_000_000), replacementID: "id-2")
        #expect(korean { ProviderModelListText.accessibilityLabel(entry) }
            == "id-1, 비공개, 100만 토큰당 입력 $1.75 · 출력 $5.50, 컨텍스트 128K 토큰, 2027년 1월 15일에 지원이 종료됩니다. "
                + "대체 모델: id-2.")
        #expect(chinese { ProviderModelListText.accessibilityLabel(entry) }
            == "id-1，私密，每百万个token：输入$1.75 · 输出$5.50，上下文128K个token，将于2027年1月15日停用；由id-2取代。")
    }
}
