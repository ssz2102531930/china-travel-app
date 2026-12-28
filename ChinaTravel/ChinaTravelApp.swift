import SwiftUI
import WebKit
import UIKit

@main
struct ChinaTravelApp: App {
    var body: some Scene {
        WindowGroup {
            WebView()
                .ignoresSafeArea()
        }
    }
}

struct WebView: UIViewRepresentable {
    // 实时更新的在线版地址；启动时优先加载，失败（无网/DNS/超时/HTTP 错误）时回退到内嵌 index.html。
    static let remoteURL = URL(string: "https://ssz2102531930.github.io/paiban-data/china-travel/")!

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        var request = URLRequest(url: Self.remoteURL, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 20)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        webView.load(request)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private var didFallbackToEmbedded = false
        private var remoteLoadFinished = false

        private let mapHosts: Set<String> = ["uri.amap.com", "www.amap.com", "amap.com", "api.map.baidu.com", "map.baidu.com"]
        private let externalSchemes: Set<String> = ["iosamap", "androidamap", "baidumap", "comgooglemaps", "maps", "tel", "sms", "mailto"]

        private func isMapOrExternalAppURL(_ url: URL) -> Bool {
            if let scheme = url.scheme?.lowercased(), externalSchemes.contains(scheme) { return true }
            if let host = url.host?.lowercased(), mapHosts.contains(host) { return true }
            return false
        }

        private func openExternally(_ url: URL) {
            // 高德 uri.amap.com / 百度 api.map.baidu.com 为通用链接：装了对应 App 会直接跳 App，未装则由系统打开网页版。
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }

        private func loadEmbedded(_ webView: WKWebView) {
            guard !didFallbackToEmbedded else { return }
            didFallbackToEmbedded = true
            if let url = Bundle.main.url(forResource: "index", withExtension: "html") {
                webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else { decisionHandler(.allow); return }
            let scheme = url.scheme?.lowercased() ?? ""
            if ["file", "about", "data", "blob", "javascript"].contains(scheme) {
                decisionHandler(.allow); return
            }
            // 地图导航链接（无论同窗口还是新窗口）一律跳出到高德/百度 App。
            if isMapOrExternalAppURL(url) {
                openExternally(url)
                decisionHandler(.cancel); return
            }
            let isRemoteSite = url.host?.lowercased() == WebView.remoteURL.host?.lowercased()
            if isRemoteSite {
                decisionHandler(.allow); return
            }
            // 新窗口链接或用户点击的站外链接交给系统（Safari/对应 App）打开，App 内只保留旅游站本身。
            if navigationAction.targetFrame == nil || navigationAction.navigationType == .linkActivated {
                openExternally(url)
                decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = navigationAction.request.url {
                if isMapOrExternalAppURL(url) || url.host?.lowercased() != WebView.remoteURL.host?.lowercased() {
                    openExternally(url)
                } else {
                    webView.load(navigationAction.request)
                }
            }
            return nil
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            if navigationResponse.isForMainFrame, !remoteLoadFinished,
               let http = navigationResponse.response as? HTTPURLResponse,
               http.url?.host?.lowercased() == WebView.remoteURL.host?.lowercased(),
               http.statusCode >= 400 {
                decisionHandler(.cancel)
                loadEmbedded(webView)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if webView.url?.host?.lowercased() == WebView.remoteURL.host?.lowercased() {
                remoteLoadFinished = true
            }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleLoadFailure(webView, error: error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleLoadFailure(webView, error: error)
        }

        private func handleLoadFailure(_ webView: WKWebView, error: Error) {
            let nsError = error as NSError
            // 用户主动取消 / 跳转外部 App 导致的取消不算加载失败。
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
            if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }
            // 在线版还没成功加载过就失败（无网、DNS、超时等）→ 内嵌版兜底；已在线加载成功后的失败不回退，避免打断使用。
            if !remoteLoadFinished && !didFallbackToEmbedded {
                loadEmbedded(webView)
            }
        }
    }
}
