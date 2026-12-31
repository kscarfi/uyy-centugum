import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One field over everything the app knows: apps, the strip, open tabs, clipboard,
/// snippets, notes, shelf, Claude sessions and a few commands.
final class Search: ObservableObject {
    static let shared = Search()
    enum Icon { case app(String), symbol(String), pin(Pin), emoji(String), file(FileFinder.File) }
    struct Hit: Identifiable {
        let id: String, title: String, detail: String, icon: Icon
        var score = 0.0
        var path: String? // a file, for "show in Finder"
        let run: (NotchModel) -> Void
    }
    struct App { let path: String, name: String, keys: [String] }

    @Published var query = "" { didSet { if query != oldValue { selection = 0; files = []; update(); finder.search(query.trimmingCharacters(in: .whitespacesAndNewlines)) } } }
    private let finder = FileFinder()
    private var files: [FileFinder.File] = []
    @Published private(set) var hits: [Hit] = []
    @Published var selection = 0
    @Published private(set) var askChrome = false
    private var apps: [App] = [], scanned = Date.distantPast
    private var tabs: [Chrome.Tab] = []

    // MARK: Matching

    /// Case, accents and the Turkish dotless i make no difference.
    static func fold(_ s: String) -> String {
        s.replacingOccurrences(of: "ı", with: "i").replacingOccurrences(of: "İ", with: "i").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en"))
    }
    /// 0 means no match. Both sides are already folded.
    static func score(_ q: String, _ t: String) -> Double {
        guard !q.isEmpty, !t.isEmpty else { return 0 }
        let short = 5 / Double(5 + t.count)
        if t == q { return 100 }
        if t.hasPrefix(q) { return 88 + short * 5 }
        let words = t.split { !$0.isLetter && !$0.isNumber }
        if words.contains(where: { $0.hasPrefix(q) }) { return 74 + short * 5 }
        if q.count >= 2, String(words.compactMap(\.first)).hasPrefix(q) { return 68 + short * 5 }
        let parts = q.split(separator: " ")
        if parts.count > 1, parts.allSatisfy({ p in words.contains { $0.hasPrefix(p) } }) { return 62 + short * 5 }
        if t.contains(q) { return (q.count < 3 ? 30 : 48) + short * 5 }
        return parts.count > 1 && parts.allSatisfy { t.contains($0) } ? 34 : 0
    }

    // MARK: Sources

    /// Called when the search screen appears.
    func load() {
        query = ""
        // Files come a moment later; the row the user is on must stay the one they are on.
        finder.found = { [weak self] f in
            guard let self, f != self.files else { return }
            let on = self.selection > 0 && self.hits.indices.contains(self.selection) ? self.hits[self.selection].id : nil
            self.files = f
            self.update()
            if let on, let i = self.hits.firstIndex(where: { $0.id == on }) { self.selection = i }
        }
        Claude.shared.loadSessions()
        if Date.now.timeIntervalSince(scanned) > 300 {
            scanned = .now
            DispatchQueue.global(qos: .userInitiated).async {
                let found = Self.scanApps()
                DispatchQueue.main.async { self.apps = found; self.update() }
            }
        }
        loadTabs(ask: false)
        update()
    }
    func loadTabs(ask: Bool) {
        guard Chrome.running else { tabs = []; askChrome = false; return }
        Chrome.permission { p in
            self.askChrome = p == .unknown && !ask
            guard p == .granted || (ask && p == .unknown) else { self.tabs = []; return }
            Chrome.tabs { if case .success(let t) = $0 { self.tabs = t; self.update() } }
        }
    }
    static func scanApps() -> [App] {
        let fm = FileManager.default
        var seen = Swift.Set<String>(), out: [App] = []
        for root in ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices/Finder.app"] {
            let one = root.hasSuffix(".app")
            for f in one ? [""] : (try? fm.contentsOfDirectory(atPath: root)) ?? [] where one || f.hasSuffix(".app") {
                let path = one ? root : root + "/" + f
                guard seen.insert(path).inserted else { continue }
                let shown = Dock.fileName(path), file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                out.append(App(path: path, name: shown, keys: Array(Swift.Set([fold(shown), fold(file)]))))
            }
        }
        return out
    }

    private static func commands() -> [Hit] {
        let s = SystemControls.shared
        func c(_ title: String, _ icon: String, _ run: @escaping (NotchModel) -> Void) -> Hit { Hit(id: "cmd:" + title, title: title, detail: L("Komut"), icon: .symbol(icon), run: run) }
        return [c(L("Not Al"), "square.and.pencil") { $0.adding = .note },
                c(L("Sıralı Kopyala Yapıştır"), "list.number") { m in PasteQueue.shared.toggle(); m.dismiss() },
                c(L("Ekran Görüntüsü Al"), "camera.viewfinder") { $0.close(); s.screenshot() },
                c(Recorder.shared.on ? L("Ekran Kaydını Bitir") : L("Ekranı Kaydet"), "record.circle") { m in let id = Notches.shared.current?.displayID; m.close(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Recorder.shared.toggle(display: id) } },
                c(L("Aynaya Bak"), "web.camera") { $0.adding = .mirror },
                c(L("Ekrandan Renk Seç"), "eyedropper") { $0.close(); s.pickColor() },
                c(L("Koyu Mod"), "circle.lefthalf.filled") { _ in s.refresh(); s.toggleDark() },
                c("Night Shift", "moon.fill") { _ in s.refresh(); s.toggleNightShift() },
                c(L("Mikrofonu Aç/Kapat"), "mic.fill") { _ in s.refresh(); s.toggleMic() },
                c(L("Uyanık Tut"), "cup.and.saucer.fill") { _ in s.toggleAwake() },
                c(L("Ekranı Kilitle"), "lock.fill") { $0.close(); s.lock() },
                c(L("Yeni Çalışma Alanı"), "rectangle.3.group.fill") { $0.adding = .space(nil) },
                c(L("Güncellemeleri Denetle"), "arrow.down.circle") { $0.close(); SettingsWindow.show(.general); Updates.shared.check() },
                c(L("Çentuğum Ayarları"), "gearshape") { $0.close(); SettingsWindow.show() }]
    }

    private func update() {
        let raw = query.trimmingCharacters(in: .whitespacesAndNewlines), q = Self.fold(raw), st = Settings.shared
        guard !q.isEmpty else {
            let usual = st.habits.favourites(), known = st.allPins.map(pinHit) + apps.map(appHit)
            let first = usual.compactMap { id in known.first { $0.id == id } }.prefix(4)
            hits = Array(first) + st.pins.map(pinHit).filter { h in !first.contains { $0.id == h.id } }.prefix(4 - first.count) + Self.commands().prefix(3)
            return
        }
        var all: [Hit] = []
        func take(_ limit: Int, _ found: [Hit]) { all += found.filter { $0.score > 0 }.sorted { $0.score > $1.score }.prefix(limit) }
        func rate(_ h: Hit, _ texts: [String], _ bonus: Double) -> Hit { var h = h; let m = texts.map { Self.score(q, $0) }.max() ?? 0; h.score = m > 0 ? m + bonus + st.habits.bonus(h.id, query: q) : 0; return h }

        if let a = Calc.answer(raw) {
            all.append(Hit(id: "calc", title: a.title, detail: a.detail, icon: .symbol("equal"), score: 210) { Clipboard.shared.deliver(a.copy, $0) })
        }
        all += quits(q)

        if let m = raw.firstMatch(of: /^(\d{1,3}) ?(dk|dakika|min|minutes?)$/.ignoresCase()), let n = Int(m.1), n > 0 {
            all.append(Hit(id: "timer", title: L("\(n) dakikalık zamanlayıcı başlat"), detail: L("Komut"), icon: .symbol("timer"), score: 200) { m in Countdown.shared.start(Double(n) * 60); m.dismiss() })
        }
        take(4, st.allPins.map { rate(pinHit($0), [Self.fold($0.name)], 9) })
        let pinned = Swift.Set(st.allPins.compactMap(\.path))
        take(5, apps.filter { !pinned.contains($0.path) }.map { a in rate(appHit(a), a.keys, 7) })
        take(4, tabs.compactMap { t in Pin.tab(t.url, title: t.title).map { p in rate(Hit(id: "tab:" + t.id, title: p.name, detail: L("Açık sekme · ") + (URL(string: t.url)?.host() ?? ""), icon: .pin(p)) { m in Chrome.go(t); m.dismiss() }, [Self.fold(p.name), Self.fold(t.url)], 5) } })
        take(3, st.snippets.map { x in rate(Hit(id: "snip:\(x.id)", title: x.name, detail: L("Hazır metin"), icon: .symbol("text.quote")) { Clipboard.shared.deliver(x.expanded(), $0) }, [Self.fold(x.name), Self.fold(String(x.text.prefix(500)))], 4) })
        take(3, Self.commands().map { rate($0, [Self.fold($0.title)], 3) })
        take(3, Claude.shared.sessions.map { x in rate(Hit(id: "claude:" + x.id, title: x.title, detail: L("Claude oturumu"), icon: .symbol(Brand.claude.rawValue)) { m in Claude.shared.resume(x); m.dismiss() }, [Self.fold(x.title), Self.fold(x.folder)], 2) })
        take(3, Shelf.shared.files.map { u in rate(Hit(id: "shelf:" + u.path, title: u.lastPathComponent, detail: L("Raf"), icon: .app(u.path)) { m in NSWorkspace.shared.open(u); m.dismiss() }, [Self.fold(u.lastPathComponent)], 2) })
        take(3, st.notes.map { n in rate(Hit(id: "note:\(n.id)", title: n.text, detail: L("Not"), icon: .symbol("note.text")) { Clipboard.shared.deliver(n.text, $0) }, [Self.fold(n.text)], 1) })
        take(4, Clipboard.shared.items.map { c in rate(Hit(id: "clip:\(c.id)", title: c.label.trimmingCharacters(in: .whitespacesAndNewlines), detail: L("Pano"), icon: .symbol(["link": "link", "color": "paintpalette", "image": "photo", "files": "doc"][c.kind.rawValue] ?? "doc.on.clipboard")) { Clipboard.shared.deliver(c, $0) }, [Self.fold(String(c.label.prefix(2000)))], 0) })
        all += Emoji.find(q).map { e, s in
            let id = "emoji:" + e.char
            return Hit(id: id, title: e.name, detail: "Emoji", icon: .emoji(e.char), score: s + st.habits.bonus(id, query: q)) { Clipboard.shared.deliver(e.char, $0, paste: true) }
        }
        take(5, files.map { f in
            var h = Hit(id: "file:" + f.path, title: f.name, detail: Self.place(f.path), icon: .file(f)) { m in NSWorkspace.shared.open(URL(fileURLWithPath: f.path)); m.dismiss() }
            h.path = f.path
            h = rate(h, [Self.fold(f.name)], 0)
            if h.score == 0 { h.score = 20 } // Spotlight was sure, so are we
            return h
        })
        all.sort { $0.score > $1.score }
        all = Array(all.prefix(20))
        all.append(Hit(id: "ask", title: L("Claude'a sor: \(raw)"), detail: "", icon: .symbol(Brand.claude.rawValue)) { m in Claude.shared.new(.chat, prompt: raw); m.dismiss() })
        all.append(Hit(id: "web", title: L("Google'da ara: \(raw)"), detail: "", icon: .symbol("magnifyingglass")) { m in
            var c = URLComponents(string: "https://www.google.com/search")!; c.queryItems = [URLQueryItem(name: "q", value: raw)]
            c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            if let u = c.url { NSWorkspace.shared.open(u) }; m.dismiss()
        })
        all.append(Hit(id: "note", title: L("Not olarak kaydet: \(raw)"), detail: "", icon: .symbol("square.and.pencil")) { m in Note.add(raw); m.dismiss(); Activities.shared.show(.message(icon: "checkmark.circle.fill", text: L("Not alındı")), for: 1.5) })
        hits = all
        selection = min(selection, hits.count - 1)
    }
    /// "Belgeler › Teklifler", without the home folder.
    static func place(_ path: String) -> String {
        let dir = (path as NSString).deletingLastPathComponent, home = NSHomeDirectory()
        if dir == home { return L("Ev klasörü") }
        let parts = (dir.hasPrefix(home + "/") ? String(dir.dropFirst(home.count + 1)) : dir).split(separator: "/").map(String.init)
        let known = ["Documents": L("Belgeler"), "Downloads": L("İndirilenler"), "Desktop": L("Masaüstü"), "Pictures": L("Resimler"), "Movies": L("Filmler"), "Music": L("Müzik")]
        return parts.enumerated().map { $0 == 0 ? known[$1] ?? $1 : $1 }.suffix(2).joined(separator: " › ")
    }

    /// "kapat slack", "slack kapat" or "hepsini kapat". Apps are asked to quit, so they can still ask about unsaved work.
    enum Quit: Equatable { case all, some(String) }
    static func quit(_ q: String) -> Quit? {
        if ["hepsini kapat", "tumunu kapat", "her seyi kapat", "kapat hepsini", "tum uygulamalari kapat", "quit all", "close all", "quit everything", "close everything"].contains(q) { return .all }
        if ["kapat", "quit"].contains(q) { return .some("") }
        for w in ["kapat ", "cik ", "quit ", "close "] where q.hasPrefix(w) { return .some(q.dropFirst(w.count).trimmingCharacters(in: .whitespaces)) }
        // "slack'i kapat"
        guard q.hasSuffix(" kapat") else { return nil }
        let n = q.dropLast(6).trimmingCharacters(in: .whitespaces)
        return .some(String(n.split(whereSeparator: { "'’".contains($0) }).first ?? ""))
    }
    private func quits(_ q: String) -> [Hit] {
        guard let want = Self.quit(q) else { return [] }
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && $0.bundleIdentifier != "com.apple.finder" }
        switch want {
        case .all:
            guard !open.isEmpty else { return [] }
            return [Hit(id: "quit:all", title: L("Açık uygulamaların hepsini kapat"), detail: L("\(open.count) uygulama"), icon: .symbol("xmark.circle"), score: 205) { m in m.close(); Self.close(open) }]
        case .some(let name):
            return open.compactMap { a -> Hit? in
                let n = a.localizedName ?? "", s = name.isEmpty ? 1 : Self.score(name, Self.fold(n))
                guard s > 0 else { return nil }
                return Hit(id: "quit:\(a.processIdentifier)", title: L("\(n) uygulamasını kapat"), detail: L("Çalışıyor"), icon: .app(a.bundleURL?.path ?? "/"), score: 190 + s / 20) { m in m.close(); Self.close([a]) }
            }.sorted { $0.score > $1.score }
        }
    }
    private static func close(_ list: [NSRunningApplication]) {
        list.forEach { $0.terminate() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            // Whatever is still here is most likely asking something.
            let left = list.filter { !$0.isTerminated }
            left.first?.activate()
            let text = left.isEmpty ? (list.count == 1 ? L("\(list[0].localizedName ?? L("Uygulama")) kapandı") : L("\(list.count) uygulama kapandı"))
                : left.count == 1 ? L("\(left[0].localizedName ?? L("Uygulama")) yanıtını bekliyor") : L("\(left.count) uygulama hâlâ açık")
            Activities.shared.show(.message(icon: left.isEmpty ? "checkmark.circle.fill" : "questionmark.circle.fill", text: text), for: 2.4)
        }
    }

    private func appHit(_ a: App) -> Hit {
        Hit(id: "app:" + a.path, title: a.name, detail: L("Uygulama"), icon: .app(a.path)) { m in Dock.shared.launch(a.path); m.dismiss() }
    }
    private func pinHit(_ p: Pin) -> Hit {
        Hit(id: "pin:" + p.id, title: p.name, detail: ["app": L("Şerit"), "tab": L("Sabit sekme"), "whatsapp": L("WhatsApp sohbeti"), "space": L("Çalışma alanı")][p.kind.rawValue] ?? "", icon: .pin(p)) { m in Dock.shared.open(p); m.dismiss() }
    }

    func move(_ d: Int) { if !hits.isEmpty { selection = min(max(0, selection + d), hits.count - 1) } }
    func run(_ m: NotchModel) {
        guard hits.indices.contains(selection) else { return }
        let h = hits[selection]
        Settings.shared.habits.chose(h.id, query: Self.fold(query.trimmingCharacters(in: .whitespacesAndNewlines)))
        h.run(m)
    }
    /// ⌘Return on a file.
    func reveal(_ m: NotchModel) -> Bool {
        guard hits.indices.contains(selection), let p = hits[selection].path else { return false }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]); m.dismiss()
        return true
    }
    func rest() { finder.stop() }

    #if DEV
    func sample(_ a: [App], _ t: [Chrome.Tab]) { apps = a; tabs = t; scanned = .now; update() }
    func sample(files f: [FileFinder.File]) { finder.stop(); files = f; update() }
    #endif
}

struct SearchPane: View {
    @ObservedObject var model: NotchModel
    @ObservedObject private var search = Search.shared
    @FocusState private var focused: Bool
    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.secondary)
                TextField("", text: $search.query).textFieldStyle(.plain).font(.system(size: 18)).focused($focused)
                    .modifier(Hint(text: L("Uygulama, dosya, sekme ara ya da hesapla"), shown: search.query.isEmpty)).accessibilityLabel(L("Her yerde ara"))
                if search.askChrome { Button(L("Chrome Sekmelerini de Ara")) { search.loadTabs(ask: true) }.buttonStyle(PillButton()) }
                IconButton(icon: "xmark", label: L("Aramayı kapat"), size: 26, glyph: 11) { model.adding = nil }
            }
            .padding(.leading, 14).padding(.trailing, 6).frame(height: 40).background(Capsule().fill(Theme.card))
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(search.hits.enumerated()), id: \.element.id) { i, h in
                            Row(hit: h, selected: i == search.selection) { search.selection = i; search.run(model) }
                                .onContinuousHover { if case .active = $0, search.selection != i { search.selection = i } }
                        }
                    }
                    .padding(.bottom, 14)
                }
                .modifier(FadingScroll())
                .onChange(of: search.selection) { if search.hits.indices.contains(search.selection) { reader.scrollTo(search.hits[search.selection].id) } }
            }
        }
        .onAppear { search.load(); focused = true }
        .onDisappear { search.rest() }
    }
    private struct Row: View {
        let hit: Search.Hit, selected: Bool
        let run: () -> Void
        var body: some View {
            Button(action: run) {
                HStack(spacing: 10) {
                    Group {
                        switch hit.icon {
                        case .app(let p): Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 24, height: 24)
                        case .pin(let p): PinIcon(pin: p, size: 24)
                        case .symbol(let s): Glyph(s, size: 14).foregroundStyle(Brand(rawValue: s)?.tint ?? Theme.secondary)
                        case .emoji(let e): Text(e).font(.system(size: 20))
                        // By kind, not from the file: reading it could make macOS ask for its folder.
                        case .file(let f): Image(nsImage: NSWorkspace.shared.icon(for: UTType(f.type) ?? .data)).resizable().frame(width: 24, height: 24)
                        }
                    }
                    .frame(width: 26)
                    Text(hit.title.prefix(200)).font(.body).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(hit.detail).font(.callout).foregroundStyle(Theme.secondary).lineLimit(1)
                    if selected { Image(systemName: "return").font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.secondary) }
                }
                .padding(.horizontal, 10).frame(height: 33).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(selected ? Theme.cardHover : .clear)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .contextMenu {
                if let p = hit.path {
                    Button(L("Aç"), action: run)
                    Button(L("Finder'da Göster")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) }
                    Button(L("Rafa Koy")) { Shelf.shared.add([URL(fileURLWithPath: p)]) }
                    Button(L("Yolu Kopyala")) { Clipboard.shared.write(p) }
                }
            }
        }
    }
}
