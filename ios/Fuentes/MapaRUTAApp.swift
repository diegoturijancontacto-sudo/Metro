import SwiftUI

@main
struct MapaRUTAApp: App {
    @StateObject private var modelo = Modelo(datos: Mapa.cargar())

    var body: some Scene {
        WindowGroup {
            PantallaMapa()
                .environmentObject(modelo)
                .preferredColorScheme(.light)
        }
    }
}
