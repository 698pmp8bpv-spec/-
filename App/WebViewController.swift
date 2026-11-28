import UIKit
import WebKit

/// Full-screen web view. Uses only APIs available on iOS 12.
final class WebViewController: UIViewController {

    private var webView: WKWebView!
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let refreshControl = UIRefreshControl()
    private let errorView = UIView()
    private let errorLabel = UILabel()
    private let diagBanner = UIButton(type: .system)
    private var progressObservation: NSKeyValueObservation?
    private var lastFailedURL: URL?

    // MARK: - Setup

    override func loadView() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()                 // keeps you logged in
        config.allowsInlineMediaPlayback = true              // videos play inside the page
        config.mediaTypesRequiringUserActionForPlayback = []
        config.applicationNameForUserAgent = AppConfig.userAgentSuffix
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        // Error recorder first, then the iOS 12 polyfills, before any site script runs.
        config.userContentController.addUserScript(
            WKUserScript(source: Diagnostics.recorderJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if AppConfig.injectPolyfills,
           let url = Bundle.main.url(forResource: "polyfills", withExtension: "js"),
           let js = try? String(contentsOf: url, encoding: .utf8) {
            config.userContentController.addUserScript(
                WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        if AppConfig.disableZoom {
            let script = WKUserScript(source: WebViewController.zoomLockJS,
                                      injectionTime: .atDocumentEnd,
                                      forMainFrameOnly: true)
            config.userContentController.addUserScript(script)
        }

        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true   // swipe to go back
        webView.allowsLinkPreview = false
        webView.backgroundColor = .white
        webView.scrollView.backgroundColor = .white

        let root = UIView()
        root.backgroundColor = .white
        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.progressTintColor = AppConfig.accent
        progressBar.trackTintColor = .clear
        view.addSubview(progressBar)

        buildErrorView()
        buildDiagBanner()

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: guide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            progressBar.topAnchor.constraint(equalTo: guide.topAnchor),
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2.5),

            errorView.topAnchor.constraint(equalTo: guide.topAnchor),
            errorView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            errorView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        // Pull down to refresh
        refreshControl.tintColor = AppConfig.accent
        refreshControl.addTarget(self, action: #selector(pullToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refreshControl

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            guard let self = self else { return }
            let p = Float(wv.estimatedProgress)
            self.progressBar.setProgress(p, animated: p > self.progressBar.progress)
            self.progressBar.isHidden = p >= 1.0
        }

        let threeFingers = UITapGestureRecognizer(target: self, action: #selector(showSizeMenu))
        threeFingers.numberOfTouchesRequired = 3
        threeFingers.cancelsTouchesInView = false
        threeFingers.delegate = self
        webView.addGestureRecognizer(threeFingers)

        // iOS 12 WKWebView can stay zoomed/shifted after the keyboard closes: snap back.
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)

        webView.load(URLRequest(url: AppConfig.startURL))
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Page size (fit-to-screen) + zoom lock

    /// Runs inside every page. The native side tells it the screen width and the chosen
    /// size; it sets the viewport so WebKit scales the page to fit, and blocks
    /// pinch / double-tap / focus zoom. It keeps its setting if the site rewrites it.
    private static let zoomLockJS: String = {
        let inputCSS = AppConfig.forceInputFontSize
            ? "input,textarea,select{font-size:16px!important;}" : ""
        return """
        (function () {
          if (window.__appZoomInit) return; window.__appZoomInit = true;
          var st = { dw: window.innerWidth || screen.width || 768, mode: 'auto', base: 0 };
          var want = '';
          function meta() {
            var head = document.head || document.documentElement;
            var m = document.querySelector('meta[name="viewport"]');
            if (!m) { m = document.createElement('meta'); m.setAttribute('name', 'viewport'); head.appendChild(m); }
            return m;
          }
          function layoutWidth() {
            var dw = st.dw;
            if (st.mode !== 'auto') {
              var f = parseFloat(st.mode) || 1;
              return Math.round(dw / f);
            }
            var w = Math.max(st.base || 0, dw);
            var cap = Math.round(w * 1.6);
            var sw = document.documentElement ? document.documentElement.scrollWidth : 0;
            if (sw > w + 4) w = Math.min(sw, cap);   // page wider than screen: shrink to fit
            return w;
          }
          function apply(force) {
            var c = 'width=' + layoutWidth() + ', user-scalable=no';
            var m = meta();
            if (force && m.getAttribute('content') === c) {
              m.setAttribute('content', c + ', shrink-to-fit=no');   // nudge WebKit to re-apply
              setTimeout(function () { meta().setAttribute('content', c); }, 30);
            } else if (m.getAttribute('content') !== c) {
              m.setAttribute('content', c);
            }
            want = c;
          }
          window.__appSetZoom = function (dw, mode, base) {
            st.dw = dw; st.mode = String(mode); st.base = base || 0; apply(true);
          };
          var s = document.createElement('style');
          s.textContent = 'html{-webkit-text-size-adjust:100%!important;}' +
                          '*{touch-action:manipulation;}' + '\(inputCSS)';
          (document.head || document.documentElement).appendChild(s);
          apply(false);
          if (window.MutationObserver && document.head) {
            new MutationObserver(function () {
              if (want && meta().getAttribute('content') !== want) meta().setAttribute('content', want);
            }).observe(document.head, { childList: true, subtree: true, attributes: true, attributeFilter: ['content'] });
          }
          // single-page sites keep changing content: re-check the fit for a while
          var n = 0, t = setInterval(function () { if (st.mode === 'auto') apply(false); if (++n > 20) clearInterval(t); }, 1000);
          window.addEventListener('load', function () { apply(false); });
        })();
        """
    }()

    private static let zoomKey = "pageSizeMode"
    private var zoomMode: String {
        get { return UserDefaults.standard.string(forKey: WebViewController.zoomKey) ?? "auto" }
        set { UserDefaults.standard.set(newValue, forKey: WebViewController.zoomKey) }
    }

    /// Sends the screen width + chosen size to the page script.
    private func applyPageSize() {
        guard AppConfig.disableZoom else { return }
        webView.scrollView.pinchGestureRecognizer?.isEnabled = false
        webView.scrollView.bouncesZoom = false
        let dw = Int(webView.bounds.width.rounded())
        guard dw > 0 else { return }
        let base = UIDevice.current.userInterfaceIdiom == .pad ? AppConfig.iPadLayoutWidth : 0
        let js = "window.__appSetZoom && window.__appSetZoom(\(dw), '\(zoomMode)', \(base));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.applyPageSize() }
    }

    @objc private func keyboardWillHide() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self = self else { return }
            self.applyPageSize()   // undo any zoom left over from typing
            let sv = self.webView.scrollView
            let maxY = max(0, sv.contentSize.height - sv.bounds.height + sv.contentInset.bottom)
            if sv.contentOffset.y > maxY {
                sv.setContentOffset(CGPoint(x: 0, y: maxY), animated: true)
            }
        }
    }

    /// Three-finger tap anywhere: page size, reload, diagnostics.
    @objc private func showSizeMenu() {
        guard presentedViewController == nil else { return }
        let sheet = UIAlertController(title: AppConfig.sizeMenuTitle, message: nil, preferredStyle: .actionSheet)
        for (title, mode) in AppConfig.sizeOptions {
            let mark = (mode == zoomMode) ? "✓ " : ""
            sheet.addAction(UIAlertAction(title: mark + title, style: .default) { [weak self] _ in
                self?.zoomMode = mode
                self?.applyPageSize()
            })
        }
        sheet.addAction(UIAlertAction(title: AppConfig.reloadTitle, style: .default) { [weak self] _ in
            self?.webView.reload()
        })
        sheet.addAction(UIAlertAction(title: AppConfig.diagnosticsTitle, style: .default) { [weak self] _ in
            self?.showDiagnostics()
        })
        sheet.addAction(UIAlertAction(title: AppConfig.cancelTitle, style: .cancel, handler: nil))
        if let pop = sheet.popoverPresentationController {   // required on iPad
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        present(sheet, animated: true)
    }

    private func showDiagnostics() {
        webView.evaluateJavaScript(Diagnostics.collectJS) { [weak self] result, error in
            guard let self = self else { return }
            let pageReport = (result as? String) ?? "page script unavailable: \(error?.localizedDescription ?? "-")"
            let report = Diagnostics.shared.nativeReport(webView: self.webView) + "\n" + pageReport
            let vc = DiagnosticsViewController(report: report)
            let nav = UINavigationController(rootViewController: vc)
            nav.modalPresentationStyle = .formSheet
            self.present(nav, animated: true)
        }
    }

    private func buildDiagBanner() {
        diagBanner.translatesAutoresizingMaskIntoConstraints = false
        diagBanner.setTitle(AppConfig.brokenPageBanner, for: .normal)
        diagBanner.titleLabel?.font = UIFont.boldSystemFont(ofSize: 15)
        diagBanner.titleLabel?.numberOfLines = 2
        diagBanner.titleLabel?.textAlignment = .center
        diagBanner.setTitleColor(.white, for: .normal)
        diagBanner.backgroundColor = UIColor(red: 0.75, green: 0.22, blue: 0.17, alpha: 0.95)
        diagBanner.layer.cornerRadius = 12
        diagBanner.contentEdgeInsets = UIEdgeInsets(top: 12, left: 18, bottom: 12, right: 18)
        diagBanner.isHidden = true
        diagBanner.addTarget(self, action: #selector(bannerTapped), for: .touchUpInside)
        view.addSubview(diagBanner)
        NSLayoutConstraint.activate([
            diagBanner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            diagBanner.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -20),
            diagBanner.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),
        ])
    }

    @objc private func bannerTapped() {
        diagBanner.isHidden = true
        showDiagnostics()
    }

    /// A few seconds after load: if no stylesheet actually applied, offer the report.
    private func checkPageHealth() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            let js = "(function(){var l=[].slice.call(document.querySelectorAll('link[rel~=\"stylesheet\"]'));" +
                     "var ok=l.filter(function(x){return !!x.sheet}).length;" +
                     "return (l.length>0&&ok===0)||document.styleSheets.length===0;})()"
            self?.webView.evaluateJavaScript(js) { result, _ in
                if (result as? Bool) == true { self?.diagBanner.isHidden = false }
            }
        }
    }

    private func showSizeHintOnce() {
        let key = "sizeHintShown"
        guard !UserDefaults.standard.bool(forKey: key), presentedViewController == nil else { return }
        UserDefaults.standard.set(true, forKey: key)
        let alert = UIAlertController(title: nil, message: AppConfig.sizeHint, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppConfig.okTitle, style: .default, handler: nil))
        present(alert, animated: true)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { return .default }

    private func buildErrorView() {
        errorView.translatesAutoresizingMaskIntoConstraints = false
        errorView.backgroundColor = .white
        errorView.isHidden = true
        view.addSubview(errorView)

        let title = UILabel()
        title.text = AppConfig.offlineTitle
        title.font = UIFont.boldSystemFont(ofSize: 20)
        title.textAlignment = .center

        errorLabel.text = AppConfig.offlineMessage
        errorLabel.font = UIFont.systemFont(ofSize: 15)
        errorLabel.textColor = .darkGray
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center

        let button = UIButton(type: .system)
        button.setTitle(AppConfig.retryTitle, for: .normal)
        button.titleLabel?.font = UIFont.boldSystemFont(ofSize: 17)
        button.setTitleColor(.white, for: .normal)
        button.backgroundColor = AppConfig.accent
        button.layer.cornerRadius = 10
        button.contentEdgeInsets = UIEdgeInsets(top: 12, left: 28, bottom: 12, right: 28)
        button.addTarget(self, action: #selector(retry), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, errorLabel, button])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false
        errorView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: errorView.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: errorView.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: errorView.trailingAnchor, constant: -32),
        ])
    }

    // MARK: - Actions

    @objc private func pullToRefresh() {
        if webView.url == nil {
            webView.load(URLRequest(url: lastFailedURL ?? AppConfig.startURL))
        } else {
            webView.reload()
        }
    }

    @objc private func retry() {
        errorView.isHidden = true
        webView.load(URLRequest(url: lastFailedURL ?? webView.url ?? AppConfig.startURL))
    }

    private func showError(for error: Error) {
        let ns = error as NSError
        Diagnostics.shared.log("NAV FAIL \(ns.domain) \(ns.code): \(ns.localizedDescription) " +
                               "\((ns.userInfo[NSURLErrorFailingURLStringErrorKey] as? String) ?? "")")
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        // "Frame load interrupted" happens when we hand a link to another app: not an error.
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        refreshControl.endRefreshing()
        if let failing = ns.userInfo[NSURLErrorFailingURLErrorKey] as? URL { lastFailedURL = failing }
        errorView.isHidden = false
    }

    private func openOutside(_ url: URL) {
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }
}

// MARK: - Navigation: keep every web page inside the app

extension WebViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow); return
        }
        switch scheme {
        case "http", "https", "about", "blob", "data", "file":
            decisionHandler(.allow)
        default:
            // whatsapp:, tel:, mailto:, itms-apps: ... go to the matching app
            openOutside(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        refreshControl.endRefreshing()
        errorView.isHidden = true
        lastFailedURL = nil
        applyPageSize()
        showSizeHintOnce()
        checkPageHealth()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showError(for: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showError(for: error)
    }

    /// Certificate check with an up-to-date root store (see TrustStore). Logged for diagnostics.
    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = space.serverTrust else {
            completionHandler(.performDefaultHandling, nil); return
        }
        switch TrustStore.evaluate(trust) {
        case .system:
            Diagnostics.shared.log("TLS ok \(space.host)")
            completionHandler(.performDefaultHandling, nil)
        case .updatedRoots:
            Diagnostics.shared.log("TLS FIXED (updated roots) \(space.host)")
            completionHandler(.useCredential, URLCredential(trust: trust))
        case .failed(let why):
            Diagnostics.shared.log("TLS FAIL \(space.host): \(why)")
            completionHandler(.performDefaultHandling, nil)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Diagnostics.shared.log("WEB PROCESS CRASHED (memory?) - reloading")
        webView.reload()   // recover from a crashed page (e.g. low memory)
    }
}

// MARK: - UI: pop-ups open in the same view, JS dialogs work

extension WebViewController: WKUIDelegate {

    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        // target="_blank" and window.open(): load in this same view instead of a new window
        if navigationAction.targetFrame == nil || navigationAction.targetFrame?.isMainFrame == false {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppConfig.okTitle, style: .default) { _ in completionHandler() })
        presentOrFallback(alert) { completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: AppConfig.cancelTitle, style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: AppConfig.okTitle, style: .default) { _ in completionHandler(true) })
        presentOrFallback(alert) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: AppConfig.cancelTitle, style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: AppConfig.okTitle, style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text)
        })
        presentOrFallback(alert) { completionHandler(nil) }
    }

    private func presentOrFallback(_ alert: UIAlertController, fallback: @escaping () -> Void) {
        if presentedViewController == nil && view.window != nil {
            present(alert, animated: true)
        } else {
            fallback()   // never leave WebKit waiting, or the page freezes
        }
    }
}

extension WebViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        return true
    }
}
