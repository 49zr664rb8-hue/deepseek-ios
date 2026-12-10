import SwiftUI
import WebKit

/// 原生壳 + WKWebView：加载 App 内置的 chat demo
struct WebChatView: UIViewRepresentable {

    var onOpenModels: () -> Void
    /// 加载失败时把真实错误抛上来，方便定位
    @Binding var loadError: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(onOpenModels: onOpenModels, loadError: $loadError)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let onOpenModels: () -> Void
        private let loadError: Binding<String?>
        private var retried = false

        init(onOpenModels: @escaping () -> Void, loadError: Binding<String?>) {
            self.onOpenModels = onOpenModels
            self.loadError = loadError
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "models" { onOpenModels() }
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
