import Foundation

/// The app is written in Turkish. L("…") gives the same text in English when that is the app's
/// language, from Resources/en.txt. What stands in \( ) becomes {} in the key.
func L(_ p: Phrase) -> String { L10n.fill(L10n.english ? L10n.table[p.key] ?? p.key : p.key, p.args) }

struct Phrase: ExpressibleByStringInterpolation {
    let key: String, args: [String]
    init(stringLiteral v: String) { key = v; args = [] }
    init(stringInterpolation i: StringInterpolation) { key = i.key; args = i.args }
    struct StringInterpolation: StringInterpolationProtocol {
        var key = "", args: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ s: String) { key += s }
        mutating func appendInterpolation<T>(_ v: T) { key += "{}"; args.append("\(v)") }
    }
}

enum L10n {
    /// Chosen by macOS from the user's languages, or from what is picked in Settings. Tests run in Turkish.
    static let english: Bool = {
        let a = CommandLine.arguments
        if a.contains("--en") { return true }
        if ["--selftest", "--snapshot", "--livetest"].contains(where: a.contains) { return false }
        return Bundle.main.preferredLocalizations.first?.hasPrefix("en") ?? false
    }()
    static let table: [String: String] = {
        guard let u = Bundle.main.url(forResource: "en", withExtension: "txt"), let s = try? String(contentsOf: u, encoding: .utf8) else { return [:] }
        return parse(s)
    }()
    static func parse(_ s: String) -> [String: String] {
        var d: [String: String] = [:]
        for l in s.split(separator: "\n") {
            let f = l.split(separator: "\t", maxSplits: 1).map { $0.replacingOccurrences(of: "\\n", with: "\n") }
            if f.count == 2 { d[f[0]] = f[1] }
        }
        return d
    }
    /// {} takes the values in order; {0} and {1} name them when the order differs.
    static func fill(_ t: String, _ args: [String]) -> String {
        guard !args.isEmpty else { return t }
        var out = "", rest = Substring(t), next = 0
        while let o = rest.firstIndex(of: "{") {
            out += rest[..<o]
            let after = rest.index(after: o)
            if let c = rest[after...].firstIndex(of: "}"), case let name = rest[after..<c], name.isEmpty || Int(name) != nil {
                let i = Int(name) ?? next
                next += 1
                if args.indices.contains(i) { out += args[i] }
                rest = rest[rest.index(after: c)...]
            } else { out += "{"; rest = rest[after...] }
        }
        return out + rest
    }
    /// "" follows macOS. It takes effect when the app opens again.
    static var chosen: String {
        get { (UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "")?["AppleLanguages"] as? [String])?.first.map { $0.hasPrefix("tr") ? "tr" : "en" } ?? "" }
        set { if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([newValue], forKey: "AppleLanguages") } }
    }
}
