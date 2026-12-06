"""Extrae un subconjunto fijo de FLEURS en español (es_419, partición dev) para la batería.

Entrada: bench/datos/fleurs/dev.tsv y dev.tar.gz (de descargar.py).
Salida: bench/datos/fleurs/wav/<id>.wav y bench/datos/fleurs/ref/<id>.txt con la transcripción original.
Toma las N primeras filas del TSV (orden del archivo), así que el subconjunto es reproducible.
Uso: python -I bench/preparar_fleurs.py [--n 80]
"""

from __future__ import annotations

import argparse
import csv
import sys
import tarfile
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
CARPETA = RAIZ / "bench" / "datos" / "fleurs"


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--n", type=int, default=80)
    a = p.parse_args()
    csv.field_size_limit(10_000_000)
    filas = []
    with (CARPETA / "dev.tsv").open(encoding="utf-8", newline="") as f:
        for fila in csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE):
            # id, archivo, transcripción original, transcripción normalizada, fonemas, muestras, género
            filas.append((fila[1], fila[2]))
            if len(filas) == a.n:
                break
    buscados = {archivo: texto for archivo, texto in filas}
    (CARPETA / "wav").mkdir(exist_ok=True)
    (CARPETA / "ref").mkdir(exist_ok=True)
    extraidos = 0
    with tarfile.open(CARPETA / "dev.tar.gz", "r:gz") as tar:
        for miembro in tar:
            nombre = Path(miembro.name).name
            if nombre not in buscados or not miembro.isfile():
                continue
            origen = tar.extractfile(miembro)
            if origen is None:
                continue
            ident = Path(nombre).stem
            (CARPETA / "wav" / f"{ident}.wav").write_bytes(origen.read())
            (CARPETA / "ref" / f"{ident}.txt").write_text(buscados[nombre] + "\n", encoding="utf-8")
            extraidos += 1
            if extraidos == len(buscados):
                break
    print(f"FLEURS es_419 dev: {extraidos} de {len(buscados)} audios extraídos")
    return 0 if extraidos == len(buscados) else 1


if __name__ == "__main__":
    sys.exit(main())
