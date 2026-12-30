import SwiftUI

struct LayoutControl: Identifiable {
    let label: String
    let key: WritableKeyPath<ScreenLayout, Double>
    let range: ClosedRange<Double>
    let format: String
    var openOnly = false
    var rail = false
    var id: String { label }

    static var all: [LayoutControl] {
        [
            .init(label: "Margen superior", key: \.top, range: -60...160, format: "%+.0f"),
            .init(label: "Margen lateral", key: \.side, range: 0...70, format: "%.0f"),
            .init(label: "Altura del calendario", key: \.split, range: 0.35...0.85, format: "%.2f"),
            .init(label: "Margen superior de las horas", key: \.dayTop, range: 0...120, format: "%.0f", openOnly: true),
            .init(label: "Resumen: inicio", key: \.railTop, range: -40...200, format: "%+.0f", rail: true),
            .init(label: "Resumen: final", key: \.railBottom, range: -50...250, format: "%+.0f", rail: true),
            .init(label: "Resumen: posición lateral", key: \.railShift, range: -30...30, format: "%+.0f", rail: true),
        ]
    }
}

/// Controles flotantes para mover los márgenes de la pantalla actual viendo el resultado.
struct AdjustPanel: View {
    @Environment(AppModel.self) private var model
    let wide: Bool
    let hasRail: Bool
    @State private var atTop = false

    private var screen: Binding<ScreenLayout> {
        Binding(
            get: { wide ? model.library.appStyle.open : model.library.appStyle.closed },
            set: { new in
                guard let i = model.library.styles.firstIndex(where: { $0.id == model.library.appStyle.id }) else { return }
                if wide { model.library.styles[i].open = new } else { model.library.styles[i].closed = new }
            })
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(wide ? "iPhone abierto" : "iPhone cerrado").font(.headline)
                Spacer()
                Button { withAnimation { atTop.toggle() } } label: { Image(systemName: atTop ? "arrow.down.to.line" : "arrow.up.to.line") }
                    .accessibilityLabel("Mover el panel")
                Button("Restablecer") { screen.wrappedValue = wide ? .openDefault : .closedDefault }
                Button("Listo") { model.adjusting = false; model.flush() }.bold()
            }
            .font(.subheadline)
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(LayoutControl.all.filter { (wide || !$0.openOnly) && (hasRail || !$0.rail) }) { c in
                        HStack(spacing: 8) {
                            Text(L(c.label)).font(.caption).frame(width: 112, alignment: .leading).lineLimit(2)
                            Slider(value: screen[dynamicMember: c.key], in: c.range).accessibilityLabel(L(c.label))
                            Text(String(format: c.format, screen.wrappedValue[keyPath: c.key])).font(.caption.monospacedDigit()).frame(width: 36, alignment: .trailing)
                        }
                    }
                }
            }
            .frame(maxHeight: 190)
            .scrollBounceBehavior(.basedOnSize)
        }
        .tint(.blue)
        .foregroundStyle(Color.primary)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.2), radius: 12)
        .frame(maxWidth: 420)
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: atTop ? .top : .bottom)
    }
}
