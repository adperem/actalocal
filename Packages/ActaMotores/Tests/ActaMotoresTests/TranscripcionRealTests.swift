import ActaCore
import Foundation
import Synchronization
import Testing
@testable import ActaMotores

// Pruebas de extremo a extremo con un modelo real. Solo corren en CI, donde el paso
// "Transcripción real sin red" descarga openai_whisper-tiny (scripts/descargar_modelo_ci.py) y lanza
// los tests dentro de sandbox-exec con las conexiones IP de salida denegadas.
// En local no corren: sin las variables de entorno quedan desactivadas.

private let entorno = ProcessInfo.processInfo.environment

@Suite("Transcripción real (CI)", .enabled(if: entorno["ACTALOCAL_MODELO_CI"] != nil))
struct TranscripcionRealTests {
    struct Caso: Decodable {
        let audio: String
        let duracion: Double
        let referencia: String
    }

    struct Casos: Decodable {
        let casos: [Caso]
    }

    /// Guarda los valores de progreso que llegan desde cualquier hilo.
    final class Registro: Sendable {
        private let valores = Mutex<[Double]>([])
        func anotar(_ valor: Double) { valores.withLock { $0.append(valor) } }
        var todos: [Double] { valores.withLock { $0 } }
    }

    /// Umbral holgado: tiny es el modelo más pequeño y solo se usa para comprobar la integración, no la
    /// calidad (la calidad de turbo y small se midió en la batería del Hito 0).
    static let werMaximo = 0.5

    @Test("Transcribe español con WhisperKit, sin red y con marcas de tiempo coherentes")
    func transcribeEspanolSinRed() async throws {
        let carpeta = URL(fileURLWithPath: try #require(entorno["ACTALOCAL_MODELO_CI"]))
        let transcriptor = TranscriptorWhisperKit(configuracion: .init(carpetaModelo: carpeta))
        let urlCasos = try #require(Bundle.module.url(forResource: "casos", withExtension: "json", subdirectory: "Fixtures"))
        let casos = try JSONDecoder().decode(Casos.self, from: Data(contentsOf: urlCasos)).casos
        #expect(casos.count == 2)

        for caso in casos {
            let nombre = (caso.audio as NSString).deletingPathExtension
            let audio = try #require(Bundle.module.url(forResource: nombre, withExtension: "wav", subdirectory: "Fixtures"))
            let registro = Registro()

            let transcripcion = try await transcriptor.transcribir(audio: audio) { registro.anotar($0) }

            let wer = CalculadoraWER.calcular(referencia: caso.referencia, hipotesis: transcripcion.texto, quitarTildes: true).wer
            // Texto público de FLEURS: se puede mostrar en el registro de CI.
            print("[\(caso.audio)] WER \(String(format: "%.3f", wer)) | \(transcripcion.texto)")

            #expect(transcripcion.idioma == "es")
            #expect(transcripcion.motor == "whisperkit-1.1.1/openai_whisper-tiny")
            #expect(!transcripcion.segmentos.isEmpty)
            #expect(wer < Self.werMaximo, "WER \(wer) en \(caso.audio)")
            for segmento in transcripcion.segmentos {
                #expect(segmento.inicio >= 0)
                #expect(segmento.fin >= segmento.inicio)
                #expect(segmento.fin <= caso.duracion + 1)
                #expect(!segmento.texto.contains("<|"))
            }
            #expect(registro.todos.last == 1)
            #expect(registro.todos.allSatisfy { (0...1).contains($0) })
        }
    }

    @Test("Rechaza la carpeta real si le quitan el tokenizador")
    func rechazaModeloRealSinTokenizador() async throws {
        let original = URL(fileURLWithPath: try #require(entorno["ACTALOCAL_MODELO_CI"]))
        let copia = FileManager.default.temporaryDirectory.appending(path: "sin-tokenizador-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: original, to: copia)
        defer { try? FileManager.default.removeItem(at: copia) }
        try FileManager.default.removeItem(at: copia.appending(path: "tokenizer.json"))

        let audio = try #require(Bundle.module.url(forResource: "fleurs-es-1", withExtension: "wav", subdirectory: "Fixtures"))
        let transcriptor = TranscriptorWhisperKit(configuracion: .init(carpetaModelo: copia))
        await #expect(throws: ErrorTranscripcion.modeloIncompleto(faltan: ["tokenizer.json"])) {
            _ = try await transcriptor.transcribir(audio: audio) { _ in }
        }
    }
}

/// Control negativo: demuestra que la sandbox de CI bloquea de verdad la red. Si este test fallara, la prueba
/// anterior no demostraría nada sobre las descargas.
@Suite("Red bloqueada (CI)", .enabled(if: entorno["ACTALOCAL_SIN_RED"] == "1"))
struct RedBloqueadaTests {
    @Test("Una petición a internet falla dentro de la sandbox")
    func peticionAInternetFalla() async throws {
        let configuracion = URLSessionConfiguration.ephemeral
        configuracion.timeoutIntervalForRequest = 15
        configuracion.waitsForConnectivity = false
        let sesion = URLSession(configuration: configuracion)
        let url = try #require(URL(string: "https://huggingface.co"))
        await #expect(throws: (any Error).self) {
            _ = try await sesion.data(from: url)
        }
    }
}
