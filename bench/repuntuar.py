"""Vuelve a puntuar las actas ya generadas con los guiones actuales, sin llamar al modelo.

Uso: python -I bench/repuntuar.py bench/salidas/llm/<carpeta> [...]
Sirve para comparar ejecuciones antiguas con comprobaciones añadidas después. Reescribe resultados.json
y conserva los tiempos y la velocidad de la ejecución original.
"""

from __future__ import annotations

import importlib.util
import json
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("evaluar_llm", RAIZ / "bench" / "evaluar_llm.py")
evaluar = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(evaluar)


def repuntuar(carpeta: Path) -> None:
    ruta = carpeta / "resultados.json"
    res = json.loads(ruta.read_text(encoding="utf-8"))
    for gid, datos in res["guiones"].items():
        guion = json.loads((RAIZ / "bench" / "guiones" / f"{gid}.json").read_text(encoding="utf-8"))
        plantilla = json.loads((evaluar.PLANTILLAS / f"{guion['plantilla']}.json").read_text(encoding="utf-8"))
        acta = (carpeta / f"{gid}.md").read_text(encoding="utf-8")
        datos.update(evaluar.puntuar(acta, guion, plantilla))
    ruta.write_bytes((json.dumps(res, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))
    print(f"{carpeta.name}: repuntuado")


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        repuntuar(Path(arg))
