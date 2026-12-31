import AppKit

/// Sums, percentages and units typed into the search field. Numbers are read and
/// written the Turkish way: 1.250,50.
enum Calc {
    struct Answer: Equatable { let title: String, detail: String, copy: String }

    static func answer(_ raw: String) -> Answer? {
        let s = raw.trimmingCharacters(in: CharacterSet(charactersIn: " =?\n\t"))
        guard s.count <= 120, s.contains(where: \.isNumber) else { return nil }
        return percent(s) ?? sum(s) ?? convert(s)
    }

    // MARK: Numbers

    /// "1.250" is a thousand, "1.5" one and a half, "1,20" one and twenty.
    static func number(_ t: String, english: Bool = L10n.english) -> Double? {
        let dots = t.filter { $0 == "." }.count, commas = t.filter { $0 == "," }.count
        func grouped(_ c: Character) -> Bool { let p = t.split(separator: c, omittingEmptySubsequences: false); return (1...3).contains(p[0].count) && p[0] != "0" && p.dropFirst().allSatisfy { $0.count == 3 } }
        var n = t
        if dots > 0, commas > 0 {
            let commaLast = t.lastIndex(of: ",")! > t.lastIndex(of: ".")!
            n = n.replacingOccurrences(of: commaLast ? "." : ",", with: "").replacingOccurrences(of: ",", with: ".")
        } else if english, dots == 1 {} else if english, commas > 0 { guard grouped(",") else { return nil }; n = n.replacingOccurrences(of: ",", with: "") }
        else if dots > 0 { if grouped(".") { n = n.replacingOccurrences(of: ".", with: "") } }
        else if commas > 1 { guard grouped(",") else { return nil }; n = n.replacingOccurrences(of: ",", with: "") }
        else { n = n.replacingOccurrences(of: ",", with: ".") }
        return Double(n)
    }
    static func text(_ v: Double, grouping: Bool = true) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: L10n.english ? "en_US" : "tr_TR"); f.numberStyle = .decimal; f.usesGroupingSeparator = grouping
        let a = abs(v)
        f.maximumFractionDigits = a >= 100 || a == 0 ? 2 : a >= 1 ? 4 : min(12, 3 - Int(floor(log10(a))))
        return f.string(from: NSNumber(value: v == 0 ? 0 : v)) ?? "\(v)"
    }
    private static func result(_ v: Double, _ how: String) -> Answer? {
        guard v.isFinite, abs(v) < 1e15 else { return nil }
        return Answer(title: text(v), detail: how, copy: text(v, grouping: false))
    }

    // MARK: Percentages

    /// "%18 / 4500", "%18 4500", "4500 %18" and "4500'ün %18'i" all ask for the part.
    private static func percent(_ s: String) -> Answer? {
        let a: String, b: String
        if let m = s.wholeMatch(of: /([\d.,]+)\s*%\s*of\s+([\d.,]+)/) { a = String(m.1); b = String(m.2) }
        else if let m = s.wholeMatch(of: /%\s*([\d.,]+)\s*(?:[\/x×*]\s*)?([\d.,]+)/) { a = String(m.1); b = String(m.2) }
        else if let m = s.wholeMatch(of: /([\d.,]+)(?:['’]?\p{L}{1,4})?\s*%\s*([\d.,]+)(?:['’]?\p{L}{1,3})?/) { a = String(m.2); b = String(m.1) }
        else { return nil }
        guard let p = number(a), let n = number(b) else { return nil }
        return result(n * p / 100, L("\(text(n)) sayısının %\(text(p)) kadarı"))
    }

    // MARK: Sums

    private enum Token: Equatable { case num(Double), pct(Double), op(Character) }
    private static func tokens(_ s: String) -> [Token]? {
        var out: [Token] = [], i = s.startIndex, pct = false
        while i < s.endIndex {
            let c = s[i]
            if c.isWhitespace { i = s.index(after: i); continue }
            if c.isASCII, c.isNumber || ((c == "," || c == ".") && s.index(after: i) < s.endIndex && s[s.index(after: i)].isNumber) {
                var j = i
                while j < s.endIndex, s[j].isASCII, s[j].isNumber || s[j] == "." || s[j] == "," { j = s.index(after: j) }
                guard let n = number(String(s[i..<j])) else { return nil }
                i = j
                if !pct, i < s.endIndex, s[i] == "%" { i = s.index(after: i); pct = true }
                out.append(pct ? .pct(n) : .num(n)); pct = false
                continue
            }
            if c == "%" { guard !pct else { return nil }; pct = true; i = s.index(after: i); continue }
            let o: Character
            switch c { case "x", "X", "×", "*": o = "*"; case "÷", "/", ":": o = "/"; case "−", "–", "-": o = "-"; case "+", "^", "(", ")": o = c; default: return nil }
            guard !pct else { return nil }
            out.append(.op(o)); i = s.index(after: i)
        }
        return pct ? nil : out
    }
    private static func sum(_ s: String) -> Answer? {
        // A date or a phone number is not a sum.
        if s.wholeMatch(of: /\d{1,4}[-\/.]\d{1,2}[-\/.]\d{1,4}/) != nil || s.wholeMatch(of: /\+?[\d\s()]+(?:-\d+)*/) != nil && !s.contains("(") && (s.hasPrefix("0") || s.hasPrefix("+")) { return nil }
        guard let t = tokens(s), t.count >= 3, t.contains(where: { if case .op(let c) = $0 { return "+-*/^".contains(c) } else { return false } }) else { return nil }
        var i = 0
        func peek() -> Token? { i < t.count ? t[i] : nil }
        func take(_ c: Character) -> Bool { if peek() == .op(c) { i += 1; return true } else { return false } }
        func atom() -> Double? {
            switch peek() {
            case .num(let n): i += 1; return n
            case .pct(let n): i += 1; return n / 100
            case .op("("): i += 1; guard let v = add(), take(")") else { return nil }; return v
            default: return nil
            }
        }
        func power() -> Double? { guard let b = atom() else { return nil }; guard take("^") else { return b }; return signed().map { pow(b, $0) } }
        func signed() -> Double? { if take("-") { return signed().map { -$0 } }; if take("+") { return signed() }; return power() }
        func times() -> Double? {
            guard var v = signed() else { return nil }
            while true {
                if take("*") { guard let r = signed() else { return nil }; v *= r }
                else if take("/") { guard let r = signed(), r != 0 else { return nil }; v /= r }
                else { return v }
            }
        }
        func add() -> Double? {
            guard var v = times() else { return nil }
            while true {
                let sign: Double
                if take("+") { sign = 1 } else if take("-") { sign = -1 } else { return v }
                // 4500 + %18 adds eighteen percent of what stands before it.
                if case .pct(let p)? = peek(), i + 1 == t.count || t[i + 1] == .op("+") || t[i + 1] == .op("-") || t[i + 1] == .op(")") { i += 1; v *= 1 + sign * p / 100; continue }
                guard let r = times() else { return nil }
                v += sign * r
            }
        }
        guard let v = add(), i == t.count else { return nil }
        return result(v, s)
    }

    // MARK: Units

    private struct Unit { let kind: Int, factor: Double, name: String, pair: String; var shift = 0.0 }
    private static let units: [String: Unit] = {
        var d: [String: Unit] = [:]
        func u(_ kind: Int, _ f: Double, _ name: String, _ pair: String, _ names: String, shift: Double = 0) { for n in names.split(separator: ",") { d[String(n)] = Unit(kind: kind, factor: f, name: name, pair: pair, shift: shift) } }
        u(0, 0.001, "mm", "inc", "mm,milimetre"); u(0, 0.01, "cm", "inc", "cm,santim,santimetre"); u(0, 1, "m", "ft", "m,metre"); u(0, 1000, "km", "mil", "km,kilometre")
        u(0, 0.0254, "inç", "cm", "inc,inch,in"); u(0, 0.3048, "ft", "m", "ft,feet,foot,ayak,fit"); u(0, 0.9144, "yarda", "m", "yarda,yard,yd"); u(0, 1609.344, "mil", "km", "mil,mile,miles,mi"); u(0, 1852, "deniz mili", "km", "deniz mili,nm")
        u(1, 0.001, "g", "oz", "g,gr,gram"); u(1, 1, "kg", "lb", "kg,kilo,kilogram"); u(1, 1000, "ton", "lb", "ton"); u(1, 0.45359237, "lb", "kg", "lb,lbs,pound,libre"); u(1, 0.028349523125, "oz", "gram", "oz,ons,ounce")
        u(2, 1, "°C", "fahrenheit", "c,°c,santigrat,celsius,derece"); u(2, 5 / 9, "°F", "celsius", "f,°f,fahrenhayt,fahrenheit", shift: -32); u(2, 1, "K", "celsius", "k,kelvin", shift: -273.15)
        u(3, 0.001, "ml", "oz sivi", "ml,mililitre"); u(3, 1, "L", "galon", "l,lt,litre"); u(3, 3.785411784, "galon", "litre", "galon,gallon,gal"); u(3, 0.0295735295625, "sıvı oz", "ml", "oz sivi,fl oz"); u(3, 0.2365882365, "cup", "ml", "cup,cups")
        u(4, 1, "km/sa", "mph", "km/sa,km/h,kmh,kmsa"); u(4, 1.609344, "mph", "kmh", "mph"); u(4, 3.6, "m/sn", "kmh", "m/s,m/sn"); u(4, 1.852, "knot", "kmh", "knot,knots,deniz mili/sa")
        u(5, 1, "m²", "ft2", "m2,m²,metrekare"); u(5, 1000, "dönüm", "m2", "donum"); u(5, 10000, "hektar", "donum", "hektar,ha"); u(5, 4046.8564224, "acre", "m2", "acre,akr"); u(5, 0.09290304, "ft²", "m2", "ft2,ft²"); u(5, 1e6, "km²", "hektar", "km2,km²")
        u(6, 1e3, "KB", "mb", "kb"); u(6, 1e6, "MB", "gb", "mb"); u(6, 1e9, "GB", "mb", "gb"); u(6, 1e12, "TB", "gb", "tb")
        u(7, 1, "sn", "", "sn,saniye"); u(7, 60, "dk", "", "dk,dakika"); u(7, 3600, "saat", "", "sa,saat"); u(7, 86400, "gün", "", "gun"); u(7, 604800, "hafta", "", "hafta")
        for (word, same) in ["meter,meters": "m", "millimeters": "mm", "centimeters": "cm", "kilometer,kilometers": "km", "inches": "inch", "yards": "yard", "nautical miles": "deniz mili", "grams": "g", "kilograms,kilos": "kg", "tons": "ton", "pounds": "lb", "ounces": "oz", "liter,liters,litres": "l", "gallons": "gallon", "fluid ounces": "fl oz", "acres": "acre", "hectares,hectare": "ha", "seconds,second,sec": "sn", "minutes,minute,min": "dk", "hours,hour,hr": "saat", "days,day": "gun", "weeks,week": "hafta"] { for w in word.split(separator: ",") { d[String(w)] = d[same] } }
        return d
    }()
    /// Units with a Turkish name, in English.
    private static let english = ["inç": "in", "yarda": "yd", "mil": "mi", "deniz mili": "nmi", "galon": "gal", "sıvı oz": "fl oz", "km/sa": "km/h", "m/sn": "m/s", "dönüm": "decares", "hektar": "ha", "sn": "sec", "dk": "min", "saat": "hours", "gün": "days", "hafta": "weeks"]
    private static func shown(_ n: String) -> String { L10n.english ? english[n] ?? n : n }
    /// "5 mil km", "5 mil kaç km", "100 f" or "10 inç = cm".
    private static func convert(_ s: String) -> Answer? {
        guard let m = Search.fold(s).lowercased().wholeMatch(of: /(-?)\s*([\d.,]+)\s*(.+)/), let n = number(String(m.2)) else { return nil }
        let skip: Swift.Set<String> = ["kac", "to", "in", "=", "->", "eder", "olarak"]
        var words = String(m.3).replacingOccurrences(of: "=", with: " = ").split(separator: " ").map(String.init)
        if words.count > 1 { words = [words[0]] + words.dropFirst().filter { !skip.contains($0) } }
        /// The longest run of words that names a unit; "deniz mili" is one.
        func unit(_ w: inout [String]) -> Unit? {
            for k in [2, 1] where w.count >= k { if let u = units[w.prefix(k).joined(separator: " ")] { w.removeFirst(k); return u } }
            return nil
        }
        guard let from = unit(&words) else { return nil }
        let to: Unit
        if words.isEmpty {
            // One letter alone is more likely the start of a word.
            guard !from.pair.isEmpty, let p = units[from.pair], String(m.3).trimmingCharacters(in: .whitespaces).count > 1 || from.kind == 2 else { return nil }
            to = p
        } else { guard let t = unit(&words), words.isEmpty, t.kind == from.kind else { return nil }; to = t }
        guard from.name != to.name else { return nil }
        let v = ((m.1.isEmpty ? n : -n) + from.shift) * from.factor / to.factor - to.shift
        guard v.isFinite, abs(v) < 1e15 else { return nil }
        return Answer(title: "\(text(v)) \(shown(to.name))", detail: "\(m.1)\(text(n)) \(shown(from.name))", copy: text(v, grouping: false))
    }
}

/// What the user picks in search, so the usual things come first. Only names of apps,
/// commands and the like are kept, never what was copied or written.
struct Habits: Codable, Equatable {
    struct Pick: Codable, Equatable { var weight: Double, last: Date }
    private(set) var picks: [String: Pick] = [:]
    /// The last choice for each thing typed.
    private(set) var typed: [String: String] = [:]
    static let kinds = ["pin:", "app:", "cmd:", "emoji:", "file:"]
    private static let half: TimeInterval = 14 * 86400

    private func weight(_ id: String, _ now: Date) -> Double { picks[id].map { $0.weight * pow(0.5, max(0, now.timeIntervalSince($0.last)) / Self.half) } ?? 0 }
    func bonus(_ id: String, query q: String, now: Date = .now) -> Double {
        let w = weight(id, now)
        guard w > 0.05 else { return 0 }
        return min(14, 4 * log2(1 + w)) + (typed[q] == id ? 14 : 0)
    }
    mutating func chose(_ id: String, query q: String, now: Date = .now) {
        guard Self.kinds.contains(where: id.hasPrefix) else { return }
        picks[id] = Pick(weight: weight(id, now) + 1, last: now)
        // Every start of the word leads there: "f", "fi" and "fig" all mean Figma next time.
        for n in 1...4 where q.count >= n { typed[String(q.prefix(n))] = id }
        if q.count > 4 { typed[q] = id }
        if picks.count > 300 { for k in picks.sorted(by: { weight($0.key, now) < weight($1.key, now) }).prefix(60).map(\.key) { picks[k] = nil } }
        if typed.count > 600 { typed = typed.filter { picks[$0.value] != nil }; if typed.count > 600 { typed = [:] } }
    }
    func favourites(_ now: Date = .now) -> [String] { picks.keys.filter { weight($0, now) > 0.2 }.sorted { weight($0, now) > weight($1, now) } }
}

/// Emoji by their Turkish names, from Unicode's own list.
enum Emoji {
    struct Item { let char: String, name: String, keys: [String] }
    static let all: [Item] = {
        guard let u = Bundle.main.url(forResource: L10n.english ? "emoji-en" : "emoji-tr", withExtension: "txt"), let s = try? String(contentsOf: u, encoding: .utf8) else { return [] }
        return s.split(separator: "\n").compactMap { l in
            let f = l.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            return f.count == 3 ? Item(char: f[0], name: f[1], keys: ([f[1]] + f[2].split(separator: ",").map(String.init)).map(Search.fold)) : nil
        }
    }()
    /// The ones people mean when several share a word.
    private static let usual: [String] = ["❤️", "✅", "👍", "👎", "😂", "😊", "😍", "🙏", "🎉", "🔥", "👏", "💪", "🚀", "👀", "😢", "🤔", "⚠️", "❌", "⭐", "☕"]
    /// `q` is folded. "emoji kalp" asks for emoji only.
    static func find(_ q: String) -> [(Item, Double)] {
        let only = q.hasPrefix("emoji"), w = only ? q.dropFirst(5).trimmingCharacters(in: .whitespaces) : q
        guard w.count >= (only ? 1 : 3) else { return [] }
        return all.enumerated().compactMap { i, e -> (Item, Double, Int)? in
            var s = 0.0
            let usual = Self.usual.firstIndex(of: e.char).map { 4 - Double($0) * 0.05 } ?? 0
            for (k, t) in e.keys.enumerated() {
                if t == w { s = max(s, k == 0 ? 72 : 70) } else if t.hasPrefix(w) { s = max(s, 30) } else if only, t.contains(w) { s = max(s, 25) }
            }
            return s > 0 ? (e, (only ? s + 40 : s) + usual, i) : nil
        }.sorted { ($0.1, -$0.2) > ($1.1, -$1.2) }.prefix(only ? 24 : 4).map { ($0.0, $0.1) }
    }
}

/// Files by name, asked of Spotlight. It runs only while something is being searched.
final class FileFinder {
    struct File: Equatable { let path: String, name: String, type: String }
    private var query: NSMetadataQuery?
    private var wait: DispatchWorkItem?
    private var seen: NSObjectProtocol?
    var found: ([File]) -> Void = { _ in }

    static func predicate(_ text: String) -> NSPredicate {
        let parts = text.split(separator: " ").map { w -> NSPredicate in
            var e = String(w)
            for c in ["\\", "*", "?"] { e = e.replacingOccurrences(of: c, with: "\\" + c) }
            return NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemFSNameKey, "*\(e)*")
        }
        // Spotlight throws on an "and" with only one part.
        return parts.count == 1 ? parts[0] : NSCompoundPredicate(andPredicateWithSubpredicates: parts)
    }
    static func wanted(_ path: String) -> Bool {
        !path.contains("/.") && !path.contains("/node_modules/") && !path.contains("/Library/") && !path.hasSuffix(".app") && !path.contains(".app/")
    }
    func search(_ text: String) {
        stop()
        guard text.count >= 3 else { found([]); return }
        let w = DispatchWorkItem { [weak self] in self?.start(text) }
        wait = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: w)
    }
    private func start(_ text: String) {
        let q = NSMetadataQuery()
        q.predicate = Self.predicate(text)
        q.searchScopes = [NSMetadataQueryUserHomeScope]
        q.sortDescriptors = [NSSortDescriptor(key: NSMetadataItemLastUsedDateKey, ascending: false)]
        seen = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidFinishGathering, object: q, queue: .main) { [weak self] _ in
            q.disableUpdates()
            var out: [File] = []
            for i in 0..<min(q.resultCount, 200) where out.count < 24 {
                guard let r = q.result(at: i) as? NSMetadataItem, let p = r.value(forAttribute: NSMetadataItemPathKey) as? String, Self.wanted(p) else { continue }
                out.append(File(path: p, name: r.value(forAttribute: NSMetadataItemDisplayNameKey) as? String ?? (p as NSString).lastPathComponent, type: r.value(forAttribute: NSMetadataItemContentTypeKey) as? String ?? "public.data"))
            }
            self?.stop()
            self?.found(out)
        }
        q.start()
        query = q
    }
    func stop() {
        wait?.cancel(); wait = nil
        query?.stop(); query = nil
        if let seen { NotificationCenter.default.removeObserver(seen) }
        seen = nil
    }
}

/// The newest files in Downloads. The folder is watched only while they are on screen.
final class Downloads: ObservableObject {
    static let shared = Downloads()
    enum State { case unasked, ready, denied }
    @Published private(set) var files: [URL] = []
    @Published private(set) var state: State = UserDefaults.standard.bool(forKey: "downloadsAsked") ? .ready : .unasked
    static var folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    private var source: DispatchSourceFileSystemObject?

    /// Half-finished downloads are left out.
    static func newest(_ list: [(url: URL, added: Date)], _ n: Int = 15) -> [URL] {
        list.filter { !["crdownload", "download", "part", "partial", "opdownload", "tmp"].contains($0.url.pathExtension.lowercased()) && !$0.url.lastPathComponent.hasPrefix(".") }
            .sorted { $0.added > $1.added }.prefix(n).map(\.url)
    }
    /// macOS asks the user about the folder the first time this runs.
    func connect() { UserDefaults.standard.set(true, forKey: "downloadsAsked"); state = .ready; watch() }
    func watch() {
        guard state != .unasked else { return }
        read()
        guard source == nil else { return }
        let fd = open(Self.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let s = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
        s.setEventHandler { [weak self] in self?.read() }
        s.setCancelHandler { Darwin.close(fd) }
        s.resume()
        source = s
    }
    func rest() { source?.cancel(); source = nil }
    private func read() {
        DispatchQueue.global(qos: .userInitiated).async {
            let list = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: [.addedToDirectoryDateKey, .creationDateKey], options: .skipsHiddenFiles))
            let new: [URL]? = list.map { l in
                Self.newest(l.map { u -> (url: URL, added: Date) in
                    let v = try? u.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey])
                    return (u, v?.addedToDirectoryDate ?? v?.creationDate ?? .distantPast)
                })
            }
            DispatchQueue.main.async {
                if let new { self.state = .ready; if new != self.files { self.files = new } } else { self.state = .denied; self.files = [] }
            }
        }
    }
    static func openPermission() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!) }
    #if DEV
    func sample(_ s: State, _ f: [URL]) { state = s; files = f }
    #endif
}
