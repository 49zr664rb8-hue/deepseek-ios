import SwiftUI
import WebKit

/// 原生壳 + WKWebView：加载 App 内置的 chat demo
struct WebChatView: UIViewRepresentable {

    var onModelAction: (String, String?) -> Void
    /// 加载失败时把真实错误抛上来，方便定位
    @Binding var loadError: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(onModelAction: onModelAction, loadError: $loadError)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let onModelAction: (String, String?) -> Void
        private let loadError: Binding<String?>
        private var retried = false

        init(onModelAction: @escaping (String, String?) -> Void, loadError: Binding<String?>) {
            self.onModelAction = onModelAction
            self.loadError = loadError
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "models" else { return }
            let body = message.body as? [String: Any]
            let action = (body?["action"] as? String) ?? "open"
            let id = body?["id"] as? String
            onModelAction(action, id)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async { self.loadError.wrappedValue = nil }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            report(error, webView)
        }

        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            report(error, webView)
        }

        private func report(_ error: Error, _ webView: WKWebView) {
            let ns = error as NSError
            // 第一次失败换成 localhost 再试一次
            if !retried, ns.code != -999 {
                retried = true
                if let alt = URL(string: "http://localhost:\(LocalServer.port)/") {
                    webView.load(URLRequest(url: alt))
                    return
                }
            }
            let text = "\(ns.domain) \(ns.code)\n\(ns.localizedDescription)"
            DispatchQueue.main.async { self.loadError.wrappedValue = text }
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.add(context.coordinator, name: "models")

        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.navigationDelegate = context.coordinator
        wv.isOpaque = false
        wv.backgroundColor = .white
        wv.scrollView.bounces = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.allowsBackForwardNavigationGestures = false

        WebBridge.shared.webView = wv

        if let url = URL(string: "http://127.0.0.1:\(LocalServer.port)/") {
            wv.load(URLRequest(url: url))
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "models")
    }
}


/// 让原生能反过来调网页（比如告诉它模型真正切到哪个了）
final class WebBridge {
    static let shared = WebBridge()
    weak var webView: WKWebView?

    func js(_ code: String) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(code, completionHandler: nil)
        }
    }

    /// 同步网页里的模型勾选状态
    func syncModel(_ id: String) {
        let safe = id.replacingOccurrences(of: "'", with: "")
        js("window.__dsSetModel && window.__dsSetModel('\(safe)')")
    }
}
