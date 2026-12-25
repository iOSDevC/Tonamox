---
layout: docs
title: 대화 및 기록
description: "ConversationStore로 여러 턴 대화의 기록을 저장하고, 컨텍스트 창 관리, 자동 제목, 요약을 사용하는 방법입니다."
lang: ko
source_rev: 31cd94a7f1555ec36230c40cecda0d9edb50c621
source_hash: a68d8093d04b9344
source_date: "2026-12-25"
search_exclude: true
---

# 대화 및 기록
{: .no_toc id="conversations--history" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## ConversationStore
{: id="conversationstore" }

`ConversationStore` 타입은 액터(actor) 기반의 SQLite 저장소입니다(외부 의존성 없음). 모든 읽기와 쓰기는 자동으로 직렬화되므로 어떤 작업(task)에서든 안전하게 호출할 수 있습니다.

```swift
import TonamoxCore

let store = ConversationStore.shared

// Create a conversation
let conv = try await store.createConversation(
    model: .qwen35_2b_slim_text,
    title: "Finance assistant"
)

// List all conversations
let conversations = try await store.allConversations()

// Full-text search: turns containing any of the words, best match first
let results = try await store.search("VAT Mexico")

// Delete
try await store.deleteConversation(id: conv.id)
```

### 기록이 저장되는 위치
{: id="where-the-history-is-stored" }

`ConversationStore.shared` 인스턴스는 `ConversationStore(directory: nil)` 형태로 만든 다른 모든 인스턴스와 마찬가지로 `<Application Support>/AuraLocal/conversations.sqlite` 경로에 데이터베이스를 보관합니다. `ConversationStore(directory:)` 이니셜라이저를 사용하면 다른 폴더를 지정할 수 있습니다. 모든 호출은 필요할 때 데이터베이스를 열므로 `open()` 호출은 선택 사항입니다.

`TonamoxSharedStorage.configure(appGroup:)` 메서드를 사용하면([앱 간 저장 공간 공유]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group) 참고) 기본 저장소는 iOS에서(그리고 해당 그룹의 권한(entitlement)이 있는 샌드박스 Mac 앱에서) App Group의 컨테이너에 위치하며, 그룹의 모든 앱이 하나의 기록을 봅니다.

- **기존 기록은 이동하지 않고 복사합니다.** 한 프로세스에서 공유 파일을 처음 열기 전에, 앱 전용 `conversations.sqlite` 파일을 읽기 전용으로 열어 WAL까지 포함한 스냅샷을 만듭니다. 그룹에 아직 저장소가 없으면 이 스냅샷이 그룹의 저장소가 됩니다. 저장소가 있으면 스냅샷의 대화와 턴을 `INSERT OR IGNORE` 구문으로 추가하므로, 그룹에 이미 있는 행은 그대로 유지되고 추가된 턴은 검색할 수 있게 됩니다. 앱 전용 파일 옆에 있는 `conversations.sqlite.merged-into-group` 표시 파일이 이후의 병합을 막으므로, 공유 저장소에서 삭제한 대화는 다시 나타나지 않습니다. 앱 전용 파일은 절대 변경되지 않으며, 앱의 이전 빌드는 계속 이 파일을 읽습니다.
- **동시에 실행되는 두 앱.** 각 연결은 다른 앱의 쓰기 잠금이 있으면 `SQLITE_BUSY` 오류로 실패하는 대신 최대 3초(`busy_timeout`) 동안 기다립니다. 이는 공유 여부와 관계없이 모든 저장소에 적용됩니다.
- **백그라운드에서**(iOS 및 iPadOS). 앱이 백그라운드로 전환되면 기본 저장소는 백그라운드 작업 안에서 유휴 연결을 닫습니다. 공유 컨테이너의 SQLite 잠금을 여전히 갖고 있는 일시 중단된 앱을 iOS가 강제로 종료하기 때문입니다. 앱이 포그라운드로 돌아올 때까지 `ConversationStore` 타입에 대한 모든 호출은 데이터베이스를 열고, 각자의 백그라운드 작업 안에서 실행된 다음, 데이터베이스를 다시 닫습니다. 백그라운드 상태에서 수행하는 쓰기는 거부되지 않습니다. 예를 들어 백그라운드 전환으로 생성이 중단될 때 그때까지의 답변을 저장하는 쓰기도 마찬가지입니다.
- **변경 신호.** 모든 쓰기(`createConversation`, `updateTitle`, `deleteConversation`, `appendTurn`, `deleteTurn`, `pruneAndSummarize`)는 `.conversations` 값과 함께 `TonamoxSharedStorage.didChangeNotification` 알림을 게시합니다. 그룹이 있으면 이 알림은 그룹에서 실행 중인 다른 앱에도 전달됩니다. SDK에는 이 알림을 받아 다시 로드하는 부분이 없습니다. 대화 목록을 최신 상태로 유지하려면 이 알림을 관찰하고, 씬이 활성화될 때도 다시 로드하십시오.

App Sandbox를 사용하지 않는 Mac에서는 저장소가 `~/Library/Application Support/AuraLocal/conversations.sqlite` 경로에 그대로 있으며, `tonamox` CLI와 해당 사용자의 샌드박스되지 않은 다른 모든 프로세스가 이미 이 파일을 공유합니다.

---

## 여러 턴 대화
{: id="multi-turn-chat" }

`chat` 또는 `stream` 호출에 `conversationID` 값을 전달하십시오. 컨텍스트는 자동으로 로드됩니다.

```swift
let llm = try await Tonamox.text(.qwen35_2b_slim_text)

let reply1 = try await llm.chat("What is 2+2?", in: conv.id)
let reply2 = try await llm.chat("Why?", in: conv.id)  // has full context

// Streaming with history
for try await token in llm.stream("Tell me more", in: conv.id) {
    print(token, terminator: "")
}
```

호출할 때마다 Tonamox는 먼저 `maxContextTokens` 값에 들어가는 만큼 최신 턴을 로드합니다(기본값은 3072이며, 토큰당 ~4자로 추정하고 한국어와 중국어에서는 글자당 토큰 수를 더 많게 추정합니다. 이전 버전에서 저장한 턴은 저장 당시의 추정값을 유지합니다). 오래된 턴을 제외해야 할 때는 남겨 둘 가장 오래된 턴의 위치를 최대 4턴 간격에 맞추므로, 오래된 턴이 최대 3개까지 더 제외될 수 있습니다. 시작 위치가 이동하지 않는 동안에는 창의 시작 부분이 바이트 단위로 동일하게 유지되므로, GGUF 백엔드는 KV 캐시를 유지하고 새로운 턴만 디코딩할 수 있습니다. 시작 위치가 이동하는 턴에서는 창 전체를 프리필합니다([KV 캐시 재사용]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf)).

사용자 턴은 모델을 실행하기 전에 저장됩니다. 호출에서 오류가 발생해도 대화에는 프롬프트마다 답변이 하나씩 유지됩니다. 텍스트가 담긴 `GenerationInterrupted` 오류(앱이 백그라운드로 전환되었거나 기기 보호 기능이 생성을 중단한 경우)가 발생하면 그 텍스트를 어시스턴트 턴으로 저장하고, 그 밖의 오류가 발생하면 사용자 턴을 다시 제거합니다.

`stream(_:in:)` 루프를 실행하는 작업을 취소하거나(중단 버튼) 루프를 일찍 빠져나오면 생성이 취소되고 대화도 같은 방식으로 정리됩니다. 그때까지 생성된 텍스트가 답변으로 저장되며, 생성된 텍스트가 없으면 사용자 턴이 제거됩니다. 루프를 빠져나올 때는 스트림을 참조하는 곳이 더 이상 없어야 생성이 취소됩니다. 스트림을 변수나 속성에 보관하고 있다면 작업을 취소하여 중단하십시오. 이러한 쓰기는 루프가 끝난 후에 완료되므로, 같은 `Tonamox` 인스턴스에 대한 다음 `chat(_:in:)` 또는 `stream(_:in:)` 호출은 쓰기가 끝나기를 기다린 다음 프롬프트를 저장합니다.

도구와 함께 로드한 GGUF 모델 중 호출 형식이 LocalLLMClient의 `LlamaClient` 타입에서 처리되는 모델(예: Llama 3.1 또는 Mistral의 형식)에서는 답변이 즉시 잘리고 저장되지만, llama.cpp는 생성이 끝나거나 컨텍스트 창이 가득 찰 때까지 디코딩을 계속하며, 해당 인스턴스의 다음 턴은 그 작업이 끝나기를 기다립니다. `<tool_call>` 템플릿(Qwen2.5 및 Qwen4의 템플릿과 도구를 지원하지 않는 템플릿)에서는 도구가 없을 때와 마찬가지로 디코딩이 중단됩니다. 즉, 토큰을 최대 하나 더 처리한 후 또는 실행 중인 프리필이 끝날 때 중단됩니다. [여러 턴 대화]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf) 섹션을 참고하십시오.

대화를 `ConversationStore`에 저장하지 않고 직접 관리하려면 이전 질문과 답변을 오래된 것부터 순서대로 프롬프트와 함께 전달하십시오. 답변 앞부분의 추론은 제거되고, 아무것도 저장되지 않으며, 한쪽이 비어 있는 항목은 제외됩니다.

```swift
let earlier = [ChatExchange(question: "What is 2+2?", answer: "4")]
try await llm.generate("Why?", history: earlier) { print($0, terminator: "") }
print(llm.lastHistoryKept ?? 0)   // exchanges the model really read
```

`Model.historySupport(profile:)` 메서드는 그 비용을 알려 줍니다. `.reusesPrompt`(읽은 내용을 대부분 유지), `.rereadsPrompt`(메시지마다 대화 전체를 다시 읽음), `.tooSlow`(저장 공간에 있는 전문가를 사용해 다시 읽으므로 몇 분이 걸릴 수 있음) 중 하나입니다.

{: .note }
> MLX 및 GGUF 모델은 턴을 역할과 함께 전달받습니다. GGUF에서는 `summarizeAndPrune` 메서드의 요약을 포함한 모든 시스템 턴이 맨 앞의 시스템 턴 하나로 합쳐지므로, 요약은 시스템 프롬프트를 대체하지 않고 시스템 프롬프트에 추가됩니다. 그래도 창이 모델의 컨텍스트를 초과하면 GGUF 백엔드는 시스템 턴과 새 메시지는 유지하면서, 컨텍스트에 들어갈 때까지 가장 오래된 질문과 답변부터 제외합니다. [여러 턴 대화]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf) 섹션을 참고하십시오. MLX도 프롬프트와 답변에 필요한 공간이 KV 창(`maxKVSize`)을 넘는 동안 가장 오래된 질문과 답변부터 제외합니다. 그래도 남은 내용이 창을 넘으면 오류 없이 가장 오래된 토큰을 덮어쓰며, 이때 `llm.lastContextOverflow` 속성이 들어가지 못한 토큰 수를 알려 줍니다. Qwen 3.5 텍스트 모델, Gemma 3 및 4, LFM2는 이 창을 무시하며 이 속성을 `nil` 값으로 둡니다([메모리 › MLX KV 창]({{ '/guide/memory' | relative_url }}#mlx-kv-window) 참고).

---

## 자동 제목
{: id="auto-title" }

첫 번째 메시지에서 제목을 자동으로 생성합니다.

```swift
try await llm.autoTitle(conversationID: conv.id)
// Updates the conversation title in ConversationStore
```

---

## 컨텍스트 창 관리
{: id="context-window-management" }

대화가 길어지면 `summarizeAndPrune` 메서드가 오래된 턴을 LLM이 생성한 간결한 요약으로 대체하여, 내용을 잘라내지 않고 의미의 연속성을 유지합니다.

```swift
try await llm.summarizeAndPrune(
    conversationID: conv.id,
    keepLastN: 10,           // always keep 10 most recent turns
    maxContextTokens: 4096   // prune when conversation exceeds this
)
```

이 메서드는 자동으로 호출되지 않습니다. `chat(_:in:)`, `stream(_:in:)`, `ModelManager` 어느 쪽도 오래된 턴을 정리하지 않습니다. 답변을 받은 후(TonamoxUI의 `TextChatTab` 뷰는 모든 턴 후에 호출함) 또는 모델을 전환하기 전에 직접 호출하십시오.

---

## 대화를 자동으로 만드는 한 줄 호출
{: id="one-liner-with-auto-conversation" }

```swift
// Creates a new conversation automatically, returns the ID
let (reply, conversationID) = try await Tonamox.chat(
    "Hello",
    model: .qwen35_2b_slim_text
)
```

---

## SwiftUI 통합
{: id="swiftui-integration" }

```swift
import SwiftUI
import TonamoxCore

struct ChatView: View {
    @State private var messages: [Turn] = []
    @State private var llm: Tonamox?
    let conversationID: UUID

    var body: some View {
        List(messages) { turn in
            Text(turn.content)
        }
        .task {
            llm = try? await Tonamox.text(.qwen35_2b_slim_text)
            messages = (try? await ConversationStore.shared.turns(for: conversationID)) ?? []
        }
    }

    func send(_ text: String) async {
        guard let llm else { return }
        _ = try? await llm.chat(text, in: conversationID)
        messages = (try? await ConversationStore.shared.turns(for: conversationID)) ?? []
    }
}
```
