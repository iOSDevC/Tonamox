---
layout: docs
title: 웹 검색(Brave)
description: "Brave Search API를 사용하는 WebSearchSource 구현인 BraveWebSearchSource, 이 타입이 보내는 내용, 그리고 확인하지 않은 사항을 설명합니다."
lang: ko
source_rev: 6869a251c2e2046e091291cc8e4d68feb387cd30
source_hash: 0528cf0e5373c251
source_date: "2026-12-25"
search_exclude: true
---

# Brave Search API를 사용한 웹 검색
{: .no_toc id="web-search-with-brave-search-api" }

`BraveWebSearchSource`(TonamoxCore)는 [Brave Search API](https://brave.com/search/api/)를 사용하는 `WebSearchSource` 구현입니다. 다른 모든 소스와 마찬가지로 `WebSearchSession` 타입을 통해 호출하십시오. 이 타입은 승인을 요청하고, 검색당 최소 두 페이지를 가져오고, 결과를 구분자로 감싸 신뢰할 수 없는 텍스트로 표시합니다([웹 검색]({{ '/api/core' | relative_url }}#web-search)). 세션의 승인자(approver)가 승인하기 전에는 어떤 요청도 기기에서 나가지 않습니다.

1. TOC
{:toc}

## 사용 방법
{: id="use-it" }

```swift
let source = BraveWebSearchSource(apiKey: { KeychainStore.read(for: "websearch.brave") })
let session = WebSearchSession(
    taskTitle: "Research",
    configuration: WebSearchConfiguration(source: source, approver: myApprover))
let outcome = await session.search("swift testing parameterized tests")
```

`init(apiKey:session:resultsPerPage:timeout:endpoint:)` 매개변수는 다음과 같습니다.

| 매개변수 | 기본값 | 참고 |
|---|---|---|
| `apiKey` | — | `@Sendable () async -> String?`. 요청마다 한 번 호출됨. nil이거나 비어 있으면 아무것도 보내기 전에 `BraveWebSearchError.missingKey` 오류가 발생함 |
| `session` | `BraveWebSearchSource.defaultSession` | 임시(ephemeral) 세션이며 `URLCache`와 쿠키 저장소가 없음. 어떤 `URLSession`이든 사용할 수 있음. 요청마다 리디렉션을 거부하므로 키가 다른 호스트에 전달되는 일은 절대 없음 |
| `resultsPerPage` | 10 | Brave의 `count` 값. 1...20 범위로 제한됨 |
| `timeout` | 15초 | 요청 제한 시간 |
| `endpoint` | `BraveWebSearchSource.defaultEndpoint` | 테스트 전용 |

키는 본인의 API 키(BYOK)를 사용합니다. [Brave Search API 대시보드](https://api-dashboard.search.brave.com/app/keys)에서 키를 만드십시오. Tonamox Remote에서는 **제공업체** › **웹 검색** 화면에 입력하며, 공유 키체인의 `websearch.brave` 계정(`BraveSearchKeyText.keychainAccount`)에 저장됩니다.

## Tonamox Remote 대화에서 사용
{: id="in-the-tonamox-remote-chat" }

**대화에 추가** › **설정** › **웹 검색** 기능은 키가 저장되어 있으면 항상 이 소스를 사용합니다. 앱은 읽을 때마다 소스를 결정하므로(`WebSearchSourceKind.current(hasBraveKey:isDebugBuild:)`, TerminalBridgeKit), 키를 추가하거나 삭제하면 앱을 다시 실행하지 않아도 스위치가 표시되거나 사라집니다. 키가 없으면 릴리스 빌드에는 스위치가 표시되지 않고, DEBUG 빌드는 시뮬레이션 소스를 대신 사용합니다. ‘켬’으로 저장되어 있어도 키가 없으면 아무것도 검색하지 않습니다. 입력한 메시지마다 먼저 묻습니다. 시트는 Brave Search라는 이름과 정확한 검색어를 표시하고, 승인이 그 메시지에 대한 검색 1회(요청 2회)에 적용된다고 알려 줍니다. `AgentCrew` 타입에는 연결되어 있지 않습니다.

## 요청이 보내는 내용
{: id="what-a-request-sends" }

다음 내용을 담아 `GET https://api.search.brave.com/res/v1/web/search` 요청을 보냅니다.

- `q`: `WebSearchSession` 타입이 준비한 검색어(이스케이프와, 가림 처리 기능이 감지한 개인정보를 제거한 것)에서 앞뒤 공백을 제거한 값입니다. 비어 있으면 `emptyQuery`, 유니코드 스칼라 600개 또는 75단어를 넘으면 `queryTooLong` 오류가 발생하며, 어느 쪽도 전송되지 않습니다.
- `count`: `resultsPerPage` 값입니다. `offset`: 페이지 인덱스(커서 토큰, 0-9)입니다. `text_decorations=false`도 보냅니다.
- 헤더: `X-Subscription-Token`(키) 및 `Accept: application/json`입니다.

Brave는 사용자의 IP 주소도 볼 수 있습니다. `info` 속성(`BraveWebSearchSource.sourceInfo`)은 소스 이름을 ‘Brave Search’로 표시하고, 승인 시트에 사용할 이 내용을 스페인어로 담고 있습니다. 기본 세션에는 `URLCache`와 쿠키 저장소가 없으므로, 디스크에 아무것도 기록되지 않고 한 검색을 다음 검색과 연결하는 쿠키도 없습니다. 단, 키와 IP 주소는 모든 검색에서 같습니다. 세션을 직접 전달하면 요청은 로컬 캐시를 건너뛰고(`.reloadIgnoringLocalCacheData`), 각 응답은 받은 후 세션의 `URLCache`에서 제거됩니다. 이 정책을 사용해도 `URLSession`이 응답을 저장하기 때문입니다.

## 페이지 및 비용
{: id="pages-and-cost" }

Brave의 `offset` 값은 `count`개 단위로 나눈 페이지의 인덱스이며 범위는 0에서 9까지입니다. 소스는 응답에 `query.more_results_available` 값이 참으로 표시되고 열 번째 페이지가 아닐 때만 다음 커서를 반환합니다. `WebSearchSession` 타입은 검색당 최소 두 페이지를 요청하므로 검색 1회는 요청 2회입니다(offset 0과 1). Brave는 요청 단위로 요금을 청구합니다. Brave의 [가격](https://brave.com/search/api/)을 참고하십시오.

## 결과
{: id="results" }

각 `web.results[]` 항목은 `WebSearchResult` 값이 됩니다. 제목과 발췌문에서 HTML 태그를 제거하고 엔티티를 디코딩하며, 연속된 공백을 하나로 줄입니다. URL이 호스트가 있는 `http`/`https` 주소가 아닌 항목은 제외합니다. 제목이 비어 있으면 호스트를 대신 사용합니다. 다른 블록(뉴스, 동영상, 위치)은 무시합니다.

## 프롬프트 주입(prompt injection)
{: id="prompt-injection" }

검색 결과는 공격자가 제어할 수 있는 텍스트입니다. 모델이 받는 내용은 결정적(deterministic) 규칙으로 제한되지만, 모델이 결과에 적힌 지시를 따르는지는 제한되지 않습니다.

- **구분자로 감싸기**(`WebSearchRenderer`, 모든 실행 엔진): 결과가 데이터임을 알리는 머리말 다음에, 무작위로 만든 `TONAMOX-UNTRUSTED-…` 경계 줄 두 개 사이에 결과를 넣습니다. 각 필드는 한 줄이며(줄바꿈, U+2028/2029, 탭은 공백으로 바뀜), 이스케이프와 `TerminalSanitizer.isInvisible`에 해당하는 보이지 않는 문자를 제거하고, 경계 줄과 비슷한 텍스트는 `[marker removed]`로 바꿉니다.
- **템플릿 마크업**(`WebSearchRenderer.resultField`, 모든 실행 엔진): 결과의 제목, 호스트, URL, 발췌문에서 `<` 및 `>` 문자는 `‹` 및 `›` 문자로 바뀌고, 대괄호로 된 역할 표시(`[INST]`, `[SYSTEM_PROMPT]`, `[TOOL_RESULTS]`, `[AVAILABLE_TOOLS]` 및 각각의 닫는 형태, `[TOOL_CALLS]`, Mistral tekken의 `[THINK]`, `[/THINK]`, `[TOOL_CONTENT]`, `[IMG]`, `[ARGS]`, `[CALL_ID]`, 대소문자 무관)는 `[marker removed]`로 바뀝니다. 그 밖에 모두 대문자로 된 `[MARKER]` 형태는 여는 대괄호가 전각 `［` 문자로 바뀌므로(`WebSearchRenderer.bracketLookAlike`), 내용 안에서 추가 토큰(added token)을 인식하는 토크나이저(MLX)가 이를 보는 일은 절대 없습니다. 이 처리는 Brave의 엔티티를 디코딩한 후에 실행되므로, `&lt;|im_start|&gt;`가 `<|im_start|>`로 모델에 전달되는 일은 없습니다. 검색어와 소스 이름은 작성된 그대로 둡니다.
- **GGUF의 제어 토큰**(`LlamaPromptRenderer`): llama.cpp는 프롬프트의 어느 위치에서든 특수 토큰을 파싱합니다. 따라서 렌더러는 `.user` 및 `.tool` 내용에 있는 모델 자체의 특수 토큰 텍스트를 하나도 남지 않을 때까지 반복하여 깨뜨립니다(`<|im_start|>`는 `< |im_start|>`로 바뀜). 대상 목록은 GGUF의 제어 토큰과, 채팅 템플릿이 쓰는 알 수 없는(unknown) 토큰 및 사용자 정의(user-defined) 토큰입니다(`GGUFChatMetadata.untrustedEscapeTexts`). 이전 턴의 답변도 추론 태그를 제외하고 똑같이 처리합니다. 시스템 텍스트, 진행 중인 답변, 도구 호출 JSON은 건드리지 않습니다. 이 처리는 GGUF 모델에서 **컴퓨터 출력 붙여넣기** 텍스트에도 적용됩니다.

`WebSearchInjectionTests` 테스트는 악의적인 픽스처를 `WebSearchTurn.run` 메서드와 ChatML 렌더러로 실행합니다. 알려진 허점은 다음과 같으며, 이 테스트에 알려진 문제(known issue)로 남겨 두었습니다. 먼저, 결과 안에 있는 동형 문자(homoglyph) 텍스트로, 경계 줄이나 `Pregunta del usuario:`(대화에서 질문 앞에 넣는 제목)와 비슷하게 보이는 것입니다. 다음은 `isInvisible`에 해당하지 않는 보이지 않는 문자(U+115F, U+1160, U+3164, U+FFA0, U+2800, U+FFF9–FFFB, 몽골 문자와 크메르 문자의 채움 문자, 음악 서식 문자 U+1D173–1D17A)입니다. `![x](https://…)` 같은 Markdown은 블록 안에 텍스트로 남습니다(대화는 답변을 오프라인으로 렌더링함. [하이브리드 추론]({{ '/guide/hybrid' | relative_url }}) 참고). 자연어로 된 지시도 알려진 허점입니다. MLX, Apple, 원격 실행 엔진에서는 붙여넣은 출력의 토큰을 이스케이프 처리하지 않습니다.

## 오류
{: id="errors" }

`BraveWebSearchError` 타입은 `Equatable`이며, `description` 속성은 스페인어이고 키나 검색어를 절대 포함하지 않습니다.

| 응답 | 오류 |
|---|---|
| 401, 403, 422 `SUBSCRIPTION_TOKEN_INVALID` | `invalidKey` |
| 404 `SUBSCRIPTION_NOT_FOUND` | `noSubscription` |
| 402 또는 상태 코드와 관계없이 `CREDIT_EXHAUSTED` | `billing` |
| 상태 코드와 관계없이 `QUOTA_LIMITED` 또는 `USAGE_LIMIT_EXCEEDED` | `quotaExhausted` |
| 그 밖의 429(`RATE_LIMITED` 또는 코드 없음) | `rateLimited` |
| 3xx | `redirected(status)`, 따라가지 않음 |
| 5xx | `server(status)` |
| 그 밖의 2xx가 아닌 응답 | `http(status)` |
| 본문이 문서화된 JSON이 아님 | `malformedResponse` |
| `URLError` | `network(code:)`, 코드만 포함 |

호출하는 쪽의 작업을 취소하면 요청이 취소되고 `CancellationError` 오류가 발생합니다. 소스는 절대 다시 시도하지 않습니다. Brave는 `Retry-After`를 보내지 않으며, `WebSearchSession` 타입은 이미 받은 페이지를 유지하고 오류를 보고합니다.

## Brave 약관 요약
{: id="braves-terms-in-short" }

2026-12-01에 읽은 [서비스 약관](https://api-dashboard.search.brave.com/terms-of-service)의 내용입니다. 결과는 운영에 필요한 일시적인 저장을 넘어 저장하거나 캐시하거나 수집할 수 없고, 재배포할 수 없으며, AI 모델을 학습시키거나 평가하거나 개선하는 데 사용할 수 없습니다. Brave는 API를 제공하기 위해 검색어에 대한 라이선스를 받습니다. 출처 표시는 선택 사항입니다.

Tonamox는 검색을 실행한 턴 안에서만 결과를 사용합니다. `WebSearchLogEntry` 타입은 검색어와 개수를 유지하며 결과는 유지하지 않습니다.

## 확인하지 않은 사항
{: id="not-verified" }

- Enterprise가 아닌 요금제에서 Brave가 API 검색어를 보관하는 기간: API의 개인정보 처리방침을 읽을 수 없었습니다. 데이터를 보관하지 않는다고(zero data retention) 명시된 요금제는 Enterprise뿐입니다. `retentionNote` 속성에 이 내용이 있습니다.
- 학습이 아니라 실행 중에 모델에 결과를 전달하는 것이 라이선스 범위에 포함되는지 여부: 약관에 명시되어 있지 않습니다.
- 400, 401, 403, 5xx 응답은 문서화되어 있지 않습니다. 위의 매핑은 방어적으로 정한 것입니다.
- 이 프로젝트에서 실제 API로 요청을 보낸 적은 없습니다. 모든 테스트는 스텁으로 대체한 `URLProtocol`을 사용합니다.
