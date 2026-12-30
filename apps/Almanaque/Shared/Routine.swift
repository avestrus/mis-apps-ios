import Foundation

/// Actividad de la plantilla diaria. Solo existe en DUAL: no pasa por Calendario ni por Recordatorios.
struct Activity: Codable, Hashable, Identifiable {
    var id = UUID()
    var title = ""
    var minutes = 60
    var look = EventLook()
    /// Días de la semana en que se hace (1 = domingo).
    var days = Array(1...7)
    /// Minutos desde medianoche si tiene hora concreta; si no, se coloca en el primer hueco.
    var fixed: Int?

    var symbol: String { look.symbol.isEmpty ? EventIcon.automatic(title) : look.symbol }
    var color: RGBA { look.color ?? Self.colors[0] }

    static let colors: [RGBA] = [0x5B8DEF, 0x4FB286, 0xF29B38, 0x8A6BD8, 0xE0605E, 0x35A7B5, 0xD977A8, 0x9A8C5A].map { RGBA($0) }
}

struct Routine: Codable, Hashable {
    var enabled = true
    /// Horario del día en minutos; más de 1440 sigue en la madrugada siguiente.
    var start = 7 * 60
    var end = 24 * 60
    var activities: [Activity] = []
    /// Días sueltos cambiados sin tocar la plantilla.
    var overrides: [String: [Activity]] = [:]
    /// Lo hecho cada día. Se conserva entero para poder contar rachas.
    var done: [String: [UUID]] = [:]
    /// Nombre de cada actividad hecha, para que el historial se entienda aunque se borre de la plantilla.
    var names: [String: String] = [:]
    /// Primer día en que se usa la plantilla.
    var since: Date?

    var window: Int { max(0, end - start) }

    static func key(_ day: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    func list(weekday: Int) -> [Activity] { activities.filter { $0.days.contains(weekday) } }
    func list(on day: Date) -> [Activity] {
        overrides[Self.key(day)] ?? list(weekday: Calendar.current.component(.weekday, from: day))
    }

    // MARK: Colocación

    struct Slot: Identifiable {
        let activity: Activity
        let start: Int
        var clash = false
        var end: Int { start + activity.minutes }
        var id: UUID { activity.id }
    }

    /// Las de hora concreta no se mueven; las demás van en orden al primer hueco libre.
    func place(_ list: [Activity]) -> (slots: [Slot], left: [Activity]) {
        var slots: [Slot] = [], left: [Activity] = [], taken: [ClosedRange<Int>] = []
        for a in list {
            guard let at = a.fixed else { continue }
            let clash = taken.contains { $0.lowerBound < at + a.minutes && $0.upperBound > at }
            slots.append(Slot(activity: a, start: at, clash: clash))
            taken.append(at...(at + a.minutes))
        }
        var cursor = start
        for a in list where a.fixed == nil {
            guard let at = gap(a.minutes, from: cursor, taken) ?? gap(a.minutes, from: start, taken) else { left.append(a); continue }
            slots.append(Slot(activity: a, start: at))
            taken.append(at...(at + a.minutes))
            cursor = max(cursor, at + a.minutes)
        }
        return (slots.sorted { $0.start < $1.start }, left)
    }

    private func gap(_ minutes: Int, from: Int, _ taken: [ClosedRange<Int>]) -> Int? {
        var t = from
        for b in taken.sorted(by: { $0.lowerBound < $1.lowerBound }) where b.upperBound > t {
            if b.lowerBound >= t + minutes { break }
            t = b.upperBound
        }
        return t + minutes <= end ? t : nil
    }

    // MARK: Límites

    enum Problem { case over(free: Int), noGap, outside, clash }

    /// Comprueba si una actividad cabe junto a las demás del mismo día.
    func problem(adding a: Activity, to others: [Activity]) -> Problem? {
        let free = max(0, window - others.reduce(0) { $0 + $1.minutes })
        if a.minutes > free { return .over(free: free) }
        if let at = a.fixed {
            if at < start || at + a.minutes > end { return .outside }
            for b in others {
                if let other = b.fixed, other < at + a.minutes, other + b.minutes > at { return .clash }
            }
        }
        return place(others + [a]).left.isEmpty ? nil : .noGap
    }

    /// Si todas las actividades de la plantilla caben con este horario.
    var fits: Bool {
        for weekday in 1...7 {
            let day = list(weekday: weekday)
            for a in day { if let at = a.fixed, at < start || at + a.minutes > end { return false } }
            if !place(day).left.isEmpty { return false }
        }
        return true
    }
}
