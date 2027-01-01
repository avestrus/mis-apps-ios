import SwiftUI

/// Línea temporal del día elegido, entre las horas que marque el usuario.
struct DayTimeline: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette
    /// Con el iPhone cerrado marca lo que ya ha pasado y se abre en la hora actual.
    var closed = false

    private struct Drag {
        let block: DayBlock
        let startY: Double
        var y: Double
        /// Lo que se ha desplazado la lista sola durante el arrastre.
        var scrolled = 0.0
        /// Hora a la que caerá al soltarlo.
        var hour: Double
        var speed = 0.0
        var time = Date()
        /// Con el dedo lento se ajusta de cinco en cinco minutos desde aquí; rápido, a los cuartos o las medias.
        var fine: (finger: Double, hour: Double)?
    }

    /// Posición de la lista; es una clase para no redibujar en cada paso.
    private final class Offset { var y = 0.0 }

    /// Datos del gesto; tampoco redibujan nada.
    private final class Session { var drag: Drag? }

    /// El bloque levantado. Solo cambia al empezar y al soltar.
    @State private var lifted: String?
    @State private var session = Session()
    /// Lo que cambia con el dedo: solo lo leen el bloque levantado y su hora.
    @State private var live = LiveDrag()
    @State private var dropped = Date.distantPast
    @State private var offset = Offset()
    @State private var position = ScrollPosition()

    private var first: Int { model.library.timelineStart }
    private var last: Int { max(model.library.timelineEnd, first + 1) }
    private var dayStart: Date { Calendar.current.startOfDay(for: model.selected) }

    private func date(at hour: Int) -> Date {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: hour / 24, to: dayStart)!
        return cal.date(bySettingHour: hour % 24, minute: 0, second: 0, of: day) ?? day
    }

    private func clock(_ d: Date) -> Double { DayClock(day: dayStart).hour(d) }

    private var blocks: [DayBlock] {
        DayBlock.blocks(model.events + model.activities(model.selected), day: dayStart, first: first, last: last)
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
                                    placed(b, size, hourH, gutter, geo.size.width, geo.frame(in: .global), t.date)
                                }
                            }
                        }
                        TimelineView(.everyMinute) { t in nowLine(t.date, hourH, gutter, geo.size.width, size) }
                            .allowsHitTesting(false)
                        if lifted != nil { dropTime(hourH, gutter, size) }
                    }
                    .padding(.top, pad)
                    // Sitio para los botones que flotan sobre las horas.
                    .padding(.bottom, closed ? 56 : pad)
                }
                .scrollIndicators(.hidden)
                .scrollDisabled(lifted != nil)
                .scrollPosition($position)
                .onScrollGeometryChange(for: Double.self) { Double($0.contentOffset.y + $0.contentInsets.top) } action: { _, new in
                    if session.drag == nil { offset.y = new }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: model.selected, initial: true) {
                    if let hour = opening { position.scrollTo(y: Double(hour - first) * hourH) }
                }
                .onChange(of: model.page) {
                    if closed, model.page == .day, let hour = opening { position.scrollTo(y: Double(hour - first) * hourH) }
                }
            }
        }
        .overlay(alignment: .bottomLeading) { NoticeView(palette: palette).padding(.bottom, 7) }
        .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { old, new in old == nil && new != nil }
        .foregroundStyle(palette.text.color)
    }

    private var isToday: Bool { Calendar.current.isDateInToday(model.selected) }

    /// Primera hora que se ve: la actual si es hoy; si no, la del primer evento.
    private var opening: Int? {
        if closed && isToday { return min(last - 1, max(first, Int(clock(Date())) - 1)) }
        return blocks.first.map { max(first, Int($0.from) - 1) }
    }

    private func isPast(_ e: CalEvent, _ now: Date) -> Bool {
        // Lo que se puede marcar y sigue sin hacer no se apaga aunque haya pasado su hora.
        closed && isToday && e.end <= now && (e.completed || !(e.isReminder || e.isActivity))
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

    /// Un bloque en su hora y su columna; si está levantado, donde va el dedo.
    private func placed(_ b: DayBlock, _ size: Double, _ hourH: Double, _ gutter: Double, _ width: Double, _ area: CGRect, _ now: Date) -> some View {
        let w: Double = max(0, width - gutter) / Double(b.columns)
        let h: Double = max(size * 1.3, (b.to - b.from) * hourH) - 2
        let up: Bool = lifted == b.id
        let x: Double = gutter + w * Double(b.column)
        let y: Double = (b.from - Double(first)) * hourH + 1
        let past = isPast(b.event, now)
        let content = LiveBlock(live: live, on: up, from: b.from) { moved in block(b, size, h, moved: moved, past: past) }
            .frame(width: max(0, w - 3), height: h)
            .compositingGroup()
        return content
            .scaleEffect(up ? 1.04 : 1)
            .shadow(color: Color.black.opacity(up ? 0.3 : 0), radius: up ? 10 : 0, y: up ? 5 : 0)
            .gesture(HoldDrag { state, py in held(b, state, py, hourH, area) })
            .modifier(Follow(live: live, on: up, x: x, y: y, top: Double(first), hourH: hourH))
            .zIndex(up ? 1 : 0)
    }

    private func block(_ b: DayBlock, _ size: Double, _ h: Double, moved: Double, past: Bool) -> some View {
        var e = b.event
        e.start += moved * 3600
        e.end += moved * 3600
        let checks = closed && (e.isReminder || e.isActivity)
        let short = h < size * 1.7
        return eventBlock(e, size, h, checks, short)
            .clipped()
            .contentShape(Rectangle())
            .onTapGesture {
                // Al soltar un bloque no debe abrirse.
                if lifted == nil && Date().timeIntervalSince(dropped) > 0.4 { model.sheet = .edit(b.event) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .overlay(alignment: .topTrailing) {
                if checks { check(b.event, size, short).visualEffect { v, g in v.offset(y: Self.stick(g, h)) } }
            }
            .saturation(past ? 0.5 : 1)
            .opacity(past ? 0.45 : 1)
    }

    /// El título de un bloque largo baja con la lista mientras quede bloque a la vista.
    nonisolated private static func stick(_ g: GeometryProxy, _ h: Double) -> Double {
        let y = Double(g.frame(in: .scrollView(axis: .vertical)).minY)
        return min(max(0, -y), max(0, h - Double(g.size.height)))
    }

    // MARK: Arrastrar

    private func clamp(_ hour: Double, _ b: DayBlock) -> Double {
        min(max(hour, Double(first)), max(Double(first), Double(last) - (b.to - b.from)))
    }

    /// Hora exacta que marca el dedo.
    private func finger(_ hourH: Double) -> Double {
        guard let drag = session.drag else { return 0 }
        return clamp(drag.block.from + (drag.y - drag.startY + drag.scrolled) / hourH, drag.block)
    }

    /// Calcula la hora en la que caerá: cuanto más rápido va el dedo, mayores son los saltos.
    private func aim(_ hourH: Double) {
        guard var d = session.drag else { return }
        let at = finger(hourH)
        // Dos umbrales, para que no cambie de salto a cada momento.
        if d.fine == nil && d.speed < 45 { d.fine = (at, d.hour) } else if d.fine != nil && d.speed > 130 { d.fine = nil }
        if let fine = d.fine {
            d.hour = clamp(fine.hour + ((at - fine.finger) * 12).rounded() / 12, d.block)
        } else {
            let perHour: Double = d.speed > 600 ? 2 : 4
            d.hour = clamp((at * perHour).rounded() / perHour, d.block)
        }
        session.drag = d
        live.at = at
        if live.hour != d.hour { live.hour = d.hour }
    }

    private func held(_ b: DayBlock, _ state: UIGestureRecognizer.State, _ y: Double, _ hourH: Double, _ area: CGRect) {
        switch state {
        case .began:
            guard model.canMove(b.event) else { model.show(MoveNotice(text: L("Este evento no se puede mover"))); return }
            session.drag = Drag(block: b, startY: y, y: y, hour: b.from, fine: (b.from, b.from))
            live.at = b.from
            live.hour = b.from
            withAnimation(.snappy(duration: 0.2)) { lifted = b.id }
            model.dragging = true
            autoscroll(hourH, area)
        case .changed:
            guard var d = session.drag else { return }
            let now = Date(), gap = now.timeIntervalSince(d.time)
            // Tras una pausa no cuenta la velocidad de antes.
            let speed = abs(y - d.y) / max(gap, 0.004)
            d.speed = gap > 0.15 ? 0 : d.speed * 0.7 + speed * 0.3
            d.time = now
            d.y = y
            session.drag = d
            aim(hourH)
        case .ended:
            guard let d = session.drag else { return }
            let minutes = Int(((d.hour - b.from) * 60).rounded())
            withAnimation(.snappy(duration: 0.2)) {
                finish()
                model.move(b.event, by: minutes)
            }
        default:
            finish()
        }
    }

    private func finish() {
        if session.drag != nil { dropped = Date() }
        session.drag = nil
        lifted = nil
        model.dragging = false
    }

    /// Con el dedo cerca del borde, la lista avanza sola.
    private func autoscroll(_ hourH: Double, _ area: CGRect) {
        let content = Double(last - first) * hourH + 13 * style.eventScale + (closed ? 56 : 13 * style.eventScale)
        let limit = max(0, content - Double(area.height))
        // Con el iPhone abierto suele caber el día entero y no hay nada que desplazar.
        guard limit > 1 else { return }
        Task {
            while let d = session.drag {
                try? await Task.sleep(for: .milliseconds(16))
                guard abs(d.y - d.startY) > 8 else { continue }
                // Cuanto más cerca del borde, más deprisa.
                let up = Double(area.minY) + 50 - d.y, down = d.y - Double(area.maxY) + 50
                let step = up > 0 ? -min(12, 2 + up * 0.2) : down > 0 ? min(12, 2 + down * 0.2) : 0
                let target = min(max(0, offset.y + step), limit)
                guard step != 0, abs(target - offset.y) > 0.5, session.drag != nil else { continue }
                session.drag?.scrolled += target - offset.y
                // Mientras la lista corre, se ajusta a los cuartos.
                session.drag?.speed = 300
                session.drag?.time = Date()
                aim(hourH)
                offset.y = target
                position.scrollTo(y: target)
            }
        }
    }

    private func dropTime(_ hourH: Double, _ gutter: Double, _ size: Double) -> some View {
        let day = dayStart, library = model.library
        return LiveBlock(live: live, on: true, from: 0) { h in
            Text(Fmt.time(DayClock(day: day).date(h), library)).font(style.font(size * 0.9, 7)).foregroundStyle(palette.selectionText.color)
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(width: gutter - 4, height: size * 1.6)
                .background(palette.selection.color, in: Capsule())
                .offset(y: (h - Double(first)) * hourH - size * 0.8)
                .sensoryFeedback(.selection, trigger: h)
        }
        .allowsHitTesting(false)
    }

    /// Eventos en color sólido; recordatorios y rutinas, en tono suave.
    private func eventBlock(_ e: CalEvent, _ size: Double, _ h: Double, _ checks: Bool, _ short: Bool) -> some View {
        let radius = max(9, style.cornerRadius)
        let soft = e.isReminder || e.isActivity
        let left = e.isActivity ? 0.32 : 1.0
        let right = e.isActivity ? 0.14 : e.isReminder ? 0.26 : 1.0
        return HStack(alignment: .top, spacing: 2) {
            Image(systemName: icon(e)).font(.system(size: size * 0.85, weight: .semibold))
                .foregroundStyle(e.isActivity ? palette.text.color : e.color.ink)
                .frame(width: size * 1.9, height: size * (short ? 1.2 : 1.7))
                .visualEffect { v, g in v.offset(y: Self.stick(g, h)) }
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
            .visualEffect { v, g in v.offset(y: Self.stick(g, h)) }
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

/// Posición y hora del bloque que se arrastra. Va aparte para que mover el dedo no redibuje el día entero.
@MainActor @Observable
final class LiveDrag {
    var at = 0.0
    var hour = 0.0
}

/// Solo se redibuja al cambiar la hora en la que caerá el bloque.
private struct LiveBlock<Content: View>: View {
    let live: LiveDrag
    let on: Bool
    let from: Double
    @ViewBuilder let content: (Double) -> Content
    var body: some View { content(on ? live.hour - from : 0) }
}

/// Coloca el bloque; si está levantado, sigue al dedo.
private struct Follow: ViewModifier {
    let live: LiveDrag
    let on: Bool
    let x: Double
    let y: Double
    let top: Double
    let hourH: Double
    func body(content: Content) -> some View {
        content.offset(x: x, y: on ? (live.at - top) * hourH + 1 : y)
    }
}
