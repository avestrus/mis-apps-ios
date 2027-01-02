#if DEBUG
import SwiftUI

/// Pantallas para las capturas automáticas en el simulador.
struct DemoScreen: View {
    let name: String
    @Environment(AppModel.self) private var model
    @State private var check = "…"

    var body: some View {
        switch name {
        case "estilo": NavigationStack { StyleEditor(id: model.library.widgetStyleID) }
        case "ajustes": SettingsView()
        case "recordatorios": RemindersView()
        case "plantilla": RoutineView(day: model.selected).onAppear { routine() }
        case "rutina": MonthScreen().onAppear { routine(); model.page = .day }
        // Se pliega y se vuelve a desplegar, para ver que las dos animaciones acaban bien.
        case "plegado": MonthScreen().task { routine(); try? await Task.sleep(for: .seconds(1)); model.show(.day) }
        case "desplegado": MonthScreen().task { routine(); model.show(.day); try? await Task.sleep(for: .seconds(1)); model.show(.events) }
        case "eventos": MonthScreen().onAppear { routine(); model.page = .events }
        case "calendario": MonthScreen().task { try? await Task.sleep(for: .seconds(2)); model.show(.events) }
        case "pendientes": MonthScreen().onAppear { routine(); model.page = .reminders }
        case "horas2": opened().onAppear { routine(); hours(); model.page = .day }
        case "rutina2": opened().onAppear { routine(); model.page = .day }
        case "recordatorio": NewItemView(day: model.selected, reminder: true)
        case "xl": page { three(.widgetDefault, 0) }
        case "xl2": page { three(custom("Aurora", .gradient, .rounded, .circle), 1) }
        case "xl3": page { three(custom("Crema", .solid, .serif, .square), 2) }
        case "widgets": page { widgets }
        case "semana": page { VStack(spacing: 16) {
            frame(.widgetDefault, 345, 160) { WeekBlock(date: Date(), style: .widgetDefault, palette: CalendarStyle.widgetDefault.palette, events: events, display: .titles) }
            frame(.widgetDefault, 345, 360) { DayBlockView(date: Date(), library: demoLibrary, style: .widgetDefault, palette: CalendarStyle.widgetDefault.palette, events: events, window: 10) }
        } }
        case "metricas": MetricsView().onAppear {
            var r = sample
            let today = Calendar.current.startOfDay(for: Date())
            for i in 0..<200 where i % 9 != 7 {
                let day = Calendar.current.date(byAdding: .day, value: -i, to: today)!
                r.done[Routine.key(day)] = r.activities.prefix(1 + i % 4).map(\.id)
            }
            model.library.routine = r
            model.library.metrics = [
                Metric(kind: .streak, activityID: r.activities[0].id.uuidString, color: r.activities[0].color),
                Metric(kind: .last, title: "Dentista", color: RGBA(0x8A6BD8)), Metric(kind: .countdown, title: "Viaje", color: RGBA(0x3B9BE8)),
                Metric(kind: .goal, activityID: r.activities[2].id.uuidString, target: 4, color: r.activities[2].color), Metric(kind: .year),
            ]
        }
        // Mañana: rutinas sobre la línea y una que coincide con un evento.
        case "linea": MonthScreen().task {
            routine(); hours(); model.page = .day
            try? await Task.sleep(for: .seconds(2))
            model.swipe = .trailing
            try? await Task.sleep(for: .milliseconds(100))
            model.step(1)
        }
        case "bienvenida": MonthScreen().sheet(isPresented: .constant(true)) { WelcomeBack() }
        case "copia": NavigationStack { Form { Text(verbatim: check); BackupFolderSection(); BackupSection() } }.task { check = await roundTrip() }
        case "transparente": NavigationStack { BackdropsView() }
        // Prueba de la acción de Atajos y de la sección que la explica.
        case "modos": NavigationStack { Form { Text(verbatim: check); WallpapersSection() } }.task { check = await focusTest() }
        case "plegar": NavigationStack { BackdropsView().defaultScrollAnchor(.bottom) }.overlay(alignment: .bottom) { Text(verbatim: check).padding().background(.yellow) }.task {
            model.library.closedShot.empty = "x"; model.library.openShot.empty = "x"
            var out = ""
            for fold in [FoldState.open, .closed] {
                let intent = ChangeScreenIntent()
                intent.screen = fold
                _ = try? await intent.perform()
                out += "\(fold.rawValue)→\(ScreenSide.current?.rawValue ?? "nada") "
            }
            check = out
        }
        case "dia": page { frame(.widgetDefault, 345, 560) { DayBlockView(date: Date(), library: demoLibrary, style: .widgetDefault, palette: CalendarStyle.widgetDefault.palette, events: events) } }
        // Entrenar movido a mano y encima de Estudiar.
        case "movido": MonthScreen().task {
            routine(); hours(); model.page = .day
            try? await Task.sleep(for: .seconds(2))
            if let e = model.activities(model.selected).first(where: { $0.title == "Entrenar" }) { model.move(e, by: -60) }
        }
        // Pantalla interior del Duo, reducida para que quepa en la exterior.
        case "abierto": opened()
        case "abierto2": opened().onAppear { structured() }
        case "cerrado2": MonthScreen().onAppear { structured(); model.page = .day }
        case "margenes", "margenes2": MonthScreen().onAppear { model.adjusting = true }
        default: MonthScreen()
        }
    }

    private func opened() -> some View {
        ZStack {
            Color.gray
            MonthScreen().frame(width: 951, height: 669).clipped().scaleEffect(0.48).frame(width: 456, height: 321)
        }.ignoresSafeArea()
    }

    private func focusTest() async -> String {
        func shot(_ color: UIColor) -> String {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 900), format: format).image { c in color.setFill(); c.fill(CGRect(x: 0, y: 0, width: 600, height: 900)) }
            return image.pngData().flatMap { SharedStore.saveShot($0)?.name } ?? ""
        }
        func red(_ file: String) -> String {
            guard let image = SharedStore.image(file) else { return "sin imagen" }
            var pixel = [UInt8](repeating: 0, count: 4)
            let c = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            if let cg = image.cgImage { c?.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
            return pixel[0] > 128 ? "rojo" : "azul"
        }
        var library = demoLibrary
        let work = Wallpaper(name: "Trabajo", closed: shot(.blue)), home = Wallpaper(name: "Personal")
        library.closedShot.empty = shot(.red)
        library.closedShot.width = 600
        library.closedShot.height = 900
        library.wallpapers = [work, home]
        library.backdrops = [Backdrop(name: "Zona", closed: Crop(x: 20, y: 20, w: 200, h: 200))]
        library.backdrops = SharedStore.recrop(library)
        model.library = library
        SharedStore.save(library)
        let crop = SharedStore.load().backdrops.first?.closed ?? Crop()
        var out = "normal \(red(crop.file(for: Wallpaper.current)))"
        for w in [work, home] {
            let focus = WallpaperFocus()
            focus.wallpaper = try? await WallpaperQuery().entities(for: [w.id.uuidString]).first
            _ = try? await focus.perform()
            out += " · \(w.name) \(red(crop.file(for: Wallpaper.current)))"
        }
        _ = try? await WallpaperFocus().perform()
        return out + " · fin \(red(crop.file(for: Wallpaper.current)))"
    }

    /// Guarda en una carpeta, borra lo local y comprueba que vuelve igual.
    private func roundTrip() async -> String {
        let fm = FileManager.default
        let place = fm.temporaryDirectory.appendingPathComponent("Prueba", isDirectory: true)
        try? fm.removeItem(at: place)
        try? fm.createDirectory(at: place, withIntermediateDirectories: true)
        let photo = SharedStore.folder.appendingPathComponent("foto-prueba.jpg"), font = SharedStore.folder.appendingPathComponent("Fonts/prueba.txt")
        try? Data("foto".utf8).write(to: photo)
        try? Data("fuente".utf8).write(to: font)
        var sent = demoLibrary
        sent.metrics = [Metric(title: "Prueba")]
        sent.routine.done = ["2026-12-30": [UUID()]]
        let before = BackupFolder.hasCopy(place)
        await BackupFolder.shared.use(place, sent)
        try? fm.removeItem(at: photo)
        try? fm.removeItem(at: font)
        let after = BackupFolder.hasCopy(place), got = await BackupFolder.shared.restore(place)
        let again = BackupFolder.hasCopy(place.appendingPathComponent("DUAL", isDirectory: true))
        let files = (try? Data(contentsOf: photo)) == Data("foto".utf8) && (try? Data(contentsOf: font)) == Data("fuente".utf8)
        try? fm.removeItem(at: photo)
        try? fm.removeItem(at: font)
        return "antes \(before) · después \(after) · subcarpeta \(again) · igual \(got == sent) · archivos \(files)"
    }

    private func routine() { model.library.routine = sample }

    private var demoLibrary: Library { var l = model.library; l.routine = sample; return l }

    private var sample: Routine {
        func make(_ title: String, _ minutes: Int, _ i: Int, _ days: [Int] = Array(1...7), at: Int? = nil) -> Activity {
            Activity(title: title, minutes: minutes, look: EventLook(color: Activity.colors[i]), days: days, fixed: at)
        }
        var r = Routine()
        r.since = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-7 * 86400)
        r.activities = [make("Trabajar", 420, 0), make("Estudiar", 180, 1), make("Entrenar", 90, 4), make("Leer", 45, 3, at: 23 * 60)]
        return r
    }

    /// Las pantallas anteriores pueden haber dejado guardada la vista «Ruta».
    private func hours() {
        guard let i = model.library.styles.firstIndex(where: { $0.id == model.library.appStyleID }) else { return }
        model.library.styles[i].dayViewClosed = .cards
        model.library.styles[i].dayViewOpen = .hours
    }

    private func structured() {
        guard let i = model.library.styles.firstIndex(where: { $0.id == model.library.appStyleID }) else { return }
        model.library.styles[i].palette = Theme.named("Atardecer")
        model.library.styles[i].backgroundKind = .gradient
        model.library.styles[i].railMode = .structured
        model.library.styles[i].dayViewClosed = .structured
        model.library.styles[i].dayViewOpen = .structured
    }

    private var events: [CalEvent] { EventProvider.demoEvents() }

    private func page(@ViewBuilder _ content: () -> some View) -> some View {
        content().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray.gradient).ignoresSafeArea()
    }

    private func custom(_ theme: String, _ bg: BackgroundKind, _ font: FontKind, _ mark: MarkShape) -> CalendarStyle {
        var s = CalendarStyle.widgetDefault
        s.palette = Theme.named(theme); s.useDarkPalette = false
        s.backgroundKind = bg; s.fontKind = font; s.markShape = mark
        return s
    }

    private func frame(_ s: CalendarStyle, _ w: Double, _ h: Double, @ViewBuilder _ content: () -> some View) -> some View {
        content().padding(s.padding).frame(width: w, height: h)
            .background { StyleBackground(style: s, palette: s.palette) }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func three(_ s: CalendarStyle, _ mode: Int) -> some View {
        frame(s, 345, 560) {
            ThreeMonthsView(date: Date(), style: s, palette: s.palette, events: events, emphasize: mode == 1, display: mode == 2 ? .underline : .titles)
        }
    }

    private var widgets: some View {
        let s = custom("Claro", .solid, .standard, .square), d = custom("Medianoche", .solid, .rounded, .circle), c = custom("Bosque", .solid, .serif, .cell)
        let today = Calendar.current.startOfDay(for: Date())
        return VStack(spacing: 14) {
            HStack(spacing: 14) {
                frame(d, 160, 160) { AgendaView(date: today, library: model.library, style: d, palette: d.palette, events: events, compact: true) }
                frame(s, 160, 160) { MonthBlock(month: today, style: s, palette: s.palette, events: events, today: today, display: .underline) }
            }
            frame(c, 334, 160) {
                HStack(spacing: 14) {
                    AgendaView(date: today, library: model.library, style: c, palette: c.palette, events: events)
                    MonthBlock(month: today, style: c, palette: c.palette, events: events, today: today, display: .underline)
                }
            }
            frame(s, 334, 340) { MonthBlock(month: today, style: s, palette: s.palette, events: events, today: today, display: .titles) }
        }
    }
}
#endif
