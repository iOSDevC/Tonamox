---
layout: docs
title: Web Search (Brave)
parent: Guide
nav_order: 2.6
description: "BraveWebSearchSource: a WebSearchSource backed by the Brave Search API, what it sends and what is not verified."
---

# Web Search with Brave Search API
{: .no_toc }

`BraveWebSearchSource` (TonamoxCore) is a `WebSearchSource` backed by the
[Brave Search API](https://brave.com/search/api/). Like every source, call it through `WebSearchSession`, which asks
for approval, fetches at least two pages per search and frames the results as untrusted text
([Web search]({{ '/api/core' | relative_url }}#web-search)). No request leaves the device until the session's approver
says yes.

1. TOC
{:toc}

## Use it

```swift
let source = BraveWebSearchSource(apiKey: { KeychainStore.read(for: "websearch.brave") })
let session = WebSearchSession(
    taskTitle: "Research",
    configuration: WebSearchConfiguration(source: source, approver: myApprover))
let outcome = await session.search("swift testing parameterized tests")
```

`init(apiKey:session:resultsPerPage:timeout:endpoint:)`:

| Parameter | Default | Notes |
|---|---|---|
| `apiKey` | — | `@Sendable () async -> String?`, called once per request. nil or blank throws `BraveWebSearchError.missingKey` before anything is sent. |
| `session` | `BraveWebSearchSource.defaultSession` | Ephemeral, no `URLCache`, no cookie storage. Any `URLSession` works; redirects are refused per request, so the key never reaches another host. |
| `resultsPerPage` | 10 | Brave's `count`, clamped to 1...20. |
| `timeout` | 15 s | Request timeout. |
| `endpoint` | `BraveWebSearchSource.defaultEndpoint` | For tests only. |

The key is your own (bring your own key); create it on the
[Brave Search API dashboard](https://api-dashboard.search.brave.com/app/keys). In Tonamox Remote it goes in
**Providers** › **Web Search**, stored in the shared keychain under the account `websearch.brave`
(`BraveSearchKeyText.keychainAccount`).

## In the Tonamox Remote chat

**Add to Chat** › **Settings** › **Web Search** uses this source whenever a key is saved; the app decides at
each read (`WebSearchSourceKind.current(hasBraveKey:isDebugBuild:)`, TerminalBridgeKit), so adding or deleting the
key shows or hides the toggle without a relaunch. Without a key, release builds show no toggle and DEBUG builds fall
back to the simulated source. A saved "on" with no key searches nothing. Each typed message asks first: the sheet
names Brave Search, shows the exact query, and says the approval covers one search (two requests) for that message.
`AgentCrew` is not wired to it.

## What a request sends

`GET https://api.search.brave.com/res/v1/web/search` with:

- `q`: the query as `WebSearchSession` prepared it (escapes and personal data the redactor detects removed),
  trimmed. Empty → `emptyQuery`; over 600 Unicode scalars or 75 words → `queryTooLong`; neither is sent.
- `count`: `resultsPerPage`; `offset`: the page index (the cursor token, 0-9); `text_decorations=false`.
- Headers `X-Subscription-Token` (the key) and `Accept: application/json`.

Brave also sees your IP address. `info` (`BraveWebSearchSource.sourceInfo`) names “Brave Search” and says this in
Spanish for the approval sheet. The default session has no `URLCache` and no cookie storage, so nothing is written
to disk and no cookie links one search to the next; the key and the IP address are the same in all of them.
With an injected session, requests skip the local cache (`.reloadIgnoringLocalCacheData`) and each response
is removed from its `URLCache` once received, since `URLSession` stores it even under that policy.

## Pages and cost

Brave's `offset` is a page index in pages of `count`, from 0 to 9. The source returns a next cursor only when the
response says `query.more_results_available` and the page is not the tenth. `WebSearchSession` asks for at least
two pages per search, so one search is two requests (offsets 0 and 1). Brave bills per request; see its
[pricing](https://brave.com/search/api/).

## Results

Each `web.results[]` entry becomes a `WebSearchResult`: HTML tags removed and entities decoded in the title and
snippet, whitespace collapsed; entries whose URL is not `http`/`https` with a host are dropped; an empty title falls
back to the host. Other blocks (news, videos, locations) are ignored.

## Prompt injection

Results are attacker-controlled text. What the model receives is limited by deterministic rules; whether it follows
an instruction written in a result is not.

- **Framing** (`WebSearchRenderer`, every engine): results sit between two random `TONAMOX-UNTRUSTED-…` boundary
  lines after a preamble that says they are data. Each field is one line (line breaks, U+2028/2029 and tabs become
  spaces), escapes and the invisible characters of `TerminalSanitizer.isInvisible` are removed, and boundary
  look-alikes become `[marker removed]`.
- **Template markup** (`WebSearchRenderer.resultField`, every engine): in a result's title, host, URL and snippet,
  `<` and `>` become `‹` and `›`, and bracket role markers (`[INST]`, `[SYSTEM_PROMPT]`, `[TOOL_RESULTS]`,
  `[AVAILABLE_TOOLS]` and their closing forms, `[TOOL_CALLS]`, Mistral tekken `[THINK]`, `[/THINK]`,
  `[TOOL_CONTENT]`, `[IMG]`, `[ARGS]`, `[CALL_ID]`, any case) become `[marker removed]`; any other all-caps
  `[MARKER]` gets a fullwidth `［` (`WebSearchRenderer.bracketLookAlike`), so a tokenizer that matches added tokens
  in content (MLX) never sees one. This runs after
  Brave's entity decoding, so `&lt;|im_start|&gt;` reaches no model as `<|im_start|>`. The query and the source name
  are left as written.
- **Control tokens on GGUF** (`LlamaPromptRenderer`): llama.cpp parses special tokens anywhere in the prompt, so the
  renderer breaks the model's own special-token texts in `.user` and `.tool` content (`<|im_start|>` becomes
  `< |im_start|>`), repeating until none is left. The list is the GGUF's control tokens plus the unknown and
  user-defined tokens its chat template writes (`GGUFChatMetadata.untrustedEscapeTexts`). The answers of
  earlier turns are treated the same, except for their reasoning tags. System text, the reply in progress and tool-call
  JSON are not touched. This also covers **Paste Computer Output** text on GGUF models.

`WebSearchInjectionTests` runs hostile fixtures through `WebSearchTurn.run` and a ChatML renderer. Known gaps, kept
there as known issues: homoglyph look-alikes of the boundary and of `Pregunta del usuario:` (the heading the chat puts
before the question) inside a result; invisible characters outside `isInvisible` (U+115F, U+1160, U+3164, U+FFA0,
U+2800, U+FFF9–FFFB, Mongolian and Khmer fillers, musical formatting U+1D173–1D17A); Markdown such as
`![x](https://…)` stays text in the block (the chat renders replies offline, see
[Hybrid inference]({{ '/guide/hybrid' | relative_url }})); natural-language instructions. Pasted output on MLX,
Apple and remote engines gets no token escaping.

## Errors

`BraveWebSearchError`, `Equatable`, with a Spanish `description` that never contains the key or the query:

| Response | Error |
|---|---|
| 401, 403, 422 `SUBSCRIPTION_TOKEN_INVALID` | `invalidKey` |
| 404 `SUBSCRIPTION_NOT_FOUND` | `noSubscription` |
| 402, or `CREDIT_EXHAUSTED` with any status | `billing` |
| `QUOTA_LIMITED` or `USAGE_LIMIT_EXCEEDED`, any status | `quotaExhausted` |
| other 429 (`RATE_LIMITED` or no code) | `rateLimited` |
| 3xx | `redirected(status)`, not followed |
| 5xx | `server(status)` |
| other non-2xx | `http(status)` |
| body that is not the documented JSON | `malformedResponse` |
| `URLError` | `network(code:)`, the code only |

Cancelling the caller's task cancels the request and throws `CancellationError`. The source never retries: Brave
sends no `Retry-After`, and `WebSearchSession` keeps the pages it already has and reports the error.

## Brave's terms, in short

From the [terms of service](https://api-dashboard.search.brave.com/terms-of-service) as read on 2026-12-01:
results may not be stored, cached or collected beyond transient storage needed to operate, redistributed, or used to
train, evaluate or improve AI models. Brave gets a licence to the queries to provide the API. Attribution is optional.

Tonamox uses results only inside the turn that searched; `WebSearchLogEntry` keeps the query and counts, not results.

## Not verified

- How long Brave keeps API queries on non-Enterprise plans: the privacy notice for the API could not be read; only
  Enterprise lists zero data retention. `retentionNote` says so.
- Whether feeding results to a model at runtime (not training) is within the licence: the terms do not say.
- Responses for 400, 401, 403 and 5xx are not documented; the mapping above is defensive.
- No request has been sent to the real API from this project: every test uses a stubbed `URLProtocol`.
