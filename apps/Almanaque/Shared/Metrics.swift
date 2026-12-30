import EventKit
import SwiftUI

enum MetricKind: String, Option {
    case streak, last, countdown, goal, year
    var name: String {
        switch self { case .streak: "Racha"; case .last: "Última vez"; case .countdown: "Cuenta atrás"; case .goal: "Objetivo semanal"; case .year: "Mapa del año" }
    }
    var icon: String {
        switch self { case .streak: "flame.fill"; case .last: "clock.arrow.circlepath"; case .countdown: "hourglass"; case .goal: "target"; case .year: "square.grid.3x3.fill" }
    }
    var help: String {
        switch self {
        case .streak: "Días seguidos cumpliendo una actividad de tu plantilla. Solo cuentan los días que toca."
        case .last: "Cuántos días han pasado desde la última vez."
        case .countdown: "Cuántos días faltan para el próximo evento con ese nombre."
        case .goal: "Cuántas veces lo has hecho esta semana."
        case .year: "Un cuadrito por día, más intenso cuanto más cumpliste."
        }
    }
    var usesActivities: Bool { self != .countdown }
    var usesEvents: Bool { self != .streak }
}

struct Metric: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind = MetricKind.streak
    /// Actividad de la plantilla; vacío si se sigue un evento del calendario por su título.
    var activityID = ""
    var title = ""
    var target = 3
    var color = Activity.colors[0]

    func subject(_ library: Library) -> String {
        if !activityID.isEmpty {
            return library.routine.activities.first { $0.id.uuidString == activityID }?.title ?? library.routine.names[activityID] ?? title
        }
        return title.isEmpty ? L("Todas las actividades") : title
    }
}

struct MetricValue {
    var number: Int?
    var best = 0
    var date: Date?
    /// Intensidad de cada día (clave de la plantilla → 0…1).
    var days: [String: Double] = [:]
}

/// Los cálculos consultan el calendario: conviene hacerlos fuera del hilo principal.
enum MetricMath {
    static func value(_ m: Metric, _ library: Library, now: Date = Date()) -> MetricValue {
        let cal = library.appStyle.calendar, today = cal.startOfDay(for: now)
        let days = history(m, library, now)
        var out = MetricValue()
        switch m.kind {
        case .streak:
            let r = streak(m, library, Set(days.keys), today)
            out.number = r.now
            out.best = r.best
        case .last:
            if let date = days.keys.compactMap(day).filter({ $0 <= today }).max() {
                out.date = date
                out.number = cal.dateComponents([.day], from: date, to: today).day
            }
        case .countdown:
            // Uno que ya ha terminado hoy no cuenta.
            let next = EventProvider.occurrences(m.title, from: today, to: cal.date(byAdding: .year, value: 3, to: today)!).first { $0.end > now }
            if let next {
                let start = max(today, cal.startOfDay(for: next.start))
                out.date = start
                out.number = cal.dateComponents([.day], from: today, to: start).day
            }
        case .goal:
            let week = cal.dateInterval(of: .weekOfYear, for: today)!
            out.number = days.keys.compactMap(day).filter { $0 >= week.start && $0 < week.end }.count
        case .year:
            let from = cal.dateInterval(of: .year, for: today)!.start
            out.number = days.filter { d in d.value > 0 && (day(d.key).map { $0 >= from } ?? false) }.count
        }
        out.days = days
        return out
    }

    static func day(_ key: String) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    private static func history(_ m: Metric, _ library: Library, _ now: Date) -> [String: Double] {
        let r = library.routine
        if let id = UUID(uuidString: m.activityID) {
            return r.done.filter { $0.value.contains(id) }.mapValues { _ in 1 }
        }
        if m.title.isEmpty {
            // Todas: qué parte de lo planificado se cumplió.
            return Dictionary(uniqueKeysWithValues: r.done.map { key, ids in
                let planned = day(key).map { r.list(on: $0).count } ?? 0
                return (key, Double(ids.count) / Double(max(planned, ids.count, 1)))
            })
        }
        guard m.kind != .countdown else { return [:] }
        let from = Calendar.current.date(byAdding: .year, value: -3, to: now)!
        let past = EventProvider.occurrences(m.title, from: from, to: now).filter { $0.start <= now }
        return Dictionary(past.map { (Routine.key($0.start), 1.0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Los días en que la actividad no toca ni suman ni rompen la racha; hoy no la rompe hasta que acabe.
    static func streak(_ m: Metric, _ library: Library, _ done: Set<String>, _ today: Date) -> (now: Int, best: Int) {
        guard let first = done.compactMap(day).min() else { return (0, 0) }
        var current = 0, best = 0, d = first
        while d <= today {
            if done.contains(Routine.key(d)) { current += 1 } else if d < today && library.routine.list(on: d).contains(where: { $0.id.uuidString == m.activityID }) { current = 0 }
            best = max(best, current)
            guard let next = Calendar.current.date(byAdding: .day, value: 1, to: d) else { break }
            d = next
        }
        return (current, best)
    }
}

extension EventProvider {
    /// Apariciones de un evento por su título, en orden.
    static func occurrences(_ title: String, from: Date, to: Date) -> [(start: Date, end: Date)] {
        let key = EventIcon.key(title)
        if isDemo { return demoEvents().filter { EventIcon.key($0.title) == key && $0.end > from && $0.start < to }.map { e -> (start: Date, end: Date) in (e.start, e.end) } }
        guard authorized else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
            .filter { EventIcon.key($0.title ?? "") == key }
            .map { e -> (start: Date, end: Date) in (e.startDate, e.endDate) }
            .sorted { $0.start < $1.start }
    }
}

/// Tarjeta de una métrica, en la app y en los widgets.
struct MetricCard: View {
    let metric: Metric
    let value: MetricValue
    let library: Library
    let style: CalendarStyle
    let palette: Palette
    var today = Date()

    private var isToday: Bool { value.number == 0 && [.last, .countdown].contains(metric.kind) }

    private var big: String {
        guard let n = value.number else { return "–" }
        if isToday { return L("Hoy") }
        return metric.kind == .goal ? "\(n)/\(metric.target)" : "\(n)"
    }

    private var caption: String {
        let one = value.number == 1
        switch metric.kind {
        case .streak: return one ? L("día seguido") : L("días seguidos")
        case .last: return value.number == nil ? L("Todavía no") : isToday ? L("la última vez") : one ? L("día desde la última vez") : L("días desde la última vez")
        case .countdown: return value.number == nil ? L("Sin fecha próxima") : isToday ? L("es el día") : one ? L("día para que llegue") : L("días para que llegue")
        case .goal: return L("esta semana")
        case .year: return one ? L("día este año") : L("días este año")
        }
    }

    private var detail: String {
        if metric.kind == .streak { return String(format: L("Récord: %lld"), value.best) }
        return value.date.map { Fmt.string($0, "EEEdMMMyyyy") } ?? ""
    }

    var body: some View {
        let scale = style.titleScale
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: metric.kind.icon).font(.system(size: 11, weight: .bold)).foregroundStyle(metric.color.ink)
                    .frame(width: 24, height: 24).background(metric.color.color, in: DualShape(radius: 8, leading: true))
                Text(metric.subject(library)).font(style.font(13, 6)).lineLimit(1).minimumScaleFactor(0.7)
            }
            if metric.kind == .year {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(big).font(style.font(22 * scale, 8))
                    Text(caption).font(style.font(12, 3)).foregroundStyle(palette.secondary.color)
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                YearMap(days: value.days, color: metric.color, empty: palette.secondary.color.opacity(0.16), calendar: style.calendar, today: today)
            } else {
                Spacer(minLength: 0)
                Text(big).font(style.font(38 * scale, 8)).lineLimit(1).minimumScaleFactor(0.4)
                Text(caption).font(style.font(12, 4)).foregroundStyle(palette.secondary.color).lineLimit(2).minimumScaleFactor(0.7)
                if metric.kind == .goal {
                    HStack(spacing: 4) {
                        ForEach(0..<max(1, metric.target), id: \.self) { i in
                            Capsule().fill(i < (value.number ?? 0) ? metric.color.color : palette.secondary.color.opacity(0.2)).frame(height: 7)
                        }
                    }
                    .padding(.top, 3)
                } else if !detail.isEmpty {
                    Text(detail).font(style.font(11, 5)).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
        .foregroundStyle(palette.text.color)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

/// Las últimas 53 semanas, una columna por semana.
struct YearMap: View {
    let days: [String: Double]
    let color: RGBA
    let empty: Color
    let calendar: Calendar
    let today: Date

    var body: some View {
        let last = calendar.dateInterval(of: .weekOfYear, for: today)!.start
        let end = calendar.startOfDay(for: today)
        Canvas { ctx, size in
            let step = min(size.width / 53, size.height / 7), side = step * 0.82
            for week in 0..<53 {
                for row in 0..<7 {
                    guard let d = calendar.date(byAdding: .day, value: (week - 52) * 7 + row, to: last), d <= end else { continue }
                    let v = days[Routine.key(d)] ?? 0
                    let x: CGFloat = CGFloat(week) * step, y: CGFloat = CGFloat(row) * step
                    let rect = CGRect(x: x, y: y, width: side, height: side)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: side * 0.28), with: .color(v > 0 ? color.color.opacity(0.35 + 0.65 * v) : empty))
                }
            }
        }
        .aspectRatio(53.0 / 7, contentMode: .fit)
    }
}
