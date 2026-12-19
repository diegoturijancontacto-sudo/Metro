import SceneKit
import UIKit
import simd

/// Decoración: edificios, casas, naves, árboles y puntos de referencia.
/// Es determinista (misma ciudad en cada arranque) y se fusiona en pocas geometrías.
struct Ciudad {
    private struct Azar {
        var estado: UInt64 = 0x5055_4542_4c41
        mutating func siguiente() -> CGFloat {
            estado &+= 0x9E37_79B9_7F4A_7C15
            var z = estado
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return CGFloat(z >> 11) / CGFloat(UInt64(1) << 53)
        }
    }

    private let segmentos: [(CGPoint, CGPoint)]
    private let estaciones: [CGPoint]
    private let modoOscuro: Bool
    private var azar = Azar()
    private var reservas: [(CGPoint, CGFloat)] = []
    private var materiales: [String: SCNMaterial] = [:]
    private var geometrias: [String: SCNGeometry] = [:]
    private let raiz = SCNNode()
    private let ventanas = Ciudad.texturaVentanas()

    init(datos: Mapa, modoOscuro: Bool = false) {
        self.modoOscuro = modoOscuro
        let recorridos = datos.troncales.map { $0.puntos } + datos.alimentadoras.map { $0.puntos }
        segmentos = recorridos.flatMap { pts -> [(CGPoint, CGPoint)] in
            zip(pts, pts.dropFirst()).map { a, b in (CGPoint(x: a[0], y: a[1]), CGPoint(x: b[0], y: b[1])) }
        }
        estaciones = datos.estaciones.map { $0.punto }
    }

    func construir() -> SCNNode {
        var copia = self
        copia.levantar()
        return copia.raiz.flattenedClone()
    }

    private mutating func levantar() {
        // Primero los puntos de referencia, para reservar su espacio
        if let p = hueco(cerca: CGPoint(x: 850, y: 400), radio: 36) { catedral(p) }
        if let p = hueco(cerca: CGPoint(x: 470, y: 840), radio: 34) { rueda(p) }

        var y: CGFloat = 0
        while y <= 1440 {
            var x: CGFloat = 0
            while x <= 1900 {
                let p = CGPoint(x: x + (azar.siguiente() - 0.5) * 12, y: y + (azar.siguiente() - 0.5) * 12)
                if libre(p, radio: 19) { poblar(p) }
                x += 44
            }
            y += 44
        }
    }

    private mutating func poblar(_ p: CGPoint) {
        let suerte = azar.siguiente()
        if suerte < 0.14 {
            arbol(CGPoint(x: p.x - 8, y: p.y - 5))
            arbol(CGPoint(x: p.x + 7, y: p.y + 6))
            return
        }
        if suerte < 0.2 { return }

        let centroHistorico = CGRect(x: 745, y: 340, width: 205, height: 230).contains(p)
        let industrial = p.x < 700 && p.y < 160
        let torres = hypot(p.x - 540, p.y - 890) < 190

        if centroHistorico {
            edificio(p, lado: 30, alto: 18, muro: ["#f2c879", "#e59a7a", "#f3e2b3", "#a9c7c0"], techo: "#b4532a")
        } else if industrial {
            nave(p)
        } else if torres {
            let alto: CGFloat = azar.siguiente() < 0.5 ? 70 : 105
            edificio(p, lado: 22, alto: alto, muro: ["#8fb8d8", "#a7c4cf", "#c3cfe0"], techo: "#5d6b7d")
        } else if azar.siguiente() < 0.12 {
            edificio(p, lado: 24, alto: 52, muro: ["#d9d4c7", "#c9d3d9"], techo: "#8a8578")
        } else {
            let alto: CGFloat = azar.siguiente() < 0.6 ? 14 : 24
            edificio(p, lado: 24, alto: alto, muro: ["#efe6d2", "#e8cdb5", "#d5dfd0", "#d9d4c7"], techo: "#b9825f")
        }
    }

    // MARK: - Espacio libre

    private func libre(_ p: CGPoint, radio: CGFloat) -> Bool {
        if reservas.contains(where: { hypot($0.0.x - p.x, $0.0.y - p.y) < $0.1 + radio }) { return false }
        if estaciones.contains(where: { hypot($0.x - p.x, $0.y - p.y) < radio + 12 }) { return false }
        return !segmentos.contains { a, b in
            let vx = b.x - a.x, vy = b.y - a.y
            let l2 = vx * vx + vy * vy
            let t = l2 == 0 ? 0 : min(max(((p.x - a.x) * vx + (p.y - a.y) * vy) / l2, 0), 1)
            return hypot(p.x - (a.x + vx * t), p.y - (a.y + vy * t)) < radio + 6
        }
    }

    /// Busca en anillos el espacio libre más cercano al lugar deseado.
    private mutating func hueco(cerca c: CGPoint, radio: CGFloat) -> CGPoint? {
        for anillo in 0..<12 {
            for paso in 0..<16 {
                let a = CGFloat(paso) * .pi / 8
                let d = CGFloat(anillo) * 15
                let p = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d)
                if libre(p, radio: radio) {
                    reservas.append((p, radio))
                    return p
                }
            }
        }
        return nil
    }

    // MARK: - Piezas

    private mutating func material(_ hex: String) -> SCNMaterial {
        if let m = materiales[hex] { return m }
        let m = Escena3D.material(colorTematico(UIColor(hex: hex)))
        materiales[hex] = m
        return m
    }

    private func colorTematico(_ original: UIColor) -> UIColor {
        guard modoOscuro else { return original }
        var rojo: CGFloat = 0, verde: CGFloat = 0, azul: CGFloat = 0, alpha: CGFloat = 0
        original.getRed(&rojo, green: &verde, blue: &azul, alpha: &alpha)
        return UIColor(red: 0.12 + rojo * 0.34, green: 0.14 + verde * 0.34,
                       blue: 0.17 + azul * 0.34, alpha: alpha)
    }

    /// Muro con ventanas repetidas según el alto del edificio.
    private mutating func fachada(_ hex: String, pisos: Int) -> SCNMaterial {
        let clave = "\(hex)-\(pisos)"
        if let m = materiales[clave] { return m }
        let m = Escena3D.material(.white)
        m.diffuse.contents = ventanas
        m.multiply.contents = colorTematico(UIColor(hex: hex))
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        m.diffuse.contentsTransform = SCNMatrix4MakeScale(3, Float(pisos), 1)
        m.diffuse.mipFilter = .linear
        materiales[clave] = m
        return m
    }

    private static func texturaVentanas() -> UIImage {
        let tam = CGSize(width: 32, height: 32)
        let formato = UIGraphicsImageRendererFormat()
        formato.scale = 1
        formato.opaque = true
        return UIGraphicsImageRenderer(size: tam, format: formato).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: tam))
            UIColor(hex: "#5b7089").setFill()
            ctx.fill(CGRect(x: 9, y: 8, width: 14, height: 17))
        }
    }

    private func poner(_ g: SCNGeometry, en p: CGPoint, altura: CGFloat) {
        let n = SCNNode(geometry: g)
        n.simdPosition = Escena3D.mundo(p.x, p.y, altura: Float(altura))
        raiz.addChildNode(n)
    }

    private mutating func edificio(_ p: CGPoint, lado: CGFloat, alto: CGFloat, muro: [String], techo: String) {
        let hex = muro[min(Int(azar.siguiente() * CGFloat(muro.count)), muro.count - 1)]
        let clave = "caja-\(hex)-\(techo)-\(lado)-\(alto)"
        let geometria: SCNGeometry
        if let g = geometrias[clave] {
            geometria = g
        } else {
            let caja = SCNBox(width: lado, height: alto, length: lado, chamferRadius: 0)
            let pared = fachada(hex, pisos: max(1, Int(alto / 9)))
            let cubierta = material(techo)
            caja.materials = [pared, pared, pared, pared, cubierta, cubierta]
            geometrias[clave] = caja
            geometria = caja
        }
        poner(geometria, en: p, altura: alto / 2)
    }

    private mutating func nave(_ p: CGPoint) {
        let cuerpo = SCNBox(width: 34, height: 14, length: 28, chamferRadius: 0)
        cuerpo.materials = [material("#c5c9cc")]
        poner(cuerpo, en: p, altura: 7)
        let techo = SCNCylinder(radius: 9, height: 34)
        techo.radialSegmentCount = 10
        techo.materials = [material("#8d9aa3")]
        let n = SCNNode(geometry: techo)
        n.simdPosition = Escena3D.mundo(p.x, p.y, altura: 13)
        n.simdEulerAngles = simd_float3(0, 0, .pi / 2)
        raiz.addChildNode(n)
        if azar.siguiente() < 0.3 {
            let chimenea = SCNCylinder(radius: 3, height: 38)
            chimenea.radialSegmentCount = 8
            chimenea.materials = [material("#b55d48")]
            poner(chimenea, en: CGPoint(x: p.x + 12, y: p.y - 9), altura: 19)
        }
    }

    private mutating func arbol(_ p: CGPoint) {
        let tronco = SCNCylinder(radius: 1.5, height: 8)
        tronco.radialSegmentCount = 6
        tronco.materials = [material("#8b6a4a")]
        poner(tronco, en: p, altura: 4)
        let copa = SCNSphere(radius: 7)
        copa.segmentCount = 8
        copa.materials = [material("#6ea766")]
        poner(copa, en: p, altura: 12)
    }

    private mutating func catedral(_ p: CGPoint) {
        let nave = SCNBox(width: 34, height: 26, length: 46, chamferRadius: 0)
        nave.materials = [material("#b9b2a6")]
        poner(nave, en: p, altura: 13)

        let cupula = SCNSphere(radius: 12)
        cupula.segmentCount = 16
        cupula.materials = [material("#d9a441")]
        poner(cupula, en: CGPoint(x: p.x, y: p.y - 6), altura: 28)

        for lado: CGFloat in [-13, 13] {
            let torre = SCNBox(width: 10, height: 62, length: 10, chamferRadius: 0)
            torre.materials = [material("#a8a095")]
            poner(torre, en: CGPoint(x: p.x + lado, y: p.y + 20), altura: 31)
            let remate = SCNPyramid(width: 12, height: 14, length: 12)
            remate.materials = [material("#b4532a")]
            poner(remate, en: CGPoint(x: p.x + lado, y: p.y + 20), altura: 62)
        }
    }

    private mutating func rueda(_ p: CGPoint) {
        let aro = SCNTorus(ringRadius: 34, pipeRadius: 2)
        aro.materials = [material("#e8ecf1")]
        let n = SCNNode(geometry: aro)
        n.simdPosition = Escena3D.mundo(p.x, p.y, altura: 40)
        n.simdEulerAngles = simd_float3(.pi / 2, 0, 0)
        raiz.addChildNode(n)

        for i in 0..<8 {
            let angulo = Float(i) * .pi / 8
            let rayo = SCNBox(width: 68, height: 1, length: 1, chamferRadius: 0)
            rayo.materials = [material("#aab4c0")]
            let r = SCNNode(geometry: rayo)
            r.simdPosition = Escena3D.mundo(p.x, p.y, altura: 40)
            r.simdEulerAngles = simd_float3(0, 0, angulo)
            raiz.addChildNode(r)
        }
        for lado: CGFloat in [-10, 10] {
            let pata = SCNBox(width: 3, height: 40, length: 3, chamferRadius: 0)
            pata.materials = [material("#7d8896")]
            poner(pata, en: CGPoint(x: p.x + lado, y: p.y + 4), altura: 20)
        }
    }
}
