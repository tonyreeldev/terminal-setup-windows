import SwiftUI
import WebKit

/// Galería de temas: una sola WKWebView con todas las tarjetas.
/// Al hacer clic en una tarjeta avisa a Swift con el nombre del tema.
struct GalleryWebView: NSViewRepresentable {
    let html: String
    let search: String
    @Binding var selected: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(context.coordinator, name: "select")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = context.coordinator
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if c.loadedHTML != html {
            c.loadedHTML = html
            c.ready = false
            web.loadHTMLString(html, baseURL: nil)
            return
        }
        guard c.ready else { return }
        if c.appliedSearch != search { c.applySearch(web) }
        if c.markedSelection != selected { c.applySelection(web) }
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: GalleryWebView
        var loadedHTML = ""
        var ready = false
        var appliedSearch: String?
        var markedSelection: String?

        init(_ parent: GalleryWebView) { self.parent = parent }

        private func js(_ s: String) -> String {
            let data = try? JSONSerialization.data(withJSONObject: [s])
            let arr = data.flatMap { String(data: $0, encoding: .utf8) } ?? "[\"\"]"
            return String(arr.dropFirst().dropLast())   // "texto" escapado
        }

        func applySearch(_ web: WKWebView) {
            appliedSearch = parent.search
            web.evaluateJavaScript("filter(\(js(parent.search)))")
        }

        func applySelection(_ web: WKWebView) {
            markedSelection = parent.selected
            web.evaluateJavaScript("mark(\(js(parent.selected ?? "")))")
        }

        func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            applySearch(web)
            applySelection(web)
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let name = message.body as? String else { return }
            markedSelection = name
            parent.selected = name
        }
    }
}

/// Sin desplazamiento propio: la rueda mueve la página que la contiene.
final class StaticWebView: WKWebView {
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }
}

/// Vista previa grande del tema elegido.
struct PreviewWebView: NSViewRepresentable {
    let html: String

    func makeNSView(context: Context) -> WKWebView {
        let web = StaticWebView()
        web.setValue(false, forKey: "drawsBackground")
        return web
    }

    func updateNSView(_ web: WKWebView, context: Context) {
        if context.coordinator.loaded != html {
            context.coordinator.loaded = html
            web.loadHTMLString(html, baseURL: nil)
        }
    }

    func makeCoordinator() -> Holder { Holder() }
    final class Holder { var loaded = "" }
}
