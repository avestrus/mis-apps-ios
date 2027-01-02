import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Busca los widgets comparando la página vacía con la misma página llena.
enum WidgetFinder {
    private struct Pixels {
        let data: [UInt8]
        let w: Int
        let h: Int

        init?(_ image: CGImage) {
            let w = image.width, h = image.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            let ok = bytes.withUnsafeMutableBytes { p -> Bool in
                guard let ctx = CGContext(data: p.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            (self.data, self.w, self.h) = (bytes, w, h)
        }
    }

    static func find(empty: CGImage, filled: CGImage) -> [Crop] {
        guard empty.width == filled.width, empty.height == filled.height, let a = Pixels(empty), let b = Pixels(filled) else { return [] }
        func differs(_ x: Int, _ y: Int) -> Bool {
            let i = (y * a.w + x) * 4
            var sum = 0
            for c in 0..<3 { sum += abs(Int(a.data[i + c]) - Int(b.data[i + c])) }
            return sum > 30
        }
        // Celdas de 4 píxeles: menos que la separación entre un widget y su nombre.
        let cell = 4, cw = a.w / cell, ch = a.h / cell
        var mask = [Bool](repeating: false, count: cw * ch)
        for y in 0..<ch { for x in 0..<cw { mask[y * cw + x] = differs(x * cell + 1, y * cell + 1) || differs(x * cell + 3, y * cell + 3) } }
        let smallest = Int(0.18 * Double(min(a.w, a.h)))
        var out: [Crop] = []
        for start in mask.indices where mask[start] {
            var stack = [start], x0 = cw, x1 = 0, y0 = ch, y1 = 0
            mask[start] = false
            while let i = stack.popLast() {
                let x = i % cw, y = i / cw
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                for (nx, ny) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where nx >= 0 && ny >= 0 && nx < cw && ny < ch && mask[ny * cw + nx] {
                    mask[ny * cw + nx] = false
                    stack.append(ny * cw + nx)
                }
            }
            guard (x1 - x0) * cell >= smallest, (y1 - y0) * cell >= smallest else { continue }
            // Ajuste al píxel: la primera línea en la que cambia una buena parte del lado.
            var left = max(0, x0 * cell - cell), right = min(a.w - 1, (x1 + 2) * cell), top = max(0, y0 * cell - cell), bottom = min(a.h - 1, (y1 + 2) * cell)
            let ys = Array(stride(from: top, to: bottom, by: 3)), xs = Array(stride(from: left, to: right, by: 3))
            func column(_ x: Int) -> Bool { ys.filter { differs(x, $0) }.count * 4 > ys.count }
            func line(_ y: Int) -> Bool { xs.filter { differs($0, y) }.count * 4 > xs.count }
            while left < right && !column(left) { left += 1 }
            while right > left && !column(right) { right -= 1 }
            while top < bottom && !line(top) { top += 1 }
            while bottom > top && !line(bottom) { bottom -= 1 }
            guard right - left >= smallest, bottom - top >= smallest else { continue }
            out.append(Crop(x: Double(left), y: Double(top), w: Double(right - left + 1), h: Double(bottom - top + 1)))
        }
        return out.sorted { abs($0.y - $1.y) > 20 ? $0.y < $1.y : $0.x < $1.x }
    }
}

extension SharedStore {
    /// Guarda una captura tal cual: el recorte necesita todos sus píxeles.
    static func saveShot(_ data: Data) -> (name: String, size: CGSize)? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let name = "fondo-\(UUID().uuidString)"
        guard (try? data.write(to: folder.appendingPathComponent(name))) != nil else { return nil }
        return (name, CGSize(width: image.width, height: image.height))
    }

    static func shot(_ name: String) -> UIImage? { name.isEmpty ? nil : UIImage(contentsOfFile: folder.appendingPathComponent(name).path) }

    /// Rehace los recortes que cargan los widgets y borra los que ya no se usan.
    static func recrop(_ library: Library) -> [Backdrop] {
        var out = library.backdrops
        func cut(_ image: CGImage, _ crop: Crop) -> String? {
            let name = "zona-\(UUID().uuidString).jpg"
            guard let part = image.cropping(to: crop.rect.integral), let jpeg = UIImage(cgImage: part).jpegData(compressionQuality: 0.92),
                  (try? jpeg.write(to: folder.appendingPathComponent(name))) != nil else { return nil }
            return name
        }
        for side in ScreenSide.allCases {
            if let image = shot(library[keyPath: side.shot].empty)?.cgImage {
                for i in out.indices {
                    guard var crop = out[i][keyPath: side.crop], let name = cut(image, crop) else { continue }
                    crop.file = name
                    out[i][keyPath: side.crop] = crop
                }
            }
            for i in out.indices { out[i][keyPath: side.crop]?.files = nil }
            // Las capturas ocupan mucho: se abren de una en una.
            for w in library.wallpapers {
                autoreleasepool {
                    guard let image = shot(w[keyPath: side.image])?.cgImage else { return }
                    for i in out.indices {
                        guard var crop = out[i][keyPath: side.crop], let name = cut(image, crop) else { continue }
                        crop.files = (crop.files ?? [:]).merging([w.id.uuidString: name]) { $1 }
                        out[i][keyPath: side.crop] = crop
                    }
                }
            }
        }
        var used: Set<String> = [library.closedShot.empty, library.closedShot.filled, library.openShot.empty, library.openShot.filled]
        for w in library.wallpapers { used.formUnion([w.closed, w.open]) }
        for b in out { for c in [b.closed, b.open] { if let c { used.insert(c.file); used.formUnion((c.files ?? [:]).values) } } }
        for file in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        where (file.hasPrefix("zona-") || file.hasPrefix("fondo-")) && !used.contains(file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        return out
    }
}

struct BackdropsView: View {
    @Environment(AppModel.self) private var model
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        @Bindable var model = model
        Form {
            Section {} footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("iOS no permite widgets transparentes. DUAL imita el efecto con el trozo de fondo que queda detrás.")
                    Text("1. En la pantalla de inicio, ve a una página vacía y haz una captura.")
                    Text("2. Pon en esa página los widgets de DUAL, todavía sin fondo transparente, y haz otra captura.")
                    Text("3. Elige aquí las dos. En el iPhone Duo, repítelo cerrado y abierto.")
                    Text("4. Añade una zona por widget y elígela en «Editar widget», en «Fondo transparente».")
                }
            }
            ForEach(ScreenSide.allCases) { side in
                Section {
                    ShotPicker(title: "Página vacía", done: !model.library[keyPath: side.shot].empty.isEmpty) { load($0, side, filled: false) }
                    ShotPicker(title: "Página con widgets", done: !model.library[keyPath: side.shot].filled.isEmpty) { load($0, side, filled: true) }
                } header: { Text(side.label) } footer: {
                    let shot = model.library[keyPath: side.shot]
                    if !shot.empty.isEmpty && !shot.filled.isEmpty { Text("Widgets encontrados: \(shot.found.count)") }
                }
            }
            Section {
                ForEach($model.library.backdrops) { $b in
                    NavigationLink { BackdropEditor(backdrop: $b) } label: { Text(b.name) }
                }
                .onDelete { model.library.backdrops.remove(atOffsets: $0); refresh() }
                Menu("Añadir zona", systemImage: "plus") {
                    ForEach(families, id: \.self) { family in Button(L(family)) { add(family) } }
                    Button("A medida") { add(nil) }
                }
                    .disabled(model.library.closedShot.empty.isEmpty && model.library.openShot.empty.isEmpty)
            } header: { Text("Zonas") } footer: {
                Text("Una zona por widget, del mismo tamaño. Si falta un tamaño, pon antes un widget así en la pantalla de inicio.")
            }
            if !model.library.openShot.empty.isEmpty || !model.library.closedShot.empty.isEmpty { WallpapersSection() }
            if !model.library.openShot.empty.isEmpty && !model.library.closedShot.empty.isEmpty {
                Section {
                    Text("1. En Atajos, crea una automatización con el activador de abrir o cerrar el iPhone. Elige solo «abierto» y que se ejecute inmediatamente.")
                    Text("2. Añade la acción «Cambiar fondo transparente» de DUAL y elige «iPhone abierto».")
                    Text("3. Crea otra igual para «cerrado», con «iPhone cerrado».")
                    Text("4. En cada widget, deja «Pantalla» en «Automática».")
                    LabeledContent("Último aviso de Atajos", value: (UserDefaults.standard.object(forKey: ScreenSide.shortcutKey) as? Date)?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                } header: { Text("Cambio automático") } footer: {
                    Text("iOS no avisa a los widgets cuando abres o cierras el iPhone. Con estas dos automatizaciones, DUAL cambia el fondo sin que tengas que entrar.")
                }
            }
            let sizes = SizeLog.read()
            if !sizes.isEmpty {
                Section {
                    ForEach(sizes.keys.sorted(), id: \.self) { LabeledContent(WidgetSize.name($0).map { L($0) } ?? $0, value: sizes[$0]!.joined(separator: "  ·  ")) }
                } header: { Text("Tamaños de tus widgets") } footer: {
                    Text("Si un widget mide lo mismo con el iPhone abierto y cerrado, DUAL usa el fondo de la última pantalla que le hayan indicado la app o Atajos.")
                }
            }
        }
        .overlay { if busy { ProgressView().controlSize(.large) } }
        .disabled(busy)
        .navigationTitle("Fondo transparente")
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {}
    }

    private func load(_ data: Data?, _ side: ScreenSide, filled: Bool) {
        guard let data, let saved = SharedStore.saveShot(data) else { problem = L("No se ha podido leer la captura."); return }
        var shot = model.library[keyPath: side.shot]
        let other = filled ? shot.empty : shot.filled
        if !other.isEmpty && (shot.width != saved.size.width || shot.height != saved.size.height) {
            problem = L("Las dos capturas de una pantalla deben tener el mismo tamaño.")
            return
        }
        if filled { shot.filled = saved.name } else { shot.empty = saved.name }
        shot.width = saved.size.width
        shot.height = saved.size.height
        busy = true
        let current = shot
        Task {
            var updated = current
            updated.found = await Task.detached { () -> [Crop] in
                guard let a = SharedStore.shot(current.empty)?.cgImage, let b = SharedStore.shot(current.filled)?.cgImage else { return [] }
                return WidgetFinder.find(empty: a, filled: b)
            }.value
            model.library[keyPath: side.shot] = updated
            model.library.backdrops = SharedStore.recrop(model.library)
            busy = false
        }
    }

    private func refresh() { model.library.backdrops = SharedStore.recrop(model.library) }

    private var families: [String] {
        var out: [String] = []
        for s in SizeLog.known where !out.contains(s.family) { out.append(s.family) }
        return out
    }

    private func add(_ family: String?) {
        let n = model.library.backdrops.count + 1
        var b = Backdrop(name: family.map { "\(L($0)) \(n)" } ?? String(format: L("Zona %lld"), n))
        for side in ScreenSide.allCases {
            let shot = model.library[keyPath: side.shot]
            guard !shot.empty.isEmpty else { continue }
            let used = model.library.backdrops.compactMap { $0[keyPath: side.crop] }
            let free = shot.found.filter { f in !used.contains { shot.near($0.x, f.x) && shot.near($0.y, f.y) } }
            let sizes = SizeLog.known.filter { $0.family == family }.map { shot.pixels($0, side) }
            let match = free.first { f in
                if family == nil { return true }
                return sizes.contains { (p: CGSize) -> Bool in shot.near(Double(p.width), f.w) && shot.near(Double(p.height), f.h) }
            }
            if let match {
                b[keyPath: side.crop] = match
            } else {
                // No está en la captura: se deja en el centro, con su medida, para arrastrarlo.
                let wide = min(shot.width, shot.height) * 0.4
                let size = sizes.first ?? CGSize(width: wide, height: wide)
                let w = Double(size.width), h = Double(size.height)
                b[keyPath: side.crop] = Crop(x: max(0, (shot.width - w) / 2).rounded(), y: max(0, (shot.height - h) / 2).rounded(), w: w, h: h)
            }
        }
        model.library.backdrops.append(b)
        refresh()
    }
}

extension HomeShot {
    /// Medida de un widget en los píxeles de esta captura.
    @MainActor func pixels(_ s: WidgetSize, _ side: ScreenSide) -> CGSize {
        // En el Duo la escala se deduce del ancho de cada pantalla; en los demás, es la del iPhone.
        let guess = width / (side == .closed ? 466 : 951)
        // La pantalla interior se dibuja algo reducida: su escala real no es un número entero.
        if side == .open, abs(width / height - 951.0 / 669) < 0.02 { return CGSize(width: (s.w * guess).rounded(), height: (s.h * guess).rounded()) }
        let scale = guess > 1.5 && abs(guess - guess.rounded()) < 0.03 ? guess : Double(UIScreen.main.scale)
        return CGSize(width: (s.w * scale).rounded(), height: (s.h * scale).rounded())
    }

    /// Diferencias de unos pocos píxeles son del redondeo.
    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 9 }
}

/// Fondos que se activan con un modo de concentración o desde Atajos.
struct WallpapersSection: View {
    @Environment(AppModel.self) private var model
    @State private var active = Wallpaper.current

    var body: some View {
        @Bindable var model = model
        Section {
            ForEach($model.library.wallpapers) { $w in
                NavigationLink { WallpaperEditor(wallpaper: $w) } label: { Text(w.name) }
            }
            .onDelete { model.library.wallpapers.remove(atOffsets: $0); model.library.backdrops = SharedStore.recrop(model.library) }
            Button("Añadir fondo", systemImage: "plus") {
                model.library.wallpapers.append(Wallpaper(name: String(format: L("Fondo %lld"), model.library.wallpapers.count + 1)))
            }
            if !model.library.wallpapers.isEmpty {
                Picker("En uso ahora", selection: Binding(get: { model.library.wallpapers.contains { $0.id.uuidString == active } ? active : Wallpaper.normal },
                                                          set: { active = $0; model.flush(); Wallpaper.use($0) })) {
                    Text("Normal").tag(Wallpaper.normal)
                    ForEach(model.library.wallpapers) { Text($0.name).tag($0.id.uuidString) }
                }
            }
        } header: { Text("Fondos por modo de concentración") } footer: {
            Text("Añade un fondo por cada fondo de pantalla; las zonas son las mismas. Después, en Ajustes › Concentración, elige el modo, toca «Añadir filtro», DUAL, y elige el fondo. Al terminar el modo se vuelve al normal. En Atajos tienes la acción «Usar otro fondo en los widgets».")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in active = Wallpaper.current }
    }
}

private struct WallpaperEditor: View {
    @Environment(AppModel.self) private var model
    @Binding var wallpaper: Wallpaper
    @State private var wrongSize = false

    var body: some View {
        Form {
            TextField("Nombre", text: $wallpaper.name)
            Section {
                ForEach(ScreenSide.allCases) { side in
                    if !model.library[keyPath: side.shot].empty.isEmpty {
                        ShotPicker(title: side == .closed ? "iPhone cerrado" : "iPhone abierto", done: !wallpaper[keyPath: side.image].isEmpty) { load($0, side) }
                    }
                }
            } header: { Text("Página vacía") } footer: {
                Text("Con este fondo de pantalla puesto, haz una captura de una página vacía en cada pantalla. Si falta una, ahí se usa el fondo normal.")
            }
        }
        .navigationTitle(wallpaper.name).navigationBarTitleDisplayMode(.inline)
        .alert("La captura debe medir lo mismo que la del fondo normal de esa pantalla.", isPresented: $wrongSize) {}
    }

    private func load(_ data: Data?, _ side: ScreenSide) {
        let base = model.library[keyPath: side.shot]
        guard let data, let saved = SharedStore.saveShot(data), saved.size.width == base.width, saved.size.height == base.height else { wrongSize = true; return }
        wallpaper[keyPath: side.image] = saved.name
        model.library.backdrops = SharedStore.recrop(model.library)
    }
}

private struct ShotPicker: View {
    let title: LocalizedStringKey
    let done: Bool
    let load: (Data?) -> Void
    @State private var item: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $item, matching: .screenshots) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "photo.badge.plus").foregroundStyle(done ? Color.green : Color.secondary)
            }
        }
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task { load(try? await new.loadTransferable(type: Data.self)); item = nil }
        }
    }
}

private struct BackdropEditor: View {
    @Binding var backdrop: Backdrop
    @Environment(AppModel.self) private var model
    @State private var side = ScreenSide.closed
    @State private var image: UIImage?
    @State private var grabbed: Crop?

    var body: some View {
        let shot = model.library[keyPath: side.shot]
        Form {
            TextField("Nombre", text: $backdrop.name)
            Section {
                Picker("Pantalla", selection: $side) { ForEach(ScreenSide.allCases) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                if !shot.empty.isEmpty {
                    Picker("Tamaño del widget", selection: size(shot)) {
                        ForEach(SizeLog.known) { Text($0.label).tag($0.id) }
                        Text("A medida").tag("")
                    }
                }
                if shot.empty.isEmpty {
                    Text("Faltan las capturas de esta pantalla.").foregroundStyle(.secondary)
                } else {
                    canvas(shot)
                }
            } footer: {
                if !shot.empty.isEmpty { Text("Toca el recuadro de tu widget. Si no aparece, arrastra el azul y afina con los controles.") }
            }
            if !shot.empty.isEmpty {
                Section("Ajuste fino, en píxeles") {
                    stepper("Horizontal", \.x, 0...shot.width)
                    stepper("Vertical", \.y, 0...shot.height)
                    if size(shot).wrappedValue.isEmpty {
                        stepper("Ancho", \.w, 60...shot.width)
                        stepper("Alto", \.h, 60...shot.height)
                    }
                }
            }
        }
        .navigationTitle(backdrop.name).navigationBarTitleDisplayMode(.inline)
        .task(id: side) { image = SharedStore.shot(shot.filled) ?? SharedStore.shot(shot.empty) }
        .onDisappear { model.library.backdrops = SharedStore.recrop(model.library) }
    }

    private var crop: Crop { backdrop[keyPath: side.crop] ?? Crop(x: 0, y: 0, w: 400, h: 400) }

    /// El tamaño fija el ancho y el alto; la posición no cambia, salvo para que quepa.
    private func size(_ shot: HomeShot) -> Binding<String> {
        Binding(get: {
            SizeLog.known.first { s in
                let p = shot.pixels(s, side)
                return shot.near(Double(p.width), crop.w) && shot.near(Double(p.height), crop.h)
            }?.id ?? ""
        }, set: { id in
            var c = crop
            if let s = SizeLog.known.first(where: { $0.id == id }) {
                let p = shot.pixels(s, side)
                c.w = Double(p.width)
                c.h = Double(p.height)
            } else {
                // A medida: un poco distinto, para que se puedan tocar el ancho y el alto.
                c.w = max(60, c.w - 12)
            }
            c.x = min(c.x, max(0, shot.width - c.w))
            c.y = min(c.y, max(0, shot.height - c.h))
            backdrop[keyPath: side.crop] = c
        })
    }

    /// Cerca del borde de otro widget, el recuadro se alinea con él.
    private func snap(_ value: Double, _ length: Double, _ edges: [(Double, Double)]) -> Double {
        for (start, size) in edges {
            for target in [start, start + size - length] where abs(target - value) < 14 { return max(0, target) }
        }
        return value
    }

    private func canvas(_ shot: HomeShot) -> some View {
        GeometryReader { geo in
            let k = Double(geo.size.width) / max(1, shot.width)
            ZStack(alignment: .topLeading) {
                if let image { Image(uiImage: image).resizable() }
                ForEach(shot.found, id: \.self) { f in
                    RoundedRectangle(cornerRadius: 8).strokeBorder(.white, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                        .background(Color.black.opacity(0.001))
                        .frame(width: f.w * k, height: f.h * k).offset(x: f.x * k, y: f.y * k)
                        .onTapGesture { backdrop[keyPath: side.crop] = f }
                }
                RoundedRectangle(cornerRadius: 8).fill(.blue.opacity(0.25)).strokeBorder(.blue, lineWidth: 2)
                    .frame(width: crop.w * k, height: crop.h * k).offset(x: crop.x * k, y: crop.y * k)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 6).onChanged { g in
                let from = grabbed ?? crop
                grabbed = from
                var c = from
                c.x = min(max(0, (from.x + Double(g.translation.width) / k).rounded()), max(0, shot.width - c.w))
                c.y = min(max(0, (from.y + Double(g.translation.height) / k).rounded()), max(0, shot.height - c.h))
                c.x = snap(c.x, c.w, shot.found.map { ($0.x, $0.w) })
                c.y = snap(c.y, c.h, shot.found.map { ($0.y, $0.h) })
                backdrop[keyPath: side.crop] = c
            }.onEnded { _ in grabbed = nil })
        }
        .aspectRatio(max(0.1, shot.width / max(1, shot.height)), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func stepper(_ label: LocalizedStringKey, _ key: WritableKeyPath<Crop, Double>, _ range: ClosedRange<Double>) -> some View {
        Stepper(value: Binding(get: { crop[keyPath: key] }, set: { var c = crop; c[keyPath: key] = $0; backdrop[keyPath: side.crop] = c }), in: range) {
            LabeledContent(label, value: "\(Int(crop[keyPath: key]))")
        }
    }
}

// MARK: - Copia de seguridad

struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupSection: View {
    @Environment(AppModel.self) private var model
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: Library?
    @State private var failed = false

    var body: some View {
        Section {
            Button("Guardar una copia", systemImage: "square.and.arrow.up") { exporting = true }
                .fileExporter(isPresented: $exporting, document: BackupFile(data: (try? JSONEncoder().encode(model.library)) ?? Data()),
                              contentType: .json, defaultFilename: "DUAL \(Routine.key(Date()))") { _ in }
            Button("Restaurar una copia", systemImage: "arrow.counterclockwise") { importing = true }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                    guard case .success(let url) = result else { return }
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    pending = (try? Data(contentsOf: url)).flatMap(SharedStore.decode)
                    failed = pending == nil
                }
        } header: { Text("Copia en un archivo") } footer: {
            Text("Incluye estilos, plantilla, historial y métricas. No incluye fotos ni capturas. Tus eventos y recordatorios ya los guarda Apple.")
        }
        .confirmationDialog("¿Sustituir los datos de DUAL por los de la copia?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button("Restaurar", role: .destructive) {
                guard var new = pending else { return }
                // Las capturas no van en la copia: se conservan las de este iPhone.
                new.backdrops = model.library.backdrops
                new.closedShot = model.library.closedShot
                new.openShot = model.library.openShot
                model.library = new
                model.changed()
            }
        }
        .alert("Este archivo no es una copia de DUAL.", isPresented: $failed) {}
    }
}
