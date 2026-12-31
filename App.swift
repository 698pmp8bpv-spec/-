import UIKit
import WebKit
import AVFoundation

@main final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ a: UIApplication, configurationForConnecting c: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let s = UISceneConfiguration(name: "Main", sessionRole: c.role); s.delegateClass = SceneDelegate.self; return s
    }
}
/// Newer iOS versions open an app only through a scene.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ s: UIScene, willConnectTo c: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let s = s as? UIWindowScene else { return }
        let w = UIWindow(windowScene: s); w.overrideUserInterfaceStyle = .dark; w.rootViewController = Main(); w.makeKeyAndVisible(); window = w
    }
}

/// The page is built in; what it asks for goes straight to the car screen over the shared network.
final class Main: UIViewController, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    let link = Link(), box = UserDefaults.standard; var web: WKWebView!; private var parkedAt = 0.0
    private let work = DispatchQueue(label: "link", attributes: .concurrent)
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black
        #if SIMTEST
        if let c = ProcessInfo.processInfo.environment["PAIR"] { _ = link.pair(c) }
        #endif
        let c = WKWebViewConfiguration(); c.userContentController.add(Weak(self), name: "app")
        let js = """
        (()=>{const s=o=>webkit.messageHandlers.app.postMessage(o);window.nat={paired:\(link.paired),parked:\(q(box.string(forKey: "parked") ?? ""))};
        window.App={paired:()=>nat.paired,parked:()=>nat.parked,call:(id,json)=>s({do:'call',id,json}),scan:()=>s({do:'scan'}),map:(la,lo)=>s({do:'map',la,lo}),resolve:t=>s({do:'resolve',t})}})();
        """
        c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: view.bounds, configuration: c); web.autoresizingMask = [.flexibleWidth, .flexibleHeight]; web.isOpaque = false; web.backgroundColor = .black; web.scrollView.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never; web.navigationDelegate = self; web.uiDelegate = self; web.allowsLinkPreview = false; view.addSubview(web)
        let u = Bundle.main.url(forResource: "phone", withExtension: "html")!; web.loadFileURL(u, allowingReadAccessTo: u.deletingLastPathComponent())
    }
    private func q(_ s: String) -> String { let d = try! JSONSerialization.data(withJSONObject: [s]); return String(String(decoding: d, as: UTF8.self).dropFirst().dropLast()).replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029") }
    private func js(_ s: String) { DispatchQueue.main.async { self.web.evaluateJavaScript(s + ";0", completionHandler: nil) } }

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let o = m.body as? [String: Any], let what = o["do"] as? String else { return }
        switch what {
        case "call":
            guard let id = o["id"] as? Int, let json = o["json"] as? String else { return }
            work.async { let (c, t) = self.link.post(json), code = c == 0 && self.link.codeChanged ? 403 : c; if code == 200 { DispatchQueue.main.async { self.park(t) } }; self.js("back(\(id),\(code),\(self.q(t)))") }
        case "scan": scan()
        case "map":
            guard let la = o["la"] as? Double, let lo = o["lo"] as? Double, let u = URL(string: String(format: "https://maps.apple.com/?ll=%.6f,%.6f&q=Car", locale: Locale(identifier: "en_US_POSIX"), la, lo)) else { return }
            UIApplication.shared.open(u)
        case "resolve": if let t = o["t"] as? String { resolve(t) }
        default: break
        }
    }
    /// The car's last known place stays on the phone after the screen goes off.
    private func park(_ t: String) {
        let now = Date().timeIntervalSince1970
        guard now - parkedAt > 3, let o = (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any], o["speed"] != nil, let la = o["la"] as? Double, let lo = o["lo"] as? Double else { return }
        parkedAt = now; let s = "{\"la\":\(la),\"lo\":\(lo),\"t\":\(Int(now * 1000))}"; box.set(s, forKey: "parked"); js("nat.parked=\(q(s))")
    }

    // MARK: a copied maps link
    private static func maps(_ u: URL) -> Bool { guard u.scheme == "https", let h = u.host?.lowercased() else { return false }; return h == "goo.gl" || h.hasSuffix(".goo.gl") || h == "g.co" || h == "maps.apple.com" || h == "maps.apple" || h.range(of: "^([a-z]+\\.)?google\\.(com|[a-z]{2}|com?\\.[a-z]{2})$", options: .regularExpression) != nil }
    private func resolve(_ t: String) {
        guard let r = t.range(of: "https?://\\S+", options: .regularExpression), let u = URL(string: String(t[r]).replacingOccurrences(of: "http://", with: "https://")) else { js("shared(\(q(t)),'')"); return }
        follow(u, 0) { e in
            var name = ""; let p = e.absoluteString
            if let m = p.range(of: "/place/[^/@]+", options: .regularExpression) { name = String(p[m].dropFirst(7)).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "" }
            if name.range(of: "^[-\\d., °'\"NESW]*$", options: .regularExpression) != nil { name = "" }
            self.js("shared(\(self.q(name)),\(self.q(p.replacingOccurrences(of: "ll=", with: "ll= "))))")
        }
    }
    /// Opens a short link just far enough to see where it leads; only maps addresses are opened.
    private func follow(_ u: URL, _ n: Int, _ done: @escaping (URL) -> Void) {
        let s = u.absoluteString.removingPercentEncoding ?? u.absoluteString
        guard n < 6, Main.maps(u), s.range(of: "!3d-?\\d|[@=/]-?\\d{1,2}\\.\\d{2,},", options: .regularExpression) == nil else { done(u); return }
        let one = URLSession(configuration: .ephemeral, delegate: Stop(), delegateQueue: nil); var r = URLRequest(url: u); r.timeoutInterval = 8
        one.dataTask(with: r) { _, a, _ in one.finishTasksAndInvalidate()
            if let h = a as? HTTPURLResponse, (300..<400).contains(h.statusCode), let l = h.value(forHTTPHeaderField: "Location"), let to = URL(string: l, relativeTo: u)?.absoluteURL { self.follow(to, n + 1, done) } else { done(u) } }.resume()
    }

    // MARK: the page
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler d: @escaping (WKNavigationActionPolicy) -> Void) { d(a.request.url?.isFileURL == true ? .allow : .cancel) }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler d: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: m, preferredStyle: .alert); a.addAction(UIAlertAction(title: "لا", style: .cancel) { _ in d(false) }); a.addAction(UIAlertAction(title: "نعم", style: .default) { _ in d(true) }); present(a, animated: true)
    }

    // MARK: the code on the car screen
    private func scan() {
        guard presentedViewController == nil else { return }
        AVCaptureDevice.requestAccess(for: .video) { ok in DispatchQueue.main.async {
            guard ok else {
                let a = UIAlertController(title: nil, message: "التطبيق يحتاج الكاميرا بس عشان يقرأ الرمز من شاشة السيارة.", preferredStyle: .alert); a.addAction(UIAlertAction(title: "إلغاء", style: .cancel))
                a.addAction(UIAlertAction(title: "الإعدادات", style: .default) { _ in UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }); self.present(a, animated: true); return }
            let s = Scanner(); s.modalPresentationStyle = .fullScreen
            s.got = { [weak self] t in guard let self = self, self.link.pair(t) else { return false }; self.js("nat.paired=true;onPaired()"); return true }
            self.present(s, animated: true) } }
    }
}
/// Ends at the first answer instead of following it.
private final class Stop: NSObject, URLSessionTaskDelegate {
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler d: @escaping (URLRequest?) -> Void) { d(nil) }
}
private final class Weak: NSObject, WKScriptMessageHandler {
    weak var to: Main?; init(_ m: Main) { to = m }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(u, didReceive: m) }
}

final class Scanner: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var got: ((String) -> Bool)?; private let session = AVCaptureSession(), queue = DispatchQueue(label: "camera"); private var layer: AVCaptureVideoPreviewLayer?; private let note = UILabel(); private var done = false
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black
        note.text = "وجّه الجوال على الرمز في شاشة السيارة"; note.textColor = .white; note.textAlignment = .center; note.numberOfLines = 0; note.font = .systemFont(ofSize: 18, weight: .medium)
        let frame = UIView(); frame.layer.borderColor = UIColor(red: 0.91, green: 0.63, blue: 0.16, alpha: 1).cgColor; frame.layer.borderWidth = 3; frame.layer.cornerRadius = 22
        let x = UIButton(type: .system); x.setTitle("إلغاء", for: .normal); x.titleLabel?.font = .systemFont(ofSize: 18, weight: .medium); x.setTitleColor(.black, for: .normal); x.backgroundColor = UIColor(red: 0.95, green: 0.92, blue: 0.83, alpha: 1); x.layer.cornerRadius = 16; x.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        for v in [frame, note, x] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([note.topAnchor.constraint(equalTo: g.topAnchor, constant: 30), note.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 24), note.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -24), frame.centerXAnchor.constraint(equalTo: g.centerXAnchor), frame.centerYAnchor.constraint(equalTo: g.centerYAnchor), frame.widthAnchor.constraint(equalToConstant: 250), frame.heightAnchor.constraint(equalToConstant: 250), x.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -30), x.centerXAnchor.constraint(equalTo: g.centerXAnchor), x.widthAnchor.constraint(equalToConstant: 170), x.heightAnchor.constraint(equalToConstant: 54)])
        let o = AVCaptureMetadataOutput()
        guard let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d), session.canAddInput(i), session.canAddOutput(o) else { note.text = "ما قدرت أفتح الكاميرا"; return }
        session.addInput(i); session.addOutput(o); o.setMetadataObjectsDelegate(self, queue: .main); if o.availableMetadataObjectTypes.contains(.qr) { o.metadataObjectTypes = [.qr] }
        let l = AVCaptureVideoPreviewLayer(session: session); l.videoGravity = .resizeAspectFill; view.layer.insertSublayer(l, at: 0); layer = l
    }
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); layer?.frame = view.bounds }
    override func viewWillAppear(_ a: Bool) { super.viewWillAppear(a); queue.async { if !self.session.inputs.isEmpty { self.session.startRunning() } } }
    override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); queue.async { self.session.stopRunning() } }
    @objc private func cancel() { dismiss(animated: true) }
    func metadataOutput(_ o: AVCaptureMetadataOutput, didOutput m: [AVMetadataObject], from c: AVCaptureConnection) {
        guard !done, let t = (m.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        if got?(t) == true { done = true; UINotificationFeedbackGenerator().notificationOccurred(.success); dismiss(animated: true) } else { note.text = "هذا مو رمز شاشة السيارة" }
    }
}
