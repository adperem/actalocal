import Foundation
import Testing
@testable import ActaCore

@Suite("Transcripción")
struct TranscripcionTests {
    private func seg(_ inicio: Double, _ texto: String) -> SegmentoTranscrito {
        SegmentoTranscrito(inicio: inicio, fin: inicio + 1, texto: texto)
    }

    @Test func textoUneLosSegmentosPorLineas() {
        let t = Transcripcion(idioma: "es", segmentos: [seg(0, "Hola."), seg(1, "Adiós.")], motor: "prueba")
        #expect(t.texto == "Hola.\nAdiós.")
    }

    @Test func limpiezaOrdenaQuitaEtiquetasYVacios() {
        let entrada = [
            seg(2, " segundo "),
            seg(0, "<|startoftranscript|><|es|> primero"),
            seg(1, "<|nocaptions|>"),
            seg(3, "   "),
        ]
        let salida = LimpiezaTranscripcion.limpiar(entrada)
        #expect(salida.map(\.texto) == ["primero", "segundo"])
        #expect(salida.map(\.inicio) == [0, 2])
    }

    @Test func limpiezaCortaRepeticionesEnBucle() {
        let entrada = [
            seg(0, "Gracias por ver el vídeo."),
            seg(1, "gracias por ver el video"),
            seg(2, "Gracias por ver el vídeo."),
            seg(3, "Gracias por ver el vídeo!"),
            seg(4, "Siguiente punto."),
            seg(5, "Siguiente punto."),
        ]
        let salida = LimpiezaTranscripcion.limpiar(entrada)
        #expect(salida.map(\.inicio) == [0, 1, 4, 5])
    }

    @Test func comprobadorListaLosArchivosQueFaltan() {
        let presentes: Set = ["AudioEncoder.mlmodelc", "TextDecoder.mlmodelc", "config.json", "tokenizer.json"]
        let faltan = ComprobadorCarpetaModelo.faltan(
            requeridos: ComprobadorCarpetaModelo.archivosWhisperKit,
            presentes: presentes
        )
        #expect(faltan == ["MelSpectrogram.mlmodelc", "tokenizer_config.json"])
    }

    @Test func comprobadorExigeElTokenizador() {
        // Sin los dos archivos del tokenizador, WhisperKit lo descargaría de internet.
        #expect(ComprobadorCarpetaModelo.archivosWhisperKit.contains("tokenizer.json"))
        #expect(ComprobadorCarpetaModelo.archivosWhisperKit.contains("tokenizer_config.json"))
    }

    @Test func comprobadorFallaConCarpetaIncompletaEnDisco() throws {
        let carpeta = FileManager.default.temporaryDirectory.appending(path: "modelo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: carpeta) }
        try Data("{}".utf8).write(to: carpeta.appending(path: "config.json"))

        #expect(throws: ErrorTranscripcion.modeloIncompleto(faltan: [
            "AudioEncoder.mlmodelc", "MelSpectrogram.mlmodelc", "TextDecoder.mlmodelc",
            "tokenizer.json", "tokenizer_config.json",
        ])) {
            try ComprobadorCarpetaModelo.comprobar(carpeta: carpeta)
        }
    }

    @Test func comprobadorFallaSiLaCarpetaNoExiste() {
        let carpeta = FileManager.default.temporaryDirectory.appending(path: "no-existe-\(UUID().uuidString)")
        #expect(throws: ErrorTranscripcion.modeloIncompleto(faltan: ComprobadorCarpetaModelo.archivosWhisperKit)) {
            try ComprobadorCarpetaModelo.comprobar(carpeta: carpeta)
        }
    }
}
