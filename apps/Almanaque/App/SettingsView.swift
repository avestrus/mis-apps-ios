import EventKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Apariencia") {
                    Picker("Estilo de la app", selection: $model.library.appStyleID) { ForEach(model.library.styles) { Text($0.name).tag($0.id) } }
                    Picker("Estilo de los widgets", selection: $model.library.widgetStyleID) { ForEach(model.library.styles) { Text($0.name).tag($0.id) } }
                }
                Section {
                    ForEach(model.library.styles) { s in
                        NavigationLink { StyleEditor(id: s.id) } label: {
                            HStack(spacing: 12) {
                                StyleBackground(style: s, palette: s.palette).frame(width: 34, height: 34)
                                    .overlay { Text("31").font(s.font(15, s.numberWeight)).foregroundStyle(s.palette.text.color) }
                                    .clipShape(RoundedRectangle(cornerRadius: 8)).overlay { RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.3)) }
                                Text(s.name)
                            }
                        }
                        .deleteDisabled(s.id == model.library.appStyleID || s.id == model.library.widgetStyleID)
                        .swipeActions(edge: .leading) { Button("Duplicar") { duplicate(s) } }
                    }
                    .onDelete { model.library.styles.remove(atOffsets: $0); SharedStore.removeUnusedImages(model.library) }
                    Button("Nuevo estilo", systemImage: "plus") {
                        var s = CalendarStyle.appDefault; s.id = UUID(); s.name = String(format: L("Estilo %lld"), model.library.styles.count + 1)
                        model.library.styles.append(s)
                    }
                    Button("Ajustar márgenes en pantalla", systemImage: "slider.horizontal.below.rectangle") {
                        model.adjusting = true
                        dismiss()
                    }
                    NavigationLink("Fondo transparente") { BackdropsView() }
                } header: { Text("Mis estilos") } footer: {
                    Text("Toca un estilo para cambiar sus colores, fondo, fuentes y tamaños. En cada widget puedes elegir uno distinto: mantenlo pulsado y toca «Editar widget».")
                }
                Section("Calendarios") {
                    NavigationLink("Calendarios visibles y festivos") { CalendarsView() }
                    CalendarPicker(title: "Calendario para eventos nuevos", selection: $model.library.defaultCalendar)
                    Toggle("Formato de 24 horas", isOn: $model.library.use24h)
                }
                Section {
                    Toggle("Mostrar en el calendario", isOn: $model.library.showReminders)
                    if model.library.showReminders { Toggle("Mostrar los completados", isOn: $model.library.showCompleted) }
                    NavigationLink("Listas visibles") { CalendarsView(type: .reminder) }
                    CalendarPicker(title: "Lista para recordatorios nuevos", selection: $model.library.defaultList, type: .reminder)
                } header: { Text("Recordatorios") } footer: { Text("Son los mismos de la app Recordatorios: lo que cambies aquí cambia también allí.") }
                Section {
                    Picker("Empieza", selection: $model.library.timelineStart) { ForEach(0..<24, id: \.self) { Text(hour($0)).tag($0) } }
                    Picker("Termina", selection: $model.library.timelineEnd) {
                        ForEach((model.library.timelineStart + 1)...30, id: \.self) { Text(hour($0)).tag($0) }
                    }
                } header: { Text("Línea temporal del día") } footer: { Text("Aparece a la derecha con el iPhone abierto. Toca un hueco para crear un evento a esa hora.") }
                BackupFolderSection()
                BackupSection()
                Section {
                    LabeledContent("Conexión con los widgets", value: SharedStore.isShared ? L("Correcta") : L("No disponible"))
                    LabeledContent("Acceso a calendarios", value: model.authorized ? L("Permitido") : L("Denegado"))
                    LabeledContent("Acceso a recordatorios", value: model.remindersAuthorized ? L("Permitido") : L("Denegado"))
                } header: { Text("Estado") } footer: {
                    if !SharedStore.isShared { Text("Los widgets no recibirán tus estilos. Vuelve a instalar la app conservando sus extensiones.") }
                }
            }
            .navigationTitle("Ajustes")
            .toolbar { Button("Listo") { dismiss() } }
        }
        .onChange(of: model.library.hiddenCalendars) { model.reload() }
        .onChange(of: [model.library.showReminders, model.library.showCompleted]) { model.reload() }
        .onChange(of: model.library.timelineStart) { _, start in model.library.timelineEnd = max(model.library.timelineEnd, start + 1) }
    }

    private func hour(_ h: Int) -> String { String(format: "%02d:00", h % 24) + (h > 24 ? " (\(L("día siguiente")))" : "") }

    private func duplicate(_ s: CalendarStyle) {
        var copy = s
        copy.id = UUID()
        copy.name = s.name + " " + L("copia")
        model.library.styles.append(copy)
    }
}

struct CalendarsView: View {
    var type = EKEntityType.event
    @Environment(AppModel.self) private var model

    var body: some View {
        let bySource = Dictionary(grouping: EventProvider.store.calendars(for: type), by: { $0.source?.title ?? L("Otros") })
        List {
            ForEach(bySource.keys.sorted(), id: \.self) { source in
                Section(source) {
                    ForEach(bySource[source]!, id: \.calendarIdentifier) { c in
                        let id = c.calendarIdentifier
                        let visible = !model.library.hiddenCalendars.contains(id)
                        let holiday = EventProvider.isHolidayCalendar(c, model.library)
                        HStack {
                            Button { toggle(id, \.hiddenCalendars) } label: {
                                Label { Text(c.title).foregroundStyle(Color.primary) } icon: {
                                    Image(systemName: visible ? "checkmark.circle.fill" : "circle").foregroundStyle(Color(cgColor: c.cgColor))
                                }
                            }
                            Spacer()
                            if type == .event { Button {
                                if model.library.holidayCalendars.isEmpty {
                                    model.library.holidayCalendars = EventProvider.store.calendars(for: .event).filter { EventProvider.isHolidayCalendar($0, model.library) }.map(\.calendarIdentifier)
                                }
                                toggle(id, \.holidayCalendars)
                                model.reload()
                            } label: { Image(systemName: holiday ? "star.fill" : "star").foregroundStyle(holiday ? .red : .secondary) }
                                .accessibilityLabel("Marcar como festivos") }
                        }.buttonStyle(.borderless)
                    }
                }
            }
            if type == .event { Section {} footer: { Text("La estrella marca los calendarios de festivos: sus días se resaltan. Las cuentas de iCloud, Google u Outlook se añaden en Ajustes del iPhone → Apps → Calendario.") } }
        }
        .navigationTitle(type == .event ? "Calendarios" : "Listas")
    }

    private func toggle(_ id: String, _ key: WritableKeyPath<Library, [String]>) {
        if let i = model.library[keyPath: key].firstIndex(of: id) { model.library[keyPath: key].remove(at: i) } else { model.library[keyPath: key].append(id) }
    }
}

// MARK: - Editor de estilo

struct StyleEditor: View {
    let id: UUID
    @Environment(AppModel.self) private var model

    var body: some View {
        if let i = model.library.styles.firstIndex(where: { $0.id == id }) {
            @Bindable var model = model
            StyleForm(style: Binding(
                get: { model.library.styles.first { $0.id == id } ?? .appDefault },
                set: { new in if let i = model.library.styles.firstIndex(where: { $0.id == id }) { model.library.styles[i] = new } }))
                .navigationTitle(model.library.styles[i].name)
        }
    }
}

struct StyleForm: View {
    @Binding var style: CalendarStyle
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var editDark = false
    @State private var preview = 0
    @State private var photo: PhotosPickerItem?
    @State private var copied = false

    private var palette: Binding<Palette> { editDark && style.useDarkPalette ? $style.darkPalette : $style.palette }

    var body: some View {
        VStack(spacing: 0) {
            previewArea
            Form {
                Section { TextField("Nombre", text: $style.name) } header: { Text("Nombre") }
                themes
                background
                fonts
                sizes
                titleSection
                days
                eventsSection
                daySection
                railSection
                layout("Márgenes con el iPhone cerrado", $style.closed, open: false)
                layout("Márgenes con el iPhone abierto", $style.open, open: true)
                Section {
                    Button(copied ? "Copiado" : "Copiar todos los valores", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        let encoder = JSONEncoder()
                        encoder.outputFormatting = [.sortedKeys]
                        UIPasteboard.general.string = (try? encoder.encode(style)).flatMap { String(data: $0, encoding: .utf8) }
                        copied = true
                    }
                } footer: { Text("Copia este estilo como texto para fijarlo más adelante como predeterminado.") }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { editDark = scheme == .dark && style.useDarkPalette }
        .onChange(of: photo) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self), let name = SharedStore.saveImage(data) { style.imageFile = name }
            }
        }
    }

    // MARK: Vista previa

    private var previewArea: some View {
        VStack(spacing: 8) {
            let p = palette.wrappedValue
            Group {
                if preview == 0 {
                    MonthBlock(month: Date(), style: style, palette: p, events: model.events, today: Calendar.current.startOfDay(for: Date()), display: style.eventDisplay)
                        .padding(style.padding).frame(width: 300, height: 240)
                } else {
                    ThreeMonthsView(date: Date(), style: style, palette: p, events: model.events, display: style.eventDisplay)
                        .padding(style.padding).frame(width: 338, height: 520)
                        .scaleEffect(0.5).frame(width: 169, height: 260)
                }
            }
            .background { StyleBackground(style: style, palette: p) }
            .clipShape(RoundedRectangle(cornerRadius: preview == 0 ? 22 : 12, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            Picker("Vista previa", selection: $preview) { Text("Mes").tag(0); Text("Tres meses").tag(1) }.pickerStyle(.segmented).frame(width: 240)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGroupedBackground))
    }

    // MARK: Secciones

    private var themes: some View {
        Section {
            Toggle("Colores distintos en modo oscuro", isOn: $style.useDarkPalette)
            if style.useDarkPalette {
                Picker("Editar", selection: $editDark) { Text("Modo claro").tag(false); Text("Modo oscuro").tag(true) }.pickerStyle(.segmented)
            }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(Theme.all) { t in
                        Button { palette.wrappedValue = t.palette } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [t.palette.background.color, t.palette.background2.color], startPoint: .top, endPoint: .bottom))
                                    .frame(width: 54, height: 54)
                                    .overlay {
                                        Text("14").font(.system(size: 15, weight: .bold)).foregroundStyle(t.palette.selectionText.color)
                                            .frame(width: 28, height: 28).background(t.palette.selection.color, in: RoundedRectangle(cornerRadius: 6))
                                    }
                                    .overlay { RoundedRectangle(cornerRadius: 10).stroke(palette.wrappedValue == t.palette ? Color.accentColor : .secondary.opacity(0.3), lineWidth: palette.wrappedValue == t.palette ? 3 : 1) }
                                Text(L(t.name)).font(.caption2).foregroundStyle(Color.primary)
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.vertical, 4)
            }.scrollIndicators(.hidden)
            DisclosureGroup("Ajustar cada color") {
                color("Fondo", \.background)
                color("Segundo color del degradado", \.background2)
                color("Texto", \.text)
                color("Texto secundario", \.secondary)
                color("Tarjetas", \.card)
                color("Día marcado", \.selection)
                color("Número del día marcado", \.selectionText)
                color("Hoy (si hay otro día marcado)", \.today)
                color("Sábados", \.saturday)
                color("Domingos", \.sunday)
                color("Festivos", \.holiday)
            }
        } header: { Text("Colores") }
    }

    private func color(_ label: String, _ key: WritableKeyPath<Palette, RGBA>) -> some View {
        ColorPicker(L(label), selection: Binding(get: { palette.wrappedValue[keyPath: key].color }, set: { palette.wrappedValue[keyPath: key] = RGBA($0) }))
    }

    private var background: some View {
        Section("Fondo") {
            choice("Tipo", $style.backgroundKind).pickerStyle(.segmented)
            if style.backgroundKind == .gradient { slider("Ángulo", $style.gradientAngle, 0...360, "%.0f°") }
            if style.backgroundKind == .image {
                PhotosPicker(style.imageFile.isEmpty ? "Elegir foto" : "Cambiar foto", selection: $photo, matching: .images)
                slider("Velo del color de fondo", $style.imageDim, 0...1, "%.2f")
                slider("Desenfoque", $style.imageBlur, 0...30, "%.0f")
            }
        }
    }

    private var fonts: some View {
        Section("Fuente") {
            NavigationLink { FontPicker(style: $style) } label: {
                LabeledContent("Tipo de letra") {
                    Text(style.fontFamily.isEmpty ? style.fontKind.label : style.fontFamily).font(style.font(16, 3))
                }
            }
            weight("Grosor del mes", $style.titleWeight)
            weight("Grosor de los días", $style.numberWeight)
            weight("Grosor de los eventos", $style.eventWeight)
        }
    }

    private var sizes: some View {
        Section("Tamaño de letra") {
            slider("Mes", $style.titleScale, 0.5...2, "%.2f×")
            slider("Días de la semana", $style.weekdayScale, 0.5...2, "%.2f×")
            slider("Números", $style.numberScale, 0.5...2, "%.2f×")
            slider("Eventos", $style.eventScale, 0.6...2, "%.2f×")
        }
    }

    private var titleSection: some View {
        Section("Título del mes") {
            choice("Formato", $style.titleFormat)
            choice("Posición", $style.titleAlignment)
            Toggle("En mayúsculas", isOn: $style.titleUppercase)
            Toggle("Año en segundo tono", isOn: $style.titleYear)
        }
    }

    private var days: some View {
        Section("Días") {
            choice("Marca del día", $style.markShape)
            slider("Esquinas redondeadas", $style.cornerRadius, 0...20, "%.0f")
            Picker("La semana empieza en", selection: $style.firstWeekday) {
                Text("Según el iPhone").tag(0); Text("Lunes").tag(2); Text("Sábado").tag(7); Text("Domingo").tag(1)
            }
            Picker("Letras del día de la semana", selection: $style.weekdayLetters) { Text("L").tag(1); Text("LU").tag(2); Text("LUN").tag(3) }
            Toggle("Resaltar sábados", isOn: $style.highlightSaturday)
            Toggle("Resaltar domingos", isOn: $style.highlightSunday)
            Toggle("Resaltar festivos", isOn: $style.highlightHolidays)
            Toggle("Días de otros meses", isOn: $style.adjacentDays)
            if style.adjacentDays { Toggle("Atenuar días de otros meses", isOn: $style.dimAdjacent) }
            Toggle("Número de semana", isOn: $style.weekNumbers)
            Toggle("Líneas de cuadrícula", isOn: $style.gridLines)
            Toggle("Atenuar días pasados", isOn: $style.dimPast)
        }
    }

    private var eventsSection: some View {
        Section("Eventos y widgets") {
            choice("Mostrar eventos como", $style.eventDisplay)
            Toggle("Rellenar los de todo el día", isOn: $style.eventFill)
            Toggle("Atenuar el mes pasado y el siguiente", isOn: $style.dimSideMonths)
            slider("Margen del widget", $style.padding, 4...30, "%.0f")
        }
    }

    private var daySection: some View {
        Section("Vista del día") {
            choice("iPhone cerrado", $style.dayViewClosed)
            choice("iPhone abierto", $style.dayViewOpen)
        }
    }

    private var railSection: some View {
        Section {
            choice("Aspecto", $style.railMode)
            if style.railMode != .hidden {
                Toggle("Día completo (00 – 24)", isOn: $style.railFullDay)
                Toggle("Mostrar las horas", isOn: $style.railHours)
                slider("Tamaño de los símbolos", $style.railIconSize, 18...40, "%.0f")
                slider("Tamaño de las horas", $style.railTextScale, 0.7...1.6, "%.2f×")
                slider("Grosor de la línea", $style.railLineWidth, 0.5...5, "%.1f")
                Toggle("Color automático", isOn: $style.railAutoColor)
                if !style.railAutoColor {
                    ColorPicker("Color de la línea y las horas", selection: Binding(get: { style.railColor.color }, set: { style.railColor = RGBA($0) }))
                }
            }
        } header: { Text("Resumen lateral") } footer: {
            Text("La franja bajo la hora y la batería. Si «Día completo» está apagado, usa las horas de la línea temporal.")
        }
    }

    private func layout(_ title: String, _ screen: Binding<ScreenLayout>, open: Bool) -> some View {
        Section(L(title)) {
            ForEach(LayoutControl.all.filter { open || !$0.openOnly }) { c in
                slider(c.label, screen[dynamicMember: c.key], c.range, c.format)
            }
            Button("Restablecer") { screen.wrappedValue = open ? .openDefault : .closedDefault }
        }
    }

    // MARK: Controles

    private func choice<T: Option>(_ label: String, _ value: Binding<T>) -> some View where T.AllCases: RandomAccessCollection {
        Picker(L(label), selection: value) { ForEach(T.allCases) { Text($0.label).tag($0) } }
    }

    private func weight(_ label: String, _ value: Binding<Int>) -> some View {
        Picker(L(label), selection: value) { ForEach(0..<CalendarStyle.weightNames.count, id: \.self) { Text(L(CalendarStyle.weightNames[$0])).tag($0) } }
    }

    private func slider(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ format: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent(L(label), value: String(format: format, value.wrappedValue))
            Slider(value: value, in: range).accessibilityLabel(L(label))
        }
    }
}

struct FontPicker: View {
    @Binding var style: CalendarStyle
    @State private var search = ""
    @State private var importing = false
    @State private var failed = false
    @State private var families = UIFont.familyNames.sorted()

    var body: some View {
        List {
            Section("Del sistema") {
                ForEach(FontKind.allCases) { kind in
                    row(kind.label, .system(size: 18, design: kind.design), style.fontFamily.isEmpty && style.fontKind == kind) { style.fontFamily = ""; style.fontKind = kind }
                }
            }
            Section {
                Button("Importar una fuente (.ttf u .otf)", systemImage: "square.and.arrow.down") { importing = true }
            }
            Section("Todas") {
                ForEach(families.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }, id: \.self) { f in
                    row(f, .custom(f, fixedSize: 18), style.fontFamily == f) { style.fontFamily = f }
                }
            }
        }
        .searchable(text: $search, prompt: "Buscar fuente")
        .navigationTitle("Tipo de letra")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.font]) { result in
            guard case .success(let url) = result else { return }
            if let family = SharedStore.importFont(url) {
                families = Set(UIFont.familyNames + [family]).sorted()
                style.fontFamily = family
            } else { failed = true }
        }
        .alert("No se ha podido importar la fuente", isPresented: $failed) {}
    }

    private func row(_ name: String, _ font: Font, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(name).font(font).foregroundStyle(Color.primary); Spacer(); if on { Image(systemName: "checkmark") } }
        }
    }
}
