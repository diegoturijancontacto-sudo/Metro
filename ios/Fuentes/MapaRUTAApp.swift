import SwiftUI

@main
struct MapaRUTAApp: App {
    @StateObject private var modelo = Modelo(datos: Mapa.cargar())
    @StateObject private var rutas = RutasModelo()

    var body: some Scene {
        WindowGroup {
            TabView {
                PantallaMapa()
                    .tabItem { Label("Metrobús", systemImage: "tram.fill") }
                PantallaRutas()
                    .tabItem { Label("Rutas", systemImage: "bus") }
            }
            .environmentObject(modelo)
            .environmentObject(rutas)
                .preferredColorScheme(.light)
        }
    }
}
