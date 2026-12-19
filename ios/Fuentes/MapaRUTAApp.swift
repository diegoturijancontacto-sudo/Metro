import SwiftUI
import GoogleSignIn

@main
struct MapaRUTAApp: App {
    @StateObject private var modelo = Modelo(datos: Mapa.cargar())
    @StateObject private var rutas = RutasModelo()
    @StateObject private var comunidad = Comunidad()
    @AppStorage("modoOscuro") private var modoOscuro = false

    var body: some Scene {
        WindowGroup {
            Group {
                if comunidad.cargando { ProgressView("Cargando tu cuenta…") }
                else if comunidad.usuario == nil { PantallaAcceso() }
                else if comunidad.perfil == nil { FormularioPerfil() }
                else {
                    TabView {
                        PantallaMapa().tabItem { Label("Metrobús", systemImage: "tram.fill") }
                        PantallaRutas().tabItem { Label("Rutas", systemImage: "bus") }
                        PantallaPerfil().tabItem { Label("Perfil", systemImage: "person.crop.circle") }
                    }
                }
            }
            .environmentObject(modelo)
            .environmentObject(rutas)
            .environmentObject(comunidad)
            .preferredColorScheme(modoOscuro ? .dark : nil)
            .onOpenURL { url in
                if GIDSignIn.sharedInstance.handle(url) { return }
                Task { await comunidad.redirect(url) }
            }
        }
    }
}
