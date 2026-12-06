"""Tasa de error por palabra (WER) para la batería de transcripción en español.

Sin dependencias: solo la biblioteca estándar de Python 3.10 o superior.
Debe dar lo mismo que `CalculadoraWER` de ActaCore; los dos se prueban con
`Packages/ActaCore/Tests/ActaCoreTests/Fixtures/wer-casos.json`.

Uso:
  python -I bench/wer.py --autotest
  python -I bench/wer.py --referencias DIR --hipotesis DIR [--quitar-tildes] [--csv salida.csv]

Cada referencia es `<id>.txt` en DIR de referencias y su hipótesis, `<id>.txt` en DIR de hipótesis.
"""

from __future__ import annotations

import argparse
import csv
import json
import sys
import unicodedata
from dataclasses import dataclass
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
CASOS = RAIZ / "Packages" / "ActaCore" / "Tests" / "ActaCoreTests" / "Fixtures" / "wer-casos.json"
CATEGORIAS_VALIDAS = {"Lu", "Ll", "Lt", "Lm", "Lo", "Nd", "Nl", "No"}


def palabras(texto: str, quitar_tildes: bool = False) -> list[str]:
    """NFC, minúsculas, lo que no sea letra o número pasa a espacio, espacios colapsados."""
    base = unicodedata.normalize("NFC", texto).lower()
    if quitar_tildes:
        base = "".join(c for c in unicodedata.normalize("NFD", base) if unicodedata.category(c) != "Mn")
    limpio = "".join(c if unicodedata.category(c) in CATEGORIAS_VALIDAS else " " for c in base)
    return limpio.split()


@dataclass(frozen=True)
class ResultadoWER:
    sustituciones: int
    borrados: int
    inserciones: int
    palabras_referencia: int

    @property
    def errores(self) -> int:
        return self.sustituciones + self.borrados + self.inserciones

    @property
    def wer(self) -> float:
        if self.palabras_referencia == 0:
            return 0.0 if self.errores == 0 else 1.0
        return self.errores / self.palabras_referencia


def alinear(ref: list[str], hip: list[str]) -> ResultadoWER:
    """Levenshtein por palabras. Empates: sustitución, luego borrado, luego inserción."""
    # Cada celda: (coste, sustituciones, borrados, inserciones)
    anterior = [(j, 0, 0, j) for j in range(len(hip) + 1)]
    for fila in range(1, len(ref) + 1):
        actual = [(fila, 0, fila, 0)]
        for j in range(1, len(hip) + 1):
            if ref[fila - 1] == hip[j - 1]:
                actual.append(anterior[j - 1])
                continue
            c, s, b, i = anterior[j - 1]
            mejor = (c + 1, s + 1, b, i)
            c, s, b, i = anterior[j]
            if c + 1 < mejor[0]:
                mejor = (c + 1, s, b + 1, i)
            c, s, b, i = actual[j - 1]
            if c + 1 < mejor[0]:
                mejor = (c + 1, s, b, i + 1)
            actual.append(mejor)
        anterior = actual
    _, s, b, i = anterior[len(hip)]
    return ResultadoWER(s, b, i, len(ref))


def calcular(referencia: str, hipotesis: str, quitar_tildes: bool = False) -> ResultadoWER:
    return alinear(palabras(referencia, quitar_tildes), palabras(hipotesis, quitar_tildes))


def agregado(resultados: list[ResultadoWER]) -> ResultadoWER:
    return ResultadoWER(
        sum(r.sustituciones for r in resultados),
        sum(r.borrados for r in resultados),
        sum(r.inserciones for r in resultados),
        sum(r.palabras_referencia for r in resultados),
    )


def autotest() -> int:
    casos = json.loads(CASOS.read_text(encoding="utf-8"))
    fallos = 0
    for caso in casos:
        r = calcular(caso["referencia"], caso["hipotesis"], caso["quitarTildes"])
        esperado = (caso["sustituciones"], caso["borrados"], caso["inserciones"], caso["palabrasReferencia"])
        obtenido = (r.sustituciones, r.borrados, r.inserciones, r.palabras_referencia)
        if obtenido != esperado:
            fallos += 1
            print(f"FALLO {caso['nombre']}: esperado {esperado}, obtenido {obtenido}")
    print(f"{len(casos) - fallos}/{len(casos)} casos correctos")
    return 1 if fallos else 0


def evaluar(dir_ref: Path, dir_hip: Path, quitar_tildes: bool, salida_csv: Path | None) -> int:
    filas = []
    resultados = []
    faltan = []
    for ref_path in sorted(dir_ref.glob("*.txt")):
        hip_path = dir_hip / ref_path.name
        if not hip_path.exists():
            faltan.append(ref_path.stem)
            continue
        r = calcular(ref_path.read_text(encoding="utf-8"), hip_path.read_text(encoding="utf-8"), quitar_tildes)
        resultados.append(r)
        filas.append((ref_path.stem, r))
    if not resultados:
        print("No hay pares referencia e hipótesis.", file=sys.stderr)
        return 1
    total = agregado(resultados)
    for nombre, r in filas:
        print(f"{nombre}\t{r.wer:.2%}\t(S={r.sustituciones} B={r.borrados} I={r.inserciones} N={r.palabras_referencia})")
    print(f"TOTAL\t{total.wer:.2%}\t({len(resultados)} archivos, {total.palabras_referencia} palabras)")
    if faltan:
        print(f"Sin hipótesis: {', '.join(faltan)}", file=sys.stderr)
    if salida_csv:
        with salida_csv.open("w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(["id", "wer", "sustituciones", "borrados", "inserciones", "palabras_referencia"])
            for nombre, r in filas:
                w.writerow([nombre, f"{r.wer:.6f}", r.sustituciones, r.borrados, r.inserciones, r.palabras_referencia])
            w.writerow(["TOTAL", f"{total.wer:.6f}", total.sustituciones, total.borrados, total.inserciones, total.palabras_referencia])
    return 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--autotest", action="store_true")
    p.add_argument("--referencias", type=Path)
    p.add_argument("--hipotesis", type=Path)
    p.add_argument("--quitar-tildes", action="store_true")
    p.add_argument("--csv", type=Path)
    a = p.parse_args()
    if a.autotest:
        return autotest()
    if not (a.referencias and a.hipotesis):
        p.error("indica --autotest o --referencias y --hipotesis")
    return evaluar(a.referencias, a.hipotesis, a.quitar_tildes, a.csv)


if __name__ == "__main__":
    sys.exit(main())
