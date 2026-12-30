import EventKit
import Foundation
import UIKit

struct CalEvent: Identifiable, Hashable {
    var eventID: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var color: RGBA
    var calendarID: String
    var location: String
    var isHoliday: Bool
    var symbol = "calendar"
    var isReminder = false
    var completed = false
    var notes = ""
    /// Falso en los recordatorios sin fecha, que no salen en el calendario.
    var hasDate = true
    /// Actividad de la plantilla diaria de DUAL.
    var isActivity = false

    var id: String { "\(eventID)-\(start.timeIntervalSince1970)" }

    var firstDay: Date { Calendar.current.startOfDay(for: start) }
    /// Último día que ocupa: un evento que acaba a las 00:00 no cuenta en el día siguiente.
    var lastDay: Date { max(firstDay, Calendar.current.startOfDay(for: end.addingTimeInterval(-1))) }
    func covers(_ day: Date) -> Bool { firstDay <= day && day <= lastDay }
}

enum EventProvider {
    static let store = EKEventStore()
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    static var authorized: Bool { isDemo || EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    static func isHolidayCalendar(_ c: EKCalendar, _ library: Library) -> Bool {
        if !library.holidayCalendars.isEmpty { return library.holidayCalendars.contains(c.calendarIdentifier) }
        let t = c.title.lowercased()
        return ["festiv", "holiday", "férié", "feiertag", "festiu", "feriado"].contains { t.contains($0) }
    }

    static func events(from: Date, to: Date, library: Library) -> [CalEvent] {
        let tasks = reminders(from: from, to: to, library: library)
        if isDemo { return (demoEvents().filter { $0.end > from && $0.start < to }.map { dress($0, library) } + tasks).sorted(by: order) }
        return (calendarEvents(from: from, to: to, library: library) + tasks).sorted(by: order)
    }

    private static func calendarEvents(from: Date, to: Date, library: Library) -> [CalEvent] {
        guard authorized else { return [] }
        let calendars = store.calendars(for: .event).filter { !library.hiddenCalendars.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let holidays = Set(calendars.filter { isHolidayCalendar($0, library) }.map(\.calendarIdentifier))
        return store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: calendars))
            .map { dress(convert($0, holidays: holidays), library) }
    }

    static func convert(_ e: EKEvent, holidays: Set<String>) -> CalEvent {
        let id = e.calendar?.calendarIdentifier ?? ""
        return CalEvent(eventID: e.eventIdentifier ?? UUID().uuidString, title: e.title ?? "", start: e.startDate, end: e.endDate,
                        allDay: e.isAllDay, color: RGBA(UIColor(cgColor: e.calendar?.cgColor ?? UIColor.systemBlue.cgColor)),
                        calendarID: id, location: e.location ?? "", isHoliday: holidays.contains(id))
    }

    /// Añade el símbolo y, si el usuario ha elegido uno, el color propio.
    static func dress(_ event: CalEvent, _ library: Library) -> CalEvent {
        var e = event
        let look = library.looks[EventIcon.key(e.title)]
        e.symbol = look.flatMap { $0.symbol.isEmpty ? nil : $0.symbol } ?? EventIcon.automatic(e.title, holiday: e.isHoliday)
        if e.isReminder && e.symbol == "calendar" { e.symbol = "checklist" }
        if let color = look?.color { e.color = color }
        return e
    }

    static func order(_ a: CalEvent, _ b: CalEvent) -> Bool {
        if a.allDay != b.allDay { return a.allDay }
        return a.start != b.start ? a.start < b.start : a.title < b.title
    }

    /// Recupera el evento original; en los repetidos, la aparición concreta.
    static func original(of event: CalEvent) -> EKEvent? {
        guard !event.isReminder, !event.isActivity else { return nil }
        let p = store.predicateForEvents(withStart: event.start.addingTimeInterval(-1), end: max(event.end, event.start.addingTimeInterval(1)), calendars: nil)
        return store.events(matching: p).first { $0.eventIdentifier == event.eventID && $0.startDate == event.start }
            ?? store.event(withIdentifier: event.eventID)
    }

    // MARK: Datos de ejemplo (capturas y vista previa)

    static func demoEvents() -> [CalEvent] {
        let cal = Calendar.current
        let month = cal.dateInterval(of: .month, for: Date())!.start
        let blue = RGBA(0x3B9BE8), green = RGBA(0x6CCB94), red = RGBA(0xE0605E), gray = RGBA(0xA7A7AD), violet = RGBA(0x8A6BD8)
        func make(_ offset: Int, _ day: Int, _ title: String, _ color: RGBA, _ hour: Int? = nil, days: Int = 1, holiday: Bool = false, place: String = "") -> CalEvent {
            let base = cal.date(byAdding: .day, value: day - 1, to: cal.date(byAdding: .month, value: offset, to: month)!)!
            let start = hour.map { cal.date(byAdding: .hour, value: $0, to: base)! } ?? base
            let end = hour != nil ? start.addingTimeInterval(3600) : cal.date(byAdding: .day, value: days, to: base)!
            return CalEvent(eventID: "\(offset)-\(day)-\(title)", title: title, start: start, end: end, allDay: hour == nil,
                            color: color, calendarID: "demo", location: place, isHoliday: holiday)
        }
        let today = cal.component(.day, from: Date())
        return (-1...1).flatMap { m in [
            make(m, 2, "Gimnasio", gray, 18), make(m, 3, "Reunión", green, 10), make(m, 5, "Viaje", blue, days: 3),
            make(m, 8, "Festivo", red, holiday: true), make(m, 9, "Entrega", green), make(m, 9, "Gimnasio", gray, 18),
            make(m, 11, "Congreso", green, days: 2), make(m, 13, "Paseo", blue, 11), make(m, 16, "Dentista", violet, 9),
            make(m, 16, "Gimnasio", gray, 18), make(m, 19, "Concierto", blue, 21), make(m, 22, "Pedido", blue),
            make(m, 23, "Gimnasio", gray, 18), make(m, 25, "Diseño", green, days: 2), make(m, 25, "Nómina", green), make(m, 26, "Cena", violet, 21),
        ] }.appending([
            make(0, today, "🥗 Comida", blue, 13, place: "Café Central"), make(0, today, "🎨 Museo", blue, 17, place: "Museo del Prado"),
            make(0, today, "Informe", violet, 13), make(0, today, "Cumpleaños de Leo", red), make(0, today, "Correr", gray, 7),
            make(0, today + 1, "Llamada con Ana", green, 12),
        ]).sorted(by: order)
    }
}

private extension Array {
    func appending(_ other: [Element]) -> [Element] { self + other }
}

enum Fmt {
    static func string(_ date: Date, _ template: String) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }
    static func time(_ date: Date, _ library: Library) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: library.use24h ? "es_ES" : "en_US")
        f.dateFormat = library.use24h ? "HH:mm" : "h:mm a"
        return f.string(from: date)
    }
    /// «10:00 – 11:00», o solo la hora si no dura nada.
    static func span(_ e: CalEvent, _ library: Library) -> String {
        e.end <= e.start ? time(e.start, library) : "\(time(e.start, library)) – \(time(e.end, library))"
    }
    static func length(_ minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
    static func link(_ day: Date) -> URL { URL(string: "almanaque://day/\(Int(day.timeIntervalSince1970))")! }
}
