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
    var remindersAuthorized = EventProvider.remindersAuthorized
    /// Cambia cuando hay que volver a leer la lista de recordatorios.
    var remindersVersion = 0
    var sheet: AppSheet?
    /// Ventana que se ve bajo la fecha.
    var page = DayPage.events
    /// Hacia dónde se desliza el dedo para cambiar de día.
    var swipe: Edge?
    /// Hay un bloque levantado con el dedo.
    var dragging = false
    var notice: MoveNotice?
    /// Panel para mover los márgenes viendo el calendario.
    var adjusting = false
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    static func monthStart(_ d: Date) -> Date { Calendar.current.dateInterval(of: .month, for: d)!.start }

    func requestAccess() async {
        if !EventProvider.authorized { _ = try? await EventProvider.store.requestFullAccessToEvents() }
        authorized = EventProvider.authorized
        reload()
        if !EventProvider.remindersAuthorized { _ = try? await EventProvider.store.requestFullAccessToReminders() }
        remindersAuthorized = EventProvider.remindersAuthorized
        remindersVersion += 1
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

    /// Pasa al día siguiente o al anterior.
    func step(_ days: Int) {
        let day = Calendar.current.date(byAdding: .day, value: days, to: selected) ?? selected
        withAnimation(.snappy(duration: 0.35)) { go(to: day) }
    }

    /// Al deslizar, el día nuevo empuja al anterior; en los demás cambios solo se funde.
    var dayTransition: AnyTransition { swipe.map { AnyTransition.push(from: $0) } ?? .opacity }

    func show(_ new: DayPage) {
        // La semana plegada es la del día elegido, así que el mes tiene que ser el suyo.
        if new == .day, month != Self.monthStart(selected) { month = Self.monthStart(selected) }
        withAnimation(.smooth(duration: 0.45)) { page = new }
    }

    func changed() {
        remindersVersion += 1
        reload()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Con DUAL abierta se sabe qué pantalla se usa; con ella cerrada, lo dice la automatización de Atajos.
    func using(_ side: ScreenSide) {
        guard ScreenSide.current != side else { return }
        ScreenSide.current = side
        if library.backdrops.contains(where: { $0.closed != nil && $0.open != nil }) { WidgetCenter.shared.reloadAllTimelines() }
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

    func isDone(_ e: CalEvent) -> Bool { e.isReminder || e.isActivity ? e.completed : library.done[e.id] != nil }

    func toggleDone(_ e: CalEvent) {
        if e.isActivity { return toggleActivity(e) }
        if e.isReminder {
            guard let r = EventProvider.originalReminder(of: e) else { return }
            r.isCompleted.toggle()
            try? EventProvider.store.save(r, commit: true)
            changed()
            return
        }
        // El historial se conserva entero: servirá para las rachas y las métricas.
        if library.done.removeValue(forKey: e.id) == nil {
            library.done[e.id] = e.start
            library.doneTitles[e.id] = e.title
        } else { library.doneTitles[e.id] = nil }
    }

    func setLook(_ look: EventLook, for title: String) {
        let key = EventIcon.key(title)
        guard !key.isEmpty, (library.looks[key] ?? EventLook()) != look else { return }
        library.looks[key] = look == EventLook() ? nil : look
        reload()
    }

    func delete(_ event: CalEvent, future: Bool) {
        if let r = EventProvider.originalReminder(of: event) {
            try? EventProvider.store.remove(r, commit: true)
            changed()
            return
        }
        guard let e = EventProvider.original(of: event) else { return }
        try? EventProvider.store.remove(e, span: future ? .futureEvents : .thisEvent)
        changed()
    }

    func reminderList() -> EKCalendar? {
        guard remindersAuthorized else { return nil }
        if !library.defaultList.isEmpty, let c = EventProvider.store.calendar(withIdentifier: library.defaultList), c.allowsContentModifications { return c }
        return EventProvider.store.defaultCalendarForNewReminders()
    }

    func writableCalendar(_ id: String) -> EKCalendar? {
        for candidate in [id, library.defaultCalendar] where !candidate.isEmpty {
            if let c = EventProvider.store.calendar(withIdentifier: candidate), c.allowsContentModifications { return c }
        }
        return EventProvider.store.defaultCalendarForNewEvents
    }
}

enum AppSheet: Identifiable {
    case settings, search, metrics, routine(CalEvent?, onlyDay: Bool), reminders, newReminder, edit(CalEvent?), new(Date), copy(CalEvent)
    var id: String {
        switch self {
        case .settings: "settings"; case .search: "search"; case .metrics: "metrics"; case .routine(let e, _): "routine" + (e?.id ?? ""); case .reminders: "reminders"; case .newReminder: "newReminder"
        case .edit(let e): "edit" + (e?.id ?? ""); case .copy(let e): "copy" + e.id
        case .new(let d): "new\(d.timeIntervalSince1970)"
        }
    }
}

@main
struct AlmanaqueApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase
    @State private var welcome = false
    @State private var warning = false
    private let isNew = !SharedStore.hasLibrary && !EventProvider.isDemo

    init() {
        SharedStore.registerFonts()
        // Se guarda desde el primer arranque para que los widgets vean los mismos estilos que la app.
        if !SharedStore.hasLibrary { SharedStore.save(.initial) }
    }

    var body: some Scene {
        WindowGroup {
            root
                .environment(model)
                .task {
                    await model.requestAccess()
                    welcome = isNew
                }
                .sheet(isPresented: $welcome) { WelcomeBack().environment(model) }
                .alert("No se ha podido guardar la copia de DUAL.", isPresented: $warning) {} message: {
                    Text("Comprueba la carpeta en Ajustes, en «Copia automática».")
                }
                .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in model.changed() }
                .onChange(of: phase) { _, new in
                    if new == .active { model.authorized = EventProvider.authorized; model.remindersAuthorized = EventProvider.remindersAuthorized; model.reload() } else { model.flush() }
                    if new == .active { warning = BackupFolder.shared.failed }
                    if new == .background { Task { await BackupFolder.shared.save(model.library) } }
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
