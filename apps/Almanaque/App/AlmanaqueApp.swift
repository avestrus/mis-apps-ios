import EventKit
import SwiftUI
import WidgetKit

@MainActor @Observable
final class AppModel {
    var library = SharedStore.load() {
        didSet { if library != oldValue { scheduleSave() } }
    }
    var selected = Calendar.current.startOfDay(for: Date())
    var month: Date? = AppModel.monthStart(Date())
    var events: [CalEvent] = []
    var authorized = EventProvider.authorized
    var sheet: AppSheet?
    /// Panel para mover los márgenes viendo el calendario.
    var adjusting = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    static func monthStart(_ d: Date) -> Date { Calendar.current.dateInterval(of: .month, for: d)!.start }

    func requestAccess() async {
        if !EventProvider.authorized { _ = try? await EventProvider.store.requestFullAccessToEvents() }
        authorized = EventProvider.authorized
        reload()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Carga los eventos de cuatro meses alrededor del visible.
    func reload() {
        let center = month ?? Self.monthStart(selected), library = library
        loadTask?.cancel()
        loadTask = Task {
            let found = await Task.detached(priority: .userInitiated) {
                EventProvider.events(from: MonthMath.add(-4, to: center), to: MonthMath.add(5, to: center), library: library)
            }.value
            if !Task.isCancelled { events = found }
        }
    }

    func go(to day: Date) {
        selected = Calendar.current.startOfDay(for: day)
        month = Self.monthStart(day)
    }

    func changed() {
        reload()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func flush() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        SharedStore.save(library)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { flush() }
        }
    }

    func eventsOn(_ day: Date) -> [CalEvent] { events.filter { $0.covers(day) } }

    func isDone(_ e: CalEvent) -> Bool { library.done[e.id] != nil }

    func toggleDone(_ e: CalEvent) {
        if library.done.removeValue(forKey: e.id) == nil { library.done[e.id] = e.start }
        // Las marcas antiguas no hacen falta.
        let limit = Date().addingTimeInterval(-60 * 86400)
        library.done = library.done.filter { $0.value > limit }
    }

    func setLook(_ look: EventLook, for title: String) {
        let key = EventIcon.key(title)
        guard !key.isEmpty, (library.looks[key] ?? EventLook()) != look else { return }
        library.looks[key] = look == EventLook() ? nil : look
        reload()
    }

    func delete(_ event: CalEvent, future: Bool) {
        guard let e = EventProvider.original(of: event) else { return }
        try? EventProvider.store.remove(e, span: future ? .futureEvents : .thisEvent)
        changed()
    }

    @discardableResult
    func add(_ t: EventTemplate, on day: Date) -> Bool {
        let e = EKEvent(eventStore: EventProvider.store)
        e.title = t.title
        e.location = t.location.isEmpty ? nil : t.location
        e.isAllDay = t.allDay
        e.startDate = t.allDay ? day : Calendar.current.date(byAdding: .minute, value: t.startMinutes, to: day)!
        e.endDate = t.allDay ? day : e.startDate.addingTimeInterval(Double(t.durationMinutes) * 60)
        e.calendar = writableCalendar(t.calendarID)
        let ok = (try? EventProvider.store.save(e, span: .thisEvent)) != nil
        changed()
        return ok
    }

    func writableCalendar(_ id: String) -> EKCalendar? {
        for candidate in [id, library.defaultCalendar] where !candidate.isEmpty {
            if let c = EventProvider.store.calendar(withIdentifier: candidate), c.allowsContentModifications { return c }
        }
        return EventProvider.store.defaultCalendarForNewEvents
    }
}

enum AppSheet: Identifiable {
    case settings, search, templates, edit(CalEvent?), new(Date), copy(CalEvent)
    var id: String {
        switch self {
        case .settings: "settings"; case .search: "search"; case .templates: "templates"
        case .edit(let e): "edit" + (e?.id ?? ""); case .copy(let e): "copy" + e.id
        case .new(let d): "new\(d.timeIntervalSince1970)"
        }
    }
}

@main
struct AlmanaqueApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    init() {
        SharedStore.registerFonts()
        // Se guarda desde el primer arranque para que los widgets vean los mismos estilos que la app.
        if !SharedStore.hasLibrary { SharedStore.save(.initial) }
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(model)
                .task { await model.requestAccess() }
                .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in model.changed() }
                .onChange(of: phase) { _, new in
                    if new == .active { model.authorized = EventProvider.authorized; model.reload() } else { model.flush() }
                }
                .onOpenURL { url in
                    if url.host() == "day", let t = Double(url.lastPathComponent) {
                        model.sheet = nil
                        model.go(to: Date(timeIntervalSince1970: t))
                    }
                }
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-screen"), i + 1 < args.count { DemoScreen(name: args[i + 1]) } else { MonthScreen() }
        #else
        MonthScreen()
        #endif
    }
}
