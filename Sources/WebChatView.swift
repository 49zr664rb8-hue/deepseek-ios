import SwiftUI
import WebKit

/// 原生壳 + WKWebView：加载 App 内置的 chat demo（不是浏览器，没有地址栏）
struct WebChatView: UIViewRepresentable {

    var onOpenModels: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onOpenModels: onOpenModels)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        private let onOpenModels: () -> Void
        init(onOpenModels: @escaping () -> Void) {
            self.onOpenModels = onOpenModels
        }

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            if message.name == "models" {
                onOpenModels()
            }
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.add(context.coordinator, name: "models")

        let wv = WKWebView(frame: .zero, configuration: cfg)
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
