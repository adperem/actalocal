"""Descarga o borra elementos de bench/descargas.json comprobando su SHA-256.

Uso (solo biblioteca estándar):
  python -I bench/descargar.py <id> [<id> ...]     descarga, comprueba y, si es zip, descomprime
  python -I bench/descargar.py --borrar <id> ...   borra lo descargado
  python -I bench/descargar.py --lista
Los destinos están bajo bench/ y git los ignora. Si el hash no coincide, se borra el archivo y falla.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
import urllib.request
import zipfile
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
MANIFIESTO = RAIZ / "bench" / "descargas.json"
AGENTE = "bench-descargas/1.0"


def elementos() -> dict[str, dict]:
    return {e["id"]: e for e in json.loads(MANIFIESTO.read_text(encoding="utf-8"))["elementos"]}


def ruta_segura(destino: str) -> Path:
    ruta = (RAIZ / destino).resolve()
    if not ruta.is_relative_to((RAIZ / "bench").resolve()):
        raise SystemExit(f"destino fuera de bench/: {destino}")
    return ruta


def descargar(e: dict) -> None:
    destino = ruta_segura(e["destino"])
    archivo = destino.with_name(destino.name + ".zip") if e["tipo"] == "zip" else destino
    marca = destino / f".{e['id']}.ok"
    if e["tipo"] == "zip" and marca.exists():
        print(f"{e['id']}: ya está en {destino.relative_to(RAIZ)}")
        return
    if e["tipo"] == "archivo" and destino.exists():
        print(f"{e['id']}: ya existe {destino.relative_to(RAIZ)}")
        return
    archivo.parent.mkdir(parents=True, exist_ok=True)
    temporal = archivo.with_name(archivo.name + ".parcial")
    h = hashlib.sha256()
    peticion = urllib.request.Request(e["url"], headers={"User-Agent": AGENTE})
    with urllib.request.urlopen(peticion, timeout=60) as r, temporal.open("wb") as f:
        total = int(r.headers.get("Content-Length") or 0)
        leido = 0
        while bloque := r.read(1 << 20):
            f.write(bloque)
            h.update(bloque)
            leido += len(bloque)
            if total:
                print(f"\r{e['id']}: {leido * 100 // total} % de {total / 1e6:.0f} MB", end="", flush=True)
    print()
    if e["sha256"] and h.hexdigest() != e["sha256"]:
        temporal.unlink()
        raise SystemExit(f"{e['id']}: SHA-256 no coincide ({h.hexdigest()})")
    temporal.replace(archivo)
    if e["tipo"] == "zip":
        destino.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(archivo) as z:
            for nombre in z.namelist():
                if not (destino / nombre).resolve().is_relative_to(destino.resolve()):
                    raise SystemExit(f"{e['id']}: ruta peligrosa en el zip: {nombre}")
            z.extractall(destino)
        archivo.unlink()
        marca.write_text(e["sha256"] or "", encoding="utf-8")
    print(f"{e['id']}: correcto ({'sin hash publicado' if not e['sha256'] else 'SHA-256 verificado'})")


def borrar(e: dict) -> None:
    destino = ruta_segura(e["destino"])
    if destino.is_dir():
        shutil.rmtree(destino)
    elif destino.exists():
        destino.unlink()
    print(f"{e['id']}: borrado")


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("ids", nargs="*")
    p.add_argument("--borrar", action="store_true")
    p.add_argument("--lista", action="store_true")
    a = p.parse_args()
    todos = elementos()
    if a.lista:
        for e in todos.values():
            print(f"{e['id']:24} {e['licencia']:12} {e['destino']}")
        return 0
    for i in a.ids:
        if i not in todos:
            raise SystemExit(f"id desconocido: {i}")
        (borrar if a.borrar else descargar)(todos[i])
    return 0


if __name__ == "__main__":
    sys.exit(main())
