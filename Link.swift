import Foundation
import CryptoKit
import Darwin

/// Talks to the car screen over the shared Wi-Fi or the phone's own hotspot, and finds it again when its address changes.
final class Link {
    static let port: UInt16 = 8088
    private let box = UserDefaults.standard, lock = NSLock()
    private var searchedAt = -60.0, proven = "", provenAt = -60.0, wrongKey = false
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    var key: String { box.string(forKey: "key") ?? "" }
    var paired: Bool { key.count == 20 }
    var codeChanged: Bool { lock.lock(); defer { lock.unlock() }; return wrongKey }

    func pair(_ code: String) -> Bool {
        let t = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = try! NSRegularExpression(pattern: "^http://(\\d{1,3}(?:\\.\\d{1,3}){3}):8088/#([a-z0-9]{20})$")
        guard let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let a = Range(m.range(at: 1), in: t), let b = Range(m.range(at: 2), in: t) else { return false }
        box.set(String(t[a]), forKey: "ip"); box.set(String(t[b]), forKey: "key")
        lock.lock(); searchedAt = -60; proven = ""; wrongKey = false; lock.unlock(); return true
    }
    /// Code 0 means the screen was not reached.
    func post(_ json: String) -> (Int, String) {
        guard paired else { return (0, "") }
        let ip = box.string(forKey: "ip") ?? ""
        if !ip.isEmpty, proves(ip, 1.2) { return send(ip, json) }
        guard let found = find() else { return (0, "") }
        return send(found, json)
    }
    private func send(_ ip: String, _ json: String) -> (Int, String) {
        guard var o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else { return (0, "") }
        o["k"] = key
        guard let body = try? JSONSerialization.data(withJSONObject: o), let a = Link.http(ip, "POST /api", body, 6) else { lock.lock(); proven = ""; lock.unlock(); return (0, "") }
        return a
    }
    /// The key is only sent to an address that has just shown that it knows the key.
    private func proves(_ ip: String, _ wait: Double) -> Bool {
        let k = key, id = ip + k
        lock.lock(); let known = id == proven && now - provenAt < 20; lock.unlock(); if known { return true }
        let n = (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        guard let a = Link.http(ip, "GET /hello?n=" + n, nil, wait), a.0 == 200 else { return false }
        let p = HMAC<SHA256>.authenticationCode(for: Data(("carhome:" + n).utf8), using: SymmetricKey(data: Data(k.utf8))).map { String(format: "%02x", $0) }.joined()
        lock.lock(); defer { lock.unlock() }
        if p == a.1 { proven = id; provenAt = now; wrongKey = false; return true }
        if a.1.count == 64 { wrongKey = true }
        return false
    }

    // MARK: sockets
    private static func open(_ ip: String, _ wait: Double) -> Int32? {
        var a = sockaddr_in(); a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size); a.sin_family = sa_family_t(AF_INET); a.sin_port = port.bigEndian
        guard inet_pton(AF_INET, ip, &a.sin_addr) == 1 else { return nil }
        let s = socket(AF_INET, SOCK_STREAM, 0); guard s >= 0 else { return nil }
        var one: Int32 = 1; setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(4))
        let f = fcntl(s, F_GETFL); _ = fcntl(s, F_SETFL, f | O_NONBLOCK)
        let r = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        if r != 0 {
            guard errno == EINPROGRESS else { close(s); return nil }
            var p = pollfd(fd: s, events: Int16(POLLOUT), revents: 0); var e: Int32 = 0; var l = socklen_t(4)
            guard poll(&p, 1, Int32(wait * 1000)) == 1, getsockopt(s, SOL_SOCKET, SO_ERROR, &e, &l) == 0, e == 0 else { close(s); return nil }
        }
        _ = fcntl(s, F_SETFL, f); return s
    }
    static func http(_ ip: String, _ what: String, _ body: Data?, _ wait: Double) -> (Int, String)? {
        guard let s = open(ip, min(wait, 1.5)) else { return nil }; defer { close(s) }
        var t = timeval(tv_sec: Int(wait), tv_usec: Int32((wait - wait.rounded(.down)) * 1_000_000)); let z = socklen_t(MemoryLayout<timeval>.size)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &t, z); setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &t, z)
        var o = Data("\(what) HTTP/1.1\r\nHost: \(ip):\(port)\r\n\(body.map { "Content-Length: \($0.count)\r\n" } ?? "")Connection: close\r\n\r\n".utf8); if let b = body { o.append(b) }
        var sent = 0
        while sent < o.count { let n = o.withUnsafeBytes { Darwin.send(s, $0.baseAddress! + sent, o.count - sent, 0) }; if n <= 0 { return nil }; sent += n }
        var r = Data(), b = [UInt8](repeating: 0, count: 8192)
        while r.count < 400_000 { let n = recv(s, &b, b.count, 0); if n < 0 { return nil }; if n == 0 { break }; r.append(contentsOf: b[0..<n]) }
        guard let cut = r.range(of: Data("\r\n\r\n".utf8)), let h = String(data: r[..<cut.lowerBound], encoding: .isoLatin1), h.hasPrefix("HTTP/"), let c = h.split(separator: " ").dropFirst().first.flatMap({ Int($0) }) else { return nil }
        return (c, String(decoding: r[cut.upperBound...], as: UTF8.self))
    }

    // MARK: finding the screen
    /// Every other address on the networks this phone shares, its own hotspot included; never the SIM card's.
    static func neighbours() -> [String] {
        var out: [String] = [], p: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&p) == 0 else { return [] }; defer { freeifaddrs(p) }
        var i = p
        while let x = i?.pointee { i = x.ifa_next
            let n = String(cString: x.ifa_name)
            guard n.hasPrefix("en") || n.hasPrefix("bridge") || n.hasPrefix("ap"), let sa = x.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), let m = x.ifa_netmask else { continue }
            let get = { (q: UnsafeMutablePointer<sockaddr>) in q.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) } }
            let me = get(sa), mask = max(get(m), 0xFFFF_FF00), first = me >> 24, second = me >> 16 & 255
            guard first == 10 || (first == 172 && (16...31).contains(second)) || (first == 192 && second == 168) else { continue }
            let net = me & mask, last = net | ~mask; guard last > net + 1 else { continue }
            for a in (net + 1)..<last where a != me { out.append("\(a >> 24).\(a >> 16 & 255).\(a >> 8 & 255).\(a & 255)") }
        }
        return out
    }
    private func find() -> String? {
        lock.lock(); if now - searchedAt < 8 { lock.unlock(); return nil }; searchedAt = now; wrongKey = false; lock.unlock()
        let q = DispatchQueue(label: "find", attributes: .concurrent), gate = DispatchSemaphore(value: 40), g = DispatchGroup(), l = NSLock(); var hit: String?
        for ip in Link.neighbours() {
            gate.wait(); l.lock(); let done = hit != nil; l.unlock(); if done { gate.signal(); break }
            q.async(group: g) { defer { gate.signal() }
                guard let s = Link.open(ip, 0.5) else { return }; close(s)
                if self.proves(ip, 1.5) || self.proves(ip, 1.5) { l.lock(); hit = ip; l.unlock() } }
        }
        _ = g.wait(timeout: .now() + 4); l.lock(); let r = hit; l.unlock()
        if let r = r { box.set(r, forKey: "ip") }
        return r
    }
}
