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

/// Resumen vertical del día, en la franja bajo la hora y la batería del iPhone Duo.
struct DayRail: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette
    let screen: ScreenLayout
    /// Altura que ocupa el bloque de estado del sistema en esta pantalla.
    let statusHeight: Double

    private struct Stop: Identifiable {
        var events: [CalEvent]
        var y: Double
        var height: Double
        var id: String { events[0].id }
    }

    private var from: Double { style.railFullDay ? 0 : Double(model.library.timelineStart) }
    private var to: Double { style.railFullDay ? 24 : Double(max(model.library.timelineEnd, model.library.timelineStart + 1)) }

    var body: some View {
        let clock = DayClock(day: model.selected)
        let tint = style.railTint(palette)
        let icon = style.railIconSize
        GeometryReader { geo in
            let axis = geo.size.width / 2 - (style.railHours ? 11 : 0) + screen.railShift
            let top = statusHeight + screen.railTop
            let lineTop = top + icon + 22
            let length = max(60, geo.size.height - lineTop - 58 - screen.railBottom)
            let isToday = Calendar.current.isDateInToday(model.selected)

            ZStack(alignment: .topLeading) {
                TimelineView(.everyMinute) { t in
                    let now = isToday ? min(max((clock.hour(t.date) - from) / (to - from), 0), 1) : nil
                    ZStack(alignment: .topLeading) {
                        line(tint, length, now).offset(x: axis - 6, y: lineTop)
                        end(from, tint, axis).offset(y: lineTop)
                        end(to, tint, axis).offset(y: lineTop + length)
                        if let now, now > 0, now < 1 {
                            Circle().fill(palette.holiday.color).stroke(tint, lineWidth: 1).frame(width: 8, height: 8)
                                .offset(x: axis - 4, y: lineTop + length * now - 4)
                        }
                    }
                }
                .allowsHitTesting(false)

                menu(icon, clock).offset(x: axis - icon / 2, y: top)

                ForEach(stops(clock, length)) { stop in
                    marker(stop, icon, tint, axis)
                        .offset(y: lineTop + stop.y - (style.railMode == .minimal ? icon / 2 : 0))
                }
            }
        }
    }

    /// Coloca los eventos sin que se pisen: los que no caben se agrupan con «+1».
    private func stops(_ clock: DayClock, _ length: Double) -> [Stop] {
        let icon = style.railIconSize, scale = length / (to - from)
        let capsules = style.railMode == .structured
        var out: [Stop] = []
        for e in model.eventsOn(model.selected).filter({ !$0.allDay }).sorted(by: { $0.start < $1.start }) {
            let a = max(clock.hour(e.start), from), b = min(clock.hour(e.end), to)
            guard a < to, b >= from, b >= a else { continue }
            let y = capsules ? min((a - from) * scale, length - icon) : (a - from) * scale
            let height = capsules ? min(max(icon, (b - a) * scale - 2), length - y) : icon
            if let last = out.last {
                if y - last.y < icon + 1 { out[out.count - 1].events.append(e); continue }
                out[out.count - 1].height = min(last.height, y - last.y - 2)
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

    private func marker(_ stop: Stop, _ icon: Double, _ tint: Color, _ axis: Double) -> some View {
        let e = stop.events[0]
        return ZStack(alignment: .topLeading) {
            if style.railHours {
                Text(Fmt.time(max(e.start, model.selected), model.library))
                    .font(style.font(10 * style.railTextScale, 5)).foregroundStyle(tint)
                    .lineLimit(1).fixedSize()
                    .frame(height: icon)
                    .offset(x: axis + icon / 2 + 4)
            }
            Group {
                if stop.events.count == 1 {
                    Button { model.sheet = .edit(e) } label: { badge(stop, icon) }
                } else {
                    Menu {
                        ForEach(stop.events) { e in
                            Button { model.sheet = .edit(e) } label: { Label("\(Fmt.time(e.start, model.library)) \(e.title)", systemImage: e.symbol) }
                        }
                    } label: { badge(stop, icon) }
                }
            }
            .buttonStyle(.plain)
            .offset(x: axis - icon / 2)
            .accessibilityLabel(stop.events.map { "\($0.title), \(Fmt.time($0.start, model.library))" }.joined(separator: "; "))
        }
    }

    private func badge(_ stop: Stop, _ icon: Double) -> some View {
        let e = stop.events[0]
        let done = stop.events.allSatisfy { model.isDone($0) }
        return Capsule().fill(e.color.color)
            .overlay {
                Image(systemName: done ? "checkmark" : e.symbol).font(.system(size: icon * 0.48, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: icon, height: max(icon, stop.height))
            .overlay(alignment: .topTrailing) {
                if stop.events.count > 1 {
                    Text("+\(stop.events.count - 1)").font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                        .padding(.horizontal, 3).padding(.vertical, 1).background(.white, in: Capsule())
                        .fixedSize().offset(x: 7, y: -5)
                }
            }
            .shadow(color: .black.opacity(0.12), radius: 2, y: 1)
            .opacity(done ? 0.6 : 1)
            .contentShape(Rectangle())
    }

    /// Sol de día y luna de noche. Al tocarlo: eventos de todo el día y aspecto del resumen.
    private func menu(_ icon: Double, _ clock: DayClock) -> some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let night = Calendar.current.isDateInToday(model.selected) && (hour < 7 || hour >= 20)
        let allDay = model.eventsOn(model.selected).filter(\.allDay)
        return Menu {
            if !allDay.isEmpty {
                Section("Todo el día") {
                    ForEach(allDay) { e in Button { model.sheet = .edit(e) } label: { Label(e.title, systemImage: e.symbol) } }
                }
            }
            Picker("Aspecto", selection: Binding(
                get: { style.railMode },
                set: { new in if let i = model.library.styles.firstIndex(where: { $0.id == style.id }) { model.library.styles[i].railMode = new } })) {
                ForEach(RailMode.allCases) { Text($0.label).tag($0) }
            }
            Button("Ajustar márgenes", systemImage: "slider.horizontal.below.rectangle") { model.adjusting = true }
        } label: {
            Circle().fill(night ? RGBA(0x5B5FC7).color : RGBA(0xFFA63D).color)
                .overlay { Image(systemName: night ? "moon.fill" : "sun.max.fill").font(.system(size: icon * 0.5, weight: .semibold)).foregroundStyle(.white) }
                .frame(width: icon, height: icon)
                .overlay(alignment: .topTrailing) {
                    if !allDay.isEmpty { Circle().fill(allDay[0].color.color).stroke(.white, lineWidth: 1).frame(width: 9, height: 9).offset(x: 2, y: -2) }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Resumen del día")
    }
}
