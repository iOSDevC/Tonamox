---
layout: docs
title: CLI (tonamox)
description: "La herramienta de línea de comandos tonamox: un banco de pruebas de integración, sin interfaz gráfica, para las funciones híbridas, las herramientas nativas y el ML en el dispositivo, además del empaquetado para Homebrew."
lang: es
source_rev: 387d6e6455eb07c7b8aab614f3c9741dc2c38ec5
source_hash: 8a60635f5e451ce2
source_date: "2026-12-23"
search_exclude: true
---

# CLI — `tonamox`
{: .no_toc id="cli--tonamox" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Descripción general
{: id="overview" }

`tonamox` es una pequeña herramienta de línea de comandos para **macOS** que ejecuta sin interfaz gráfica las funciones híbridas y las herramientas nativas de Tonamox. Es útil como referencia de integración y como prueba de humo (smoke test) en CI.

Compílala desde el paquete, con Xcode 26.4 o posterior (enlaza `TonamoxImageGen`, que necesita el SDK 26.4). Esta rama necesita además un fork de LocalLLMClient que no está publicado, así que un clon nuevo todavía no compila: consulta [Compilar esta rama]({{ '/guide/installation' | relative_url }}#building-this-branch).

```sh
swift build -c release --product tonamox
# or
./scripts/build-cli.sh
```

## Comandos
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

- **`providers`** / **`tools`** / **`ocr`** / **`ml`** / **`models`** no necesitan ninguna clave ni descargar ningún modelo.
- **`ask`** necesita un llama-server / Ollama / Magnitude en ejecución, un proveedor en la nube indicado por su nombre y con clave, o `--base-url`; consulta [más abajo](#ask-a-bigger-model-tonamox-ask).
- **`imagegen`** imprime en la salida estándar (stdout) la ruta del PNG que escribió (`<dir>/image-<seed>-<UUID>.png`, por defecto en una carpeta temporal) y la semilla en la salida de error (stderr). El nombre cambia en cada ejecución, así que léelo de stdout. Por defecto usa `--model schnell` (un repositorio de acceso restringido), `--quantize 4` y 1024×1024, y `--lora` solo acepta archivos locales. `--width` y `--height` aceptan un múltiplo de 16 entre 256 y 2048. El prompt va primero.
  - **Códigos de salida.** 0 cuando se escribe la imagen, y con `--help`; 2 por un número incorrecto, un valor que falta, una opción desconocida o una palabra de más, antes de que mflux empiece; 1 por cualquier otro error, como que mflux no esté instalado o que falle una ejecución; 130 cuando la detienes.
  - **Ctrl-C** (o SIGTERM) detiene mflux y espera a que termine, hasta unos 5 segundos. Cerrar la ventana de la terminal no detiene mflux. Se probó enviando las señales a `tonamox` con un sustituto de mflux, no con la tecla ni con el mflux real.
  - mflux escribe el prompt, la semilla y las rutas de los LoRA dentro del PNG, y la CLI los deja ahí.

  Consulta [Generación de imágenes]({{ '/guide/imagegen' | relative_url }}).

## Preguntar a un modelo mayor (`tonamox ask`)
{: id="ask-a-bigger-model-tonamox-ask" }

```
tonamox ask "<prompt>" [--provider auto|local|openai|anthropic|gemini] [--model <id>]
         [--base-url <url>] [--max-tokens N]
```

`--provider` elige adónde va el prompt:

| `--provider` | Destino | Clave |
|---|---|---|
| `auto` (por defecto), `local` | Un `llama-server` en ejecución (`127.0.0.1:8080/v1`); si no, Ollama (`localhost:11434`); si no, Magnitude (`127.0.0.1:10100/inference/v1`); el modelo con el mayor contexto de entrenamiento (en Ollama, el primero de su lista) | ninguna |
| `openai` | `https://api.openai.com/v1`, modelo por defecto `gpt-4o` | `OPENAI_API_KEY`; si no, la cuenta del llavero `cloud.openai` |
| `anthropic` | Messages API de Anthropic, modelo por defecto `claude-sonnet-5-5` | `ANTHROPIC_API_KEY`; si no, la cuenta del llavero `cloud.anthropic` |
| `gemini` | El endpoint de Gemini de Google compatible con OpenAI (`https://generativelanguage.googleapis.com/v1beta/openai/`, en beta), modelo por defecto `gemini-3.5-flash-lite` | `GOOGLE_API_KEY`; si no, `GEMINI_API_KEY`; si no, la cuenta del llavero `cloud.gemini` |

- **`auto` nunca elige una API en la nube.** También omite los modelos en la nube de Ollama (`name:cloud`, que Ollama reenvía a `ollama.com`; `tonamox providers` los marca). Si no hay ningún modelo en ejecución en el equipo, termina con estado 1 y enumera las opciones (iniciar llama-server / Ollama / Magnitude, `--provider openai|anthropic|gemini` o `--base-url`).
- **`--model <id>`** sustituye al modelo por defecto. Con `auto` / `local` selecciona el servidor local que sirve ese modelo (`llama3` también coincide con el `llama3:latest` de Ollama) y falla si ninguno lo sirve.
- **`--base-url <url> --model <id>`** envía a cualquier otro servidor compatible con OpenAI (a la URL se le añade `chat/completions`; por ejemplo, `http://192.168.1.20:8080/v1`). `--model` es obligatorio: llama-server acepta cualquier id, otros servidores necesitan uno real. La clave, opcional, se toma de `AURA_API_KEY` (se envía como token Bearer). Un host de loopback, de red privada (`10.*`, `172.16–31.*`, `192.168.*`, IPv6 ULA), link-local, `localhost`, `*.local` o `*.home.arpa` cuenta como un equipo tuyo; cualquier otro host cuenta como nube. La comprobación solo mira el host, así que un servidor local que reenvía el modelo a otro sitio (un modelo `:cloud` de Ollama indicado con `--model`) sigue contando como local. `--base-url` no se puede combinar con `--provider openai|anthropic|gemini`, y `--provider local --base-url` solo acepta un host de la red local.
- **`--max-tokens N`** limita la respuesta (512 por defecto). En Gemini probablemente limita el pensamiento y la respuesta juntos (no se ha verificado), y en Gemini 3 o posterior el pensamiento no se puede desactivar.
- **`gemini`** no envía `temperature` (Google lo declaró obsoleto el 2026-07-21), y Tonamox no tiene un precio para él (el registro de costes anota sus llamadas con un coste desconocido). Cuando están definidas `GOOGLE_API_KEY` y `GEMINI_API_KEY`, prevalece `GOOGLE_API_KEY`, como en los SDK de Google. Con una clave del nivel gratuito, Google puede usar los prompts y las respuestas para mejorar sus productos, y revisores humanos pueden leerlos; las apps que se ofrecen en el EEE, el Reino Unido o Suiza solo pueden usar claves de pago.
- **`--provider copilot`** (o `github`) termina con estado 2 y una explicación: GitHub Copilot no tiene una API de chat oficial compatible con OpenAI (su SDK solo ejecuta sesiones de agente), y GitHub Models se retiró el 2026-07-30.

```sh
tonamox ask "Summarize RFC 9110 in one sentence" > answer.txt      # your llama-server / Ollama / Magnitude
tonamox ask "Review this function: …" --provider anthropic          # sends to Anthropic
tonamox ask "Translate to French: …" --provider gemini              # sends to Google's Gemini API
tonamox ask "Hello" --base-url http://192.168.1.20:8080/v1 --model qwen3-32b
```

La respuesta va a la salida estándar (stdout), así que se puede pasar limpia por una tubería. Antes de enviar el prompt a un destino en la nube, su nota de retención (los términos de uso de datos del proveedor, como los del nivel gratuito de Gemini) va a la salida de error (stderr) como `— <note>`. Después va un recibo, también a stderr: `— via <provider> · <model>[ · <in> in / <out> out][ · cached]`. Los recuentos de tokens aparecen cuando el servidor los comunica. La caché de respuestas vive en memoria, y cada `tonamox ask` es un proceso nuevo que envía una sola petición, así que la CLI nunca responde desde ella y `· cached` no aparece en la práctica. `tonamox ask --help` imprime las instrucciones de uso.

Para un destino en la nube, se aplica la redacción de datos sensibles a los secretos y la PII evidentes del prompt (correos electrónicos, claves API, tokens de acceso) antes de enviarlo (`redactPII: true`); un destino de la red local recibe el prompt tal cual. Las claves del llavero usan el servicio `dev.auralocal.remote` (`KeychainStore`). Códigos de salida: 0, correcto; 1, no hay destino o la petición falló; 2, un error de uso (falta el prompt, una opción o un proveedor desconocidos, un `--base-url` no válido o sin `--model`, opciones incompatibles entre sí). La elección en sí es `AskTargetResolver.resolve`, en `TonamoxCore`; consulta [Inferencia híbrida]({{ '/guide/hybrid' | relative_url }}).

{: .note }
> `tonamox ask` usaba GitHub Models hasta que GitHub lo retiró el 2026-07-30. `AURA_GITHUB_TOKEN`, `GITHUB_TOKEN` y la cuenta del llavero `cloud.github-models` ya no se leen.

## ML en el dispositivo (`tonamox ml`)
{: id="on-device-ml-tonamox-ml" }

Un subcomando por cada [herramienta de ML en el dispositivo]({{ '/guide/ml-tools' | relative_url }}). Los resultados van a stdout; las notas, los resúmenes y el registro de entrenamiento de Create ML van a stderr.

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

`language`, `entities` y `sentiment` leen la entrada estándar (stdin) cuando el texto es `-`. Los recuadros de las imágenes están normalizados a 0…1 con el origen en la esquina inferior izquierda, como los da Vision.

```sh
$ tonamox ml train-text expenses.csv --out Expenses.mlmodel --algorithm bert --holdout 0.2 --seed 7 2>/dev/null
/absolute/path/to/Expenses.mlmodel
$ tonamox ml classify-text Expenses.mlmodel "Pagué el taxi del hotel a la estación"
label  transport
1.00  transport
0.00  housing
0.00  food
```

El entrenamiento es reproducible: el mismo CSV y el mismo `--seed` dan la misma división de los datos, las mismas exactitudes y el mismo modelo.

## Compatibilidad de modelos (`tonamox models`)
{: id="model-compatibility-tonamox-models" }

Comprueba repositorios de Hugging Face con los runtimes que Tonamox fija (mlx-swift-lm 3.31.3, llama.cpp b13580) y con el presupuesto de memoria de un dispositivo; consulta [Buscar modelos compatibles]({{ '/guide/models' | relative_url }}#finding-compatible-models).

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

`--entry` imprime solo la entrada de `models.json` de un modelo que se puede ejecutar; `--json` imprime el informe completo, con un objeto `architecture` (capas, cabezas KV, ancho de cabeza, `kvLayers`, `experts`, contexto de entrenamiento) que se rellena aunque un bloqueo impida dar la entrada, y con el modo `gated` de Hugging Face. `--gguf <file>` lee la cabecera de ese GGUF en lugar de la cabecera de la cuantización completa más pequeña del nivel superior del repositorio. `--device` es por defecto `this-device` (consulta `tonamox models devices`); `--limit` es 15 por defecto (1–100). `search` y `check` consultan huggingface.co, así que necesitan conexión a la red.

Un `.gguf` local que llama.cpp b13580 no logra cargar (`bench --gguf`, `receipt --model`) se comprueba, sin conexión, con la misma regla `gguf.architecture`: cuando la regla lo bloquea, el error nombra ese bloqueo (una arquitectura que b13580 no incluye en su lista) y termina con el mensaje original «Failed to load model from file». El bloqueo «not a chat model» de `gguf.architecture` queda fuera, porque llama.cpp sí carga esas arquitecturas, así que un archivo de ese tipo conserva el error original ([detalles]({{ '/guide/models' | relative_url }}#what-it-checks)).

## Campos de un recibo (`tonamox receipt`)
{: id="receipt-fields-tonamox-receipt" }

Un banco de pruebas para medir qué tan bien lee recibos un modelo local. `VisionDocumentTool` lee la imagen, y los campos (comercio, fecha, total, impuesto, moneda) se rellenan de dos maneras a partir del mismo texto. La moneda se extrae y aparece en el informe, pero no se puntúa, no cuenta para los umbrales ni se coteja con el recibo:

- **Por reglas (la referencia o baseline):** el último importe de la última línea que nombra un total y no es un subtotal ni un impuesto, la primera línea que nombra un impuesto, la primera fecha detectada y, como comercio, el título del documento o la primera línea normal.
- **Con un modelo (`--model`):** temperatura 0, un JSON Schema que la respuesta debe cumplir (con un modelo GGUF cargado por completo, una gramática creada a partir de él también lo hace cumplir durante la decodificación) y, como única entrada, el texto del OCR más los importes y las fechas que encontró Data Detection.

Después, cada campo del modelo, salvo la moneda, se coteja con el recibo: si su valor está impreso ahí («anchored», anclado). Una app puede mandar a revisión un campo no anclado en lugar de fiarse de él.

```
tonamox receipt extract <image>... [--model <id | .gguf path | URL>] [--lang es-MX]...
tonamox receipt eval <labels.csv> [--images <dir>] [--model <id | .gguf path | URL>] [--lang es-MX]...
                  [--min-total 0.9] [--min-date 0.9] [--min-merchant 0.8] [--min-tax 0.8] [--report <out.json>]
```

El CSV de etiquetas tiene una cabecera que nombra `file`, `merchant`, `date` (`YYYY-MM-DD`) y `total` y, de forma opcional, `tax` y `currency`. Los importes usan punto decimal (`1234.50`), y una celda vacía significa que el recibo no muestra ese campo:

```
file,merchant,date,total,tax,currency
plaza-0303.jpg,Supermercado La Plaza,2026-03-03,43.50,6.00,MXN
cafe.heic,"Coffee Bar, Inc.",2026-02-14,8.75,,USD
```

`eval` imprime qué campos salieron correctos en cada recibo y después la exactitud por campo de la referencia y del modelo. Con umbrales `--min-*`, decididos antes de la ejecución, termina con `gate: PASS`, o con `gate: FAIL` y el estado de salida 1. Los umbrales se aplican al modelo, o a la referencia cuando no hay `--model`. Los totales y los impuestos se comparan por valor, y las fechas, de forma exacta. Los comercios se comparan por letras y dígitos, y cualquiera de los dos nombres puede contener al otro («OXXO» coincide con «OXXO Tienda 123»). `--report` escribe los campos y los resultados de todos los recibos en JSON.

Un error del modelo en un recibo (una respuesta que incumple el esquema, una generación fallida) se anota en la fila de ese recibo y cuenta como fallo en todos los campos del modelo; la ejecución continúa. Una imagen de recibo que no se puede leer cuenta como fallo en todos los campos de la referencia y del modelo; la ejecución también llega al final, pero entonces termina con estado 2, igual que cuando no puede ejecutarse en absoluto (un CSV incorrecto, un modelo que no carga). El estado 1 siempre significa que no se alcanzaron los umbrales.

`--model` acepta un id del catálogo (`qwen35_2b_slim_text`, `qwen35_4b`), una URL `https` a un `.gguf` (de Hugging Face o directa) o un `.gguf` local: todo argumento terminado en `.gguf` que no sea una URL `http(s)` o `file` se lee como una ruta, relativa al directorio actual salvo que sea absoluta. El modelo se carga una sola vez para toda la ejecución.

## Prueba de rendimiento de los motores (`tonamox bench`)
{: id="engine-benchmark-tonamox-bench" }

Ejecuta los mismos prompts en cada motor que indiques e informa de cuál es el más rápido en este Mac: Tonamox dentro del proceso (llama.cpp para un GGUF, MLX) y los servidores locales llama-server, Ollama o Magnitude.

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

- **Motores.** `--gguf` acepta la ruta o la URL de un `.gguf`, o el id de un GGUF del catálogo; `--mlx`, un modelo MLX del catálogo (su id o el id del repositorio; no una carpeta local). Un modelo del catálogo que no está en el disco se descarga primero: los tiempos de las ejecuciones no cuentan la descarga, pero el tiempo de carga (`loadSeconds` en `--json`) y el arranque en frío sí la incluyen. `--server` sondea la dirección local por defecto del servidor y, sin `:<model>`, toma su primer modelo que se ejecuta en este equipo (se omiten las etiquetas de Ollama en la nube). `--all-servers` añade de ese modo todos los servidores en ejecución. Un servidor pedido que no está en ejecución, o que no tiene el modelo en su lista, se omite con una nota en stderr.
- **Cargas de trabajo.** `chat` (128 tokens), `code` (256) y `long`: el resumen de un documento generado de unos 3,200 tokens (bytes UTF-8 ÷ 4) sin frases repetidas, que se le pide al modelo que escriba con sus propias palabras. `conversation` (no forma parte de `all`) envía tres turnos por ejecución, cada uno con la conversación hasta ese momento, para mostrar la reutilización de la caché del prompt. `--max-tokens` sustituye el presupuesto de cada carga de trabajo (por turno en `conversation`).
- **Ejecuciones.** Los motores se ejecutan uno tras otro, nunca a la vez. Un modelo dentro del proceso se carga cuando le toca y se libera antes de que empiece el motor siguiente. Cada carga de trabajo tiene una ejecución de calentamiento, que no entra en las cifras de la tabla (`--json` la conserva), y después `--runs` ejecuciones medidas (3 por defecto), con `--temperature` (0 por defecto) en todos los motores. Las instrucciones del sistema de cada ejecución empiezan con una marca de ejecución, así que una caché del prompt comparte con una ejecución anterior, como mucho, el comienzo de la plantilla de chat.
- **Tabla.** Una por carga de trabajo: mediana del tiempo hasta el primer token y de los tok/s de decodificación (con el intervalo mínimo–máximo cuando las ejecuciones difieren), mediana de los tok/s de prefill, mediana de los tokens del prompt tomados de la caché (`CACHED`), tokens generados, procedencia, memoria máxima (`FOOTPRINT`, `RESIDENT`) y coincidencia de la salida. `conversation` añade una tabla por turno (`TURN`, tiempo hasta el primer token, tok/s de prefill, `CACHED`); su fila principal es el turno inicial. Después, la decodificación y el tiempo hasta el primer token más rápidos, y una nota cuando los motores ejecutaron modelos o cuantizaciones diferentes, o cuando Tonamox no puede confirmar que coincidan. Tras las tablas, el arranque en frío de cada motor y una leyenda.
  - **Los tiempos de un servidor** los toma `tonamox`: desde la petición hasta el primer delta no vacío, y después hasta el último, contando los deltas de razonamiento (`reasoning_content` o `reasoning`) igual que los de respuesta. Los recuentos de tokens salen del uso que comunica el servidor (`runtime`) o se estiman a partir de la longitud del texto (`estimated`). Las ejecuciones dentro del proceso dan los datos de `Tonamox.lastGenerationStats`.
  - **El tiempo hasta el primer token** es la cifra que sirve para comparar motores. Los tok/s de prefill son los tokens del prompt divididos entre el tiempo de prefill, y solo MLX mide el prefill en sí; `≈` marca los demás, cuyo prefill son los tokens del prompt divididos entre el tiempo hasta el primer token: llama.cpp dentro del proceso (con un recuento estimado de los tokens del prompt) y los servidores (medidos por `tonamox`, HTTP incluido). Los tokens tomados de una caché del prompt nunca cuentan en los tok/s de prefill. El prefill no se usa para ninguna clasificación.
  - **En caché** es la mediana de los tokens del prompt que el motor tomó de su caché KV: exacta en MLX; en los servidores, solo cuando envían `prompt_tokens_details.cached_tokens`. llama.cpp dentro del proceso no puede contar los tokens que reutiliza sin un cambio en LocalLLMClient: muestra `0` tras un prefill completo y `— (N B)`, la mediana de los bytes del prompt reutilizados, cuando la ejecución mediana reutilizó parte del prompt. `—` sin nada más significa desconocido. Las cargas de trabajo de un solo turno reutilizan, como mucho, el comienzo de la plantilla de chat, porque cada ejecución empieza con su propia marca.
  - **La memoria** de un motor dentro del proceso es el máximo de `phys_footprint` (`FOOTPRINT`) y de `resident_size` (`RESIDENT`) del proceso `tonamox` durante las ejecuciones medidas de esa carga de trabajo, cada uno con su aumento respecto al proceso antes de cargar el modelo, por ejemplo `3.21 GB (+2.60)`. Ninguno de los dos incluye todos los pesos: en un M1 Pro, un GGUF de 15.2 GB aumentó `FOOTPRINT` en 0.77 GB y `RESIDENT` en 2.96 GB, y no se ha medido cuál de los dos cuenta los búferes de Metal de MLX. Por eso la memoria no se puede comparar directamente entre los dos motores. Un servidor se ejecuta en su propio proceso y no se mide.
  - **El arranque en frío** es el tiempo de carga más el tiempo hasta el primer token de la ejecución de calentamiento: la espera desde un arranque en frío hasta el primer token. El de un servidor es el tiempo hasta el primer token de su primera petición, que incluye la carga del modelo solo si el servidor no lo había cargado todavía.
  - **La coincidencia de la salida** compara la primera salida medida de cada motor con la del primer motor a temperatura 0 (exacta, o el prefijo común en %); por encima de 0 es `n/a`. El razonamiento de un servidor se compara como el bloque `<think>…</think>` que transmite un motor dentro del proceso, sin tener en cuenta los espacios en blanco alrededor de las etiquetas, y un bloque vacío cuenta como sin razonamiento (el servidor de llama.cpp no envía ninguno en ese caso). Una nota señala también un motor que comunicó muchos menos tokens de prompt que los demás, lo que suele significar que el servidor recortó el prompt para que cupiera en su contexto (el `num_ctx` de Ollama).
- **JSON.** `--json` imprime el informe completo: los prompts de las cargas de trabajo y `runMarkerFormat`, la marca y el salto de línea que van antes de todas las instrucciones del sistema, `[run {slot} {workload} {nonce}]` (`{slot}` cuenta las ejecuciones de una carga de trabajo desde 0, con la de calentamiento primero), con el `runMarkerNonce` de cada motor. Por motor: `loadSeconds`, `coldTimeToFirstToken`, `memoryBeforeLoad` y `peakMemory` (`footprintBytes`, `residentBytes`). Por carga de trabajo: las `warmUpRuns` y las `runs` medidas con sus salidas, los resúmenes de las ejecuciones medidas y `agreement`, por ejemplo `{"kind": "partial", "commonPrefixRatio": 0.82}` (`kind` es `reference`, `exact`, `partial`, `notApplicable` o `unavailable`). Cada ejecución lleva `decodeTokensPerSecond`, (`generatedTokens` − 1) ÷ `decodeTime`, y `prefillTokensPerSecond`, (`promptTokens` − `cachedPromptTokens`) ÷ `promptTime`, cuando existen, además de `cachedPromptTokens` y `cachedPromptBytes` cuando se conocen y `followUps` (los turnos posteriores de `conversation`). Los resúmenes de las cargas de trabajo añaden `cachedPromptTokens`, `cachedPromptBytes` y `followUpTurns`. El `formatVersion` del informe es `2`; un informe sin él es de la versión 1, escrito antes de que existieran las cifras de la caché.
- **Estado de salida.** El progreso va a stderr. `0` cuando al menos un motor produjo una ejecución medida; `1` cuando no lo hizo ninguno (todos los motores fallaron al cargar, o fallaron todas las cargas de trabajo), con los fallos indicados debajo de la tabla; `2` para los errores de uso, entre ellos una ruta de `--gguf` sin archivo y una ejecución en la que no queda ningún motor que medir; `130` tras Ctrl-C, que detiene la ejecución e imprime de todos modos el informe parcial (un segundo Ctrl-C sale de inmediato).

## Servidor local (`tonamox serve`)
{: id="local-server-tonamox-serve" }

```
tonamox serve --model <id|path.gguf> [--port N] [--browser]
tonamox serve --scripted [--port N] [--browser]
```

Sirve un modelo mediante la API compatible con OpenAI de [TonamoxServer]({{ '/guide/server' | relative_url }}) en `127.0.0.1` (puerto 47830 por defecto) hasta Ctrl-C o SIGTERM.

- **Sin descargas.** `--model` acepta un id del catálogo o la ruta de un `.gguf`, como `tonamox receipt`; un modelo que no está en el disco se rechaza. La instancia servida se carga sin herramientas.
- **La clave nunca se imprime.** Una clave API nueva va a `~/Library/Application Support/tonamox/server-key.header` (directorio 0700, archivo 0600, creado con `O_CREAT|O_EXCL|O_NOFOLLOW` y puesto en su lugar con un cambio de nombre) como una línea de cabecera de curl. Solo es válida mientras el proceso está en ejecución. Úsala con `curl -H @<file>`, para que la clave nunca aparezca en argv:

  ```sh
  curl -sS -H @"$HOME/Library/Application Support/tonamox/server-key.header" http://127.0.0.1:47830/v1/models
  ```

- **`--scripted`** sirve una respuesta fija de cinco fragmentos como modelo `scripted`, sin ningún modelo, para pruebas de humo, y una respuesta más lenta que empieza con un bloque `<think>` como modelo `scripted-reasoning`, para ver el razonamiento servido aparte. Otras seis respuestas ponen a prueba la página de chat: `scripted-channel` (marcadores de Inkling), `scripted-harmony` (Harmony de gpt-oss) y `scripted-gemma` (canal de Gemma), que separa el servidor; `scripted-lone-close` (una etiqueta de cierre cuando la respuesta ya ha empezado y el stream no puede retirar el texto que ya envió) y `scripted-raw-think` (etiquetas `<think>` que el servidor no separa), que separa la propia página; y `scripted-code`, una respuesta en Markdown con una lista y un bloque de código. Estas seis comunican el uso, así que la página muestra su línea de estadísticas.
- **`--browser`** sirve también la página de chat en `http://127.0.0.1:<port>/` y abre una ventana de emparejamiento de 120 s al iniciar. La terminal hace el papel del teléfono: con cada solicitud de emparejamiento imprime la dirección de quien la hace, su nombre (no fiable) y el código que hay que escribir en la página. Pulsa Enter para abrir otra ventana (un navegador por ventana).
- Estado de salida: `0` tras Ctrl-C o SIGTERM; `1` cuando el puerto está ocupado o el modelo es desconocido, no está en el disco o no se puede cargar; `2` para errores en las opciones.

## Servidor MCP (`tonamox-mcp`)
{: id="mcp-server-tonamox-mcp" }

Un ejecutable independiente, no un subcomando de `tonamox`: `swift build -c release --product tonamox-mcp` y después `tonamox-mcp --root <directory>`. Sirve cuatro herramientas en el dispositivo a agentes de programación por stdio; consulta [Servidor MCP]({{ '/guide/mcp' | relative_url }}).

## Homebrew
{: id="homebrew" }

`tonamox` se puede empaquetar como un tarball precompilado (el binario y `llama.framework`, uno junto al otro) para un tap personal de Homebrew.

{: .warning }
> El tap de Homebrew todavía no está publicado (`github.com/iOSDevC/homebrew-tonamox` no lleva a ningún repositorio), y no hay ningún tarball publicado: v0.1.0 se retiró. Compila desde el código fuente (más arriba) para tener los comandos de esta página. Cuando haya una versión publicada y el tap esté disponible:

```sh
brew tap iOSDevC/tonamox
brew install tonamox
tonamox tools
```

Consulta [`docs/HOMEBREW.md`](https://github.com/iOSDevC/Tonamox/blob/development/docs/HOMEBREW.md) para el procedimiento (runbook) de publicación de la versión y del tap (`scripts/package-cli.sh` crea el tarball).

{: .note }
> Se usa la vía del tarball precompilado porque el sandbox de instalación de Homebrew bloquea la descarga de dependencias de SwiftPM. macOS arm64; el binario lleva solo la firma ad hoc del enlazador y no está notarizado.
