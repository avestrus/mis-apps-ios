import SwiftUI

// MARK: - Actividades dentro del calendario

extension AppModel {
    /// Eventos y actividades de la plantilla, para las vistas de un día.
    func itemsOn(_ day: Date) -> [CalEvent] { (eventsOn(day) + activities(day)).sorted(by: EventProvider.order) }

    private func plan(_ day: Date) -> (slots: [Routine.Slot], left: [Activity]) {
        let routine = library.routine
        guard routine.enabled, let since = routine.since, day >= since || routine.overrides[Routine.key(day)] != nil else { return ([], []) }
        let list = routine.list(on: day)
        guard !list.isEmpty else { return ([], []) }
        let clock = DayClock(day: Calendar.current.startOfDay(for: day))
        let from = clock.date(Double(routine.start) / 60), to = clock.date(Double(routine.end) / 60)
        var busy: [ClosedRange<Int>] = []
        for e in events where e.start < to && e.end > from && !e.allDay && !e.isReminder && e.end > e.start {
            let a = Int((clock.hour(e.start) * 60).rounded()), b = Int((clock.hour(e.end) * 60).rounded())
            if b > routine.start && a < routine.end && b > a { busy.append(a...b) }
        }
        return routine.place(list, busy: busy)
    }

    func activities(_ day: Date) -> [CalEvent] {
        let slots = plan(day).slots
        guard !slots.isEmpty else { return [] }
        let clock = DayClock(day: Calendar.current.startOfDay(for: day))
        let done = Set(library.routine.done[Routine.key(day)] ?? [])
        return slots.map { s in
            CalEvent(eventID: s.id.uuidString, title: s.activity.title, start: clock.date(Double(s.start) / 60), end: clock.date(Double(s.end) / 60),
                     allDay: false, color: s.activity.color, calendarID: "", location: "", isHoliday: false, symbol: s.activity.symbol,
                     completed: done.contains(s.id), notes: s.clash ? L("Coincide con otro evento") : "", isActivity: true)
        }
    }

    /// Las que hoy no caben por culpa de los eventos.
    func unplaced(_ day: Date) -> [Activity] { plan(day).left }

    /// Las actividades de madrugada pertenecen al día elegido, no al de su fecha.
    func toggleActivity(_ e: CalEvent) {
        guard let id = UUID(uuidString: e.eventID) else { return }
        let key = Routine.key(selected)
        var ids = library.routine.done[key] ?? []
        if let i = ids.firstIndex(of: id) { ids.remove(at: i) } else { ids.append(id) }
        library.routine.done[key] = ids.isEmpty ? nil : ids
    }

    func removeActivity(_ e: CalEvent) {
        library.routine.overrides[Routine.key(selected)] = library.routine.list(on: selected).filter { $0.id.uuidString != e.eventID }
    }
}

/// Aviso de actividades sin hueco en el día elegido.
struct UnplacedNote: View {
    @Environment(AppModel.self) private var model
    let style: CalendarStyle
    let palette: Palette

    var body: some View {
        let left = model.unplaced(model.selected)
        if !left.isEmpty {
            Button { model.sheet = .routine(nil, onlyDay: true) } label: {
                Label("No caben este día: \(left.map(\.title).joined(separator: ", "))", systemImage: "exclamationmark.triangle")
                    .font(style.font(12 * style.eventScale, 4)).foregroundStyle(palette.holiday.color)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Editor de la plantilla

struct RoutineView: View {
    let day: Date
    /// Actividad que se abre directamente.
    var open: String? = nil
    @State var onlyDay = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var weekday = 0
    @State private var editing: Activity?
    @State private var refused = false

    private var routine: Routine { model.library.routine }
    private var key: String { Routine.key(day) }
    private var list: [Activity] { onlyDay ? routine.list(on: day) : routine.list(weekday: weekday) }

    var body: some View {
        @Bindable var model = model
        let current = list
        // Al editar un día suelto se tienen en cuenta sus eventos.
        let times = placedTimes(current)
        let sorted = chronological(current, times)
        let missing = Set(onlyDay ? model.unplaced(day).map(\.id) : [])
        NavigationStack {
            List {
                Section {
                    Picker("Editar", selection: $onlyDay) {
                        Text("Plantilla").tag(false)
                        Text("Solo \(Fmt.string(day, "EEEdMMM"))").tag(true)
                    }
                    .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                if !onlyDay {
                    Section {
                        Toggle("Usar cada día", isOn: $model.library.routine.enabled)
                        hourPicker("Empieza", \.start, 0...(23 * 60))
                        hourPicker("Termina", \.end, 60...(30 * 60))
                    } header: { Text("Tu día") } footer: { Text("Solo existe en DUAL: no aparece en Calendario, en Recordatorios ni en los widgets.") }
                }
                Section {
                    if !onlyDay { WeekdayChips(calendar: model.library.appStyle.calendar, isOn: { $0 == weekday }) { weekday = $0 } }
                    LoadBar(list: sorted, window: routine.window)
                }
                Section {
                    ForEach(sorted) { a in
                        Button { editing = a } label: { row(a, missing.contains(a.id) ? L("No cabe este día") : times.first { $0.id == a.id }?.text) }.buttonStyle(.plain)
                    }
                    .onMove { from, to in
                        var moved = sorted
                        moved.move(fromOffsets: from, toOffset: to)
                        reorder(moved)
                    }
                    .onDelete { offsets in
                        let ids = Set(offsets.map { sorted[$0].id })
                        if onlyDay { model.library.routine.overrides[key] = current.filter { !ids.contains($0.id) } } else {
                            model.library.routine.activities.removeAll { ids.contains($0.id) }
                        }
                    }
                    Button("Añadir actividad", systemImage: "plus") {
                        editing = Activity(look: EventLook(color: Activity.colors[routine.activities.count % Activity.colors.count]))
                    }
                    .disabled(current.reduce(0) { $0 + $1.minutes } >= routine.window)
                } header: { Text("Actividades") } footer: {
                    Text("Mantén pulsada una actividad y arrástrala para cambiar el orden. Las que tienen hora concreta no se mueven.")
                }
                if !onlyDay {
                    let rest = routine.activities.filter { !$0.days.contains(weekday) }
                    if !rest.isEmpty {
                        Section("Otros días") {
                            ForEach(rest) { a in Button { editing = a } label: { row(a, nil) }.buttonStyle(.plain) }
                        }
                    }
                } else if routine.overrides[key] != nil {
                    Button("Volver a la plantilla", systemImage: "arrow.uturn.backward") { model.library.routine.overrides[key] = nil }
                }
            }
            .navigationTitle("Plantilla del día").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .alert("Tus actividades no caben en ese horario.", isPresented: $refused) {}
            .sheet(item: $editing) { a in
                ActivityEditor(activity: a, onlyDay: onlyDay, isNew: !current.contains { $0.id == a.id } && !routine.activities.contains { $0.id == a.id },
                               others: others(a), save: save, delete: { remove(a) })
            }
        }
        .onAppear {
            guard weekday == 0 else { return }
            weekday = Calendar.current.component(.weekday, from: day)
            if let open { editing = routine.list(on: day).first { $0.id.uuidString == open } }
        }
    }

    private struct Placed { let id: UUID; let text: String }

    /// Hora que le toca a cada una, en orden cronológico.
    private func placedTimes(_ list: [Activity]) -> [Placed] {
        if onlyDay && routine.enabled {
            let shown = model.activities(day)
            if !shown.isEmpty {
                return shown.compactMap { e in UUID(uuidString: e.eventID).map { Placed(id: $0, text: Fmt.span(e, model.library)) } }
            }
        }
        return routine.place(list).slots.map { Placed(id: $0.id, text: span($0)) }
    }

    private func chronological(_ list: [Activity], _ times: [Placed]) -> [Activity] {
        let placed = times.compactMap { t in list.first { $0.id == t.id } }
        let ids = Set(placed.map(\.id))
        return placed + list.filter { !ids.contains($0.id) }
    }

    private func others(_ a: Activity) -> [Activity] { (onlyDay ? routine.list(on: day) : routine.activities).filter { $0.id != a.id } }

    private func span(_ s: Routine.Slot) -> String {
        let clock = DayClock(day: Calendar.current.startOfDay(for: day))
        return Fmt.time(clock.date(Double(s.start) / 60), model.library) + " – " + Fmt.time(clock.date(Double(s.end) / 60), model.library)
    }

    private func row(_ a: Activity, _ time: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: a.symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(a.color.ink)
                .frame(width: 38, height: 38).background(a.color.color, in: DualShape(radius: 12, leading: true))
            VStack(alignment: .leading, spacing: 2) {
                Text(a.title)
                HStack(spacing: 4) {
                    if a.fixed != nil { Image(systemName: "pin.fill") }
                    if let time { Text(time) }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Text(Fmt.length(a.minutes)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    private func hourPicker(_ label: String, _ path: WritableKeyPath<Routine, Int>, _ range: ClosedRange<Int>) -> some View {
        let clock = DayClock(day: Calendar.current.startOfDay(for: day))
        return Picker(L(label), selection: Binding(get: { routine[keyPath: path] }, set: { new in
            var changed = routine
            changed[keyPath: path] = new
            if changed.window >= 60 && changed.fits { model.library.routine = changed } else { refused = true }
        })) {
            ForEach(Array(stride(from: range.lowerBound, through: range.upperBound, by: 30)), id: \.self) { m in
                Text(Fmt.time(clock.date(Double(m) / 60), model.library) + (m > 1440 ? " (\(L("día siguiente")))" : "")).tag(m)
            }
        }
    }

    private func reorder(_ moved: [Activity]) {
        if onlyDay { model.library.routine.overrides[key] = moved; return }
        // Solo cambian de sitio las del día que se está viendo.
        let ids = Set(moved.map(\.id))
        var next = moved.makeIterator()
        model.library.routine.activities = routine.activities.map { ids.contains($0.id) ? next.next() ?? $0 : $0 }
    }

    private func save(_ a: Activity) {
        var r = routine
        if r.since == nil { r.since = min(Calendar.current.startOfDay(for: Date()), Calendar.current.startOfDay(for: day)) }
        if onlyDay {
            var items = r.list(on: day)
            if let i = items.firstIndex(where: { $0.id == a.id }) { items[i] = a } else { items.append(a) }
            r.overrides[key] = items
        } else if let i = r.activities.firstIndex(where: { $0.id == a.id }) { r.activities[i] = a } else { r.activities.append(a) }
        model.library.routine = r
    }

    private func remove(_ a: Activity) {
        if onlyDay { model.library.routine.overrides[key] = others(a) } else { model.library.routine.activities.removeAll { $0.id == a.id } }
    }
}

private struct WeekdayChips: View {
    let calendar: Calendar
    let isOn: (Int) -> Bool
    let tap: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<7, id: \.self) { i in
                let d = (calendar.firstWeekday - 1 + i) % 7 + 1
                Button { tap(d) } label: {
                    Text(calendar.veryShortStandaloneWeekdaySymbols[d - 1].uppercased()).font(.subheadline.bold())
                        .foregroundStyle(isOn(d) ? Color(.systemBackground) : Color.primary)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(isOn(d) ? Color.primary : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(calendar.standaloneWeekdaySymbols[d - 1])
                .accessibilityAddTraits(isOn(d) ? .isSelected : [])
            }
        }
    }
}

/// Barra con lo que ocupa cada actividad y lo que queda libre.
private struct LoadBar: View {
    let list: [Activity]
    let window: Int

    var body: some View {
        let used = list.reduce(0) { $0 + $1.minutes }
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(list) { a in
                        a.color.color.frame(width: geo.size.width * Double(a.minutes) / Double(max(window, used, 1)))
                            .overlay(alignment: .trailing) { Color(.systemBackground).opacity(0.6).frame(width: 1) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 14)
            .background(Color.secondary.opacity(0.18))
            .clipShape(Capsule())
            HStack {
                Text("\(Fmt.length(used)) de \(Fmt.length(window))").bold()
                Spacer()
                Text("Quedan \(Fmt.length(max(0, window - used)))").foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        .padding(.vertical, 4)
    }
}

private struct ActivityEditor: View {
    @State var activity: Activity
    let onlyDay: Bool
    let isNew: Bool
    let others: [Activity]
    let save: (Activity) -> Void
    let delete: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var routine: Routine { model.library.routine }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Actividad", text: $activity.title).font(.title3).focused($focused) }
                Section("Duración") {
                    Picker("Horas", selection: Binding(get: { activity.minutes / 60 }, set: { activity.minutes = max(5, $0 * 60 + activity.minutes % 60) })) {
                        ForEach(0...max(1, routine.window / 60), id: \.self) { Text("\($0) h").tag($0) }
                    }
                    Picker("Minutos", selection: Binding(get: { activity.minutes % 60 }, set: { activity.minutes = max(5, activity.minutes / 60 * 60 + $0) })) {
                        ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { Text("\($0) min").tag($0) }
                    }
                }
                Section {
                    Toggle("Hora concreta", isOn: Binding(get: { activity.fixed != nil }, set: { activity.fixed = $0 ? routine.start : nil }))
                    if activity.fixed != nil { DatePicker("Empieza", selection: time, displayedComponents: .hourAndMinute) }
                } footer: { Text("Sin hora concreta, DUAL la coloca en el primer hueco y la mueve si tienes un evento.") }
                if !onlyDay {
                    Section("Días") {
                        WeekdayChips(calendar: model.library.appStyle.calendar, isOn: { activity.days.contains($0) }) { d in
                            if let i = activity.days.firstIndex(of: d) { activity.days.remove(at: i) } else { activity.days.append(d); activity.days.sort() }
                        }
                    }
                }
                NavigationLink { LookPicker(look: $activity.look, title: activity.title) } label: {
                    LabeledContent("Símbolo y color") { Image(systemName: activity.symbol).foregroundStyle(activity.color.color) }
                }
                if !isNew { Button(onlyDay ? "Quitar de este día" : "Eliminar actividad", role: .destructive) { delete(); dismiss() } }
            }
            .navigationTitle(isNew ? "Nueva actividad" : "Editar actividad").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        problem = check()
                        if problem == nil { save(activity); dismiss() }
                    }
                    .disabled(activity.title.trimmingCharacters(in: .whitespaces).isEmpty || (!onlyDay && activity.days.isEmpty))
                }
            }
            .alert("No se puede añadir", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
        }
        .onAppear { focused = isNew }
    }

    private var time: Binding<Date> {
        let clock = DayClock(day: Calendar.current.startOfDay(for: Date()))
        return Binding(get: { clock.date(Double(activity.fixed ?? 0) / 60) }, set: { new in
            let c = Calendar.current.dateComponents([.hour, .minute], from: new)
            let minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            // Antes de empezar el día solo puede ser la madrugada siguiente.
            activity.fixed = minutes < routine.start && routine.end > 1440 ? minutes + 1440 : minutes
        })
    }

    private func check() -> String? {
        if onlyDay { return routine.problem(adding: activity, to: others).map { text($0, nil) } }
        for d in activity.days {
            if let p = routine.problem(adding: activity, to: others.filter { $0.days.contains(d) }) { return text(p, d) }
        }
        return nil
    }

    private func text(_ p: Routine.Problem, _ weekday: Int?) -> String {
        switch p {
        case .over(let free):
            guard let weekday else { return String(format: L("Ese día solo quedan %@ libres."), Fmt.length(free)) }
            return String(format: L("No cabe. Día: %@. Tiempo libre: %@."), Calendar.current.standaloneWeekdaySymbols[weekday - 1], Fmt.length(free))
        case .noGap: return String(format: L("No queda un hueco seguido de %@. Cambia la duración o las horas concretas."), Fmt.length(activity.minutes))
        case .outside: return L("Esa hora queda fuera de tu día.")
        case .clash: return L("A esa hora ya tienes otra actividad.")
        }
    }
}
