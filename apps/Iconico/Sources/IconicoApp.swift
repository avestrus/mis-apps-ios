import SwiftUI

@main
struct IconicoApp: App {
    @State private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            StudioView()
                .environment(model)
                .tint(.brand)
                .task { await model.start() }
        }
    }
}

extension Color {
    static let brand = Color(red: 0.91, green: 0.28, blue: 0.17)
}

@MainActor @Observable
final class AppModel {
    var items: [AppItem] = [] { didSet { save() } }
    var style = "" { didSet { save() } }
    var originals: [String: UIImage] = [:]
    var icons: [String: UIImage] = [:]
    /// Iconos que se están haciendo ahora mismo.
    var working: Set<String> = []
    var errors: [String: String] = [:]
    var alert: String?
    var sheet: AppSheet?

    var engine = Engine(rawValue: UserDefaults.standard.string(forKey: "engine") ?? "") ?? .chatApp {
        didSet { UserDefaults.standard.set(engine.rawValue, forKey: "engine") }
    }
    var openAIModel = UserDefaults.standard.string(forKey: "openAIModel") ?? API.openAIModels[0] {
        didSet { UserDefaults.standard.set(openAIModel, forKey: "openAIModel") }
    }
    var quality = UserDefaults.standard.string(forKey: "quality") ?? "medium" {
        didSet { UserDefaults.standard.set(quality, forKey: "quality") }
    }
    var openMode = OpenMode(rawValue: UserDefaults.standard.string(forKey: "openMode") ?? "") ?? .direct {
        didSet { UserDefaults.standard.set(openMode.rawValue, forKey: "openMode") }
    }

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var loaded = false
    @ObservationIgnored let demo = ProcessInfo.processInfo.arguments.contains("-demo")

    // MARK: Guardado

    private struct Saved: Codable { var items: [AppItem]; var style: String }
    private static let folder: URL = {
        let u = URL.applicationSupportDirectory.appending(path: "Iconico")
        for d in ["originales", "iconos"] { try? FileManager.default.createDirectory(at: u.appending(path: d), withIntermediateDirectories: true) }
        return u
    }()
    private static func path(_ kind: String, _ item: AppItem) -> URL { folder.appending(path: "\(kind)/\(item.uuid.uuidString).png") }

    private func save() {
        guard loaded, !demo else { return }
        try? JSONEncoder().encode(Saved(items: items, style: style)).write(to: Self.folder.appending(path: "datos.json"), options: .atomic)
    }

    func start() async {
        guard !loaded else { return }
        if demo { loaded = true; return await startDemo() }
        if let d = try? Data(contentsOf: Self.folder.appending(path: "datos.json")), let s = try? JSONDecoder().decode(Saved.self, from: d) {
            items = s.items
            style = s.style
            for i in items {
                originals[i.id] = UIImage(contentsOfFile: Self.path("originales", i).path)
                icons[i.id] = UIImage(contentsOfFile: Self.path("iconos", i).path)
            }
        }
        loaded = true
        for i in items where originals[i.id] == nil { await loadOriginal(i) }
    }

    // MARK: Apps

    func contains(_ id: String) -> Bool { items.contains { $0.id == id } }

    func toggle(_ item: AppItem) {
        if let old = items.first(where: { $0.id == item.id }) { remove(old) } else {
            items.append(item)
            Task { await loadOriginal(item) }
        }
    }

    func remove(_ item: AppItem) {
        items.removeAll { $0.id == item.id }
        originals[item.id] = nil
        icons[item.id] = nil
        errors[item.id] = nil
        for k in ["originales", "iconos"] { try? FileManager.default.removeItem(at: Self.path(k, item)) }
    }

    func update(_ item: AppItem) {
        if let i = items.firstIndex(where: { $0.id == item.id }) { items[i] = item }
    }

    func original(_ item: AppItem) -> UIImage {
        originals[item.id] ?? Canvas.placeholder(symbol: item.symbol, name: item.name)
    }

    private func loadOriginal(_ item: AppItem) async {
        guard let image = await AppStore.artwork(for: item)?.squared(512), contains(item.id) else { return }
        originals[item.id] = image
        if !demo { try? image.pngData()?.write(to: Self.path("originales", item)) }
    }

    /// Las que aún no tienen icono con el diseño escrito ahora.
    var pending: [AppItem] { items.filter { icons[$0.id] == nil || $0.styleUsed != cleanStyle } }
    var cleanStyle: String { style.trimmingCharacters(in: .whitespacesAndNewlines) }
    var ready: [AppItem] { items.filter { icons[$0.id] != nil } }
    /// Con icono y con forma de abrirse: las que irán al perfil.
    var installable: [AppItem] { ready.filter { !$0.url.isEmpty || openMode == .bundle } }

    func setIcon(_ image: UIImage, for id: String, style: String) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        let icon = image.squared(512)
        icons[id] = icon
        errors[id] = nil
        items[i].styleUsed = style
        if !demo { try? icon.pngData()?.write(to: Self.path("iconos", items[i])) }
    }

    // MARK: Diseño

    var key: String { engine == .chatApp ? "" : Keychain.get(engine.rawValue) }

    /// Diseña los que faltan o, si están todos hechos, el juego entero otra vez.
    func design() {
        guard !cleanStyle.isEmpty, !items.isEmpty else { return }
        if engine == .chatApp { sheet = .chat; return }
        run(pending.isEmpty ? items : pending)
    }

    func redo(_ item: AppItem, note: String) { run([item], note: note) }

    func cancel() { task?.cancel() }

    private func run(_ list: [AppItem], note: String = "") {
        guard working.isEmpty else { return }
        let key = self.key
        guard !key.isEmpty else { sheet = .settings; return }
        let style = cleanStyle, engine = self.engine, imageModel = openAIModel, quality = self.quality
        working = Set(list.map(\.id))
        for i in list { errors[i.id] = nil }

        // Un icono ya hecho con este diseño sirve de modelo para que el juego sea coherente.
        let finished = items.first { i in !list.contains { $0.id == i.id } && i.styleUsed == style && icons[i.id] != nil }
        var reference = finished.flatMap { icons[$0.id]?.pngData() }

        let sources = Dictionary(uniqueKeysWithValues: list.map { ($0.id, original($0).pngData() ?? Data()) })

        @Sendable func make(_ item: AppItem, original: Data, reference: Data?) async throws -> UIImage {
            let prompt = Brief.icon(item.name, style: style, note: note, reference: reference != nil)
            let images = [original] + (reference.map { [$0] } ?? [])
            return engine == .claude
                ? try await API.claude(key: key, prompt: prompt, images: images)
                : try await API.openAI(key: key, model: imageModel, quality: quality, prompt: prompt, images: images)
        }

        UIApplication.shared.isIdleTimerDisabled = true
        let background = UIApplication.shared.beginBackgroundTask()
        task = Task {
            defer {
                working = []
                UIApplication.shared.isIdleTimerDisabled = false
                UIApplication.shared.endBackgroundTask(background)
            }
            var queue = list
            if reference == nil, let first = queue.first {
                queue.removeFirst()
                do {
                    let image = try await make(first, original: sources[first.id] ?? Data(), reference: nil)
                    setIcon(image, for: first.id, style: style)
                    working.remove(first.id)
                    reference = icons[first.id]?.pngData()
                } catch {
                    // Si falla el primero (clave, saldo, red), no se gasta en los demás.
                    if !Self.isCancel(error) { alert = error.localizedDescription }
                    return
                }
            }
            let model = reference
            await withTaskGroup(of: (String, Result<UIImage, Error>).self) { group in
                func next() {
                    guard !queue.isEmpty, !Task.isCancelled else { return }
                    let item = queue.removeFirst(), data = sources[item.id] ?? Data()
                    group.addTask {
                        do { return (item.id, .success(try await make(item, original: data, reference: model))) }
                        catch { return (item.id, .failure(error)) }
                    }
                }
                for _ in 0..<3 { next() }
                while let (id, result) = await group.next() {
                    working.remove(id)
                    switch result {
                    case .success(let image): setIcon(image, for: id, style: style)
                    case .failure(let error): if !Self.isCancel(error) { errors[id] = error.localizedDescription }
                    }
                    next()
                }
            }
        }
    }

    private static func isCancel(_ e: Error) -> Bool { e is CancellationError || (e as? URLError)?.code == .cancelled }

    // MARK: Instalación

    func profile() throws -> Data {
        try Profile.data(installable.compactMap { i in icons[i.id].map { (i, $0) } }, mode: openMode)
    }

    func installInSafari(_ data: Data) async {
        do { _ = await UIApplication.shared.open(try await ProfileServer.shared.serve(data)) }
        catch { alert = "No se ha podido preparar el perfil: \(error.localizedDescription)" }
    }

    func installTest() async {
        guard let item = installable.first ?? items.first(where: { !$0.url.isEmpty }) ?? Catalog.known("com.apple.calculator")?.item else { return }
        do { await installInSafari(try Profile.data([(item, icons[item.id] ?? original(item))], mode: openMode, test: true)) }
        catch { alert = error.localizedDescription }
    }

    /// Prueba direcciones hasta que alguna app responda. Devuelve la que ha funcionado.
    func findLink(_ item: AppItem) async -> String? {
        for g in Catalog.guesses(for: item) {
            if let u = URL(string: g), await UIApplication.shared.open(u) { return g }
        }
        return nil
    }

    // MARK: Demostración para las capturas

    private func startDemo() async {
        style = "Cerámica esmaltada: fondo verde salvia, símbolo color crema con relieve suave"
        let ids = ["net.whatsapp.WhatsApp", "com.burbn.instagram", "com.google.ios.youtube", "com.spotify.client", "com.apple.camera",
                   "com.apple.mobileslideshow", "com.apple.mobilephone", "com.google.Maps", "com.netflix.Netflix"]
        items = ids.compactMap { Catalog.known($0)?.item }
        await withTaskGroup(of: Void.self) { g in for i in items { g.addTask { await self.loadOriginal(i) } } }
        let shapes = ["<circle cx='512' cy='490' r='230'/><path d='M330 600l-60 170 190-60z'/>",
                      "<path fill-rule='evenodd' d='M400 280h224a120 120 0 0 1 120 120v224a120 120 0 0 1-120 120H400a120 120 0 0 1-120-120V400a120 120 0 0 1 120-120zm112 112a120 120 0 1 0 0 240 120 120 0 0 0 0-240z'/>",
                      "<path d='M390 290l360 222-360 222z'/>",
                      "<rect x='290' y='420' width='70' height='190' rx='35'/><rect x='420' y='310' width='70' height='400' rx='35'/><rect x='550' y='380' width='70' height='270' rx='35'/><rect x='680' y='440' width='70' height='150' rx='35'/>",
                      "<path fill-rule='evenodd' d='M420 330h184l40 60h70a60 60 0 0 1 60 60v220a60 60 0 0 1-60 60H310a60 60 0 0 1-60-60V450a60 60 0 0 1 60-60h70zm92 110a110 110 0 1 0 0 220 110 110 0 0 0 0-220z'/>"]
        do {
            for (i, item) in items.prefix(6).enumerated() where i < shapes.count {
                let svg = "<svg viewBox='0 0 1024 1024'><defs><radialGradient id='g' cx='.3' cy='.2' r='1'><stop stop-color='#b7c9a8'/><stop offset='1' stop-color='#6f8a68'/></radialGradient><filter id='s' x='-20%' y='-20%' width='140%' height='140%'><feDropShadow dy='16' stdDeviation='18' flood-color='#2e3f2b' flood-opacity='.45'/></filter></defs><rect width='1024' height='1024' fill='url(#g)'/><g fill='#f6ecd6' filter='url(#s)'>\(shapes[i])</g></svg>"
                setIcon(try await SVGRenderer.image(svg), for: item.id, style: cleanStyle)
            }
        } catch { alert = error.localizedDescription }
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-screen"), i + 1 < args.count else { return }
        switch args[i + 1] {
        case "estudio": working = [items[5].id, items[6].id]
        case "elegir": sheet = .picker
        case "chatgpt": sheet = .chat
        case "instalar": sheet = .install
        case "safari": if let d = try? profile() { await installInSafari(d) }
        default: break
        }
    }
}

enum AppSheet: Identifiable {
    case picker, settings, chat, install, detail(String)
    var id: String {
        switch self {
        case .picker: "picker"
        case .settings: "settings"
        case .chat: "chat"
        case .install: "install"
        case .detail(let id): "detail-" + id
        }
    }
}
