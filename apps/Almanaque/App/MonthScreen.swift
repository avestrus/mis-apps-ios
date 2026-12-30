import EventKit
import SwiftUI

struct MonthScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    private let months: [Date] = (-240...240).map { MonthMath.add($0, to: Date()) }

    var body: some View {
        @Bindable var model = model
        let style = model.library.appStyle
        let p = style.palette(scheme)
        GeometryReader { geo in
            let wide = geo.size.width > 600
            let screen = wide ? style.open : style.closed
            let insets = geo.safeAreaInsets
            let top = topMargin(geo, wide: wide) + screen.top
            let left: CGFloat? = wide ? (geo.size.width - screen.side - 24) * 0.47 : nil
            HStack(spacing: 24) {
                VStack(spacing: 8) {
                    VStack(spacing: 6) {
                        header(style, p)
                        WeekdayHeader(style: style, palette: p, size: 10 * style.weekdayScale)
                        pager(style, p)
                    }
                    .frame(height: max(180, (geo.size.height - top) * screen.split))
                    DayPanel(style: style, palette: p, route: !wide && style.dayViewClosed == .structured)
                }
                .padding(.top, max(0, top))
                .frame(width: left)
                if wide {
                    Group {
                        if style.dayViewOpen == .structured {
                            StructuredDay(style: style, palette: p) { EmptyView() }
                        } else {
                            DayTimeline(style: style, palette: p)
                        }
                    }
                    .padding(.top, max(0, screen.dayTop))
                }
            }
            .padding(.leading, screen.side)
            // El hueco de la hora y la batería ya separa el contenido del borde derecho.
            .padding(.trailing, insets.trailing > 30 ? 10 : screen.side)
            .overlay(alignment: .topLeading) {
                // El resumen del día ocupa la franja libre bajo la hora y la batería.
                if insets.trailing > 30 && style.railMode != .hidden {
                    DayRail(style: style, palette: p, screen: screen, statusHeight: wide ? 116 : 170)
                        .frame(width: insets.trailing, height: geo.size.height + insets.top + insets.bottom)
                        .offset(x: geo.size.width, y: -insets.top)
                }
            }
            .overlay {
                if model.adjusting { AdjustPanel(wide: wide, hasRail: insets.trailing > 30 && style.railMode != .hidden) }
            }
        }
        .background { StyleBackground(style: style, palette: p).ignoresSafeArea() }
        .tint(p.selection.color)
        .onChange(of: model.month) { model.reload() }
        .sheet(item: $model.sheet) { sheet in
            switch sheet {
            case .settings: SettingsView()
            case .search: SearchView()
            case .routine(let e, let onlyDay): RoutineView(day: model.selected, open: e?.eventID, onlyDay: onlyDay)
            case .edit(let e): if let e {
                    if e.isReminder { ReminderEditor(item: e, day: model.selected) } else if e.isActivity { RoutineView(day: model.selected, open: e.eventID, onlyDay: true) } else { EventEditor(event: e, day: model.selected) }
                } else {
                    NewItemView(day: model.selected)
                }
            case .reminders: RemindersView()
            case .newReminder: NewItemView(day: model.selected, reminder: true)
            case .new(let start): NewItemView(day: model.selected, startAt: start)
            case .copy(let e): CopyView(event: e)
            }
        }
    }

    /// En el iPhone Duo la hora y la batería van en vertical a la derecha:
    /// el título baja hasta quedar a su misma altura en cada pantalla.
    private func topMargin(_ geo: GeometryProxy, wide: Bool) -> Double {
        guard geo.safeAreaInsets.trailing > 30, geo.safeAreaInsets.top < 30 else { return 4 }
        return wide ? 8 : 58
    }

    private func header(_ style: CalendarStyle, _ p: Palette) -> some View {
        let month = model.month ?? model.selected
        let sameYear = Calendar.current.isDate(month, equalTo: Date(), toGranularity: .year)
        return HStack(alignment: .firstTextBaseline, spacing: 18) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                style.titleText(for: month, size: 34 * style.titleScale, palette: p)
                if !sameYear && !style.titleYear && [.short, .full].contains(style.titleFormat) {
                    Text(Fmt.string(month, "yyyy")).font(style.font(15 * style.titleScale, 3)).foregroundStyle(p.secondary.color)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.5)
            .frame(maxWidth: .infinity, alignment: style.titleAlignment.alignment)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation { model.go(to: Date()) } }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Ir a hoy")
            button("magnifyingglass", "Buscar") { model.sheet = .search }
            button("gearshape", "Ajustes") { model.sheet = .settings }
        }
        .foregroundStyle(p.text.color)
        .padding(.horizontal, 8)
    }

    private func button(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 19)).frame(minWidth: 30, minHeight: 40) }
            .buttonStyle(.plain).accessibilityLabel(label)
    }

    private func pager(_ style: CalendarStyle, _ p: Palette) -> some View {
        @Bindable var model = model
        return ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(months, id: \.self) { month in
                    MonthGrid(month: month, ctx: GridContext(
                        style: style, palette: p, events: model.events, selected: model.selected, display: style.eventDisplay,
                        numberSize: 13 * style.numberScale, eventSize: 10 * style.eventScale,
                        tap: { day in
                            // Pulsar el calendario enseña sus eventos; repetir en el mismo día crea uno.
                            if day == model.selected && model.page == .events { model.sheet = .edit(nil) } else {
                                model.selected = day
                                model.show(.events)
                            }
                        }))
                    .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $model.month)
        .scrollIndicators(.hidden)
        // Sin esto, el mes siguiente asoma bajo la hora y la batería del iPhone Duo.
        .clipped()
    }
}
