---
layout: docs
title: 网页搜索（Brave）
description: "BraveWebSearchSource：基于Brave Search API的WebSearchSource、它发送的内容，以及尚未验证的内容。"
lang: zh-Hans
source_rev: 6869a251c2e2046e091291cc8e4d68feb387cd30
source_hash: 0528cf0e5373c251
source_date: "2026-12-25"
search_exclude: true
---

# 使用Brave Search API进行网页搜索
{: .no_toc id="web-search-with-brave-search-api" }

`BraveWebSearchSource`（TonamoxCore）是基于[Brave Search API](https://brave.com/search/api/)的`WebSearchSource`。与所有来源一样，请通过`WebSearchSession`调用它，后者会请求批准，每次搜索至少获取两页，并将结果包装为不可信文本（[网页搜索]({{ '/api/core' | relative_url }}#web-search)）。在会话的批准方同意之前，任何请求都不会离开设备。

1. TOC
{:toc}

## 使用方法
{: id="use-it" }

```swift
let source = BraveWebSearchSource(apiKey: { KeychainStore.read(for: "websearch.brave") })
let session = WebSearchSession(
    taskTitle: "Research",
    configuration: WebSearchConfiguration(source: source, approver: myApprover))
let outcome = await session.search("swift testing parameterized tests")
```

`init(apiKey:session:resultsPerPage:timeout:endpoint:)`：

| 参数 | 默认值 | 说明 |
|---|---|---|
| `apiKey` | — | `@Sendable () async -> String?`，每个请求调用一次。如果为nil或空白，则会在发送任何内容之前抛出`BraveWebSearchError.missingKey`。 |
| `session` | `BraveWebSearchSource.defaultSession` | 临时会话（ephemeral），没有`URLCache`，也不存储cookie。可以使用任何`URLSession`；每个请求都会拒绝重定向，因此密钥绝不会到达其他主机。 |
| `resultsPerPage` | 10 | Brave的`count`，限制在1...20范围内。 |
| `timeout` | 15秒 | 请求超时。 |
| `endpoint` | `BraveWebSearchSource.defaultEndpoint` | 仅用于测试。 |

密钥是你自己的（自备密钥）；请在[Brave Search API控制台](https://api-dashboard.search.brave.com/app/keys)中创建。在Tonamox Remote中，密钥在“**提供商**”›“**网页搜索**”中填写，保存在共享钥匙串的`websearch.brave`账户下（`BraveSearchKeyText.keychainAccount`）。

## 在Tonamox Remote的聊天中
{: id="in-the-tonamox-remote-chat" }

只要保存了密钥，“**添加到对话**”›“**设置**”›“**网页搜索**”就会使用此来源；App在每次读取时作出决定（`WebSearchSourceKind.current(hasBraveKey:isDebugBuild:)`，TerminalBridgeKit），因此添加或删除密钥后，无需重新启动即可显示或隐藏该开关。没有密钥时，发布版本不显示开关，DEBUG构建版本则改用模拟的来源。如果保存的状态为“打开”但没有密钥，则不会搜索任何内容。每条输入的消息都会先询问：面板会指明Brave Search，显示确切的查询，并说明此次批准只涵盖该消息的一次搜索（两个请求）。`AgentCrew`未与它连接。

## 一个请求发送的内容
{: id="what-a-request-sends" }

`GET https://api.search.brave.com/res/v1/web/search`，带有：

- `q`：由`WebSearchSession`准备的查询（已移除转义序列和脱敏器检测到的个人数据），并去除首尾空白。为空时 → `emptyQuery`；超过600个Unicode标量或75个单词时 → `queryTooLong`；两种情况都不会发送。
- `count`：`resultsPerPage`；`offset`：页索引（游标的值，0-9）；`text_decorations=false`。
- 请求头`X-Subscription-Token`（密钥）和`Accept: application/json`。

Brave还会看到你的IP地址。`info`（`BraveWebSearchSource.sourceInfo`）指明“Brave Search”，并用西班牙语在批准面板中说明这一点。默认会话没有`URLCache`，也不存储cookie，因此不会向磁盘写入任何内容，也没有cookie将一次搜索与下一次搜索关联起来；但所有搜索的密钥和IP地址都相同。使用注入的会话时，请求会跳过本地缓存（`.reloadIgnoringLocalCacheData`），并且每个响应在收到后都会从该会话的`URLCache`中移除，因为即使采用该策略，`URLSession`也会存储响应。

## 页数和费用
{: id="pages-and-cost" }

Brave的`offset`是以`count`为每页大小的页索引，范围为0到9。只有当响应中有`query.more_results_available`，且该页不是第十页时，来源才会返回下一页的游标。`WebSearchSession`每次搜索至少请求两页，因此一次搜索就是两个请求（offset为0和1）。Brave按请求计费；请参阅其[定价](https://brave.com/search/api/)。

## 结果
{: id="results" }

每个`web.results[]`条目都会成为一个`WebSearchResult`：移除标题和摘要中的HTML标签并解码实体，合并连续空白；如果条目的URL不是带有主机的`http`/`https`，则会丢弃该条目；标题为空时改用主机。其他区块（新闻、视频、地点）会被忽略。

## 提示词注入
{: id="prompt-injection" }

结果是由攻击者控制的文本。模型收到的内容受确定性规则限制；模型是否会遵循结果中写入的指令，则不受限制。

- **包装**（`WebSearchRenderer`，所有运行引擎）：结果位于两个随机的`TONAMOX-UNTRUSTED-…`边界行之间，前面有一段说明，指出它们是数据。每个字段占一行（换行符、U+2028/2029和制表符会变为空格），转义序列和`TerminalSanitizer.isInvisible`所涵盖的不可见字符会被移除，形似边界的内容会变为`[marker removed]`。
- **模板标记**（`WebSearchRenderer.resultField`，所有运行引擎）：在结果的标题、主机、URL和摘要中，`<`和`>`会变为`‹`和`›`，方括号形式的角色标记（`[INST]`、`[SYSTEM_PROMPT]`、`[TOOL_RESULTS]`、`[AVAILABLE_TOOLS]`及其结束形式，`[TOOL_CALLS]`，Mistral tekken的`[THINK]`、`[/THINK]`、`[TOOL_CONTENT]`、`[IMG]`、`[ARGS]`、`[CALL_ID]`，不区分大小写）会变为`[marker removed]`；任何其他全大写的`[MARKER]`会改用全角的`［`（`WebSearchRenderer.bracketLookAlike`），因此会在内容中匹配附加token（added token）的分词器（MLX）绝不会看到这类标记。这一步在Brave的实体解码之后运行，因此`&lt;|im_start|&gt;`绝不会以`<|im_start|>`的形式到达任何模型。查询和来源名称保持原样。
- **GGUF上的控制token**（`LlamaPromptRenderer`）：llama.cpp会解析提示词中任何位置的特殊token，因此渲染器会拆开`.user`和`.tool`内容中模型自身的特殊token文本（`<|im_start|>`会变为`< |im_start|>`），并反复处理，直到一个不剩。该列表由GGUF的控制token，以及其聊天模板写出的未知token和用户定义token组成（`GGUFChatMetadata.untrustedEscapeTexts`）。之前各轮的回答也会同样处理，但其推理标签除外。系统文本、正在生成的回答和工具调用的JSON不会改动。这也涵盖GGUF模型上“**粘贴电脑输出**”的文本。

`WebSearchInjectionTests`会让带有恶意内容的测试数据（fixture）经过`WebSearchTurn.run`和一个ChatML渲染器。已知的缺口在其中保留为已知问题：结果中与边界以及`Pregunta del usuario:`（聊天放在问题之前的标题）形似的同形字（homoglyph）；`isInvisible`未涵盖的不可见字符（U+115F、U+1160、U+3164、U+FFA0、U+2800、U+FFF9–FFFB、蒙古文和高棉文的填充字符、音乐格式字符U+1D173–1D17A）；`![x](https://…)`之类的Markdown在该文本块中仍为文本（聊天以离线方式渲染回答，请参阅[混合推理]({{ '/guide/hybrid' | relative_url }})）；自然语言形式的指令。在MLX、Apple和远程引擎上，粘贴的输出不会进行token转义。

## 错误
{: id="errors" }

`BraveWebSearchError`符合`Equatable`，带有西班牙语的`description`，其中绝不包含密钥或查询：

| 响应 | 错误 |
|---|---|
| 401、403、422 `SUBSCRIPTION_TOKEN_INVALID` | `invalidKey` |
| 404 `SUBSCRIPTION_NOT_FOUND` | `noSubscription` |
| 402，或任何状态码的`CREDIT_EXHAUSTED` | `billing` |
| `QUOTA_LIMITED`或`USAGE_LIMIT_EXCEEDED`，任何状态码 | `quotaExhausted` |
| 其他429（`RATE_LIMITED`或没有代码） | `rateLimited` |
| 3xx | `redirected(status)`，不跟随重定向 |
| 5xx | `server(status)` |
| 其他非2xx | `http(status)` |
| 响应正文不是文档所述的JSON | `malformedResponse` |
| `URLError` | `network(code:)`，仅包含代码 |

取消调用方的任务会取消请求，并抛出`CancellationError`。来源从不重试：Brave不发送`Retry-After`，而`WebSearchSession`会保留已获取的页，并报告错误。

## Brave条款摘要
{: id="braves-terms-in-short" }

根据2026-12-01阅读的[服务条款](https://api-dashboard.search.brave.com/terms-of-service)：除运行所需的临时存储外，不得存储、缓存或收集结果；不得重新分发结果；也不得将结果用于训练、评估或改进AI模型。为提供该API，Brave会获得对查询的许可。注明来源是可选的。

Tonamox只在进行搜索的那一轮中使用结果；`WebSearchLogEntry`保留查询和数量，不保留结果。

## 未经验证
{: id="not-verified" }

- 在非Enterprise方案中，Brave会将API查询保留多久：未能读取该API的隐私声明；只有Enterprise列明零数据保留。`retentionNote`说明了这一点。
- 在运行时（而非训练时）将结果提供给模型是否在许可范围内：条款没有说明。
- 400、401、403和5xx的响应没有文档说明；上述映射是防御性的。
- 本项目从未向真实的API发送过请求：每项测试都使用模拟的`URLProtocol`。
