---
layout: docs
title: 음성 인터페이스
description: "TonamoxVoice의 번갈아 말하는 방식의 음성 파이프라인입니다. 온디바이스 STT, LLM 스트리밍, 문장 단위로 이어서 처리하는 TTS를 사용합니다."
lang: ko
source_rev: 90824e1cc6ff2496a46fc4a2041c48b442ec3b8b
source_hash: 36f4c7df597e4aaa
source_date: "2026-12-23"
search_exclude: true
---

# 음성 인터페이스
{: .no_toc id="voice-interface" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 작동 방식
{: id="how-it-works" }

```
Microphone
  → SFSpeechRecognizer (on-device, no network)
    → Tonamox.stream()
      → Sentence splitter
        → AVSpeechSynthesizer (on-device TTS)
```

핵심 특징: TTS는 LLM이 나머지를 생성하는 동안 **첫 문장이 완성되면 바로 말하기 시작**하므로, 답변이 완성되기 전에 음성이 들립니다.

음성은 하나의 로캘로 인식합니다. `Config.locale` 값을 사용하고, 값이 없으면 기기의 첫 번째 선호 언어를, 그것도 없으면 `en-US` 로캘을 사용합니다. 답변의 각 문장은 `NLLanguageRecognizer` 타입으로 언어를 감지하여 TTS 음성을 선택합니다(고품질(enhanced) 음성 우선). `"es"` 같은 코드는 사용자의 선호 언어 중 이 코드로 시작하는 첫 번째 언어로 바뀌며(`"es-MX"` 로캘은 목록에 있을 때만), 그런 언어가 없으면 `"es"` 그대로 유지됩니다.

---

## 빠른 시작
{: id="quick-start" }

```swift
import TonamoxVoice

// Drop-in button — manages its own session
VoiceButton(llm: llm)
```

---

## 세부 제어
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

## 세션 상태
{: id="session-states" }

`session.state` 속성은 `VoiceSession.State` 타입(중첩된 열거형)으로 게시(publish)됩니다. 케이스는 다음과 같습니다.

| 상태 | 설명 |
|-------|-------------|
| `.idle` | 준비됨, 마이크 꺼짐 |
| `.listening` | 녹음 중, 실시간 받아쓰기 텍스트 업데이트 중 |
| `.thinking(partial:)` | LLM이 생성 중, 그때까지의 답변을 사용할 수 있음 |
| `.speaking(sentence:)` | TTS가 현재 문장을 재생 중 |
| `.error(String)` | 문제가 발생함. iOS에서는 답변을 생성하는 동안 앱이 백그라운드로 전환되면 ‘Generation stopped because the app moved to the background.’ 메시지와 함께 생성이 중단됨. 그때까지 생성된 텍스트는 어시스턴트 턴으로 저장됨(아직 텍스트가 없으면 프롬프트 턴이 제거됨) |

---

## 설정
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

## 기록이 유지되는 음성 대화
{: id="persistent-voice-chat" }

```swift
// Voice session with conversation history
let session = VoiceSession(llm: llm, conversationID: conv.id, config: config)

// Full UI: transcript + response bubbles + button
VoiceChatView(llm: llm, conversationID: conv.id)
```

---

## 수동 제어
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

## 필수 Info.plist 키
{: id="required-infoplist-keys" }

```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Used for voice input to the local AI assistant.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Used to capture your voice for the AI assistant.</string>
```

---

## 앱에 음성 추가
{: id="adding-voice-to-your-app" }

`TonamoxVoice` 모듈은 앱에 탭을 자동으로 추가하지 **않습니다**. `VoiceTab` 뷰는 모듈 내부용이며 공개 API에 포함되지 않습니다. 따라서 `TonamoxVoice` 모듈을 가져와도 사용할 수 있는 탭은 없습니다. 음성을 추가하려면 공개(public) 뷰인 `VoiceButton` 또는 `VoiceChatView` 뷰를 직접 만든 뷰 계층 구조에 배치하십시오.

```swift
import TonamoxVoice

// Drop-in button — manages its own session
VoiceButton(llm: llm)

// Or a full screen: transcript + response bubbles + button
VoiceChatView(llm: llm)
```
