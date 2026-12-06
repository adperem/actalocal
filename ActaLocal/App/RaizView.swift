import SwiftUI

/// Pestañas principales. En el Hito 0 solo hay marcadores; cada hito rellena su pestaña.
struct RaizView: View {
    var body: some View {
        TabView {
            Tab("Biblioteca", systemImage: "books.vertical") {
                NavigationStack {
                    PendienteView(
                        titulo: "Biblioteca",
                        mensaje: "Aquí aparecerán tus grabaciones, transcripciones y actas."
                    )
                }
            }
            Tab("Grabar", systemImage: "mic") {
                NavigationStack {
                    PendienteView(
                        titulo: "Grabar",
                        mensaje: "Graba una reunión o importa un audio desde Archivos."
                    )
                }
            }
            Tab("Ajustes", systemImage: "gearshape") {
                NavigationStack {
                    PendienteView(
                        titulo: "Ajustes",
                        mensaje: "Bloqueo, copia de seguridad, modelos y cómo protegemos tus datos."
                    )
                }
            }
        }
    }
}

private struct PendienteView: View {
    let titulo: LocalizedStringKey
    let mensaje: LocalizedStringKey

    var body: some View {
        ContentUnavailableView {
            Label(titulo, systemImage: "hammer")
        } description: {
            Text(mensaje)
        }
        .navigationTitle(titulo)
    }
}

#Preview {
    RaizView()
}
