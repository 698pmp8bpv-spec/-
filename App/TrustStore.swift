import Foundation
import Security

/// iOS 12's built-in root store is years old, so sites with newer certificate
/// chains fail there (styles, images and scripts silently don't load).
/// This keeps full certificate + hostname validation, but also accepts chains that end
/// at a current Mozilla root (Web/roots.txt, from certifi's cacert.pem).
enum TrustStore {

    static let anchors: [SecCertificate] = {
        guard let url = Bundle.main.url(forResource: "roots", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            guard let der = Data(base64Encoded: String(line)) else { return nil }
            return SecCertificateCreateWithData(nil, der as CFData)
        }
    }()

    enum Result { case system, updatedRoots, failed(String) }

    static func evaluate(_ trust: SecTrust) -> Result {
        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) { return .system }
        let firstError = (error as Error?)?.localizedDescription ?? "?"
        guard !anchors.isEmpty else { return .failed(firstError + " (no bundled roots)") }
        SecTrustSetAnchorCertificates(trust, anchors as CFArray)
        SecTrustSetAnchorCertificatesOnly(trust, false)   // system roots still count too
        var error2: CFError?
        if SecTrustEvaluateWithError(trust, &error2) { return .updatedRoots }
        return .failed(firstError + " | with updated roots: " + ((error2 as Error?)?.localizedDescription ?? "?"))
    }
}
