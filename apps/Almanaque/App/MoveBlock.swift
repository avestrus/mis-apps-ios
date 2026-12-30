import EventKit
import SwiftUI
import UIKit

/// Aviso breve tras mover algo, con la opción de deshacerlo.
struct MoveNotice: Identifiable {
    let id = UUID()
    let text: String
    var undo: (() -> Void)?
}

extension AppModel {
    /// Los calendarios de solo lectura, como los festivos, no se pueden mover.
    func canMove(_ e: CalEvent) -> Bool {
        if e.isActivity { return true }
        if e.isReminder { return EventProvider.originalReminder(of: e)?.calendar?.allowsContentModifications ?? false }
        return EventProvider.original(of: e)?.calendar?.allowsContentModifications ?? false
    }

    /// Mueve un bloque del día elegido. Las rutinas cambian solo ese día; lo demás, en su app de Apple.
    func move(_ e: CalEvent, by minutes: Int) {
        guard minutes != 0 else { return }
        let delta = Double(minutes) * 60
        do {
            let undo: () throws -> Void
            if e.isActivity { undo = moveActivity(e, minutes) } else if e.isReminder { undo = try moveReminder(e, delta) } else { undo = try moveEvent(e, delta) }
            if !e.isActivity { shift(e.id, delta); changed() }
            show(MoveNotice(text: String(format: L("Movido a las %@"), Fmt.time(e.start.addingTimeInterval(delta), library))) { [weak self] in
                guard let self else { return }
                notice = nil
                do {
                    try undo()
                    if !e.isActivity { changed() }
                } catch { show(MoveNotice(text: L("No se ha podido mover"))) }
            })
        } catch {
            show(MoveNotice(text: L("No se ha podido mover")))
            changed()
        }
    }

    func show(_ new: MoveNotice) {
        withAnimation { notice = new }
        Task {
            try? await Task.sleep(for: .seconds(6))
            if notice?.id == new.id { withAnimation { notice = nil } }
        }
    }

    /// Cambia el sitio en pantalla sin esperar a que EventKit vuelva a leer los datos.
    private func shift(_ id: String, _ delta: Double) {
        guard let i = events.firstIndex(where: { $0.id == id }) else { return }
        events[i].start += delta
        events[i].end += delta
        if library.done.removeValue(forKey: id) != nil { library.done[events[i].id] = events[i].start }
        if let title = library.doneTitles.removeValue(forKey: id) { library.doneTitles[events[i].id] = title }
    }

    private func moveActivity(_ e: CalEvent, _ minutes: Int) -> () -> Void {
        let key = Routine.key(selected), old = library.routine.overrides[key]
        let plan = library.plan(selected)
        // Las demás se quedan donde están: su hora de hoy pasa a ser fija.
        library.routine.overrides[key] = plan.slots.map { s in
            var a = s.activity
            a.fixed = s.start + (a.id.uuidString == e.eventID ? minutes : 0)
            return a
        } + plan.left
        return { [weak self] in self?.library.routine.overrides[key] = old }
    }

    private func moveEvent(_ e: CalEvent, _ delta: Double) throws -> () throws -> Void {
        guard let ek = EventProvider.original(of: e), let start = ek.startDate, let end = ek.endDate else { throw CocoaError(.fileNoSuchFile) }
        func set(_ a: Date, _ b: Date) throws {
            ek.startDate = a
            ek.endDate = b
            do { try EventProvider.store.save(ek, span: .thisEvent) } catch { ek.reset(); throw error }
        }
        try set(start + delta, end + delta)
        return { try set(start, end) }
    }

    private func moveReminder(_ e: CalEvent, _ delta: Double) throws -> () throws -> Void {
        guard let r = EventProvider.originalReminder(of: e), let due = r.dueDateComponents else { throw CocoaError(.fileNoSuchFile) }
        let start = r.startDateComponents, alarms = r.alarms
        func store() throws {
            do { try EventProvider.store.save(r, commit: true) } catch { r.reset(); throw error }
        }
        let cal = Calendar.current
        var parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: e.start + delta)
        parts.calendar = cal
        parts.timeZone = cal.timeZone
        if start != nil { r.startDateComponents = parts }
        r.dueDateComponents = parts
        // El aviso a una hora se mueve con el recordatorio; los de ubicación no cambian.
        r.alarms = alarms?.map { a in a.absoluteDate.map { EKAlarm(absoluteDate: $0 + delta) } ?? a }
        try store()
        return {
            r.startDateComponents = start
            r.dueDateComponents = due
            r.alarms = alarms
            try store()
        }
    }
}

/// Mantener pulsado y arrastrar. Es un gesto de UIKit para que convivan el desplazamiento de la lista y la pulsación corta.
struct HoldDrag: UIGestureRecognizerRepresentable {
    let action: (UIGestureRecognizer.State, Double) -> Void

    /// Convive con la pulsación corta, pero no con los desplazamientos.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !(other is UIPanGestureRecognizer)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.35
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        action(recognizer.state, Double(recognizer.location(in: nil).y))
    }
}

struct NoticeView: View {
    @Environment(AppModel.self) private var model
    let palette: Palette

    var body: some View {
        if let notice = model.notice {
            HStack(spacing: 12) {
                Text(notice.text).foregroundStyle(palette.text.color)
                if let undo = notice.undo { Button("Deshacer", action: undo).bold().buttonStyle(.plain).foregroundStyle(palette.holiday.color) }
            }
            .font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 14).frame(height: 40)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
            .transition(.opacity)
        }
    }
}
