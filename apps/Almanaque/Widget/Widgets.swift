import AppIntents
import EventKit
import SwiftUI
import WidgetKit

// MARK: - Opciones de cada widget

struct StyleEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Estilo"
    static let defaultQuery = StyleQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct StyleQuery: EntityQuery {
    /// La primera opción sigue siempre al «Estilo de los widgets» elegido en la app.
    private var all: [StyleEntity] {
        [StyleEntity(id: "default", name: L("El elegido en la app"))]
            + SharedStore.load().styles.map { StyleEntity(id: $0.id.uuidString, name: $0.name) }
    }
    func entities(for identifiers: [String]) async throws -> [StyleEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [StyleEntity] { all }
}

enum LayoutChoice: String, AppEnum {
    case automatic, vertical, horizontal
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Disposición"
    static let caseDisplayRepresentations: [LayoutChoice: DisplayRepresentation] = [
        .automatic: "Automática", .vertical: "En columna", .horizontal: "En fila",
    ]
}

enum DisplayChoice: String, AppEnum {
    case style, titles, dots, underline, none
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Eventos"
    static let caseDisplayRepresentations: [DisplayChoice: DisplayRepresentation] = [
        .style: "Según el estilo", .titles: "Títulos", .dots: "Puntos", .underline: "Subrayado", .none: "Ocultar",
    ]
    func resolve(_ s: CalendarStyle) -> EventDisplay { EventDisplay(rawValue: rawValue) ?? s.eventDisplay }
}

struct BackdropEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Fondo transparente"
    static let defaultQuery = BackdropQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct BackdropQuery: EntityQuery {
    private var all: [BackdropEntity] {
        [BackdropEntity(id: "none", name: L("Ninguno"))] + SharedStore.load().backdrops.map { BackdropEntity(id: $0.id.uuidString, name: $0.name) }
    }
    func entities(for identifiers: [String]) async throws -> [BackdropEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [BackdropEntity] { all }
}

enum ScreenChoice: String, AppEnum {
    case automatic, closed, open
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pantalla"
    static let caseDisplayRepresentations: [ScreenChoice: DisplayRepresentation] = [
        .automatic: "Automática", .closed: "iPhone cerrado", .open: "iPhone abierto",
    ]
}

/// Un calendario o una lista de recordatorios.
struct CalendarEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Calendarios"
    static let defaultQuery = CalendarQuery()
    let id: String
    let name: String
    let detail: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(detail)") }
}

struct CalendarQuery: EntityQuery {
    private var all: [CalendarEntity] {
        var out: [CalendarEntity] = []
        if EventProvider.authorized {
            out += EventProvider.store.calendars(for: .event).map { CalendarEntity(id: $0.calendarIdentifier, name: $0.title, detail: $0.source?.title ?? "") }
        }
        if EventProvider.remindersAuthorized {
            out += EventProvider.store.calendars(for: .reminder).map { CalendarEntity(id: $0.calendarIdentifier, name: $0.title, detail: L("Recordatorios")) }
        }
        return out
    }
    func entities(for identifiers: [String]) async throws -> [CalendarEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [CalendarEntity] { all }
}

extension Library {
    /// Solo lo elegido en un widget, aunque en la app esté oculto. Sin elegir nada, lo mismo que en la app.
    func showing(only chosen: [CalendarEntity]?) -> Library {
        guard let chosen, !chosen.isEmpty else { return self }
        let ids = Set(chosen.map(\.id))
        let lists = EventProvider.store.calendars(for: .reminder).map(\.calendarIdentifier)
        let calendars = EventProvider.store.calendars(for: .event).map(\.calendarIdentifier)
        var copy = self
        copy.hiddenCalendars = (calendars + lists).filter { !ids.contains($0) }
        copy.showReminders = lists.contains { ids.contains($0) }
        return copy
    }
}

struct MetricEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Métrica"
    static let defaultQuery = MetricQuery()
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct MetricQuery: EntityQuery {
    private var all: [MetricEntity] {
        let library = SharedStore.load()
        return library.metrics.map { MetricEntity(id: $0.id.uuidString, name: "\($0.kind.label) · \($0.subject(library))") }
    }
    func entities(for identifiers: [String]) async throws -> [MetricEntity] { all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [MetricEntity] { all }
}

struct MetricIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Métrica"
    @Parameter(title: "Métrica") var metric: MetricEntity?
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Fondo transparente") var backdrop: BackdropEntity?
    @Parameter(title: "Pantalla", default: .automatic) var screen: ScreenChoice
}

struct ThreeMonthsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tres meses"
    @Parameter(title: "Calendarios") var calendars: [CalendarEntity]?
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Fondo transparente") var backdrop: BackdropEntity?
    @Parameter(title: "Pantalla", default: .automatic) var screen: ScreenChoice
    @Parameter(title: "Eventos", default: .style) var display: DisplayChoice
    @Parameter(title: "Disposición", default: .automatic) var layout: LayoutChoice
    @Parameter(title: "Mes actual más grande", default: false) var emphasize: Bool
}

struct MonthIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Mes"
    @Parameter(title: "Calendarios") var calendars: [CalendarEntity]?
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Fondo transparente") var backdrop: BackdropEntity?
    @Parameter(title: "Pantalla", default: .automatic) var screen: ScreenChoice
    @Parameter(title: "Eventos", default: .style) var display: DisplayChoice
}

struct AgendaIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Agenda"
    @Parameter(title: "Calendarios") var calendars: [CalendarEntity]?
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Fondo transparente") var backdrop: BackdropEntity?
    @Parameter(title: "Pantalla", default: .automatic) var screen: ScreenChoice
}

struct WeekIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Semana"
    @Parameter(title: "Calendarios") var calendars: [CalendarEntity]?
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Fondo transparente") var backdrop: BackdropEntity?
    @Parameter(title: "Pantalla", default: .automatic) var screen: ScreenChoice
    @Parameter(title: "Eventos", default: .style) var display: DisplayChoice
}

struct DayIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Día"
    @Parameter(title: "Calendarios") var calendars: [CalendarEntity]?
    @Parameter(title: "Mostrar mis actividades", default: true) var activities: Bool
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Fondo transparente") var backdrop: BackdropEntity?
    @Parameter(title: "Pantalla", default: .automatic) var screen: ScreenChoice
}

protocol StyledIntent: WidgetConfigurationIntent {
    var style: StyleEntity? { get }
    var backdrop: BackdropEntity? { get }
    var screen: ScreenChoice { get }
    var calendars: [CalendarEntity]? { get }
    /// El widget marca la hora actual y se redibuja a menudo.
    static var followsClock: Bool { get }
}
extension StyledIntent {
    static var followsClock: Bool { false }
    var calendars: [CalendarEntity]? { nil }
    func background(_ library: Library) -> BackdropView? {
        library.backdrops.first { $0.id.uuidString == backdrop?.id }.map { BackdropView(backdrop: $0, side: ScreenSide(rawValue: screen.rawValue) ?? ScreenSide.current, wallpaper: Wallpaper.current) }
    }
}
extension MetricIntent: StyledIntent {}
extension WeekIntent: StyledIntent {}
extension DayIntent: StyledIntent { static var followsClock: Bool { true } }
extension ThreeMonthsIntent: StyledIntent {}
extension MonthIntent: StyledIntent {}
extension AgendaIntent: StyledIntent {}

// MARK: - Datos

struct CalendarEntry<I: StyledIntent>: TimelineEntry {
    let date: Date
    let intent: I
    let library: Library
    let events: [CalEvent]
    var style: CalendarStyle { library.style(intent.style.flatMap { UUID(uuidString: $0.id) }) ?? library.widgetStyle }
}

struct Provider<I: StyledIntent>: AppIntentTimelineProvider {
    typealias Entry = CalendarEntry<I>
    typealias Intent = I

    private func entry(_ date: Date, _ intent: I) -> Entry {
        SharedStore.registerFonts()
        let library = SharedStore.load()
        let cal = Calendar.current
        let from = cal.date(byAdding: .day, value: -7, to: MonthMath.add(-1, to: date))!
        let to = cal.date(byAdding: .day, value: 14, to: MonthMath.add(2, to: date))!
        return Entry(date: date, intent: intent, library: library, events: EventProvider.events(from: from, to: to, library: library.showing(only: intent.calendars)))
    }

    func placeholder(in context: Context) -> Entry { Entry(date: Date(), intent: I(), library: .initial, events: []) }
    func snapshot(for configuration: I, in context: Context) async -> Entry {
        SizeLog.add("\(context.family)", context.displaySize)
        return entry(Date(), configuration)
    }

    func timeline(for configuration: I, in context: Context) async -> Timeline<Entry> {
        SizeLog.add("\(context.family)", context.displaySize)
        let now = Date()
        let first = entry(now, configuration)
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        let next = Entry(date: midnight, intent: configuration, library: first.library, events: first.events)
        if I.followsClock {
            // Dos horas de entradas, una cada diez minutos, para que avance la línea de la hora.
            let steps = (1...12).map { now.addingTimeInterval(Double($0) * 600) }
            let later = steps.map { Entry(date: $0, intent: configuration, library: first.library, events: first.events) }
            return Timeline(entries: [first] + later, policy: .after(steps[11]))
        }
        // Se refresca al acabar el próximo evento, a medianoche o, como mucho, en una hora.
        let refresh = first.events.map(\.end).filter { $0 > now }.min() ?? midnight
        return Timeline(entries: [first, next], policy: .after(min(max(refresh, now.addingTimeInterval(900)), now.addingTimeInterval(3600))))
    }
}

// MARK: - Vistas

struct Styled<Content: View>: View {
    let style: CalendarStyle
    var backdrop: BackdropView?
    var inset = true
    @ViewBuilder let content: (Palette) -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = style.palette(scheme)
        content(palette)
            .padding(inset ? style.padding : 0)
            .containerBackground(for: .widget) {
                if let backdrop { backdrop } else { StyleBackground(style: style, palette: palette) }
            }
    }
}

struct ThreeMonthsEntryView: View {
    let entry: CalendarEntry<ThreeMonthsIntent>
    var body: some View {
        let s = entry.style
        Styled(style: s, backdrop: entry.intent.background(entry.library)) { palette in
            ThreeMonthsView(date: entry.date, style: s, palette: palette, events: entry.events,
                            layout: ThreeLayout(rawValue: entry.intent.layout.rawValue) ?? .automatic,
                            emphasize: entry.intent.emphasize, display: entry.intent.display.resolve(s), links: true)
        }
    }
}

struct MonthEntryView: View {
    let entry: CalendarEntry<MonthIntent>
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let s = entry.style
        let small = family == .systemSmall
        let display = entry.intent.display.resolve(s)
        Styled(style: s, backdrop: entry.intent.background(entry.library)) { palette in
            HStack(spacing: 14) {
                if family == .systemMedium {
                    AgendaView(date: entry.date, library: entry.library, style: s, palette: palette, events: entry.events)
                }
                MonthBlock(month: entry.date, style: s, palette: palette, events: entry.events,
                           today: Calendar.current.startOfDay(for: entry.date),
                           display: display == .titles && (small || family == .systemMedium) ? .underline : display, links: !small)
            }
        }
    }
}

struct AgendaEntryView: View {
    let entry: CalendarEntry<AgendaIntent>
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let now = entry.date
        let next = entry.events.first { !$0.allDay && $0.end > now && Calendar.current.isDate($0.start, inSameDayAs: now) }
            ?? entry.events.first { $0.allDay && $0.covers(Calendar.current.startOfDay(for: now)) }
        switch family {
        case .accessoryInline:
            Text(next.map { ($0.allDay ? "" : Fmt.time($0.start, entry.library) + " ") + $0.title } ?? Fmt.string(now, "EEEdMMM"))
        case .accessoryCircular:
            VStack(spacing: 0) {
                Text(Fmt.string(now, "EEE").uppercased()).font(.system(size: 10, weight: .semibold))
                Text("\(Calendar.current.component(.day, from: now))").font(.system(size: 24, weight: .medium))
            }
            .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text(Fmt.string(now, "EEEdMMM").capitalized).font(.caption.bold())
                Text(next?.title ?? L("Sin eventos")).font(.headline).lineLimit(1)
                if let next { Text(next.allDay ? L("Todo el día") : Fmt.time(next.start, entry.library)).font(.caption) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { Color.clear }
        default:
            let s = entry.style
            Styled(style: s, backdrop: entry.intent.background(entry.library)) { palette in
                AgendaView(date: now, library: entry.library, style: s, palette: palette, events: entry.events, compact: family == .systemSmall)
            }
        }
    }
}

struct WeekEntryView: View {
    let entry: CalendarEntry<WeekIntent>
    var body: some View {
        let s = entry.style
        Styled(style: s, backdrop: entry.intent.background(entry.library)) { palette in
            WeekBlock(date: entry.date, style: s, palette: palette, events: entry.events, display: entry.intent.display.resolve(s), links: true)
        }
    }
}

struct DayEntryView: View {
    let entry: CalendarEntry<DayIntent>
    @Environment(\.widgetFamily) private var family

    private var library: Library {
        var copy = entry.library
        if !entry.intent.activities { copy.routine.enabled = false }
        return copy
    }

    var body: some View {
        let s = entry.style
        Styled(style: s, backdrop: entry.intent.background(entry.library)) { palette in
            DayBlockView(date: entry.date, library: library, style: s, palette: palette, events: entry.events,
                         window: family == .systemLarge ? 10 : nil)
        }
        .widgetURL(Fmt.link(Calendar.current.startOfDay(for: entry.date)))
    }
}

// MARK: - Widgets

struct MetricEntry: TimelineEntry {
    let date: Date
    let intent: MetricIntent
    let library: Library
    var metric: Metric?
    var value = MetricValue()
}

struct MetricProvider: AppIntentTimelineProvider {
    private func entry(_ date: Date, _ intent: MetricIntent) -> MetricEntry {
        SharedStore.registerFonts()
        let library = SharedStore.load()
        let metric = library.metrics.first { $0.id.uuidString == intent.metric?.id } ?? library.metrics.first
        return MetricEntry(date: date, intent: intent, library: library, metric: metric, value: metric.map { MetricMath.value($0, library, now: date) } ?? MetricValue())
    }

    func placeholder(in context: Context) -> MetricEntry { MetricEntry(date: Date(), intent: MetricIntent(), library: .initial) }
    func snapshot(for configuration: MetricIntent, in context: Context) async -> MetricEntry {
        SizeLog.add("\(context.family)", context.displaySize)
        return entry(Date(), configuration)
    }
    func timeline(for configuration: MetricIntent, in context: Context) async -> Timeline<MetricEntry> {
        SizeLog.add("\(context.family)", context.displaySize)
        let now = Date()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now))!
        return Timeline(entries: [entry(now, configuration), entry(midnight, configuration)], policy: .after(min(midnight, now.addingTimeInterval(7200))))
    }
}

struct MetricEntryView: View {
    let entry: MetricEntry
    var body: some View {
        let s = entry.library.style(entry.intent.style.flatMap { UUID(uuidString: $0.id) }) ?? entry.library.widgetStyle
        Styled(style: s, backdrop: entry.intent.background(entry.library)) { palette in
            if let metric = entry.metric {
                MetricCard(metric: metric, value: entry.value, library: entry.library, style: s, palette: palette, today: entry.date)
            } else {
                Text("Añade una métrica en DUAL").font(s.font(14, 5)).foregroundStyle(palette.text.color)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

struct MetricWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Metric", intent: MetricIntent.self, provider: MetricProvider()) {
            MetricEntryView(entry: $0)
        }
        .configurationDisplayName("Métrica")
        .description("Una racha, un objetivo o una cuenta atrás.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Week", intent: WeekIntent.self, provider: Provider<WeekIntent>()) {
            WeekEntryView(entry: $0)
        }
        .configurationDisplayName("Semana")
        .description("La semana actual con tus eventos.")
        .supportedFamilies([.systemMedium, .systemLarge, .systemExtraLarge])
        .contentMarginsDisabled()
    }
}

struct DayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Day", intent: DayIntent.self, provider: Provider<DayIntent>()) {
            DayEntryView(entry: $0)
        }
        .configurationDisplayName("Día")
        .description("Tu día por horas, con eventos y actividades.")
        .supportedFamilies([.systemExtraLargePortrait, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct ThreeMonthsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ThreeMonths", intent: ThreeMonthsIntent.self, provider: Provider<ThreeMonthsIntent>()) {
            ThreeMonthsEntryView(entry: $0)
        }
        .configurationDisplayName("Tres meses")
        .description("El mes pasado, el actual y el siguiente.")
        .supportedFamilies([.systemExtraLargePortrait, .systemExtraLarge, .systemLarge, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Month", intent: MonthIntent.self, provider: Provider<MonthIntent>()) {
            MonthEntryView(entry: $0)
        }
        .configurationDisplayName("Mes")
        .description("El mes actual con tus eventos.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLargePortrait])
        .contentMarginsDisabled()
    }
}

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Agenda", intent: AgendaIntent.self, provider: Provider<AgendaIntent>()) {
            AgendaEntryView(entry: $0)
        }
        .configurationDisplayName("Agenda")
        .description("Lo que tienes hoy y los próximos días.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryCircular, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

@main
struct AlmanaqueWidgets: WidgetBundle {
    var body: some Widget {
        ThreeMonthsWidget()
        MonthWidget()
        WeekWidget()
        DayWidget()
        MetricWidget()
        AgendaWidget()
    }
}
