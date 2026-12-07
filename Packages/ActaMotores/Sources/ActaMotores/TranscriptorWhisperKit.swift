import ActaCore
import CoreML
import Foundation
import WhisperKit

/// Transcriptor local con WhisperKit (paquete argmax-oss-swift 1.1.1). ADR-0011.
///
/// Reglas de privacidad que aplica:
/// - El modelo solo se carga desde una carpeta local completa (`ComprobadorCarpetaModelo`). Con
///   `download: false`, WhisperKit no descarga el modelo, pero sí el tokenizador si no lo encuentra en la
///   carpeta: por eso la comprobación va antes de crear `WhisperKit`.
/// - El registro de Argmax marca sus mensajes como públicos en el log del sistema (incluido texto transcrito
///   en modo detallado), así que se apaga del todo antes de cargar nada.
/// - CPU y Neural Engine en todos los modelos, nunca la GPU: así se comporta igual en primer y segundo plano
///   (en iPhone no hay GPU en segundo plano).
///
/// Cada llamada carga el modelo, transcribe y lo descarga. La instancia de `WhisperKit` no es `Sendable` y no
/// sale de la función, y así la memoria queda libre para el LLM de las actas.
public struct TranscriptorWhisperKit: Transcriptor {
    public struct Configuracion: Sendable, Equatable {
        /// Carpeta local con los `.mlmodelc`, `config.json` y los dos archivos del tokenizador.
        public var carpetaModelo: URL
        /// Código ISO 639-1. La app solo transcribe en español.
        public var idioma: String

        public init(carpetaModelo: URL, idioma: String = "es") {
            self.carpetaModelo = carpetaModelo
            self.idioma = idioma
        }

        /// Nombre del modelo tal como lo publica Argmax (nombre de la carpeta).
        public var nombreModelo: String { carpetaModelo.lastPathComponent }
    }

    public let configuracion: Configuracion

    public init(configuracion: Configuracion) {
        self.configuracion = configuracion
    }

    public static let versionMotor = "whisperkit-1.1.1"

    public func transcribir(audio: URL, progreso: @escaping @Sendable (Double) -> Void) async throws -> Transcripcion {
        try ComprobadorCarpetaModelo.comprobar(carpeta: configuracion.carpetaModelo)
        guard FileManager.default.isReadableFile(atPath: audio.path) else {
            throw ErrorTranscripcion.audioNoDisponible
        }
        guard !Task.isCancelled else { throw ErrorTranscripcion.cancelada }

        Logging.shared.logLevel = .none

        let kit: WhisperKit
        do {
            kit = try await WhisperKit(Self.configuracionWhisperKit(carpeta: configuracion.carpetaModelo))
        } catch {
            throw Self.traducir(error)
        }

        let caja = CajaProgreso(kit.progress)
        let resultados: [TranscriptionResult]
        do {
            resultados = try await kit.transcribe(
                audioPath: audio.path,
                audioInputOptions: AudioInputOptions(audioLoadingMode: .incremental),
                decodeOptions: Self.opcionesDecodificacion(idioma: configuracion.idioma),
                callback: { _ in
                    progreso(caja.fraccion)
                    // Devolver false detiene la decodificación; nil la deja seguir.
                    return Task.isCancelled ? false : nil
                }
            )
        } catch {
            await kit.unloadModels()
            throw Self.traducir(error)
        }
        await kit.unloadModels()

        guard !Task.isCancelled else { throw ErrorTranscripcion.cancelada }
        progreso(1)

        let segmentos = resultados.flatMap(\.segments).map {
            SegmentoTranscrito(inicio: TimeInterval($0.start), fin: TimeInterval($0.end), texto: $0.text)
        }
        return Transcripcion(
            idioma: configuracion.idioma,
            segmentos: LimpiezaTranscripcion.limpiar(segmentos),
            motor: "\(Self.versionMotor)/\(configuracion.nombreModelo)"
        )
    }

    // MARK: - Configuración de WhisperKit

    static func configuracionWhisperKit(carpeta: URL) -> WhisperKitConfig {
        WhisperKitConfig(
            modelFolder: carpeta.path,
            tokenizerFolder: carpeta,
            computeOptions: ModelComputeOptions(
                melCompute: .cpuAndNeuralEngine,
                audioEncoderCompute: .cpuAndNeuralEngine,
                textDecoderCompute: .cpuAndNeuralEngine
            ),
            verbose: false,
            logLevel: .none,
            prewarm: true, // menos memoria pico al especializar los modelos para el chip
            load: true,
            download: false,
            useBackgroundDownloadSession: false
        )
    }

    static func opcionesDecodificacion(idioma: String) -> DecodingOptions {
        DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: idioma,
            temperature: 0,
            usePrefillPrompt: true,
            detectLanguage: false,
            skipSpecialTokens: true,
            withoutTimestamps: false,
            wordTimestamps: false,
            chunkingStrategy: .vad
        )
    }

    /// Convierte cualquier error en uno de `ErrorTranscripcion`. Solo conserva el tipo, nunca el mensaje:
    /// los mensajes de las librerías pueden llevar rutas o fragmentos de texto.
    static func traducir(_ error: any Error) -> ErrorTranscripcion {
        switch error {
        case let error as ErrorTranscripcion: error
        case is CancellationError: .cancelada
        default: .motor(codigo: String(describing: type(of: error)))
        }
    }
}

/// Envoltorio para leer el avance de `WhisperKit.progress` desde el callback, que es `@Sendable`.
/// `@unchecked Sendable` justificado: `Progress` (NSProgress) es seguro entre hilos según la documentación
/// de Apple, la caja no lo modifica y solo lee `fractionCompleted`.
final class CajaProgreso: @unchecked Sendable {
    private let progress: Progress

    init(_ progress: Progress) {
        self.progress = progress
    }

    var fraccion: Double {
        min(max(progress.fractionCompleted, 0), 1)
    }
}
