import UIKit

/// One grade: a section per subject, a row per guide (semester / part).
final class GuidesViewController: UITableViewController {

    private let grade: GradeEntry
    private let sections: [(name: String, guides: [Guide])]
    private var openWhenDone: String?

    init(grade: GradeEntry) {
        self.grade = grade
        self.sections = grade.subjects
        super.init(style: .grouped)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = grade.name
        tableView.rowHeight = 64
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "تحميل أدلة الصف", style: .plain,
                                                            target: self, action: #selector(downloadGrade))
        NotificationCenter.default.addObserver(self, selector: #selector(storeChanged(_:)),
                                               name: GuideStore.changed, object: nil)
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    @objc private func downloadGrade() {
        DownloadPrompt.confirm(guides: grade.guides, what: "أدلة " + grade.name, from: self,
                               barButton: navigationItem.rightBarButtonItem)
    }

    // MARK: - Table

    override func numberOfSections(in tableView: UITableView) -> Int { return sections.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return sections[section].name
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return sections[section].guides.count
    }

    private func guide(at ip: IndexPath) -> Guide { return sections[ip.section].guides[ip.row] }

    override func tableView(_ tableView: UITableView, cellForRowAt ip: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "g")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "g")
        configure(cell, with: guide(at: ip))
        return cell
    }

    private func configure(_ cell: UITableViewCell, with g: Guide) {
        cell.textLabel?.text = "دليل المعلم · " + g.part
        cell.textLabel?.font = UIFont.boldSystemFont(ofSize: 17)
        cell.textLabel?.textAlignment = .natural
        cell.detailTextLabel?.textAlignment = .natural
        cell.detailTextLabel?.font = UIFont.systemFont(ofSize: 14)
        cell.accessoryView = nil
        cell.accessoryType = .none
        switch GuideStore.shared.state(of: g) {
        case .downloaded:
            cell.detailTextLabel?.text = "✓ محفوظ على الجهاز · يفتح بدون إنترنت · \(g.sizeText)"
            cell.detailTextLabel?.textColor = UIColor(red: 0.1, green: 0.55, blue: 0.3, alpha: 1)
            cell.accessoryType = .disclosureIndicator
        case .downloading(let p):
            cell.detailTextLabel?.text = "جاري التحميل \(Int(p * 100))٪ من \(g.sizeText) · اضغط للإيقاف"
            cell.detailTextLabel?.textColor = .darkGray
            let spinner = UIActivityIndicatorView(style: .gray)
            spinner.startAnimating()
            cell.accessoryView = spinner
        case .queued:
            cell.detailTextLabel?.text = "في قائمة الانتظار · \(g.sizeText)"
            cell.detailTextLabel?.textColor = .darkGray
        case .failed(let why):
            cell.detailTextLabel?.text = "تعذّر التحميل: \(why) · اضغط للمحاولة مرة أخرى"
            cell.detailTextLabel?.textColor = UIColor(red: 0.75, green: 0.2, blue: 0.15, alpha: 1)
        case .notDownloaded:
            cell.detailTextLabel?.text = "اضغط للتحميل والفتح · \(g.sizeText)"
            cell.detailTextLabel?.textColor = .gray
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt ip: IndexPath) {
        tableView.deselectRow(at: ip, animated: true)
        let g = guide(at: ip)
        let store = GuideStore.shared
        switch store.state(of: g) {
        case .downloaded:
            open(g)
        case .downloading, .queued:
            store.cancel(g)
            if openWhenDone == g.id { openWhenDone = nil }
        case .notDownloaded, .failed:
            openWhenDone = g.id
            store.download(g)
        }
    }

    private func open(_ g: Guide) {
        navigationController?.pushViewController(PDFViewController(guide: g), animated: true)
    }

    // Swipe to delete a saved guide (frees space; it can be downloaded again).
    override func tableView(_ tableView: UITableView, canEditRowAt ip: IndexPath) -> Bool {
        return GuideStore.shared.isDownloaded(guide(at: ip))
    }

    override func tableView(_ tableView: UITableView, titleForDeleteConfirmationButtonForRowAt ip: IndexPath) -> String? {
        return "حذف من الجهاز"
    }

    override func tableView(_ tableView: UITableView, commit style: UITableViewCell.EditingStyle, forRowAt ip: IndexPath) {
        if style == .delete {
            GuideStore.shared.delete(guide(at: ip))
            tableView.reloadRows(at: [ip], with: .automatic)
        }
    }

    // MARK: - Live updates

    @objc private func storeChanged(_ n: Notification) {
        guard let id = n.object as? String else { tableView.reloadData(); return }
        for (s, sec) in sections.enumerated() {
            if let r = sec.guides.firstIndex(where: { $0.id == id }) {
                let ip = IndexPath(row: r, section: s)
                if let cell = tableView.cellForRow(at: ip) { configure(cell, with: sec.guides[r]) }
                if openWhenDone == id, GuideStore.shared.isDownloaded(sec.guides[r]),
                   navigationController?.topViewController === self {
                    openWhenDone = nil
                    open(sec.guides[r])
                }
            }
        }
    }
}
