import SwiftUI
import SceneKit
import Combine
import simd

struct Vista3D: UIViewRepresentable {
    let modelo: Modelo
    let modoOscuro: Bool
    func makeUIView(context: Context) -> Lienzo3D { Lienzo3D(modelo: modelo, modoOscuro: modoOscuro) }
    func updateUIView(_ uiView: Lienzo3D, context: Context) { uiView.actualizarTema(oscuro: modoOscuro) }
}

/// Cámara orbital propia: un dedo desplaza, pellizco acerca, dos dedos giran e inclinan.
/// SceneKit solo vuelve a dibujar cuando algo cambia.
final class Lienzo3D: SCNView, UIGestureRecognizerDelegate {
    private let modelo: Modelo
    private var contenido: Escena3D
    private var suscripciones = Set<AnyCancellable>()

    private let pivote = SCNNode()
    private let giro = SCNNode()
    private let inclinacion = SCNNode()
    private let camara = SCNNode()
    private let marcaUsuario = SCNNode()

    private var objetivo = Escena3D.mundo(840, 600)
    private var rumbo: Float = 0
    private var angulo: Float = -0.85
    private var distancia: Float = 900

    init(modelo: Modelo, modoOscuro: Bool) {
        self.modelo = modelo
        contenido = Escena3D(datos: modelo.datos, modoOscuro: modoOscuro)
        super.init(frame: .zero, options: nil)

        scene = contenido.escena
        antialiasingMode = .multisampling2X
        preferredFramesPerSecond = 60

        let lente = SCNCamera()
        lente.zNear = 10
        lente.zFar = 12000
        lente.fieldOfView = 50
        camara.camera = lente
        inclinacion.addChildNode(camara)
        giro.addChildNode(inclinacion)
        pivote.addChildNode(giro)
        contenido.escena.rootNode.addChildNode(pivote)
        contenido.escena.rootNode.addChildNode(marcaUsuario)
        pointOfView = camara

        instalarGestos()
        colocarCamara(animado: false)
        suscribir()

        if case let .estacion(st, _, _)? = modelo.seleccion { enfocar(st) }
    }

    required init?(coder: NSCoder) { fatalError("No se usa") }

    func actualizarTema(oscuro: Bool) {
        guard contenido.modoOscuro != oscuro else { return }
        contenido = Escena3D(datos: modelo.datos, modoOscuro: oscuro)
        scene = contenido.escena
        contenido.escena.rootNode.addChildNode(pivote)
        contenido.escena.rootNode.addChildNode(marcaUsuario)
        pointOfView = camara
        marcarUsuario(modelo.usuario)
        aplicar(filtro: modelo.filtro, ver: modelo.verAlimentadoras)
        actualizarRotulos()
    }

    // MARK: - Cámara

    private func colocarCamara(animado: Bool) {
        distancia = min(max(distancia, 160), 3200)
        angulo = min(max(angulo, -1.48), -0.35)
        objetivo.x = min(max(objetivo.x, -960), 960)
        objetivo.z = min(max(objetivo.z, -740), 740)

        SCNTransaction.begin()
        SCNTransaction.animationDuration = animado ? 0.35 : 0
        pivote.simdPosition = objetivo
        giro.simdEulerAngles = simd_float3(0, rumbo, 0)
        inclinacion.simdEulerAngles = simd_float3(angulo, 0, 0)
        camara.simdPosition = simd_float3(0, 0, distancia)
        SCNTransaction.commit()

        actualizarRotulos()
    }

    private func actualizarRotulos() {
        for r in contenido.rotulos {
            let oculto = (r.rango == 1 && distancia > 1300) || (r.rango == 2 && distancia > 700)
            if r.nodo.isHidden != oculto { r.nodo.isHidden = oculto }
        }
    }

    private func enfocar(_ st: Estacion) {
        objetivo = Escena3D.mundo(st.x, st.y)
        distancia = min(distancia, 480)
        colocarCamara(animado: true)
    }

    // MARK: - Estado

    private func suscribir() {
        modelo.$filtro.combineLatest(modelo.$verAlimentadoras)
            .sink { [weak self] filtro, ver in self?.aplicar(filtro: filtro, ver: ver) }
            .store(in: &suscripciones)

        modelo.$usuario
            .sink { [weak self] st in self?.marcarUsuario(st) }
            .store(in: &suscripciones)

        modelo.ordenes
            .sink { [weak self] orden in
                guard let self else { return }
                switch orden {
                case .acercar(let factor):
                    self.distancia /= Float(factor)
                    self.colocarCamara(animado: true)
                case .restablecer:
                    self.objetivo = simd_float3(0, 0, 0)
                    self.rumbo = 0
                    self.angulo = -0.95
                    self.distancia = 2400
                    self.colocarCamara(animado: true)
                case .enfocar(let st):
                    self.enfocar(st)
                }
            }
            .store(in: &suscripciones)
    }

    private func aplicar(filtro: String?, ver: Bool) {
        for g in contenido.grupos {
            let coincide = filtro.map { g.lineas.contains($0) } ?? true
            g.nodo.opacity = coincide ? 1 : 0.12
            g.nodo.isHidden = g.esAlimentadora && !ver
        }
    }

    private func marcarUsuario(_ st: Estacion?) {
        marcaUsuario.childNodes.forEach { $0.removeFromParentNode() }
        guard let st else { return }
        let azul = UIColor(hex: "#2563eb")

        let punta = SCNCone(topRadius: 11, bottomRadius: 0, height: 26)
        punta.materials = [Escena3D.material(azul)]
        let alfiler = SCNNode(geometry: punta)
        alfiler.simdPosition = Escena3D.mundo(st.x, st.y, altura: 80)
        let subir = SCNAction.moveBy(x: 0, y: 10, z: 0, duration: 0.7)
        subir.timingMode = .easeInEaseOut
        alfiler.runAction(.repeatForever(.sequence([subir, subir.reversed()])))
        marcaUsuario.addChildNode(alfiler)

        let cartel = Escena3D.cartel(Escena3D.placa("Estás aquí", fondo: azul, tinta: .white), alto: 22)
        cartel.simdPosition = Escena3D.mundo(st.x, st.y, altura: 120)
        marcaUsuario.addChildNode(cartel)
    }

    // MARK: - Gestos

    private func instalarGestos() {
        let mover = UIPanGestureRecognizer(target: self, action: #selector(desplazar(_:)))
        mover.maximumNumberOfTouches = 1
        let inclinar = UIPanGestureRecognizer(target: self, action: #selector(inclinarVista(_:)))
        inclinar.minimumNumberOfTouches = 2
        let pellizco = UIPinchGestureRecognizer(target: self, action: #selector(pellizcar(_:)))
        let rotacion = UIRotationGestureRecognizer(target: self, action: #selector(rotar(_:)))
        let toque = UITapGestureRecognizer(target: self, action: #selector(tocar(_:)))

        for g in [mover, inclinar, pellizco, rotacion, toque] as [UIGestureRecognizer] {
            g.delegate = self
            addGestureRecognizer(g)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func desplazar(_ g: UIPanGestureRecognizer) {
        window?.endEditing(true)
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        let alto = Float(max(bounds.height, 1))
        let porPunto = 2 * distancia * tan(25 * Float.pi / 180) / alto
        let derecha = simd_float3(cos(rumbo), 0, -sin(rumbo))
        let frente = simd_float3(-sin(rumbo), 0, -cos(rumbo))
        objetivo -= derecha * (Float(t.x) * porPunto)
        objetivo += frente * (Float(t.y) * porPunto / sin(-angulo))
        colocarCamara(animado: false)
    }

    @objc private func inclinarVista(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        g.setTranslation(.zero, in: self)
        angulo -= Float(t.y) * 0.006
        colocarCamara(animado: false)
    }

    @objc private func pellizcar(_ g: UIPinchGestureRecognizer) {
        distancia /= Float(max(g.scale, 0.01))
        g.scale = 1
        colocarCamara(animado: false)
    }

    @objc private func rotar(_ g: UIRotationGestureRecognizer) {
        rumbo += Float(g.rotation)
        g.rotation = 0
        colocarCamara(animado: false)
    }

    // MARK: - Selección (en coordenadas de pantalla)

    private func enPantalla(_ x: CGFloat, _ y: CGFloat) -> CGPoint? {
        let p = projectPoint(SCNVector3(Escena3D.mundo(x, y, altura: 6)))
        guard p.z > 0, p.z < 1 else { return nil }
        return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
    }

    @objc private func tocar(_ g: UITapGestureRecognizer) {
        window?.endEditing(true)
        let toque = g.location(in: self)

        var mejorEstacion: (Estacion, CGFloat)?
        for st in modelo.datos.estaciones where modelo.verAlimentadoras || !st.esAlimentadora {
            guard let p = enPantalla(st.x, st.y) else { continue }
            let d = hypot(p.x - toque.x, p.y - toque.y)
            if d < 28, d < (mejorEstacion?.1 ?? .greatestFiniteMagnitude) { mejorEstacion = (st, d) }
        }
        if let (st, _) = mejorEstacion {
            modelo.seleccion = .estacion(st, titular: nil, extra: nil)
            return
        }

        if modelo.verAlimentadoras {
            for r in modelo.datos.alimentadoras {
                for trazo in r.trazos {
                    for (a, b) in zip(trazo, trazo.dropFirst()) {
                        guard let p = enPantalla(a[0], a[1]), let q = enPantalla(b[0], b[1]) else { continue }
                        let vx = q.x - p.x, vy = q.y - p.y
                        let l2 = vx * vx + vy * vy
                        let t = l2 == 0 ? 0 : min(max(((toque.x - p.x) * vx + (toque.y - p.y) * vy) / l2, 0), 1)
                        if hypot(toque.x - (p.x + vx * t), toque.y - (p.y + vy * t)) < 16 {
                            modelo.seleccion = .ruta(r)
                            return
                        }
                    }
                }
            }
        }
        modelo.seleccion = nil
    }
}
