import Testing
@testable import ActaCore

@Suite struct FusionNotasTests {
    private func plantilla() -> Plantilla {
        Plantilla(
            id: "prueba", version: 1, profesion: .legal, nombre: "Prueba", descripcion: "", contexto: "",
            secciones: [
                SeccionPlantilla(id: "asistentes", titulo: "Asistentes", guia: ""),
                SeccionPlantilla(id: "acuerdos", titulo: "Acuerdos", guia: ""),
                SeccionPlantilla(id: "plazos", titulo: "Plazos", guia: ""),
            ]
        )
    }

    @Test func agrupaPorSeccionEnOrdenDeLaPlantilla() {
        let notas = [
            "### Acuerdos\n- Impugnar el despido.\n\n### Asistentes\n- Marta (cliente).",
            "### Asistentes\n- Álvaro (pasante).\n### Acuerdos\n- Consultar cualquier oferta.",
        ]
        let resultado = FusionNotas.fusionar(notas, plantilla: plantilla())
        #expect(resultado == """
        ### Asistentes
        - Marta (cliente).
        - Álvaro (pasante).

        ### Acuerdos
        - Impugnar el despido.
        - Consultar cualquier oferta.
        """)
    }

    @Test func quitaNoConstaYRepetidas() {
        let notas = [
            "### Plazos\n- Fecha límite: No consta.\n- Papeleta antes del jueves 27.",
            "### Plazos\nNo consta\n- Papeleta antes del jueves 27.\n### Acuerdos\n**No consta.**",
        ]
        let resultado = FusionNotas.fusionar(notas, plantilla: plantilla())
        #expect(resultado == "### Plazos\n- Papeleta antes del jueves 27.")
    }

    @Test func noQuitaLineasLargasQueTerminanEnNoConsta() {
        let larga = "- La cliente dice que el importe exacto de la oferta de la empresa no consta"
        let resultado = FusionNotas.fusionar(["### Acuerdos\n\(larga)"], plantilla: plantilla())
        #expect(resultado.contains(larga))
    }

    @Test func toleraTitulosConNegritaYDosPuntos() {
        let resultado = FusionNotas.fusionar(["## **Acuerdos:**\n- Uno."], plantilla: plantilla())
        #expect(resultado == "### Acuerdos\n- Uno.")
    }

    @Test func conservaSeccionesDesconocidasAlFinal() {
        let notas = ["### Observaciones\n- Algo más.\n### Asistentes\n- Marta."]
        let resultado = FusionNotas.fusionar(notas, plantilla: plantilla())
        #expect(resultado == "### Asistentes\n- Marta.\n\n### observaciones\n- Algo más.")
    }

    @Test func ignoraTextoAntesDelPrimerTitulo() {
        let resultado = FusionNotas.fusionar(["Aquí están las notas:\n### Acuerdos\n- Uno."], plantilla: plantilla())
        #expect(resultado == "### Acuerdos\n- Uno.")
    }

    @Test func sinNotasDevuelveVacio() {
        #expect(FusionNotas.fusionar([], plantilla: plantilla()).isEmpty)
        #expect(FusionNotas.fusionar(["### Acuerdos\nNo consta."], plantilla: plantilla()).isEmpty)
    }
}
