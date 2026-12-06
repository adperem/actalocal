"""Transcribe la batería con whisper.cpp y calcula el WER por modelo.

Conjuntos:
  fleurs       bench/datos/fleurs/wav/*.wav con referencias en bench/datos/fleurs/ref/
  sinteticos   bench/datos/sinteticos/<id>.wav con referencias <id>.txt (reuniones de los guiones)

Salidas en bench/salidas/asr/<modelo>/<conjunto>/: <id>.txt (texto), <id>.marcas.txt ([mm:ss] por
segmento, solo sintéticos) y resumen.json (WER, tiempo y factor de tiempo real).
Uso: python -I bench/transcribir.py --modelo bench/modelos/ggml-small.bin [--conjuntos fleurs sinteticos]
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
import struct
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import wer  # noqa: E402  (módulo hermano de bench/)

RAIZ = Path(__file__).resolve().parent.parent
DATOS = RAIZ / "bench" / "datos"


def ejecutable() -> Path:
    candidatos = sorted((RAIZ / "bench" / "bin" / "whisper").rglob("whisper-cli.exe"))
    if not candidatos:
        raise SystemExit("No encuentro whisper-cli.exe; ejecuta: python -I bench/descargar.py whisper-bin-cuda")
    return candidatos[0]


def duracion(wav: Path) -> float:
    """Duración leyendo la cabecera RIFF: FLEURS usa WAV de coma flotante, que `wave` no admite."""
    datos = wav.read_bytes()
    if datos[:4] != b"RIFF" or datos[8:12] != b"WAVE":
        raise ValueError(f"{wav} no es WAV")
    pos, bytes_por_segundo, tam_datos = 12, None, None
    while pos + 8 <= len(datos):
        ident, tam = datos[pos : pos + 4], struct.unpack("<I", datos[pos + 4 : pos + 8])[0]
        if ident == b"fmt ":
            bytes_por_segundo = struct.unpack("<I", datos[pos + 16 : pos + 20])[0]
        elif ident == b"data":
            tam_datos = min(tam, len(datos) - pos - 8)
        pos += 8 + tam + (tam & 1)
    if not bytes_por_segundo or tam_datos is None:
        raise ValueError(f"{wav}: cabecera WAV incompleta")
    return tam_datos / bytes_por_segundo


def marca(ms: int) -> str:
    s = ms // 1000
    return f"[{s // 60:02d}:{s % 60:02d}]"


def transcribir(exe: Path, modelo: Path, wav: Path, base_salida: Path) -> tuple[str, list[str]]:
    base_salida.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(
        [str(exe), "-m", str(modelo), "-f", str(wav), "-l", "es", "-t", "8", "-oj", "-of", str(base_salida), "-np"],
        check=True, capture_output=True,
    )
    datos = json.loads(base_salida.with_suffix(".json").read_text(encoding="utf-8", errors="replace"))
    segmentos = datos.get("transcription", [])
    texto = " ".join(s["text"].strip() for s in segmentos).strip()
    marcas = [f"{marca(s['offsets']['from'])} {s['text'].strip()}" for s in segmentos if s["text"].strip()]
    base_salida.with_suffix(".json").unlink()
    return texto, marcas


def evaluar(exe: Path, modelo: Path, conjunto: str) -> dict:
    if conjunto == "fleurs":
        wavs = sorted((DATOS / "fleurs" / "wav").glob("*.wav"))
        ref_de = lambda w: DATOS / "fleurs" / "ref" / f"{w.stem}.txt"  # noqa: E731
    else:
        wavs = sorted((DATOS / "sinteticos").glob("*.wav"))
        ref_de = lambda w: w.with_suffix(".txt")  # noqa: E731
    if not wavs:
        raise SystemExit(f"Conjunto {conjunto} vacío; prepáralo antes")
    salida = RAIZ / "bench" / "salidas" / "asr" / modelo.stem / conjunto
    resultados, por_archivo = [], {}
    segundos_audio = segundos_proceso = 0.0
    for wav in wavs:
        inicio = time.perf_counter()
        texto, marcas = transcribir(exe, modelo, wav, salida / wav.stem)
        segundos_proceso += time.perf_counter() - inicio
        segundos_audio += duracion(wav)
        (salida / f"{wav.stem}.txt").write_text(texto + "\n", encoding="utf-8")
        if conjunto == "sinteticos":
            (salida / f"{wav.stem}.marcas.txt").write_text("\n".join(marcas) + "\n", encoding="utf-8")
        r = wer.calcular(ref_de(wav).read_text(encoding="utf-8"), texto)
        r_sin = wer.calcular(ref_de(wav).read_text(encoding="utf-8"), texto, quitar_tildes=True)
        resultados.append((r, r_sin))
        por_archivo[wav.stem] = round(r.wer, 4)
    total = wer.agregado([r for r, _ in resultados])
    total_sin = wer.agregado([r for _, r in resultados])
    resumen = {
        "modelo": modelo.name,
        "conjunto": conjunto,
        "archivos": len(wavs),
        "minutos_audio": round(segundos_audio / 60, 2),
        "wer": round(total.wer, 4),
        "wer_sin_tildes": round(total_sin.wer, 4),
        "palabras_referencia": total.palabras_referencia,
        "segundos_proceso": round(segundos_proceso, 1),
        "factor_tiempo_real": round(segundos_proceso / segundos_audio, 3),
        "por_archivo": por_archivo,
        "nota": "Tiempo en PC (whisper.cpp con CUDA en RTX 3050 Laptop), incluye la carga del modelo en cada archivo. No representa el iPhone.",
    }
    (salida / "resumen.json").write_text(json.dumps(resumen, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"{modelo.name} {conjunto}: WER {total.wer:.2%} (sin tildes {total_sin.wer:.2%}), "
          f"{segundos_audio / 60:.1f} min en {segundos_proceso:.0f} s")
    return resumen


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--modelo", type=Path, required=True)
    p.add_argument("--conjuntos", nargs="+", default=["fleurs", "sinteticos"], choices=["fleurs", "sinteticos"])
    a = p.parse_args()
    exe = ejecutable()
    for c in a.conjuntos:
        evaluar(exe, a.modelo.resolve(), c)
    return 0


if __name__ == "__main__":
    sys.exit(main())
