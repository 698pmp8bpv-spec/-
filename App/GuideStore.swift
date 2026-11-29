import UIKit

/// Downloads guides once and keeps them in Documents/Guides so they open without internet.
final class GuideStore: NSObject {

    static let shared = GuideStore()
    /// Posted (object = guide id) whenever a guide's state or progress changes.
    static let changed = Notification.Name("GuideStoreChanged")

    enum State {
        case notDownloaded
        case queued
        case downloading(Double)
        case downloaded
        case failed(String)
    }

    private let maxConcurrent = 2
    private var active: [String: URLSessionDownloadTask] = [:]
    private var progress: [String: Double] = [:]
    private var waiting: [Guide] = []
    private var errors: [String: String] = [:]
    private var byID: [String: Guide] = [:]

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 60 * 60
        cfg.httpMaximumConnectionsPerHost = maxConcurrent
        return URLSession(configuration: cfg, delegate: self, delegateQueue: OperationQueue.main)
    }()

    let folder: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("Guides", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: nil)
        return dir
    }()

    override init() {
        super.init()
        for g in Catalog.allGuides { byID[g.id] = g }
    }

    // MARK: - Queries

    func fileURL(for g: Guide) -> URL { return folder.appendingPathComponent(g.id + ".pdf") }

    func isDownloaded(_ g: Guide) -> Bool {
        return FileManager.default.fileExists(atPath: fileURL(for: g).path)
    }

    func state(of g: Guide) -> State {
        if isDownloaded(g) { return .downloaded }
        if active[g.id] != nil { return .downloading(progress[g.id] ?? 0) }
        if waiting.contains(where: { $0.id == g.id }) { return .queued }
        if let e = errors[g.id] { return .failed(e) }
        return .notDownloaded
    }

    var isBusy: Bool { return !active.isEmpty || !waiting.isEmpty }

    func downloadedCount(in list: [Guide]) -> Int { return list.filter { isDownloaded($0) }.count }

    func downloadedBytes() -> Int64 {
        return Catalog.allGuides.filter { isDownloaded($0) }.reduce(0) { $0 + $1.size }
    }

    func freeDiskBytes() -> Int64 {
        let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
        return (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: - Actions

    func download(_ g: Guide) { enqueue([g]) }

    func enqueue(_ list: [Guide]) {
        for g in list where !isDownloaded(g) && active[g.id] == nil && !waiting.contains(where: { $0.id == g.id }) {
            errors[g.id] = nil
            waiting.append(g)
            notify(g.id)
        }
        pump()
    }

    func cancel(_ g: Guide) {
        waiting.removeAll { $0.id == g.id }
        active[g.id]?.cancel()
        active[g.id] = nil
        progress[g.id] = nil
        notify(g.id)
        pump()
    }

    func cancelAll() {
        waiting.removeAll()
        for (_, t) in active { t.cancel() }
        active.removeAll()
        progress.removeAll()
        notify(nil)
        updateIdleTimer()
    }

    func delete(_ g: Guide) {
        try? FileManager.default.removeItem(at: fileURL(for: g))
        UserDefaults.standard.removeObject(forKey: "page-" + g.id)
        notify(g.id)
    }

    private func pump() {
        while active.count < maxConcurrent, !waiting.isEmpty {
            let g = waiting.removeFirst()
            guard let url = g.remoteURL else { errors[g.id] = "رابط غير صالح"; notify(g.id); continue }
            let task = session.downloadTask(with: url)
            task.taskDescription = g.id
            active[g.id] = task
            progress[g.id] = 0
            task.resume()
            notify(g.id)
        }
        updateIdleTimer()
    }

    /// Keep the iPad awake while downloading (downloads stop if the app is closed).
    private func updateIdleTimer() {
        UIApplication.shared.isIdleTimerDisabled = isBusy
    }

    private func notify(_ id: String?) {
        NotificationCenter.default.post(name: GuideStore.changed, object: id)
    }

    private func finish(_ id: String, error: String?) {
        active[id] = nil
        progress[id] = nil
        if let e = error { errors[id] = e }
        notify(id)
        pump()
    }
}

extension GuideStore: URLSessionDownloadDelegate {

    /// iOS 12's root certificates are old: validate with the bundled current roots too.
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil); return
        }
        switch TrustStore.evaluate(trust) {
        case .system: completionHandler(.performDefaultHandling, nil)
        case .updatedRoots: completionHandler(.useCredential, URLCredential(trust: trust))
        case .failed: completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription else { return }
        var expected = totalBytesExpectedToWrite
        if expected <= 0, let g = byID[id] { expected = g.size }
        let p = expected > 0 ? Double(totalBytesWritten) / Double(expected) : 0
        let old = progress[id] ?? 0
        if p - old >= 0.01 || p >= 1 {   // don't flood the UI
            progress[id] = min(p, 1)
            notify(id)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let id = downloadTask.taskDescription, let g = byID[id] else { return }
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { errors[id] = "خطأ من الموقع (\(status))"; return }
        // Make sure it really is a PDF and not an error page.
        if let h = try? FileHandle(forReadingFrom: location) {
            let head = h.readData(ofLength: 5)
            h.closeFile()
            if String(data: head, encoding: .ascii)?.hasPrefix("%PDF") != true {
                errors[id] = "الملف المستلم ليس PDF"; return
            }
        }
        var dest = fileURL(for: g)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true      // big files: keep them out of iCloud backup
            try? dest.setResourceValues(values)
        } catch {
            errors[id] = "تعذّر حفظ الملف: \(error.localizedDescription)"
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let id = task.taskDescription else { return }
        if let e = error as NSError? {
            if e.code == NSURLErrorCancelled { finish(id, error: nil); return }
            let msg: String
            switch e.code {
            case NSURLErrorNotConnectedToInternet: msg = "لا يوجد اتصال بالإنترنت"
            case NSURLErrorTimedOut: msg = "انتهت مهلة الاتصال"
            case NSURLErrorServerCertificateUntrusted, NSURLErrorSecureConnectionFailed: msg = "مشكلة في شهادة الأمان"
            default: msg = e.localizedDescription
            }
            finish(id, error: msg)
        } else {
            finish(id, error: errors[id])
        }
    }
}
