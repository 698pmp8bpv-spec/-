import UIKit
import WebKit

/// Full-screen web view. Uses only APIs available on iOS 12.
final class WebViewController: UIViewController {

    private var webView: WKWebView!
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let refreshControl = UIRefreshControl()
    private let errorView = UIView()
    private let errorLabel = UILabel()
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

        // iOS 12 WKWebView can stay zoomed/shifted after the keyboard closes: snap back.
        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillHide),
                                               name: UIResponder.keyboardWillHideNotification, object: nil)

        webView.load(URLRequest(url: AppConfig.startURL))
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: - Zoom lock

    /// Runs inside every page: fixes the viewport to 1x, stops double-tap zoom and
    /// text inflation on rotation, and keeps the setting if the site rewrites it.
    private static let zoomLockJS: String = {
        let inputCSS = AppConfig.forceInputFontSize
            ? "input,textarea,select{font-size:16px!important;}" : ""
        return """
        (function () {
          var C = 'width=device-width, initial-scale=1.0, minimum-scale=1.0, maximum-scale=1.0, user-scalable=no';
          function fix() {
            var head = document.head || document.documentElement;
            var m = document.querySelector('meta[name="viewport"]');
            if (!m) { m = document.createElement('meta'); m.setAttribute('name', 'viewport'); head.appendChild(m); }
            if (m.getAttribute('content') !== C) m.setAttribute('content', C);
          }
          fix();
          var s = document.createElement('style');
          s.textContent = 'html{-webkit-text-size-adjust:100%!important;}' +
                          '*{touch-action:manipulation;}' + '\(inputCSS)';
          (document.head || document.documentElement).appendChild(s);
          if (window.MutationObserver && document.head) {
            new MutationObserver(fix).observe(document.head,
              { childList: true, subtree: true, attributes: true, attributeFilter: ['content'] });
          }
        })();
        """
    }()

    /// Native side of the lock: the scroll view itself cannot zoom.
    private func lockZoom() {
        guard AppConfig.disableZoom else { return }
        let sv = webView.scrollView
        sv.minimumZoomScale = 1.0
        sv.maximumZoomScale = 1.0
        if sv.zoomScale != 1.0 { sv.setZoomScale(1.0, animated: false) }
        sv.pinchGestureRecognizer?.isEnabled = false
        sv.bouncesZoom = false
    }

    @objc private func keyboardWillHide() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self = self else { return }
            self.lockZoom()
            let sv = self.webView.scrollView
            let maxY = max(0, sv.contentSize.height - sv.bounds.height + sv.contentInset.bottom)
            if sv.contentOffset.y > maxY {
                sv.setContentOffset(CGPoint(x: 0, y: maxY), animated: true)
            }
        }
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
        lockZoom()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showError(for: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showError(for: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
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
