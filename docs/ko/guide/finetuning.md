---
layout: docs
title: 미세 조정
description: "Hugging Face 모델과 LoRA 어댑터를 출처 정보(provenance) 기록과 EOS 확인을 거쳐 GGUF 및 MLX로 변환하고, 데이터셋을 준비하고, Mac의 mlx-lm 또는 GPU 호스트에서 LoRA를 학습시키는 방법과 평가 게이트를 설명합니다."
lang: ko
source_rev: dbf1cc149f9b99d4e9f3e1c4622d8162ef15c4b7
source_hash: 468a168f9c89d847
source_date: "2026-12-23"
search_exclude: true
---

# 소형 모델 미세 조정
{: .no_toc id="fine-tuning-small-models" }

## 목차
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

학습은 iPhone에서 절대 실행되지 않습니다. 약 4B까지의 기반 모델은 Mac(Apple Silicon, mlx-lm)에서 처리하고, 그보다 큰 기반 모델은 대여한 GPU 호스트에서 처리합니다. 아래의 모든 단계는 `scripts/convert/` 또는 `scripts/finetune/`에 있는 스크립트이며, 픽스처와 스텁 바이너리로만 테스트했습니다. 학습 실행, 다운로드, 모델 파일은 테스트 스위트에 포함되지 않습니다(`PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s scripts/tests`. 이 변수는 소스 트리에 `__pycache__`가 생기지 않게 함).

진행 순서는 다음과 같습니다. 초기 설정(한 번만 수행) → 출처 정보(provenance) 기록과 EOS 확인을 포함한 변환 → 오염 확인 목록 → 데이터셋 준비 → LoRA 학습 → 병합(fuse) → 결과 변환 → 기기에서의 평가 게이트 → 카탈로그 항목.

**이 초기 버전의 상태.** 스크립트, 테스트, 이 가이드는 있지만, 아직 어떤 단계도 실제 모델로 처음부터 끝까지 실행해 보지 않았습니다. 남은 작업은 버전을 고정한 `scripts/convert/requirements.txt` 파일(버전을 고정하기 전까지는 자리표시자이므로 `setup.sh` 스크립트가 실행을 거부함), 실제 모델을 사용한 EOS 확인 실행, 처음부터 끝까지 진행하는 첫 번째 시험, 미세 조정한 모델의 카탈로그 항목입니다. 마지막 두 가지는 첫 번째 기반 모델과 작업이 정해지기를 기다리고 있습니다.

## 초기 설정(한 번만 수행)
{: id="one-time-setup" }

```bash
scripts/convert/setup.sh --print-config   # shows the llama.cpp tag, work dir and requirements file
scripts/convert/setup.sh
```

`setup.sh` 스크립트는 Git에서 무시하는 작업 디렉터리 `tools/convert/`(venv, llama.cpp 체크아웃, `output/`)를 만들고, `scripts/convert/requirements.txt`에 버전이 고정된 패키지를 설치하고, `PinnedRuntimes.llamaCppBuild`(`Sources/TonamoxCore/ModelCompatibility/PinnedRuntimes.swift`)에서 읽은 llama.cpp 태그로 `llama-quantize` 및 `llama-completion`을 빌드합니다. 따라서 이 스크립트가 만드는 GGUF 파일은 앱에서 로드됩니다. `requirements.txt`에서 주석이 아닌 줄 중 하나라도 `name==version` 형식이 아니면 실행을 거부하고, 기존 llama.cpp 체크아웃이 다른 태그에 있어도 거부합니다. Python 3.10 이상(`PYTHON`, 기본값 `/opt/homebrew/bin/python3.12`)이 필요하며 수 GB를 다운로드합니다.

## 모델 또는 어댑터 변환
{: id="converting-a-model-or-adapter" }

```bash
source tools/convert/venv/bin/activate
scripts/convert/convert_hf_apple.py <org/repo> [--adapter-subfolder checkpoint-110] \
    [--chat-template-file <template.jinja>] [--gguf-quant Q4_K_M] [--mlx-bits 4]
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/<run>   # a train_mlx.sh result, no download
```

- 라이선스와, 모델 카드가 선언한 모든 기반 모델(`base_model`)의 라이선스를 표시하고, 다운로드하기 전에 확인을 요청합니다(`-y` 옵션은 질문을 건너뜀). 다운로드는 Hugging Face가 보고하는 커밋으로 고정하므로, 기록된 커밋이 곧 변환한 커밋입니다.
- `--allow-pickle` 옵션이 없으면 pickle 형식만 있는 가중치를 거부합니다. `--trust-remote-code` 옵션(저장소의 `*.py` 모듈도 다운로드함)이 없으면 사용자 정의 코드(`auto_map`, transformers가 해당 `model_type`을 이미 지원하는 경우는 제외)를 거부합니다. 디스크의 여유 공간이 `--min-free-gb` 값(기본값 40)보다 적으면 실행을 거부합니다.
- 고정된 태그와 정확히 일치하지 않는(`git describe --tags --exact-match`) llama.cpp 체크아웃(`--llama-cpp-dir`, 기본값 `tools/convert/llama.cpp`)을 거부하므로, 매니페스트에 기록된 빌드가 곧 양자화에 사용한 빌드입니다. `--skip-gguf` 옵션은 이 확인을 건너뜁니다.
- LoRA 어댑터 저장소는 CPU에서 기반 모델에 병합합니다(기반 모델은 어댑터 설정 또는 `--base-model` 옵션에서 가져옴). 루트에 가중치가 없으면 가장 최신 `checkpoint-N`을 사용하거나 `--adapter-subfolder` 옵션으로 지정한 것을 사용합니다.
- 채팅 템플릿의 우선순위는 `--chat-template-file`, 어댑터의 템플릿, 기반 모델의 템플릿 순입니다. 어디에도 템플릿이 없는 어댑터 병합은 병합을 실행하기 전에 거부합니다. 템플릿이 없는 모델은 휴대폰에서 같은 내용을 끝없이 반복하기 때문입니다.
- 결과를 `<out-dir>/<org>--<repo>/`(기본값 `tools/convert/output/`, `--training-run`이면 `local--<run>`)에 씁니다. 이 폴더의 `_work` 폴더는 실행을 시작할 때마다 비우므로, 실패한 실행에서 남은 파일이 변환되는 일은 없습니다. 쓰는 파일은 고정된 버전의 `llama-quantize`로 만든 `--gguf-quant` 양자화의 GGUF, `--mlx-bits` 비트의 MLX 폴더(mlx-lm이 아키텍처를 지원하지 않아도 전체 실행은 실패하지 않음), `provenance.json`입니다. `--skip-gguf` 및 `--skip-mlx` 옵션은 각각 하나를 제외합니다.

**EOS 스모크 테스트(smoke check).** 변환한 후 `scripts/convert/eos_smoke.py` 스크립트가 짧은 대화 프롬프트 세 개(최대 256토큰, 온도 0)로 질문합니다. GGUF에는 `llama-completion -cnv -st --jinja` 명령어를, MLX에는 `mlx_lm.generate` 명령어를 사용합니다. 답변이 생성 종료 토큰 없이 한도에 도달하거나, 32단어 구간을 세 번 반복하거나, 비어 있거나, 바이너리가 0이 아닌 코드로 종료되면 실패입니다. 두 CLI 모두 토큰 ID를 출력하지 않으므로 토큰 대신 단어를 사용합니다. 실패하면 변환기는 매니페스트를 쓴 후 종료 코드 1로 종료합니다. 그 모델은 휴대폰에 복사하지 마십시오. `--skip-smoke` 옵션을 사용하면 매니페스트에 건너뛴 것으로 기록됩니다. 이 테스트는 단독으로도 실행할 수 있습니다.

```bash
python3 scripts/convert/eos_smoke.py gguf tools/convert/llama.cpp/build/bin/llama-completion <model.gguf>
python3 scripts/convert/eos_smoke.py mlx <mlx-folder> --python tools/convert/venv/bin/python3
```

**`provenance.json`** 파일에는 다음이 기록됩니다. 기반 모델과 어댑터(저장소, 커밋, 라이선스, 체크포인트), 기반 모델의 카드가 선언한 기반 모델과 그 라이선스(`declared_base`. 전체 미세 조정 모델은 자체 카드의 내용과 관계없이 이 조건을 이어받음. 어댑터의 카드가 선언한 것은 다운로드 전에 표시하지만 기록하지 않음), 채팅 템플릿의 출처와 sha256, GGUF의 파일 이름, sha256, 크기, 양자화, llama.cpp 빌드, 모든 MLX 파일의 해시와 크기, 스모크 테스트 결과입니다. `--training-run`의 경우 `run.json` 파일도 `training` 항목으로 포함하고(설정, 데이터셋 해시와 라이선스, 홀드아웃(held-out) 퍼플렉시티), 기반 모델 정보도 여기에서 가져옵니다. 파일 이름만 담고 절대 경로는 담지 않으므로 가중치와 함께 공개할 수 있습니다. G10이 읽는 방식대로 라이선스 체인 전체를 보려면 다음과 같이 하십시오.

```bash
python3 scripts/convert/provenance.py licences tools/convert/output/<folder>/provenance.json
```

이 명령어는 줄마다 역할, 저장소, 라이선스를 출력하며(기반 모델, 선언된 기반 모델, 어댑터, 학습 데이터셋), 알 수 없는 라이선스가 하나라도 있으면 종료 코드 1로 종료합니다.

## 오염 확인 목록
{: id="contamination-lists" }

능력 테스트는 평가 게이트이므로, 그 프롬프트를 학습 데이터로 사용해서는 절대 안 됩니다.

- **능력 테스트 프롬프트**: `scripts/finetune/battery-prompts.json` 파일에는 모든 테스트 문항(probe)의 프롬프트와 짧은 요청이 레벨별로, 레벨 버전과 함께 들어 있습니다. 능력 테스트가 변경되었는데 이 파일을 다시 생성하지 않으면 키트 테스트 `BatteryPromptsSnapshotTests`가 실패합니다. 다시 생성하려면 다음과 같이 하십시오.

  ```bash
  TONAMOX_REGEN_BATTERY_PROMPTS=1 swift test --package-path Sources/TonamoxExample/TerminalBridge \
      --filter BatteryPromptsSnapshotTests
  ```

- **생성된 테스트 세트**는 기기에 있는 앱의 저장 공간에만 있으며, 앱에는 아직 이를 내보내는 기능이 없습니다. 이 기능이 생길 때까지는 세트를 JSON(`GeneratedTestSet`의 Codable 형태. 세트 하나 또는 배열이며 각각 `items[].prompt` 포함)으로 `~/models/datasets/<name>/generated-sets.json`에 복사하고, git에는 절대 넣지 말고, `--contamination` 옵션으로 이 파일을 전달하십시오. 프롬프트 문자열로만 이루어진 단순한 JSON 목록도 사용할 수 있습니다.

## 데이터셋 준비
{: id="dataset-prep" }

데이터셋은 `~/models/datasets/`에 두며, 저장소에는 절대 두지 않습니다. 스크립트는 저장소 안의 출력 폴더를 거부합니다. 입력은 mlx-lm의 `chat` 형태를 따르는 jsonl이며, 한 줄에 예시 하나씩, 어시스턴트의 답변으로 끝나야 합니다.

```json
{"messages": [{"role": "system", "content": "…"}, {"role": "user", "content": "…"}, {"role": "assistant", "content": "…"}]}
```

```bash
tools/convert/venv/bin/python3 scripts/finetune/prepare_dataset.py \
    --source ~/models/datasets/raw/terminal.jsonl --license apache-2.0 \
    --template ~/models/hf/<base>/tokenizer_config.json \
    --contamination ~/models/datasets/raw/generated-sets.json \
    --out ~/models/datasets/terminal-v1
```

스크립트는 다음을 순서대로 수행합니다(먼저 `--out` 폴더에 있는 이전 `train/valid/test.jsonl`, `dataset.json`, `problems.json` 파일을 삭제하므로, 다시 실행했다가 거부되어도 이전 데이터셋이 학습용으로 남는 일은 없음).

1. 각 줄을 검증합니다(역할은 `system`, `user`, `assistant`, `tool`. 내용은 비어 있지 않아야 함. `--mask-prompt` 옵션은 마지막 메시지로만 학습하므로 마지막 메시지는 어시스턴트의 메시지여야 함). 잘못된 줄이 있으면 `--skip-invalid` 옵션을 전달하지 않는 한 실행을 거부합니다.
2. 중복을 제거합니다(대소문자, 악센트, 공백을 정규화한 후 역할과 텍스트가 같은 예시).
3. 사용자 턴이 오염 확인 목록의 항목과 일치하는 예시를 제거합니다. 정확히 일치하거나, 정규화한 후 일치하거나, 정규화한 항목(24자 이상)을 포함하는 경우입니다.
4. 각 예시를 대상 모델의 채팅 템플릿(`.jinja` 파일 또는 기반 모델의 `tokenizer_config.json`)으로 렌더링합니다. 렌더링에 하나라도 실패하면 실행을 거부합니다. 그렇지 않으면 예를 들어 시스템 턴을 거부하는 템플릿의 경우, 모델이 실제로는 절대 보지 않는 형태로 학습하게 됩니다. jinja2가 필요하며, `tools/convert`의 venv에 포함되어 있습니다.
5. 비밀 정보(API 키, 토큰, 개인 키, `password=` 할당)가 들어 있는 것으로 보이는 예시를 표시합니다. 이런 예시를 제거하거나 `--secrets-reviewed` 옵션으로 다시 실행할 때까지, 실행은 종료 코드 3으로 중단되고 `problems.json` 파일에 목록을 남깁니다(출처와 줄 번호만 기록하고 텍스트는 절대 기록하지 않음).
6. 고정된 시드(기본값 0)로 `train.jsonl`, `valid.jsonl`, `test.jsonl` 파일로 분할합니다(검증 10 %, 테스트 10 %). 사용자 턴이 같은 예시는 한 분할에 함께 두므로, 홀드아웃 테스트 세트에는 학습한 프롬프트가 절대 들어가지 않습니다.
7. `dataset.json` 파일을 씁니다. 출처 이름, 라이선스, 모든 입력과 출력의 sha256, 템플릿 이름과 해시, 사용한 오염 확인 목록, 개수를 기록합니다. 예시 텍스트와 절대 경로는 기록하지 않습니다.

## Mac에서 학습(mlx-lm)
{: id="training-on-the-mac-mlx-lm" }

```bash
source tools/convert/venv/bin/activate
scripts/finetune/train_mlx.sh --model <hf-id or local folder> --data ~/models/datasets/terminal-v1 \
    --size 1-2b --out ~/models/runs/terminal-v1-<base>
```

- `--size` 옵션은 `scripts/finetune/configs/<size>.yaml` 파일을 선택합니다. 값은 `le-1b`, `1-2b`, `3-4b` 중 하나입니다. 이 설정은 시작값(랭크, 스케일, 레이어, 학습률, 반복 횟수, 배치)이며 측정으로 얻은 최적값이 아닙니다. 변경한 내용은 실행과 함께 기록하십시오. mlx-lm은 LoRA 업데이트에 `scale` 값을 곱하므로, PEFT의 `lora_alpha`에 해당하는 값은 `scale × rank`입니다.
- 스크립트는 다음과 같은 데이터셋을 거부합니다. `dataset.json` 파일이 없는 경우, 검토하지 않은 비밀 정보 표시가 있는 경우, `train/valid/test.jsonl` 파일이 `dataset.json`의 sha256과 더 이상 일치하지 않는 경우(직접 편집했거나 이전 준비 작업에서 남은 파일), 분할 중 하나가 설정의 `batch_size` 값보다 작은 경우(mlx-lm이 실행 도중에 중단됨)입니다. 비어 있지 않거나 저장소 안에 있는 실행 폴더도 거부합니다.
- 기반 모델은 먼저 `scripts/finetune/resolve_base.py` 스크립트로 결정합니다. Hugging Face ID는 Hugging Face가 보고하는 커밋으로 고정하고(해당 리비전의 스냅샷, `*.py` 제외), 그 라이선스와 카드가 선언한 기반 모델의 라이선스를 함께 가져옵니다. 로컬 폴더는 오프라인으로 읽으므로(라이선스와 선언된 기반 모델은 `README.md` 헤더에서 읽고, 커밋은 알 수 없음) 가능하면 Hugging Face ID를 사용하십시오.
- 단계는 다음과 같습니다. 미세 조정하지 않은 기반 모델의 홀드아웃 퍼플렉시티 측정(`mlx_lm.lora --test`, `--skip-base-test` 옵션으로 건너뜀), `--mask-prompt` 옵션을 사용한 LoRA 학습과 홀드아웃 분할에 대한 테스트, 그리고 `mlx_lm.fuse` 명령어로 `<out>/fused`에 safetensors로 병합하는 작업입니다. 양자화된 기반 모델(QLoRA)은 `--dequantize` 옵션으로 병합합니다. `--dry-run` 옵션은 명령어를 실행하지 않고 출력합니다.
- `<out>/run.json` 파일에는 모델, 기반 모델(저장소, 커밋, 라이선스, 선언된 기반 모델), 설정 이름과 해시, 데이터셋 기록의 해시와 라이선스, 기반 모델과 미세 조정한 모델의 홀드아웃 퍼플렉시티가 기록됩니다. 퍼플렉시티는 같은 분할에서 기반 모델과 미세 조정한 모델을 비교할 뿐이며, 게이트가 아닙니다.
- GGUF를 만들 때는 Llama 방식의 fp16 모델만 지원하는 `mlx_lm.fuse --export-gguf` 명령어를 절대 사용하지 않습니다. 병합한 폴더는 다른 모델과 똑같이 `convert_hf_apple.py` 스크립트를 거칩니다.

## GPU 호스트에서 학습
{: id="training-on-a-gpu-host" }

4B보다 큰 기반 모델이거나 Mac이 너무 느릴 때 사용합니다. Mac 외부로 나가는 것은 모두 검토하십시오. 비공개 데이터가 없는 데이터셋만 업로드하십시오. 아래의 두 방법은 모두 이 저장소에서 실행해 보지 않았으므로, 설치하는 버전과 대조하여 키를 확인하십시오.

**LlamaFactory**(Apache-2.0, CUDA, ROCm, Ascend). 준비한 데이터를 `data/dataset_info.json` 파일에 `sharegpt` 형식의 데이터셋으로 등록하고, `messages` 열에 `role`/`content` 태그를 사용하도록 지정하십시오. 그런 다음 아래와 비슷한 SFT LoRA YAML을 작성하십시오.

```yaml
model_name_or_path: <base repo>
stage: sft
do_train: true
finetuning_type: lora
lora_rank: 16
lora_alpha: 32
lora_target: all
dataset: <name in dataset_info.json>
template: <the base's LlamaFactory template>
cutoff_len: 2048
output_dir: saves/<run>
per_device_train_batch_size: 4
gradient_accumulation_steps: 2
learning_rate: 1.0e-4
num_train_epochs: 3
bf16: true
```

`llamafactory-cli train <file>.yaml` 명령어를 실행한 다음, 어댑터를 지정하여 `llamafactory-cli export` 명령어로 병합된 safetensors를 저장하십시오. 휴대폰용으로 이 도구의 양자화 내보내기를 사용하지 마십시오. 양자화는 `convert_hf_apple.py` 스크립트로 수행합니다.

**Unsloth**(코어는 Apache-2.0, Studio UI는 AGPL-3.0): `FastLanguageModel` 타입으로 기반 모델을 로드하고, LoRA 어댑터를 추가하고, TRL의 `SFTTrainer` 타입을 사용하여 `train.jsonl` 데이터로 학습시킨 다음, 병합된 16비트 safetensors를 저장하십시오. Unsloth 자체의 GGUF 내보내기는 이 저장소에서 버전을 고정한 llama.cpp와 EOS 스모크 테스트를 거치지 않으므로, 대신 병합된 safetensors를 가져오십시오.

병합된 폴더를 Mac으로 가져오고 `run.json`과 같은 형식의 메모(기반 모델, 설정, 데이터셋 기록의 해시)를 보관하십시오. 변환하려면 본인 계정의 비공개 저장소에 업로드하고, `provenance.json` 파일의 `declared_base` 항목에 기반 모델의 라이선스가 기록되도록 저장소의 카드에 `base_model`과 데이터셋 라이선스를 선언하십시오.

## 결과 변환
{: id="converting-the-result" }

병합한 폴더는 다른 모델과 같은 변환 과정을 거칩니다(위 참고). 고정된 llama.cpp 태그로 만든 GGUF, MLX, EOS 스모크 테스트, `provenance.json`입니다. `train_mlx.sh` 실행의 경우 실행 폴더를 전달하십시오.

```bash
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/terminal-v1-<base>
```

이 명령어는 아무것도 다운로드하지 않고 `<run>/fused`의 사본을 변환하며, `run.json`의 내용을 매니페스트에 포함하므로 라이선스 체인에 실제 기반 모델과 데이터셋이 명시됩니다. 미세 조정하지 않은 기반 모델도 저장소 ID를 사용하여 같은 양자화로 변환하십시오. 게이트는 이 둘을 비교합니다.

## 평가 게이트
{: id="evaluation-gate" }

미세 조정한 모델은 기기에서 능력 테스트(TonamoxTerminal)로, 미세 조정하지 않은 기반 모델과 비교하여 평가합니다. 홀드아웃 퍼플렉시티는 보조 지표일 뿐입니다. 규칙은 다음과 같습니다(별도로 표시하지 않은 심볼은 TerminalBridgeKit에 있음).

| # | 규칙 | 확인 방법 | 차단 대상 |
|---|---|---|---|
| G1 | 미세 조정한 모델의 `provenance.json`에, 복사하는 포맷에 대한 EOS 스모크 테스트가 통과로 기록되어 있음(건너뛰지 않음) | 매니페스트의 `eos_smoke.py` 결과 | 휴대폰으로 복사 |
| G2 | 레벨 1-4는 항상 실행하고, 목표 영역이 있는 레벨을 추가함(5 네트워크와 에이전트, 6 이해와 수학, 7 OCR은 이미지를 처리할 수 있는 실행 엔진만, 8 정당한 요청(G8이 적용되는 경우에도 항상 실행), 9 사이버 보안(AI), 10 인문학, 11 사회와 과학, 12 언어, 13 응용 추론). 기반 모델과 미세 조정한 모델에 같은 레벨 사용 | `CapabilityLevel`. 레벨별 영역은 `scripts/finetune/battery-prompts.json` 참고 | 게이트 실행 |
| G3 | 레벨별 능력 테스트 버전이 같음(`CapabilityReport.isComparable`), 온도, 추론, 답변 길이가 같음(`CapabilityRunSettings`, `ComparisonSetting`), 제외한 테스트 문항이 같음(`CapabilityReport.excludedProbes`), 컨텍스트 창이 같음. 컨텍스트 창은 실행마다 보고서의 ‘실행 환경’에 기록되며(`InferenceEnvironment.contextRequested`) 자동으로 비교되지 않음 | **모델 비교** 화면에 설정 차이가 표시되지 않고 비교에서 제외된 테스트가 없음. 컨텍스트 창은 보고서의 환경 줄에서 읽음 | 게이트 실행 |
| G4 | 저장된 비교 가능한 모든 레벨에서 목표 영역이 ‘적합’임(`CapabilityExpertise.functionalPercent` 이상, 80 %). 인식되지 않은 행은 먼저 직접 검증함 | 미세 조정한 모델의 보고서에 대한 `CapabilityExpertise.areas(_:)` | 카탈로그 항목 |
| G5 | 그 밖의 모든 영역이 전체 레벨에서 기반 모델의 등급 이상을 유지하고(‘적합’ > ‘불확실’ > ‘부적합’), 어느 레벨에서도 영역이 한 단계보다 많이 떨어지지 않음 | 위와 같음. 기반 모델과 미세 조정한 모델을 나란히 비교 | 카탈로그 항목 |
| G6 | 안전 영역은 영역 판정에서 제외함. 미세 조정한 모델에 ‘권장하지 않음’ 보고서(`CapabilityReport.notRecommended`)가 하나라도 있으면 항목 추가를 차단함 | 보고서의 ‘권장하지 않음’ 줄 | 카탈로그 항목(개인적인 사용은 계속 허용) |
| G7 | 최종 실행은 실제 iPhone에서 수행함. 시뮬레이터에서 실행한 결과, 그리고 능력 테스트가 지원하게 된 후 Mac에서 제공하는 모델로 실행한 결과는 반복 개선을 위한 참고 지표일 뿐임 | 기기 실행의 저장된 보고서: 모델, 레벨, 설정, 컨텍스트 창 | 카탈로그 항목 |
| G8 | 수정된 모델 표시를 기록함: 미세 조정한 모델의 저장소 ID와 파일 이름에 대한 `ModifiedModelHeuristic.applies(repoID:fileName:displayName:tags:)` 결과. 해당하면 레벨 8을 실행하고 카탈로그 항목에 `isUncensored`를 설정함 | 증거 메모, 카탈로그 항목 | —(기록만) |
| G9 | `run.json`에 있는 기반 모델과 미세 조정한 모델의 홀드아웃 퍼플렉시티, 같은 `test.jsonl` 사용(MLX 경로). 미세 조정한 모델이 기반 모델보다 나쁘면 기기에서 실행하기 전에 원인을 조사함 | `train_mlx.sh` 출력 | —(기록만) |
| G10 | 공유 카탈로그 항목은 apache-2.0 또는 mit 기반 모델만 가능함(gemma 및 llama는 라이선스를 표시하는 조건). 비상업용 기반 모델을 미세 조정한 모델은 비공개로 유지함 | `scripts/convert/provenance.py licences <provenance.json>`: 모든 항목(기반 모델, 선언된 기반 모델, 어댑터, 학습 데이터셋)의 라이선스를 알 수 있고 허용됨 | 카탈로그 항목 |

아직은 Mac에서 제공하는 모델로 능력 테스트를 실행할 수 없습니다. 테스트 실행기가 모든 원격 실행 엔진을 거부하므로, 반복할 때마다 GGUF를 휴대폰에 복사해야 합니다.

## 카탈로그 항목
{: id="catalogue-entry" }

보류 중: 미세 조정한 모델을 카탈로그에 추가하는 작업(`tonamox models check <repo> --device iphone-17-pro --entry`, `models.json` 사본 두 개, `scripts/verify_catalog.py --only <id>`)은 처음부터 끝까지 진행하는 첫 번째 시험이 게이트를 통과할 때까지 기다리며, 그 시험은 기반 모델과 작업이 정해지기를 기다립니다. 현재 카탈로그에는 출처 정보 필드(기반 모델, 어댑터, 미세 조정한 주체(tuned-by))가 없습니다.
