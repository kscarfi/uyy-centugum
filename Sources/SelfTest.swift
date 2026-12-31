import AppKit
import CryptoKit

/// `Centik --selftest`: checks reading of the Claude limits text.
enum SelfTest {
    static func run() -> Int32 {
        var failed: Int32 = 0
        func check(_ name: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", name); if !ok { failed = 1 } }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Istanbul")!
        func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))! }
        let now = day(2026, 12, 30, 14)
        let text = """
        You are currently using your subscription to power your Claude Code usage

        Current session: 22% used · resets 6:59pm (Europe/Istanbul)
        Current week (all models): 81% used · resets Jan 3 at 3pm (Europe/Istanbul)
        Current week (Opus): 0% used
        """
        let l = Claude.parse(text, now: now)
        check("three limits", l.count == 3)
        check("percent", l.map(\.percent) == [22, 81, 0])
        check("names", l.map(\.name) == ["5 saatlik oturum", "Haftalık, tüm modeller", "Haftalık, Opus"])
        check("same-day reset", l[0].resets == day(2026, 12, 30, 18, 59))
        check("reset crosses the year", l[1].resets == day(2027, 1, 3, 15))
        check("no reset", l[2].resets == nil)
        check("explicit year", Claude.parseReset("Jan 3, 2027, 3:05pm (Europe/Istanbul)", now: now) == day(2027, 1, 3, 15, 5))
        check("midnight", Claude.parseReset("12am (Europe/Istanbul)", now: now) == day(2026, 12, 31, 0))
        check("session cost text has no limits", Claude.parse("Estimated cost:  $0.0000\nUsage:  0 input", now: now).isEmpty)
        check("phone: local, bare, international", ["0532 000 00 00", "532 000 0000", "+90 532 000 00 00", "0090 532 000 00 00"].allSatisfy { Pin.normalPhone($0) == "905320000000" })
        check("phone: other countries and nonsense", Pin.normalPhone("+1 415 555 0100") == "14155550100" && Pin.normalPhone("123") == nil)
        let video = Chrome.search(Pin.tab("https://www.youtube.com/watch?v=A#t", title: "V", chromeID: "7")!)
        check("tab: a video matches only itself", video == ["7", "https://www.youtube.com/", "https://www.youtube.com/watch?v=A#t", "https://www.youtube.com/watch?v=A", "", ""])
        check("tab: any Gmail tab will do", Chrome.search(Pin.tab("https://mail.google.com/mail/u/0/#inbox", title: "")!)[4] == "https://mail.google.com/")
        check("tab: unread counter dropped", Pin.tab("https://a.com", title: "(3) Gelen Kutusu (12) - Gmail")?.name == "Gelen Kutusu - Gmail")
        check("tab: list is read, non-web rows skipped", Chrome.parse("Bir\u{1f}https://a.com\u{1f}1\u{1e}Yeni\u{1f}chrome://newtab\u{1f}2\u{1e}\u{1f}https://b.com\u{1f}3").map(\.url) == ["https://a.com", "https://b.com"])
        check("tab: only web addresses", Pin.tab("file:///etc/hosts", title: "x") == nil && Pin.tab("https://www.a.com/b", title: "")?.name == "a.com")
        check("meeting link found", Agenda.meeting([nil, "Oda 3", "Katıl: https://meet.google.com/abc-defg-hij teşekkürler"])?.absoluteString == "https://meet.google.com/abc-defg-hij")
        check("no meeting link", Agenda.meeting(["https://example.com/zoom"]) == nil)
        check("ddc: question and answer", DDC.packet([0x82, 0x01, 0x10]) == [0x82, 0x01, 0x10, 0xAC] && DDC.parse(DDCSample.good)?.now == 50 && DDC.parse(DDCSample.good)?.max == 100)
        var bad = DDCSample.good; bad[9] = 51
        check("ddc: damaged or refused answers are ignored", DDC.parse(bad) == nil && DDC.parse([UInt8](repeating: 0, count: 11)) == nil)
        // Search
        let f = Search.fold
        check("search: Turkish letters and case do not matter", f("IŞIK İğne") == f("ışık iğne") && Search.score(f("takvım"), f("Takvim")) == 100)
        let words = ["Safari", "Visual Studio Code", "Fotoğraf Arşivi", "Karsafa"].map(f)
        check("search: start beats word start beats inside", Search.score("saf", words[0]) > Search.score("ars", words[2]) && Search.score("ars", words[2]) > Search.score("saf", words[3]) && Search.score("saf", words[3]) > 0)
        check("search: initials and several words", Search.score("vsc", words[1]) > 60 && Search.score("code vis", words[1]) > 60 && Search.score("xyz", words[1]) == 0)
        check("typing: keys spell text, Backspace and arrows included", NotchWindow.text([(4, "h"), (14, "x"), (51, "\u{7f}"), (123, "\u{f702}"), (14, "ğ"), (49, " ")]) == "hğ ")
        // Snippets
        let sn = Snippet(name: "a", text: "{tarih} {saat} [{pano}]").expanded(now: day(2026, 12, 31, 9, 5), clipboard: "x")
        check("snippet: placeholders filled (\(sn))", sn == "31 Aralık 2026 09:05 [x]")
        // Window places
        let v = CGRect(x: 1512, y: -100, width: 1919, height: 1055)
        let t = [Place.third1, .third2, .third3].map { $0.rect(in: v) }
        check("place: thirds meet and fill the screen", t[0].minX == v.minX && t[0].maxX == t[1].minX && t[1].maxX == t[2].minX && t[2].maxX == v.maxX && Place.left.rect(in: v).maxX == Place.right.rect(in: v).minX)
        check("place: ⌃⌥← cycles half, third, two thirds", Place.next(v, in: v, left: true) == .left && Place.next(Place.left.rect(in: v), in: v, left: true) == .third1 && Place.next(t[0], in: v, left: true) == .twoLeft && Place.next(Place.twoLeft.rect(in: v), in: v, left: true) == .left)
        let r = CGRect(x: 1600, y: 0, width: 800, height: 600), back = Space.real(Space.unit(r, in: v), in: v)
        check("space: a window returns to its place, and fits a smaller screen", back == r && CGRect(x: 0, y: 0, width: 1000, height: 700).contains(Space.real(Space.unit(r, in: v), in: CGRect(x: 0, y: 0, width: 1000, height: 700))))
        let a = CGRect(x: 100, y: 100, width: 500, height: 400), p0 = CGPoint(x: 300, y: 480), p1 = CGPoint(x: 340, y: 520)
        check("snap: a moving window counts, selecting, resizing and file drags do not", Snapper.follows(a, a.offsetBy(dx: 40, dy: 40), from: p0, to: p1) && !Snapper.follows(a, a, from: p0, to: p1) && !Snapper.follows(a, CGRect(x: 100, y: 100, width: 540, height: 440), from: p0, to: p1))
        let l3 = Snapper.layout(on: 0, count: 2, midX: 756, top: 900)
        check("snap: layouts for both screens, centred, not overlapping", l3.count == 9 && zip(l3, l3.dropFirst()).allSatisfy { $0.1.maxX < $1.1.minX } && abs((l3[0].1.minX + l3[8].1.maxX) / 2 - 756) < 1)
        // Meetings
        func ev(_ id: String, _ s: Date, _ m: Double, join: Bool = true, all: Bool = false) -> Agenda.Item { .init(id: id, title: id, start: s, end: s + m * 60, allDay: all, color: .blue, join: join ? URL(string: "https://meet.google.com/a") : nil) }
        let ten = day(2026, 12, 31, 10), day0 = [ev("tatil", day(2026, 12, 31, 0), 1440, all: true), ev("a", ten, 30), ev("b", ten + 1800, 30, join: false)]
        check("meeting: quiet, then five minutes, then started, then gone", Meetings.phase(day0, at: ten - 301, micInUse: false) == nil && Meetings.phase(day0, at: ten - 299, micInUse: false) == .soon(day0[1], started: false) && Meetings.phase(day0, at: ten + 60, micInUse: false) == .soon(day0[1], started: true) && Meetings.phase(day0, at: ten + 200, micInUse: false) == nil)
        check("meeting: microphone shown only during a call", Meetings.phase(day0, at: ten + 200, micInUse: true) == .call(day0[1]) && Meetings.phase(day0, at: ten - 3000, micInUse: true) == nil && Meetings.phase(day0, at: ten + 2400, micInUse: true) == nil)
        check("meeting: wakes only at the next change", Meetings.boundary(day0, after: ten - 900) == ten - 300 && Meetings.boundary(day0, after: ten + 1) == ten + 180 && Meetings.boundary([], after: ten) > ten + 3600)
        // Small rules
        check("smart tab: meeting, then clipboard, then music", SmartTab.pick(meeting: true, copied: 1, playing: true) == .today && SmartTab.pick(meeting: false, copied: 5, playing: true) == .clipboard && SmartTab.pick(meeting: false, copied: 500, playing: true) == .media && SmartTab.pick(meeting: false, copied: 500, playing: false) == nil)
        check("scroll: fingers up is more in both scroll directions", NotchScroll.amount(-38, precise: true, inverted: true) == 0.1 && NotchScroll.amount(38, precise: true, inverted: false) == 0.1)
        // Claude Code hooks
        let mine: [String: Any] = ["theme": "dark", "hooks": ["Stop": [["hooks": [["type": "command", "command": "benim.sh"]]]]]]
        func same(_ a: [String: Any]?, _ b: [String: Any]) -> Bool { a.map { NSDictionary(dictionary: $0) == NSDictionary(dictionary: b) } ?? false }
        let on = CodeAlerts.merged(mine, adding: true)!, stops = (on["hooks"] as! [String: Any])["Stop"] as! [[String: Any]]
        check("hooks: the user's own stay, ours come and go cleanly", stops.count == 2 && same(CodeAlerts.merged(on, adding: true), on) && same(CodeAlerts.merged(on, adding: false), mine) && same(CodeAlerts.merged(CodeAlerts.merged([:], adding: true)!, adding: false), [:]))
        check("hooks: an unexpected file is left alone", CodeAlerts.merged(["hooks": "x"], adding: true) == nil && CodeAlerts.merged(["hooks": ["Stop": 1]], adding: true) == nil)
        // Sums and units
        func calc(_ s: String) -> String? { Calc.answer(s)?.title }
        let sums: [(String, String?)] = [("1250 * 1,20", "1.500"), ("%18 / 4500", "810"), ("4500 %18", "810"), ("4500'ün %18'i", "810"), ("4500 + %18", "5.310"), ("4500 - %18", "3.690"), ("4500 * %18", "810"),
            ("1.250,50 + 1", "1.251,5"), ("1.5 * 2", "3"), ("2 + 3 * 4", "14"), ("(2 + 3) * 4", "20"), ("-3 + 5", "2"), ("2^10", "1.024"), ("10 / 4 =", "2,5"), ("1/0", nil), ("2 +", nil), ("42", nil), ("0532 000 00 00", nil), ("2026-12-31", nil), ("31/12/2026", nil), ("c++ 11", nil), ("hesap", nil),
            ("5 mil km", "8,0467 km"), ("5 mil kaç km", "8,0467 km"), ("100 f", "37,7778 °C"), ("-40 c f", "-40 °F"), ("10 inç cm", "25,4 cm"), ("70 kg lb", "154,32 lb"), ("90 dk saat", "1,5 saat"), ("25 dk", nil), ("5 m", nil), ("5 kg km", nil), ("2 dönüm m2", "2.000 m²")]
        for (q, want) in sums { let got = calc(q); check("calc: \(q) = \(got ?? "-")", got == want) }
        check("calc: the copy has no grouping dots", Calc.answer("1250 * 1000")?.copy == "1250000")
        // What search learns
        var h = Habits()
        check("habits: nothing learned, no bonus", h.bonus("app:/a", query: "f", now: now) == 0)
        h.chose("app:/Figma.app", query: "fig", now: now); h.chose("clip:1", query: "f", now: now)
        check("habits: the choice comes first for the same letters", h.bonus("app:/Figma.app", query: "f", now: now) > 14 && h.bonus("app:/Finder.app", query: "f", now: now) == 0)
        check("habits: copied things are never remembered", h.picks.count == 1 && !h.typed.values.contains("clip:1"))
        check("habits: old habits fade", h.bonus("app:/Figma.app", query: "x", now: now + 120 * 86400) == 0 && h.favourites(now) == ["app:/Figma.app"])
        // Emoji
        check("emoji: the Turkish list is in the app (\(Emoji.all.count))", Emoji.all.count > 1500)
        check("emoji: kalp, onay", Emoji.find("kalp").contains { $0.0.char == "❤️" } && Emoji.find("onay").contains { $0.0.char == "✅" } && Emoji.find("ka").isEmpty && Emoji.find("emoji kalp").count > 8)
        // Quitting
        check("quit: how it can be said", Search.quit("kapat slack") == .some("slack") && Search.quit("slack'i kapat") == .some("slack") && Search.quit("hepsini kapat") == .all && Search.quit("kapat") == .some("") && Search.quit("kapatma") == nil && Search.quit("slack") == nil)
        // Files
        check("files: hidden, library and app contents are left out", FileFinder.wanted("/Users/a/Documents/x.pdf") && !["/Users/a/.git/x", "/Users/a/Library/x", "/Users/a/p/node_modules/x", "/Users/a/B.app/x"].contains(where: FileFinder.wanted))
        check("files: odd characters are safe", FileFinder.predicate("a* \"b\" 100%").predicateFormat.contains("LIKE"))
        check("files: where they are", Search.place(NSHomeDirectory() + "/Documents/Teklif/a.pdf") == "Belgeler › Teklif" && Search.place(NSHomeDirectory() + "/a.pdf") == "Ev klasörü")
        let dl = [("eski.pdf", 1.0), ("yeni.zip", 3), ("yarim.crdownload", 9), (".gizli", 8), ("orta.png", 2)].map { (url: URL(fileURLWithPath: "/d/" + $0.0), added: now + $0.1) }
        check("downloads: newest first, unfinished ones left out", Downloads.newest(dl).map(\.lastPathComponent) == ["yeni.zip", "orta.png", "eski.pdf"])
        // Clipboard filters
        let cs = [Clip(kind: .image, source: "a", hash: "1"), Clip(kind: .files, paths: ["/x/a.PNG"], source: "b", hash: "2"), Clip(kind: .files, paths: ["/x/a.pdf"], hash: "3"), Clip(kind: .link, text: "https://a.com", source: "a", hash: "4")]
        check("filter: pictures, links, one app", cs.filter(Clipboard.Filter.kind(.image).takes).count == 2 && cs.filter(Clipboard.Filter.kind(.link).takes).count == 1 && cs.filter(Clipboard.Filter.app("a").takes).count == 2)
        // Devices
        typealias N = Devices.News
        let mouse = N(icon: "m", name: "MX Master", on: true), screen = N(icon: "d", name: "VG2448", on: true); var off = mouse; off.on = false
        check("devices: words", screen.words == "bağlandı" && off.words == "bağlantısı kesildi")
        check("devices: gone and back at once is not news", Devices.digest([off, mouse]).isEmpty && Devices.digest([mouse, mouse]) == [mouse] && Devices.digest([screen, mouse]).count == 2)
        let many = Devices.digest([screen, mouse, N(icon: "k", name: "K380", on: true), N(icon: "h", name: "AirPods", on: true)])
        check("devices: a dock is one line", many.count == 1 && many[0].words == "ve 3 aygıt daha bağlandı")
        check("devices: a loose cable is not repeated for ever", Devices.tooOften((0..<6).map { now - Double($0) }, now: now) && !Devices.tooOften([now, now - 700], now: now))
        check("devices: what counts as one", Devices.input(name: "MX Master 3", page: 1, usage: 2, transport: "Bluetooth Low Energy", builtIn: false) == "computermouse.fill" && Devices.input(name: "Apple Internal Keyboard / Trackpad", page: 1, usage: 6, transport: "SPI", builtIn: true) == nil && Devices.input(name: "Webcam", page: 12, usage: 1, transport: "USB", builtIn: false) == nil)
        // Claude limits
        func lim(_ p: Int) -> [Claude.Limit] { [.init(raw: "Current session", percent: p, resets: nil, resetText: nil)] }
        var told = Set<String>(), said: [[String]] = []
        for p in [50, 81, 85, 100, 100, 3, 10] { let r = Claude.news(lim(p), told: told); told = r.told; said.append(r.say) }
        check("limits: said once at 80, when full and when back (\(said))", said == [[], ["5 saatlik oturum %81 doldu"], [], ["5 saatlik oturum doldu"], [], ["5 saatlik oturum yenilendi"], []])
        // Strips
        check("strips: names stay different", Settings.stripName(" İş ", among: ["İş"]) == "İş 2" && Settings.stripName("", among: []) == "Yeni Şerit")
        // Updates
        check("update: versions compare as numbers", Updates.newer("2.10", than: "2.9") && !Updates.newer("2.3", than: "2.3") && !Updates.newer("2.2", than: "2.3"))
        func feed(_ url: String, _ digest: String) -> Data { Data(#"{"tag_name":"v2.4","draft":false,"prerelease":false,"body":"n","assets":[{"name":"U.dmg","size":5,"browser_download_url":"\#(url)"\#(digest)}]}"#.utf8) }
        let good = "https://github.com/kscarfi/uyy-centugum/releases/download/v2.4/U.dmg"
        check("update: read from the release page", Updates.parse(feed(good, #","digest":"sha256:AB12""#)).map { $0.version == "2.4" && $0.sha256 == "ab12" } == true)
        check("update: nothing without a checksum or from elsewhere", Updates.parse(feed(good, "")) == nil && Updates.parse(feed("https://example.com/U.dmg", #","digest":"sha256:ab""#)) == nil && Updates.parse(Data("x".utf8)) == nil)
        check("update: asked again after a day, three times at most", UpdateAsk.due(times: 0, last: nil, now: now) && !UpdateAsk.due(times: 1, last: now - 3600, now: now) && UpdateAsk.due(times: 1, last: now - 90000, now: now) && !UpdateAsk.due(times: 3, last: now - 900000, now: now))
        // Starting safely
        let mark = FileManager.default.temporaryDirectory.appendingPathComponent("centik-acilis-\(UUID().uuidString)")
        func start() -> Bool { let g = LaunchGuard(file: mark); g.begin(); return g.safe }
        let tries = [start(), start(), start()]
        LaunchGuard(file: mark).settled()
        check("safe start: only after two starts in a row that did not last", tries == [false, false, true] && !start())
        try? FileManager.default.removeItem(at: mark)
        let ips = #"{"app_version":"2.5","os_version":"macOS 26.6.2","timestamp":"t","bundleID":"x"}"# + "\n" + #"{"exception":{"type":"EXC_BAD_ACCESS"},"faultingThread":0,"usedImages":[{"name":"QuartzCore"}],"threads":[{"queue":"main","frames":[{"imageIndex":0,"symbol":"draw"},{"imageIndex":9,"imageOffset":5}]}],"userName":"gizli"}"#
        let rep = CrashReport.short(ips) ?? ""
        check("crash report: short, readable, nothing personal", rep.contains("QuartzCore  draw") && rep.contains("?  +5") && rep.contains("EXC_BAD_ACCESS") && !rep.contains("gizli") && CrashReport.short("x") == nil)
        // English
        let en = L10n.parse((Bundle.main.url(forResource: "en", withExtension: "txt")).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
        check("english: \(en.count) texts, in Turkish they stay", en.count > 600 && en["Kopyala"] == "Copy" && L("Kopyala") == "Kopyala" && L("\(3) dk") == "3 dk")
        check("english: values land in their places", L10n.fill("{1}% of {0}", ["200", "15"]) == "15% of 200" && L10n.fill("%{} {tarih} {}", ["a", "b{}"]) == "%a {tarih} b{}" && L10n.fill("{date}", []) == "{date}")
        check("english: numbers", Calc.number("1,250", english: true) == 1250 && Calc.number("1.250", english: true) == 1.25 && Calc.number("1,250.5", english: true) == 1250.5 && Calc.number("1.250", english: false) == 1250)
        check("english: search words", Search.quit("quit all") == .all && Search.quit("quit slack") == .some("slack") && Calc.answer("18% of 4500")?.copy == "810" && Calc.answer("3 miles to km") != nil && Calc.answer("90 minutes to hours")?.copy == "1,5")
        check("english: snippet variables", Snippet(name: "", text: "{time} {clipboard}").expanded(clipboard: "x").hasSuffix(" x"))
        // Batteries
        let bt = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"MX Master 3S":{"device_batteryLevelMain":"84%","device_minorType":"Mouse"}},{"AirPods Pro":{"device_batteryLevelLeft":"60 %","device_batteryLevelRight":"40 %","device_batteryLevelCase":"5 %","device_minorType":"Headphones"}},{"Hoparlör":{"device_minorType":"Speaker"}}],"device_not_connected":[{"Eski":{"device_batteryLevelMain":"9%"}}]}]}"#.utf8)
        check("batteries: connected ones that tell, the emptier earbud", Batteries.parse(bt) == [.init(name: "AirPods Pro", icon: "airpodspro", level: 40), .init(name: "MX Master 3S", icon: "computermouse.fill", level: 84)] && Batteries.parse(Data()).isEmpty)
        // Changing text
        check("text: Turkish letters", TextChange.upper.apply("ığdır ilçesi") == "IĞDIR İLÇESİ" && TextChange.lower.apply("IĞDIR İLİ") == "ığdır ili")
        check("text: spaces and lines", TextChange.trim.apply("  a   b \n\n\n\n c\t") == "a b\n\nc" && TextChange.line.apply("a\n\n  b c\n") == "a b c" && TextChange.plain.apply(" x ") == " x ")
        check("recording: file name", Recorder.name(cal.date(from: DateComponents(timeZone: .current, year: 2026, month: 12, day: 31, hour: 9, minute: 5, second: 7))!) == "Ekran Kaydı 2026-12-31 09.05.07.mov")
        if let dmg = ProcessInfo.processInfo.environment["CENTIK_DMG"] { replaceTest(URL(fileURLWithPath: dmg), check) }
        return failed
    }

    /// Installs the finished DMG over a copy of this app, the way an update does.
    private static func replaceTest(_ dmg: URL, _ check: (String, Bool) -> Void) {
        let fm = FileManager.default, dir = fm.temporaryDirectory.appendingPathComponent("centik-guncelle-\(UUID().uuidString)"), app = dir.appendingPathComponent("Uyy Çentuğum!.app")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        guard (try? fm.copyItem(at: Bundle.main.bundleURL, to: app)) != nil, let d = try? Data(contentsOf: dmg) else { check("update: test files ready", false); return }
        let sha = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined(), extra = app.appendingPathComponent("Contents/eski.txt")
        try? Data("x".utf8).write(to: extra)
        check("update: a damaged download is refused", Updates.replace(app, from: dmg, expecting: Updates.version, sha256: String(repeating: "0", count: 64)) == .damaged && fm.fileExists(atPath: extra.path))
        check("update: another version is refused", Updates.replace(app, from: dmg, expecting: "9.9", sha256: sha) == .damaged && fm.fileExists(atPath: extra.path))
        let kept = dir.appendingPathComponent("Onceki")
        let r = Updates.replace(app, from: dmg, expecting: Updates.version, sha256: sha, keepIn: kept)
        check("update: the new app takes the old one's place (\(String(describing: r)))", r == nil && !fm.fileExists(atPath: extra.path) && Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier)
        // The copy with the extra file fails its signature check, so a clean one stands in for it.
        check("back: the old version is kept (\(Updates.previous(in: kept)?.version ?? "-"))", Updates.previous(in: kept)?.version == Updates.version)
        check("back: a damaged copy is refused", Updates.restore(app, from: kept) == .damaged)
        _ = Updates.replace(app, from: dmg, expecting: Updates.version, sha256: sha, keepIn: kept)
        try? Data("x".utf8).write(to: extra)
        let b = Updates.restore(app, from: kept)
        check("back: the old version returns (\(String(describing: b)))", b == nil && !fm.fileExists(atPath: extra.path) && Updates.previous(in: kept) != nil)
    }
}

private enum DDCSample {
    static let good: [UInt8] = { let b: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 100, 0x00, 50]; return b + [b.reduce(0x50, ^)] }()
}
