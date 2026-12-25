---
layout: docs
title: Rendimiento
description: "Pruebas de rendimiento de Tonamox: tokens por segundo, uso de RAM y latencia del primer token en iPhone, iPad y Mac."
lang: es
source_rev: 16960993134a473cdde737f64f8f679b6b4186c6
source_hash: 70aad23b1f5c66b1
source_date: "2026-12-25"
search_exclude: true
---

# Rendimiento
{: .no_toc id="benchmarks" }

Cifras de rendimiento ilustrativas de la inferencia de LLM en el dispositivo, en distintos dispositivos de Apple.

{: .note }
> Las tablas por dispositivo que aparecen más abajo vienen de la primera versión de esta documentación (2026-03-31) y no se han vuelto a medir con la versión actual, así que tómalas como ilustrativas. El 2026-11-26, sus modelos salieron del catálogo que incluye Tonamox. Las tablas suponen una cuantización Q4_K_M para GGUF y de 4 bits para MLX; los resultados varían según la complejidad del prompt y el estado térmico. Las cifras medidas están en [Medido en un M1 Pro](#measured-on-an-m1-pro).

## Contenido
{: .no_toc .text-delta id="table-of-contents" }

1. TOC
{:toc}

---

## Medido en un M1 Pro
{: id="measured-on-an-m1-pro" }

Un MacBook Pro M1 Pro, 32 GB, 200 GB/s de ancho de banda según las especificaciones. Los pesos son los tamaños de archivo en Hugging Face.

| Modelo | Runtime | Pesos | Velocidad de generación | Fuente |
|---|---|---|---|---|
| Gemma 4 12B (11.91 B de parámetros) Q8_0 | llama.cpp, compilación 9660, `llama-bench` tg64, una repetición | 11.78 GiB | 12.12 tok/s (prefill pp512: 175.69) | ejecución propia, 2026-07 |
| Qwen3-14B Q4_K_M | llama.cpp, compilación 9660, `llama-bench` tg64 | 8.38 GiB | 13.9 tok/s | [Inferencia distribuida]({{ '/guide/distributed' | relative_url }}#measured-results) |
| Qwen3-14B 4 bits (`mlx-community`) | mlx-lm 0.31.3, greedy | 7.74 GiB | 19.0–19.8 tok/s en una ejecución limpia | la misma |
| Qwen3-0.6B 4 bits (`mlx-community`) | mlx-lm 0.31.3, sin otra carga en la GPU | 0.31 GiB | 218 tok/s | la misma |

La referencia (baseline) del 14B con MLX cambia de una sesión a otra: una ejecución con una descarga en paralelo midió 16.6–18.5 tok/s, con un valor atípico de 12.1.

## Estimación de la velocidad
{: id="speed-estimate" }

`HardwareAnalyzer` predice la velocidad de generación antes de una descarga como `1 / (weights ÷ (bandwidth × 0.865) + 0.0066 s)`: cada token recorre todos los pesos una vez, más un coste fijo por token que no disminuye con el ancho de banda. Una fórmula basada solo en el ancho de banda interpreta ese coste fijo como poca eficiencia en los chips más rápidos y los sobrestima (M2 Ultra, LLaMA 2 7B Q4_0: 169 previstos, 94 medidos).

Las dos constantes son un ajuste por mínimos cuadrados a las filas de M1 y M2 de la [discusión #4167 de llama.cpp](https://github.com/ggml-org/llama.cpp/discussions/4167) (de terceros, LLaMA 2 7B, compilación 8e672ef). `EstimatorAccuracyTests` falla cuando un error relativo supera el 25 %:

| Comprobación | Puntos | Error |
|---|---|---|
| Nuestras mediciones (tabla anterior), cada punto | 4, dos de ellos desvíos conocidos | 10 % y 0.4 %; los desvíos conocidos, 31 % y 45 % |
| Filas de M3 y M4 de #4167, no usadas en el ajuste, mediana por gama de chip | 5–12 por gama | 3–10 % |
| Filas de M1–M4 de #4167, mediana por gama de chip | 14–24 por gama | 3–7 % |

Los desvíos conocidos en nuestro propio Mac son fallos esperados: un tercer desvío hace fallar la prueba, y también que cualquiera de los dos baje al 25 % o menos. Para Qwen3-0.6B se predicen 119 tok/s (medidos: 218): los 6.6 ms fijos por token limitan toda estimación a 1 / 0.0066 ≈ 151 tok/s, mientras que MLX tardó ahí 4.6 ms por token. Para Qwen3-14B Q4_K_M se predicen 18.2 (medidos: 13.9). Las filas de #4167 para M5 y posteriores están excluidas: `HardwareProfile` todavía no tiene el ancho de banda de esos chips, así que ahí la estimación es `nil`. Esas filas, medidas con una compilación más reciente (c1d0e7a), muestran un coste por token menor: la fórmula subestima los M5 Max y Ultra hasta en un 44 % (mediana, 31 %).

La comprobación calcula el tamaño de cada punto sin `experts`, así que solo cubre la vía densa. A una mezcla de expertos con una entrada `experts` se le cuentan solo los bytes que lee un token, y su estimación es un intervalo sin calibrar (consulta [Modelos › Caché KV por tipo de capa]({{ '/guide/models' | relative_url }}#kv-cache-per-layer-type-and-mixtures-of-experts)).

---

## Generación de texto: tokens por segundo
{: id="text-generation--tokenssecond" }

### Backend MLX (GPU de Apple Silicon)
{: id="mlx-backend-apple-silicon-gpu" }

| Modelo | iPhone 15 | iPhone 15 Pro | iPad Pro M1 | MacBook Air M3 | Mac M3 Pro |
|-------|-----------|---------------|-------------|----------------|------------|
| Qwen3 0.6B | ~40 tok/s | ~50 tok/s | ~55 tok/s | ~70 tok/s | ~90 tok/s |
| Qwen3 1.7B | ~22 tok/s | ~30 tok/s | ~35 tok/s | ~45 tok/s | ~60 tok/s |
| Qwen3 4B | ~10 tok/s | ~14 tok/s | ~18 tok/s | ~25 tok/s | ~38 tok/s |
| Llama 3.2 3B | ~18 tok/s | ~24 tok/s | ~28 tok/s | ~40 tok/s | ~55 tok/s |

### Backend llama.cpp: carga completa (macOS)
{: id="llamacpp-backend--full-load-macos" }

| Modelo | M1 Pro 16 GB | M2 Max 32 GB | M3 Pro 36 GB | M2 Ultra 96 GB |
|-------|-------------|-------------|-------------|----------------|
| Llama 3.1 8B | ~12 tok/s | ~18 tok/s | ~22 tok/s | ~35 tok/s |
| Mistral 7B | ~14 tok/s | ~20 tok/s | ~25 tok/s | ~38 tok/s |
| Qwen 2.5 7B | ~13 tok/s | ~19 tok/s | ~23 tok/s | ~36 tok/s |
| Llama 3.1 70B | — | — | ~4 tok/s | ~12 tok/s |

### Backend de carga por capas (iOS)
{: id="layer-streaming-backend-ios" }

| Modelo | iPhone 15 (6 GB) | iPhone 15 Pro (8 GB) | iPad Pro M2 (8 GB) |
|-------|-----------------|---------------------|-------------------|
| Llama 3.1 8B | ~2–3 tok/s | ~3–4 tok/s | ~4–5 tok/s |
| Mistral 7B | ~3–4 tok/s | ~4–5 tok/s | ~5–6 tok/s |
| Qwen 2.5 7B | ~2–3 tok/s | ~3–4 tok/s | ~4–5 tok/s |

{: .note }
> La carga por capas (layer streaming) lee del disco las páginas de los pesos bajo demanda (mmap) y aun así pasa capas a Metal en un dispositivo. La velocidad es menor que la de la inferencia con carga completa, pero permite usar modelos que de otro modo no cabrían en absoluto en el dispositivo. Tonamox ahora solo la usa en los Mac: en iPhone y iPad estos modelos se rechazan, así que las cifras de carga por capas en iOS de esta página son solo ilustrativas.

---

## Uso máximo de RAM
{: id="peak-ram-usage" }

### Modelos MLX
{: id="mlx-models" }

| Modelo | RAM máxima |
|-------|---------|
| Qwen3 0.6B | ~350 MB |
| Qwen3 1.7B | ~900 MB |
| Qwen3 4B | ~2.4 GB |
| Llama 3.2 3B | ~1.7 GB |

### GGUF: carga completa (macOS)
{: id="gguf--full-load-macos" }

| Modelo | RAM máxima |
|-------|---------|
| Llama 3.1 8B | ~4.9 GB |
| Mistral 7B | ~4.3 GB |
| Qwen 2.5 7B | ~4.6 GB |

### GGUF: carga por capas (iOS)
{: id="gguf--layer-streaming-ios" }

| Modelo | RAM máxima (cualquier dispositivo) |
|-------|----------------------|
| Llama 3.1 8B | ~650–750 MB |
| Mistral 7B | ~600–700 MB |
| Qwen 2.5 7B | ~620–720 MB |

La RAM de la carga por capas es casi constante, sea cual sea el tamaño del modelo: el sistema operativo lee las páginas de los pesos del disco bajo demanda.

---

## Latencia del primer token
{: id="first-token-latency" }

Tiempo desde que se envía un prompt hasta que se recibe el primer token:

| Backend | Dispositivo | Latencia del primer token |
|---------|--------|-------------------|
| MLX | iPhone 15 Pro | 80–150 ms |
| MLX | Mac M3 | 40–80 ms |
| llama.cpp (carga completa) | Mac M3 | 200–400 ms |
| Carga por capas (en frío) | iPhone 15 | 800–1500 ms |
| Carga por capas (en caliente) | iPhone 15 | 300–600 ms |

«En caliente» = los pesos del modelo están en parte en la caché de páginas del sistema operativo por una sesión reciente.

---

## Tiempo de carga del modelo
{: id="model-load-time" }

Tiempo desde `ModelManager.shared.load()` hasta la primera inferencia (después de la descarga):

| Modelo | Carga en frío | En caliente (en caché en la RAM) |
|-------|-----------|---------------------|
| Qwen3 1.7B (MLX) | ~2 s | ~0 ms |
| Qwen3 4B (MLX) | ~4 s | ~0 ms |
| Llama 3.1 8B (GGUF, completa) | ~8–12 s | ~0 ms |
| Llama 3.1 8B (GGUF, por capas) | ~1–2 s | ~0 ms |

La carga por capas de un GGUF es más rápida porque al inicio solo se leen las páginas de las primeras capas.

---

## Cómo reproducirlo
{: id="how-to-reproduce" }

```swift
import Foundation
import TonamoxCore

let start = ContinuousClock.now
let llm = try await ModelManager.shared.load(.qwen35_2b_slim_text)
print("Load: \(ContinuousClock.now - start)")

for try await token in llm.stream("Write a haiku about Swift programming.") {
    print(token, terminator: "")
}

if let stats = llm.lastGenerationStats {
    print("\n\(stats.source.label): TTFT \(stats.timeToFirstToken)s, "
        + "\(stats.generatedTokens) tokens at \(stats.decodeTokensPerSecond ?? 0) tok/s")
}
```

`lastGenerationStats` da los recuentos exactos de tokens de MLX y mide el tiempo del prefill y de la decodificación (del primer token al último) en todos los backends; en llama.cpp, los tokens del prompt son una estimación y, con herramientas registradas, el recuento de tokens generados también se estima a partir de la longitud del texto (`source == .estimated`). Un segundo prompt en el mismo modelo de texto MLX reutiliza la caché KV del primero y solo hace el prefill de lo que no comparte con él, así que mide un prefill completo en un modelo recién cargado; `cachedPromptTokens` dice cuántos tokens se reutilizaron, y `prefillTokensPerSecond` cuenta solo el resto. En un stream con tiempos medidos (`.runtime` o `.measured`), `decodeIntervals` añade el p50/p95 del intervalo entre tokens y los tokens de la mejor ventana de 1 s (pico) frente a la velocidad de toda la decodificación (sostenida); es `nil` para `.estimated`. Consulta [Estadísticas de generación]({{ '/api/core' | relative_url }}#generation-stats).

Para ver la reutilización entre turnos con `tonamox bench`, ejecuta la carga de trabajo de conversación, que es opcional; llama.cpp informa de los bytes del prompt reutilizados, no de los tokens (`CACHED` muestra `— (N B)`):

```sh
tonamox bench --gguf ~/models/Qwen3-4B-Q4_K_M.gguf --workload conversation --runs 1 --max-tokens 64
```
