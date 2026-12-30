import SwiftUI
import UIKit

// MARK: - Color

struct RGBA: Codable, Hashable {
    var r, g, b, a: Double

    init(_ hex: UInt32, _ alpha: Double = 1) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
        a = alpha
    }

    init(_ color: UIColor) {
        var (r, g, b, a) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        (self.r, self.g, self.b, self.a) = (Double(r), Double(g), Double(b), Double(a))
    }

    init(_ color: Color) { self.init(UIColor(color)) }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: a) }
    /// Texto legible sobre este color.
    var ink: Color { 0.299 * r + 0.587 * g + 0.114 * b > 0.66 ? RGBA(0x111214).color : .white }
    var isDark: Bool { 0.299 * r + 0.587 * g + 0.114 * b < 0.5 }
}

// MARK: - Paleta

struct Palette: Codable, Hashable {
    var background: RGBA
    var background2: RGBA
    var text: RGBA
    var secondary: RGBA
    var card: RGBA
    var selection: RGBA
    var selectionText: RGBA
    var today: RGBA
    var saturday: RGBA
    var sunday: RGBA
    var holiday: RGBA

    init(_ background: UInt32, _ text: UInt32, _ secondary: UInt32, _ card: UInt32,
         selection: UInt32, on: UInt32, red: UInt32 = 0xD9534F, second: UInt32? = nil) {
        self.background = RGBA(background)
        self.background2 = RGBA(second ?? card)
        self.text = RGBA(text)
        self.secondary = RGBA(secondary)
        self.card = RGBA(card)
        self.selection = RGBA(selection)
        self.selectionText = RGBA(on)
        self.today = RGBA(selection, 0.18)
        self.saturday = RGBA(secondary)
        self.sunday = RGBA(red)
        self.holiday = RGBA(red)
    }
}

struct Theme: Identifiable {
    let name: String
    let palette: Palette
    var id: String { name }

    static let all: [Theme] = [
        .init(name: "Dual", palette: Palette(0xF4F1EA, 0x111214, 0x8A867D, 0xE7E2D7, selection: 0x111214, on: 0xF4F1EA)),
        .init(name: "Dual noche", palette: Palette(0x111214, 0xF4F1EA, 0x8A867D, 0x212226, selection: 0xF4F1EA, on: 0x111214, red: 0xFF6B61)),
        .init(name: "Claro", palette: Palette(0xFFFFFF, 0x1C1C1E, 0x8E8E93, 0xF2F2F5, selection: 0x2B2B2D, on: 0xFFFFFF)),
        .init(name: "Oscuro", palette: Palette(0x1C1C1E, 0xF5F5F7, 0x8E8E93, 0x2C2C2E, selection: 0xF5F5F7, on: 0x1C1C1E, red: 0xFF6961)),
        .init(name: "Negro", palette: Palette(0x000000, 0xFFFFFF, 0x7C7C80, 0x161618, selection: 0xFFFFFF, on: 0x000000, red: 0xFF5A52)),
        .init(name: "Crema", palette: Palette(0xFDF6E3, 0x4A3728, 0xA08F78, 0xF4EAD0, selection: 0x4A3728, on: 0xFDF6E3, red: 0xC8553D)),
        .init(name: "Lavanda", palette: Palette(0xEFEBFA, 0x3D3557, 0x9489B5, 0xE2DBF4, selection: 0x6F5BA7, on: 0xFFFFFF, red: 0xD1495B)),
        .init(name: "Café", palette: Palette(0x3A2E25, 0xF1E6D8, 0xA8937E, 0x4A3C31, selection: 0xF1E6D8, on: 0x3A2E25, red: 0xE98A6D)),
        .init(name: "Medianoche", palette: Palette(0x1B2350, 0xEEF0FF, 0x8D97CC, 0x273067, selection: 0xF6E7B0, on: 0x1B2350, red: 0xFF8C94)),
        .init(name: "Bosque", palette: Palette(0x21443A, 0xEDF5EF, 0x8DB3A3, 0x2D5548, selection: 0xEDE3C8, on: 0x21443A, red: 0xF29C87)),
        .init(name: "Menta", palette: Palette(0xE9F7F1, 0x1F4D40, 0x7BA897, 0xD6EFE4, selection: 0x2E8B6F, on: 0xFFFFFF)),
        .init(name: "Cielo", palette: Palette(0xEAF4FD, 0x1D3F5E, 0x7F9FBC, 0xD6E9FA, selection: 0x2F7FC1, on: 0xFFFFFF)),
        .init(name: "Rosa", palette: Palette(0xFDEFF2, 0x5C2A38, 0xC08D9B, 0xFADDE4, selection: 0xD8567A, on: 0xFFFFFF, red: 0xC2264E)),
        .init(name: "Melocotón", palette: Palette(0xFFF1E8, 0x5B3421, 0xC39A84, 0xFFE1CF, selection: 0xEE8354, on: 0xFFFFFF, red: 0xC9402B)),
        .init(name: "Limón", palette: Palette(0xFFFBE0, 0x4C450F, 0xA79F62, 0xFBF3B9, selection: 0xE0B400, on: 0x2F2A00)),
        .init(name: "Arena", palette: Palette(0xEFE7DA, 0x3F382D, 0x978B78, 0xE3D8C6, selection: 0x8A6F4D, on: 0xFFFFFF, red: 0xB5442E)),
        .init(name: "Grafito", palette: Palette(0x3A3D42, 0xF0F1F3, 0x9CA1A9, 0x484C52, selection: 0x8FD3FF, on: 0x1E2125, red: 0xFF8A80)),
        .init(name: "Océano", palette: Palette(0x0E3B4B, 0xE6F6FA, 0x7FB0BF, 0x174C5F, selection: 0x4FD1C5, on: 0x0E3B4B, red: 0xFF9A8B, second: 0x071F33)),
        .init(name: "Atardecer", palette: Palette(0xFF9A76, 0x3B1525, 0x8F4B4E, 0xFFB596, selection: 0x3B1525, on: 0xFFE3D6, red: 0xA3123A, second: 0xF76C8A)),
        .init(name: "Aurora", palette: Palette(0x2B1B4D, 0xF4EEFF, 0xA796D0, 0x3A2866, selection: 0x7CF5C4, on: 0x1C1036, red: 0xFF85A8, second: 0x0F4C5C)),
        .init(name: "Vino", palette: Palette(0x4A1726, 0xFBECEF, 0xC08995, 0x5E2233, selection: 0xF3C7A5, on: 0x4A1726, red: 0xFFA08A)),
        .init(name: "Terminal", palette: Palette(0x0A0F0A, 0x5CFF7A, 0x2F8F45, 0x111A11, selection: 0x5CFF7A, on: 0x0A0F0A, red: 0xFFD24A)),
        .init(name: "Oliva", palette: Palette(0x4B5238, 0xF3F1E1, 0xB2B490, 0x596145, selection: 0xE4C76B, on: 0x34391F, red: 0xFFAE8C)),
        .init(name: "Papel", palette: Palette(0xF7F5F0, 0x222222, 0x9A968C, 0xECE8DF, selection: 0xC0392B, on: 0xFFFFFF, red: 0xC0392B)),
        .init(name: "Neón", palette: Palette(0x12071F, 0xF8E9FF, 0x9B6FC0, 0x210F36, selection: 0xFF2FB9, on: 0xFFFFFF, red: 0x27F0FF, second: 0x2A0B4A)),
        .init(name: "Niebla", palette: Palette(0xE4E8EC, 0x2C363F, 0x8896A3, 0xD5DCE2, selection: 0x51697F, on: 0xFFFFFF)),
    ]
    static func named(_ name: String) -> Palette { (all.first { $0.name == name } ?? all[0]).palette }
}

// MARK: - Opciones

protocol Option: RawRepresentable, CaseIterable, Codable, Hashable, Identifiable where RawValue == String {
    var name: String { get }
}
extension Option {
    var id: String { rawValue }
    var label: String { L(name) }
}

/// Texto traducido al idioma del iPhone.
func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

enum BackgroundKind: String, Option {
    case solid, gradient, image
    var name: String { switch self { case .solid: "Color"; case .gradient: "Degradado"; case .image: "Foto" } }
}

enum FontKind: String, Option {
    case standard, rounded, serif, monospaced
    var name: String {
        switch self { case .standard: "Sistema"; case .rounded: "Redondeada"; case .serif: "Con serifa"; case .monospaced: "Monoespaciada" }
    }
    var design: Font.Design {
        switch self { case .standard: .default; case .rounded: .rounded; case .serif: .serif; case .monospaced: .monospaced }
    }
}

enum TitleFormat: String, Option {
    case short, full, fullYear, numeric
    var name: String { switch self { case .short: "Mar"; case .full: "Marzo"; case .fullYear: "Marzo 2027"; case .numeric: "03 / 2027" } }
    var template: String { switch self { case .short: "LLL"; case .full: "LLLL"; case .fullYear: "LLLL yyyy"; case .numeric: "MM / yyyy" } }
}

enum TitleAlignment: String, Option {
    case leading, center, trailing
    var name: String { switch self { case .leading: "Izquierda"; case .center: "Centro"; case .trailing: "Derecha" } }
    var alignment: Alignment { switch self { case .leading: .leading; case .center: .center; case .trailing: .trailing } }
}

enum MarkShape: String, Option {
    case dual, cell, square, circle, outline, none
    var name: String {
        switch self {
        case .dual: "Dos tonos"; case .cell: "Bloque entero"; case .square: "Cuadrado"; case .circle: "Círculo"
        case .outline: "Contorno"; case .none: "Solo texto"
        }
    }
}

enum EventDisplay: String, Option {
    case titles, dots, underline, none
    var name: String { switch self { case .titles: "Títulos"; case .dots: "Puntos"; case .underline: "Subrayado"; case .none: "Ocultar" } }
}

enum RailMode: String, Option {
    case minimal, structured, hidden
    var name: String { switch self { case .minimal: "Minimalista"; case .structured: "Cápsulas"; case .hidden: "Oculto" } }
}

enum ClosedDayView: String, Option {
    case cards, structured
    var name: String { switch self { case .cards: "Horas"; case .structured: "Ruta" } }
}

enum OpenDayView: String, Option {
    case hours, structured
    var name: String { switch self { case .hours: "Horas"; case .structured: "Ruta" } }
}

/// Márgenes de la app en una de las dos pantallas del iPhone Duo.
struct ScreenLayout: Codable, Hashable {
    var top = 0.0
    var side = 20.0
    /// Parte de la altura que ocupa el calendario.
    var split = 0.62
    var dayTop = 14.0
    var railTop = 0.0
    var railBottom = 0.0
    var railShift = 0.0

    static let closedDefault = ScreenLayout(top: -47, side: 20, split: 0.5835, dayTop: 14, railTop: -34, railBottom: -15.4, railShift: 4.9)
    static let openDefault = ScreenLayout(top: 8, side: 27.3, split: 0.5592, dayTop: 25.5, railTop: -30.8, railBottom: -11.5, railShift: 4.7)
}

// MARK: - Estilo

struct CalendarStyle: Codable, Hashable, Identifiable {
    var id = UUID()
    var name = "Mi estilo"

    var palette = Theme.named("Dual")
    var useDarkPalette = true
    var darkPalette = Theme.named("Dual noche")

    var backgroundKind = BackgroundKind.solid
    var gradientAngle = 135.0
    var imageFile = ""
    var imageDim = 0.25
    var imageBlur = 0.0

    var fontKind = FontKind.standard
    var fontFamily = ""
    var titleWeight = 2
    var numberWeight = 5
    var eventWeight = 3
    var titleScale = 1.0
    var weekdayScale = 1.0
    var numberScale = 1.0
    var eventScale = 1.0

    var titleFormat = TitleFormat.short
    var titleUppercase = true
    /// Mes en trazo grueso y año en fino, como las dos mitades del icono.
    var titleYear = true
    var titleAlignment = TitleAlignment.leading
    var weekdayLetters = 1

    var markShape = MarkShape.dual
    var cornerRadius = 4.0
    var gridLines = false
    var weekNumbers = false
    var adjacentDays = true
    var dimAdjacent = false
    var highlightSaturday = true
    var highlightSunday = true
    var highlightHolidays = true
    var firstWeekday = 0

    var eventDisplay = EventDisplay.titles
    var eventFill = true
    var dimPast = true
    var dimSideMonths = false
    var padding = 14.0

    // Pantalla de la app, con valores propios para el iPhone cerrado y abierto.
    var closed = ScreenLayout.closedDefault
    var open = ScreenLayout.openDefault

    var dayViewClosed = ClosedDayView.cards
    var dayViewOpen = OpenDayView.hours

    var railMode = RailMode.minimal
    var railFullDay = true
    var railHours = true
    var railIconSize = 27.0
    var railTextScale = 1.0
    var railLineWidth = 1.0
    var railAutoColor = true
    var railColor = RGBA(0xFFFFFF)

    func palette(_ scheme: ColorScheme) -> Palette {
        useDarkPalette && scheme == .dark ? darkPalette : palette
    }

    /// Blanco sobre fondos de color y el color del texto sobre fondos muy claros.
    func railTint(_ p: Palette) -> Color {
        guard railAutoColor else { return railColor.color }
        func light(_ c: RGBA) -> Double { 0.299 * c.r + 0.587 * c.g + 0.114 * c.b }
        let value = backgroundKind == .gradient ? (light(p.background) + light(p.background2)) / 2 : light(p.background)
        return value > 0.82 ? p.text.color : .white
    }

    /// Título del mes en dos tonos.
    func titleText(for month: Date, size: Double, palette p: Palette) -> Text {
        let main = Text(title(for: month)).font(font(size, titleWeight)).foregroundStyle(p.text.color)
        guard titleYear, [.short, .full].contains(titleFormat) else { return main }
        let f = DateFormatter()
        f.dateFormat = "yy"
        let year = Text(f.string(from: month)).font(font(size, 1)).foregroundStyle(p.secondary.color)
        return Text("\(main)\u{2009}\(year)")
    }

    static let weights: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
    static let weightNames = ["Ultrafina", "Muy fina", "Fina", "Normal", "Media", "Seminegrita", "Negrita", "Pesada", "Negra"]

    func font(_ size: Double, _ weight: Int) -> Font {
        let w = Self.weights[min(max(weight, 0), Self.weights.count - 1)]
        if !fontFamily.isEmpty { return .custom(fontFamily, fixedSize: size).weight(w) }
        return .system(size: size, weight: w, design: fontKind.design)
    }

    var calendar: Calendar {
        var c = Calendar.current
        if firstWeekday > 0 { c.firstWeekday = firstWeekday }
        return c
    }

    func title(for month: Date) -> String {
        let f = DateFormatter()
        f.locale = .current
        f.dateFormat = titleFormat.template
        let s = f.string(from: month)
        return titleUppercase ? s.uppercased() : s.prefix(1).uppercased() + s.dropFirst()
    }

    /// Estilos de fábrica: uno para la app y otro para el widget de tres meses.
    static var appDefault: CalendarStyle {
        var s = CalendarStyle()
        s.id = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        s.name = "DUAL"
        s.backgroundKind = .gradient
        s.gradientAngle = 193.7
        s.fontKind = .rounded
        s.titleWeight = 7
        s.titleScale = 2
        s.weekdayScale = 1.497
        s.numberScale = 1.008
        s.eventScale = 0.805
        s.railMode = .structured
        s.railFullDay = false
        s.railIconSize = 30.1
        s.railLineWidth = 2.2
        s.railTextScale = 0.938
        return s
    }
    static var widgetDefault: CalendarStyle {
        var s = CalendarStyle()
        s.id = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        s.name = "Widget"
        s.titleFormat = .full
        s.titleWeight = 5
        s.markShape = .square
        s.adjacentDays = false
        s.padding = 16
        return s
    }
}

struct StyleBackground: View {
    let style: CalendarStyle
    let palette: Palette

    var body: some View {
        switch style.backgroundKind {
        case .solid:
            palette.background.color
        case .gradient:
            let a = style.gradientAngle * .pi / 180
            let dx = sin(a) / 2, dy = -cos(a) / 2
            LinearGradient(colors: [palette.background.color, palette.background2.color],
                           startPoint: UnitPoint(x: 0.5 - dx, y: 0.5 - dy),
                           endPoint: UnitPoint(x: 0.5 + dx, y: 0.5 + dy))
        case .image:
            palette.background.color.overlay {
                if let image = SharedStore.image(style.imageFile) {
                    Image(uiImage: image).resizable().scaledToFill()
                        .blur(radius: style.imageBlur, opaque: true)
                        .overlay(palette.background.color.opacity(style.imageDim))
                }
            }
            .clipped()
        }
    }
}
