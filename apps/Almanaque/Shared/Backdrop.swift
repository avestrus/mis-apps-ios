import SwiftUI
import UIKit

/// Recorte de una captura, en píxeles.
struct Crop: Codable, Hashable {
    var x = 0.0
    var y = 0.0
    var w = 0.0
    var h = 0.0
    /// Imagen ya recortada que carga el widget.
    var file = ""
    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

/// Capturas de la pantalla de inicio de una de las dos pantallas.
struct HomeShot: Codable, Hashable {
    /// Página vacía: de aquí sale el fondo.
    var empty = ""
    /// La misma página con los widgets, para encontrar su sitio.
    var filled = ""
    var width = 0.0
    var height = 0.0
    var found: [Crop] = []
}

/// Fondo que imita la transparencia: el trozo de pantalla que queda detrás de un widget.
struct Backdrop: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = ""
    var closed: Crop?
    var open: Crop?
}

enum ScreenSide: String, CaseIterable, Identifiable {
    case closed, open
    var id: String { rawValue }
    var label: String { self == .closed ? L("iPhone cerrado") : L("iPhone abierto") }
    var crop: WritableKeyPath<Backdrop, Crop?> { self == .closed ? \.closed : \.open }
    var shot: WritableKeyPath<Library, HomeShot> { self == .closed ? \.closedShot : \.openShot }
}

struct BackdropView: View {
    let backdrop: Backdrop
    /// Pantalla elegida a mano; nil la deduce por el tamaño del widget.
    var side: ScreenSide?
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in
            if let crop = pick(geo.size), let image = SharedStore.image(crop.file) {
                Image(uiImage: image).resizable().frame(width: geo.size.width, height: geo.size.height)
            } else {
                Color.clear
            }
        }
    }

    private func pick(_ size: CGSize) -> Crop? {
        if let side, let crop = backdrop[keyPath: side.crop] { return crop }
        guard let a = backdrop.closed, let b = backdrop.open else { return backdrop.closed ?? backdrop.open }
        func miss(_ c: Crop) -> Double { abs(c.w / scale - size.width) + abs(c.h / scale - size.height) }
        return miss(b) + 2 < miss(a) ? b : a
    }
}

/// Tamaños con los que iOS ha pedido cada widget, para comprobar si distingue las dos pantallas.
enum SizeLog {
    private static var url: URL { SharedStore.folder.appendingPathComponent("sizes.json") }
    static func read() -> [String: [String]] { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:] }
    static func add(_ family: String, _ size: CGSize) {
        var all = read()
        let text = "\(Int(size.width.rounded()))×\(Int(size.height.rounded()))"
        guard all[family]?.contains(text) != true else { return }
        all[family, default: []].append(text)
        try? JSONEncoder().encode(all).write(to: url, options: .atomic)
    }
}
