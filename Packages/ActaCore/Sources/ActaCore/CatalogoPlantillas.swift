import Foundation

public enum ErrorCatalogo: Error, Equatable, Sendable {
    case recursoNoEncontrado(String)
    case plantillaInvalida(id: String, motivo: String)
}

/// Plantillas y textos de prompt incluidos en el paquete.
public struct CatalogoPlantillas: Sendable {
    /// Identificadores de las plantillas del MVP, en el orden en que se muestran.
    public static let identificadores = [
        "legal-reunion-cliente",
        "psicologia-nota-sesion",
        "periodismo-entrevista",
        "auditoria-reunion",
    ]

    public let plantillas: [Plantilla]
    public let textos: TextosPrompt

    public init(plantillas: [Plantilla], textos: TextosPrompt) {
        self.plantillas = plantillas
        self.textos = textos
    }

    /// Carga el catálogo desde los recursos del paquete y comprueba cada plantilla.
    public static func incluido() throws -> CatalogoPlantillas {
        let decodificador = JSONDecoder()
        let textos = try decodificador.decode(TextosPrompt.self, from: datosRecurso("prompts"))
        let plantillas = try identificadores.map { id in
            let plantilla = try decodificador.decode(Plantilla.self, from: datosRecurso(id))
            try validar(plantilla, idEsperado: id)
            return plantilla
        }
        return CatalogoPlantillas(plantillas: plantillas, textos: textos)
    }

    public func plantilla(id: String) -> Plantilla? {
        plantillas.first { $0.id == id }
    }

    /// Reglas que debe cumplir toda plantilla para que el validador de actas funcione.
    public static func validar(_ plantilla: Plantilla, idEsperado: String) throws {
        func fallo(_ motivo: String) -> ErrorCatalogo {
            .plantillaInvalida(id: idEsperado, motivo: motivo)
        }
        guard plantilla.id == idEsperado else { throw fallo("el id no coincide con el archivo") }
        guard plantilla.version >= 1 else { throw fallo("versión menor que 1") }
        guard !plantilla.secciones.isEmpty else { throw fallo("sin secciones") }

        var ids = Set<String>()
        var titulos = Set<String>()
        for seccion in plantilla.secciones {
            let titulo = seccion.titulo.trimmingCharacters(in: .whitespaces)
            guard !titulo.isEmpty, !seccion.guia.isEmpty else { throw fallo("sección \(seccion.id) incompleta") }
            guard !titulo.contains("\n"), !titulo.hasPrefix("#") else { throw fallo("título de \(seccion.id) no válido") }
            guard ids.insert(seccion.id).inserted else { throw fallo("id de sección repetido: \(seccion.id)") }
            guard titulos.insert(titulo.lowercased()).inserted else { throw fallo("título repetido: \(titulo)") }
        }
    }

    private static func datosRecurso(_ nombre: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: nombre, withExtension: "json", subdirectory: "plantillas") else {
            throw ErrorCatalogo.recursoNoEncontrado(nombre)
        }
        return try Data(contentsOf: url)
    }
}
