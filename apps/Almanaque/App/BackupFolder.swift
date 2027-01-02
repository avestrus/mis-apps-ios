import SwiftUI
import UniformTypeIdentifiers

/// Copia completa en una carpeta elegida por el usuario: sigue ahí aunque se borre la app.
@MainActor @Observable
final class BackupFolder {
    static let shared = BackupFolder()

    private(set) var name = UserDefaults.standard.string(forKey: "backupName")
    private(set) var last = UserDefaults.standard.object(forKey: "backupDate") as? Date
    private(set) var failed = UserDefaults.standard.bool(forKey: "backupFailed")
    private(set) var busy = false
    /// El último contenido guardado, para no repetir copias iguales.
    @ObservationIgnored private var saved: Data?
    private var bookmark: Data? {
        get { UserDefaults.standard.data(forKey: "backupFolder") }
        set { UserDefaults.standard.set(newValue, forKey: "backupFolder") }
    }

    /// La carpeta recién elegida ya tiene una copia de DUAL.
    nonisolated static func hasCopy(_ picked: URL) -> Bool {
        access(picked) { Files.exists(Files.root(picked).appendingPathComponent(Files.main)) }
    }

    /// Empieza a usar la carpeta y guarda la primera copia.
    func use(_ picked: URL, _ library: Library) async {
        guard remember(picked) else { failed = true; return }
        await save(library, force: true)
    }

    /// Devuelve lo que había en la carpeta y sigue guardando en ella.
    func restore(_ picked: URL) async -> Library? {
        busy = true
        defer { busy = false }
        let found = await Task.detached { Self.access(picked) { Files.restore(Files.root(picked)) } }.value
        if found != nil { _ = remember(picked) }
        return found
    }

    func save(_ library: Library, force: Bool = false) async {
        let encoder = JSONEncoder()
        // Con las claves en orden, dos copias iguales dan los mismos datos.
        encoder.outputFormatting = .sortedKeys
        guard let bookmark, !busy, let data = try? encoder.encode(library), force || failed || data != saved else { return }
        busy = true
        // Al salir de la app iOS da unos segundos para terminar.
        let work = UIApplication.shared.beginBackgroundTask()
        let result = await Task.detached { () -> Bool in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) else { return false }
            return Self.access(url) { Files.save(data, Files.root(url)) }
        }.value
        busy = false
        failed = !result
        if result {
            saved = data
            last = Date()
            UserDefaults.standard.set(last, forKey: "backupDate")
        }
        UserDefaults.standard.set(failed, forKey: "backupFailed")
        UIApplication.shared.endBackgroundTask(work)
    }

    func stop() {
        for key in ["backupFolder", "backupName", "backupDate", "backupFailed"] { UserDefaults.standard.removeObject(forKey: key) }
        (name, last, failed, saved) = (nil, nil, false, nil)
    }

    private func remember(_ picked: URL) -> Bool {
        guard let data = Self.access(picked, { try? picked.bookmarkData() }) else { return false }
        bookmark = data
        name = picked.lastPathComponent == Files.folder ? Files.folder : "\(picked.lastPathComponent) / \(Files.folder)"
        UserDefaults.standard.set(name, forKey: "backupName")
        return true
    }

    nonisolated private static func access<T>(_ url: URL, _ body: () -> T) -> T {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        return body()
    }

    /// Trabajo con archivos, fuera del hilo principal.
    private enum Files {
        static let folder = "DUAL"
        static let main = "dual.json"
        static let extras = "Archivos"
        private static var fm: FileManager { .default }

        /// Crea su propia carpeta dentro de la elegida, salvo que ya se haya elegido la de DUAL.
        static func root(_ picked: URL) -> URL {
            picked.lastPathComponent == folder || exists(picked.appendingPathComponent(main)) ? picked : picked.appendingPathComponent(folder, isDirectory: true)
        }

        /// También cuenta lo que iCloud ha retirado del iPhone para ahorrar espacio.
        static func exists(_ url: URL) -> Bool {
            fm.fileExists(atPath: url.path) || fm.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud").path)
        }

        private static func names(_ url: URL) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: url.path)) ?? []).compactMap { n in
                if n.hasPrefix(".") { return n.hasSuffix(".icloud") ? String(n.dropFirst().dropLast(7)) : nil }
                return n
            }
        }

        /// Fotos, capturas, zonas y fuentes: la ruta de cada una dentro de la carpeta de DUAL.
        private static func list(_ base: URL) -> [String] {
            names(base).filter { $0 != "Fonts" && $0 != "library.json" && $0 != ScreenSide.file && $0 != Wallpaper.file } + names(base.appendingPathComponent("Fonts")).map { "Fonts/\($0)" }
        }

        private static func write(_ data: Data, _ url: URL) -> Bool {
            var ok = false
            var error: NSError?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) { u in
                ok = (try? data.write(to: u, options: .atomic)) != nil
            }
            return ok && error == nil
        }

        /// La lectura coordinada descarga de iCloud lo que falte.
        private static func read(_ url: URL) -> Data? {
            var data: Data?
            var error: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { u in data = try? Data(contentsOf: u) }
            return data
        }

        static func save(_ library: Data, _ root: URL) -> Bool {
            let target = root.appendingPathComponent(extras, isDirectory: true)
            guard (try? fm.createDirectory(at: target.appendingPathComponent("Fonts"), withIntermediateDirectories: true)) != nil else { return false }
            let files = list(SharedStore.folder)
            var ok = true
            for name in files {
                let to = target.appendingPathComponent(name)
                // Cada foto tiene un nombre único: si ya está, no ha cambiado.
                if exists(to) && !name.hasSuffix(".json") { continue }
                guard let data = try? Data(contentsOf: SharedStore.folder.appendingPathComponent(name)) else { continue }
                ok = write(data, to) && ok
            }
            // Los ajustes, al final: nunca apuntan a una foto que aún no está.
            guard ok, write(library, root.appendingPathComponent(main)) else { return false }
            let keep = Set(files)
            for name in names(target) where !keep.contains(name) && ["foto-", "fondo-", "zona-"].contains(where: { name.hasPrefix($0) }) {
                try? fm.removeItem(at: target.appendingPathComponent(name))
            }
            return true
        }

        static func restore(_ root: URL) -> Library? {
            guard let library = read(root.appendingPathComponent(main)).flatMap(SharedStore.decode) else { return nil }
            let source = root.appendingPathComponent(extras)
            for name in list(source) {
                guard let data = read(source.appendingPathComponent(name)) else { continue }
                try? data.write(to: SharedStore.folder.appendingPathComponent(name), options: .atomic)
            }
            return library
        }
    }
}

/// Elegir carpeta, con la pregunta de qué hacer si ya hay una copia dentro.
private struct FolderPicker: ViewModifier {
    @Binding var shown: Bool
    /// Recién instalada no hay nada que perder: se recupera sin preguntar.
    var fresh = false
    var finished: () -> Void = {}
    @Environment(AppModel.self) private var model
    @State private var found: URL?
    @State private var unreadable = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $shown, allowedContentTypes: [.folder]) { result in
                guard case .success(let url) = result else { return }
                if !BackupFolder.hasCopy(url) { use(url) } else if fresh { restore(url) } else { found = url }
            }
            .confirmationDialog("En esa carpeta ya hay una copia de DUAL.", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }),
                                titleVisibility: .visible, presenting: found) { url in
                Button("Recuperar esa copia") { restore(url) }
                Button("Sustituirla por lo que tengo ahora", role: .destructive) { use(url) }
            }
            .alert("No se ha podido leer la copia.", isPresented: $unreadable) {}
    }

    private func use(_ url: URL) {
        Task { await BackupFolder.shared.use(url, model.library); finished() }
    }

    private func restore(_ url: URL) {
        Task {
            guard let library = await BackupFolder.shared.restore(url) else { unreadable = true; return }
            SharedStore.registerFonts()
            model.library = library
            model.flush()
            model.changed()
            finished()
        }
    }
}

struct BackupFolderSection: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false

    var body: some View {
        let backup = BackupFolder.shared
        Section {
            if let name = backup.name {
                LabeledContent("Carpeta", value: name)
                LabeledContent("Última copia", value: backup.last.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "–")
                if backup.failed { Text("No se ha podido guardar. Comprueba que la carpeta sigue ahí o elige otra.").foregroundStyle(.red) }
                Button("Guardar ahora") { Task { await backup.save(model.library, force: true) } }
                Button("Cambiar de carpeta") { choosing = true }
                Button("Dejar de guardar", role: .destructive) { backup.stop() }
            } else {
                Button("Elegir carpeta", systemImage: "folder.badge.plus") { choosing = true }
                if backup.failed { Text("No se ha podido guardar. Comprueba que la carpeta sigue ahí o elige otra.").foregroundStyle(.red) }
            }
        } header: { Text("Copia automática") } footer: {
            Text("DUAL crea aquí su carpeta y la actualiza cada vez que sales de la app: estilos, plantilla, historial, métricas, fotos y fondos. Si borras DUAL, la carpeta se queda. Mejor en iCloud Drive.")
        }
        .disabled(backup.busy)
        .modifier(FolderPicker(shown: $choosing))
    }
}

/// Primer arranque: recuperar lo que había antes de borrar la app.
struct WelcomeBack: View {
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "folder.badge.gearshape").font(.system(size: 44)).foregroundStyle(.secondary)
            Text("¿Ya usabas DUAL?").font(.title2.bold())
            Text("Elige la carpeta donde guardabas la copia y lo recuperarás todo. Si es la primera vez, puedes elegir una para no perder nada más adelante.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { choosing = true } label: { Text("Elegir carpeta").frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
            Button("Empezar de cero") { dismiss() }
        }
        .multilineTextAlignment(.center)
        .controlSize(.large)
        .padding(28)
        .overlay { if BackupFolder.shared.busy { ProgressView().controlSize(.large) } }
        .disabled(BackupFolder.shared.busy)
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled()
        .modifier(FolderPicker(shown: $choosing, fresh: true) { dismiss() })
    }
}
