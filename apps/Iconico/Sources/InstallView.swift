import SwiftUI

struct InstallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let list = model.installable, missing = model.ready.filter { i in !list.contains { $0.id == i.id } }
        NavigationStack {
            Form {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 14) {
                        ForEach(list) { i in
                            VStack(spacing: 5) {
                                if let icon = model.icons[i.id] { IconTile(image: icon, size: 54) }
                                Text(i.label).font(.caption2).lineLimit(1)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
                if !missing.isEmpty {
                    Section {
                        ForEach(missing) { i in Button(i.name) { model.sheet = .detail(i.id) } }
                    } header: { Text("Se quedan fuera: falta el enlace") } footer: { Text("Toca cada una para buscarlo.") }
                }
                Section {
                    step(1, "Safari pregunta si quieres descargar el perfil: pulsa **Permitir**.")
                    step(2, "Abre **Ajustes** y toca **Perfil descargado**, arriba del todo.")
                    step(3, "Pulsa **Instalar** y pon tu código. Los \(list.count) iconos aparecen a la vez.")
                } footer: {
                    Text("Saldrá como «No verificado» porque lo crea tu iPhone, no una empresa. Solo contiene los iconos. Las apps originales siguen en la biblioteca de apps: mantenlas pulsadas en inicio y elige «Eliminar de la pantalla de inicio».")
                }
                Section {
                    if let d = try? model.profile(), let f = try? Profile.file(d) {
                        ShareLink(item: f) { Text("Guardar el perfil en Archivos") }
                    }
                } footer: { Text("Alternativa si Safari no lo descarga: guárdalo y tócalo desde Archivos. Para quitar los iconos, elimina el perfil en Ajustes › General › VPN y gestión de dispositivos.") }
            }
            .navigationTitle("Poner en inicio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { if let d = try? model.profile() { await model.installInSafari(d) } }
                } label: { Text("Instalar \(list.count) iconos").fontWeight(.semibold).frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent).controlSize(.large).padding(.horizontal, 20).padding(.bottom, 8)
                    .disabled(list.isEmpty)
            }
        }
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)").font(.headline).foregroundStyle(.tint).monospacedDigit()
            Text(text)
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""
    @State private var keyFailed = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section {
                    Picker("Diseñar con", selection: $model.engine) { ForEach(Engine.allCases) { Text($0.title).tag($0) } }
                } footer: { Text(model.engine.detail) }

                if let page = model.engine.keyPage {
                    Section {
                        SecureField("Pega aquí tu clave", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Link("Conseguir una clave", destination: page)
                    } header: { Text("Clave de la API") } footer: {
                        Text(keyFailed ? "El iPhone no ha dejado guardar la clave." : "Se guarda en el llavero de este iPhone y solo se envía a \(model.engine == .openAI ? "OpenAI" : "Anthropic").")
                    }
                }
                if model.engine == .openAI {
                    Section {
                        Picker("Modelo", selection: $model.openAIModel) {
                            Text("Flare, rápido").tag(API.openAIModels[0])
                            Text("Sunburst, más detalle").tag(API.openAIModels[1])
                        }
                        Picker("Calidad", selection: $model.quality) {
                            Text("Baja").tag("low"); Text("Media").tag("medium"); Text("Alta").tag("high")
                        }
                    } footer: { Text("Cada icono es una imagen: a más calidad, más coste. Prueba primero con dos o tres apps.") }
                }

                Section {
                    Picker("Al tocar un icono", selection: $model.openMode) { ForEach(OpenMode.allCases) { Text($0.title).tag($0) } }
                    Button("Instalar un icono de prueba") { Task { await model.installTest() } }
                } header: { Text("Apertura") } footer: {
                    Text("Si un icono se queda en Safari o en una pantalla en blanco, cambia esta opción y vuelve a probar. «Por identificador» no necesita enlace, pero Apple solo lo garantiza en iPhone de empresa.")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .onAppear { key = model.key }
            .onChange(of: model.engine) { key = model.key; keyFailed = false }
            .onChange(of: key) { _, new in
                guard model.engine != .chatApp, new != model.key else { return }
                keyFailed = !Keychain.set(new.trimmingCharacters(in: .whitespacesAndNewlines), model.engine.rawValue)
            }
        }
    }
}
