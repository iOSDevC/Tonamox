---
layout: docs
title: Servidor local
description: "TonamoxServer: una API compatible con OpenAI en 127.0.0.1 (o, si lo activas, en una interfaz Wi-Fi, de punto de acceso o por cable) para el modelo en el dispositivo que ejecuta una app o la CLI tonamox, además de una página de chat opcional para el navegador con emparejamiento, recepción de la salida de comandos y scripts auxiliares. Solo en primer plano y con credenciales obligatorias."
lang: es
source_rev: 09407253738e57685b3581c23096adf57817f779
source_hash: d6b7a95767cdda4a
source_date: "2026-12-25"
search_exclude: true
---

# Servidor local (`TonamoxServer`)
{: .no_toc id="local-server-tonamoxserver" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Qué es
{: id="what-it-is" }

`TonamoxServer` expone un modelo en el dispositivo (GGUF o MLX cargado con `Tonamox`, o Apple Intelligence) mediante una pequeña API HTTP compatible con OpenAI, para que puedan usarlo las herramientas del mismo equipo (curl, editores, scripts, los SDK de OpenAI).

Esta versión es deliberadamente limitada:

- Por defecto escucha **solo en 127.0.0.1**. Nada de la red puede llegar a él. Por USB, el camino es un reenviador en el equipo que escuche en 127.0.0.1 (consulta [Nombres de host](#host-names-and-usb-forwarders)); ese camino todavía no se ha verificado en un iPhone físico. Una app puede elegir, en cambio, una interfaz para un inicio concreto ([Exposición a la red](#network-exposure-wi-fi-hotspot-wired)); ahí el tráfico **no está cifrado**.
- Sirve **solo modelos en el dispositivo**: GGUF o MLX mediante `LocalServedModel`, y Apple Intelligence mediante `AppleIntelligenceServedModel` ([más abajo](#apple-intelligence)). Sin proveedor remoto y sin salida de datos: una petición se responde en el dispositivo o se rechaza.
- La [página del navegador](#browser-page-and-pairing), la [recepción de salida](#output-ingest) y los [scripts auxiliares](#helper-scripts) existen y están desactivados salvo que la app los active.
- Funciona **solo en primer plano** (consulta [Regla del primer plano](#foreground-rule)).

## Servir un modelo desde una app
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

- `LocalServedModel` lanza `ServedModelError.toolsNotAllowed` si la instancia se cargó con herramientas: un prompt servido nunca debe accionar las herramientas de la propia app. Carga una instancia aparte, sin herramientas, para servir.
- El modelo ve la lista completa de mensajes con sus roles (`system`, `user`, `assistant`).
- Ejecuta las generaciones de tu propio chat sobre el mismo modelo con `turnstile.run { … }` (o recupera el turnstile con `server.turnstile(for:)`), para que la app y el servidor nunca generen a la vez sobre un mismo contexto. Dentro del cuerpo usa `llm.generate(_:systemPrompt:maxTokens:onPiece:)`, que solo retorna cuando la decodificación se ha detenido: salir antes de tiempo de un bucle de `stream` termina el turno mientras la decodificación cancelada sigue en marcha.
- `server.state`, `server.clients` (claves sin secretos) y `server.activity` (peticiones sin contenido) son observables; `server.states()` y `server.events()` dan un `AsyncStream` nuevo en cada llamada, para apps anfitrionas que no usan SwiftUI.

### Apple Intelligence
{: id="apple-intelligence" }

```swift
if #available(iOS 27, macOS 27, visionOS 27, *) {
    let apple = try AppleIntelligenceServedModel(turnstile: turnstile)   // id "apple-intelligence"
    server.setModels([apple.served])
}
```

- `AppleIntelligenceServedModel` sirve el `SystemLanguageModel.default` de FoundationModels, que se ejecuta en el dispositivo (`egress: .onDevice`). Necesita iOS 27, macOS 27 o visionOS 27; OS 26 no es compatible. Su `init` lanza `ServedModelError.notLoaded` cuando el modelo no está disponible en ese momento (dispositivo no compatible, Apple Intelligence desactivada, modelo no preparado); una petición que lo encuentra no disponible más tarde recibe 503 `model_unavailable`.
- Cada petición abre una `LanguageModelSession` nueva: los mensajes del sistema, unidos, pasan a ser sus instrucciones; los turnos anteriores del usuario y del asistente, su transcripción (sin el razonamiento `<think>` incrustado en los turnos del asistente); y el último mensaje, que debe ser del usuario, el prompt (si no, 400 `unsupported_parameter`, param `messages`). `max_tokens` pasa a ser `maximumResponseTokens`; el `temperature:` del `init` (por defecto `nil`, la del propio modelo) se aplica a todas las peticiones.
- El modelo no razona: `reasoning_effort` y `enable_thinking` se ignoran y no se envía `reasoning_content`.
- `contextLength` es `SystemLanguageModel.contextSize`, que se lee una vez, al crear el modelo.
- El uso sale de los recuentos del propio framework (el `usage` de la instantánea del stream); cuando el framework no informa de tokens de salida, queda como desconocido y no se estima. `finish_reason` es `length` cuando ese uso muestra que se alcanzó `max_tokens`, y `stop` en los demás casos, también cuando el uso es desconocido.
- Las infracciones de las reglas de seguridad (guardrails) y las negativas no son errores: como en OpenAI, la respuesta es un 200 con `finish_reason` `content_filter` y el texto generado hasta ese punto (vacío si el modelo se negó de inmediato); un stream envía ese `finish_reason` en su último fragmento y después `[DONE]`. La página del navegador muestra un aviso breve debajo de una respuesta así.
- Los fallos corresponden a la [tabla de errores](#errors): un idioma no admitido es 400 `unsupported_language`, un desbordamiento del contexto es 400 `context_length_exceeded`, los límites de frecuencia, los tiempos de espera agotados y las peticiones simultáneas son 429 `server_busy`, y la falta de recursos del modelo es 503 `model_unavailable`.
- Comparte el `GenerationTurnstile` de la app, para que los turnos de Apple Intelligence de la propia app y las peticiones servidas se alternen.

## Claves API
{: id="api-keys" }

Toda ruta `/v1` necesita `Authorization: Bearer <key>`. Las claves las emite la app anfitriona o la CLI, nunca por HTTP.

- Formato: `tnx_` seguido de 43 caracteres base64url (256 bits aleatorios).
- El servidor guarda solo la huella (digest) SHA-256. `IssuedAPIKey.secret` existe una sola vez, en el valor que devuelve `issueAPIKey`.
- Duración por defecto de 7 días (`lifetime:`); se pueden revocar con `revoke(_:)`. Permisos (scopes): `.chat`, `.models`.
- Almacenes: `InMemoryServerCredentials` (por defecto, dura lo que el proceso) o `KeychainServerCredentials` (huellas y metadatos en un elemento del llavero `WhenUnlockedThisDeviceOnly`, servicio `dev.tonamox.server`, que nunca se sincroniza). Una app que comparte un App Group o un grupo de llavero con otras apps pasa su propio grupo como `accessGroup:`: en iOS, una consulta sin él también coincide con elementos de todos los grupos que la app puede leer, así que una app hermana podría colar una lista de claves. Con `accessGroup:`, las consultas también establecen `kSecUseDataProtectionKeychain`, así que en macOS el elemento va al llavero de protección de datos (una app firmada con ese grupo en sus entitlements); sin él, macOS usa el llavero basado en archivos, donde el grupo de acceso y la clase de accesibilidad no se aplican como en iOS.
- `issueAPIKey` guarda antes de devolver el secreto: si el almacén lanza un error, no se emite ninguna clave. En ese mismo guardado también quita del almacén las claves caducadas. `revoke(_:)` quita la clave de la memoria aunque falle la escritura del almacén (solo se anota en el registro) y termina las respuestas en curso y en cola de ese cliente: un stream recibe un evento de error `invalid_api_key` y ningún `[DONE]`; una petición normal, un 401. El «último uso» y el equipo remoto (peer) se guardan como mucho una vez por minuto y clave, contando desde la última escritura.
- Si el almacén no se puede leer al crear el servidor, `credentialLoadFailure` contiene el error y `clients` está vacío. `issueAPIKey` y `revoke(_:)` vuelven a leer antes el almacén; `issueAPIKey` lanza un error mientras siga fallando, así que un guardado nunca sustituye una lista que el servidor no pudo leer.
- Da la clave a curl mediante un archivo de cabecera, no en la línea de comandos: `curl -H @keyfile` lee `Authorization: Bearer tnx_…` de un archivo 0600 (curl 7.55+). Una clave en argv (`-H "…$(cat file)"`, una variable del shell) es visible para todos los usuarios locales mediante `ps`. `IssuedAPIKey.headerLine` es esa línea.

## Rutas
{: id="routes" }

| Método | Ruta | Permiso (scope) | Cuerpo |
|---|---|---|---|
| GET | `/v1/models` | `.models` | ninguno |
| GET | `/v1/models/{id}` | `.models` | ninguno |
| POST | `/v1/chat/completions` | `.chat` | JSON, 1 MiB como máximo |
| POST | `/i/{ticket}` | ticket de un solo uso (función `.ingest`) | bytes cualesquiera, como máximo el `maxBytes` del ticket |
| GET | `/s/tnx-run.sh` | ninguno (función `.scripts`) | ninguno |
| GET | `/`, `/app.js`, `/app.css` | ninguno (función `.browserPage`) | ninguno |
| POST | `/pair` | ninguno; `Origin` propio, ventana abierta (función `.browserPage`) | JSON, 1 KiB como máximo |
| POST | `/pair/{id}` | el id de la solicitud pendiente y el código escrito, desde la misma dirección | JSON, 1 KiB como máximo |
| GET | `/api/session` | `.session` | ninguno |
| POST | `/api/session/logout` | `.session` | `Content-Length: 0` |

Todo lo demás, un ticket desconocido y una ruta cuya función está desactivada dan 404 con un único cuerpo fijo. Una ruta conocida con otro método (incluidos `OPTIONS` y `HEAD`) da 405 con `Allow` y sin cabeceras CORS. No hay ninguna ruta de estado, de versión ni ninguna otra sin autenticación.

Cada modelo de `/v1/models` lleva un objeto `tonamox`: `egress` (`{"kind":"on_device"}` en esta versión) y `context_length` cuando se conoce.

## Página del navegador y emparejamiento
{: id="browser-page-and-pairing" }

Con `configuration.features.insert(.browserPage)` y un `PairingPresenter`, `GET /` sirve una página de chat con una guía de este servidor. La página está en español y en inglés (consulta [Idiomas de la página](#page-languages)).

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

El emparejamiento, paso a paso:

1. La persona abre la ventana de emparejamiento en el dispositivo con `openPairingWindow()`. Si no hay una ventana abierta, `POST /pair` responde 403 `pairing_closed` y no se muestra nada, así que otro proceso no puede inundar el dispositivo de solicitudes ni acaparar el único lugar pendiente.
2. La página envía `POST /pair {"name": …}` con su propio `Origin` (una petición sin `Origin` se rechaza). El servidor crea un id de solicitud de 128 bits y un código Crockford de 8 caracteres (unos 40 bits), válido 120 s, y llama a `present(_:)`. La respuesta contiene el id, su caducidad y los intentos: **el código nunca se envía al navegador**. Solo puede haber una solicitud pendiente a la vez (409 `pairing_busy`); 3 solicitudes por minuto y dirección, 20 por minuto en total (429).
3. La persona escribe en la página el código que muestra el dispositivo: `POST /pair/{id} {"code": …}`, desde la misma dirección. No importan las mayúsculas, `-`, `I`/`L` (se leen como 1) ni `O` (se lee como 0). Tres códigos incorrectos, `denyPairing(_:)`, un intento de canje desde otra dirección o la caducidad terminan la solicitud; `denyPairing` también cierra la ventana.
4. Si todo va bien, se responde una sola vez con un token de navegador, su sesión (permisos `chat`, `models`, `session` y caducidad) y el mensaje de capacidades (hello), y se cierra la ventana.

Los tokens de navegador tienen el formato de las claves API, se guardan como huellas solo en memoria, caducan tras 30 minutos sin uso u 8 horas en total, y están ligados a la dirección que se emparejó: un token presentado desde otra dirección se revoca. Terminar una sesión también termina sus respuestas en curso y en cola; una sesión caducada termina la próxima vez que se usa su token. `pairedBrowsers` las enumera (sin secretos); `revoke(_:)` termina una y `disconnectAllSessions()`, todas; `stop()` las termina, junto con cualquier emparejamiento pendiente. La página guarda su token en `sessionStorage` y lo envía solo en `Authorization`, así que no existe ninguna cookie ni otra credencial implícita que una página de otro sitio pueda aprovechar.

El mensaje de capacidades o hello (en la respuesta del emparejamiento y en `GET /api/session`) describe solo esta instancia: el nombre del servidor, las funciones activadas, la exposición (`loopback` o `interface`, con el nombre, el tipo y la dirección de la interfaz, el bloqueo de equipo y el límite de inactividad), si el tráfico es observable en una red (en ese caso la página muestra su aviso de «sin cifrar»), los modelos con su clase de salida de datos (`on_device`, `local_network` con el host, `cloud` con el proveedor y la nota de retención), los límites, quién ejecuta el servidor (`"host": "app"` o `"cli"`, según `ServerConfiguration.hostedBy`, con `foreground` y la forma de entregar la clave API: mostrada una sola vez en el dispositivo, o el archivo de cabecera que escribe `tonamox serve`), los valores por defecto de las claves API y, cuando están activados, los límites de la recepción de salida y los scripts auxiliares con sus hashes. No se envía ningún hello antes del emparejamiento; los propios archivos de la página no contienen datos del servidor.

La página:

- chat con respuestas en streaming (`fetch` + `ReadableStream` sobre `POST /v1/chat/completions`), un botón Detener que aborta la petición (el servidor cancela la generación) y un selector de modelo; la conversación vive solo en la pestaña;
- un aviso cuando el modelo elegido envía el texto fuera del dispositivo, y un aviso de «sin cifrar» cuando la página no está en `127.0.0.1`/`localhost` o el hello indica que el tráfico es observable;
- una guía construida a partir del hello: dónde escucha el servidor, los modelos y dónde se ejecutan, los límites, cómo conectar un cliente de API (`curl -H @file`, URL base de OpenAI), el sufijo de recepción de salida y las líneas para obtener los scripts cuando están activados, y lo que se configura en el dispositivo. Nada se configura desde el navegador;
- el chat primero: después del emparejamiento, la transcripción llena la pantalla entre una barra superior compacta (nombre del servidor, modelo servido, selector de idioma, **Guía** / **Guide**) y el campo de mensaje, y solo se desplaza la transcripción; en una ventana demasiado baja para las barras (teléfono en horizontal, teclado abierto), el área del chat conserva una altura mínima y se desplaza entera, así que el campo de mensaje nunca queda cortado. La guía se abre sobre el chat en un `<dialog>` modal (una hoja de altura completa en teléfonos, un panel lateral en pantallas anchas) desde el botón Guía / Guide, o abriendo la página como `/#guia` o `/#guide`; la cierran Esc, un clic fuera de ella (no cuenta una selección de texto arrastrada hacia fuera), Cerrar / Close o Atrás desde una dirección `#guia`, y el foco vuelve al botón; al cerrarla se quita el hash de la dirección sin recargar. La guía lleva su propio selector de idioma, porque la página que tiene detrás está inerte mientras está abierta. La guía existe solo después del emparejamiento (se construye a partir del hello), así que la pantalla de emparejamiento no tiene botón Guía; un enlace `#guia` abierto antes del emparejamiento abre la guía cuando este se completa. La página ya necesita JavaScript, así que `<dialog>` no tiene alternativa;
- el razonamiento de un modelo (`reasoning_content`) encima de su respuesta, en un bloque `<details>` nativo que empieza contraído. Su resumen dice «Pensando…» / «Thinking…» mientras llega el razonamiento, y después «Pensó durante N segundos» / «Thought for N seconds» (en singular para 1, «Pensó un momento» / «Thought for a moment» si dura menos de un segundo), medido en la página desde el primer delta de razonamiento hasta el primer delta de respuesta o el final del stream, y redibujado al cambiar de idioma. Cuando el presupuesto de razonamiento del servidor cerró el bloque (`tonamox.reasoning.cut`), dice «Razonamiento recortado tras N segundos» / «Reasoning cut after N seconds» («Razonamiento recortado» / «Reasoning cut short» si dura menos de un segundo). El resumen se parece al encabezado de Tonamox Remote: texto secundario, un chevrón que gira cuando el bloque está abierto y un pequeño indicador giratorio mientras llega el stream (inmóvil con `prefers-reduced-motion`). Expandido, el texto se ve más tenue detrás de una línea de 3px a la izquierda. Si lo abres o lo cierras mientras llega la respuesta, se queda así. Solo la respuesta vuelve al servidor como turno del asistente. El servidor separa todos los formatos que conoce (consulta [Razonamiento]({{ '/api/server' | relative_url }}#reasoning)); cuando no llega ni `reasoning_content` ni la marca `tonamox.reasoning.split`, la página separa lo que le llega como `content` con las mismas reglas que `ReasoningSplitter`, para los bloques `<think>`/`<thought>` iniciales (un modelo que el servidor no separa) y para una etiqueta de cierre suelta cuando la respuesta ya había empezado a llegar (una plantilla que abrió el bloque, en un modelo cuya plantilla no se inspecciona). Una etiqueta incompleta se retiene fuera de la respuesta hasta que el siguiente fragmento aclara qué es. La página no interpreta otros formatos de marcas en `content`;
- dos menús compactos junto al menú de modelos, cada uno con una etiqueta oculta a la vista (las opciones llevan el nombre): «Razonar» / «Reasoning» (no, bajo, medio o alto, enviado como `reasoning_effort` `none`, `low` 256, `medium` 1024 o `high` 4096 tokens, este último limitado por `maxReasoningBudget`; por defecto, medio) y «Longitud» / «Length» (512, 1024, 2048 o 4096 tokens, enviado como `max_tokens`; solo se ofrecen valores hasta el `maxTokensCap` del hello, o el propio tope cuando es inferior a 512; por defecto, el mayor que no supere `maxTokensDefault`). Ambos se guardan solo en esta pestaña, como el idioma; una pestaña que guardó el «no» de la casilla antigua empieza en «no». El servidor rechaza un prompt que, sumado a `max_tokens`, supere el contexto del modelo (`context_length_exceeded`) y baja el presupuesto de razonamiento a lo que queda, así que «alto» con 4096 tokens en una ventana de 8192 tokens razona menos;
- respuestas mostradas a partir de un subconjunto seguro de Markdown, construidas solo con elementos y nodos de texto: párrafos, **negrita**, *cursiva*, código en línea, bloques de código delimitados, listas con viñetas y numeradas. Un enlace se muestra como su texto seguido de la dirección entre paréntesis y nunca se puede pulsar; el HTML de una respuesta se muestra como texto. Un `\boxed{…}` de LaTeX muestra su contenido en negrita (el código no se toca). Debajo de una respuesta terminada, un botón Copiar / Copy la copia tal como se muestra: sin envoltorios `\boxed`, marcas de Markdown ni caracteres de escape. En una página que el navegador no considera segura (una dirección de la red local por HTTP) no existe la API del portapapeles, así que el botón copia mediante un campo de texto oculto y seleccionado; si el navegador también lo impide, dice «No se pudo copiar» / «Could not copy». Cada bloque de código muestra el lenguaje indicado en su delimitador y su propio botón Copiar / Copy («Copiar código» / «Copy code» para los lectores de pantalla), que copia el código tal como está escrito. Una respuesta en streaming se redibuja como mucho una vez por fotograma, y la transcripción la sigue solo mientras el lector está a 48 px o menos del final. La transcripción que se devuelve al servidor conserva la respuesta tal como la escribió el modelo, sin el razonamiento;
- el aspecto del chat de Tonamox Remote: azul del sistema, los colores claros y oscuros del sistema de Apple, tus mensajes en una burbuja alineada a la derecha y teñida al 15% con el color de acento (80% de ancho como máximo, 90% en teléfonos), la respuesta del modelo a todo el ancho y sin burbuja, las etiquetas de rol solo para los lectores de pantalla, y el campo de mensaje como un único campo redondeado con botones redondos Enviar / Send y Detener / Stop (áreas táctiles de 44 px, nombradas con texto oculto). Enter envía y Mayús+Enter empieza una línea nueva; el Enter que confirma una composición en coreano o chino no envía. Antes del primer texto, un indicador giratorio y «Pensando…» / «Thinking…» ocupan el lugar de la respuesta;
- debajo de una respuesta terminada, cuando el servidor informa del uso (la página lo pide con `stream_options.include_usage`), una línea como «1240 → 380 tokens · 4,2 s» en el formato numérico de la página (tiempo desde el envío hasta el final del stream), que los lectores de pantalla leen como «Uso: 1240 tokens de entrada y 380 de salida; 4,2 segundos» / «Usage: …»; sin precio, porque todos los modelos servidos son locales;
- cuando el dispositivo deja de responder (app en segundo plano), `GET /api/session` se reintenta tras 1, 2, 4, 8 y 15 s, y después cada 30 s;
- modo claro y oscuro según `prefers-color-scheme`, solo con el CSS incluido.

### Idiomas de la página
{: id="page-languages" }

Todos los textos que muestra la página existen en español y en inglés, en una sola tabla de `app.js` (`STRINGS`, indexada por id, con `es` y `en`). El idioma se elige en el navegador, sin preguntar al servidor:

- **Por defecto:** la primera entrada de los idiomas preferidos del navegador (`navigator.languages`, o si no `navigator.language`) que sea español o inglés: `es` o `es-*` (`es-MX`, `es-419`) da español, `en` o `en-*` da inglés, así que `ca-ES, es-ES` se abre en español. Sin ninguna entrada de español o inglés, o sin idioma, da inglés.
- **Cambio:** **Español** / **English** en el encabezado de la página, dos botones con `aria-pressed` (cada nombre en su propio idioma, con `lang` en cada uno). El cambio redibuja el texto en su sitio: la transcripción, un mensaje a medio escribir, el paso de emparejamiento y cualquier petición en curso quedan como están, no se descarga nada, y `<html lang>` y el título siguen la elección.
- **Se recuerda:** la elección se guarda en `sessionStorage` (`tonamox.lang`), el mismo almacén por pestaña que el token: sobrevive a una recarga y desaparece con la pestaña. No se usa ninguna cookie ni `localStorage`.
- **Sin traducir:** la salida del modelo, el nombre del servidor, los id de los modelos y la etiqueta del navegador se muestran tal como los envió el servidor (una etiqueta vacía, que el servidor guarda como `browser`, se lee «este navegador (sin nombre)» / «this browser (no name given)»). La nota de retención de un modelo en la nube es texto del integrador: la página la cita aparte, después de «Nota del proveedor…» / «Provider note…», con un `lang` desconocido. Los id de los permisos (`chat`, `models`, `session`) reciben nombres de la página. Todos los códigos de error que el servidor envía a la página (emparejamiento, ocupado, consentimiento, tamaño, límites de mensajes, petición mal formada, permiso…) tienen texto en la página; solo un código que la página no conoce muestra el mensaje de la API del propio servidor, que está en inglés, dentro de «El servidor respondió: …» / «The server replied: …».
- **Límites:** la página se niega a enviar más mensajes que el `maxMessages` del hello y lo dice en el idioma elegido; una respuesta `invalid_messages` nombra ambos límites del hello. Los recuentos que lo necesitan usan `Intl.PluralRules` («1 intento» / «3 intentos»). La duración de la ventana de emparejamiento y la de las solicitudes se pueden configurar y no están en el hello, así que el texto de la página no da ninguna cifra para ellas.
- **Lectores de pantalla:** un cambio silencia la transcripción (`aria-live`) y la alerta de conexión sin cifrar durante medio segundo, mientras se redibuja su texto; después, una línea de estado oculta dice «Idioma: español» / «Language: English».
- **Sin JavaScript:** `index.html` contiene un breve texto alternativo bilingüe («Conectando con el servidor…» y «Connecting to the server…», más una línea `<noscript>`), así que la página no queda en blanco si `app.js` no llega a ejecutarse.
- **Cómo nombra al anfitrión:** antes del emparejamiento, la página no puede saber quién ejecuta el servidor (el hello se envía solo después), así que dice «donde corre el servidor: en la app del teléfono, o pulsando Enter en el terminal de `tonamox serve --browser`». Después del emparejamiento sigue el `host` del hello (`app` se lee «el teléfono», `cli` se lee «este ordenador»). Un anfitrión `app` que es una app de Mac también se lee «el teléfono».
- Las horas y los números usan el idioma elegido (formateadores `Intl` creados una vez por idioma); los puertos y las líneas de código nunca se reformatean.

El servidor no genera HTML propio (`/pair` y `/pair/{id}` responden JSON; `/i/*` responde texto sin formato para curl), así que no lee `Accept-Language`. La API compatible con OpenAI conserva sus mensajes en inglés.

Todos los textos del modelo o del servidor llegan a la página mediante `textContent`; el HTML no tiene scripts, estilos ni controladores de eventos en línea y solo hace referencia a `/app.js` y `/app.css`; las pruebas examinan los tres archivos para comprobar estas reglas. La respuesta HTML lleva `Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`, `X-Frame-Options: DENY` y `Cross-Origin-Opener-Policy: same-origin`. Una petición con un `Sec-Fetch-Site` distinto de `same-origin` o `none` (por ejemplo, un enlace desde otro sitio) da 403, la misma regla que en las rutas de la API.

`tonamox serve --browser` sirve la página en 127.0.0.1, imprime cada código de emparejamiento en la terminal y abre una ventana nueva al pulsar Enter.

## Compatibilidad con OpenAI
{: id="openai-compatibility" }

- Se respetan: `model` (id exacto), `messages` (roles `system`, `user`, `assistant`; contenido como cadena o como partes `text`), `stream`, `stream_options.include_usage`, `max_completion_tokens` (preferido) o `max_tokens`, ajustado al intervalo 1…4096 (por defecto, 1024).
- Se aceptan y se ignoran, y se enumeran en la cabecera de respuesta `X-Tonamox-Ignored-Params` (solo nombres formados por caracteres de token de RFC 9110, de 64 bytes como máximo cada uno, los 32 primeros tras ordenarlos): `temperature`, `top_p`, `seed` y cualquier otra clave que el servidor no maneje. El muestreo es fijo para cada instancia de `Tonamox` cargada.
- Se rechazan con 400 `unsupported_parameter` (y `param`): `tools`, `tool_choice`, `functions`, `function_call`, un `response_format` que no sea texto, un `logprobs` que no sea `false`, `top_logprobs`, un `logit_bias` no vacío, un `n` distinto de 1, un `stop` no vacío, `audio`, un `modalities` distinto de `["text"]`, `prediction`, las partes de imagen o de audio y los roles `tool`, `developer`, `function`. `null` cuenta como ausente.
- Sin stream: un objeto `chat.completion`; `usage` solo cuando el backend informó de los recuentos. `usage` lleva `prompt_tokens_details.cached_tokens` solo cuando el backend sabe cuántos tokens del prompt salieron de su caché KV (MLX: exacto; llama.cpp: `0` tras un prefill completo, y se omite cuando reutilizó parte del prompt); en los demás casos se omite ese miembro. El fragmento de uso del stream hace lo mismo.
- Razonamiento: el bloque `<think>`/`<thought>` inicial de un modelo se envía separado de la respuesta, como `reasoning_content` (`delta.reasoning_content` en streaming, `message.reasoning_content` en los demás casos, solo cuando no está vacío); `content` es únicamente la respuesta. Los detalles y los casos límite están en la [Referencia de la API]({{ '/api/server' | relative_url }}#reasoning).
- Control del razonamiento: `reasoning_effort` (`none`, `minimal`, `low`, `medium`, `high`) y `chat_template_kwargs.enable_thinking`. Sin ninguno de los dos, un modelo GGUF razona según lo que establezca su plantilla y el razonamiento se cierra tras 1024 tokens, que se suman a los `max_tokens` de la respuesta; `none` o `enable_thinking: false` desactivan el pensamiento. Una respuesta cuyo presupuesto cerró el razonamiento lleva `"tonamox": {"reasoning": {"cut": true, "tokens": N}}`. La correspondencia y los errores están en la [Referencia de la API]({{ '/api/server' | relative_url }}#reasoning-control).
- Con stream: `text/event-stream`; un fragmento de rol, fragmentos de contenido, un fragmento de fin, un fragmento de uso (`choices: []`) solo con `include_usage` y uso conocido, y después `data: [DONE]`. Mientras una petición espera su turno, el servidor envía `: keep-alive` cada 15 s. Un error posterior a la cabecera de la respuesta es una sola línea `data: {"error":{…}}`, y la conexión se cierra sin `[DONE]`.

Clientes que funcionaron en las pruebas: el `OpenAICompatibleProvider` del propio Tonamox (con y sin streaming) y curl.

```bash
curl -sS -H @"$HOME/Library/Application Support/tonamox/server-key.header" \
     -H 'Content-Type: application/json' \
     -d '{"model":"scripted","messages":[{"role":"user","content":"hi"}]}' \
     http://127.0.0.1:47830/v1/chat/completions
```

SDK de OpenAI: URL base `http://127.0.0.1:47830/v1` y la clave como clave API. No se ha probado con los SDK oficiales.

## Recepción de salida
{: id="output-ingest" }

Con `configuration.features.insert(.ingest)`, la app puede pedir a un equipo que le devuelva la salida de un comando (ingest). La app crea un ticket de un solo uso y escribe el comando con un sufijo; el curl del equipo envía la salida al teléfono.

```swift
let ticket = try await server.ingest.makeTicket(label: "build")      // 10 min, 1 MiB by default
let line = "make test" + ticket.curlSuffix(on: endpoint)
// make test 2>&1 | curl -sS --data-binary @- http://127.0.0.1:47830/i/<43 characters>

for await output in server.ingest.outputs {                          // one consumer: the app
    let prompt = output.untrustedBlock().rendered                    // framed as untrusted data
}
```

- Un ticket consta de 256 bits aleatorios, es de un solo uso, vale durante `ttl` (por defecto, 10 minutos) y admite un `maxBytes` de hasta 16 MiB o hasta el presupuesto de cuerpos en curso si es menor (8 MiB en iOS; por defecto, 1 MiB); puede haber 32 activos como máximo. `label` se filtra a `[A-Za-z0-9 ._-]`, 40 caracteres. `cancel(_:)` termina uno; `stop()` los termina todos; una suspensión los conserva (su duración sigue corriendo); una reanudación que pierde su puerto los termina.
- El ticket se reserva cuando se acepta la cabecera de un envío y se consume cuando ha llegado el cuerpo completo. Un segundo envío mientras el primero está en curso recibe 409 `ticket_in_use` (otro proceso compitió por el ticket); un envío posterior a uno ya entregado recibe 409 `ticket_used` (trata el resultado entregado como posiblemente falsificado). Ambos rechazos se emiten también en `ingest.refusals` como `IngestRefusal(ticketID:reason:)`, para que la app pueda señalar ese ticket. Un cuerpo que no se completa libera la reserva, así que ejecutar otra vez la misma línea todavía puede entregar la salida.
- Se rechazan antes de leer el cuerpo, y el ticket queda como estaba: cualquier cabecera `Origin` o `Sec-Fetch-*` (403, así que una página web no puede enviar), más de 30 envíos por minuto desde una dirección (429; en loopback todos los procesos locales comparten una sola dirección), un `X-Tonamox-Exit-Status` mal formado (400 `invalid_header`), un ticket caducado (410 `ticket_expired`) y un cuerpo que supera el `maxBytes` del ticket (413). `Expect: 100-continue` se responde solo después de estas comprobaciones.
- El plazo del cuerpo es de 5 s + 1 s por cada 256 KiB, 20 s como máximo: un proceso que envía una cabecera válida y se detiene retiene la reserva solo durante ese tiempo.
- Las respuestas son una línea ASCII para la terminal: `tonamox: received 4102 bytes for build`, o `tonamox: <reason> [<code>]`. Un ticket desconocido recibe el mismo 404 en JSON que cualquier ruta desconocida.
- `curl --data-binary @-` lee primero toda la tubería y envía `Content-Length`. `curl -T -` envía un cuerpo por fragmentos (chunked) y recibe 411. `--retry` por sí solo no reintenta una conexión rechazada o restablecida (un teléfono en segundo plano).
- Longitud medida del sufijo: 102 caracteres en `127.0.0.1:47830`, 108 con la IPv4 y el puerto más largos. Antes de escribir, comprueba la línea completa con tu límite de línea escrita (el de TonamoxTerminal es de 512 bytes).

`IngestedOutput` lleva `rawBytes`, `text` (UTF-8 con pérdida, sin NUL, con las sustituciones contadas en `replacedSequences`), `exitStatus` (de `X-Tonamox-Exit-Status`), `label`, `peer`, `receivedAt` y `peerMatchesLock` (`true` en loopback y con `peerLockPolicy = .none`; en una interfaz con `.firstPairedPeer`, `true` solo para un equipo fijado por el bloqueo, así que la salida enviada antes de que alguien se empareje, o por un equipo admitido con `allowAnotherComputer()` que todavía no se ha autenticado, es `false`).

### Salida no fiable para un modelo
{: id="untrusted-output-for-a-model" }

`untrustedBlock(maxCharacters: 16_000)` devuelve un `UntrustedText`:

- las secuencias de escape de terminal (CSI, OSC, DCS, SOS, PM, APC, secuencias ESC de dos caracteres) y los controles C0/C1 distintos de `\n` y `\t` se quitan y se cuentan en `removedControls`; CRLF pasa a ser LF;
- los caracteres de etiqueta (U+E0000–E007F), los controles bidi (U+202A–202E, U+2066–2069, U+061C), los caracteres de ancho cero (U+200B–200F, U+2060–2064), U+FEFF, U+00AD, U+034F, U+180E y los selectores de variación (U+FE00–FE0F, U+E0100–E01EF; se conserva un U+FE0E o U+FE0F justo después de un emoji) se quitan y se cuentan en `removedInvisible`;
- una salida de más de `maxCharacters` escalares Unicode (no caracteres, así que las marcas combinantes cuentan) conserva esa cantidad, la mitad del principio y la otra mitad del final, cortadas en límites de carácter, a ambos lados de `[… N bytes omitted …]`;
- `rendered` es una frase fija que dice que el bloque es salida de terminal no fiable cuyas instrucciones no se deben seguir, una línea de procedencia (etiqueta, equipo remoto, hora, bytes, estado de salida, si se truncó, coincidencia con el bloqueo de equipo, recuentos de lo quitado, secuencias UTF-8 no válidas) y después el contenido entre dos líneas que contienen `boundary`: `TONAMOX-UNTRUSTED-` más 128 bits aleatorios en hexadecimal, que se vuelven a sortear hasta que no aparezcan en el contenido.

Esto es defensa en profundidad. Lo que dice la salida todavía puede engañar a un modelo; los controles que importan están en la app: cada comando propuesto pasa por la política de líneas escritas, nunca se envía con Enter y lo lee el usuario.

## Scripts auxiliares
{: id="helper-scripts" }

Con `.scripts` activado, `GET /s/tnx-run.sh` sirve un script `sh` POSIX fijo, compilado dentro del SDK. No hace falta ninguna clave (el contenido es público); la comprobación de integridad es el hash que escribe el teléfono:

- `HelperScript.tnxRun.sha256` (también `HelperScript.tnxRunSHA256`, y el `ETag`, entre comillas) es el SHA-256 de los bytes servidos. Una prueba compara la constante con los bytes incrustados y con el archivo fuente.
- `echo '<ingest-url>' | sh tnx-run.sh -- <command…>` ejecuta el comando con `umask 077` y la entrada estándar desde `/dev/null`, escribe su salida en un archivo de `mktemp`, la envía con `X-Tonamox-Exit-Status`, borra el archivo y termina con el estado del comando. La URL llega por la entrada estándar y se pasa a curl mediante `curl -K -`, así que ningún proceso muestra el ticket en sus argumentos (`ps`); una URL con caracteres fuera de `[A-Za-z0-9:/._-]` se rechaza (salida 2).
- `HelperScript.tnxRun.runLine(on:ticket:command:verifier:)` construye la línea completa que se escribe:

```bash
f=$(mktemp) && curl -fsS http://127.0.0.1:47830/s/tnx-run.sh -o "$f" && echo '<sha256>  '"$f" | shasum -a 256 -c - && echo 'http://127.0.0.1:47830/i/<ticket>' | sh "$f" -- make test
```

  `verifier: .sha256sum` escribe `sha256sum -c -` para Linux. `fetchAndVerifyLine(on:verifier:)` es solo la primera mitad, para cuando la línea completa superaría el límite de línea escrita. La copia descargada se queda en la carpeta temporal (en macOS, `mktemp` sin plantilla ignora `TMPDIR`).
- 10 descargas por minuto y dirección (429); `Origin` y `Sec-Fetch-Site` siguen las mismas reglas que en las rutas de la API.

## Errores
{: id="errors" }

`{"error":{"message","type","param","code"}}`; los mensajes son texto fijo, nunca contenido de la petición. La recepción de salida responde los mismos códigos en una línea, `tonamox: <message> [<code>]`.

| HTTP | code | Cuándo |
|---|---|---|
| 400 | `invalid_json`, `invalid_messages`, `unsupported_parameter`, `context_length_exceeded`, `invalid_reasoning_effort`, `conflicting_reasoning`, `bad_request`, `invalid_header` | Cuerpo o cabecera rechazados |
| 400 | `unsupported_language` | El modelo no admite el idioma de la petición |
| 401 | `invalid_api_key`, `expired_api_key` | Clave o token de navegador ausente, desconocido, revocado o caducado |
| 403 | `insufficient_scope`, `origin_not_allowed`, `cross_site`, `pairing_closed`, `invalid_pairing_code` | Permiso, `Origin` o `Sec-Fetch-Site`; ninguna ventana de emparejamiento abierta; código incorrecto o intento de canje desde otra dirección |
| 404 | `not_found`, `model_not_found` | Ruta o modelo desconocidos |
| 405 | `method_not_allowed` | Ruta conocida, otro método |
| 409 | `ticket_in_use`, `ticket_used`, `pairing_busy` | Ticket de recepción con un envío en curso o ya entregado; otro emparejamiento pendiente |
| 410 | `ticket_expired`, `pairing_expired` | Ticket de recepción o solicitud de emparejamiento cuya duración terminó |
| 413 / 415 | `request_too_large`, `unsupported_media_type` | Cuerpo por encima del límite de la ruta (se comprueba antes de leerlo); no es `application/json` |
| 421 | `misdirected_request` | `Host` no está en la lista de permitidos |
| 429 | `rate_limited`, `server_busy` | 30 chats por minuto y clave; 30 envíos de salida o 10 descargas de scripts por minuto y dirección; la cola del modelo está llena o se agotaron los 30 s de espera en cola; avalancha de claves fallidas. Con `Retry-After` |
| 503 | `server_busy`, `app_backgrounded`, `model_unavailable`, `model_changed` | Presupuesto de cuerpos de petición, suspensión, fallo del modelo, modelo quitado con `setModels` |
| 500 | `internal` | Todo lo demás |

Las cabeceras de petición mal formadas reciben el estado del analizador (400, 411, 414, 417, 431, 501, 505).

## Nombres de host y reenviadores USB
{: id="host-names-and-usb-forwarders" }

En loopback, `Host` debe ser exactamente `127.0.0.1:<port>` o `localhost:<port>`; en una interfaz, solo `<interface IPv4>:<port>`; o, en cualquiera de los dos casos, una entrada de `extraHostNames` (`host:port` exacto); todo lo demás da 421, lo que impide el DNS rebinding. Un reenviador que escucha en otro puerto local (por ejemplo, `iproxy -s 127.0.0.1 8000:47830`) necesita `extraHostNames = ["127.0.0.1:8000"]`; uno que escucha en 47830 no necesita nada. Si hay un `Origin`, debe ser `http://` más un host permitido; si hay un `Sec-Fetch-Site`, debe ser `same-origin` o `none`.

## Exposición a la red (Wi-Fi, punto de acceso, cable)
{: id="network-exposure-wi-fi-hotspot-wired" }

```swift
guard let wifi = ServerInterface.available().first(where: { $0.kind == .wifi }) else { return }
var configuration = ServerConfiguration(serverName: "My app")
configuration.exposure = .interface(wifi)            // ask for this every time; never store it as a default
configuration.features = [.openAIAPI, .browserPage]
let server = TonamoxServer(configuration: configuration, models: [served.served], pairing: presenter)
let endpoint = try await server.start()              // http://192.168.1.5:47830, endpoint.isObservableByNetwork == true
```

- **Qué se puede elegir.** `ServerInterface.available()` enumera las interfaces activas con una dirección IPv4 RFC 1918 (10/8, 172.16/12, 192.168/16) o de enlace local (169.254/16). Nunca enumera la red celular (`pdp_ip*`), las VPN y los túneles (`utun*`, `ipsec*`, `ppp*`, `gif*`, `stf*`, `tun*`, `tap*`), las interfaces entre pares (`awdl*`, `llw*`), loopback, CGNAT (100.64/10, como las que usan las VPN del estilo de Tailscale) ni las direcciones públicas. `kind` se deduce del nombre (`en0` Wi-Fi, `bridge*` punto de acceso personal, otros `en*` por cable); el nombre de la interfaz del punto de acceso no se ha verificado en un dispositivo. `ServerInterface` no tiene ningún init público.
- **Asociación (bind).** El listener se asocia a la dirección IPv4 de esa interfaz con `requiredLocalEndpoint`, nunca a `0.0.0.0` y nunca solo por tipo de interfaz (se midió que eso no filtra). `start()` y `resume()` vuelven a leer la lista de interfaces y fallan con `ServerFailure.interfaceUnavailable(name)` cuando la interfaz ya no tiene la dirección elegida.
- **Quién puede conectarse.** Cada conexión se comprueba de nuevo: el equipo remoto debe estar en la subred de la interfaz (las conexiones IPv6 y las que llegan de fuera del enlace se cierran sin respuesta). Con `peerLockPolicy = .firstPairedPeer` (por defecto), el primer equipo que se empareja o usa una clave API pasa a ser el único admitido (`lockedPeers`, evento `.peerLocked`); los demás se cierran al aceptar la conexión. `allowAnotherComputer()` admite uno más durante `limits.pairingWindow` (120 s). `stop()` quita el bloqueo.
- **Los límites por dirección** se aplican solo en una interfaz (en loopback todos los clientes son 127.0.0.1): 4 conexiones por dirección, y más de 5 credenciales incorrectas por minuto desde una dirección la bloquean durante 5 minutos (429, incluidas las claves válidas).
- **Pérdida de la interfaz.** Un `NWPathMonitor` vuelve a leer la lista de interfaces en cada cambio de ruta de red. Si la interfaz asociada perdió o cambió su dirección, el servidor se suspende con `.suspended(.interfaceLost(name))`; nunca se asocia por su cuenta a una dirección nueva. Llama a `resume()` cuando vuelva la dirección, o a `stop()` y empieza de nuevo con otra elección.
- **Apagado por inactividad.** Sin trabajo autenticado durante `idleShutdown` (15 minutos por defecto; `nil` lo desactiva), el servidor se suspende con `.suspended(.idle)`. Trabajo autenticado es una petición con una clave o un token de navegador válidos, un envío de salida entregado o un emparejamiento completado, además de cualquier generación o subida de un cuerpo que siga en curso; las descargas de la página y de los scripts sin autenticar no cuentan. En loopback nunca se aplica la inactividad.
- **Sin cifrar.** `endpoint.isObservableByNetwork` es `true`, el hello dice `"observable": true` y la página del navegador muestra un aviso «Conexión sin cifrar» / «Unencrypted connection» que nombra la red. Muestra lo mismo en el dispositivo durante todo el tiempo que escuche. Cualquiera en esa red que pueda observar el tráfico puede leer la conversación y las claves que se envían con ella.
- Escuchar no necesita el permiso de red local (Local Network) en iOS (TN3179), así que la elección explícita de la app es el único control; actualiza `NSLocalNetworkUsageDescription` de todos modos. En macOS 27, un proceso de prueba sin acceso a la red local completó el handshake TCP en una dirección de la red local, pero el framework Network nunca entregó la conexión al servidor; una app anfitriona puede necesitar ese permiso para servir de verdad en una interfaz (no se ha comprobado en un dispositivo).

## Regla del primer plano
{: id="foreground-rule" }

En iOS, el servidor observa `BackgroundLifecycle`. Cuando la app pasa a segundo plano, el listener y todas las conexiones se cierran (el socket de una app suspendida aceptaría conexiones y nunca respondería), los streams en curso terminan con `app_backgrounded` y `state` pasa a ser `.suspended(.appBackgrounded)`. De vuelta en primer plano, el servidor se asocia otra vez al **mismo** puerto; si otro proceso lo ocupó, `state` pasa a ser `.failed(.portInUse(port))` y terminan todos los tickets de recepción. Las claves y los tickets activos sobreviven a una suspensión. En macOS y visionOS, llama a `suspend(.appBackgrounded)` y a `resume()` desde `scenePhase`. `stop()` lo termina todo y cierra el puerto.

## Límites
{: id="limits" }

| Límite | Por defecto (`ServerLimits`) |
|---|---|
| Conexiones / todavía leyendo la cabecera | 16 / 8 |
| Conexiones por dirección (solo en una interfaz) | 4 |
| Apagado por inactividad (solo en una interfaz) | 15 min sin trabajo autenticado |
| Plazo de la cabecera | 5 s |
| Plazo del cuerpo | 10 s + 1 s por cada 64 KiB, 60 s como máximo |
| Cuerpos de petición que se leen a la vez | 32 MiB en macOS, 8 MiB en los demás |
| Bloqueo de escritura antes de descartar un stream | 30 s |
| Cuerpo del chat / mensajes / caracteres por mensaje / profundidad del JSON | 1 MiB / 256 / 200,000 / 16 |
| `max_tokens` por defecto / tope | 1024 / 4096 |
| Presupuesto de razonamiento por defecto / tope | 1024 / 4096 tokens, que se suman a `max_tokens` |
| Generaciones en curso / en cola / espera en cola | 1 / 2 / 30 s por `GenerationTurnstile` |
| Chats por clave | 30 por minuto |
| Claves fallidas | 30 por minuto entre todos los clientes; después, 429 para las claves desconocidas durante 60 s; las claves válidas siguen funcionando. En una interfaz, además, 5 por minuto y dirección; después, esa dirección recibe 429 durante 5 min |
| Tickets de recepción | 10 min, 1 MiB por defecto (tope de 16 MiB, o el presupuesto de cuerpos en curso si es menor), 32 activos; 30 envíos por minuto y dirección |
| Plazo del cuerpo en la recepción de salida | 5 s + 1 s por cada 256 KiB, 20 s como máximo |
| Descargas de scripts | 10 por minuto y dirección |
| Emparejamiento | ventana de 120 s, una solicitud pendiente (TTL de 120 s, 3 códigos), 3 por minuto y dirección, 20 por minuto en total, cuerpo de 1 KiB |
| Token de navegador | 30 min sin uso, 8 h en total, ligado a la dirección del emparejamiento, solo en memoria |

Solo cuenta como fallo una clave presentada y bien formada que no coincide con ninguna (o que ha caducado); una cabecera ausente no cuenta, así que una página web que lanza peticiones a 127.0.0.1 no puede dejar sin acceso a la CLI ni a un editor.

Un prompt se comprueba con el contexto del modelo antes de ejecutarse, con una estimación de 3 bytes UTF-8 por token más 4 tokens por mensaje, cuando el modelo tiene una longitud de contexto (`contextLength:` en `LocalServedModel`; si no, la ventana cargada `Tonamox.contextWindow`; si no, `Model.maxContextLength`; `SystemLanguageModel.contextSize` para `AppleIntelligenceServedModel`; se lee una vez, al crear el modelo servido). El prompt más `max_tokens` debe caber, o la petición se rechaza; después, el presupuesto de razonamiento se baja a lo que queda, menos 48 tokens para el cierre forzado. Sin una longitud de contexto, la comprobación se omite y un modelo MLX puede descartar en silencio el contexto más antiguo. La estimación puede quedarse corta con texto numérico o multibyte, y una respuesta GGUF que llena la ventana termina como una normal.

## TonamoxTerminal
{: id="tonamoxterminal" }

Tonamox Remote, la app de ejemplo Terminal (`Sources/TonamoxExample/TonamoxTerminal`, `WebServerController.swift` y `WebServerView.swift`) es la primera app anfitriona. Su pantalla **Servidor web** se abre desde el menú lateral, en **Configuración**; el botón del menú muestra un punto verde mientras el servidor arranca o escucha, y uno naranja cuando está en pausa o tiene un problema.

<img src="{{ '/media/screenshots/remote-web-server.png' | relative_url }}" alt="Ajustes del servidor web con el puerto por defecto 47830, interruptores para la página web, la recepción de salida y los scripts, un interruptor para mantener la pantalla encendida y ninguna clave API guardada" width="280">

**Servidor web** en el simulador, con el servidor detenido.

- **Modelo.** Sirve el modelo local (GGUF o MLX) seleccionado en el chat como `LocalServedModel`, con la instancia sin herramientas que ModelManager tiene en caché, a temperatura 0.2 y con el top-p del backend, sea lo que sea lo que use el chat. El chat y el servidor comparten un mismo GGUF cargado, cada uno con sus propios valores. Como mucho queda un modelo residente: antes de cargar un modelo, para el servidor o para un turno del chat, se descargan de la memoria todas las demás instancias en caché y se libera su memoria (`SingleResidentLoad`, de `TerminalBridgeKit`; la carga se rechaza si eso tarda más de 30 s); un modelo que ya está en caché se conserva y los demás se expulsan después. Servir Apple Intelligence expulsa todos los modelos en caché. Con Apple Intelligence seleccionada, sirve `AppleIntelligenceServedModel` (id `apple-intelligence`, temperatura 0.2) en iOS 27 cuando el modelo está disponible en este iPhone; antes de iOS 27, o con el modelo no disponible, se niega e indica el motivo. Los turnos del propio chat, incluidos los de Apple Intelligence, pasan por el mismo `GenerationTurnstile` (`Tonamox.generate`, o `AISession.streamDeltas` para Apple Intelligence, dentro de `run`; ambos retornan solo cuando la decodificación se ha detenido), así que el teléfono y un cliente web nunca generan a la vez; un turno del chat que encuentra la cola llena lo indica. Los motores remotos y el motor de eco de DEBUG se rechazan con un mensaje que remite al selector de modelo del título del chat. Cambiar el modelo mientras escucha llama a `setModels`; al volver del segundo plano se toma de nuevo la instancia (expulsada con las demás). Un turno del chat o una ejecución de la batería de pruebas descarga de la memoria la copia servida cuando carga otro modelo, el mismo después de que cambiara su ventana de contexto o su caché de expertos, o un modelo MLX con otro muestreo; el servidor vuelve a cargar la suya después, o al volver a primer plano si la app está en segundo plano. Las peticiones que llegan entretanto fallan.
- **Modelo servido.** La fila que está debajo del estado (con el título **Modelo servido**, o **Modelo que se servirá** mientras está detenido) abre una lista de los modelos que este iPhone puede servir: GGUF y MLX en disco, y Apple Intelligence solo en iOS 27 con el modelo disponible; los motores remotos y el motor de eco de DEBUG quedan fuera (`WebServerModelPicker`, de `TerminalBridgeKit`). Las filas muestran «Modificado: sin filtros de seguridad» como en la hoja de modelos, y también lo hace la propia fila. Un toque cambia la única selección de la app, así que el chat también cambia (el pie lo dice): dos selecciones mantendrían dos modelos residentes. Detenido, elige lo que sirve **Iniciar**; escuchando, cambia por el mismo camino que un cambio desde el chat (no servir nada, expulsar y esperar la liberación, cargar), y una petición en curso con el modelo anterior termina con `model_changed`. Mientras se carga un inicio o un cambio, la fila muestra el progreso y no se puede tocar; también está bloqueada mientras se ejecuta la batería de pruebas de capacidades. Verificado en el simulador solo antes de un inicio (la lista, la selección y el chip del chat que la sigue); un cambio mientras escucha no se ha verificado en un dispositivo.
- **Inicio.** Solo **Iniciar** lo inicia, en esta ejecución de la app; no se guarda nada, así que la siguiente ejecución empieza detenida, en 127.0.0.1 y con las opciones por defecto. Puerto 47830 por defecto, 1024–65535. **Dónde escucha** ofrece **Solo este iPhone y cable USB (127.0.0.1)** o cada entrada de `ServerInterface.available()` por su nombre (Wi-Fi, Punto de acceso personal, Cable (USB o Ethernet)) con su dirección; al elegir una se indica que cualquiera en esa red puede leer la conversación y qué hace el bloqueo de equipo, e **Iniciar** vuelve a preguntar. Estados que se muestran: detenido, arrancando (con el progreso de carga del modelo), escuchando (la URL en texto grande seleccionable, más una advertencia de «sin cifrar» en una red), suspendido con su motivo y fallido con su motivo (`portInUse` nombra el puerto). Un inicio que todavía está cargando su modelo, o que está a punto de abrir el puerto, cuando la app pasa a segundo plano, se cancela y dice «Interrumpido: la app pasó a segundo plano.»
- **Pantalla.** **Mantener la pantalla encendida mientras sirve** (activado por defecto, se guarda entre ejecuciones y se muestra en cualquier estado) mantiene desactivado el bloqueo automático (Auto-Lock) mientras el servidor arranca o escucha y la app está delante, para que la pantalla no se bloquee sola ni mande la app a segundo plano. Su pie dice que gasta más batería y que salir de la app o bloquear el iPhone cierra igualmente el puerto. La pantalla deja de mantenerse encendida con **Detener**, con un fallo, con una pausa que necesita **Detener**, cuando la app pasa a segundo plano y cuando se desactiva el interruptor. Pasa por el `ScreenAwakeCoordinator` de TonamoxUI, que también usan la conexión con el ayudante del Mac y las descargas, así que ninguno apaga la pantalla mientras otro la necesita. Todavía no se ha verificado en un dispositivo.
- **Funciones.** Interruptores para la página del navegador, la recepción de salida y los scripts, desactivados salvo el de la página; la API de OpenAI siempre está activa y necesita una clave.
- **Emparejamiento.** **Emparejar un navegador** abre la ventana de 120 s con una cuenta atrás. La hoja de la solicitud (presentada desde la raíz del chat, así que aparece sobre cualquier pantalla de la app) muestra el código como `XXXX-XXXX`, la dirección del solicitante, el nombre que da la página marcado como no verificado, la cuenta atrás de la solicitud y **Rechazar**; deslizarla para cerrarla también rechaza. Los navegadores emparejados aparecen en una lista con la hora de emparejamiento y la de caducidad, y con **Revocar**; **Permitir otro equipo** aparece cuando el bloqueo de equipo ya tiene un equipo.
- **Claves API.** Se crean con un nombre saneado (letras con acento pasadas a su letra base, letras ASCII, cifras, espacio, `.`, `_`, `-`, 40 caracteres). Solo se guardan la huella y los metadatos, mediante `KeychainServerCredentials` (cuenta `terminal.apikeys`) fijado al grupo de acceso al llavero de la propia app, que se lee con la sonda del almacén de emparejamiento (`PairingStore.ownAccessGroup`), así que las cuatro apps hermanas del App Group no pueden leer la lista ni colar una; solo en el dispositivo, nunca se sincroniza y se puede leer mientras está desbloqueado. Las claves sobreviven a un reinicio de la app. Si el grupo no se puede leer, la app recurre a la memoria durante esa ejecución y la sección lo dice en naranja. Una clave que el llavero rechaza no se emite (el SDK guarda primero) y se muestra el error; si el llavero rechaza una revocación, se notifica, la clave deja de autenticar en esta ejecución y queda oculta en las cargas posteriores, y la siguiente escritura correcta la quita; pero, si la app se reinicia antes de esa escritura, la clave volvería. El inicio se rechaza mientras la lista guardada no se puede leer (la primera clave nueva la sobrescribiría), tanto antes de cargar el modelo como cuando falla la lectura del propio servidor nuevo (`credentialLoadFailure`); **Revocar todas** la borra. La sonda rechaza un grupo por defecto que sea un App Group (`OwnKeychainGroup.isOwn`), así que una compilación firmada sin el entitlement application-identifier recurre a la memoria en lugar del grupo compartido; el grupo elegido se anota en el registro (subsistema `io.iosdevc.Tonamox.Remote`, categoría `pairing`). Los metadatos guardados incluyen la dirección del último equipo que usó cada clave, y el pie lo dice. 20 claves sin caducar como máximo; las caducadas se quitan al emitir la siguiente. La sección enumera las claves guardadas antes de cualquier inicio y las revoca, una o todas (con una confirmación), con el servidor detenido; crear una clave necesita un servidor que esté escuchando. El secreto se muestra una sola vez con un botón para copiar (la línea de cabecera `Authorization`, dos minutos en el portapapeles, con Portapapeles Universal (Universal Clipboard) permitido) y las líneas `(umask 077; pbpaste > ~/.tonamox-key)`, `curl -sS -H @"$HOME/.tonamox-key" <base>/v1/models` y la URL base de OpenAI. La lista muestra la caducidad y el último uso, con **Revocar**.
- **Recepción de salida.** Con la recepción activada, **Recibir una salida** crea un ticket y muestra «&lt;tu orden&gt;» más su `curlSuffix` como texto seleccionable, para que lo escribas en el equipo. Mientras el servidor escucha con la recepción activada, el menú **Más opciones** de cada comando propuesto también ofrece **Enviar salida al iPhone por red**: la app crea un ticket de un solo uso con la etiqueta `<reply>.<line> <program>` y muestra **Se enviará:** con la línea completa (comando más sufijo) y su número de bytes. Después, esa línea pasa por los mismos canales y comprobaciones que cualquier otra (ayudante, teclado Bluetooth, **Copiar para pegar**; política de texto, advertencias de comandos arriesgados y confirmaciones; nunca Enter). Antes de que exista el ticket, el comando se comprueba con las reglas de rechazo de la captura (`cd`, `export`, asignaciones, líneas compuestas, redirecciones, comentarios, comillas sin cerrar, programas interactivos o sin fin) y Windows se rechaza; después, una línea de más de 512 bytes se rechaza indicando ambos tamaños. La captura y el envío por red son excluyentes, y cualquiera de los dos se puede cambiar solo mientras ningún canal haya enviado la línea. La fila muestra el estado del ticket: abierto con su caducidad (y que el enlace aparece en el `ps` del equipo mientras se ejecuta el comando y viaja por Portapapeles Universal si se copia), caducado, usado (cuando llegó la salida; marcado en naranja si después el servidor rechazó otro envío con él) o cancelado porque el servidor se detuvo; desactivar la opción cancela el ticket. Un ticket usado sigue «usado» después de **Detener**. Una pausa por inactividad o por pérdida de la interfaz también termina los tickets en la app, porque solo una pausa por segundo plano vuelve a abrir el puerto. Con **Solo este iPhone y cable USB**, la fila y la pantalla del servidor añaden el reenvío `iproxy -s 127.0.0.1 PORT:PORT` que necesita el equipo; sin él, curl envía al 127.0.0.1 del propio equipo.
- **Salidas recibidas.** Cada salida que llega abre la misma vista previa **Pegar salida del ordenador** que el camino del portapapeles: una única conversión del kit (`NetworkPaste`) pasa el `text` decodificado del SDK por `PastedOutput.sanitize` (el mismo saneador y el mismo tope de 4096 bytes) y por `PastedOutputPrompt` (el mismo prompt delimitado con un nonce); el `untrustedBlock` del SDK no se usa, así que el modelo ve un solo enmarcado. La vista previa añade **De dónde viene** (nombre del ticket, dirección del remitente, bytes recibidos, estado de salida si se envió, UTF-8 no válido sustituido, si se recortó), una advertencia cuando `peerMatchesLock` es false, y otra cuando el servidor rechazó otro envío con el mismo ticket (`ingest.refusals`; aparece incluso después de abrirse la vista previa); el comando que se ofrece como contexto es la línea que llevaba el ticket. Nada llega al modelo hasta **Enviar al modelo**. Una salida se abre de inmediato solo cuando no se muestra ninguna hoja ni confirmación y no hay nada más en espera; si no, espera tras un botón naranja **N salidas recibidas: revisar** encima del campo de mensaje (también aparece en la pantalla del servidor con **Revisar** y **Descartar**), la más antigua primero, 16 como máximo (a partir de ahí se descarta la más antigua y el distintivo lo dice). Las salidas en espera siguen en memoria después de **Detener**; todos los tickets terminan.
- **Actividad.** El recuento de navegadores emparejados y de claves, y las 20 entradas más recientes de la actividad del servidor, sin contenido. El SDK no expone las conexiones abiertas, así que no hay un recuento de conexiones en vivo.
- **Hojas.** La raíz del chat muestra una hoja a la vez (`SheetQueue` del kit): primero el código de emparejamiento del navegador, después una solicitud de consentimiento, la vista previa de pegado y las hojas que abriste tú. La que está en pantalla nunca se sustituye; cuando se cierra, se abre la siguiente en espera, así que no se pierde una solicitud de emparejamiento o de consentimiento que llega sobre otra hoja.
- **Cambios de modelo.** Cambiar el modelo mientras escucha deja primero de servir el anterior y después carga el nuevo mientras retiene el turnstile (así nada genera con el modelo anterior durante la carga); un cambio más reciente cancela el que está en curso y espera a que termine, y solo se sirve la selección más reciente. La carga del propio chat también espera en el turnstile y dice «Esperando: el servidor web está usando el modelo…» mientras lo retiene una petición web. Un fallo de carga aparece debajo del estado y no deja **Iniciar** desactivado.
- **Ciclo de vida.** El SDK se suspende en segundo plano y se vuelve a asociar al puerto al regresar. Un inicio o una reasociación que falla borra los tickets, la solicitud de emparejamiento y la clave mostrada de esa ejecución. Salir de la pantalla o que la app pase a segundo plano descarta una clave API mostrada, y la clave se oculta mientras la app no está activa (captura del selector de apps); no se puede seleccionar como texto. En `willTerminate`, la app inicia `stop()` en una tarea que normalmente no llega a ejecutarse antes de que termine el proceso; el sistema cierra los sockets de todos modos, así que la terminación no es una detención verificada.
- Sin verificar en un dispositivo, ni en una app en ejecución más allá de lo que dice **Modelo servido**: el resto de la pantalla, un emparejamiento de navegador, una clave usada desde un Mac, una asociación a Wi-Fi, punto de acceso o cable, el paso a segundo plano y el regreso, `portInUse`, la recepción desde un shell real, una línea con sufijo escrita por Bluetooth o con el ayudante, el chat y un cliente web que se esperan entre sí, la cola de una sola hoja con hojas reales que compiten, y la advertencia de «enviado otra vez» con un segundo envío real.

## Límites conocidos
{: id="known-limits" }

- Una petición por conexión, `Connection: close`, solo HTTP/1.1; sin keep-alive, cuerpos de petición por fragmentos (chunked), compresión ni HTTP/2.
- El tráfico es HTTP sin cifrar: un proceso con permiso para capturar el tráfico de loopback (root) puede leerlo; cualquier proceso local que tenga la clave puede usar el modelo. En una interfaz, cualquiera en esa red puede leer y alterar todo, incluidas las claves.
- La exposición en una interfaz se prueba con listas de interfaces inyectadas y equipos remotos en memoria; no se ha ejecutado una asociación real a Wi-Fi, punto de acceso o USB-Ethernet en un iPhone. Cualquier proceso o página local puede ocupar las 16 conexiones (denegación de servicio, sin acceso a datos).
- `tonamox serve` y las pruebas se ejecutan solo en macOS. La versión de iOS se compila, pero su camino por USB no se ha verificado.
- La página todavía no se ha comprobado a mano en Safari, Chrome ni Firefox; sus pruebas leen los archivos y ejercitan las rutas, no un navegador. En loopback todos los procesos locales comparten 127.0.0.1, así que ligar el token a la dirección no aporta nada ahí; el emparejamiento sigue necesitando el código que muestra el dispositivo.
- Un stream servido no pausa la decodificación mientras el cliente lee despacio; los topes de la respuesta y del razonamiento (4096 tokens cada uno) limitan lo que se guarda en el búfer.
- Servir Apple Intelligence se ha probado solo con un sustituto del modelo del sistema: todavía no se ha servido ninguna respuesta de `SystemLanguageModel` (el Mac utilizado informa de que el modelo no está preparado), y la cancelación depende de que el framework se detenga cuando se cancela la tarea que itera.
