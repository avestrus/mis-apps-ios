import PhotosUI
import SwiftUI

/// Diseñar con la app de ChatGPT del usuario: sale una lámina, vuelve otra y aquí se recorta.
struct ChatView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Las apps se fijan al abrir: si no, cambiarían al ir guardando iconos.
    @State private var batches: [[AppItem]] = []
    @State private var page = 0
    @State private var result: UIImage?
    @State private var picked: PhotosPickerItem?
    @State private var inset = 0.03
    @State private var copied = false
    @State private var file: URL?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                if page < batches.count {
                    let batch = batches[page]
                    if let result { review(batch, result) } else { steps(batch) }
                }
            }
            .navigationTitle(batches.count > 1 ? "Lámina \(page + 1) de \(batches.count)" : "Diseñar con ChatGPT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
        .onAppear {
            guard batches.isEmpty else { return }
            let list = model.pending.isEmpty ? model.items : model.pending
            batches = stride(from: 0, to: list.count, by: Sheet.perSheet).map { Array(list[$0..<min($0 + Sheet.perSheet, list.count)]) }
            prepare()
        }
        .onChange(of: picked) { _, new in
            guard let new else { return }
            Task {
                if let d = try? await new.loadTransferable(type: Data.self), let i = UIImage(data: d) { result = i; failure = nil }
                else { failure = "No se ha podido leer esa imagen." }
                picked = nil
            }
        }
    }

    @ViewBuilder private func steps(_ batch: [AppItem]) -> some View {
        Section {
            Button {
                UIPasteboard.general.string = Brief.sheet(batch.map(\.name), style: model.cleanStyle)
                copied = true
            } label: { Label(copied ? "Instrucciones copiadas" : "Copiar las instrucciones", systemImage: copied ? "checkmark" : "doc.on.doc") }
        } header: { Text("1. Copia") }

        Section {
            if let file, let image = UIImage(contentsOfFile: file.path) {
                Image(uiImage: image).resizable().scaledToFit().clipShape(.rect(cornerRadius: 12)).frame(maxWidth: 220).frame(maxWidth: .infinity)
                ShareLink(item: file) { Label("Compartir la lámina", systemImage: "square.and.arrow.up") }
            }
        } header: { Text("2. Envía") } footer: {
            Text(page == 0 ? "Elige ChatGPT, pega las instrucciones y envía. Cuando termine, guarda la imagen en Fotos."
                 : "Hazlo en el mismo chat de antes, para que los iconos salgan del mismo juego.")
        }

        Section {
            PhotosPicker(selection: $picked, matching: .images) { Label("Elegir en Fotos", systemImage: "photo") }
            Button {
                if let i = UIPasteboard.general.image { result = i; failure = nil } else { failure = "No hay ninguna imagen copiada." }
            } label: { Label("Pegar la imagen", systemImage: "doc.on.clipboard") }
        } header: { Text("3. Trae el resultado") } footer: { if let failure { Text(failure).foregroundStyle(.orange) } }
    }

    @ViewBuilder private func review(_ batch: [AppItem], _ sheet: UIImage) -> some View {
        let cut = Sheet.slice(sheet, count: batch.count, inset: inset)
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80), spacing: 12)], spacing: 16) {
                ForEach(Array(batch.enumerated()), id: \.element.id) { i, item in
                    VStack(spacing: 6) {
                        IconTile(image: cut[i], size: 68)
                        Text(item.label).font(.caption).lineLimit(1)
                    }
                }
            }
            .padding(.vertical, 8)
        } footer: { Text("Comprueba que cada icono está sobre su nombre.") }
        Section("Recorte de los bordes") {
            Slider(value: $inset, in: 0...0.2) { Text("Recorte") }
        }
        Section {
            Button(page + 1 < batches.count ? "Guardar y seguir con la siguiente" : "Guardar iconos") {
                for (i, item) in batch.enumerated() { model.setIcon(cut[i], for: item.id, style: model.cleanStyle) }
                result = nil
                if page + 1 < batches.count { page += 1; prepare() } else { dismiss() }
            }
            .fontWeight(.semibold)
            Button("Usar otra imagen") { result = nil }
        }
    }

    private func prepare() {
        copied = false
        guard page < batches.count else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Lamina-\(page + 1).png")
        try? Sheet.compose(batches[page].map { model.original($0) }).pngData()?.write(to: url)
        file = url
    }
}
