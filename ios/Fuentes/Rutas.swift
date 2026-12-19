import SwiftUI
import MapKit

// MARK: - Datos

struct SeccionRutas: Decodable {
    let grupos: [String]
    let rutas: [RutaPublica]
}

struct CatalogoRutas: Decodable {
    let regulares: SeccionRutas
    let alimentadoras: SeccionRutas
}

enum TipoRuta: String, CaseIterable, Identifiable {
    case alimentadoras = "Alimentadoras"
    case regulares = "Regulares"
    var id: String { rawValue }
}

struct RutaPublica: Decodable, Identifiable {
    let id: String
    let clave: String
    let nombre: String
    let grupo: Int
    let color: String
    let km: Double
    /// Cada tramo es una lista plana: lat, lon, lat, lon…
    let lineas: [[Double]]
}

@MainActor
final class RutasModelo: ObservableObject {
    @Published private(set) var catalogo: CatalogoRutas?
    @Published var tipo: TipoRuta = .alimentadoras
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
            if let leido {
                elegidas.formIntersection((leido.regulares.rutas + leido.alimentadoras.rutas).map(\.id))
            }
            cargando = false
        }
    }

    func alternar(_ id: String) {
        if elegidas.contains(id) { elegidas.remove(id) } else { elegidas.insert(id) }
    }

    var seleccionadas: [RutaPublica] {
        guard let c = catalogo else { return [] }
        return (c.alimentadoras.rutas + c.regulares.rutas).filter { elegidas.contains($0.id) }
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
                    lista(rutas.tipo == .alimentadoras ? catalogo.alimentadoras : catalogo.regulares)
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

    private func lista(_ seccion: SeccionRutas) -> some View {
        let q = normalizar(texto)
        let alimentadoras = rutas.tipo == .alimentadoras
        return List {
            Section {
                Picker("Tipo de ruta", selection: $rutas.tipo) {
                    ForEach(TipoRuta.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                Text(alimentadoras
                     ? "Alimentadoras de Metrobús (RUTA) con trazado GeoJSON. En el mapa principal se adaptan al diagrama y al modo 3D."
                     : "Rutas regulares de transporte público (datos abiertos de Puebla). El mapa principal muestra solo el Metrobús.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(seccion.grupos.indices, id: \.self) { g in
                let visibles = seccion.rutas.filter { $0.grupo == g && (q.isEmpty || normalizar($0.nombre).contains(q)) }
                if !visibles.isEmpty {
                    Section {
                        ForEach(visibles) { r in fila(r) }
                    } header: {
                        encabezado(alimentadoras ? seccion.grupos[g] : "Cuenca \(seccion.grupos[g].capitalized)", visibles)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func encabezado(_ titulo: String, _ visibles: [RutaPublica]) -> some View {
        let todas = visibles.allSatisfy { rutas.elegidas.contains($0.id) }
        return HStack {
            Text("\(titulo) · \(visibles.count)")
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
        mapa.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        mapa.pointOfInterestFilter = .excludingAll
        mapa.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 19.0414, longitude: -98.2063),
                                         latitudinalMeters: 30_000, longitudinalMeters: 30_000)
        return mapa
    }

    func updateUIView(_ mapa: MKMapView, context: Context) {
        let c = context.coordinator
        let nuevas = Dictionary(uniqueKeysWithValues: rutas.map { ($0.id, $0) })

        for (id, par) in c.dibujadas where nuevas[id] == nil {
            mapa.removeOverlays([par.0, par.1])
            c.dibujadas[id] = nil
        }
        for r in rutas where c.dibujadas[r.id] == nil {
            let trazos = r.lineas.map { plano -> MKPolyline in
                var coords = stride(from: 0, to: plano.count - 1, by: 2).map {
                    CLLocationCoordinate2D(latitude: plano[$0], longitude: plano[$0 + 1])
                }
                return MKPolyline(coordinates: &coords, count: coords.count)
            }
            // Mismo estilo que el mapa esquemático: contorno claro y trazo de color encima
            let contorno = MKMultiPolyline(trazos)
            let multi = MKMultiPolyline(trazos)
            multi.title = r.nombre
            c.colores[ObjectIdentifier(multi)] = UIColor(hex: r.color)
            c.dibujadas[r.id] = (contorno, multi)
            mapa.addOverlay(contorno)
            mapa.addOverlay(multi)
        }

        // Encuadra solo cuando cambia la selección
        let firma = rutas.map(\.id).sorted().joined(separator: ",")
        if firma != c.ultimaFirma {
            c.ultimaFirma = firma
            let rect = c.dibujadas.values.map { $0.1.boundingMapRect }.reduce(MKMapRect.null) { $0.union($1) }
            if !rect.isNull {
                mapa.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 60, left: 30, bottom: 60, right: 30), animated: true)
            }
        }
    }

    final class Coordinador: NSObject, MKMapViewDelegate {
        var dibujadas: [String: (MKMultiPolyline, MKMultiPolyline)] = [:]
        var colores: [ObjectIdentifier: UIColor] = [:]
        var ultimaFirma = ""

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let multi = overlay as? MKMultiPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let r = MKMultiPolylineRenderer(multiPolyline: multi)
            if let color = colores[ObjectIdentifier(multi)] {
                r.strokeColor = color
                r.lineWidth = 3.5
            } else {
                r.strokeColor = UIColor(hex: "#faf9f5").withAlphaComponent(0.95)
                r.lineWidth = 7
            }
            r.lineJoin = .round
            r.lineCap = .round
            return r
        }
    }
}
