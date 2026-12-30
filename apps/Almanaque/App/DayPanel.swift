import EventKit
import SwiftUI

/// Las tres ventanas bajo la fecha: calendario, día y recordatorios.
enum DayPage: Int, CaseIterable, Identifiable {
    case events, day, reminders
    var id: Int { rawValue }
    var icon: String { switch self { case .events: "calendar"; case .day: "sun.max"; case .reminders: "checklist" } }
    var label: LocalizedStringKey { switch self { case .events: "Eventos"; case .day: "Día"; case .reminders: "Recordatorios" } }
}

/// Indica qué ventana se ve y permite cambiarla.
private struct DayCarousel: View {
    @Environment(AppModel.self) private var model
    let palette: Palette
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(DayPage.allCases) { page in
                let on = model.page == page
                Button { model.show(page) } label: {
                    Image(systemName: page.icon).font(.system(size: on ? 14 : 12, weight: on ? .semibold : .regular))
                        .foregroundStyle(on ? palette.selectionText.color : palette.secondary.color)
                        .frame(width: 26, height: 26)
                        .background { if on { Circle().fill(palette.selection.color).matchedGeometryEffect(id: "sel", in: space) } }
                        // Zona de pulsación mayor que el dibujo.
                        .frame(width: 31, height: 40).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(page.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .fixedSize()
        .animation(.snappy, value: model.page)
    }
}

struct DayPanel: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette
    let wide: Bool
    @State private var deleting: CalEvent?
    @State private var reminders: [CalEvent] = []

    private var size: Double { 15 * style.eventScale }
    private var outer: Double { max(14, style.cornerRadius) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            ZStack {
                content(model.page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .id("\(model.page.rawValue) \(Routine.key(model.selected))")
                    .transition(model.dayTransition)
            }
            .clipped()
        }
        .contentShape(Rectangle())
        .gesture(DaySwipe(model: model))
        .foregroundStyle(palette.text.color)
        .task(id: "\(model.remindersVersion) \(model.library.hiddenCalendars.count)") {
            let library = model.library
            reminders = await Task.detached {
                EventProvider.reminders(library, completedSince: Date().addingTimeInterval(-30 * 86400)).map { EventProvider.dress($0, library) }
            }.value
        }
        .confirmationDialog("¿Eliminar «\(deleting?.title ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { event in
            Button(event.isReminder ? "Eliminar recordatorio" : "Eliminar este evento", role: .destructive) { model.delete(event, future: false) }
            if EventProvider.original(of: event)?.hasRecurrenceRules == true {
                Button("Eliminar este y los siguientes", role: .destructive) { model.delete(event, future: true) }
            }
        }
    }

    private var header: some View {
        let day = model.selected
        let holiday = model.eventsOn(day).contains(where: \.isHoliday) && style.highlightHolidays
        let text = Fmt.string(day, "EEEdMMMyyyy")
        return HStack(spacing: 8) {
            Text(text.prefix(1).uppercased() + text.dropFirst())
                .font(style.font(17 * style.titleScale, 6))
                .foregroundStyle(holiday ? palette.holiday.color : palette.text.color)
                .lineLimit(1).minimumScaleFactor(0.5)
            Spacer(minLength: 0)
            DayCarousel(palette: palette)
        }
    }

    // MARK: Ventanas

    @ViewBuilder private func content(_ page: DayPage) -> some View {
        switch page {
        case .events:
            list {
                if !model.authorized { access("DUAL necesita acceso completo a tus calendarios para mostrar y crear eventos.") }
                let events = model.eventsOn(model.selected).filter { !$0.isReminder }
                ForEach(events) { button($0) }
                if events.isEmpty && model.authorized { empty("Sin eventos") }
                newButton("Nuevo evento") { model.sheet = .edit(nil) }.disabled(!model.authorized)
            }
        case .day:
            if !wide && style.dayViewClosed == .structured {
                StructuredDay(style: style, palette: palette) { dayActions }
            } else if !wide {
                VStack(alignment: .leading, spacing: 4) {
                    UnplacedNote(style: style, palette: palette)
                    DayTimeline(style: style, palette: palette, closed: true)
                }
                .overlay(alignment: .bottomTrailing) { floating }
            } else {
                list {
                    UnplacedNote(style: style, palette: palette)
                    let items = model.itemsOn(model.selected)
                    ForEach(items) { button($0) }
                    if items.isEmpty { empty("Nada este día") }
                    dayActions
                }
            }
        case .reminders:
            list {
                if !model.remindersAuthorized { access("DUAL necesita acceso completo a tus recordatorios.") }
                let groups = reminderGroups
                ForEach(groups, id: \.0) { name, items in
                    Text(L(name)).font(style.font(size * 0.85, 5)).foregroundStyle(palette.secondary.color).padding(.top, 4)
                    ForEach(items) { button($0, showsDate: true) }
                }
                if groups.isEmpty && model.remindersAuthorized { empty("Nada pendiente") }
                HStack(spacing: 6) {
                    newButton("Nuevo recordatorio") { model.sheet = .newReminder }
                    Button { model.sheet = .reminders } label: { card { Image(systemName: "list.bullet").font(.system(size: size)) } }
                        .buttonStyle(.plain).accessibilityLabel("Recordatorios")
                }
                .disabled(!model.remindersAuthorized)
            }
        }
    }

    /// Primero los del día elegido; después, el resto de los pendientes.
    private var reminderGroups: [(String, [CalEvent])] {
        let day = model.selected, today = Calendar.current.startOfDay(for: Date())
        let sorted = reminders.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        let onDay = sorted.filter { $0.hasDate && $0.firstDay == day && (!$0.completed || model.library.showCompleted) }
        let rest = sorted.filter { !$0.completed && !($0.hasDate && $0.firstDay == day) }
        let dated = rest.filter(\.hasDate)
        return [
            (day == today ? "Hoy" : "Este día", onDay), ("Atrasados", dated.filter { $0.firstDay < today }),
            (day == today ? "" : "Hoy", dated.filter { $0.firstDay == today }), ("Próximos", dated.filter { $0.firstDay > today }),
            ("Sin fecha", rest.filter { !$0.hasDate }),
        ].filter { !$0.1.isEmpty }
    }

    private var dayActions: some View {
        HStack(spacing: 6) {
            newButton("Nuevo") { model.sheet = .edit(nil) }
            Button { model.sheet = .routine(nil, onlyDay: false) } label: { card { Image(systemName: "calendar.day.timeline.left").font(.system(size: size)) } }
                .buttonStyle(.plain).accessibilityLabel("Plantilla del día")
        }
        .disabled(!model.authorized)
    }

    /// Botones sobre las horas, que ocupan toda la altura.
    private var floating: some View {
        HStack(spacing: 8) {
            Button { model.sheet = .routine(nil, onlyDay: false) } label: {
                Image(systemName: "calendar.day.timeline.left").foregroundStyle(palette.text.color)
                    .frame(width: 42, height: 42).background(.regularMaterial, in: Circle())
            }
            .accessibilityLabel("Plantilla del día")
            Button { model.sheet = .edit(nil) } label: {
                Image(systemName: "plus").fontWeight(.bold).foregroundStyle(palette.selectionText.color)
                    .frame(width: 42, height: 42).background(palette.selection.color, in: Circle())
            }
            .accessibilityLabel("Nuevo")
        }
        .font(.system(size: 17))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        .buttonStyle(.plain)
        .disabled(!model.authorized)
        .padding(.bottom, 6)
    }

    // MARK: Piezas

    private func list(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) { content() }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func empty(_ text: LocalizedStringKey) -> some View {
        Text(text).font(style.font(size, 3)).foregroundStyle(palette.secondary.color).padding(.vertical, 10)
    }

    private func access(_ text: LocalizedStringKey) -> some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                if let url = URL(string: UIApplication.openSettingsURLString) { Link("Abrir Ajustes", destination: url).bold() }
            }
            .font(style.font(size, 3))
        }
    }

    private func newButton(_ title: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: "plus").font(style.font(size, 5)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .foregroundStyle(palette.selectionText.color)
                .padding(12)
                .background(palette.selection.color, in: DualShape(radius: outer, leading: true))
        }
        .buttonStyle(.plain)
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        content().padding(12).background(palette.card.color, in: RoundedRectangle(cornerRadius: outer, style: .continuous))
    }

    private func button(_ event: CalEvent, showsDate: Bool = false) -> some View {
        Button { model.sheet = .edit(event) } label: { row(event, showsDate) }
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

    /// Tarjeta en dos paneles, como el iPhone abierto: la hora en el color del evento y el contenido al otro lado del pliegue.
    private func row(_ e: CalEvent, _ showsDate: Bool) -> some View {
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
            // Las actividades de la plantilla van en tono más suave que los eventos.
            .background(e.color.color.opacity(e.isActivity ? 0.3 : 1), in: DualShape(radius: outer, leading: true))
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title.isEmpty ? L("Sin título") : e.title).font(style.font(size, max(style.eventWeight, 4))).strikethrough(e.completed)
                    if showsDate && e.hasDate && e.firstDay != model.selected {
                        Text(Fmt.string(e.start, "EEEdMMM")).font(style.font(size * 0.8, 4)).foregroundStyle(palette.secondary.color)
                    }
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

/// Deslizar a los lados cambia de día. Es un gesto de UIKit para que solo empiece en horizontal
/// y no estorbe al desplazamiento de las listas ni abra lo que hay debajo.
struct DaySwipe: UIGestureRecognizerRepresentable {
    let model: AppModel

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Un solo día por gesto.
        var fired = false
        var reset: Task<Void, Never>?

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: nil)
            return abs(v.x) > abs(v.y) * 1.3
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let c = context.coordinator
        let x = recognizer.translation(in: nil).x, speed = recognizer.velocity(in: nil).x
        switch recognizer.state {
        case .began:
            c.fired = false
            c.reset?.cancel()
            // Se fija antes de cambiar de día: la vista que sale ya debe saber hacia dónde va.
            model.swipe = speed < 0 ? .trailing : .leading
        case .changed:
            if abs(x) > 45 { fire(c, x) }
        case .ended:
            if abs(speed) > 300 && x * speed > 0 { fire(c, x) }
            finish(c)
        case .cancelled, .failed:
            finish(c)
        default:
            break
        }
    }

    private func fire(_ c: Coordinator, _ x: CGFloat) {
        // Si el dedo ha vuelto hacia atrás, no cuenta.
        guard !c.fired, !model.dragging, (x < 0) == (model.swipe == .trailing) else { return }
        c.fired = true
        model.step(x < 0 ? 1 : -1)
    }

    private func finish(_ c: Coordinator) {
        c.reset = Task {
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { model.swipe = nil }
        }
    }
}
