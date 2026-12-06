import ActaCore
import Testing
import UIKit
@testable import ActaLocal

@Suite("App")
@MainActor
struct ActaLocalTests {
    @Test func rechazaTecladosDeTerceros() {
        #expect(DelegadoApp.permiteExtension(.keyboard) == false)
    }

    @Test func laAppVeElCatalogoDePlantillas() throws {
        let catalogo = try CatalogoPlantillas.incluido()
        #expect(catalogo.plantillas.count == 4)
    }

    @Test func noHayExcepcionesDeATS() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSAppTransportSecurity") == nil)
    }

    @Test func noSeExponenDocumentosEnArchivos() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool == false)
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace") as? Bool == false)
    }
}
