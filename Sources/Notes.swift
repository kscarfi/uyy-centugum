import AppKit
import EventKit
import SwiftUI

/// Text the user writes often. {tarih}, {saat} and {pano} are filled in when used.
struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var text: String
    func expanded(now: Date = .now, clipboard: String? = NSPasteboard.general.string(forType: .string)) -> String {
        // Both languages work, so changing the app's language breaks no snippet.
        [("{date}", "{tarih}"), ("{time}", "{saat}"), ("{clipboard}", "{pano}")].reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            .replacingOccurrences(of: "{tarih}", with: now.formatted(.dateTime.day().month(.wide).year().locale(Locale(identifier: L10n.english ? "en" : "tr"))))
            .replacingOccurrences(of: "{saat}", with: { let c = Calendar.current.dateComponents([.hour, .minute], from: now); return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0) }())
            .replacingOccurrences(of: "{pano}", with: clipboard ?? "")
    }
    static func save(_ id: UUID?, name: String, text: String) {
        let s = Settings.shared, n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = n.isEmpty ? String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(30)) : n
        if let i = s.snippets.firstIndex(where: { $0.id == id }) { s.snippets[i].name = title; s.snippets[i].text = text }
        else { s.snippets.insert(Snippet(name: title, text: text), at: 0) }
    }
    static func delete(_ x: Snippet) {
        let s = Settings.shared
        guard let i = s.snippets.firstIndex(of: x) else { return }
        s.snippets.remove(at: i)
        UndoOffer.shared.offer(L("\(x.name) silindi")) { s.snippets.insert(x, at: min(i, s.snippets.count)) }
    }
}

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var date = Date()
    static func add(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { Settings.shared.notes.insert(Note(text: t), at: 0) }
    }
    static func delete(_ n: Note) {
        let s = Settings.shared
        guard let i = s.notes.firstIndex(of: n) else { return }
        s.notes.remove(at: i)
        UndoOffer.shared.offer(L("Not silindi")) { s.notes.insert(n, at: min(i, s.notes.count)) }
    }
}

/// Copies a note into Apple's Reminders. Asks for access the first time it is used.
enum Reminders {
    private static let store = EKEventStore()
    static func add(_ text: String, _ done: @escaping (String?) -> Void) {
        func finish(_ m: String?) { DispatchQueue.main.async { done(m) } }
        store.requestFullAccessToReminders { ok, _ in
            guard ok else { finish(L("Anımsatıcılar izni kapalı")); return }
            guard let list = store.defaultCalendarForNewReminders() else { finish(L("Anımsatıcılar'da liste yok")); return }
            let r = EKReminder(eventStore: store)
            let lines = text.split(separator: "\n", maxSplits: 1).map(String.init)
            r.title = lines.first ?? text
            if lines.count > 1 { r.notes = lines[1] }
            r.calendar = list
            do { try store.save(r, commit: true); finish(nil) } catch { finish(L("Anımsatıcı eklenemedi")) }
        }
    }
}

struct PaneHeader<C: View>: View {
    let title: String
    let model: NotchModel
    @ViewBuilder var trailing: () -> C
    var body: some View {
        HStack(spacing: 8) {
            IconButton(icon: "chevron.left", label: L("Geri")) { model.adding = nil }
            Text(title).font(.headline)
            Spacer()
            trailing()
        }
        .frame(height: 28)
    }
}

/// Multi-line text on a card, with our own placeholder.
struct TextCard: View {
    let hint: String
    @Binding var text: String
    var body: some View {
        TextEditor(text: $text).font(.system(size: 14)).scrollContentBackground(.hidden).scrollIndicators(.never)
            .overlay(alignment: .topLeading) { if text.isEmpty { Text(hint).font(.system(size: 14)).foregroundStyle(Theme.secondary).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) } }
            .padding(.horizontal, 8).padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card)).accessibilityLabel(hint)
    }
}

struct NotePane: View {
    let model: NotchModel
    @ObservedObject private var settings = Settings.shared
    @AppStorage("noteDraft") private var draft = ""
    @AppStorage("noteToReminders") private var toReminders = false
    @State private var problem: String?
    @FocusState private var writing: Bool

    var body: some View {
        VStack(spacing: 10) {
            PaneHeader(title: L("Hızlı Not"), model: model) {
                if let problem { Text(problem).font(.callout).foregroundStyle(Theme.warn) }
                Toggle(L("Anımsatıcılar'a da ekle"), isOn: $toReminders).toggleStyle(.switch).controlSize(.mini).font(.callout)
                Button(L("Kaydet ⌘↩")) { save() }.buttonStyle(PillButton(prominent: true)).keyboardShortcut(.return, modifiers: .command).disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack(spacing: 10) {
                TextCard(hint: L("Aklındakini yaz"), text: $draft).focused($writing)
                if !settings.notes.isEmpty {
                    ScrollView { LazyVStack(spacing: 6) { ForEach(settings.notes) { NoteRow(note: $0, model: model) } }.padding(.bottom, 14) }
                        .modifier(FadingScroll()).frame(width: 270)
                }
            }
        }
        .animation(Motion.tab, value: settings.notes)
        .onAppear { writing = true }
    }
    private func save() {
        let t = draft
        Note.add(t); draft = ""; problem = nil
        if toReminders { Reminders.add(t) { problem = $0; if $0 == nil { finish(L("Not alındı, Anımsatıcılar'a eklendi")) } } } else { finish(L("Not alındı")) }
    }
    private func finish(_ m: String) { model.dismiss(); if !model.open { Activities.shared.show(.message(icon: "checkmark.circle.fill", text: m), for: 1.6) } }
}

private struct NoteRow: View {
    let note: Note
    let model: NotchModel
    @State private var hover = false
    var body: some View {
        Button { Clipboard.shared.deliver(note.text, model) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(note.text).font(.callout).lineLimit(2).multilineTextAlignment(.leading)
                Text(note.date.formatted(.relative(presentation: .named))).font(.callout).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.vertical, 8).padding(.trailing, hover ? 20 : 0)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Theme.cardHover : Theme.card)).contentShape(Rectangle())
        }
        .buttonStyle(.press).onHover { hover = $0 }.help(L("Kopyala"))
        .overlay(alignment: .topTrailing) { if hover { IconButton(icon: "xmark", label: L("Notu sil"), size: 24, glyph: 10) { Note.delete(note) }.padding(4) } }
        .contextMenu {
            Button(L("Kopyala")) { Clipboard.shared.deliver(note.text, model) }
            Button(L("Anımsatıcılar'a Ekle")) { Reminders.add(note.text) { m in Activities.shared.show(.message(icon: m == nil ? "checkmark.circle.fill" : "exclamationmark.triangle", text: m ?? L("Anımsatıcılar'a eklendi")), for: 2) }; model.dismiss() }
            Button(L("Claude'a Sor")) { Claude.shared.new(.chat, prompt: note.text); model.dismiss() }
            Button(L("Hazır Metin Yap")) { Snippet.save(nil, name: "", text: note.text) }
            Divider()
            Button(L("Sil")) { Note.delete(note) }
        }
        .accessibilityAction(named: L("Sil")) { Note.delete(note) }
    }
}

struct SnippetPane: View {
    let id: UUID?
    @ObservedObject var model: NotchModel
    @State private var text = ""
    var body: some View {
        VStack(spacing: 10) {
            PaneHeader(title: id == nil ? L("Yeni Hazır Metin") : L("Hazır Metni Düzenle"), model: model) {
                Button(L("Kaydet")) { Snippet.save(id, name: model.draftName, text: text); model.adding = nil }.buttonStyle(PillButton(prominent: true))
                    .keyboardShortcut(.return, modifiers: .command).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack(spacing: 10) { Field(label: L("Ad, örneğin Adresim"), text: $model.draftName); Text(L("{tarih}, {saat} ve {pano} kullanırken dolar")).font(.callout).foregroundStyle(Theme.secondary).fixedSize() }
            TextCard(hint: L("Metin"), text: $text)
        }
        .onAppear {
            if let s = Settings.shared.snippets.first(where: { $0.id == id }) { model.draftName = s.name; text = s.text } else { text = model.draftText }
        }
        .onChange(of: text) { model.draftText = text }
    }
}

struct SnippetCard: View {
    let snippet: Snippet
    let model: NotchModel
    @State private var hover = false
    var body: some View {
        Button { Clipboard.shared.deliver(snippet.expanded(), model) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(snippet.name).font(.callout.weight(.semibold)).lineLimit(1)
                Text(snippet.text).font(.callout).foregroundStyle(Theme.secondary).lineLimit(3).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(9).frame(height: 76)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(hover ? Theme.cardHover : Theme.card)).contentShape(Rectangle())
        }
        .buttonStyle(.press).onHover { hover = $0 }.animation(Motion.quick, value: hover)
        .overlay(alignment: .topTrailing) { if hover { IconButton(icon: "pencil", label: L("Düzenle"), size: 24, glyph: 11) { model.adding = .snippet(snippet.id) }.background(Circle().fill(.black.opacity(0.75))).padding(4) } }
        .contextMenu { Button(L("Düzenle…")) { model.adding = .snippet(snippet.id) }; Button(L("Sil")) { Snippet.delete(snippet) } }
        .accessibilityHint(L("Kopyalar")).accessibilityAction(named: L("Düzenle")) { model.adding = .snippet(snippet.id) }.accessibilityAction(named: L("Sil")) { Snippet.delete(snippet) }
    }
}
