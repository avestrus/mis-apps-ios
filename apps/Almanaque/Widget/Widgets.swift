import AppIntents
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

struct ThreeMonthsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Tres meses"
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Eventos", default: .style) var display: DisplayChoice
    @Parameter(title: "Disposición", default: .automatic) var layout: LayoutChoice
    @Parameter(title: "Mes actual más grande", default: false) var emphasize: Bool
}

struct MonthIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Mes"
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Eventos", default: .style) var display: DisplayChoice
}

struct AgendaIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Agenda"
    @Parameter(title: "Estilo") var style: StyleEntity?
}

struct WeekIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Semana"
    @Parameter(title: "Estilo") var style: StyleEntity?
    @Parameter(title: "Eventos", default: .style) var display: DisplayChoice
}

struct DayIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Día"
    @Parameter(title: "Estilo") var style: StyleEntity?
}

protocol StyledIntent: WidgetConfigurationIntent {
    var style: StyleEntity? { get }
    /// El widget marca la hora actual y se redibuja a menudo.
    static var followsClock: Bool { get }
}
extension StyledIntent { static var followsClock: Bool { false } }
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
        return Entry(date: date, intent: intent, library: library, events: EventProvider.events(from: from, to: to, library: library))
    }

    func placeholder(in context: Context) -> Entry { Entry(date: Date(), intent: I(), library: .initial, events: []) }
    func snapshot(for configuration: I, in context: Context) async -> Entry { entry(Date(), configuration) }

    func timeline(for configuration: I, in context: Context) async -> Timeline<Entry> {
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
    var inset = true
    @ViewBuilder let content: (Palette) -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = style.palette(scheme)
        content(palette)
            .padding(inset ? style.padding : 0)
            .containerBackground(for: .widget) { StyleBackground(style: style, palette: palette) }
    }
}

struct ThreeMonthsEntryView: View {
    let entry: CalendarEntry<ThreeMonthsIntent>
    var body: some View {
        let s = entry.style
        Styled(style: s) { palette in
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
        Styled(style: s) { palette in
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
            Styled(style: s) { palette in
                AgendaView(date: now, library: entry.library, style: s, palette: palette, events: entry.events, compact: family == .systemSmall)
            }
        }
    }
}

struct WeekEntryView: View {
    let entry: CalendarEntry<WeekIntent>
    var body: some View {
        let s = entry.style
        Styled(style: s) { palette in
            WeekBlock(date: entry.date, style: s, palette: palette, events: entry.events, display: entry.intent.display.resolve(s), links: true)
        }
    }
}

struct DayEntryView: View {
    let entry: CalendarEntry<DayIntent>
    @Environment(\.widgetFamily) private var family
    var body: some View {
        let s = entry.style
        Styled(style: s) { palette in
            DayBlockView(date: entry.date, library: entry.library, style: s, palette: palette, events: entry.events,
                         window: family == .systemLarge ? 10 : nil)
        }
        .widgetURL(Fmt.link(Calendar.current.startOfDay(for: entry.date)))
    }
}

// MARK: - Widgets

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
        AgendaWidget()
    }
}
