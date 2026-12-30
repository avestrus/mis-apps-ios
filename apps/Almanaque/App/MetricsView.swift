import EventKit
import SwiftUI

struct MetricsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var values: [UUID: MetricValue] = [:]
    @State private var editing: Metric?

    private struct Key: Hashable { let metrics: [Metric]; let routine: Routine; let version: Int }

    var body: some View {
        let style = model.library.appStyle, p = style.palette(scheme)
        let metrics = model.library.metrics
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    let small = metrics.filter { $0.kind != .year }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 10)], spacing: 10) {
                        ForEach(small) { card($0, style, p).frame(height: 158 * max(1, style.titleScale * 0.75)) }
                    }
                    ForEach(metrics.filter { $0.kind == .year }) { card($0, style, p) }
                    if metrics.isEmpty { start(style, p) }
                }
                .padding(16)
            }
            .background { StyleBackground(style: style, palette: p).ignoresSafeArea() }
            .navigationTitle("Métricas").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { Button("Nueva métrica", systemImage: "plus") { editing = Metric() } }
            }
            .sheet(item: $editing) { m in MetricEditor(metric: m, isNew: !model.library.metrics.contains { $0.id == m.id }) }
        }
        .task(id: Key(metrics: metrics, routine: model.library.routine, version: model.remindersVersion)) {
            let library = model.library
            values = await Task.detached {
                Dictionary(library.metrics.map { ($0.id, MetricMath.value($0, library)) }, uniquingKeysWith: { a, _ in a })
            }.value
        }
    }

    private func card(_ m: Metric, _ style: CalendarStyle, _ p: Palette) -> some View {
        Button { editing = m } label: {
            MetricCard(metric: m, value: values[m.id] ?? MetricValue(), library: model.library, style: style, palette: p)
                .padding(14)
                .background(p.card.color, in: RoundedRectangle(cornerRadius: max(18, style.cornerRadius), style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Poner la primera", systemImage: "arrow.up.to.line") {
                guard let i = model.library.metrics.firstIndex(where: { $0.id == m.id }) else { return }
                withAnimation { model.library.metrics.insert(model.library.metrics.remove(at: i), at: 0) }
            }
            Button("Eliminar", systemImage: "trash", role: .destructive) { withAnimation { model.library.metrics.removeAll { $0.id == m.id } } }
        }
    }

    private func start(_ style: CalendarStyle, _ p: Palette) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "chart.bar.fill").font(.largeTitle).foregroundStyle(p.secondary.color)
            Text("Sigue rachas, objetivos y cuentas atrás.").font(style.font(16, 5)).multilineTextAlignment(.center)
            if !model.library.routine.activities.isEmpty {
                Button("Empezar con mi plantilla") {
                    model.library.metrics = model.library.routine.activities.map { Metric(kind: .streak, activityID: $0.id.uuidString, title: $0.title, color: $0.color) }
                        + [Metric(kind: .year)]
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .foregroundStyle(p.text.color)
        .padding(.top, 60)
    }
}

private struct MetricEditor: View {
    @State var metric: Metric
    let isNew: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var fromCalendar = false
    @State private var loaded = false

    private var ready: Bool { metric.kind == .year || !metric.activityID.isEmpty || !metric.title.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Tipo", selection: $metric.kind) {
                        ForEach(MetricKind.allCases) { k in Label(k.label, systemImage: k.icon).tag(k) }
                    }
                } footer: { Text(L(metric.kind.help)) }
                Section {
                    if metric.kind.usesActivities && metric.kind.usesEvents {
                        Picker("Origen", selection: $fromCalendar) {
                            Text("Mi plantilla").tag(false)
                            Text("Calendario").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }
                    if fromCalendar {
                        NavigationLink { TitlePicker(future: metric.kind == .countdown, metric: $metric) } label: {
                            LabeledContent("Evento", value: metric.title.isEmpty ? L("Elegir") : metric.title)
                        }
                    } else {
                        Picker("Actividad", selection: $metric.activityID) {
                            Text(metric.kind == .year ? "Todas las actividades" : "Elegir").tag("")
                            ForEach(model.library.routine.activities) { Text($0.title).tag($0.id.uuidString) }
                        }
                    }
                    if metric.kind == .goal { Stepper("Veces por semana: \(metric.target)", value: $metric.target, in: 1...7) }
                } footer: {
                    if fromCalendar { Text("Cuenta los eventos de tu calendario que se llamen igual.") } else { Text("Cuenta los días en que la marcas como hecha.") }
                }
                if !isNew { Button("Eliminar métrica", role: .destructive) { model.library.metrics.removeAll { $0.id == metric.id }; dismiss() } }
            }
            .navigationTitle(isNew ? "Nueva métrica" : "Editar métrica").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar", action: save).disabled(!ready) }
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            fromCalendar = metric.activityID.isEmpty && !metric.title.isEmpty
        }
        .onChange(of: metric.kind) { _, kind in
            if !kind.usesActivities { fromCalendar = true }
            if !kind.usesEvents { fromCalendar = false }
        }
        .onChange(of: fromCalendar) { _, calendar in
            // Al cambiar de origen no vale lo elegido en el otro.
            if calendar == metric.activityID.isEmpty { return }
            metric.activityID = ""
            metric.title = ""
        }
    }

    private func save() {
        if let a = model.library.routine.activities.first(where: { $0.id.uuidString == metric.activityID }) {
            metric.title = a.title
            metric.color = a.color
        } else if !fromCalendar && metric.activityID.isEmpty {
            metric.title = ""
        }
        if let i = model.library.metrics.firstIndex(where: { $0.id == metric.id }) { model.library.metrics[i] = metric } else { model.library.metrics.append(metric) }
        dismiss()
    }
}

/// Títulos de los eventos del calendario, sin repetir.
private struct TitlePicker: View {
    let future: Bool
    @Binding var metric: Metric
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var all: [CalEvent] = []
    @State private var text = ""

    var body: some View {
        List(all.filter { text.isEmpty || $0.title.localizedCaseInsensitiveContains(text) }) { e in
            Button {
                metric.title = e.title
                metric.color = e.color
                dismiss()
            } label: {
                HStack {
                    Image(systemName: e.symbol).foregroundStyle(e.color.color).frame(width: 28)
                    VStack(alignment: .leading) {
                        Text(e.title)
                        Text(Fmt.string(e.start, "EEEdMMMyyyy")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .foregroundStyle(Color.primary)
        }
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always))
        .navigationTitle("Evento")
        .task {
            let library = model.library, future = self.future
            all = await Task.detached {
                let now = Date()
                let found = EventProvider.events(from: future ? now : MonthMath.add(-24, to: now), to: future ? MonthMath.add(24, to: now) : now, library: library)
                    .filter { !$0.isReminder && !$0.title.isEmpty }
                    .sorted { future ? $0.start < $1.start : $0.start > $1.start }
                var seen = Set<String>()
                return found.filter { seen.insert(EventIcon.key($0.title)).inserted }
            }.value
        }
    }
}
