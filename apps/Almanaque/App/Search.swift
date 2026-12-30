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
