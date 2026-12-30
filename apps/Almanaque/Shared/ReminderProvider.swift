import EventKit
import Foundation
import UIKit

/// Recordatorios de Apple, mostrados como eventos sin duración.
extension EventProvider {
    static var remindersAuthorized: Bool { isDemo || EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    private final class Box: @unchecked Sendable { var items: [CalEvent] = [] }

    /// Espera la respuesta de EventKit: no debe llamarse desde el hilo principal.
    private static func fetch(_ predicate: NSPredicate) -> [CalEvent] {
        let box = Box(), done = DispatchSemaphore(value: 0)
        store.fetchReminders(matching: predicate) { found in
            box.items = (found ?? []).map { convert($0) }
            done.signal()
        }
        return done.wait(timeout: .now() + 8) == .success ? box.items : []
    }

    private static func lists(_ library: Library) -> [EKCalendar] {
        store.calendars(for: .reminder).filter { !library.hiddenCalendars.contains($0.calendarIdentifier) }
    }

    /// Pendientes (también los que no tienen fecha) y completados en los últimos días.
    static func reminders(_ library: Library, completedSince: Date) -> [CalEvent] {
        if isDemo { return demoReminders() }
        let lists = lists(library)
        guard remindersAuthorized, !lists.isEmpty else { return [] }
        return fetch(store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: lists))
            + fetch(store.predicateForCompletedReminders(withCompletionDateStarting: completedSince, ending: nil, calendars: lists))
    }

    /// Los que tienen fecha dentro del intervalo, para el calendario.
    static func reminders(from: Date, to: Date, library: Library) -> [CalEvent] {
        guard library.showReminders else { return [] }
        let firstDay = Calendar.current.startOfDay(for: from)
        var out: [CalEvent] = []
        for r in reminders(library, completedSince: from.addingTimeInterval(-60 * 86400)) {
            guard r.hasDate, r.start < to, r.lastDay >= firstDay else { continue }
            if r.completed && !library.showCompleted { continue }
            out.append(dress(r, library))
        }
        return out
    }

    static func convert(_ r: EKReminder) -> CalEvent {
        let cal = Calendar.current
        let due = r.dueDateComponents.flatMap { cal.date(from: $0) }
        let timed = r.dueDateComponents?.hour != nil
        let start = due.map { timed ? $0 : cal.startOfDay(for: $0) } ?? .distantFuture
        return CalEvent(eventID: r.calendarItemIdentifier, title: r.title ?? "", start: start,
                        end: due == nil || timed ? start : cal.date(byAdding: .day, value: 1, to: start)!, allDay: !timed,
                        color: RGBA(UIColor(cgColor: r.calendar?.cgColor ?? UIColor.systemOrange.cgColor)),
                        calendarID: r.calendar?.calendarIdentifier ?? "", location: "", isHoliday: false,
                        isReminder: true, completed: r.isCompleted, notes: r.notes ?? "", hasDate: due != nil)
    }

    static func originalReminder(of e: CalEvent) -> EKReminder? {
        e.isReminder ? store.calendarItem(withIdentifier: e.eventID) as? EKReminder : nil
    }

    static func demoReminders() -> [CalEvent] {
        let cal = Calendar.current, today = cal.startOfDay(for: Date()), color = RGBA(0xF29B38)
        func make(_ title: String, _ day: Int?, _ hour: Int?, _ notes: String = "", done: Bool = false) -> CalEvent {
            let base = day.map { cal.date(byAdding: .day, value: $0, to: today)! } ?? .distantFuture
            let start = hour.map { cal.date(byAdding: .hour, value: $0, to: base)! } ?? base
            return CalEvent(eventID: "r-\(title)", title: title, start: start, end: day == nil || hour != nil ? start : base.addingTimeInterval(86400),
                            allDay: hour == nil, color: color, calendarID: "demo", location: "", isHoliday: false,
                            isReminder: true, completed: done, notes: notes, hasDate: day != nil)
        }
        return [
            make("Llamar al taller", 0, 20, "Preguntar por la revisión y el presupuesto"), make("Regar las plantas", 0, nil, done: true),
            make("Comprar entradas", 2, 10), make("Devolver el libro", -1, nil, "En la biblioteca del centro"),
            make("Ideas para el salón", nil, nil, "Estantería, lámpara y alfombra"),
        ]
    }
}
