"""Comprueba que el código de la app no tiene red, telemetría ni logs con contenido.

Falla (código 1) si encuentra en el código de producción:
- API de red o de servicios que sacan datos del dispositivo (URLSession, Network, WebKit, CloudKit...).
- URL literales http(s) que no estén en scripts/urls-permitidas.txt.
- print, debugPrint, NSLog, dump u os_log con privacy .public.
- Excepciones de ATS, permiso de seguimiento o UIFileSharingEnabled en Info.plist.
- Un PrivacyInfo.xcprivacy que declare seguimiento o datos recopilados.

Uso: python -I scripts/verificar_codigo.py   (desde la raíz del repositorio; solo biblioteca estándar)
"""

from __future__ import annotations

import plistlib
import re
import sys
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent

# Código que se compila dentro de la app. Los tests quedan fuera: el test de red los necesita.
CARPETAS_PRODUCCION = ["ActaLocal", "ActaLocalAssetDownloader", "Packages/ActaCore/Sources", "Packages/ActaMotores/Sources"]

PATRONES_RED = {
    "URLSession o URLRequest": r"\bURLSession\b|\bURLRequest\b|\bURLSessionWebSocketTask\b",
    "framework Network": r"^\s*import\s+Network\b|\bNWConnection\b|\bNWListener\b|\bNWBrowser\b|\bNWPathMonitor\b",
    "WebKit o Safari": r"^\s*import\s+(WebKit|SafariServices)\b|\bWKWebView\b|\bSFSafariViewController\b",
    "CFNetwork o sockets": r"\bCFNetwork\b|\bCFStreamCreatePairWithSocket|\bCFSocket\b|\bgetaddrinfo\b|\bsocket\(",
    "CloudKit o iCloud": r"^\s*import\s+CloudKit\b|\bCKContainer\b|\bNSUbiquitousKeyValueStore\b|\bubiquityIdentityToken\b",
    "Multipeer": r"^\s*import\s+MultipeerConnectivity\b",
    "Spotlight o Handoff": r"^\s*import\s+CoreSpotlight\b|\bNSUserActivity\b|\bCSSearchableItem\b",
    "notificaciones remotas": r"\bregisterForRemoteNotifications\b",
    "seguimiento publicitario": r"^\s*import\s+(AppTrackingTransparency|AdSupport|AdServices)\b|\bASIdentifierManager\b",
}

PATRONES_LOG = {
    "print": r"(?<![\w.])print\(",
    "debugPrint": r"\bdebugPrint\(",
    "dump": r"(?<![\w.])dump\(",
    "NSLog": r"\bNSLog\(",
    "privacy .public": r"privacy:\s*\.public\b",
}

PATRON_URL = re.compile(r"https?://[^\s\"')<>]+")


def archivos_swift() -> list[Path]:
    archivos: list[Path] = []
    for carpeta in CARPETAS_PRODUCCION:
        base = RAIZ / carpeta
        if base.is_dir():
            archivos.extend(sorted(base.rglob("*.swift")))
    return archivos


def urls_permitidas() -> set[str]:
    ruta = RAIZ / "scripts" / "urls-permitidas.txt"
    if not ruta.exists():
        return set()
    return {
        linea.strip()
        for linea in ruta.read_text(encoding="utf-8").splitlines()
        if linea.strip() and not linea.lstrip().startswith("#")
    }


def revisar_swift(fallos: list[str]) -> int:
    archivos = archivos_swift()
    permitidas = urls_permitidas()
    red = {nombre: re.compile(p, re.MULTILINE) for nombre, p in PATRONES_RED.items()}
    log = {nombre: re.compile(p) for nombre, p in PATRONES_LOG.items()}
    for archivo in archivos:
        relativo = archivo.relative_to(RAIZ).as_posix()
        for n, linea in enumerate(archivo.read_text(encoding="utf-8").splitlines(), start=1):
            for nombre, patron in red.items():
                if patron.search(linea):
                    fallos.append(f"{relativo}:{n}: API de red prohibida ({nombre})")
            for nombre, patron in log.items():
                if patron.search(linea):
                    fallos.append(f"{relativo}:{n}: log prohibido ({nombre})")
            for url in PATRON_URL.findall(linea):
                if url not in permitidas:
                    fallos.append(f"{relativo}:{n}: URL literal no permitida: {url}")
    return len(archivos)


def revisar_info_plist(fallos: list[str]) -> None:
    ruta = RAIZ / "ActaLocal" / "Resources" / "Info.plist"
    if not ruta.exists():
        fallos.append("falta ActaLocal/Resources/Info.plist")
        return
    datos = plistlib.loads(ruta.read_bytes())
    for clave in ("NSAppTransportSecurity", "NSUserTrackingUsageDescription", "NSLocalNetworkUsageDescription", "NSBonjourServices"):
        if clave in datos:
            fallos.append(f"Info.plist: clave prohibida {clave}")
    if datos.get("UIFileSharingEnabled", False):
        fallos.append("Info.plist: UIFileSharingEnabled expone los documentos en Archivos")
    if datos.get("LSSupportsOpeningDocumentsInPlace", False):
        fallos.append("Info.plist: LSSupportsOpeningDocumentsInPlace expone los documentos en Archivos")
    modos = set(datos.get("UIBackgroundModes", []))
    prohibidos = modos & {"remote-notification", "fetch", "location", "bluetooth-central", "bluetooth-peripheral"}
    if prohibidos:
        fallos.append(f"Info.plist: modos de fondo no justificados: {sorted(prohibidos)}")


def revisar_privacy_manifest(fallos: list[str]) -> None:
    ruta = RAIZ / "ActaLocal" / "Resources" / "PrivacyInfo.xcprivacy"
    if not ruta.exists():
        fallos.append("falta ActaLocal/Resources/PrivacyInfo.xcprivacy")
        return
    datos = plistlib.loads(ruta.read_bytes())
    if datos.get("NSPrivacyTracking") is not False:
        fallos.append("PrivacyInfo: NSPrivacyTracking debe ser false")
    if datos.get("NSPrivacyTrackingDomains"):
        fallos.append("PrivacyInfo: no puede haber dominios de seguimiento")
    if datos.get("NSPrivacyCollectedDataTypes"):
        fallos.append("PrivacyInfo: la app no recopila datos; NSPrivacyCollectedDataTypes debe estar vacío")


def main() -> int:
    fallos: list[str] = []
    revisados = revisar_swift(fallos)
    revisar_info_plist(fallos)
    revisar_privacy_manifest(fallos)
    if fallos:
        print("verificar_codigo: FALLA")
        for f in fallos:
            print(f"  {f}")
        return 1
    print(f"verificar_codigo: correcto ({revisados} archivos Swift de producción revisados)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
