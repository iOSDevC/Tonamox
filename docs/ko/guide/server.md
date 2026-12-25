---
layout: docs
title: 로컬 서버
description: "TonamoxServer: 앱이나 tonamox CLI가 실행하는 온디바이스 모델을 위한 127.0.0.1의 OpenAI 호환 API입니다(선택적으로 켜는 경우 Wi-Fi, 핫스팟 또는 유선 인터페이스 하나). 선택적으로 켤 수 있는 브라우저 대화 페이지(페어링 포함), 명령어 출력 수신, 도우미 스크립트도 있습니다. 포그라운드에서만 작동하며 자격 증명이 필요합니다."
lang: ko
source_rev: 09407253738e57685b3581c23096adf57817f779
source_hash: d6b7a95767cdda4a
source_date: "2026-12-25"
search_exclude: true
---

# 로컬 서버(`TonamoxServer`)
{: .no_toc id="local-server-tonamoxserver" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 개요
{: id="what-it-is" }

`TonamoxServer` 모듈은 온디바이스 모델(`Tonamox` 타입으로 로드한 GGUF 또는 MLX 모델, 또는 Apple Intelligence)을 작은 OpenAI 호환 HTTP API로 제공하여, 같은 기기의 도구(curl, 편집기, 스크립트, OpenAI SDK)가 사용할 수 있게 합니다.

이 릴리스는 의도적으로 범위를 좁게 정했습니다.

- 기본적으로 **127.0.0.1에서만** 수신 대기합니다. 네트워크에서는 아무것도 서버에 접근할 수 없습니다. USB로 접근하려면 컴퓨터에서 127.0.0.1에 바인딩하는 포워더(forwarder)를 거쳐야 합니다([호스트 이름](#host-names-and-usb-forwarders) 참고). 이 경로는 아직 실제 iPhone에서 확인하지 않았습니다. 대신 앱이 인터페이스 하나를 선택할 수도 있으며, 이 선택은 그 한 번의 시작에만 적용됩니다([네트워크 노출](#network-exposure-wi-fi-hotspot-wired)). 그 인터페이스의 트래픽은 **암호화되지 않습니다**.
- **온디바이스 모델만** 제공합니다. GGUF 또는 MLX 모델은 `LocalServedModel` 타입으로, Apple Intelligence는 `AppleIntelligenceServedModel` 타입으로 제공합니다([아래](#apple-intelligence) 참고). 원격 제공업체도 외부 전송도 없습니다. 요청은 기기에서 처리되거나 거부됩니다.
- [브라우저 페이지](#browser-page-and-pairing), [출력 수신](#output-ingest), [도우미 스크립트](#helper-scripts) 기능이 있으며, 앱이 켜지 않는 한 꺼져 있습니다.
- **포그라운드에서만** 실행됩니다([포그라운드 규칙](#foreground-rule) 참고).

## 앱에서 모델 제공
{: id="serving-a-model-from-an-app" }

```swift
import TonamoxCore
import TonamoxServer

let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)          // no tools
let turnstile = GenerationTurnstile()                               // share it with your own chat UI
let served = try LocalServedModel(llm, id: "qwen3.5-2b", displayName: "Qwen3.5 2B", turnstile: turnstile)

let server = TonamoxServer(configuration: ServerConfiguration(serverName: "My app"),
                           models: [served.served])
let endpoint = try await server.start()                             // http://127.0.0.1:47830
let key = try server.issueAPIKey(label: "editor")                   // key.secret is shown once
```

- `LocalServedModel` 타입은 도구와 함께 로드한 인스턴스를 받으면 `ServedModelError.toolsNotAllowed` 오류를 발생시킵니다. 서버로 들어온 프롬프트가 앱 자체의 도구를 작동시켜서는 절대 안 되기 때문입니다. 서버용으로는 도구가 없는 별도의 인스턴스를 로드하십시오.
- 모델은 역할(`system`, `user`, `assistant`)이 포함된 전체 메시지 목록을 받습니다.
- 같은 모델을 사용하는 앱 자체의 대화 생성은 `turnstile.run { … }` 안에서 실행하십시오. 턴스타일(turnstile)은 `server.turnstile(for:)` 메서드로 다시 가져올 수도 있습니다. 이렇게 하면 앱과 서버가 하나의 컨텍스트에서 동시에 디코딩하는 일이 없습니다. 이 클로저 안에서는 디코딩이 중단된 후에만 반환되는 `llm.generate(_:systemPrompt:maxTokens:onPiece:)` 메서드를 사용하십시오. `stream` 루프를 일찍 빠져나가면 취소된 디코딩이 아직 실행 중인 상태에서 차례가 끝납니다.
- `server.state`, `server.clients`(비밀 값을 제외한 키), `server.activity`(내용을 제외한 요청) 속성은 관찰할 수 있습니다. SwiftUI를 사용하지 않는 호스트를 위해 `server.states()` 및 `server.events()` 메서드는 호출할 때마다 새로운 `AsyncStream` 값을 반환합니다.

### Apple Intelligence
{: id="apple-intelligence" }

```swift
if #available(iOS 27, macOS 27, visionOS 27, *) {
    let apple = try AppleIntelligenceServedModel(turnstile: turnstile)   // id "apple-intelligence"
    server.setModels([apple.served])
}
```

- `AppleIntelligenceServedModel` 타입은 FoundationModels의 `SystemLanguageModel.default` 모델을 제공하며, 이 모델은 기기에서 실행됩니다(`egress: .onDevice`). iOS 27, macOS 27 또는 visionOS 27이 필요하며 OS 26은 지원하지 않습니다. 지금 모델을 사용할 수 없으면(지원되지 않는 기기, 꺼져 있는 Apple Intelligence, 준비되지 않은 모델) `init` 호출이 `ServedModelError.notLoaded` 오류를 발생시킵니다. 이후 요청 시점에 모델을 사용할 수 없으면 그 요청은 503 `model_unavailable` 응답을 받습니다.
- 요청마다 새로운 `LanguageModelSession` 세션을 엽니다. 시스템 메시지는 하나로 합쳐 세션의 지침(instructions)이 되고, 이전의 사용자 턴과 어시스턴트 턴은 세션의 대화 기록(transcript)이 되며(어시스턴트 턴에서 인라인 `<think>` 추론(reasoning)은 제거됨), 반드시 사용자 메시지여야 하는 마지막 메시지는 프롬프트가 됩니다(그렇지 않으면 400 `unsupported_parameter`, param `messages`). `max_tokens` 값은 `maximumResponseTokens` 값이 됩니다. `init`의 `temperature:` 인수(기본값은 모델 자체의 온도를 사용하는 `nil`)는 모든 요청에 적용됩니다.
- 이 모델은 추론을 하지 않습니다. `reasoning_effort` 및 `enable_thinking` 값은 무시되며 `reasoning_content` 필드는 전송되지 않습니다.
- `contextLength` 값은 `SystemLanguageModel.contextSize` 값이며, 모델을 만들 때 한 번 읽습니다.
- 사용량은 프레임워크가 직접 센 값(스트림 스냅샷의 `usage`)에서 가져옵니다. 프레임워크가 출력 토큰 수를 보고하지 않으면 사용량은 알 수 없는 상태로 남으며 추정하지 않습니다. `finish_reason` 값은 그 사용량이 `max_tokens` 값에 도달했음을 보여 주면 `length`이고, 사용량을 알 수 없는 경우를 포함하여 그 밖의 경우에는 `stop`입니다.
- 가드레일 위반과 모델의 거부는 오류가 아닙니다. OpenAI와 마찬가지로 답변은 `finish_reason` 값이 `content_filter`인 200 응답이며, 그 전까지 생성된 텍스트를 담습니다(모델이 바로 거부한 경우 비어 있음). 스트림은 마지막 청크에 그 `finish_reason` 값을 보낸 다음 `[DONE]`을 보냅니다. 브라우저 페이지는 이러한 답변 아래에 짧은 안내를 표시합니다.
- 실패는 [오류 표](#errors)의 항목에 대응합니다. 지원되지 않는 언어는 400 `unsupported_language`, 컨텍스트 초과는 400 `context_length_exceeded`, 요청 빈도 제한, 시간 초과, 동시 요청은 429 `server_busy`, 모델 에셋 누락은 503 `model_unavailable`입니다.
- 앱의 `GenerationTurnstile` 인스턴스를 공유하십시오. 그러면 앱 자체의 Apple Intelligence 턴과 서버로 들어온 요청이 차례로 실행됩니다.

## API 키
{: id="api-keys" }

모든 `/v1` 경로에는 `Authorization: Bearer <key>` 헤더가 필요합니다. 키는 호스트 앱이나 CLI가 발급하며, HTTP로는 절대 발급하지 않습니다.

- 형식: `tnx_` 뒤에 base64url 문자 43개(무작위 256비트).
- 서버는 SHA-256 다이제스트만 보관합니다. `IssuedAPIKey.secret` 값은 `issueAPIKey` 메서드가 반환하는 값에 한 번만 존재합니다.
- 기본 유효 기간은 7일(`lifetime:`)이며 `revoke(_:)` 메서드로 철회할 수 있습니다. 범위(scope)는 `.chat`, `.models`입니다.
- 저장소: `InMemoryServerCredentials`(기본값, 프로세스가 실행되는 동안 유지) 또는 `KeychainServerCredentials`(다이제스트와 메타데이터를 `WhenUnlockedThisDeviceOnly` 키체인 항목에 저장, 서비스 `dev.tonamox.server`, 절대 동기화되지 않음)입니다. 다른 앱과 App Group이나 키체인 그룹을 공유하는 앱은 자체 그룹을 `accessGroup:` 인수로 전달합니다. iOS에서는 그룹을 지정하지 않은 쿼리가 앱이 읽을 수 있는 모든 그룹의 항목과도 일치하므로, 그룹을 공유하는 다른 앱이 키 목록을 심어 놓을 수 있기 때문입니다. `accessGroup:` 인수를 사용하면 쿼리에 `kSecUseDataProtectionKeychain` 값도 설정되므로, macOS에서는 항목이 데이터 보호 키체인에 저장됩니다(권한(entitlement)에 해당 그룹이 있는 서명된 앱이어야 함). 이 인수가 없으면 macOS는 파일 기반 키체인을 사용하며, 여기에서는 접근 그룹과 접근성 클래스(accessibility class)가 iOS처럼 강제되지 않습니다.
- `issueAPIKey` 메서드는 비밀 값을 반환하기 전에 저장합니다. 저장소에서 오류가 발생하면 키는 발급되지 않습니다. 같은 저장 작업에서 만료된 키도 저장소에서 제거합니다. `revoke(_:)` 메서드는 저장소에 쓰지 못한 경우에도(로그에만 기록됨) 메모리에서 키를 제거하고, 해당 클라이언트의 실행 중이거나 대기 중인 답변을 끝냅니다. 스트림은 `invalid_api_key` 오류 이벤트를 받고 `[DONE]`은 받지 않으며, 일반 요청은 401 응답을 받습니다. ‘마지막 사용’ 시각과 피어(peer)는 키마다 최대 1분에 한 번 저장되며, 이 1분은 마지막으로 저장한 때부터 셉니다.
- 서버를 만들 때 저장소를 읽을 수 없으면 `credentialLoadFailure` 속성에 오류가 담기고 `clients` 목록은 비어 있습니다. `issueAPIKey` 및 `revoke(_:)` 메서드는 먼저 저장소를 다시 읽습니다. 여전히 읽을 수 없으면 `issueAPIKey` 메서드가 오류를 발생시키므로, 서버가 읽지 못한 목록을 저장 작업이 덮어쓰는 일은 없습니다.
- curl에는 키를 명령줄이 아니라 헤더 파일로 전달하십시오. `curl -H @keyfile` 명령어는 0600 파일에서 `Authorization: Bearer tnx_…` 줄을 읽습니다(curl 7.55+). argv에 있는 키(`-H "…$(cat file)"`, 셸 변수)는 `ps` 명령어로 모든 로컬 사용자가 볼 수 있습니다. `IssuedAPIKey.headerLine` 값이 바로 그 줄입니다.

## 경로
{: id="routes" }

| 메서드 | 경로 | 범위 | 본문 |
|---|---|---|---|
| GET | `/v1/models` | `.models` | 없음 |
| GET | `/v1/models/{id}` | `.models` | 없음 |
| POST | `/v1/chat/completions` | `.chat` | JSON, 최대 1 MiB |
| POST | `/i/{ticket}` | 일회성 티켓(기능 `.ingest`) | 임의의 바이트, 티켓의 `maxBytes` 값 이하 |
| GET | `/s/tnx-run.sh` | 없음(기능 `.scripts`) | 없음 |
| GET | `/`, `/app.js`, `/app.css` | 없음(기능 `.browserPage`) | 없음 |
| POST | `/pair` | 없음. 자체 `Origin`, 열려 있는 페어링 창(기능 `.browserPage`) | JSON, 최대 1 KiB |
| POST | `/pair/{id}` | 대기 중인 요청 id와 입력한 코드, 같은 주소 | JSON, 최대 1 KiB |
| GET | `/api/session` | `.session` | 없음 |
| POST | `/api/session/logout` | `.session` | `Content-Length: 0` |

그 밖의 모든 경로, 알 수 없는 티켓, 기능이 꺼져 있는 경로는 하나의 고정된 본문과 함께 404를 반환합니다. 알려진 경로에 다른 메서드(`OPTIONS` 및 `HEAD` 포함)를 사용하면 `Allow` 헤더가 있고 CORS 헤더는 없는 405를 반환합니다. 상태 확인(health) 경로나 버전 경로를 비롯하여, 인증 없이 사용할 수 있는 그 밖의 경로는 없습니다.

`/v1/models` 목록의 각 모델에는 `tonamox` 객체가 있으며, 여기에는 `egress`(이 릴리스에서는 `{"kind":"on_device"}`)와, 알고 있는 경우 `context_length` 값이 들어 있습니다.

## 브라우저 페이지 및 페어링
{: id="browser-page-and-pairing" }

`configuration.features.insert(.browserPage)` 설정과 `PairingPresenter` 객체가 있으면 `GET /` 요청은 이 서버의 안내가 포함된 대화 페이지를 제공합니다. 페이지는 스페인어와 영어로 되어 있습니다([페이지 언어](#page-languages) 참고).

```swift
final class PairingSheet: PairingPresenter {                      // @MainActor
    func present(_ request: PairingRequest) async { /* show request.displayCode, request.peer, Deny */ }
    func dismiss(_ id: PairingRequest.ID) { /* hide the sheet */ }
}

var configuration = ServerConfiguration(serverName: "Mi iPhone")
configuration.features.insert(.browserPage)
let server = TonamoxServer(configuration: configuration, models: [served.served], pairing: sheet)
server.openPairingWindow()                                        // 120 s, one browser
```

페어링 단계는 다음과 같습니다.

1. 사용자가 기기에서 `openPairingWindow()` 메서드로 페어링 창(pairing window)을 엽니다. 페어링 창이 열려 있지 않으면 `POST /pair` 요청은 403 `pairing_closed` 응답을 받고 아무것도 표시되지 않으므로, 다른 프로세스가 기기에 요청을 쏟아붓거나 대기 자리를 차지할 수 없습니다.
2. 페이지가 자체 `Origin` 헤더와 함께 `POST /pair {"name": …}` 요청을 보냅니다(`Origin` 헤더가 없는 요청은 거부됨). 서버는 128비트 요청 id와 120초 동안 유효한 8자리 Crockford 코드(약 40비트)를 만들고 `present(_:)` 메서드를 호출합니다. 응답에는 id, 만료 시각, 시도 횟수가 들어 있습니다. **코드는 브라우저에 절대 전송되지 않습니다**. 대기할 수 있는 요청은 한 번에 하나입니다(409 `pairing_busy`). 요청은 주소마다 분당 3개, 전체 합계로 분당 20개까지 허용됩니다(429).
3. 사용자가 기기에 표시된 코드를 페이지에 입력합니다. 페이지는 같은 주소에서 `POST /pair/{id} {"code": …}` 요청을 보냅니다. 대소문자, `-`, `I`/`L`(1로 읽음), `O`(0으로 읽음)는 결과에 영향을 주지 않습니다. 잘못된 코드 세 번, `denyPairing(_:)` 호출, 다른 주소에서 온 코드 제출 또는 만료 시 요청이 끝납니다. `denyPairing` 메서드는 페어링 창도 닫습니다.
4. 성공하면 브라우저 토큰, 그 세션(범위 `chat`, `models`, `session` 및 만료 시각), 서버의 기능을 알리는 hello 메시지(capability hello)를 한 번만 응답으로 보내고 페어링 창을 닫습니다.

브라우저 토큰은 API 키와 형식이 같고, 메모리에만 다이제스트로 보관되며, 사용하지 않은 채 30분이 지나거나 총 8시간이 지나면 만료되고, 페어링한 주소에 묶입니다. 다른 주소에서 제시된 토큰은 철회됩니다. 세션을 끝내면 그 세션의 실행 중이거나 대기 중인 답변도 끝납니다. 만료된 세션은 토큰이 다음에 사용될 때 끝납니다. `pairedBrowsers` 속성은 세션 목록을 제공합니다(비밀 값 없음). `revoke(_:)` 메서드는 세션 하나를, `disconnectAllSessions()` 메서드는 모든 세션을 끝냅니다. `stop()` 메서드는 모든 세션과 대기 중인 페어링을 끝냅니다. 페이지는 토큰을 `sessionStorage`에 보관하고 `Authorization` 헤더로만 보내므로, 다른 사이트의 페이지가 악용할 수 있는 쿠키나 그 밖의 자동 전송되는 자격 증명(ambient credential)은 존재하지 않습니다.

hello 메시지(페어링 응답과 `GET /api/session` 응답에 포함)는 이 인스턴스만 설명합니다. 서버 이름, 켜져 있는 기능, 노출(`loopback` 또는 `interface`이며, 후자는 인터페이스의 이름, 종류, 주소, 피어 잠금(peer lock), 유휴 한도 포함), 네트워크에서 트래픽을 관찰할 수 있는지 여부(이 경우 페이지가 ‘암호화되지 않음’ 배너를 표시함), 모델과 각 모델의 외부 전송 분류(`on_device`, 호스트가 포함된 `local_network`, 제공업체와 데이터 보관 안내가 포함된 `cloud`), 한도, 서버를 실행하는 주체(`ServerConfiguration.hostedBy`에서 가져온 `"host": "app"` 또는 `"cli"`와 함께 `foreground` 값 및 API 키 전달 방식: 기기에 한 번 표시되거나 `tonamox serve` 명령어가 쓰는 헤더 파일로 전달됨), API 키 기본값, 그리고 켜져 있는 경우 출력 수신 한도와 도우미 스크립트 및 그 해시가 들어 있습니다. 페어링하기 전에는 hello 메시지를 보내지 않습니다. 페이지 파일 자체에는 서버 데이터가 없습니다.

페이지에는 다음이 있습니다.

- 답변이 스트리밍되는 대화(`POST /v1/chat/completions` 요청에 대한 `fetch` + `ReadableStream`), 요청을 중단하는 중단 버튼(서버가 생성을 취소함), 모델 선택 메뉴. 대화 내용은 탭에만 존재합니다.
- 선택한 모델이 기기 밖으로 내용을 보내는 경우의 배너, 그리고 페이지가 `127.0.0.1`/`localhost`에 있지 않거나 hello 메시지가 트래픽을 관찰할 수 있다고 알리는 경우의 ‘암호화되지 않음’ 배너.
- hello 메시지로 만든 안내: 서버가 수신 대기하는 위치, 모델과 모델이 실행되는 위치, 한도, API 클라이언트 연결 방법(`curl -H @file`, OpenAI 기본 URL), 켜져 있는 경우 출력 수신용 끝부분과 스크립트를 가져오는 줄, 기기에서 설정하는 항목. 브라우저에서는 아무것도 설정하지 않습니다.
- 대화 우선 레이아웃: 페어링한 후에는 간결한 상단 막대(서버 이름, 제공 중인 모델, 언어 전환, **Guía** / **Guide**)와 입력창 사이의 화면을 대화 내용이 채우며, 대화 내용만 스크롤됩니다. 막대를 모두 표시하기에는 뷰포트의 높이가 부족하면(가로 방향의 휴대전화, 열려 있는 키보드) 대화 영역이 최소 높이를 유지하면서 전체가 스크롤되므로 입력창이 잘리지 않습니다. 안내는 ‘Guía’ / ‘Guide’ 버튼을 누르거나 페이지를 `/#guia` 또는 `/#guide` 주소로 열면 대화 위에 모달 `<dialog>`(휴대전화에서는 전체 높이 시트, 넓은 화면에서는 측면 패널)로 열립니다. Esc 키, 바깥쪽 클릭(안내에서 시작하여 바깥으로 드래그한 텍스트 선택은 해당하지 않음), ‘Cerrar’ / ‘Close’ 버튼 또는 `#guia` 주소에서의 뒤로 가기로 안내를 닫으면 포커스가 버튼으로 돌아가고, 다시 로드하지 않고 주소에서 해시가 제거됩니다. 안내가 열려 있는 동안에는 뒤의 페이지가 비활성(inert) 상태이므로 안내에 별도의 언어 전환 버튼이 있습니다. 안내는 hello 메시지로 만들기 때문에 페어링한 후에만 존재하며, 따라서 페어링 화면에는 ‘Guide’ 버튼이 없습니다. 페어링하기 전에 연 `#guia` 링크는 페어링에 성공하면 안내를 엽니다. 이 페이지에는 이미 JavaScript가 필요하므로 `<dialog>` 요소의 대체 수단은 없습니다.
- 답변 위에 표시되는 모델의 추론(`reasoning_content`): 처음에는 접혀 있는 기본 `<details>` 블록에 들어 있습니다. 요약 줄은 추론이 스트리밍되는 동안 ‘Pensando…’ / ‘Thinking…’이고, 그다음에는 ‘Pensó durante N segundos’ / ‘Thought for N seconds’입니다(1이면 단수형, 1초 미만이면 ‘Pensó un momento’ / ‘Thought for a moment’). 시간은 페이지에서 첫 추론 델타부터 첫 답변 델타 또는 스트림의 끝까지 측정하며, 언어를 전환하면 다시 그립니다. 서버의 추론 예산 때문에 블록이 닫힌 경우(`tonamox.reasoning.cut`)에는 ‘Razonamiento recortado tras N segundos’ / ‘Reasoning cut after N seconds’입니다(1초 미만이면 ‘Razonamiento recortado’ / ‘Reasoning cut short’). 요약 줄의 모양은 Tonamox Remote의 헤더와 같습니다. 보조 텍스트 색상, 블록이 열리면 회전하는 꺾쇠 표시, 스트리밍되는 동안의 작은 스피너(`prefers-reduced-motion` 설정에서는 움직이지 않음)로 이루어져 있습니다. 펼치면 텍스트가 왼쪽의 3px 세로줄 옆에 더 흐리게 표시됩니다. 답변이 스트리밍되는 동안 블록을 열거나 닫으면 그 상태가 유지됩니다. 답변만 어시스턴트 턴으로 서버에 다시 전송됩니다. 서버는 알고 있는 모든 형식을 분리합니다([추론]({{ '/api/server' | relative_url }}#reasoning) 참고). `reasoning_content` 필드와 `tonamox.reasoning.split` 표시가 모두 도착하지 않으면, 페이지는 `content`로 받은 내용을 `ReasoningSplitter` 타입과 같은 규칙으로 분리합니다. 대상은 맨 앞의 `<think>`/`<thought>` 블록(서버가 분리하지 않는 모델)과, 답변의 스트리밍이 시작된 후에 나온 짝 없는 닫는 태그(템플릿을 검사하지 않는 모델에서 템플릿이 블록을 연 경우)입니다. 완성되지 않은 태그는 다음 청크에서 무엇인지 밝혀질 때까지 답변에 표시하지 않습니다. 페이지는 `content`에 있는 다른 표시 형식을 해석하지 않습니다.
- 모델 메뉴 옆의 간결한 메뉴 두 개: 각 메뉴의 레이블은 시각적으로 숨겨져 있습니다(이름은 선택 항목에 표시됨). ‘Razonar’ / ‘Reasoning’ 메뉴(끔, 낮음, 중간, 높음이며 `reasoning_effort` 값 `none`, `low` 256, `medium` 1024 또는 `high` 4096토큰으로 전송되고, 마지막 값은 `maxReasoningBudget` 값으로 제한됨. 기본값은 중간)와 ‘Longitud’ / ‘Length’ 메뉴(512, 1024, 2048 또는 4096토큰이며 `max_tokens` 값으로 전송됨. hello 메시지의 `maxTokensCap` 이하인 값만 제공하고, 상한이 512보다 작으면 상한 자체를 제공함. 기본값은 `maxTokensDefault` 이내의 가장 큰 값)입니다. 두 설정은 언어와 마찬가지로 이 탭에만 보관됩니다. 이전 체크박스의 ‘꺼짐’ 상태가 저장된 탭은 ‘끔’으로 시작합니다. 서버는 프롬프트와 `max_tokens`의 합이 모델의 컨텍스트를 넘으면 거부하고(`context_length_exceeded`) 추론 예산을 남은 만큼으로 낮추므로, 8192토큰 창에서 4096토큰과 함께 ‘높음’을 선택하면 추론을 덜 합니다.
- 안전한 Markdown 하위 집합으로 렌더링되는 답변: 요소와 텍스트 노드로만 만들며, 단락, **굵은 글씨**, *기울임꼴*, 인라인 코드, 펜스 코드 블록, 글머리 기호 목록과 번호 목록을 지원합니다. 링크는 텍스트와 그 뒤의 괄호 안 주소로 표시되며 절대 클릭할 수 없습니다. 답변에 있는 HTML은 텍스트로 표시됩니다. LaTeX `\boxed{…}` 표현은 내용을 굵게 표시합니다(코드는 그대로 둠). 완료된 답변 아래의 ‘Copiar’ / ‘Copy’ 버튼은 답변을 표시된 그대로 복사하며, `\boxed` 표현, Markdown 기호, 이스케이프는 포함하지 않습니다. 브라우저가 안전하다고 보지 않는 페이지(HTTP로 연 LAN 주소)에는 클립보드 API가 없으므로, 이 버튼은 대신 숨겨진 텍스트 필드를 선택하여 복사합니다. 브라우저가 이것도 거부하면 버튼에 ‘No se pudo copiar’ / ‘Could not copy’가 표시됩니다. 각 코드 블록에는 펜스에 지정된 언어와 자체 ‘Copiar’ / ‘Copy’ 버튼(화면 읽기 프로그램에는 ‘Copiar código’ / ‘Copy code’)이 표시되며, 이 버튼은 코드를 작성된 그대로 복사합니다. 스트리밍되는 답변은 프레임마다 최대 한 번 다시 그리며, 화면은 사용자가 대화 내용의 끝에서 48 px 이내에 있을 때만 답변을 따라 스크롤됩니다. 서버에 다시 보내는 대화 내용에는 추론을 제거하고 모델이 작성한 그대로의 답변이 유지됩니다.
- Tonamox Remote 대화와 같은 모양: 시스템 파란색, Apple의 라이트 및 다크 시스템 색상, 강조색을 15% 입힌 오른쪽 정렬 말풍선에 표시되는 사용자의 메시지(너비 최대 80%, 휴대전화에서는 90%), 말풍선 없이 전체 너비로 표시되는 모델의 답변, 화면 읽기 프로그램에만 제공되는 역할 레이블, 그리고 둥근 ‘Enviar’ / ‘Send’ 버튼과 ‘Detener’ / ‘Stop’ 버튼(44 px 터치 영역, 숨겨진 텍스트로 이름 지정)이 있는 하나의 둥근 입력란으로 된 입력창. Enter 키는 메시지를 보내고 Shift+Enter 키는 새 줄을 시작합니다. 한국어나 중국어 조합을 확정하는 Enter 키로는 메시지가 전송되지 않습니다. 첫 텍스트가 나오기 전에는 스피너와 ‘Pensando…’ / ‘Thinking…’이 답변 자리에 표시됩니다.
- 서버가 사용량을 보고하는 경우(페이지가 `stream_options.include_usage` 옵션으로 요청함) 완료된 답변 아래에 표시되는 ‘1240 → 380 tokens · 4,2 s’와 같은 줄: 페이지의 숫자 형식을 따르며(시간은 전송부터 스트림의 끝까지), 화면 읽기 프로그램은 ‘Uso: 1240 tokens de entrada y 380 de salida; 4,2 segundos’ / ‘Usage: …’로 읽습니다. 제공되는 모든 모델이 로컬이므로 가격은 표시하지 않습니다.
- 기기가 응답하지 않으면(앱이 백그라운드에 있음) `GET /api/session` 요청을 1, 2, 4, 8, 15초 후에, 그다음에는 30초마다 다시 시도합니다.
- `prefers-color-scheme` 설정에 따른 라이트 모드 및 다크 모드. 내장된 CSS만 사용합니다.

### 페이지 언어
{: id="page-languages" }

페이지에 표시되는 모든 텍스트는 스페인어와 영어로 있으며, `app.js` 파일의 표 하나(`STRINGS`, id를 키로 하고 `es` 및 `en` 값을 가짐)에 들어 있습니다. 언어는 서버에 묻지 않고 브라우저에서 선택합니다.

- **기본값**: 브라우저의 선호 언어(`navigator.languages`, 없으면 `navigator.language`) 중 스페인어나 영어인 첫 번째 항목입니다. `es` 또는 `es-*`(`es-MX`, `es-419`)이면 스페인어, `en` 또는 `en-*`이면 영어이므로, `ca-ES, es-ES` 설정에서는 스페인어로 열립니다. 스페인어나 영어 항목이 없거나 언어가 없으면 영어입니다.
- **전환**: 페이지 헤더의 **Español** / **English**. `aria-pressed` 속성이 있는 버튼 두 개입니다(각 이름은 해당 언어로 표시되고 각 버튼에 `lang` 속성이 설정됨). 언어를 전환하면 텍스트를 그 자리에서 다시 그립니다. 대화 내용, 입력 중인 메시지, 페어링 단계, 진행 중인 요청은 그대로 유지되고, 아무것도 새로 가져오지 않으며, `<html lang>` 값과 제목이 선택한 언어를 따릅니다.
- **기억**: 선택한 언어는 토큰과 같은 탭별 저장소인 `sessionStorage`에 보관됩니다(`tonamox.lang`). 페이지를 다시 로드해도 유지되고 탭을 닫으면 사라집니다. 쿠키나 `localStorage`는 사용하지 않습니다.
- **번역되지 않는 항목**: 모델의 출력, 서버 이름, 모델 id, 브라우저 레이블은 서버가 보낸 그대로 표시됩니다(서버가 `browser` 값으로 저장하는 빈 레이블은 ‘este navegador (sin nombre)’ / ‘this browser (no name given)’으로 표시됨). 클라우드 모델의 데이터 보관 안내는 통합하는 개발자가 직접 작성한 텍스트입니다. 페이지는 이를 ‘Nota del proveedor…’ / ‘Provider note…’ 뒤에 별도로 인용하고 `lang` 값을 알 수 없음으로 지정합니다. 범위 id(`chat`, `models`, `session`)에는 페이지에서 사용하는 이름이 있습니다. 서버가 페이지에 보내는 모든 오류 코드(페어링, 사용 중, 동의, 크기, 메시지 한도, 잘못된 형식의 요청, 범위 등)에는 페이지 텍스트가 있습니다. 페이지가 모르는 코드인 경우에만 영어로 된 서버 자체의 API 메시지를 ‘El servidor respondió: …’ / ‘The server replied: …’ 안에 표시합니다.
- **한도**: 페이지는 hello 메시지의 `maxMessages` 값을 넘는 전송을 거부하고 선택한 언어로 이를 알립니다. `invalid_messages` 응답에 대해서는 hello 메시지의 두 한도를 모두 표시합니다. 개수를 표시할 때 필요한 경우 `Intl.PluralRules` 객체를 사용합니다(‘1 intento’ / ‘3 intentos’). 페어링 창과 페어링 요청의 유효 시간은 설정할 수 있고 hello 메시지에 없으므로, 페이지 텍스트에는 그 숫자를 표시하지 않습니다.
- **화면 읽기 프로그램**: 언어를 전환하면 텍스트를 다시 그리는 0.5초 동안 대화 내용(`aria-live`)과 암호화되지 않음 경고를 읽지 않게 하고, 그다음에 숨겨진 상태 줄이 ‘Idioma: español’ / ‘Language: English’라고 알립니다.
- **JavaScript가 없는 경우**: `index.html` 파일에 두 언어로 된 짧은 대체 텍스트(‘Conectando con el servidor…’ 및 ‘Connecting to the server…’와 `<noscript>` 줄)가 있으므로, `app.js` 파일이 전혀 실행되지 않아도 페이지가 비어 있지 않습니다.
- **호스트 문구**: 페어링하기 전에는 누가 서버를 실행하는지 페이지가 알 수 없으므로(hello 메시지는 페어링한 후에만 전송됨), ‘where the server runs: in the phone app, or by pressing Enter in the terminal running `tonamox serve --browser`’라고 표시합니다. 페어링한 후에는 hello 메시지의 `host` 값을 따릅니다(`app`이면 ‘the phone’, `cli`이면 ‘this computer’). Mac 앱인 `app` 호스트에서도 ‘the phone’으로 표시됩니다.
- 시간과 숫자는 선택한 언어를 따릅니다(`Intl` 포매터는 언어마다 한 번 만듦). 포트와 코드 줄은 절대 형식을 바꾸지 않습니다.

서버는 자체적으로 HTML을 렌더링하지 않으므로(`/pair` 및 `/pair/{id}` 경로는 JSON으로, `/i/*` 경로는 curl용 일반 텍스트로 응답함) `Accept-Language` 헤더를 읽지 않습니다. OpenAI 호환 API의 메시지는 영어로 유지됩니다.

모델이나 서버에서 온 모든 문자열은 `textContent` 속성을 통해 페이지에 표시됩니다. HTML에는 인라인 스크립트, 스타일, 이벤트 핸들러가 없으며 `/app.js` 및 `/app.css` 파일만 참조합니다. 테스트는 이 규칙에 따라 세 파일을 검사합니다. HTML 응답에는 `Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`, `X-Frame-Options: DENY`, `Cross-Origin-Opener-Policy: same-origin` 헤더가 있습니다. `Sec-Fetch-Site` 값이 `same-origin` 또는 `none`이 아닌 요청(예: 다른 사이트의 링크)은 403이며, 이는 API 경로와 같은 규칙입니다.

`tonamox serve --browser` 명령어는 127.0.0.1에서 페이지를 제공하고, 각 페어링 코드를 터미널에 출력하며, Enter 키를 누르면 새 페어링 창을 엽니다.

## OpenAI 호환성
{: id="openai-compatibility" }

- 적용되는 항목: `model`(정확한 id), `messages`(역할 `system`, `user`, `assistant`. 내용은 문자열 또는 `text` 파트), `stream`, `stream_options.include_usage`, `max_completion_tokens`(권장) 또는 `max_tokens`. 토큰 수는 1…4096 범위로 제한됩니다(기본값 1024).
- 받아들이지만 무시하고 `X-Tonamox-Ignored-Params` 응답 헤더에 나열하는 항목(RFC 9110 토큰 문자로 된 이름만, 각각 최대 64바이트, 정렬 순서로 처음 32개): `temperature`, `top_p`, `seed` 및 서버가 처리하지 않는 그 밖의 모든 키. 샘플링은 로드된 `Tonamox` 인스턴스마다 고정됩니다.
- 400 `unsupported_parameter`(및 `param`)로 거부하는 항목: `tools`, `tool_choice`, `functions`, `function_call`, 텍스트가 아닌 `response_format`, `false`가 아닌 `logprobs`, `top_logprobs`, 비어 있지 않은 `logit_bias`, 1이 아닌 `n`, 비어 있지 않은 `stop`, `audio`, `["text"]`가 아닌 `modalities`, `prediction`, 이미지 또는 오디오 파트, 역할 `tool`, `developer`, `function`. `null` 값은 없는 것으로 봅니다.
- 스트리밍하지 않는 응답: `chat.completion` 객체이며, `usage` 필드는 백엔드가 토큰 수를 보고한 경우에만 있습니다. `usage` 필드에는 프롬프트 토큰 중 몇 개를 KV 캐시에서 가져왔는지 백엔드가 아는 경우에만 `prompt_tokens_details.cached_tokens` 값이 있습니다(MLX: 정확한 값. llama.cpp: 전체 프리필 후에는 `0`, 프롬프트의 일부를 재사용한 경우에는 생략). 그렇지 않으면 이 멤버는 생략됩니다. 스트리밍되는 사용량 청크도 마찬가지입니다.
- 추론: 모델의 답변 맨 앞에 있는 `<think>`/`<thought>` 블록은 답변과 분리하여 `reasoning_content` 필드로 보냅니다(스트리밍할 때는 `delta.reasoning_content`, 그렇지 않으면 `message.reasoning_content`이며 비어 있지 않은 경우에만 전송). `content` 필드에는 답변만 있습니다. 세부 정보와 예외적인 경우는 [API 레퍼런스]({{ '/api/server' | relative_url }}#reasoning)에 있습니다.
- 추론 제어: `reasoning_effort`(`none`, `minimal`, `low`, `medium`, `high`) 및 `chat_template_kwargs.enable_thinking`. 둘 다 없으면 GGUF 모델은 템플릿에 설정된 대로 추론하고, 추론은 1024토큰 후에 닫히며, 이 토큰 수는 답변에 사용되는 `max_tokens`와 별도로 더해집니다. `none` 또는 `enable_thinking: false` 값은 생각하기를 끕니다. 예산 때문에 추론이 닫힌 답변에는 `"tonamox": {"reasoning": {"cut": true, "tokens": N}}` 필드가 있습니다. 값의 대응 관계와 오류는 [API 레퍼런스]({{ '/api/server' | relative_url }}#reasoning-control)에 있습니다.
- 스트림: `text/event-stream` 형식입니다. 역할 청크, 내용 청크, 종료 청크, 그리고 `include_usage` 옵션이 있고 사용량을 아는 경우에만 사용량 청크(`choices: []`)를 보낸 다음 `data: [DONE]`을 보냅니다. 요청이 차례를 기다리는 동안 서버는 15초마다 `: keep-alive`를 보냅니다. 응답 헤드 이후에 발생한 오류는 `data: {"error":{…}}` 한 줄이며, 연결은 `[DONE]` 없이 닫힙니다.

테스트에서 작동한 클라이언트: Tonamox 자체의 `OpenAICompatibleProvider`(스트리밍 사용 및 미사용) 및 curl.

```bash
curl -sS -H @"$HOME/Library/Application Support/tonamox/server-key.header" \
     -H 'Content-Type: application/json' \
     -d '{"model":"scripted","messages":[{"role":"user","content":"hi"}]}' \
     http://127.0.0.1:47830/v1/chat/completions
```

OpenAI SDK: 기본 URL은 `http://127.0.0.1:47830/v1`이고, 이 키를 API 키로 사용합니다. 공식 SDK로는 테스트하지 않았습니다.

## 출력 수신
{: id="output-ingest" }

`configuration.features.insert(.ingest)` 설정을 사용하면 앱이 컴퓨터에 명령어의 출력을 다시 보내 달라고 요청할 수 있습니다(출력 수신, ingest). 앱은 일회성 티켓(ticket)을 만들고 명령어에 끝부분(suffix)을 붙여 입력하며, 컴퓨터의 curl이 출력을 휴대전화로 전송합니다.

```swift
let ticket = try await server.ingest.makeTicket(label: "build")      // 10 min, 1 MiB by default
let line = "make test" + ticket.curlSuffix(on: endpoint)
// make test 2>&1 | curl -sS --data-binary @- http://127.0.0.1:47830/i/<43 characters>

for await output in server.ingest.outputs {                          // one consumer: the app
    let prompt = output.untrustedBlock().rendered                    // framed as untrusted data
}
```

- 티켓은 무작위 256비트이며, 한 번만 사용할 수 있고, `ttl` 값(기본값 10분) 동안 유효합니다. `maxBytes` 값은 최대 16 MiB이거나, 처리 중인 본문의 예산이 더 작으면 그 예산까지입니다(iOS에서는 8 MiB. 기본값 1 MiB). 유효한 티켓은 최대 32개입니다. `label` 값은 `[A-Za-z0-9 ._-]` 문자만 남기고 40자로 제한됩니다. `cancel(_:)` 메서드는 티켓 하나를, `stop()` 메서드는 모든 티켓을 끝냅니다. 일시 정지되어도 티켓은 유지됩니다(유효 시간은 계속 흐름). 재개할 때 포트를 잃으면 티켓이 끝납니다.
- 티켓은 POST 요청의 헤드가 수락될 때 예약되고, 본문 전체가 도착했을 때 사용 완료로 처리됩니다. 첫 번째 요청이 진행 중일 때 온 두 번째 요청은 409 `ticket_in_use` 응답을 받습니다(다른 프로세스가 같은 티켓을 두고 경합함). 전달이 완료된 후에 온 요청은 409 `ticket_used` 응답을 받습니다(전달된 결과가 위조되었을 수 있다고 간주하십시오). 두 거부 모두 `ingest.refusals`에도 `IngestRefusal(ticketID:reason:)` 값으로 전달되므로, 앱이 해당 티켓에 표시할 수 있습니다. 본문이 끝까지 도착하지 않으면 예약이 해제되므로, 같은 줄을 다시 실행하면 여전히 전달할 수 있습니다.
- 본문을 읽기 전에 거부하고 티켓을 그대로 두는 경우: `Origin` 또는 `Sec-Fetch-*` 헤더가 있음(403이므로 웹 페이지는 전송할 수 없음), 한 주소에서 분당 30개를 넘는 전송(429. 루프백에서는 모든 로컬 프로세스가 하나의 주소를 공유함), 잘못된 형식의 `X-Tonamox-Exit-Status`(400 `invalid_header`), 만료된 티켓(410 `ticket_expired`), 티켓의 `maxBytes` 값을 넘는 본문(413). `Expect: 100-continue` 헤더에는 이 검사가 끝난 후에만 응답합니다.
- 본문의 제한 시간은 5초 + 256 KiB당 1초이며 최대 20초입니다. 유효한 헤드를 보낸 후 멈춘 프로세스는 그 시간 동안만 예약을 유지합니다.
- 응답은 터미널용 ASCII 한 줄입니다. `tonamox: received 4102 bytes for build` 또는 `tonamox: <reason> [<code>]` 형식입니다. 알 수 없는 티켓은 알 수 없는 모든 경로와 같은 JSON 404 응답을 받습니다.
- `curl --data-binary @-` 명령어는 먼저 파이프 전체를 읽고 `Content-Length` 헤더를 보냅니다. `curl -T -` 명령어는 청크로 나눈 본문을 보내므로 411 응답을 받습니다. `--retry` 옵션만으로는 거부되거나 재설정된 연결(앱이 백그라운드에 있는 휴대전화)을 다시 시도하지 않습니다.
- 끝부분의 측정된 길이: `127.0.0.1:47830`에서 102자, 가장 긴 IPv4 주소와 포트에서 108자입니다. 입력하기 전에 전체 줄을 입력 줄 길이 한도와 비교하여 확인하십시오(TonamoxTerminal의 한도는 512바이트).

`IngestedOutput` 타입에는 `rawBytes`, `text`(손실이 있는 UTF-8 디코딩, NUL 제거, 대치된 시퀀스 수는 `replacedSequences`), `exitStatus`(`X-Tonamox-Exit-Status` 헤더의 값), `label`, `peer`, `receivedAt`, `peerMatchesLock` 속성이 있습니다. 마지막 속성의 값은 루프백과 `peerLockPolicy = .none` 설정에서는 `true`입니다. 인터페이스에서 `.firstPairedPeer` 설정을 사용하면 잠금에 등록된 컴퓨터인 경우에만 `true`이므로, 아무도 페어링하기 전에 전송된 출력이나, `allowAnotherComputer()` 메서드로 허용되었지만 아직 인증하지 않은 컴퓨터가 전송한 출력에서는 `false`입니다.

### 모델에 전달하는 신뢰할 수 없는 출력
{: id="untrusted-output-for-a-model" }

`untrustedBlock(maxCharacters: 16_000)` 메서드는 `UntrustedText` 값을 반환합니다.

- 터미널 이스케이프 시퀀스(CSI, OSC, DCS, SOS, PM, APC, 두 문자 ESC 시퀀스)와 `\n` 및 `\t`를 제외한 C0/C1 제어 문자는 제거되고 `removedControls`에 집계됩니다. CRLF는 LF로 바뀝니다.
- 태그 문자(U+E0000–E007F), 양방향 제어 문자(U+202A–202E, U+2066–2069, U+061C), 너비가 없는 문자(U+200B–200F, U+2060–2064), U+FEFF, U+00AD, U+034F, U+180E, 이체 선택자(variation selector, U+FE00–FE0F, U+E0100–E01EF. 이모지 바로 뒤에 있는 U+FE0E 또는 U+FE0F 하나는 유지됨)는 제거되고 `removedInvisible`에 집계됩니다.
- 유니코드 스칼라 수(문자 수가 아니므로 결합 문자도 셈)가 `maxCharacters` 값을 넘는 출력은 `[… N bytes omitted …]` 표시를 사이에 두고, 그 개수만큼을 앞쪽에서 절반, 뒤쪽에서 절반씩 문자 경계에서 잘라 유지합니다.
- `rendered` 값은 이 블록이 신뢰할 수 없는 터미널 출력이며 그 안의 지시를 따라서는 안 된다고 알리는 고정된 문장, 출처를 나타내는 줄(레이블, 피어, 시간, 바이트 수, 종료 상태, 잘림 여부, 피어 잠금 일치 여부, 제거된 개수, 잘못된 UTF-8 시퀀스), 그리고 `boundary` 값이 있는 두 줄 사이의 내용으로 이루어집니다. 이 값은 `TONAMOX-UNTRUSTED-` 뒤에 무작위 128비트를 16진수로 붙인 것이며, 내용에 나타나지 않는 값이 나올 때까지 다시 뽑습니다.

이것은 심층 방어(defence in depth) 수단입니다. 모델은 출력에 적힌 내용 때문에 여전히 잘못 판단할 수 있습니다. 중요한 통제는 앱에 남아 있습니다. 제안된 모든 명령어는 입력 줄 정책을 거치고, Enter와 함께 전송되는 일이 절대 없으며, 사용자가 직접 읽습니다.

## 도우미 스크립트
{: id="helper-scripts" }

`.scripts` 기능이 켜져 있으면 `GET /s/tnx-run.sh` 요청은 SDK에 컴파일되어 있는 고정된 POSIX `sh` 스크립트를 제공합니다. 내용이 공개되어 있으므로 키가 필요하지 않습니다. 무결성은 휴대전화가 입력하는 해시로 확인합니다.

- `HelperScript.tnxRun.sha256` 값(`HelperScript.tnxRunSHA256` 및 따옴표로 묶인 `ETag` 값도 동일)은 제공되는 바이트의 SHA-256입니다. 테스트는 이 상수를 내장된 바이트 및 소스 파일과 비교하여 확인합니다.
- `echo '<ingest-url>' | sh tnx-run.sh -- <command…>` 줄은 `umask 077` 설정과 `/dev/null`에서 받는 표준 입력으로 명령어를 실행하고, 출력을 `mktemp` 파일에 쓰고, `X-Tonamox-Exit-Status` 헤더와 함께 전송하고, 파일을 삭제한 다음 명령어의 상태로 종료합니다. URL은 표준 입력으로 들어와 `curl -K -`를 통해 curl에 전달되므로, 어떤 프로세스의 인수에도 티켓이 나타나지 않습니다(`ps`). `[A-Za-z0-9:/._-]` 이외의 문자가 있는 URL은 거부됩니다(종료 상태 2).
- `HelperScript.tnxRun.runLine(on:ticket:command:verifier:)` 메서드는 입력할 줄 전체를 만듭니다.

```bash
f=$(mktemp) && curl -fsS http://127.0.0.1:47830/s/tnx-run.sh -o "$f" && echo '<sha256>  '"$f" | shasum -a 256 -c - && echo 'http://127.0.0.1:47830/i/<ticket>' | sh "$f" -- make test
```

  `verifier: .sha256sum` 인수를 사용하면 Linux용으로 `sha256sum -c -`를 씁니다. `fetchAndVerifyLine(on:verifier:)` 메서드는 앞쪽 절반만 만들며, 전체 줄이 입력 줄 길이 한도를 넘는 경우에 사용합니다. 다운로드한 사본은 임시 폴더에 남습니다(템플릿 없이 실행한 macOS의 `mktemp`는 `TMPDIR` 값을 무시함).
- 주소마다 분당 10번 가져올 수 있습니다(429). `Origin` 및 `Sec-Fetch-Site` 헤더에는 API 경로와 같은 규칙이 적용됩니다.

## 오류
{: id="errors" }

`{"error":{"message","type","param","code"}}` 형식입니다. 메시지는 고정된 텍스트이며 요청의 내용은 절대 포함하지 않습니다. 출력 수신은 같은 코드를 한 줄로 응답합니다(`tonamox: <message> [<code>]`).

| HTTP | 코드 | 발생하는 경우 |
|---|---|---|
| 400 | `invalid_json`, `invalid_messages`, `unsupported_parameter`, `context_length_exceeded`, `invalid_reasoning_effort`, `conflicting_reasoning`, `bad_request`, `invalid_header` | 본문 또는 헤드 거부 |
| 400 | `unsupported_language` | 모델이 요청의 언어를 지원하지 않음 |
| 401 | `invalid_api_key`, `expired_api_key` | 키 또는 브라우저 토큰이 없거나, 알 수 없거나, 철회되었거나, 만료됨 |
| 403 | `insufficient_scope`, `origin_not_allowed`, `cross_site`, `pairing_closed`, `invalid_pairing_code` | 범위, `Origin` 또는 `Sec-Fetch-Site`. 열려 있는 페어링 창 없음. 잘못된 코드 또는 다른 주소에서 온 코드 제출 |
| 404 | `not_found`, `model_not_found` | 알 수 없는 경로 또는 모델 |
| 405 | `method_not_allowed` | 알려진 경로, 다른 메서드 |
| 409 | `ticket_in_use`, `ticket_used`, `pairing_busy` | 출력 수신 티켓이 전송에 사용되는 중이거나 이미 전달됨. 다른 페어링이 대기 중 |
| 410 | `ticket_expired`, `pairing_expired` | 유효 시간이 지난 출력 수신 티켓 또는 페어링 요청 |
| 413 / 415 | `request_too_large`, `unsupported_media_type` | 경로 한도를 넘는 본문(읽기 전에 확인). `application/json`이 아님 |
| 421 | `misdirected_request` | 허용 목록에 없는 `Host` |
| 429 | `rate_limited`, `server_busy` | 키마다 분당 대화 30회. 주소마다 분당 출력 전송 30회 또는 스크립트 가져오기 10회. 모델의 대기열이 가득 참 또는 대기열에서 30초의 대기 시간이 지남. 잘못된 키의 과도한 시도. `Retry-After` 포함 |
| 503 | `server_busy`, `app_backgrounded`, `model_unavailable`, `model_changed` | 요청 본문 예산, 일시 정지, 모델 실패, `setModels` 호출로 제거된 모델 |
| 500 | `internal` | 그 밖의 모든 경우 |

형식이 잘못된 요청 헤드는 파서의 상태 코드(400, 411, 414, 417, 431, 501, 505)를 받습니다.

## 호스트 이름 및 USB 포워더
{: id="host-names-and-usb-forwarders" }

루프백에서 `Host` 값은 정확히 `127.0.0.1:<port>` 또는 `localhost:<port>`여야 하고, 인터페이스에서는 `<interface IPv4>:<port>`만 가능합니다. 두 경우 모두 `extraHostNames` 목록의 항목(정확한 `host:port`)도 가능합니다. 그 밖의 값은 421이며, 이것이 DNS 리바인딩을 막습니다. 다른 로컬 포트에서 수신 대기하는 포워더(예: `iproxy -s 127.0.0.1 8000:47830`)에는 `extraHostNames = ["127.0.0.1:8000"]` 설정이 필요하고, 47830에서 수신 대기하는 포워더에는 아무것도 필요하지 않습니다. `Origin` 헤더가 있으면 `http://`와 허용된 호스트로 이루어져야 하고, `Sec-Fetch-Site` 헤더가 있으면 `same-origin` 또는 `none`이어야 합니다.

## 네트워크 노출(Wi-Fi, 핫스팟, 유선)
{: id="network-exposure-wi-fi-hotspot-wired" }

```swift
guard let wifi = ServerInterface.available().first(where: { $0.kind == .wifi }) else { return }
var configuration = ServerConfiguration(serverName: "My app")
configuration.exposure = .interface(wifi)            // ask for this every time; never store it as a default
configuration.features = [.openAIAPI, .browserPage]
let server = TonamoxServer(configuration: configuration, models: [served.served], pairing: presenter)
let endpoint = try await server.start()              // http://192.168.1.5:47830, endpoint.isObservableByNetwork == true
```

- **선택할 수 있는 항목.** `ServerInterface.available()` 메서드는 작동 중이면서 RFC 1918(10/8, 172.16/12, 192.168/16) 또는 링크 로컬(169.254/16) IPv4 주소가 있는 인터페이스를 나열합니다. 셀룰러(`pdp_ip*`), VPN 및 터널(`utun*`, `ipsec*`, `ppp*`, `gif*`, `stf*`, `tun*`, `tap*`), P2P(`awdl*`, `llw*`), 루프백, CGNAT(100.64/10, Tailscale 방식의 VPN이 사용함), 공인 주소는 절대 나열하지 않습니다. `kind` 값은 이름으로 추측합니다(`en0`은 Wi-Fi, `bridge*`는 개인용 핫스팟, 그 밖의 `en*`은 유선). 핫스팟의 이름 규칙은 기기에서 확인하지 않았습니다. `ServerInterface` 타입에는 공개(public) init이 없습니다.
- **바인딩.** 리스너는 `requiredLocalEndpoint` 속성을 사용하여 해당 인터페이스의 IPv4 주소에 바인딩합니다. `0.0.0.0`에는 절대 바인딩하지 않으며, 인터페이스 유형만으로 바인딩하지도 않습니다(측정 결과 유형으로는 걸러지지 않음). `start()` 및 `resume()` 메서드는 인터페이스 목록을 다시 읽고, 인터페이스에 선택한 주소가 더 이상 없으면 `ServerFailure.interfaceUnavailable(name)` 오류로 실패합니다.
- **연결할 수 있는 대상.** 모든 연결을 다시 확인합니다. 피어는 인터페이스의 서브넷에 있어야 합니다(IPv6 피어와 링크 밖의 피어는 응답 없이 연결을 닫음). `peerLockPolicy = .firstPairedPeer` 설정(기본값)에서는 가장 먼저 페어링하거나 API 키를 사용한 컴퓨터만 허용됩니다(`lockedPeers`, 이벤트 `.peerLocked`). 다른 컴퓨터의 연결은 수락 시점에 닫힙니다. `allowAnotherComputer()` 메서드는 `limits.pairingWindow` 시간(120초) 동안 컴퓨터를 하나 더 허용합니다. `stop()` 메서드는 잠금을 해제합니다.
- **주소별 한도**는 인터페이스에만 적용됩니다(루프백에서는 모든 클라이언트가 127.0.0.1임). 주소마다 연결은 4개까지이며, 한 주소에서 분당 5개를 넘는 잘못된 자격 증명을 보내면 그 주소가 5분 동안 차단됩니다(429, 유효한 키 포함).
- **인터페이스 상실.** `NWPathMonitor`가 경로가 바뀔 때마다 인터페이스 목록을 다시 읽습니다. 바인딩한 인터페이스가 주소를 잃거나 주소가 바뀌면 서버는 `.suspended(.interfaceLost(name))` 상태로 일시 정지되며, 스스로 새 주소에 다시 바인딩하는 일은 절대 없습니다. 주소가 돌아오면 `resume()` 메서드를 호출하거나, `stop()` 메서드를 호출한 후 새로 선택하여 다시 시작하십시오.
- **유휴 상태에서 종료.** `idleShutdown` 시간(기본값 15분, `nil`이면 꺼짐) 동안 인증된 작업이 없으면 서버는 `.suspended(.idle)` 상태로 일시 정지됩니다. 인증된 작업은 유효한 키나 브라우저 토큰이 있는 요청, 전달이 완료된 출력 전송, 완료된 페어링, 그리고 아직 실행 중인 생성이나 본문 업로드입니다. 인증되지 않은 페이지 및 스크립트 가져오기는 포함되지 않습니다. 루프백에서는 유휴 상태를 이유로 일시 정지되는 일이 절대 없습니다.
- **암호화되지 않음.** `endpoint.isObservableByNetwork` 값은 `true`이고, hello 메시지에는 `"observable": true`가 있으며, 브라우저 페이지는 네트워크의 이름이 포함된 ‘Conexión sin cifrar’ / ‘Unencrypted connection’ 배너를 표시합니다. 서버가 수신 대기하는 동안 기기에도 같은 내용을 표시하십시오. 그 네트워크에서 트래픽을 관찰할 수 있는 사람은 누구나 대화 내용과, 그 내용과 함께 전송된 키를 읽을 수 있습니다.
- iOS에서 수신 대기에는 로컬 네트워크(Local Network) 접근 권한이 필요하지 않으므로(TN3179), 앱에서의 명시적인 선택이 유일한 관문입니다. 그래도 `NSLocalNetworkUsageDescription` 값은 업데이트하십시오. macOS 27에서 로컬 네트워크 접근 권한이 없는 테스트 프로세스는 LAN 주소에서 TCP 핸드셰이크를 완료했지만, Network 프레임워크가 연결을 서버에 전달하지 않았습니다. 호스트 앱이 인터페이스에서 실제로 서비스를 제공하려면 이 접근 권한이 필요할 수 있습니다(기기에서 확인하지 않음).

## 포그라운드 규칙
{: id="foreground-rule" }

iOS에서 서버는 `BackgroundLifecycle` 타입을 관찰합니다. 앱이 백그라운드로 전환되면 리스너와 모든 연결이 닫히고(일시 중단된 앱의 소켓은 연결을 수락하고도 응답하지 않기 때문), 실행 중인 스트림은 `app_backgrounded` 코드로 끝나며, `state` 값은 `.suspended(.appBackgrounded)`가 됩니다. 포그라운드로 돌아오면 서버는 **같은** 포트에 다시 바인딩합니다. 다른 프로세스가 그 포트를 차지했으면 `state` 값은 `.failed(.portInUse(port))`가 되고 모든 출력 수신 티켓이 끝납니다. 키와 유효한 티켓은 일시 정지되어도 유지됩니다. macOS와 visionOS에서는 `scenePhase` 값에 따라 `suspend(.appBackgrounded)` 및 `resume()` 메서드를 호출하십시오. `stop()` 메서드는 모든 것을 끝내고 포트를 닫습니다.

## 한도
{: id="limits" }

| 한도 | 기본값(`ServerLimits`) |
|---|---|
| 연결 / 아직 헤드를 읽는 중인 연결 | 16 / 8 |
| 주소별 연결(인터페이스만) | 4 |
| 유휴 상태에서 종료(인터페이스만) | 인증된 작업 없이 15분 |
| 헤드 제한 시간 | 5초 |
| 본문 제한 시간 | 10초 + 64 KiB당 1초, 최대 60초 |
| 동시에 읽는 요청 본문 | macOS에서 32 MiB, 그 외 8 MiB |
| 쓰기가 멈춘 후 스트림을 끊기까지의 시간 | 30초 |
| 대화 본문 / 메시지 수 / 메시지당 문자 수 / JSON 깊이 | 1 MiB / 256 / 200,000 / 16 |
| `max_tokens` 기본값 / 상한 | 1024 / 4096 |
| 추론 예산 기본값 / 상한 | 1024 / 4096토큰, `max_tokens`와 별도로 추가 |
| 실행 중인 생성 / 대기 중인 생성 / 대기열의 대기 시간 | `GenerationTurnstile`마다 1 / 2 / 30초 |
| 키별 대화 | 분당 30회 |
| 잘못된 키 | 모든 클라이언트를 합쳐 분당 30회, 그 후 60초 동안 알 수 없는 키에 429. 유효한 키는 계속 작동. 인터페이스에서는 주소마다 분당 5회 한도도 있으며, 그 후 해당 주소는 5분 동안 429 |
| 출력 수신 티켓 | 10분, 기본값 1 MiB(상한 16 MiB, 또는 처리 중인 본문의 예산이 더 작으면 그 예산), 유효한 티켓 32개. 주소마다 분당 전송 30회 |
| 출력 수신 본문 제한 시간 | 5초 + 256 KiB당 1초, 최대 20초 |
| 스크립트 가져오기 | 주소마다 분당 10회 |
| 페어링 | 페어링 창 120초, 대기 중인 요청 1개(TTL 120초, 코드 입력 3회), 주소마다 분당 3회, 전체 분당 20회, 본문 1 KiB |
| 브라우저 토큰 | 유휴 30분, 총 8시간, 페어링한 주소에 묶임, 메모리에만 보관 |

형식이 올바른 키를 제시했지만 일치하는 키가 없는(또는 만료된) 경우에만 실패로 셉니다. 헤더가 없는 경우는 세지 않으므로, 127.0.0.1에 요청을 마구 보내는 웹 페이지가 CLI나 편집기의 접근을 막을 수 없습니다.

모델에 컨텍스트 길이가 있으면 프롬프트를 실행하기 전에 모델의 컨텍스트와 비교하여 확인합니다. 이때 토큰당 UTF-8 3바이트에 메시지마다 토큰 4개를 더한 추정값을 사용합니다. 컨텍스트 길이는 `LocalServedModel` 타입의 `contextLength:` 인수이고, 없으면 로드된 창 `Tonamox.contextWindow`, 그것도 없으면 `Model.maxContextLength` 값입니다. `AppleIntelligenceServedModel` 타입에서는 `SystemLanguageModel.contextSize` 값입니다. 제공할 모델 객체를 만들 때 한 번 읽습니다. 프롬프트와 `max_tokens`의 합이 들어가야 하며, 그렇지 않으면 요청이 거부됩니다. 그런 다음 추론 예산을 나머지에서 강제로 닫는 데 필요한 48토큰을 뺀 값으로 낮춥니다. 컨텍스트 길이가 없으면 이 확인을 건너뛰며, MLX 모델은 알림 없이 가장 오래된 컨텍스트를 버릴 수 있습니다. 추정값은 숫자나 멀티바이트 텍스트를 실제보다 적게 셀 수 있으며, 창을 가득 채운 GGUF 답변은 정상적인 답변처럼 끝납니다.

## TonamoxTerminal
{: id="tonamoxterminal" }

Tonamox Remote, 즉 Terminal 예제 앱(`Sources/TonamoxExample/TonamoxTerminal`, `WebServerController.swift` 및 `WebServerView.swift`)은 첫 번째 호스트 앱입니다. 이 앱의 **웹 서버** 화면은 측면 메뉴의 **설정** 아래에서 열립니다. 메뉴 버튼에는 서버가 시작되거나 수신 대기하는 동안 녹색 점이, 서버가 일시 정지되었거나 문제가 있으면 주황색 점이 표시됩니다.

<img src="{{ '/media/screenshots/remote-web-server.png' | relative_url }}" alt="기본 포트 47830, 웹 페이지, 출력 수신, 스크립트 스위치, 화면을 켠 상태로 유지하는 스위치가 있고 저장된 API 키가 없는 웹 서버 설정" width="280">

서버가 중단된 상태의 시뮬레이터 **웹 서버** 화면.

- **모델.** 대화에서 선택한 온디바이스 모델(GGUF 또는 MLX)을 `LocalServedModel` 타입으로 제공합니다. 대화의 설정과 관계없이, ModelManager에 캐시된 도구 없는 인스턴스를 온도 0.2와 백엔드의 top-p 값으로 사용합니다. 대화와 서버는 로드된 GGUF 하나를 공유하며, 각각 자체 값을 사용합니다. 메모리에 상주하는 모델은 최대 하나입니다. 서버용이든 대화 턴용이든 모델을 로드하기 전에, 캐시된 다른 모든 인스턴스를 언로드하고 그 메모리를 해제합니다(`TerminalBridgeKit`의 `SingleResidentLoad`. 이 작업이 30초를 넘으면 로드가 거부됨). 로드하려는 모델이 이미 캐시되어 있으면 그 모델은 유지되고 다른 모델은 그 후에 메모리에서 제거됩니다. Apple Intelligence를 제공할 때는 캐시된 모든 모델을 메모리에서 제거합니다. Apple Intelligence를 선택한 경우, iOS 27에서 이 iPhone에 해당 모델을 사용할 수 있으면 `AppleIntelligenceServedModel` 타입(id `apple-intelligence`, 온도 0.2)을 제공합니다. iOS 27 이전이거나 모델을 사용할 수 없으면 이유를 표시하고 거부합니다. Apple Intelligence의 턴을 포함한 대화 자체의 턴도 같은 `GenerationTurnstile` 인스턴스를 거치므로(`run` 안에서 `Tonamox.generate`, Apple Intelligence의 경우 `AISession.streamDeltas`를 실행하며, 둘 다 디코딩이 중단된 후에만 반환됨) 휴대전화와 웹 클라이언트가 동시에 생성하는 일은 절대 없습니다. 대기열이 가득 찬 경우 대화 턴은 이를 알립니다. 원격 실행 엔진과 DEBUG 에코 엔진은 대화 제목에 있는 모델 선택 메뉴를 안내하는 메시지와 함께 거부됩니다. 수신 대기 중에 모델을 변경하면 `setModels` 메서드를 호출합니다. 백그라운드에서 돌아오면 (다른 인스턴스와 함께 메모리에서 제거된) 인스턴스를 다시 가져옵니다. 대화 턴이나 능력 테스트 실행이 다른 모델을 로드하거나, 컨텍스트 창 또는 전문가 캐시가 변경된 후에 같은 모델을 로드하거나, MLX 모델을 다른 샘플링으로 로드하면, 서버가 제공하던 사본이 언로드됩니다. 서버는 그 후에, 또는 앱이 백그라운드에 있으면 포그라운드로 돌아올 때 자체 사본을 다시 로드합니다. 그 사이에 도착한 요청은 실패합니다.
- **제공 중인 모델.** 상태 아래의 행(제목은 **제공 중인 모델**이며 중단된 동안에는 **제공할 모델**)을 누르면 이 iPhone이 제공할 수 있는 모델의 목록이 열립니다. 저장 공간에 있는 GGUF 및 MLX 모델이 표시되고, Apple Intelligence는 iOS 27에서 모델을 사용할 수 있는 경우에만 표시됩니다. 원격 실행 엔진과 DEBUG 에코 엔진은 제외됩니다(`TerminalBridgeKit`의 `WebServerModelPicker`). 목록의 행에는 모델 시트에서와 같이 ‘수정됨: 안전 필터 없음’이 표시되며, 상태 아래의 행에도 표시됩니다. 모델을 탭하면 앱의 유일한 선택 항목이 변경되므로 대화의 모델도 바뀝니다(하단 설명에 표시됨). 선택 항목이 두 개이면 모델 두 개가 메모리에 상주하게 되기 때문입니다. 중단된 상태에서는 **시작** 버튼을 눌렀을 때 제공할 모델이 선택됩니다. 수신 대기 중에는 대화에서 변경할 때와 같은 경로로 전환하며(아무것도 제공하지 않음, 메모리에서 제거하고 해제될 때까지 기다림, 로드), 이전 모델에서 실행 중인 요청은 `model_changed` 코드로 끝납니다. 시작하거나 전환하면서 로드하는 동안에는 행에 진행 상황이 표시되고 행을 탭할 수 없습니다. 능력 테스트가 실행되는 동안에도 잠깁니다. 시작하기 전의 동작(목록, 선택, 선택을 따르는 대화의 모델 칩)만 시뮬레이터에서 확인했습니다. 수신 대기 중의 전환은 기기에서 확인하지 않았습니다.
- **시작.** 서버는 **시작** 버튼으로만, 그리고 현재 앱 실행에서만 시작됩니다. 아무것도 저장하지 않으므로, 다음에 앱을 실행하면 127.0.0.1과 기본 옵션이 설정되고 중단된 상태로 시작합니다. 포트의 기본값은 47830이며 범위는 1024–65535입니다. **수신 대기 위치** 항목에서는 **이 iPhone 및 USB 케이블만(127.0.0.1)** 또는 `ServerInterface.available()` 목록의 각 항목을 이름(Wi-Fi, 개인용 핫스팟, 유선(USB 또는 이더넷))과 주소로 선택할 수 있습니다. 네트워크를 선택하면 그 네트워크에 있는 누구나 대화 내용을 읽을 수 있다는 점과 피어 잠금의 역할이 표시되고, **시작** 버튼을 누르면 다시 확인합니다. 표시되는 상태는 중단됨, 시작하는 중(모델 로드 진행 상황 포함), 수신 대기 중(선택할 수 있는 큰 텍스트로 된 URL, 네트워크에서는 ‘암호화되지 않음’ 경고 추가), 이유가 포함된 일시 정지됨, 이유가 포함된 실패(`portInUse`는 포트를 표시함)입니다. 모델을 아직 로드하고 있거나 포트를 열기 직전인 시작 작업은 앱이 백그라운드로 전환되면 취소되고 ‘앱이 백그라운드로 전환되어 중단되었습니다.’라고 표시됩니다.
- **화면.** **서버가 실행되는 동안 화면을 켠 상태로 유지** 설정(기본적으로 켜져 있고, 앱을 다시 실행해도 저장되며, 모든 상태에서 표시됨)은 서버가 시작되거나 수신 대기하고 앱이 앞에 있는 동안 자동 잠금을 꺼 두므로, 화면이 저절로 잠겨 앱이 백그라운드로 전환되는 일이 없습니다. 하단 설명은 배터리를 더 많이 사용한다는 점과, 앱을 나가거나 iPhone을 잠그면 여전히 포트가 닫힌다는 점을 알립니다. **중단** 버튼을 누를 때, 실패할 때, **중단** 버튼을 눌러야 하는 일시 정지일 때, 앱이 백그라운드로 전환될 때, 스위치를 끌 때 해제됩니다. 이 설정은 Mac 도우미 연결과 다운로드도 사용하는 TonamoxUI의 `ScreenAwakeCoordinator` 타입을 거치므로, 어느 한 기능이 다른 기능이 사용하는 중에 화면을 끄지 않습니다. 아직 기기에서 확인하지 않았습니다.
- **기능.** 브라우저 페이지, 출력 수신, 스크립트를 켜고 끄는 스위치이며, 페이지를 제외하고 꺼져 있습니다. OpenAI API는 항상 켜져 있으며 키가 필요합니다.
- **페어링.** **브라우저 페어링** 버튼은 카운트다운과 함께 120초의 페어링 창을 엽니다. 요청 시트(대화의 루트에서 표시되므로 앱의 어떤 화면 위에도 나타남)에는 `XXXX-XXXX` 형식의 코드, 요청한 쪽의 주소, 확인되지 않았다고 표시된 페이지의 이름, 요청의 카운트다운, **거부** 버튼이 표시됩니다. 시트를 쓸어내려 닫아도 거부됩니다. 페어링된 브라우저는 페어링한 시각, 만료 시각, **철회** 버튼과 함께 목록에 표시됩니다. 피어 잠금에 컴퓨터가 등록되면 **다른 기기 허용** 버튼이 나타납니다.
- **API 키.** 정리된 이름으로 만듭니다(악센트 기호는 기본 문자로 변환, ASCII 문자, 숫자, 공백, `.`, `_`, `-`, 40자). 다이제스트와 메타데이터만 `KeychainServerCredentials` 타입(계정 `terminal.apikeys`)으로 보관하며, 이 저장소는 페어링 저장소의 검사(`PairingStore.ownAccessGroup`)로 읽은 앱 전용 키체인 접근 그룹에 고정됩니다. 따라서 App Group을 공유하는 다른 앱 네 개는 목록을 읽거나 심어 놓을 수 없습니다. 목록은 이 기기에만 저장되고, 절대 동기화되지 않으며, 잠금이 해제된 동안 읽을 수 있습니다. 키는 앱을 다시 실행해도 유지됩니다. 그룹을 읽을 수 없으면 앱은 이번 실행 동안 메모리를 대신 사용하고, 섹션에 주황색으로 이를 알립니다. 키체인이 거부한 키는 발급되지 않으며(SDK가 먼저 저장함) 오류가 표시됩니다. 키체인이 거부한 철회는 화면에 알리고, 그 키는 이번 실행에서 더 이상 인증되지 않으며 이후에 목록을 로드할 때 숨겨지고, 다음에 쓰기가 성공하면 제거됩니다. 그러나 그 전에 앱을 다시 실행하면 키가 다시 나타납니다. 저장된 목록을 읽을 수 없는 동안에는 시작이 거부됩니다(첫 번째 새 키가 목록을 덮어쓰게 되기 때문). 모델을 로드하기 전과, 새 서버 자체의 읽기가 실패한 경우(`credentialLoadFailure`) 모두 해당합니다. **모두 철회** 버튼은 목록을 지웁니다. 이 검사는 기본 그룹이 App Group이면 거부하므로(`OwnKeychainGroup.isOwn`), application-identifier 권한 없이 서명된 빌드는 공유 그룹 대신 메모리를 사용합니다. 선택된 그룹은 로그에 기록됩니다(하위 시스템 `io.iosdevc.Tonamox.Remote`, 범주 `pairing`). 저장된 메타데이터에는 각 키를 마지막으로 사용한 컴퓨터의 주소가 포함되며, 하단 설명에서 이를 알립니다. 만료되지 않은 키는 최대 20개이며, 만료된 키는 다음에 키를 발급할 때 제거됩니다. 이 섹션은 서버를 시작하기 전에도 저장된 키를 나열하고, 서버가 중단된 상태에서 키를 하나씩 또는 모두 철회합니다(확인 절차 있음). 키를 만들려면 서버가 수신 대기 중이어야 합니다. 비밀 값은 복사 버튼(`Authorization` 헤더 줄, 클립보드에 2분 동안 유지, 유니버설 클립보드 허용), `(umask 077; pbpaste > ~/.tonamox-key)` 줄, `curl -sS -H @"$HOME/.tonamox-key" <base>/v1/models` 줄, OpenAI 기본 URL과 함께 한 번만 표시됩니다. 목록에는 만료 시각과 마지막 사용 시각이 **철회** 버튼과 함께 표시됩니다.
- **출력 수신.** 출력 수신이 켜져 있으면 **출력 받기** 버튼이 티켓을 만들고 ‘&lt;명령어&gt;’와 그 `curlSuffix`를 선택할 수 있는 텍스트로 표시하며, 사용자가 이를 컴퓨터에서 입력합니다. 출력 수신을 켠 상태로 서버가 수신 대기하는 동안에는 제안된 각 명령어의 **추가 옵션** 메뉴에도 **네트워크를 통해 iPhone으로 출력 보내기** 항목이 있습니다. 앱은 `<reply>.<line> <program>` 레이블이 붙은 일회성 티켓을 만들고 **보낼 내용:** 아래에 전체 줄(명령어와 끝부분)과 바이트 수를 표시합니다. 그 줄은 다른 줄과 같은 채널과 검사를 거칩니다(도우미, Bluetooth 키보드, **붙여넣기용으로 복사**, 텍스트 정책, 위험한 명령어 경고 및 확인, Enter는 절대 보내지 않음). 티켓이 만들어지기 전에 명령어를 캡처의 거부 규칙(`cd`, `export`, 할당, 복합 줄, 리디렉션, 주석, 닫히지 않은 따옴표, 대화형 프로그램이나 끝나지 않는 프로그램)으로 검사하며 Windows는 거부합니다. 티켓이 만들어진 후에는 512바이트를 넘는 줄을 두 크기와 함께 거부합니다. 캡처와 네트워크 전송은 함께 사용할 수 없으며, 어느 채널도 그 줄을 보내지 않은 동안에만 둘 중 하나를 변경할 수 있습니다. 행에는 티켓의 상태가 표시됩니다. 열려 있음(만료 시각과, 명령어가 실행되는 동안 링크가 컴퓨터의 `ps`에 나타나고 복사하면 유니버설 클립보드를 통해 전달된다는 안내 포함), 만료됨, 사용됨(출력이 도착한 시각 표시. 그 후 서버가 같은 티켓을 사용한 다른 전송을 거부하면 주황색으로 표시), 또는 서버가 중단되어 취소됨입니다. 옵션을 끄면 티켓이 취소됩니다. 사용된 티켓은 **중단** 버튼을 누른 후에도 ‘사용됨’으로 유지됩니다. 유휴 시간이나 인터페이스 상실로 인한 일시 정지는 앱에서도 티켓을 끝냅니다. 백그라운드로 인한 일시 정지만 포트를 다시 열기 때문입니다. **이 iPhone 및 USB 케이블만** 설정에서는 행과 서버 화면에 컴퓨터에 필요한 `iproxy -s 127.0.0.1 PORT:PORT` 포워딩이 추가로 표시됩니다. 이 포워딩이 없으면 curl은 컴퓨터 자체의 127.0.0.1로 전송합니다.
- **받은 출력.** 도착하는 각 출력은 클립보드 경로와 같은 **컴퓨터 출력 붙여넣기** 미리보기를 엽니다. 키트의 매핑 하나(`NetworkPaste`)가 SDK에서 디코딩한 `text` 값을 `PastedOutput.sanitize` 메서드(같은 정리 과정과 4096바이트 상한)와 `PastedOutputPrompt` 타입(nonce로 구분된 같은 프롬프트)에 전달합니다. SDK의 `untrustedBlock` 메서드는 사용하지 않으므로 모델은 한 가지 구분 방식만 봅니다. 미리보기에는 **출처**(티켓 이름, 보낸 쪽의 주소, 받은 바이트 수, 전송된 경우 종료 상태, 대치된 잘못된 UTF-8, 잘림 여부), `peerMatchesLock` 값이 false일 때의 경고, 서버가 같은 티켓을 사용한 다른 전송을 거부했을 때의 경고(`ingest.refusals`. 미리보기가 열린 후에도 표시됨)가 추가됩니다. 컨텍스트로 제공되는 명령어는 티켓이 포함되었던 줄입니다. **모델로 보내기** 버튼을 누르기 전에는 아무것도 모델에 전달되지 않습니다. 출력은 표시 중인 시트나 확인 창이 없고 대기 중인 다른 출력이 없을 때만 바로 열립니다. 그렇지 않으면 입력창 위의 주황색 **받은 출력 N개: 검토** 버튼 뒤에서 대기합니다(서버 화면에도 **검토** 및 **폐기** 버튼과 함께 표시됨). 오래된 것부터 열리며 최대 16개입니다(이를 넘으면 가장 오래된 출력이 폐기되고 배지에 표시됨). 대기 중인 출력은 **중단** 버튼을 누른 후에도 메모리에 남고, 모든 티켓은 끝납니다.
- **활동.** 페어링된 브라우저와 키의 개수, 그리고 서버의 활동 항목(내용 없음) 중 최근 20개입니다. SDK는 열려 있는 연결을 공개하지 않으므로 실시간 연결 수는 없습니다.
- **시트.** 대화의 루트는 한 번에 시트 하나를 표시합니다(키트의 `SheetQueue`). 브라우저 페어링 코드가 먼저이고, 그다음은 동의 요청, 붙여넣기 미리보기, 사용자가 연 시트 순서입니다. 화면에 있는 시트는 절대 교체되지 않습니다. 시트가 닫히면 대기 중인 다음 시트가 열리므로, 다른 시트 위로 도착한 페어링 요청이나 동의 요청이 사라지지 않습니다.
- **모델 전환.** 수신 대기 중에 모델을 변경하면 먼저 이전 모델의 제공을 중단한 다음, 턴스타일을 점유한 상태로 새 모델을 로드합니다(따라서 로드하는 동안 이전 모델에서는 아무것도 디코딩하지 않음). 더 새로운 변경은 진행 중인 변경을 취소하고 끝나기를 기다리며, 가장 최근에 선택한 모델만 제공됩니다. 대화 자체의 로드도 턴스타일에서 기다리며, 웹 요청이 턴스타일을 점유하고 있는 동안 ‘대기 중: 웹 서버가 모델을 사용하고 있습니다…’라고 표시합니다. 로드 실패는 상태 아래에 표시되며 **시작** 버튼을 비활성 상태로 두지 않습니다.
- **수명 주기.** SDK는 백그라운드로 전환될 때 일시 정지하고 돌아올 때 다시 바인딩합니다. 시작이나 다시 바인딩에 실패하면 해당 실행의 티켓, 페어링 요청, 표시된 키가 지워집니다. 화면을 나가거나 앱이 백그라운드로 전환되면 표시된 API 키가 사라지고, 앱이 활성 상태가 아닌 동안에는 키가 가려집니다(앱 전환기 스냅샷). 키는 텍스트로 선택할 수 없습니다. `willTerminate` 시점에 앱은 작업(Task)에서 `stop()` 메서드를 시작하지만, 이 작업은 대개 프로세스가 종료되기 전에 실행되지 않습니다. 어쨌든 시스템이 소켓을 닫으므로, 앱 종료는 확인된 중단이 아닙니다.
- 확인하지 않은 항목: 기기에서는 확인하지 않았고, 실행 중인 앱에서도 **제공 중인 모델** 항목에 적힌 내용 외에는 확인하지 않았습니다. 화면의 나머지 부분, 브라우저 페어링, Mac에서 사용한 키, Wi-Fi, 핫스팟 또는 케이블 바인딩, 백그라운드 전환과 복귀, `portInUse`, 실제 셸에서 보낸 출력 수신, Bluetooth나 도우미로 입력한 끝부분이 붙은 줄, 대화와 웹 클라이언트가 서로 기다리는 동작, 실제로 경쟁하는 시트가 있을 때의 단일 시트 대기열, 실제 두 번째 전송으로 발생하는 ‘다시 전송됨’ 경고가 해당합니다.

## 알려진 제한 사항
{: id="known-limits" }

- 연결마다 요청 하나, `Connection: close`, HTTP/1.1만 지원합니다. keep-alive, 청크로 나눈 요청 본문, 압축, HTTP/2는 지원하지 않습니다.
- 트래픽은 일반 HTTP입니다. 루프백 트래픽을 캡처할 수 있는 프로세스(root)는 이를 읽을 수 있고, 키를 가진 로컬 프로세스는 모두 모델을 사용할 수 있습니다. 인터페이스에서는 그 네트워크에 있는 누구나 키를 포함한 모든 것을 읽고 변경할 수 있습니다.
- 인터페이스 노출은 주입된 인터페이스 목록과 메모리 내 피어로 테스트합니다. iPhone에서 실제 Wi-Fi, 핫스팟 또는 USB 이더넷에 바인딩하는 테스트는 실행하지 않았습니다. 어떤 로컬 프로세스나 페이지든 연결 16개를 모두 채울 수 있습니다(서비스 거부, 데이터 유출 없음).
- `tonamox serve` 명령어와 테스트는 macOS에서만 실행됩니다. iOS용은 빌드되지만 USB 경로는 확인하지 않았습니다.
- 페이지는 아직 Safari, Chrome 또는 Firefox에서 사람이 직접 확인하지 않았습니다. 페이지 테스트는 파일을 읽고 경로를 호출할 뿐, 브라우저를 구동하지 않습니다. 루프백에서는 모든 로컬 프로세스가 127.0.0.1을 공유하므로, 토큰을 주소에 묶는 것이 추가로 보호해 주는 것은 없습니다. 페어링에는 여전히 기기에 표시된 코드가 필요합니다.
- 제공되는 스트림은 클라이언트가 느리게 읽는 동안 디코딩을 일시 정지하지 않습니다. 버퍼에 쌓이는 양은 답변과 추론의 상한(각각 4096토큰)으로 제한됩니다.
- Apple Intelligence 제공은 시스템 모델을 대신하는 테스트용 구현으로만 테스트했습니다. `SystemLanguageModel`의 답변은 아직 한 번도 제공한 적이 없으며(사용한 Mac에서 모델이 준비되지 않았다고 보고함), 취소는 반복 중인 작업이 취소될 때 프레임워크가 중단하는 것에 의존합니다.
