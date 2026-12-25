---
layout: docs
title: 对话与历史记录
description: "使用ConversationStore持久保存多轮聊天的历史记录、管理上下文窗口、自动生成标题以及生成摘要。"
lang: zh-Hans
source_rev: 31cd94a7f1555ec36230c40cecda0d9edb50c621
source_hash: a68d8093d04b9344
source_date: "2026-12-25"
search_exclude: true
---

# 对话与历史记录
{: .no_toc id="conversations--history" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## ConversationStore
{: id="conversationstore" }

`ConversationStore`是由actor封装的SQLite存储（没有外部依赖项）。所有读写操作都会自动串行执行，因此可以从任何任务中安全调用。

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

### 历史记录的存储位置
{: id="where-the-history-is-stored" }

`ConversationStore.shared`与任何`ConversationStore(directory: nil)`一样，将数据库保存在`<Application Support>/AuraLocal/conversations.sqlite`。`ConversationStore(directory:)`可指定其他文件夹。每次调用都会在需要时打开数据库，因此`open()`是可选的。

使用`TonamoxSharedStorage.configure(appGroup:)`时（请参阅[在App之间共享储存空间]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)），在iOS上（以及在拥有该群组权限（entitlement）的沙盒化Mac App中），默认存储位于App Group的容器内，群组中的每个App看到的都是同一份历史记录：

- **现有历史记录是拷贝，而不是移动**。在某个进程首次打开共享文件之前，会以只读方式为App私有的`conversations.sqlite`创建快照，其中包括WAL。如果群组还没有存储，该快照就成为群组的存储。否则，会用`INSERT OR IGNORE`添加快照中的对话和各轮内容，因此群组中已有的行保持不变，而新添加的各轮内容可以被搜索到。私有文件旁边的`conversations.sqlite.merged-into-group`标记会阻止以后再次合并，因此从共享存储中删除的对话不会重新出现。私有文件从不更改，App的较旧构建版本会继续读取它。
- **两个App同时使用**。当另一个App持有写锁时，每个连接最多等待3秒（`busy_timeout`），而不是以`SQLITE_BUSY`失败。这适用于所有存储，无论是否共享。
- **在后台**（iOS和iPadOS）。App进入后台时，默认存储会在一个后台任务中关闭其空闲连接，因为如果被挂起的App仍持有共享容器中的SQLite锁，iOS会终止它。在App返回前台之前，对`ConversationStore`的每次调用都会打开数据库，在各自的后台任务中运行，然后再次关闭数据库。App在后台时进行的写入不会被拒绝，例如，生成因App进入后台而停止时，对部分回答的保存。
- **更改信号**。每次写入（`createConversation`、`updateTitle`、`deleteConversation`、`appendTurn`、`deleteTurn`、`pruneAndSummarize`）都会发布带有`.conversations`的`TonamoxSharedStorage.didChangeNotification`。配置了群组时，它也会到达群组中其他正在运行的App。SDK中没有任何部分会因此重新载入：要让对话列表保持最新，请观察该通知，并在场景变为活跃状态时重新载入。

在未启用App沙盒（App Sandbox）的Mac上，存储保留在`~/Library/Application Support/AuraLocal/conversations.sqlite`，`tonamox` CLI和该用户的所有其他非沙盒化进程本来就共享此位置。

---

## 多轮聊天
{: id="multi-turn-chat" }

向任何`chat`或`stream`调用传入`conversationID`，上下文就会自动加载：

```swift
let llm = try await Tonamox.text(.qwen35_2b_slim_text)

let reply1 = try await llm.chat("What is 2+2?", in: conv.id)
let reply2 = try await llm.chat("Why?", in: conv.id)  // has full context

// Streaming with history
for try await token in llm.stream("Tell me more", in: conv.id) {
    print(token, terminator: "")
}
```

每次调用之前，Tonamox会加载`maxContextTokens`（默认为3072）能够容纳的最新各轮对话（token数按每个token约4个字符估算，韩语和中文的每个字符对应更多token；由较早版本保存的各轮对话保留其存储时的估算值）。必须舍弃较旧的轮次时，它会将所保留的最旧一轮对齐到最多4轮的步长（stride），这可能会额外舍弃最多3轮旧对话。在两次移动之间，窗口的开头逐字节保持不变，因此GGUF后端可以保留其KV缓存，只解码新的轮次；如果窗口开头在某一轮发生移动，则该轮会预填充整个窗口（[复用KV缓存]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf)）。

用户的那一轮会在模型运行之前保存。如果调用抛出错误，对话仍会保持每个提示词对应一个回答：如果是带有文本的`GenerationInterrupted`（App进入了后台，或设备保护机制停止了生成），该文本会保存为助手的那一轮；如果是任何其他错误，则会移除用户的那一轮。

取消用于运行`stream(_:in:)`循环的任务（“停止”按钮），或提前离开循环，都会取消生成，并以同样的方式处理对话：到目前为止生成的文本会保存为回答；如果没有生成任何文本，则移除用户的那一轮。离开循环时，只有在没有其他对象持有该流之后才会取消；如果你将它保存在变量或属性中，请通过取消任务来停止它。这些写入会在你的循环结束之后完成，因此同一个`Tonamox`上的下一次`chat(_:in:)`或`stream(_:in:)`会先等待它们完成，再保存自己的提示词。

如果GGUF模型加载时带有工具，且其调用格式在LocalLLMClient的`LlamaClient`上运行（例如Llama 3.1或Mistral的格式），回答会立即截断并保存，但llama.cpp会继续解码，直到生成结束或上下文窗口已满，该实例上的下一轮会等待它完成。使用`<tool_call>`模板时（Qwen2.5和Qwen4的模板，以及不支持工具的模板），解码会像没有工具时一样停止：最多再生成一个token之后，或正在运行的预填充结束时。请参阅[多轮对话]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf)。

如果想自行保存对话，而不使用`ConversationStore`，请将之前的问答按从旧到新的顺序与提示词一起传入。回答开头的推理内容会被移除，不会保存任何内容，任一侧为空的问答会被略过：

```swift
let earlier = [ChatExchange(question: "What is 2+2?", answer: "4")]
try await llm.generate("Why?", history: earlier) { print($0, terminator: "") }
print(llm.lastHistoryKept ?? 0)   // exchanges the model really read
```

`Model.historySupport(profile:)`说明这样做的代价：`.reusesPrompt`（保留大部分已读取的内容）、`.rereadsPrompt`（每条消息都会重新读取整个对话）或`.tooSlow`（重新读取时专家位于储存空间中，可能需要几分钟）。

{: .note }
> MLX和GGUF模型收到的各轮对话都带有各自的角色。在GGUF上，所有系统轮次（包括`summarizeAndPrune`的摘要）都会合并为开头的一个系统轮次，因此摘要会添加到你的系统提示词中，而不是替换它。如果窗口仍然超出模型的上下文，GGUF后端会从最旧的问答开始舍弃，直到能够容纳，同时保留系统轮次和你的新消息。请参阅[多轮对话]({{ '/guide/backends' | relative_url }}#multi-turn-conversations-gguf)。当提示词加上为回答预留的空间超过其KV窗口（`maxKVSize`）时，MLX也会从最旧的问答开始舍弃。如果剩余内容仍超过该窗口，它会覆盖最旧的token，且不报错；随后`llm.lastContextOverflow`会说明有多少token已无法容纳。Qwen 3.5文本模型、Gemma 3和4，以及LFM2会忽略该窗口，并使该值保持为`nil`（请参阅[内存 › MLX KV窗口]({{ '/guide/memory' | relative_url }}#mlx-kv-window)）。

---

## 自动生成标题
{: id="auto-title" }

根据第一条消息自动生成标题：

```swift
try await llm.autoTitle(conversationID: conv.id)
// Updates the conversation title in ConversationStore
```

---

## 上下文窗口管理
{: id="context-window-management" }

对话变长时，`summarizeAndPrune`会用LLM生成的简短摘要替换较旧的轮次，从而在不截断的情况下保持语义连贯：

```swift
try await llm.summarizeAndPrune(
    conversationID: conv.id,
    keepLastN: 10,           // always keep 10 most recent turns
    maxContextTokens: 4096   // prune when conversation exceeds this
)
```

不会有任何部分替你调用它：`chat(_:in:)`、`stream(_:in:)`和`ModelManager`从不裁剪。请在收到回答之后自行调用（TonamoxUI的`TextChatTab`会在每一轮之后这样做），或在切换模型之前调用。

---

## 一行代码，自动创建对话
{: id="one-liner-with-auto-conversation" }

```swift
// Creates a new conversation automatically, returns the ID
let (reply, conversationID) = try await Tonamox.chat(
    "Hello",
    model: .qwen35_2b_slim_text
)
```

---

## SwiftUI集成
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
