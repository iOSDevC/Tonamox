---
layout: docs
title: 하이브리드 추론
description: "로컬을 우선하는 추론에, 동의를 거쳐 더 큰 로컬 또는 클라우드 모델(llama-server/Ollama/Magnitude, Anthropic, OpenAI 또는 Gemini)로 보내는 에스컬레이션을 선택적으로 더합니다. 토큰을 절약하는 압축과 비용 집계를 포함합니다."
lang: ko
source_rev: c1c12496ad3f778e3518264871a4abf9bd756bce
source_hash: e27f125214aef797
source_date: "2026-12-23"
search_exclude: true
---

# 하이브리드 추론(로컬 + 원격)
{: .no_toc id="hybrid-inference-local--remote" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 개요
{: id="overview" }

Tonamox는 **온디바이스를 우선**합니다. 하이브리드 기능은 로컬 모델로 충분하지 않을 때만 요청을 더 강력한 모델로 보내는 에스컬레이션(더 큰 모델로 전송) 경로를 추가합니다. 이 경로는 *선택 사항*이며 **동의 절차를 거칩니다**. 대상은 로컬 네트워크에 있는 자체 `llama-server`/Ollama 서버 또는 클라우드 제공업체(Anthropic, OpenAI, Gemini)입니다.

{: .note }
> `routeAndEscalate` 메서드를 통한 에스컬레이션은 **기본적으로 꺼져 있습니다**(`EscalationPolicy.off`). 정책을 설정하기 전에는 기기에서 아무것도 나가지 않으며, 클라우드로 보내는 내용은 먼저 앱의 `ConsentGate`를 거칩니다. `escalate(to:)` 메서드는 저수준 호출입니다. 정책도 동의도 확인하지 않고 즉시 전송하므로, 전송 전에 확인하는 절차를 직접 마련하십시오. `Tonamox.stream()` 메서드는 **로컬** 백엔드를 구동합니다. 에스컬레이션은 `HybridEscalator` 타입과 내부용 원격 `InferenceBackend`를 통해 실행되며, 이 백엔드는 *동일한 스트리밍 규약*을 따릅니다. 따라서 이 파이프라인은 클라우드 방식이 아니라 *혼합* 방식입니다.

Mac에 USB 케이블로 연결한 iPhone도 요청 전체를 처리하는 워커(worker)로 사용할 수 있습니다. 이를 위한 Mac 예제 앱의 단계별 도우미는 [분산 추론]({{ '/guide/distributed' | relative_url }}#iphone-workers-the-mac-assistant-example-app) 페이지에서 설명합니다.

설계 목표는 **원격으로 보내는 토큰을 줄이는 것**입니다. 기본적으로 로컬에서 처리하고, 에스컬레이션할 때는 컨텍스트를 압축하고, 선택적으로 명백한 비밀 정보를 가림 처리하고, 반복되는 요청은 캐시합니다.

## 토큰 절약 — 핵심
{: id="token-savings--the-headline" }

| 기법 | 효과 |
|---|---|
| 로컬 우선 라우팅 | 대부분의 턴이 기기를 벗어나지 않음 — **$0**, 전송하는 토큰 없음 |
| 선택적 컨텍스트 압축 | 원격 모델의 예산에 맞춰 컨텍스트를 줄임 — **토큰 감소, 입력에 따라 다름**(고정된 비율 없음. 이미 예산에 들어가는 컨텍스트는 변경 없이 그대로 전달됨) |
| 응답 캐시 | 반복된 요청(제공업체, 모델, 메시지, `maxTokens` 값이 같은 요청)은 메모리에서 반환됨 — **$0** |
| 개인정보(PII) 가림 처리 | 내용을 전송하기 전에 명백한 비밀 정보를 제거함. `routeAndEscalate` 메서드에서는 `EscalationPolicy.piiRedaction` 설정에 따르고(기본값은 클라우드 대상), `escalate(to:)` 메서드에서는 `redactPII: true` 인수가 있을 때만 적용됨 |
| 비용 장부(ledger) | 에스컬레이션별 토큰 및 달러 비용 집계. 가격 정보가 없는 모델은 $0이 아니라 알 수 없음으로 계산됨 |

모든 에스컬레이션은 사용 내역을 표시하는 데 필요한 정보를 반환합니다. `HybridEscalator.Result` 값에는 `providerName`, `usage`(입력/출력 토큰), `compression`(`originalTokens`, `compressedTokens`, `factor`), `redactedPIICount`, `fromCache` 속성이 있습니다. 라이브러리는 아무것도 출력하지 않습니다. 예제 앱의 Hybrid 탭은 이 값을 *‘via llama-server (local) · &lt;model&gt; · 800 in / 240 out · compressed 6000→1500 (4.0×)’* 형식으로 표시합니다.

## 로컬 제공업체 감지
{: id="detect-local-providers" }

**이 컴퓨터**에서 실행 중인 Ollama(`http://localhost:11434`), llama.cpp의 `llama-server`(`http://127.0.0.1:8080/v1`) 또는 Magnitude(`http://127.0.0.1:10100/inference/v1`)와 각 서버가 제공하는 모델을 찾습니다. 확인 요청은 의존성이 없는 `URLSession` 호출이며, 2초의 제한 시간으로 동시에 실행되고 오류를 발생시키지 않습니다(서버가 꺼져 있는 것은 정상적인 결과입니다). llama-server와 Magnitude의 정보는 `GET {base}/models` 요청으로 읽습니다. 컨텍스트 길이는 llama-server의 `meta.n_ctx_train` 또는 Magnitude의 `context_length` 값에서 가져오며, 둘 다 버전은 알려 주지 않습니다.

```swift
import TonamoxCore

let providers = await LocalProviderDetector.detectAll()
for p in providers where p.isAvailable {
    print(p.kind, p.baseURL, p.models.map(\.name))
}
```

네트워크를 검색하는 기능은 없습니다. `detectAll()`, `HybridEscalator.bestLocalTarget()`, 그리고 `targets:` 인수가 없는 `routeAndEscalate` 호출은 같은 컴퓨터에 있는 서버만 찾으며, iPhone에서 이 주소들은 iPhone 자체를 가리킵니다. 다른 컴퓨터의 서버를 사용하려면 그 주소로 확인 요청을 보내거나, `AskTargetResolver.resolve` 메서드로 대상을 만들어 `routeAndEscalate(targets:)` 메서드에 전달하십시오.

```swift
let mac = LocalProviderEndpoint(kind: .llamaServer, baseURL: URL(string: "http://192.168.1.20:8080/v1")!)
let statuses = await LocalProviderDetector.detectAll(endpoints: [mac])

let target = try AskTargetResolver.resolve(
    .local, model: "qwen3-32b", baseURL: "http://192.168.1.20:8080/v1",
    environment: ProcessInfo.processInfo.environment,
    readKey: KeychainStore.read(for:),
    localProviders: [])                           // ignored when baseURL is set
let result = try await HybridEscalator().routeAndEscalate(
    policy: EscalationPolicy(mode: .autoWithConsentMemory),   // a LAN target escalates without asking
    context: longContext, question: "What's the safest fix?",
    localAnswer: draftFromLocalModel,
    targets: [target])
```

다른 컴퓨터의 Magnitude는 Network access 설정을 켠 후에만 응답하며, 그때부터는 `Authorization: Bearer` 헤더로 키를 요구합니다. 확인 요청은 키를 보내지 않으므로 이 대상은 직접 만드십시오.

```swift
let magnitude = OpenAICompatibleProvider(
    id: "lan.magnitude", displayName: "Magnitude (Mac Studio)",
    baseURL: URL(string: "http://192.168.1.30:10100/inference/v1")!,
    apiKey: magnitudeKey)
let target = RemoteTarget(provider: magnitude, modelID: "qwen3.5:4b", origin: .localNetwork(.magnitude))
```

{: .note }
> Magnitude는 Tonamox에 포함되지 않는 별도의 데스크톱 앱입니다. 이 앱의 업데이트 확인 기능은 하드웨어 정보를 전송하며, `magnitude server setup` 명령어는 스스로 업데이트하는 백그라운드 서비스를 설치합니다. Tonamox는 사용자가 실행하는 서버와 통신할 뿐입니다.

Ollama는 `ollama.com` 서버로 전달하는 **클라우드 모델**(`deepseek-v4-pro:cloud`, `gpt-oss:120b-cloud`)도 목록에 표시합니다. 이러한 모델에는 `remoteHost` 값이 있고 `runsLocally == false` 조건이 성립합니다. `bestLocalTarget()` 메서드와 `baseURL` 인수가 없는 `AskTargetResolver.resolve` 호출은 이러한 모델을 건너뛰므로, 이들이 선택한 대상은 프롬프트를 Ollama의 클라우드로 절대 전달하지 않습니다. `baseURL` 값은 호스트만으로 분류합니다. `model:` 인수로 지정한 `:cloud` 모델을 제공하는 로컬 URL도 `.localNetwork`로 간주됩니다.

{: .note }
> iOS에서 같은 네트워크에 있는 다른 컴퓨터의 모델 서버에 연결하려면 사용자의 로컬 네트워크(Local Network) 접근 권한이 필요합니다. 앱의 Info.plist 파일에 이유와 함께 `NSLocalNetworkUsageDescription` 키를 추가하십시오. 예제 앱은 ‘Connects to a model server on your local network, such as Ollama or llama-server on your Mac.’ 문구를 사용합니다.

## 요청 에스컬레이션
{: id="escalate-a-request" }

`HybridEscalator` 타입은 원격 모델의 예산에 맞춰 컨텍스트를 압축하고, 응답 캐시를 확인하고, 답변을 스트리밍하고, 비용을 기록합니다. `routeAndEscalate` 메서드(따라서 `AgentCrew` 타입도)는 `EscalationPolicy.piiRedaction` 설정에 따라 명백한 비밀 정보와 개인정보(PII)를 가림 처리합니다. 기본값(`.cloudOnly`)은 클라우드 대상에, `.allTargets` 값은 모든 대상에 적용되며, `.never` 값은 어떤 대상에도 적용되지 않습니다. `escalate(to:)` 메서드는 `redactPII: true` 인수가 있을 때만 가림 처리합니다.

```swift
import TonamoxCore

let escalator = HybridEscalator()

// Route by policy: stays local, or escalates / asks consent per the router's rules.
let result = try await escalator.routeAndEscalate(
    policy: EscalationPolicy(mode: .askEachTime, allowCloud: true),
    context: longContext,
    question: "What's the safest fix?",
    localAnswer: draftFromLocalModel,   // enables the low-confidence trigger
    consent: myConsentGate              // presents the payload + projected cost
) { partial in
    // cumulative tokens — same contract as Tonamox.stream()
}

if let result {
    print(result.answer)
    print(result.usage as Any, result.compression.factor, result.fromCache)
} // nil → the router kept it local; a declined offer (by default, any over the cap) throws TonamoxError.escalationDeclined
```

라우터(`EscalationRouter`)는 순수한 결정 함수입니다(규칙 R1–R7). 크기 초과가 발생하거나 로컬 답변의 신뢰도가 낮은 경우가 아니면 로컬에서 처리합니다(민감한 도메인은 후자의 기준만 높입니다).

- `localAnswer` 인수가 없으면 크기 초과만 트리거가 될 수 있습니다. 추정한 프롬프트 크기가 `localContextWindow` 값(기본값 8192)의 90 %를 초과하는 경우입니다.
- 이 인수가 있으면 크기는 확인하지 않습니다. 답변이 40자 미만이거나, 거부 표현을 포함하거나(영어는 ‘I can't’, ‘as an AI’ 등, 스페인어는 ‘no sé’, ‘no puedo’, ‘como modelo de lenguaje’ 등이며, 악센트가 없는 ‘no se’는 해당하지 않음), `.security` / `.medicine` 도메인에서 120자 미만이면 신뢰도가 낮은 것으로 간주합니다.
- 클라우드 대상은 항상 앱의 `ConsentGate`에 제안되며, 알리지 않고 에스컬레이션하는 일은 없습니다. 묻지 않고 에스컬레이션하는 것은 `.autoWithConsentMemory` 모드에서 로컬 네트워크 대상뿐입니다.
- `costCapUSDPerSession` 값은 세션에서 이미 쓴 비용(`CostLedger.sessionCostUSD`)에 현재 요청의 예상 비용을 더한 값과 비교합니다. 예상 비용은 전송하는 내용의 추정 토큰 수(시스템 프롬프트와, 압축하고 가림 처리한 사용자 메시지)와 `maxTokens` 값에 장부의 가격을 적용한 것입니다. 크기 초과 여부는 여전히 압축하지 않은 프롬프트를 기준으로 판단합니다. 한도를 초과하면 라우터는 `.costCapped` 이유로 제안하고, 기본 `ConsentGate.requestConsent(target:preview:offer:)` 구현은 이를 거부하며, `routeAndEscalate` 메서드는 아무것도 보내지 않고 `TonamoxError.escalationDeclined` 오류를 발생시킵니다. 예산을 표시하고 사용자가 한도를 넘길 수 있게 하려면 이 메서드를 구현하십시오. 로컬 네트워크 대상처럼 예상 비용이 $0이면 한도에 절대 걸리지 않습니다.
- 클라우드 대상의 가격이 장부에 없으면 라우터는 `.costUnknown` 이유로 제안하며, 제안의 `projectedCostUSD` 값은 `nil`입니다. 가격 정보가 있고 한도 이내인 요청도, 세션에 가격을 알 수 없는 호출이 있는 동안에는(`unpricedRecordCount > 0`) 같은 이유로 제안됩니다. 이 경우 세션에서 쓴 비용을 알 수 없기 때문입니다.
- 첫 번째 후보만 시도합니다. 이 컴퓨터에서 llama-server, Ollama 또는 Magnitude가 실행 중이면 그 서버이고, 그렇지 않으면 처음 발견된 클라우드 키(Anthropic, OpenAI, Gemini 순)이며, `targets:` 인수를 전달한 경우에는 그 첫 번째 항목입니다. HTTP 429처럼 이 대상에서 발생한 오류는 호출한 쪽에 전달되며, 다음 대상으로 넘어가지 않습니다.

### 동의 절차에 전달되는 실제 전송 내용
{: id="consent-sees-the-exact-payload" }

`routeAndEscalate` 메서드는 요청을 한 번만 만듭니다. `policy.piiRedaction` 설정에 따라 가림 처리하고, 대상의 컨텍스트 창에 `policy.keepRatio` 비율을 적용하고 `maxTokens` 값을 뺀 크기(최소 256토큰)까지 컨텍스트를 압축한 다음, 그 `EscalationPayload` 값을 `offer.payload` 속성으로 게이트에 전달합니다. `offer.projectedCostUSD` 값은 이 전송 내용(`payload.estimatedInputTokens` 및 `maxTokens` 값)을 기준으로 계산합니다. 승인하면 두 번째 압축 없이 정확히 그 메시지와 `maxTokens` 값이 전송됩니다. 이번 앱 세션에서 같은 제공업체와 모델이 동일한 전송 내용에 이미 답변했다면, 그 답변을 `ResponseCache`에서 가져오며 아무것도 전송하지 않습니다. 직접 만든 흐름에서 동의를 요청하려면 같은 작업을 두 단계로 수행하십시오.

```swift
let escalator = HybridEscalator()
let payload = escalator.preparePayload(
    for: target, systemPrompt: system, context: longContext, question: prompt,
    keepRatio: policy.keepRatio, redactPII: policy.redactsPII(for: target))
// Show payload.messages and payload.redactedPIICount; on approval:
let result = try await escalator.escalate(payload, to: target)
```

`escalate(to:context:question:…)` 메서드는 `keepRatio` 값을 0.5로 고정하여 `preparePayload` 메서드를 호출한 다음 `escalate(_:to:)` 메서드를 호출하는 것과 같습니다. 정책, 동의, 비용 한도를 확인하지 않습니다.

### 사용자가 요청한 전송
{: id="a-send-the-user-asked-for" }

`routeAndEscalate` 메서드는 대상을 스스로 선택하고 트리거가 작동하지 않으면 로컬에서 처리하므로, ‘Ask a bigger model’ 같은 버튼이나 사용자가 직접 선택한 실행 엔진에는 맞지 않습니다. 이러한 전송은 `EscalationRouter.decideUserRequested` 메서드로 결정하고, 비용은 실제로 보낼 내용을 기준으로 계산하십시오.

```swift
let ledger = CostLedger.shared
let payload = HybridEscalator(ledger: ledger).preparePayload(
    for: target, systemPrompt: system, context: "", question: prompt,
    keepRatio: policy.keepRatio, redactPII: policy.redactsPII(for: target))
let decision = EscalationRouter.decideUserRequested(RoutingInput(
    policy: policy, hasCandidateTarget: true, candidateIsCloud: !target.isLocalNetwork,
    online: NetworkMonitor.shared.isOnline,
    projectedCostUSD: ledger.projectedCost(
        target: target, inputTokens: payload.estimatedInputTokens, maxOutput: payload.maxTokens),
    sessionSpentUSD: ledger.sessionCostUSD, unpricedRecordCount: ledger.unpricedRecordCount))
// .refuse(_): send nothing. .ask(reason:): show the payload and ask. .send: escalate(payload, to: target).
```

순서는 다음과 같습니다. 모드가 ‘끔’이면 거부합니다. 클라우드 대상은 `allowCloud` 설정이 없거나(직접 선택한 대상은 `candidateTargets`로 걸러진 적이 없음) 네트워크가 없으면 거부합니다. 가격 정보가 있는 요청이 `costCapUSDPerSession` 한도를 넘게 되면 거부합니다(한도와 정확히 같으면 허용되며, $0인 로컬 네트워크 요청에는 한도가 절대 적용되지 않음). 클라우드 대상에 가격 정보가 없거나 세션에 가격을 알 수 없는 기록이 있으면 `.costUnknown` 이유로 묻습니다. 그 밖의 경우 ‘매번 묻기’ 모드는 묻고, ‘로컬 네트워크는 자동, 클라우드는 묻기’ 모드는 클라우드이면 묻고 로컬 네트워크이면 전송합니다. 예제 앱들은 이 결정, 동의 시트, 전송을 `RemoteEscalation` 타입(`Sources/TonamoxExample/CommonUI`)으로 감싸서 사용합니다.

## 클라우드 대상(BYOK)
{: id="cloud-targets-byok" }

`HybridEscalator.cloudTargets(allowCloud:)` 메서드는 키체인의 키로 클라우드 대상을 만듭니다. `cloud.anthropic`(`AnthropicProvider`, 기본 모델은 `RemoteTarget.defaultAnthropicModel`, `claude-sonnet-5-5`), `cloud.openai`(OpenAI, `RemoteTarget.defaultOpenAIModel`, `gpt-4o`), `cloud.gemini`(`RemoteTarget.gemini(apiKey:model:)`, `RemoteTarget.defaultGeminiModel`, `gemini-3.5-flash-lite`, 다른 모델을 사용하려면 `geminiModel:` 인수를 전달) 순서이며, 각 대상은 해당 키가 저장되어 있을 때만 만들어집니다. 키는 키체인에 저장되며 소스 코드, 파일, 로그에는 절대 저장되지 않습니다. 키는 한 번만 저장하면 됩니다(예: 설정 화면에서 `try KeychainStore.save(key, for: "cloud.openai")` 호출). iOS, macOS, visionOS에서 작동합니다.

**Gemini**는 Google의 OpenAI 호환 엔드포인트(`https://generativelanguage.googleapis.com/v1beta/openai/`, 아직 베타)를 통해 사용하며, 키를 Bearer 토큰으로 보냅니다. `temperature` 값은 보내지 않고(Google이 2026-07-21에 지원 중단 예정으로 지정함), 컨텍스트 길이는 알 수 없음으로 두며(이 경우 압축기는 예산을 8192토큰으로 잡음), 내장된 가격 정보가 없으므로 라우터는 `.costUnknown` 이유로 제안합니다. `retentionNote` 속성에는 무료 등급의 약관이 명시되어 있습니다. Google은 프롬프트와 응답을 제품 개선에 사용할 수 있고 사람 검토자가 이를 읽을 수 있으며, EEA, 영국 또는 스위스에서 제공하는 앱은 유료 키만 사용할 수 있습니다. Gemini가 스트리밍하는 모든 청크에서 사용량을 보고하는 경우, 합산하지 않고 마지막으로 완전하게 보고된 값을 사용합니다. 스트림에 오류 이벤트(Gemini가 할당량 및 요청 빈도 제한에 대해 보내는 `data: {"error":{"code","message"}}`)가 있으면 호출은 `TonamoxError.remoteFailed` 오류로 실패하므로, 일부만 받은 답변은 절대 캐시되지 않습니다. GitHub Copilot은 제공업체가 아닙니다. 공식 OpenAI 호환 대화 API가 없기 때문입니다(Copilot의 SDK는 에이전트 세션만 실행함).

**앱 간 키 공유.** iOS(및 visionOS)에서 `TonamoxSharedStorage.configure(appGroup:)` 메서드가 App Group을 적용하면([앱 간 저장 공간 공유]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group) 참고), `KeychainStore` 타입은 그룹의 키체인 접근 그룹을 사용하므로 그룹의 모든 앱이 같은 클라우드 키와 Hugging Face 토큰을 읽습니다.

- `save` 메서드는 그룹에 저장합니다.
- `configure` 호출 시 앱의 기존 항목(서비스 `dev.auralocal.remote`)을 그룹으로 한 번 복사하며, 앱 전용 사본은 이전 빌드를 위해 남겨 둡니다. 기기가 잠겨 있으면 복사를 미루고, iOS에서는 앱이 포그라운드로 돌아올 때 다시 시도합니다. 복사가 완료되면 다시 실행되지 않으므로(`UserDefaults.standard`의 플래그로 표시), 다른 앱이 삭제한 키가 다시 복사되지 않습니다.
- 복사가 완료된 후 `read` 및 `hasKey` 메서드는 그룹에서만 찾습니다. 그 전에는 앱이 가진 다른 접근 그룹에서도 찾습니다. 따라서 한 앱에서 지운 키는, 다른 앱의 앱 전용 사본이 여전히 남아 있더라도 모든 앱에서 사라집니다.
- `delete` 메서드는 앱이 접근할 수 있는 모든 사본, 즉 그룹의 사본과 자신의 앱 전용 사본을 제거하며, 다른 앱의 앱 전용 사본은 제거하지 않습니다.
- `hasKey` 메서드는 항목의 속성만 읽으며, 비밀 값은 절대 읽지 않습니다.

macOS에서는 달라지는 것이 없습니다. 항목은 접근 그룹이 없는 로그인 키체인에 그대로 있으므로, 앱이 만든 항목을 다른 앱이나 `tonamox` CLI가 읽으면 macOS가 허용 여부를 물을 수 있습니다.

{: .note }
> GitHub는 2026-07-30에 GitHub Models 서비스를 종료했습니다. `OpenAICompatibleProvider.gitHubModels(apiKey:)` 메서드와 `gitHubModelsModel:` 인수를 받는 `cloudTargets` 오버로드는 `unavailable` 상태이며(대체 API의 이름을 알려 주는 컴파일 오류 발생), `cloudTargets` 메서드는 더 이상 `cloud.github-models` 키체인 계정을 읽지 않습니다. 이미 저장된 키는 `KeychainStore.delete(for: "cloud.github-models")` 호출로 삭제할 때까지 남아 있습니다(예제 앱의 Hybrid 설정에 이를 위한 버튼이 있음).

## 대상 하나 선택(`AskTargetResolver`)
{: id="pick-one-target-asktargetresolver" }

한 번만 질문하는 경우, `AskTargetResolver.resolve` 메서드는 선택한 제공업체를 하나의 `RemoteTarget` 값으로 바꿉니다. `tonamox ask` 명령어가 사용하는 메서드이며, 순수 함수입니다. 환경 변수, 키체인 읽기 함수, 감지된 로컬 제공업체를 직접 전달하므로 자체적으로는 I/O를 수행하지 않습니다.

```swift
import TonamoxCore

let target = try AskTargetResolver.resolve(
    .auto,                                        // .auto / .local / .openAI / .anthropic / .gemini
    environment: ProcessInfo.processInfo.environment,
    readKey: KeychainStore.read(for:),            // read only for .openAI / .anthropic / .gemini
    localProviders: await LocalProviderDetector.detectAll())
let result = try await HybridEscalator().escalate(
    to: target, context: "", question: prompt, redactPII: !target.isLocalNetwork)
```

`baseURL:` 인수가 없으면 `.auto` 및 `.local` 값은 llama-server를 반환하고, 없으면 Ollama를, 그것도 없으면 Magnitude를 반환하며, 클라우드 대상은 절대 반환하지 않습니다. 실행 중인 서버가 없으면 `AskTargetResolver.Failure.noLocalProvider` 오류를 발생시킵니다. `.openAI` / `.anthropic` 값은 `OPENAI_API_KEY` / `ANTHROPIC_API_KEY` 환경 변수에서 키를 가져오고, 없으면 키체인에서 가져옵니다. `.gemini` 값은 `GOOGLE_API_KEY`, 없으면 `GEMINI_API_KEY`, 그것도 없으면 키체인의 `cloud.gemini` 항목에서 가져옵니다. 키가 없으면 각각 `.missingAPIKey` 오류를 발생시킵니다. `baseURL:` 인수는 (`model:` 인수와 함께) 모든 OpenAI 호환 서버를 대상으로 지정합니다. 루프백 또는 사설 네트워크 호스트의 출처는 `.localNetwork(.llamaServer)`, 그 밖의 호스트의 출처는 `.cloud`가 됩니다. 각 `Failure` 값에는 다음에 해야 할 일을 알려 주는 `errorDescription` 속성이 있습니다.

## 단계별 에스컬레이션(에이전트 오케스트레이션)
{: id="per-step-escalation-agent-orchestration" }

에스컬레이션은 최종 답변에만 적용되는 것이 아닙니다. `AgentCrew` 파이프라인에서 Architect 단계의 로컬 초안은 `routeAndEscalate(localAnswer:)` 메서드를 거치며, 부실해 보일 때만 에스컬레이션됩니다. Extractor, Reviewer, Reporter 단계는 항상 로컬에서 실행됩니다. 이 과정은 같은 동의 및 비용 처리 구조를 재사용하며, 정책의 `piiRedaction` 설정과 관계없이 로컬 네트워크를 포함한 모든 대상에 가림 처리를 적용합니다(`EscalationPolicy.forTaskEgress`). 문제가 있으면 안전한 쪽으로 처리합니다(fail-closed). 오류가 발생하거나, *로컬 유지* 결정이 나거나, 추론(reasoning)을 제외한 답변이 비어 있으면 로컬 초안을 유지합니다. 추론 내용은 보고서에 절대 포함되지 않습니다. 대상은 기본 감지 기능에서 가져오므로, 같은 컴퓨터의 llama-server, Ollama 또는 Magnitude 서버나 클라우드 키로만 에스컬레이션합니다.

Reviewer의 메모는 컨텍스트로 전달되며, 구분자로 감싸 신뢰할 수 없는 데이터로 표시하고 대상의 예산에 맞춥니다. 실행 중에 읽은 내용에 따라 에스컬레이션이 제한됩니다.

- 도구가 문서 구절, 불러온 이전 턴 또는 웹 텍스트(또는 실패한 검색의 메시지)를 반환하면 그 실행은 오염된(tainted) 것으로 표시됩니다. 이후에는 `.autoWithConsentMemory` 모드의 로컬 네트워크 서버에 대해서도 제안만 하고 자동으로 보내지 않습니다. Extractor는 실행할 때마다 `queryDocuments` 및 `recallPastTasks` 도구를 호출하도록 지시받으므로, 일치하는 문서나 이전 실행이 있으면 이 모드에서는 매번 묻고, 기본 `DenyingConsentGate`는 로컬 초안을 유지합니다.
- 웹 텍스트와 함께 문서 또는 불러온 이전 턴을 읽은 실행은 절대 에스컬레이션하지 않으며, 아무에게도 묻지 않습니다. 동의는 경계(boundary)로 간주하지 않습니다.

재사용할 수 있는 파이프라인은 **`TonamoxAgents`** 모듈에 있습니다(iOS 27 / macOS 27 / visionOS 27 및 Xcode 27 SDK 필요).

```swift
import TonamoxAgents

let crew = AgentCrew(store: .shared, library: .shared)
// Inject the escalation policy + consent gate; the Architect step escalates when weak.
await crew.run(topic: "Q3 security posture", policy: policy, consent: myConsentGate)
```

에이전트는 읽기 전용 FoundationModels 도구 세 개를 호출합니다. `queryDocuments`(Extractor 및 Reviewer), `readAgentMemory`(이번 실행의 앞선 출력), `recallPastTasks`(이전 `AgentCrew:` 실행의 턴)입니다. `queryDocuments` 도구는 `DocumentLibrary.search(_:topK:)` 메서드를 사용하므로, 라이브러리를 열고 임베딩 제공자를 설정해야 하지만 GGUF 또는 MLX 모델을 로드할 필요는 없습니다. 메모리에 있는 모델은 Apple Intelligence뿐입니다. 도구는 결과를 1~4개 요청하며, 개수는 이 범위로 제한됩니다. 도구의 내용은 유니코드 스칼라 1,200개(구분자를 포함하면 약 1,500개)로 제한됩니다. 문서 제목이나 작업 주제를 스칼라 60개로 자른 각 결과가 같은 분량을 받아 모든 결과가 표시되며, 그래도 더 긴 내용은 가운데를 잘라냅니다. 내용은 신뢰할 수 없는 데이터로 표시하여 구분자로 감쌉니다(이스케이프, 보이지 않는 문자, 이체 선택자(variation selector)를 제거하고 무작위 경계 줄을 사용함). 각 크루 단계에는 고정된 도구 집합(`CrewToolbox`)이 주어집니다.

웹 검색은 호스트 앱이 `run(..., webSearch: WebSearchConfiguration(source:approver:))` 인수를 전달하지 않으면 꺼져 있습니다. 전달하면 Extractor와 Reviewer는 검색어만 받는 `searchWeb` 도구도 사용할 수 있습니다. 실행마다 `WebSearchSession` 하나를 만들므로, 호스트 앱의 `WebSearchApprover`는 첫 번째 검색에서 한 번 요청을 받고, 승인된 허용량(allowance)을 모두 사용했을 때만 다시 요청을 받습니다. 거부하면 그 실행 전체에 적용됩니다. 각 검색은 결과를 최소 두 페이지 요청하고(소스에 한 페이지만 있을 수도 있음) 이를 검색 1회로 계산하며, 구분자로 감싼 신뢰할 수 없는 텍스트를 반환합니다. 모든 검색은 `WebSearchLog` 값으로 실행의 메모리에 기록되고 `crew.webSearchLog` 속성에 게시됩니다. Tonamox는 실제 소스로 본인의 키가 필요한 `BraveWebSearchSource`([웹 검색(Brave)]({{ '/guide/web-search' | relative_url }})) 하나와 테스트용 `ScriptedWebSearchSource`를 제공합니다. [웹 검색]({{ '/api/core' | relative_url }}#web-search) 섹션을 참고하십시오.

Tonamox Remote 예제 앱(TonamoxTerminal)에는 **대화에 추가** › **설정** 안에 **웹 검색** 스위치가 있으며, 기본값은 끔입니다. 이 스위치는 앱에 웹 검색 소스가 있을 때만 표시되며, 읽을 때마다 소스를 결정합니다. **제공업체** 화면에 Brave Search API 키를 저장했으면 `BraveWebSearchSource`([웹 검색(Brave)]({{ '/guide/web-search' | relative_url }}))를 사용합니다. 키가 없으면 릴리스 빌드에는 소스가 없고, DEBUG 빌드는 기기에서 예시 결과를 생성하는 `ScriptedWebSearchSource`(이름은 ‘시뮬레이션(DEBUG)’)를 사용합니다. 스위치를 켜면 입력한 메시지마다 먼저 ‘웹을 검색하겠습니까?’ 화면이 열립니다. 이 화면은 소스, 기기에서 나갈 정확한 검색어(`WebSearchApprovalRequest.query`), 검색당 페이지 수, 한 번의 승인에 포함되는 검색 횟수, 소스의 외부 전송 안내를 보여 줍니다. **검색** 버튼을 누르면 턴은 `WebSearchLimits.chatTurn` 한도(검색 1회, 결과 2페이지)로 `WebSearchTurn.run` 메서드를 실행합니다. 렌더링된 신뢰할 수 없는 결과는 사용자 메시지의 질문 앞에 들어가고 시스템 프롬프트에는 절대 들어가지 않습니다. 대화 내용에는 무엇을 어느 소스로 보냈는지, 몇 페이지를 가져왔는지, 모델에 결과 몇 개와 어떤 호스트가 전달되었는지 표시됩니다(`WebSearchDigest.shownResults`, 최대 6개이며, 소스가 더 많이 반환하면 ‘결과 20개 중 6개’로 표시). 검색 후에 중단된 턴에는 결과를 사용하지 않았다고 표시됩니다. **검색 안 함** 버튼을 누르거나, 검색에 실패하거나, 검색어가 비어 있으면 웹 검색 결과 없이 답변하고 그 사실을 표시합니다. 스위치가 꺼져 있으면 아무것도 묻지 않으며 소스를 절대 호출하지 않습니다. 테스트 모드의 질문, **컴퓨터 출력 붙여넣기** 턴, 이미지 턴, 능력 테스트는 절대 웹을 검색하지 않습니다.

웹 검색 결과에는 모델을 노린 지시가 들어 있을 수 있으므로, 대화에는 결정적(deterministic) 보호 장치가 추가되어 있습니다.

- **웹 표시.** 프롬프트에 검색 결과가 포함된 답변은 자신의 `TerminalEntry`에 `WebTurnMark` 값을 저장합니다(`webOrigin`). 이 값은 답변의 텍스트가 아니라 항상 `WebSearchTurnResult.searched(.results, _)` 값을 기준으로 설정됩니다. 네트워크 티켓으로 추적된 **컴퓨터 출력 붙여넣기** 턴은 해당 줄의 표시를 이어받습니다. 그 밖의 붙여넣기는 안전한 쪽으로 처리합니다(fail-closed, `PasteWebInheritance.webOrigin(command:replies:)`). 해당 명령어를 제안한 답변 중 표시가 있는 가장 최근 답변의 표시를 사용하고, 없으면 세션에서 표시가 있는 가장 최근 답변의 표시를 사용합니다. 클립보드 붙여넣기나 오래된 캡처로는 출력의 출처를 전혀 증명할 수 없기 때문입니다. 그 턴의 답변에도 표시가 붙으므로 표시는 계속 이어집니다. 앱이 만든 캡처 줄에는 표시가 붙지 않습니다. 표시가 있는 답변에는 ‘웹 검색 결과를 사용한 답변’ 문구가 표시되며, 본문과 추론 텍스트를 선택할 수 없습니다.
- **보낼 때마다 확인.** 표시가 있는 답변의 각 줄에는 ‘웹 검색 결과 기반’ 문구가 표시되며, 처음을 포함하여 **USB로 입력**, Bluetooth 키보드, **붙여넣기용으로 복사** 버튼을 누를 때마다 확인을 요청합니다. `WebTurnMark.matches(command:)` 메서드는 그 줄의 호스트, URL 또는 패키지가 검색 결과에는 있고 질문에는 없을 때 ‘일치하는 결과: [n] (host)’ 문구를 추가할 뿐입니다. 데이터를 업로드하거나, 다른 호스트로 복사하거나, `nc`/`ncat`/`socat` 연결을 열거나, `ssh host command` 형식으로 실행하거나, 패키지를 설치하거나(pip, uv, pipx, uvx, npm, npx, yarn, pnpm, pnpx, bun, bunx, brew, gem, cargo, go), 키체인을 읽거나, 격리(quarantine) 플래그를 제거하는 줄(`RiskyCommandRules.egress(_:)`, `EgressRule`)은 모든 턴에서 같은 방식으로 확인을 요청합니다. 두 경우 모두 `OutgoingLine`에 있는 `LineCaution` 값이며 원래 줄만으로 계산하므로, 앱이 직접 붙이는 `| curl --data-binary @-` 끝부분 때문에 확인을 요청하는 일은 없습니다. 이 값은 `RiskyRule` 전송용 ID가 아니므로 Mac 도우미는 이를 볼 수 없습니다. 따라서 iPhone이 보내기 전에 다시 확인하며, `KeyboardTypingPlan.make` 및 `ClipboardCopyPlan.make` 메서드는 주의 사항이 해당 대화상자에서 확인되지 않은 줄을 거부합니다. 명령어 줄은 선택할 수 없으므로, 편집 메뉴의 복사와 공유로 대화상자나 클립보드 만료를 건너뛸 수 없습니다.
- **오프라인 Markdown.** 모든 답변은 `OfflineStructuredText` 뷰로 그리며, 이 뷰의 Textual 이미지 및 이모지 로더는 네트워크나 디스크에 절대 접근하지 않습니다. `![x](https://…)` 구문은 ‘[이미지 로드 안 됨: x]’ 텍스트로 표시되고 아무것도 가져오지 않습니다. 링크는 계속 무시됩니다. `StructuredText`를 직접 사용하는 뷰가 있으면 키트 테스트(`StructuredTextWrapperLintTests`)가 실패합니다.
- **안전 필터가 없는 모델.** ‘수정됨: 안전 필터 없음’ 표시가 있는 모델(또는 `ModifiedModelHeuristic`에서 해당한다고 판정한 원격 모델 ID)을 선택하면 턴은 절대 웹을 검색하지 않습니다. 저장된 스위치 설정은 유지되며, 해당 행에 이유가 표시됩니다. 결과는 검색을 시작한 모델에만 전달됩니다(`WebSearchChatPolicy.mayAnswerWithResults`). 검색 중에 모델을 전환하면 안내를 표시하고 턴을 버립니다.

알려진 한계는 다음과 같습니다. 표시가 없는 답변의 본문은 계속 선택할 수 있습니다. 코드 펜스로 감싼 셸 블록 밖의 명령어는 줄로 처리되지 않습니다(표시가 있는 답변에서는 배너만 표시됨). 답변을 다른 Markdown 앱에 붙여넣으면 그 앱에서 이미지를 로드할 수 있습니다. **컴퓨터 출력 붙여넣기** 내용의 제어 토큰은 GGUF에서만 이스케이프 처리됩니다. 자연어로 모델을 설득하는 시도는 어떤 결정적(deterministic) 장치로도 막지 못합니다.

## 오케스트레이션(미리보기)
{: id="orchestration-preview" }

TonamoxCore에는 단계를 로컬 실행 엔진에서 실행하고 필요할 때 원격 실행 엔진으로 넘기는 하나의 작업을 위한 구성 요소가 있습니다. Tonamox Remote 예제 앱은 이를 [작업 모드](#task-mode-in-tonamox-remote)에서 사용합니다. 이 구성 요소는 가짜(fake) 구현으로, 그리고 시뮬레이터에서는 스크립트로 정해 둔 응답을 반환하는 원격 구현으로 실행해 보았습니다. 실제 로컬 모델이나 실제 제공업체로는 아직 실행하지 않았습니다.

- **`TaskContextStore`** 액터(actor)는 작업의 `TaskEntry` 값을 보관합니다. 각 항목에는 `Provenance`(`.user`, `.local`, `.remote`, `.tool`, `.web`) 및 `EntryLabels`(`Trust`, `Sensitivity`) 값이 있습니다. `.web` 항목이나 `ToolClass`에 속하지 않는 도구의 항목은 호출하는 쪽에서 무엇을 전달하든 신뢰할 수 없는 것으로 처리되며, `.documents` 및 `.recall` 항목은 비공개입니다. 단계의 출력(`addOutput`)은 그 단계가 읽은 모든 항목의 레이블을 합친 값을 갖습니다. 레이블의 등급은 올라가기만 하므로, 비공개 항목의 요약은 계속 비공개입니다.
- **`TrifectaGuard`** 타입은 신뢰할 수 없는 항목과 비공개 항목을 함께 읽으면서 `EgressChannel`(원격 실행 엔진, 웹 검색, 쓰기 채널)이 있는 단계를 거부합니다. 이 검사는 계획 시점에 실행되고(`OrchestrationPlan.validate(sources:)`, 레이블을 단계마다 이어서 전달), 모든 단계 직전에 다시 실행됩니다. 예외를 지정할 수 없습니다. 동의 시트는 경계로 간주하지 않습니다.
- **`EgressPlanBuilder.build`** 메서드는 한 단계가 보내는 항목을 `EgressPlan` 값으로 만듭니다. 신뢰할 수 없는 항목과 비공개 항목이 함께 있으면 거부하고, 크기를 계산하기 전에 가림 처리하고, `EngineBudget`(`contextWindow × keepRatio − answerTokens`, 최소 256토큰)을 항목들에 나누어 배정합니다. 신뢰할 수 있는 항목은 줄이고, 신뢰할 수 없는 항목은 하나씩 따로 크기를 맞추고 구분자로 감싸므로, 압축 과정에서 경계 줄이 빠지는 일은 없습니다. 줄인 한국어 또는 중국어 항목은 글자 하나하나를 토큰 하나로 계산하므로 배정된 예산보다 적게 사용합니다. `payload` 값은 정확한 요청입니다. `manifest` 값은 항목별로 전체를 보냈는지, 줄였는지, 생략했는지, 구분자로 감쌌는지, 가림 처리한 곳이 몇 개인지 알려 줍니다.
- **`CircuitBreakerRegistry`** 타입은 제공업체와 모델마다 `CircuitBreaker` 하나를 메모리에 보관합니다. 60초 안에 네트워크 실패(오프라인, 시간 초과, 연결할 수 없는 호스트, 429, 5xx)가 3회 발생하면 120초 동안 회로를 열어 요청을 차단하고, 시험 호출(probe)이 실패하면 그 시간을 두 배로 늘리며 최대 600초까지 늘어납니다. 취소, 동의 거부, 401/402/403은 계산하지 않습니다. 이 기준값은 다른 프로젝트에서 가져온 것이며 여기에서 측정하지 않았습니다.
- **`TaskOrchestrator`** 타입은 `OrchestrationPlan`(`PlanStep`: 역할, `EngineChoice`, `InputSelector` 목록, 허용된 `ToolClass` 목록, `allowsEgress`)을 실행합니다. 로컬 단계는 직접 구현한 `StepExecutor`를 거칩니다. `RoutingRuleTable.standard`(처음 일치하는 규칙을 적용)는 이미지 단계와 `.local` 단계를 로컬에서 처리하고, 트리거가 작동한 오염된 단계나 크기를 초과한 단계는 제안만 하며, 부실한 로컬 초안이나 `EscalationTrigger`가 작동한 초안은 전체 기록이 아니라 항상 `EgressPlan` 컨텍스트만 담아 `routeAndEscalate` 메서드로 넘깁니다. `TaskTally` 값은 작업의 원격 호출을 나열하며, 캐시에서 가져온 호출은 비용 0으로 표시합니다. 출력이 나오기 전에 실패하거나 중단된 `offerStep` 호출은 장부에 기록이 없지만, 비용을 알 수 없는 호출로 목록에 포함됩니다.
- **`EscalationTrigger`** 행은 표준 테이블의 마지막에 있으며, 코드에서 문제가 감지되면 확신하는 초안도 부실한 초안으로 처리합니다. 텍스트에 실패했다는 표현이 있는 경우(‘no pude’, ‘failed to’ 등, `.suspiciousDone`), 같은 텍스트가 세 번째 나온 경우(`.repeatedState(3)`), 네 단계 연속으로 새 텍스트가 추가되지 않은 경우(`.noProgress(4)`), 열 단계가 지난 경우(`.reviewEvery(10)`)입니다. 결정은 여전히 정책이 내립니다. `.autoWithConsentMemory` 모드에서 오염되지 않은 단계는 묻지 않고 로컬 네트워크 서버로 전송됩니다. 검사를 건너뛰는 단계(`.local`, 이미지, 크기 초과)에서 횟수에 도달하면, 검사하는 다음 단계에서 적용됩니다. 이 횟수는 초깃값이며 측정한 값이 아닙니다. `RoutingVerdict.firedTrigger` 속성은 작동한 트리거를 알려 줍니다.
- **`offerStep`** 메서드(`TaskOrchestrator`)는 원격으로 실행하도록 계획된 단계에 사용합니다. 로컬 초안과 라우팅 테이블은 없지만 보호 검사, 정책, 비용 한도, 회로 차단기는 그대로 적용되며, 이를 통과한 모든 호출에서 게이트에 묻습니다. `.autoWithConsentMemory` 모드의 로컬 네트워크도 마찬가지입니다. 이 메서드는 기기에서 아무것도 실행하지 않습니다. `RemoteStepResult` 값은 단계의 결과가 `.sent`, `.kept`(이유 포함), `.stopped` 중 무엇인지와 청구된 내용을 알려 줍니다.
- **`TaskConsentGate`** 프로토콜은 호출 전에 매니페스트를 포함한 `EgressPlan` 전체와 오염 여부를 전달받으며, 아무에게도 묻지 않았다고 응답할 수 있습니다. `AllowanceConsentGate` 타입은 직접 만든 게이트를 감쌉니다. 오염되지 않은 첫 번째 호출은 토큰과 비용의 허용량을 요청하고, 같은 대상에 대한 이후 호출은 허용량에 들어가면 묻지 않고 전송되며, 들어가지 않으면 다시 묻습니다. 오염된 호출은 항상 개별적으로 묻습니다. 작업마다 게이트를 하나씩 사용하십시오.
- **`TaskRun`** 타입은 `TaskTemplate`(계획과, 원격 단계가 답변을 받지 못했을 때 할 일)을 실행하고 `TaskRunResult` 값을 반환합니다. 이 값에는 종료 방식, 마지막으로 완료된 출력, 단계마다 하나씩 있는 `TaskStepRecord`, 원격 호출 집계, 실행 기록이 들어 있습니다. `.draftAndReview` 템플릿은 기기에서 초안을 작성하고 원격에서 초안을 교정합니다. 전송하지 않으면 초안이 답변이 됩니다. `.diagnoseOutput` 템플릿은 붙여넣은 출력에서 기기가 내용을 추출하고 원격에서 추출 결과를 설명합니다. 전송하지 않으면 그 단계도 기기에서 실행합니다. 중단한 경우에는 절대 대체 단계를 시작하지 않습니다.
- **`RunTrace`** 타입은 목표, 단계, 실행 엔진 호출(호출 ID, 시스템 프롬프트, 보고된 경우에만 사용량), 외부 전송 매니페스트, 사용자의 판정을 메모리에 기록합니다. `RunTraceExporter.export(_:to:)` 메서드는 `steps.jsonl` 및 `review.json` 파일을 쓰며, 가능한 범위에서 가림 처리합니다(이스케이프와 보이지 않는 문자, `PIIRedactor` 패턴, IPv4). 경로, 사용자 이름, 호스트 이름, 알려지지 않은 형식의 토큰은 가림 처리되지 않습니다.

오염된 요청은 묻지 않고 전송되는 일이 없습니다. `routeAndEscalate(tainted: true)` 및 `RoutingInput.isTainted` 설정은 `.autoWithConsentMemory` 모드의 로컬 네트워크 `.escalate` 결정을 `.offer`로, `.send` 결정을 `.ask`로 바꿉니다. 둘 다 기본값은 `false`입니다.

기본 동작은 다음과 같습니다. 작업의 외부 전송은 로컬 네트워크 서버를 포함한 모든 대상에 대해 가림 처리합니다(`EscalationPolicy.forTaskEgress`). 웹에서 얻은 항목은 비공개 항목이 없는 단계에서만 원격 실행 엔진에 전달되며, 절대 자동으로 전달되지 않습니다. 실행 기록은 메모리에만 있으며 내보낼 때만 파일로 씁니다. 작업 상태는 메모리에만 있습니다.

아직 구현되지 않은 것은 원격 플래너와 작업 단계의 평가입니다(`RunTrace` 타입은 판정을 받을 수 있지만, 판정을 기록하는 앱은 없음).

### Tonamox Remote의 작업 모드
{: id="task-mode-in-tonamox-remote" }

입력창의 **작업** 칩은 메시지를 하나의 답변 대신 두 단계 작업으로 바꿉니다. 직접 입력한 텍스트는 `.draftAndReview` 템플릿을, **컴퓨터 출력 붙여넣기** 내용은 `.diagnoseOutput` 템플릿을 실행합니다. 첫 번째 단계는 항상 선택한 모델에서 실행되며, 이 모델은 iPhone에 있는 모델이어야 합니다. 원격 모델을 선택한 상태에서는 작업을 시작할 수 없습니다.

- **두 번째 단계를 보낼 곳**은 칩의 메뉴에서 선택합니다. **이 iPhone만**(다른 항목을 선택하기 전까지의 기본값), 로컬 네트워크의 서버, Claude, Venice 중에서 선택할 수 있습니다. 설정한 서버의 주소가 로컬 네트워크에 있지 않으면 선택 항목에 표시되지 않습니다. **이 iPhone만** 항목을 선택하면 초안은 검토되지 않으며, 붙여넣은 출력은 iPhone에서 진단합니다. 선택한 항목은 저장됩니다. 선택한 항목이 잠겨 있으면(키가 없거나 클라우드 전송이 꺼진 경우) 작업은 iPhone에서만 실행되고 그 이유를 표시하며, 다른 원격 대상으로 절대 전환하지 않습니다.
- **동의.** 원격 단계는 항상 묻습니다. 시트에는 사용자의 요청, 단계의 지시문, 함께 보내는 내용, 대치된 비밀 정보의 개수가 표시됩니다. 붙여넣은 출력을 사용한 경우 승인은 해당 호출에만 적용됩니다.
- **iPhone에서 나가는 정보.** 사용자의 요청, 단계의 지시문, 첫 번째 단계의 출력입니다. 붙여넣은 출력 자체는 전송되지 않지만 추출 결과가 그 출력의 줄을 인용할 수 있습니다. 시트에 표시되는 정확한 텍스트를 읽어 보십시오.
- **전송되지 않은 경우**(거부함, 차단됨, 실패함, 빈 답변) 초안은 ‘검토 안 됨’ 표시와 함께 나타나고, 진단은 iPhone에서 마무리됩니다. 작업을 중단하면 마지막으로 완료된 단계가 남습니다. 추출 결과만 표시될 때는 일반 텍스트로 표시됩니다. 붙여넣은 출력을 그대로 옮긴 것이므로 어떤 줄에도 명령어 버튼이 표시되지 않습니다.
- **한도.** 로컬 단계의 크기는 **컨텍스트** 설정에서 선택한 창에 맞추고, 선택하지 않았으면 모델이 마지막으로 실행되었을 때 측정한 창에 맞추며, 범위는 2,048토큰에서 4,096토큰까지입니다(둘 다 알 수 없으면 2,048토큰). 긴 붙여넣기는 끝부분을 유지합니다. 모델이 그보다 작은 공간으로 로드되면 단계를 2,048토큰에 맞춰 한 번 더 구성하고 줄였다고 표시합니다. 요청 자체는 창 크기와 관계없이 2,048토큰에 들어가야 하며, 더 긴 요청은 작업으로 보낼 수 없습니다. iPhone에서 실행되는 단계는 **생각하기** 칩의 설정과 관계없이 생각하기 없이 짧게 답변합니다. 작업은 웹을 검색하지 않고, 이미지를 받지 않으며, 컴퓨터로 명령어를 보내지 않습니다. 각 템플릿은 원격 호출을 최대 한 번 수행하므로, 허용량을 사용하는 이후 호출과 한도 질문은 아직 발생하지 않습니다. `runStep` 메서드로 실행하는 단계에 작용하는 `EscalationTrigger` 행도 아직 작동하지 않습니다.
- **저장되는 내용.** 요청, 최종 답변, 안내 하나, 그리고 모든 턴에서 추가될 수 있는 안내만 저장됩니다. 붙여넣기의 경우에는 일반 붙여넣기 턴과 마찬가지로 모델이 받은 텍스트도 저장됩니다. 단계는 메모리에만 있으며 대화와 함께 사라집니다. 임시 대화는 아무것도 저장하지 않으며, `ResponseCache`를 읽지도 저장하지도 않습니다.
- **내보내기.** **작업 단계** › **내보내기** 항목은 가림 처리에서 놓치는 내용을 보여 준 다음, `steps.jsonl` 및 `review.json`(`verdicts` 목록은 비어 있음) 파일이 있는 폴더를 만들고 공유 시트를 엽니다. 임시 사본은 공유 시트가 닫힐 때 삭제됩니다. 임시 대화에는 내보내기가 없습니다.

일반 대화에서도, 먼저 출력을 확인해야 하는 명령어 다음에 나오는 명령어에는 앞의 명령어를 먼저 보내라는 안내가 표시됩니다. 버튼은 바뀌지 않습니다. 한 명령어에 대해 붙여넣은 마지막 두 출력이 같으면 **USB로 입력** 버튼은 명령어를 다시 입력하기 전에 확인을 요청합니다. Bluetooth 키보드와 복사는 확인을 요청하지 않습니다.

## 개인정보 보호 및 비용
{: id="privacy--cost" }

- **본인의 API 키**(BYOK)는 키체인에만 저장되며(`WhenUnlockedThisDeviceOnly`) iCloud와 절대 동기화되지 않습니다. iOS에서 App Group을 설정하면 그룹의 앱들이 키를 공유합니다([클라우드 대상](#cloud-targets-byok) 참고).
- 제안된 에스컬레이션을 실행하기 전에 앱의 **`ConsentGate`** 구현이 호출되며, `target`(`target.provider.retentionNote` 포함), `preview`(`CompressionResult`), `EscalationOffer` 값을 전달받습니다. 마지막 값에는 라우터의 `reason`, `projectedCostUSD`(모델에 가격 정보가 없으면 `nil`), `sessionSpentUSD`, `unpricedRecordCount`, `costCapUSD`, 그리고 정확한 요청인 `payload`(`systemPrompt`, `userMessage`, `maxTokens`, `redactionEnabled`, `redactedPIICount`) 속성이 있습니다. `preview` 값은 `payload.compression`이며, 이 값의 `keptText` 속성은 실제로 전송되는 컨텍스트입니다. 게이트는 `requestConsent(target:preview:projectedCostUSD:)` 메서드를 반드시 구현해야 합니다. `routeAndEscalate` 메서드는 `requestConsent(target:preview:offer:)` 메서드를 호출하며, 이 메서드의 기본 구현은 `.costCapped` 제안을 거부하고 그 밖의 제안은 앞의 메서드에 전달합니다. 제안을 받는 메서드를 구현한 게이트만 질문과 시스템 프롬프트를 볼 수 있습니다. Tonamox는 동의 UI를 제공하지 않습니다. 예제 앱의 `UIConsentGate`(Hybrid 설정)는 둘 다 구현하며, 정확한 전송 내용과 가림 처리한 개수, `nil`일 때의 ‘Cost unknown’ 문구, 한도 대비 세션에서 쓴 비용, 그리고 전송하면 한도를 초과하는 경우의 경고를 표시합니다.
- **`PIIRedactor`** 타입은 압축하기 전에 컨텍스트와 질문에서 명백한 비밀 정보와 개인정보(PII)를 제거하므로, 문장을 나누는 과정에서 이메일 주소가 둘로 쪼개지지 않습니다. 한국어나 중국어 텍스트 또는 전각 문장 부호와 공백 없이 붙어 있는 키도 찾습니다. 패턴은 뚜렷이 구별되는 형식을 요구하므로 소스 코드는 대부분 그대로 유지되지만, 대문자로 된 `…_KEY`, `…_TOKEN`, `…_SECRET` 또는 `…_PASSWORD` 이름에 할당된 긴 리터럴은 소스 코드에서도 가려집니다([대치하는 항목]({{ '/api/core' | relative_url }})). 이 기능은 보조 수단일 뿐입니다. 대치된 항목이 없다는 것은 알려진 패턴을 찾지 못했다는 뜻이며, 비밀 정보가 없다는 뜻이 아닙니다. `routeAndEscalate` 메서드는 `policy.piiRedaction` 설정에 따라, `escalate(to:)` 메서드는 `redactPII: true` 인수가 있을 때 이 기능을 실행합니다. 시스템 프롬프트는 절대 가림 처리하지 않습니다.
- 호출 전 **토큰 추정값**은 4자를 1토큰으로, 한국어 5음절을 4토큰으로, 중국어 3자를 2토큰으로 계산합니다([세부 정보]({{ '/api/core' | relative_url }}#token-estimates)). 토크나이저로 계산한 개수가 아닙니다.
- **`CostLedger`** 타입은 에스컬레이션별 토큰 사용량과 비용을 기록합니다. 로컬 네트워크 대상의 비용은 정확히 $0입니다. 제공업체가 응답에서 보고한 비용(Venice의 `cost {usd, diem}`, `TokenUsage.providerCost` 속성으로 읽으며 음수인 부분이 있으면 폐기함)은 기록의 `costUSD` 값이 되며 가격표보다 우선합니다. `Record.costOrigin` 속성은 기록의 비용이 어디에서 왔는지 알려 줍니다(`.reported`, `.priceTable`, `.estimate`, `.localNetwork`, `.unknown`). 내장된 가격은 기본 클라우드 모델에만 있습니다. `cloud.anthropic`의 `claude-sonnet-5-5`(1M 토큰당 입력 $2 / 출력 $10)와 `cloud.openai`의 `gpt-4o`($2.50 / $10)이며, 대략적인 정가입니다. 그 밖의 모든 클라우드 모델(다른 Anthropic 또는 OpenAI 모델, 모든 Gemini 모델, 모든 사용자 설정 `OpenAICompatibleProvider`, 제공업체 ID가 `custom.<host>` 또는 `custom.<host>:<port>` 형식인 공개 `AskTargetResolver` 기본 URL)에는 가격 정보가 없습니다. 이러한 모델의 기록은 `costUSD == nil`이며, 제공업체가 사용량을 보고하지 않거나 두 토큰 수 중 하나만 보고한 클라우드 호출도 마찬가지입니다. 텍스트나 추론을 스트리밍한 후 오류가 발생한 호출(취소, 끊긴 스트림)도 실패하기 전에 제공업체가 보고한 사용량으로 기록됩니다. 보고된 사용량이 없으면 보수적인 추정값(`estimatedUsage`: 전송 내용의 추정 입력 및 `maxTokens`, `isEstimated == true`)으로 기록되고, 대상에 가격 정보가 있으면 가격이 적용되므로 비용 한도에 포함됩니다. 그래도 라우터는 이를 가격을 알 수 없는 기록처럼 처리합니다(다음 클라우드 전송은 `.costUnknown` 이유로 물음). 출력이 나오기 전에 실패한 호출은 기록되지 않습니다. `sessionCostUSD` 값은 세션이 시작된 이후 가격이 있는 기록을 합산하고, `unpricedRecordCount` 값은 나머지 기록의 개수를, `sessionRecordCount` 값은 둘을 합한 개수를 나타냅니다. `startNewSession()` 메서드는 이 값들을 다시 시작하고 `records`는 유지합니다. 예제 앱의 Hybrid 설정은 이 합계와 **Start new session** 버튼을 표시합니다.
- **`ResponseCache`** 타입은 반복된 요청에 비용을 두 번 지불하지 않게 합니다. `HybridEscalator` 타입은 다음 값을 캐시 키로 사용합니다. 제공업체의 `cacheIdentity`(`OpenAICompatibleProvider` 및 `AnthropicProvider`의 경우 ID와 기본 URL의 스킴, 호스트, 포트, 경로이며 API 키는 절대 포함하지 않음. `OpenAICompatibleProvider`의 `extraBodyFields`, `reasoningDialect`, `defaultReasoning` 값이 설정되어 있으면 이 값도 포함), 모델 ID, 전송 내용 전체(시스템 프롬프트, 사용자 메시지(컨텍스트 + 질문), `maxTokens`), 기본값이 아닌 `temperature`, 그리고 제공업체가 해당 필드를 보내는 경우의 `reasoning`입니다. 0.7이 아닌 온도로 샘플링하려면 `escalate` 또는 `routeAndEscalate` 메서드에 `temperature:` 인수를 전달하고, 추론을 켜거나 끄거나 추론 강도를 설정하려면 `reasoning:`(`RemoteReasoning`) 인수를 전달하십시오. 이때 비용 한도에 반영되도록 먼저 `outputAllowance` 값을 `maxTokens` 값에 더하십시오. 캐시는 메모리에 보관됩니다(64개 항목, FIFO, 앱을 다시 실행하면 지워짐). `maxTokens`를 추론에 모두 쓴 모델의 답변처럼 추론을 제거하면 비어 있는 답변은 캐시되지 않으므로, 같은 요청이 다시 전송됩니다. `escalate(_:to:…usesResponseCache: false…)` 호출은 캐시를 읽지도 저장하지도 않으며, 사본을 남기지 않아야 하는 대화(Tonamox Remote의 임시 대화)에 사용합니다.

`HybridEscalator` 인스턴스가 사용하는 장부(`HybridEscalator(ledger:)`, 기본값은 `.shared`)에 1M 토큰당 USD 단위로 가격을 설정하십시오. 모델별 가격은 제공업체 전체 가격보다 우선합니다.

```swift
import TonamoxCore

let ledger = CostLedger.shared
ledger.setPrice(TokenPrice(inputUSDPerMillion: 1, outputUSDPerMillion: 4),
                provider: "cloud.openai", model: "my-openai-model")
ledger.setPrice(TokenPrice(inputUSDPerMillion: 0.5, outputUSDPerMillion: 1.5),
                provider: "my-gateway")                  // every model of that provider
ledger.setPrice(nil, provider: "my-gateway")             // back to unpriced

let price = ledger.price(provider: "cloud.openai", model: "my-openai-model")
let escalator = HybridEscalator(ledger: ledger)
```

## 포함된 항목
{: id="whats-included" }

| 영역 | 타입 |
|---|---|
| 감지 | `LocalProviderDetector`, `LocalProviderStatus` |
| 제공업체 | `RemoteLLMProvider`, `OpenAICompatibleProvider`(llama-server / Ollama / Magnitude / OpenAI / Gemini), `AnthropicProvider` |
| 전송 계층 | 내부용(`RemoteBackend`가 `RemoteLLMProvider`를 `InferenceBackend`에 맞게 변환함. 공개 API가 아님) |
| 라우팅 | `EscalationRouter`(R1–R7), `EscalationPolicy`, `RoutingDecision`, `HybridEscalator`, `AskTargetResolver` |
| 압축 | `ContextCompressor` + 교체할 수 있는 `SelfInfoScorer` |
| 개인정보 보호 및 비용 | `ConsentGate`, `KeychainStore`, `PIIRedactor`, `CostLedger`, `ResponseCache`, `NetworkMonitor` |
| 오케스트레이션(미리보기) | `TaskContextStore`, `TrifectaGuard`, `EgressPlanBuilder`, `CircuitBreakerRegistry`, `OrchestrationPlan`, `RoutingRuleTable`, `TaskOrchestrator`, `TaskRun`, `TaskTemplate`, `TaskConsentGate`, `AllowanceConsentGate`, `RunTrace` |

[CLI]({{ '/guide/cli' | relative_url }}) 페이지도 참고하십시오. `tonamox ask` 명령어는 `AskTargetResolver` 타입으로 대상을 결정하고 `HybridEscalator.escalate(to:)` 메서드를 통해 전송합니다.
