import EventKit
import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var all: [CalEvent] = []

    private var results: [CalEvent] {
        text.isEmpty ? [] : all.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.location.localizedCaseInsensitiveContains(text) }
    }

    var body: some View {
        NavigationStack {
            List(results) { e in
                Button { model.go(to: e.start); dismiss() } label: {
                    HStack {
                        Capsule().fill(e.color.color).frame(width: 3)
                        VStack(alignment: .leading) {
                            Text(e.title)
                            Text(Fmt.string(e.start, "EEEdMMMyyyy") + (e.allDay ? "" : " · " + Fmt.time(e.start, model.library)))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.foregroundStyle(Color.primary)
            }
            .overlay { if results.isEmpty { ContentUnavailableView(text.isEmpty ? "Busca entre dos años atrás y dos adelante" : "Sin resultados", systemImage: "magnifyingglass") } }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Título o lugar")
            .navigationTitle("Buscar").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Cerrar") { dismiss() } }
        }
        .task {
            let library = model.library
            all = await Task.detached {
                // EventKit admite como máximo cuatro años por consulta.
                EventProvider.events(from: MonthMath.add(-24, to: Date()), to: MonthMath.add(23, to: Date()), library: library).sorted { $0.start < $1.start }
            }.value
        }
    }
}

struct TemplatesView: View {
    let day: Date
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing: EventTemplate?
    @State private var failed = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                Section {
                    ForEach(model.library.templates) { t in
                        Button {
                            if model.add(t, on: day) { dismiss() } else { failed = true }
                        } label: {
                            VStack(alignment: .leading) {
                                Text(t.title)
                                Text(t.allDay ? L("Todo el día") : "\(clock(t.startMinutes)) – \(clock(t.startMinutes + t.durationMinutes))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .foregroundStyle(Color.primary)
                        .swipeActions(edge: .leading) { Button("Editar") { editing = t } }
                    }
                    .onDelete { model.library.templates.remove(atOffsets: $0) }
                    .onMove { model.library.templates.move(fromOffsets: $0, toOffset: $1) }
                } footer: {
                    Text("Toca una plantilla para añadirla al \(Fmt.string(day, "dMMMM")). Desliza a la derecha para editarla.")
                }
                Button("Nueva plantilla", systemImage: "plus") { editing = EventTemplate() }
            }
            .navigationTitle("Plantillas").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { EditButton() }
            }
            .alert("No se ha podido crear el evento", isPresented: $failed) {}
            .sheet(item: $editing) { TemplateEditor(template: $0) }
        }
    }

    private func clock(_ m: Int) -> String { String(format: "%02d:%02d", m / 60 % 24, m % 60) }
}

private struct TemplateEditor: View {
    @State var template: EventTemplate
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let midnight = Calendar.current.startOfDay(for: Date())
        NavigationStack {
            Form {
                TextField("Título", text: $template.title)
                Toggle("Todo el día", isOn: $template.allDay)
                if !template.allDay {
                    DatePicker("Empieza", selection: Binding(
                        get: { midnight.addingTimeInterval(Double(template.startMinutes) * 60) },
                        set: { template.startMinutes = Int($0.timeIntervalSince(midnight) / 60) }), displayedComponents: .hourAndMinute)
                    Stepper("Duración: \(template.durationMinutes / 60) h \(template.durationMinutes % 60) min", value: $template.durationMinutes, in: 15...1440, step: 15)
                }
                TextField("Lugar", text: $template.location)
                CalendarPicker(title: "Calendario", selection: $template.calendarID)
            }
            .navigationTitle("Plantilla").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        if let i = model.library.templates.firstIndex(where: { $0.id == template.id }) { model.library.templates[i] = template } else { model.library.templates.append(template) }
                        dismiss()
                    }.disabled(template.title.isEmpty)
                }
            }
        }
    }
}

struct CalendarPicker: View {
    let title: String
    @Binding var selection: String
    var type = EKEntityType.event
    var body: some View {
        Picker(L(title), selection: $selection) {
            Text("Por defecto").tag("")
            ForEach(EventProvider.store.calendars(for: type).filter(\.allowsContentModifications), id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
        }
    }
}
