#if DEV
import AppKit
import SwiftUI

/// `Centik --livetest`: drives the hover logic with a fake pointer, the clipboard on a
/// private pasteboard, and system controls that are put back as they were.
enum LiveTest {
    static var log = "", bad = 0
    static func check(_ n: String, _ ok: Bool) { log += (ok ? "ok   " : "FAIL ") + n + "\n"; if !ok { bad += 1 } }
    static func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    /// Waits for something that takes a varying time, up to a limit.
    @MainActor static func until(_ s: Double = 2.5, _ c: () -> Bool) async { let e = Date.now + s; while !c(), Date.now < e { await wait(0.05) } }

    static func run() { Task { @MainActor in let a = CommandLine.arguments, only = a[a.firstIndex(of: "--livetest")! + 1], out = a.last!; if only == "perf" { await perf() } else if only == "flow" { await flow() } else { if only != "system" { await hover() }; if only != "hover" { await clipboard(); await system() } }; try? (log + "failed: \(bad)\n").write(toFile: out, atomically: true, encoding: .utf8); exit(0) } }

    @MainActor static func hover() async {
        var p = CGPoint(x: 5, y: 5)
        Pointer.location = { p }
        var held = 0
        Pointer.buttons = { held }
        var files: [URL] = []
        DragFiles.current = { files }
        let pins = Settings.shared.pins
        let old = (Settings.shared.hoverDelay, Settings.shared.haptics)
        Settings.shared.hoverDelay = 0.12; Settings.shared.haptics = false; Settings.shared.toured = true
        Notches.shared.rebuild()
        for w in Notches.shared.windows {
            let n = w.screen.localizedName, f = w.screen.frame
            let edge = CGPoint(x: f.midX, y: f.maxY), away = CGPoint(x: f.midX, y: f.minY + 50)
            func go(_ q: CGPoint) { p = q; w.pointerMoved(q) } // outside the sensor this is what mouseExited does
            check("\(n): panel sits at top centre", abs(w.panel.frame.midX - f.midX) < 1 && abs(w.panel.frame.maxY - f.maxY) < 1)
            check("\(n): clicks pass through while closed", w.panel.ignoresMouseEvents)
            go(edge); await wait(0.04); go(away); await wait(0.25)
            check("\(n): quick pass does not open", !w.model.open)
            go(edge); await wait(0.3); check("\(n): resting at the very edge opens", w.model.open)
            go(CGPoint(x: f.midX, y: f.maxY - 200)); await wait(0.6); check("\(n): stays open inside", w.model.open)
            go(away); await wait(0.15); check("\(n): does not close at once", w.model.open)
            await wait(0.5); check("\(n): closes after leaving", !w.model.open)
            go(edge); await wait(0.3); w.model.pinned = true; go(away); await wait(0.7); check("\(n): pinned stays open", w.model.open)
            go(edge); w.close(); go(edge); await wait(0.3); check("\(n): Esc on the notch does not reopen it", !w.model.open)
            go(away); go(edge); await wait(0.3); check("\(n): opens again after leaving", w.model.open); w.close()
            go(away); held = 1; go(edge); await wait(0.3); check("\(n): dragging past does not open", !w.model.open); held = 0; go(away)
            held = 1; files = [URL(fileURLWithPath: "/etc/hosts")]; p = edge; w.dragEntered(); await wait(0.3)
            check("\(n): dragging a file opens the shelf", w.model.open && Settings.shared.lastTab == .shelf); held = 0; w.close(); go(away)
            held = 1; files = [URL(fileURLWithPath: "/System/Applications/Notes.app")]; Settings.shared.lastTab = .media; p = edge; w.dragEntered(); await wait(0.3)
            check("\(n): dragging an app opens without the shelf", w.model.open && Settings.shared.lastTab == .media); held = 0; files = []; w.close(); go(away)
            check("\(n): sensor covers only the notch", w.sensorFrame.width <= 182 && w.sensorFrame.height <= 40 && w.sensorFrame.maxY >= f.maxY)
            go(edge); await wait(0.3); w.model.pinned = true; w.model.dismiss(); check("\(n): pinned survives actions", w.model.open); w.model.pinned = false; w.model.dismiss(); check("\(n): unpinned closes after actions", !w.model.open); go(away)
            go(CGPoint(x: f.midX - 200, y: f.maxY)); await wait(0.3); check("\(n): menu bar beside it does not open", !w.model.open)
        }
        // Strip: adding at a place, moving, removing
        let S = Settings.shared, A = Pin.app("/a.app"), B = Pin.app("/b.app"), C = Pin.tab("https://c.com", title: "C")!, D = Pin.whatsapp(name: "D", phone: "05320000000", viaApp: false)!
        S.pins = [A, B, C]; S.add([D], at: 1); check("strip: added where dropped", S.pins == [A, D, B, C])
        S.add([A], at: 4); check("strip: dropping an existing one moves it", S.pins == [D, B, C, A])
        S.move(A, to: 0); check("strip: reorder", S.pins == [A, D, B, C]); S.remove(D); check("strip: remove", S.pins == [A, B, C])
        UndoOffer.shared.perform(); check("strip: undo puts it back in place", S.pins == [A, D, B, C])
        S.pins = pins
        let l = DockLayout(count: 7, width: 628), m = l.start + 3.4 * l.slot, xs = (0..<7).map { l.place($0, pointer: m) }
        check("strip: magnified icons do not overlap", zip(xs, xs.dropFirst()).allSatisfy { $1.x - $0.x >= ($0.scale + $1.scale) / 2 * l.slot - 0.5 })
        check("strip: many icons still fit", DockLayout(count: 24, width: 628).bar <= 628)
        // The strip under a real drag: events go straight to our own window, not to the user's pointer.
        let dw = Notches.shared.windows[0], h = dw.panel.frame.height, panelH = Metrics.height(dw.model, dock: true)
        S.showDock = true; S.toured = true; S.pins = [A, B, C, D]; dw.model.pinned = true; dw.open(); dw.model.pinned = true; await wait(0.8)
        let row = DockLayout(count: 4, width: Metrics.width - Metrics.margin * 2)
        func at(_ i: Int) -> CGPoint { CGPoint(x: Metrics.shadow + Metrics.margin + row.start + (CGFloat(i) + 0.5) * row.slot, y: h - panelH + Metrics.margin + 26) }
        func mouse(_ t: NSEvent.EventType, _ q: CGPoint) async {
            p = dw.panel.convertPoint(toScreen: q)
            dw.panel.sendEvent(NSEvent.mouseEvent(with: t, location: q, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: dw.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            await wait(0.03)
        }
        func drag(_ a: CGPoint, _ b: CGPoint, hold: Double = 0) async {
            await mouse(.leftMouseDown, a)
            for i in 1...12 { let f = CGFloat(i) / 12; await mouse(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)) }
            await wait(hold); await mouse(.leftMouseDragged, CGPoint(x: b.x + 1, y: b.y)); await mouse(.leftMouseUp, b); await wait(0.6)
        }
        await drag(at(0), at(2)); check("drag: reorders (\(S.pins.map(\.name)))", S.pins == [B, C, A, D])
        await drag(at(1), CGPoint(x: at(1).x, y: at(1).y + 200), hold: 1); check("drag: out and held removes (\(S.pins.map(\.name)))", S.pins == [B, A, D])
        check("drag: icon at the pointer is gone", DragGhost.shared.state.pin == nil)
        await drag(at(0), at(1)); check("drag: strip still works afterwards (\(S.pins.map(\.name)))", S.pins == [A, B, D] || S.pins.first == A)
        dw.model.pinned = false; dw.close(); S.pins = pins
        // Timer
        let t = Countdown.shared; t.start(0.6); check("timer: runs", t.running); await wait(0.2); t.pause(); let left = t.remaining ?? 0
        check("timer: pause keeps the rest", left > 0.2 && left < 0.5); t.resume(); await wait(0.7)
        check("timer: ends and says so", !t.active && Activities.shared.current == .timerDone); Activities.shared.clear()
        let w = Notches.shared.windows[0], tab = Settings.shared.lastTab
        func press(_ code: UInt16, _ ch: String, _ m: NSEvent.ModifierFlags = []) -> Bool {
            Notches.shared.key(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: w.panel.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!)
        }
        w.open(keyboard: true); await wait(0.4)
        check("keyboard: shortcut gives the panel the keyboard", w.panel.isKeyWindow)
        check("keyboard: cmd-2 changes tab", press(19, "2", .command) && Settings.shared.lastTab == Settings.shared.visibleTabs[1])
        Settings.shared.lastTab = .clipboard; await wait(0.6)
        check("keyboard: clipboard search is focused", w.panel.firstResponder is NSText)
        w.model.adding = .whatsapp; w.model.draftPhone = "0532"; p = CGPoint(x: 5, y: 5); await wait(0.7); w.clickedOutside(p)
        check("add: screen survives leaving and clicking away", w.model.open && w.model.draftPhone == "0532")
        check("add: arrows are left to the text field", !press(123, "\u{f702}"))
        check("add: Esc goes back first", press(53, "\u{1b}") && w.model.open && w.model.adding == nil && w.model.draftPhone.isEmpty)
        check("keyboard: Esc closes and gives the keyboard back", press(53, "\u{1b}") && !w.model.open && !w.panel.isKeyWindow)
        Settings.shared.lastTab = tab
        Settings.shared.hoverDelay = old.0; Settings.shared.haptics = old.1
    }

    @MainActor static func flow() async {
        let S = Settings.shared, saved = (S.pins, S.snippets, S.notes, S.lastTab, S.hoverDelay, S.haptics)
        var p = CGPoint(x: 5, y: 5), idle = 10.0
        Pointer.location = { p }; Pointer.buttons = { 0 }; Keys.idle = { idle }
        S.hoverDelay = 0.1; S.haptics = false; S.toured = true; S.lastTab = .today; S.smartTab = false
        Notches.shared.rebuild()
        let w = Notches.shared.windows[0], f = w.screen.frame, edge = CGPoint(x: f.midX, y: f.maxY), away = CGPoint(x: f.midX, y: f.minY + 40)
        func go(_ q: CGPoint) { p = q; w.pointerMoved(q) }
        func press(_ code: UInt16, _ ch: String, _ m: NSEvent.ModifierFlags = []) -> Bool {
            Notches.shared.key(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: m, timestamp: 0, windowNumber: w.panel.windowNumber, context: nil, characters: ch, charactersIgnoringModifiers: ch, isARepeat: false, keyCode: code)!)
        }
        // Small card
        Media.shared.sample(Media.Track(title: "A", artist: "B", bundle: "com.spotify.client", duration: 300, rate: 1, playing: true), nil)
        go(edge); await wait(0.3); check("peek: music shows the small card first", w.model.peek && !w.model.open)
        go(CGPoint(x: f.midX, y: f.maxY - 70)); await wait(1); check("peek: stays small while the pointer is on the card", w.model.peek && !w.model.open)
        go(away); await wait(0.6); check("peek: leaves with the pointer", !w.model.peek && w.panel.ignoresMouseEvents)
        go(edge); await wait(1.2); check("peek: resting on the notch opens the panel", w.model.open && !w.model.peek); w.close(); go(away)
        S.miniPlayer = false; go(edge); await wait(0.3); check("peek: can be turned off", w.model.open); w.close(); go(away); S.miniPlayer = true
        Media.shared.sample(nil, nil)
        // Resting on tabs
        go(edge); await wait(0.3); w.model.pinned = true; await wait(0.7)
        func over(_ i: Int, _ hold: Double) async { let t = S.visibleTabs[i]; p = CGPoint(x: f.midX, y: f.maxY - 60); w.model.rest(on: t, true); await wait(hold); w.model.rest(on: t, false) }
        await over(1, 0.4); check("tabs: resting on one opens it (\(S.lastTab))", S.lastTab == S.visibleTabs[1])
        await over(2, 0.03); await over(3, 0.03); await over(4, 0.4); check("tabs: passing over does not (\(S.lastTab))", S.lastTab == S.visibleTabs[4])
        S.hoverTabs = false; await over(0, 0.4); check("tabs: can be turned off", S.lastTab == S.visibleTabs[4]); S.hoverTabs = true
        w.model.pinned = false; w.close(); go(away)
        // Typing
        S.lastTab = .today; idle = 0; go(edge); await wait(0.3); p = CGPoint(x: f.midX, y: f.maxY - 200); await wait(0.8)
        check("typing: the keyboard is not taken from someone writing", w.model.open && !w.panel.isKeyWindow)
        idle = 10; await wait(0.3); check("typing: taken once the user is idle", w.panel.isKeyWindow)
        Search.shared.sample([.init(path: "/System/Applications/Calculator.app", name: "Hesap Makinesi", keys: ["hesap makinesi", "calculator"]), .init(path: "/System/Applications/Notes.app", name: "Notlar", keys: ["notlar", "notes"])], [.init(id: "1", title: "Hesabım - Banka", url: "https://banka.example/hesap")])
        for (c, k) in [("h", 4), ("e", 14), ("s", 1)] as [(String, UInt16)] { _ = press(k, c) }
        await until { Search.shared.query.count >= 3 }; check("typing: search opens with every letter in order (\(Search.shared.query))", w.model.adding == .search && Search.shared.query == "hes")
        check("search: app first, then the tab, then what else can be done (\(Search.shared.hits.map(\.id)))", Search.shared.hits.map(\.id).starts(with: ["app:/System/Applications/Calculator.app"] + (Chrome.running ? ["tab:1"] : [])) && Search.shared.hits.suffix(3).map(\.id) == ["ask", "web", "note"])
        _ = press(125, "\u{f701}"); check("search: arrows move, not past the end", Search.shared.selection == 1); for _ in 0..<30 { _ = press(125, "\u{f701}") }; check("search: stops at the last", Search.shared.selection == Search.shared.hits.count - 1)
        Search.shared.query = "not testi 42"; Search.shared.selection = Search.shared.hits.count - 1; _ = press(36, "\r"); check("search: Return runs the row", S.notes.first?.text == "not testi 42" && !w.model.open)
        Search.shared.query = "25 dk"; check("search: a timer can be typed", Search.shared.hits.first?.id == "timer")
        go(away); await wait(0.2); w.open(); w.model.adding = .search; Search.shared.query = ""; p = CGPoint(x: f.midX, y: f.maxY - 200); await wait(0.3); p = away; await until(3) { !w.model.open && w.model.adding == nil }; check("search: an empty one does not hold the panel (\(w.model.open), \(w.model.adding == nil))", !w.model.open && w.model.adding == nil)
        S.lastTab = .clipboard; go(edge); await wait(0.3); p = CGPoint(x: f.midX, y: f.maxY - 200); await wait(0.6)
        _ = press(0, "a"); _ = press(11, "b"); await wait(0.5); check("typing: in Pano it filters the clipboard (\(Clipboard.shared.query))", Clipboard.shared.query == "ab" && w.model.adding == nil); Clipboard.shared.query = ""; w.close(); go(away)
        // Numbers paste, letters still search
        let nb = Clipboard.shared, before = nb.items
        nb.sample([Clip(kind: .text, text: "birinci", hash: "l1"), Clip(kind: .text, text: "ikinci", hash: "l2")], images: [:])
        p = CGPoint(x: f.midX, y: f.midY); UserDefaults.standard.set(false, forKey: "clipShowsSnippets")
        let board = NSPasteboard.general, held = SelectedText.snapshot(board)
        Notches.shared.toggle(.clipboard); await wait(0.6)
        check("numbers: 2 takes the second card", press(19, "2") && board.string(forType: .string) == "ikinci" && Notches.shared.current == nil)
        SelectedText.restore(board, held); nb.ignoreCurrent()
        S.lastTab = .clipboard; go(edge); await wait(0.3); check("numbers: not when opened with the pointer", w.model.open && !w.model.numbered(S)); w.close(); go(away)
        nb.sample(before, images: [:])
        // The question about an update
        let rel = Updates.Release(version: "99.1", notes: "", dmg: Updates.page, sha256: "", size: 1)
        ["askVersion", "askTimes", "askDate", "skipVersion"].forEach { UserDefaults.standard.removeObject(forKey: $0) }
        Updates.shared.sample(.available(rel)); p = away
        check("ask: comes by itself, without the keyboard", UpdateAsk.shared.offer(rel) && w.model.peek && !w.panel.isKeyWindow && !w.panel.ignoresMouseEvents)
        w.clickedOutside(away); await wait(0.6); check("ask: working elsewhere does not close it", w.model.peek)
        w.close(); await wait(0.6); check("ask: goes when answered, and does not come back the same day", !w.model.peek && UpdateAsk.shared.shown == nil && UpdateAsk.shared.offer(rel) && !w.model.peek)
        Updates.shared.sample(.idle); ["askVersion", "askTimes", "askDate"].forEach { UserDefaults.standard.removeObject(forKey: $0) }
        // Recording
        if CGPreflightScreenCaptureAccess() {
            let films = FileManager.default.temporaryDirectory.appendingPathComponent("centik-film-\(UUID())"), r = Recorder.shared
            try? FileManager.default.createDirectory(at: films, withIntermediateDirectories: true); Recorder.folder = films
            r.start(display: w.displayID); check("recording: starts", r.on); await wait(3); r.stop(); await until(8) { !r.on }
            let film = (try? FileManager.default.contentsOfDirectory(at: films, includingPropertiesForKeys: [.fileSizeKey]))?.first
            check("recording: stops and leaves a film (\(film?.lastPathComponent ?? "-"))", !r.on && ((try? film?.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 1000)
            film.map(Shelf.shared.remove); Activities.shared.clear()
        } else { log += "skip recording: no permission\n" }
        // Three places for a dragged file
        DragFiles.current = { [URL(fileURLWithPath: "/etc/hosts")] }; w.model.receiving = true; p = CGPoint(x: f.midX, y: f.maxY - 60); w.open(); await wait(1.2)
        check("drop: the three places go once the file is let go (open \(w.model.open), receiving \(w.model.receiving))", w.model.open && !w.model.receiving); w.close(); p = away; DragFiles.current = { [] }
        // Shortcut screens
        p = CGPoint(x: f.midX, y: f.midY)
        Notches.shared.present(.note); await wait(0.5); check("note: opens ready to write", Notches.shared.current?.model.adding == .note && Notches.shared.current?.panel.firstResponder is NSText)
        Notches.shared.present(.note); check("note: the same shortcut closes it", Notches.shared.current == nil)
        let sp = Space(apps: [.init(path: "/a.app", windows: [.init(screen: "X", x: 0, y: 0, w: 0.5, h: 1)])], tabs: ["https://a.com"], hideOthers: true), pin = Pin.space(sp, name: "Tasarım")
        check("space: kept with the strip", (try? JSONDecoder().decode(Pin.self, from: JSONEncoder().encode(pin))) == pin)
        check("space: older saved strips still open", (try? JSONDecoder().decode(Pin.self, from: Data(#"{"kind":"app","target":"/a.app","name":"a","viaApp":false}"#.utf8))) == Pin.app("/a.app"))
        // Copy several, paste in order
        let pb = NSPasteboard(name: .init("centik.queue")), dir = FileManager.default.temporaryDirectory.appendingPathComponent("centik-queue-\(UUID())"), b = Clipboard(pasteboard: pb, folder: dir), q = PasteQueue.shared
        q.start(b); for t in ["bir", "iki", "üç"] { pb.clearContents(); pb.setString(t, forType: .string); b.check() }
        var got: [String] = []; for _ in 0..<3 { got.append(pb.string(forType: .string) ?? ""); q.pasted(); await wait(0.35) }
        check("queue: pastes in the order copied (\(got))", got == ["bir", "iki", "üç"]); check("queue: ends by itself", !q.active); try? FileManager.default.removeItem(at: dir)
        let keep = [NSPasteboardItem()]; keep[0].setString("eski", forType: .string); keep[0].setString("<b>eski</b>", forType: .html); pb.clearContents(); pb.writeObjects(keep)
        let snap = SelectedText.snapshot(pb); pb.clearContents(); pb.setString("yeni", forType: .string); SelectedText.restore(pb, snap); check("selection: the clipboard comes back as it was", pb.string(forType: .string) == "eski" && pb.string(forType: .html) == "<b>eski</b>")
        // Moving a window: our own, because other apps need the permission
        let tw = NSWindow(contentRect: CGRect(x: f.minX + 200, y: f.minY + 200, width: 500, height: 300), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false); tw.isReleasedWhenClosed = false; tw.makeKeyAndOrderFront(nil); await wait(0.4)
        if let ax = Win.all(getpid()).first(where: { Win.frame($0).map { abs($0.width - 500) < 1 } ?? false }) {
            for s in NSScreen.screens { let r = Place.right.rect(in: s.visibleFrame); Win.set(ax, r); await until { abs(tw.frame.width - r.width) < 2 && abs(tw.frame.minX - r.minX) < 2 }; check("window: goes to the right half of \(s.localizedName) \(tw.frame) \(r)", abs(tw.frame.minX - r.minX) < 2 && abs(tw.frame.width - r.width) < 2 && abs(tw.frame.minY - r.minY) < 2 && abs(tw.frame.height - r.height) < 2) }
        } else { log += "skip window: macOS did not allow it here\n" }
        tw.close()
        // Claude Code events through the real script, with files of our own
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("centik hook \(UUID())"); try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        CodeAlerts.settingsFile = tmp.appendingPathComponent("settings.json"); CodeAlerts.folder = tmp.appendingPathComponent("Olaylar"); CodeAlerts.watching = { false }
        try? #"{"theme":"dark","hooks":{"Stop":[{"hooks":[{"type":"command","command":"benim.sh"}]}]}}"#.write(to: CodeAlerts.settingsFile, atomically: true, encoding: .utf8)
        let c = CodeAlerts.shared; check("claude: turned on", c.set(true) == nil && c.on)
        func hook(_ json: String) { let pr = Process(), i = Pipe(); pr.executableURL = CodeAlerts.script; pr.standardInput = i; do { try pr.run() } catch { return }; i.fileHandleForWriting.write(Data(json.utf8)); try? i.fileHandleForWriting.close(); pr.waitUntilExit() }
        func news() -> String { if case .message(_, let t)? = Activities.shared.current { t } else { "" } }
        hook(#"{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/x/web-app","prompt":"gizli"}"#); await wait(0.4); hook(#"{"hook_event_name":"Stop","session_id":"s1","cwd":"/x/web-app","background_tasks":[]}"#); await wait(0.6); check("claude: a quick answer is not news", news().isEmpty)
        hook(#"{"hook_event_name":"Stop","session_id":"s2","cwd":"/x/web-app","background_tasks":[{"id":"1"}]}"#); await wait(0.6); check("claude: still working in the background is not news", news().isEmpty)
        c.event("UserPromptSubmit", "s3", "/x/web-app", now: .now - 60); hook(#"{"hook_event_name":"Stop","session_id":"s3","cwd":"/x/web-app","background_tasks":[]}"#); await wait(0.8); check("claude: a long job says it is done (\(news()))", news() == "web-app bitti" && Activities.shared.tab == .claude)
        hook(#"{"hook_event_name":"Notification","session_id":"s3","cwd":"/x/web-app","message":"m"}"#); await wait(0.8); check("claude: waiting for approval (\(news()))", news() == "web-app onay bekliyor"); go(edge); await until(1.5) { w.model.open }; check("claude: opening then shows the Claude tab (\(w.model.open), \(S.lastTab), \(String(describing: Activities.shared.tab)))", w.model.open && S.lastTab == .claude); w.close(); go(away)
        check("claude: nothing is left lying around", ((try? FileManager.default.contentsOfDirectory(atPath: CodeAlerts.folder.path)) ?? ["?"]).isEmpty)
        check("claude: turned off, the user's settings are as before", c.set(false) == nil && !c.on && ((try? JSONSerialization.jsonObject(with: Data(contentsOf: CodeAlerts.settingsFile))) as? NSDictionary) == ["theme": "dark", "hooks": ["Stop": [["hooks": [["type": "command", "command": "benim.sh"]]]]]] as NSDictionary)
        try? FileManager.default.removeItem(at: tmp)
        // Selected text through a stand-in for the claude command
        let fake = FileManager.default.temporaryDirectory.appendingPathComponent("centik-claude-\(UUID())"), argsFile = fake.path + ".args"
        func answer(_ body: String, _ t: String) async -> String? {
            try? "#!/bin/sh\n\(body)\n".write(to: fake, atomically: true, encoding: .utf8); chmod(fake.path, 0o700); Claude.stub = fake.path
            var r: String??; Claude.shared.answer("Düzelt.", t) { r = .some($0) }
            await until(15) { r != nil }; return r ?? "timeout"
        }
        let big = String(repeating: "ğüş \"$(x)\" ", count: 1700)
        let echo = await answer("printf '%s\\n' \"$@\" > '\(argsFile)'; cat", big)
        check("selection: long text arrives whole, as data on stdin", echo?.contains(big.trimmingCharacters(in: .whitespaces)) == true && echo?.hasPrefix("Düzelt.") == true)
        let seen = (try? Data(contentsOf: URL(fileURLWithPath: argsFile))).map { String(decoding: $0, as: UTF8.self) } ?? "no file"
        check("selection: the text is not in the arguments, tools are off (\(seen.debugDescription.prefix(400)))", !seen.contains("ğüş") && seen.contains("--tools\n\n"))
        let bad = await answer("exit 1", "a"), early = await answer("echo tamam", big)
        check("selection: a failure is told, a command that ignores its input does no harm", bad == nil && early == "tamam")
        Claude.stub = nil; try? FileManager.default.removeItem(at: fake); try? FileManager.default.removeItem(atPath: argsFile)
        // A screenshot, found the way macOS marks them
        let files = Shelf.shared.files; Shots.shared.update(); await wait(1.5)
        let shot = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("centik-test-\(UUID().uuidString.prefix(6)).png")
        let im = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!.representation(using: .png, properties: [:])!
        try? im.write(to: shot); let yes = try! PropertyListSerialization.data(fromPropertyList: true, format: .binary, options: 0); _ = yes.withUnsafeBytes { setxattr(shot.path, "com.apple.metadata:kMDItemIsScreenCapture", $0.baseAddress, yes.count, 0, 0) }
        for _ in 0..<24 where !Shelf.shared.files.contains(shot) { await wait(0.5) }
        // Whether macOS itself has found it tells a slow Spotlight from a fault of ours.
        let md = Process(), said = Pipe(); md.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind"); md.arguments = ["kMDItemIsScreenCapture == 1"]; md.standardOutput = said; md.standardError = FileHandle.nullDevice
        try? md.run(); let known = String(decoding: said.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).contains(shot.lastPathComponent)
        check("shots: a new screenshot reaches the shelf (Spotlight has it: \(known))", Shelf.shared.files.contains(shot)); try? FileManager.default.removeItem(at: shot); Shelf.shared.prune(); check("shots: the shelf is as before", Shelf.shared.files == files)
        (S.pins, S.snippets, S.notes, S.lastTab, S.hoverDelay, S.haptics) = saved
    }

    @MainActor static func perf() async {
        func cpu() -> Double { var r = rusage(); getrusage(RUSAGE_SELF, &r); return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6 }
        func measure(_ n: String, _ s: Double = 4) async { await wait(1); let a = cpu(); await wait(s); log += String(format: "%@: %.2f%% CPU\n", n, (cpu() - a) / s * 100) }
        Pointer.location = { CGPoint(x: 5, y: 5) }
        Settings.shared.toured = true; Notches.shared.rebuild()
        let w = Notches.shared.windows[0]
        await measure("closed, idle")
        Media.shared.sample(Media.Track(title: "A", artist: "B", album: "", bundle: "com.spotify.client", duration: 300, elapsed: 0, timestamp: Date.now.timeIntervalSince1970, rate: 1, playing: true), nil)
        await measure("closed, music playing")
        Countdown.shared.start(600); await measure("closed, timer running"); Countdown.shared.cancel()
        w.model.pinned = true; w.open(); w.model.pinned = true
        for t in Tab.allCases { Settings.shared.lastTab = t; await measure("open, \(t.rawValue)", 3) }
        w.close()
        for _ in 0..<4 { w.open(); await wait(0.6); w.close(); await wait(0.5) }
        await measure("closed again, idle")
    }

    @MainActor static func clipboard() async {
        let pb = NSPasteboard(name: .init("centik.test")), dir = FileManager.default.temporaryDirectory.appendingPathComponent("centik-test-\(UUID())")
        let c = Clipboard(pasteboard: pb, folder: dir)
        let before = c.items.count
        func put(_ s: String, secret: Bool = false) { pb.clearContents(); let i = NSPasteboardItem(); i.setString(s, forType: .string); if secret { i.setString("", forType: .init("org.nspasteboard.ConcealedType")) }; pb.writeObjects([i]); c.check() }
        put("merhaba"); put("https://example.com/a"); put("#ff8800"); put("merhaba")
        check("clipboard: kinds and no duplicates", c.items.map(\.kind) == [.text, .color, .link] && before == 0)
        put("parola", secret: true); check("clipboard: secrets skipped", c.items.count == 3)
        let img = NSImage(size: NSSize(width: 40, height: 20), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        pb.clearContents(); pb.setData(img.tiffRepresentation!, forType: .tiff); c.check(); await wait(0.5)
        check("clipboard: image stored with thumbnail", c.items.first?.kind == .image && c.thumbnail(c.items[0]) != nil)
        if let i = c.items.first { put("x"); c.copy(i); check("clipboard: image copies back", pb.data(forType: .png) != nil && c.items.first?.id == i.id) }
        let big = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 723, pixelsHigh: 2172, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        for x in stride(from: 0, to: 723, by: 3) { big.setColor(NSColor(deviceRed: CGFloat(x) / 723, green: 0.4, blue: 0.7, alpha: CGFloat(x % 7) / 6), atX: x, y: x * 3) }
        let source = big.representation(using: .png, properties: [:])!
        pb.clearContents(); pb.setData(source, forType: .png); c.check(); await wait(0.5)
        if let i = c.items.first { put("y"); c.copy(i); check("clipboard: PNG pastes back byte for byte, with no other format", pb.data(forType: .png) == source && pb.pasteboardItems?.first?.types == [.png] && NSImage(pasteboard: pb)?.isValid == true); c.delete(i) }
        pb.clearContents(); pb.writeObjects([URL(fileURLWithPath: "/etc/hosts") as NSURL]); c.check()
        check("clipboard: file", c.items.first?.kind == .files && c.items.first?.label == "hosts")
        await wait(0.5)
        check("clipboard: history survives restart", Clipboard(pasteboard: pb, folder: dir).items.count == c.items.count)
        let mode = (try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent("history.json").path)[.posixPermissions]) as? Int
        check("clipboard: file readable only by the user", mode == 0o600)
        let n = c.items.count, gone = c.items.first { $0.kind == .image }!
        c.delete(gone); await wait(0.3); c.undoDelete()
        check("clipboard: undo brings an image back whole", c.items.count == n && FileManager.default.fileExists(atPath: c.imageURL(gone)!.path))
        c.select(0); c.select(99); check("clipboard: arrow selection stays in range", c.selection == n - 1 && c.selected != nil)
        c.query = "merhaba"; check("clipboard: search selects the first hit", c.selected?.text == "merhaba"); c.query = ""
        c.togglePin(c.items[0]); c.clearUnpinned(); await wait(0.4)
        check("clipboard: clear keeps pinned and removes images", c.items.count == 1 && !((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).contains { $0.hasSuffix(".png") })
        try? FileManager.default.removeItem(at: dir)
    }

    @MainActor static func system() async {
        let s = SystemControls.shared
        s.refresh()
        check("system: outputs \(s.outputs.count), volume \(s.canSetVolume), wifi \(s.wifi != nil), battery \(s.battery != nil)", !s.outputs.isEmpty && s.wifi != nil)
        if s.canSetVolume { let v = s.volume, t: Float = v > 0.1 ? v - 0.05 : v + 0.05; let m = s.muted; s.setVolume(t); await wait(0.9); s.refresh(); check("system: volume changes", abs(s.volume - t) < 0.03); s.setVolume(v); if m { s.toggleMute() } }
        if s.canSetVolume, !s.muted { let v = Double(s.volume), d = v > 0.5 ? -0.1 : 0.1; NotchScroll.apply(d, brightness: false, screen: nil); await wait(1); s.refresh(); check("scroll: on the notch changes the volume", abs(Double(s.volume) - v - d) < 0.03); s.setVolume(Float(v)); await wait(1) }
        let D = Displays.shared
        D.scan(); await wait(1.2)
        for d in D.items { let k = d.value > 0.5 ? -0.1 : 0.1, got = D.nudge(d.id, k); check("scroll: ⌥ changes the brightness of \(d.name)", got.map { abs($0 - d.value - k) < 0.02 } ?? false); D.set(d.id, d.value); await wait(0.3) }
        await wait(1.6)
        check("displays: \(D.items.map { "\($0.name) \($0.way) \(Int($0.value * 100))" })", D.items.count == NSScreen.screens.count)
        for d in D.items {
            let others = D.items.filter { $0.id != d.id }, t = d.value > 0.5 ? d.value - 0.3 : d.value + 0.3
            for k in 1...15 { D.set(d.id, d.value + (t - d.value) * Double(k) / 15); await wait(0.02) } // like dragging
            await wait(1.7); D.refreshNative(); D.scan(); await wait(1)
            check("displays: \(d.name) follows the slider", abs((D.items.first { $0.id == d.id }?.value ?? -1) - t) < 0.03)
            check("displays: the others stay as they were", others.allSatisfy { o in abs((D.items.first { $0.id == o.id }?.value ?? -1) - o.value) < 0.03 })
            D.set(d.id, d.value); await wait(1.7); D.refreshNative(); D.scan(); await wait(1)
            check("displays: \(d.name) restored", abs((D.items.first { $0.id == d.id }?.value ?? -1) - d.value) < 0.02)
        }
        if let d = D.items.last {
            let full = Displays.peak(d.id)
            D.sample([.init(id: d.id, name: d.name, way: .software, value: 1)])
            D.set(d.id, 0.5); await wait(0.3); let half = Displays.peak(d.id); D.set(d.id, 0); await wait(0.3); let low = Displays.peak(d.id); D.set(d.id, 1); await wait(0.3)
            check("displays: dimming the picture works (\(full) \(half) \(low))", abs(half / full - 0.575) < 0.03 && low > 0.1)
            check("displays: dimming is undone at full", abs(Displays.peak(d.id) - full) < 0.01)
        }
        s.toggleAwake(); check("system: keep awake on", s.awake); s.toggleAwake(); check("system: keep awake off", !s.awake)
        if let n = s.nightShift { s.toggleNightShift(); await wait(0.4); s.refresh(); check("system: Night Shift changes", s.nightShift == !n); if s.nightShift != n { s.toggleNightShift() }; await wait(0.3); s.refresh(); check("system: Night Shift restored", s.nightShift == n) } else { check("system: Night Shift readable", false) }
        let d = s.dark; s.toggleDark(); await wait(0.5); s.refresh(); check("system: dark mode changes", s.dark == !d); if s.dark != d { s.toggleDark() }; await wait(0.4); s.refresh(); check("system: dark mode restored", s.dark == d)
        await wait(0.9); s.refresh()
    }
}
#endif
