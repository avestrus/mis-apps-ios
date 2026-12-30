import EventKit
import SwiftUI

enum Repeat: String, Option {
    case never, daily, weekly, biweekly, monthly, yearly, custom
    var name: String {
        switch self {
        case .never: "Nunca"; case .daily: "Cada día"; case .weekly: "Cada semana"; case .biweekly: "Cada 2 semanas"
        case .monthly: "Cada mes"; case .yearly: "Cada año"; case .custom: "Personalizada"
        }
    }
    private var rule: (EKRecurrenceFrequency, Int)? {
        switch self {
        case .never, .custom: nil
        case .daily: (.daily, 1); case .weekly: (.weekly, 1); case .biweekly: (.weekly, 2)
        case .monthly: (.monthly, 1); case .yearly: (.yearly, 1)
        }
    }
    init(_ rules: [EKRecurrenceRule]?) {
        guard let r = rules?.first else { self = .never; return }
        let simple = (r.daysOfTheWeek?.count ?? 0) <= 1 && (r.daysOfTheMonth?.count ?? 0) <= 1 && r.setPositions == nil && r.recurrenceEnd?.occurrenceCount ?? 0 == 0
        self = simple ? Self.allCases.first { $0.rule.map { $0.0 == r.frequency && $0.1 == r.interval } ?? false } ?? .custom : .custom
    }
    func rules(until: Date?) -> [EKRecurrenceRule]? {
        rule.map { [EKRecurrenceRule(recurrenceWith: $0.0, interval: $0.1, end: until.map { EKRecurrenceEnd(end: $0) })] }
    }
}

struct EventEditor: View {
    let event: CalEvent?
    let day: Date
    var startAt: Date? = nil
    var kind: Binding<Bool>? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var original: EKEvent?
    @State private var title = ""
    @State private var allDay = false
    @State private var start = Date()
    @State private var end = Date()
    @State private var calendarID = ""
    @State private var location = ""
    @State private var url = ""
    @State private var notes = ""
    @State private var repeats = Repeat.never
    @State private var hasEnd = false
    @State private var until = Date()
    @State private var alarms: Set<Int> = []
    @State private var suggestions: [CalEvent] = []
    @State private var look = EventLook()
    @State private var askSave = false
    @State private var askDelete = false
    @State private var error: String?
    @State private var loadedRepeat = Repeat.never
    @State private var loadedUntil: Date?
    @State private var loadedDates: (start: Date, end: Date, allDay: Bool)?
    @FocusState private var titleFocused: Bool

    private static let alarmOptions: [(Int, String)] = [
        (0, "A la hora"), (5, "5 min antes"), (10, "10 min antes"), (15, "15 min antes"), (30, "30 min antes"),
        (60, "1 hora antes"), (120, "2 horas antes"), (1440, "1 día antes"), (2880, "2 días antes"), (10080, "1 semana antes"),
    ]
    private var calendars: [EKCalendar] {
        EventProvider.store.calendars(for: .event).filter { $0.allowsContentModifications || $0.calendarIdentifier == calendarID }
    }
    private var readOnly: Bool { original.map { !($0.calendar?.allowsContentModifications ?? true) } ?? false }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Título", text: $title).font(.title3).focused($titleFocused)
                        ForEach(matches) { s in
                            Button { use(s) } label: {
                                Label { Text(s.title) } icon: { Image(systemName: "clock.arrow.circlepath").foregroundStyle(s.color.color) }
                            }
                        }
                    }
                    Section {
                        Toggle("Todo el día", isOn: $allDay)
                        DatePicker("Empieza", selection: movedStart, displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                        DatePicker("Termina", selection: $end, in: start..., displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                        Picker("Repetir", selection: $repeats) {
                            ForEach(Repeat.allCases.filter { $0 != .custom || loadedRepeat == .custom }) { Text($0.label).tag($0) }
                        }
                        if repeats != .never && repeats != .custom {
                            Toggle("Con fecha de fin", isOn: $hasEnd)
                            if hasEnd { DatePicker("Hasta", selection: $until, in: start..., displayedComponents: .date) }
                        }
                    }
                    Section {
                        Picker("Calendario", selection: $calendarID) {
                            ForEach(calendars, id: \.calendarIdentifier) { c in
                                Label { Text(c.title) } icon: { Image(systemName: "circle.fill").foregroundStyle(Color(cgColor: c.cgColor)) }.tag(c.calendarIdentifier)
                            }
                        }
                        NavigationLink {
                            List(Self.alarmOptions, id: \.0) { minutes, label in
                                Button { alarms.formSymmetricDifference([minutes]) } label: {
                                    HStack { Text(L(label)).foregroundStyle(Color.primary); Spacer(); if alarms.contains(minutes) { Image(systemName: "checkmark") } }
                                }
                            }.navigationTitle("Avisos")
                        } label: {
                            LabeledContent("Avisos", value: alarms.isEmpty ? L("Ninguno") : alarms.count == 1 ? (Self.alarmOptions.first { alarms.contains($0.0) }.map { L($0.1) } ?? "1") : "\(alarms.count)")
                        }
                    }
                    Section {
                        TextField("Lugar", text: $location)
                        TextField("URL", text: $url).textInputAutocapitalization(.never).keyboardType(.URL).autocorrectionDisabled()
                        TextField("Notas", text: $notes, axis: .vertical).lineLimit(3...10)
                    }
                }
                .disabled(readOnly)
                Section {
                    NavigationLink { LookPicker(look: $look, title: title) } label: {
                        LabeledContent("Símbolo y color") {
                            Image(systemName: look.symbol.isEmpty ? EventIcon.automatic(title, holiday: event?.isHoliday ?? false) : look.symbol)
                                .foregroundStyle(look.color?.color ?? calendarColor)
                        }
                    }
                } footer: { Text("Se aplica a todos los eventos con este mismo título.") }
                Section {
                    if let link = URL(string: url), link.scheme?.hasPrefix("http") == true { Link("Abrir enlace", destination: link) }
                    if !location.isEmpty, let q = location.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let maps = URL(string: "https://maps.apple.com/?q=\(q)") {
                        Link("Ver en Mapas", destination: maps)
                    }
                    if original != nil && !readOnly { Button("Eliminar evento", role: .destructive) { askDelete = true } }
                }
            }
            .navigationTitle(event == nil ? "Nuevo evento" : readOnly ? "Evento" : "Editar evento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if let kind { ToolbarItem(placement: .principal) { KindPicker(reminder: kind) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") { if original?.hasRecurrenceRules == true { askSave = true } else { save(.thisEvent) } }
                        .disabled(readOnly || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Este evento se repite", isPresented: $askSave, titleVisibility: .visible) {
                Button("Guardar solo este") { save(.thisEvent) }
                Button("Guardar este y los siguientes") { save(.futureEvents) }
            }
            .confirmationDialog("¿Eliminar el evento?", isPresented: $askDelete, titleVisibility: .visible) {
                Button("Eliminar este evento", role: .destructive) { remove(false) }
                if original?.hasRecurrenceRules == true { Button("Eliminar este y los siguientes", role: .destructive) { remove(true) } }
            }
            .alert("No se ha podido guardar", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {} message: { Text(error ?? "") }
        }
        .onAppear(perform: load)
        .onChange(of: look) { if let event { model.setLook(look, for: event.title) } }
    }

    /// Al mover el inicio a mano se mantiene la duración. Cargar un evento no pasa por aquí, así que no altera sus horas.
    private var movedStart: Binding<Date> {
        Binding(get: { start }, set: { new in
            end = end.addingTimeInterval(new.timeIntervalSince(start))
            start = new
        })
    }

    private var calendarColor: Color {
        calendars.first { $0.calendarIdentifier == calendarID }.map { Color(cgColor: $0.cgColor) } ?? event?.color.color ?? .accentColor
    }

    private var matches: [CalEvent] {
        guard event == nil, title.count >= 2 else { return [] }
        return Array(suggestions.filter { $0.title.localizedCaseInsensitiveContains(title) && $0.title != title }.prefix(4))
    }

    private func load() {
        guard original == nil, calendarID.isEmpty else { return }
        let cal = Calendar.current
        if let event { look = model.library.looks[EventIcon.key(event.title)] ?? EventLook() }
        if let event, let e = EventProvider.original(of: event) {
            original = e
            title = e.title ?? ""
            allDay = e.isAllDay
            start = e.startDate
            end = e.endDate
            loadedDates = (start, end, allDay)
            calendarID = e.calendar?.calendarIdentifier ?? ""
            location = e.location ?? ""
            url = e.url?.absoluteString ?? ""
            notes = e.notes ?? ""
            repeats = Repeat(e.recurrenceRules)
            loadedRepeat = repeats
            loadedUntil = e.recurrenceRules?.first?.recurrenceEnd?.endDate
            hasEnd = loadedUntil != nil
            until = loadedUntil ?? e.endDate
            alarms = Set((e.alarms ?? []).filter { $0.absoluteDate == nil }.map { Int(-$0.relativeOffset / 60) })
        } else {
            let hour = min(22, cal.component(.hour, from: Date()) + 1)
            start = startAt ?? cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
            end = start.addingTimeInterval(3600)
            until = MonthMath.add(3, to: day)
            calendarID = model.writableCalendar("")?.calendarIdentifier ?? ""
            titleFocused = true
            let library = model.library
            Task {
                let past = await Task.detached {
                    EventProvider.events(from: Date().addingTimeInterval(-200 * 86400), to: Date(), library: library)
                }.value
                var seen = Set<String>()
                suggestions = past.reversed().filter { !$0.isHoliday && !$0.isReminder && seen.insert($0.title).inserted }
            }
        }
    }

    private func use(_ s: CalEvent) {
        let cal = Calendar.current
        title = s.title
        allDay = s.allDay
        location = s.location
        if calendars.contains(where: { $0.calendarIdentifier == s.calendarID }) { calendarID = s.calendarID }
        let length = s.end.timeIntervalSince(s.start)
        if !s.allDay { start = cal.date(bySettingHour: cal.component(.hour, from: s.start), minute: cal.component(.minute, from: s.start), second: 0, of: start) ?? start }
        end = start.addingTimeInterval(length)
    }

    private func save(_ span: EKSpan) {
        let e = original ?? EKEvent(eventStore: EventProvider.store)
        e.title = title
        // Las fechas solo se escriben si han cambiado.
        if loadedDates.map({ $0 != (start, end, allDay) }) ?? true {
            e.isAllDay = allDay
            e.startDate = start
            e.endDate = max(start, end)
        }
        if let c = EventProvider.store.calendar(withIdentifier: calendarID) { e.calendar = c }
        e.location = location.isEmpty ? nil : location
        e.url = url.isEmpty ? nil : URL(string: url)
        e.notes = notes.isEmpty ? nil : notes
        // Solo se tocan la repetición y los avisos si han cambiado, para no perder reglas complejas.
        let newUntil = hasEnd ? until : nil
        if repeats != .custom && (repeats != loadedRepeat || newUntil != loadedUntil) { e.recurrenceRules = repeats.rules(until: newUntil) }
        let current = Set((e.alarms ?? []).filter { $0.absoluteDate == nil }.map { Int(-$0.relativeOffset / 60) })
        if current != alarms {
            e.alarms = (e.alarms ?? []).filter { $0.absoluteDate != nil } + alarms.map { EKAlarm(relativeOffset: Double(-$0 * 60)) }
        }
        do {
            try EventProvider.store.save(e, span: span)
            if look != EventLook() { model.setLook(look, for: title) }
            model.go(to: start)
            model.changed()
            dismiss()
        } catch {
            e.reset()
            self.error = error.localizedDescription
        }
    }

    private func remove(_ future: Bool) {
        if let event { model.delete(event, future: future) }
        dismiss()
    }
}

struct LookPicker: View {
    @Binding var look: EventLook
    let title: String

    var body: some View {
        let tint = look.color?.color ?? .accentColor
        Form {
            Section("Color") {
                Toggle("Color propio", isOn: Binding(get: { look.color != nil }, set: { look.color = $0 ? RGBA(0xF2545B) : nil }))
                if look.color != nil {
                    ColorPicker("Color", selection: Binding(get: { tint }, set: { look.color = RGBA($0) }), supportsOpacity: false)
                }
            }
            Section("Símbolo") {
                Button { look.symbol = "" } label: {
                    HStack {
                        Label("Automático", systemImage: EventIcon.automatic(title))
                        Spacer()
                        if look.symbol.isEmpty { Image(systemName: "checkmark") }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 46))], spacing: 10) {
                    ForEach(EventIcon.choices, id: \.self) { s in
                        Button { look.symbol = s } label: {
                            Image(systemName: s).font(.system(size: 19))
                                .foregroundStyle(look.symbol == s ? Color.white : Color.primary)
                                .frame(width: 44, height: 44)
                                .background(look.symbol == s ? tint : Color.secondary.opacity(0.12), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(s)
                    }
                }
                .padding(.vertical, 6)
            }
        }
        .navigationTitle("Símbolo y color")
    }
}

struct CopyView: View {
    let event: CalEvent
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var days: Set<DateComponents> = []

    var body: some View {
        NavigationStack {
            ScrollView { MultiDatePicker("Días", selection: $days).padding() }
                .navigationTitle("Copiar «\(event.title)»").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Copiar (\(days.count))", action: copy).disabled(days.isEmpty) }
                }
        }
    }

    private func copy() {
        guard let source = EventProvider.original(of: event) else { dismiss(); return }
        let cal = Calendar.current
        for day in days.compactMap({ cal.date(from: $0) }) {
            let shift = cal.dateComponents([.day], from: event.firstDay, to: cal.startOfDay(for: day)).day ?? 0
            let e = EKEvent(eventStore: EventProvider.store)
            e.title = source.title
            e.isAllDay = source.isAllDay
            e.startDate = cal.date(byAdding: .day, value: shift, to: source.startDate)
            e.endDate = cal.date(byAdding: .day, value: shift, to: source.endDate)
            e.location = source.location
            e.notes = source.notes
            e.url = source.url
            e.calendar = model.writableCalendar(event.calendarID)
            e.alarms = source.alarms?.filter { $0.absoluteDate == nil }.map { EKAlarm(relativeOffset: $0.relativeOffset) }
            try? EventProvider.store.save(e, span: .thisEvent, commit: false)
        }
        try? EventProvider.store.commit()
        model.changed()
        dismiss()
    }
}
