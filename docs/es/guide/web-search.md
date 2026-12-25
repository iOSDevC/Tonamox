---
layout: docs
title: Búsqueda web (Brave)
description: "BraveWebSearchSource: un WebSearchSource basado en la API de Brave Search, qué envía y qué no se ha verificado."
lang: es
source_rev: 6869a251c2e2046e091291cc8e4d68feb387cd30
source_hash: 0528cf0e5373c251
source_date: "2026-12-25"
search_exclude: true
---

# Búsqueda web con la API de Brave Search
{: .no_toc id="web-search-with-brave-search-api" }

`BraveWebSearchSource` (TonamoxCore) es un `WebSearchSource` basado en la [API de Brave Search](https://brave.com/search/api/). Como todas las fuentes, se llama a través de `WebSearchSession`, que pide la aprobación, obtiene al menos dos páginas por búsqueda y enmarca los resultados como texto no fiable ([Búsqueda web]({{ '/api/core' | relative_url }}#web-search)). Ninguna petición sale del dispositivo hasta que el aprobador de la sesión dice que sí.

1. TOC
{:toc}

## Cómo se usa
{: id="use-it" }

```swift
let source = BraveWebSearchSource(apiKey: { KeychainStore.read(for: "websearch.brave") })
let session = WebSearchSession(
    taskTitle: "Research",
    configuration: WebSearchConfiguration(source: source, approver: myApprover))
let outcome = await session.search("swift testing parameterized tests")
```

`init(apiKey:session:resultsPerPage:timeout:endpoint:)`:

| Parámetro | Por defecto | Notas |
|---|---|---|
| `apiKey` | — | `@Sendable () async -> String?`, se llama una vez por petición. Si es nil o está en blanco, lanza `BraveWebSearchError.missingKey` antes de enviar nada. |
| `session` | `BraveWebSearchSource.defaultSession` | Efímera, sin `URLCache` y sin almacenamiento de cookies. Sirve cualquier `URLSession`; las redirecciones se rechazan en cada petición, así que la clave nunca llega a otro host. |
| `resultsPerPage` | 10 | El `count` de Brave, ajustado a 1...20. |
| `timeout` | 15 s | Tiempo de espera de la petición. |
| `endpoint` | `BraveWebSearchSource.defaultEndpoint` | Solo para pruebas. |

La clave es tuya (bring your own key); créala en el [panel de la API de Brave Search](https://api-dashboard.search.brave.com/app/keys). En Tonamox Remote va en **Proveedores** › **Búsqueda web**, y se guarda en el llavero compartido con la cuenta `websearch.brave` (`BraveSearchKeyText.keychainAccount`).

## En el chat de Tonamox Remote
{: id="in-the-tonamox-remote-chat" }

**Añadir al chat** › **Configuración** › **Búsqueda web** usa esta fuente siempre que haya una clave guardada; la app lo decide en cada lectura (`WebSearchSourceKind.current(hasBraveKey:isDebugBuild:)`, TerminalBridgeKit), así que añadir o borrar la clave muestra u oculta el interruptor sin reiniciar la app. Sin una clave, las compilaciones de publicación (release) no muestran el interruptor y las compilaciones DEBUG recurren a la fuente simulada. Un «activado» guardado, pero sin clave, no busca nada. Cada mensaje escrito pregunta primero: la hoja nombra a Brave Search, muestra la consulta exacta y dice que la aprobación cubre una búsqueda (dos peticiones) para ese mensaje. `AgentCrew` no está conectado a ella.

## Qué envía una petición
{: id="what-a-request-sends" }

`GET https://api.search.brave.com/res/v1/web/search` con:

- `q`: la consulta tal como la preparó `WebSearchSession` (sin secuencias de escape ni los datos personales que detecta el redactor de datos sensibles), sin espacios al principio ni al final. Vacía → `emptyQuery`; más de 600 escalares Unicode o 75 palabras → `queryTooLong`; no se envía ninguna de las dos.
- `count`: `resultsPerPage`; `offset`: el índice de la página (el token del cursor, 0-9); `text_decorations=false`.
- Las cabeceras `X-Subscription-Token` (la clave) y `Accept: application/json`.

Brave también ve tu dirección IP. `info` (`BraveWebSearchSource.sourceInfo`) nombra a «Brave Search» y lo dice en español para la hoja de aprobación. La sesión por defecto no tiene `URLCache` ni almacenamiento de cookies, así que no se escribe nada en el disco y ninguna cookie vincula una búsqueda con la siguiente; la clave y la dirección IP son las mismas en todas. Con una sesión inyectada, las peticiones omiten la caché local (`.reloadIgnoringLocalCacheData`) y cada respuesta se quita de su `URLCache` una vez recibida, porque `URLSession` la almacena incluso con esa política.

## Páginas y coste
{: id="pages-and-cost" }

El `offset` de Brave es un índice de página, en páginas de `count` resultados, de 0 a 9. La fuente devuelve un cursor siguiente solo cuando la respuesta indica `query.more_results_available` y la página no es la décima. `WebSearchSession` pide al menos dos páginas por búsqueda, así que una búsqueda son dos peticiones (offsets 0 y 1). Brave cobra por petición; consulta sus [precios](https://brave.com/search/api/).

## Resultados
{: id="results" }

Cada entrada de `web.results[]` se convierte en un `WebSearchResult`: en el título y el fragmento se quitan las etiquetas HTML, se decodifican las entidades y se unifican los espacios en blanco; las entradas cuya URL no es `http`/`https` con un host se descartan; un título vacío se sustituye por el host. Los demás bloques (noticias, videos, ubicaciones) se ignoran.

## Inyección de prompts
{: id="prompt-injection" }

Los resultados son texto que controla un atacante. Unas reglas deterministas limitan lo que recibe el modelo; que siga o no una instrucción escrita en un resultado no está limitado por ellas.

- **Marco** (`WebSearchRenderer`, todos los motores): los resultados van entre dos líneas delimitadoras aleatorias `TONAMOX-UNTRUSTED-…`, después de un preámbulo que dice que son datos. Cada campo ocupa una línea (los saltos de línea, U+2028/2029 y los tabuladores pasan a ser espacios), se quitan las secuencias de escape y los caracteres invisibles de `TerminalSanitizer.isInvisible`, y las imitaciones de los delimitadores pasan a ser `[marker removed]`.
- **Marcado de plantilla** (`WebSearchRenderer.resultField`, todos los motores): en el título, el host, la URL y el fragmento de un resultado, `<` y `>` pasan a ser `‹` y `›`, y los marcadores de rol entre corchetes (`[INST]`, `[SYSTEM_PROMPT]`, `[TOOL_RESULTS]`, `[AVAILABLE_TOOLS]` y sus formas de cierre, `[TOOL_CALLS]`, los de Mistral tekken `[THINK]`, `[/THINK]`, `[TOOL_CONTENT]`, `[IMG]`, `[ARGS]`, `[CALL_ID]`, en mayúsculas o minúsculas) pasan a ser `[marker removed]`; cualquier otro `[MARKER]` todo en mayúsculas recibe un `［` de ancho completo (`WebSearchRenderer.bracketLookAlike`), así que un tokenizador que reconoce tokens añadidos en el contenido (MLX) nunca ve uno. Esto se ejecuta después de decodificar las entidades de Brave, así que `&lt;|im_start|&gt;` no llega a ningún modelo como `<|im_start|>`. La consulta y el nombre de la fuente se dejan como están escritos.
- **Tokens de control en GGUF** (`LlamaPromptRenderer`): llama.cpp interpreta tokens especiales en cualquier parte del prompt, así que el renderizador rompe los textos de los tokens especiales del propio modelo en el contenido `.user` y `.tool` (`<|im_start|>` pasa a ser `< |im_start|>`), y lo repite hasta que no queda ninguno. La lista son los tokens de control del GGUF más los tokens desconocidos y definidos por el usuario que escribe su plantilla de chat (`GGUFChatMetadata.untrustedEscapeTexts`). Las respuestas de los turnos anteriores reciben el mismo trato, salvo sus etiquetas de razonamiento. El texto del sistema, la respuesta en curso y el JSON de las llamadas a herramientas no se tocan. Esto también abarca el texto de **Pegar salida del ordenador** en los modelos GGUF.

`WebSearchInjectionTests` pasa casos hostiles por `WebSearchTurn.run` y un renderizador ChatML. Lagunas conocidas, que se mantienen ahí como problemas conocidos (known issues): las imitaciones con homoglifos del delimitador y de `Pregunta del usuario:` (el encabezado que el chat pone antes de la pregunta) dentro de un resultado; los caracteres invisibles que no están en `isInvisible` (U+115F, U+1160, U+3164, U+FFA0, U+2800, U+FFF9–FFFB, los caracteres de relleno del mongol y del jemer, los de formato musical U+1D173–1D17A); el Markdown como `![x](https://…)` sigue siendo texto dentro del bloque (el chat renderiza las respuestas sin conexión, consulta [Inferencia híbrida]({{ '/guide/hybrid' | relative_url }})); las instrucciones en lenguaje natural. A la salida pegada en los motores MLX, Apple y remotos no se le aplica ningún escape de tokens.

## Errores
{: id="errors" }

`BraveWebSearchError`, `Equatable`, con una `description` en español que nunca contiene la clave ni la consulta:

| Respuesta | Error |
|---|---|
| 401, 403, 422 `SUBSCRIPTION_TOKEN_INVALID` | `invalidKey` |
| 404 `SUBSCRIPTION_NOT_FOUND` | `noSubscription` |
| 402, o `CREDIT_EXHAUSTED` con cualquier estado | `billing` |
| `QUOTA_LIMITED` o `USAGE_LIMIT_EXCEEDED`, con cualquier estado | `quotaExhausted` |
| otros 429 (`RATE_LIMITED` o sin código) | `rateLimited` |
| 3xx | `redirected(status)`, no se sigue |
| 5xx | `server(status)` |
| otros que no son 2xx | `http(status)` |
| un cuerpo que no es el JSON documentado | `malformedResponse` |
| `URLError` | `network(code:)`, solo el código |

Cancelar la tarea de quien hace la llamada cancela la petición y lanza `CancellationError`. La fuente nunca reintenta: Brave no envía `Retry-After`, y `WebSearchSession` conserva las páginas que ya tiene e informa del error.

## Los términos de Brave, en resumen
{: id="braves-terms-in-short" }

Según los [términos del servicio](https://api-dashboard.search.brave.com/terms-of-service), leídos el 2026-12-01: los resultados no se pueden almacenar, guardar en caché ni recopilar más allá del almacenamiento transitorio necesario para funcionar, ni redistribuir, ni usar para entrenar, evaluar o mejorar modelos de IA. Brave obtiene una licencia sobre las consultas para prestar la API. La atribución es opcional.

Tonamox usa los resultados solo dentro del turno que hizo la búsqueda; `WebSearchLogEntry` conserva la consulta y los recuentos, no los resultados.

## Sin verificar
{: id="not-verified" }

- Cuánto tiempo conserva Brave las consultas de la API en los planes que no son Enterprise: no se pudo leer el aviso de privacidad de la API; solo Enterprise indica una retención de datos nula. `retentionNote` lo dice.
- Si pasar resultados a un modelo durante la ejecución (no para entrenarlo) está dentro de la licencia: los términos no lo dicen.
- Las respuestas para 400, 401, 403 y 5xx no están documentadas; la correspondencia de arriba es defensiva.
- Este proyecto no ha enviado ninguna petición a la API real: todas las pruebas usan un `URLProtocol` simulado.
