import Foundation

/// One teacher's guide (a PDF on the web, saved on the iPad after the first download).
struct Guide: Codable {
    let id: String
    let subject: String
    let part: String
    let title: String
    let url: String
    let size: Int64

    var remoteURL: URL? { return URL(string: url) }
    var sizeText: String { return Catalog.format(bytes: size) }
}

struct GradeEntry: Codable {
    let grade: Int
    let name: String
    let guides: [Guide]

    /// Guides grouped by subject, in catalog order.
    var subjects: [(name: String, guides: [Guide])] {
        var order: [String] = []
        var groups: [String: [Guide]] = [:]
        for g in guides {
            if groups[g.subject] == nil { order.append(g.subject); groups[g.subject] = [] }
            groups[g.subject]?.append(g)
        }
        return order.map { (name: $0, guides: groups[$0] ?? []) }
    }

    var totalSize: Int64 { return guides.reduce(0) { $0 + $1.size } }
}

struct CatalogFile: Codable {
    let source: String
    let updated: String
    let grades: [GradeEntry]
}

/// The list of guides is bundled inside the app (Resources/guides.json), so all menus work offline.
enum Catalog {
    static let file: CatalogFile = {
        guard let url = Bundle.main.url(forResource: "guides", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(CatalogFile.self, from: data) else {
            return CatalogFile(source: "", updated: "", grades: [])
        }
        return file
    }()

    static var grades: [GradeEntry] { return file.grades }
    static var allGuides: [Guide] { return grades.flatMap { $0.guides } }

    static func format(bytes: Int64) -> String {
        let mb = Double(bytes) / 1_048_576
        if mb >= 1024 { return String(format: "%.1f جيجا", mb / 1024) }
        if mb >= 1 { return String(format: "%.0f ميجا", mb.rounded()) }
        return String(format: "%.0f كيلو", Double(bytes) / 1024)
    }
}
