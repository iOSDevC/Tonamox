---
layout: docs
title: CLI（tonamox）
description: "tonamox命令行工具：用于混合推理、原生工具和设备端机器学习功能的无界面集成测试工具，另含Homebrew打包说明。"
lang: zh-Hans
source_rev: 387d6e6455eb07c7b8aab614f3c9741dc2c38ec5
source_hash: 8a60635f5e451ce2
source_date: "2026-12-23"
search_exclude: true
---

# CLI — `tonamox`
{: .no_toc id="cli--tonamox" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 概述
{: id="overview" }

`tonamox`是一个小型的**macOS**命令行工具，以无界面方式运行Tonamox的混合推理和原生工具功能，可用作集成参考和CI冒烟测试。

请使用Xcode 26.4或更高版本从软件包构建（它链接`TonamoxImageGen`，后者需要26.4 SDK）。此分支还需要一个尚未发布的LocalLLMClient复刻（fork），因此全新克隆目前还无法构建：请参阅[构建此分支]({{ '/guide/installation' | relative_url }}#building-this-branch)。

```sh
swift build -c release --product tonamox
# or
./scripts/build-cli.sh
```

## 命令
{: id="commands" }

```
tonamox providers                      # detect Ollama / llama-server / Magnitude + models
tonamox tools                          # list on-device ML tools by category, with availability
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>]
         [--base-url <url>] [--max-tokens N]  # ask a bigger model; local unless you name a cloud API
tonamox ocr <image>                    # native Vision OCR; ignores EXIF orientation (camera photos: tonamox ml ocr-lines)
tonamox ml <subcommand> …              # run an on-device ML tool (see below)
tonamox models search|check|devices …  # which Hugging Face models Tonamox can run (see below)
tonamox receipt extract|eval …          # receipt fields by rule and by a local model, scored (macOS 26; see below)
tonamox bench [--gguf <path>]... [--mlx <id>]... [--server <kind>[:<model>]]... [--all-servers] …
                                       # which engine runs a model fastest on this Mac (see below)
tonamox imagegen "<prompt>" [--model schnell|dev|<repo>] [--base-model schnell|dev]
              [--width N] [--height N] [--steps N] [--seed N] [--quantize 3|4|5|6|8]
              [--lora <file.safetensors> [--lora-scale S]]... [--low-ram] [--out <dir>]
                                       # FLUX via mflux (macOS; needs uv tool install mflux)
tonamox serve --model <id|path.gguf> [--port N] [--browser]   # serve an on-disk model on 127.0.0.1 (see below)
```

- **`providers`** / **`tools`** / **`ocr`** / **`ml`** / **`models`**：不需要密钥，也不需要下载模型。
- **`ask`**：需要正在运行的llama-server / Ollama / Magnitude、一个指定的云端提供商及其密钥，或`--base-url`；请参阅[下文](#ask-a-bigger-model-tonamox-ask)。
- **`imagegen`**：在stdout上打印它写入的PNG的路径（`<dir>/image-<seed>-<UUID>.png`，默认为一个临时文件夹），并在stderr上打印种子。文件名每次运行都不同，因此请从stdout读取。默认使用`--model schnell`（一个访问受限的仓库）、`--quantize 4`和1024×1024，且`--lora`只接受本地文件。`--width`和`--height`接受256到2048之间的16的倍数。提示词要放在最前面。
  - **退出状态码**。图像已写入或使用`--help`时为0；数字有误、缺少值、标志未知或有多余的词时为2，此时mflux尚未启动；出现任何其他错误（例如未安装mflux或运行失败）时为1；由你停止时为130。
  - **Ctrl-C**（或SIGTERM）会停止mflux并等待它结束，最长约5秒。关闭终端窗口不会停止mflux。测试时是直接向`tonamox`发送信号，并用替代程序代替mflux，既没有实际按键，也没有使用真实的mflux。
  - mflux会将提示词、种子和LoRA的路径写入PNG内部，CLI会将它们保留在其中。

  请参阅[图像生成]({{ '/guide/imagegen' | relative_url }})。

## 询问更大的模型（`tonamox ask`）
{: id="ask-a-bigger-model-tonamox-ask" }

```
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>]
         [--base-url <url>] [--max-tokens N]
```

`--provider`决定提示词发送到哪里：

| `--provider` | 目标 | 密钥 |
|---|---|---|
| `auto`（默认）、`local` | 正在运行的`llama-server`（`127.0.0.1:8080/v1`），没有则为Ollama（`localhost:11434`），再没有则为Magnitude（`127.0.0.1:10100/inference/v1`）；使用训练上下文最大的模型（Ollama：其列出的第一个模型） | 无 |
| `openai` | `https://api.openai.com/v1`，默认模型为`gpt-4o` | `OPENAI_API_KEY`，没有则为钥匙串账户`cloud.openai` |
| `anthropic` | Anthropic Messages API，默认模型为`claude-sonnet-5-5` | `ANTHROPIC_API_KEY`，没有则为钥匙串账户`cloud.anthropic` |
| `gemini` | Google的OpenAI兼容Gemini端点（`https://generativelanguage.googleapis.com/v1beta/openai/`，beta版），默认模型为`gemini-3.5-flash-lite` | `GOOGLE_API_KEY`，没有则为`GEMINI_API_KEY`，再没有则为钥匙串账户`cloud.gemini` |

- **`auto`绝不会选择云端API**。它还会跳过Ollama云端模型（`name:cloud`，由Ollama转发到`ollama.com`；`tonamox providers`会标出它们）。如果本机上没有正在运行的模型，它会以状态码1退出，并列出可选方案（启动llama-server / Ollama / Magnitude、使用`--provider openai|anthropic|gemini`，或使用`--base-url`）。
- **`--model <id>`**：覆盖默认模型。对于`auto` / `local`，它会选择提供该模型的本地服务器（`llama3`也会匹配Ollama的`llama3:latest`）；如果没有服务器提供该模型，则失败。
- **`--base-url <url> --model <id>`**：发送到任何其他与OpenAI兼容的服务器（URL后会附加`chat/completions`，例如`http://192.168.1.20:8080/v1`）。必须提供`--model`：llama-server接受任何id，其他服务器则需要真实的id。可选的密钥来自`AURA_API_KEY`（作为Bearer令牌发送）。环回、专用网络（`10.*`、`172.16–31.*`、`192.168.*`、IPv6 ULA）、链路本地、`localhost`、`*.local`或`*.home.arpa`主机视为你自己的机器；任何其他主机都视为云端。该检查只看主机，因此将模型转发到别处的本地服务器（用`--model`指定的Ollama `:cloud`模型）仍视为本地。`--base-url`不能与`--provider openai|anthropic|gemini`同时使用，而`--provider local --base-url`只接受本地网络主机。
- **`--max-tokens N`**：限制回答的长度（默认为512）。在Gemini上，它很可能是对思考和回答合计进行限制（未经验证），并且在Gemini 3或更高版本上无法关闭思考。
- **`gemini`**：不发送`temperature`（Google已于2026-07-21将其弃用），并且Tonamox没有它的价格（费用账本会将其调用记录为费用未知）。如果同时设置了`GOOGLE_API_KEY`和`GEMINI_API_KEY`，则以`GOOGLE_API_KEY`为准，与Google的SDK一致。使用免费层级的密钥时，Google可能会使用提示词和回答来改进其产品，人工审核员可能会阅读它们；在欧洲经济区（EEA）、英国或瑞士提供的App只能使用付费密钥。
- **`--provider copilot`**（或`github`）：以状态码2退出，并给出说明：GitHub Copilot没有官方的OpenAI兼容聊天API（其SDK只运行智能体会话），而GitHub Models已于2026-07-30停用。

```sh
tonamox ask "Summarize RFC 9110 in one sentence" > answer.txt      # your llama-server / Ollama / Magnitude
tonamox ask "Review this function: …" --provider anthropic          # sends to Anthropic
tonamox ask "Translate to French: …" --provider gemini              # sends to Google's Gemini API
tonamox ask "Hello" --base-url http://192.168.1.20:8080/v1 --model qwen3-32b
```

回答写入stdout，因此可以直接用于管道。向云端目标发送提示词之前，其数据保留说明（提供商的数据使用条款，例如Gemini的免费层级条款）会以`— <note>`的形式写入stderr。随后，stderr上会显示一份收据：`— via <provider> · <model>[ · <in> in / <out> out][ · cached]`。服务器报告token数时才会显示它们。回答缓存位于内存中，而每次`tonamox ask`都是一个只发送一个请求的新进程，因此CLI从不会用缓存来回答，`· cached`实际上不会出现。`tonamox ask --help`会打印用法。

对于云端目标，提示词中明显的机密信息和PII（电子邮件地址、API密钥、令牌）会在发送前脱敏（`redactPII: true`）；本地网络目标收到的是提示词原文。钥匙串中的密钥使用服务`dev.auralocal.remote`（`KeychainStore`）。退出状态码：0表示成功；1表示没有目标或请求失败；2表示用法错误（缺少提示词、未知的标志或提供商、`--base-url`无效或未附带`--model`、选项冲突）。选择本身由`TonamoxCore`中的`AskTargetResolver.resolve`完成；请参阅[混合推理]({{ '/guide/hybrid' | relative_url }})。

{: .note }
> `tonamox ask`曾使用GitHub Models，直到GitHub于2026-07-30将其停用。现在不再读取`AURA_GITHUB_TOKEN`、`GITHUB_TOKEN`和钥匙串账户`cloud.github-models`。

## 设备端机器学习（`tonamox ml`）
{: id="on-device-ml-tonamox-ml" }

每个[设备端机器学习工具]({{ '/guide/ml-tools' | relative_url }})对应一个子命令。结果写入stdout；提示、摘要和Create ML的训练日志写入stderr。

```
tonamox ml classify-image <image> [--max N] [--min 0.1]   # label the scene / objects (Vision)
tonamox ml barcodes <image> [--symbology QR]... | --list  # QR codes and barcodes
tonamox ml faces <image>                                  # face boxes and head pose (no identity)
tonamox ml ocr-lines <image> [--lang es-ES]... [--fast]   # text line by line with boxes
tonamox ml document <image> [--lang es-ES]...             # paragraphs, tables, amounts and dates (macOS 26)
tonamox ml language "<text>" [--max N] [--only es,en]     # identify the language
tonamox ml entities "<text>" [--lang es]                  # people, places, organizations
tonamox ml sentiment "<text>" [--lang es]                 # score from -1 to 1
tonamox ml similarity "<a>" "<b>" [--lang en]             # sentence-embedding distance
tonamox ml sounds <audio file> [--max N] [--mean] | --list  # classify everyday sounds
tonamox ml coreml-describe <model>                        # inputs, outputs, labels, metadata
tonamox ml coreml-predict <model> <input>=<value>...      # run one prediction
tonamox ml train-text <csv> --out <Model.mlmodel> [--text-column text] [--label-column label]
                   [--algorithm maxent|crf|static|bert] [--language es]
                   [--holdout 0.2 [--seed 7] | --no-validation]
tonamox ml classify-text <Model.mlmodel> "<text>" [--max N]
```

当文本为`-`时，`language`、`entities`和`sentiment`会从stdin读取。图像中的框采用归一化坐标0…1，原点位于左下角，与Vision报告的一致。

```sh
$ tonamox ml train-text expenses.csv --out Expenses.mlmodel --algorithm bert --holdout 0.2 --seed 7 2>/dev/null
/absolute/path/to/Expenses.mlmodel
$ tonamox ml classify-text Expenses.mlmodel "Pagué el taxi del hotel a la estación"
label  transport
1.00  transport
0.00  housing
0.00  food
```

训练可复现：相同的CSV和`--seed`会得到相同的划分、准确率和模型。

## 模型兼容性（`tonamox models`）
{: id="model-compatibility-tonamox-models" }

针对Tonamox固定的运行引擎版本（mlx-swift-lm 3.31.3、llama.cpp b13580）和设备的内存预算检查Hugging Face仓库；请参阅[查找兼容的模型]({{ '/guide/models' | relative_url }}#finding-compatible-models)。

```
tonamox models search "<query>" [--format mlx|gguf] [--device <preset>] [--limit N]
tonamox models check <owner/repo | URL> [--device <preset>] [--gguf <file>] [--json] [--entry]
tonamox models devices                     # presets and where each memory budget comes from
```

```sh
$ tonamox models check ukisai/Swift-1.5-Qwen3.8-27B-GGUF --device mac-32gb 2>/dev/null | head -3
ukisai/Swift-1.5-Qwen3.8-27B-GGUF — GGUF · WON'T RUN
Device: Mac, 32 GB (M1 Pro) · budget 20.0 GB (measured)
Model: qwen35 · 65 layers · context 262144 · 22 quants
```

`--entry`只打印可运行模型的`models.json`条目；`--json`打印完整的报告，其中包括一个`architecture`对象（层数、KV头数、头宽度、`kvLayers`、`experts`、训练上下文），即使某个阻碍因素（blocker）导致不给出条目，该对象仍会填写；报告还包括HF的`gated`模式。`--gguf <file>`会读取该GGUF的文件头，而不是最小的、完整的顶层量化版本的文件头。`--device`默认为`this-device`（请参阅`tonamox models devices`）；`--limit`默认为15（1–100）。`search`和`check`会查询huggingface.co，因此需要网络连接。

如果llama.cpp b13580无法加载某个本地`.gguf`（`bench --gguf`、`receipt --model`），则会离线用同一条`gguf.architecture`规则对其进行检查：如果该规则阻止了它，错误会指明该阻碍因素（b13580未列出的架构），并以原始的“Failed to load model from file”结尾。`gguf.architecture`的“not a chat model”阻碍因素不包括在内，因为llama.cpp会加载这些架构，所以这类文件会保留原始错误（[详细信息]({{ '/guide/models' | relative_url }}#what-it-checks)）。

## 收据字段（`tonamox receipt`）
{: id="receipt-fields-tonamox-receipt" }

用于衡量本地模型读取收据的效果的测试工具。`VisionDocumentTool`读取图像，然后根据同一份文本以两种方式填写各个字段（商户、日期、总额、税额、货币）。货币会被提取并报告，但不参与评分和门槛判定，也不与收据核对：

- **按规则（基线）**：总额取最后一个标明总额且不是小计或税额的行中的最后一个金额；税额取第一个标明税额的行；日期取检测到的第一个日期；商户取文档标题或第一个普通行。
- **由模型（`--model`）**：温度为0；回答必须遵循一个JSON Schema（对于完整加载的GGUF模型，还会在解码时通过由该schema构建的语法强制执行）；唯一的输入是OCR文本，以及Data Detection找到的金额和日期。

随后，除货币外，模型给出的每个字段都会与收据核对：其值是否印在收据上（“anchored”，即有据可查）。App可以将无据可查的字段送去审阅，而不是直接相信它。

```
tonamox receipt extract <image>... [--model <id | .gguf path | URL>] [--lang es-MX]...
tonamox receipt eval <labels.csv> [--images <dir>] [--model <id | .gguf path | URL>] [--lang es-MX]...
                  [--min-total 0.9] [--min-date 0.9] [--min-merchant 0.8] [--min-tax 0.8] [--report <out.json>]
```

标签CSV的标题行须包含`file`、`merchant`、`date`（`YYYY-MM-DD`）和`total`，并可选择包含`tax`和`currency`。金额使用小数点（`1234.50`），空单元格表示收据上没有显示该字段：

```
file,merchant,date,total,tax,currency
plaza-0303.jpg,Supermercado La Plaza,2026-03-03,43.50,6.00,MXN
cafe.heic,"Coffee Bar, Inc.",2026-02-14,8.75,,USD
```

`eval`会打印每张收据有哪些字段正确，然后打印基线和模型在每个字段上的准确率。如果使用在运行前确定的`--min-*`阈值，它最后会显示`gate: PASS`，或显示`gate: FAIL`并以状态码1退出。门槛判定针对模型；没有`--model`时，则针对基线。总额和税额按数值比较，日期须完全一致。商户按字母和数字比较，且任一名称可以包含另一名称（“OXXO”与“OXXO Tienda 123”匹配）。`--report`会将每张收据的字段和结果写成JSON。

如果模型在某张收据上出错（回答不符合schema、生成失败），该错误会记录在这张收据的行中，并在模型的每个字段上计为不正确；运行会继续。如果某张收据的图像无法读取，则在基线和模型的每个字段上都计为不正确，运行仍会完成，但随后以状态码2退出，与完全无法运行时（CSV有误、模型无法加载）相同。状态码1始终表示未通过门槛判定。

`--model`接受模型目录中的id（`qwen35_2b_slim_text`、`qwen35_4b`）、指向`.gguf`的`https` URL（Hugging Face或直接链接），或本地`.gguf`：任何以`.gguf`结尾且不是`http(s)`或`file` URL的参数都会作为路径读取，除非是绝对路径，否则相对于当前目录。整个运行过程只加载一次模型。

## 引擎性能测试（`tonamox bench`）
{: id="engine-benchmark-tonamox-bench" }

在你指定的每个引擎上运行相同的提示词，并报告哪个引擎在这台Mac上最快：进程内的Tonamox（GGUF使用llama.cpp，以及MLX），以及本地的llama-server、Ollama或Magnitude服务器。

```
tonamox bench [--gguf <path | catalog id | URL>]... [--mlx <catalog id | repo id>]...
              [--server ollama|llama-server|magnitude[:<model>]]... [--all-servers]
              [--workload chat|code|long|conversation|all] [--runs N] [--temperature T]
              [--max-tokens N] [--json]
```

```sh
tonamox bench --gguf ~/models/Qwen3-4B-Q4_K_M.gguf --server llama-server --server ollama:qwen3:4b
tonamox bench --mlx qwen35_4b --all-servers --workload long --json > bench.json
```

- **引擎**。`--gguf`接受`.gguf`路径或URL，或模型目录中的GGUF id；`--mlx`接受模型目录中的MLX模型（id或仓库id；不接受本地文件夹）。模型目录中的模型如果不在磁盘上，会先下载：各次运行的计时不包括下载，但加载时间（`--json`中的`loadSeconds`）和冷启动时间包括下载。`--server`会探测该服务器的默认本地地址；如果没有`:<model>`，则采用其第一个在本机上运行的模型（跳过Ollama云端标签）。`--all-servers`会以这种方式添加每个正在运行的服务器。如果所请求的服务器没有运行，或未列出该模型，则会跳过它，并在stderr上给出提示。
- **工作负载**。`chat`（128个token）、`code`（256个）和`long`：对一份约3,200个token（UTF-8字节数 ÷ 4）、没有重复句子的生成文档进行总结，并要求模型用自己的话来写。`conversation`（不包含在`all`中）每次运行发送三个轮次，每个轮次都附带到目前为止的对话，以显示提示词缓存的复用情况。`--max-tokens`会替换每个工作负载的预算（对于`conversation`，按每个轮次计算）。
- **运行**。各引擎依次运行，绝不会同时运行。进程内模型只在轮到自己时加载，并在下一个引擎开始之前释放。每个工作负载先进行一次预热运行，不计入表格中的数字（`--json`会保留它），然后进行`--runs`次实测运行（默认为3），所有引擎都使用`--temperature`（默认为0）。每次运行的系统提示词都以一个运行标记开头，因此提示词缓存与之前的运行最多只能共用聊天模板的开头部分。
- **表格**。每个工作负载一张：首个token时间和解码tok/s的中位数（各次运行结果不同时，附带最小值–最大值范围）、预填充tok/s的中位数、来自缓存的提示词token数的中位数（`CACHED`）、生成的token数、token数的来源、内存峰值（`FOOTPRINT`、`RESIDENT`）和输出一致性。`conversation`会增加一张按轮次列出的表（`TURN`、首个token时间、预填充tok/s、`CACHED`）；它在主表中的行是第一个轮次。接着显示解码最快和首个token时间最短的引擎；如果各引擎运行的是不同的模型或量化版本，或Tonamox无法确认它们一致，还会给出提示。表格之后是每个引擎的冷启动时间和图例。
  - **服务器计时**由`tonamox`测量：从发出请求到第一个非空增量，再到最后一个增量，推理（reasoning）增量（`reasoning_content`或`reasoning`）与回答增量一样计入。token数来自服务器报告的用量（`runtime`），或根据文本长度估算（`estimated`）。进程内运行报告的是`Tonamox.lastGenerationStats`。
  - **首个token时间**是用于在引擎之间进行比较的数字。预填充tok/s等于提示词token数除以预填充时间，而只有MLX会对预填充本身计时；其他引擎用`≈`标出，它们的预填充tok/s等于提示词token数除以首个token时间：包括进程内的llama.cpp（提示词token数为估算值）和服务器（由`tonamox`计时，包含HTTP）。取自提示词缓存的token绝不计入预填充tok/s。不会按预填充进行任何排名。
  - **缓存**是引擎从其KV缓存中取得的提示词token数的中位数：对MLX是精确值；对服务器则仅在其发送`prompt_tokens_details.cached_tokens`时才有。不修改LocalLLMClient，进程内的llama.cpp就无法统计其复用的token数：完整预填充后显示`0`；如果处于中位数的那次运行复用了部分提示词，则显示`— (N B)`，即复用的提示词字节数的中位数。单独的`—`表示未知。单轮次的工作负载最多只会复用聊天模板的开头部分，因为每次运行都以自己的标记开头。
  - **内存**：对于进程内引擎，是`tonamox`进程在该工作负载的实测运行期间`phys_footprint`（`FOOTPRINT`）和`resident_size`（`RESIDENT`）的峰值，各自附带相对于模型加载前该进程的增长量，例如`3.21 GB (+2.60)`。两者都不包括全部权重：在M1 Pro上，一个15.2 GB的GGUF使`FOOTPRINT`增长了0.77 GB，使`RESIDENT`增长了2.96 GB；至于哪一个计入MLX的Metal缓冲区，尚未测量。因此，内存无法在这两个引擎之间直接比较。服务器在自己的进程中运行，不进行测量。
  - **冷启动**是加载时间加上预热运行的首个token时间，即从冷启动到首个token的等待时间。服务器的冷启动是其第一个请求的首个token时间，只有在服务器尚未加载模型时才包含加载模型的时间。
  - **输出一致性**将每个引擎的第一个实测输出与第一个引擎的进行比较，温度为0时有效（完全一致，或以%表示的共同前缀）；温度高于0时为`n/a`。服务器的推理过程会按进程内引擎流式输出的`<think>…</think>`块的形式进行比较，忽略标签周围的空白；空块视为没有推理（对于空块，llama.cpp的服务器不会发送任何推理）。如果某个引擎报告的提示词token数远少于其他引擎，也会给出提示，这通常表示服务器为了适应其上下文而截断了提示词（Ollama的`num_ctx`）。
- **JSON**。`--json`会打印完整的报告：各工作负载的提示词和`runMarkerFormat`，即每个系统提示词之前的标记和换行符，`[run {slot} {workload} {nonce}]`（`{slot}`从0开始为一个工作负载的各次运行计数，预热运行为第一个），以及每个引擎的`runMarkerNonce`。每个引擎：`loadSeconds`、`coldTimeToFirstToken`、`memoryBeforeLoad`和`peakMemory`（`footprintBytes`、`residentBytes`）。每个工作负载：`warmUpRuns`和实测的`runs`及其输出、实测运行的汇总，以及`agreement`，例如`{"kind": "partial", "commonPrefixRatio": 0.82}`（`kind`为`reference`、`exact`、`partial`、`notApplicable`或`unavailable`）。每次运行都带有`decodeTokensPerSecond`，即（`generatedTokens` − 1）÷ `decodeTime`，以及`prefillTokensPerSecond`，即（`promptTokens` − `cachedPromptTokens`）÷ `promptTime`，两者均仅在有值时提供；此外还有已知时的`cachedPromptTokens`和`cachedPromptBytes`，以及`followUps`（`conversation`中后面的轮次）。工作负载的汇总会增加`cachedPromptTokens`、`cachedPromptBytes`和`followUpTurns`。报告的`formatVersion`为`2`；没有该字段的报告是版本1，写于加入缓存数据之前。
- **退出状态**。进度写入stderr。至少有一个引擎产生了实测运行时为`0`；没有任何引擎产生时为`1`（每个引擎都加载失败，或每个工作负载都失败），失败信息会显示在表格下方；用法错误时为`2`，其中包括`--gguf`路径没有对应的文件，以及运行中没有剩下任何可测试的引擎；按下Ctrl-C后为`130`，这会停止运行，但仍会打印不完整的报告（第二次按Ctrl-C会立即退出）。

## 本地服务器（`tonamox serve`）
{: id="local-server-tonamox-serve" }

```
tonamox serve --model <id|path.gguf> [--port N] [--browser]
tonamox serve --scripted [--port N] [--browser]
```

通过[TonamoxServer]({{ '/guide/server' | relative_url }})的OpenAI兼容API，在`127.0.0.1`（默认端口47830）上提供一个模型，直到按下Ctrl-C或收到SIGTERM。

- **不下载**。`--model`接受模型目录中的id或`.gguf`路径，与`tonamox receipt`一样；不在磁盘上的模型会被拒绝。所提供的实例在加载时不带工具。
- **密钥绝不会打印出来**。新生成的API密钥会以一行curl请求头的形式写入`~/Library/Application Support/tonamox/server-key.header`（目录权限0700，文件权限0600，使用`O_CREAT|O_EXCL|O_NOFOLLOW`创建，再重命名到最终位置）。它只在进程运行期间有效。请通过`curl -H @<file>`使用它，这样密钥就绝不会出现在argv中：

  ```sh
  curl -sS -H @"$HOME/Library/Application Support/tonamox/server-key.header" http://127.0.0.1:47830/v1/models
  ```

- **`--scripted`**：完全不使用模型，以模型`scripted`提供一个固定的、分为五段的回答，用于冒烟测试；并以模型`scripted-reasoning`提供一个较慢的、以`<think>`块开头的回答，用于查看推理过程如何分开提供。另有六个回答用于测试聊天页面：`scripted-channel`（Inkling标记）、`scripted-harmony`（gpt-oss Harmony）和`scripted-gemma`（Gemma channel），由服务器拆分；`scripted-lone-close`（回答开始之后才出现的结束标签，而流式输出无法撤回已发送的内容）和`scripted-raw-think`（服务器不拆分的`<think>`标签），由页面自行拆分；以及`scripted-code`，一个包含列表和代码块的Markdown回答。这六个回答会报告用量，因此页面会显示其统计行。
- **`--browser`**：还会在`http://127.0.0.1:<port>/`提供聊天页面，并在启动时开启一个120秒的配对窗口。终端充当手机的角色：每个配对请求都会打印请求方的地址、其不可信的名称，以及需要在页面中输入的配对码。按下Enter可开启另一个窗口（每个窗口配对一个浏览器）。
- 退出状态：按下Ctrl-C或收到SIGTERM后为`0`；端口已被占用，或模型未知、不在磁盘上或加载失败时为`1`；标志错误时为`2`。

## MCP服务器（`tonamox-mcp`）
{: id="mcp-server-tonamox-mcp" }

这是一个单独的可执行文件，而不是`tonamox`的子命令：先运行`swift build -c release --product tonamox-mcp`，然后运行`tonamox-mcp --root <directory>`。它通过stdio为编程智能体提供四个设备端工具；请参阅[MCP服务器]({{ '/guide/mcp' | relative_url }})。

## Homebrew
{: id="homebrew" }

`tonamox`可以打包为预构建的归档包（tarball，其中二进制文件与`llama.framework`位于同一位置），供个人Homebrew tap使用。

{: .warning }
> Homebrew tap尚未发布（`github.com/iOSDevC/homebrew-tonamox`无法访问），也没有已发布的归档包：v0.1.0已撤回。如需使用本页介绍的命令，请从源代码构建（见上文）。等到有了发布版本且tap上线后：

```sh
brew tap iOSDevC/tonamox
brew install tonamox
tonamox tools
```

发布和tap的操作手册请参阅[`docs/HOMEBREW.md`](https://github.com/iOSDevC/Tonamox/blob/development/docs/HOMEBREW.md)（`scripts/package-cli.sh`用于构建归档包）。

{: .note }
> 之所以采用预构建归档包的方式，是因为Homebrew的安装沙盒会阻止SwiftPM获取依赖项。macOS arm64；二进制文件仅带有链接器的ad-hoc签名，未经公证。
