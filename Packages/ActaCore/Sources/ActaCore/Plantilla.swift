import Foundation

/// Profesión a la que va dirigida una plantilla de acta.
public enum Profesion: String, Codable, Sendable, CaseIterable {
    case legal
    case psicologia
    case periodismo
    case auditoria
}

/// Una sección del acta: se convierte en un encabezado `## titulo` en el Markdown generado.
public struct SeccionPlantilla: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let titulo: String
    /// Qué debe contener la sección. Va al prompt tal cual.
    public let guia: String

    public init(id: String, titulo: String, guia: String) {
        self.id = id
        self.titulo = titulo
        self.guia = guia
    }
}

/// Plantilla de acta por profesión. Se carga desde `Resources/plantillas/<id>.json`.
public struct Plantilla: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    /// Se incrementa cada vez que cambian las secciones o la guía, para saber con qué versión se generó un acta.
    public let version: Int
    public let profesion: Profesion
    public let nombre: String
    public let descripcion: String
    /// Qué tipo de documento es y para quién. Se inserta en el prompt de sistema.
    public let contexto: String
    public let secciones: [SeccionPlantilla]

    public init(
        id: String,
        version: Int,
        profesion: Profesion,
        nombre: String,
        descripcion: String,
        contexto: String,
        secciones: [SeccionPlantilla]
    ) {
        self.id = id
        self.version = version
        self.profesion = profesion
        self.nombre = nombre
        self.descripcion = descripcion
        self.contexto = contexto
        self.secciones = secciones
    }
}

/// Textos comunes de los prompts (`Resources/plantillas/prompts.json`).
/// Usan marcadores `{{nombre}}` que sustituye `ConstructorPrompt`.
public struct TextosPrompt: Codable, Sendable, Hashable {
    public let version: Int
    public let sistema: String
    public let extraccion: String
    public let redaccion: String
    /// Texto obligatorio para las secciones sin información.
    public let noConsta: String

    public init(version: Int, sistema: String, extraccion: String, redaccion: String, noConsta: String) {
        self.version = version
        self.sistema = sistema
        self.extraccion = extraccion
        self.redaccion = redaccion
        self.noConsta = noConsta
    }
}
