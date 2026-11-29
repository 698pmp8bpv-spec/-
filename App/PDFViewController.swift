import UIKit
import PDFKit

/// Native PDF reader (PDFKit, iOS 11+). Opens the saved file, so it works offline.
final class PDFViewController: UIViewController {

    private let guide: Guide
    private let pdfView = PDFView()
    private let pageLabel = UILabel()
    private var pageKey: String { return "page-" + guide.id }

    init(guide: Guide) {
        self.guide = guide
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = guide.subject + " · " + guide.part
        view.backgroundColor = UIColor(white: 0.9, alpha: 1)

        pdfView.translatesAutoresizingMaskIntoConstraints = false
        pdfView.displayMode = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.autoScales = true
        pdfView.semanticContentAttribute = .forceLeftToRight   // pages are not mirrored
        pdfView.backgroundColor = UIColor(white: 0.9, alpha: 1)
        view.addSubview(pdfView)

        pageLabel.translatesAutoresizingMaskIntoConstraints = false
        pageLabel.font = UIFont.boldSystemFont(ofSize: 14)
        pageLabel.textColor = .white
        pageLabel.backgroundColor = UIColor(white: 0, alpha: 0.6)
        pageLabel.textAlignment = .center
        pageLabel.layer.cornerRadius = 12
        pageLabel.clipsToBounds = true
        view.addSubview(pageLabel)

        NSLayoutConstraint.activate([
            pdfView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            pdfView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            pdfView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pdfView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            pageLabel.heightAnchor.constraint(equalToConstant: 28),
            pageLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 130),
        ])

        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(title: "انتقال لصفحة", style: .plain, target: self, action: #selector(goToPage)),
            UIBarButtonItem(barButtonSystemItem: .action, target: self, action: #selector(share(_:))),
        ]

        let url = GuideStore.shared.fileURL(for: guide)
        guard let doc = PDFDocument(url: url) else {
            showProblem("تعذّر فتح الملف. احذفه من القائمة (اسحب لليسار) وحمّله من جديد.")
            return
        }
        pdfView.document = doc

        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged),
                                               name: .PDFViewPageChanged, object: pdfView)

        // Return to where you stopped last time.
        let last = UserDefaults.standard.integer(forKey: pageKey)
        if last > 0, let page = doc.page(at: min(last, doc.pageCount - 1)) {
            DispatchQueue.main.async { self.pdfView.go(to: page) }
        }
        pageChanged()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        pdfView.minScaleFactor = pdfView.scaleFactorForSizeToFit
        pdfView.maxScaleFactor = max(4, pdfView.scaleFactorForSizeToFit * 4)
    }

    @objc private func pageChanged() {
        guard let doc = pdfView.document, let page = pdfView.currentPage else { return }
        let index = doc.index(for: page)
        pageLabel.text = "  صفحة \(index + 1) من \(doc.pageCount)  "
        UserDefaults.standard.set(index, forKey: pageKey)
    }

    @objc private func goToPage() {
        guard let doc = pdfView.document else { return }
        let a = UIAlertController(title: "انتقال لصفحة", message: "من 1 إلى \(doc.pageCount)", preferredStyle: .alert)
        a.addTextField { $0.keyboardType = .numberPad; $0.textAlignment = .center }
        a.addAction(UIAlertAction(title: "إلغاء", style: .cancel, handler: nil))
        a.addAction(UIAlertAction(title: "انتقال", style: .default) { [weak self, weak a] _ in
            let digits = (a?.textFields?.first?.text ?? "").applyingTransform(.toLatin, reverse: false) ?? ""
            if let n = Int(digits.trimmingCharacters(in: .whitespaces)), n >= 1, n <= doc.pageCount,
               let page = doc.page(at: n - 1) {
                self?.pdfView.go(to: page)
            }
        })
        present(a, animated: true)
    }

    /// Open in Books / Files / Filza, print, etc.
    @objc private func share(_ sender: UIBarButtonItem) {
        let url = GuideStore.shared.fileURL(for: guide)
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.barButtonItem = sender   // required on iPad
        present(vc, animated: true)
    }

    private func showProblem(_ msg: String) {
        let a = UIAlertController(title: nil, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "حسناً", style: .default) { [weak self] _ in
            self?.navigationController?.popViewController(animated: true)
        })
        present(a, animated: true)
    }
}
