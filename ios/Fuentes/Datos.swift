import SwiftUI
import UIKit

struct Mapa: Decodable {
    let lineas: [Linea]
    let troncales: [Troncal]
    let alimentadoras: [Ruta]
    let estaciones: [Estacion]

    static func cargar() -> Mapa {
        guard let url = Bundle.main.url(forResource: "mapa", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let mapa = try? JSONDecoder().decode(Mapa.self, from: data) else {
            fatalError("mapa.json falta o está dañado; ejecuta ios/tools/generar_datos.mjs")
        }
        return mapa
    }
}

struct Linea: Decodable, Identifiable {
    let id: String
    let nombre: String
    let color: String
    let tarifa: String
    let tarifaAlimentadora: String
    let recorrido: String
}

struct Troncal: Decodable {
    let linea: String
    let ancho: CGFloat
    let puntos: [[CGFloat]]
}

struct Ruta: Decodable, Identifiable {
    struct Parada: Decodable {
        let nombre: String
        let transbordo: Bool
    }
    let id: String
    let linea: String
    let nombre: String
    let nota: String
    let color: String
    let trazos: [[[CGFloat]]]
    let paradas: [Parada]
}

struct Estacion: Decodable, Identifiable {
    struct Icono: Decodable {
        let linea: String
        let archivo: String
    }
    struct Etiqueta: Decodable {
        let dx: CGFloat
        let dy: CGFloat
        let ancla: String
        let rotacion: CGFloat
        let estilo: String
    }
    let id: String
    let nombre: String
    let nombreBase: String
    let x: CGFloat
    let y: CGFloat
    let tipo: String
    let lineas: [String]
    let nota: String?
    let info: [String]
    let alimentadoras: [String]
    let geo: [Double]?
    let esAlimentadora: Bool
    let marcaDX: CGFloat
    let marcaDY: CGFloat
    let iconoDX: CGFloat
    let iconoDY: CGFloat
    let iconos: [Icono]
    let etiqueta: Etiqueta

    var punto: CGPoint { CGPoint(x: x, y: y) }
}

extension UIColor {
    convenience init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: CGFloat((v >> 16) & 0xff) / 255,
                  green: CGFloat((v >> 8) & 0xff) / 255,
                  blue: CGFloat(v & 0xff) / 255,
                  alpha: 1)
    }
}

extension Color {
    init(hex: String) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Iconos ya reducidos; se decodifican una sola vez y se comparten entre mapa y tarjeta.
enum Iconos {
    private static var cache: [String: UIImage] = [:]

    static func imagen(_ nombre: String) -> UIImage? {
        if let img = cache[nombre] { return img }
        guard let url = Bundle.main.url(forResource: nombre, withExtension: "png", subdirectory: "iconos"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache[nombre] = img
        return img
    }
}
