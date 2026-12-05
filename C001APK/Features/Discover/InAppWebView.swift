import CoolapkKit
import SwiftUI
import UIKit
@preconcurrency import WebKit

public struct InAppWebView: View {
    public let url: URL
    @Environment(AppState.self) private var appState

    @State private var currentURL: URL
    @State private var pageTitle: String
    @State private var isLoading = true
    @State private var estimatedProgress: Double = 0
    @State private var canGoBack = false
    @State private var canGoForward = false
    @State private var autoThemeColorEnabled = true
    @State private var useDesktopMode = false
    @State private var pageZoomScale: CGFloat = 1.0
    @State private var sampledNavColor: Color?
    @State private var sampledNavIsDark: Bool?
    @State private var commandToken = 0
    @State private var pendingCommand: WebCommand?

    fileprivate enum WebCommand {
        case goBack
        case goForward
        case reload
        case stop
    }

    public init(url: URL) {
        self.url = url
        self._currentURL = State(initialValue: url)
        self._pageTitle = State(initialValue: url.host ?? "网页")
    }

    public var body: some View {
        ZStack(alignment: .top) {
            WebViewRepresentable(
                initialURL: url,
                userAgent: appState.settings.protocolParameters.userAgent,
                useDesktopMode: useDesktopMode,
                pageZoomScale: pageZoomScale,
                autoThemeColorEnabled: autoThemeColorEnabled,
                commandToken: commandToken,
                pendingCommand: pendingCommand,
                onStateChange: { state in
                    currentURL = state.url ?? currentURL
                    if let title = state.title, !title.isEmpty {
                        pageTitle = title
                    } else if let host = (state.url ?? currentURL).host, !host.isEmpty {
                        pageTitle = host
                    }
                    isLoading = state.isLoading
                    estimatedProgress = state.estimatedProgress
                    canGoBack = state.canGoBack
                    canGoForward = state.canGoForward
                },
                onThemeColorSampled: { color, isDark in
                    withAnimation(.easeInOut(duration: 0.22)) {
                        sampledNavColor = color
                        sampledNavIsDark = isDark
                    }
                }
            )
            .ignoresSafeArea(.container, edges: .bottom)

            if isLoading && estimatedProgress < 0.99 {
                ProgressView(value: max(0.05, estimatedProgress))
                    .progressViewStyle(.linear)
                    .tint(.accentColor)
            }
        }
        .navigationTitle(pageTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(
            autoThemeColorEnabled ? (sampledNavColor ?? Color(.systemBackground)) : Color(.systemBackground),
            for: .navigationBar
        )
        .toolbarBackgroundVisibility(
            autoThemeColorEnabled && sampledNavColor != nil ? .visible : .automatic,
            for: .navigationBar
        )
        .toolbarColorScheme(
            autoThemeColorEnabled ? (sampledNavIsDark.map { $0 ? .dark : .light }) : nil,
            for: .navigationBar
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Section {
                        Button {
                            send(.goBack)
                        } label: {
                            Label("后退", systemImage: "chevron.backward")
                        }
                        .disabled(!canGoBack)

                        Button {
                            send(.goForward)
                        } label: {
                            Label("前进", systemImage: "chevron.forward")
                        }
                        .disabled(!canGoForward)

                        Button {
                            send(isLoading ? .stop : .reload)
                        } label: {
                            Label(isLoading ? "停止加载" : "刷新网页", systemImage: isLoading ? "xmark" : "arrow.clockwise")
                        }
                    }

                    Section("网页设置") {
                        Toggle(isOn: $autoThemeColorEnabled) {
                            Label("顶栏自动取色", systemImage: "paintpalette")
                        }

                        Toggle(isOn: $useDesktopMode) {
                            Label("请求桌面版网站", systemImage: "desktopcomputer")
                        }

                        Menu {
                            ForEach([0.85, 1.0, 1.15, 1.3], id: \.self) { scale in
                                Button {
                                    pageZoomScale = scale
                                } label: {
                                    HStack {
                                        Text("\(Int(round(scale * 100)))%")
                                        if abs(pageZoomScale - scale) < 0.01 {
                                            Image(systemName: "checkmark")
                                        }
                                    }
                                }
                            }
                        } label: {
                            Label("页面缩放 (\(Int(round(pageZoomScale * 100)))%)", systemImage: "textformat.size")
                        }
                    }

                    Section {
                        Button {
                            UIPasteboard.general.string = currentURL.absoluteString
                            appState.showToast("已复制网页链接")
                        } label: {
                            Label("复制链接", systemImage: "doc.on.doc")
                        }

                        ShareLink(item: currentURL) {
                            Label("分享网页", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            UIApplication.shared.open(currentURL)
                        } label: {
                            Label("在 Safari 中打开", systemImage: "safari")
                        }
                    }
                } label: {
                    Label("网页设置", systemImage: "gearshape")
                }
                .accessibilityLabel("网页设置")
            }
        }
        .onChange(of: autoThemeColorEnabled) { _, enabled in
            if !enabled {
                withAnimation(.easeInOut(duration: 0.18)) {
                    sampledNavColor = nil
                    sampledNavIsDark = nil
                }
            } else {
                send(.reload)
            }
        }
    }

    private func send(_ command: WebCommand) {
        pendingCommand = command
        commandToken &+= 1
    }
}

private struct WebViewStateSnapshot {
    let url: URL?
    let title: String?
    let isLoading: Bool
    let estimatedProgress: Double
    let canGoBack: Bool
    let canGoForward: Bool
}

private struct WebViewRepresentable: UIViewRepresentable {
    let initialURL: URL
    let userAgent: String
    let useDesktopMode: Bool
    let pageZoomScale: CGFloat
    let autoThemeColorEnabled: Bool
    let commandToken: Int
    let pendingCommand: InAppWebView.WebCommand?
    let onStateChange: @MainActor (WebViewStateSnapshot) -> Void
    let onThemeColorSampled: @MainActor (Color?, Bool?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onStateChange: onStateChange, onThemeColorSampled: onThemeColorSampled)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .automatic
        web.allowsBackForwardNavigationGestures = true
        if !userAgent.isEmpty && !useDesktopMode {
            web.customUserAgent = userAgent
        }
        web.pageZoom = pageZoomScale
        web.navigationDelegate = context.coordinator
        context.coordinator.attachObservers(to: web)
        context.coordinator.autoThemeColorEnabled = autoThemeColorEnabled
        context.coordinator.lastDesktopMode = useDesktopMode
        web.load(URLRequest(url: initialURL))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let coord = context.coordinator
        coord.onStateChange = onStateChange
        coord.onThemeColorSampled = onThemeColorSampled
        coord.autoThemeColorEnabled = autoThemeColorEnabled

        if abs(uiView.pageZoom - pageZoomScale) > 0.005 {
            uiView.pageZoom = pageZoomScale
        }

        if coord.lastDesktopMode != useDesktopMode {
            coord.lastDesktopMode = useDesktopMode
            if useDesktopMode {
                uiView.customUserAgent = nil
                uiView.configuration.defaultWebpagePreferences.preferredContentMode = .desktop
            } else {
                uiView.customUserAgent = userAgent.isEmpty ? nil : userAgent
                uiView.configuration.defaultWebpagePreferences.preferredContentMode = .mobile
            }
            uiView.reload()
        }

        if coord.lastCommandToken != commandToken, let cmd = pendingCommand {
            coord.lastCommandToken = commandToken
            switch cmd {
            case .goBack:
                if uiView.canGoBack { uiView.goBack() }
            case .goForward:
                if uiView.canGoForward { uiView.goForward() }
            case .reload:
                uiView.reload()
            case .stop:
                uiView.stopLoading()
            }
        }

        coord.bindContentScrollViewIfNeeded(on: uiView)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var onStateChange: @MainActor (WebViewStateSnapshot) -> Void
        var onThemeColorSampled: @MainActor (Color?, Bool?) -> Void
        var autoThemeColorEnabled = true
        var lastDesktopMode = false
        var lastCommandToken = 0
        private var observations: [NSKeyValueObservation] = []

        init(
            onStateChange: @escaping @MainActor (WebViewStateSnapshot) -> Void,
            onThemeColorSampled: @escaping @MainActor (Color?, Bool?) -> Void
        ) {
            self.onStateChange = onStateChange
            self.onThemeColorSampled = onThemeColorSampled
        }

        private func emitState(from wv: WKWebView) {
            onStateChange(WebViewStateSnapshot(
                url: wv.url,
                title: wv.title,
                isLoading: wv.isLoading,
                estimatedProgress: wv.estimatedProgress,
                canGoBack: wv.canGoBack,
                canGoForward: wv.canGoForward
            ))
        }

        func attachObservers(to webView: WKWebView) {
            observations.removeAll()
            observations.append(webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self, weak wv] in
                    guard let self, let wv else { return }
                    self.emitState(from: wv)
                }
            })
            observations.append(webView.observe(\.title, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self, weak wv] in
                    guard let self, let wv else { return }
                    self.emitState(from: wv)
                }
            })
            observations.append(webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self, weak wv] in
                    guard let self, let wv else { return }
                    self.emitState(from: wv)
                }
            })
            observations.append(webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self, weak wv] in
                    guard let self, let wv else { return }
                    self.emitState(from: wv)
                }
            })
            observations.append(webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self, weak wv] in
                    guard let self, let wv else { return }
                    self.emitState(from: wv)
                }
            })
            observations.append(webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor [weak self, weak wv] in
                    guard let self, let wv else { return }
                    self.emitState(from: wv)
                }
            })
        }

        func bindContentScrollViewIfNeeded(on webView: WKWebView) {
            DispatchQueue.main.async { [weak webView] in
                guard let webView else { return }
                var responder: UIResponder? = webView
                while let next = responder?.next {
                    if let vc = next as? UIViewController, vc.parent is UINavigationController {
                        if vc.contentScrollView(for: .bottom) !== webView.scrollView {
                            vc.setContentScrollView(webView.scrollView, for: .bottom)
                        }
                        break
                    }
                    responder = next
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            onStateChange(WebViewStateSnapshot(
                url: webView.url,
                title: webView.title,
                isLoading: webView.isLoading,
                estimatedProgress: webView.estimatedProgress,
                canGoBack: webView.canGoBack,
                canGoForward: webView.canGoForward
            ))
            bindContentScrollViewIfNeeded(on: webView)
            if autoThemeColorEnabled {
                sampleThemeColor(from: webView)
            }
        }

        private func sampleThemeColor(from webView: WKWebView) {
            let js = """
            (function() {
                var metas = document.querySelectorAll('meta[name="theme-color"]');
                for (var i = 0; i < metas.length; i++) {
                    var c = (metas[i].getAttribute('content') || '').trim();
                    if (c) return c;
                }
                function isVisible(bg) {
                    if (!bg || bg === 'transparent' || bg === 'rgba(0, 0, 0, 0)') return false;
                    var m = bg.match(/rgba\\(\\s*\\d+\\s*,\\s*\\d+\\s*,\\s*\\d+\\s*,\\s*([\\d.]+)\\s*\\)/i);
                    if (m && parseFloat(m[1]) < 0.08) return false;
                    return true;
                }
                var topEl = document.elementFromPoint(Math.floor(window.innerWidth / 2), 8);
                while (topEl) {
                    var bg = window.getComputedStyle(topEl).backgroundColor;
                    if (isVisible(bg)) return bg;
                    topEl = topEl.parentElement;
                }
                if (document.body) {
                    var bodyBg = window.getComputedStyle(document.body).backgroundColor;
                    if (isVisible(bodyBg)) return bodyBg;
                }
                var htmlBg = window.getComputedStyle(document.documentElement).backgroundColor;
                if (isVisible(htmlBg)) return htmlBg;
                return '';
            })();
            """
            webView.evaluateJavaScript(js) { [weak self] result, _ in
                Task { @MainActor [weak self] in
                    guard let self, self.autoThemeColorEnabled else { return }
                    guard let raw = result as? String, !raw.isEmpty,
                          let parsed = Self.parseCSSColor(raw) else {
                        self.onThemeColorSampled(nil, nil)
                        return
                    }
                    self.onThemeColorSampled(Color(uiColor: parsed.color), parsed.isDark)
                }
            }
        }

        private static func parseCSSColor(_ raw: String) -> (color: UIColor, isDark: Bool)? {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if trimmed.hasPrefix("#") {
                let hex = String(trimmed.dropFirst())
                var rgb: UInt64 = 0
                guard Scanner(string: hex).scanHexInt64(&rgb) else { return nil }
                let r, g, b: CGFloat
                if hex.count == 6 {
                    r = CGFloat((rgb >> 16) & 0xFF) / 255.0
                    g = CGFloat((rgb >> 8) & 0xFF) / 255.0
                    b = CGFloat(rgb & 0xFF) / 255.0
                } else if hex.count == 3 {
                    r = CGFloat(((rgb >> 8) & 0xF) * 17) / 255.0
                    g = CGFloat(((rgb >> 4) & 0xF) * 17) / 255.0
                    b = CGFloat((rgb & 0xF) * 17) / 255.0
                } else {
                    return nil
                }
                let luminance = 0.299 * r + 0.587 * g + 0.114 * b
                return (UIColor(red: r, green: g, blue: b, alpha: 1), luminance < 0.52)
            }
            if trimmed.hasPrefix("rgb") {
                let inside = trimmed
                    .replacingOccurrences(of: "rgba(", with: "")
                    .replacingOccurrences(of: "rgb(", with: "")
                    .replacingOccurrences(of: ")", with: "")
                let parts = inside.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                guard parts.count >= 3 else { return nil }
                let r = CGFloat(max(0, min(255, parts[0]))) / 255.0
                let g = CGFloat(max(0, min(255, parts[1]))) / 255.0
                let b = CGFloat(max(0, min(255, parts[2]))) / 255.0
                let a = parts.count >= 4 ? CGFloat(max(0, min(1, parts[3]))) : 1.0
                guard a > 0.05 else { return nil }
                let luminance = 0.299 * r + 0.587 * g + 0.114 * b
                return (UIColor(red: r, green: g, blue: b, alpha: a), luminance < 0.52)
            }
            return nil
        }
    }
}
