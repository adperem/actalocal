import Foundation

/// Normalización de texto para medir la tasa de error por palabra (WER) en español.
///
/// Tiene que dar lo mismo que `normalizar` en `bench/wer.py`: los dos se prueban con
/// `Tests/ActaCoreTests/Fixtures/wer-casos.json`.
/// Reglas: NFC, minúsculas, todo lo que no sea letra o número pasa a espacio, espacios colapsados.
/// Las tildes y la eñe se conservan salvo que se pida lo contrario.
public enum NormalizadorTexto {
    public static func palabras(_ texto: String, quitarTildes: Bool = false) -> [String] {
        var base = texto.precomposedStringWithCanonicalMapping.lowercased()
        if quitarTildes {
            base = sinTildes(base)
        }
        var limpio = String.UnicodeScalarView()
        for escalar in base.unicodeScalars {
            limpio.append(esLetraONumero(escalar) ? escalar : " ")
        }
        return String(limpio).split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Quita tildes y diéresis (y la virgulilla de la eñe): descompone en NFD y elimina las marcas.
    public static func sinTildes(_ texto: String) -> String {
        String(String.UnicodeScalarView(
            texto.decomposedStringWithCanonicalMapping.unicodeScalars.filter {
                $0.properties.generalCategory != .nonspacingMark
            }
        ))
    }

    static func esLetraONumero(_ escalar: Unicode.Scalar) -> Bool {
        switch escalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return false
        }
    }
}

/// Resultado de alinear una hipótesis con su referencia.
public struct ResultadoWER: Sendable, Equatable {
    public let sustituciones: Int
    public let borrados: Int
    public let inserciones: Int
    public let palabrasReferencia: Int

    public var errores: Int { sustituciones + borrados + inserciones }

    /// Errores entre palabras de la referencia. Con referencia vacía, 0 si la hipótesis también lo está y 1 si no.
    public var wer: Double {
        guard palabrasReferencia > 0 else { return errores == 0 ? 0 : 1 }
        return Double(errores) / Double(palabrasReferencia)
    }

    /// Suma varios resultados para dar el WER de un conjunto (no la media de los WER).
    public static func agregado(_ resultados: [ResultadoWER]) -> ResultadoWER {
        ResultadoWER(
            sustituciones: resultados.reduce(0) { $0 + $1.sustituciones },
            borrados: resultados.reduce(0) { $0 + $1.borrados },
            inserciones: resultados.reduce(0) { $0 + $1.inserciones },
            palabrasReferencia: resultados.reduce(0) { $0 + $1.palabrasReferencia }
        )
    }
}

public enum CalculadoraWER {
    public static func calcular(referencia: String, hipotesis: String, quitarTildes: Bool = false) -> ResultadoWER {
        alinear(
            NormalizadorTexto.palabras(referencia, quitarTildes: quitarTildes),
            NormalizadorTexto.palabras(hipotesis, quitarTildes: quitarTildes)
        )
    }

    /// Distancia de edición por palabras (Levenshtein) con recuento de cada tipo de error.
    /// En caso de empate prefiere sustitución, luego borrado, luego inserción (igual que `bench/wer.py`).
    public static func alinear(_ ref: [String], _ hip: [String]) -> ResultadoWER {
        struct Celda { var coste = 0, s = 0, b = 0, i = 0 }
        let n = ref.count, m = hip.count
        var anterior = (0...m).map { j in Celda(coste: j, s: 0, b: 0, i: j) }
        for fila in 1...max(n, 1) where n > 0 {
            var actual = [Celda(coste: fila, s: 0, b: fila, i: 0)]
            actual.reserveCapacity(m + 1)
            for j in stride(from: 1, through: m, by: 1) {
                if ref[fila - 1] == hip[j - 1] {
                    actual.append(anterior[j - 1])
                    continue
                }
                var sust = anterior[j - 1]; sust.coste += 1; sust.s += 1
                var borr = anterior[j]; borr.coste += 1; borr.b += 1
                var ins = actual[j - 1]; ins.coste += 1; ins.i += 1
                var mejor = sust
                if borr.coste < mejor.coste { mejor = borr }
                if ins.coste < mejor.coste { mejor = ins }
                actual.append(mejor)
            }
            anterior = actual
        }
        let final = anterior[m]
        return ResultadoWER(sustituciones: final.s, borrados: final.b, inserciones: final.i, palabrasReferencia: n)
    }
}
