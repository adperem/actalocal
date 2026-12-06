"""Une los turnos sintetizados de cada guion en un WAV mono de 16 kHz y escribe sus referencias.

Entrada: bench/datos/sinteticos/<id>/turno-NNN.wav (de sintetizar.ps1) y bench/guiones/<id>.json.
Salida en bench/datos/sinteticos/:
  <id>.wav           audio de 16 kHz, 16 bits, mono, con 0,6 s de silencio entre turnos y ruido de fondo leve
  <id>.txt           referencia para el WER (texto de los turnos, sin hablantes)
  <id>.marcas.txt    transcripción de referencia con [mm:ss] por turno, sin hablantes (como la daría Whisper)

El ruido es determinista (semilla fija) para que el audio sea reproducible. Solo biblioteca estándar.
Uso: python -I bench/montar_audio.py
"""

from __future__ import annotations

import array
import json
import random
import sys
import wave
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
GUIONES = RAIZ / "bench" / "guiones"
SINTETICOS = RAIZ / "bench" / "datos" / "sinteticos"
FRECUENCIA = 16000
SILENCIO_S = 0.6
AMPLITUD_RUIDO = 120  # sobre 32767: ruido de sala muy leve


def leer_mono(ruta: Path) -> tuple[array.array, int]:
    with wave.open(str(ruta), "rb") as w:
        if w.getsampwidth() != 2:
            raise ValueError(f"{ruta}: solo se admiten muestras de 16 bits")
        canales, frecuencia = w.getnchannels(), w.getframerate()
        datos = array.array("h", w.readframes(w.getnframes()))
    if sys.byteorder == "big":
        datos.byteswap()
    if canales > 1:
        datos = array.array("h", (sum(datos[i : i + canales]) // canales for i in range(0, len(datos), canales)))
    return datos, frecuencia


def remuestrear(datos: array.array, origen: int, destino: int) -> array.array:
    """Interpolación lineal. Suficiente para voz sintética que se va a transcribir."""
    if origen == destino or not datos:
        return datos
    paso = origen / destino
    n = int(len(datos) / paso)
    salida = array.array("h", bytes(2 * n))
    for i in range(n):
        x = i * paso
        j = int(x)
        f = x - j
        a = datos[j]
        b = datos[j + 1] if j + 1 < len(datos) else a
        salida[i] = int(a + (b - a) * f)
    return salida


def marca(segundos: float) -> str:
    total = int(segundos)
    return f"[{total // 60:02d}:{total % 60:02d}]"


def montar(guion: dict) -> None:
    carpeta = SINTETICOS / guion["id"]
    turnos = sorted(carpeta.glob("turno-*.wav"))
    if len(turnos) != len(guion["turnos"]):
        raise SystemExit(f"{guion['id']}: hay {len(turnos)} WAV y {len(guion['turnos'])} turnos; ejecuta sintetizar.ps1")
    rng = random.Random(guion["id"])
    silencio = array.array("h", bytes(2 * int(SILENCIO_S * FRECUENCIA)))
    audio = array.array("h")
    referencia, con_marcas = [], []
    for ruta, (_, texto) in zip(turnos, guion["turnos"]):
        datos, frecuencia = leer_mono(ruta)
        con_marcas.append(f"{marca(len(audio) / FRECUENCIA)} {texto}")
        referencia.append(texto)
        audio.extend(remuestrear(datos, frecuencia, FRECUENCIA))
        audio.extend(silencio)
    for i in range(len(audio)):
        audio[i] = max(-32768, min(32767, audio[i] + rng.randint(-AMPLITUD_RUIDO, AMPLITUD_RUIDO)))
    if sys.byteorder == "big":
        audio.byteswap()
    with wave.open(str(SINTETICOS / f"{guion['id']}.wav"), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(FRECUENCIA)
        w.writeframes(audio.tobytes())
    (SINTETICOS / f"{guion['id']}.txt").write_text("\n".join(referencia) + "\n", encoding="utf-8")
    (SINTETICOS / f"{guion['id']}.marcas.txt").write_text("\n".join(con_marcas) + "\n", encoding="utf-8")
    palabras = sum(len(t.split()) for t in referencia)
    print(f"{guion['id']}: {len(audio) / FRECUENCIA / 60:.1f} min, {palabras} palabras")


def main() -> int:
    for ruta in sorted(GUIONES.glob("*.json")):
        montar(json.loads(ruta.read_text(encoding="utf-8")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
