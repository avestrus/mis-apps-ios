import SwiftUI

/// Convierte fechas en horas del día elegido (pasada la medianoche sigue en 24, 25…).
struct DayClock {
    let day: Date

    func hour(_ d: Date) -> Double {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: day, to: cal.startOfDay(for: d)).day ?? 0
        let c = cal.dateComponents([.hour, .minute], from: d)
        return Double(days * 24 + (c.hour ?? 0)) + Double(c.minute ?? 0) / 60
    }

    func date(_ hour: Double) -> Date {
        let cal = Calendar.current
        let minutes = Int((hour * 60).rounded())
        let base = cal.date(byAdding: .day, value: minutes / 1440, to: day)!
        return cal.date(bySettingHour: minutes % 1440 / 60, minute: minutes % 60, second: 0, of: base) ?? base
    }
}

/// Un evento o una rutina colocados en las horas de un día.
struct DayBlock: Identifiable {
    let event: CalEvent
    let from: Double
    let to: Double
    var column = 0
    var columns = 1
    var id: String { event.id }
    /// Media hora es lo mínimo que se dibuja.
    var bottom: Double { max(to, from + 0.5) }

    /// Lo que coincide se reparte en columnas.
    static func blocks(_ events: [CalEvent], day: Date, first: Int, last: Int) -> [DayBlock] {
        let clock = DayClock(day: day)
        let low = Double(first), high = Double(last)
        var all: [DayBlock] = []
        for e in events where !e.allDay && (e.end > day || e.start == day) {
            let start = clock.hour(e.start), end = clock.hour(e.end)
            // Un recordatorio no dura nada: basta con que su hora esté dentro.
            let inside = e.end > e.start ? end > low : start >= low
            guard start < high, inside else { continue }
            all.append(DayBlock(event: e, from: max(start, low), to: max(min(end, high), max(start, low))))
        }
        all.sort { $0.from != $1.from ? $0.from < $1.from : $0.to > $1.to }
        var out: [DayBlock] = [], group: [DayBlock] = [], limit = -Double.infinity
        for b in all {
            if b.from >= limit { out += columns(group); group = [] }
            group.append(b)
            limit = max(limit, b.bottom)
        }
        return out + columns(group)
    }

    /// Primero la planificación y a su derecha los eventos.
    private static func columns(_ group: [DayBlock]) -> [DayBlock] {
        var out: [DayBlock] = [], used = 0
        for activities in [true, false] {
            var ends: [Double] = []
            for var b in group where b.event.isActivity == activities {
                if let free = ends.firstIndex(where: { $0 <= b.from }) {
                    b.column = used + free
                    ends[free] = b.bottom
                } else {
                    b.column = used + ends.count
                    ends.append(b.bottom)
                }
                out.append(b)
            }
            used += ends.count
        }
        return out.map { var b = $0; b.columns = used; return b }
    }
}

extension Library {
    /// Colocación de la plantilla en un día.
    func plan(_ day: Date) -> (slots: [Routine.Slot], left: [Activity]) {
        guard routine.enabled, let since = routine.since, day >= since || routine.overrides[Routine.key(day)] != nil else { return ([], []) }
        // Los eventos no la mueven: si coinciden, se ven uno al lado del otro.
        return routine.place(routine.list(on: day))
    }

    func activities(_ day: Date) -> [CalEvent] {
        let slots = plan(day).slots
        guard !slots.isEmpty else { return [] }
        let clock = DayClock(day: Calendar.current.startOfDay(for: day))
        let done = Set(routine.done[Routine.key(day)] ?? [])
        return slots.map { s in
            CalEvent(eventID: s.id.uuidString, title: s.activity.title, start: clock.date(Double(s.start) / 60), end: clock.date(Double(s.end) / 60),
                     allDay: false, color: s.activity.color, calendarID: "", location: "", isHoliday: false, symbol: s.activity.symbol,
                     completed: done.contains(s.id), isActivity: true)
        }
    }
}

// MARK: - Widgets

/// Una sola semana, con los eventos en barras.
struct WeekBlock: View {
    let date: Date
    let style: CalendarStyle
    let palette: Palette
    let events: [CalEvent]
    var display: EventDisplay
    var links = false

    var body: some View {
        GeometryReader { geo in
            let base = min(geo.size.width / 7 * 0.4, geo.size.height * 0.14, 20)
            VStack(spacing: base * 0.3) {
                style.titleText(for: date, size: max(9, base * 1.2 * style.titleScale), palette: palette)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .padding(.horizontal, base * 0.4)
                    .frame(maxWidth: .infinity, alignment: style.titleAlignment.alignment)
                WeekdayHeader(style: style, palette: palette, size: max(7, base * 0.62 * style.weekdayScale))
                MonthGrid(month: date, ctx: GridContext(
                    style: style, palette: palette, events: events, today: Calendar.current.startOfDay(for: date), display: display,
                    numberSize: max(9, base * style.numberScale), eventSize: max(7, 9.5 * style.eventScale), links: links,
                    focus: Calendar.current.startOfDay(for: date)))
            }
        }
    }
}

/// El día entero por horas, con la planificación y los eventos.
struct DayBlockView: View {
    let date: Date
    let library: Library
    let style: CalendarStyle
    let palette: Palette
    let events: [CalEvent]
    /// Horas que se ven; nil enseña el día completo.
    var window: Int? = nil

    private var day: Date { Calendar.current.startOfDay(for: date) }

    private var range: (first: Int, last: Int) {
        let first = library.timelineStart, last = max(library.timelineEnd, library.timelineStart + 1)
        guard let window, last - first > window else { return (first, last) }
        let from = min(max(first, Int(DayClock(day: day).hour(date)) - 1), last - window)
        return (from, from + window)
    }

    var body: some View {
        let size = 11 * style.eventScale
        let (first, last) = range
        let all = events.filter { $0.covers(day) } + library.activities(day)
        let blocks = DayBlock.blocks(all, day: day, first: first, last: last)
        let whole = all.filter(\.allDay)
        let title = Fmt.string(date, "EEEdMMM")
        VStack(alignment: .leading, spacing: 5) {
            Text(title.prefix(1).uppercased() + title.dropFirst())
                .font(style.font(17 * style.titleScale, 6)).lineLimit(1).minimumScaleFactor(0.5)
            ForEach(whole.prefix(window == nil ? 3 : 1)) { e in
                Text(e.title).font(style.font(size, 5)).strikethrough(e.completed).lineLimit(1)
                    .foregroundStyle(e.isReminder ? palette.text.color : e.color.ink)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(e.color.color.opacity(e.isReminder ? 0.26 : 1), in: Capsule())
            }
            GeometryReader { geo in hours(geo.size, size, first, last, blocks) }
                .padding(.top, size * 0.5).padding(.bottom, size * 0.6)
        }
        .foregroundStyle(palette.text.color)
    }

    private func hours(_ area: CGSize, _ size: Double, _ first: Int, _ last: Int, _ blocks: [DayBlock]) -> some View {
        let hourH = Double(area.height) / Double(last - first)
        let gutter = size * (library.use24h ? 3 : 4.4)
        let clock = DayClock(day: day)
        let now = clock.hour(date)
        let every = hourH < size * 1.2 ? 2 : 1
        return ZStack(alignment: .topLeading) {
            ForEach(Array(stride(from: first, through: last, by: every)), id: \.self) { h in
                HStack(spacing: 0) {
                    Text(Fmt.time(clock.date(Double(h)), library)).font(style.font(size * 0.78, 4)).foregroundStyle(palette.secondary.color)
                        .lineLimit(1).minimumScaleFactor(0.6).frame(width: gutter - 4, alignment: .leading)
                    palette.secondary.color.opacity(0.3).frame(height: 0.6)
                }
                .frame(height: 0)
                .offset(y: Double(h - first) * hourH)
            }
            ForEach(blocks) { b in
                let w: Double = max(0, Double(area.width) - gutter) / Double(b.columns)
                let h: Double = max(3, max((b.to - b.from) * hourH, hourH * 0.5) - 1.5)
                let x: Double = gutter + w * Double(b.column)
                let y: Double = (b.from - Double(first)) * hourH + 0.75
                block(b.event, size, h, now)
                    .frame(width: max(0, w - 2), height: h)
                    .offset(x: x, y: y)
            }
            if now >= Double(first) && now <= Double(last) {
                HStack(spacing: 0) {
                    Text(Fmt.time(date, library)).font(style.font(size * 0.78, 6)).foregroundStyle(palette.holiday.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: gutter - 4, height: size * 1.3).background(palette.holiday.color, in: Capsule())
                    palette.holiday.color.frame(height: 1.5)
                }
                .frame(height: 0)
                .offset(y: (now - Double(first)) * hourH)
            }
        }
    }

    private func block(_ e: CalEvent, _ size: Double, _ h: Double, _ now: Double) -> some View {
        let fits = min(size, h * 0.75)
        let radius = min(max(6, style.cornerRadius), h / 2)
        let past = e.end <= date && (e.completed || !(e.isActivity || e.isReminder))
        return HStack(alignment: .top, spacing: 1.5) {
            Image(systemName: e.completed ? "checkmark" : e.symbol).font(.system(size: fits * 0.8, weight: .semibold))
                .foregroundStyle(e.isActivity ? palette.text.color : e.color.ink)
                .frame(width: size * 1.7, height: min(h, size * 1.6))
                .frame(maxHeight: .infinity, alignment: .top)
                .background(e.color.color.opacity(e.isActivity ? 0.32 : 1), in: DualShape(radius: radius, leading: true))
            VStack(alignment: .leading, spacing: 0) {
                Text(e.title).font(style.font(fits, max(5, style.eventWeight))).strikethrough(e.completed)
                if h > size * 2.9 { Text(Fmt.span(e, library)).font(style.font(size * 0.8, 3)).opacity(0.75) }
            }
            .lineLimit(1)
            .padding(.horizontal, 5).padding(.vertical, h > size * 1.6 ? 1 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: h > size * 1.6 ? .topLeading : .leading)
            .foregroundStyle(e.isActivity || e.isReminder ? palette.text.color : e.color.ink)
            .background(e.color.color.opacity(e.isActivity ? 0.14 : e.isReminder ? 0.26 : 1), in: DualShape(radius: radius, leading: false))
        }
        .background(palette.card.color, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        .clipped()
        .opacity(past ? 0.45 : 1)
    }
}

/// Medio panel: redondeado por fuera y casi recto junto al pliegue.
struct DualShape: Shape {
    let radius: Double
    let leading: Bool
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = min(CGFloat(radius), rect.height / 2), inner: CGFloat = min(3, r)
        return UnevenRoundedRectangle(topLeadingRadius: leading ? r : inner, bottomLeadingRadius: leading ? r : inner,
                                      bottomTrailingRadius: leading ? inner : r, topTrailingRadius: leading ? inner : r, style: .continuous).path(in: rect)
    }
}
