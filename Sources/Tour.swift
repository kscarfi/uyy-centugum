import SwiftUI

/// Four short pages, shown once and skippable: how it opens, what is inside,
/// what can be connected, and the shortcuts. Leaving in the middle keeps the page.
struct TourView: View {
    @ObservedObject var model: NotchModel
    @AppStorage("tourPage") private var page = 0
    @State private var forward: CGFloat = 1
    @State private var login = true
    @State private var message: String?
    @ObservedObject private var settings = Settings.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let count = 4

    static func restart() {
        UserDefaults.standard.set(0, forKey: "tourPage")
        Notches.shared.closeAll()
        Settings.shared.toured = false
        Notches.shared.openHere()
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: hello
                case 1: inside
                case 2: connect
                default: keys
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(page).transition(reduceMotion ? .opacity : .slide(forward))
            ZStack {
                HStack(spacing: 7) { ForEach(0..<Self.count, id: \.self) { i in Capsule().fill(.white.opacity(i == page ? 0.9 : 0.28)).frame(width: i == page ? 16 : 6, height: 6) } }
                    .accessibilityElement().accessibilityLabel("Sayfa \(page + 1) / \(Self.count)")
                HStack {
                    if page > 0 { Button("Geri") { go(-1) }.buttonStyle(PillButton()) } else { Button("Geç") { finish() }.buttonStyle(PillButton()).help("Tanıtımı atla") }
                    Spacer()
                    if page > 0, page < Self.count - 1 { Button("Geç") { finish() }.buttonStyle(.plain).foregroundStyle(Theme.secondary).padding(.trailing, 8) }
                    Button(page == Self.count - 1 ? "Başla" : "Devam") { if page == Self.count - 1 { finish() } else { next() } }
                        .buttonStyle(PillButton(prominent: true)).keyboardShortcut(.defaultAction)
                }
            }
            .frame(height: 28)
        }
        .padding(.top, 6)
        .padding(.bottom, Metrics.margin)
        .animation(reduceMotion ? Motion.calm : Motion.tab, value: page)
        .onAppear { page = min(max(0, page), Self.count - 1); login = settings.veteran ? settings.launchAtLogin : true }
    }

    private func go(_ d: Int) { forward = d > 0 ? 1 : -1; page += d; Haptic.tap() }
    private func next() {
        if page == 0, message == nil, login != settings.launchAtLogin, let m = settings.setLaunchAtLogin(login) { message = m; login = false; return }
        go(1)
    }
    private func finish() { page = 0; withAnimation(Motion.tab) { settings.toured = true } }

    // MARK: Pages

    private var hello: some View {
        VStack(spacing: 11) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
            Text(settings.veteran ? "Çentuğum'da yenilikler var" : "Uyy, Çentuğum hazır!").font(.title.weight(.semibold))
            Text("İmleci ekranın üst ortasındaki \(model.hasNotch ? "çentiğe" : "siyah çizgiye") götür, bu panel açılır.\nUzaklaşınca kendiliğinden kapanır.")
                .multilineTextAlignment(.center).foregroundStyle(Theme.secondary).lineSpacing(3)
            Toggle("Mac açılınca Çentuğum da başlasın", isOn: $login).toggleStyle(.checkbox).padding(.top, 4)
            if let message { Text(message).font(.callout).foregroundStyle(Theme.warn).multilineTextAlignment(.center) }
        }
        .font(.body)
    }

    private var inside: some View {
        VStack(spacing: 14) {
            title("Neler yapar?", "Hepsi bir hareket uzağında.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                fact("doc.on.clipboard", "Kopyaladıkların durur", "Pano'da ara, türüne göre süz, yeniden yapıştır.")
                fact("magnifyingglass", "Yazman yeterli", "Uygulama, dosya, emoji bulur. 1250 * 1,20 yaz, hesaplar.")
                fact("tray.full", "Dosyanı çentiğe bırak", "Raf taşır. Son indirdiklerin de yanında.")
                fact("dock.rectangle", "Şeridin senin", "Uygulama sürükle, sekme ve sohbet sabitle.")
                fact("cable.connector", "Haberin olur", "Monitör, fare, toplantı ve Claude limiti çentikte.")
                fact("macwindow.on.rectangle", "Pencereyi çentiğe sürükle", "Çıkan düzenlerden birine bırak, yerleşir.")
            }
        }
    }
    private func fact(_ icon: String, _ t: String, _ d: String) -> some View {
        HStack(spacing: 11) {
            Glyph(icon, size: 17).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) { Text(t).font(.callout.weight(.semibold)); Text(d).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 62)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card)).accessibilityElement(children: .combine)
    }

    private var connect: some View {
        VStack(spacing: 14) {
            title("İstediklerini bağla", "Hiçbiri zorunlu değil. Sonra Ayarlar'dan da açabilirsin.")
            Connections(model: model)
        }
    }

    private var keys: some View {
        VStack(spacing: 14) {
            title("Kısayollar", "Her uygulamada çalışır.")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
                key(["⌃", "⌥", "N"], "Paneli aç")
                key(["⌃", "⌥", "F"], "Her yerde ara")
                key(["⌃", "⌥", "V"], "Pano geçmişi")
                key(["⌃", "⌥", "K"], "Hızlı not")
                key(["⌃", "⌥", "C"], "Seçili metin, Claude ile")
                key(["⌃", "⌥", "S"], "Sıralı yapıştırma")
                key(["⌃", "⌥", "←"], "Pencereyi yerleştir")
                key(["⌘", ","], "Panelde Ayarlar")
            }
            Text("Çentikte iki parmakla kaydır: ses. ⌥ basılıyken: parlaklık.").font(.callout).foregroundStyle(Theme.secondary)
        }
    }
    private func key(_ caps: [String], _ what: String) -> some View {
        HStack(spacing: 4) {
            ForEach(caps, id: \.self) { c in
                Text(c).font(.system(size: 13, weight: .medium, design: .rounded)).frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.16))).overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.12)))
            }
            Text(what).font(.callout.weight(.medium)).padding(.leading, 6)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).frame(height: 42).background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.card)).accessibilityElement(children: .combine)
    }
    private func title(_ t: String, _ d: String) -> some View {
        VStack(spacing: 3) { Text(t).font(.title2.weight(.semibold)); Text(d).font(.callout).foregroundStyle(Theme.secondary) }
    }
}

/// Each row says what it is for, and turns into a tick when done.
private struct Connections: View {
    let model: NotchModel
    @ObservedObject private var permission = Permission.shared
    @ObservedObject private var agenda = Agenda.shared
    @ObservedObject private var claude = Claude.shared
    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        VStack(spacing: 8) {
            row("accessibility", .blue, "Erişilebilirlik", permission.lost ? "Güncellemeden sonra yenilenmesi gerekiyor." : "Yapıştırma, pencere yerleştirme ve seçili metin için.",
                done: permission.granted, busy: permission.waiting, button: permission.lost ? "Yenile" : "İzin Ver") { model.close(); permission.request(open: true) }
            row("calendar", .red, "Takvim", "Toplantı yaklaşınca haber verir, tek tıkla katılırsın.",
                done: agenda.access == .granted, button: agenda.access == .denied ? "Ayarları Aç" : "Bağla") { agenda.connect() }
            row(Brand.claude.rawValue, Brand.claude.tint, "Claude", claudeText, done: [.ready, .noLimits].contains(claude.state), busy: [.signingIn, .loading].contains(claude.state),
                button: claude.state == .noCLI ? "Nasıl Kurulur" : "Giriş Yap") { if claude.state == .noCLI { claude.openInstallGuide() } else { claude.signIn() } }
            row("arrow.down.circle.fill", .teal, "İndirilenler", "Son inen dosyalar Raf'ta hazır durur.",
                done: downloads.state == .ready, button: downloads.state == .denied ? "Ayarları Aç" : "Göster") { if downloads.state == .denied { Downloads.openPermission() } else { downloads.connect() } }
        }
        .animation(Motion.tab, value: permission.granted)
        .onAppear { permission.check(); claude.refresh() }
    }
    private var claudeText: String {
        switch claude.state {
        case .noCLI: "Limitler Claude Code üzerinden okunur, önce onu kur."
        case .signingIn: "Tarayıcıda girişi tamamla."
        default: "Kullanım limitlerin çentikte. Şifren Çentuğum'a gelmez."
        }
    }
    private func row(_ icon: String, _ tint: Color, _ name: String, _ why: String, done: Bool, busy: Bool = false, button: String, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Glyph(icon, size: 15).foregroundStyle(.white).frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint.gradient))
            VStack(alignment: .leading, spacing: 1) { Text(name).font(.callout.weight(.semibold)); Text(why).font(.subheadline).foregroundStyle(Theme.secondary).lineLimit(1) }
            Spacer(minLength: 8)
            if done { Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(.green).transition(.pop).accessibilityLabel("Bağlı") }
            else { if busy { ProgressView().controlSize(.small) }; Button(button, action: run).buttonStyle(PillButton()) }
        }
        .padding(.horizontal, 12).frame(height: 48).background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card))
    }
}
