import Foundation

/// Un tramo de texto con su posición en el audio, en segundos desde el inicio.
public struct SegmentoTranscrito: Sendable, Equatable, Codable {
    public var inicio: TimeInterval
    public var fin: TimeInterval
    public var texto: String

    public init(inicio: TimeInterval, fin: TimeInterval, texto: String) {
        self.inicio = inicio
        self.fin = fin
        self.texto = texto
    }
}

/// Resultado de transcribir una grabación completa.
public struct Transcripcion: Sendable, Equatable, Codable {
    /// Código ISO 639-1 del idioma transcrito (por ahora siempre "es").
    public var idioma: String
    public var segmentos: [SegmentoTranscrito]
    /// Identificador del motor y del modelo, para saber con qué se hizo cada transcripción.
    public var motor: String

    public init(idioma: String, segmentos: [SegmentoTranscrito], motor: String) {
        self.idioma = idioma
        self.segmentos = segmentos
        self.motor = motor
    }

    /// Texto completo, un segmento por línea.
    public var texto: String {
        segmentos.map(\.texto).joined(separator: "\n")
    }
}

/// Motor de transcripción local. Lo implementan los adaptadores de `ActaMotores` (WhisperKit y SpeechAnalyzer)
/// y los dobles de los tests. Ningún adaptador puede usar la red.
public protocol Transcriptor: Sendable {
    /// Transcribe el archivo de audio indicado. `progreso` recibe valores entre 0 y 1 y puede llamarse desde
    /// cualquier hilo. La cancelación de la tarea detiene la transcripción y lanza `ErrorTranscripcion.cancelada`.
    func transcribir(audio: URL, progreso: @escaping @Sendable (Double) -> Void) async throws -> Transcripcion
}

public enum ErrorTranscripcion: Error, Equatable, Sendable {
    /// Faltan archivos en la carpeta del modelo. Nunca se intenta descargarlos.
    case modeloIncompleto(faltan: [String])
    /// El archivo de audio no existe o no se puede leer.
    case audioNoDisponible
    case cancelada
    /// Fallo interno del motor. Solo lleva un código, nunca texto transcrito.
    case motor(codigo: String)
}

/// Comprueba que la carpeta de un modelo tiene todo lo necesario antes de cargarlo.
///
/// Es la primera defensa de privacidad del motor: WhisperKit descarga el tokenizador de Hugging Face si no lo
/// encuentra en local, aunque la descarga de modelos esté desactivada. Por eso no se carga ningún modelo sin
/// pasar antes por aquí. La segunda defensa es el manifiesto SHA-256 de Background Assets (ADR-0014).
public enum ComprobadorCarpetaModelo {
    /// Archivos que necesita WhisperKit 1.1.1 en la carpeta del modelo. Los dos del tokenizador no vienen en
    /// `argmaxinc/whisperkit-coreml`: el paquete de Background Assets tiene que incluirlos.
    public static let archivosWhisperKit = [
        "AudioEncoder.mlmodelc",
        "MelSpectrogram.mlmodelc",
        "TextDecoder.mlmodelc",
        "config.json",
        "tokenizer.json",
        "tokenizer_config.json",
    ]

    /// Devuelve los archivos requeridos que no están en `presentes`, en el orden de `requeridos`.
    public static func faltan(requeridos: [String], presentes: Set<String>) -> [String] {
        requeridos.filter { !presentes.contains($0) }
    }

    /// Lanza `modeloIncompleto` si a la carpeta le falta algún archivo requerido.
    public static func comprobar(carpeta: URL, requeridos: [String] = archivosWhisperKit) throws {
        let presentes = (try? FileManager.default.contentsOfDirectory(atPath: carpeta.path)) ?? []
        let ausentes = faltan(requeridos: requeridos, presentes: Set(presentes))
        if !ausentes.isEmpty {
            throw ErrorTranscripcion.modeloIncompleto(faltan: ausentes)
        }
    }
}

/// Limpieza determinista de los segmentos que devuelve un motor.
public enum LimpiezaTranscripcion {
    /// Repeticiones seguidas de un mismo segmento que se conservan. Whisper a veces repite una frase en
    /// bucle (en la batería del Hito 0, large-v3 inventó 243 palabras así); a partir de aquí se descartan.
    public static let repeticionesPermitidas = 2

    /// Ordena por inicio, quita etiquetas especiales de Whisper (`<|...|>`), recorta espacios, descarta los
    /// segmentos vacíos y corta las repeticiones seguidas por encima de `repeticionesPermitidas`.
    public static func limpiar(_ segmentos: [SegmentoTranscrito]) -> [SegmentoTranscrito] {
        var resultado: [SegmentoTranscrito] = []
        var repeticiones = 0
        for segmento in segmentos.sorted(by: { $0.inicio < $1.inicio }) {
            let texto = quitarEtiquetas(segmento.texto).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !texto.isEmpty else { continue }
            if let anterior = resultado.last, clave(anterior.texto) == clave(texto) {
                repeticiones += 1
                if repeticiones >= repeticionesPermitidas { continue }
            } else {
                repeticiones = 0
            }
            resultado.append(SegmentoTranscrito(inicio: segmento.inicio, fin: segmento.fin, texto: texto))
        }
        return resultado
    }

    static func quitarEtiquetas(_ texto: String) -> String {
        texto.replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression)
    }

    /// Forma de comparar dos segmentos: sin mayúsculas, tildes ni puntuación.
    static func clave(_ texto: String) -> String {
        let plegado = texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es"))
        let escalares = plegado.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }
        return String(String.UnicodeScalarView(escalares))
    }
}
