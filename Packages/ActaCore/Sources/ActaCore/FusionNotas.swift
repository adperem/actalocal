import Foundation

/// Junta las notas extraídas de cada trozo de la transcripción antes de la redacción final.
///
/// En la batería del PC, pasar las notas tal cual hacía que el modelo perdiera datos del primer
/// trozo: cada trozo traía líneas "No consta" o "no se tomaron acuerdos" que contradecían a los demás.
/// Esta fusión es determinista: agrupa por sección en el orden de la plantilla, quita las líneas
/// "No consta" y las repetidas. Debe comportarse igual que `fusionar_notas` en `bench/evaluar_llm.py`.
public enum FusionNotas {
    public static func fusionar(_ notas: [String], plantilla: Plantilla) -> String {
        let titulos = plantilla.secciones.map(\.titulo)
        let claves = titulos.map(ValidadorActa.clave)
        var orden: [String] = []
        var grupos: [String: [String]] = [:]

        for bloque in notas {
            var actual: String?
            for linea in bloque.split(separator: "\n", omittingEmptySubsequences: false) {
                let recortada = linea.trimmingCharacters(in: .whitespaces)
                if recortada.hasPrefix("#") {
                    let titulo = String(recortada.drop { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                    actual = ValidadorActa.clave(titulo)
                    continue
                }
                guard let clave = actual, !recortada.isEmpty, !esNoConsta(recortada) else { continue }
                if grupos[clave] == nil {
                    grupos[clave] = []
                    orden.append(clave)
                }
                if !(grupos[clave]?.contains(recortada) ?? false) {
                    grupos[clave]?.append(recortada)
                }
            }
        }

        var partes: [String] = []
        for (titulo, clave) in zip(titulos, claves) {
            if let lineas = grupos[clave], !lineas.isEmpty {
                partes.append("### \(titulo)\n" + lineas.joined(separator: "\n"))
            }
        }
        for clave in orden where !claves.contains(clave) {
            if let lineas = grupos[clave], !lineas.isEmpty {
                partes.append("### \(clave)\n" + lineas.joined(separator: "\n"))
            }
        }
        return partes.joined(separator: "\n\n")
    }

    /// Una línea corta que solo dice que no hay dato ("- Duración: No consta.", "**No consta.**").
    static func esNoConsta(_ linea: String) -> Bool {
        var plano = NormalizadorTexto.sinTildes(linea.lowercased())
        plano = plano.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while let primero = plano.first, "-*•_ ".contains(primero) { plano.removeFirst() }
        while let ultimo = plano.last, ".*_ ".contains(ultimo) { plano.removeLast() }
        return plano.hasSuffix("no consta") && plano.count < 60
    }
}
