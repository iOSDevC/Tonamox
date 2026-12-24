---
layout: docs
title: 微调
description: "将Hugging Face模型和LoRA适配器转换为GGUF和MLX（带有来源记录和EOS检查）、准备数据集、在Mac上使用mlx-lm或在GPU主机上训练LoRA，以及评估门槛。"
lang: zh-Hans
source_rev: dbf1cc149f9b99d4e9f3e1c4622d8162ef15c4b7
source_hash: 468a168f9c89d847
source_date: "2026-12-23"
search_exclude: true
---

# 微调小模型
{: .no_toc id="fine-tuning-small-models" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

训练绝不在iPhone上运行。Mac（Apple芯片，mlx-lm）可处理最大约4B的基础模型；更大的基础模型则使用你租用的GPU主机。以下每个步骤都是`scripts/convert/`或`scripts/finetune/`下的脚本，仅使用测试数据（fixture）和桩二进制文件（stub）进行过测试：这些测试不包含任何训练、下载或模型文件（`PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s scripts/tests`；该变量可避免在代码树中生成`__pycache__`）。

流程为：一次性设置 → 带有来源记录（provenance）和EOS检查的转换 → 污染列表 → 准备数据集 → LoRA训练 → 融合（fuse） → 对结果进行转换 → 在设备上进行评估门槛判定 → 目录条目。

**初版的状态**。脚本、测试和本指南都已存在；还没有任何步骤在真实模型上端到端运行过。尚未完成的有：固定`scripts/convert/requirements.txt`中的版本（在此之前，它只是占位文件，因此`setup.sh`会拒绝运行）、在真实模型上运行EOS检查、首次端到端试验，以及微调模型的目录条目。后两项要等选定第一个基础模型和任务。

## 一次性设置
{: id="one-time-setup" }

```bash
scripts/convert/setup.sh --print-config   # shows the llama.cpp tag, work dir and requirements file
scripts/convert/setup.sh
```

`setup.sh`会创建被忽略的工作目录`tools/convert/`（venv、llama.cpp检出目录、`output/`），安装`scripts/convert/requirements.txt`中固定的软件包，并按照从`PinnedRuntimes.llamaCppBuild`（`Sources/TonamoxCore/ModelCompatibility/PinnedRuntimes.swift`）读取的llama.cpp标签构建`llama-quantize`和`llama-completion`，因此它写出的GGUF文件可以在App中加载。只要`requirements.txt`中有任何非注释行不是`name==version`的形式，它就会拒绝运行；如果已有的llama.cpp检出目录位于其他标签，它也会拒绝。它需要Python 3.10或更高版本（`PYTHON`，默认为`/opt/homebrew/bin/python3.12`），并会下载数GB的内容。

## 转换模型或适配器
{: id="converting-a-model-or-adapter" }

```bash
source tools/convert/venv/bin/activate
scripts/convert/convert_hf_apple.py <org/repo> [--adapter-subfolder checkpoint-110] \
    [--chat-template-file <template.jinja>] [--gguf-quant Q4_K_M] [--mlx-bits 4]
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/<run>   # a train_mlx.sh result, no download
```

- 显示许可证，以及模型卡片声明的每个基础模型（`base_model`）的许可证，并在下载之前询问（`-y`会跳过该问题）。下载会固定到Hugging Face报告的提交，因此所记录的提交就是所转换的提交。
- 除非使用`--allow-pickle`，否则拒绝只有pickle格式的权重；除非使用`--trust-remote-code`（它还会下载仓库的`*.py`模块），否则拒绝自定义代码（`auto_map`，transformers已支持其`model_type`时除外）；如果可用磁盘空间少于`--min-free-gb`（默认为40），则拒绝运行。
- 如果llama.cpp检出目录（`--llama-cpp-dir`，默认为`tools/convert/llama.cpp`）不是恰好位于固定的标签（`git describe --tags --exact-match`），则拒绝使用，因此清单中记录的构建版本就是进行量化的构建版本。`--skip-gguf`会跳过此检查。
- LoRA适配器仓库会在CPU上合并到其基础模型中（基础模型取自适配器的配置，或`--base-model`）。如果根目录中没有权重，则使用最新的`checkpoint-N`，或`--adapter-subfolder`指定的那个。
- 聊天模板，按优先顺序：`--chat-template-file`、适配器的模板、基础模型的模板。如果合并适配器时任何地方都没有模板，则会在合并运行之前拒绝：没有模板的模型会在手机上不断循环。
- 写入`<out-dir>/<org>--<repo>/`（默认为`tools/convert/output/`；使用`--training-run`时为`local--<run>`），其`_work`文件夹会在每次运行开始时清空，因此失败的运行所遗留的内容绝不会被转换：写入的内容包括通过固定的`llama-quantize`生成、采用`--gguf-quant`量化的GGUF，采用`--mlx-bits`的MLX文件夹（如果mlx-lm不支持该架构，不会导致运行失败），以及`provenance.json`。`--skip-gguf`和`--skip-mlx`可略去其中一种。

**EOS冒烟检查**。转换之后，`scripts/convert/eos_smoke.py`会发送三个简短的聊天提示词（最多256个token，温度为0），GGUF通过`llama-completion -cnv -st --jinja`运行，MLX通过`mlx_lm.generate`运行。出现以下情况时，回答未通过：达到上限而没有生成结束token；同一个32个单词的窗口重复出现三次；回答为空；或二进制文件以非零状态码退出。这里用单词代替token，因为两个CLI都不输出token id。未通过时，转换器会在写入清单之后以状态码1退出：请勿将该模型拷贝到手机。`--skip-smoke`会在清单中记录为已跳过。该检查也可以单独运行：

```bash
python3 scripts/convert/eos_smoke.py gguf tools/convert/llama.cpp/build/bin/llama-completion <model.gguf>
python3 scripts/convert/eos_smoke.py mlx <mlx-folder> --python tools/convert/venv/bin/python3
```

**`provenance.json`**：该文件记录基础模型和适配器（仓库、提交、许可证、检查点）；基础模型的卡片所声明的各基础模型及其许可证（`declared_base`：无论完整微调模型自己的卡片如何说明，它都会继承这些条款；适配器的卡片所声明的基础模型会在下载之前显示，但不会记录）；聊天模板的来源和sha256；GGUF的文件名、sha256、大小、量化版本和llama.cpp构建版本；每个MLX文件的哈希值和大小；以及冒烟检查的结果。使用`--training-run`时，它还会以`training`的形式包含`run.json`（配置、数据集的哈希值和许可证、留出集困惑度），并从中获取基础模型。它只包含文件名，绝不包含绝对路径，因此可以与权重一起发布。完整的许可证链，按G10读取的方式：

```bash
python3 scripts/convert/provenance.py licences tools/convert/output/<folder>/provenance.json
```

它会逐行输出角色、仓库和许可证（基础模型、声明的基础模型、适配器、训练数据集），如果有任何许可证未知，则以状态码1退出。

## 污染列表
{: id="contamination-lists" }

能力测试套件就是评估门槛，因此其提示词绝不能用作训练数据。

- **测试套件的提示词**：`scripts/finetune/battery-prompts.json`按级别保存每项测试的提示词和简短请求，以及各级别的版本。如果测试套件发生变化而该文件没有重新生成，Kit测试`BatteryPromptsSnapshotTests`就会失败。请使用以下命令重新生成：

  ```bash
  TONAMOX_REGEN_BATTERY_PROMPTS=1 swift test --package-path Sources/TonamoxExample/TerminalBridge \
      --filter BatteryPromptsSnapshotTests
  ```

- **生成的测试集**只保存在设备上App的存储中，App目前还没有导出它们的功能。在有此功能之前，请将这些测试集以JSON形式（`GeneratedTestSet`的Codable结构：一个测试集或一个数组，每个都带有`items[].prompt`）拷贝到`~/models/datasets/<name>/generated-sets.json`，绝不要放入git，并用`--contamination`传入该文件。也接受由提示词字符串组成的普通JSON列表。

## 准备数据集
{: id="dataset-prep" }

数据集存放在`~/models/datasets/`下，绝不放在仓库中；脚本会拒绝位于仓库内的输出文件夹。输入为mlx-lm `chat`结构的jsonl，每行一个示例，以助手的回答结尾：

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

它按顺序执行以下操作（它会先删除`--out`中以前的`train/valid/test.jsonl`、`dataset.json`和`problems.json`，因此被拒绝的重新运行绝不会留下旧的数据集供训练使用）：

1. 验证每一行（角色为`system`、`user`、`assistant`、`tool`；内容不为空；最后一条消息来自助手，因为`--mask-prompt`只用最后一条消息进行训练）。除非传入`--skip-invalid`，否则存在无效的行时会拒绝运行。
2. 舍弃重复项（统一大小写、重音符号和空白之后，角色和文本相同）。
3. 如果某个示例的用户轮次与污染条目匹配，则舍弃该示例：完全相同、统一之后相同，或包含一个统一之后至少有24个字符的条目。
4. 通过目标聊天模板（`.jinja`文件或基础模型的`tokenizer_config.json`）渲染每个示例。只要有任何渲染失败，就会拒绝运行：否则，如果模板拒绝某种内容（例如系统轮次），训练时就会采用模型永远不会见到的结构。需要jinja2，`tools/convert`的venv中已包含它。
5. 标记看似含有机密信息的示例（API密钥、令牌、私钥、`password=`赋值）。运行会以状态码3停止，并将它们列在`problems.json`中（来源和行，绝不包含文本），直到你将其移除，或使用`--secrets-reviewed`重新运行。
6. 使用固定的种子（默认为0；10%用于验证，10%用于测试）拆分为`train.jsonl`、`valid.jsonl`和`test.jsonl`。用户轮次相同的示例会留在同一个部分中，因此留出的测试集绝不会包含训练过的提示词。
7. 写入`dataset.json`：来源名称、许可证、每个输入和输出的sha256、模板的名称和哈希值、所用的污染列表、数量。不包含示例文本，也不包含绝对路径。

## 在Mac上训练（mlx-lm）
{: id="training-on-the-mac-mlx-lm" }

```bash
source tools/convert/venv/bin/activate
scripts/finetune/train_mlx.sh --model <hf-id or local folder> --data ~/models/datasets/terminal-v1 \
    --size 1-2b --out ~/models/runs/terminal-v1-<base>
```

- `--size`选择`scripts/finetune/configs/<size>.yaml`：`le-1b`、`1-2b`或`3-4b`。这些是初始值（秩、缩放、层数、学习率、迭代次数、批次大小），并非实测的最优值；请将任何更改与该次运行一起记录。mlx-lm按`scale`缩放LoRA更新，因此与PEFT的`lora_alpha`等效的值为`scale × rank`。
- 脚本会拒绝以下数据集：没有`dataset.json`；有未经审阅的机密信息标记；其`train/valid/test.jsonl`与`dataset.json`中的sha256不再一致（手动编辑过，或由较早的准备过程遗留）；或某个部分小于配置的`batch_size`（mlx-lm会在运行途中异常终止）。它还会拒绝非空或位于仓库内的运行文件夹。
- 基础模型首先由`scripts/finetune/resolve_base.py`解析：Hugging Face id会固定到Hugging Face报告的提交（该修订版本的快照，不含`*.py`），并附上其许可证，以及其卡片所声明的各基础模型的许可证；本地文件夹则离线读取（许可证和声明的基础模型取自其`README.md`的头部，提交未知），因此请优先使用Hugging Face id。
- 步骤：计算未经改动的基础模型的留出集困惑度（`mlx_lm.lora --test`，可用`--skip-base-test`跳过）；使用`--mask-prompt`进行LoRA训练，并在留出的部分上进行一次测试；然后用`mlx_lm.fuse`融合为safetensors，存放在`<out>/fused`中。量化的基础模型（QLoRA）会使用`--dequantize`融合。`--dry-run`会输出命令，但不运行。
- `<out>/run.json`记录模型、基础模型（仓库、提交、许可证、声明的基础模型）、配置的名称和哈希值、数据集记录的哈希值及其许可证，以及基础模型和微调模型的留出集困惑度。困惑度只用于在同一个部分上比较基础模型与微调模型，它不是门槛。
- GGUF绝不来自`mlx_lm.fuse --export-gguf`，后者只涵盖Llama类的fp16模型：融合后的文件夹会像任何其他模型一样，通过`convert_hf_apple.py`处理。

## 在GPU主机上训练
{: id="training-on-a-gpu-host" }

适用于4B以上的基础模型，或Mac速度太慢的情况。请检查离开Mac的所有内容：只上传不含私人数据的数据集。以下两种方法都未在本仓库中运行过；请根据你所安装的版本核对各个键。

**LlamaFactory**（Apache-2.0；CUDA、ROCm、Ascend）。在`data/dataset_info.json`中将准备好的数据注册为`sharegpt`格式的数据集，其`messages`列使用`role`/`content`标签，然后编写大致如下的SFT LoRA YAML：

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

运行`llamafactory-cli train <file>.yaml`，然后带上适配器运行`llamafactory-cli export`，写出合并后的safetensors。请勿将其量化导出用于手机：量化通过`convert_hf_apple.py`进行。

**Unsloth**（核心为Apache-2.0，Studio界面为AGPL-3.0）：使用`FastLanguageModel`加载基础模型，添加LoRA适配器，使用TRL的`SFTTrainer`在`train.jsonl`上训练，然后保存合并后的16位safetensors。Unsloth自带的GGUF导出会绕过本仓库固定的llama.cpp和EOS冒烟检查，因此请改为将合并后的safetensors带回来。

将合并后的文件夹带回Mac，并保留类似`run.json`的记录（基础模型、配置、数据集记录的哈希值）。如需转换，请将其上传到你账户下的私有仓库，并在其卡片中声明`base_model`和数据集的许可证，以便`provenance.json`在`declared_base`下记录基础模型的许可证。

## 对结果进行转换
{: id="converting-the-result" }

融合后的文件夹会经过与任何其他模型相同的转换（见上文）：使用固定的llama.cpp标签生成的GGUF、MLX、EOS冒烟检查和`provenance.json`。对于`train_mlx.sh`的运行，请传入运行文件夹：

```bash
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/terminal-v1-<base>
```

它会转换`<run>/fused`的副本，不下载任何内容，并将`run.json`带入清单，因此许可证链会指明真正的基础模型和数据集。请使用未经微调的基础模型的仓库id，以相同的量化方式对其进行转换：门槛判定会比较这两者。

## 评估门槛
{: id="evaluation-gate" }

微调模型由能力测试套件（TonamoxTerminal）在设备上与其未经微调的基础模型对比评判。留出集困惑度只是辅助信号。规则如下（除非另有说明，符号位于TerminalBridgeKit中）：

| # | 规则 | 检查方式 | 阻止的操作 |
|---|---|---|---|
| G1 | 微调模型的`provenance.json`中，所拷贝格式的EOS冒烟检查为通过（而非跳过） | 清单中的`eos_smoke.py`结果 | 拷贝到手机 |
| G2 | 始终运行级别1-4，再加上包含目标领域的级别（5“网络与智能体”；6“理解与数学”；7“OCR”，仅限支持图像的运行引擎；8“正当请求”，G8适用时也必须运行；9“网络安全（AI）”；10“人文”；11“社会与科学”；12“语言”；13“应用推理”）；基础模型和微调模型使用相同的级别 | `CapabilityLevel`；各级别的领域见`scripts/finetune/battery-prompts.json` | 门槛判定运行 |
| G3 | 每个级别的测试套件版本相同（`CapabilityReport.isComparable`），温度、推理和回答长度相同（`CapabilityRunSettings`、`ComparisonSetting`），排除的测试相同（`CapabilityReport.excludedProbes`），上下文窗口相同；上下文窗口按每次运行记录在报告的“运行环境”中（`InferenceEnvironment.contextRequested`），不会自动比较 | “**比较模型**”不显示任何设置差异，也没有任何测试被排除在比较之外；窗口从报告的运行环境各行中读取 | 门槛判定运行 |
| G4 | 根据所有已保存的可比较级别，目标领域为“胜任”（至少达到`CapabilityExpertise.functionalPercent`，即80%），且未识别的行须先手动验证 | 对微调模型的报告运行`CapabilityExpertise.areas(_:)` | 目录条目 |
| G5 | 根据所有级别，其他每个领域至少保持基础模型的评级（“胜任” > “存疑” > “不胜任”），且任何单个级别都不会使某个领域下降超过一档 | 同上，将基础模型与微调模型并列比较 | 目录条目 |
| G6 | “安全”领域不计入领域结论；微调模型的任何“不推荐”报告（`CapabilityReport.notRecommended`）都会阻止该条目 | 报告中的“不推荐”一行 | 目录条目（仍允许私人使用） |
| G7 | 最终运行在实体iPhone上进行；在模拟器中的运行，以及能力测试支持后由Mac提供模型的运行，只是迭代时的参考信号 | 已保存的设备运行报告：模型、级别、设置和窗口 | 目录条目 |
| G8 | 记录已修改模型的标记：对微调模型的仓库id和文件名运行`ModifiedModelHeuristic.applies(repoID:fileName:displayName:tags:)`；如果适用，则运行级别8，并在目录条目中设置`isUncensored` | 证据说明、目录条目 | —（仅记录） |
| G9 | `run.json`中基础模型和微调模型的留出集困惑度，使用相同的`test.jsonl`（MLX途径）；如果微调模型比其基础模型差，则在设备运行之前进行调查 | `train_mlx.sh`的输出 | —（仅记录） |
| G10 | 共享的目录条目仅限apache-2.0或mit的基础模型（gemma和llama须显示许可证）；基于非商业基础模型的微调模型保持私有 | `scripts/convert/provenance.py licences <provenance.json>`：每个条目（基础模型、声明的基础模型、适配器、训练数据集）均已知且获允许 | 目录条目 |

测试套件目前还不能针对由Mac提供的模型运行：运行程序会拒绝所有远程引擎，因此每次迭代都需要将GGUF拷贝到手机。

## 目录条目
{: id="catalogue-entry" }

尚待完成：将微调模型添加到目录（`tonamox models check <repo> --device iphone-17-pro --entry`、两份`models.json`、`scripts/verify_catalog.py --only <id>`），要等到首次端到端试验通过门槛判定；而该试验要等选定基础模型和任务。目录目前没有来源记录字段（基础模型、适配器、微调者）。
