---
layout: docs
title: 语音界面
description: "使用TonamoxVoice的轮流对话式语音流水线：设备端STT、LLM流式输出，以及逐句流水线处理的TTS。"
lang: zh-Hans
source_rev: 90824e1cc6ff2496a46fc4a2041c48b442ec3b8b
source_hash: 36f4c7df597e4aaa
source_date: "2026-12-23"
search_exclude: true
---

# 语音界面
{: .no_toc id="voice-interface" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 工作原理
{: id="how-it-works" }

```
Microphone
  → SFSpeechRecognizer (on-device, no network)
    → Tonamox.stream()
      → Sentence splitter
        → AVSpeechSynthesizer (on-device TTS)
```

主要特点：TTS**在第一个完整句子生成后就开始朗读**，此时LLM仍在生成其余内容，因此在回答完成之前就能听到。

语音只按一个语言区域（locale）识别：`Config.locale`；如果没有，则为设备首选语言中的第一个；如果也没有，则为`en-US`。回答中的每个句子都会用`NLLanguageRecognizer`检测语言，以选择TTS嗓音（优先选用增强音质）。`"es"`这样的代码会变为用户首选语言中第一个以它开头的语言（只有列表中有`"es-MX"`时才会变为它），否则仍为`"es"`。

---

## 快速入门
{: id="quick-start" }

```swift
import TonamoxVoice

// Drop-in button — manages its own session
VoiceButton(llm: llm)
```

---

## 完全控制
{: id="full-control" }

```swift
import TonamoxVoice

@StateObject var session = VoiceSession(llm: llm)

VStack {
    Text(session.transcript)   // live STT
        .foregroundColor(.secondary)
    Text(session.response)     // live LLM response
    VoiceButton(session: session)
}
```

---

## 会话状态
{: id="session-states" }

`session.state`以`VoiceSession.State`（一个嵌套枚举）的形式发布。它的各个case：

| 状态 | 说明 |
|-------|-------------|
| `.idle` | 就绪，麦克风关闭 |
| `.listening` | 正在录音，转写文本实时更新 |
| `.thinking(partial:)` | LLM正在生成，已有部分回答可用 |
| `.speaking(sentence:)` | TTS正在播放当前句子 |
| `.error(String)` | 出现错误。在iOS上，如果在生成回答时App进入后台，生成会停止，并显示“Generation stopped because the app moved to the background.”；到目前为止生成的文本会保存为助手的那一轮（如果还没有任何文本，则移除提示词的那一轮） |

---

## 配置
{: id="configuration" }

```swift
var config = VoiceSession.Config()
config.silenceThreshold     = 1.4    // seconds of silence before LLM triggers
config.maxRecordingDuration = 30     // max recording per utterance
config.locale               = Locale(identifier: "es-MX")   // speech-recognition locale; nil = device language
config.speakingRate         = 0.5    // TTS speed (0.0 slow → 1.0 fast)
config.maxTokens            = 512    // max LLM tokens per response
config.systemPrompt         = "You are a concise voice assistant."

let session = VoiceSession(llm: llm, config: config)
```

---

## 持久保存的语音聊天
{: id="persistent-voice-chat" }

```swift
// Voice session with conversation history
let session = VoiceSession(llm: llm, conversationID: conv.id, config: config)

// Full UI: transcript + response bubbles + button
VoiceChatView(llm: llm, conversationID: conv.id)
```

---

## 手动控制
{: id="manual-control" }

```swift
// Request mic + speech permissions
let granted = await session.requestPermissions()

// Start listening (silence detection auto-triggers LLM)
try await session.startListening()

// Stop recording manually
await session.stopListening()

// Stop speaking and the reply in progress
session.interrupt()

// The same, and also stop recording
session.cancel()
```

---

## 必需的Info.plist键
{: id="required-infoplist-keys" }

```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Used for voice input to the local AI assistant.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Used to capture your voice for the AI assistant.</string>
```

---

## 将语音加入你的App
{: id="adding-voice-to-your-app" }

`TonamoxVoice`**不会**自动向你的App添加标签页。`VoiceTab`视图是该模块的内部视图，不属于公开API：导入`TonamoxVoice`不会提供任何标签页。要加入语音，请将公开的`VoiceButton`或`VoiceChatView`放入你自己的视图层级。

```swift
import TonamoxVoice

// Drop-in button — manages its own session
VoiceButton(llm: llm)

// Or a full screen: transcript + response bubbles + button
VoiceChatView(llm: llm)
```
