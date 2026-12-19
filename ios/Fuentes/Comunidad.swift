import SwiftUI
import Supabase
import AuthenticationServices
import CryptoKit
import GoogleSignIn
import UIKit

private enum SupabaseConfig {
    static let googleClientID = "1013455938385-88vqfcluga4t4lj2gqgmf3qiit824a5s.apps.googleusercontent.com"
    private static let supabaseKey = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String ?? ""
    private static let supabaseURL = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String ?? ""
    static let client = SupabaseClient(
        supabaseURL: URL(string: supabaseURL) ?? URL(string: "https://placeholder.supabase.co")!,
        supabaseKey: supabaseKey.isEmpty ? "placeholder-anon-key" : supabaseKey
    )
    static var listo: Bool { URL(string: supabaseURL)?.host != nil && !supabaseURL.contains("TU-") && !supabaseKey.contains("TU_") && !supabaseKey.isEmpty }
}

struct PerfilUsuario: Codable, Identifiable {
    var id: UUID
    var nombre: String
    var fechaNacimiento: String
    var genero: String
    var estadoCivil: String
    var ciudad: String
    var ocupacion: String
    var idUsuario: UUID { id }
    enum CodingKeys: String, CodingKey { case id, nombre, genero, ciudad, ocupacion; case fechaNacimiento = "fecha_nacimiento"; case estadoCivil = "estado_civil" }
    init(id: UUID, nombre: String, fechaNacimiento: String, genero: String, estadoCivil: String, ciudad: String, ocupacion: String) {
        self.id = id; self.nombre = nombre; self.fechaNacimiento = fechaNacimiento; self.genero = genero
        self.estadoCivil = estadoCivil; self.ciudad = ciudad; self.ocupacion = ocupacion
    }
}

struct ReporteParada: Codable, Identifiable {
    let id: UUID
    let estacionID: String
    let tipo: String
    let descripcion: String?
    let creado: Date
    enum CodingKeys: String, CodingKey { case id, tipo, descripcion; case estacionID = "station_id"; case creado = "created_at" }
}

@MainActor
final class Comunidad: ObservableObject {
    @Published var cargando = true
    @Published var usuario: User?
    @Published var perfil: PerfilUsuario?
    @Published var reportes: [ReporteParada] = []
    @Published var error: String?
    private let client = SupabaseConfig.client

    init() {
        guard SupabaseConfig.listo else { cargando = false; return }
        Task {
            do {
                usuario = try await client.auth.session.user
                if usuario != nil { await cargarPerfil() }
            } catch { self.error = error.localizedDescription }
            cargando = false
        }
        Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if perfil != nil { await cargarReportes() }
            }
        }
    }

    func entrar(email: String, password: String, crear: Bool) async {
        do {
            if crear {
                let respuesta = try await client.auth.signUp(email: email, password: password, redirectTo: URL(string: "maparuta://login-callback"))
                guard respuesta.session != nil else {
                    error = "Revisa tu correo para confirmar la cuenta y después inicia sesión."
                    return
                }
            } else {
                _ = try await client.auth.signIn(email: email, password: password)
            }
            usuario = try await client.auth.session.user
            await cargarPerfil()
        } catch { self.error = error.localizedDescription }
    }

    func entrarGoogle() async {
        do {
            guard let presenter = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).flatMap(\.windows)
                .first(where: \.isKeyWindow)?.rootViewController else {
                error = "No se pudo abrir el inicio de sesión de Google."
                return
            }
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: SupabaseConfig.googleClientID)
            let resultado = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let token = resultado.user.idToken?.tokenString else {
                error = "Google no devolvió un ID token. Intenta de nuevo."
                return
            }
            _ = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(
                provider: .google, idToken: token,
                accessToken: resultado.user.accessToken.tokenString))
            usuario = try await client.auth.session.user
            await cargarPerfil()
        } catch { self.error = error.localizedDescription }
    }

    func entrarApple(token: String, nonce: String) async {
        do {
            _ = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(
                provider: .apple, idToken: token, nonce: nonce))
            usuario = try await client.auth.session.user
            await cargarPerfil()
        } catch { self.error = error.localizedDescription }
    }

    func guardar(_ perfil: PerfilUsuario) async {
        do {
            try await client.from("profiles").upsert(perfil).execute()
            self.perfil = perfil
        } catch { self.error = error.localizedDescription }
    }

    private func cargarPerfil() async {
        guard let id = usuario?.id else { return }
        do { perfil = try await client.from("profiles").select().eq("id", value: id).single().execute().value }
        catch { perfil = nil }
        await cargarReportes()
    }

    func cargarReportes() async {
        do {
            reportes = try await client.from("reports")
                .select("id,station_id,tipo,descripcion,created_at")
                .order("created_at", ascending: false).execute().value
        } catch { self.error = error.localizedDescription }
    }

    func reportar(estacion: String, tipo: String, descripcion: String) async {
        struct Nuevo: Encodable { let station_id: String; let tipo: String; let descripcion: String? }
        do {
            try await client.from("reports").insert(Nuevo(station_id: estacion, tipo: tipo,
                descripcion: descripcion.isEmpty ? nil : descripcion)).execute()
            await cargarReportes()
        } catch { self.error = error.localizedDescription }
    }

    func salir() async {
        do { try await client.auth.signOut(); usuario = nil; perfil = nil }
        catch let err { error = err.localizedDescription }
    }

    func redirect(_ url: URL) async {
        do { _ = try await client.auth.session(from: url); usuario = try await client.auth.session.user; await cargarPerfil() }
        catch { self.error = error.localizedDescription }
    }
}

struct PantallaAcceso: View {
    @EnvironmentObject private var comunidad: Comunidad
    @State private var email = ""
    @State private var password = ""
    @State private var crear = false
    @State private var nonce = ""
    @State private var errorLocal: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "tram.fill").font(.system(size: 48)).foregroundStyle(.tint)
                Text("Mapa RUTA").font(.largeTitle.bold())
                Text("Inicia sesión para consultar y compartir reportes de estaciones.").multilineTextAlignment(.center).foregroundStyle(.secondary)
                if !SupabaseConfig.listo {
                    Text("Falta configurar Supabase. Consulta ios/README.md.").font(.footnote).foregroundStyle(.orange)
                }
                SignInWithAppleButton(.signIn) { request in
                    nonce = Self.randomNonce(); request.nonce = Self.sha256(nonce); request.requestedScopes = [.fullName, .email]
                } onCompletion: { result in
                    if case let .success(authorization) = result,
                       let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                       let data = credential.identityToken, let token = String(data: data, encoding: .utf8) {
                        Task { await comunidad.entrarApple(token: token, nonce: nonce) }
                    } else if case let .failure(err) = result { errorLocal = err.localizedDescription }
                }.signInWithAppleButtonStyle(.black).frame(height: 48).clipShape(RoundedRectangle(cornerRadius: 10))
                Button { Task { await comunidad.entrarGoogle() } } label: {
                    Label("Continuar con Google", systemImage: "g.circle.fill").frame(maxWidth: .infinity).frame(height: 48)
                }.buttonStyle(.bordered)
                TextField("Correo electrónico", text: $email).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).textFieldStyle(.roundedBorder)
                SecureField("Contraseña", text: $password).textContentType(crear ? .newPassword : .password).textFieldStyle(.roundedBorder)
                Button(crear ? "Crear cuenta con correo" : "Iniciar sesión con correo") { Task { await comunidad.entrar(email: email, password: password, crear: crear) } }
                    .buttonStyle(.borderedProminent).frame(maxWidth: .infinity)
                Button(crear ? "Ya tengo cuenta" : "Crear cuenta") { crear.toggle() }.font(.footnote)
                Text("Al continuar aceptas el aviso de privacidad; puedes cambiar tus datos más adelante.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let error = errorLocal ?? comunidad.error { Text(error).font(.caption).foregroundStyle(.red) }
                NavigationLink("Aviso de privacidad") { AvisoPrivacidad() }
            }
            .padding(24)
        }
    }
    private static func randomNonce() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "") }
    private static func sha256(_ input: String) -> String { SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined() }
}

struct FormularioPerfil: View {
    @EnvironmentObject private var comunidad: Comunidad
    @State private var nombre = ""
    @State private var fechaNacimiento = Calendar.current.date(byAdding: .year, value: -25, to: .now) ?? .now
    @State private var fechaNacimientoConfirmada = false
    @State private var genero = "Prefiero no decirlo"
    @State private var estadoCivil = "Prefiero no decirlo"
    @State private var ciudad = "Puebla"
    @State private var ocupacion = "Trabajador(a)"
    private let ocupaciones = ["Estudiante", "Profesor(a)", "Trabajador(a)", "Ejecutivo(a)", "Comerciante", "Servidor(a) público", "Profesionista independiente", "Hogar", "Jubilado(a)", "Desempleado(a)", "Otro"]
    var body: some View {
        NavigationStack {
            Form {
                Section("Completa tu perfil") {
                    TextField("Nombre", text: $nombre)
                    DatePicker("Fecha de nacimiento", selection: $fechaNacimiento, in: ...Date(), displayedComponents: .date)
                        .onChange(of: fechaNacimiento) { _ in fechaNacimientoConfirmada = true }
                    Picker("Género", selection: $genero) { ForEach(["Mujer", "Hombre", "No binario", "Otro", "Prefiero no decirlo"], id: \.self, content: Text.init) }
                    Picker("Estado civil", selection: $estadoCivil) { ForEach(["Soltero(a)", "Casado(a)", "Unión libre", "Divorciado(a)", "Viudo(a)", "Prefiero no decirlo"], id: \.self, content: Text.init) }
                    TextField("Ciudad", text: $ciudad)
                    Picker("Ocupación", selection: $ocupacion) { ForEach(ocupaciones, id: \.self, content: Text.init) }
                }
                Text("Puedes modificar esta información más adelante desde tu perfil.").font(.footnote).foregroundStyle(.secondary)
                Button("Guardar y continuar") {
                    guard let id = comunidad.usuario?.id, !nombre.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    Task { await comunidad.guardar(PerfilUsuario(id: id, nombre: nombre, fechaNacimiento: Self.formatear(fechaNacimiento), genero: genero, estadoCivil: estadoCivil, ciudad: ciudad, ocupacion: ocupacion)) }
                }.disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty || !fechaNacimientoConfirmada)
            }.navigationTitle("Tu perfil")
                .onAppear {
                    guard let actual = comunidad.perfil else { return }
                    nombre = actual.nombre
                    if let fecha = Self.parsear(actual.fechaNacimiento) { fechaNacimiento = fecha; fechaNacimientoConfirmada = true }
                    genero = actual.genero
                    estadoCivil = actual.estadoCivil; ciudad = actual.ciudad; ocupacion = actual.ocupacion
                }
        }
    }
    private static func formatear(_ fecha: Date) -> String {
        let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"; return formatter.string(from: fecha)
    }
    private static func parsear(_ texto: String) -> Date? {
        let formatter = DateFormatter(); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"; return formatter.date(from: texto)
    }
}

struct AvisoPrivacidad: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Aviso de privacidad").font(.title.bold())
                Text("Mapa RUTA recopila el correo asociado al inicio de sesión y los datos de perfil que proporciones: nombre, fecha de nacimiento, género, estado civil, ciudad y ocupación. Se usan para gestionar tu cuenta y mejorar la información de movilidad.")
                Text("Los reportes de bloqueos, cierres inesperados y condiciones de estaciones se muestran a la comunidad de forma anónima. No se publica tu nombre ni tu correo junto al reporte. El identificador de la cuenta se conserva solo para controlar quién envió cada reporte y no está disponible en las consultas de la app. Evita incluir nombres o datos personales en el texto del reporte.")
                Text("La ubicación del dispositivo solo se consulta si usas la función de estación más cercana. No se almacena como parte del reporte.")
                Text("Puedes cambiar tu perfil más adelante desde la pestaña Perfil. Puedes cerrar sesión desde esa misma pestaña. Para solicitar la eliminación de tus datos, contacta al responsable de la app a través del canal de soporte indicado por quien la distribuye.")
                Text("Al crear una cuenta aceptas este tratamiento de datos. La política puede actualizarse más adelante; mostraremos la versión vigente dentro de la app.").fontWeight(.semibold)
            }.padding()
        }.navigationTitle("Privacidad").navigationBarTitleDisplayMode(.inline)
    }
}

struct PantallaPerfil: View {
    @EnvironmentObject private var comunidad: Comunidad
    @AppStorage("modoOscuro") private var modoOscuro = false
    @State private var editar = false
    var body: some View {
        NavigationStack {
            Form {
                if let p = comunidad.perfil {
                    Section("Tu información") {
                        dato("Nombre", p.nombre); dato("Fecha de nacimiento", p.fechaNacimiento); dato("Género", p.genero)
                        dato("Estado civil", p.estadoCivil); dato("Ciudad", p.ciudad); dato("Ocupación", p.ocupacion)
                        Button("Editar perfil") { editar = true }
                    }
                }
                Section("Preferencias") { Toggle("Modo oscuro", isOn: $modoOscuro) }
                Section {
                    NavigationLink("Aviso de privacidad") { AvisoPrivacidad() }
                    Button("Cerrar sesión", role: .destructive) { Task { await comunidad.salir() } }
                }
            }.navigationTitle("Perfil")
                .sheet(isPresented: $editar) { FormularioPerfil().environmentObject(comunidad) }
        }
    }
    private func dato(_ titulo: String, _ valor: String) -> some View { LabeledContent(titulo, value: valor) }
}

struct FormularioReporte: View {
    @EnvironmentObject private var comunidad: Comunidad
    let estacion: Estacion
    @Environment(\.dismiss) private var dismiss
    @State private var tipo = "Bloqueo"
    @State private var detalle = ""
    private let tipos = ["Bloqueo", "Cierre inesperado", "Malas condiciones", "Otro"]
    var body: some View {
        NavigationStack {
            Form {
                Section("Estación") { Text(estacion.nombre) }
                Section("Tipo de reporte") { Picker("Tipo", selection: $tipo) { ForEach(tipos, id: \.self, content: Text.init) } }
                Section("Detalles (opcional)") { TextField("Describe brevemente lo que sucede", text: $detalle, axis: .vertical).lineLimit(3...6) }
                Text("El reporte se mostrará en el mapa sin tu nombre. Evita escribir datos personales en los detalles.").font(.footnote).foregroundStyle(.secondary)
                Button("Enviar reporte") { Task { await comunidad.reportar(estacion: estacion.id, tipo: tipo, descripcion: detalle); dismiss() } }
            }.navigationTitle("Reportar parada").toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cancelar") { dismiss() } } }
        }
    }
}
