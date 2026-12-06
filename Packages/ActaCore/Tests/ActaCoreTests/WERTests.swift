import Foundation
import Testing
@testable import ActaCore

struct CasoWER: Decodable, Sendable {
    let nombre: String
    let referencia: String
    let hipotesis: String
    let quitarTildes: Bool
    let sustituciones: Int
    let borrados: Int
    let inserciones: Int
    let palabrasReferencia: Int
}

@Suite("WER")
struct WERTests {
    // Los mismos casos los comprueba `python bench/wer.py --autotest`.
    @Test("Casos compartidos con bench/wer.py")
    func casosCompartidos() throws {
        let url = try #require(Bundle.module.url(forResource: "wer-casos", withExtension: "json", subdirectory: "Fixtures"))
        let casos = try JSONDecoder().decode([CasoWER].self, from: Data(contentsOf: url))
        #expect(casos.count >= 10)
        for caso in casos {
            let resultado = CalculadoraWER.calcular(
                referencia: caso.referencia,
                hipotesis: caso.hipotesis,
                quitarTildes: caso.quitarTildes
            )
            #expect(resultado.sustituciones == caso.sustituciones, "\(caso.nombre): sustituciones")
            #expect(resultado.borrados == caso.borrados, "\(caso.nombre): borrados")
            #expect(resultado.inserciones == caso.inserciones, "\(caso.nombre): inserciones")
            #expect(resultado.palabrasReferencia == caso.palabrasReferencia, "\(caso.nombre): palabras")
        }
    }

    @Test func werConReferenciaVacia() {
        #expect(CalculadoraWER.calcular(referencia: "", hipotesis: "").wer == 0)
        #expect(CalculadoraWER.calcular(referencia: "", hipotesis: "algo").wer == 1)
    }

    @Test func agregadoSumaErroresNoPromedia() {
        let a = CalculadoraWER.calcular(referencia: "uno dos", hipotesis: "uno tres") // 1 de 2
        let b = CalculadoraWER.calcular(referencia: "a b c d e f g h", hipotesis: "a b c d e f g h") // 0 de 8
        let total = ResultadoWER.agregado([a, b])
        #expect(total.errores == 1)
        #expect(total.palabrasReferencia == 10)
        #expect(abs(total.wer - 0.1) < 1e-9)
    }

    @Test func normalizadorConservaEnieYTildesPorDefecto() {
        #expect(NormalizadorTexto.palabras("Año: ¡Sí, señor!") == ["año", "sí", "señor"])
        #expect(NormalizadorTexto.palabras("Año: ¡Sí, señor!", quitarTildes: true) == ["ano", "si", "senor"])
    }
}
