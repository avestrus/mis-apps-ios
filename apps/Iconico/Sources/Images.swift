import SwiftUI
import WebKit

extension UIImage {
    /// Cuadrado opaco en sRGB, recortado para llenar. `inset` quita ese tanto por uno de cada borde.
    func squared(_ side: CGFloat, inset: CGFloat = 0) -> UIImage {
        Canvas.draw(CGSize(width: side, height: side)) { _ in
            let visible = side / (1 - 2 * min(max(inset, 0), 0.4))
            let scale = max(visible / size.width, visible / size.height)
            let w = size.width * scale, h = size.height * scale
            draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
    }

    func cropped(_ r: CGRect) -> UIImage {
        Canvas.draw(r.size) { _ in draw(in: CGRect(x: -r.minX, y: -r.minY, width: size.width, height: size.height)) }
    }
}

enum Canvas {
    static func draw(_ size: CGSize, _ body: (CGContext) -> Void) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        f.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: f).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            body(c.cgContext)
        }
    }

    /// Icono provisional para las apps cuyo original no se puede descargar.
    static func placeholder(symbol: String?, name: String) -> UIImage {
        draw(CGSize(width: 512, height: 512)) { ctx in
            UIColor(white: 0.16, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 512, height: 512))
            let conf = UIImage.SymbolConfiguration(pointSize: 230, weight: .medium)
            if let symbol, let s = UIImage(systemName: symbol, withConfiguration: conf)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                s.draw(at: CGPoint(x: 256 - s.size.width / 2, y: 256 - s.size.height / 2))
            } else {
                let text = NSAttributedString(string: String(name.prefix(1)).uppercased(),
                                              attributes: [.font: UIFont.systemFont(ofSize: 280, weight: .semibold), .foregroundColor: UIColor.white])
                let s = text.size()
                text.draw(at: CGPoint(x: 256 - s.width / 2, y: 256 - s.height / 2))
            }
        }
    }
}

/// Lámina con varios iconos en cuadrícula, para pedir el diseño en la app de ChatGPT.
enum Sheet {
    static let perSheet = 9

    static func columns(_ count: Int) -> Int { count <= 1 ? 1 : count <= 4 ? 2 : 3 }

    private static func cell(_ i: Int, columns: Int, side: CGFloat) -> CGRect {
        let s = side / CGFloat(columns)
        return CGRect(x: CGFloat(i % columns) * s, y: CGFloat(i / columns) * s, width: s, height: s)
    }

    static func compose(_ images: [UIImage]) -> UIImage {
        let n = columns(images.count)
        return Canvas.draw(CGSize(width: 1536, height: 1536)) { _ in
            for (i, image) in images.enumerated() { image.draw(in: cell(i, columns: n, side: 1536)) }
        }
    }

    static func slice(_ sheet: UIImage, count: Int, inset: CGFloat) -> [UIImage] {
        let whole = sheet.squared(1536), n = columns(count)
        return (0..<count).map { whole.cropped(cell($0, columns: n, side: 1536)).squared(512, inset: inset) }
    }
}

/// Convierte un SVG en imagen con WebKit, sin scripts ni acceso a la red.
@MainActor
final class SVGRenderer: NSObject, WKNavigationDelegate {
    private var done: CheckedContinuation<Void, Error>?

    static func image(_ svg: String) async throws -> UIImage { try await SVGRenderer().render(svg) }

    private func render(_ svg: String) async throws -> UIImage {
        let conf = WKWebViewConfiguration()
        conf.defaultWebpagePreferences.allowsContentJavaScript = false
        conf.websiteDataStore = .nonPersistent()
        let frame = CGRect(x: 0, y: 0, width: 512, height: 512)
        let web = WKWebView(frame: frame, configuration: conf)
        web.navigationDelegate = self
        web.scrollView.contentInsetAdjustmentBehavior = .never
        // Fuera de una ventana WebKit puede no llegar a pintar: se pone detrás de todo.
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
        window?.insertSubview(web, at: 0)
        defer { web.removeFromSuperview() }
        let html = """
        <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:">
        <meta name="viewport" content="width=512,initial-scale=1"><style>*{margin:0}svg{display:block;width:512px;height:512px}</style>\(svg)
        """
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            done = c
            web.loadHTMLString(html, baseURL: nil)
        }
        let snap = WKSnapshotConfiguration()
        snap.rect = frame
        snap.afterScreenUpdates = true
        return try await web.takeSnapshot(configuration: snap).squared(512)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finish(EngineError("No se ha podido dibujar el icono.")) }

    private func finish(_ error: Error?) {
        if let error { done?.resume(throwing: error) } else { done?.resume() }
        done = nil
    }
}
