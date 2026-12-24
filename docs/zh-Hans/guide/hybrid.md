---
layout: docs
title: 混合推理
description: "本地优先的推理，可选择在经同意后转交给更大的本地或云端模型（llama-server/Ollama/Magnitude、Anthropic、OpenAI或Gemini），并提供节省token的压缩和费用核算。"
lang: zh-Hans
source_rev: c1c12496ad3f778e3518264871a4abf9bd756bce
source_hash: e27f125214aef797
source_date: "2026-12-23"
search_exclude: true
---

# 混合推理（本地 + 远程）
{: .no_toc id="hybrid-inference-local--remote" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 概述
{: id="overview" }

Tonamox**以设备端为先**。混合推理增加了一条*可选*且**须经同意**的途径，可将请求转交（escalation）给更强大的模型，即本地网络上你自己的`llama-server`/Ollama主机，或云端提供商（Anthropic、OpenAI、Gemini），且仅在本地模型不够用时才转交。

{: .note }
> 通过`routeAndEscalate`进行的转交**默认关闭**（`EscalationPolicy.off`）：在你设置策略之前，任何内容都不会离开设备；向云端发送之前，会先经过你的`ConsentGate`。`escalate(to:)`是底层调用。它既不检查策略，也不检查是否已获同意，而是立即发送，因此请自行把关。`Tonamox.stream()`驱动的是**本地**后端；转交则通过`HybridEscalator`和一个内部的远程`InferenceBackend`运行，后者采用*相同的流式输出约定*，因此这条流水线是*混合*的，而不是云端的。

通过USB连接线连接到Mac的iPhone，也可以充当处理完整请求的工作节点（worker）；Mac示例App中为此提供的分步助理，请参阅[分布式推理]({{ '/guide/distributed' | relative_url }}#iphone-workers-the-mac-assistant-example-app)。

设计目标是**减少发送到远程模型的token**：默认留在本地；确实需要转交时，压缩上下文，可选择对明显的机密信息进行脱敏，并缓存重复的请求。

## 节省token：核心要点
{: id="token-savings--the-headline" }

| 技术 | 效果 |
|---|---|
| 本地优先的路由 | 大多数轮次从不离开设备：**$0**，不发送任何token |
| 选择性上下文压缩 | 按远程模型的预算裁剪上下文：**token更少，效果取决于输入**（没有固定比例；本来就放得下的上下文会原样传递） |
| 回答缓存 | 重复的请求（提供商、模型、消息和`maxTokens`均相同）直接从内存返回：**$0** |
| PII脱敏 | 在发送内容（payload）发出之前移除明显的机密信息：在`routeAndEscalate`中依据`EscalationPolicy.piiRedaction`进行（默认针对云端目标），在`escalate(to:)`中仅当使用`redactPII: true`时进行 |
| 费用账本 | 按每次转交核算token和美元金额；未定价的模型计为未知，而不是$0 |

每次转交都会返回制作一份收据所需的信息：`HybridEscalator.Result`包含`providerName`、`usage`（输入/输出token）、`compression`（`originalTokens`、`compressedTokens`、`factor`）、`redactedPIICount`和`fromCache`。库本身不打印任何内容；示例App的Hybrid标签页会将它们格式化为“*via llama-server (local) · &lt;model&gt; · 800 in / 240 out · compressed 6000→1500 (4.0×)*”。

## 检测本地提供商
{: id="detect-local-providers" }

发现**本机**上正在运行的Ollama（`http://localhost:11434`）、llama.cpp的`llama-server`（`http://127.0.0.1:8080/v1`）或Magnitude（`http://127.0.0.1:10100/inference/v1`），以及它们各自提供的模型。探测使用`URLSession`调用，无需额外的依赖项，并发运行，超时为2秒，并且从不抛出错误（服务器未运行属于正常结果）。llama-server和Magnitude通过`GET {base}/models`读取；上下文长度来自llama-server的`meta.n_ctx_train`或Magnitude的`context_length`，两者都不报告版本。

```swift
import TonamoxCore

let providers = await LocalProviderDetector.detectAll()
for p in providers where p.isAvailable {
    print(p.kind, p.baseURL, p.models.map(\.name))
}
```

没有任何部分会扫描网络：`detectAll()`、`HybridEscalator.bestLocalTarget()`以及不带`targets:`的`routeAndEscalate`只能找到同一台机器上的服务器，而在iPhone上，这些地址就是手机本身。对于另一台机器上的服务器，请探测其地址，或使用`AskTargetResolver.resolve`构建其目标，并将其传入`routeAndEscalate(targets:)`：

```swift
let mac = LocalProviderEndpoint(kind: .llamaServer, baseURL: URL(string: "http://192.168.1.20:8080/v1")!)
let statuses = await LocalProviderDetector.detectAll(endpoints: [mac])

let target = try AskTargetResolver.resolve(
    .local, model: "qwen3-32b", baseURL: "http://192.168.1.20:8080/v1",
    environment: ProcessInfo.processInfo.environment,
    readKey: KeychainStore.read(for:),
    localProviders: [])                           // ignored when baseURL is set
let result = try await HybridEscalator().routeAndEscalate(
    policy: EscalationPolicy(mode: .autoWithConsentMemory),   // a LAN target escalates without asking
    context: longContext, question: "What's the safest fix?",
    localAnswer: draftFromLocalModel,
    targets: [target])
```

另一台机器上的Magnitude只有在打开其Network access之后才会响应，并且需要以`Authorization: Bearer`的形式提供其密钥；探测不会发送密钥，因此请直接构建该目标：

```swift
let magnitude = OpenAICompatibleProvider(
    id: "lan.magnitude", displayName: "Magnitude (Mac Studio)",
    baseURL: URL(string: "http://192.168.1.30:10100/inference/v1")!,
    apiKey: magnitudeKey)
let target = RemoteTarget(provider: magnitude, modelID: "qwen3.5:4b", origin: .localNetwork(.magnitude))
```

{: .note }
> Magnitude是一款独立的桌面App，不属于Tonamox。它的更新检查会发送硬件信息，而`magnitude server setup`会安装一个自动更新的后台服务。Tonamox只与你运行的服务器通信。

Ollama还会列出由它转发到`ollama.com`的**云端模型**（`deepseek-v4-pro:cloud`、`gpt-oss:120b-cloud`）。这些模型带有`remoteHost`，且`runsLocally == false`。`bestLocalTarget()`以及不带`baseURL`的`AskTargetResolver.resolve`会跳过它们，因此所选目标绝不会将提示词转发到Ollama的云端。`baseURL`只按其主机分类：如果用`model:`指定`:cloud`模型，并由本地URL提供该模型，它仍计为`.localNetwork`。

{: .note }
> 在iOS上，连接到你网络中另一台机器上的模型服务器，需要用户授予“本地网络”权限。请将`NSLocalNetworkUsageDescription`添加到App的Info.plist中，并说明原因。示例App使用的是“Connects to a model server on your local network, such as Ollama or llama-server on your Mac.”

## 转交请求
{: id="escalate-a-request" }

`HybridEscalator`按远程模型的预算压缩上下文，检查回答缓存，流式输出回答，并记录费用。`routeAndEscalate`（因此也包括`AgentCrew`）依据`EscalationPolicy.piiRedaction`对明显的机密信息/PII进行脱敏：默认针对云端目标（`.cloudOnly`），使用`.allTargets`时针对所有目标，使用`.never`时不针对任何目标。`escalate(to:)`仅在使用`redactPII: true`时脱敏。

```swift
import TonamoxCore

let escalator = HybridEscalator()

// Route by policy: stays local, or escalates / asks consent per the router's rules.
let result = try await escalator.routeAndEscalate(
    policy: EscalationPolicy(mode: .askEachTime, allowCloud: true),
    context: longContext,
    question: "What's the safest fix?",
    localAnswer: draftFromLocalModel,   // enables the low-confidence trigger
    consent: myConsentGate              // presents the payload + projected cost
) { partial in
    // cumulative tokens — same contract as Tonamox.stream()
}

if let result {
    print(result.answer)
    print(result.usage as Any, result.compression.factor, result.fromCache)
} // nil → the router kept it local; a declined offer (by default, any over the cap) throws TonamoxError.escalationDeclined
```

路由器（`EscalationRouter`）是一个纯决策函数（规则R1–R7）：除非出现大小溢出，或本地回答的可信度较低，否则会留在本地（敏感领域只会提高后者的标准）。

- 没有`localAnswer`时，只有大小溢出能够触发：估算的提示词超过`localContextWindow`（默认为8192）的90%。
- 提供了本地回答时，不检查大小。符合以下任一情况时，回答会视为低可信度：少于40个字符；包含表示拒绝的短语（英语的如“I can't”或“as an AI”；西班牙语的如“no sé”、“no puedo”或“como modelo de lenguaje”，不带重音符号的“no se”不算）；或者对于`.security` / `.medicine`领域，少于120个字符。
- 云端目标始终会先作为转交提议（offer）提交给你的`ConsentGate`，绝不会悄悄转交；只有`.autoWithConsentMemory`下的本地网络目标会不经询问直接转交。
- `costCapUSDPerSession`会与以下两项之和进行比较：会话已花费的金额（`CostLedger.sessionCostUSD`），以及当前请求的预计费用，即所发送内容（系统提示词加上经过压缩和脱敏的用户消息）的估算token数和`maxTokens`，按账本中的价格计算。大小溢出仍以未压缩的提示词为准。超出上限时，路由器会以`.costCapped`为原因发出转交提议，默认的`ConsentGate.requestConsent(target:preview:offer:)`会拒绝它，而`routeAndEscalate`会抛出`TonamoxError.escalationDeclined`，不发送任何内容。如需显示预算并让用户可以超出上限，请实现该方法。预计费用为$0时（例如任何本地网络目标），绝不会触发上限。
- 如果云端目标在账本中没有价格，路由器会以`.costUnknown`为原因发出转交提议，且该提议的`projectedCostUSD`为`nil`。如果会话中存在未定价的调用（`unpricedRecordCount > 0`），未超出上限的已定价请求也会得到相同的原因，因为此时会话已花费的金额是未知的。
- 只尝试第一个候选目标：如果本机上有正在运行的llama-server、Ollama或Magnitude，则为其中之一；否则为找到的第一个云端密钥（依次为Anthropic、OpenAI、Gemini）；或者为你传入的`targets:`中的第一个。它产生的错误（例如HTTP 429）会抛给调用方，不会接着尝试下一个目标。

### 同意时看到的正是发送的内容
{: id="consent-sees-the-exact-payload" }

`routeAndEscalate`只构建一次请求：它依据`policy.piiRedaction`进行脱敏，将上下文压缩到目标的上下文窗口乘以`policy.keepRatio`再减去`maxTokens`的大小（至少256个token），并将该`EscalationPayload`作为`offer.payload`传给你的同意确认，同时附上据此计价的`offer.projectedCostUSD`（`payload.estimatedInputTokens`加上`maxTokens`）。批准后，发送的正是其中的消息和`maxTokens`，不会再次压缩；如果在App本次运行期间，同一提供商和模型已回答过完全相同的内容，则回答来自`ResponseCache`，不会发送任何内容。如需在你自己的流程中请求同意，请分两步完成同样的操作：

```swift
let escalator = HybridEscalator()
let payload = escalator.preparePayload(
    for: target, systemPrompt: system, context: longContext, question: prompt,
    keepRatio: policy.keepRatio, redactPII: policy.redactsPII(for: target))
// Show payload.messages and payload.redactedPIICount; on approval:
let result = try await escalator.escalate(payload, to: target)
```

`escalate(to:context:question:…)`相当于先以固定为0.5的`keepRatio`调用`preparePayload`，再调用`escalate(_:to:)`；它不检查策略、同意或费用上限。

### 用户主动要求的发送
{: id="a-send-the-user-asked-for" }

`routeAndEscalate`会自行选择目标，并且除非某个触发条件成立，否则会留在本地，因此不适合“Ask a bigger model”这样的按钮，也不适合用户自己选择的运行引擎。对于这些情况，请使用`EscalationRouter.decideUserRequested`作出决定，并按你将发送的内容计价：

```swift
let ledger = CostLedger.shared
let payload = HybridEscalator(ledger: ledger).preparePayload(
    for: target, systemPrompt: system, context: "", question: prompt,
    keepRatio: policy.keepRatio, redactPII: policy.redactsPII(for: target))
let decision = EscalationRouter.decideUserRequested(RoutingInput(
    policy: policy, hasCandidateTarget: true, candidateIsCloud: !target.isLocalNetwork,
    online: NetworkMonitor.shared.isOnline,
    projectedCostUSD: ledger.projectedCost(
        target: target, inputTokens: payload.estimatedInputTokens, maxOutput: payload.maxTokens),
    sessionSpentUSD: ledger.sessionCostUSD, unpricedRecordCount: ledger.unpricedRecordCount))
// .refuse(_): send nothing. .ask(reason:): show the payload and ask. .send: escalate(payload, to: target).
```

依次判断：模式为“关闭”时拒绝；云端目标如果没有`allowCloud`（你自行选择的目标从未经过`candidateTargets`筛选）或没有网络，则拒绝；已定价的请求如果会超出`costCapUSDPerSession`，则拒绝（恰好等于上限是允许的；$0的本地网络请求从不受上限限制）；云端目标如果未定价，或所在会话中有未定价的记录，则以`.costUnknown`为原因进行询问；其他情况下，“每次询问”会询问，而“本地网络自动发送，云端先询问”对云端会询问，对本地网络则直接发送。示例App将这一过程、同意面板和发送封装在`RemoteEscalation`中（`Sources/TonamoxExample/CommonUI`）。

## 云端目标（BYOK）
{: id="cloud-targets-byok" }

`HybridEscalator.cloudTargets(allowCloud:)`使用钥匙串中的密钥构建云端目标：`cloud.anthropic`（`AnthropicProvider`，默认模型为`RemoteTarget.defaultAnthropicModel`，即`claude-sonnet-5-5`）、`cloud.openai`（OpenAI，`RemoteTarget.defaultOpenAIModel`，即`gpt-4o`）和`cloud.gemini`（`RemoteTarget.gemini(apiKey:model:)`，`RemoteTarget.defaultGeminiModel`，即`gemini-3.5-flash-lite`；如需使用其他模型，请传入`geminiModel:`），按此顺序排列，且每个目标仅在已保存其密钥时才会构建。密钥保存在钥匙串中，绝不会保存在源代码、文件或日志中。每个密钥只需保存一次（例如在设置界面中）：`try KeychainStore.save(key, for: "cloud.openai")`。适用于iOS、macOS和visionOS。

**Gemini**通过Google的OpenAI兼容端点（`https://generativelanguage.googleapis.com/v1beta/openai/`，仍为beta版）访问，密钥作为Bearer令牌发送。它不发送`temperature`（Google已于2026-07-21将其弃用），其上下文长度保持为未知（此时压缩器按8192个token计算预算），并且没有内置价格，因此路由器会以`.costUnknown`为原因发出转交提议。其`retentionNote`说明了免费层级的条款：Google可能会使用提示词和回答来改进其产品，人工审核员可能会阅读它们；在欧洲经济区（EEA）、英国或瑞士提供的App只能使用付费密钥。如果Gemini在流式输出的每个数据块中都报告用量，则以最后一份完整的报告为准，绝不累加。流中的错误事件（`data: {"error":{"code","message"}}`，Gemini会在遇到配额和速率限制时发送）会使调用以`TonamoxError.remoteFailed`失败，因此不完整的回答绝不会被缓存。GitHub Copilot不是提供商：它没有官方的OpenAI兼容聊天API（其SDK只运行智能体会话）。

**在你的App之间共享密钥**。在iOS（以及visionOS）上，`TonamoxSharedStorage.configure(appGroup:)`应用App Group之后（请参阅[在App之间共享储存空间]({{ '/guide/models' | relative_url }}#sharing-storage-between-apps-app-group)），`KeychainStore`会在该群组的钥匙串访问群组中工作，因此群组中的每个App读取的都是相同的云端密钥和Hugging Face令牌：

- `save`写入群组。
- 调用`configure`时，App的现有项目（服务为`dev.auralocal.remote`）会一次性拷贝到群组中，私有副本则保留，供较旧的构建版本使用。如果设备已锁定，拷贝会等待；在iOS上，App返回前台时会重试。拷贝完成后不会再次运行（由`UserDefaults.standard`中的一个标志记录），因此其他App已删除的密钥不会被重新拷贝回来。
- 该拷贝完成后，`read`和`hasKey`只在群组中查找；在此之前，它们会退而查找App拥有的任何访问群组。因此，在一个App中清除的密钥，在所有App中都会消失，即使另一个App的私有副本仍然存在。
- `delete`会移除App能够访问的所有副本，即群组中的副本及其自己的私有副本，但不包括其他App的私有副本。
- `hasKey`只读取项目的属性，绝不读取其机密内容。

在macOS上没有任何变化。项目保留在登录钥匙串中，而登录钥匙串没有访问群组，因此当其他App或`tonamox` CLI读取由某个App创建的项目时，macOS可能会请求许可。

{: .note }
> GitHub已于2026-07-30停用GitHub Models。`OpenAICompatibleProvider.gitHubModels(apiKey:)`以及接受`gitHubModelsModel:`的`cloudTargets`重载均为`unavailable`（会产生编译错误，并指出替代项），`cloudTargets`也不再读取`cloud.github-models`钥匙串账户。已保存在那里的密钥会一直保留，直到你用`KeychainStore.delete(for: "cloud.github-models")`将其删除（示例App的Hybrid设置提供了一个按钮）。

## 选择一个目标（`AskTargetResolver`）
{: id="pick-one-target-asktargetresolver" }

对于一次性提问，`AskTargetResolver.resolve`会将所选的提供商转换为单个`RemoteTarget`。`tonamox ask`使用的就是它。它是一个纯函数：环境变量、钥匙串读取函数和检测到的本地提供商都由你传入，因此它自身不进行任何I/O。

```swift
import TonamoxCore

let target = try AskTargetResolver.resolve(
    .auto,                                        // .auto / .local / .openAI / .anthropic / .gemini
    environment: ProcessInfo.processInfo.environment,
    readKey: KeychainStore.read(for:),            // read only for .openAI / .anthropic / .gemini
    localProviders: await LocalProviderDetector.detectAll())
let result = try await HybridEscalator().escalate(
    to: target, context: "", question: prompt, redactPII: !target.isLocalNetwork)
```

不带`baseURL:`时，`.auto`和`.local`会返回你的llama-server，没有则返回Ollama，再没有则返回Magnitude，绝不会返回云端目标；如果它们都没有运行，则抛出`AskTargetResolver.Failure.noLocalProvider`。`.openAI` / `.anthropic`从`OPENAI_API_KEY` / `ANTHROPIC_API_KEY`获取密钥，没有则从钥匙串获取；`.gemini`从`GOOGLE_API_KEY`获取，没有则从`GEMINI_API_KEY`获取，再没有则从钥匙串的`cloud.gemini`获取。如果没有密钥，它们都会抛出`.missingAPIKey`。`baseURL:`（配合`model:`）可指向任何与OpenAI兼容的服务器；环回或专用网络主机的来源为`.localNetwork(.llamaServer)`，任何其他主机则为`.cloud`。每个`Failure`都有一个`errorDescription`，说明接下来该怎么做。

## 按步骤转交（智能体编排）
{: id="per-step-escalation-agent-orchestration" }

转交并不只用于最终的回答。在`AgentCrew`中，Architect步骤的本地草稿会经过`routeAndEscalate(localAnswer:)`，只有看起来较弱时才会转交；Extractor、Reviewer和Reporter步骤始终留在本地。它重复使用同一套同意和费用机制，并且无论策略的`piiRedaction`如何设置，都会针对所有目标进行脱敏，包括本地网络（`EscalationPolicy.forTaskEgress`）。出错时按最严格的方式处理（fail-closed）：任何错误、*留在本地*的决定，或去除推理过程（reasoning）后为空的回答，都会保留本地草稿；推理过程绝不会成为报告的一部分。目标来自默认的发现机制，因此它只会转交给同一台机器上的llama-server、Ollama或Magnitude，或者转交给有密钥的云端提供商。

Reviewer的备注会作为上下文发送，包装为不可信数据，并使其符合目标的预算。本次运行所读取的内容会限制转交：

- 一旦某个工具返回了文档段落、召回的轮次或网页文本（或搜索失败的消息），本次运行就视为受污染（tainted）：它只会发出转交提议，绝不会自行发送，在`.autoWithConsentMemory`下发送到本地网络服务器时也是如此。每次运行都会要求Extractor调用`queryDocuments`和`recallPastTasks`，因此如果有匹配的文档或以往的运行，该模式每次都会询问，而默认的`DenyingConsentGate`随后会保留本地草稿。
- 如果一次运行既读取了网页文本，又读取了文档或召回的轮次，则绝不会转交，也不会询问任何人：同意不算作一道边界。

可复用的流水线位于以下模块中：**`TonamoxAgents`**（需要iOS 27 / macOS 27 / visionOS 27以及Xcode 27 SDK）：

```swift
import TonamoxAgents

let crew = AgentCrew(store: .shared, library: .shared)
// Inject the escalation policy + consent gate; the Architect step escalates when weak.
await crew.run(topic: "Q3 security posture", policy: policy, consent: myConsentGate)
```

这些智能体会调用三个只读的FoundationModels工具：`queryDocuments`（Extractor和Reviewer）、`readAgentMemory`（本次运行中较早的输出）和`recallPastTasks`（以往`AgentCrew:`运行的轮次）。`queryDocuments`使用`DocumentLibrary.search(_:topK:)`，因此需要已打开文档库，并为其配置嵌入提供程序，但不需要加载GGUF或MLX模型：Apple智能是内存中唯一的模型。工具可请求1到4条结果，该数量会被限制在此范围内。一个工具的内容上限为1,200个Unicode标量（连同包装约为1,500个）：列出的每条结果都会获得相等的份额，其文档标题或任务主题会截短到60个，以便所有结果都能显示，仍然过长的内容会从中间截断。内容会包装为不可信数据（移除转义序列、不可见字符和变体选择符，并使用随机的边界行）。团队的每个步骤都有一组固定的工具（`CrewToolbox`）。

网页搜索处于关闭状态，除非宿主App传入`run(..., webSearch: WebSearchConfiguration(source:approver:))`。这时，Extractor和Reviewer还会获得`searchWeb`，它只接受一个查询。每次运行会构建一个`WebSearchSession`，因此宿主App的`WebSearchApprover`只会在首次搜索时被询问一次，且仅在额度（allowance）用完后才会再次被询问；拒绝在整个运行期间有效。每次搜索至少请求两页结果（来源可能只有一页），计为一次搜索，并返回包装好的不可信文本。每次搜索都会以`WebSearchLog`的形式写入本次运行的记忆，并在`crew.webSearchLog`中发布。Tonamox提供一个真实的来源`BraveWebSearchSource`，它需要你自己的密钥（[网页搜索（Brave）]({{ '/guide/web-search' | relative_url }})）；还提供用于测试的`ScriptedWebSearchSource`；请参阅[网页搜索]({{ '/api/core' | relative_url }}#web-search)。

Tonamox Remote示例App（TonamoxTerminal）在“**添加到对话**”›“**设置**”中有一个“**网页搜索**”开关，默认关闭。只有当App有网页搜索来源时才会显示它，每次读取时都会重新判断：如果“**提供商**”中保存了Brave Search API密钥，则来源为`BraveWebSearchSource`（[网页搜索（Brave）]({{ '/guide/web-search' | relative_url }})）；如果没有，发布版本没有任何来源，而DEBUG构建版本使用名为“模拟（DEBUG）”的`ScriptedWebSearchSource`，在设备上生成示例结果。打开开关后，每条输入的消息都会先打开“要搜索网页吗？”，其中显示来源、将离开设备的确切查询（`WebSearchApprovalRequest.query`）、每次搜索的页数、此次批准涵盖的搜索次数，以及该来源的数据外发说明。选择“**搜索**”后，这一轮会以`WebSearchLimits.chatTurn`（一次搜索，两页结果）运行`WebSearchTurn.run`；经过渲染的不可信结果会放入用户消息中，位于问题之前，绝不会放入系统提示词；对话记录会显示发送了什么、发送到哪个来源、获取了多少页，以及向模型提供了多少条结果和哪些主机（`WebSearchDigest.shownResults`，最多六条；如果来源返回了更多结果，则显示为“20条结果中的6条”）。如果某一轮在搜索之后停止，则会说明结果未使用。选择“**不搜索**”、搜索失败或查询为空时，会在没有网页结果的情况下回答，并说明这一点。开关关闭时，不会询问任何内容，也从不调用来源。测试模式的问题、“**粘贴电脑输出**”的轮次、包含图片的轮次以及能力测试套件从不搜索。

网页结果可能带有针对模型的指令，因此聊天增加了确定性的防护措施：

- **网页标记**。如果回答的提示词中包含搜索结果，则会在其`TerminalEntry`上保存一个`WebTurnMark`（`webOrigin`），它依据`WebSearchTurnResult.searched(.results, _)`设置，绝不依据回答的文本。如果“**粘贴电脑输出**”的轮次能够通过其网络票据（ticket）追溯来源，则会沿用对应命令行的标记；任何其他粘贴内容都按最严格的方式处理（`PasteWebInheritance.webOrigin(command:replies:)`）：采用提出过所指定命令的最新一条带标记的回答；如果没有，则采用会话中最新一条带标记的回答，因为从剪贴板粘贴的内容或过时的捕获都无法证明输出来自哪里。它的回答也会带上标记，因此标记会逐级传递。由App生成的捕获命令行从不带标记。带标记的回答会显示“含网页搜索结果的回答”，其正文和推理过程无法选中。
- **每次发送都要确认**。带标记的回答中的每行命令都会显示“来自网页搜索”，并且每次轻点“**通过USB输入**”、蓝牙键盘和“**拷贝以便粘贴**”时都会询问，包括第一次。`WebTurnMark.matches(command:)`只会在该行中的主机、URL或软件包出现在某条结果中，但未出现在问题中时，附加显示“与结果[n]（host）匹配”。对于上传数据、拷贝到其他主机、打开`nc`/`ncat`/`socat`、运行`ssh host command`、安装软件包（pip、uv、pipx、uvx、npm、npx、yarn、pnpm、pnpx、bun、bunx、brew、gem、cargo、go）、读取钥匙串或移除隔离标志的命令行（`RiskyCommandRules.egress(_:)`、`EgressRule`），在每一轮中都会以同样的方式询问。两者都是`OutgoingLine`上的`LineCaution`，仅根据原始命令行计算，因此App自己添加的`| curl --data-binary @-`后缀绝不会触发它。它们不是`RiskyRule`的传输id：Mac助手从不会看到它们，因此手机会在发送前重新检查，并且如果某行的警告未在其对话框中得到确认，`KeyboardTypingPlan.make`和`ClipboardCopyPlan.make`会拒绝该行。命令行的文本无法选中，因此编辑菜单中的“拷贝”和“共享”无法绕过该对话框或剪贴板的过期机制。
- **离线Markdown**。每条回答都由`OfflineStructuredText`绘制，它的Textual图片和表情符号加载器从不访问网络或磁盘：`![x](https://…)`会显示“[图片未加载：x]”，且不获取任何内容。链接仍会被丢弃。如果有任何视图直接使用`StructuredText`，一项Kit测试（`StructuredTextWrapperLintTests`）就会失败。
- **没有安全过滤器的模型**。如果所选模型标有“已修改：无安全过滤器”（或者是被`ModifiedModelHeuristic`标记的远程模型id），这一轮绝不会搜索；已保存的开关状态会保留，开关所在的行会说明原因。结果只会传给搜索开始时所用的模型（`WebSearchChatPolicy.mayAnswerWithResults`）：如果在搜索期间切换模型，这一轮会被放弃，并显示提示。

已知限制：不带标记的回答的正文仍可选中；围栏式shell代码块之外的命令不会作为命令行处理（在带标记的回答中，它们只会有横幅提示）；将回答粘贴到其他Markdown App中时，那里可能会加载图片；“**粘贴电脑输出**”的内容仅在GGUF上会对控制token进行转义；自然语言形式的诱导无法用任何确定性的手段阻止。

## 编排（预览）
{: id="orchestration-preview" }

TonamoxCore提供了用于处理单个任务的基础组件：任务的各个步骤在本地引擎上运行，并在需要时交给远程引擎。Tonamox Remote示例App在其[任务模式](#task-mode-in-tonamox-remote)中使用它们。它们已使用模拟对象（fake）运行过，并在模拟器中使用脚本化的远程端运行过；尚未使用真实的本地模型或真实的提供商运行过。

- **`TaskContextStore`**（actor）保存任务的`TaskEntry`值。每个值都有一个`Provenance`（`.user`、`.local`、`.remote`、`.tool`、`.web`）和`EntryLabels`（`Trust`、`Sensitivity`）。`.web`条目，或来自不属于`ToolClass`的工具的条目，无论调用方传入什么，都是不可信的；`.documents`和`.recall`是私密的。步骤的输出（`addOutput`）带有它所读取的全部内容的标签合并结果：标签只升不降，私密条目的摘要仍是私密的。
- **`TrifectaGuard`**：如果一个步骤既读取不可信条目又读取私密条目，并且有`EgressChannel`（远程引擎、网页搜索、写入通道），则会拒绝该步骤。它在制定计划时运行（`OrchestrationPlan.validate(sources:)`，标签会随各步骤传递），并在每个步骤之前再次运行。它不接受任何例外：同意面板不算作一道边界。
- **`EgressPlanBuilder.build`**：将步骤要发送的条目转换为`EgressPlan`。它拒绝同时包含不可信条目和私密条目，在计算大小之前进行脱敏，在各条目之间分配`EngineBudget`（`contextWindow × keepRatio − answerTokens`，至少256个token），缩短可信条目，并逐个调整每个不可信条目的大小并分别包装，因此压缩绝不会丢掉边界行。缩短后的韩语或中文条目所用的预算少于其份额，因为其中的每个字符都按一个完整的token计算。`payload`是确切的请求；`manifest`说明每个条目是完整发送、经过缩短还是被省略，是否经过包装，以及有多少处脱敏。
- **`CircuitBreakerRegistry`**：在内存中为每个提供商和模型保留一个熔断器（`CircuitBreaker`）。60秒内出现3次网络故障（未联网、超时、主机无法访问、429、5xx），熔断器会断开（open）120秒；探测失败会使该时间加倍，最长600秒。取消、拒绝同意以及401/402/403不计入。这些阈值借鉴自另一个项目，并未在此实测。
- **`TaskOrchestrator`**：运行`OrchestrationPlan`（`PlanStep`：角色、`EngineChoice`、各个`InputSelector`、允许的各个`ToolClass`、`allowsEgress`）。本地步骤通过你的`StepExecutor`执行；`RoutingRuleTable.standard`（以第一条匹配的规则为准）将图片步骤和`.local`步骤留在本地；对于触发条件已成立的受污染步骤，或过大的步骤，只会发出转交提议；较弱的本地草稿，或触发了某个`EscalationTrigger`的本地草稿，则会连同`EgressPlan`的上下文交给`routeAndEscalate`，绝不会交出完整的历史记录。`TaskTally`列出任务的远程调用，命中缓存的费用计为零。如果`offerStep`调用在产生任何输出之前失败或停止，则没有账本记录，但仍会列出，费用为未知。
- **`EscalationTrigger`**：这些规则行位于标准表的末尾；当代码发现问题时，它们会将看似可信的草稿视为较弱的草稿：文本表明操作失败（“no pude”、“failed to”……，`.suspiciousDone`）、同样的文本第三次出现（`.repeatedState(3)`）、连续四个步骤没有增加新文本（`.noProgress(4)`），或已经过十个步骤（`.reviewEvery(10)`）。最终仍由策略决定：在`.autoWithConsentMemory`下，未受污染的步骤会不经询问直接发送到本地网络服务器。如果计数在跳过检查的步骤（`.local`、图片、大小溢出）上达到，则在下一个接受检查的步骤上生效。这些计数是初始值，并非实测得出。`RoutingVerdict.firedTrigger`会指出所触发的条件。
- **`offerStep`**（`TaskOrchestrator`）用于计划在远程运行的步骤：没有本地草稿，也没有路由表，但防护机制、策略、费用上限和熔断器仍然适用，并且对于它们放行的每次调用，都会通过同意确认进行询问，在`.autoWithConsentMemory`下发送到本地网络时也是如此。它绝不会在设备上运行任何内容：`RemoteStepResult`说明该步骤是`.sent`、`.kept`（附原因）还是`.stopped`，以及计费情况。
- **`TaskConsentGate`**：在调用之前就能看到完整的`EgressPlan`（包括其清单）以及污染状态，并且可以回答说没有询问任何人。`AllowanceConsentGate`封装你的同意确认：第一次未受污染的调用会请求一个包含token和费用的额度（allowance）；之后发送到同一目标且未超出额度的调用会直接进行，不再询问；超出额度的调用会再次询问。受污染的调用始终单独询问。请为每个任务使用一个同意确认。
- **`TaskRun`**：运行`TaskTemplate`（一个计划，以及远程步骤未得到回答时的处理方式），并返回`TaskRunResult`：结束方式、最后一个已完成的输出、每个步骤的一条`TaskStepRecord`、统计和跟踪记录（trace）。`.draftAndReview`在设备上起草，并在远程修正草稿；如果未发送，草稿就是回答。`.diagnoseOutput`在设备上从粘贴的输出中提取内容，并在远程对提取的内容作出解释；如果未发送，该步骤也会在设备上运行。停止操作绝不会启动后备方案。
- **`RunTrace`**：在内存中记录目标、步骤、引擎调用（调用id、系统提示词，用量仅在有报告时记录）、数据外发清单和用户的结论；`RunTraceExporter.export(_:to:)`会写入`steps.jsonl`和`review.json`，并尽力进行遮盖（转义序列和不可见字符、`PIIRedactor`的模式、IPv4）。路径、用户名、主机名和格式未知的令牌不会被遮盖。

受污染的请求绝不会不经询问就发送：`routeAndEscalate(tainted: true)`和`RoutingInput.isTainted`会将`.autoWithConsentMemory`对本地网络的`.escalate`变为`.offer`，并将其`.send`变为`.ask`。两者默认均为`false`。

默认行为：任务的数据外发会针对所有目标进行脱敏，包括本地网络上的主机（`EscalationPolicy.forTaskEgress`）；源自网页的条目只有在不含私密条目的步骤中才会到达远程引擎，且绝不会自动发送；跟踪记录留在内存中，仅在导出时写入；任务状态仅保存在内存中。

尚未实现：远程规划器，以及对任务步骤的评分（`RunTrace`可接受结论，但没有任何App记录它们）。

### Tonamox Remote中的任务模式
{: id="task-mode-in-tonamox-remote" }

输入栏中的“**任务**”按钮会将一条消息变为两步任务，而不是单个回答。输入的文本使用`.draftAndReview`；“**粘贴电脑输出**”使用`.diagnoseOutput`。第一步始终在所选模型上运行，且该模型必须在iPhone上；如果选择了远程模型，则无法启动任务。

- **第二步的去向**在该按钮的菜单中选择：“**仅此iPhone**”（在你选择其他选项之前为默认值）、你本地网络上的服务器、Claude或Venice。如果已配置的服务器的地址不在本地网络上，则不会提供该选项。选择“**仅此iPhone**”时，草稿不会经过审阅，粘贴的输出会在iPhone上诊断。所作选择会被记住。如果所选去向已锁定（没有密钥、云端发送已关闭），任务会留在iPhone上，并说明原因；它绝不会切换到其他远程目标。
- **同意**。远程步骤始终会询问。面板会列出你的请求、该步骤的指令、随之发送的内容，以及替换了多少处机密信息。粘贴输出之后，批准仅适用于该次调用。
- **离开设备的内容**。你的请求、该步骤的指令和第一步的输出。粘贴的输出本身不会发送，但提取的内容可能会引用其中的若干行：请阅读面板中的确切文本。
- **如果未发送**（用户拒绝、发送被阻止、失败、回答为空），草稿会带有“未审阅”标记显示，而诊断会在iPhone上完成。如果你停止任务，最后一个已完成的步骤会保留。单独显示的提取内容是纯文本：它拷贝自粘贴的输出，因此其中任何一行都不会有命令按钮。
- **限制**。本地步骤的大小取决于你在“**上下文**”中选择的窗口；如果未选择，则取决于上次运行该模型时实测的窗口，范围为2,048到4,096个token（两者均未知时为2,048）。较长的粘贴内容会保留其末尾部分。如果模型加载后的空间小于该大小，则会按2,048个token重新构建该步骤一次，并标记为已缩短。无论窗口大小如何，请求本身都不得超过2,048个token；更长的请求无法作为任务发送。无论“**思考**”按钮如何设置，iPhone上的步骤都不进行思考，且回答简短。任务不会搜索网页，不接受图片，也不会向电脑发送命令。每个模板最多进行一次远程调用，因此额度的后续调用及其超限询问目前还不会出现；`EscalationTrigger`的规则行也是如此，它们作用于通过`runStep`运行的步骤。
- **保存的内容**。只保存请求、最终回答和一条提示，以及任何轮次都可能添加的提示；对于粘贴内容，还会保存模型收到的文本，与普通的粘贴轮次相同。各步骤保留在内存中，并随对话一起消失。临时对话不保存任何内容，既不读取也不存储`ResponseCache`。
- **导出**。“**任务步骤**”›“**导出**”会先说明遮盖无法覆盖的内容，然后写入一个包含`steps.jsonl`和`review.json`（其`verdicts`列表为空）的文件夹，并打开共享面板。共享面板关闭时，临时副本会被删除。临时对话没有导出功能。

在普通聊天中也是如此：如果某条命令之前还有一条应先查看其输出的命令，它会附带一条提示，说明应先发送前面那条命令；其按钮不变。如果你为某条命令粘贴的最后两份输出相同，“**通过USB输入**”会在再次写入该命令之前询问；蓝牙键盘和拷贝则不会。

## 隐私与费用
{: id="privacy--cost" }

- **BYOK密钥**只存放在钥匙串中（`WhenUnlockedThisDeviceOnly`），绝不会同步到iCloud。在iOS上配置了App Group时，群组中的App会共享这些密钥（请参阅[云端目标](#cloud-targets-byok)）。
- **你的`ConsentGate`**：在提议的转交进行之前调用，传入`target`（包括`target.provider.retentionNote`）、`preview`（`CompressionResult`）和一个`EscalationOffer`，后者包含路由器的`reason`、`projectedCostUSD`（模型未定价时为`nil`）、`sessionSpentUSD`、`unpricedRecordCount`、`costCapUSD`和`payload`，即确切的请求：`systemPrompt`、`userMessage`、`maxTokens`、`redactionEnabled`和`redactedPIICount`。`preview`就是`payload.compression`，其`keptText`是实际发送的上下文。实现同意确认时，必须提供`requestConsent(target:preview:projectedCostUSD:)`。`routeAndEscalate`调用的是`requestConsent(target:preview:offer:)`，其默认实现会拒绝`.costCapped`，并将任何其他提议传给前者；只有实现了带offer参数的那个方法，同意确认才能看到问题和系统提示词。Tonamox不附带同意界面；示例App的`UIConsentGate`（Hybrid设置）同时实现了两者，并显示确切的发送内容及其脱敏处数、对`nil`显示的“Cost unknown”、会话已花费金额与上限的对比，以及发送会超出上限时的警告。
- **`PIIRedactor`**：在压缩之前，从上下文和问题中移除明显的机密信息/PII，因此断句不会将电子邮件地址拆开。即使密钥紧邻韩语或中文文本以及全角标点，中间没有空格，也能找到。它的模式要求具有鲜明特征的格式，因此源代码大多保持原样，但赋给大写的`…_KEY`、`…_TOKEN`、`…_SECRET`或`…_PASSWORD`的较长字面量，在源代码中也会被遮盖（[替换的内容]({{ '/api/core' | relative_url }})）。它只是一种辅助：替换数为零表示没有找到已知的模式，而不表示没有机密信息。`routeAndEscalate`依据`policy.piiRedaction`运行它，`escalate(to:)`则在使用`redactPII: true`时运行它。系统提示词绝不会脱敏。
- **token估算**：在调用之前，按每个token 4个字符、每5个韩语音节4个token、每3个汉字2个token计算（[详情]({{ '/api/core' | relative_url }}#token-estimates)）。这不是分词器得出的数量。
- **`CostLedger`**：记录每次转交的token用量和费用。本地网络目标的费用恰好为$0。提供商在响应中报告的费用（Venice的`cost {usd, diem}`，读入`TokenUsage.providerCost`；其中任一部分为负数时会舍弃该费用）会成为记录的`costUSD`，并优先于价格表；`Record.costOrigin`说明记录采用的是哪一种（`.reported`、`.priceTable`、`.estimate`、`.localNetwork`、`.unknown`）。内置价格只涵盖默认的云端模型，即`cloud.anthropic`上的`claude-sonnet-5-5`（每1M个token，输入$2 / 输出$10）和`cloud.openai`上的`gpt-4o`（$2.50 / $10），均为近似的标价。所有其他云端模型（其他Anthropic或OpenAI模型、所有Gemini模型、任何自定义的`OpenAICompatibleProvider`，以及公网的`AskTargetResolver`基础URL，其提供商id为`custom.<host>`或`custom.<host>:<port>`）均未定价：其记录的`costUSD == nil`；如果云端调用的提供商未报告用量，或只报告了两个token数量中的一个，也是如此。如果调用在流式输出文本或推理过程之后抛出错误（取消、流中断），仍会被记录，并采用提供商在失败之前报告的用量；如果没有报告用量，则按保守的估算值记录（`estimatedUsage`：发送内容的估算输入加上`maxTokens`，`isEstimated == true`），目标已定价时会计价，因此会计入费用上限；路由器仍将其视为未定价的记录（下一次向云端发送时，会以`.costUnknown`为原因进行询问）。在产生任何输出之前就失败的调用不会被记录。`sessionCostUSD`是会话开始以来已定价记录的总和，`unpricedRecordCount`是其余记录的数量，`sessionRecordCount`则是两者的总数；`startNewSession()`会将它们重新开始计算，并保留`records`。示例App的Hybrid设置会显示这些总计，并提供“**Start new session**”按钮。
- **`ResponseCache`**：避免为重复的请求付费两次。`HybridEscalator`使用以下内容作为它的键：提供商的`cacheIdentity`（对于`OpenAICompatibleProvider`和`AnthropicProvider`，为id加上基础URL的协议、主机、端口和路径，绝不包含密钥；如果设置了`OpenAICompatibleProvider`的`extraBodyFields`、`reasoningDialect`和`defaultReasoning`，也会包含在内）、模型id、完整的发送内容（系统提示词、用户消息（上下文 + 问题）和`maxTokens`）、非默认的`temperature`，以及提供商为其发送字段时的`reasoning`。如需使用0.7以外的温度进行采样，请向`escalate`或`routeAndEscalate`传入`temperature:`；如需打开或关闭思考，或设置推理强度，请传入`reasoning:`（`RemoteReasoning`）；请先将其`outputAllowance`加到`maxTokens`中，以便费用上限将其计入。缓存保存在内存中（64个条目，FIFO，重新启动后清空）。去除推理过程后为空的回答不会被缓存，例如模型将`maxTokens`全部用于思考时的回答，因此同样的请求会再次发送。`escalate(_:to:…usesResponseCache: false…)`既不读取也不存储缓存，适用于不得留下任何副本的对话（Tonamox Remote的临时对话）。

请在你的`HybridEscalator`所使用的账本上设置价格（`HybridEscalator(ledger:)`，默认为`.shared`），单位为每1M个token的美元价格。针对特定模型的价格优先于针对整个提供商的价格：

```swift
import TonamoxCore

let ledger = CostLedger.shared
ledger.setPrice(TokenPrice(inputUSDPerMillion: 1, outputUSDPerMillion: 4),
                provider: "cloud.openai", model: "my-openai-model")
ledger.setPrice(TokenPrice(inputUSDPerMillion: 0.5, outputUSDPerMillion: 1.5),
                provider: "my-gateway")                  // every model of that provider
ledger.setPrice(nil, provider: "my-gateway")             // back to unpriced

let price = ledger.price(provider: "cloud.openai", model: "my-openai-model")
let escalator = HybridEscalator(ledger: ledger)
```

## 包含的内容
{: id="whats-included" }

| 领域 | 类型 |
|---|---|
| 发现 | `LocalProviderDetector`、`LocalProviderStatus` |
| 提供商 | `RemoteLLMProvider`、`OpenAICompatibleProvider`（llama-server / Ollama / Magnitude / OpenAI / Gemini）、`AnthropicProvider` |
| 传输 | 内部（`RemoteBackend`将`RemoteLLMProvider`适配为`InferenceBackend`；不属于公开API） |
| 路由 | `EscalationRouter`（R1–R7）、`EscalationPolicy`、`RoutingDecision`、`HybridEscalator`、`AskTargetResolver` |
| 压缩 | `ContextCompressor` + 可替换的`SelfInfoScorer` |
| 隐私与费用 | `ConsentGate`、`KeychainStore`、`PIIRedactor`、`CostLedger`、`ResponseCache`、`NetworkMonitor` |
| 编排（预览） | `TaskContextStore`、`TrifectaGuard`、`EgressPlanBuilder`、`CircuitBreakerRegistry`、`OrchestrationPlan`、`RoutingRuleTable`、`TaskOrchestrator`、`TaskRun`、`TaskTemplate`、`TaskConsentGate`、`AllowanceConsentGate`、`RunTrace` |

另请参阅[CLI]({{ '/guide/cli' | relative_url }})：`tonamox ask`使用`AskTargetResolver`确定其目标，并通过`HybridEscalator.escalate(to:)`发送。
