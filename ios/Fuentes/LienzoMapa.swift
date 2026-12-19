import SwiftUI
import UIKit
import Combine

struct VistaMapa: UIViewRepresentable {
    let modelo: Modelo
    let reportes: [ReporteParada]
    let modoOscuro: Bool
    func makeUIView(context: Context) -> LienzoMapa { LienzoMapa(modelo: modelo, modoOscuro: modoOscuro) }
    func updateUIView(_ uiView: LienzoMapa, context: Context) {
        uiView.actualizarTema(oscuro: modoOscuro)
        uiView.actualizarReportes(reportes)
    }
}

/// Mapa nativo: todo son capas de Core Animation, así que al arrastrar o pellizcar
/// trabaja la GPU y no se redibuja nada. La nitidez se ajusta al terminar el gesto.
final class LienzoMapa: UIScrollView, UIScrollViewDelegate {
    private static let tamano = CGSize(width: 1920, height: 1480)

    private let modelo: Modelo
    private let contenido = UIView(frame: CGRect(origin: .zero, size: LienzoMapa.tamano))
    private var suscripciones = Set<AnyCancellable>()

    private struct Elemento {
        let lineas: [String]
        let esAlimentadora: Bool
        let capa: CALayer
    }
    private struct Etiqueta {
        let tipo: String
        let punto: CGPoint
        let soporte: CALayer
        let texto: CapaTexto
    }
    private var elementos: [Elemento] = []
    private var etiquetas: [Etiqueta] = []
    private var formas: [CAShapeLayer] = []
    private let capaUsuario = CALayer()
    private let capaReportes = CALayer()
    private var modoOscuro: Bool
    private var reportes: [ReporteParada] = []

    private var tamanoPrevio = CGSize.zero
    private var escalaBase: CGFloat = 1
    private var ultimaK: CGFloat = 0
    private var ultimoNivel = -1
    private var verAlimentadoras = true
    private var filtro: String?

    init(modelo: Modelo, modoOscuro: Bool) {
        self.modelo = modelo
        self.modoOscuro = modoOscuro
        super.init(frame: .zero)
        delegate = self
        backgroundColor = Self.fondoCuadriculado(oscuro: modoOscuro)
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        scrollsToTop = false
        bouncesZoom = true
        addSubview(contenido)
        contentSize = Self.tamano

        construir()

        let toque = UITapGestureRecognizer(target: self, action: #selector(tocar(_:)))
        addGestureRecognizer(toque)
        let doble = UITapGestureRecognizer(target: self, action: #selector(dobleToque(_:)))
        doble.numberOfTapsRequired = 2
        addGestureRecognizer(doble)

        suscribir()
    }

    required init?(coder: NSCoder) { fatalError("No se usa") }

    // MARK: - Construcción (una sola vez)

    private func color(_ linea: String) -> UIColor {
        UIColor(hex: modelo.lineas[linea]?.color ?? "#18181b")
    }

    private func trazado(_ puntos: [[CGFloat]]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: puntos.map { CGPoint(x: $0[0], y: $0[1]) })
        return p
    }

    private func forma(_ path: CGPath, trazo: UIColor?, ancho: CGFloat, relleno: UIColor? = nil) -> CAShapeLayer {
        let c = CAShapeLayer()
        c.path = path
        c.strokeColor = trazo?.cgColor
        c.fillColor = relleno?.cgColor
        c.lineWidth = ancho
        c.lineCap = .round
        c.lineJoin = .round
        formas.append(c)
        return c
    }

    private func circulo(_ centro: CGPoint, radio: CGFloat, borde: UIColor, ancho: CGFloat) -> CAShapeLayer {
        let rect = CGRect(x: centro.x - radio, y: centro.y - radio, width: radio * 2, height: radio * 2)
        return forma(CGPath(ellipseIn: rect, transform: nil), trazo: borde, ancho: ancho, relleno: colorInterior)
    }

    private var colorInterior: UIColor { UIColor(hex: modoOscuro ? "#252a33" : "#ffffff") }
    private var colorHalo: UIColor { UIColor(hex: modoOscuro ? "#171a20" : "#faf9f5") }

    private func construir() {
        let fondo = colorHalo

        // Referencia del Centro Histórico
        let rect = CGPath(roundedRect: CGRect(x: 745, y: 340, width: 205, height: 230), cornerWidth: 16, cornerHeight: 16, transform: nil)
        let centro = forma(rect, trazo: UIColor(hex: modoOscuro ? "#8c7135" : "#fcd34d").withAlphaComponent(0.6), ancho: 1.5,
                           relleno: UIColor(hex: modoOscuro ? "#302b20" : "#fef3c7").withAlphaComponent(0.35))
        centro.lineDashPattern = [6, 4]
        contenido.layer.addSublayer(centro)
        let rotulo = CapaTexto(texto: "CENTRO HISTÓRICO", fuente: .systemFont(ofSize: 10, weight: .heavy),
                               color: UIColor(hex: modoOscuro ? "#f1c66e" : "#b45309"))
        rotulo.colocar(en: CGPoint(x: 848, y: 558), ancla: 0.5)
        contenido.layer.addSublayer(rotulo)

        for r in modelo.datos.alimentadoras {
            let grupo = CALayer()
            for trazo in r.trazos {
                let path = trazado(trazo)
                grupo.addSublayer(forma(path, trazo: fondo, ancho: 6))
                grupo.addSublayer(forma(path, trazo: UIColor(hex: r.color), ancho: 3))
            }
            contenido.layer.addSublayer(grupo)
            elementos.append(Elemento(lineas: [r.linea], esAlimentadora: true, capa: grupo))
        }

        for t in modelo.datos.troncales {
            let grupo = CALayer()
            let path = trazado(t.puntos)
            grupo.addSublayer(forma(path, trazo: fondo, ancho: t.ancho + 4.5))
            grupo.addSublayer(forma(path, trazo: color(t.linea), ancho: t.ancho))
            contenido.layer.addSublayer(grupo)
            elementos.append(Elemento(lineas: [t.linea], esAlimentadora: false, capa: grupo))
        }

        let capaEstaciones = CALayer()
        let capaEtiquetas = CALayer()
        contenido.layer.addSublayer(capaEstaciones)
        contenido.layer.addSublayer(capaEtiquetas)
        contenido.layer.addSublayer(capaUsuario)
        contenido.layer.addSublayer(capaReportes)

        for st in modelo.datos.estaciones {
            let grupo = CALayer()
            grupo.addSublayer(marcador(st))
            agregarIconos(st, a: grupo)
            capaEstaciones.addSublayer(grupo)
            elementos.append(Elemento(lineas: st.lineas, esAlimentadora: st.esAlimentadora, capa: grupo))

            let etiqueta = crearEtiqueta(st)
            capaEtiquetas.addSublayer(etiqueta.soporte)
            etiquetas.append(etiqueta)
            elementos.append(Elemento(lineas: st.lineas, esAlimentadora: st.esAlimentadora, capa: etiqueta.soporte))
        }
    }

    func actualizarReportes(_ reportes: [ReporteParada]) {
        self.reportes = reportes
        capaReportes.sublayers?.forEach { $0.removeFromSuperlayer() }
        let agrupados = Dictionary(grouping: reportes, by: \.estacionID)
        for (id, lista) in agrupados {
            guard let estacion = modelo.datos.estaciones.first(where: { $0.id == id }) else { continue }
            let punto = CGPoint(x: estacion.x + 13, y: estacion.y - 15)
            let badge = CAShapeLayer()
            badge.path = CGPath(ellipseIn: CGRect(x: -12, y: -12, width: 24, height: 24), transform: nil)
            badge.position = punto
            badge.fillColor = UIColor.systemRed.cgColor
            badge.strokeColor = colorInterior.cgColor
            badge.lineWidth = 2
            capaReportes.addSublayer(badge)
            let texto = CATextLayer()
            texto.string = lista.count > 1 ? "\(lista.count)" : "!"
            texto.fontSize = 14
            texto.font = UIFont.boldSystemFont(ofSize: 14)
            texto.foregroundColor = UIColor.white.cgColor
            texto.alignmentMode = .center
            texto.contentsScale = UIScreen.main.scale
            texto.frame = CGRect(x: punto.x - 9, y: punto.y - 9, width: 18, height: 18)
            capaReportes.addSublayer(texto)
        }
    }

    private func marcador(_ st: Estacion) -> CAShapeLayer {
        let principal = color(st.lineas[0])
        let oscuro = UIColor(hex: "#18181b")
        switch st.tipo {
        case "interchange":
            return circulo(st.punto, radio: 9.5, borde: oscuro, ancho: 4)
        case "terminal":
            return circulo(st.punto, radio: 8, borde: st.lineas.count > 1 ? oscuro : principal, ancho: 4.5)
        case "feeder-transfer":
            return circulo(st.punto, radio: 6.2, borde: principal, ancho: 3.2)
        case "feeder-hub":
            return circulo(st.punto, radio: 5.2, borde: oscuro, ancho: 2.5)
        case "feeder-terminal":
            let propio = st.alimentadoras.first.flatMap { modelo.rutas[$0] }.map { UIColor(hex: $0.color) }
            return circulo(st.punto, radio: 3.8, borde: propio ?? principal, ancho: 2.4)
        default:
            let p = CGMutablePath()
            p.move(to: st.punto)
            p.addLine(to: CGPoint(x: st.x + st.marcaDX, y: st.y + st.marcaDY))
            return forma(p, trazo: principal, ancho: 4.5)
        }
    }

    private func agregarIconos(_ st: Estacion, a grupo: CALayer) {
        let lado: CGFloat = 16, paso: CGFloat = 18
        let total = CGFloat(st.iconos.count) * lado + CGFloat(max(0, st.iconos.count - 1)) * 2
        var x = st.x + st.iconoDX - total / 2
        let y = st.y + st.iconoDY - lado / 2
        for icono in st.iconos {
            guard let imagen = Iconos.imagen(icono.archivo) else { continue }
            let marco = CALayer()
            marco.frame = CGRect(x: x - 1.5, y: y - 1.5, width: lado + 3, height: lado + 3)
            marco.backgroundColor = colorInterior.cgColor
            marco.borderColor = color(icono.linea).cgColor
            marco.borderWidth = 1.4
            marco.cornerRadius = 4
            let foto = CALayer()
            foto.frame = CGRect(x: 1.5, y: 1.5, width: lado, height: lado)
            foto.contents = imagen.cgImage
            foto.contentsGravity = .resizeAspect
            foto.minificationFilter = .trilinear
            marco.addSublayer(foto)
            grupo.addSublayer(marco)
            x += paso
        }
    }

    private func crearEtiqueta(_ st: Estacion) -> Etiqueta {
        let e = st.etiqueta
        let ancla: CGFloat = e.ancla == "start" ? 0 : (e.ancla == "end" ? 1 : 0.5)
        let soporte = CALayer()
        soporte.position = st.punto
        let texto: CapaTexto

        if e.estilo == "terminal" {
            let fondo = st.lineas.count > 1 ? UIColor(hex: "#18181b") : color(st.lineas[0])
            texto = CapaTexto(texto: st.nombre, fuente: .systemFont(ofSize: 11.5, weight: .heavy),
                              color: .white, fondo: fondo)
            let w = texto.bounds.width
            var x = e.dx - w / 2
            if ancla == 0 { x = e.dx - 4 }
            if ancla == 1 { x = e.dx - w + 4 }
            texto.anchorPoint = .zero
            texto.position = CGPoint(x: x, y: e.dy - 13)
        } else {
            let fuente: UIFont
            var tinta = UIColor(hex: modoOscuro ? "#e2e6ed" : "#1f2937")
            switch e.estilo {
            case "mayor": fuente = .systemFont(ofSize: 12.5, weight: .heavy); tinta = UIColor(hex: modoOscuro ? "#f6f7f9" : "#09090b")
            case "nodo": fuente = .systemFont(ofSize: 9.5, weight: .heavy)
            case "alimentadora": fuente = .systemFont(ofSize: 9.5, weight: .bold)
            default: fuente = .systemFont(ofSize: 11, weight: .semibold)
            }
            texto = CapaTexto(texto: st.nombre, fuente: fuente, color: tinta, halo: colorHalo)
            texto.colocar(en: CGPoint(x: e.dx, y: e.dy), ancla: ancla)
            texto.setAffineTransform(CGAffineTransform(rotationAngle: e.rotacion * .pi / 180))
        }
        soporte.addSublayer(texto)
        return Etiqueta(tipo: st.tipo, punto: st.punto, soporte: soporte, texto: texto)
    }

    private static func fondoCuadriculado(oscuro: Bool) -> UIColor {
        let lado: CGFloat = 40
        let imagen = UIGraphicsImageRenderer(size: CGSize(width: lado, height: lado)).image { ctx in
            UIColor(hex: oscuro ? "#171a20" : "#faf9f5").setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: lado, height: lado))
            (oscuro ? UIColor.white : UIColor.black).withAlphaComponent(oscuro ? 0.035 : 0.03).setFill()
            ctx.fill(CGRect(x: lado - 1, y: 0, width: 1, height: lado))
            ctx.fill(CGRect(x: 0, y: lado - 1, width: lado, height: 1))
        }
        return UIColor(patternImage: imagen)
    }

    func actualizarTema(oscuro: Bool) {
        guard modoOscuro != oscuro else { return }
        let desplazamiento = contentOffset
        let escala = zoomScale
        modoOscuro = oscuro
        backgroundColor = Self.fondoCuadriculado(oscuro: oscuro)
        contenido.layer.sublayers?.forEach { $0.removeFromSuperlayer() }
        elementos.removeAll(); etiquetas.removeAll(); formas.removeAll()
        construir()
        aplicar(filtro: filtro, ver: verAlimentadoras)
        marcarUsuario(modelo.usuario)
        actualizarReportes(reportes)
        setZoomScale(escala, animated: false)
        contentOffset = desplazamiento
        afinar()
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
            .sink { [weak self] orden in self?.ejecutar(orden) }
            .store(in: &suscripciones)
    }

    private func aplicar(filtro: String?, ver: Bool) {
        self.filtro = filtro
        verAlimentadoras = ver
        for e in elementos {
            e.capa.opacity = filtro.map { e.lineas.contains($0) } ?? true ? 1 : 0.12
            if e.esAlimentadora { e.capa.isHidden = !ver }
        }
        ultimaK = 0
        actualizarEtiquetas()
    }

    private func actualizarEtiquetas() {
        let ppu = zoomScale
        let k = min(max(0.95 / ppu, 1), 2)
        let nivel = ppu < 0.45 ? 0 : (ppu < 0.55 ? 1 : 2)
        guard abs(k - ultimaK) > 0.01 || nivel != ultimoNivel else { return }
        ultimaK = k
        ultimoNivel = nivel

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (e, st) in zip(etiquetas, modelo.datos.estaciones) {
            e.soporte.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
            e.soporte.isHidden = (st.esAlimentadora && !verAlimentadoras)
                || (nivel == 0 && e.tipo == "regular")
                || (nivel < 2 && e.tipo == "feeder-terminal")
        }
        CATransaction.commit()
    }

    /// Re-rasteriza a la resolución del zoom actual; el texto solo si está en pantalla.
    private func afinar() {
        let pantalla = window?.screen.scale ?? traitCollection.displayScale
        let escala = min(max(pantalla * zoomScale, 1), 12)
        let visible = convert(bounds, to: contenido).insetBy(dx: -80, dy: -80)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for f in formas where abs(f.contentsScale - escala) > 0.25 {
            f.contentsScale = escala
        }
        for e in etiquetas where !e.soporte.isHidden && visible.contains(e.punto) {
            e.texto.ajustar(escala: escala * ultimaK)
        }
        for case let t as CapaTexto in contenido.layer.sublayers ?? [] {
            t.ajustar(escala: escala)
        }
        CATransaction.commit()
    }

    // MARK: - Cámara

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0, bounds.size != tamanoPrevio else { return }
        let primeraVez = tamanoPrevio == .zero
        let centroPrevio = CGPoint(x: (contentOffset.x + tamanoPrevio.width / 2) / zoomScale,
                                   y: (contentOffset.y + tamanoPrevio.height / 2) / zoomScale)
        tamanoPrevio = bounds.size
        escalaBase = min(bounds.width / Self.tamano.width, bounds.height / Self.tamano.height)
        minimumZoomScale = escalaBase * 0.55
        maximumZoomScale = escalaBase * 9
        // Permite centrar cualquier punto del mapa en la pantalla
        contentInset = UIEdgeInsets(top: bounds.height / 2, left: bounds.width / 2,
                                    bottom: bounds.height / 2, right: bounds.width / 2)
        if primeraVez {
            vistaInicial()
        } else {
            mover(a: centroPrevio, zoom: zoomScale, animado: false)
        }
    }

    private func vistaInicial() {
        if bounds.width >= 768 {
            mover(a: CGPoint(x: 960, y: 740), zoom: escalaBase, animado: false)
        } else {
            let unidades = max(380, min(560, bounds.width * 1.25))
            mover(a: CGPoint(x: 840, y: 560), zoom: bounds.width / unidades, animado: false)
        }
    }

    /// `altura` indica en qué fracción vertical de la pantalla queda el punto.
    private func mover(a punto: CGPoint, zoom: CGFloat, altura: CGFloat = 0.5, animado: Bool) {
        let z = min(max(zoom, minimumZoomScale), maximumZoomScale)
        let cambios = {
            self.zoomScale = z
            self.contentOffset = CGPoint(x: punto.x * z - self.bounds.width / 2,
                                         y: punto.y * z - self.bounds.height * altura)
        }
        let fin = {
            self.actualizarEtiquetas()
            self.afinar()
        }
        if animado {
            UIView.animate(withDuration: 0.35, delay: 0, options: [.curveEaseOut, .allowUserInteraction],
                           animations: cambios) { _ in fin() }
        } else {
            cambios()
            fin()
        }
    }

    private var centroVisible: CGPoint {
        CGPoint(x: (contentOffset.x + bounds.width / 2) / zoomScale,
                y: (contentOffset.y + bounds.height / 2) / zoomScale)
    }

    private func ejecutar(_ orden: Orden) {
        switch orden {
        case .acercar(let factor):
            mover(a: centroVisible, zoom: zoomScale * factor, animado: true)
        case .restablecer:
            mover(a: CGPoint(x: 960, y: 740), zoom: escalaBase, animado: true)
        case .enfocar(let st):
            let minimo: CGFloat = bounds.width < 768 ? 3.2 : 1.8
            mover(a: st.punto, zoom: max(zoomScale, escalaBase * minimo), altura: 0.42, animado: true)
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { contenido }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { actualizarEtiquetas() }
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { afinar() }
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { afinar() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { afinar() }
    }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { window?.endEditing(true) }

    // MARK: - Toques

    private func estacion(en p: CGPoint) -> Estacion? {
        let radio = max(14, 22 / zoomScale)
        return modelo.datos.estaciones
            .filter { verAlimentadoras || !$0.esAlimentadora }
            .map { ($0, hypot($0.x - p.x, $0.y - p.y)) }
            .filter { $0.1 <= radio }
            .min { $0.1 < $1.1 }?.0
    }

    private func ruta(en p: CGPoint) -> Ruta? {
        guard verAlimentadoras else { return nil }
        let tolerancia = max(5, 14 / zoomScale)
        func distancia(_ r: Ruta) -> CGFloat {
            r.trazos.flatMap { trazo in
                zip(trazo, trazo.dropFirst()).map { a, b in
                    let vx = b[0] - a[0], vy = b[1] - a[1]
                    let l2 = vx * vx + vy * vy
                    let t = l2 == 0 ? 0 : min(max(((p.x - a[0]) * vx + (p.y - a[1]) * vy) / l2, 0), 1)
                    return hypot(p.x - (a[0] + vx * t), p.y - (a[1] + vy * t))
                }
            }.min() ?? .greatestFiniteMagnitude
        }
        return modelo.datos.alimentadoras
            .map { ($0, distancia($0)) }
            .filter { $0.1 <= tolerancia }
            .min { $0.1 < $1.1 }?.0
    }

    @objc private func tocar(_ g: UITapGestureRecognizer) {
        window?.endEditing(true)
        let p = g.location(in: contenido)
        if let st = estacion(en: p) {
            modelo.seleccion = .estacion(st, titular: nil, extra: nil)
        } else if let r = ruta(en: p) {
            modelo.seleccion = .ruta(r)
        } else {
            modelo.seleccion = nil
        }
    }

    @objc private func dobleToque(_ g: UITapGestureRecognizer) {
        let p = g.location(in: contenido)
        guard estacion(en: p) == nil else { return }
        let factor: CGFloat = zoomScale > escalaBase * 3 ? 1 / 2.4 : 2.4
        mover(a: p, zoom: zoomScale * factor, animado: true)
    }

    // MARK: - "Estás aquí"

    private func marcarUsuario(_ st: Estacion?) {
        capaUsuario.sublayers?.forEach { $0.removeFromSuperlayer() }
        guard let st else { return }
        let azul = UIColor(hex: "#2563eb")

        let pulso = CAShapeLayer()
        pulso.path = CGPath(ellipseIn: CGRect(x: -16, y: -16, width: 32, height: 32), transform: nil)
        pulso.fillColor = azul.withAlphaComponent(0.35).cgColor
        pulso.position = st.punto
        let escala = CABasicAnimation(keyPath: "transform.scale")
        escala.fromValue = 0.9
        escala.toValue = 2.1
        let opacidad = CABasicAnimation(keyPath: "opacity")
        opacidad.fromValue = 1
        opacidad.toValue = 0
        let animacion = CAAnimationGroup()
        animacion.animations = [escala, opacidad]
        animacion.duration = 2.2
        animacion.repeatCount = .infinity
        animacion.isRemovedOnCompletion = false
        pulso.add(animacion, forKey: "pulso")

        let anillo = CAShapeLayer()
        anillo.path = CGPath(ellipseIn: CGRect(x: st.x - 15, y: st.y - 15, width: 30, height: 30), transform: nil)
        anillo.fillColor = nil
        anillo.strokeColor = azul.cgColor
        anillo.lineWidth = 4

        let texto = CapaTexto(texto: "Estás aquí", fuente: .systemFont(ofSize: 11, weight: .heavy), color: .white, fondo: azul)
        texto.position = CGPoint(x: st.x, y: st.y - 34)
        texto.ajustar(escala: 8)

        [pulso, anillo, texto].forEach(capaUsuario.addSublayer)
    }
}

/// Texto (con halo o placa de fondo) dibujado una vez y reutilizado como textura.
final class CapaTexto: CALayer {
    private var texto = ""
    private var fuente = UIFont.systemFont(ofSize: 11)
    private var color = UIColor.black
    private var halo: UIColor?
    private var fondo: UIColor?
    private var margen: CGFloat = 3

    init(texto: String, fuente: UIFont, color: UIColor, halo: UIColor? = nil, fondo: UIColor? = nil) {
        super.init()
        self.texto = texto
        self.fuente = fuente
        self.color = color
        self.halo = halo
        self.fondo = fondo
        let medida = (texto as NSString).size(withAttributes: [.font: fuente])
        bounds = fondo == nil
            ? CGRect(x: 0, y: 0, width: ceil(medida.width) + margen * 2, height: ceil(medida.height) + margen * 2)
            : CGRect(x: 0, y: 0, width: ceil(medida.width) + 18, height: 20)
        contentsScale = 3
        setNeedsDisplay()
    }

    override init(layer: Any) {
        super.init(layer: layer)
        if let o = layer as? CapaTexto {
            texto = o.texto; fuente = o.fuente; color = o.color
            halo = o.halo; fondo = o.fondo; margen = o.margen
        }
    }

    required init?(coder: NSCoder) { fatalError("No se usa") }

    /// Coloca la línea base del texto en `punto`, como el text-anchor de SVG.
    func colocar(en punto: CGPoint, ancla: CGFloat) {
        let anchoTexto = bounds.width - margen * 2
        anchorPoint = CGPoint(x: (margen + anchoTexto * ancla) / bounds.width,
                              y: (margen + fuente.ascender) / bounds.height)
        position = punto
    }

    func ajustar(escala: CGFloat) {
        let nueva = min(max(escala, 2), 14)
        guard abs(contentsScale - nueva) > 0.5 else { return }
        contentsScale = nueva
        setNeedsDisplay()
    }

    override func draw(in ctx: CGContext) {
        UIGraphicsPushContext(ctx)
        defer { UIGraphicsPopContext() }
        let base: [NSAttributedString.Key: Any] = [.font: fuente, .foregroundColor: color]
        var origen = CGPoint(x: margen, y: margen)
        if let fondo {
            fondo.setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: 5).fill()
            origen = CGPoint(x: 9, y: (bounds.height - fuente.lineHeight) / 2)
        }
        if let halo {
            ctx.setLineJoin(.round)
            (texto as NSString).draw(at: origen, withAttributes: [
                .font: fuente, .strokeColor: halo, .strokeWidth: 400 / fuente.pointSize
            ])
        }
        (texto as NSString).draw(at: origen, withAttributes: base)
    }
}
