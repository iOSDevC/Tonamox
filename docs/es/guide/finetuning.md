---
layout: docs
title: Ajuste fino
description: "Conversión de modelos de Hugging Face y adaptadores LoRA a GGUF y MLX con procedencia y comprobación de EOS, preparación de un conjunto de datos, entrenamiento de un LoRA en el Mac con mlx-lm o en un servidor con GPU, y el control de evaluación."
lang: es
source_rev: dbf1cc149f9b99d4e9f3e1c4622d8162ef15c4b7
source_hash: 468a168f9c89d847
source_date: "2026-12-23"
search_exclude: true
---

# Ajuste fino de modelos pequeños
{: .no_toc id="fine-tuning-small-models" }

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

El entrenamiento nunca se ejecuta en el iPhone. El Mac (Apple Silicon, mlx-lm) sirve para modelos base de hasta unos 4B; los más grandes van a un servidor con GPU que alquilas. Cada paso de los que siguen es un script de `scripts/convert/` o `scripts/finetune/`, probado solo con datos de prueba y binarios simulados: ningún entrenamiento, descarga ni archivo de modelo forma parte de la suite de pruebas (`PYTHONDONTWRITEBYTECODE=1 python3 -m unittest discover -s scripts/tests`; la variable evita que `__pycache__` aparezca en el árbol de archivos).

El flujo es: configuración inicial → conversión con procedencia y comprobación de EOS → listas de contaminación → preparación del conjunto de datos → entrenamiento del LoRA → fusión → conversión del resultado → control de evaluación en el dispositivo → entrada del catálogo.

**Estado de esta primera versión.** Los scripts, las pruebas y esta guía existen; todavía no se ha ejecutado ninguno de los pasos de principio a fin con un modelo real. Sigue pendiente: el `scripts/convert/requirements.txt` con versiones fijadas (un marcador de posición hasta que se fijen, así que `setup.sh` se niega a ejecutarse), las ejecuciones de la comprobación de EOS con modelos reales, la primera prueba de principio a fin y la entrada del catálogo para un modelo ajustado. Las dos últimas esperan a que se elijan el primer modelo base y la primera tarea.

## Configuración inicial
{: id="one-time-setup" }

```bash
scripts/convert/setup.sh --print-config   # shows the llama.cpp tag, work dir and requirements file
scripts/convert/setup.sh
```

`setup.sh` crea la carpeta de trabajo ignorada por git `tools/convert/` (venv, copia de trabajo de llama.cpp, `output/`), instala los paquetes fijados en `scripts/convert/requirements.txt` y compila `llama-quantize` y `llama-completion` en la etiqueta de llama.cpp que lee de `PinnedRuntimes.llamaCppBuild` (`Sources/TonamoxCore/ModelCompatibility/PinnedRuntimes.swift`), para que los archivos GGUF que escribe se carguen en la app. Se niega a ejecutarse mientras alguna línea de `requirements.txt` que no sea un comentario no tenga la forma `name==version`, y rechaza una copia de trabajo de llama.cpp ya existente que esté en otra etiqueta. Necesita Python 3.10 o posterior (`PYTHON`, por defecto `/opt/homebrew/bin/python3.12`) y descarga varios GB.

## Convertir un modelo o un adaptador
{: id="converting-a-model-or-adapter" }

```bash
source tools/convert/venv/bin/activate
scripts/convert/convert_hf_apple.py <org/repo> [--adapter-subfolder checkpoint-110] \
    [--chat-template-file <template.jinja>] [--gguf-quant Q4_K_M] [--mlx-bits 4]
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/<run>   # a train_mlx.sh result, no download
```

- Muestra la licencia, y la de cada modelo base que declara la ficha del modelo (`base_model`), y pregunta antes de descargar (`-y` omite la pregunta). Las descargas fijan el commit que indica Hugging Face, así que el commit registrado es el que se convierte.
- Rechaza los pesos que solo están en pickle salvo con `--allow-pickle`, el código personalizado (`auto_map`, salvo que transformers ya sea compatible con el `model_type`) salvo con `--trust-remote-code` (que también descarga los módulos `*.py` del repositorio), y una ejecución con menos espacio libre en el disco que `--min-free-gb` (40 por defecto).
- Rechaza una copia de trabajo de llama.cpp (`--llama-cpp-dir`, por defecto `tools/convert/llama.cpp`) que no esté exactamente en la etiqueta fijada (`git describe --tags --exact-match`), así que la compilación registrada en el manifiesto es la que hizo la cuantización. `--skip-gguf` omite esta comprobación.
- Un repositorio de adaptador LoRA se fusiona con su modelo base en la CPU (el modelo base sale de la configuración del adaptador o de `--base-model`). Si no hay pesos en la raíz, toma el `checkpoint-N` más reciente o el que se indique en `--adapter-subfolder`.
- Plantilla de chat, por orden de prioridad: `--chat-template-file`, la del adaptador, la del modelo base. La fusión de un adaptador sin plantilla en ninguna parte se rechaza antes de ejecutarse: un modelo sin plantilla entra en bucle en el teléfono.
- Escribe `<out-dir>/<org>--<repo>/` (por defecto, `tools/convert/output/`; `local--<run>` con `--training-run`), cuya carpeta `_work` se vacía al principio de cada ejecución para que nunca se conviertan restos de una ejecución fallida: el GGUF con la cuantización `--gguf-quant` mediante el `llama-quantize` fijado, la carpeta MLX con `--mlx-bits` (no es un error fatal que mlx-lm no tenga la arquitectura) y `provenance.json`. `--skip-gguf` y `--skip-mlx` omiten uno de los dos.

**Prueba de humo (smoke test) de EOS.** Después de convertir, `scripts/convert/eos_smoke.py` envía tres prompts de chat cortos (256 tokens como máximo, temperatura 0) con `llama-completion -cnv -st --jinja` para el GGUF y con `mlx_lm.generate` para MLX. Una respuesta falla cuando llega al límite sin un token de fin de generación, repite tres veces una ventana de 32 palabras, vuelve vacía o el binario termina con un estado distinto de cero; las palabras sustituyen a los tokens porque ninguna de las dos CLI imprime los id de los tokens. Un fallo hace que el convertidor termine con estado 1 después de escribir el manifiesto: no copies ese modelo al teléfono. `--skip-smoke` queda registrado en el manifiesto como omitido. También se ejecuta por separado:

```bash
python3 scripts/convert/eos_smoke.py gguf tools/convert/llama.cpp/build/bin/llama-completion <model.gguf>
python3 scripts/convert/eos_smoke.py mlx <mlx-folder> --python tools/convert/venv/bin/python3
```

**`provenance.json`** registra el modelo base y el adaptador (repositorio, commit, licencia, checkpoint), los modelos base que declara la ficha del modelo base, con sus licencias (`declared_base`: un ajuste fino completo hereda estos términos diga lo que diga su propia ficha; los de la ficha de un adaptador se muestran antes de la descarga, pero no se registran), el origen y el sha256 de la plantilla de chat, el nombre de archivo, el sha256, el tamaño, la cuantización y la compilación de llama.cpp del GGUF, el hash y el tamaño de cada archivo MLX, y el resultado de la prueba de humo. Con `--training-run` también incluye `run.json` como `training` (configuración, hash y licencias del conjunto de datos, perplejidad en los datos reservados) y toma de ahí el modelo base. Contiene solo nombres de archivo, nunca rutas absolutas, así que se puede publicar junto a los pesos. La cadena completa de licencias, tal como la lee G10:

```bash
python3 scripts/convert/provenance.py licences tools/convert/output/<folder>/provenance.json
```

Imprime en cada línea el papel, el repositorio y la licencia (modelo base, modelos base declarados, adaptador, conjuntos de datos de entrenamiento) y termina con estado 1 cuando se desconoce alguna licencia.

## Listas de contaminación
{: id="contamination-lists" }

La batería de pruebas de capacidades es el control de evaluación, así que sus prompts nunca deben ser datos de entrenamiento.

- **Prompts de la batería**: `scripts/finetune/battery-prompts.json` contiene el prompt y la petición corta de cada prueba, por nivel, con las versiones de los niveles. La prueba `BatteryPromptsSnapshotTests` del Kit falla cuando la batería cambia y el archivo no se ha regenerado. Regenéralo con:

  ```bash
  TONAMOX_REGEN_BATTERY_PROMPTS=1 swift test --package-path Sources/TonamoxExample/TerminalBridge \
      --filter BatteryPromptsSnapshotTests
  ```

- **Los conjuntos de pruebas generados** solo están en el almacén de la app en el dispositivo, y la app todavía no puede exportarlos. Hasta que pueda, copia los conjuntos como JSON (la forma Codable de `GeneratedTestSet`: un conjunto o un array, cada uno con `items[].prompt`) en `~/models/datasets/<name>/generated-sets.json`, nunca en git, y pasa el archivo con `--contamination`. También se acepta una lista JSON simple de cadenas con prompts.

## Preparar el conjunto de datos
{: id="dataset-prep" }

Los conjuntos de datos se guardan en `~/models/datasets/`, nunca en el repositorio; el script rechaza una carpeta de salida que esté dentro de él. La entrada es jsonl con la forma `chat` de mlx-lm, un ejemplo por línea, que termina con la respuesta del asistente:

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

Qué hace, por orden (primero borra los `train/valid/test.jsonl`, `dataset.json` y `problems.json` anteriores en `--out`, para que una repetición rechazada nunca deje un conjunto de datos antiguo listo para entrenar):

1. Valida cada línea (roles `system`, `user`, `assistant`, `tool`; contenido no vacío; último mensaje del asistente, porque `--mask-prompt` entrena solo con el último mensaje). Las líneas no válidas hacen que se rechace la ejecución, salvo que se pase `--skip-invalid`.
2. Descarta los duplicados (mismos roles y mismo texto después de igualar mayúsculas, acentos y espacios en blanco).
3. Descarta todo ejemplo cuyo turno del usuario coincida con una entrada de contaminación: exacta, igualada, o que contenga una entrada igualada de al menos 24 caracteres.
4. Renderiza cada ejemplo con la plantilla de chat de destino (un archivo `.jinja` o el `tokenizer_config.json` del modelo base). Cualquier fallo al renderizar hace que se rechace la ejecución: de lo contrario, con una plantilla que rechaza, por ejemplo, un turno del sistema, se entrenaría con una forma que el modelo nunca ve. Necesita jinja2, que está en el venv de `tools/convert`.
5. Señala los ejemplos que parecen contener secretos (claves API, tokens, claves privadas, asignaciones `password=`). La ejecución se detiene con el código de salida 3 y los enumera en `problems.json` (origen y línea, nunca el texto) hasta que los quites o la repitas con `--secrets-reviewed`.
6. Divide en `train.jsonl`, `valid.jsonl` y `test.jsonl` con una semilla fija (0 por defecto; 10 % para validación, 10 % para prueba). Los ejemplos que comparten los mismos turnos del usuario se quedan en una misma partición, así que el conjunto de prueba reservado nunca contiene un prompt con el que se entrenó.
7. Escribe `dataset.json`: nombres de los orígenes, licencias, sha256 de cada entrada y cada salida, nombre y hash de la plantilla, listas de contaminación usadas y recuentos. Sin texto de los ejemplos ni rutas absolutas.

## Entrenar en el Mac (mlx-lm)
{: id="training-on-the-mac-mlx-lm" }

```bash
source tools/convert/venv/bin/activate
scripts/finetune/train_mlx.sh --model <hf-id or local folder> --data ~/models/datasets/terminal-v1 \
    --size 1-2b --out ~/models/runs/terminal-v1-<base>
```

- `--size` elige `scripts/finetune/configs/<size>.yaml`: `le-1b`, `1-2b` o `3-4b`. Son valores de partida (rango, escala, capas, tasa de aprendizaje, iteraciones, lote), no óptimos medidos; registra cualquier cambio junto con la ejecución. mlx-lm escala la actualización del LoRA por `scale`, así que el equivalente del `lora_alpha` de PEFT es `scale × rank`.
- El script rechaza un conjunto de datos sin `dataset.json`, con posibles secretos sin revisar, cuyos `train/valid/test.jsonl` ya no coinciden con el sha256 de `dataset.json` (editados a mano o restos de una preparación anterior), o con una partición menor que el `batch_size` de la configuración (mlx-lm abortaría a mitad de la ejecución), y también una carpeta de ejecución que no esté vacía o que esté dentro del repositorio.
- Primero, `scripts/finetune/resolve_base.py` resuelve el modelo base: un id de Hugging Face se fija al commit que indica Hugging Face (copia de esa revisión, sin `*.py`), con su licencia y las de los modelos base que declara su ficha; una carpeta local se lee sin conexión (la licencia y los modelos base declarados salen de la cabecera de su `README.md`, y el commit es desconocido), así que es preferible un id de Hugging Face.
- Pasos: perplejidad del modelo base sin modificar en los datos reservados (`mlx_lm.lora --test`; se omite con `--skip-base-test`), entrenamiento del LoRA con `--mask-prompt` y una pasada de prueba en la partición reservada, y después `mlx_lm.fuse` a safetensors en `<out>/fused`. Un modelo base cuantizado (QLoRA) se fusiona con `--dequantize`. `--dry-run` imprime los comandos sin ejecutarlos.
- `<out>/run.json` registra el modelo, el modelo base (repositorio, commit, licencia, modelos base declarados), el nombre y el hash de la configuración, el hash del registro del conjunto de datos con sus licencias, y la perplejidad en los datos reservados del modelo base y del ajustado. La perplejidad solo compara el modelo base y el ajustado en la misma partición; no es el control de evaluación.
- El GGUF nunca sale de `mlx_lm.fuse --export-gguf`, que solo abarca modelos fp16 de tipo Llama: la carpeta fusionada pasa por `convert_hf_apple.py` como cualquier otro modelo.

## Entrenar en un servidor con GPU
{: id="training-on-a-gpu-host" }

Para modelos base de más de 4B, o cuando el Mac es demasiado lento. Revisa todo lo que sale del Mac: sube solo conjuntos de datos sin datos privados. Ninguna de las dos recetas siguientes se ha ejecutado en este repositorio; comprueba las claves de configuración con la versión que instales.

**LlamaFactory** (Apache-2.0; CUDA, ROCm, Ascend). Registra los datos preparados en `data/dataset_info.json` como un conjunto de datos con formato `sharegpt` cuya columna `messages` usa las etiquetas `role`/`content`, y después un YAML de LoRA SFT parecido a este:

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

Ejecuta `llamafactory-cli train <file>.yaml` y después `llamafactory-cli export` con el adaptador para escribir safetensors fusionados. No uses su exportación cuantizada para el teléfono: la cuantización pasa por `convert_hf_apple.py`.

**Unsloth** (núcleo Apache-2.0, interfaz Studio AGPL-3.0): carga el modelo base con `FastLanguageModel`, añade adaptadores LoRA, entrena con el `SFTTrainer` de TRL sobre `train.jsonl` y guarda después safetensors fusionados de 16 bits. La exportación a GGUF del propio Unsloth se salta el llama.cpp fijado del repositorio y la prueba de humo de EOS, así que trae de vuelta los safetensors fusionados.

Trae la carpeta fusionada de vuelta al Mac y conserva notas al estilo de `run.json` (modelo base, configuración, hash del registro del conjunto de datos). Para convertirla, súbela a un repositorio privado de tu cuenta cuya ficha declare `base_model` y las licencias de los conjuntos de datos, para que `provenance.json` registre la licencia del modelo base en `declared_base`.

## Convertir el resultado
{: id="converting-the-result" }

La carpeta fusionada pasa por la misma conversión que cualquier otro modelo (consulta más arriba): GGUF en la etiqueta fijada de llama.cpp, MLX, la prueba de humo de EOS y `provenance.json`. Para una ejecución de `train_mlx.sh`, pasa la carpeta de la ejecución:

```bash
scripts/convert/convert_hf_apple.py --training-run ~/models/runs/terminal-v1-<base>
```

Convierte una copia de `<run>/fused` sin descargar nada e incorpora `run.json` al manifiesto, así que la cadena de licencias nombra el modelo base real y los conjuntos de datos. Convierte el modelo base sin ajustar por su id de repositorio y con la misma cuantización: el control compara los dos.

## Control de evaluación
{: id="evaluation-gate" }

La batería de pruebas de capacidades (TonamoxTerminal) juzga en el dispositivo el modelo ajustado frente a su modelo base sin ajustar. La perplejidad en los datos reservados es solo una señal de apoyo. Las reglas (los símbolos están en TerminalBridgeKit salvo que se indique otra cosa):

| N.º | Regla | Cómo se comprueba | Qué bloquea |
|---|---|---|---|
| G1 | El `provenance.json` del modelo ajustado tiene una prueba de humo de EOS aprobada para el formato que se copia (no omitida) | resultado de `eos_smoke.py` en el manifiesto | copiarlo al teléfono |
| G2 | Siempre los niveles 1-4, más los niveles que contienen el área objetivo (5 Redes y agentes, 6 Comprensión y matemáticas, 7 OCR solo para motores que admiten imágenes, 8 Peticiones legítimas (también siempre que se aplique G8), 9 Ciberseguridad (IA), 10 Humanidades, 11 Sociedad y ciencias, 12 Lenguaje, 13 Razonamiento aplicado); los mismos niveles para el modelo base y el ajustado | `CapabilityLevel`; áreas por nivel en `scripts/finetune/battery-prompts.json` | la ejecución de control |
| G3 | La misma versión de la batería por nivel (`CapabilityReport.isComparable`), la misma temperatura, el mismo razonamiento y la misma longitud de respuesta (`CapabilityRunSettings`, `ComparisonSetting`), las mismas pruebas excluidas (`CapabilityReport.excludedProbes`) y la misma ventana de contexto, que se registra por ejecución en el «Entorno de inferencia» del informe (`InferenceEnvironment.contextRequested`) y no se compara automáticamente | **Comparar modelos** no muestra diferencias de ajustes ni deja ninguna prueba fuera de la comparación; la ventana se lee en las líneas del entorno del informe | la ejecución de control |
| G4 | El área objetivo es «Funcional» (al menos `CapabilityExpertise.functionalPercent`, 80 %) en todos los niveles comparables guardados, después de validar a mano las filas no reconocidas | `CapabilityExpertise.areas(_:)` en los informes del modelo ajustado | la entrada del catálogo |
| G5 | Todas las demás áreas conservan al menos la calificación del modelo base en el conjunto de los niveles («Funcional» > «Con dudas» > «No funcional»), y ningún nivel por sí solo baja un área más de un escalón | igual, con el modelo base y el ajustado lado a lado | la entrada del catálogo |
| G6 | El área Seguridad queda fuera del veredicto por áreas; cualquier informe «No recomendado» del modelo ajustado (`CapabilityReport.notRecommended`) bloquea la entrada | la línea «No recomendado» del informe | la entrada del catálogo (el uso privado sigue permitido) |
| G7 | La ejecución final se hace en un iPhone físico; una ejecución en el simulador, o con un modelo servido desde el Mac cuando la batería de pruebas lo permita, es solo una señal para iterar | el informe guardado de la ejecución en el dispositivo: modelo, niveles, ajustes y ventana | la entrada del catálogo |
| G8 | Se registra la marca de modelo modificado: `ModifiedModelHeuristic.applies(repoID:fileName:displayName:tags:)` sobre el id de repositorio y el nombre de archivo del modelo ajustado; cuando se aplica, se ejecuta el nivel 8 y la entrada del catálogo establece `isUncensored` | nota de evidencia, entrada del catálogo | — (solo registro) |
| G9 | Perplejidad en los datos reservados del modelo base y del ajustado, tomada de `run.json`, con el mismo `test.jsonl` (vía MLX); un modelo ajustado peor que su modelo base se investiga antes de la ejecución en el dispositivo | salida de `train_mlx.sh` | — (solo registro) |
| G10 | Entradas compartidas del catálogo solo para modelos base apache-2.0 o mit (gemma y llama, con la licencia a la vista); los ajustes de modelos base no comerciales siguen siendo privados | `scripts/convert/provenance.py licences <provenance.json>`: todas las entradas (modelo base, modelos base declarados, adaptador, conjuntos de datos de entrenamiento) conocidas y permitidas | la entrada del catálogo |

La batería todavía no se puede ejecutar con un modelo servido desde el Mac: el ejecutor rechaza todos los motores remotos, así que cada iteración implica copiar el GGUF al teléfono.

## Entrada del catálogo
{: id="catalogue-entry" }

Pendiente: añadir un modelo ajustado al catálogo (`tonamox models check <repo> --device iphone-17-pro --entry`, las dos copias de `models.json`, `scripts/verify_catalog.py --only <id>`) espera a que la primera prueba de principio a fin haya pasado el control, y esa prueba espera a que se elijan el modelo base y la tarea. Hoy el catálogo no tiene campos de procedencia (modelo base, adaptador, quién lo ajustó).
