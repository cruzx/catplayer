import SwiftUI
import UIKit
import WebKit

enum PetWebMode: String {
    case player
    case editor
    case plaza
}

struct PetWebView: UIViewRepresentable {
    let mode: PetWebMode
    let playbackState: PlaybackDisplayState
    let trackID: String
    let danceEnabled: Bool
    let isRendering: Bool
    @EnvironmentObject private var petState: PetStateStore
    @EnvironmentObject private var plaza: PlazaStore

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
            nativeStyle.textContent = '.initial-loader,#panel,#scene-tools,#viewport-quick-settings,#viewport-hint,.scene-speech-bubble{display:none!important}html,body,#app,#viewport,#scene{-webkit-user-select:none!important;user-select:none!important;-webkit-touch-callout:none!important}';
            document.documentElement.appendChild(nativeStyle);
            for (const eventName of ['contextmenu', 'selectstart', 'dragstart']) {
              document.addEventListener(eventName, event => event.preventDefault(), { capture: true });
            }
            window.addEventListener('error', event => window.webkit?.messageHandlers?.meowPlayer?.postMessage({type:'renderError',payload:{message:event.message || String(event.error || 'resource load failed')}}), true);
            window.addEventListener('unhandledrejection', event => window.webkit?.messageHandlers?.meowPlayer?.postMessage({type:'renderError',payload:{message:String(event.reason || 'promise rejected')}}));
            """,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsLinkPreview = false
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
        context.coordinator.sendPlazaIfReady()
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
        private var lastPlazaSignature = ""
        private var widgetSnapshotWorkItem: DispatchWorkItem?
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
                    self.sendPlazaIfReady(force: true)
                    self.scheduleWidgetSnapshot(delay: 1.2)
                case "petStateChanged":
                    self.parent.petState.save(jsonObject: payload)
                    self.scheduleWidgetSnapshot(delay: 0.7)
                case "openPlaza":
                    self.parent.plaza.isPresented = true
                case "closePlaza":
                    self.parent.plaza.leave()
                case "plazaCatSelected":
                    if let id = payload["id"] as? String { self.parent.plaza.select(id: id) }
                case "plazaLoadMoreRequested":
                    await self.parent.plaza.loadMore()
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
            if parent.isRendering { scheduleWidgetSnapshot(delay: 0.8) }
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
        func sendPlazaIfReady(force: Bool = false) {
            guard ready else { return }
            let signature = "\(parent.mode.rawValue)|\(parent.plaza.connectionState.rawValue)|" + parent.plaza.records.map { $0.id + String(Int($0.lastSeenAt.timeIntervalSince1970)) }.joined()
            guard force || signature != lastPlazaSignature else { return }
            lastPlazaSignature = signature
            sendViewportMode()
            send(type: "plazaModeChanged", payload: ["active": parent.mode == .plaza])
            send(type: "plazaSnapshot", payload: ["records": parent.plaza.records.map(\.bridgeObject)])
            send(type: "plazaConnectionState", payload: ["state": parent.plaza.connectionState.rawValue])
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

        @MainActor
        private func scheduleWidgetSnapshot(delay: TimeInterval) {
            widgetSnapshotWorkItem?.cancel()
            guard parent.mode == .player, parent.isRendering else { return }
            let item = DispatchWorkItem { [weak self] in
                self?.captureWidgetSnapshot(attemptsRemaining: 3)
            }
            widgetSnapshotWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }

        @MainActor
        private func captureWidgetSnapshot(attemptsRemaining: Int) {
            guard let webView, parent.mode == .player, parent.isRendering else { return }
            webView.evaluateJavaScript("window.__shot?.(1600, 1000)") { [weak self, weak webView] result, error in
                guard let self else { return }
                if error == nil,
                   let url = result as? String,
                   let comma = url.firstIndex(of: ","),
                   let data = Data(base64Encoded: String(url[url.index(after: comma)...])),
                   let image = UIImage(data: data), image.size.width > 10 {
                    WidgetSnapshotStore.updateSceneSnapshot(image)
                    print("Meow widget 3D snapshot saved:", image.size)
                    return
                }

                // With preserveDrawingBuffer enabled this captures the same
                // retained WebGL frame and also covers rare JS bridge limits.
                let configuration = WKSnapshotConfiguration()
                configuration.afterScreenUpdates = true
                webView?.takeSnapshot(with: configuration) { image, snapshotError in
                    if let image, image.size.width > 10 {
                        WidgetSnapshotStore.updateSceneSnapshot(image)
                        print("Meow widget WebView fallback saved:", image.size)
                    } else if attemptsRemaining > 1 {
                        print("Meow widget snapshot retry:", error?.localizedDescription ?? snapshotError?.localizedDescription ?? "empty frame")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            self.captureWidgetSnapshot(attemptsRemaining: attemptsRemaining - 1)
                        }
                    } else {
                        print("Meow widget snapshot failed after retries")
                    }
                }
            }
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
