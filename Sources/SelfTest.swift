import Foundation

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
        return failed
    }
}

private enum DDCSample {
    static let good: [UInt8] = { let b: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 100, 0x00, 50]; return b + [b.reduce(0x50, ^)] }()
}
