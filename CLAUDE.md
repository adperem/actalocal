# ActaLocal

App iOS de transcripción de audio y generación de actas 100 % locales, en español, para profesionales con confidencialidad estricta (abogados, psicólogos, periodistas, auditores). Nombre provisional.

El contexto del proyecto (estado, sesiones, ADR) vive en el vault personal de notas, en `proyectos/actalocal/`. Este archivo recoge lo que hace falta para trabajar en el código.

## Requisitos duros (no negociables)
- Ningún audio ni texto sale del dispositivo. Sin telemetría, sin analytics, sin crash reporters de terceros, sin cuentas de usuario.
- La única conexión de red es la descarga de los modelos, y la hace el sistema (Background Assets alojadas por Apple). **La app no contiene código de red**: nada de `URLSession`, `Network`, `WKWebView` ni URLs literales, salvo los enlaces legales que abre Safari (lista blanca en `scripts/urls-permitidas.txt`).
- Sin proveedores de IA externos ni APIs. Solo modelos que corren en el iPhone: WhisperKit o SpeechAnalyzer para transcribir y un LLM abierto con MLX Swift para las actas.
- Sin SDK de terceros que envíe datos. Compras con StoreKit 2 directamente.
- Logs: solo `Logger` (os) y cualquier valor dinámico con `privacy: .private`. Prohibidos `print`, `NSLog`, `debugPrint`, `dump` y `privacy: .public`.
- Toda dependencia nueva se propone antes y se añade a `docs/dependencias-permitidas.json` con versión y revisión exactas. CI falla si aparece una que no está.

## Decisiones de arquitectura
Los ADR completos están en el vault (`proyectos/actalocal/decisiones/`, desde la adr-0010). Resumen:
- **Privacidad automatizada**: `scripts/verificar_codigo.py` (sin API de red, sin URL literales, sin logs de contenido, Info.plist y Privacy Manifest correctos) y `scripts/verificar_dependencias.py` (lista blanca, lista negra y referencia de API de red en las dependencias). Los dos corren en CI y bloquean.
- **Plataforma**: iOS 26 como mínimo, Swift 6 (modo de lenguaje 6, concurrencia estricta), SwiftUI. Solo iPhone en el MVP.
- **Tramos por RAM** (`ProcessInfo.physicalMemory`): 8 GB o más, LLM de ~4B; 6 GB, LLM de ~2B; menos de 6 GB, solo transcripción y aviso antes de la prueba gratuita.
- **Transcripción**: WhisperKit (paquete `argmax-oss-swift`) como motor principal y SpeechAnalyzer de Apple como alternativa, los dos detrás del protocolo `Transcriptor`. El modelo de cada tramo sale de la batería en español (`docs/benchmarks/`). En segundo plano solo CPU y Neural Engine; en iPhone no hay GPU en segundo plano.
- **LLM**: MLX Swift LM detrás del protocolo `GeneradorTexto`. El modelo se elige en un único punto (`SelectorModelos`). La generación corre solo en primer plano y se pausa al salir.
- **Actas**: troceo de la transcripción en bloques de unos 2.500 tokens con solape, extracción de hechos por bloque y redacción final con la plantilla. Salida en Markdown con encabezados fijos que comprueba `ValidadorActa`. Las plantillas y los textos de los prompts están en `Packages/ActaCore/Sources/ActaCore/Resources/plantillas/*.json`, que comparten la app y los scripts de `bench/`.
- **Almacenamiento**: SQLite con GRDB y FTS5 (`unicode61 remove_diacritics 2`). Sin SwiftData.
- **Protección**:
  - Audios cifrados con AES-GCM y una clave por grabación en el Keychain (`ThisDeviceOnly`); borrar la clave es el borrado seguro.
  - Base de datos con `NSFileProtectionComplete`. Lo que se escribe con el teléfono bloqueado (la grabación y la transcripción en segundo plano) va a un diario con `completeUnlessOpen` que se vuelca al desbloquear.
  - Exclusión de la copia de seguridad activada por defecto.
  - Face ID con alternativa del código del dispositivo, velo en multitarea, teclados de terceros bloqueados y Writing Tools desactivado en los editores.
- **Modelos**: paquetes de Background Assets alojados por Apple, con manifiesto SHA-256 que se comprueba antes de cargar.
- **Compras**: StoreKit 2. `anual` (suscripción con 7 días gratis de oferta introductoria) y `vitalicio` (no consumible). Identificadores y precios de referencia en `ConfiguracionCompras.swift`.
- **Proyecto Xcode generado con XcodeGen** desde `project.yml`. El `.xcodeproj` no se versiona. No hay Mac: todo se compila y se prueba en GitHub Actions.

## Estructura
```
project.yml                 definición del proyecto (XcodeGen)
ActaLocal/                  app: App/, Features/<área>/, Resources/
Packages/ActaCore/          lógica pura y testeable: plantillas, prompts, validador, WER, exportación, almacenamiento
Packages/ActaMotores/       (Hito 1) adaptadores de WhisperKit, SpeechAnalyzer y MLX
ActaLocalTests/             tests de la app
bench/                      batería de pruebas en el PC (whisper.cpp, llama.cpp); datos y modelos sin versionar
scripts/                    comprobaciones de CI
docs/                       modelo de amenazas, licencias, benchmarks, App Store
```

## Comandos
No se puede compilar en este PC (Windows). Lo que sí corre aquí (Python 3.10 o superior, solo biblioteca estándar, siempre con `-I`):
- Comprobaciones de privacidad: `python -I scripts/verificar_codigo.py` y `python -I scripts/verificar_dependencias.py`.
- WER: `python -I bench/wer.py --autotest`. El resto de la batería, en `bench/README.md`.

En CI (`.github/workflows/ci.yml`): un trabajo en Ubuntu con las comprobaciones de privacidad y otro en la imagen `xcode-27` con:
- XcodeGen 2.49.0 descargado con su SHA-256 comprobado y `xcodegen generate`.
- `swift test --package-path Packages/ActaCore` y `swift test --package-path Packages/ActaMotores`.
- Transcripción real sin red: `scripts/descargar_modelo_ci.py` baja `openai_whisper-tiny` (SHA-256 en `scripts/modelo-ci.json`) y los tests de `TranscripcionRealTests` corren dentro de `sandbox-exec` con la red IP denegada, con un test de control que demuestra el bloqueo. En local quedan desactivados.
- Resolución de paquetes y `verificar_dependencias.py --checkouts`, que compara las API de red de cada dependencia con `docs/red-dependencias-referencia.json`.
- `xcodebuild test`, con el simulador que elige `scripts/elegir_simulador.py`.

Las dependencias remotas se declaran con versión exacta: en `project.yml` (`exactVersion`) o en el `Package.swift` del paquete local que las usa (`exact:`). Los `Package.resolved` no se versionan (el de la app vive dentro del `.xcodeproj` generado). La lista blanca vigila la versión y la revisión de cada paquete, también de las transitivas, y `docs/red-dependencias-referencia.json` vigila sus archivos con API de red.

## Convenciones
- Código, nombres de dominio y comentarios en español (`Grabacion`, `Transcripcion`, `Acta`, `Plantilla`). Los identificadores sin tildes ni eñes.
- Sin flechas en comentarios ni en documentos (ni ASCII ni Unicode).
- Textos de la interfaz en `Localizable.xcstrings` (español como idioma de desarrollo). Nada de cadenas sueltas sin localizar.
- Accesibilidad: estilos de texto del sistema (nunca tamaños fijos), `accessibilityLabel` y `accessibilityValue` en los controles propios, y respetar Reducir movimiento.
- La lógica sin UIKit ni SwiftUI va en `ActaCore` con tests. Las vistas solo componen.
- Tipos `Sendable` por defecto. Nada de `@unchecked Sendable` sin comentario que lo justifique.
- Commits pequeños en español, en la rama `master`. Los push los hace Adrian.
- Antes de dar algo por terminado, pasa las dos comprobaciones de `scripts/`. Si se toca Swift, no está terminado hasta que CI esté en verde: aquí no se puede compilar.
- Identificador de bundle provisional `com.adperem.actalocal`. Se decide antes del Hito 4.

## Documentos
- `docs/threat-model.md`: modelo de amenazas. Actualízalo al tocar almacenamiento, exportación, permisos o dependencias.
- `docs/licencias.md`: licencias, versiones y fecha de comprobación de cada dependencia y modelo.
- `docs/dependencias-permitidas.json`: lista blanca de paquetes de SwiftPM.
