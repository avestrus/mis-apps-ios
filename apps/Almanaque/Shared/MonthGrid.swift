import SwiftUI

struct GridContext {
    var style: CalendarStyle
    var palette: Palette
    var events: [CalEvent]
    var today = Calendar.current.startOfDay(for: Date())
    var selected: Date? = nil
    var display: EventDisplay
    var numberSize = 13.0
    var eventSize = 9.0
    var links = false
    var tap: ((Date) -> Void)? = nil
    /// Con un día aquí, la rejilla se pliega hasta dejar solo su semana.
    var focus: Date? = nil
}

enum MonthMath {
    /// Semanas completas que cubren el mes.
    static func weeks(of month: Date, _ cal: Calendar, count: Int? = nil) -> [[Date]] {
        let first = cal.dateInterval(of: .month, for: month)!.start
        let lead = (cal.component(.weekday, from: first) - cal.firstWeekday + 7) % 7
        let days = cal.range(of: .day, in: .month, for: first)!.count
        let rows = count ?? Int((Double(lead + days) / 7).rounded(.up))
        return (0..<rows).map { row in
            (0..<7).map { cal.date(byAdding: .day, value: row * 7 + $0 - lead, to: first)! }
        }
    }

    static func add(_ n: Int, to month: Date) -> Date {
        let cal = Calendar.current
        return cal.date(byAdding: .month, value: n, to: cal.dateInterval(of: .month, for: month)!.start)!
    }

    static func symbols(_ cal: Calendar, letters: Int) -> [String] {
        let all = letters == 1 ? cal.veryShortStandaloneWeekdaySymbols : cal.shortStandaloneWeekdaySymbols
        return (0..<7).map { String(all[(cal.firstWeekday - 1 + $0) % 7].prefix(max(letters, 1))).uppercased() }
    }
}

struct WeekdayHeader: View {
    let style: CalendarStyle
    let palette: Palette
    let size: Double

    var body: some View {
        let cal = style.calendar
        let names = MonthMath.symbols(cal, letters: style.weekdayLetters)
        HStack(spacing: 0) {
            if style.weekNumbers { Text("#").frame(width: size * 1.9) }
            ForEach(0..<7, id: \.self) { i in
                let weekday = (cal.firstWeekday - 1 + i) % 7 + 1
                Text(names[i])
                    .foregroundStyle(weekday == 1 && style.highlightSunday ? palette.sunday.color
                                     : weekday == 7 && style.highlightSaturday ? palette.saturday.color : palette.secondary.color)
                    .frame(maxWidth: .infinity)
            }
        }
        .font(style.font(size, style.numberWeight))
        .foregroundStyle(palette.secondary.color)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
    }
}

struct MonthGrid: View {
    let month: Date
    let ctx: GridContext
    var rows: Int? = nil

    var body: some View {
        let weeks = MonthMath.weeks(of: month, ctx.style.calendar, count: rows)
        let index = ctx.focus.flatMap { f in weeks.firstIndex { $0.contains { ctx.style.calendar.isDate($0, inSameDayAs: f) } } }
        FoldingStack(fold: index == nil ? 0 : 1, focus: Double(index ?? current(weeks))) {
            ForEach(Array(weeks.enumerated()), id: \.element.first) { i, days in
                WeekRow(days: days, month: month, ctx: ctx)
                    .opacity(index == nil || index == i ? 1 : 0)
                    .allowsHitTesting(index == nil || index == i)
                    .accessibilityHidden(index != nil && index != i)
                    .overlay(alignment: .top) {
                        if ctx.style.gridLines { ctx.palette.secondary.color.opacity(0.3).frame(height: 0.5) }
                    }
            }
        }
    }

    /// Semana desde la que se pliega y se despliega.
    private func current(_ weeks: [[Date]]) -> Int {
        let day = ctx.selected ?? ctx.today
        return weeks.firstIndex { $0.contains { ctx.style.calendar.isDate($0, inSameDayAs: day) } } ?? 0
    }
}

/// Reparte la altura entre las semanas; al plegarse, se la queda toda la semana elegida.
private struct FoldingStack: Layout {
    var fold: Double
    var focus: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(fold, focus) }
        set { fold = newValue.first; focus = newValue.second }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 300, height: 300))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let weights: [Double] = subviews.indices.map { i in
            let near = max(0, 1 - abs(Double(i) - focus))
            return max(0, (1 - fold) + fold * near)
        }
        let total = max(weights.reduce(0, +), 0.001)
        var y = bounds.minY
        for (view, w) in zip(subviews, weights) {
            let h = bounds.height * CGFloat(w / total)
            view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: h))
            y += h
        }
    }
}

private struct Segment: Identifiable {
    let event: CalEvent
    let from: Int
    let to: Int
    let lane: Int
    var id: String { event.id }
}

struct WeekRow: View {
    let days: [Date]
    let month: Date
    let ctx: GridContext

    private var cal: Calendar { ctx.style.calendar }

    private func isVisible(_ day: Date) -> Bool {
        ctx.focus != nil || ctx.style.adjacentDays || cal.isDate(day, equalTo: month, toGranularity: .month)
    }

    private func segments(_ events: [CalEvent]) -> [Segment] {
        let columns = (0..<7).filter { isVisible(days[$0]) }
        guard let lo = columns.first, let hi = columns.last else { return [] }
        let spans = events.compactMap { e -> (CalEvent, Int, Int)? in
            let covered = (lo...hi).filter { e.covers(days[$0]) }
            guard let a = covered.first, let b = covered.last else { return nil }
            return (e, a, b)
        }.sorted {
            let (la, lb) = ($0.2 - $0.1, $1.2 - $1.1)
            if (la > 0) != (lb > 0) { return la > 0 }
            return la > 0 && $0.1 != $1.1 ? $0.1 < $1.1 : EventProvider.order($0.0, $1.0)
        }
        var busy: [[Bool]] = []
        return spans.map { e, a, b in
            let lane = busy.firstIndex { row in !row[a...b].contains(true) } ?? busy.count
            if lane == busy.count { busy.append(Array(repeating: false, count: 7)) }
            for c in a...b { busy[lane][c] = true }
            return Segment(event: e, from: a, to: b, lane: lane)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let lead = ctx.style.weekNumbers ? ctx.numberSize * 1.3 : 0
            let cw = (geo.size.width - lead) / 7
            let titles = ctx.display == .titles
            let numberH = min(ctx.numberSize * (titles ? 1.35 : 1.6), geo.size.height)
            // Si la fila es baja, el texto se encoge para que siempre quepa al menos un título.
            let free = geo.size.height - numberH
            let roomy = free >= ctx.eventSize * 1.45 * 2
            let eventSize = roomy ? ctx.eventSize : min(ctx.eventSize, max(4, free / 1.3))
            let lineH = eventSize * (roomy ? 1.45 : 1.3)
            let lanes = max(0, Int(free / lineH + 0.01))
            let weekEvents = events()
            let all = ctx.display == .titles ? segments(weekEvents) : []

            ZStack(alignment: .topLeading) {
                if ctx.style.weekNumbers {
                    Text("\(cal.component(.weekOfYear, from: days[3]))")
                        .font(ctx.style.font(ctx.numberSize * 0.65, 3))
                        .foregroundStyle(ctx.palette.secondary.color.opacity(0.8))
                        .frame(width: lead, height: numberH)
                }
                ForEach(0..<7, id: \.self) { c in
                    if isVisible(days[c]) {
                        DayCell(day: days[c], inMonth: ctx.focus != nil || cal.isDate(days[c], equalTo: month, toGranularity: .month), ctx: ctx,
                                events: weekEvents.filter { $0.covers(days[c]) },
                                hidden: all.filter { $0.lane >= lanes && $0.from <= c && c <= $0.to }.count,
                                numberH: numberH)
                            .frame(width: cw, height: geo.size.height)
                            .offset(x: lead + cw * Double(c))
                    }
                }
                ForEach(all.filter { $0.lane < lanes }) { s in
                    EventBar(event: s.event, ctx: ctx, size: eventSize, onMark: isMarked(s), faded: isFaded(s))
                        .frame(width: cw * Double(s.to - s.from + 1) - 2, height: lineH - 1)
                        .offset(x: lead + cw * Double(s.from) + 1, y: numberH + lineH * Double(s.lane))
                }
                if ctx.links || ctx.tap != nil {
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { c in tapArea(days[c]) }
                    }
                    .padding(.leading, lead)
                }
            }
        }
    }

    private func events() -> [CalEvent] {
        ctx.events.filter { $0.firstDay <= days[6] && $0.lastDay >= days[0] }
    }

    private var marked: Date { ctx.selected ?? ctx.today }

    private func isMarked(_ s: Segment) -> Bool {
        ctx.style.markShape == .cell && s.from == s.to && cal.isDate(days[s.from], inSameDayAs: marked)
    }

    private func isFaded(_ s: Segment) -> Bool {
        s.event.completed || (ctx.style.dimPast && s.event.lastDay < ctx.today)
            || ctx.style.dimAdjacent && ctx.focus == nil && (s.from...s.to).allSatisfy { !cal.isDate(days[$0], equalTo: month, toGranularity: .month) }
    }

    @ViewBuilder private func tapArea(_ day: Date) -> some View {
        if !isVisible(day) {
            Color.clear
        } else if let tap = ctx.tap {
            Button { tap(day) } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel(Fmt.string(day, "EEEEdMMMM"))
        } else {
            Link(destination: Fmt.link(day)) { Color.clear.contentShape(Rectangle()) }
        }
    }
}

private struct DayCell: View {
    let day: Date
    let inMonth: Bool
    let ctx: GridContext
    let events: [CalEvent]
    let hidden: Int
    let numberH: Double

    var body: some View {
        let style = ctx.style, p = ctx.palette
        let cal = style.calendar
        let isMarked = cal.isDate(day, inSameDayAs: ctx.selected ?? ctx.today) && (inMonth || ctx.selected != nil)
        let isToday = cal.isDate(day, inSameDayAs: ctx.today) && inMonth
        let filled = isMarked && [.dual, .cell, .square, .circle].contains(style.markShape)

        VStack(spacing: 0) {
            Text("\(cal.component(.day, from: day))")
                .font(style.font(ctx.numberSize, isMarked ? max(style.numberWeight, 6) : style.numberWeight))
                .foregroundStyle(filled ? p.selectionText.color : isMarked && style.markShape == .none ? p.selection.color : tint(p, cal))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
                .frame(height: numberH)
                .background { numberMark(isMarked, isToday) }
                .overlay(alignment: .topTrailing) {
                    if hidden > 0 {
                        Text("+\(hidden)")
                            .font(style.font(ctx.eventSize * 0.8, 5))
                            .foregroundStyle(filled ? p.selectionText.color : p.secondary.color)
                            .padding(.trailing, 1)
                    }
                }
            marks(filled && style.markShape == .cell)
            Spacer(minLength: 0)
        }
        .background { cellMark(isMarked, isToday) }
        .opacity(style.dimAdjacent && !inMonth ? 0.3 : style.dimPast && day < ctx.today && !isMarked ? 0.45 : 1)
        .overlay(alignment: .leading) {
            if style.gridLines { p.secondary.color.opacity(0.3).frame(width: 0.5) }
        }
    }

    private func tint(_ p: Palette, _ cal: Calendar) -> Color {
        let weekday = cal.component(.weekday, from: day)
        if ctx.style.highlightHolidays && events.contains(where: \.isHoliday) { return p.holiday.color }
        if weekday == 1 && ctx.style.highlightSunday { return p.sunday.color }
        if weekday == 7 && ctx.style.highlightSaturday { return p.saturday.color }
        return p.text.color
    }

    @ViewBuilder private func cellMark(_ isMarked: Bool, _ isToday: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: ctx.style.cornerRadius, style: .continuous)
        switch ctx.style.markShape {
        case .cell:
            if isMarked { shape.fill(ctx.palette.selection.color) } else if isToday { shape.fill(ctx.palette.today.color) }
        case .dual:
            // Cabecera llena y cuerpo suave: los eventos conservan su color.
            if isMarked {
                VStack(spacing: 0) {
                    ctx.palette.selection.color.frame(height: numberH)
                    ctx.palette.selection.color.opacity(0.13)
                }
                .clipShape(shape)
            } else if isToday { shape.fill(ctx.palette.today.color) }
        case .outline:
            if isMarked { shape.strokeBorder(ctx.palette.selection.color, lineWidth: 1.5) } else if isToday { shape.fill(ctx.palette.today.color) }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private func numberMark(_ isMarked: Bool, _ isToday: Bool) -> some View {
        let color = isMarked ? ctx.palette.selection.color : isToday ? ctx.palette.today.color : .clear
        let side = min(numberH, ctx.numberSize * 1.6)
        switch ctx.style.markShape {
        case .square: RoundedRectangle(cornerRadius: ctx.style.cornerRadius, style: .continuous).fill(color).frame(width: side, height: side)
        case .circle: Circle().fill(color).frame(width: side, height: side)
        default: EmptyView()
        }
    }

    @ViewBuilder private func marks(_ onMark: Bool) -> some View {
        let shown = Array(events.prefix(3))
        let s = max(2, ctx.eventSize * 0.32)
        if !shown.isEmpty {
            switch ctx.display {
            case .dots:
                HStack(spacing: s * 0.6) {
                    ForEach(shown) { Circle().fill(onMark ? ctx.palette.selectionText.color : $0.color.color).frame(width: s, height: s) }
                }.padding(.top, 1)
            case .underline:
                HStack(spacing: 1) {
                    ForEach(shown) { Capsule().fill(onMark ? ctx.palette.selectionText.color : $0.color.color).frame(height: max(1.5, s * 0.6)) }
                }.frame(width: ctx.numberSize * 1.3).padding(.top, 1)
            default:
                EmptyView()
            }
        }
    }
}

private struct EventBar: View {
    let event: CalEvent
    let ctx: GridContext
    let size: Double
    let onMark: Bool
    let faded: Bool

    var body: some View {
        // Dos tonos: lleno si dura todo el día, punto y texto si tiene hora.
        let solid = event.allDay && ctx.style.eventFill
        HStack(spacing: size * 0.22) {
            if !solid {
                Circle().fill(event.color.color).frame(width: max(2, size * 0.42), height: max(2, size * 0.42))
            }
            // El texto se recorta sin puntos suspensivos para aprovechar la celda.
            Color.clear.overlay(alignment: .leading) {
                Text(event.title)
                    .font(ctx.style.font(size, ctx.style.eventWeight))
                    .foregroundStyle(solid ? event.color.ink : onMark ? ctx.palette.selectionText.color : ctx.palette.text.color)
                    .lineLimit(1)
                    .fixedSize()
            }
            .clipped()
        }
        .padding(.horizontal, solid ? size * 0.3 : 1)
        .background(solid ? event.color.color : .clear)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.35, style: .continuous))
        .opacity(faded ? 0.4 : 1)
    }
}

// MARK: - Mes con título, para widgets

struct MonthBlock: View {
    let month: Date
    let style: CalendarStyle
    let palette: Palette
    let events: [CalEvent]
    let today: Date
    var display: EventDisplay
    var links = false
    var rows: Int? = nil

    var body: some View {
        GeometryReader { geo in
            let count = Double(rows ?? MonthMath.weeks(of: month, style.calendar).count)
            let cw = geo.size.width / 7
            let rowH = geo.size.height / (count + 1.9)
            // Con títulos el número se encoge para dejarles sitio.
            let base = min(cw * 0.42, rowH * (display == .titles ? 0.4 : 0.52), 17)
            let number = max(6, base * style.numberScale)
            VStack(spacing: 0) {
                style.titleText(for: month, size: max(8, base * 1.15 * style.titleScale), palette: palette)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, cw * 0.22)
                    .frame(maxWidth: .infinity, alignment: style.titleAlignment.alignment)
                    .padding(.bottom, base * 0.2)
                WeekdayHeader(style: style, palette: palette, size: max(5, base * 0.7 * style.weekdayScale))
                    .padding(.bottom, base * 0.15)
                MonthGrid(month: month, ctx: GridContext(
                    style: style, palette: palette, events: events, today: today, display: display,
                    numberSize: number, eventSize: max(5, min(cw * 0.2, 10) * style.eventScale), links: links), rows: rows)
            }
        }
    }
}
