import ActaCore
import CoreML
import Foundation
import Testing
import WhisperKit
@testable import ActaMotores

/// Sin modelo real: estos tests comprueban que el adaptador rechaza lo que no debe cargar antes de crear
/// `WhisperKit`, que es donde podría intentar descargar algo.
@Suite("Transcriptor WhisperKit")
struct TranscriptorWhisperKitTests {
    private func carpetaTemporal() throws -> URL {
        let carpeta = FileManager.default.temporaryDirectory.appending(path: "actamotores-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        return carpeta
    }

    /// Carpeta con los nombres requeridos pero sin contenido real: pasa la comprobación de archivos.
    private func carpetaModeloFalsa() throws -> URL {
        let carpeta = try carpetaTemporal()
        for nombre in ComprobadorCarpetaModelo.archivosWhisperKit {
            let url = carpeta.appending(path: nombre)
            if nombre.hasSuffix(".mlmodelc") {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            } else {
                try Data("{}".utf8).write(to: url)
            }
        }
        return carpeta
    }

    @Test func rechazaUnModeloSinTokenizadorSinIntentarDescargarlo() async throws {
        let carpeta = try carpetaModeloFalsa()
        defer { try? FileManager.default.removeItem(at: carpeta) }
        try FileManager.default.removeItem(at: carpeta.appending(path: "tokenizer.json"))
        try FileManager.default.removeItem(at: carpeta.appending(path: "tokenizer_config.json"))
        let audio = carpeta.appending(path: "audio.wav")
        try Data().write(to: audio)

        let transcriptor = TranscriptorWhisperKit(configuracion: .init(carpetaModelo: carpeta))
        await #expect(throws: ErrorTranscripcion.modeloIncompleto(faltan: ["tokenizer.json", "tokenizer_config.json"])) {
            _ = try await transcriptor.transcribir(audio: audio) { _ in }
        }
    }

    @Test func rechazaUnAudioQueNoExiste() async throws {
        let carpeta = try carpetaModeloFalsa()
        defer { try? FileManager.default.removeItem(at: carpeta) }

        let transcriptor = TranscriptorWhisperKit(configuracion: .init(carpetaModelo: carpeta))
        await #expect(throws: ErrorTranscripcion.audioNoDisponible) {
            _ = try await transcriptor.transcribir(audio: carpeta.appending(path: "no-existe.m4a")) { _ in }
        }
    }

    @Test func respetaLaCancelacionAntesDeCargarElModelo() async throws {
        let carpeta = try carpetaModeloFalsa()
        defer { try? FileManager.default.removeItem(at: carpeta) }
        let audio = carpeta.appending(path: "audio.wav")
        try Data().write(to: audio)
        let transcriptor = TranscriptorWhisperKit(configuracion: .init(carpetaModelo: carpeta))

        let tarea = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await transcriptor.transcribir(audio: audio) { _ in }
        }
        await #expect(throws: ErrorTranscripcion.cancelada) {
            _ = try await tarea.value
        }
    }

    @Test func configuracionSinDescargasNiGPU() throws {
        let carpeta = URL(fileURLWithPath: "/tmp/openai_whisper-large-v3-v20240930_626MB")
        let config = TranscriptorWhisperKit.configuracionWhisperKit(carpeta: carpeta)
        #expect(config.download == false)
        #expect(config.useBackgroundDownloadSession == false)
        #expect(config.modelFolder == carpeta.path)
        #expect(config.tokenizerFolder == carpeta)
        #expect(config.verbose == false)
        // En el simulador WhisperKit fuerza .cpuOnly; lo que importa es que ningún modelo use la GPU.
        let opciones = try #require(config.computeOptions)
        for unidades in [opciones.melCompute, opciones.audioEncoderCompute, opciones.textDecoderCompute] {
            #expect(unidades == .cpuAndNeuralEngine || unidades == .cpuOnly)
        }
    }

    @Test func decodificaEnEspanolSinDetectarIdioma() {
        let opciones = TranscriptorWhisperKit.opcionesDecodificacion(idioma: "es")
        #expect(opciones.language == "es")
        #expect(opciones.detectLanguage == false)
        #expect(opciones.task == .transcribe)
        #expect(opciones.skipSpecialTokens)
        #expect(opciones.chunkingStrategy == .vad)
    }

    @Test func losErroresNoLlevanTexto() {
        struct ErrorConMensaje: Error { let mensaje = "texto confidencial" }
        #expect(TranscriptorWhisperKit.traducir(ErrorConMensaje()) == .motor(codigo: "ErrorConMensaje"))
        #expect(TranscriptorWhisperKit.traducir(CancellationError()) == .cancelada)
    }

    @Test func identificaElMotorYElModelo() {
        let config = TranscriptorWhisperKit.Configuracion(
            carpetaModelo: URL(fileURLWithPath: "/tmp/openai_whisper-small_216MB")
        )
        #expect(config.nombreModelo == "openai_whisper-small_216MB")
        #expect(config.idioma == "es")
    }
}
