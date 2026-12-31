import SwiftUI

/// Una app elegida por el usuario. El `id` es su identificador de paquete.
struct AppItem: Codable, Identifiable, Hashable {
    var id: String
    /// Nombre real de la app: es lo que se le dice a la IA.
    var name: String
    /// Texto que se verá bajo el icono en la pantalla de inicio.
    var label: String
    /// Dirección que abre la app. Vacía si todavía no se conoce.
    var url: String = ""
    var symbol: String?
    var artworkURL: String?
    /// Diseño con el que se hizo el icono actual.
    var styleUsed: String?
    /// Fijo por app: así, al reinstalar el perfil, el icono se actualiza en vez de duplicarse.
    var uuid = UUID()
}

struct CatalogApp: Identifiable, Hashable {
    let id: String
    let name: String
    let scheme: String
    var symbol: String?

    var url: String { scheme.contains(":") ? scheme : scheme + "://" }
    var item: AppItem { AppItem(id: id, name: name, label: name, url: url, symbol: symbol) }
}

enum Catalog {
    static let apple: [CatalogApp] = [
        .init(id: "com.apple.mobilephone", name: "Teléfono", scheme: "mobilephone", symbol: "phone.fill"),
        .init(id: "com.apple.MobileSMS", name: "Mensajes", scheme: "messages", symbol: "message.fill"),
        .init(id: "com.apple.mobilesafari", name: "Safari", scheme: "x-web-search", symbol: "safari.fill"),
        .init(id: "com.apple.camera", name: "Cámara", scheme: "camera", symbol: "camera.fill"),
        .init(id: "com.apple.mobileslideshow", name: "Fotos", scheme: "photos-redirect", symbol: "photo.on.rectangle.angled"),
        .init(id: "com.apple.mobilemail", name: "Mail", scheme: "message", symbol: "envelope.fill"),
        .init(id: "com.apple.mobilecal", name: "Calendario", scheme: "calshow", symbol: "calendar"),
        .init(id: "com.apple.mobilenotes", name: "Notas", scheme: "mobilenotes", symbol: "note.text"),
        .init(id: "com.apple.reminders", name: "Recordatorios", scheme: "x-apple-reminderkit", symbol: "list.bullet"),
        .init(id: "com.apple.mobiletimer", name: "Reloj", scheme: "clock-alarm", symbol: "clock.fill"),
        .init(id: "com.apple.weather", name: "Tiempo", scheme: "weather", symbol: "cloud.sun.fill"),
        .init(id: "com.apple.Maps", name: "Mapas", scheme: "maps", symbol: "map.fill"),
        .init(id: "com.apple.Music", name: "Música", scheme: "music", symbol: "music.note"),
        .init(id: "com.apple.calculator", name: "Calculadora", scheme: "calc", symbol: "plus.forwardslash.minus"),
        .init(id: "com.apple.Preferences", name: "Ajustes", scheme: "App-prefs:", symbol: "gearshape.fill"),
        .init(id: "com.apple.AppStore", name: "App Store", scheme: "itms-apps", symbol: "bag.fill"),
        .init(id: "com.apple.DocumentsApp", name: "Archivos", scheme: "shareddocuments", symbol: "folder.fill"),
        .init(id: "com.apple.Health", name: "Salud", scheme: "x-apple-health", symbol: "heart.fill"),
        .init(id: "com.apple.Passbook", name: "Cartera", scheme: "shoebox", symbol: "wallet.pass.fill"),
        .init(id: "com.apple.facetime", name: "FaceTime", scheme: "facetime", symbol: "video.fill"),
        .init(id: "com.apple.findmy", name: "Buscar", scheme: "findmy", symbol: "location.circle.fill"),
        .init(id: "com.apple.Home", name: "Casa", scheme: "com.apple.home", symbol: "house.fill"),
        .init(id: "com.apple.podcasts", name: "Podcasts", scheme: "podcasts", symbol: "antenna.radiowaves.left.and.right"),
        .init(id: "com.apple.iBooks", name: "Libros", scheme: "ibooks", symbol: "book.fill"),
        .init(id: "com.apple.tv", name: "TV", scheme: "videos", symbol: "tv.fill"),
        .init(id: "com.apple.shortcuts", name: "Atajos", scheme: "shortcuts", symbol: "square.stack.3d.up.fill"),
        .init(id: "com.apple.MobileAddressBook", name: "Contactos", scheme: "contacts", symbol: "person.crop.circle.fill"),
        .init(id: "com.apple.VoiceMemos", name: "Notas de Voz", scheme: "voicememos", symbol: "waveform"),
        .init(id: "com.apple.stocks", name: "Bolsa", scheme: "stocks", symbol: "chart.line.uptrend.xyaxis"),
        .init(id: "com.apple.Fitness", name: "Fitness", scheme: "fitnessapp", symbol: "figure.run"),
        .init(id: "com.apple.freeform", name: "Freeform", scheme: "freeform", symbol: "scribble.variable"),
        .init(id: "com.apple.Bridge", name: "Watch", scheme: "itms-watchs", symbol: "applewatch"),
    ]

    /// Apps de terceros con enlace conocido. Sus esquemas están también en
    /// LSApplicationQueriesSchemes (project.yml), que iOS limita a 50.
    static let popular: [CatalogApp] = [
        .init(id: "net.whatsapp.WhatsApp", name: "WhatsApp", scheme: "whatsapp"),
        .init(id: "com.burbn.instagram", name: "Instagram", scheme: "instagram"),
        .init(id: "com.zhiliaoapp.musically", name: "TikTok", scheme: "snssdk1233"),
        .init(id: "com.google.ios.youtube", name: "YouTube", scheme: "youtube"),
        .init(id: "com.spotify.client", name: "Spotify", scheme: "spotify"),
        .init(id: "ph.telegra.Telegraph", name: "Telegram", scheme: "tg"),
        .init(id: "com.facebook.Facebook", name: "Facebook", scheme: "fb"),
        .init(id: "com.facebook.Messenger", name: "Messenger", scheme: "fb-messenger"),
        .init(id: "com.burbn.barcelona", name: "Threads", scheme: "barcelona"),
        .init(id: "com.atebits.Tweetie2", name: "X", scheme: "twitter"),
        .init(id: "com.toyopagroup.picaboo", name: "Snapchat", scheme: "snapchat"),
        .init(id: "com.hammerandchisel.discord", name: "Discord", scheme: "discord"),
        .init(id: "com.reddit.Reddit", name: "Reddit", scheme: "reddit"),
        .init(id: "pinterest", name: "Pinterest", scheme: "pinterest"),
        .init(id: "com.linkedin.LinkedIn", name: "LinkedIn", scheme: "linkedin"),
        .init(id: "com.openai.chat", name: "ChatGPT", scheme: "chatgpt"),
        .init(id: "com.anthropic.claude", name: "Claude", scheme: "claude"),
        .init(id: "com.google.Gmail", name: "Gmail", scheme: "googlegmail"),
        .init(id: "com.google.GoogleMobile", name: "Google", scheme: "google"),
        .init(id: "com.google.chrome.ios", name: "Chrome", scheme: "googlechrome"),
        .init(id: "com.google.Maps", name: "Google Maps", scheme: "comgooglemaps"),
        .init(id: "com.google.photos", name: "Google Fotos", scheme: "googlephotos"),
        .init(id: "com.google.Drive", name: "Google Drive", scheme: "googledrive"),
        .init(id: "com.google.ios.youtubemusic", name: "YouTube Music", scheme: "youtubemusic"),
        .init(id: "com.netflix.Netflix", name: "Netflix", scheme: "nflx"),
        .init(id: "com.amazon.aiv.AIVApp", name: "Prime Video", scheme: "aiv"),
        .init(id: "com.disney.disneyplus", name: "Disney+", scheme: "disneyplus"),
        .init(id: "tv.twitch", name: "Twitch", scheme: "twitch"),
        .init(id: "com.shazam.Shazam", name: "Shazam", scheme: "shazam"),
        .init(id: "com.amazon.Amazon", name: "Amazon", scheme: "com.amazon.mobile.shopping"),
        .init(id: "com.wallapop.wallapop", name: "Wallapop", scheme: "wallapop"),
        .init(id: "com.alibaba.iAliexpress", name: "AliExpress", scheme: "aliexpress"),
        .init(id: "com.yourcompany.PPClient", name: "PayPal", scheme: "paypal"),
        .init(id: "com.revolut.revolut", name: "Revolut", scheme: "revolut"),
        .init(id: "com.ubercab.UberClient", name: "Uber", scheme: "uber"),
        .init(id: "com.waze.iphone", name: "Waze", scheme: "waze"),
        .init(id: "com.airbnb.app", name: "Airbnb", scheme: "airbnb"),
        .init(id: "com.booking.BookingApp", name: "Booking", scheme: "booking"),
        .init(id: "com.duolingo.DuolingoMobile", name: "Duolingo", scheme: "duolingo"),
        .init(id: "com.strava.stravaride", name: "Strava", scheme: "strava"),
        .init(id: "com.canva.canvaeditor", name: "Canva", scheme: "canva"),
        .init(id: "com.lemon.lvoverseas", name: "CapCut", scheme: "capcut"),
        .init(id: "notion.id", name: "Notion", scheme: "notion"),
        .init(id: "com.microsoft.Office.Outlook", name: "Outlook", scheme: "ms-outlook"),
        .init(id: "com.microsoft.skype.teams", name: "Teams", scheme: "msteams"),
        .init(id: "us.zoom.videomeetings", name: "Zoom", scheme: "zoomus"),
        .init(id: "com.roblox.robloxmobile", name: "Roblox", scheme: "roblox"),
        .init(id: "com.valvesoftware.Steam", name: "Steam", scheme: "steam"),
        .init(id: "com.SideStore.SideStore", name: "SideStore", scheme: "sidestore", symbol: "square.and.arrow.down.fill"),
        .init(id: "com.avestrus.almanaque", name: "DUAL", scheme: "almanaque", symbol: "calendar.day.timeline.left"),
    ]

    static func known(_ id: String) -> CatalogApp? { (apple + popular).first { $0.id.lowercased() == id.lowercased() } }

    /// Direcciones probables para una app que no está en la lista.
    static func guesses(for item: AppItem) -> [String] {
        let plain = item.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        let words = plain.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let parts = item.id.lowercased().split(separator: ".").map(String.init)
            .filter { !["com", "es", "net", "org", "ios", "app", "iphone", "mobile", "client", "io", "co"].contains($0) }
        var out: [String] = []
        // La palabra suelta más larga del identificador suele ser la marca.
        for c in [words.first, words.prefix(2).joined(), words.joined(), item.id.lowercased(), item.id]
            .compactMap({ $0 }) + parts.reversed() + [(words.first ?? "") + "app"] {
            guard let f = c.first, f.isASCII, f.isLetter, c.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }),
                  !out.contains(c + "://") else { continue }
            out.append(c + "://")
        }
        return out
    }
}

/// Búsqueda en el App Store y descarga de los iconos originales.
enum AppStore {
    struct Result: Decodable, Identifiable {
        let bundleId: String
        let trackName: String
        let artworkUrl512: String?
        let artworkUrl100: String?
        let sellerName: String?
        var id: String { bundleId }

        var item: AppItem {
            if let known = Catalog.known(bundleId) {
                var i = known.item
                i.artworkURL = artworkUrl512 ?? artworkUrl100
                return i
            }
            // «Glovo: comida a domicilio» → «Glovo»
            let short = trackName.components(separatedBy: CharacterSet(charactersIn: ":|–—-")).first?
                .trimmingCharacters(in: .whitespaces) ?? ""
            let name = short.isEmpty ? trackName : short
            return AppItem(id: bundleId, name: name, label: name, artworkURL: artworkUrl512 ?? artworkUrl100)
        }
    }
    private struct Response: Decodable { let results: [Result] }

    private static func get(_ path: String, _ query: [String: String]) async throws -> [Result] {
        var c = URLComponents(string: "https://itunes.apple.com/" + path)!
        c.queryItems = (query.merging(["country": Locale.current.region?.identifier ?? "ES"]) { a, _ in a })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        let (data, response) = try await URLSession.shared.data(from: c.url!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw EngineError("El App Store no responde. Prueba dentro de un momento.") }
        return try JSONDecoder().decode(Response.self, from: data).results
    }

    static func search(_ term: String) async throws -> [Result] {
        try await get("search", ["term": term, "entity": "software", "limit": "25"])
    }

    static func artwork(for item: AppItem) async -> UIImage? {
        var urls = [item.artworkURL].compactMap { $0 }
        if urls.isEmpty, let found = try? await get("lookup", ["bundleId": item.id]).first {
            urls += [found.artworkUrl512, found.artworkUrl100].compactMap { $0 }
        }
        if item.id.hasPrefix("com.apple.") {
            // Las apps del sistema que no están en el App Store (Teléfono, Cámara…).
            let file = String(item.id.lowercased().map { $0 == "." ? "_" : $0 })
            urls.append("https://raw.githubusercontent.com/petarov/apple-bundle-ids/main/dist/images/\(file).png")
        }
        for u in urls {
            guard let url = URL(string: u), let (data, r) = try? await URLSession.shared.data(from: url),
                  (r as? HTTPURLResponse)?.statusCode == 200, let image = UIImage(data: data) else { continue }
            return image
        }
        return nil
    }
}
