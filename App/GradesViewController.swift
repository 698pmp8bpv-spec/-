import UIKit

/// Home screen: one big button per grade.
final class GradesViewController: UIViewController {

    private let stack = UIStackView()
    private let footer = UILabel()
    private var buttons: [UIButton] = []

    private let colors: [UIColor] = [
        UIColor(red: 0.16, green: 0.45, blue: 0.78, alpha: 1),
        UIColor(red: 0.11, green: 0.60, blue: 0.53, alpha: 1),
        UIColor(red: 0.85, green: 0.47, blue: 0.13, alpha: 1),
        UIColor(red: 0.62, green: 0.27, blue: 0.67, alpha: 1),
        UIColor(red: 0.80, green: 0.25, blue: 0.27, alpha: 1),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "أدلـــــــــة"
        view.backgroundColor = UIColor(white: 0.96, alpha: 1)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "تحميل الكل", style: .plain,
                                                            target: self, action: #selector(downloadEverything))
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "حول", style: .plain,
                                                           target: self, action: #selector(showAbout))

        stack.axis = .vertical
        stack.spacing = 16
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)

        for (i, g) in Catalog.grades.enumerated() {
            let b = UIButton(type: .custom)
            b.backgroundColor = colors[i % colors.count]
            b.layer.cornerRadius = 18
            b.titleLabel?.numberOfLines = 2
            b.titleLabel?.textAlignment = .center
            b.tag = i
            b.addTarget(self, action: #selector(openGrade(_:)), for: .touchUpInside)
            b.addTarget(self, action: #selector(press(_:)), for: [.touchDown, .touchDragEnter])
            b.addTarget(self, action: #selector(release(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
            b.accessibilityLabel = g.name
            buttons.append(b)
            stack.addArrangedSubview(b)
        }

        footer.font = UIFont.systemFont(ofSize: 14)
        footer.textColor = .darkGray
        footer.textAlignment = .center
        footer.numberOfLines = 2
        footer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(footer)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -32),
            stack.bottomAnchor.constraint(equalTo: footer.topAnchor, constant: -16),
            footer.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
            footer.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -16),
            footer.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -12),
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                               name: GuideStore.changed, object: nil)
        refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refresh()
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func refresh() {
        let store = GuideStore.shared
        for (i, g) in Catalog.grades.enumerated() where i < buttons.count {
            let done = store.downloadedCount(in: g.guides)
            let text = NSMutableAttributedString(string: g.name + "\n", attributes: [
                .font: UIFont.boldSystemFont(ofSize: 30), .foregroundColor: UIColor.white])
            let sub = done == g.guides.count ? "✓ كل الأدلة محفوظة (\(g.guides.count))"
                                              : "\(g.guides.count) دليل · المحفوظ \(done)"
            text.append(NSAttributedString(string: sub, attributes: [
                .font: UIFont.systemFont(ofSize: 17), .foregroundColor: UIColor(white: 1, alpha: 0.9)]))
            buttons[i].setAttributedTitle(text, for: .normal)
        }
        let all = Catalog.allGuides
        footer.text = "المحفوظ على الجهاز: \(store.downloadedCount(in: all)) من \(all.count) · " +
                      "\(Catalog.format(bytes: store.downloadedBytes())) · المساحة الفارغة \(Catalog.format(bytes: store.freeDiskBytes()))"
    }

    @objc private func press(_ b: UIButton) {
        UIView.animate(withDuration: 0.1) { b.transform = CGAffineTransform(scaleX: 0.97, y: 0.97); b.alpha = 0.85 }
    }

    @objc private func release(_ b: UIButton) {
        UIView.animate(withDuration: 0.15) { b.transform = .identity; b.alpha = 1 }
    }

    @objc private func openGrade(_ b: UIButton) {
        let grade = Catalog.grades[b.tag]
        navigationController?.pushViewController(GuidesViewController(grade: grade), animated: true)
    }

    @objc private func downloadEverything() {
        DownloadPrompt.confirm(guides: Catalog.allGuides, what: "كل الأدلة لكل الصفوف", from: self,
                               barButton: navigationItem.rightBarButtonItem)
    }

    @objc private func showAbout() {
        let msg = "تطبيق شخصي يجمع روابط أدلة المعلم للمواد الأساسية (الصف 8–12) من موقع \(Catalog.file.source).\n\n" +
                  "اضغط على أي دليل مرة واحدة ليتم تحميله وحفظه، وبعدها يفتح بدون إنترنت.\n\n" +
                  "جميع حقوق الأدلة محفوظة لوزارة التربية والتعليم بسلطنة عُمان.\nتحديث القائمة: \(Catalog.file.updated)"
        let a = UIAlertController(title: "أدلـــــــــة", message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "حسناً", style: .default, handler: nil))
        present(a, animated: true)
    }
}

/// Shared "download all" confirmation with size and free-space check.
enum DownloadPrompt {
    static func confirm(guides: [Guide], what: String, from vc: UIViewController, barButton: UIBarButtonItem?) {
        let store = GuideStore.shared
        let missing = guides.filter { !store.isDownloaded($0) }
        if missing.isEmpty {
            let a = UIAlertController(title: nil, message: "كل الأدلة محفوظة على الجهاز ✓", preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "حسناً", style: .default, handler: nil))
            vc.present(a, animated: true); return
        }
        let need = missing.reduce(Int64(0)) { $0 + $1.size }
        let free = store.freeDiskBytes()
        var msg = "سيتم تحميل \(missing.count) دليل (\(Catalog.format(bytes: need))).\n" +
                  "المساحة الفارغة: \(Catalog.format(bytes: free)).\n\nاترك التطبيق مفتوحاً حتى ينتهي التحميل."
        if free > 0 && need > free - 300 * 1_048_576 {
            msg += "\n\n⚠️ المساحة قد لا تكفي."
        }
        let a = UIAlertController(title: "تحميل " + what, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "إلغاء", style: .cancel, handler: nil))
        if store.isBusy {
            a.addAction(UIAlertAction(title: "إيقاف كل التحميلات", style: .destructive) { _ in store.cancelAll() })
        }
        a.addAction(UIAlertAction(title: "تحميل", style: .default) { _ in store.enqueue(missing) })
        vc.present(a, animated: true)
    }
}
