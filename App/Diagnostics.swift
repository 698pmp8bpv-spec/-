import UIKit
import WebKit

/// Collects what goes wrong while a page loads, so the cause can be read off the iPad.
final class Diagnostics {
    static let shared = Diagnostics()
    private var lines: [String] = []
    private let queue = DispatchQueue(label: "diagnostics")

    func log(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let line = f.string(from: Date()) + " " + s
        queue.sync {
            lines.append(line)
            if lines.count > 300 { lines.removeFirst(lines.count - 300) }
        }
        NSLog("[diag] %@", s)
    }

    func nativeReport(webView: WKWebView) -> String {
        let d = UIDevice.current
        var model = [CChar](repeating: 0, count: 64)
        var size = model.count
        sysctlbyname("hw.machine", &model, &size, nil, 0)
        let app = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        var out = [
            "=== AbwaabWeb \(app) diagnostics ===",
            "device: \(String(cString: model)) \(d.systemName) \(d.systemVersion)",
            "screen: \(Int(webView.bounds.width))x\(Int(webView.bounds.height)) pt, scale \(webView.scrollView.zoomScale)",
            "polyfills: \(AppConfig.injectPolyfills && Bundle.main.url(forResource: "polyfills", withExtension: "js") != nil)",
            "--- native log ---",
        ]
        queue.sync { out.append(contentsOf: lines) }
        return out.joined(separator: "\n")
    }

    /// Injected at document start in every frame: records JS errors, failed
    /// <script>/<link>/<img> loads, unhandled promise rejections and console.error.
    static let recorderJS = #"""
    (function () {
      if (window.__appDiag) return;
      var L = window.__appDiag = [];
      function add(t) { if (L.length < 300) L.push(new Date().toISOString().substr(11, 8) + ' ' + t); }
      window.addEventListener('error', function (e) {
        var t = e.target;
        if (t && t !== window && t.tagName) {
          add('LOAD FAIL <' + t.tagName.toLowerCase() + '> ' + (t.currentSrc || t.src || t.href || ''));
        } else {
          add('JS ERROR: ' + e.message + ' @ ' + (e.filename || '?') + ':' + (e.lineno || 0) + ':' + (e.colno || 0));
        }
      }, true);
      window.addEventListener('unhandledrejection', function (e) {
        var r = e.reason;
        add('PROMISE REJECT: ' + String((r && (r.stack || r.message)) || r).slice(0, 400));
      });
      var ce = console.error;
      console.error = function () {
        try {
          add('console.error: ' + [].map.call(arguments, function (a) {
            return a && a.message ? a.message : String(a);
          }).join(' ').slice(0, 300));
        } catch (x) {}
        return ce.apply(console, arguments);
      };
    })();
    """#

    /// Run on demand: summarizes the page (stylesheets, scripts, broken images, features).
    static let collectJS = #"""
    (function () {
      try {
        var L = window.__appDiag || [];
        var out = [];
        var links = [].slice.call(document.querySelectorAll('link[rel~="stylesheet"]'));
        var scripts = [].slice.call(document.scripts);
        var imgs = [].slice.call(document.images);
        var broken = imgs.filter(function (i) { return i.complete && i.naturalWidth === 0; });
        out.push('--- page ---');
        out.push('URL: ' + location.href);
        out.push('UA: ' + navigator.userAgent);
        out.push('title: ' + document.title);
        out.push('css: ' + links.length + ' <link>, ' + document.styleSheets.length + ' loaded, ' +
                 document.querySelectorAll('style').length + ' <style>');
        links.slice(0, 20).forEach(function (l) {
          out.push('  ' + (l.sheet ? 'ok  ' : 'FAIL') + ' ' + l.href);
        });
        out.push('scripts: ' + scripts.length);
        scripts.slice(0, 25).forEach(function (s) {
          if (s.src) out.push('  ' + s.src + (s.type ? ' [' + s.type + ']' : '') + (s.noModule ? ' [nomodule]' : ''));
        });
        out.push('images: ' + imgs.length + ', broken: ' + broken.length);
        broken.slice(0, 15).forEach(function (i) { out.push('  ' + (i.currentSrc || i.src)); });
        out.push('features: ' + ['fetch', 'Promise', 'IntersectionObserver', 'ResizeObserver', 'globalThis',
          'queueMicrotask', 'structuredClone', 'AbortController', 'BigInt'].map(function (k) {
            return k + '=' + (typeof window[k] !== 'undefined' ? 'y' : 'N');
          }).join(' '));
        out.push('framework: next=' + !!window.__NEXT_DATA__ + ' #__next=' + !!document.getElementById('__next') +
                 ' #root=' + !!document.getElementById('root') + ' bodyChildren=' + (document.body ? document.body.children.length : 0));
        out.push('--- page events (' + L.length + ') ---');
        return out.concat(L).join('\n');
      } catch (e) { return 'collect failed: ' + e; }
    })()
    """#
}

/// Shows the report with a Copy button (screenshot or paste it to get help).
final class DiagnosticsViewController: UIViewController {
    private let report: String
    init(report: String) { self.report = report; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = AppConfig.diagnosticsTitle
        view.backgroundColor = .white
        let tv = UITextView()
        tv.isEditable = false
        tv.text = report
        tv.font = UIFont(name: "Menlo", size: 11) ?? UIFont.systemFont(ofSize: 11)
        tv.textAlignment = .left
        tv.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tv)
        NSLayoutConstraint.activate([
            tv.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tv.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tv.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            tv.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
        ])
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: AppConfig.copyTitle, style: .plain,
                                                           target: self, action: #selector(copyReport))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: AppConfig.closeTitle, style: .done,
                                                            target: self, action: #selector(close))
    }

    @objc private func copyReport() {
        UIPasteboard.general.string = report
        navigationItem.leftBarButtonItem?.title = "✓"
    }

    @objc private func close() { dismiss(animated: true) }
}
