"""Prueba real de modelos de lenguaje en español: genera actas con las plantillas de ActaCore y las puntúa.

Arranca llama-server (solo en 127.0.0.1) con el modelo indicado y, para cada guion de bench/guiones:
1. Toma la transcripción de entrada: la de Whisper (bench/salidas/asr/<asr>/sinteticos/<id>.marcas.txt)
   o, si no existe, la de referencia (bench/datos/sinteticos/<id>.marcas.txt).
2. La trocea por tokens con solape, extrae hechos de cada trozo y redacta el acta con los prompts de
   Packages/ActaCore/Sources/ActaCore/Resources/plantillas (los mismos que la app).
3. Puntúa: estructura (ValidadorActa), hechos sembrados recuperados (en cualquier parte y en su
   sección), patrones prohibidos (distractores e invenciones) y velocidad.

Salidas en bench/salidas/llm/<modelo>/: <guion>.md, <guion>.notas.md y resultados.json.
Uso: python -I bench/evaluar_llm.py --modelo bench/modelos/X.gguf [--asr ggml-large-v3-turbo-q5_0] [--trozo 1000]
Solo biblioteca estándar. El servidor se cierra al terminar.
"""

from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
import unicodedata
import urllib.request
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
PLANTILLAS = RAIZ / "Packages" / "ActaCore" / "Sources" / "ActaCore" / "Resources" / "plantillas"
PUERTO = 8099
URL = f"http://127.0.0.1:{PUERTO}"
ETIQUETAS = ["transcripcion", "notas"]


# ---------- Puertos en Python de ActaCore (deben comportarse igual que el código Swift) ----------

def sustituir(plantilla: str, valores: dict[str, str]) -> str:
    salida, resto = [], plantilla
    while (i := resto.find("{{")) != -1:
        salida.append(resto[:i])
        j = resto.find("}}", i + 2)
        if j == -1:
            raise ValueError("marcador sin cerrar")
        clave = resto[i + 2 : j].strip()
        if clave not in valores:
            raise ValueError(f"marcador desconocido: {clave}")
        salida.append(valores[clave])
        resto = resto[j + 2 :]
    salida.append(resto)
    return "".join(salida)


def neutralizar(texto: str) -> str:
    for etiqueta in ETIQUETAS:
        for forma in (f"<{etiqueta}>", f"</{etiqueta}>"):
            while True:
                i = texto.lower().find(forma)
                if i == -1:
                    break
                texto = texto[:i] + texto[i + len(forma) :]
    return texto


def clave_titulo(t: str) -> str:
    t = t.strip().strip("*_").strip()
    if t.endswith(":"):
        t = t[:-1]
    return t.strip().lower()


def secciones(markdown: str) -> list[tuple[str, str]]:
    resultado, titulo, lineas, en_codigo = [], None, [], False
    for linea in markdown.split("\n"):
        r = linea.strip()
        if r.startswith("```"):
            en_codigo = not en_codigo
        if not en_codigo and r.startswith("## "):
            if titulo is not None:
                resultado.append((titulo, "\n".join(lineas).strip()))
            titulo, lineas = r[3:].strip(), []
        elif titulo is not None:
            lineas.append(linea)
    if titulo is not None:
        resultado.append((titulo, "\n".join(lineas).strip()))
    return resultado


def validar(markdown: str, plantilla: dict) -> dict:
    leidas = secciones(markdown)
    esperadas = [s["titulo"] for s in plantilla["secciones"]]
    ce = [clave_titulo(t) for t in esperadas]
    cl = [clave_titulo(t) for t, _ in leidas]
    orden = [ce.index(c) for c in cl if c in ce]
    return {
        "faltan": [t for t in esperadas if clave_titulo(t) not in cl],
        "sobran": [t for t, _ in leidas if clave_titulo(t) not in ce],
        "repetidas": [t for t in esperadas if cl.count(clave_titulo(t)) > 1],
        "vacias": [t for t, c in leidas if clave_titulo(t) in ce and not c],
        "desordenada": orden != sorted(orden),
    }


# ---------- Servidor y llamadas ----------

def peticion(ruta: str, cuerpo: dict | None = None, timeout: float = 900) -> dict:
    datos = json.dumps(cuerpo).encode() if cuerpo is not None else None
    req = urllib.request.Request(URL + ruta, data=datos, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.loads(r.read().decode("utf-8"))


def arrancar_servidor(modelo: Path, contexto: int, capas_gpu: str | None) -> subprocess.Popen:
    # Prefiere la versión CUDA si está descargada; si no, la de Vulkan.
    exes = sorted((RAIZ / "bench" / "bin" / "llama-cuda").rglob("llama-server.exe")) or \
        sorted((RAIZ / "bench" / "bin" / "llama").rglob("llama-server.exe"))
    if not exes:
        raise SystemExit("No encuentro llama-server.exe; ejecuta: python -I bench/descargar.py llama-bin-vulkan")
    log = (RAIZ / "bench" / "salidas" / "llm" / "servidor.log").open("w", encoding="utf-8")
    proc = subprocess.Popen(
        [str(exes[0]), "-m", str(modelo), "--host", "127.0.0.1", "--port", str(PUERTO), "-c", str(contexto),
         "-np", "1", "--reasoning-budget", "0", "--jinja"] + (["-ngl", capas_gpu] if capas_gpu else []),
        stdout=log, stderr=subprocess.STDOUT,
    )
    for _ in range(300):
        time.sleep(1)
        if proc.poll() is not None:
            raise SystemExit("llama-server terminó al arrancar; mira bench/salidas/llm/servidor.log")
        try:
            if peticion("/health", timeout=5).get("status") == "ok":
                return proc
        except Exception:  # noqa: BLE001  (todavía cargando)
            pass
    proc.kill()
    raise SystemExit("llama-server no respondió en 5 minutos")


def tokens(texto: str) -> int:
    return len(peticion("/tokenize", {"content": texto})["tokens"])


def chat(sistema: str, usuario: str, max_tokens: int) -> tuple[str, dict]:
    r = peticion("/v1/chat/completions", {
        "messages": [{"role": "system", "content": sistema}, {"role": "user", "content": usuario}],
        "temperature": 0.3, "top_p": 0.9, "seed": 42, "max_tokens": max_tokens,
        "chat_template_kwargs": {"enable_thinking": False},
    })
    return r["choices"][0]["message"]["content"] or "", r.get("timings", {})


def trocear(lineas: list[str], maximo: int, solape: int = 2) -> list[str]:
    """Agrupa líneas en trozos de como mucho `maximo` tokens y repite las `solape` últimas en el siguiente."""
    costes = [tokens(l) + 1 for l in lineas]
    trozos, i = [], 0
    while i < len(lineas):
        j, total = i, 0
        while j < len(lineas) and (total + costes[j] <= maximo or j == i):
            total += costes[j]
            j += 1
        trozos.append("\n".join(lineas[i:j]))
        if j >= len(lineas):
            break
        i = max(j - solape, i + 1)
    return trozos


def fusionar_notas(notas: list[str], plantilla: dict) -> str:
    """Agrupa las notas de todos los trozos por sección de la plantilla, en su orden, quita las líneas
    "No consta" y las repetidas. Así la redacción no recibe datos contradictorios entre trozos.
    Se portará a ActaCore como FusionNotas (Hito 2)."""
    titulos = [s["titulo"] for s in plantilla["secciones"]]
    claves = [clave_titulo(x) for x in titulos]
    grupos: dict[str, list[str]] = {}
    for bloque in notas:
        actual = None
        for linea in bloque.split("\n"):
            r = linea.strip()
            if r.startswith("#"):
                actual = clave_titulo(r.lstrip("#").strip())
                continue
            if not r or actual is None:
                continue
            contenido = plano(r).lstrip("-*•_ ").rstrip(".*_ ")
            if contenido.endswith("no consta") and len(contenido) < 60:
                continue
            lista = grupos.setdefault(actual, [])
            if r not in lista:
                lista.append(r)
    partes = [f"### {t}\n" + "\n".join(grupos[c]) for t, c in zip(titulos, claves) if grupos.get(c)]
    partes += [f"### {c}\n" + "\n".join(v) for c, v in grupos.items() if c not in claves and v]
    return "\n\n".join(partes)


# ---------- Puntuación ----------

def plano(texto: str) -> str:
    t = unicodedata.normalize("NFD", texto.lower())
    t = "".join(c for c in t if unicodedata.category(c) != "Mn")
    return " ".join(t.split())


def puntuar(acta: str, guion: dict, plantilla: dict) -> dict:
    titulos = {s["id"]: s["titulo"] for s in plantilla["secciones"]}
    por_seccion = {clave_titulo(t): c for t, c in secciones(acta)}
    todo = plano(acta)
    hechos = []
    for h in guion["hechos"]:
        def cumple(texto: str) -> bool:
            return all(any(plano(alt) in texto for alt in grupo) for grupo in h["claves"])
        en_seccion = None
        if h["seccion"]:
            en_seccion = cumple(plano(por_seccion.get(clave_titulo(titulos[h["seccion"]]), "")))
        hechos.append({"id": h["id"], "presente": cumple(todo), "en_seccion": en_seccion})
    def fuera_de_lo_permitido(p: dict, patron: str) -> bool:
        """Un patrón prohibido se acepta si solo aparece en la sección permitida y esta lleva la marca."""
        if plano(patron) not in todo:
            return False
        permitido = p.get("permitido")
        if not permitido:
            return True
        seccion = plano(por_seccion.get(clave_titulo(titulos[permitido["seccion"]]), ""))
        resto = todo.replace(seccion, "", 1) if seccion else todo
        marcada = any(plano(m) in seccion for m in permitido["marca"])
        return plano(patron) in resto or not marcada

    prohibidos = [
        {"id": p["id"], "encontrado": [pat for pat in p["patrones"] if fuera_de_lo_permitido(p, pat)]}
        for p in guion["prohibidos"]
    ]
    con_seccion = [h for h in hechos if h["en_seccion"] is not None]
    return {
        "hechos_recuperados": sum(h["presente"] for h in hechos),
        "hechos_total": len(hechos),
        "hechos_en_su_seccion": sum(bool(h["en_seccion"]) for h in con_seccion),
        "hechos_con_seccion": len(con_seccion),
        "prohibidos_encontrados": [p for p in prohibidos if p["encontrado"]],
        "detalle_hechos": hechos,
    }


# ---------- Proceso principal ----------

def entrada_para(guion_id: str, asr: str | None) -> tuple[list[str], str]:
    if asr:
        ruta = RAIZ / "bench" / "salidas" / "asr" / asr / "sinteticos" / f"{guion_id}.marcas.txt"
        if ruta.exists():
            return ruta.read_text(encoding="utf-8").splitlines(), f"whisper:{asr}"
    ruta = RAIZ / "bench" / "datos" / "sinteticos" / f"{guion_id}.marcas.txt"
    return ruta.read_text(encoding="utf-8").splitlines(), "referencia"


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--modelo", type=Path, required=True)
    p.add_argument("--asr", default="ggml-large-v3-turbo-q5_0")
    p.add_argument("--trozo", type=int, default=1000, help="tokens por trozo (la app usará ~2500 con reuniones largas)")
    p.add_argument("--contexto", type=int, default=8192)
    p.add_argument("--sin-fusion", dest="fusion", action="store_false", help="pasa las notas tal cual (proceso v1)")
    p.add_argument("--salida", default=None, help="subcarpeta de bench/salidas/llm (por defecto, el nombre del modelo)")
    p.add_argument("--capas-gpu", default=None, help="-ngl de llama.cpp; por defecto lo ajusta él a la VRAM libre")
    a = p.parse_args()

    textos = json.loads((PLANTILLAS / "prompts.json").read_text(encoding="utf-8"))
    salida = RAIZ / "bench" / "salidas" / "llm" / (a.salida or a.modelo.stem)
    salida.mkdir(parents=True, exist_ok=True)
    proc = arrancar_servidor(a.modelo.resolve(), a.contexto, a.capas_gpu)
    resultados = {"modelo": a.modelo.name, "trozo_tokens": a.trozo, "fusion_notas": a.fusion,
                  "version_prompts": textos["version"], "guiones": {}}
    try:
        for ruta_guion in sorted((RAIZ / "bench" / "guiones").glob("*.json")):
            guion = json.loads(ruta_guion.read_text(encoding="utf-8"))
            plantilla = json.loads((PLANTILLAS / f"{guion['plantilla']}.json").read_text(encoding="utf-8"))
            lineas, origen = entrada_para(guion["id"], a.asr)
            sistema = sustituir(textos["sistema"], {"contexto": plantilla["contexto"], "noConsta": textos["noConsta"]})
            lista = "\n".join(f"- {s['titulo']}: {s['guia']}" for s in plantilla["secciones"])
            esqueleto = "\n\n".join(f"## {s['titulo']}\n({s['guia']})" for s in plantilla["secciones"])
            inicio = time.perf_counter()
            trozos = trocear(lineas, a.trozo)
            notas, tiempos = [], []
            for n, trozo in enumerate(trozos, start=1):
                usuario = sustituir(textos["extraccion"], {
                    "secciones": lista, "parte": str(n), "total": str(len(trozos)), "fragmento": neutralizar(trozo),
                })
                texto, t = chat(sistema, usuario, 700)
                notas.append(texto.strip())
                tiempos.append(t)
            todas = fusionar_notas(notas, plantilla) if a.fusion else "\n\n".join(notas)
            usuario = sustituir(textos["redaccion"], {
                "titulo": plantilla["nombre"], "esqueleto": esqueleto, "notas": neutralizar(todas), "noConsta": textos["noConsta"],
            })
            acta, t = chat(sistema, usuario, 1400)
            tiempos.append(t)
            segundos = time.perf_counter() - inicio
            (salida / f"{guion['id']}.notas.md").write_text(todas + "\n", encoding="utf-8")
            (salida / f"{guion['id']}.md").write_text(acta.strip() + "\n", encoding="utf-8")
            v = validar(acta, plantilla)
            r = {
                "entrada": origen,
                "trozos": len(trozos),
                "segundos": round(segundos, 1),
                "tokens_por_segundo_generacion": round(
                    sum(x.get("predicted_n", 0) for x in tiempos) / max(1e-9, sum(x.get("predicted_ms", 0) for x in tiempos) / 1000), 1),
                "tokens_por_segundo_prompt": round(
                    sum(x.get("prompt_n", 0) for x in tiempos) / max(1e-9, sum(x.get("prompt_ms", 0) for x in tiempos) / 1000), 1),
                "estructura_valida": not v["faltan"] and not v["repetidas"],
                "validacion": v,
                **puntuar(acta, guion, plantilla),
            }
            resultados["guiones"][guion["id"]] = r
            print(f"{a.modelo.stem} {guion['id']}: hechos {r['hechos_recuperados']}/{r['hechos_total']}, "
                  f"en sección {r['hechos_en_su_seccion']}/{r['hechos_con_seccion']}, "
                  f"estructura {'ok' if r['estructura_valida'] else 'MAL'}, prohibidos {len(r['prohibidos_encontrados'])}, "
                  f"{r['segundos']} s")
    finally:
        proc.terminate()
        try:
            proc.wait(timeout=30)
        except subprocess.TimeoutExpired:
            proc.kill()
    (salida / "resultados.json").write_text(json.dumps(resultados, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
