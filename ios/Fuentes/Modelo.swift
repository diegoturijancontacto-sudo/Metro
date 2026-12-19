import SwiftUI
import Combine
import CoreLocation

enum Seleccion {
    case estacion(Estacion, titular: String?, extra: String?)
    case ruta(Ruta)
}

enum Orden {
    case acercar(CGFloat)
    case restablecer
    case enfocar(Estacion)
}

final class Modelo: NSObject, ObservableObject, CLLocationManagerDelegate {
    let datos: Mapa
    let lineas: [String: Linea]
    let rutas: [String: Ruta]
    let ordenes = PassthroughSubject<Orden, Never>()

    @Published var filtro: String? = nil
    @Published var verAlimentadoras = true
    @Published var modo3D = false
    @Published var modoOscuro = UserDefaults.standard.bool(forKey: "modoOscuro") {
        didSet { UserDefaults.standard.set(modoOscuro, forKey: "modoOscuro") }
    }
    @Published var seleccion: Seleccion? = nil
    @Published var usuario: Estacion? = nil
    @Published var aviso: String? = nil

    private let gps = CLLocationManager()
    private var buscando = false
    private var relojAviso: DispatchWorkItem?

    init(datos: Mapa) {
        self.datos = datos
        lineas = Dictionary(uniqueKeysWithValues: datos.lineas.map { ($0.id, $0) })
        rutas = Dictionary(uniqueKeysWithValues: datos.alimentadoras.map { ($0.id, $0) })
        super.init()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
    }

    // MARK: - Búsqueda

    func buscar(_ texto: String) -> [Estacion] {
        let q = normalizar(texto.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        return Array(datos.estaciones.lazy.filter { st in
            let nombres = [st.nombre, st.nombreBase] + st.alimentadoras.compactMap { self.rutas[$0]?.nombre }
            return self.normalizar(nombres.joined(separator: " ")).contains(q)
        }.prefix(12))
    }

    private func normalizar(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_MX"))
    }

    func elegir(_ st: Estacion) {
        if st.esAlimentadora { verAlimentadoras = true }
        if let f = filtro, !st.lineas.contains(f) { filtro = nil }
        ordenes.send(.enfocar(st))
        seleccion = .estacion(st, titular: nil, extra: nil)
    }

    // MARK: - Avisos

    func avisar(_ texto: String, segundos: Double = 3.5) {
        relojAviso?.cancel()
        aviso = texto
        guard segundos > 0 else { return }
        let tarea = DispatchWorkItem { [weak self] in self?.aviso = nil }
        relojAviso = tarea
        DispatchQueue.main.asyncAfter(deadline: .now() + segundos, execute: tarea)
    }

    // MARK: - Ubicación

    func ubicarme() {
        buscando = true
        avisar("Buscando tu ubicación…", segundos: 0)
        switch gps.authorizationStatus {
        case .notDetermined: gps.requestWhenInUseAuthorization()
        case .denied, .restricted: fallar("Permite el acceso a tu ubicación en Ajustes.")
        default: gps.requestLocation()
        }
    }

    private func fallar(_ texto: String) {
        buscando = false
        avisar(texto, segundos: 5)
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard buscando else { return }
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        case .denied, .restricted: fallar("Permite el acceso a tu ubicación en Ajustes.")
        default: break
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        fallar("No se pudo determinar la ubicación.")
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard buscando, let pos = locations.last else { return }
        buscando = false

        let cercanas = datos.estaciones.compactMap { st -> (Estacion, Double)? in
            guard let g = st.geo, g.count == 2 else { return nil }
            return (st, pos.distance(from: CLLocation(latitude: g[0], longitude: g[1])))
        }.sorted { $0.1 < $1.1 }

        guard let (mejor, d) = cercanas.first else {
            avisar("No hay coordenadas de estaciones disponibles")
            return
        }
        if d > 40_000 {
            usuario = nil
            avisar("Parece que estás fuera de Puebla (\(distancia(d)) a la estación más cercana).", segundos: 6)
            return
        }

        let radio = 1500.0
        let dentro = d <= radio
        let minutos = max(1, Int((d / 80).rounded(.up)))
        let titular = dentro
            ? "Estación más cercana · \(distancia(d)) · ≈\(minutos) min a pie"
            : "La más cercana está a \(distancia(d)) (fuera del radio de \(distancia(radio)))"
        let otras = cercanas.dropFirst().prefix(3).map { "• \($0.0.nombre) — \(distancia($0.1))" }.joined(separator: "\n")
        let extra = "Precisión: ±\(Int(pos.horizontalAccuracy.rounded())) m.\nOtras cercanas:\n\(otras)\nPosiciones de estaciones aproximadas."

        usuario = mejor
        ordenes.send(.enfocar(mejor))
        seleccion = .estacion(mejor, titular: titular, extra: extra)
        avisar(dentro ? "Estás cerca de \(mejor.nombre)" : "Sin estaciones dentro del radio", segundos: 3)
    }

    private func distancia(_ m: Double) -> String {
        m < 1000 ? "\(Int((m / 10).rounded()) * 10) m" : String(format: "%.1f km", m / 1000)
    }
}
