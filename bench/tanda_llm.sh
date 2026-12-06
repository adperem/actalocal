#!/usr/bin/env bash
# Evalúa los LLM candidatos uno a uno (descargar, evaluar, borrar) con el proceso v2 (fusión de notas).
# Uso desde la raíz del repositorio, en Git Bash: bash bench/tanda_llm.sh [id ...]
set -u
export PYTHONIOENCODING=utf-8
declare -A ARCHIVO=(
  [llm-ministral3-3b]=Ministral-3-3B-Instruct-2512-Q4_K_M.gguf
  [llm-gemma4-e4b]=gemma-4-E4B-it-Q4_0.gguf
  [llm-qwen35-4b]=Qwen3.5-4B-Q4_K_M.gguf
  [llm-qwen35-2b]=Qwen3.5-2B-Q4_K_M.gguf
  [llm-gemma4-e2b]=gemma-4-E2B-it-Q4_0.gguf
  [llm-salamandra-2b]=salamandra-2b-instruct.Q4_K_M.gguf
)
IDS=("$@")
[ ${#IDS[@]} -eq 0 ] && IDS=(llm-ministral3-3b llm-gemma4-e4b llm-qwen35-4b llm-qwen35-2b llm-gemma4-e2b llm-salamandra-2b)
for id in "${IDS[@]}"; do
  f=${ARCHIVO[$id]}
  nombre="${PREFIJO:-v2}-${f%.gguf}"
  if ! python -I bench/descargar.py "$id" > /dev/null; then echo "FALLO descarga $id"; continue; fi
  python -I bench/evaluar_llm.py --modelo "bench/modelos/$f" --salida "$nombre" 2>&1 | grep -v "^$" | tail -5
  cp bench/salidas/llm/servidor.log "bench/salidas/llm/$nombre/servidor.log" 2>/dev/null
  python -I bench/descargar.py --borrar "$id"
  echo "TERMINADO $id"
done
