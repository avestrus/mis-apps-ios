import SwiftUI

/// Elegir apps: iOS no deja leer la lista de instaladas, así que se comprueban
/// las conocidas una a una y el resto se busca en el App Store.
struct PickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [AppStore.Result] = []
    @State private var searching = false
    @State private var failure: String?
    @State private var installed: Set<String> = []

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    let mine = Catalog.popular.filter { installed.contains($0.id) }
                    if !mine.isEmpty { section("En tu iPhone", mine) }
                    section("De Apple", Catalog.apple)
                    section(mine.isEmpty ? "Populares" : "Otras populares", Catalog.popular.filter { !installed.contains($0.id) })
                } else {
                    searchResults
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar cualquier app")
            .autocorrectionDisabled()
            .navigationTitle(model.items.isEmpty ? "Elige apps" : "\(model.items.count) elegidas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .task { installed = Set(Catalog.popular.filter { UIApplication.shared.canOpenURL(URL(string: $0.url)!) }.map(\.id)) }
            .task(id: query) { await search() }
        }
    }

    private func section(_ title: String, _ apps: [CatalogApp]) -> some View {
        Section {
            ForEach(apps) { app in row(app.item, detail: nil) }
        } header: {
            HStack {
                Text(title)
                Spacer()
                let missing = apps.filter { !model.contains($0.id) }
                if !missing.isEmpty {
                    Button("Todas") { for a in missing { model.toggle(a.item) } }.font(.subheadline)
                }
            }
        }
    }

    private var searchResults: some View {
        Section("App Store") {
            if let failure { Text(failure).foregroundStyle(.secondary) }
            else if results.isEmpty { if searching { ProgressView() } else { Text("Ninguna app con ese nombre").foregroundStyle(.secondary) } }
            ForEach(results) { r in row(r.item, detail: r.sellerName) }
        }
    }

    private func row(_ item: AppItem, detail: String?) -> some View {
        let on = model.contains(item.id)
        return Button { model.toggle(item) } label: {
            HStack(spacing: 14) {
                thumb(item)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func thumb(_ item: AppItem) -> some View {
        if let image = model.originals[item.id] { IconTile(image: image, size: 36) }
        else if let u = item.artworkURL.flatMap(URL.init) {
            AsyncImage(url: u) { $0.resizable() } placeholder: { Color.secondary.opacity(0.15) }
                .frame(width: 36, height: 36).clipShape(.rect(cornerRadius: 8, style: .continuous))
        } else {
            Group {
                if let s = item.symbol { Image(systemName: s) } else { Text(item.name.prefix(1)).fontWeight(.semibold) }
            }
            .foregroundStyle(.secondary)
            .frame(width: 36, height: 36)
            .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8, style: .continuous))
        }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        failure = nil
        guard !q.isEmpty else { results = []; return }
        searching = true
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        do { results = try await AppStore.search(q) }
        catch { if !Task.isCancelled { results = []; failure = error.localizedDescription } }
        if !Task.isCancelled { searching = false }
    }
}
