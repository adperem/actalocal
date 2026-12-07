"""Descarga el modelo de Whisper de la prueba de extremo a extremo y comprueba el SHA-256 de cada archivo.

Solo para CI y para el PC: la app nunca descarga nada (sus modelos llegan por Background Assets, ADR-0014).
El manifiesto scripts/modelo-ci.json fija el commit de cada repositorio de Hugging Face y el SHA-256 de cada
archivo. Si un hash no coincide, borra lo descargado y falla.

Uso (desde la raíz; solo biblioteca estándar):
  python -I scripts/descargar_modelo_ci.py --destino DIR     descarga en DIR/<carpeta> e imprime esa ruta
  python -I scripts/descargar_modelo_ci.py --generar         regenera el manifiesto con el commit actual de main
                                                             (revisa el diff antes de confirmarlo)
"""

from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import sys
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path, PurePosixPath

RAIZ = Path(__file__).resolve().parent.parent
MANIFIESTO = RAIZ / "scripts" / "modelo-ci.json"
HUB = "https://huggingface.co"
AGENTE = "actalocal-ci/1.0"

# Qué se genera con --generar: el modelo CoreML de Argmax y el tokenizador del modelo original de OpenAI.
# WhisperKit no trae el tokenizador en la carpeta del modelo y, si falta, lo descarga él (amenaza T4).
FUENTES = {
    "carpeta": "openai_whisper-tiny",
    "modelo": {"repo": "argmaxinc/whisperkit-coreml", "ruta": "openai_whisper-tiny"},
    "tokenizador": {"repo": "openai/whisper-tiny", "archivos": ["tokenizer.json", "tokenizer_config.json"]},
}


def pedir(url: str):
    return urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": AGENTE}), timeout=60)


def pedir_json(url: str):
    with pedir(url) as r:
        return json.loads(r.read().decode("utf-8"))


def url_archivo(repo: str, revision: str, ruta: str) -> str:
    return f"{HUB}/{repo}/resolve/{revision}/{urllib.parse.quote(ruta)}"


def descargar(url: str, destino: Path) -> str:
    """Descarga a destino y devuelve el SHA-256 en hexadecimal."""
    destino.parent.mkdir(parents=True, exist_ok=True)
    h = hashlib.sha256()
    with pedir(url) as r, destino.open("wb") as f:
        while bloque := r.read(1 << 20):
            f.write(bloque)
            h.update(bloque)
    return h.hexdigest()


def ruta_segura(base: Path, relativa: str) -> Path:
    partes = PurePosixPath(relativa).parts
    if not partes or PurePosixPath(relativa).is_absolute() or ".." in partes:
        raise SystemExit(f"ruta no válida en el manifiesto: {relativa}")
    ruta = (base / Path(*partes)).resolve()
    if not ruta.is_relative_to(base.resolve()):
        raise SystemExit(f"ruta fuera del destino: {relativa}")
    return ruta


def generar() -> int:
    modelo, tok = FUENTES["modelo"], FUENTES["tokenizador"]
    rev_modelo = pedir_json(f"{HUB}/api/models/{modelo['repo']}/revision/main")["sha"]
    rev_tok = pedir_json(f"{HUB}/api/models/{tok['repo']}/revision/main")["sha"]
    arbol = pedir_json(f"{HUB}/api/models/{modelo['repo']}/tree/{rev_modelo}/{modelo['ruta']}?recursive=true")

    archivos = []
    with tempfile.TemporaryDirectory() as tmp:
        for entrada in sorted((e for e in arbol if e["type"] == "file"), key=lambda e: e["path"]):
            relativa = PurePosixPath(entrada["path"]).relative_to(modelo["ruta"]).as_posix()
            sha = descargar(url_archivo(modelo["repo"], rev_modelo, entrada["path"]), Path(tmp) / "a")
            lfs = (entrada.get("lfs") or {}).get("oid")
            if lfs and lfs != sha:
                raise SystemExit(f"{entrada['path']}: el SHA-256 descargado no coincide con el de LFS")
            archivos.append({"repo": modelo["repo"], "revision": rev_modelo, "origen": entrada["path"],
                             "destino": relativa, "bytes": entrada["size"], "sha256": sha})
        for nombre in tok["archivos"]:
            destino = Path(tmp) / "a"
            sha = descargar(url_archivo(tok["repo"], rev_tok, nombre), destino)
            archivos.append({"repo": tok["repo"], "revision": rev_tok, "origen": nombre,
                             "destino": nombre, "bytes": destino.stat().st_size, "sha256": sha})

    datos = {
        "comentario": "Modelo de la prueba de extremo a extremo en CI. Generado con scripts/descargar_modelo_ci.py --generar. "
                      "Licencias: pesos de Whisper MIT (OpenAI) y conversión CoreML MIT (Argmax).",
        "carpeta": FUENTES["carpeta"],
        "archivos": archivos,
    }
    with MANIFIESTO.open("w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(datos, indent=2, ensure_ascii=False) + "\n")
    total = sum(a["bytes"] for a in archivos)
    print(f"manifiesto: {len(archivos)} archivos, {total / 1e6:.1f} MB, modelo @ {rev_modelo[:10]}, tokenizador @ {rev_tok[:10]}")
    return 0


def instalar(destino: Path) -> int:
    datos = json.loads(MANIFIESTO.read_text(encoding="utf-8"))
    carpeta = ruta_segura(destino, datos["carpeta"])
    if carpeta.exists():
        shutil.rmtree(carpeta)
    for a in datos["archivos"]:
        archivo = ruta_segura(carpeta, a["destino"])
        sha = descargar(url_archivo(a["repo"], a["revision"], a["origen"]), archivo)
        if sha != a["sha256"]:
            shutil.rmtree(carpeta, ignore_errors=True)
            print(f"descargar_modelo_ci: FALLA, SHA-256 distinto en {a['destino']}", file=sys.stderr)
            return 1
    print(carpeta)
    return 0


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    grupo = p.add_mutually_exclusive_group(required=True)
    grupo.add_argument("--destino", type=Path)
    grupo.add_argument("--generar", action="store_true")
    a = p.parse_args()
    return generar() if a.generar else instalar(a.destino)


if __name__ == "__main__":
    sys.exit(main())
