import SwiftUI
import Security

struct EngineError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

enum Engine: String, CaseIterable, Identifiable {
    case chatApp, openAI, claude
    var id: String { rawValue }
    var title: String {
        switch self {
        case .chatApp: "App de ChatGPT"
        case .openAI: "OpenAI (API)"
        case .claude: "Claude (API)"
        }
    }
    var detail: String {
        switch self {
        case .chatApp: "Sin clave ni coste extra. Compartes una lámina con tu app de ChatGPT y traes de vuelta el resultado."
        case .openAI: "Automático, con el generador de imágenes de ChatGPT. Necesita una clave de la API, que se paga aparte de ChatGPT Plus."
        case .claude: "Automático. Claude dibuja iconos vectoriales: va muy bien para estilos planos y geométricos, no para fotorrealismo. Necesita una clave de la API, que se paga aparte de Claude Pro."
        }
    }
    var keyPage: URL? {
        switch self {
        case .chatApp: nil
        case .openAI: URL(string: "https://platform.openai.com/api-keys")
        case .claude: URL(string: "https://platform.claude.com/settings/keys")
        }
    }
}

enum Keychain {
    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "iconico", kSecAttrAccount as String: name]
    }
    static func get(_ name: String) -> String {
        var q = query(name), out: AnyObject?
        q[kSecReturnData as String] = true
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
    @discardableResult
    static func set(_ value: String, _ name: String) -> Bool {
        SecItemDelete(query(name) as CFDictionary)
        guard !value.isEmpty else { return true }
        var q = query(name)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

/// Lo que se pide a la IA.
enum Brief {
    static func icon(_ name: String, style: String, note: String, reference: Bool) -> String {
        var t = """
        Redesign the app icon shown in the first image. It belongs to the app "\(name)".

        Style requested by the user (this decides materials, colours, light and mood):
        \(style)

        """
        if !note.isEmpty { t += "\nExtra request for this icon only: \(note)\n" }
        if reference {
            t += "\nThe second image is a finished icon from the same set, for another app. Match its rendering exactly (background treatment, palette logic, stroke weight, lighting, symbol scale) but do not copy its symbol.\n"
        }
        return t + """

        Keep the original app's core symbol recognisable. One single symbol, centred, inside the middle 70% of the canvas, readable at 60 pixels.
        The output is the raw square artwork: the background must reach all four edges and corners. No rounded corners, no frame, no margin, no device, no caption, and no letters unless the original symbol is a letter.
        """
    }

    static func sheet(_ names: [String], style: String) -> String {
        let n = Sheet.columns(names.count)
        let list = names.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return """
        Te adjunto una lámina cuadrada con iconos de apps en una cuadrícula de \(n)×\(n), pegados unos a otros. Por orden, de izquierda a derecha y de arriba abajo:
        \(list)

        Genera UNA imagen cuadrada con la misma cuadrícula de \(n)×\(n), rediseñando cada icono en su misma posición con este estilo:
        \(style)

        Reglas:
        - Mismo orden, mismo tamaño y mismas posiciones. Todas las celdas son cuadradas e iguales y llegan hasta el borde de la imagen.
        - El fondo de cada icono llena su celda entera: sin esquinas redondeadas, sin marcos, sin separación entre celdas y sin sombras fuera.
        - Todos deben parecer del mismo juego: mismo material, luz, grosor y escala.
        - El símbolo de cada app debe seguir reconociéndose, centrado y ocupando como mucho el 70 % de su celda.
        - Sin nombres ni textos. Si sobran celdas, déjalas en blanco.
        """
    }
}

enum API {
    static let openAIModels = ["gpt-image-2.6-flare", "gpt-image-2.6-sunburst"]
    static let claudeModel = "claude-opus-5-6"

    private static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 300
        c.timeoutIntervalForResource = 600
        return URLSession(configuration: c)
    }()

    private static func send(_ request: URLRequest) async throws -> Data {
        var wait = 4.0
        for attempt in 1... {
            let (data, response) = try await session.data(for: request)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if status == 200 { return data }
            struct Body: Decodable { struct E: Decodable { let message: String?; let code: String? }; let error: E? }
            let error = (try? JSONDecoder().decode(Body.self, from: data))?.error
            // Sin saldo también llega como 429, y ahí esperar no sirve de nada.
            let retry = (status == 429 && error?.code != "insufficient_quota") || status >= 500
            if retry && attempt < 4 {
                try await Task.sleep(for: .seconds(Double(http?.value(forHTTPHeaderField: "retry-after") ?? "") ?? wait))
                wait *= 2
                continue
            }
            let message = error?.message ?? "Error \(status)"
            switch status {
            case 401: throw EngineError("La clave no es válida. Revísala en Ajustes.\n\(message)")
            default: throw EngineError(message)
            }
        }
        throw CancellationError()
    }

    static func openAI(key: String, model: String, quality: String, prompt: String, images: [Data]) async throws -> UIImage {
        let boundary = "iconico-" + UUID().uuidString
        var body = Data()
        func add(_ s: String) { body.append(Data(s.utf8)) }
        for (name, value) in [("model", model), ("prompt", prompt), ("size", "1024x1024"), ("quality", quality),
                              ("background", "opaque"), ("output_format", "png"), ("n", "1")] {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        for (i, data) in images.enumerated() {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"image[]\"; filename=\"\(i).png\"\r\nContent-Type: image/png\r\n\r\n")
            body.append(data)
            add("\r\n")
        }
        add("--\(boundary)--\r\n")
        var r = URLRequest(url: URL(string: "https://api.openai.com/v1/images/edits")!)
        r.httpMethod = "POST"
        r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        r.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        r.httpBody = body
        struct Out: Decodable { struct D: Decodable { let b64_json: String? }; let data: [D] }
        let out = try JSONDecoder().decode(Out.self, from: await send(r))
        guard let b64 = out.data.first?.b64_json, let d = Data(base64Encoded: b64), let image = UIImage(data: d) else {
            throw EngineError("OpenAI no ha devuelto ninguna imagen.")
        }
        return image
    }

    static func claude(key: String, prompt: String, images: [Data]) async throws -> UIImage {
        let ask = prompt + """


        Draw it as a single self-contained SVG with viewBox="0 0 1024 1024", starting with a <rect> that fills the whole canvas. Use gradients, masks and filters where the style calls for them. No <text>, no <image>, no scripts, no external references. Reply with the SVG only.
        """
        let content: [[String: Any]] = images.map {
            ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": $0.base64EncodedString()]]
        } + [["type": "text", "text": ask]]
        var r = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        r.httpMethod = "POST"
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        r.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: [
            "model": claudeModel, "max_tokens": 16000, "fallbacks": "default",
            "output_config": ["effort": "medium"],
            "messages": [["role": "user", "content": content]],
        ] as [String: Any])
        struct Out: Decodable { struct B: Decodable { let type: String; let text: String? }; let content: [B]; let stop_reason: String? }
        let out = try JSONDecoder().decode(Out.self, from: await send(r))
        if out.stop_reason == "refusal" { throw EngineError("Claude ha rechazado este diseño. Prueba a describirlo de otra forma.") }
        let text = out.content.compactMap { $0.type == "text" ? $0.text : nil }.joined()
        guard let a = text.range(of: "<svg"), let b = text.range(of: "</svg>", options: .backwards), a.lowerBound < b.lowerBound else {
            throw EngineError(out.stop_reason == "max_tokens" ? "El dibujo era demasiado complejo. Prueba con un estilo más sencillo." : "Claude no ha devuelto ningún icono.")
        }
        return try await SVGRenderer.image(String(text[a.lowerBound..<b.upperBound]))
    }
}
