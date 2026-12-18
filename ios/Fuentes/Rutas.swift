import SwiftUI
import MapKit

// MARK: - Datos

struct CatalogoRutas: Decodable {
    let cuencas: [String]
    let rutas: [RutaPublica]
}

struct RutaPublica: Decodable, Identifiable {
    let id: String
    let clave: String
    let nombre: String
    let cuenca: Int
    let color: String
    let km: Double
    /// Cada tramo es una lista plana: lat, lon, lat, lon…
    let lineas: [[Double]]
}

@MainActor
final class RutasModelo: ObservableObject {
    @Published private(set) var catalogo: CatalogoRutas?
    @Published var elegidas: Set<String> {
        didSet { UserDefaults.standard.set(Array(elegidas), forKey: Self.clave) }
    }
    private static let clave = "rutasElegidas"
    private var cargando = false

    init() {
        elegidas = Set(UserDefaults.standard.stringArray(forKey: Self.clave) ?? [])
    }

    /// Se decodifica fuera del hilo principal y solo la primera vez que se abre la pestaña.
    func cargar() {
        guard catalogo == nil, !cargando else { return }
        cargando = true
        Task {
            let leido = await Task.detached(priority: .userInitiated) { () -> CatalogoRutas? in
                guard let url = Bundle.main.url(forResource: "rutas", withExtension: "json"),
                      let data = try? Data(contentsOf: url) else { return nil }
                return try? JSONDecoder().decode(CatalogoRutas.self, from: data)
            }.value
            catalogo = leido
            if let leido { elegidas.formIntersection(leido.rutas.map(\.id)) }
            cargando = false
        }
    }

    func alternar(_ id: String) {
        if elegidas.contains(id) { elegidas.remove(id) } else { elegidas.insert(id) }
    }

    var seleccionadas: [RutaPublica] {
        catalogo?.rutas.filter { elegidas.contains($0.id) } ?? []
    }
}

// MARK: - Pantalla de selección

struct PantallaRutas: View {
    @EnvironmentObject private var rutas: RutasModelo
    @State private var texto = ""

    var body: some View {
        NavigationStack {
            Group {
                if let catalogo = rutas.catalogo {
                    lista(catalogo)
                } else {
                    ProgressView("Cargando rutas…")
                }
            }
            .navigationTitle("Rutas de Puebla")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $texto, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Buscar ruta, colonia o destino")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Quitar todas") { rutas.elegidas.removeAll() }
                        .disabled(rutas.elegidas.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        RutasEnMapa().navigationTitle("Rutas elegidas").navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label("Mapa (\(rutas.elegidas.count))", systemImage: "map")
                    }
                    .disabled(rutas.elegidas.isEmpty)
                }
            }
        }
        .onAppear { rutas.cargar() }
    }

    private func lista(_ catalogo: CatalogoRutas) -> some View {
        let q = normalizar(texto)
        return List {
            Section {
                Text("El mapa principal muestra solo el Metrobús (RUTA). Aquí eliges las demás rutas de transporte público para verlas sobre un mapa real. Fuente: datos abiertos de Puebla.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(catalogo.cuencas.indices, id: \.self) { c in
                let visibles = catalogo.rutas.filter { $0.cuenca == c && (q.isEmpty || normalizar($0.nombre).contains(q)) }
                if !visibles.isEmpty {
                    Section {
                        ForEach(visibles) { r in fila(r) }
                    } header: {
                        encabezado(catalogo.cuencas[c], visibles)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func encabezado(_ titulo: String, _ visibles: [RutaPublica]) -> some View {
        let todas = visibles.allSatisfy { rutas.elegidas.contains($0.id) }
        return HStack {
            Text("Cuenca \(titulo.capitalized) · \(visibles.count)")
            Spacer()
            Button(todas ? "Quitar" : "Elegir todas") {
                let ids = visibles.map(\.id)
                if todas { rutas.elegidas.subtract(ids) } else { rutas.elegidas.formUnion(ids) }
            }
            .font(.caption.weight(.bold))
            .textCase(nil)
        }
    }

    private func fila(_ r: RutaPublica) -> some View {
        let activa = rutas.elegidas.contains(r.id)
        return Button { rutas.alternar(r.id) } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 3).fill(Color(hex: r.color)).frame(width: 6, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.nombre).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(r.km > 0 ? String(format: "%.1f km", r.km) : "").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: activa ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(activa ? Color(hex: r.color) : Color(.systemGray3))
                    .font(.title3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(activa ? .isSelected : [])
    }

    private func normalizar(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespaces)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "es_MX"))
    }
}

// MARK: - Mapa geográfico

struct RutasEnMapa: View {
    @EnvironmentObject private var rutas: RutasModelo

    var body: some View {
        MapaGeografico(rutas: rutas.seleccionadas)
            .ignoresSafeArea(edges: .bottom)
    }
}

struct MapaGeografico: UIViewRepresentable {
    let rutas: [RutaPublica]

    func makeCoordinator() -> Coordinador { Coordinador() }

    func makeUIView(context: Context) -> MKMapView {
        let mapa = MKMapView()
        mapa.delegate = context.coordinator
        mapa.showsUserLocation = false
        mapa.pointOfInterestFilter = .excludingAll
        mapa.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 19.0414, longitude: -98.2063),
                                         latitudinalMeters: 30_000, longitudinalMeters: 30_000)
        return mapa
    }

    func updateUIView(_ mapa: MKMapView, context: Context) {
        let c = context.coordinator
        let nuevas = Dictionary(uniqueKeysWithValues: rutas.map { ($0.id, $0) })

        for (id, linea) in c.dibujadas where nuevas[id] == nil {
            mapa.removeOverlay(linea)
            c.dibujadas[id] = nil
        }
        for r in rutas where c.dibujadas[r.id] == nil {
            let trazos = r.lineas.map { plano -> MKPolyline in
                var coords = stride(from: 0, to: plano.count - 1, by: 2).map {
                    CLLocationCoordinate2D(latitude: plano[$0], longitude: plano[$0 + 1])
                }
                return MKPolyline(coordinates: &coords, count: coords.count)
            }
            let multi = MKMultiPolyline(trazos)
            multi.title = r.nombre
            c.colores[ObjectIdentifier(multi)] = UIColor(hex: r.color)
            c.dibujadas[r.id] = multi
            mapa.addOverlay(multi)
        }

        // Encuadra solo cuando cambia la selección
        let firma = rutas.map(\.id).sorted().joined(separator: ",")
        if firma != c.ultimaFirma {
            c.ultimaFirma = firma
            let rect = c.dibujadas.values.map(\.boundingMapRect).reduce(MKMapRect.null) { $0.union($1) }
            if !rect.isNull {
                mapa.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 60, left: 30, bottom: 60, right: 30), animated: true)
            }
        }
    }

    final class Coordinador: NSObject, MKMapViewDelegate {
        var dibujadas: [String: MKMultiPolyline] = [:]
        var colores: [ObjectIdentifier: UIColor] = [:]
        var ultimaFirma = ""

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let multi = overlay as? MKMultiPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKMultiPolylineRenderer(multiPolyline: multi)
            r.strokeColor = (colores[ObjectIdentifier(multi)] ?? .systemBlue).withAlphaComponent(0.85)
            r.lineWidth = 3.5
            r.lineJoin = .round
            r.lineCap = .round
            return r
        }
    }
}
