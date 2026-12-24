---
layout: docs
title: 가이드
permalink: /ko/guide/
lang: ko
source_rev: 51df6e1e9275efff4361f9ce1fb4ee1d73be5c62
source_hash: 6331651ea05f22f3
source_date: "2026-12-23"
search_exclude: true
---

# 가이드
{: id="guide" }

Tonamox를 앱에 통합하는 방법을 단계별로 설명하는 문서입니다.

{: .warning }
> 이 브랜치는 공개되지 않은 LocalLLMClient 포크에 의존하므로, 새로 클론한 저장소는 아직 빌드되지 않습니다. [설치]({{ '/guide/installation' | relative_url }}#building-this-branch) 페이지를 참고하십시오.

## LLM만이 아닌 온디바이스 ML
{: id="on-device-ml-not-just-llms" }

[온디바이스 ML 도구]({{ '/guide/ml-tools' | relative_url }}) 페이지는 `TonamoxCore` 모듈의 Vision, NaturalLanguage, SoundAnalysis, Core ML, Create ML 도구를 다룹니다. 각 도구가 하는 일과 실행되는 위치, Swift 및 `tonamox ml` 예제, 학습 → 배포 → 분류로 이어지는 실습, 직접 준비한 Core ML 모델을 실행하는 방법을 설명합니다.

## 이 Hugging Face 모델의 작동 가능 여부
{: id="will-this-hugging-face-model-run" }

[호환되는 모델 찾기]({{ '/guide/models' | relative_url }}#finding-compatible-models) 섹션은 Tonamox가 버전을 고정한 실행 엔진(mlx-swift-lm 3.31.3, llama.cpp b13580)과 기기의 메모리 예산을 기준으로, 가중치를 다운로드하지 않고 어떤 Hugging Face 저장소든 확인하는 방법을 설명합니다. Swift(`ModelCompatibilityChecker`), CLI(`tonamox models`) 또는 Model Finder 예제 앱에서 확인할 수 있습니다.

## 기기에서 이미지 생성
{: id="images-on-device" }

[이미지 생성]({{ '/guide/imagegen' | relative_url }}#on-device-iphone-and-mac-core-ml-stable-diffusion) 페이지는 ~1.07 GB를 한 번 다운로드한 후 iPhone과 Mac에서 Core ML Stable Diffusion 2.1 base 모델을 실행하거나, `CoreMLDiffusionInspector` 검사를 통과한 Hugging Face의 다른 Core ML SD 1.x/2.x 모델을 실행하는 방법을 설명합니다. Apple의 Image Playground 시트(iOS 27부터 Private Cloud Compute)와 macOS의 FLUX + LoRA도 다룹니다.

## 대화
{: id="conversations" }

[대화 및 기록]({{ '/guide/conversations' | relative_url }}) 기능은 여러 턴으로 이루어진 대화를 SQLite에 저장하며 전체 텍스트 검색을 지원합니다. `stream(_:in:)` 루프를 실행하는 작업을 취소하면 생성이 취소되고 그때까지 생성된 텍스트가 답변으로 저장되며, 생성된 텍스트가 없으면 사용자 턴이 제거됩니다. 도구와 함께 로드한 GGUF 모델 중 호출 형식이 LocalLLMClient의 `LlamaClient` 타입에서 처리되는 모델(예: Llama 3.1 또는 Mistral의 형식)에서는 생성이 끝날 때까지 llama.cpp가 디코딩을 계속하며, 다음 턴은 그 작업이 끝나기를 기다립니다. `<tool_call>` 템플릿(Qwen2.5 및 Qwen4의 템플릿, 그리고 도구를 지원하지 않는 템플릿)에서는 도구가 없을 때와 마찬가지로 디코딩이 중단됩니다([여러 턴 대화]({{ '/guide/conversations' | relative_url }}#multi-turn-chat)).

## 모델 다운로드 및 보관
{: id="download-models-and-keep-them" }

[로드하지 않고 다운로드하기]({{ '/guide/models' | relative_url }}#downloading-without-loading) 섹션은 `ModelDownloads` 타입을 다룹니다. 재개할 수 있는 GGUF(단일 파일 및 모든 조각이 있는 분할 파일) 및 MLX 다운로드, Hugging Face 토큰, 여유 공간 확인, 그리고 앱을 다시 실행해도 다운로드 기록을 유지하는 `DownloadRecords` 타입을 설명합니다. TonamoxUI의 [Hugging Face 브라우저]({{ '/api/ui' | relative_url }}#hugging-face-browser)를 사용하면 검색, 기기별 판정, 다운로드를 앱에 넣을 수 있습니다.

## iOS 수명 주기 및 메모리
{: id="ios-lifecycle-and-memory" }

iOS 앱이 백그라운드로 전환되면 실행 중인 생성이 중단되고, 그때까지의 텍스트를 담은 `GenerationInterrupted` 오류가 발생합니다([백그라운드 수명 주기]({{ '/guide/memory' | relative_url }}#background-lifecycle-ios)). [기기 상태]({{ '/guide/memory' | relative_url }}#device-conditions) 섹션은 직접 켜야 작동하는 발열 보호 기능을, [iOS]({{ '/guide/memory' | relative_url }}#ios) 섹션은 앱 메모리 한도에 따른 예산을 설명합니다.

## 샘플링 및 도구
{: id="sampling-and-tools" }

`ModelManager.shared.load` 메서드와 `Tonamox.text` / `.vision` / `.specialized` 팩토리 메서드는 `temperature:` 및 `topP:` 인수를 받으며, 이 값은 인스턴스가 존재하는 동안 고정됩니다. 온도가 0이면 두 백엔드 모두 그리디(greedy) 방식으로 작동합니다([샘플링]({{ '/guide/backends' | relative_url }}#sampling-temperature-and-top-p)). 도구 호출에는 GGUF 모델이나 MLX 텍스트 모델이 필요합니다. MLX 비전 모델이나 문서 모델을 사용하면 `load` 메서드와 `TonamoxSession` 타입은 아무것도 로드하기 전에 `ModelConfigurationError.toolsUnsupported(.mlx)` 오류를 발생시킵니다.

## 제약 생성 및 구조화된 출력
{: id="constrained-and-structured-output" }

[제약 생성]({{ '/guide/backends' | relative_url }}#constrained-generation-gguf-only) 기능은 GGUF 모델의 답변을 JSON 또는 GBNF 문법으로 제한합니다. `TonamoxSession` 타입은 검증과 복구를 통해 프로필의 `OutputSchema` 스키마를 적용하며, 전체를 메모리에 로드한 GGUF 모델(`LlamaCppBackend`)에서 도구를 사용하지 않을 때는 스키마로 만든 문법에 따른 디코딩도 함께 수행합니다([구조화된 출력]({{ '/api/core' | relative_url }}#structured-output)).

## 더 큰 모델에 질문
{: id="ask-a-bigger-model" }

[하이브리드 추론]({{ '/guide/hybrid' | relative_url }}) 기능은 직접 운영하는 llama-server/Ollama 서버나 본인의 API 키로 사용하는 Anthropic, OpenAI 또는 Gemini 모델로 에스컬레이션(더 큰 모델로 전송)합니다. GitHub Models는 서비스가 종료되었습니다. `routeAndEscalate` 메서드는 요청을 한 번만 만들고, `EscalationPolicy.piiRedaction` 설정(기본값은 클라우드 대상)에 따라 가림 처리하고 압축합니다. 이 메서드가 앱의 `ConsentGate`에 동의를 요청하면 게이트는 바로 그 전송 내용을 전달받으며, 승인하면 변경 없이 그대로 전송됩니다([동의 절차에 전달되는 실제 전송 내용]({{ '/guide/hybrid' | relative_url }}#consent-sees-the-exact-payload)). [`tonamox ask`]({{ '/guide/cli' | relative_url }}#ask-a-bigger-model-tonamox-ask) 명령어는 클라우드 제공업체를 지정하거나 `--base-url` 옵션을 전달한 경우가 아니면 로컬 서버를 사용합니다(이 옵션에 공개 호스트를 지정하면 클라우드로 간주합니다).

## 웹 검색
{: id="search-the-web" }

[웹 검색(Brave)]({{ '/guide/web-search' | relative_url }}) 페이지는 본인의 API 키로 Brave Search API를 사용하는 `WebSearchSource` 구현인 `BraveWebSearchSource` 타입을 다룹니다. 각 요청이 보내는 내용, 검색당 최소 두 페이지, 오류 매핑, 결과 저장에 관한 Brave의 약관, 그리고 확인하지 않은 사항을 설명합니다.

## 다른 도구에 모델 제공
{: id="serve-a-model-to-other-tools" }

[로컬 서버]({{ '/guide/server' | relative_url }}) 페이지는 `TonamoxServer` 모듈과 `tonamox serve` 명령어를 다룹니다. 온디바이스 모델 하나를 위한 OpenAI 호환 API를 127.0.0.1에서 제공하거나, 앱에서는 선택한 네트워크 하나에서 제공합니다(암호화되지 않음). API 키를 사용하며, 브라우저 대화 페이지를 선택적으로 제공합니다.

## 코딩 에이전트용 도구(MCP)
{: id="tools-for-coding-agents-mcp" }

[MCP 서버]({{ '/guide/mcp' | relative_url }}) 페이지는 `tonamox-mcp` 서버를 다룹니다. 이 stdio 서버는 Mac에서 `--root` 옵션으로 지정한 폴더 하나를 대상으로 Claude Code, Codex, OpenCode에 온디바이스 OCR, 문서 읽기, 텍스트 유사도, 오프라인 GGUF 검사 기능을 제공합니다. 처리는 Mac에서 이루어지지만, 도구가 반환하는 텍스트는 에이전트의 모델로 전달되며 이 모델은 대개 클라우드 서비스입니다.

## 소형 모델의 변환 및 미세 조정
{: id="convert-and-fine-tune-small-models" }

[미세 조정]({{ '/guide/finetuning' | relative_url }}) 페이지는 Hugging Face 모델과 LoRA 어댑터를 GGUF 및 MLX 포맷으로 변환하고, 데이터셋을 준비하고, Mac에서 LoRA를 학습시키는 스크립트를 다룹니다. 이 스크립트는 초기 버전입니다. 아직 어떤 단계도 실제 모델로 처음부터 끝까지 실행해 보지 않았습니다.

## 연구: USB를 통한 분산 추론
{: id="research-distributed-inference-over-usb" }

[USB를 통한 분산 추론(연구)]({{ '/guide/distributed' | relative_url }}) 페이지는 Mac이 USB로 연결된 여러 iPhone을 조율하여 추측 디코딩과 임베딩을 수행하는 방식을 평가한 기록입니다. 측정 결과, 전송 방식과 iOS에 관해 알게 된 점, Tonamox에 필요한 사항을 담고 있습니다. 메시 API는 제공되지 않습니다. 이 연구에서 실제로 제공된 것은 multilingual-e5-small 임베딩 제공자뿐입니다.
