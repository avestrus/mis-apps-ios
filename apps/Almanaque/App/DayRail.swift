import SwiftUI

/// Resumen vertical del día, en la franja bajo la hora y la batería del iPhone Duo.
struct DayRail: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette
    let screen: ScreenLayout
    /// Altura que ocupa el bloque de estado del sistema en esta pantalla.
    let statusHeight: Double

    /// Final del bloque de estado si el sistema lo ha alargado, por ejemplo con actividades en directo.
    @State private var statusEnd = 0.0

    private struct Stop: Identifiable {
        var events: [CalEvent]
        var y: Double
        var height: Double
        var id: String { events[0].id }

        /// Ya ha terminado todo lo que agrupa.
        func isPast(_ now: Date?) -> Bool { now.map { n in events.allSatisfy { $0.end <= n } } ?? false }
        /// El que se enseña: el que está en curso o, si no, el siguiente.
        func lead(_ now: Date?) -> CalEvent {
            guard let now else { return events[0] }
            return events.first { $0.start <= now && $0.end > now } ?? events.first { $0.start > now } ?? events[0]
        }
        func progress(_ now: Date?) -> Double? {
            let e = lead(now)
            guard let now, e.start <= now, e.end > now else { return nil }
            return now.timeIntervalSince(e.start) / e.end.timeIntervalSince(e.start)
        }
    }

    private var from: Double { style.railFullDay ? 0 : Double(model.library.timelineStart) }
    private var to: Double { style.railFullDay ? 24 : Double(max(model.library.timelineEnd, model.library.timelineStart + 1)) }

    var body: some View {
        let clock = DayClock(day: model.selected)
        let tint = style.railTint(palette)
        let icon = style.railIconSize
        GeometryReader { geo in
            let axis = geo.size.width / 2 - (style.railHours ? 11 : 0) + screen.railShift
            let top = max(statusHeight, statusEnd) + screen.railTop
            // Distancia fija bajo el bloque de estado; los márgenes guardados se miden desde aquí.
            let lineTop = top + icon + 22
            let length = max(60, geo.size.height - lineTop - 58 - screen.railBottom)
            let isToday = Calendar.current.isDateInToday(model.selected)

            ZStack(alignment: .topLeading) {
                Color.clear.frame(height: max(0, geo.size.height - top)).contentShape(Rectangle())
                    .onTapGesture { model.show(.day) }
                    .offset(y: top)
                    .accessibilityHidden(true)
                TimelineView(.everyMinute) { t in
                    let now = isToday ? min(max((clock.hour(t.date) - from) / (to - from), 0), 1) : nil
                    ZStack(alignment: .topLeading) {
                        line(tint, length, now).offset(x: axis - 6, y: lineTop)
                        end(from, tint, axis).offset(y: lineTop)
                        end(to, tint, axis).offset(y: lineTop + length)
                    }
                }
                .allowsHitTesting(false)

                TimelineView(.everyMinute) { t in
                    let date: Date? = isToday ? t.date : nil
                    let place = min(max((clock.hour(t.date) - from) / (to - from), 0), 1) * length
                    let showsNow = isToday && place > 0 && place < length
                    let up = style.railMode == .minimal ? icon / 2 : 0
                    ZStack(alignment: .topLeading) {
                        let marks = stops(clock, length, date)
                        let placed = tracks(segments(clock, length), marks, up)
                        ForEach(placed) { t in
                            segment(t.stop, date, icon, axis, beside: t.beside).offset(y: lineTop + t.stop.y)
                        }
                        ForEach(marks) { stop in
                            // La hora de un evento cede el sitio a la hora actual si coinciden.
                            let covered = showsNow && abs(stop.y - up + icon / 2 - place) < 13
                            marker(stop, icon, tint, axis, geo.size.width, date, hidesHour: covered)
                                .offset(y: lineTop + stop.y - up)
                        }
                        if showsNow { nowMark(t.date, icon, axis, geo.size.width).offset(y: lineTop + place) }
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                // Unos puntos de diferencia son normales; más, es que el bloque ha crecido.
                let bottom = StatusProbe.bottom
                let end = bottom > statusHeight + 20 && bottom < 420 ? bottom : 0
                if end != statusEnd { withAnimation(.smooth) { statusEnd = end } }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private struct Track: Identifiable {
        let stop: Stop
        let beside: Bool
        var id: String { stop.id }
    }

    /// Las rutinas van sobre la línea; solo la que coincide con un evento u otra rutina se aparta a su lado.
    private func tracks(_ segments: [Stop], _ marks: [Stop], _ up: Double) -> [Track] {
        var out: [Track] = [], free = 0.0
        let clock = DayClock(day: model.selected)
        for s in segments.sorted(by: { $0.y < $1.y }) {
            let end = s.y + s.height
            let a = clock.hour(s.events[0].start), b = clock.hour(s.events[0].end)
            let hit = marks.contains { m in
                if m.events.contains(where: { clock.hour($0.start) < b && clock.hour($0.end) > a }) { return true }
                // Un evento corto se dibuja más largo de lo que dura: que no esconda una rutina breve.
                let hidden = min(end, m.y - up + m.height) - max(s.y, m.y - up)
                return hidden > s.height * 0.4
            }
            let beside = hit || s.y < free
            if !beside { free = end }
            out.append(Track(stop: s, beside: beside))
        }
        return out
    }

    private func segments(_ clock: DayClock, _ length: Double) -> [Stop] {
        let scale = length / (to - from)
        return model.activities(model.selected).compactMap { e in
            let a = max(clock.hour(e.start), from), b = min(clock.hour(e.end), to)
            guard b > a else { return nil }
            return Stop(events: [e], y: (a - from) * scale + 1, height: max(6, (b - a) * scale - 2))
        }
    }

    private func segment(_ s: Stop, _ now: Date?, _ icon: Double, _ axis: Double, beside: Bool) -> some View {
        let e = s.events[0], past = s.isPast(now) && s.events[0].completed, progress = s.progress(now)
        // Cabe entre el borde y el evento en curso, que es algo mayor.
        let right = axis - icon * 0.6 - 3
        let side = beside ? min(max(12, right - 2), icon * 0.75) : icon
        let width = past ? 5 : side
        return Button { if model.page == .day { model.sheet = .edit(e) } else { model.show(.day) } } label: {
            Capsule().fill(e.color.color.opacity(0.22))
                .background(palette.card.color, in: Capsule())
                .overlay(alignment: .top) { if let progress { e.color.color.opacity(0.4).frame(height: s.height * progress) } }
                .clipShape(Capsule())
                .overlay { Capsule().strokeBorder(e.color.color, lineWidth: 1.3) }
                .overlay {
                    if !past && s.height >= 12 {
                        Image(systemName: e.completed ? "checkmark" : e.symbol).font(.system(size: min(side * 0.5, s.height * 0.62), weight: .semibold)).foregroundStyle(e.color.color)
                    }
                }
                .frame(width: width, height: s.height)
                .opacity(past || e.completed ? 0.5 : 1)
                .frame(width: side).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: beside ? right - side : axis - side / 2)
        .accessibilityLabel("\(e.title), \(Fmt.time(e.start, model.library))")
    }

    private func nowMark(_ now: Date, _ icon: Double, _ axis: Double, _ width: Double) -> some View {
        let x = axis + icon / 2 + 6
        return ZStack(alignment: .leading) {
            Circle().fill(palette.holiday.color).stroke(.white, lineWidth: 1.5).frame(width: 10, height: 10).offset(x: axis - 5)
            if style.railHours {
                Text(Fmt.time(now, model.library)).font(style.font(11 * style.railTextScale, 7)).foregroundStyle(palette.holiday.color)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: max(10, width - x - 3), alignment: .leading)
                    .offset(x: x)
            }
        }
        .frame(height: 0)
        .allowsHitTesting(false)
    }

    /// Coloca los eventos sin que se pisen: los que no caben se agrupan con «+1».
    private func stops(_ clock: DayClock, _ length: Double, _ now: Date?) -> [Stop] {
        let icon = style.railIconSize, scale = length / (to - from)
        let capsules = style.railMode == .structured
        var out: [Stop] = []
        for e in model.eventsOn(model.selected).filter({ !$0.allDay }).sorted(by: { $0.start < $1.start }) {
            let a = max(clock.hour(e.start), from), b = min(clock.hour(e.end), to)
            guard a < to, b >= from, b >= a else { continue }
            let y = capsules ? min((a - from) * scale, length - icon) : (a - from) * scale
            let height = capsules ? min(max(icon, (b - a) * scale - 2), length - y) : icon
            if let last = out.last {
                // Lo pasado se encoge, así que no se agrupa con lo que queda.
                let same = last.isPast(now) == (now.map { e.end <= $0 } ?? false)
                if same && y - last.y < icon + 1 { out[out.count - 1].events.append(e); continue }
                out[out.count - 1].height = max(0, min(last.height, y - last.y - 2))
            }
            out.append(Stop(events: [e], y: y, height: height))
        }
        return out
    }

    @ViewBuilder private func line(_ tint: Color, _ length: Double, _ now: Double?) -> some View {
        let w = style.railLineWidth
        if style.railMode == .structured {
            ZStack(alignment: .top) {
                Path { p in p.move(to: CGPoint(x: 6, y: 0)); p.addLine(to: CGPoint(x: 6, y: length)) }
                    .stroke(tint.opacity(0.55), style: StrokeStyle(lineWidth: w + 1, lineCap: .round, dash: [2, 5]))
                if let now { Capsule().fill(tint).frame(width: w + 1.5, height: length * now).frame(width: 12) }
            }
            .frame(width: 12, height: length)
        } else {
            tint.opacity(0.85).frame(width: w, height: length).frame(width: 12)
        }
    }

    private func end(_ hour: Double, _ tint: Color, _ axis: Double) -> some View {
        ZStack(alignment: .leading) {
            Circle().fill(tint).frame(width: 5, height: 5).offset(x: axis - 2.5)
            if style.railHours {
                Text(String(format: "%02d", hour == 24 ? 24 : Int(hour) % 24))
                    .font(style.font(10 * style.railTextScale, 5)).foregroundStyle(tint).fixedSize()
                    .offset(x: axis + 8)
            }
        }
        .frame(height: 0)
    }

    private func marker(_ stop: Stop, _ icon: Double, _ tint: Color, _ axis: Double, _ width: Double, _ now: Date?, hidesHour: Bool) -> some View {
        let e = stop.lead(now), past = stop.isPast(now), running = stop.progress(now) != nil
        // El evento en curso es algo mayor.
        let side = running ? icon * 1.2 : icon
        let x = axis + icon / 2 + 6
        return ZStack(alignment: .topLeading) {
            if style.railHours && !hidesHour {
                // La hora se encoge antes que cortarse en el borde de la pantalla.
                Text(Fmt.time(max(e.start, model.selected), model.library))
                    .font(style.font(10 * style.railTextScale, running ? 7 : 5)).foregroundStyle(tint)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .frame(width: max(10, width - x - 3), height: icon, alignment: .leading)
                    .offset(x: x)
                    .opacity(past ? 0.45 : 1)
            }
            Group {
                if model.page != .day {
                    // La primera pulsación enseña el día; la siguiente abre el evento.
                    Button { model.show(.day) } label: { badge(stop, side, now) }
                } else if stop.events.count == 1 {
                    Button { model.sheet = .edit(e) } label: { badge(stop, side, now) }
                } else {
                    Menu {
                        ForEach(stop.events) { e in
                            Button { model.sheet = .edit(e) } label: { Label("\(Fmt.time(e.start, model.library)) \(e.title)", systemImage: e.symbol) }
                        }
                    } label: { badge(stop, side, now) }
                }
            }
            .buttonStyle(.plain)
            .offset(x: axis - side / 2)
            .accessibilityLabel(stop.events.map { "\($0.title), \(Fmt.time($0.start, model.library))" }.joined(separator: "; "))
        }
    }

    @ViewBuilder private func badge(_ stop: Stop, _ icon: Double, _ now: Date?) -> some View {
        let e = stop.lead(now)
        let done = stop.events.allSatisfy { model.isDone($0) }
        let progress = stop.progress(now)
        if stop.isPast(now) {
            // Lo que ya ha pasado queda como un punto apagado.
            Circle().fill(e.color.color).saturation(0.5).opacity(0.55).frame(width: 11, height: 11)
                .frame(width: icon, height: icon).contentShape(Rectangle())
        } else {
            let height = max(icon, stop.height)
            Capsule().fill(e.color.color.opacity(progress == nil ? 1 : 0.4))
                .background(palette.card.color, in: Capsule())
                .overlay(alignment: .top) { if let progress { e.color.color.frame(height: height * progress) } }
                .clipShape(Capsule())
                .overlay {
                    Image(systemName: done ? "checkmark" : e.symbol).font(.system(size: icon * 0.48, weight: .semibold)).foregroundStyle(.white)
                }
                .frame(width: icon, height: height)
                .overlay(alignment: .topTrailing) {
                    if stop.events.count > 1 {
                        Text("+\(stop.events.count - 1)").font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                            .padding(.horizontal, 3).padding(.vertical, 1).background(.white, in: Capsule())
                            .fixedSize().offset(x: 7, y: -5)
                    }
                }
                .shadow(color: .black.opacity(progress == nil ? 0.12 : 0.3), radius: progress == nil ? 2 : 4, y: 1)
                .opacity(done ? 0.6 : 1)
                .contentShape(Rectangle())
        }
    }
}

/// iOS no dice cuánto ocupa el bloque de la hora, que crece con las actividades en directo, pero coloca los botones
/// de una barra justo debajo. Una barra invisible con un botón vacío permite medirlo.
struct StatusProbe: View {
    private final class Marker: UIView {
        override var intrinsicContentSize: CGSize { CGSize(width: 24, height: 24) }
    }

    private struct Mark: UIViewRepresentable {
        func makeUIView(context: Context) -> Marker {
            let v = Marker()
            StatusProbe.marker = v
            return v
        }
        func updateUIView(_ v: Marker, context: Context) {}
    }

    private static weak var marker: Marker?

    /// Dónde empieza el hueco libre, en la ventana; 0 si el botón no está en la franja derecha.
    static var bottom: Double {
        guard let marker, let window = marker.window else { return 0 }
        let f = marker.convert(marker.bounds, to: window)
        return f.minX > window.bounds.width - 100 && f.minY > 60 ? Double(f.minY) - 14 : 0
    }

    var body: some View {
        NavigationStack {
            Color.clear.toolbar { ToolbarItem(placement: .primaryAction) { Mark().frame(width: 24, height: 24) } }
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
