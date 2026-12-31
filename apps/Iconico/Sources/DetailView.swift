import SwiftUI

/// Un icono: retocarlo, cambiar su nombre y comprobar que abre la app.
struct DetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var note = ""
    @State private var searching = false
    @State private var linkMessage: String?

    var body: some View {
        NavigationStack {
            if let item = model.items.first(where: { $0.id == id }) { form(item) }
        }
    }

    private func form(_ item: AppItem) -> some View {
        let icon = model.icons[id], busy = model.working.contains(id)
        return Form {
            Section {
                HStack(spacing: 20) {
                    Spacer()
                    IconTile(image: model.original(item), size: icon == nil ? 120 : 64)
                    if let icon {
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                        ZStack {
                            IconTile(image: icon, size: 120).opacity(busy ? 0.35 : 1)
                            if busy { ProgressView() }
                        }
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
            } footer: {
                if let e = model.errors[id] { Text(e).foregroundStyle(.orange) }
            }

            if model.engine != .chatApp {
                Section("Rehacer solo este") {
                    TextField("Qué cambiar (opcional)", text: $note, axis: .vertical)
                    Button(icon == nil ? "Diseñar" : "Rehacer") { model.redo(item, note: note) }
                        .disabled(!model.working.isEmpty || model.cleanStyle.isEmpty)
                }
            }

            Section("Nombre en la pantalla de inicio") {
                TextField("Nombre", text: binding(item, \.label))
            }

            Section {
                TextField("ejemplo://", text: binding(item, \.url))
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .font(.body.monospaced())
                Button("Probar a abrirla") { Task { await test(item) } }.disabled(item.url.isEmpty)
                Button { Task { await find(item) } } label: {
                    HStack { Text("Buscar el enlace"); if searching { Spacer(); ProgressView() } }
                }
                .disabled(searching)
                Button("Abrirla con un atajo") {
                    var i = item
                    i.url = "shortcuts://run-shortcut?name=" + (item.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
                    model.update(i)
                    linkMessage = "Crea en Atajos uno llamado «\(item.name)» con la acción «Abrir app». El icono lo ejecutará."
                }
            } header: { Text("Enlace que abre la app") } footer: {
                Text(linkMessage ?? (item.url.isEmpty ? "Sin enlace, el icono no sabría qué abrir y se queda fuera del perfil." : "Si al probarlo no se abre tu app, busca otro enlace."))
            }

            Section {
                if let icon {
                    ShareLink(item: Image(uiImage: icon), preview: SharePreview(item.label, image: Image(uiImage: icon))) { Text("Compartir o guardar la imagen") }
                }
                Button("Quitar esta app", role: .destructive) { dismiss(); model.remove(item) }
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
    }

    private func binding(_ item: AppItem, _ path: WritableKeyPath<AppItem, String>) -> Binding<String> {
        Binding(get: { model.items.first { $0.id == id }?[keyPath: path] ?? "" },
                set: { v in if var i = model.items.first(where: { $0.id == id }) { i[keyPath: path] = v; model.update(i) } })
    }

    private func test(_ item: AppItem) async {
        guard let u = URL(string: item.url), await UIApplication.shared.open(u) else {
            linkMessage = "Ninguna app instalada responde a ese enlace."
            return
        }
        linkMessage = nil
    }

    private func find(_ item: AppItem) async {
        searching = true
        defer { searching = false }
        if let link = await model.findLink(item) {
            if var i = model.items.first(where: { $0.id == id }) { i.url = link; model.update(i) }
            linkMessage = "Ha respondido \(link). Si no se ha abierto \(item.name), no es el correcto."
        } else {
            linkMessage = "No se ha encontrado. Comprueba que la app está instalada o usa un atajo."
        }
    }
}
