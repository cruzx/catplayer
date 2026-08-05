import SwiftUI
import WebKit

enum PetWebMode: String {
    case player
    case editor
}

struct PetWebView: UIViewRepresentable {
    let mode: PetWebMode
    let playbackState: PlaybackDisplayState
    let trackID: String
    let danceEnabled: Bool
    let isRendering: Bool
    @EnvironmentObject private var petState: PetStateStore

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(BundledWebSchemeHandler(), forURLScheme: "meow")
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.userContentController.add(context.coordinator, name: "meowPlayer")
        configuration.userContentController.addUserScript(WKUserScript(
            source: """
            window.__MEOW_APP_MODE__ = 'player';
            document.documentElement.dataset.appMode = 'player';
            const nativeStyle = document.createElement('style');
            nativeStyle.textContent = '.initial-loader,#panel,#scene-tools,#viewport-quick-settings,#viewport-hint,.scene-speech-bubble{display:none!important}';
            document.documentElement.appendChild(nativeStyle);
            window.addEventListener('error', event => window.webkit?.messageHandlers?.meowPlayer?.postMessage({type:'renderError',payload:{message:event.message || String(event.error || 'resource load failed')}}), true);
            window.addEventListener('unhandledrejection', event => window.webkit?.messageHandlers?.meowPlayer?.postMessage({type:'renderError',payload:{message:String(event.reason || 'promise rejected')}}));
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        context.coordinator.webView = webView

        guard Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "dist") != nil,
              let indexURL = URL(string: "meow://app/index.html") else {
            context.coordinator.reportMissingBundle(in: webView)
            return webView
        }
        webView.load(URLRequest(url: indexURL))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sendPlaybackIfReady()
        context.coordinator.sendRenderingStateIfReady()
        context.coordinator.sendPetStateIfReady()
        context.coordinator.sendCommandIfReady()
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "meowPlayer")
        webView.stopLoading()
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: PetWebView
        weak var webView: WKWebView?
        private var ready = false
        private var lastSignature = ""
        private var lastRenderingState: Bool?
        private var lastPetState = Data()
        private var lastCommandRevision = -1

        init(parent: PetWebView) { self.parent = parent }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let type = body["type"] as? String else { return }
            let payload = body["payload"] as? [String: Any] ?? [:]
            Task { @MainActor in
                switch type {
                case "sceneReady":
                    self.ready = true
                    if let initial = payload["petState"], self.parent.petState.jsonObject == nil {
                        self.parent.petState.save(jsonObject: initial)
                    }
                    self.restorePetState()
                    self.sendViewportMode()
                    self.sendRenderingStateIfReady(force: true)
                    self.sendPlaybackIfReady(force: true)
                case "petStateChanged":
                    self.parent.petState.save(jsonObject: payload)
                case "renderError":
                    print("Meow render error:", payload["message"] ?? "unknown")
                default:
                    break
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            print("Meow WebView navigation failed:", error.localizedDescription)
        }

        @MainActor
        func sendPlaybackIfReady(force: Bool = false) {
            guard ready else { return }
            let signature = "\(parent.playbackState.rawValue)|\(parent.trackID)|\(parent.danceEnabled)"
            guard force || signature != lastSignature else { return }
            lastSignature = signature
            send(type: "playbackState", payload: [
                "status": parent.playbackState.rawValue,
                "danceEnabled": parent.danceEnabled,
            ])
            send(type: "trackChanged", payload: ["trackId": parent.trackID])
        }

        @MainActor
        func sendRenderingStateIfReady(force: Bool = false) {
            guard ready, force || lastRenderingState != parent.isRendering else { return }
            lastRenderingState = parent.isRendering
            send(type: "renderingState", payload: ["active": parent.isRendering])
        }

        @MainActor
        private func restorePetState() {
            guard let state = parent.petState.jsonObject else { return }
            send(type: "restorePetState", payload: ["state": state])
            lastPetState = parent.petState.stateData ?? Data()
        }

        @MainActor
        func sendPetStateIfReady() {
            guard ready, let data = parent.petState.stateData, data != lastPetState,
                  let state = parent.petState.jsonObject else { return }
            lastPetState = data
            send(type: "restorePetState", payload: ["state": state])
        }

        @MainActor
        func sendCommandIfReady() {
            guard ready,
                  parent.petState.commandRevision != lastCommandRevision,
                  let command = parent.petState.pendingCommand else { return }
            lastCommandRevision = parent.petState.commandRevision
            send(type: command, payload: [:])
            parent.petState.consumeCommand()
        }

        @MainActor
        private func send(type: String, payload: [String: Any]) {
            let message: [String: Any] = ["type": type, "payload": payload]
            guard JSONSerialization.isValidJSONObject(message),
                  let data = try? JSONSerialization.data(withJSONObject: message),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView?.evaluateJavaScript("window.__meowPlayerReceive?.(\(json))")
        }

        @MainActor
        private func sendViewportMode() {
            send(type: "viewportMode", payload: ["mode": parent.mode.rawValue])
        }

        func reportMissingBundle(in webView: WKWebView) {
            webView.loadHTMLString("<html><body style='font:17px -apple-system;padding:30px'>3D 宠物资源未打包。</body></html>", baseURL: nil)
        }
    }
}

private final class BundledWebSchemeHandler: NSObject, WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else { return fail(urlSchemeTask) }
        let relativePath = url.path.removingPercentEncoding?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        guard !relativePath.contains(".."), !relativePath.isEmpty,
              let fileURL = Bundle.main.url(forResource: relativePath, withExtension: nil, subdirectory: "dist"),
              let data = try? Data(contentsOf: fileURL) else { return fail(urlSchemeTask) }
        let response = URLResponse(
            url: url,
            mimeType: Self.mimeType(for: fileURL.pathExtension),
            expectedContentLength: data.count,
            textEncodingName: fileURL.pathExtension == "html" || fileURL.pathExtension == "js" || fileURL.pathExtension == "css" ? "utf-8" : nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private func fail(_ task: WKURLSchemeTask) {
        task.didFailWithError(NSError(domain: "MeowPlayer.BundledWeb", code: 404))
    }

    private static func mimeType(for extensionName: String) -> String {
        switch extensionName.lowercased() {
        case "html": return "text/html"
        case "js": return "text/javascript"
        case "css": return "text/css"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "svg": return "image/svg+xml"
        case "mp3": return "audio/mpeg"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}
