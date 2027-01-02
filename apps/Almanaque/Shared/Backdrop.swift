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
    /// El mismo recorte en los demás fondos, por identificador. Opcional para leer lo guardado antes de la 2.9.
    var files: [String: String]?
    /// Si a un fondo le falta la captura de esta pantalla, se usa el normal.
    func file(for wallpaper: String) -> String { files?[wallpaper] ?? file }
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

    static let shortcutKey = "screenShortcut"
    static let file = "pantalla.txt"
    /// La última pantalla usada. Los widgets miden lo mismo en las dos del Duo, así que no pueden deducirla.
    static var current: ScreenSide? {
        get { (try? String(contentsOf: SharedStore.folder.appendingPathComponent(file), encoding: .utf8)).flatMap { ScreenSide(rawValue: $0) } }
        set { try? newValue?.rawValue.write(to: SharedStore.folder.appendingPathComponent(file), atomically: true, encoding: .utf8) }
    }
}

struct BackdropView: View {
    let backdrop: Backdrop
    /// La elegida en el widget o la que se está usando; nil la deduce por el tamaño del widget.
    var side: ScreenSide?
    var wallpaper = Wallpaper.normal
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in
            if let crop = pick(geo.size), let image = SharedStore.image(crop.file(for: wallpaper)) {
                // Si la zona no mide lo mismo que el widget se recorta, nunca se deforma.
                Image(uiImage: image).resizable().scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading).clipped()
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

/// Medida de un widget, en puntos.
struct WidgetSize: Identifiable, Hashable {
    let family: String
    let w: Double
    let h: Double
    var id: String { "\(family) \(Int(w))×\(Int(h))" }
    var label: String { "\(L(family)) · \(Int(w))×\(Int(h))" }

    static func name(_ family: String) -> String? {
        let f = family.lowercased()
        if f.contains("accessory") { return nil }
        if f.contains("portrait") { return "Extra grande vertical" }
        if f.contains("extra") { return "Extra grande horizontal" }
        if f.contains("small") { return "Pequeño" }
        if f.contains("medium") { return "Mediano" }
        return f.contains("large") ? "Grande" : nil
    }
}

/// Tamaños con los que iOS ha pedido cada widget, para comprobar si distingue las dos pantallas.
enum SizeLog {
    private static var url: URL { SharedStore.folder.appendingPathComponent("sizes.json") }
    static func read() -> [String: [String]] { (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: [String]].self, from: $0) } ?? [:] }
    /// Los tamaños de la pantalla de inicio que se han visto, ordenados de menor a mayor.
    static var known: [WidgetSize] {
        read().flatMap { family, sizes in
            sizes.compactMap { text -> WidgetSize? in
                let p = text.split(separator: "×").compactMap { Double($0) }
                guard p.count == 2, let name = WidgetSize.name(family) else { return nil }
                return WidgetSize(family: name, w: p[0], h: p[1])
            }
        }
        .sorted { $0.w * $0.h != $1.w * $1.h ? $0.w * $0.h < $1.w * $1.h : $0.id < $1.id }
    }

    static func add(_ family: String, _ size: CGSize) {
        var all = read()
        let text = "\(Int(size.width.rounded()))×\(Int(size.height.rounded()))"
        guard all[family]?.contains(text) != true else { return }
        all[family, default: []].append(text)
        try? JSONEncoder().encode(all).write(to: url, options: .atomic)
    }
}
