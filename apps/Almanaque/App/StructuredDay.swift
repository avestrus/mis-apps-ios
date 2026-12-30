import SwiftUI

/// Vista del día inspirada en Structured: cápsulas unidas por una línea, huecos libres y eventos que se marcan como hechos.
struct StructuredDay: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette
    /// Título del día y botones de crear, para el iPhone cerrado.
    let showsActions: Bool

    private enum Item: Identifiable {
        case edge(Int, start: Bool)
        case gap(from: Double, to: Double)
        case event(CalEvent, overlaps: Bool)
        var id: String {
            switch self {
            case .edge(let h, let start): "edge\(h)\(start)"
            case .gap(let a, _): "gap\(a)"
            case .event(let e, _): e.id
            }
        }
        var color: Color? { if case .event(let e, _) = self { e.color.color } else { nil } }
    }

    private var size: Double { 15 * style.eventScale }
    private var pill: Double { size * 3 }

    private func items(_ clock: DayClock) -> [Item] {
        let first = model.library.timelineStart, last = max(model.library.timelineEnd, first + 1)
        let limit = clock.date(Double(max(last, 24)))
        let events = (model.events + model.activities(model.selected)).filter { !$0.allDay && $0.start < limit && ($0.end > model.selected || $0.start == model.selected) }.sorted { $0.start < $1.start }
        var out: [Item] = [], cursor = Double(first), startShown = false
        func start() { if !startShown { out.append(.edge(first, start: true)); startShown = true } }
        for e in events {
            let a = max(0, clock.hour(e.start)), b = clock.hour(e.end)
            if a >= Double(first) { start() }
            if startShown && a - cursor >= 0.25 { out.append(.gap(from: cursor, to: a)) }
            let previous = events.prefix(while: { $0.id != e.id })
            out.append(.event(e, overlaps: previous.contains { $0.end > e.start }))
            cursor = max(cursor, b)
        }
        start()
        if Double(last) - cursor >= 0.25 { out.append(.gap(from: cursor, to: Double(last))) }
        out.append(.edge(last, start: false))
        return out
    }

    var body: some View {
        let clock = DayClock(day: model.selected)
        let list = items(clock)
        let allDay = model.eventsOn(model.selected).filter(\.allDay)
        VStack(alignment: .leading, spacing: 8) {
            if showsActions { header }
            UnplacedNote(style: style, palette: palette)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(allDay) { allDayRow($0) }
                    if !allDay.isEmpty { Color.clear.frame(height: 6) }
                    TimelineView(.everyMinute) { t in
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                                row(item, above: i > 0 ? list[i - 1].color : nil, below: i + 1 < list.count ? list[i + 1].color : nil,
                                    first: i == 0, last: i == list.count - 1, clock: clock, now: t.date)
                            }
                        }
                    }
                }
                .padding(.bottom, 14)
            }
            .scrollIndicators(.hidden)
        }
        .foregroundStyle(palette.text.color)
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text(Fmt.string(model.selected, "EEEdMMM").prefix(1).uppercased() + Fmt.string(model.selected, "EEEdMMM").dropFirst())
                .font(style.font(17 * style.titleScale, 6)).lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            Button { model.sheet = .reminders } label: { Image(systemName: "checklist").frame(width: 36, height: 36).background(palette.card.color, in: Circle()) }
                .accessibilityLabel("Recordatorios")
            Button { model.sheet = .routine(nil, onlyDay: false) } label: { Image(systemName: "calendar.day.timeline.left").frame(width: 36, height: 36).background(palette.card.color, in: Circle()) }
                .accessibilityLabel("Plantilla del día")
            Button { model.sheet = .edit(nil) } label: {
                Image(systemName: "plus").fontWeight(.bold).foregroundStyle(palette.selectionText.color).frame(width: 36, height: 36).background(palette.selection.color, in: Circle())
            }
            .accessibilityLabel("Nuevo evento")
        }
        .buttonStyle(.plain)
        .disabled(!model.authorized)
    }

    private func allDayRow(_ e: CalEvent) -> some View {
        Button { model.sheet = .edit(e) } label: {
            HStack(spacing: 8) {
                Image(systemName: e.symbol).foregroundStyle(.white).font(.system(size: size * 0.75, weight: .semibold))
                    .frame(width: size * 1.7, height: size * 1.7).background(e.color.color, in: Circle())
                Text(e.title).strikethrough(model.isDone(e)).font(style.font(size, max(4, style.eventWeight))).lineLimit(1)
                Spacer(minLength: 4)
                Text(e.isReminder ? "Recordatorio" : "Todo el día").font(style.font(size * 0.8, 3)).foregroundStyle(palette.secondary.color)
            }
            .padding(6).padding(.trailing, 6)
            .background(e.color.color.opacity(0.22), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }

    @ViewBuilder private func row(_ item: Item, above: Color?, below: Color?, first: Bool, last: Bool, clock: DayClock, now: Date) -> some View {
        switch item {
        case .edge(let hour, let start):
            HStack(spacing: 12) {
                Image(systemName: start ? "sun.max.fill" : "moon.fill").font(.system(size: size, weight: .semibold))
                    .foregroundStyle(start ? RGBA(0xFFA63D).color : RGBA(0x5B5FC7).color)
                    .frame(width: size * 2.1, height: size * 2.1).background(palette.card.color, in: Circle())
                    .frame(width: pill)
                Text(Fmt.time(clock.date(Double(hour)), model.library)).font(style.font(size * 0.85, 4)).foregroundStyle(palette.secondary.color)
                Text(start ? "Empieza el día" : "Fin del día").font(style.font(size * 0.95, 4))
            }
            .padding(.vertical, 1)
        case .gap(let a, let b):
            Button { model.sheet = .new(clock.date(a)) } label: {
                HStack(spacing: 12) {
                    connector(above, below).frame(width: pill, height: min(76, max(30, (b - a) * 16)))
                    Label("\(length(b - a)) libres", systemImage: "clock").font(style.font(size * 0.85, 3)).foregroundStyle(palette.secondary.color)
                    Spacer(minLength: 0)
                    Image(systemName: "plus.circle").foregroundStyle(palette.secondary.color).padding(.trailing, 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.authorized)
        case .event(let e, let overlaps):
            eventRow(e, overlaps, clock, now).padding(.vertical, 2)
        }
    }

    private func connector(_ above: Color?, _ below: Color?) -> some View {
        let gray = palette.secondary.color
        return GeometryReader { geo in
            Path { p in p.move(to: CGPoint(x: geo.size.width / 2, y: 3)); p.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height - 3)) }
                .stroke(LinearGradient(colors: [above ?? gray, below ?? gray], startPoint: .top, endPoint: .bottom),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [3, 6]))
        }
    }

    private func eventRow(_ e: CalEvent, _ overlaps: Bool, _ clock: DayClock, _ now: Date) -> some View {
        let hours = max(0, e.end.timeIntervalSince(e.start) / 3600)
        let done = model.isDone(e)
        let progress: Double = e.end <= now || hours == 0 ? (e.start <= now ? 1 : 0) : min(max(now.timeIntervalSince(e.start) / e.end.timeIntervalSince(e.start), 0), 1)
        let running = progress > 0 && progress < 1
        return HStack(spacing: 12) {
            Capsule().fill(e.color.color.opacity(e.isActivity ? 0.2 : running ? 0.45 : 1))
                .overlay(alignment: .top) {
                    // La cápsula del evento en curso se va llenando.
                    if running { GeometryReader { g in e.color.color.opacity(e.isActivity ? 0.35 : 1).frame(height: g.size.height * progress) } }
                }
                .clipShape(Capsule())
                .overlay { Image(systemName: e.symbol).font(.system(size: size * 1.2, weight: .semibold)).foregroundStyle(e.isActivity ? e.color.color : .white) }
                .overlay { if e.isActivity { Capsule().strokeBorder(e.color.color.opacity(0.7), lineWidth: 1.5) } }
                .frame(width: pill, height: min(size * 10, max(pill, hours * size * 2.8)))
            Button { model.sheet = .edit(e) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.span(e, model.library) + (hours > 0 ? " (\(length(hours)))" : ""))
                        .font(style.font(size * 0.8, 3)).foregroundStyle(palette.secondary.color).lineLimit(1).minimumScaleFactor(0.7)
                    Text(e.title.isEmpty ? L("Sin título") : e.title).font(style.font(size * 1.1, max(5, style.eventWeight))).lineLimit(2)
                        .strikethrough(done).opacity(done ? 0.55 : 1)
                    if !e.notes.isEmpty { Text(e.notes).font(style.font(size * 0.8, 3)).foregroundStyle(palette.secondary.color).lineLimit(2) }
                    if !e.location.isEmpty { Text(e.location).font(style.font(size * 0.8, 3)).foregroundStyle(palette.secondary.color).lineLimit(1) }
                    if running { Text("Quedan \(length(e.end.timeIntervalSince(now) / 3600))").font(style.font(size * 0.8, 5)).foregroundStyle(e.color.color) }
                    if overlaps { Label("Coincide con otro evento", systemImage: "exclamationmark.triangle").font(style.font(size * 0.75, 4)).foregroundStyle(palette.holiday.color) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button { withAnimation { model.toggleDone(e) } } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: size * 1.6)).foregroundStyle(e.color.color)
                    .frame(width: 40, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(done ? "Marcar como pendiente" : "Marcar como hecho")
        }
    }

    private func length(_ hours: Double) -> String {
        let m = Int((hours * 60).rounded(.up))
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
}
