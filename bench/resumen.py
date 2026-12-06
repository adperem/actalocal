"""Imprime en Markdown las tablas de resultados de bench/salidas (transcripción y actas).

Uso: python -I bench/resumen.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
SALIDAS = RAIZ / "bench" / "salidas"


def tabla_asr() -> None:
    filas = []
    for ruta in sorted((SALIDAS / "asr").glob("*/*/resumen.json")):
        filas.append(json.loads(ruta.read_text(encoding="utf-8")))
    if not filas:
        return
    print("| Modelo | Conjunto | Archivos | Minutos | WER | WER sin tildes | Factor de tiempo real (PC) |")
    print("|---|---|---|---|---|---|---|")
    for r in sorted(filas, key=lambda r: (r["conjunto"], r["wer"])):
        print(f"| {r['modelo']} | {r['conjunto']} | {r['archivos']} | {r['minutos_audio']} | "
              f"{r['wer']:.1%} | {r['wer_sin_tildes']:.1%} | {r['factor_tiempo_real']} |")
    print()


def tabla_llm() -> None:
    resultados = []
    for r in sorted((SALIDAS / "llm").glob("*/resultados.json")):
        res = json.loads(r.read_text(encoding="utf-8"))
        proceso = "v1" if not res.get("fusion_notas") else ("v3" if (res.get("version_prompts") or 1) >= 2 else "v2")
        res["proceso"] = proceso
        res["etiqueta"] = f"{res['modelo'].removesuffix('.gguf')} ({proceso})"
        resultados.append(res)
    resultados.sort(key=lambda x: ({"v3": 0, "v2": 1, "v1": 2}[x["proceso"]], x["modelo"]))
    if not resultados:
        return
    print("| Modelo | Hechos recuperados | En su sección | Estructura válida | Prohibidos | Tok/s generación (PC) | Segundos totales |")
    print("|---|---|---|---|---|---|---|")
    for res in resultados:
        g = res["guiones"].values()
        hechos = sum(x["hechos_recuperados"] for x in g)
        total = sum(x["hechos_total"] for x in g)
        sec = sum(x["hechos_en_su_seccion"] for x in g)
        sec_total = sum(x["hechos_con_seccion"] for x in g)
        validas = sum(x["estructura_valida"] for x in g)
        prohibidos = sum(len(x["prohibidos_encontrados"]) for x in g)
        tps = sum(x["tokens_por_segundo_generacion"] for x in g) / len(g)
        segundos = sum(x["segundos"] for x in g)
        print(f"| {res['etiqueta']} | {hechos}/{total} ({hechos / total:.0%}) | {sec}/{sec_total} ({sec / sec_total:.0%}) | "
              f"{validas}/{len(g)} | {prohibidos} | {tps:.0f} | {segundos:.0f} |")
    print()
    print("Detalle por guion (hechos recuperados / total, prohibidos encontrados):")
    print()
    for res in resultados:
        partes = [f"{gid} {x['hechos_recuperados']}/{x['hechos_total']}"
                  + (f" [{', '.join(p['id'] for p in x['prohibidos_encontrados'])}]" if x["prohibidos_encontrados"] else "")
                  for gid, x in res["guiones"].items()]
        print(f"- {res['etiqueta']}: " + "; ".join(partes))
    print()


def main() -> int:
    tabla_asr()
    tabla_llm()
    return 0


if __name__ == "__main__":
    sys.exit(main())
