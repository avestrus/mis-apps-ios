import Network
import UIKit

/// Qué se escribe en el perfil para que el icono abra la app.
enum OpenMode: String, CaseIterable, Identifiable {
    case direct, fullScreen, bundle
    var id: String { rawValue }
    var title: String {
        switch self {
        case .direct: "Enlace directo"
        case .fullScreen: "Pantalla completa"
        case .bundle: "Por identificador"
        }
    }
}

enum Profile {
    static func data(_ items: [(AppItem, UIImage)], mode: OpenMode, test: Bool = false) throws -> Data {
        let base = "com.avestrus.iconico." + (test ? "prueba" : "iconos")
        let clips: [[String: Any]] = items.compactMap { item, image in
            guard let png = image.squared(360).pngData() else { return nil }
            var clip: [String: Any] = [
                "PayloadType": "com.apple.webClip.managed",
                "PayloadVersion": 1,
                "PayloadIdentifier": base + "." + item.uuid.uuidString,
                "PayloadUUID": test ? UUID().uuidString : item.uuid.uuidString,
                "PayloadDisplayName": item.label,
                "Label": test ? "Prueba" : item.label,
                "URL": item.url.isEmpty ? "https://apps.apple.com/" : item.url,
                "Icon": png,
                "IsRemovable": true,
                "Precomposed": true,
                "FullScreen": mode != .direct,
            ]
            if mode != .direct { clip["IgnoreManifestScope"] = true }
            if mode == .bundle { clip["TargetApplicationBundleIdentifier"] = item.id }
            return clip
        }
        return try PropertyListSerialization.data(fromPropertyList: [
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": base,
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": test ? "Prueba de Icónico" : "Iconos de Icónico",
            "PayloadDescription": "Añade \(clips.count) iconos a la pantalla de inicio. No cambia ningún otro ajuste. Al eliminar el perfil, desaparecen.",
            "PayloadOrganization": "Icónico",
            "PayloadRemovalDisallowed": false,
            "PayloadContent": clips,
        ] as [String: Any], format: .xml, options: 0)
    }

    static func file(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Iconos.mobileconfig")
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// iOS solo instala perfiles que lleguen por Safari o Archivos, así que la app
/// sirve el suyo a Safari sin que salga del iPhone.
@MainActor
final class ProfileServer {
    static let shared = ProfileServer()
    private var listener: NWListener?
    private var background = UIBackgroundTaskIdentifier.invalid

    func serve(_ profile: Data) async throws -> URL {
        stop()
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let l = try NWListener(using: params)
        l.newConnectionHandler = { Self.answer($0, profile: profile) }
        listener = l
        let port: UInt16 = try await withCheckedThrowingContinuation { c in
            var waiting: CheckedContinuation<UInt16, Error>? = c
            l.stateUpdateHandler = { state in
                switch state {
                case .ready: waiting?.resume(returning: l.port?.rawValue ?? 0); waiting = nil
                case .failed(let e): waiting?.resume(throwing: e); waiting = nil
                case .cancelled: waiting?.resume(throwing: CancellationError()); waiting = nil
                default: break
                }
            }
            l.start(queue: .main)
        }
        // Al abrir Safari la app pasa a segundo plano: se pide tiempo para poder responder.
        background = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.stop() }
        }
        return URL(string: "http://127.0.0.1:\(port)/")!
    }

    func stop() {
        listener?.cancel()
        listener = nil
        if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
        background = .invalid
    }

    nonisolated private static func answer(_ connection: NWConnection, profile: Data) {
        connection.start(queue: .main)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { data, _, _, _ in
            let line = String(decoding: data ?? Data(), as: UTF8.self).prefix { $0 != "\r\n" && $0 != "\n" }
            let path = line.split(separator: " ").dropFirst().first ?? "/"
            let status: String, type: String, body: Data
            switch path {
            case "/": (status, type, body) = ("200 OK", "text/html; charset=utf-8", Data(page.utf8))
            case "/iconos.mobileconfig": (status, type, body) = ("200 OK", "application/x-apple-aspen-config", profile)
            default: (status, type, body) = ("404 Not Found", "text/plain", Data())
            }
            var out = Data("HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8)
            out.append(body)
            connection.send(content: out, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    nonisolated private static let page = """
    <!doctype html><html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
    <meta http-equiv="refresh" content="0.4;url=/iconos.mobileconfig"><title>Icónico</title>
    <style>:root{color-scheme:light dark}body{font:17px/1.5 -apple-system;max-width:30em;margin:12vh auto;padding:0 24px}h1{font-size:28px;line-height:1.2}
    a{display:block;text-align:center;background:#e8472b;color:#fff;padding:14px;border-radius:14px;text-decoration:none;font-weight:600;margin-top:28px}</style>
    <h1>Pulsa «Permitir»</h1><p>Después abre <b>Ajustes</b>, entra en <b>Perfil descargado</b> y toca <b>Instalar</b>.</p>
    <a href="/iconos.mobileconfig">Descargar otra vez</a></html>
    """
}
