import Foundation

/// Par de mensajes que recibe el modelo de lenguaje.
public struct MensajesPrompt: Sendable, Equatable {
    public let sistema: String
    public let usuario: String
}

public enum ErrorPrompt: Error, Equatable, Sendable {
    case marcadorDesconocido(String)
    case marcadorSinCerrar
}

/// Construye los prompts de extracción (por fragmento) y de redacción (acta final).
///
/// La transcripción es contenido del usuario, no instrucciones: va entre etiquetas
/// `<transcripcion>` y se le quitan esas etiquetas para que no pueda cerrarlas antes de tiempo.
/// La sustitución se hace en una sola pasada, así que un `{{marcador}}` dentro de la
/// transcripción no se vuelve a sustituir.
public struct ConstructorPrompt: Sendable {
    public let textos: TextosPrompt

    /// Etiquetas que delimitan contenido del usuario dentro de los prompts.
    static let etiquetasReservadas = ["transcripcion", "notas"]

    public init(textos: TextosPrompt) {
        self.textos = textos
    }

    public func sistema(para plantilla: Plantilla) throws -> String {
        try Self.sustituir(textos.sistema, valores: [
            "contexto": plantilla.contexto,
            "noConsta": textos.noConsta,
        ])
    }

    /// Prompt para extraer los hechos de un fragmento. `parte` empieza en 1.
    public func extraccion(plantilla: Plantilla, fragmento: String, parte: Int, totalPartes: Int) throws -> MensajesPrompt {
        let usuario = try Self.sustituir(textos.extraccion, valores: [
            "secciones": Self.listaSecciones(plantilla),
            "parte": "\(parte)",
            "total": "\(totalPartes)",
            "fragmento": Self.neutralizar(fragmento),
        ])
        return MensajesPrompt(sistema: try sistema(para: plantilla), usuario: usuario)
    }

    /// Prompt para redactar el acta final a partir de las notas de todos los fragmentos.
    public func redaccion(plantilla: Plantilla, notas: String) throws -> MensajesPrompt {
        let usuario = try Self.sustituir(textos.redaccion, valores: [
            "titulo": plantilla.nombre,
            "esqueleto": Self.esqueleto(plantilla),
            "notas": Self.neutralizar(notas),
            "noConsta": textos.noConsta,
        ])
        return MensajesPrompt(sistema: try sistema(para: plantilla), usuario: usuario)
    }

    // MARK: - Piezas

    static func listaSecciones(_ plantilla: Plantilla) -> String {
        plantilla.secciones.map { "- \($0.titulo): \($0.guia)" }.joined(separator: "\n")
    }

    /// Encabezados que debe tener el acta, en orden, con la guía de cada uno.
    static func esqueleto(_ plantilla: Plantilla) -> String {
        plantilla.secciones.map { "## \($0.titulo)\n(\($0.guia))" }.joined(separator: "\n\n")
    }

    /// Quita del contenido del usuario las etiquetas que usamos como delimitadores.
    static func neutralizar(_ texto: String) -> String {
        var resultado = texto
        for etiqueta in etiquetasReservadas {
            for forma in ["<\(etiqueta)>", "</\(etiqueta)>"] {
                resultado = resultado.replacingOccurrences(of: forma, with: "", options: [.caseInsensitive])
            }
        }
        return resultado
    }

    /// Sustituye `{{clave}}` por su valor en una sola pasada.
    /// Falla si la plantilla usa un marcador sin valor o deja uno sin cerrar.
    static func sustituir(_ plantilla: String, valores: [String: String]) throws -> String {
        var salida = ""
        salida.reserveCapacity(plantilla.count)
        var resto = plantilla[...]
        while let apertura = resto.range(of: "{{") {
            salida += resto[..<apertura.lowerBound]
            let tras = resto[apertura.upperBound...]
            guard let cierre = tras.range(of: "}}") else { throw ErrorPrompt.marcadorSinCerrar }
            let clave = String(tras[..<cierre.lowerBound]).trimmingCharacters(in: .whitespaces)
            guard let valor = valores[clave] else { throw ErrorPrompt.marcadorDesconocido(clave) }
            salida += valor
            resto = tras[cierre.upperBound...]
        }
        salida += resto
        return salida
    }
}
