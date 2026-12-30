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
                    if !wide && style.dayViewClosed == .structured {
                        StructuredDay(style: style, palette: p, showsActions: true)
                    } else {
                        DayPanel(style: style, palette: p)
                    }
                }
                .padding(.top, max(0, top))
                .frame(width: left)
                if wide {
                    Group {
                        if style.dayViewOpen == .structured {
                            StructuredDay(style: style, palette: p, showsActions: false)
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
                            if day == model.selected { model.sheet = .edit(nil) } else { model.selected = day }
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

struct DayPanel: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette
    @State private var deleting: CalEvent?

    var body: some View {
        let day = model.selected
        let size = 15 * style.eventScale
        let holiday = model.eventsOn(day).contains(where: \.isHoliday) && style.highlightHolidays
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(Fmt.string(day, "EEEdMMMyyyy").prefix(1).uppercased() + Fmt.string(day, "EEEdMMMyyyy").dropFirst())
                    .font(style.font(17 * style.titleScale, 6))
                    .foregroundStyle(holiday ? palette.holiday.color : palette.text.color)
                    .padding(.vertical, 2)
                if !model.authorized {
                    card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("DUAL necesita acceso completo a tus calendarios para mostrar y crear eventos.")
                            if let url = URL(string: UIApplication.openSettingsURLString) { Link("Abrir Ajustes", destination: url).bold() }
                        }.font(style.font(size, 3))
                    }
                }
                UnplacedNote(style: style, palette: palette)
                ForEach(model.itemsOn(day)) { event in
                    Button { model.sheet = .edit(event) } label: { row(event, size) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !event.isReminder && !event.isActivity {
                                Button("Copiar a otros días", systemImage: "doc.on.doc") { model.sheet = .copy(event) }
                            }
                            if event.isActivity {
                                Button("Quitar de este día", systemImage: "minus.circle", role: .destructive) { model.removeActivity(event) }
                            } else {
                                Button("Eliminar", systemImage: "trash", role: .destructive) { deleting = event }
                            }
                        }
                }
                HStack(spacing: 6) {
                    Button { model.sheet = .edit(nil) } label: {
                        Label("Nuevo", systemImage: "plus").font(style.font(size, 5)).frame(maxWidth: .infinity, alignment: .leading)
                            .foregroundStyle(palette.selectionText.color)
                            .padding(12)
                            .background(palette.selection.color, in: DualShape(radius: outer, leading: true))
                    }
                    Button { model.sheet = .reminders } label: {
                        card { Image(systemName: "checklist").font(.system(size: size)) }
                    }.accessibilityLabel("Recordatorios")
                    Button { model.sheet = .routine(nil, onlyDay: false) } label: {
                        card { Image(systemName: "calendar.day.timeline.left").font(.system(size: size)) }
                    }.accessibilityLabel("Plantilla del día")
                }
                .buttonStyle(.plain)
                .disabled(!model.authorized)
            }
            .foregroundStyle(palette.text.color)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
        .confirmationDialog("¿Eliminar «\(deleting?.title ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { event in
            Button(event.isReminder ? "Eliminar recordatorio" : "Eliminar este evento", role: .destructive) { model.delete(event, future: false) }
            if EventProvider.original(of: event)?.hasRecurrenceRules == true {
                Button("Eliminar este y los siguientes", role: .destructive) { model.delete(event, future: true) }
            }
        }
    }

    private var outer: Double { max(14, style.cornerRadius) }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(12).background(palette.card.color, in: RoundedRectangle(cornerRadius: outer, style: .continuous))
    }

    /// Tarjeta en dos paneles, como el iPhone abierto: la hora en el color del evento y el contenido al otro lado del pliegue.
    private func row(_ e: CalEvent, _ size: Double) -> some View {
        HStack(spacing: 3) {
            VStack(alignment: .leading, spacing: 2) {
                if e.allDay {
                    Image(systemName: e.symbol).font(.system(size: size * 1.15, weight: .semibold)).frame(maxWidth: .infinity)
                } else {
                    Text(Fmt.time(e.start, model.library)).font(style.font(size, 6))
                    if e.end > e.start { Text(Fmt.time(e.end, model.library)).font(style.font(size * 0.8, 4)).opacity(0.75) }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(e.isActivity ? palette.text.color : e.color.ink)
            .padding(.horizontal, 12).padding(.vertical, 11)
            .frame(width: size * (model.library.use24h ? 2.8 : 4.2) + 24, alignment: .leading)
            .frame(maxHeight: .infinity)
            // Las actividades de la plantilla van en trazo más suave que los eventos.
            .background(e.color.color.opacity(e.isActivity ? 0.3 : 1), in: DualShape(radius: outer, leading: true))
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title.isEmpty ? L("Sin título") : e.title).font(style.font(size, max(style.eventWeight, 4))).strikethrough(e.completed)
                    if !e.notes.isEmpty { Text(e.notes).font(style.font(size * 0.8, 3)).foregroundStyle(palette.secondary.color).lineLimit(2) }
                    if !e.location.isEmpty { Text(e.location).font(style.font(size * 0.8, 3)).foregroundStyle(palette.secondary.color).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if e.isReminder || e.isActivity {
                    Button { withAnimation { model.toggleDone(e) } } label: {
                        Image(systemName: e.completed ? "checkmark.circle.fill" : "circle").font(.system(size: size * 1.5)).foregroundStyle(e.color.color)
                            .padding(.horizontal, 4).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(e.completed ? "Marcar como pendiente" : "Marcar como hecho")
                } else if !e.allDay {
                    Image(systemName: e.symbol).font(.system(size: size * 0.9, weight: .medium)).foregroundStyle(palette.secondary.color)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 11)
            .frame(maxHeight: .infinity)
            .background(palette.card.color.opacity(e.isActivity ? 0.55 : 1), in: DualShape(radius: outer, leading: false))
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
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
