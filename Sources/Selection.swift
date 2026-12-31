import AppKit
import SwiftUI

/// Text selected in any app, sent to Claude and pasted back in its place.
final class SelectedText: ObservableObject {
    static let shared = SelectedText()
    enum State: Equatable { case choosing, working(String), done(String), failed(String) }
    @Published private(set) var text = ""
    @Published private(set) var state = State.choosing
    private var run = 0

    static let actions: [(String, String, String)] = [
        (L("Düzelt"), "checkmark.seal", L("Metnin yazım, noktalama ve anlatımını düzelt. Anlamını, dilini ve üslubunu değiştirme.")),
        (L("Kısalt"), "arrow.down.right.and.arrow.up.left", L("Metni aynı dilde, önemli bilgileri koruyarak belirgin biçimde kısalt.")),
        (L("Resmîleştir"), "briefcase", L("Metni aynı dilde, kibar ve resmî bir üslupla yeniden yaz.")),
        (L("Türkçeye Çevir"), "character.bubble", L("Metni doğal bir Türkçeye çevir.")),
        (L("İngilizceye Çevir"), "globe", L("Metni doğal bir İngilizceye çevir.")),
        (L("Özetle"), "text.alignleft", L("Metni Türkçe, birkaç cümleyle özetle.")),
        (L("Açıkla"), "lightbulb", L("Metnin ne anlattığını Türkçe ve basitçe açıkla."))]

    /// ⌃⌥C
    func start() {
        guard Access.trusted() else { Access.ask(L("Seçili metni almak")); return }
        grab { [self] t in
            guard let t, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                Activities.shared.show(.message(icon: "selection.pin.in.out", text: L("Önce bir metin seç")), for: 2); return
            }
            begin(t)
            Notches.shared.present(.selection)
        }
    }
    func begin(_ t: String) { run += 1; text = String(t.prefix(20_000)); state = .choosing }

    /// Asks the app for its selection; if it does not tell, copies it and puts the clipboard back.
    private func grab(_ done: @escaping (String?) -> Void) {
        var f: CFTypeRef?, v: CFTypeRef?
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.3)
        if AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &f) == .success, let f, CFGetTypeID(f) == AXUIElementGetTypeID(),
           AXUIElementCopyAttributeValue(f as! AXUIElement, kAXSelectedTextAttribute as CFString, &v) == .success, let s = v as? String, !s.isEmpty { done(s); return }
        let pb = NSPasteboard.general, old = Self.snapshot(pb), n = pb.changeCount
        Keys.command(8)
        func poll(_ left: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                if pb.changeCount == n { if left > 0 { poll(left - 1) } else { done(nil) }; return }
                let s = pb.string(forType: .string)
                Self.restore(pb, old)
                Clipboard.shared.ignoreCurrent()
                done(s)
            }
        }
        poll(18)
    }
    static func snapshot(_ pb: NSPasteboard) -> [NSPasteboardItem] {
        (pb.pasteboardItems ?? []).map { i in let c = NSPasteboardItem(); for t in i.types { if let d = i.data(forType: t) { c.setData(d, forType: t) } }; return c }
    }
    static func restore(_ pb: NSPasteboard, _ items: [NSPasteboardItem]) { pb.clearContents(); if !items.isEmpty { pb.writeObjects(items) } }

    func perform(_ name: String, _ instruction: String, _ model: NotchModel) {
        guard Claude.shared.canAnswer else { // not signed in here: the Claude app does it
            Claude.shared.new(.chat, prompt: instruction + "\n\n" + text); model.adding = nil; model.dismiss(); return
        }
        run += 1
        let mine = run
        state = .working(name)
        Claude.shared.answer(instruction, text) { [weak self] r in
            guard let self, self.run == mine else { return }
            self.state = r.map(State.done) ?? .failed(L("Claude yanıt vermedi. Bağlantını ve limitini kontrol edip tekrar dene."))
        }
    }
    func back() { run += 1; state = .choosing }
    #if DEV
    func sample(_ t: String, _ s: State) { text = t; state = s }
    #endif
}

struct SelectionPane: View {
    @ObservedObject var model: NotchModel
    @ObservedObject private var sel = SelectedText.shared
    @State private var own = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PaneHeader(title: L("Seçili Metin"), model: model) {
                switch sel.state {
                case .done(let r):
                    Button(L("Başka İşlem")) { sel.back() }.buttonStyle(PillButton())
                    Button(L("Kopyala")) { Clipboard.shared.deliver(r, model) }.buttonStyle(PillButton())
                    Button(L("Yerine Yapıştır")) { Clipboard.shared.deliver(r, model, paste: true) }.buttonStyle(PillButton(prominent: true)).keyboardShortcut(.defaultAction)
                case .working, .failed: Button(L("Vazgeç")) { sel.back() }.buttonStyle(PillButton())
                case .choosing: EmptyView()
                }
            }
            switch sel.state {
            case .choosing: choose
            case .working(let n): VStack(spacing: 10) { ProgressView().controlSize(.small); Text(L("\(n): Claude çalışıyor")).foregroundStyle(Theme.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
            case .done(let r): Module(padding: 14) { ScrollView { Text(r).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 14) }.modifier(FadingScroll()) }
            case .failed(let m): Empty(icon: "exclamationmark.triangle", title: L("Olmadı"), detail: m) { Button(L("Tekrar Dene")) { sel.back() }.buttonStyle(PillButton()) }
            }
        }
        .animation(Motion.tab, value: sel.state)
    }
    private var choose: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sel.text.trimmingCharacters(in: .whitespacesAndNewlines)).font(.callout).foregroundStyle(Theme.secondary).lineLimit(2)
                .padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.card))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(SelectedText.actions, id: \.0) { a in
                    Button { sel.perform(a.0, a.2, model) } label: { Label(a.0, systemImage: a.1).labelStyle(TightLabel(spacing: 6)).font(.callout.weight(.medium)).lineLimit(1).frame(maxWidth: .infinity).frame(height: 34)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Theme.card)).contentShape(Rectangle()) }.buttonStyle(.press)
                }
            }
            HStack(spacing: 8) {
                Field(label: L("Ya da ne yapılacağını yaz"), text: $own, icon: Brand.claude.rawValue).focused($typing).onSubmit(send)
                Button(L("Gönder"), action: send).buttonStyle(PillButton(prominent: true)).disabled(own.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Spacer(minLength: 0)
        }
        .onAppear { typing = true }
    }
    private func send() { let t = own.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { sel.perform(L("İstediğin işlem"), t, model) } }
}
