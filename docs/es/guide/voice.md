---
layout: docs
title: Interfaz de voz
description: "Pipeline de voz por turnos con TonamoxVoice: STT en el dispositivo, streaming del LLM y TTS con pipeline frase a frase."
lang: es
source_rev: 90824e1cc6ff2496a46fc4a2041c48b442ec3b8b
source_hash: 36f4c7df597e4aaa
source_date: "2026-12-23"
search_exclude: true
---

# Interfaz de voz
{: .no_toc id="voice-interface" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Cómo funciona
{: id="how-it-works" }

```
Microphone
  → SFSpeechRecognizer (on-device, no network)
    → Tonamox.stream()
      → Sentence splitter
        → AVSpeechSynthesizer (on-device TTS)
```

Característica clave: el TTS **empieza a hablar después de la primera frase completa** mientras el LLM sigue generando el resto, así que la voz se oye antes de que la respuesta esté completa.

La voz se reconoce en una sola configuración regional (locale): `Config.locale`; si no se indica, el primer idioma preferido del dispositivo y, si no lo hay, `en-US`. El idioma de cada frase de la respuesta se detecta con `NLLanguageRecognizer` para elegir la voz del TTS (primero, la de calidad mejorada). Un código como `"es"` se convierte en el primero de los idiomas preferidos del usuario que empieza por él (`"es-MX"` solo si está en la lista); si no hay ninguno, se queda en `"es"`.

---

## Inicio rápido
{: id="quick-start" }

```swift
import TonamoxVoice

// Drop-in button — manages its own session
VoiceButton(llm: llm)
```

---

## Control completo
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

## Estados de la sesión
{: id="session-states" }

`session.state` se publica como `VoiceSession.State` (un enum anidado). Sus casos:

| Estado | Descripción |
|-------|-------------|
| `.idle` | Lista, con el micrófono apagado |
| `.listening` | Grabando; la transcripción en vivo se actualiza |
| `.thinking(partial:)` | El LLM está generando; hay una respuesta parcial disponible |
| `.speaking(sentence:)` | El TTS reproduce la frase actual |
| `.error(String)` | Algo salió mal. En iOS, si la app pasa a segundo plano mientras se genera la respuesta, la generación se detiene con «Generation stopped because the app moved to the background.»; el texto producido hasta ese momento se guarda como turno del asistente (si todavía no hay ninguno, se elimina el turno del prompt) |

---

## Configuración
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

## Chat de voz persistente
{: id="persistent-voice-chat" }

```swift
// Voice session with conversation history
let session = VoiceSession(llm: llm, conversationID: conv.id, config: config)

// Full UI: transcript + response bubbles + button
VoiceChatView(llm: llm, conversationID: conv.id)
```

---

## Control manual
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

## Claves obligatorias de Info.plist
{: id="required-infoplist-keys" }

```xml
<key>NSSpeechRecognitionUsageDescription</key>
<string>Used for voice input to the local AI assistant.</string>
<key>NSMicrophoneUsageDescription</key>
<string>Used to capture your voice for the AI assistant.</string>
```

---

## Añadir voz a tu app
{: id="adding-voice-to-your-app" }

`TonamoxVoice` **no** añade una pestaña a tu app automáticamente. La vista `VoiceTab` es interna del módulo y no forma parte de la API pública: importar `TonamoxVoice` no expone ninguna pestaña. Para añadir voz, coloca las vistas públicas `VoiceButton` o `VoiceChatView` en tu propia jerarquía de vistas.

```swift
import TonamoxVoice

// Drop-in button — manages its own session
VoiceButton(llm: llm)

// Or a full screen: transcript + response bubbles + button
VoiceChatView(llm: llm)
```
