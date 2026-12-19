import SceneKit
import UIKit
import simd

/// Nodos de la escena que cambian según filtros y distancia de la cámara.
struct Escena3D {
    struct Grupo {
        let lineas: [String]
        let esAlimentadora: Bool
        let nodo: SCNNode
    }
    struct Rotulo {
        /// 0 = siempre visible, 1 = distancia media, 2 = solo de cerca
        let rango: Int
        let nodo: SCNNode
    }
    let escena = SCNScene()
    var grupos: [Grupo] = []
    var rotulos: [Rotulo] = []
    let modoOscuro: Bool

    /// Coordenadas del mapa 2D -> suelo del mundo 3D (centrado en el origen).
    static func mundo(_ x: CGFloat, _ y: CGFloat, altura: Float = 0) -> simd_float3 {
        simd_float3(Float(x) - 960, altura, Float(y) - 740)
    }

    init(datos: Mapa, modoOscuro: Bool = false) {
        self.modoOscuro = modoOscuro
        let raiz = escena.rootNode
        escena.background.contents = UIColor(hex: modoOscuro ? "#11151c" : "#cfe3f2")
        agregarLuces(a: raiz)

        let suelo = SCNPlane(width: 3400, height: 2900)
        suelo.materials = [Self.material(UIColor(hex: modoOscuro ? "#20252e" : "#ebe8dc"))]
        let nodoSuelo = SCNNode(geometry: suelo)
        nodoSuelo.simdEulerAngles = simd_float3(-.pi / 2, 0, 0)
        nodoSuelo.simdPosition = simd_float3(0, -0.5, 0)
        raiz.addChildNode(nodoSuelo)

        let colores = Dictionary(uniqueKeysWithValues: datos.lineas.map { ($0.id, UIColor(hex: $0.color)) })
        let rutas = Dictionary(uniqueKeysWithValues: datos.alimentadoras.map { ($0.id, UIColor(hex: $0.color)) })

        for r in datos.alimentadoras {
            let nodo = SCNNode()
            for trazo in r.trazos {
                nodo.addChildNode(Self.cinta(trazo, ancho: 4, alto: 2.5, color: UIColor(hex: r.color)))
            }
            raiz.addChildNode(nodo)
            grupos.append(Grupo(lineas: [r.linea], esAlimentadora: true, nodo: nodo))
        }
        for t in datos.troncales {
            let nodo = Self.cinta(t.puntos, ancho: t.ancho + 1, alto: 6, color: colores[t.linea] ?? .darkGray)
            raiz.addChildNode(nodo)
            grupos.append(Grupo(lineas: [t.linea], esAlimentadora: false, nodo: nodo))
        }

        for st in datos.estaciones {
            let grupo = SCNNode()
            let principal = colores[st.lineas[0]] ?? .darkGray
            agregarEstacion(st, color: principal, colorRuta: st.alimentadoras.first.flatMap { rutas[$0] }, a: grupo)
            agregarRotulo(st, color: principal, a: grupo)
            agregarIconos(st, colores: colores, a: grupo)
            raiz.addChildNode(grupo)
            grupos.append(Grupo(lineas: st.lineas, esAlimentadora: st.esAlimentadora, nodo: grupo))
        }

        raiz.addChildNode(Ciudad(datos: datos, modoOscuro: modoOscuro).construir())
    }

    private func agregarLuces(a raiz: SCNNode) {
        let ambiente = SCNNode()
        ambiente.light = SCNLight()
        ambiente.light?.type = .ambient
        ambiente.light?.intensity = 620
        raiz.addChildNode(ambiente)

        let sol = SCNNode()
        sol.light = SCNLight()
        sol.light?.type = .directional
        sol.light?.intensity = 550
        sol.simdEulerAngles = simd_float3(-.pi / 3.2, .pi / 5, 0)
        raiz.addChildNode(sol)
    }

    static func material(_ color: UIColor) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = color
        m.lightingModel = .lambert
        return m
    }

    /// Recorrido como barras elevadas con uniones redondas, fusionado en un solo nodo.
    private static func cinta(_ puntos: [[CGFloat]], ancho: CGFloat, alto: CGFloat, color: UIColor) -> SCNNode {
        let mat = material(color)
        let base = SCNNode()
        let y = Float(alto / 2)

        let union = SCNCylinder(radius: ancho / 2, height: alto)
        union.radialSegmentCount = 12
        union.materials = [mat]
        for p in puntos {
            let n = SCNNode(geometry: union)
            n.simdPosition = mundo(p[0], p[1], altura: y)
            base.addChildNode(n)
        }
        for (a, b) in zip(puntos, puntos.dropFirst()) {
            let dx = b[0] - a[0], dy = b[1] - a[1]
            let largo = hypot(dx, dy)
            guard largo > 0.1 else { continue }
            let caja = SCNBox(width: largo, height: alto, length: ancho, chamferRadius: 0)
            caja.materials = [mat]
            let n = SCNNode(geometry: caja)
            n.simdPosition = mundo((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, altura: y)
            n.simdEulerAngles = simd_float3(0, -Float(atan2(dy, dx)), 0)
            base.addChildNode(n)
        }
        return base.flattenedClone()
    }

    private func agregarEstacion(_ st: Estacion, color: UIColor, colorRuta: UIColor?, a grupo: SCNNode) {
        let radio: CGFloat
        let alto: CGFloat
        var borde = color
        switch st.tipo {
        case "interchange": radio = 12; alto = 16; borde = UIColor(hex: "#18181b")
        case "terminal": radio = 11; alto = 15
        case "feeder-transfer": radio = 8; alto = 12
        case "feeder-hub": radio = 6.5; alto = 7; borde = UIColor(hex: "#18181b")
        case "feeder-terminal": radio = 5; alto = 6; borde = colorRuta ?? color
        default: radio = 6.5; alto = 10
        }

        let aro = SCNCylinder(radius: radio, height: alto)
        aro.radialSegmentCount = 18
        aro.materials = [Self.material(borde)]
        let nodoAro = SCNNode(geometry: aro)
        nodoAro.simdPosition = Self.mundo(st.x, st.y, altura: Float(alto / 2))
        grupo.addChildNode(nodoAro)

        let tapa = SCNCylinder(radius: radio * 0.6, height: 1.2)
        tapa.radialSegmentCount = 18
        tapa.materials = [Self.material(UIColor(hex: modoOscuro ? "#d9e0e9" : "#ffffff"))]
        let nodoTapa = SCNNode(geometry: tapa)
        nodoTapa.simdPosition = Self.mundo(st.x, st.y, altura: Float(alto) + 0.6)
        grupo.addChildNode(nodoTapa)
    }

    /// Plano que siempre mira a la cámara y no queda oculto tras los edificios.
    static func cartel(_ imagen: UIImage, alto: CGFloat) -> SCNNode {
        let plano = SCNPlane(width: alto * imagen.size.width / imagen.size.height, height: alto)
        let m = SCNMaterial()
        m.diffuse.contents = imagen
        m.lightingModel = .constant
        m.isDoubleSided = true
        m.readsFromDepthBuffer = false
        m.writesToDepthBuffer = false
        plano.materials = [m]
        let nodo = SCNNode(geometry: plano)
        nodo.constraints = [SCNBillboardConstraint()]
        nodo.renderingOrder = 100
        return nodo
    }

    static func placa(_ texto: String, fondo: UIColor, tinta: UIColor) -> UIImage {
        let atributos: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 13, weight: .heavy), .foregroundColor: tinta
        ]
        let medida = (texto as NSString).size(withAttributes: atributos)
        let tam = CGSize(width: ceil(medida.width) + 14, height: ceil(medida.height) + 6)
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 3
        formato.opaque = false
        return UIGraphicsImageRenderer(size: tam, format: formato).image { _ in
            fondo.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: tam), cornerRadius: 6).fill()
            (texto as NSString).draw(at: CGPoint(x: 7, y: 3), withAttributes: atributos)
        }
    }

    private mutating func agregarRotulo(_ st: Estacion, color: UIColor, a grupo: SCNNode) {
        let rango: Int
        var fondo = UIColor(hex: modoOscuro ? "#303640" : "#ffffff").withAlphaComponent(0.95)
        var tinta = UIColor(hex: modoOscuro ? "#f0f2f6" : "#18181b")
        switch st.tipo {
        case "terminal": rango = 0; fondo = color; tinta = .white
        case "interchange": rango = 0
        case "feeder-transfer", "feeder-hub": rango = 1
        default: rango = 2
        }
        let nodo = Self.cartel(Self.placa(st.nombre, fondo: fondo, tinta: tinta), alto: rango == 0 ? 20 : 15)
        nodo.simdPosition = Self.mundo(st.x, st.y, altura: rango == 0 ? 34 : 26)
        grupo.addChildNode(nodo)
        rotulos.append(Rotulo(rango: rango, nodo: nodo))
    }

    private mutating func agregarIconos(_ st: Estacion, colores: [String: UIColor], a grupo: SCNNode) {
        let paso: Float = 20
        var x = -Float(max(0, st.iconos.count - 1)) * paso / 2
        for icono in st.iconos {
            guard let foto = Iconos.imagen(icono.archivo) else { continue }
            let marco = CGRect(x: 0, y: 0, width: 48, height: 48)
            let imagen = UIGraphicsImageRenderer(size: marco.size).image { _ in
                UIColor(hex: modoOscuro ? "#303640" : "#ffffff").setFill()
                UIBezierPath(roundedRect: marco, cornerRadius: 10).fill()
                foto.draw(in: marco.insetBy(dx: 5, dy: 5))
                (colores[icono.linea] ?? .darkGray).setStroke()
                let borde = UIBezierPath(roundedRect: marco.insetBy(dx: 2, dy: 2), cornerRadius: 9)
                borde.lineWidth = 4
                borde.stroke()
            }
            // El desplazamiento va en un nodo hijo para que gire junto con la cámara.
            let nodo = Self.cartel(imagen, alto: 18)
            nodo.simdPosition = Self.mundo(st.x, st.y, altura: 54)
            nodo.pivot = SCNMatrix4MakeTranslation(-x, 0, 0)
            grupo.addChildNode(nodo)
            rotulos.append(Rotulo(rango: 2, nodo: nodo))
            x += paso
        }
    }
}
