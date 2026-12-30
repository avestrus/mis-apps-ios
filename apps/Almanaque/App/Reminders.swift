import EventKit
import SwiftUI

/// Hoja de creación: evento o recordatorio.
struct NewItemView: View {
    let day: Date
    var startAt: Date? = nil
    @State var reminder = false

    var body: some View {
        if reminder {
            ReminderEditor(item: nil, day: day, startAt: startAt, kind: $reminder)
        } else {
            EventEditor(event: nil, day: day, startAt: startAt, kind: $reminder)
        }
    }
}

struct KindPicker: View {
    @Binding var reminder: Bool
    var body: some View {
        Picker("Tipo", selection: $reminder) { Text("Evento").tag(false); Text("Recordatorio").tag(true) }
            .pickerStyle(.segmented).frame(maxWidth: 230)
    }
}

struct ReminderEditor: View {
    let item: CalEvent?
    let day: Date
    var startAt: Date? = nil
    var kind: Binding<Bool>? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    /// Lo que se puede cambiar de la fecha; solo se guarda si el usuario la modifica.
    private struct When: Equatable {
        var hasDate = true
        var hasTime = false
        var date = Date()
        var alert = true
    }

    @State private var original: EKReminder?
    @State private var loaded = false
    @State private var title = ""
    @State private var notes = ""
    @State private var url = ""
    @State private var when = When()
    @State private var loadedWhen = When()
    @State private var repeats = Repeat.never
    @State private var loadedRepeat = Repeat.never
    @State private var listID = ""
    @State private var priority = 0
    @State private var completed = false
    @State private var askDelete = false
    @State private var error: String?
    @FocusState private var titleFocused: Bool

    private var lists: [EKCalendar] {
        EventProvider.store.calendars(for: .reminder).filter { $0.allowsContentModifications || $0.calendarIdentifier == listID }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !model.remindersAuthorized { RemindersAccess() }
                Section {
                    TextField("Título", text: $title).font(.title3).focused($titleFocused)
                    TextField("Notas", text: $notes, axis: .vertical).lineLimit(3...14)
                    TextField("URL", text: $url).textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                    if let link = URL(string: url), link.scheme?.hasPrefix("http") == true { Link("Abrir enlace", destination: link) }
                }
                Section {
                    Toggle("Fecha", isOn: $when.hasDate)
                    if when.hasDate {
                        Toggle("Hora", isOn: $when.hasTime)
                        DatePicker("Cuándo", selection: $when.date, displayedComponents: when.hasTime ? [.date, .hourAndMinute] : .date)
                        if when.hasTime { Toggle("Avisar a esa hora", isOn: $when.alert) }
                        Picker("Repetir", selection: $repeats) {
                            ForEach(Repeat.allCases.filter { $0 != .custom || loadedRepeat == .custom }) { Text($0.label).tag($0) }
                        }
                    }
                }
                Section {
                    Picker("Lista", selection: $listID) {
                        ForEach(lists, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                    }
                    Picker("Prioridad", selection: $priority) {
                        Text("Ninguna").tag(0); Text("Baja").tag(9); Text("Media").tag(5); Text("Alta").tag(1)
                    }
                    if item != nil { Toggle("Completado", isOn: $completed) }
                }
                if item != nil { Button("Eliminar recordatorio", role: .destructive) { askDelete = true } }
            }
            .navigationTitle(item == nil ? "Nuevo recordatorio" : "Recordatorio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if let kind { ToolbarItem(placement: .principal) { KindPicker(reminder: kind) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", action: save).disabled(!model.remindersAuthorized || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("¿Eliminar el recordatorio?", isPresented: $askDelete, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) { if let item { model.delete(item, future: false) }; dismiss() }
            }
            .alert("No se ha podido guardar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {} message: { Text(error ?? "") }
        }
        .onAppear(perform: load)
        .onChange(of: model.remindersAuthorized) { if listID.isEmpty { listID = model.reminderList()?.calendarIdentifier ?? "" } }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let cal = Calendar.current
        if let item, let r = EventProvider.originalReminder(of: item) {
            original = r
            title = r.title ?? ""
            notes = r.notes ?? ""
            url = r.url?.absoluteString ?? ""
            listID = r.calendar?.calendarIdentifier ?? ""
            // EventKit admite prioridades intermedias; se agrupan como hace Recordatorios.
            priority = switch r.priority { case 0: 0; case 1...4: 1; case 5: 5; default: 9 }
            completed = r.isCompleted
            repeats = Repeat(r.recurrenceRules)
            let timed = item.hasDate && !item.allDay
            let alarms: [EKAlarm] = r.alarms ?? []
            let hasAlert = alarms.contains { $0.absoluteDate != nil }
            when = When(hasDate: item.hasDate, hasTime: timed, date: item.hasDate ? item.start : day, alert: !timed || hasAlert)
        } else if let item {
            title = item.title; notes = item.notes; completed = item.completed
            when = When(hasDate: item.hasDate, hasTime: item.hasDate && !item.allDay, date: item.hasDate ? item.start : day)
        } else {
            let hour = min(22, cal.component(.hour, from: Date()) + 1)
            when = When(hasTime: startAt != nil, date: startAt ?? cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day)
            listID = model.reminderList()?.calendarIdentifier ?? ""
            titleFocused = true
        }
        loadedWhen = when
        loadedRepeat = repeats
    }

    private func save() {
        let r = original ?? EKReminder(eventStore: EventProvider.store)
        let oldPriority = switch r.priority { case 0: 0; case 1...4: 1; case 5: 5; default: 9 }
        r.title = title
        r.notes = notes.isEmpty ? nil : notes
        r.url = url.isEmpty ? nil : URL(string: url)
        if priority != oldPriority { r.priority = priority }
        if let list = EventProvider.store.calendar(withIdentifier: listID) ?? model.reminderList(), r.calendar != list { r.calendar = list }
        if original == nil || when != loadedWhen { applyDate(r) }
        let wanted = when.hasDate ? repeats : .never
        if wanted != .custom && wanted != loadedRepeat { r.recurrenceRules = wanted.rules(until: nil) }
        if completed != r.isCompleted { r.isCompleted = completed }
        do {
            try EventProvider.store.save(r, commit: true)
            if when.hasDate && (original == nil || when != loadedWhen) { model.go(to: when.date) }
            model.changed()
            dismiss()
        } catch {
            r.reset()
            self.error = error.localizedDescription
        }
    }

    private func applyDate(_ r: EKReminder) {
        // Los avisos por ubicación se conservan.
        let others = (r.alarms ?? []).filter { $0.absoluteDate == nil }
        guard when.hasDate else {
            r.recurrenceRules = nil
            r.startDateComponents = nil
            r.dueDateComponents = nil
            r.alarms = others
            return
        }
        let cal = Calendar.current
        var parts = cal.dateComponents(when.hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: when.date)
        parts.calendar = cal
        if when.hasTime { parts.timeZone = cal.timeZone }
        if r.startDateComponents != nil { r.startDateComponents = parts }
        r.dueDateComponents = parts
        r.alarms = others + (when.hasTime && when.alert ? [parts.date ?? when.date].map { EKAlarm(absoluteDate: $0) } : [])
    }
}

/// Aviso cuando falta el permiso de Recordatorios.
struct RemindersAccess: View {
    var body: some View {
        Section {
            Text("DUAL necesita acceso completo a tus recordatorios.")
            if let url = URL(string: UIApplication.openSettingsURLString) { Link("Abrir Ajustes", destination: url).bold() }
        }
    }
}

/// Todos los recordatorios, también los atrasados y los que no tienen fecha.
struct RemindersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var all: [CalEvent] = []
    @State private var showDone = false
    @State private var editing: Target?

    private struct Target: Identifiable { let item: CalEvent?; var id: String { item?.id ?? "nuevo" } }

    private var groups: [(String, [CalEvent])] {
        let cal = Calendar.current, today = cal.startOfDay(for: Date())
        let pending = all.filter { !$0.completed }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        let dated = pending.filter(\.hasDate)
        return [
            ("Atrasados", dated.filter { $0.firstDay < today }), ("Hoy", dated.filter { $0.firstDay == today }),
            ("Próximos", dated.filter { $0.firstDay > today }), ("Sin fecha", pending.filter { !$0.hasDate }),
            ("Completados en los últimos 30 días", showDone ? all.filter(\.completed) : []),
        ].filter { !$0.1.isEmpty }
    }

    var body: some View {
        NavigationStack {
            List {
                if !model.remindersAuthorized { RemindersAccess() }
                ForEach(groups, id: \.0) { name, items in
                    Section(L(name)) { ForEach(items) { row($0) } }
                }
            }
            .overlay { if model.remindersAuthorized && groups.isEmpty { ContentUnavailableView("Nada pendiente", systemImage: "checklist") } }
            .navigationTitle("Recordatorios").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(showDone ? "Ocultar completados" : "Ver completados", systemImage: showDone ? "eye.slash" : "eye") { showDone.toggle() }
                    Button("Nuevo recordatorio", systemImage: "plus") { editing = Target(item: nil) }
                }
            }
        }
        .task(id: model.remindersVersion) {
            let library = model.library
            all = await Task.detached { EventProvider.reminders(library, completedSince: Date().addingTimeInterval(-30 * 86400)) }.value
        }
        .sheet(item: $editing) { ReminderEditor(item: $0.item, day: model.selected) }
    }

    private func row(_ e: CalEvent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button { withAnimation { model.toggleDone(e) } } label: {
                Image(systemName: e.completed ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(e.color.color)
            }
            .accessibilityLabel(e.completed ? "Marcar como pendiente" : "Marcar como hecho")
            Button { editing = Target(item: e) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.title).strikethrough(e.completed).foregroundStyle(Color.primary)
                    if !e.notes.isEmpty { Text(e.notes).font(.subheadline).foregroundStyle(.secondary).lineLimit(3) }
                    if e.hasDate {
                        Text(Fmt.string(e.start, "EEEdMMM") + (e.allDay ? "" : " · " + Fmt.time(e.start, model.library))).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
    }
}
