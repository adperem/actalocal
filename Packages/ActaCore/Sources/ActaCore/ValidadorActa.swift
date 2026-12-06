import Foundation

/// Una sección leída del Markdown generado.
public struct SeccionActa: Sendable, Equatable {
    public let titulo: String
    public let contenido: String
}

/// Resultado de comprobar un acta generada contra su plantilla.
public struct InformeValidacion: Sendable, Equatable {
    /// Títulos de la plantilla que no aparecen en el acta.
    public let faltan: [String]
    /// Encabezados `##` del acta que la plantilla no tiene.
    public let sobran: [String]
    /// Títulos de la plantilla que aparecen más de una vez.
    public let repetidas: [String]
    /// Títulos presentes pero sin contenido.
    public let vacias: [String]
    /// Las secciones presentes no siguen el orden de la plantilla.
    public let desordenada: Bool

    /// Un acta es válida si tiene todas las secciones una sola vez. El orden, los encabezados
    /// de más y las secciones vacías se avisan pero se pueden corregir sin regenerar.
    public var esValida: Bool { faltan.isEmpty && repetidas.isEmpty }
}

/// Comprueba que el Markdown generado por el modelo tiene los encabezados de la plantilla.
public enum ValidadorActa {
    /// Lee los encabezados de nivel 2 (`## Título`) y su contenido. Ignora lo que va dentro de bloques de código.
    public static func secciones(de markdown: String) -> [SeccionActa] {
        var resultado: [SeccionActa] = []
        var tituloActual: String?
        var lineas: [Substring] = []
        var enBloqueCodigo = false

        func cerrar() {
            if let titulo = tituloActual {
                let contenido = lineas.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                resultado.append(SeccionActa(titulo: titulo, contenido: contenido))
            }
            lineas.removeAll()
        }

        for linea in markdown.split(separator: "\n", omittingEmptySubsequences: false) {
            let recortada = linea.trimmingCharacters(in: .whitespaces)
            if recortada.hasPrefix("```") {
                enBloqueCodigo.toggle()
            }
            if !enBloqueCodigo, recortada.hasPrefix("## ") {
                cerrar()
                tituloActual = String(recortada.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            } else if tituloActual != nil {
                lineas.append(linea)
            }
        }
        cerrar()
        return resultado
    }

    public static func validar(_ markdown: String, contra plantilla: Plantilla) -> InformeValidacion {
        let leidas = secciones(de: markdown)
        let esperadas = plantilla.secciones.map(\.titulo)
        let clavesEsperadas = esperadas.map(clave)
        let clavesLeidas = leidas.map { clave($0.titulo) }

        let faltan = esperadas.filter { !clavesLeidas.contains(clave($0)) }
        let sobran = leidas.map(\.titulo).filter { !clavesEsperadas.contains(clave($0)) }
        let repetidas = esperadas.filter { titulo in clavesLeidas.filter { $0 == clave(titulo) }.count > 1 }
        let vacias = leidas
            .filter { clavesEsperadas.contains(clave($0.titulo)) && $0.contenido.isEmpty }
            .map(\.titulo)

        let ordenLeido = clavesLeidas.compactMap { clavesEsperadas.firstIndex(of: $0) }
        let desordenada = ordenLeido != ordenLeido.sorted()

        return InformeValidacion(
            faltan: faltan,
            sobran: sobran,
            repetidas: repetidas,
            vacias: vacias,
            desordenada: desordenada
        )
    }

    /// Reconstruye el acta en el orden de la plantilla: conserva el contenido de cada sección
    /// (la primera aparición si está repetida), pone `noConsta` en las que faltan o están vacías
    /// y descarta los encabezados que la plantilla no tiene.
    public static func normalizar(_ markdown: String, segun plantilla: Plantilla, noConsta: String) -> String {
        let leidas = secciones(de: markdown)
        var porClave: [String: String] = [:]
        for seccion in leidas where porClave[clave(seccion.titulo)] == nil {
            porClave[clave(seccion.titulo)] = seccion.contenido
        }
        return plantilla.secciones.map { seccion in
            let contenido = porClave[clave(seccion.titulo)].flatMap { $0.isEmpty ? nil : $0 } ?? noConsta
            return "## \(seccion.titulo)\n\n\(contenido)"
        }.joined(separator: "\n\n") + "\n"
    }

    /// Forma comparable de un título: sin negritas, sin dos puntos finales, en minúsculas.
    static func clave(_ titulo: String) -> String {
        var t = titulo.trimmingCharacters(in: .whitespaces)
        while t.hasPrefix("*") || t.hasPrefix("_") { t.removeFirst() }
        while t.hasSuffix("*") || t.hasSuffix("_") { t.removeLast() }
        t = t.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix(":") { t.removeLast() }
        return t.trimmingCharacters(in: .whitespaces).lowercased()
    }
}
