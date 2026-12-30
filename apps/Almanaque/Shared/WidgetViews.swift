import SwiftUI

enum ThreeLayout: String, Option {
    case automatic, vertical, horizontal
    var name: String { switch self { case .automatic: "Automática"; case .vertical: "En columna"; case .horizontal: "En fila" } }
}

/// Mes pasado, actual y siguiente.
struct ThreeMonthsView: View {
    let date: Date
    let style: CalendarStyle
    let palette: Palette
    let events: [CalEvent]
    var layout = ThreeLayout.automatic
    var emphasize = false
    var display: EventDisplay
    var links = false

    var body: some View {
        GeometryReader { geo in
            let row = layout == .horizontal || (layout == .automatic && geo.size.width > geo.size.height * 1.15)
            let gap = min(geo.size.width, geo.size.height) * 0.035
            let total = (row ? geo.size.width : geo.size.height) - gap * 2
            let side = emphasize ? total * 0.26 : total / 3
            let middle = total - side * 2
            let stack = row ? AnyLayout(HStackLayout(spacing: gap)) : AnyLayout(VStackLayout(spacing: gap))
            stack {
                ForEach(-1...1, id: \.self) { i in
                    let length = i == 0 ? middle : side
                    MonthBlock(month: MonthMath.add(i, to: date), style: style, palette: palette, events: events,
                               today: Calendar.current.startOfDay(for: date),
                               display: emphasize && i != 0 && display == .titles ? .dots : display,
                               links: links, rows: row ? 6 : nil)
                        .frame(width: row ? length : nil, height: row ? nil : length)
                        .opacity(style.dimSideMonths && i != 0 ? 0.5 : 1)
                }
            }
        }
    }
}

struct AgendaView: View {
    let date: Date
    let library: Library
    let style: CalendarStyle
    let palette: Palette
    let events: [CalEvent]
    var compact = false

    private struct Row: Identifiable {
        let id: String
        var header: String? = nil
        var event: CalEvent? = nil
    }

    private func rows(_ max: Int) -> [Row] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: date)
        var out: [Row] = []
        for offset in 0..<14 where out.count < max {
            let day = cal.date(byAdding: .day, value: offset, to: today)!
            let list = events.filter { $0.covers(day) && ($0.allDay || offset > 0 || $0.end > date) }
            guard !list.isEmpty else { continue }
            if offset > 0 {
                guard out.count + 1 < max else { break }
                out.append(Row(id: "h\(offset)", header: offset == 1 ? L("MAÑANA") : Fmt.string(day, "EEEdMMM").uppercased()))
            }
            out += list.prefix(max - out.count).map { Row(id: "\(offset)-\($0.id)", event: $0) }
        }
        return out
    }

    var body: some View {
        let size = 12 * style.eventScale
        GeometryReader { geo in
            let headerH = (compact ? 46.0 : 20.0) * style.titleScale
            let line = size * 1.75
            let list = rows(Swift.max(1, Int((geo.size.height - headerH) / line)))
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if compact {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(Fmt.string(date, "EEEE").uppercased())
                                .font(style.font(10 * style.titleScale, 5)).foregroundStyle(palette.secondary.color)
                            Text("\(Calendar.current.component(.day, from: date))")
                                .font(style.font(28 * style.titleScale, style.titleWeight))
                        }
                    } else {
                        Text(Fmt.string(date, "EEEdMMM").uppercased()).font(style.font(12 * style.titleScale, 6))
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.6)
                .frame(height: headerH, alignment: .topLeading)
                if list.isEmpty {
                    Text("Sin eventos").font(style.font(size, 3)).foregroundStyle(palette.secondary.color)
                }
                ForEach(list) { row in
                    if let header = row.header {
                        Text(header).font(style.font(size * 0.8, 6)).foregroundStyle(palette.secondary.color)
                            .frame(height: line, alignment: .bottomLeading)
                    } else if let e = row.event {
                        HStack(spacing: 5) {
                            Text(e.allDay ? L("Día") : Fmt.time(e.start, library))
                                .font(style.font(size * 0.82, 3)).foregroundStyle(palette.secondary.color)
                                .frame(width: size * (library.use24h ? 2.6 : 4), alignment: .leading)
                            Capsule().fill(e.color.color).frame(width: 2.5, height: line * 0.72)
                            Text(e.title).font(style.font(size, style.eventWeight))
                        }
                        .lineLimit(1)
                        .frame(height: line)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(palette.text.color)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
