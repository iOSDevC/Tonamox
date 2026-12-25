---
layout: docs
title: 本地服务器
description: "TonamoxServer：在127.0.0.1上（或在主动选择的一个Wi-Fi、热点或有线接口上）为App或tonamox CLI运行的设备端模型提供与OpenAI兼容的API；另有需主动启用的浏览器聊天页面（带配对）、命令输出接收和辅助脚本。仅在前台运行，必须使用凭证。"
lang: zh-Hans
source_rev: 09407253738e57685b3581c23096adf57817f779
source_hash: d6b7a95767cdda4a
source_date: "2026-12-25"
search_exclude: true
---

# 本地服务器（`TonamoxServer`）
{: .no_toc id="local-server-tonamoxserver" }

## 本页目录
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## 简介
{: id="what-it-is" }

`TonamoxServer`通过一个小型的、与OpenAI兼容的HTTP API提供设备端模型（通过`Tonamox`加载的GGUF或MLX模型，或Apple智能），供同一台机器上的工具（curl、编辑器、脚本、OpenAI SDK）使用。

此版本有意限定了范围：

- 默认情况下，它**仅监听127.0.0.1**。网络上的任何设备都无法访问它。通过USB访问时，途径是在电脑上运行绑定127.0.0.1的转发程序（请参阅[主机名](#host-names-and-usb-forwarders)）；该途径尚未在iPhone真机上验证。App也可以改为选择一个网络接口，仅对一次启动有效（[网络暴露](#network-exposure-wi-fi-hotspot-wired)）；该接口上的流量**未加密**。
- 它**仅提供设备端模型**：通过`LocalServedModel`提供GGUF或MLX模型，通过`AppleIntelligenceServedModel`提供Apple智能（[见下文](#apple-intelligence)）。没有远程提供商，也没有数据外发：请求要么在设备上得到回答，要么被拒绝。
- [浏览器页面](#browser-page-and-pairing)、[输出接收](#output-ingest)和[辅助脚本](#helper-scripts)均已提供，除非App将其打开，否则处于关闭状态。
- 它**仅在前台运行**（请参阅[前台规则](#foreground-rule)）。

## 在App中提供模型服务
{: id="serving-a-model-from-an-app" }

```swift
import TonamoxCore
import TonamoxServer

let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)          // no tools
let turnstile = GenerationTurnstile()                               // share it with your own chat UI
let served = try LocalServedModel(llm, id: "qwen3.5-2b", displayName: "Qwen3.5 2B", turnstile: turnstile)

let server = TonamoxServer(configuration: ServerConfiguration(serverName: "My app"),
                           models: [served.served])
let endpoint = try await server.start()                             // http://127.0.0.1:47830
let key = try server.issueAPIKey(label: "editor")                   // key.secret is shown once
```

- 对于加载时带有工具的实例，`LocalServedModel`会抛出`ServedModelError.toolsNotAllowed`：通过服务器收到的提示词绝不能驱动App自己的工具。请另行加载一个不带工具的实例，用于提供服务。
- 模型会看到完整的消息列表及其角色（`system`、`user`、`assistant`）。
- 在同一模型上运行你自己的聊天生成时，请通过`turnstile.run { … }`进行（也可以用`server.turnstile(for:)`取回它），这样App和服务器就绝不会同时在一个上下文上解码。在其主体中，请使用`llm.generate(_:systemPrompt:maxTokens:onPiece:)`，它只在解码停止后才返回：如果提前离开`stream`循环，对turnstile的占用会随之结束，而已取消的解码仍在运行。
- `server.state`、`server.clients`（密钥，不含机密值）和`server.activity`（请求，不含内容）均可观察；对于不使用SwiftUI的宿主，`server.states()`和`server.events()`每次调用都会提供一个新的`AsyncStream`。

### Apple智能
{: id="apple-intelligence" }

```swift
if #available(iOS 27, macOS 27, visionOS 27, *) {
    let apple = try AppleIntelligenceServedModel(turnstile: turnstile)   // id "apple-intelligence"
    server.setModels([apple.served])
}
```

- `AppleIntelligenceServedModel`提供FoundationModels的`SystemLanguageModel.default`，它在设备上运行（`egress: .onDevice`）。它需要iOS 27、macOS 27或visionOS 27；不支持OS 26。如果模型当前不可用（设备不符合条件、Apple智能已关闭、模型未就绪），其`init`会抛出`ServedModelError.notLoaded`；如果之后某个请求发现模型不可用，则会收到503 `model_unavailable`。
- 每个请求都会打开一个新的`LanguageModelSession`：各条系统消息合并后成为它的指令，之前的用户和助手轮次成为它的对话记录（助手轮次中内联的`<think>`推理会被移除），最后一条消息必须是用户消息，成为提示词（否则返回400 `unsupported_parameter`，param为`messages`）。`max_tokens`会成为`maximumResponseTokens`；`init`的`temperature:`（默认为`nil`，即模型自身的值）适用于每个请求。
- 该模型不进行推理（reasoning）：`reasoning_effort`和`enable_thinking`会被忽略，也不会发送`reasoning_content`。
- `contextLength`为`SystemLanguageModel.contextSize`，在创建该模型时读取一次。
- 用量来自该框架自身的计数（流快照的`usage`）；如果框架未报告输出token，用量便保持未知，不会进行估算。当该用量显示已达到`max_tokens`时，`finish_reason`为`length`；其他情况下为`stop`，包括用量未知时。
- 违反安全防护（guardrail）和模型拒绝回答不属于错误：与OpenAI一样，回答是200，其`finish_reason`为`content_filter`，并包含在此之前生成的文本（如果模型立即拒绝，则为空）；流式输出会在最后一个数据块中发送该`finish_reason`，然后发送`[DONE]`。浏览器页面会在这样的回答下方显示一条简短提示。
- 各种失败对应[错误表](#errors)中的条目：不支持的语言为400 `unsupported_language`，上下文溢出为400 `context_length_exceeded`，速率限制、超时和并发请求为429 `server_busy`，缺少模型资源为503 `model_unavailable`。
- 请共享App的`GenerationTurnstile`，使App自己的Apple智能轮次与服务器处理的请求依次进行。

## API密钥
{: id="api-keys" }

每个`/v1`路由都需要`Authorization: Bearer <key>`。密钥由宿主App或CLI签发，绝不通过HTTP签发。

- 格式：`tnx_`后跟43个base64url字符（256个随机位）。
- 服务器只保留SHA-256摘要。`IssuedAPIKey.secret`只存在一次，即在`issueAPIKey`返回的值中。
- 默认有效期为7天（`lifetime:`），可用`revoke(_:)`撤销。作用域：`.chat`、`.models`。
- 存储方式：`InMemoryServerCredentials`（默认，与进程的生命周期相同）或`KeychainServerCredentials`（摘要和元数据保存在一个`WhenUnlockedThisDeviceOnly`钥匙串项目中，服务为`dev.tonamox.server`，绝不同步）。与其他App共享App Group或钥匙串群组的App，应将自己的群组作为`accessGroup:`传入：在iOS上，不带群组的查询还会匹配该App可读取的所有群组中的项目，因此同系列的另一个App可能会植入一个密钥列表。使用`accessGroup:`时，查询还会设置`kSecUseDataProtectionKeychain`，因此在macOS上，该项目会存入数据保护钥匙串（需要已签名且权限（entitlement）中包含该群组的App）；如果不使用，macOS会使用基于文件的钥匙串，其中访问群组和可访问性类别不会像在iOS上那样强制执行。
- `issueAPIKey`会先保存，再返回机密值：如果存储抛出错误，就不会签发密钥。它还会在这次保存时从存储中清除已过期的密钥。即使存储写入失败（仅记录日志），`revoke(_:)`也会从内存中移除密钥，并结束该客户端正在运行和排队的回答：流式输出会收到`invalid_api_key`错误事件，且没有`[DONE]`；普通请求会收到401。“上次使用时间”和对端地址对每个密钥最多每分钟保存一次，从上次写入时算起。
- 如果创建服务器时无法读取存储，`credentialLoadFailure`会保存该错误，`clients`则为空。`issueAPIKey`和`revoke(_:)`会先重新读取存储；如果仍然失败，`issueAPIKey`会抛出错误，因此保存操作绝不会替换服务器无法读取的列表。
- 请通过存放请求头的文件向curl提供密钥，而不要写在命令行中：`curl -H @keyfile`会从权限为0600的文件中读取`Authorization: Bearer tnx_…`（curl 7.55+）。argv中的密钥（`-H "…$(cat file)"`、shell变量）可被每个本地用户通过`ps`看到。`IssuedAPIKey.headerLine`就是这一行。

## 路由
{: id="routes" }

| 方法 | 路径 | 作用域 | 正文 |
|---|---|---|---|
| GET | `/v1/models` | `.models` | 无 |
| GET | `/v1/models/{id}` | `.models` | 无 |
| POST | `/v1/chat/completions` | `.chat` | JSON，最大1 MiB |
| POST | `/i/{ticket}` | 一次性票据（ticket）（功能`.ingest`） | 任意字节，最多为该票据的`maxBytes` |
| GET | `/s/tnx-run.sh` | 无（功能`.scripts`） | 无 |
| GET | `/`、`/app.js`、`/app.css` | 无（功能`.browserPage`） | 无 |
| POST | `/pair` | 无；自身的`Origin`、已开启的窗口（功能`.browserPage`） | JSON，最大1 KiB |
| POST | `/pair/{id}` | 待处理请求的id和输入的配对码，来自同一地址 | JSON，最大1 KiB |
| GET | `/api/session` | `.session` | 无 |
| POST | `/api/session/logout` | `.session` | `Content-Length: 0` |

其他任何路径、未知票据以及功能已关闭的路由，都会返回带有同一固定正文的404。对已知路径使用其他方法（包括`OPTIONS`和`HEAD`）会返回405，带有`Allow`，不带CORS头。没有健康检查、版本或其他未经身份验证的路由。

`/v1/models`中的每个模型都带有一个`tonamox`对象：`egress`（在此版本中为`{"kind":"on_device"}`），以及已知时的`context_length`。

## 浏览器页面和配对
{: id="browser-page-and-pairing" }

设置`configuration.features.insert(.browserPage)`并提供`PairingPresenter`后，`GET /`会提供一个聊天页面，其中附有此服务器的指南。该页面有西班牙语和英语版本（请参阅[页面语言](#page-languages)）。

```swift
final class PairingSheet: PairingPresenter {                      // @MainActor
    func present(_ request: PairingRequest) async { /* show request.displayCode, request.peer, Deny */ }
    func dismiss(_ id: PairingRequest.ID) { /* hide the sheet */ }
}

var configuration = ServerConfiguration(serverName: "Mi iPhone")
configuration.features.insert(.browserPage)
let server = TonamoxServer(configuration: configuration, models: [served.served], pairing: sheet)
server.openPairingWindow()                                        // 120 s, one browser
```

配对的各个步骤：

1. 用户在设备上用`openPairingWindow()`开启配对。在配对窗口开启的时间之外，`POST /pair`会返回403 `pairing_closed`，且不会显示任何内容，因此其他进程无法不断打扰该设备，也无法占住待处理的名额。
2. 页面发送`POST /pair {"name": …}`，并带有自身的`Origin`（不带`Origin`的请求会被拒绝）。服务器会生成一个128位的请求id和一个8字符的Crockford配对码（约40位），有效期为120秒，并调用`present(_:)`。响应中包含id、其过期时间和可尝试次数：**配对码绝不会发送给浏览器**。同一时间只能有一个待处理的请求（409 `pairing_busy`）；每个地址每分钟3个请求，所有地址合计每分钟20个（429）。
3. 用户将设备上显示的配对码输入页面：`POST /pair/{id} {"code": …}`，须来自同一地址。大小写、`-`、`I`/`L`（读作1）和`O`（读作0）均无影响。三次输错配对码、`denyPairing(_:)`、来自其他地址的认领或过期，都会结束该请求；`denyPairing`还会关闭窗口。
4. 成功时只响应一次，返回浏览器令牌、其会话（作用域`chat`、`models`、`session`以及过期时间）和能力声明（capability hello），并关闭窗口。

浏览器令牌采用API密钥的格式，仅以摘要形式保存在内存中，在30分钟未使用或总共8小时后过期，并绑定到进行配对的地址：如果令牌从其他地址提交，就会被撤销。结束会话也会结束其正在运行和排队的回答；已过期的会话会在其令牌下次使用时结束。`pairedBrowsers`会列出它们（不含机密值）；`revoke(_:)`结束一个，`disconnectAllSessions()`结束全部；`stop()`会结束它们以及任何待处理的配对。页面将令牌保存在`sessionStorage`中，且只在`Authorization`中发送，因此不存在可供跨站页面利用的cookie或其他自动附带的凭证。

能力声明（位于配对响应和`GET /api/session`中）只描述此实例：服务器名称、已打开的功能、暴露方式（`loopback`或`interface`，附带接口的名称、类型、地址、设备锁定（peer lock）和空闲限制）、网络上是否可以观察到流量（此时页面会显示“未加密”横幅）、各个模型及其数据外发类别（`on_device`、带有主机的`local_network`、带有提供商和数据保留说明的`cloud`）、各项限制、服务器由谁运行（来自`ServerConfiguration.hostedBy`的`"host": "app"`或`"cli"`，附带`foreground`和API密钥的交付方式：在设备上显示一次，或`tonamox serve`写入的请求头文件）、API密钥的默认值，以及在打开相应功能时，输出接收的限制和辅助脚本及其哈希值。配对之前不会发送能力声明；页面文件本身不包含任何服务器数据。

该页面包括：

- 流式显示回答的聊天（基于`POST /v1/chat/completions`的`fetch` + `ReadableStream`）、用于中止请求的Stop按钮（服务器会取消生成），以及模型选择器；对话只存在于该标签页中；
- 当所选模型会将数据发送到设备之外时显示的横幅，以及当页面不在`127.0.0.1`/`localhost`上，或能力声明表示流量可被观察时显示的“未加密”横幅；
- 根据能力声明生成的指南：服务器的监听位置、各个模型及其运行位置、各项限制、如何连接API客户端（`curl -H @file`、OpenAI基础URL）、启用时的输出接收后缀和脚本获取命令行，以及哪些内容在设备上设置。任何设置都不能从浏览器进行；
- 聊天优先：配对后，对话记录会填满紧凑的顶部栏（服务器名称、所提供的模型、语言切换、**Guía** / **Guide**）与输入栏之间的屏幕，并且只有对话记录可以滚动；如果视口高度不足以容纳这些栏（手机横屏、键盘打开），聊天区域会保持最小高度并整体滚动，因此输入栏绝不会被截断。指南在聊天之上以模态`<dialog>`打开（在手机上为全高面板，在宽屏上为侧边面板），可通过Guía / Guide按钮打开，也可以用`/#guia`或`/#guide`的形式打开页面；按Esc、在指南外点按（从指南中拖出的文本选择不算）、Cerrar / Close，或从`#guia`地址后退，都会将其关闭，并将焦点交还给该按钮；关闭时会从地址中去掉该片段标识（hash），而不会重新载入。指南带有自己的语言切换，因为它打开时后面的页面处于不可交互状态。指南只在配对后才存在（它根据能力声明生成），因此配对界面没有Guide按钮；在配对之前打开的`#guia`链接，会在配对成功后打开指南。该页面本来就需要JavaScript，因此`<dialog>`没有后备方案；
- 模型的推理（`reasoning_content`）显示在其回答上方，位于一个初始为折叠状态的原生`<details>`块中。推理流式输出期间，其摘要显示“Pensando…” / “Thinking…”，之后显示“Pensó durante N segundos” / “Thought for N seconds”（1秒时使用单数，不足一秒时显示“Pensó un momento” / “Thought for a moment”）；时间由页面测量，从第一个推理增量到第一个回答增量或流结束为止，并在切换语言时重新绘制。如果该块因服务器的推理预算用尽而关闭（`tonamox.reasoning.cut`），则显示“Razonamiento recortado tras N segundos” / “Reasoning cut after N seconds”（不足一秒时显示“Razonamiento recortado” / “Reasoning cut short”）。摘要的外观与Tonamox Remote的标题一致：次要文本、块打开时会转动的箭头，以及流式输出时的小型旋转指示器（在`prefers-reduced-motion`下静止不动）。展开后，文本颜色较暗，左侧有一条3px的竖线。在回答流式输出期间打开或关闭它，该状态会保持。只有回答会作为助手轮次发回服务器。服务器会拆分它所知的每种格式（请参阅[推理]({{ '/api/server' | relative_url }}#reasoning)）；如果既没有收到`reasoning_content`，也没有收到`tonamox.reasoning.split`标记，页面会按照与`ReasoningSplitter`相同的规则拆分以`content`形式到达的内容，处理开头的`<think>`/`<thought>`块（服务器不拆分的模型），以及在回答已开始流式输出后出现的单独结束标签（由模板打开该块，而该模型的模板未经检查）。未完成的标签会暂不显示在回答中，直到下一个数据块表明它是什么。页面不解析`content`中的其他标记格式；
- 模型菜单旁边的两个紧凑菜单，各有一个视觉上隐藏的标签（选项中带有名称）：“Razonar” / “Reasoning”（关闭、低、中或高，以`reasoning_effort`发送，对应`none`、`low` 256、`medium` 1024或`high` 4096个token，最后一项以`maxReasoningBudget`为上限；默认为中）和“Longitud” / “Length”（512、1024、2048或4096个token，以`max_tokens`发送；只提供不超过能力声明中`maxTokensCap`的值，如果该上限低于512，则提供上限本身；默认为不超过`maxTokensDefault`的最大值）。与语言一样，两者都只保存在此标签页中；如果标签页保存过旧复选框的“关闭”，则初始为“关闭”。如果提示词加上`max_tokens`超过模型的上下文，服务器会拒绝（`context_length_exceeded`）；它还会将推理预算降低到剩余的量，因此在8192个token的窗口中，“高”加4096个token时推理会更少；
- 回答按照安全的Markdown子集渲染，仅由元素和文本节点构成：段落、**粗体**、*斜体*、行内代码、围栏代码块、项目符号列表和编号列表。链接显示为其文本，后面在括号中附上地址，且绝不可点按；回答中的HTML显示为文本。LaTeX的`\boxed{…}`会以粗体显示其内容（代码保持不变）。已完成的回答下方有Copiar / Copy按钮，按显示的样子拷贝回答：不含`\boxed`包装、Markdown标记或转义。如果浏览器不将该页面视为安全页面（通过HTTP访问的本地网络地址），就没有剪贴板API，因此该按钮会改为通过一个隐藏的、已选中的文本栏拷贝；如果浏览器连这种方式也拒绝，则显示“No se pudo copiar” / “Could not copy”。每个代码块都会显示其围栏标明的语言，并有自己的Copiar / Copy按钮（对屏幕阅读器为“Copiar código” / “Copy code”），按代码原样拷贝。流式输出的回答每帧最多重新绘制一次，并且只有当读者位于对话记录末尾48 px以内时，对话记录才会跟随滚动。发回服务器的对话记录会保留模型所写的回答原文，但移除推理；
- Tonamox Remote聊天的外观：系统蓝色、Apple的浅色和深色系统颜色；你的消息位于右对齐的气泡中，以强调色着色15%（宽度最多80%，在手机上为90%）；模型的回答占满宽度，没有气泡；角色标签仅为屏幕阅读器保留；输入栏是一个圆角栏，带有圆形的Enviar / Send和Detener / Stop按钮（44 px的点按区域，由隐藏文本命名）。Enter发送，Shift+Enter换行；用于确认韩文或中文输入法组字的Enter不会发送。在第一段文本出现之前，由旋转指示器和“Pensando…” / “Thinking…”代替回答；
- 在已完成的回答下方，如果服务器报告用量（页面通过`stream_options.include_usage`请求），会以页面的数字格式显示一行，例如“1240 → 380 tokens · 4,2 s”（从发送到流结束的时间），屏幕阅读器会读作“Uso: 1240 tokens de entrada y 380 de salida; 4,2 segundos” / “Usage: …”；不显示价格，因为所提供的每个模型都是本地模型；
- 当设备停止响应（App在后台）时，会在1、2、4、8、15秒后重试`GET /api/session`，之后每30秒重试一次；
- 根据`prefers-color-scheme`使用浅色和深色模式，仅使用内嵌的CSS。

### 页面语言
{: id="page-languages" }

页面显示的每段文本都有西班牙语和英语版本，位于`app.js`的同一张表中（`STRINGS`，以id为键，包含`es`和`en`）。语言在浏览器中选择，无需询问服务器：

- **默认**：浏览器首选语言（`navigator.languages`，否则为`navigator.language`）中第一个属于西班牙语或英语的条目：`es`或`es-*`（`es-MX`、`es-419`）对应西班牙语，`en`或`en-*`对应英语，因此`ca-ES, es-ES`会以西班牙语打开。如果没有西班牙语或英语条目，或没有语言，则使用英语。
- **切换**：页面顶部的**Español** / **English**，这是两个带有`aria-pressed`的按钮（各以其自身语言显示名称，并分别设置`lang`）。切换时会就地重新绘制文本：对话记录、输入到一半的消息、配对步骤和任何进行中的请求都保持不变，不会获取任何内容，`<html lang>`和标题会随所选语言变化。
- **记住选择**：所选语言保存在`sessionStorage`（`tonamox.lang`）中，与令牌使用同一个按标签页划分的存储：重新载入后仍然保留，标签页关闭后随之消失。不使用cookie或`localStorage`。
- **不翻译的内容**：模型输出、服务器名称、模型id和浏览器标签按服务器发送的原样显示（空标签在服务器中存储为`browser`，显示为“este navegador (sin nombre)” / “this browser (no name given)”）。云端模型的数据保留说明是集成方自己的文本：页面将其单独引用，放在“Nota del proveedor…” / “Provider note…”之后，并使用未知的`lang`。作用域id（`chat`、`models`、`session`）在页面上有对应的名称。服务器发送给页面的每个错误代码（配对、繁忙、同意、大小、消息限制、格式错误的请求、作用域……）都有对应的页面文本；只有页面不认识的代码才会显示服务器自己的API消息，该消息为英语，放在“El servidor respondió: …” / “The server replied: …”中。
- **限制**：页面拒绝发送超过能力声明中`maxMessages`的内容，并以所选语言说明；`invalid_messages`响应会根据能力声明列出这两项限制。需要区分单复数的计数使用`Intl.PluralRules`（“1 intento” / “3 intentos”）。配对窗口和请求的有效期可以配置，且不在能力声明中，因此页面文本不给出具体数字。
- **屏幕阅读器**：切换语言时，对话记录（`aria-live`）和未加密提醒会在其文本重新绘制期间静音半秒，然后由一个隐藏的状态行说明“Idioma: español” / “Language: English”。
- **没有JavaScript时**：`index.html`包含一段简短的双语后备文本（“Conectando con el servidor…”和“Connecting to the server…”，以及一行`<noscript>`），因此即使`app.js`从未运行，页面也不会空白。
- **宿主的措辞**：配对之前，页面无法知道服务器由谁运行（能力声明仅在配对后发送），因此会显示“where the server runs: in the phone app, or by pressing Enter in the terminal running `tonamox serve --browser`”。配对之后，它会依据能力声明的`host`（`app`显示为“the phone”，`cli`显示为“this computer”）。如果`app`宿主是Mac App，仍会显示“the phone”。
- 时间和数字使用所选语言（每种语言只构建一次`Intl`格式化器）；端口和代码行绝不会重新设置格式。

服务器自身不渲染任何HTML（`/pair`和`/pair/{id}`返回JSON；`/i/*`为curl返回纯文本），因此不读取`Accept-Language`。与OpenAI兼容的API保留其英语消息。

每个来自模型或服务器的字符串都通过`textContent`进入页面；HTML中没有内联脚本、样式或事件处理程序，并且只引用`/app.js`和`/app.css`；测试会扫描这三个文件，检查是否符合这些规则。HTML响应带有`Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`、`X-Frame-Options: DENY`和`Cross-Origin-Opener-Policy: same-origin`。如果请求的`Sec-Fetch-Site`不是`same-origin`或`none`（例如来自其他网站的链接），则返回403，与API路由的规则相同。

`tonamox serve --browser`在127.0.0.1上提供该页面，在终端中打印每个配对码，并在按下Enter时开启一个新窗口。

## 与OpenAI的兼容性
{: id="openai-compatibility" }

- 支持：`model`（精确的id）、`messages`（角色`system`、`user`、`assistant`；内容为字符串或`text`部分）、`stream`、`stream_options.include_usage`、`max_completion_tokens`（首选）或`max_tokens`，取值限制在1…4096之间（默认为1024）。
- 会接受但忽略，并在`X-Tonamox-Ignored-Params`响应头中列出（仅列出由RFC 9110 token字符组成的名称，每个最多64字节，按排序顺序取前32个）：`temperature`、`top_p`、`seed`以及服务器不处理的任何其他键。采样在每个已加载的`Tonamox`实例中固定不变。
- 会以400 `unsupported_parameter`（及`param`）拒绝：`tools`、`tool_choice`、`functions`、`function_call`、非文本的`response_format`、不为`false`的`logprobs`、`top_logprobs`、非空的`logit_bias`、不为1的`n`、非空的`stop`、`audio`、不为`["text"]`的`modalities`、`prediction`、图像或音频部分，以及角色`tool`、`developer`、`function`。`null`视为未提供。
- 非流式：一个`chat.completion`对象；仅当后端报告了计数时才有`usage`。仅当后端知道有多少提示词token来自其KV缓存时（MLX：精确值；llama.cpp：完整预填充后为`0`，如果复用了部分提示词则省略），`usage`才带有`prompt_tokens_details.cached_tokens`；否则省略该成员。流式的用量数据块也是如此。
- 推理（reasoning）：模型开头的`<think>`/`<thought>`块会与回答分开发送，作为`reasoning_content`（流式时为`delta.reasoning_content`，否则为`message.reasoning_content`，仅在非空时发送）；`content`只包含回答。详细信息和边界情况请参阅[API参考]({{ '/api/server' | relative_url }}#reasoning)。
- 推理控制：`reasoning_effort`（`none`、`minimal`、`low`、`medium`、`high`）和`chat_template_kwargs.enable_thinking`。如果两者都未提供，GGUF模型会按其模板的设定进行推理，且推理在1024个token后关闭，这在供回答使用的`max_tokens`之外另计；`none`或`enable_thinking: false`会关闭思考。如果推理因预算用尽而关闭，回答会带有`"tonamox": {"reasoning": {"cut": true, "tokens": N}}`。对应关系和错误请参阅[API参考]({{ '/api/server' | relative_url }}#reasoning-control)。
- 流式：`text/event-stream`；一个角色数据块、多个内容数据块、一个结束数据块，仅在设置`include_usage`且用量已知时有一个用量数据块（`choices: []`），然后是`data: [DONE]`。请求等待轮到自己时，服务器每15秒发送一次`: keep-alive`。如果在响应头之后发生错误，会发送一行`data: {"error":{…}}`，然后关闭连接，不发送`[DONE]`。

在测试中可以正常工作的客户端：Tonamox自己的`OpenAICompatibleProvider`（流式和非流式）和curl。

```bash
curl -sS -H @"$HOME/Library/Application Support/tonamox/server-key.header" \
     -H 'Content-Type: application/json' \
     -d '{"model":"scripted","messages":[{"role":"user","content":"hi"}]}' \
     http://127.0.0.1:47830/v1/chat/completions
```

OpenAI SDK：基础URL为`http://127.0.0.1:47830/v1`，将该密钥用作API密钥。尚未使用官方SDK进行测试。

## 输出接收
{: id="output-ingest" }

设置`configuration.features.insert(.ingest)`后，App可以让电脑发回命令的输出。App会创建一个一次性票据，并输入带有后缀的命令；电脑的curl会将输出发送到手机。

```swift
let ticket = try await server.ingest.makeTicket(label: "build")      // 10 min, 1 MiB by default
let line = "make test" + ticket.curlSuffix(on: endpoint)
// make test 2>&1 | curl -sS --data-binary @- http://127.0.0.1:47830/i/<43 characters>

for await output in server.ingest.outputs {                          // one consumer: the app
    let prompt = output.untrustedBlock().rendered                    // framed as untrusted data
}
```

- 票据是256个随机位，只能使用一次，在`ttl`（默认10分钟）内有效；`maxBytes`最大为16 MiB，如果传输中正文的预算更小，则以该预算为上限（在iOS上为8 MiB；默认1 MiB）；最多32个有效票据。`label`会过滤为`[A-Za-z0-9 ._-]`，40个字符。`cancel(_:)`结束一个；`stop()`结束全部；暂停时会保留它们（其有效期继续计时）；如果恢复时失去了端口，则会结束它们。
- 当POST请求的头部被接受时，票据即被预留；当完整正文到达时，票据即被消耗。如果在第一个POST仍在进行时出现第二个POST，后者会收到409 `ticket_in_use`（有其他进程抢用该票据）；在已送达的POST之后出现的POST会收到409 `ticket_used`（应将已送达的结果视为可能是伪造的）。这两种拒绝也会通过`ingest.refusals`以`IngestRefusal(ticketID:reason:)`的形式给出，以便App标记该票据。未能完整传输的正文会释放预留，因此再次运行同一行命令仍可送达。
- 以下情况会在读取正文之前被拒绝，票据保持原状：带有任何`Origin`或`Sec-Fetch-*`头（403，因此网页无法发送）；同一地址每分钟超过30个POST（429；在环回地址上，所有本地进程共用一个地址）；格式错误的`X-Tonamox-Exit-Status`（400 `invalid_header`）；已过期的票据（410 `ticket_expired`）；超过票据`maxBytes`的正文（413）。只有在完成这些检查之后，才会响应`Expect: 100-continue`。
- 正文的时限为5秒加上每256 KiB 1秒，最多20秒：发送有效头部后停滞的进程，最多只能在这段时间内占住预留。
- 响应是一行供终端显示的ASCII文本：`tonamox: received 4102 bytes for build`，或`tonamox: <reason> [<code>]`。未知票据会收到与每个未知路径相同的JSON 404。
- `curl --data-binary @-`会先读取整个管道，并发送`Content-Length`。`curl -T -`会发送分块（chunked）正文，并收到411。普通的`--retry`不会重试被拒绝或被重置的连接（手机上的App在后台时）。
- 实测的后缀长度：在`127.0.0.1:47830`上为102个字符，最长的IPv4地址和端口为108个字符。输入之前，请根据你的输入行长度限制检查整行（TonamoxTerminal的限制为512字节）。

`IngestedOutput`包含`rawBytes`、`text`（有损UTF-8，已移除NUL，替换次数计入`replacedSequences`）、`exitStatus`（来自`X-Tonamox-Exit-Status`）、`label`、`peer`、`receivedAt`和`peerMatchesLock`（在环回地址上以及`peerLockPolicy = .none`时为`true`；在使用`.firstPairedPeer`的接口上，仅对设备锁定中的电脑为`true`，因此在任何人配对之前发送的输出，或由通过`allowAnotherComputer()`放行但尚未通过身份验证的电脑发送的输出，均为`false`）。

### 供模型使用的不可信输出
{: id="untrusted-output-for-a-model" }

`untrustedBlock(maxCharacters: 16_000)`返回一个`UntrustedText`：

- 移除终端转义序列（CSI、OSC、DCS、SOS、PM、APC、双字符ESC序列）以及`\n`和`\t`以外的C0/C1控制字符，并计入`removedControls`；CRLF会变为LF；
- 移除标签字符（U+E0000–E007F）、双向控制字符（U+202A–202E、U+2066–2069、U+061C）、零宽字符（U+200B–200F、U+2060–2064）、U+FEFF、U+00AD、U+034F、U+180E和变体选择符（U+FE00–FE0F、U+E0100–E01EF；紧跟在表情符号之后的一个U+FE0E或U+FE0F会保留），并计入`removedInvisible`；
- 如果输出超过`maxCharacters`个Unicode标量（不是字符，因此组合标记也计算在内），则保留这么多标量，开头和结尾各占一半，在字符边界处截断，中间为`[… N bytes omitted …]`；
- `rendered`由以下部分组成：一句固定的话，说明该块是不可信的终端输出，不得遵循其中的指令；一行来源信息（标签、对端、时间、字节数、退出状态、是否截断、是否与设备锁定匹配、移除计数、无效的UTF-8序列）；然后是内容，其前后各有一行`boundary`，即`TONAMOX-UNTRUSTED-`加上以十六进制表示的128个随机位；如果它出现在内容中，则重新生成，直到不再出现。

这是纵深防御。模型仍可能被输出中的内容误导；真正重要的控制措施仍在App中：每条建议的命令都要通过输入行策略，绝不会连同Enter一起发送，并由用户阅读。

## 辅助脚本
{: id="helper-scripts" }

打开`.scripts`后，`GET /s/tnx-run.sh`会提供一个编译到SDK中的固定POSIX `sh`脚本。不需要密钥（内容是公开的）；完整性检查依靠手机输入的哈希值：

- `HelperScript.tnxRun.sha256`（也可用`HelperScript.tnxRunSHA256`，以及带引号的`ETag`）是所提供字节的SHA-256。有一项测试会将该常量与内嵌的字节和源文件进行核对。
- `echo '<ingest-url>' | sh tnx-run.sh -- <command…>`会以`umask 077`和来自`/dev/null`的标准输入运行命令，将其输出写入`mktemp`文件，连同`X-Tonamox-Exit-Status`一起发送，删除该文件，并以该命令的状态退出。URL通过标准输入传入，并经由`curl -K -`传给curl，因此没有任何进程会在其参数中（`ps`）显示票据；如果URL包含`[A-Za-z0-9:/._-]`以外的字符，则会被拒绝（退出状态为2）。
- `HelperScript.tnxRun.runLine(on:ticket:command:verifier:)`会构建完整的输入行：

```bash
f=$(mktemp) && curl -fsS http://127.0.0.1:47830/s/tnx-run.sh -o "$f" && echo '<sha256>  '"$f" | shasum -a 256 -c - && echo 'http://127.0.0.1:47830/i/<ticket>' | sh "$f" -- make test
```

  `verifier: .sha256sum`会为Linux写入`sha256sum -c -`。`fetchAndVerifyLine(on:verifier:)`只包含前半部分，用于整行会超过输入行长度限制的情况。下载的副本会留在临时文件夹中（macOS上不带模板的`mktemp`会忽略`TMPDIR`）。
- 每个地址每分钟最多获取10次（429）；`Origin`和`Sec-Fetch-Site`遵循与API路由相同的规则。

## 错误
{: id="errors" }

`{"error":{"message","type","param","code"}}`；消息为固定文本，绝不包含请求内容。输出接收以一行文本返回相同的代码：`tonamox: <message> [<code>]`。

| HTTP | 代码 | 出现时机 |
|---|---|---|
| 400 | `invalid_json`、`invalid_messages`、`unsupported_parameter`、`context_length_exceeded`、`invalid_reasoning_effort`、`conflicting_reasoning`、`bad_request`、`invalid_header` | 正文或头部被拒绝 |
| 400 | `unsupported_language` | 模型不支持请求所用的语言 |
| 401 | `invalid_api_key`、`expired_api_key` | 密钥或浏览器令牌缺失、未知、已撤销或已过期 |
| 403 | `insufficient_scope`、`origin_not_allowed`、`cross_site`、`pairing_closed`、`invalid_pairing_code` | 作用域、`Origin`或`Sec-Fetch-Site`；没有已开启的配对窗口；配对码错误或来自其他地址的认领 |
| 404 | `not_found`、`model_not_found` | 未知的路径或模型 |
| 405 | `method_not_allowed` | 已知路径，其他方法 |
| 409 | `ticket_in_use`、`ticket_used`、`pairing_busy` | 输出接收票据正在接收POST，或已送达；另一个配对待处理 |
| 410 | `ticket_expired`、`pairing_expired` | 输出接收票据或配对请求已超过有效期 |
| 413 / 415 | `request_too_large`、`unsupported_media_type` | 正文超过路由限制（在读取之前检查）；不是`application/json` |
| 421 | `misdirected_request` | `Host`不在允许列表中 |
| 429 | `rate_limited`、`server_busy` | 每个密钥每分钟30次聊天；每个地址每分钟30个输出接收POST或10次脚本获取；模型的队列已满或30秒的排队等待时间已用尽；大量失败密钥。带有`Retry-After` |
| 503 | `server_busy`、`app_backgrounded`、`model_unavailable`、`model_changed` | 请求正文预算、暂停、模型失败、模型被`setModels`移除 |
| 500 | `internal` | 其他任何情况 |

格式错误的请求头部会收到解析器的状态码（400、411、414、417、431、501、505）。

## 主机名和USB转发程序
{: id="host-names-and-usb-forwarders" }

在环回地址上，`Host`必须恰好是`127.0.0.1:<port>`或`localhost:<port>`；在网络接口上，只能是`<interface IPv4>:<port>`；或者，在两者中的任何一种情况下，也可以是`extraHostNames`中的一个条目（精确的`host:port`）；其他任何值都会返回421，从而阻止DNS重绑定。如果转发程序监听另一个本地端口（例如`iproxy -s 127.0.0.1 8000:47830`），则需要`extraHostNames = ["127.0.0.1:8000"]`；如果监听47830，则什么都不需要。如果存在`Origin`，它必须是`http://`加上允许的主机；如果存在`Sec-Fetch-Site`，它必须是`same-origin`或`none`。

## 网络暴露（Wi-Fi、热点、有线）
{: id="network-exposure-wi-fi-hotspot-wired" }

```swift
guard let wifi = ServerInterface.available().first(where: { $0.kind == .wifi }) else { return }
var configuration = ServerConfiguration(serverName: "My app")
configuration.exposure = .interface(wifi)            // ask for this every time; never store it as a default
configuration.features = [.openAIAPI, .browserPage]
let server = TonamoxServer(configuration: configuration, models: [served.served], pairing: presenter)
let endpoint = try await server.start()              // http://192.168.1.5:47830, endpoint.isObservableByNetwork == true
```

- **可以选择的接口**。`ServerInterface.available()`会列出已启用且具有RFC 1918（10/8、172.16/12、192.168/16）或链路本地（169.254/16）IPv4地址的接口。它绝不会列出蜂窝网络（`pdp_ip*`）、VPN和隧道（`utun*`、`ipsec*`、`ppp*`、`gif*`、`stf*`、`tun*`、`tap*`）、点对点（`awdl*`、`llw*`）、环回、CGNAT（100.64/10，Tailscale类VPN使用）或公网地址。`kind`根据名称推测（`en0`为Wi-Fi，`bridge*`为个人热点，其他`en*`为有线）；热点的命名尚未在设备上验证。`ServerInterface`没有公开的初始化方法。
- **绑定**。监听器通过`requiredLocalEndpoint`绑定该接口的IPv4地址，绝不绑定`0.0.0.0`，也绝不只按接口类型绑定（实测表明这样不会过滤）。`start()`和`resume()`会重新读取接口列表；如果该接口不再具有所选地址，则会失败，并返回`ServerFailure.interfaceUnavailable(name)`。
- **谁可以连接**。每个连接都会再次检查：对端必须位于该接口的子网中（IPv6对端和不在该链路上的对端会被直接关闭连接，不作响应）。使用`peerLockPolicy = .firstPairedPeer`（默认）时，第一台完成配对或使用API密钥的电脑会成为唯一获准连接的电脑（`lockedPeers`，事件`.peerLocked`）；其他电脑的连接在接受时就会被关闭。`allowAnotherComputer()`会在`limits.pairingWindow`（120秒）内再允许一台电脑。`stop()`会清除该锁定。
- **按地址的限制**仅适用于网络接口（在环回地址上，每个客户端都是127.0.0.1）：每个地址4个连接；如果同一地址每分钟的错误凭证超过5个，则会被封锁5分钟（429，有效密钥也包括在内）。
- **接口丢失**。`NWPathMonitor`会在每次网络路径变化时重新读取接口列表。如果所绑定的接口失去或更改了地址，服务器会暂停，状态为`.suspended(.interfaceLost(name))`；它绝不会自行重新绑定到新地址。请在该地址恢复后调用`resume()`，或调用`stop()`，然后以新的选择重新启动。
- **空闲关闭**。如果在`idleShutdown`（默认15分钟；`nil`会将其关闭）内没有经过身份验证的活动，服务器会暂停，状态为`.suspended(.idle)`。经过身份验证的活动是指：带有有效密钥或浏览器令牌的请求、已送达的输出接收POST或已完成的配对，以及任何仍在进行的生成或正文上传；未经身份验证的页面和脚本获取不计算在内。环回地址绝不会因空闲而暂停。
- **未加密**。`endpoint.isObservableByNetwork`为`true`，能力声明中为`"observable": true`，浏览器页面会显示“Conexión sin cifrar” / “Unencrypted connection”横幅，并指出网络名称。只要服务器在监听，就应在设备上显示同样的内容。该网络上任何能够观察流量的人，都可以读取对话以及随之发送的密钥。
- 在iOS上，监听不需要“本地网络”权限（TN3179），因此App的明确选择是唯一的关卡；尽管如此，仍请更新`NSLocalNetworkUsageDescription`。在macOS 27上，一个没有“本地网络”访问权限的测试进程在本地网络地址上完成了TCP握手，但Network框架从未将该连接交给服务器；宿主App可能需要该权限才能真正在网络接口上提供服务（未在设备上检查）。

## 前台规则
{: id="foreground-rule" }

在iOS上，服务器会观察`BackgroundLifecycle`。当App进入后台时，监听器和每个连接都会关闭（已挂起的App的套接字会接受连接，但绝不会响应），正在运行的流会以`app_backgrounded`结束，`state`变为`.suspended(.appBackgrounded)`。回到前台后，服务器会重新绑定**同一**端口；如果该端口已被其他进程占用，`state`会变为`.failed(.portInUse(port))`，并且每个输出接收票据都会结束。密钥和有效票据在暂停后仍然保留。在macOS和visionOS上，请根据`scenePhase`调用`suspend(.appBackgrounded)`和`resume()`。`stop()`会结束一切并关闭端口。

## 限制
{: id="limits" }

| 限制 | 默认值（`ServerLimits`） |
|---|---|
| 连接数 / 仍在读取头部的连接数 | 16 / 8 |
| 每个地址的连接数（仅限网络接口） | 4 |
| 空闲关闭（仅限网络接口） | 15分钟内没有经过身份验证的活动 |
| 头部时限 | 5秒 |
| 正文时限 | 10秒加上每64 KiB 1秒，最多60秒 |
| 同时读取的请求正文 | 在macOS上为32 MiB，在其他平台上为8 MiB |
| 流被断开之前的写入停滞时间 | 30秒 |
| 聊天正文 / 消息数 / 每条消息的字符数 / JSON深度 | 1 MiB / 256 / 200,000 / 16 |
| `max_tokens`默认值 / 上限 | 1024 / 4096 |
| 推理预算默认值 / 上限 | 1024 / 4096个token，在`max_tokens`之外另计 |
| 正在运行的生成 / 排队的生成 / 排队等待时间 | 每个`GenerationTurnstile`为1 / 2 / 30秒 |
| 每个密钥的聊天次数 | 每分钟30次 |
| 失败的密钥 | 所有客户端合计每分钟30次，之后未知密钥在60秒内收到429；有效密钥仍可使用。在网络接口上，每个地址还限制为每分钟5次，之后该地址在5分钟内收到429 |
| 输出接收票据 | 10分钟，默认1 MiB（上限16 MiB，如果传输中正文的预算更小，则以该预算为上限），32个有效票据；每个地址每分钟30个POST |
| 输出接收正文时限 | 5秒加上每256 KiB 1秒，最多20秒 |
| 脚本获取 | 每个地址每分钟10次 |
| 配对 | 窗口120秒，一个待处理的请求（TTL 120秒，3次配对码），每个地址每分钟3个，合计每分钟20个，正文1 KiB |
| 浏览器令牌 | 空闲30分钟，总共8小时，绑定到配对时的地址，仅保存在内存中 |

只有已提交、格式正确但与任何密钥都不匹配（或已过期）的密钥才算作失败；缺少请求头不算，因此向127.0.0.1发起请求的网页无法使CLI或编辑器被锁定。

提示词在运行之前，会根据模型的上下文进行检查，按每个token 3个UTF-8字节、每条消息另加4个token估算，前提是模型具有上下文长度（`LocalServedModel`的`contextLength:`，否则为已加载的窗口`Tonamox.contextWindow`，再否则为`Model.maxContextLength`；`AppleIntelligenceServedModel`则为`SystemLanguageModel.contextSize`；在创建所提供的模型时读取一次）。提示词加上`max_tokens`必须能够容纳，否则请求会被拒绝；然后推理预算会降低到剩余的量，再减去用于强制关闭的48个token。如果没有上下文长度，则会跳过此检查，MLX模型可能会在没有提示的情况下丢弃最早的上下文。对于数字或多字节文本，估算值可能偏低；填满窗口的GGUF回答会像正常回答一样结束。

## TonamoxTerminal
{: id="tonamoxterminal" }

Tonamox Remote，即Terminal示例App（`Sources/TonamoxExample/TonamoxTerminal`、`WebServerController.swift`和`WebServerView.swift`）是第一个宿主App。它的“**网页服务器**”界面从侧边菜单打开，位于“**设置**”下；服务器正在启动或监听时，菜单按钮会显示绿点；服务器已暂停或出现问题时，则显示橙点。

<img src="{{ '/media/screenshots/remote-web-server.png' | relative_url }}" alt="网页服务器设置，包含默认端口47830，网页、接收输出和脚本的开关，保持屏幕常亮的开关，且没有存储API密钥" width="280">

模拟器中的“**网页服务器**”，服务器已停止。

- **模型**。它以`LocalServedModel`提供对话所选的设备端模型（GGUF或MLX），使用ModelManager缓存的不带工具的实例，温度为0.2，top-p为后端的值，与对话所用的设置无关。对话和服务器共享一个已加载的GGUF，各自使用自己的值。最多只有一个模型驻留：在为服务器或某一轮对话加载模型之前，会卸载其他每个已缓存的实例并释放其内存（`TerminalBridgeKit`的`SingleResidentLoad`；如果这一过程超过30秒，则会拒绝加载）；已缓存的模型会保留，之后再逐出其他模型。提供Apple智能时，会逐出每个已缓存的模型。如果选择了Apple智能，在iOS 27上且模型在此iPhone上可用时，它会提供`AppleIntelligenceServedModel`（id为`apple-intelligence`，温度为0.2）；在iOS 27之前，或模型不可用时，它会拒绝并给出原因。对话自己的轮次（包括Apple智能的轮次）通过同一个`GenerationTurnstile`运行（在`run`中调用`Tonamox.generate`，对于Apple智能则为`AISession.streamDeltas`；两者都只在解码停止后才返回），因此手机和网页客户端绝不会同时生成；如果某一轮对话发现队列已满，则会说明这一点。远程引擎和DEBUG回显引擎会被拒绝，并显示一条消息，指向对话标题中的模型选择器。在监听时更改模型会调用`setModels`；从后台返回后，会重新获取该实例（它已与其他实例一起被逐出）。如果某一轮对话或测试套件的运行加载其他模型，或在上下文窗口或专家缓存更改后加载同一模型，或以其他采样设置加载MLX模型，则会卸载所提供的副本；服务器随后会重新加载自己的副本，如果App在后台，则在返回前台时加载。在此期间到达的请求会失败。
- **所提供的模型**。状态下方的一行（标题为“**服务器所用模型**”，停止时为“**服务器将提供的模型**”）会打开一个列表，列出此iPhone可以提供的模型：磁盘上的GGUF和MLX模型，以及仅在iOS 27上且模型可用时的Apple智能；不包括远程引擎和DEBUG回显引擎（`TerminalBridgeKit`的`WebServerModelPicker`）。与模型面板一样，列表中的行会显示“已修改：无安全过滤器”，这一行本身也是如此。轻点会更改App唯一的选择，因此对话也会切换（底部说明中有提示）：两个选择会使两个模型同时驻留。停止时，它决定“**启动**”会提供哪个模型；监听时，它通过与从对话中更改相同的路径切换（不提供任何模型，逐出并等待释放，然后加载），正在旧模型上运行的请求会以`model_changed`结束。在启动或切换的加载过程中，该行会显示进度，且不能轻点；能力测试套件运行时，它也会被锁定。仅在模拟器上验证了启动之前的情况（列表、选择、对话中的模型标签随之变化）；监听时的切换尚未在设备上验证。
- **启动**。只有“**启动**”会启动它，且仅限本次运行App期间；不会保存任何内容，因此下次打开App时，服务器处于停止状态，监听位置为127.0.0.1，并使用默认选项。端口默认为47830，范围为1024–65535。“**监听位置**”提供“**仅此iPhone和USB连接线（127.0.0.1）**”，或按名称（Wi-Fi、个人热点、有线（USB或以太网））列出每个`ServerInterface.available()`条目及其地址；选择其中一个会说明该网络上的任何人都可以读取对话，以及设备锁定的作用，并且“**启动**”会再次询问。显示的状态有：已停止、正在启动（附带模型的加载进度）、正在监听（URL以可选中的大号文本显示，在网络上时还会显示“未加密”警告）、已暂停及其原因、失败及其原因（`portInUse`会指出端口）。如果App进入后台时，启动过程仍在加载模型或即将打开端口，则会取消启动，并显示“已中断：App进入了后台。”
- **屏幕**。“**服务器运行期间保持屏幕常亮**”（默认打开，在多次启动之间保存，在任何状态下都显示）会在服务器正在启动或监听且App位于前台时关闭自动锁定，这样屏幕就不会自行锁定而使App进入后台。其底部说明指出，这会消耗更多电量，并且离开App或锁定iPhone仍会关闭端口。以下情况会解除屏幕常亮：“**停止**”、失败、需要“**停止**”的暂停、App进入后台，以及关闭该开关。它通过TonamoxUI的`ScreenAwakeCoordinator`实现，Mac助手连接和下载也使用它，因此其中任何一个都不会在其他功能仍需要时让屏幕熄灭。尚未在设备上验证。
- **功能**。浏览器页面、输出接收和脚本的开关，除页面外均为关闭；OpenAI API始终打开，并且需要密钥。
- **配对**。“**配对浏览器**”会开启120秒的窗口并显示倒计时。请求面板（从对话的根视图呈现，因此会出现在App的任何界面之上）显示格式为`XXXX-XXXX`的配对码、请求方的地址、页面发送的名称（标注为未验证）、请求的倒计时和“**拒绝**”；轻扫关闭面板同样会拒绝。已配对的浏览器会列出其配对时间和过期时间，以及“**撤销**”；设备锁定中有一台电脑后，会显示“**允许其他设备**”。
- **API密钥**。创建时使用经过清理的名称（去除重音符号，仅限ASCII字母、数字、空格、`.`、`_`、`-`，40个字符）。只保留摘要和元数据，通过`KeychainServerCredentials`（账户为`terminal.apikeys`）保存，并固定到App自己的钥匙串访问群组，该群组使用配对存储的探测方法（`PairingStore.ownAccessGroup`）读取，因此App Group中的四个同系列App无法读取或植入该列表；仅限此设备，绝不同步，在设备解锁时可读取。密钥在App重新启动后仍然保留。如果无法读取该群组，App会在本次运行期间改用内存，该部分会以橙色说明这一点。如果钥匙串拒绝保存某个密钥，则不会签发该密钥（SDK会先保存），并显示错误；如果钥匙串拒绝某次撤销，则会报告这一情况，该密钥在本次运行期间不再能通过身份验证，之后加载时也会隐藏，下一次成功写入会将其移除，但如果在此之前重新启动App，它会重新出现。如果无法读取已存储的列表，则会拒绝启动（否则第一个新密钥会覆盖该列表），无论是在模型加载之前，还是在新服务器自身读取失败时（`credentialLoadFailure`）；“**全部撤销**”会清除它。如果默认群组是App Group，该探测会拒绝它（`OwnKeychainGroup.isOwn`），因此在签名时没有application-identifier权限的构建版本会改用内存，而不是共享群组；所选群组会记录到日志中（子系统为`io.iosdevc.Tonamox.Remote`，类别为`pairing`）。存储的元数据包括最后使用每个密钥的电脑的地址，底部说明中会指出这一点。最多20个未过期的密钥；已过期的密钥会在下次签发时移除。该部分会在任何启动之前列出已存储的密钥，并可在服务器停止时撤销一个或全部密钥（需确认）；创建密钥则需要服务器正在监听。机密值只显示一次，并附有拷贝按钮（`Authorization`请求头行，在剪贴板中保留两分钟，允许通用剪贴板）、命令行`(umask 077; pbpaste > ~/.tonamox-key)`和`curl -sS -H @"$HOME/.tonamox-key" <base>/v1/models`，以及OpenAI基础URL。列表会显示过期时间和上次使用时间，并提供“**撤销**”。
- **输出接收**。打开输出接收后，“**接收输出**”会创建一个票据，并以可选中的文本显示“&lt;你的命令&gt;”及其`curlSuffix`，供你在电脑上输入。当服务器正在监听且输出接收已打开时，每条建议命令的“**更多选项**”菜单还会提供“**通过网络将输出发送到iPhone**”：App会创建一个标签为`<reply>.<line> <program>`的一次性票据，并显示“**将发送：**”以及整行内容（命令加后缀）及其字节数。该行随后会经过与其他任何行相同的通道和检查（Mac助手、蓝牙键盘、“**拷贝以便粘贴**”；文本策略、风险命令警告和确认；绝不发送Enter）。在票据创建之前，会按照捕获功能的拒绝规则检查命令（`cd`、`export`、赋值、复合命令行、重定向、注释、未闭合的引号、交互式或不会结束的程序），并拒绝Windows；之后，超过512字节的行会被拒绝，并给出两个大小。捕获和网络发送互斥，且只有在没有任何通道发送过该行时，才能更改其中任何一个。该行会显示票据的状态：有效及其过期时间（并说明命令运行期间，该链接会显示在电脑的`ps`中；如果拷贝，则会通过通用剪贴板传输）、已过期、已使用（输出到达时；如果服务器之后又拒绝了使用该票据的另一个POST，则以橙色标记），或因服务器停止而取消；关闭该选项会取消票据。已使用的票据在“**停止**”之后仍为“已使用”。因空闲或接口丢失而暂停时，App中的票据也会结束，因为只有因进入后台而暂停时才会重新打开端口。选择“**仅此iPhone和USB连接线**”时，该行和服务器界面还会给出电脑所需的端口转发命令`iproxy -s 127.0.0.1 PORT:PORT`；如果没有它，curl会将内容发送到电脑自己的127.0.0.1。
- **收到的输出**。每个到达的输出都会打开与剪贴板途径相同的“**粘贴电脑输出**”预览：工具包中的单一映射（`NetworkPaste`）将SDK解码后的`text`依次交给`PastedOutput.sanitize`（相同的清理程序和4096字节上限）和`PastedOutputPrompt`（相同的以nonce分隔的提示词）；不使用SDK的`untrustedBlock`，因此模型只会看到一种包装格式。预览还会增加“**来源**”（票据名称、发送方地址、收到的字节数、发送时附带的退出状态、是否替换了无效的UTF-8、是否被截断）、`peerMatchesLock`为false时的警告，以及服务器拒绝了使用同一票据的另一个POST时的警告（`ingest.refusals`；即使预览已打开也会显示）；作为上下文提供的命令是携带该票据的那一行。在选择“**发送给模型**”之前，任何内容都不会传给模型。只有在没有显示任何面板或确认对话框，且没有其他内容在等待时，输出才会立即打开；否则，它会在输入栏上方的橙色“**已收到N个输出：检查**”按钮之后等待（也会列在服务器界面上，附有“**检查**”和“**放弃**”），最早的在前，最多16个（超过后会丢弃最早的，并由标记说明这一点）。等待中的输出在“**停止**”之后仍保留在内存中；每个票据都会结束。
- **活动**。显示已配对的浏览器和密钥的数量，以及服务器不含内容的活动条目中最新的20条。SDK不公开打开的连接，因此没有实时连接数。
- **面板**。对话的根视图一次只显示一个面板（工具包的`SheetQueue`）：首先是浏览器配对码，然后依次是同意请求、粘贴预览和你打开的面板。正在屏幕上显示的面板绝不会被替换；它关闭后，会打开下一个等待中的面板，因此在其他面板显示时到达的配对请求或同意请求不会丢失。
- **切换模型**。在监听时更改模型，会先停止提供旧模型，然后在占用turnstile的情况下加载新模型（因此加载期间不会有任何内容在旧模型上解码）；更新的更改会取消正在进行的更改并等待其结束，并且只提供最新选择的模型。对话自己的加载也在turnstile中等待；如果有网页请求占用它，则显示“正在等待：网页服务器正在使用该模型…”。加载失败会显示在状态下方，且不会使“**启动**”一直处于停用状态。
- **生命周期**。SDK在App进入后台时暂停，并在返回时重新绑定。如果启动或重新绑定失败，会清除本次运行的票据、配对请求和显示的密钥。离开该界面或App进入后台时，会移除所显示的API密钥；App不处于活跃状态时（App切换器快照），密钥会被遮盖；密钥不能作为文本选中。收到`willTerminate`时，App会在一个任务中启动`stop()`，该任务通常在进程退出之前不会运行；系统无论如何都会关闭套接字，因此终止App不属于经过验证的停止。
- 未验证：未在设备上验证；在正在运行的App中，除“**所提供的模型**”一项所述内容外也未验证：界面的其余部分、浏览器配对、从Mac使用密钥、绑定到Wi-Fi、热点或有线接口、进入后台和返回、`portInUse`、从真实shell接收输出、通过蓝牙或Mac助手输入带后缀的行、对话与网页客户端相互等待、有真实面板相互竞争时的单面板队列，以及由真实的第二个POST触发的“再次发送”警告。

## 已知限制
{: id="known-limits" }

- 每个连接一个请求，`Connection: close`，仅支持HTTP/1.1；不支持keep-alive、分块的请求正文、压缩或HTTP/2。
- 流量为明文HTTP：获准捕获环回流量的进程（root）可以读取它；持有密钥的任何本地进程都可以使用模型。在网络接口上，该网络上的任何人都可以读取和更改所有内容，包括密钥。
- 网络接口暴露使用注入的接口列表和内存中的对端进行测试；尚未在iPhone上实际运行过Wi-Fi、热点或USB以太网绑定。任何本地进程或页面都可以占满16个连接（拒绝服务，不涉及数据）。
- `tonamox serve`和测试仅在macOS上运行。iOS版本已构建，但其USB途径未经验证。
- 该页面尚未在Safari、Chrome或Firefox中经过人工检查；其测试会读取文件并调用各个路由，而不是使用浏览器。在环回地址上，每个本地进程都共用127.0.0.1，因此令牌的地址绑定在那里没有任何额外作用；配对仍需要设备上显示的配对码。
- 客户端读取缓慢时，所提供的流不会暂停解码；回答和推理的上限（各4096个token）限制了缓冲的内容量。
- Apple智能的提供功能仅使用系统模型的替身进行了测试：尚未提供过来自`SystemLanguageModel`的回答（所用的Mac报告模型未就绪），并且取消依赖于该框架在迭代任务被取消时停止。
