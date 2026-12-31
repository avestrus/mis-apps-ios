import SwiftUI

struct IconTile: View {
    let image: UIImage
    var size: CGFloat = 64

    var body: some View {
        Image(uiImage: image).resizable().interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.225, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).strokeBorder(.primary.opacity(0.1), lineWidth: 0.5) }
    }
}

/// Pantalla principal: las apps elegidas y la caja donde se describe el diseño.
struct StudioView: View {
    @Environment(AppModel.self) private var model
    @FocusState private var writing: Bool

    private static let ideas = ["Cristal translúcido con luz suave", "Tinta negra sobre papel crudo", "Plastilina de colores pastel",
                                "Neón sobre fondo negro", "Papel recortado por capas", "Pixel art de 16 bits"]

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Group {
                if model.items.isEmpty { empty } else { grid }
            }
            .navigationTitle("Icónico")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Ajustes", systemImage: "gearshape") { model.sheet = .settings }
                }
                if !model.ready.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Poner en inicio") { model.sheet = .install }
                            .buttonStyle(.glassProminent)
                            .disabled(!model.working.isEmpty)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { if !model.items.isEmpty { composer } }
        }
        .sheet(item: $model.sheet) { sheet in
            Group {
                switch sheet {
                case .picker: PickerView()
                case .settings: SettingsView()
                case .chat: ChatView()
                case .install: InstallView()
                case .detail(let id): DetailView(id: id)
                }
            }
            .environment(model)
            .tint(.brand)
        }
        .alert("No se ha podido completar", isPresented: Binding(get: { model.alert != nil && model.sheet == nil }, set: { if !$0 { model.alert = nil } })) {
            Button("Vale") {}
        } message: { Text(model.alert ?? "") }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Elige tus apps", systemImage: "square.grid.3x3.fill")
        } description: {
            Text("Marca las apps que quieres rediseñar, describe el estilo y ponlas todas de golpe en tu pantalla de inicio.")
        } actions: {
            Button("Elegir apps") { model.sheet = .picker }.buttonStyle(.glassProminent).controlSize(.large)
        }
    }

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76, maximum: 110), spacing: 12)], spacing: 22) {
                ForEach(model.items) { item in
                    Button { model.sheet = .detail(item.id) } label: { cell(item) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Quitar", systemImage: "trash", role: .destructive) { model.remove(item) }
                        }
                }
                Button { model.sheet = .picker } label: {
                    VStack(spacing: 7) {
                        Image(systemName: "plus").font(.title2.weight(.medium)).foregroundStyle(.secondary)
                            .frame(width: 64, height: 64)
                            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 14.4, style: .continuous))
                        Text("Añadir").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func cell(_ item: AppItem) -> some View {
        let busy = model.working.contains(item.id), icon = model.icons[item.id]
        return VStack(spacing: 7) {
            ZStack {
                IconTile(image: icon ?? model.original(item))
                    .id(icon == nil ? "original" : "nuevo")
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .opacity(busy ? 0.35 : 1)
                if busy { ProgressView() }
            }
            .overlay(alignment: .topTrailing) {
                if !busy, model.errors[item.id] != nil || (item.url.isEmpty && model.openMode != .bundle) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .symbolRenderingMode(.palette).foregroundStyle(.white, .orange)
                        .font(.title3).offset(x: 8, y: -8)
                        .accessibilityLabel(model.errors[item.id] == nil ? "Falta el enlace" : "Ha fallado")
                }
            }
            Text(item.label).font(.caption).lineLimit(1)
        }
        .animation(.snappy, value: icon)
        .contentShape(.rect)
    }

    private var composer: some View {
        @Bindable var model = model
        return VStack(spacing: 10) {
            if model.style.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Self.ideas, id: \.self) { idea in
                            Button(idea) { model.style = idea }.buttonStyle(.glass).font(.subheadline)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
            }
            VStack(alignment: .leading, spacing: 12) {
                TextField("Describe el diseño: colores, material, ambiente…", text: $model.style, axis: .vertical)
                    .lineLimit(1...5)
                    .focused($writing)
                HStack {
                    Menu {
                        Picker("Diseñar con", selection: $model.engine) {
                            ForEach(Engine.allCases) { Text($0.title).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(model.engine.title)
                            Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.working.isEmpty {
                        Button(buttonTitle) { writing = false; model.design() }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).fontWeight(.semibold)
                            .disabled(model.cleanStyle.isEmpty)
                    } else {
                        Text("Quedan \(model.working.count)").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        Button("Parar") { model.cancel() }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    }
                }
            }
            .padding(16)
            .glassEffect(.regular, in: .rect(cornerRadius: 26, style: .continuous))
            .padding(.horizontal, 12)
        }
        .frame(maxWidth: 640)
        .padding(.bottom, 8)
    }

    private var buttonTitle: String {
        let left = model.pending.count, all = model.items.count
        if left == 0 { return "Rehacer todos" }
        return left == all ? "Diseñar \(all)" : "Diseñar \(left) más"
    }
}
