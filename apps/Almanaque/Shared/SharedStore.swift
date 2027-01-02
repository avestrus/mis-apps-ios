import Foundation
import SwiftUI
import UIKit
import CoreText

struct Library: Codable, Hashable {
    var styles: [CalendarStyle]
    var appStyleID: UUID
    var widgetStyleID: UUID
    var hiddenCalendars: [String] = []
    var holidayCalendars: [String] = []
    var defaultCalendar = ""
    var use24h = Library.localeUses24h
    /// Versión del diseño, para adaptar una sola vez los estilos anteriores.
    var design = 2
    var showReminders = true
    var showCompleted = true
    var defaultList = ""
    /// Horas que abarca la línea temporal; más de 24 significa que sigue en la madrugada siguiente.
    var timelineStart = 7
    var timelineEnd = 24
    var looks: [String: EventLook] = [:]
    /// Eventos marcados como hechos (identificador de la aparición → fecha).
    var done: [String: Date] = [:]
    /// Título de cada evento marcado como hecho, para el historial.
    var doneTitles: [String: String] = [:]
    var routine = Routine()
    var metrics: [Metric] = []
    /// Fondos que imitan la transparencia en los widgets.
    var backdrops: [Backdrop] = []
    var closedShot = HomeShot()
    var openShot = HomeShot()
    /// Fondos para los modos de concentración; usan las mismas zonas.
    var wallpapers: [Wallpaper] = []

    static var initial: Library {
        let app = CalendarStyle.appDefault, widget = CalendarStyle.widgetDefault
        return Library(styles: [app, widget], appStyleID: app.id, widgetStyleID: widget.id)
    }

    static var localeUses24h: Bool {
        !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }

    func style(_ id: UUID?) -> CalendarStyle? { styles.first { $0.id == id } }
    var appStyle: CalendarStyle { style(appStyleID) ?? styles.first ?? .appDefault }
    var widgetStyle: CalendarStyle { style(widgetStyleID) ?? styles.first ?? .widgetDefault }
}

/// Almacén común de la app y los widgets (carpeta del App Group).
enum SharedStore {
    static let baseGroup = "group.com.avestrus.almanaque"

    /// SideStore añade el identificador del equipo al App Group, así que el nombre real se lee del perfil de firma.
    static let groupID: String = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let from = data.range(of: Data("<?xml".utf8)),
              let to = data.range(of: Data("</plist>".utf8), in: from.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[from.lowerBound..<to.upperBound], format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return baseGroup }
        return groups.first { $0.hasPrefix(baseGroup) } ?? groups.first ?? baseGroup
    }()

    static let sharedFolder: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID)
    static var isShared: Bool { sharedFolder != nil }

    static let folder: URL = {
        let base = sharedFolder ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Almanaque", isDirectory: true)
        try? FileManager.default.createDirectory(at: url.appendingPathComponent("Fonts"), withIntermediateDirectories: true)
        return url
    }()

    static var hasLibrary: Bool { FileManager.default.fileExists(atPath: libraryURL.path) }

    private static var libraryURL: URL { folder.appendingPathComponent("library.json") }

    static func load() -> Library {
        (try? Data(contentsOf: libraryURL)).flatMap(decode) ?? .initial
    }

    /// nil si los datos no son una biblioteca de DUAL.
    static func decode(_ data: Data) -> Library? {
        guard var saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any], saved["styles"] != nil else { return nil }
        // Completa con valores por defecto lo que falte, para no perder ajustes al añadir opciones nuevas.
        if let styles = saved["styles"] as? [[String: Any]], let base = json(CalendarStyle()) {
            var all = styles.map { merge(base, migrate($0)) }
            // Primer arranque con el diseño DUAL: la marca del día pasa a dos tonos y se añade el estilo nuevo a la lista.
            if saved["design"] == nil {
                for i in all.indices where all[i]["markShape"] as? String == "cell" { all[i]["markShape"] = "dual" }
                if var new = json(CalendarStyle.appDefault) {
                    new["id"] = "00000000-0000-4000-8000-000000000003"
                    all.append(new)
                }
            }
            // Desde la 2.7.1 se atenúan los días pasados en lugar de los de otros meses.
            if (saved["design"] as? Int ?? 0) < 2 {
                for i in all.indices { all[i]["dimPast"] = true }
                saved["design"] = 2
            }
            saved["styles"] = all
        }
        if let base = json(Library.initial) { saved = merge(base, saved) }
        guard let merged = try? JSONSerialization.data(withJSONObject: saved),
              let library = try? JSONDecoder().decode(Library.self, from: merged), !library.styles.isEmpty else { return nil }
        return library
    }

    private static func merge(_ base: [String: Any], _ new: [String: Any]) -> [String: Any] {
        base.merging(new) { old, new in
            if let old = old as? [String: Any], let new = new as? [String: Any] { return merge(old, new) }
            return new
        }
    }

    /// Hasta la 1.1.1 los márgenes eran comunes a las dos pantallas.
    private static func migrate(_ style: [String: Any]) -> [String: Any] {
        guard style["closed"] == nil, let top = style["appTopMargin"], let side = style["appSideMargin"] else { return style }
        var out = style
        out["closed"] = ["top": top, "side": side]
        out["open"] = ["top": top, "side": side]
        return out
    }

    static func save(_ library: Library) {
        guard let data = try? JSONEncoder().encode(library) else { return }
        try? data.write(to: libraryURL, options: .atomic)
    }

    private static func json<T: Encodable>(_ value: T) -> [String: Any]? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    // MARK: Fotos

    private static let imageCache = NSCache<NSString, UIImage>()

    static func image(_ name: String) -> UIImage? {
        guard !name.isEmpty else { return nil }
        if let hit = imageCache.object(forKey: name as NSString) { return hit }
        guard let image = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) else { return nil }
        imageCache.setObject(image, forKey: name as NSString)
        return image
    }

    /// Reduce la foto: los widgets tienen un límite de memoria muy bajo.
    static func saveImage(_ data: Data) -> String? {
        guard let image = UIImage(data: data) else { return nil }
        let k = min(1, 1100 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * k, height: image.size.height * k)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        let name = "foto-\(UUID().uuidString).jpg"
        guard let jpeg = small.jpegData(compressionQuality: 0.85),
              (try? jpeg.write(to: folder.appendingPathComponent(name))) != nil else { return nil }
        return name
    }

    static func removeUnusedImages(_ library: Library) {
        let used = Set(library.styles.map(\.imageFile))
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where file.hasPrefix("foto-") && !used.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }

    // MARK: Fuentes importadas

    private static var fontFolder: URL { folder.appendingPathComponent("Fonts") }

    static func registerFonts() {
        for url in (try? FileManager.default.contentsOfDirectory(at: fontFolder, includingPropertiesForKeys: nil)) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// Copia la fuente y devuelve el nombre de su familia.
    static func importFont(_ source: URL) -> String? {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let target = fontFolder.appendingPathComponent(source.lastPathComponent)
        try? FileManager.default.removeItem(at: target)
        guard (try? FileManager.default.copyItem(at: source, to: target)) != nil else { return nil }
        CTFontManagerRegisterFontsForURL(target as CFURL, .process, nil)
        let fonts = CTFontManagerCreateFontDescriptorsFromURL(target as CFURL) as? [CTFontDescriptor]
        guard let first = fonts?.first,
              let family = CTFontDescriptorCopyAttribute(first, kCTFontFamilyNameAttribute) as? String else {
            try? FileManager.default.removeItem(at: target)
            return nil
        }
        return family
    }
}
