import SwiftUI

/// Línea temporal del día elegido, entre las horas que marque el usuario.
struct DayTimeline: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette
    /// Con el iPhone cerrado marca lo que ya ha pasado y se abre en la hora actual.
    var closed = false

    private struct Block: Identifiable {
        let event: CalEvent
        let from: Double
        let to: Double
        var column = 0
        var columns = 1
        var id: String { event.id }
    }

    private var first: Int { model.library.timelineStart }
    private var last: Int { max(model.library.timelineEnd, first + 1) }
    private var dayStart: Date { Calendar.current.startOfDay(for: model.selected) }

    private func date(at hour: Int) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: hour / 24, to: dayStart)!
        return cal.date(bySettingHour: hour % 24, minute: 0, second: 0, of: day) ?? day
    }

    /// Hora de reloj dentro del día elegido; pasada la medianoche sigue en 24, 25…
    private func clock(_ d: Date) -> Double {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: dayStart, to: cal.startOfDay(for: d)).day ?? 0
        let c = cal.dateComponents([.hour, .minute], from: d)
        return Double(days * 24 + (c.hour ?? 0)) + Double(c.minute ?? 0) / 60
    }

    private var timed: [CalEvent] {
        let from = dayStart, to = max(date(at: last), date(at: 24))
        return (model.events + model.activities(model.selected)).filter { !$0.allDay && $0.start < to && ($0.end > from || $0.start == from) }
    }

    /// Los que se solapan se reparten en columnas.
    private var blocks: [Block] {
        let low = Double(first), high = Double(last)
        var all: [Block] = []
        for e in timed {
            let start = clock(e.start), end = clock(e.end)
            // Un recordatorio no dura nada: basta con que su hora esté dentro.
            let inside = e.end > e.start ? end > low : start >= low
            guard start < high, inside else { continue }
            all.append(Block(event: e, from: max(start, low), to: max(min(end, high), max(start, low))))
        }
        all.sort { $0.from != $1.from ? $0.from < $1.from : $0.to > $1.to }
        var out: [Block] = [], group: [Block] = [], limit = -Double.infinity
        for b in all {
            if b.from >= limit { out += columns(group); group = [] }
            group.append(b)
            limit = max(limit, Self.bottom(b))
        }
        return out + columns(group)
    }

    /// Media hora es lo mínimo que se dibuja.
    private static func bottom(_ b: Block) -> Double { max(b.to, b.from + 0.5) }

    /// Reparte en columnas lo que coincide: primero la planificación y a su derecha los eventos.
    private func columns(_ group: [Block]) -> [Block] {
        var out: [Block] = [], used = 0
        for activities in [true, false] {
            var ends: [Double] = []
            for var b in group where b.event.isActivity == activities {
                if let free = ends.firstIndex(where: { $0 <= b.from }) {
                    b.column = used + free
                    ends[free] = Self.bottom(b)
                } else {
                    b.column = used + ends.count
                    ends.append(Self.bottom(b))
                }
                out.append(b)
            }
            used += ends.count
        }
        return out.map { var b = $0; b.columns = used; return b }
    }

    /// Todo el día, y también lo que queda fuera de las horas visibles, para que no se pierda nada.
    private var strip: [CalEvent] {
        let shown = Set(blocks.map(\.id))
        return model.itemsOn(model.selected).filter { $0.allDay || !shown.contains($0.id) }
    }

    var body: some View {
        let size = 13 * style.eventScale
        VStack(alignment: .leading, spacing: 8) {
            if !strip.isEmpty {
                VStack(spacing: 4) { ForEach(strip) { stripRow($0, size) } }
            }
            GeometryReader { geo in
                let hours = Double(last - first)
                let gutter = size * (model.library.use24h ? 3.3 : 4.6)
                let pad = size
                let hourH = max(size * 2.6, (geo.size.height - pad * 2) / hours)
                ScrollViewReader { proxy in
                    ScrollView {
                        ZStack(alignment: .topLeading) {
                            VStack(spacing: 0) {
                                ForEach(first..<last, id: \.self) { h in slot(h, size, gutter).frame(height: hourH, alignment: .top).id(h) }
                                line(last, size, gutter).frame(height: 0, alignment: .top)
                            }
                            TimelineView(.everyMinute) { t in
                                ZStack(alignment: .topLeading) {
                                    if closed { pastShade(clock(t.date), hourH, geo.size.width) }
                                    ForEach(blocks) { b in
                                        let w = max(0, geo.size.width - gutter) / Double(b.columns)
                                        let h = max(size * 1.3, (b.to - b.from) * hourH) - 2
                                        block(b, size, past: isPast(b.event, t.date), short: h < size * 1.7)
                                            .frame(width: max(0, w - 3), height: h)
                                            .offset(x: gutter + w * Double(b.column), y: (b.from - Double(first)) * hourH + 1)
                                    }
                                }
                            }
                            TimelineView(.everyMinute) { t in nowLine(t.date, hourH, gutter, geo.size.width, size) }
                                .allowsHitTesting(false)
                        }
                        .padding(.top, pad)
                        // Sitio para los botones que flotan sobre las horas.
                        .padding(.bottom, closed ? 56 : pad)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: model.selected, initial: true) {
                        if let hour = opening { proxy.scrollTo(hour, anchor: .top) }
                    }
                    .onChange(of: model.page) {
                        if closed, model.page == .day, let hour = opening { proxy.scrollTo(hour, anchor: .top) }
                    }
                }
            }
        }
        .foregroundStyle(palette.text.color)
    }

    private var isToday: Bool { Calendar.current.isDateInToday(model.selected) }

    /// Primera hora que se ve: la actual si es hoy; si no, la del primer evento.
    private var opening: Int? {
        if closed && isToday { return min(last - 1, max(first, Int(clock(Date())) - 1)) }
        return blocks.first.map { max(first, Int($0.from) - 1) }
    }

    private func isPast(_ e: CalEvent, _ now: Date) -> Bool {
        // Un recordatorio sin hacer sigue pendiente aunque haya pasado su hora.
        closed && isToday && e.end <= now && !(e.isReminder && !e.completed)
    }

    @ViewBuilder private func pastShade(_ now: Double, _ hourH: Double, _ width: Double) -> some View {
        if isToday && now > Double(first) {
            palette.text.color.opacity(0.06)
                .frame(width: width, height: (min(now, Double(last)) - Double(first)) * hourH)
                .allowsHitTesting(false)
        }
    }

    private func line(_ hour: Int, _ size: Double, _ gutter: Double) -> some View {
        HStack(spacing: 0) {
            Text(Fmt.time(date(at: hour), model.library))
                .font(style.font(size * 0.82, 4)).foregroundStyle(palette.secondary.color)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: gutter - 6, alignment: .leading)
            palette.secondary.color.opacity(0.35).frame(height: 0.7)
        }
        .frame(height: 0)
    }

    private func slot(_ hour: Int, _ size: Double, _ gutter: Double) -> some View {
        Button { model.sheet = .new(date(at: hour)) } label: {
            Color.clear.contentShape(Rectangle()).overlay(alignment: .top) { line(hour, size, gutter) }
        }
        .buttonStyle(.plain)
        .disabled(!model.authorized)
        .accessibilityLabel("Nuevo evento a las \(Fmt.time(date(at: hour), model.library))")
    }

    private func block(_ b: Block, _ size: Double, past: Bool, short: Bool) -> some View {
        let e = b.event
        let checks = closed && (e.isReminder || e.isActivity)
        return Button { model.sheet = .edit(e) } label: {
            eventBlock(e, size, checks, short)
                .clipped()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) { if checks { check(e, size, short) } }
        .saturation(past ? 0.5 : 1)
        .opacity(past ? 0.45 : 1)
    }

    /// Eventos en color sólido; recordatorios y rutinas, en tono suave.
    private func eventBlock(_ e: CalEvent, _ size: Double, _ checks: Bool, _ short: Bool) -> some View {
        let radius = max(9, style.cornerRadius)
        let soft = e.isReminder || e.isActivity
        let left = e.isActivity ? 0.32 : 1.0
        let right = e.isActivity ? 0.14 : e.isReminder ? 0.26 : 1.0
        return HStack(alignment: .top, spacing: 2) {
            Image(systemName: icon(e)).font(.system(size: size * 0.85, weight: .semibold))
                .foregroundStyle(e.isActivity ? palette.text.color : e.color.ink)
                .frame(width: size * 1.9, height: size * (short ? 1.2 : 1.7))
                .frame(maxHeight: .infinity, alignment: .top)
                .background(e.color.color.opacity(left), in: DualShape(radius: radius, leading: true))
                .background(palette.card.color, in: DualShape(radius: radius, leading: true))
            VStack(alignment: .leading, spacing: 1) {
                Text(e.title.isEmpty ? L("Sin título") : e.title)
                    .font(style.font(size, max(5, style.eventWeight))).strikethrough(e.completed)
                if !short {
                    Text(Fmt.span(e, model.library) + (e.location.isEmpty ? "" : " · " + e.location))
                        .font(style.font(size * 0.8, 3)).opacity(0.75)
                }
            }
            .lineLimit(1)
            .padding(.vertical, short ? 0 : 2).padding(.leading, 7).padding(.trailing, checks ? size * 2 : 7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(soft ? palette.text.color : e.color.ink)
            .background(e.color.color.opacity(right), in: DualShape(radius: radius, leading: false))
            .background(palette.card.color, in: DualShape(radius: radius, leading: false))
        }
    }

    private func check(_ e: CalEvent, _ size: Double, _ short: Bool) -> some View {
        Button { withAnimation { model.toggleDone(e) } } label: {
            Image(systemName: e.completed ? "checkmark.circle.fill" : "circle").font(.system(size: size * 1.2)).foregroundStyle(e.color.color)
                .frame(width: size * 2.4, height: size * (short ? 1.2 : 1.7)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(e.completed ? "Marcar como pendiente" : "Marcar como hecho")
    }

    private func icon(_ e: CalEvent) -> String { e.completed ? "checkmark" : e.isReminder && e.symbol == "checklist" ? "circle" : e.symbol }

    private func stripRow(_ e: CalEvent, _ size: Double) -> some View {
        Button { model.sheet = .edit(e) } label: {
            HStack(spacing: 2) {
                Image(systemName: icon(e)).font(.system(size: size * 0.85, weight: .semibold)).foregroundStyle(e.color.ink)
                    .frame(width: size * 1.9).frame(maxHeight: .infinity)
                    .background(e.color.color, in: DualShape(radius: size, leading: true))
                HStack {
                    Text(e.title).font(style.font(size, max(4, style.eventWeight))).strikethrough(e.completed)
                    Spacer(minLength: 4)
                    Text(e.allDay ? L("Todo el día") : Fmt.time(e.start, model.library)).font(style.font(size * 0.8, 3)).opacity(0.75)
                }
                .foregroundStyle(e.isReminder || e.isActivity ? palette.text.color : e.color.ink)
                .padding(.leading, 9).padding(.trailing, closed && e.isReminder ? size * 2.4 : 9).frame(maxHeight: .infinity)
                .background(e.color.color.opacity(e.isReminder || e.isActivity ? 0.22 : 1), in: DualShape(radius: size, leading: false))
            }
            .lineLimit(1)
            .frame(height: size * 1.9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) { if closed && e.isReminder { check(e, size, false) } }
    }

    @ViewBuilder private func nowLine(_ date: Date, _ hourH: Double, _ gutter: Double, _ width: Double, _ size: Double) -> some View {
        let now = clock(date)
        if now >= Double(first) && now <= Double(last) {
            let y = (now - Double(first)) * hourH
            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    Circle().fill(palette.holiday.color).frame(width: 8, height: 8)
                    palette.holiday.color.frame(height: closed ? 2 : 1.5)
                }
                .frame(width: max(0, width - gutter + 4), height: 8)
                .offset(x: gutter - 4, y: y - 4)
                if closed {
                    Text(Fmt.time(date, model.library)).font(style.font(size * 0.82, 6)).foregroundStyle(palette.holiday.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(width: gutter - 6, height: size * 1.4)
                        .background(palette.holiday.color, in: Capsule())
                        .offset(y: y - size * 0.7)
                }
            }
        }
    }
}
