// App del iPhone (RASD R46, plan 7.3) compilada con xtool desde Linux. Hace lo mismo que la versión
// Expo de ../App.js: el panel web dentro de una app nativa, con sus datos guardados en el móvil,
// micrófono, cámara y ubicación, y la salud de Apple Salud (Salud.swift). Sin datos ni tokens en el código:
// el token se pone en Ajustes del panel y la app lo copia al llavero del iPhone.
import SwiftUI
import WebKit

let PANEL = URL(string: "https://davidcanovalle.github.io/panel/")!

@main
struct JornadaApp: App {
    @Environment(\.scenePhase) private var fase

    var body: some Scene {
        WindowGroup {
            Panel().task { await Salud.shared.preparar() }
        }
        .onChange(of: fase) { _, f in
            if f == .active { Task { await Salud.shared.enviar(forzar: false) } }
        }
    }
}

struct Panel: View {
    @State private var error: String?
    @State private var intento = 0

    var body: some View {
        ZStack {
            Color(red: 0xf3 / 255, green: 0xef / 255, blue: 0xfa / 255).ignoresSafeArea()
            Web(error: $error).id(intento).opacity(error == nil ? 1 : 0)
            if let error {
                VStack(spacing: 12) {
                    Text("Sin conexión con el panel").font(.title2.bold())
                    Text(error).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Reintentar") { self.error = nil; intento += 1 }
                        .buttonStyle(.borderedProminent).clipShape(Capsule())
                }.padding(24)
            }
        }
    }
}

struct Web: UIViewRepresentable {
    @Binding var error: String?

    func makeCoordinator() -> Delegado { Delegado(self) }

    func makeUIView(context: Context) -> WKWebView {
        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: conf)
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.allowsBackForwardNavigationGestures = true
        web.isOpaque = false
        web.backgroundColor = .clear
        let refresco = UIRefreshControl()
        refresco.addTarget(context.coordinator, action: #selector(Delegado.recargar(_:)), for: .valueChanged)
        web.scrollView.refreshControl = refresco
        // como cacheMode LOAD_CACHE_ELSE_NETWORK de la versión Expo: abre aunque no haya conexión
        web.load(URLRequest(url: PANEL, cachePolicy: .returnCacheDataElseLoad))
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {}

    final class Delegado: NSObject, WKNavigationDelegate, WKUIDelegate {
        let padre: Web
        init(_ padre: Web) { self.padre = padre }

        @objc func recargar(_ r: UIRefreshControl) {
            (r.superview?.superview as? WKWebView)?.reload()
            r.endRefreshing()
        }

        func webView(_ web: WKWebView, decidePolicyFor accion: WKNavigationAction) async -> WKNavigationActionPolicy {
            guard let url = accion.request.url else { return .cancel }
            if url.absoluteString.hasPrefix(PANEL.absoluteString) || ["about", "blob"].contains(url.scheme) { return .allow }
            // los enlaces de fuera (Google Maps, WeBeep, reels) se abren en su app o en Safari, solo si David los toca
            if accion.navigationType == .linkActivated, ["https", "maps", "comgooglemaps"].contains(url.scheme?.lowercased()) {
                await UIApplication.shared.open(url)
            }
            return .cancel
        }

        // enlaces con target=_blank: misma regla que un toque normal
        func webView(_ web: WKWebView, createWebViewWith c: WKWebViewConfiguration, for accion: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = accion.request.url, ["https", "maps", "comgooglemaps"].contains(url.scheme?.lowercased()) {
                UIApplication.shared.open(url)
            }
            return nil
        }

        // micrófono y cámara: sin preguntar solo para el propio panel
        func webView(_ web: WKWebView, decideMediaCapturePermissionsFor origen: WKSecurityOrigin, initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
            origen.host == PANEL.host ? .grant : .prompt
        }

        // copia la conexión de GitHub que el panel guarda en Ajustes, para que Salud pueda enviar sin el panel
        func webView(_ web: WKWebView, didFinish n: WKNavigation!) {
            let js = "JSON.stringify({own: localStorage.getItem('own') || '', rep: (localStorage.getItem('rep') || 'sistema-ia-personal').replace(/^vault-erasmus$/i, 'sistema-ia-personal'), tok: localStorage.getItem('tok') || ''})"
            web.evaluateJavaScript(js) { r, _ in
                guard let s = r as? String, let c = try? JSONDecoder().decode(Conexion.self, from: Data(s.utf8)) else { return }
                Task { @MainActor in
                    let habia = Conexion.leer() != nil
                    Conexion.guardar(c)
                    if !habia { await Salud.shared.enviar(forzar: true) }
                }
            }
        }

        func webView(_ web: WKWebView, didFail n: WKNavigation!, withError e: Error) { fallo(e) }
        func webView(_ web: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { fallo(e) }

        private func fallo(_ e: Error) {
            if (e as NSError).code == NSURLErrorCancelled { return } // una navegación sustituida por otra no es un fallo
            padre.error = e.localizedDescription
        }
    }
}
