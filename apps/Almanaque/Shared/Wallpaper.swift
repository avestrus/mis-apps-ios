import AppIntents
import SwiftUI
import WidgetKit

/// Otro fondo de pantalla para las mismas zonas: una captura de la página vacía por pantalla.
struct Wallpaper: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = ""
    var closed = ""
    var open = ""

    static let file = "activo.txt"
    static let normal = "normal"
    /// El que usan ahora los widgets; «normal» es el de las capturas principales.
    static var current: String {
        get { (try? String(contentsOf: SharedStore.folder.appendingPathComponent(file), encoding: .utf8)) ?? normal }
        set { try? newValue.write(to: SharedStore.folder.appendingPathComponent(file), atomically: true, encoding: .utf8) }
    }

    /// Cambia el fondo y pide a iOS que redibuje los widgets.
    static func use(_ id: String) {
        current = id
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension ScreenSide {
    var image: WritableKeyPath<Wallpaper, String> { self == .closed ? \.closed : \.open }
}

struct WallpaperEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Fondo"
    static let defaultQuery = WallpaperQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct WallpaperQuery: EntityQuery {
    private var all: [WallpaperEntity] {
        [WallpaperEntity(id: Wallpaper.normal, name: L("Normal"))] + SharedStore.load().wallpapers.map { WallpaperEntity(id: $0.id.uuidString, name: $0.name) }
    }
    func entities(for identifiers: [String]) async throws -> [WallpaperEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [WallpaperEntity] { all }
}

/// Filtro de concentración: está en la app y en la extensión de widgets para que iOS pueda ejecutarlo con DUAL cerrada.
struct WallpaperFocus: SetFocusFilterIntent {
    static var title: LocalizedStringResource { "Fondo de los widgets" }
    static var description: IntentDescription? { IntentDescription("Elige el fondo transparente que usan los widgets con este modo de concentración.") }

    @Parameter(title: "Fondo") var wallpaper: WallpaperEntity?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(wallpaper?.name ?? L("Normal"))") }

    /// Al terminar el modo, iOS lo ejecuta otra vez sin fondo: se vuelve al normal.
    func perform() async throws -> some IntentResult {
        Wallpaper.use(wallpaper?.id ?? Wallpaper.normal)
        return .result()
    }
}

/// La misma función para Atajos.
struct ChangeWallpaperIntent: AppIntent {
    static var title: LocalizedStringResource { "Usar otro fondo en los widgets" }
    static var description: IntentDescription? { IntentDescription("Cambia el fondo transparente de todos los widgets de DUAL.") }

    @Parameter(title: "Fondo") var wallpaper: WallpaperEntity

    static var parameterSummary: some ParameterSummary { Summary("Usar en los widgets el fondo \(\.$wallpaper)") }

    func perform() async throws -> some IntentResult {
        Wallpaper.use(wallpaper.id)
        return .result()
    }
}
