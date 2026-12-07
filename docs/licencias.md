# Licencias y versiones

Comprobado en la web el 2026-12-06. Repetir la comprobación al subir de versión y antes de publicar. "Uso comercial" significa que se puede incluir o descargar en una app de pago.

## Dependencias de código (SwiftPM)
| Paquete | Versión prevista | Licencia | Mantenimiento | Uso comercial | Fuente |
|---|---|---|---|---|---|
| argmax-oss-swift (WhisperKit) | 1.1.1 (8 oct), commit `1bbc57cb7fe6410248a685b1c5a3c6d56adc2ed4`. En uso desde el Hito 1 | MIT (LICENSE comprobado en la etiqueta el 2026-12-07). El código de Hugging Face que incluye (Hub, Tokenizers) es Apache 2.0 | Activo. El repositorio `WhisperKit` sirve ya el de `argmax-oss-swift`. La 1.0 rompió la API | Sí | https://github.com/argmaxinc/argmax-oss-swift |
| swift-argument-parser (transitiva de argmax-oss-swift) | 1.8.2, commit `6a52f3251125d74daf04fcbd5e6f08a75d074382` | Apache 2.0 con Runtime Library Exception | Activo (Apple) | Sí. Solo la usa la CLI de Argmax; la app no la enlaza | https://github.com/apple/swift-argument-parser |
| mlx-swift-lm | 3.33.0 (17 nov) | MIT | Activo. La 3.x rompe la 2.x. Package.swift declara iOS 17. El producto `MLXFoundationModels` exige el SDK 27 y es un *trait* que se puede desactivar | Sí | https://github.com/ml-explore/mlx-swift-lm |
| mlx-swift (dependencia de la anterior) | 0.33.0 | MIT (por confirmar al resolver) | Activo | Sí | https://github.com/ml-explore/mlx-swift |
| GRDB.swift | 7.12.1 (30 nov) | MIT | Activo. iOS 13 o superior, Swift 6.1 o superior | Sí | https://github.com/groue/GRDB.swift |
| llama.cpp (alternativa, no prevista) | b13026 (6 dic), con XCFramework para iOS | MIT | Muy activo; una versión por commit | Sí | https://github.com/ggml-org/llama.cpp |

Las dependencias transitivas se listan al resolver por primera vez en CI y se añaden a `docs/dependencias-permitidas.json`.

## Herramientas que no van dentro de la app
| Herramienta | Versión | Licencia | Uso |
|---|---|---|---|
| XcodeGen | 2.49.0, `xcodegen.zip` con SHA-256 `ae5598b33a19ad1e23e775d6648f97375c3529c970905f489358a21055b65e53` | MIT | Generar el `.xcodeproj` en CI |
| actions/checkout | v7.0.1, commit `3d3c42e5aac5ba805825da76410c181273ba90b1` | MIT | CI |
| whisper.cpp | v1.9.6 (23 nov) | MIT | Batería de transcripción en el PC |
| llama.cpp (binarios para Windows) | b13026: `llama-b13026-bin-win-cpu-x64.zip` y `llama-b13026-bin-win-vulkan-x64.zip`. Sin SHA-256 publicado, solo atestación de GitHub | MIT | Prueba de LLM en el PC |

## Modelos de transcripción
| Modelo | Tamaño | Licencia | Notas |
|---|---|---|---|
| Whisper de OpenAI (pesos) | | MIT | https://github.com/openai/whisper |
| `argmaxinc/whisperkit-coreml` | `openai_whisper-large-v3-v20240930_626MB`, `..._turbo_632MB`, `openai_whisper-small_216MB`, `openai_whisper-medium` y otros | MIT | El README recomienda `large-v3-v20240930_626MB` para varios idiomas. Las variantes `distil-*` son solo para inglés: descartadas |
| `openai_whisper-tiny` (solo CI) | 79 MB con el tokenizador de `openai/whisper-tiny` | MIT (pesos de OpenAI y conversión de Argmax) | Prueba de extremo a extremo en CI. No va en la app. Commits y SHA-256 en `scripts/modelo-ci.json` |
| SpeechAnalyzer / SpeechTranscriber (Apple) | Lo descarga el sistema | Parte de iOS 26 | Admite español en local. Hay informes de que no está disponible en iPhone 11 |

Precisión publicada en español (WER, menor es mejor). Artículo Whisper-LM sobre Common Voice 13: small 9,7 %, medium 6,4 %, large-v3 4,4 %. Ficha de un ajuste fino, sobre CV17: turbo 6,9 %. Son conjuntos distintos y no se comparan entre sí: por eso hacemos nuestra batería.

## Modelos de lenguaje candidatos
| Modelo | Licencia | Contexto | Español | MLX de 4 bits en mlx-community | GGUF para la prueba en el PC |
|---|---|---|---|---|---|
| Qwen3.5-4B | Apache 2.0 | 262K | "201 idiomas"; no nombra el español | `Qwen3.5-4B-MLX-4bit` | `unsloth/Qwen3.5-4B-GGUF`, `ggml-org/Qwen3.5-4B-GGUF` |
| Qwen3.5-2B | Apache 2.0 | 262K | Igual. La ficha avisa de que cae en bucles en modo de razonamiento | `Qwen3.5-2B-MLX-4bit` | `unsloth/Qwen3.5-2B-GGUF` |
| Gemma 4 E4B-it | Apache 2.0, comprobado el 2026-12-06. `google/gemma-4-E4B-it` declara `apache-2.0`, y su enlace de licencia (`ai.google.dev/gemma/docs/gemma_4_license`) redirige al texto de Apache 2.0 sin cambios. Las "Gemma Terms of Use" (modificadas el 1-4-2026), con la política de usos prohibidos y la obligación de trasladarla al usuario, dicen: "For Gemma 4 terms, see the Gemma 4 license"; su apéndice solo cubre Gemma 1 a 3n. La etiqueta `license:gemma` de `mlx-community/gemma-4-e4b-it-4bit` es un error de metadatos de la conversión: si se elige Gemma, convertir los pesos de Google nosotros o usar una conversión etiquetada como Apache | 128K | "35+ idiomas"; no nombra el español | `gemma-4-e4b-it-4bit`, `gemma-4-E4B-it-qat-4bit` | `ggml-org/gemma-4-E4B-it-GGUF`, `google/gemma-4-E4B-it-qat-q4_0-gguf` |
| Gemma 4 E2B-it | Igual que E4B | 128K | Igual | `gemma-4-e2b-it-4bit`, `gemma-4-E2B-it-qat-4bit` | `ggml-org/gemma-4-E2B-it-GGUF` |
| Ministral 3 3B Instruct 2512 | Apache 2.0 | 256K | Sí, lo nombra | `Ministral-3-3B-Instruct-2512-4bit` | `mistralai/Ministral-3-3B-Instruct-2512-GGUF` (oficial) |
| Salamandra 2B instruct (BSC) | Apache 2.0, "investigación y uso comercial" | 8K | Entrenado en español | No hay conversión de 4 bits: habría que convertirlo nosotros | Solo de terceros poco conocidos (`mradermacher/salamandra-2b-instruct-GGUF`) |

Soporte en mlx-swift-lm (carpeta `Libraries/MLXLLM/Models`): `Qwen35.swift`, `Gemma4Text.swift`, `Mistral3Text.swift` y `Llama.swift` (la arquitectura de Salamandra). Los cuatro candidatos se pueden cargar.

Descartados:
- Salamandra 7B instruct 2606: su ficha la declara para investigación y rechaza su idoneidad para un despliegue comercial.
- Llama 3.2 3B: licencia comunitaria con política de uso, no Apache ni MIT.

## Datos de prueba versionados
| Datos | Licencia | Uso |
|---|---|---|
| Dos clips de FLEURS (`google/fleurs`, es_419, partición dev; ids en `Packages/ActaMotores/Tests/ActaMotoresTests/Fixtures/casos.json`), convertidos a PCM de 16 bits | CC BY 4.0 (atribución: Google, FLEURS) | Prueba de extremo a extremo en CI. No van en la app |

## Avisos que debe mostrar la app
- Licencia Apache 2.0 y archivo NOTICE del modelo de lenguaje elegido.
- Licencias MIT de WhisperKit, mlx-swift, mlx-swift-lm y GRDB, y Apache 2.0 del código de Hugging Face que incluye WhisperKit.
- Licencia MIT de los pesos de Whisper.
- Se mostrarán en Ajustes, en Licencias, generadas desde este documento en el Hito 5.
