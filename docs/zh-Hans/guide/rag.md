---
layout: docs
title: 文档RAG
description: "使用TonamoxDocs在本地索引PDF、Word文档和图像，并用自然语言提问。"
lang: zh-Hans
source_rev: 30a61ba9b5a6aecdbfe5722d366e34dc0b05b5a2
source_hash: 896f3563cd6266d5
source_date: "2026-12-23"
search_exclude: true
---

# 文档RAG
{: .no_toc id="document-rag" }

`TonamoxDocs`提供完全本地的检索增强生成（Retrieval-Augmented Generation，RAG）流水线。文档（PDF、DOCX、图像）只需索引一次，即可用自然语言提问。无需API密钥，无需云端服务，也无需外部向量数据库。

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 检索流水线
{: id="retrieval-pipeline" }

```
query
  → embedding: TF-IDF (default, no download) or multilingual-e5-small (opt-in, Core ML)
    → FTS5 keyword pre-filter (top 20 candidates)
      → Accelerate cosine re-rank (top 5)
        → LLM with retrieved context
```

两阶段混合搜索：FTS5用于快速召回关键词，余弦相似度用于保证语义精度。所有向量都以BLOB的形式存储在一个SQLite数据库中。无论是TF-IDF还是e5，向量都只对至少与问题有一个共同单词的分块（chunk，最多20个）重新排序；只有当FTS5完全找不到关键词匹配时，才会仅按余弦相似度为每个分块评分。因此，跨语言检索取决于关键词的重合（请参阅[限制和开销](#limits-and-costs)）。如何选择向量，请参阅[嵌入提供程序](#embedding-providers)。

---

## 快速入门
{: id="quick-start" }

```swift
import TonamoxCore
import TonamoxDocs

// 1. Setup
let llm      = try await Tonamox.text(.qwen35_2b_slim_text)
let vlm      = try await Tonamox.vision(.qwen35_2b)  // optional: pass to enable image OCR
let embedder = AutoEmbeddingProvider()
let library  = DocumentLibrary.shared

await library.configure(embeddingProvider: embedder, llm: llm, visionLLM: vlm)
try await library.open()

// 2. Index documents
try await library.add(url: pdfURL) { progress in   // @discardableResult -> IndexedDocument
    print(progress)  // "Embedding Contract: 67%"
}
try await library.add(url: imageURL)  // needs the visionLLM passed to configure(); without one it throws DocumentError.unsupportedFormat

// TF-IDF only: updates the in-memory IDF weights used for later queries and new chunks.
// Stored vectors keep theirs (reembedAll() re-applies them), and each call counts the whole
// corpus again, so repeated calls skew the weights.
await library.refreshCorpus()

// 3. Ask
let answer = try await library.ask("What is the total contract value?")
print(answer.text)
for source in answer.sources {
    print("[\(source.documentTitle) p.\(source.pageNumber)] \(source.excerpt)")
}

// Or retrieve the same passages without generating an answer (the LLM is never called or loaded)
let passages = try await library.search("total contract value", topK: 3)
```

{: .note }
> 重新添加文件时，无论是在本次启动还是之后的任何一次启动中，都会返回其现有条目。文档的ID是根据文件位置（位于主目录（home directory）内时，为相对于主目录的位置）生成的第5版UUID，因此同一路径的`./`、`..`和符号链接写法都会对应到它。由较早版本索引的条目，其ID在每次启动时都会改变，因此改按`url`匹配；`open()`会移除这些版本为同一文件留下的重复条目，保留其中有分块的最新条目。`open()`还会替换这些版本安装的全文触发器，它们的删除操作从未到达FTS5索引（关键词匹配可能会指向已移除的分块），并根据已存储的分块将该索引重建一次。如果条目缺少分块（较早版本在索引时中断），则会删除该条目，并重新索引文件。移动或重命名后的文件视为新文档。

---

## 嵌入提供程序
{: id="embedding-providers" }

| 提供程序 | 向量 | 所需条件 | 擅长 |
|---|---|---|---|
| `AutoEmbeddingProvider()`：**默认** | TF-IDF，4096维哈希稀疏向量 | 无 | 精确的单词；无需下载，在任何环境下都能使用 |
| `AutoEmbeddingProvider(embeddingModelAt:)`：**需主动启用** | multilingual-e5-small，384维稠密向量 | 约225 MB的模型包 | 跨不同措辞和语言的含义（≈100种语言，包括西班牙语和英语） |
| `CoreMLEmbeddingProvider(bundleAt:)` | 同一模型，没有后备方案 | 模型包 | 希望得到错误，而不是改用TF-IDF时 |
| 你自己的`EmbeddingProvider` | 任意 | — | 远程API、其他模型 |

### multilingual-e5-small（需主动启用）
{: id="multilingual-e5-small-opt-in" }

```swift
import Foundation
import TonamoxCore
import TonamoxDocs

let bundleURL = AutoEmbeddingProvider.defaultModelBundleURL   // or wherever you installed it
let embedder = AutoEmbeddingProvider(embeddingModelAt: bundleURL)
if let problem = embedder.denseModelProblem {
    print("Using TF-IDF: \(problem)")   // bundle missing or invalid
}
try await embedder.warmUp()            // compile + load before you report "ready"
print(await embedder.backendName())     // "multilingual-e5-small (Core ML, on-device)"

let library = DocumentLibrary.shared
await library.configure(embeddingProvider: embedder, llm: llm)
try await library.open()
```

`AutoEmbeddingProvider(embeddingModelAt:)`会检查磁盘上的模型包（清单、模型文件、分词器文件），但不加载任何内容；如果模型包无法使用，则改用TF-IDF，`denseModelProblem`会说明原因。`AutoEmbeddingProvider()`保持不变，绝不使用模型。

e5是非对称的：`DocumentLibrary`使用`embedDocuments`嵌入分块（前缀为`passage: `），使用`embedQuery`嵌入问题（前缀为`query: `），这正是该模型训练时采用的方式。

请先调用`warmUp()`，再告知用户文档库已就绪。它会编译模型、加载模型，并将每种序列长度运行一次。**首次加载会为神经网络引擎（Neural Engine）编译模型，在M1 Pro上用时约35秒**；从编译缓存再次加载并运行所有长度，用时约0.17秒。如果`warmUp()`抛出错误，则表示该模型无法在此运行：请改用`AutoEmbeddingProvider()`，`DocsTab`就是这样做的。

### 限制和开销
{: id="limits-and-costs" }

- **每个分块512个token**，包括`<s>`和`</s>`。较长的文本会保留其前510个token和结尾的`</s>`；其余部分不会嵌入。`DocumentLibrary`的默认分块（约2,000个字符）对于西班牙语散文实测约为380个token，但2,000个字符的中文达到1,181个token，数字和日期为937个，Swift代码为891个：这类分块会丢失大约一半的文本。`add`会报告截断情况：`"'Contract' indexed ✓ (87 chunks, 3 cut at the model's token limit)"`。对于密集的文本，请调低`DocumentLibrary(chunkTargetTokens:)`（例如200）。
- **速度**（M1 Pro，神经网络引擎，发布版本，每次调用一段文本，包括分词）：26个token时约2.4毫秒，114个时约4毫秒，246个时约8毫秒，512个时约20毫秒；其中分词占20–45%。一个380个token的分块用时不到20毫秒，因此索引1,000个分块约需20秒。
- **内存**：加载分词器（词汇表有250,000个条目，用时0.6秒）使进程的内存占用增加了约95 MB；fp16权重以文件作为后备存储（file-backed），仅增加约5 MB，而不是磁盘上的225 MB。编译后的模型缓存在`Caches/AuraLocal/CompiledModels`下（另需225 MB）；如果系统将其清除，下次加载时会重新编译。
- 默认在`.cpuAndNeuralEngine`上运行。实测`.all`更慢：Core ML会将嵌入查找移到GPU上，而在GPU上它还会与LLM争用资源。
- 仅在macOS上测量过。尚未在iPhone、iPad或Vision Pro上运行过。
- 检索仍是混合式的：e5对FTS5的关键词候选结果重新排序，只有在完全没有关键词匹配时，才会为每个分块评分。因此，跨语言匹配并不可靠：对一份西班牙语文档和一份英语文档提问“¿Cuántas proteínas debe comer una mujer al día?”时，一个常用词匹配到了某个西班牙语分块，而英语文档中关于蛋白质的段落从未参与评分，尽管仅按余弦相似度搜索时它排在第一位（0.865）。
- 分词以Swift运行（swift-transformers），在西班牙语和英语文本上与Python分词器的结果一致。对于某些罕见字符（孤立的组合标记、全角形式、连字），它只是近似实现Python的规范化程序，因此这些字符的分词结果可能略有不同。

### 模型包
{: id="the-model-bundle" }

模型包是一个文件夹。其名称会成为工具的`id`（`coreml.text-embedding.<folder name>`），但索引的标识来自清单（`model_id@revision`）：

```
multilingual-e5-small/
  embedding-model.json            manifest
  MultilingualE5Small.mlpackage   the encoder (or a compiled .mlmodelc)
  tokenizer.json                  Hugging Face tokenizer
  tokenizer_config.json
  special_tokens_map.json
```

`embedding-model.json`（schema为`tonamox.text-embedding/1`；未知的键会被忽略）：

| 键 | e5的值 | 含义 |
|---|---|---|
| `schema` | `"tonamox.text-embedding/1"` | 格式版本 |
| `model_id`、`revision` | `"intfloat/multilingual-e5-small"`、`"614241f6…"` | 两者共同构成提供程序的`identifier` |
| `model_file` | `"MultilingualE5Small.mlpackage"` | 模型包内的文件名 |
| `input_name`、`output_name` | `"input_ids"`、`"last_hidden_state"` | Core ML的特征名称 |
| `buckets` | `[64, 128, 256, 512]` | 模型接受的序列长度，按升序排列 |
| `pad_token_id` | `1` | 用于右侧填充的id；填充的位置不计入均值 |
| `pooling`、`normalize` | `"mean"`、`true` | 对非填充token取均值，然后进行L2归一化 |
| `dimensions` | `384` | 向量长度 |
| `query_prefix`、`passage_prefix` | `"query: "`、`"passage: "` | 按角色添加在开头 |
| `max_tokens` | `512` | 最长输入，包括`<s>`/`</s>` |
| `license` | `"MIT"` | 模型的许可证 |

如果清单、模型文件或分词器文件缺失或无效，提供程序将无法使用，并给出指明该文件的原因，例如`Invalid embedding-model.json: missing “pad_token_id”.`

使用转换脚本**构建模型包**（macOS，[uv](https://docs.astral.sh/uv/)）：

```sh
uv run scripts/embeddings/convert_e5_coreml.py --out /path/to/multilingual-e5-small
```

它会下载固定的模型修订版本，针对神经网络引擎进行转换；除非Core ML的结果与sentence-transformers一致（在`CPU_ONLY`和`CPU_AND_NE`上余弦相似度≥ 0.999），否则拒绝写入模型包；还会清理其下载的内容。详情：[`scripts/embeddings/README.md`](https://github.com/iOSDevC/Tonamox/blob/development/scripts/embeddings/README.md)。

**安装模型包**：将该文件夹拷贝到`AutoEmbeddingProvider.defaultModelBundleURL`（`Application Support/AuraLocal/embeddings/multilingual-e5-small`；如果`TonamoxSharedStorage.configure(appGroup:)`已应用App Group，则位于该群组的容器中），或在`DocsTab`中使用“**Import embedding model…**”。

### 不通过TonamoxDocs使用该模型
{: id="using-the-model-without-tonamoxdocs" }

`CoreMLTextEmbeddingTool`（位于`TonamoxCore`中，与其他[设备端机器学习工具]({{ '/guide/ml-tools' | relative_url }})一同列出）是底层的工具，可用于语义搜索、去重或聚类：

```swift
import Foundation
import TonamoxCore

let e5 = CoreMLTextEmbeddingTool(bundleAt: bundleURL)   // id "coreml.text-embedding.multilingual-e5-small"
guard await e5.availability().isAvailable else { return }
try await e5.warmUp()

let question = try await e5.embed("¿Cuánta proteína necesita una mujer al día?", role: .query)
let passages = try await e5.embed(["Las mujeres adultas necesitan unos 46 g de proteína al día.",
                                    "El contrato vence el 3 de marzo."], role: .passage)
let scores = passages.map { passage in zip(question.vector, passage.vector).reduce(0) { $0 + $1.0 * $1.1 } }
print(scores, passages.map(\.isTruncated))   // vectors are unit length: dot product = cosine
```

### 切换提供程序会重新嵌入索引
{: id="switching-providers-re-embeds-the-index" }

向量存储会记录其向量由哪个提供程序生成（`identifier` + `dimensions`，保存在`metadata`表中；对于已有的数据库，会在打开时添加该表）。在`add`、`ask`或`search`之前，`DocumentLibrary`会将它与所配置的提供程序进行比较：

- 提供程序相同 → 无需执行任何操作；
- 提供程序不同 → 根据已存储的文本重新嵌入每个已存储的分块，每批50个；不会再次解析文档；
- 数据库早于此记录机制 → 只有当所配置的提供程序是TF-IDF（当时唯一的内置提供程序），且向量长度一致时，才会原样采用，因此TF-IDF索引可继续与`AutoEmbeddingProvider()`配合使用；如果是任何其他提供程序，则会重新嵌入一次，因为无法分辨宽度相同的不同模型。

中断的重新嵌入会在下次使用时重做。如果在`add`或`ask`进行嵌入时，`configure`切换了提供程序，则该调用会使用新的提供程序重新嵌入，而不会混用不同的向量空间。`ask`会静默地重新嵌入，因此如需显示进度，请提前进行：

```swift
if try await library.indexNeedsReembedding() {
    try await library.reembedAll { message in
        print(message)   // "Re-embedding 50/400 chunks: 12%"
    }
}
```

自定义提供程序会获得`embedQuery` / `embedDocuments`（默认为`embed` / `embedBatch`）和一个`identifier`（默认为带模块限定的类型名称加上`dimensions`，即使是`private`类型，在多次启动之间也保持不变）。请为你的提供程序指定明确的`identifier`，例如`model@revision`，并在其向量发生变化时（其他模型、其他版本）更改它。

共享同一个文档库的两个界面不应都调用`configure`：第二次调用会在第一个界面使用期间切换向量空间。`configureIfNeeded(embeddingProvider:llm:visionLLM:)`会保留已设置的提供程序。

---

## 文档库的存储位置
{: id="where-the-library-is-stored" }

`DocumentLibrary.shared`与任何`DocumentLibrary(directory: nil)`一样，将其索引保存在`<Application Support>/Tonamox/docs/vectors.sqlite`。`DocumentLibrary(directory:)`可指定其他文件夹。

### 在App之间共享文档库
{: id="sharing-the-library-between-apps" }

使用`TonamoxSharedStorage.configure(appGroup:)`时（请参阅[在App之间共享储存空间]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)），默认索引和e5模型包在iOS上位于App Group的容器中，在具备该群组权限（entitlement）的沙盒化Mac App中也是如此。这时，该群组的每个App都会搜索同一个文档库。在没有App Sandbox的Mac上，它们保留在`~/Library/Application Support`中，该位置本来就由该用户的所有App共用。

- **现有索引是拷贝，而不是移动**。在进程中首次打开共享索引之前，会以只读方式为App的私有索引创建快照。会检查两个私有索引：`Tonamox/docs/vectors.sqlite`，以及`AuraLocal/docs/vectors.sqlite`，后者是更名为Tonamox之前的默认位置，除此之外没有任何部分会读取它。如果群组还没有索引，则第一个快照会成为群组的索引。否则，会使用`INSERT OR IGNORE`添加私有文档及其分块。如果共享索引中已有某个文档，则保留共享的分块。之后，私有文件旁边的`vectors.sqlite.merged-into-group`标记会阻止以后再次合并。私有文件绝不会更改。
- **只合并匹配的向量**。对于带有分块的私有索引，只有当它与共享索引使用相同的嵌入模型构建（`identifier`和`dimensions`），或者共享索引没有分块时，才会合并；在后一种情况下，共享索引会采用私有索引的标识。否则，私有索引保持私有。日志会说明这一点，并且下次启动时会再次检查。例如，在一个App中用TF-IDF构建的索引，不会合并到由另一个App构建的e5索引中。
- **e5模型包**（`AuraLocal/embeddings/multilingual-e5-small`）会整体移入群组，除非群组已有模型包。群组已有模型包时，如果私有模型包的文件和大小与其相同，则会移除私有模型包；如果不同，则会保留私有模型包，但不读取。编译后的模型按App缓存（`Caches/AuraLocal/CompiledModels`），因此每个App都会为自己将`.mlpackage`模型包编译一次。
- **更改信号**。`add`（新文档）、`removeDocument`和重新嵌入会发布带有`.documents`的`TonamoxSharedStorage.didChangeNotification`。`DocsTab`收到后会重新加载其列表，并在“**Import embedding model…**”之后发布`.models`。
- **在后台**（iOS和iPadOS）。App进入后台时，共享索引会关闭其空闲连接。在App返回之前，每次调用都会打开数据库，在自己的后台任务中运行，然后关闭数据库。文档库还会清除上次匹配的嵌入标识的记录，因为在此期间，其他App可能已重新嵌入索引。它会在下次`add`或`ask`时再次检查。

限制：两个App都在前台时，其中一个App在进入过后台之前，不会察觉另一个App的重新嵌入。文档的`url`是索引时所用的文件，其他App可能无法打开它；回答依据的是已存储的分块。如果不调用`configure`，由较早构建版本留在`AuraLocal/docs`中的索引仍不会被读取。

---

## 支持的格式
{: id="supported-formats" }

| 格式 | 解析方式 |
|--------|----------------|
| PDF | 使用PDFKit逐页提取文本 |
| DOCX | ZIP + XML（无外部库） |
| TXT、MD、Markdown、RTF | 纯文本（RTF按原始文本读取，包括标记） |
| 源代码和配置文件（Swift、Obj-C、C/C++、Rust、Go、Python、Ruby、JS/TS、shell、PHP、Lua、Java、Kotlin、Gradle、C#、JSON、YAML、TOML、XML、plist、SQL、HTML、CSS/SCSS） | 纯文本；标题保留扩展名 |
| PNG、JPG、JPEG、HEIC、TIFF、BMP | 通过传给`configure()`的`visionLLM:`进行OCR；没有传入时，`add(url:)`会抛出`DocumentError.unsupportedFormat` |

---

## 文档聊天
{: id="document-chat" }

```swift
import TonamoxDocs

let chat = DocumentChat(library: library, llm: llm)

let r1 = try await chat.send("What is the payment schedule?")   // send(_:topK:) -> DocumentAnswer
let r2 = try await chat.send("What are the late payment penalties?")
// r2 is answered from the documents alone: each send retrieves independently; earlier turns
// are saved to ConversationStore but not given to the model

for msg in chat.messages {
    print("[\(msg.role)] \(msg.text)")
    msg.sources.forEach { print("  Source: \($0.documentTitle)") }
}
```

{: .note }
> `DocumentChat`会保留对话记录（`messages`），但独立回答每个问题，因此请将后续问题写成完整的问题（写“What are the late payment penalties?”，而不是“And the penalties?”）。

---

## 高级选项
{: id="advanced-options" }

```swift
// Custom chunking
let library = DocumentLibrary(
    chunkTargetTokens: 512,       // tokens per chunk
    chunkOverlapFraction: 0.10    // 10% overlap between chunks
)

// Ask with more context
let answer = try await library.ask(
    "Summarize the indemnification clause",
    topK: 8,
    maxContextTokens: 4096,
    systemPrompt: "You are a legal assistant. Cite specific clauses."
)

// Manage documents
let docs = try await library.allDocuments()
try await library.removeDocument(id: doc.id)
```

---

## 开箱即用的标签页
{: id="drop-in-tab" }

```swift
import TonamoxDocs

TabView {
    DocsTab()
        .tabItem { Label("Docs", systemImage: "doc.text.magnifyingglass") }
}
```

<img src="{{ '/media/screenshots/library-start.png' | relative_url }}" alt="TonamoxLibrary的Documents界面，列出需要下载的两个模型，分别用于回答问题和读取图像中的文本；一条提示说明MLX模型无法在模拟器中运行" width="280">

TonamoxLibrary中的`DocsTab`，其模型尚未下载。在模拟器中，它会在“**Download**”的位置显示一条提示。

`DocsTab`包括：
- 当其文本模型或OCR模型不在此设备上时显示的下载占位界面：模型的用途和大小、可用空间，以及“**Download**”（带进度）、“**Cancel download**”和“**Retry download**”。在用户轻点之前，不会下载任何内容；`DocsTab(autoDownload: true)`则会在首次显示时下载
- 可选择多个文件的选择器
- 每个文档的索引进度，以百分比显示
- 轻扫删除
- 完整的聊天面板，带有可展开的来源引用
- 如果模型包已安装在`AutoEmbeddingProvider.defaultModelBundleURL`（`Application Support/AuraLocal/embeddings/multilingual-e5-small`），则使用multilingual-e5-small（在标签页报告就绪之前预热），否则使用TF-IDF；列表下方会显示所用的后端
- “**Import embedding model…**”（工具栏）：选择一个模型包文件夹，它会被拷贝到相应位置，索引会重新嵌入，并显示进度

---

## 进度阶段
{: id="progress-stages" }

| 阶段 | 消息示例 | 进度 |
|-------|----------------|---------|
| 解析 | `"Parsing Contract.pdf…"` | 5% |
| 分块 | `"Chunking Contract…"` | 15% |
| 重新嵌入（仅在提供程序更改之后） | `"Re-embedding 50/400 chunks: 12%"` | 分块之后、嵌入之前（`DocsTab`会在添加任何文件之前进行） |
| 嵌入 | `"Embedding Contract: 67%"` | 15–100% |
| 完成 | `"'Contract' indexed ✓ (87 chunks)"`；如果e5截断了分块，则再加上`", 3 cut at the model's token limit"` | 100% |
