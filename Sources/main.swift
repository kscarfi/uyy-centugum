import AppKit

signal(SIGPIPE, SIG_IGN)

if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        installEditMenu()
        #if DEV
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot") { Snapshot.run(to: CommandLine.arguments[i + 1]); return }
        if CommandLine.arguments.contains("--livetest") { LiveTest.run(); return }
        #endif
        // The check before a release must not depend on earlier starts.
        let guardian = LaunchGuard.shared, checking = CommandLine.arguments.contains("--acilis")
        if !checking { guardian.begin(); guardian.watch() }
        Permission.shared.start()
        if !guardian.safe { Media.shared.start() }
        SystemControls.shared.watchPower()
        Clipboard.shared.start()
        Claude.shared.start()
        Notches.shared.start()
        Agenda.shared.refresh() // only reads what is already allowed; the meeting countdown needs it
        if !guardian.safe {
            Shots.shared.update()
            CodeAlerts.shared.update()
            Snapper.shared.update()
            Devices.shared.start()
        }
        Updates.shared.start()
        MenuIcon.shared.update()
        if checking { LaunchCheck.run(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            CrashReport.shared.look()
            if guardian.safe { Activities.shared.show(.message(icon: "shield.lefthalf.filled", text: L("Güvenli açılış: bazı özellikler kapalı")), for: 7) }
        }
        if !Settings.shared.toured {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { Notches.shared.openHere() }
        } else if Permission.shared.lost {
            DispatchQueue.main.asyncAfter(deadline: .now() + 7) { if Permission.shared.lost { Activities.shared.show(.message(icon: "hand.raised.fill", text: L("Erişilebilirlik iznini yenile")), for: 6) } }
        }
    }

    // Opening the app again, from Finder or Spotlight, shows Settings.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { SettingsWindow.show(); return false }

    // centik://ac/pano opens a tab, for Shortcuts and launchers.
    func application(_ a: NSApplication, open urls: [URL]) {
        guard let u = urls.first else { return }
        if u.host == "ayarlar" { SettingsWindow.show(); return }
        if u.host == "ara" { Notches.shared.present(.search); return }
        if u.host == "not" { Notches.shared.present(.note); return }
        let names: [String: Tab] = ["bugun": .today, "raf": .shelf, "muzik": .media, "pano": .clipboard, "kontroller": .controls, "claude": .claude]
        if let t = names[u.lastPathComponent] { Settings.shared.lastTab = t }
        if Notches.shared.current == nil { Notches.shared.openHere() }
    }

    func applicationWillTerminate(_ n: Notification) { LaunchGuard.shared.settled(); Recorder.shared.finishNow(); Media.shared.stop() }

    /// Without a menu, ⌘C, ⌘V and ⌘A would not work in text fields.
    private func installEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(), app = NSMenu()
        app.addItem(withTitle: L("Ayarlar…"), action: #selector(showSettings), keyEquivalent: ",").target = self
        app.addItem(withTitle: L("Pencereyi Kapat"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        app.addItem(withTitle: L("Çentuğum'dan Çık"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = app
        main.addItem(appItem)
        let editItem = NSMenuItem(), edit = NSMenu(title: L("Düzen"))
        edit.addItem(withTitle: L("Geri Al"), action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: L("Kes"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Kopyala"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Yapıştır"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Tümünü Seç"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
    @objc private func showSettings() { SettingsWindow.show() }
}

/// Run on the finished app before every release: it has to start, stay up, and move the sound wave.
/// Drawing problems only show here, because the released build is optimized and the test builds are not.
enum LaunchCheck {
    static func run() {
        let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 60, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        let bars = Equalizer.Bars()
        bars.frame = NSRect(x: 20, y: 13, width: 18, height: 14)
        w.contentView?.wantsLayer = true
        w.contentView?.addSubview(bars)
        w.orderFrontRegardless()
        var seen: [[CGFloat]] = []
        for i in 0..<8 { DispatchQueue.main.asyncAfter(deadline: .now() + 1 + Double(i) * 0.13) { seen.append(bars.heights) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            let moved = seen.count == 8 && (0..<4).allSatisfy { b in
                let h = seen.compactMap { $0.count == 4 ? $0[b] : nil }
                return h.count == 8 && h.max()! - h.min()! > 0.1
            }
            print(moved ? "acilis tamam" : "ses dalgasi oynamadi \(seen)")
            fflush(stdout)
            Media.shared.stop()
            exit(moved ? 0 : 1)
        }
    }
}

let delegate = AppDelegate()
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
