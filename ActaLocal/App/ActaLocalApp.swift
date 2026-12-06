import SwiftUI

@main
struct ActaLocalApp: App {
    @UIApplicationDelegateAdaptor(DelegadoApp.self) private var delegado

    var body: some Scene {
        WindowGroup {
            RaizView()
        }
    }
}

/// Delegado de UIKit para las protecciones que SwiftUI no ofrece.
@MainActor
final class DelegadoApp: NSObject, UIApplicationDelegate {
    /// Rechaza los teclados de terceros: podrían registrar lo que se escribe en las actas
    /// (docs/threat-model.md, amenaza D4).
    func application(
        _ application: UIApplication,
        shouldAllowExtensionPointIdentifier extensionPointIdentifier: UIApplication.ExtensionPointIdentifier
    ) -> Bool {
        Self.permiteExtension(extensionPointIdentifier)
    }

    static func permiteExtension(_ identificador: UIApplication.ExtensionPointIdentifier) -> Bool {
        identificador != .keyboard
    }
}
