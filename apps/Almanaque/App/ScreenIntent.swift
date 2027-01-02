import AppIntents
import WidgetKit

enum FoldState: String, AppEnum {
    case closed, open
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pantalla"
    static let caseDisplayRepresentations: [FoldState: DisplayRepresentation] = [.closed: "iPhone cerrado", .open: "iPhone abierto"]
}

/// Acción para Atajos: iOS no avisa a los widgets al abrir o cerrar el iPhone, pero una automatización sí puede hacerlo.
struct ChangeScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Cambiar fondo transparente"
    static var description: IntentDescription? { IntentDescription("Pone en los widgets el fondo de la pantalla que estás usando.") }
    static let openAppWhenRun = false

    @Parameter(title: "Pantalla", default: .open) var screen: FoldState

    static var parameterSummary: some ParameterSummary { Summary("Cambiar fondo transparente: \(\.$screen)") }

    func perform() async throws -> some IntentResult {
        UserDefaults.standard.set(Date(), forKey: ScreenSide.shortcutKey)
        // Aquí se recarga siempre: es la única señal que llega con la app cerrada.
        ScreenSide.current = ScreenSide(rawValue: screen.rawValue)
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
