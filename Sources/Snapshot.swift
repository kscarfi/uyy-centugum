#if DEV
import AVFoundation
import SwiftUI

/// `Centik --snapshot <folder>`: draws every state with made-up data to PNG files.
enum Snapshot {
    static func run(to dir: String) {
        let new = CommandLine.arguments.last == "new"
        let s = Settings.shared
        s.toured = true
        let art = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { r in
            NSGradient(starting: .systemIndigo, ending: .systemPink)!.draw(in: r, angle: 60); return true
        }
        let png = NSBitmapImageRep(data: art.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        func clip(_ k: Clip.Kind, _ t: String = "", image: String? = nil, paths: [String] = [], pinned: Bool = false) -> Clip {
            Clip(kind: k, text: t, imageFile: image, pixels: image == nil ? nil : "1440 × 900", paths: paths, pinned: pinned, hash: UUID().uuidString)
        }
        let clips = [clip(.text, "Toplantı notu: sprint sonunda demo var, sunumu perşembeye kadar hazırla.", pinned: true),
                     clip(.image, image: "sample.png"), clip(.link, "https://tryalcove.com/changelog"), clip(.color, "#E0825F"),
                     clip(.files, paths: ["/Applications/Safari.app"]), clip(.text, "npm run build"), clip(.files, paths: ["/etc/hosts", "/etc/paths"]),
                     clip(.text, "Merhaba,\nDosyaları ekte bulabilirsin.\nTeşekkürler"), clip(.text, "0532 000 00 00"), clip(.text, "Son satır")]
        let limits = [Claude.Limit(raw: "Current session", percent: 34, resets: .now + 7900, resetText: nil),
                      Claude.Limit(raw: "Current week (all models)", percent: 78, resets: .now + 260000, resetText: nil),
                      Claude.Limit(raw: "Current week (Opus)", percent: 93, resets: .now + 260000, resetText: nil)]
        let sessions = [("Çentik uygulaması", ""), ("Ödeme akışı hata düzeltmesi", "web-app"), ("Çok uzun bir oturum başlığı burada nasıl kesiliyor görelim", "mobil"), ("API testleri", "backend")]
            .enumerated().map { Claude.Session(id: "local_\($0)", title: $1.0, folder: $1.1, date: .now - Double($0 * 9000 + 200)) }
        let track = Media.Track(title: "Gece Yarısı Treni ve Uzun Bir Şarkı Adı", artist: "Örnek Sanatçı", album: "İlk Albüm", bundle: "com.spotify.client",
                                duration: 214, elapsed: 71, timestamp: Date.now.timeIntervalSince1970, rate: 1, playing: true)
        SystemControls.shared.refresh(); Dock.shared.refresh()
        let screens = NSScreen.screens
        var shots: [(String, () -> Void)] = []
        func full() { Media.shared.sample(track, art); Clipboard.shared.sample(clips, images: ["sample.png": png]); Claude.shared.sample(.ready, limits, sessions) }
        func at(_ h: Int, _ m: Int) -> Date { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: .now)! }
        let events = [Agenda.Item(id: "0", title: "Resmî tatil hazırlığı", start: at(0, 0), end: at(23, 59), allDay: true, color: .green, join: nil),
                      Agenda.Item(id: "1", title: "Günlük toplantı", start: .now + 1500, end: .now + 3300, allDay: false, color: .blue, join: URL(string: "https://meet.google.com/a")),
                      Agenda.Item(id: "2", title: "Tasarım gözden geçirme ve uzun başlık", start: at(23, 0), end: at(23, 45), allDay: false, color: .purple, join: nil),
                      Agenda.Item(id: "3", title: "Diş randevusu", start: at(23, 50), end: at(23, 58), allDay: false, color: .orange, join: nil)]
        s.pins = Array(s.pins.filter { $0.kind == .app }.prefix(6)); s.add([Pin.tab("https://github.com/x", title: "GitHub")!, Pin.whatsapp(name: "Ayşe Yılmaz", phone: "05320000000", viaApp: false)!])
        shots.append(("a-today", { full(); Agenda.shared.sample(.granted, events); s.lastTab = .today }))
        shots.append(("b-today-timer", { Agenda.shared.sample(.unknown, []); Countdown.shared.start(1500) }))
        shots.append(("c-shelf-empty", { Countdown.shared.cancel(); s.lastTab = .shelf }))
        shots.append(("d-shelf", { Shelf.shared.add(["/etc/hosts", "/Applications/Safari.app", "/System/Library/CoreServices/DefaultDesktop.heic"].map { URL(fileURLWithPath: $0) }) }))
        shots.append(("1-media", { full(); s.lastTab = .media }))
        shots.append(("2-clipboard", { full(); s.lastTab = .clipboard }))
        shots.append(("3-controls", { full(); s.lastTab = .controls; Displays.shared.sample([.init(id: 1, name: "Bu Mac", way: .native, value: 0.6)]) }))
        shots.append(("3b-controls-two", { s.lastTab = .today; DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { s.lastTab = .controls } }))
        shots.append(("3c-controls-four", { Displays.shared.sample([.init(id: 1, name: "Bu Mac", way: .native, value: 0.6), .init(id: 2, name: "VG2448", way: .ddc(max: 100), value: 0.05), .init(id: 3, name: "LG UltraFine 27UP850 (2)", way: .software, value: 1), .init(id: 4, name: "Studio Display", way: .native, value: 0.4)]) }))
        shots.append(("4-claude", { full(); s.lastTab = .claude }))
        func strip(_ p: CGFloat?, _ a: AddKind?) { DockStrip.sample = (p, a); NotificationCenter.default.post(name: .init("sample"), object: nil) }
        Chrome.sample = .success([("Gelen Kutusu (12) - Gmail", "https://mail.google.com/mail/u/0/"), ("GitHub", "https://github.com/x"), ("Sprint panosu", "https://app.asana.com/0/1"), ("Çok uzun başlıklı bir belge sayfası, taslak üç, son düzenleme dün akşam yapıldı", "https://docs.google.com/document/d/1"), ("WhatsApp", "https://web.whatsapp.com/"), ("YouTube", "https://www.youtube.com/")].map { Chrome.Tab(id: $0.1, title: $0.0, url: $0.1) })
        shots.append(("e-strip-magnified", { strip(250, nil) }))
        shots.append(("f-add-tab", { strip(nil, .tabs) }))
        shots.append(("g-add-whatsapp", { strip(nil, .whatsapp) }))
        shots.append(("h-add-chrome-denied", { strip(nil, nil); Chrome.sample = .failure(.denied); DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { strip(nil, .tabs) } }))
        shots.append(("i-rename", { strip(nil, .rename(s.pins.first { $0.kind == .tab }!.id)) }))
        shots.append(("j-undo", { strip(nil, nil); Agenda.shared.sample(.granted, events); s.lastTab = .today; s.remove(s.pins.last!) }))
        shots.append(("5-claude-signedout", { Claude.shared.sample(.signedOut, [], []); s.lastTab = .claude }))
        shots.append(("6-media-empty", { Media.shared.sample(nil, nil); s.lastTab = .media }))
        shots.append(("7-clipboard-empty", { Clipboard.shared.sample([], images: [:]); s.lastTab = .clipboard }))
        shots.append(("8-tour-1", { s.toured = false }))
        for i in 1..<TourView.count { shots.append(("8-tour-\(i + 1)", { Permission.shared.sample(granted: i > 5); UserDefaults.standard.set(i, forKey: "tourPage") })) }
        if new {
            shots = []
            Search.shared.sample([("Notlar", "Notes"), ("Hesap Makinesi", "Calculator"), ("Önizleme", "Preview")].map { .init(path: "/System/Applications/\($0.1).app", name: $0.0, keys: [Search.fold($0.0), Search.fold($0.1)]) }, (try? Chrome.sample?.get()) ?? [])
            s.snippets = [Snippet(name: "Adresim", text: "Örnek Mah. Deniz Sok. No 5, Kadıköy, İstanbul"), Snippet(name: "Toplantı özeti", text: "Merhaba,\n{tarih} toplantısının özeti:\n"), Snippet(name: "Kod inceleme prompt'u", text: "Bu değişikliği hata, güvenlik ve okunabilirlik açısından incele:\n{pano}")]
            s.notes = [Note(text: "Sunuma performans ölçümlerini ekle", date: .now - 400), Note(text: "Ayşe'ye dönüş yap, yeni logo dosyalarını iste ve cuma gününe kadar baskıya gönder", date: .now - 9000), Note(text: "Kahve al", date: .now - 90000)]
            SpacePane.sample = ["/System/Applications/Notes.app", "/System/Applications/Calendar.app", "/System/Applications/Mail.app"].map { .init(path: $0, windows: [.init(screen: "", x: 0, y: 0, w: 1, h: 1), .init(screen: "", x: 0, y: 0, w: 1, h: 1)]) }
            UserDefaults.standard.set("", forKey: "noteDraft")
            let long = "Merhaba, dün ki toplantı da konuştuğumuz gibi sunumu cuma gününe kadar yetiştirmeye çalışıcam, bide logo dosyalarını bekliyorum."
            shots.append(("n1-search", { full(); s.lastTab = .today; pane(.search); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Search.shared.query = "not" } }))
            shots.append(("n2-search-empty", { Search.shared.query = "" }))
            shots.append(("n3-note", { pane(.note) }))
            shots.append(("n4-space", { pane(.space(nil)) }))
            shots.append(("n5-selection", { SelectedText.shared.sample(long, .choosing); pane(.selection) }))
            shots.append(("n6-selection-done", { SelectedText.shared.sample(long, .done("Merhaba, dünkü toplantıda konuştuğumuz gibi sunumu cuma gününe kadar yetiştirmeye çalışacağım. Bir de logo dosyalarını bekliyorum.")) }))
            shots.append(("n7-snippets", { pane(nil); UserDefaults.standard.set(true, forKey: "clipShowsSnippets"); s.lastTab = .clipboard }))
            shots.append(("n8-snippet-edit", { pane(.snippet(s.snippets[1].id)) }))
            shots.append(("n9-clipboard-queue", { pane(nil); UserDefaults.standard.set(false, forKey: "clipShowsSnippets"); PasteQueue.shared.sample(3) }))
            shots.append(("r1-calc", { s.lastTab = .today; pane(.search); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Search.shared.query = "1250 * 1,20" } }))
            shots.append(("r2-emoji", { Search.shared.query = "kalp" }))
            shots.append(("r3-files", { Search.shared.query = "teklif"; Search.shared.sample(files: [.init(path: NSHomeDirectory() + "/Documents/Müşteriler/Teklif 2027.pdf", name: "Teklif 2027.pdf", type: "com.adobe.pdf"), .init(path: NSHomeDirectory() + "/Downloads/teklif-taslak.png", name: "teklif-taslak.png", type: "public.png"), .init(path: NSHomeDirectory() + "/Desktop/Teklifler", name: "Teklifler", type: "public.folder")]) }))
            shots.append(("r4-quit", { Search.shared.query = "kapat" }))
            shots.append(("r5-filter", { pane(nil); s.lastTab = .clipboard; UserDefaults.standard.set(false, forKey: "clipShowsSnippets"); DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Clipboard.shared.filter = .kind(.image) } }))
            shots.append(("r6-downloads", { UserDefaults.standard.set(true, forKey: "shelfShowsDownloads"); Downloads.shared.sample(.unasked, []); s.lastTab = .shelf }))
            shots.append(("r7-strips", { UserDefaults.standard.set(false, forKey: "shelfShowsDownloads"); s.lastTab = .controls; s.addStrip("Kişisel"); s.add([Pin.whatsapp(name: "Ayşe Yılmaz", phone: "05320000000", viaApp: false)!, Pin.whatsapp(name: "Mehmet", phone: "05320000001", viaApp: false)!, .app("/System/Applications/Notes.app")]) }))
            shots.append(("r8-strips-settled", { }))
            shots.append(("r9-strip-new", { pane(.strip(nil)) }))
            shots.append(("ra-update", { pane(nil); s.removeStrip(s.stripID); UndoOffer.shared.perform(); Updates.shared.sample(.available(.init(version: "2.4", notes: "", dmg: Updates.page, sha256: "", size: 1))); s.lastTab = .claude }))
            shots.append(("rb-permission", { Permission.shared.sample(granted: false, lost: true); s.lastTab = .today }))
            shots.append(("rc-device-open", { Activities.shared.show(.device(.init(icon: "display", name: "VG2448", on: true)), for: 3) }))
            shots.append(("na-level-open", { PasteQueue.shared.sample(nil); s.lastTab = .today; s.add([.space(Space(), name: "Tasarım")]); Activities.shared.show(.level(icon: "speaker.wave.3.fill", value: 0.45), for: 3) }))
        }
        func pane(_ k: AddKind?) { DockStrip.sample = (nil, k); NotificationCenter.default.post(name: .init("sample"), object: nil) }
        let w = NotchWindow(screen: screens.first { $0.safeAreaInsets.top > 0 } ?? screens[0])
        w.model.open = true
        if new {
            shots.append(("t1-limit-known", { pane(nil); s.toured = true; Permission.shared.sample(granted: true); Updates.shared.sample(.idle); full(); s.lastTab = .claude; Claude.shared.appeared(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { s.lastTab = .controls } }))
            shots.append(("t2-batteries", { SystemControls.shared.battery = (64, false); Batteries.shared.sample([.init(name: "MX Master 3S", icon: "computermouse.fill", level: 84), .init(name: "Magic Keyboard", icon: "keyboard.fill", level: 18), .init(name: "Kemençeci AirPods Pro", icon: "airpodspro", level: 55)]) }))
            shots.append(("t3-claude-ideas", { Claude.shared.sample(.ready, limits, []); Claude.shared.forgetAsked(); s.lastTab = .claude }))
            shots.append(("t4-claude-asked", { Claude.shared.remember("Swift'te actor ile class farkı ne?"); Claude.shared.remember("Şu e-postaya kısa ve kibar bir yanıt yaz:\n\nMerhaba") }))
            shots.append(("t5-timer", { Agenda.shared.sample(.granted, events); s.lastTab = .today }))
            shots.append(("t6-timer-running", { Countdown.shared.start(1500) }))
            shots.append(("t7-numbers", { Countdown.shared.cancel(); UserDefaults.standard.set(false, forKey: "clipShowsSnippets"); full(); w.model.keyboard = true; s.lastTab = .clipboard }))
            shots.append(("t8-mirror", { w.model.keyboard = false; Mirror.shared.sample(.none); pane(.mirror) }))
            shots.append(("t9-drop", { pane(nil); s.lastTab = .shelf; DragFiles.current = { [URL(fileURLWithPath: "/etc/hosts")] }; w.model.receiving = true }))
            shots.append(("ta-safe", { w.model.receiving = false; DragFiles.current = { [] }; LaunchGuard.shared.sample(true); s.lastTab = .today }))
            shots.append(("tb-crash", { LaunchGuard.shared.sample(false); CrashReport.shared.sample(URL(fileURLWithPath: "/etc/hosts")) }))
            shots.append(("tc-shelf-first", { CrashReport.shared.sample(nil); Shelf.shared.clear(); s.lastTab = .shelf; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Shelf.shared.add([URL(fileURLWithPath: "/etc/hosts"), URL(fileURLWithPath: "/etc/paths")]) } }))
        }
        func step(_ i: Int) {
            guard i < shots.count else { if new { small() } else { settings(0) }; return }
            shots[i].1()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { save(w.panel.contentView!, "\(dir)/\(shots[i].0).png"); step(i + 1) }
        }
        let panes: [SettingsPane] = SettingsPane.allCases
        func settings(_ i: Int) {
            guard i < panes.count else { w.model.open = false; s.toured = true; full()
                let closed: [(String, () -> Void)] = [("0-closed", {}), ("0-news-track", { Activities.shared.show(.track(title: "Gece Yarısı Treni", artist: "Örnek Sanatçı"), for: 9) }),
                    ("0-news-power", { Activities.shared.show(.power(level: 64, charging: true), for: 9) }), ("0-news-message", { Activities.shared.show(.message(icon: "eyedropper", text: "#E0825F kopyalandı"), for: 9) }),
                    ("0-news-timer", { Activities.shared.show(.timerDone, for: 9) }), ("0-timer", { Activities.shared.clear(); Countdown.shared.start(754) })]
                func go(_ k: Int) {
                    guard k < closed.count else { Shelf.shared.clear(); exit(0) }
                    closed[k].1()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { save(w.panel.contentView!, "\(dir)/\(closed[k].0).png"); go(k + 1) }
                }
                go(0); return }
            SettingsWindow.show(panes[i])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if let v = NSApp.windows.first(where: { $0.toolbar != nil })?.contentView?.superview { save(v, "\(dir)/9-settings-\(panes[i].rawValue).png") }
                settings(i + 1)
            }
        }
        // Films the real screen at full speed, with the keyboard in the panel as in daily use,
        // then writes every frame of the way out.
        if CommandLine.arguments.contains("closing") {
            s.toured = true; s.lastTab = .controls
            let back = NSWindow(contentRect: w.screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            back.backgroundColor = NSColor(white: 0.86, alpha: 1); back.orderFrontRegardless()
            let f = w.screen.frame
            Pointer.location = { CGPoint(x: f.midX, y: f.maxY - 150) }
            w.model.open = false
            w.model.hasNotch = true; w.model.closedSize = CGSize(width: 190, height: 32)
            Media.shared.sample(track, art)
            let film = URL(fileURLWithPath: "\(dir)/film.mov"), p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-v", "-V8", film.path]; try? p.run()
            var shut = Date.now
            let began = Date.now
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { w.open(keyboard: true) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { print("key", w.panel.isKeyWindow); shut = .now; w.close(); print("key after", w.panel.isKeyWindow); fflush(stdout) }
            // Hidden and back, as after sleep: the wave has to go on.
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { w.panel.orderOut(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.4) { w.panel.orderFrontRegardless() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 11) {
                p.waitUntilExit()
                filmFrames(film, dir)
                print("closed at", shut.timeIntervalSince(began)); fflush(stdout); exit(0)
            }
            return
        }
        func frames(_ w: NotchWindow) {
            for i in 1...10 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.03) { save(w.panel.contentView!, "\(dir)/s2-close-\(String(format: "%02d", i)).png") } }
        }
        /// The small card, the closed notch and the separate windows.
        func small() {
            w.model.open = false; Activities.shared.clear(); full()
            let soon = Agenda.Item(id: "9", title: "Tasarım gözden geçirme", start: .now + 272, end: .now + 2072, allDay: false, color: .blue, join: URL(string: "https://meet.google.com/a"))
            let rel = Updates.Release(version: "2.8", notes: "", dmg: Updates.page, sha256: "", size: 1)
            let main: () -> NSView = { w.panel.contentView! }
            let list: [(String, () -> Void, () -> NSView)] = [
                ("p1-peek-song", { w.model.peek = true }, main), ("p2-peek-meeting", { Meetings.shared.sample(.soon(soon, started: false)) }, main), ("p3-peek-call", { Meetings.shared.sample(.call(soon)) }, main),
                ("p4-closed-meeting", { w.model.peek = false; Meetings.shared.sample(.soon(soon, started: false)) }, main), ("p5-closed-call", { Meetings.shared.sample(.call(soon)) }, main),
                ("p6-closed-queue", { Meetings.shared.sample(nil); PasteQueue.shared.sample(3) }, main), ("p7-closed-level", { PasteQueue.shared.sample(nil); Activities.shared.show(.level(icon: "sun.max.fill", value: 0.7), for: 9) }, main),
                ("p8-closed-shot", { Activities.shared.show(.shot(art), for: 9) }, main), ("p9-closed-claude", { Activities.shared.show(.message(icon: "hand.raised.fill", text: "Ödeme akışı hata düzeltmesi onay bekliyor"), for: 9) }, main),
                ("p8b-closed-display", { Activities.shared.clear(); Activities.shared.show(.device(.init(icon: "display", name: "VG2448", on: true)), for: 1) }, main), ("p8c-closed-mouse-off", { Activities.shared.clear(); Activities.shared.show(.device(.init(icon: "computermouse.fill", name: "MX Master 3S", on: false)), for: 9) }, main),
                ("p8d-closed-headphones", { Activities.shared.clear(); Activities.shared.show(.device(.init(icon: "airpodspro", name: "Kemençeci AirPods Pro", on: true, battery: 84)), for: 9) }, main), ("p8e-closed-limit", { Activities.shared.clear(); Activities.shared.show(.message(icon: Brand.claude.rawValue, text: "5 saatlik oturum %82 doldu"), for: 9) }, main),
                ("u1-update", { Activities.shared.clear(); Updates.shared.sample(.available(rel)); UpdateAsk.shared.sample(rel); w.model.peek = true }, main), ("u2-update-loading", { Updates.shared.sample(.downloading(rel, 0.42)) }, main),
                ("u3-recording-card", { UpdateAsk.shared.sample(nil); Updates.shared.sample(.idle); Recorder.shared.sample(.now - 83) }, main), ("u4-recording-closed", { w.model.peek = false }, main), ("u5-after", { Recorder.shared.sample(nil) }, main),
                // The way out, a frame at a time.
                ("s0-close", { Activities.shared.clear(); Meetings.shared.sample(nil); w.model.open = true }, main), ("s1-close", { w.model.open = false; frames(w) }, main),
                ("q1-chrome", { w.model.open = true; Activities.shared.clear(); ChromeTabsList.sample(w.model) }, { Flyout.shared.view ?? main() }),
                ("q2-preview-image", { ClipPreview.show(clips[1], model: w.model); ClipPreview.hover(clips[1], true, model: w.model) }, { Flyout.shared.view ?? main() }),
                ("q3-preview-text", { ClipPreview.show(Clip(kind: .text, text: String(repeating: "Toplantı notu: sprint sonunda demo var, sunumu perşembeye kadar hazırla.\n", count: 7), hash: "x"), model: w.model) }, { Flyout.shared.view ?? main() }),
                ("q4-snap", { Flyout.shared.hide(); w.model.open = false; _ = Snapper.shared.sample(0, .init(screen: 0, place: .right)) }, { NSApp.windows.last { $0.isVisible && $0.level.rawValue == NSWindow.Level.mainMenu.rawValue + 6 }?.contentView ?? main() })]
            func go(_ k: Int) {
                guard k < list.count else { exit(0) }
                list[k].1()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { save(list[k].2(), "\(dir)/\(list[k].0).png"); go(k + 1) }
            }
            go(0)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { step(0) }
    }
    /// Every changed frame in the top middle of the film, with its time in the name.
    private static func filmFrames(_ u: URL, _ dir: String) {
        let a = AVURLAsset(url: u)
        guard let track = a.tracks(withMediaType: .video).first, let r = try? AVAssetReader(asset: a) else { print("no film"); return }
        let o = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        r.add(o); r.startReading()
        let ctx = CIContext()
        var last: Data?, n = 0
        while let s = o.copyNextSampleBuffer() {
            let t = CMSampleBufferGetPresentationTimeStamp(s).seconds
            guard let b = CMSampleBufferGetImageBuffer(s) else { continue }
            let i = CIImage(cvPixelBuffer: b), e = i.extent, k = e.width / (NSScreen.screens[0].frame.width)
            let box = CGRect(x: e.midX - 420 * k, y: e.maxY - 440 * k, width: 840 * k, height: 440 * k)
            guard let c = ctx.createCGImage(i.cropped(to: box), from: box), let d = NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:]), d != last else { continue }
            last = d; n += 1
            try? d.write(to: URL(fileURLWithPath: "\(dir)/f-\(String(format: "%06d", Int(t * 1000))).png"))
        }
        print("frames", n)
    }
    private static func save(_ v: NSView, _ path: String) {
        // What the window server really shows of our own window, when it lets us.
        typealias F = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let w = v.window, let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
           let i = unsafeBitCast(f, to: F.self)(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue(), i.width > 100 {
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path)); return
        }
        guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: r)
        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
#endif
