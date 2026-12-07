# Modelo de amenazas de ActaLocal

Versión 1 (2026-12-06, Hito 0). Revisar al cambiar el almacenamiento, la exportación, los permisos o las dependencias.

## Alcance y supuestos
- App iOS 26 o superior en un iPhone sin jailbreak, con código de desbloqueo activado. Sin código, Data Protection no protege nada: la app lo comprueba (`LAContext.canEvaluatePolicy(.deviceOwnerAuthentication)`) y avisa.
- No hay servidor propio, ni cuentas, ni sincronización. La superficie de red es la descarga de modelos que hace el sistema.
- Confiamos en iOS (Secure Enclave, Data Protection, sandbox) y en la distribución de Apple (App Store y Background Assets).

## Activos
| Activo | Sensibilidad | Dónde vive |
|---|---|---|
| Audio de las grabaciones | Máxima: voz, datos de salud, secreto profesional | Archivos cifrados por grabación en `Application Support` |
| Transcripciones y actas | Máxima | SQLite (GRDB) con índice FTS5 |
| Claves por grabación | Máxima | Keychain, `ThisDeviceOnly` |
| Modelos (Whisper y LLM) | Integridad: un modelo manipulado puede falsear actas | Contenedor de Background Assets |
| Derecho de compra | Bajo | StoreKit (lo gestiona el sistema) |

## Actores
1. Ladrón o persona que encuentra el iPhone bloqueado.
2. Persona con acceso al iPhone desbloqueado un momento (compañero, familiar, cliente).
3. Quien obtiene una copia de seguridad (ordenador o iCloud sin Protección de datos avanzada).
4. Otra app o una extensión del sistema (teclado, Writing Tools, portapapeles).
5. Dependencia comprometida o con código de red o de analítica (cadena de suministro).
6. Quien manipula un paquete de modelo en tránsito o en disco.
7. El propio desarrollador o un futuro cambio que introduzca telemetría sin querer.

## Amenazas, mitigaciones y riesgo residual
Agrupadas según STRIDE.

### Divulgación de información
| # | Amenaza | Mitigación | Riesgo residual |
|---|---|---|---|
| D1 | iPhone robado y bloqueado: lectura de los archivos | Base de datos con `NSFileProtectionComplete`; audios cifrados con AES-GCM y una clave por grabación en el Keychain | Nulo mientras no se rompa el código. Los datos del diario `completeUnlessOpen` son legibles solo mientras el archivo está abierto (grabando o transcribiendo) |
| D2 | iPhone desbloqueado en manos de otra persona | Bloqueo con Face ID o código al abrir la app y al volver de segundo plano tras N segundos (ajustable, 0 por defecto); velo en la captura de la multitarea | Si se roba con la app abierta y desbloqueada, se ve lo que hay en pantalla hasta que se bloquee |
| D3 | Copia de seguridad (Finder o iCloud) | `isExcludedFromBackup` activado por defecto en los contenedores de datos; claves `ThisDeviceOnly`, que no viajan en copias ni se restauran en otro iPhone | Si el usuario activa la copia, los datos van a ella. Con iCloud sin Protección de datos avanzada, Apple guarda las claves de la copia. Se explica al activar la opción |
| D4 | Teclado de terceros que registra lo que se escribe en los editores | `application(_:shouldAllowExtensionPointIdentifier:)` rechaza `.keyboard` | El dictado del sistema y el teclado de Apple quedan fuera de nuestro control |
| D5 | Writing Tools o Apple Intelligence mandan texto a Private Cloud Compute | `.writingToolsBehavior(.disabled)` en todos los editores; la app no usa Foundation Models con PCC | Funciones del sistema que el usuario invoque fuera de la app |
| D6 | Portapapeles | Copiar solo bajo acción explícita, con `localOnly` y caducidad de 2 minutos | Lo que el usuario pegue en otra app |
| D7 | Exportación (PDF, Markdown, texto) por la hoja de compartir | Archivos temporales con protección `complete` que se borran al cerrar la hoja; aviso de que el archivo sale de la protección de la app | Una vez compartido, el destino está fuera de nuestro control. Se dice claramente |
| D8 | Indexación del sistema (Spotlight, Siri, Handoff, widgets, notificaciones con contenido) | La app no dona actividades ni indexa contenido; las notificaciones no llevan texto de las actas | Ninguno conocido |
| D9 | Logs y diagnósticos con contenido | Solo `Logger` con `privacy: .private`; el script de CI prohíbe `print`, `NSLog` y `.public`; sin crash reporters de terceros | Los informes de fallos de Apple (si el usuario comparte análisis con desarrolladores) traen trazas de pila, no contenido. Hay que verificarlo antes de publicar |
| D10 | Capturas o grabación de pantalla | El sistema avisa de la grabación (`UIScreen.isCaptured`) y la app muestra un velo mientras dura | No se pueden impedir las capturas en iOS |
| D11 | Restos tras borrar | Audio: borrado criptográfico (se destruye la clave). Texto: `PRAGMA secure_delete=ON`, `optimize` de FTS5 y `VACUUM`. "Borrar todo": se destruyen todas las claves y se eliminan el contenedor y la base | La memoria flash puede conservar bloques antiguos del texto, que siguen cifrados con la clave del archivo hasta que el sistema los reutiliza. No prometemos un borrado físico |

### Manipulación
| # | Amenaza | Mitigación | Riesgo residual |
|---|---|---|---|
| T1 | Paquete de modelo manipulado o corrupto | Paquetes alojados y firmados por Apple; manifiesto con el SHA-256 de cada archivo, integrado en el binario de la app y comprobado antes de cargar; si falla, se borra y se vuelve a descargar | Compromiso de la infraestructura de Apple |
| T2 | Actas que no reflejan la reunión (alucinación del LLM) | Instrucción "si no consta, escribe «No consta»"; citas con marca de tiempo enlazada a la transcripción; el acta es editable y se marca como borrador generado por IA hasta que el usuario la revisa | El modelo puede equivocarse. El usuario es el responsable del contenido final y la app lo dice |
| T4 | WhisperKit descarga el tokenizador de Hugging Face si no lo encuentra en la carpeta del modelo, aunque se cargue con `download: false`. Comprobado en el código de la 1.1.1: `ModelUtilities.loadTokenizer` recurre a `AutoTokenizerWrapper.from(pretrained:)` si falta `tokenizer.json` o `tokenizer_config.json`, o si no se pueden leer. Esa petición no lleva contenido, pero revela que se usa la app | `TranscriptorWhisperKit` no crea `WhisperKit` sin pasar antes por `ComprobadorCarpetaModelo`, que exige los `.mlmodelc`, `config.json` y los dos archivos del tokenizador (con tests). El paquete de Background Assets debe incluir el tokenizador, y su manifiesto SHA-256 detecta archivos corruptos (T1). El registro de Argmax, que escribe con `privacy: .public`, se apaga (`logLevel .none`). En CI, una transcripción real con `openai_whisper-tiny` corre dentro de `sandbox-exec` con la red IP denegada, y un test de control demuestra el bloqueo: si WhisperKit intentara descargar algo, fallaría | Un archivo del tokenizador que pase el manifiesto pero no se pueda leer. El código de descarga sigue en el binario: lo vigila la referencia de red de `verificar_dependencias.py` |
| T3 | Dependencia que añade red o analítica en una actualización | Versiones exactas (`exactVersion` en `project.yml`); lista blanca `docs/dependencias-permitidas.json` con versión y revisión; `scripts/verificar_dependencias.py` compara las API de red de cada dependencia con una referencia guardada y falla si cambian | Código malicioso que no use API de red reconocibles. Se mitiga revisando cada actualización |

### Suplantación, repudio, denegación de servicio y elevación
| # | Amenaza | Mitigación | Riesgo residual |
|---|---|---|---|
| S1 | Saltarse el bloqueo de la app | `LAContext` con `deviceOwnerAuthentication` y estado de bloqueo en memoria; la base se abre después de autenticar | Quien conozca el código del dispositivo entra. Es el mismo modelo que el del sistema |
| R1 | Discutir qué se dijo | Se guarda la transcripción original junto al acta editada, con fecha de creación y de modificación | La app no es un registro con valor probatorio y no lo promete |
| N1 | Agotar memoria o calor durante la transcripción o el LLM | Tramos por RAM, `os_proc_available_memory()` antes de cargar, pausa desde el estado térmico `serious` y parada en `critical`, puntos de control para retomar | Trabajo más lento en iPhones antiguos o calientes |
| E1 | Exploits en el parser de audio importado | Se decodifica con AVFoundation del sistema y se rechazan los tipos que no son audio (`UTType.audio`) | Vulnerabilidades del propio iOS |

## Privacidad de cara a la App Store
- Etiqueta: "Datos no recopilados".
- `PrivacyInfo.xcprivacy`: `NSPrivacyTracking` falso, sin dominios de seguimiento, sin tipos de datos recopilados y solo las razones de API exigidas (UserDefaults, marcas de tiempo de archivos, espacio en disco).
- La pantalla "Cómo protegemos tus datos" solo afirma lo que el usuario puede comprobar: modo avión, Informe de privacidad de apps de iOS, etiqueta de la tienda y lista de componentes con sus licencias.

## Pendiente de verificar
- Si los informes de fallos de Apple (opción del usuario) pueden incluir algo más que trazas.
- Que el Informe de privacidad de apps atribuye las descargas de Background Assets a la extensión o al sistema, y qué dominios muestra.
- El comportamiento de `completeUnlessOpen` con el diario de SQLite (WAL) si se usa SQLite para el diario. La opción prevista es un archivo de solo anexar.
