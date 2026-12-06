# Batería de pruebas en el PC

Mide en Windows la **calidad** de los modelos candidatos de transcripción y de actas. La velocidad, la memoria y el calor solo se pueden medir en el iPhone (Hito 1 y Hito 2). Todo usa la biblioteca estándar de Python 3.10 o superior; ejecuta siempre con `python -I` desde la raíz del repositorio.

Los audios, los modelos, los binarios y las salidas van en `bench/datos/`, `bench/modelos/`, `bench/bin/` y `bench/salidas/`, que git ignora.

## Material
- `guiones/*.json`: cuatro reuniones ficticias, una por plantilla. Cada una trae turnos con hablante, hechos sembrados (con las palabras clave que el acta debe contener y la sección donde deben ir) y patrones prohibidos (distractores corregidos en la conversación e invenciones típicas).
- FLEURS es_419, partición dev (CC BY 4.0): frases leídas en español de América. Se usan las 80 primeras.

## Pasos
```
# 1. Audio sintético de los guiones (voces es-ES de Windows, sin descargas)
powershell -ExecutionPolicy Bypass -File bench\sintetizar.ps1
python -I bench/montar_audio.py

# 2. Descargas con el SHA-256 comprobado (lista: python -I bench/descargar.py --lista)
python -I bench/descargar.py whisper-bin-cuda fleurs-es-dev-audio fleurs-es-dev-tsv
python -I bench/preparar_fleurs.py

# 3. Transcripción: un modelo cada vez, y se borra al terminar
python -I bench/descargar.py whisper-small
python -I bench/transcribir.py --modelo bench/modelos/ggml-small.bin
python -I bench/descargar.py --borrar whisper-small

# 4. Actas: un LLM cada vez (usa la transcripción de large-v3-turbo como entrada)
#    llama.cpp para CUDA (en una RTX 3050, unas 5 veces más rápido que Vulkan con -ngl 99,
#    que no cabía en 4 GB de VRAM). Si hay binario CUDA, evaluar_llm.py lo prefiere.
python -I bench/descargar.py llama-bin-cuda llama-cudart
bash bench/tanda_llm.sh                      # los 6 candidatos: descarga, evalúa y borra uno a uno
bash bench/tanda_llm.sh llm-ministral3-3b    # o solo los indicados

# 5. Tabla resumen
python -I bench/resumen.py
```

## Proceso de las actas (v2)
1. La transcripción se trocea por tokens (`/tokenize` del servidor), con 2 líneas de solape.
2. Por cada trozo, el modelo extrae notas por sección (prompt `extraccion`).
3. `fusionar_notas` junta las notas de todos los trozos: agrupa por sección en el orden de la plantilla y quita las líneas "No consta" y las repetidas. Es determinista, sin modelo. Equivale a `FusionNotas` de ActaCore.
4. El modelo redacta el acta con las notas fusionadas (prompt `redaccion`) y `ValidadorActa` comprueba la estructura.

La v1 pasaba las notas sin fusionar. Con Qwen3.5-4B, la redacción perdía datos del primer trozo (empresa, fecha de despido, salario) porque el último trozo decía "No consta" o "no se tomaron acuerdos". Las salidas v1 quedan en `bench/salidas/llm/v1-*`, y `--sin-fusion` reproduce aquel proceso.

## Limitaciones conocidas
- La voz sintética de Windows es más limpia que una reunión real: el WER de los guiones subestima el real. FLEURS es habla leída. Faltan habla espontánea, solapamientos y ruido real.
- Los guiones tienen de 700 a 1.060 palabras, menos de lo previsto en el plan. Para probar el troceo se usan trozos de 1.000 tokens, en lugar de los ~2.500 que usará la app con reuniones largas.
- Los modelos van cuantizados en GGUF (Q4_K_M o Q4_0) con llama.cpp. En el iPhone irán en MLX de 4 bits: la calidad es parecida, pero no idéntica.
- Los hechos se comprueban por palabras clave. Lo que el modelo invente sin coincidir con ningún patrón prohibido hay que revisarlo leyendo las actas.
