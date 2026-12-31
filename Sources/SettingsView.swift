import SwiftUI

enum SettingsPane: String, CaseIterable { case general, interaction, news, helpers, tabs, apps, clipboard }

final class SettingsWindow {
    private static var window: NSWindow?
    private static let tabs = Panes()

    static func show(_ pane: SettingsPane? = nil) {
        if window == nil {
            tabs.tabStyle = .toolbar
            let last = UserDefaults.standard.string(forKey: "settingsPane")
            add("general", "Genel", "gearshape", General())
            add("interaction", "Etkileşim", "cursorarrow.motionlines", InteractionPane())
            add("news", "Bildirimler", "bell.badge", NewsPane())
            add("helpers", "Yardımcılar", "wand.and.stars", HelpersPane())
            add("tabs", "Sekmeler", "rectangle.split.3x1", TabsPane())
            add("apps", "Şerit", "dock.rectangle", AppsPane())
            add("clipboard", "Pano", "doc.on.clipboard", ClipboardPane())
            let w = NSWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            window = w
            if let i = tabs.tabViewItems.firstIndex(where: { $0.identifier as? String == last }) { tabs.selectedTabViewItemIndex = i }
            tabs.fit(animate: false)
            w.center()
        }
        if let pane, let i = tabs.tabViewItems.firstIndex(where: { $0.identifier as? String == pane.rawValue }) { tabs.selectedTabViewItemIndex = i }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private static func add<V: View>(_ id: String, _ title: String, _ icon: String, _ v: V) {
        let size = CGSize(width: 540, height: ["general": 760, "interaction": 610, "news": 520, "helpers": 480, "tabs": 330, "apps": 470, "clipboard": 350][id]!)
        let c = NSHostingController(rootView: v.frame(width: size.width, height: size.height))
        c.sizingOptions = []
        c.preferredContentSize = size
        c.title = title
        let t = NSTabViewItem(viewController: c)
        t.identifier = id
        t.label = title
        t.image = NSImage(systemSymbolName: icon, accessibilityDescription: title)
        tabs.addTabViewItem(t)
    }
}

/// Remembers the last pane and grows or shrinks the window to fit each one.
private final class Panes: NSTabViewController {
    override func tabView(_ v: NSTabView, didSelect item: NSTabViewItem?) {
        super.tabView(v, didSelect: item)
        if let id = item?.identifier as? String, view.window != nil { UserDefaults.standard.set(id, forKey: "settingsPane") }
        fit(animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    func fit(animate: Bool) {
        guard let w = view.window, tabViewItems.indices.contains(selectedTabViewItemIndex), let c = tabViewItems[selectedTabViewItemIndex].viewController else { return }
        w.title = c.title ?? ""
        var f = w.frame
        let h = f.height - w.contentLayoutRect.height + c.preferredContentSize.height
        f.origin.y += f.height - h; f.size = CGSize(width: c.preferredContentSize.width, height: h)
        w.setFrame(f, display: true, animate: animate && w.isVisible)
    }
}

private struct General: View {
    @ObservedObject private var s = Settings.shared
    @ObservedObject private var updates = Updates.shared
    @ObservedObject private var guardian = LaunchGuard.shared
    @ObservedObject private var crash = CrashReport.shared
    @State private var message: String?
    @State private var old = Updates.previous()?.version
    @State private var confirmBack = false
    var body: some View {
        Form {
            Section("Sürüm") {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Uyy Çentuğum! \(Updates.version)")
                        if let t = updateText { Text(t).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    }
                    Spacer()
                    if updates.busy { ProgressView().controlSize(.small) }
                    else if updates.ready != nil { Button("Şimdi Kur") { updates.install() }.buttonStyle(.borderedProminent) }
                    else { Button("Denetle") { updates.check() } }
                }
                Option("Yeni sürüm çıkınca sor", "Birkaç saatte bir GitHub'a bakar, çentikte güncellemek ister misin diye sorar. Kendiliğinden kurmaz.", $s.autoUpdate)
                if let old {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) { Text("Önceki sürüm: \(old)"); Text("Bu sürümde bir sorun yaşarsan geri dönebilirsin. Verilerin kalır.").font(.callout).foregroundStyle(.secondary) }
                        Spacer()
                        Button("Geri Dön…") { confirmBack = true }.disabled(updates.busy)
                    }
                    .confirmationDialog("\(old) sürümüne dönülsün mü?", isPresented: $confirmBack) { Button("\(old) Sürümüne Dön") { updates.goBack() }; Button("Vazgeç", role: .cancel) {} } message: { Text("Çentuğum kapanıp yeniden açılır.") }
                }
            }
            if guardian.safe {
                Section("Güvenli açılış") {
                    Text("Çentuğum iki kez üst üste açılamadığı için müzik, aygıt bildirimleri, pencere yerleştirme ve ekran görüntüsü yakalama kapalı başladı.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack { if crash.file != nil { Button("Çökme Raporunu Kopyala") { crash.copy() } }; Spacer(); Button("Normal Aç") { guardian.normal() }.buttonStyle(.borderedProminent) }
                }
            } else if crash.file != nil {
                Section("Beklenmedik kapanma") {
                    HStack { Text("Rapor uygulamanın nerede durduğunu söyler. Pano içeriğin raporda yer almaz.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true); Spacer(); Button("Raporu Kopyala") { crash.copy() } }
                }
            }
            Section {
                Toggle("Mac açılınca başlat", isOn: Binding(get: { s.launchAtLogin }, set: { message = s.setLaunchAtLogin($0) }))
                if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
            }
            Section("Açılma") {
                Picker("Üzerine gelince", selection: $s.hoverDelay) {
                    Text("Hemen aç").tag(0.0)
                    Text("Kısa bekle").tag(0.2)
                    Text("Biraz bekle").tag(0.4)
                    Text("Uzun bekle").tag(0.7)
                }
                Toggle("Kısayolları kullan", isOn: $s.shortcutEnabled).onChange(of: s.shortcutEnabled) { Notches.shared.updateShortcut() }
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                    GridRow { key("⌃⌥N"); Text("Panel"); key("⌃⌥S"); Text("Sıralı yapıştırma") }
                    GridRow { key("⌃⌥V"); Text("Pano, 1-9 yapıştırır"); key("⌃⌥C"); Text("Seçili metin, Claude ile") }
                    GridRow { key("⌃⌥F"); Text("Ara, hesapla"); key("⌘1-6"); Text("Panelde sekme değiştir") }
                    GridRow { key("⌃⌥K"); Text("Hızlı not"); key("⌥1-9"); Text("Panelde şeritten aç") }
                }
                .font(.callout).foregroundStyle(.secondary).opacity(s.shortcutEnabled ? 1 : 0.5)
                Toggle("Çentiksiz monitörlerde de göster", isOn: $s.showOnExternal).onChange(of: s.showOnExternal) { Notches.shared.rebuild() }
                Toggle("Dokunsal geri bildirim", isOn: $s.haptics)
            }
            Section("Görünüm") {
                Toggle("Çentikte canlı bilgileri göster", isOn: $s.showWings)
                Toggle("Uygulama şeridini göster", isOn: $s.showDock)
                Toggle("Menü çubuğunda da simge göster", isOn: $s.menuIcon)
            }
            Section { HStack { Button("Tanıtımı Göster") { TourView.restart() }; Spacer(); Button("Çentuğum'dan Çık") { NSApp.terminate(nil) } } }
        }
        .formStyle(.grouped)
    }
    private var updateText: String? {
        switch updates.state {
        case .idle: nil
        case .checking: "Denetleniyor"
        case .current: "En yeni sürüm bu."
        case .available(let r): "\(r.version) sürümü hazır. İndirilir, kurulur ve Çentuğum yeniden açılır."
        case .downloading(_, let p): "İndiriliyor, %\(Int(p * 100))"
        case .installing: "Kuruluyor"
        case .failed(let why): why
        }
    }
}

/// Shows itself only while the Accessibility permission is missing, and follows it live.
struct PermissionRow: View {
    let why: String
    @ObservedObject private var permission = Permission.shared
    var body: some View {
        if !permission.granted {
            HStack(spacing: 10) {
                Text(permission.waiting ? "Sistem Ayarları'nda Uyy Çentuğum!'u aç. Açınca burası kendiliğinden güncellenir."
                     : permission.lost ? "Güncelleme sonrası Erişilebilirlik izninin yenilenmesi gerekiyor. Eski kaydı Çentuğum siler, sen yalnızca yeniden açarsın."
                     : why).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer()
                if permission.waiting { ProgressView().controlSize(.small) }
                Button(permission.waiting ? "Ayarları Aç" : permission.lost ? "İzni Yenile…" : "İzin Ver…") { if permission.waiting { Access.openSettings() } else { permission.request(open: true) } }
            }
        }
    }
}

private struct NewsPane: View {
    @ObservedObject private var s = Settings.shared
    @ObservedObject private var code = CodeAlerts.shared
    @State private var problem: String?
    var body: some View {
        Form {
            Section("Mac'in") {
                Option("Bağlanan ve ayrılan aygıtlar", "Monitör, fare, klavye ve kulaklık. Adı çentikte kısaca belirir.", $s.deviceNews)
                Option("Diskler", "USB bellek ya da disk takılınca ve çıkınca.", $s.diskNews)
                Option("İnternet kesilince", "Bağlantı gidince ve geri gelince.", $s.netNews)
            }
            Section("Claude") {
                Option("Limit dolmaya yaklaşınca", "%80'e gelince, dolunca ve yenilenince.", $s.limitAlerts)
                Option("Claude Code bitince ve onay bekleyince", "Claude Code'un ayar dosyasına üç kanca ekler. Kapatınca siler. Yazdıkların saklanmaz.", Binding(get: { code.on }, set: { problem = code.set($0) }))
                if let problem { Text(problem).font(.callout).foregroundStyle(.orange) }
            }
            Section { Text("Toplantı uyarıları ve ekran görüntüleri Yardımcılar'da.").font(.callout).foregroundStyle(.secondary) }
        }
        .formStyle(.grouped)
        .onAppear { code.update() }
    }
}

private func key(_ s: String) -> some View { Text(s).monospaced().foregroundStyle(.primary).frame(width: 44, alignment: .leading) }

/// A switch with one line that says what it does.
private struct Option: View {
    let title: String, detail: String
    @Binding var on: Bool
    init(_ t: String, _ d: String, _ on: Binding<Bool>) { title = t; detail = d; _on = on }
    var body: some View { Toggle(isOn: $on) { Text(title); Text(detail) } }
}

private struct InteractionPane: View {
    @ObservedObject private var s = Settings.shared
    var body: some View {
        Form {
            Section("Tıklamadan") {
                Option("Sekmeye gelince aç", "İmleç sekmenin üstünde kısa bir an durunca geçer.", $s.hoverTabs)
                Option("Büyük önizleme", "Panodaki kartın ya da şeritteki Chrome'un üstünde bekleyince çıkar.", $s.previews)
                Option("Önce küçük kart", "Müzik çalarken ya da toplantı yaklaşınca önce küçük kart açılır, beklersen panel.", $s.miniPlayer)
                Option("Yazınca ara", "Panel açıkken yazmaya başlaman yeter. Başka yerde yazıyorsan klavyeni almaz.", $s.typeToSearch)
            }
            Section("İki parmakla") {
                Option("Çentikte kaydır", "Sesi değiştirir. ⌥ basılıyken o ekranın parlaklığını.", $s.notchScroll)
            }
            Section("Kendiliğinden") {
                Option("Duruma uygun sekmeyle aç", "Toplantı yakınsa Bugün, yeni kopyaladıysan Pano, müzik çalıyorsa Müzik.", $s.smartTab)
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text("Aramada sık seçtiklerin üste çıkar"); Text("Yalnızca bu Mac'te tutulur. Pano içeriği kaydedilmez.").font(.callout).foregroundStyle(.secondary) }
                    Spacer()
                    Button("Sıfırla") { s.habits = Habits() }.disabled(s.habits.picks.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct HelpersPane: View {
    @ObservedObject private var s = Settings.shared
    var body: some View {
        Form {
            Section("Pencereler") {
                Option("Çentiğe sürükleyerek yerleştir", "Pencereyi çentiğe götür, çıkan düzenlerden birinin üstüne bırak.", $s.windowSnap).onChange(of: s.windowSnap) { Snapper.shared.update() }
                Text(Snapper.rivalRunning ? "Başka bir pencere yöneticisi çalıştığı için ⌃⌥ ok kısayolları kapalı." : "⌃⌥ ile oklar da yerleştirir. ⌘ de basılıysa pencere öbür ekrana geçer.").font(.callout).foregroundStyle(.secondary)
                PermissionRow(why: "Pencereler, sıralı yapıştırma ve seçili metin için Erişilebilirlik izni gerekiyor.")
            }
            Section("Toplantılar") {
                Option("Toplantı yaklaşınca göster", "Son 5 dakikada çentikte geri sayım, görüşmede mikrofon durumu.", $s.meetingAlerts).onChange(of: s.meetingAlerts) { Agenda.shared.refresh(); Meetings.shared.plan() }
                if Agenda.shared.access != .granted { HStack { Text("Takvim izni gerekiyor.").foregroundStyle(.secondary); Spacer(); Button("Takvimi Bağla…") { Agenda.shared.connect() } } }
            }
            Section("Ekran görüntüleri") {
                Option("Yeni görüntüleri Rafa koy", "Çektiğin görüntü çentikte belirir. Dosya yerinde kalır, Rafta son 10'u durur.", $s.catchShots).onChange(of: s.catchShots) { Shots.shared.update() }
            }
        }
        .formStyle(.grouped)
        .onAppear { Permission.shared.check() }
    }
}

private struct TabsPane: View {
    @ObservedObject private var s = Settings.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sürükleyerek sırala, kapatarak gizle.").foregroundStyle(.secondary)
            List {
                ForEach($s.tabs) { $slot in
                    HStack {
                        Label { Text(slot.tab.title) } icon: { Glyph(slot.tab.icon, size: 13) }
                        Spacer()
                        Reposition(name: slot.tab.title, first: s.tabs.first == slot, last: s.tabs.last == slot) { step in
                            if let i = s.tabs.firstIndex(of: slot) { s.tabs.swapAt(i, i + step) }
                        }
                        Toggle(slot.tab.title, isOn: $slot.visible).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .disabled(slot.visible && s.visibleTabs.count == 1)
                    }
                    .padding(.vertical, 4)
                }
                .onMove { s.tabs.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5))).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(20)
    }
}

private struct AppsPane: View {
    @ObservedObject private var s = Settings.shared
    private func add(_ k: AddKind) { Notches.shared.openHere(); Notches.shared.current?.model.adding = k }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Şerit", selection: Binding(get: { s.stripID }, set: { s.show($0) })) { ForEach(s.strips) { Text($0.name).tag($0.id) } }.fixedSize()
                Spacer()
                Button("Yeni Şerit…") { add(.strip(nil)) }
                Button("Adlandır…") { add(.strip(s.stripID)) }.accessibilityLabel("Şeridi yeniden adlandır")
                Button("Sil") { s.removeStrip(s.stripID) }.disabled(s.strips.count == 1)
            }
            Text("Sürükleyerek sırala. Panelde simgeyi şeridin dışına sürükleyip bırakırsan kalkar.").foregroundStyle(.secondary)
            List {
                ForEach(s.pins) { p in
                    HStack {
                        PinIcon(pin: p, size: 26)
                        Text(p.name).lineLimit(1)
                        if Dock.shared.missing(p) { Text("Bulunamadı").foregroundStyle(.secondary) }
                        Spacer()
                        if p.kind == .app { Button("Değiştir…") { s.replace(p) }.controlSize(.small) }
                        Reposition(name: p.name, first: s.pins.first == p, last: s.pins.last == p) { s.move(p, by: $0) }
                        Button { s.remove(p) } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                            .help("Kaldır").accessibilityLabel("\(p.name) kaldır")
                    }
                    .padding(.vertical, 2)
                }
                .onMove { s.pins.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.inset).scrollContentBackground(.hidden)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.5))).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay { if s.pins.isEmpty { Text("Şerit boş").foregroundStyle(.secondary) } }
            Menu("Ekle") {
                Button("Uygulama…") { Notches.shared.pickApps(multiple: true) { s.addApps($0) } }
                Button("Açık Chrome Sekmesi…") { add(.tabs) }.disabled(Chrome.url == nil)
                Button("WhatsApp Sohbeti…") { add(.whatsapp) }
                Button("Çalışma Alanı…") { add(.space(nil)) }
            }
            .fixedSize()
        }
        .padding(20)
    }
}

/// Up and down buttons, so ordering never depends on dragging.
private struct Reposition: View {
    let name: String, first: Bool, last: Bool
    let move: (Int) -> Void
    var body: some View {
        HStack(spacing: 2) {
            Button { move(-1) } label: { Image(systemName: "chevron.up") }.disabled(first).accessibilityLabel("\(name) yukarı taşı")
            Button { move(1) } label: { Image(systemName: "chevron.down") }.disabled(last).accessibilityLabel("\(name) aşağı taşı")
        }
        .buttonStyle(.borderless)
    }
}

private struct ClipboardPane: View {
    @ObservedObject private var s = Settings.shared
    var body: some View {
        Form {
            Section {
                Toggle("Kopyaladıklarımı kaydet", isOn: Binding(get: { !s.clipPaused }, set: { s.clipPaused = !$0 }))
                Picker("Saklanacak öğe", selection: $s.clipLimit) { ForEach([20, 60, 120, 250], id: \.self) { Text("\($0)").tag($0) } }
                    .onChange(of: s.clipLimit) { Clipboard.shared.trim() }
                Toggle("Çentuğum kapanınca da hatırla", isOn: $s.clipPersist).onChange(of: s.clipPersist) { Clipboard.shared.save() }
            } footer: {
                Text("Geçmiş yalnızca bu Mac'te durur. Parola yöneticilerinin gizli işaretlediği içerik kaydedilmez. Sabitlenenler sınıra sayılmaz.").foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            }
            Section {
                Toggle("Tıklayınca öndeki uygulamaya yapıştır", isOn: $s.autoPaste).onChange(of: s.autoPaste) {
                    if s.autoPaste { Permission.shared.request() }
                }
                if s.autoPaste { PermissionRow(why: "Bunun için Erişilebilirlik izni gerekiyor. O zamana kadar yalnızca kopyalanır.") }
            }
        }
        .formStyle(.grouped)
        .onAppear { Permission.shared.check() }
    }
}
