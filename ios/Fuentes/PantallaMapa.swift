import SwiftUI

struct PantallaMapa: View {
    @EnvironmentObject private var modelo: Modelo
    @EnvironmentObject private var comunidad: Comunidad
    @State private var texto = ""
    @State private var verLeyenda = false
    @State private var elegida: String?

    var body: some View {
        NavigationStack {
            ContenidoMapa(verLeyenda: $verLeyenda, elegida: $elegida, reportes: comunidad.reportes)
                .navigationTitle("Metrobús RUTA")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.visible, for: .navigationBar)
                .searchable(text: $texto, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: "Buscar parada o alimentadora")
                .searchSuggestions { sugerencias }
        }
        .sheet(isPresented: $verLeyenda) {
            Leyenda().presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder private var sugerencias: some View {
        let lista = modelo.buscar(texto)
        if !texto.trimmingCharacters(in: .whitespaces).isEmpty {
            if lista.isEmpty {
                Text("Sin paradas coincidentes").foregroundStyle(.secondary)
            }
            ForEach(lista) { st in
                Button {
                    texto = st.nombre
                    elegida = st.id
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(st.nombre).font(.subheadline.weight(.heavy)).foregroundStyle(.primary)
                            Text(st.esAlimentadora ? "Nodo / Terminal alimentadora"
                                 : (st.tipo == "interchange" ? "Correspondencia troncal" : "Estación troncal"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        ForEach(st.lineas, id: \.self) { id in
                            Text(id)
                                .font(.caption2.weight(.heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color(hex: modelo.lineas[id]?.color ?? "#18181b"),
                                            in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }
            }
        }
    }
}

private struct ContenidoMapa: View {
    @EnvironmentObject private var modelo: Modelo
    @Environment(\.dismissSearch) private var cerrarBusqueda
    @Binding var verLeyenda: Bool
    @Binding var elegida: String?
    let reportes: [ReporteParada]

    var body: some View {
        ZStack {
            // El mapa 2D se conserva para no perder la posición; el 3D se crea solo al usarlo.
            VistaMapa(modelo: modelo, reportes: reportes, modoOscuro: modelo.modoOscuro)
                .ignoresSafeArea()
                .opacity(modelo.modo3D ? 0 : 1)
                .allowsHitTesting(!modelo.modo3D)

            if modelo.modo3D {
                Vista3D(modelo: modelo, modoOscuro: modelo.modoOscuro)
                    .ignoresSafeArea()
            }

            VStack(spacing: 8) {
                HStack(alignment: .top) {
                    botonLeyenda
                    Spacer()
                    controles
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)

                if let aviso = modelo.aviso {
                    Text(aviso)
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal, 24)
                }

                Spacer(minLength: 0)

                if let seleccion = modelo.seleccion {
                    Tarjeta(seleccion: seleccion)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 8)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { filtros }
        .onChange(of: elegida) { id in
            guard let id, let st = modelo.datos.estaciones.first(where: { $0.id == id }) else { return }
            elegida = nil
            cerrarBusqueda()
            modelo.elegir(st)
        }
    }

    private var filtros: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip("Todas", activo: modelo.filtro == nil) { modelo.filtro = nil }
                ForEach(modelo.datos.lineas) { l in
                    chip(l.nombre, color: Color(hex: l.color), activo: modelo.filtro == l.id) {
                        modelo.filtro = l.id
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func chip(_ titulo: String, color: Color? = nil, activo: Bool, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            HStack(spacing: 6) {
                if let color { Circle().fill(color).frame(width: 10, height: 10) }
                Text(titulo)
            }
            .font(.caption.weight(.bold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(activo ? Color(uiColor: .systemBackground) : Color.primary)
            .background(activo ? Color.primary : Color(uiColor: .secondarySystemBackground), in: Capsule())
            .overlay(Capsule().stroke(Color(.systemGray4)))
        }
    }

    private var botonLeyenda: some View {
        Button { verLeyenda = true } label: {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(modelo.datos.lineas) { l in
                        RoundedRectangle(cornerRadius: 2).fill(Color(hex: l.color)).frame(width: 6, height: 14)
                    }
                }
                Text("Leyenda").font(.caption.weight(.heavy)).foregroundStyle(.primary)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
    }

    private var controles: some View {
        VStack(spacing: 0) {
            Button {
                modelo.modo3D.toggle()
                if modelo.modo3D {
                    modelo.avisar("Un dedo mueve · pellizca para acercar · dos dedos giran e inclinan", segundos: 5)
                }
            } label: {
                Text(modelo.modo3D ? "2D" : "3D")
                    .font(.subheadline.weight(.heavy))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(modelo.modo3D ? "Ver mapa plano" : "Ver mapa en 3D")
            Button {
                modelo.verAlimentadoras.toggle()
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.body.weight(.bold))
                    Text("ALI")
                        .font(.system(size: 8, weight: .heavy))
                }
                .frame(width: 44, height: 44)
                .foregroundStyle(modelo.verAlimentadoras ? Color(hex: "#0072ce") : Color.secondary)
                .background(modelo.verAlimentadoras ? Color(hex: "#0072ce").opacity(0.12) : .clear,
                            in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .accessibilityLabel(modelo.verAlimentadoras ? "Ocultar capa de alimentadoras" : "Mostrar capa de alimentadoras")
            .accessibilityValue(modelo.verAlimentadoras ? "Visible" : "Oculta")
            Divider().frame(width: 32)
            boton("plus", "Acercar") { modelo.ordenes.send(.acercar(1.25)) }
            boton("minus", "Alejar") { modelo.ordenes.send(.acercar(0.8)) }
            Divider().frame(width: 32)
            boton("location.viewfinder", "Mi estación más cercana") { modelo.ubicarme() }
            boton("arrow.up.left.and.arrow.down.right", "Ver mapa completo") { modelo.ordenes.send(.restablecer) }
        }
        .padding(4)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
    }

    private func boton(_ icono: String, _ etiqueta: String, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Image(systemName: icono)
                .font(.body.weight(.bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(etiqueta)
    }
}

// MARK: - Tarjeta de estación o ruta

struct Tarjeta: View {
    @EnvironmentObject private var modelo: Modelo
    @EnvironmentObject private var comunidad: Comunidad
    @State private var reportando: Estacion?
    let seleccion: Seleccion

    var body: some View {
        ViewThatFits(in: .vertical) {
            contenido
            ScrollView { contenido }
        }
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .frame(maxWidth: 420, maxHeight: 340, alignment: .bottom)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $reportando) { st in FormularioReporte(estacion: st).environmentObject(comunidad) }
    }

    private var contenido: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                switch seleccion {
                case let .estacion(st, titular, _):
                    ForEach(st.iconos, id: \.archivo) { icono in
                        if let img = Iconos.imagen(icono.archivo) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .padding(4)
                                .frame(width: 46, height: 46)
                                .overlay(RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color(hex: modelo.lineas[icono.linea]?.color ?? "#18181b"), lineWidth: 2))
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(st.lineas, id: \.self) { id in
                            if let l = modelo.lineas[id] {
                                insignia("\(l.nombre) (\(l.tarifa))", Color(hex: l.color))
                            }
                        }
                        Text(st.nombre).font(.headline.weight(.heavy))
                        Text(titular ?? tipo(st.tipo)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                case let .ruta(r):
                    VStack(alignment: .leading, spacing: 4) {
                        if let l = modelo.lineas[r.linea] {
                            insignia("Alimentadora \(l.nombre) (\(l.tarifaAlimentadora))", Color(hex: r.color))
                        }
                        Text(r.nombre).font(.headline.weight(.heavy))
                        Text("Ruta alimentadora · Trazado GeoJSON adaptado al mapa").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Button { modelo.seleccion = nil } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.bold)).foregroundStyle(.secondary).padding(8)
                }
                .accessibilityLabel("Cerrar")
            }

            if case let .estacion(st, _, _) = seleccion, !st.alimentadoras.isEmpty {
                Divider()
                Text("ALIMENTADORAS QUE CONECTAN AQUÍ").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(st.alimentadoras, id: \.self) { id in
                        if let r = modelo.rutas[id] {
                            Text(r.nombre)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color(hex: r.color))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: r.color)))
                        }
                    }
                }
            }

            if case let .estacion(st, _, _) = seleccion {
                let lista = comunidad.reportes.filter { $0.estacionID == st.id }
                if !lista.isEmpty {
                    Divider()
                    Text("REPORTES RECIENTES · ANÓNIMOS").font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                    ForEach(lista.prefix(3)) { reporte in
                        Label(reporte.tipo + (reporte.descripcion.map { " · \($0)" } ?? ""), systemImage: "exclamationmark.circle.fill")
                            .font(.caption).foregroundStyle(.orange).lineLimit(2)
                    }
                }
                Button { reportando = st } label: { Label("Reportar esta parada", systemImage: "exclamationmark.bubble") }
                    .buttonStyle(.borderedProminent).font(.caption)
            }

            Divider()
            Text(descripcion).font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var descripcion: String {
        switch seleccion {
        case let .estacion(st, _, extra):
            return [extra, st.nota, st.info.joined(separator: "\n")]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        case let .ruta(r):
            let paradas = r.paradas.map { "• \($0.nombre)\($0.transbordo ? " (Transbordo)" : "")" }.joined(separator: "\n")
            return paradas.isEmpty ? r.nota : "\(r.nota)\n\nConexiones cercanas:\n\(paradas)"
        }
    }

    private func insignia(_ texto: String, _ color: Color) -> some View {
        Text(texto)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(color, in: Capsule())
    }

    private func tipo(_ t: String) -> String {
        switch t {
        case "terminal": return "Estación terminal troncal"
        case "interchange": return "Correspondencia troncal mayor"
        case "feeder-transfer": return "Estación troncal con transbordo a alimentadora"
        case "feeder-hub": return "Nodo de cruce / transbordo alimentador"
        case "feeder-terminal": return "Terminal de ruta alimentadora"
        default: return "Estación troncal"
        }
    }
}

// MARK: - Leyenda

struct Leyenda: View {
    @EnvironmentObject private var modelo: Modelo

    var body: some View {
        List {
            Section("Líneas troncales") {
                ForEach(modelo.datos.lineas) { l in
                    HStack(spacing: 12) {
                        Capsule().fill(Color(hex: l.color)).frame(width: 32, height: 8)
                        VStack(alignment: .leading) {
                            Text("\(l.nombre) · \(l.tarifa)").font(.subheadline.weight(.heavy))
                            Text(l.recorrido).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            ForEach(modelo.datos.lineas) { l in
                Section(l.id == "L4" ? "Integradoras L4" : "Alimentadoras \(l.id)") {
                    ForEach(modelo.datos.alimentadoras.filter { $0.linea == l.id }) { r in
                        HStack(spacing: 10) {
                            Capsule().fill(Color(hex: r.color)).frame(width: 22, height: 4)
                            Text(r.nombre).font(.caption.weight(.semibold))
                        }
                    }
                }
            }
            Section {
                Text("Diseño octolineal (0°, 45°, 90°). Los trayectos sin geometría de calle exacta se representan mediante sus nodos de transbordo y conexión directa entre troncales.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
