import Cocoa
import SwiftUI

/// Text people read, in their language when Void has a translation for it (Localizations/<language>.lproj),
/// otherwise as written. Never for text the code compares or sends, or for the problem report.
func L(_ s: String) -> String { NSLocalizedString(s, tableName: nil, bundle: .main, value: s, comment: "") }

// MARK: - Guide page: everything Void does, the tour, and where each thing is set

struct GuideTopic: Identifiable {
    let id: String
    let icon: String
    let title: String
    /// (what you do, what happens). A nil first part is a plain sentence.
    let lines: [(String?, String)]
    var page: DashSection? = nil

    static func all(_ s: DashState) -> [GuideTopic] {
        let hide = s.shortcut(.hide)
        var keys: [(String?, String)] = ShortcutAction.allCases.compactMap { a in s.shortcut(a).map { (String?($0), a.title) } }
        if keys.isEmpty { keys.append((nil, "None set. Pick some in Settings → Shortcuts.")) }
        keys.append(("⌘K", "In the dashboard: find any page, setting or action."))
        return [
            GuideTopic(id: "around", icon: "hand.point.up.left", title: "Getting around", lines: [
                ("Click", "Void reacts. Pokes count toward its levels."),
                ("Drag", "Pick Void up and drop it anywhere: on the floor or the top of a window."),
                ("Double-click", "Void slips through a portal to somewhere else."),
                ("Right-click", "Void's menu: talk, notes, focus, the clipboard and the Pocket."),
                ("Menu bar icon", "Click for a quick look, right-click for the menu."),
                ("Dock icon", "Click it to open the dashboard, right-click it for quick actions. Settings → Show in Dock turns it off."),
            ]),
            GuideTopic(id: "files", icon: "doc.on.doc", title: "Files", lines: [
                ("Drop", "Keeps a copy in the Pocket and puts it on your clipboard: ⌘V pastes it."),
                ("⌥ drop", "Throws the file in the Trash."),
                ("⇧ drop", "Digest: cut out a background, convert, shrink, make a GIF, merge PDFs."),
                ("⌃ drop", "Sends it over Wi-Fi to another Void."),
                ("⌘ drag Void", "Pulls the last kept file back out."),
                ("Pocket page", "Arrow keys pick a file, Space previews it, Return copies it, ⌘⌫ moves it to the Trash."),
            ], page: .pocket),
            GuideTopic(id: "notes", icon: "note.text", title: "Notes and reminders", lines: [
                ("New Note…", "In the menu, or drop some text on Void."),
                (nil, "“in 20 min: stretch” or “at 3pm: call mom” becomes a reminder that pops up with a chime."),
                ("Apple Reminders", "Turn it on in Notes and reminders with a time also go to your Reminders list, so they reach your iPhone."),
            ], page: .notes),
            GuideTopic(id: "talk", icon: "bubble.left.and.text.bubble.right", title: "Talking", lines: [
                ("Talk…", "In the menu. Type, press Return, and Void answers in its bubble."),
                (nil, "Ask it to do things: “remind me at 5 to call mom”, “let's focus for 25 minutes”, “make it snow”."),
                ("On This Mac", "The default brain: free and private. Needs Apple Intelligence turned on."),
                ("Claude", "Sharper answers with your own API key, set under Behaviour → Talking. What you type goes to Anthropic."),
            ], page: .behaviour),
            GuideTopic(id: "translate", icon: "character.bubble", title: "Translate", lines: [
                (s.shortcut(.translate) ?? "Translate…", "Highlight text in any app and press it, or press it first and then highlight: it's shown in English beside the pointer, with Copy and Replace."),
                (nil, "Translated on this Mac when it can: Apple's translation, or Apple Intelligence for text in English letters. Hindi or Malayalam typed in English letters, and anything else, go to Claude if you've added a key."),
                (nil, "Highlight your own English and press it: Void asks which language to put it into (your recent picks are at the top), with Replace to put it in place. To always use one language, choose it under Settings → Translate."),
                (nil, "Needs Accessibility to read what you highlight. Void asks the first time."),
            ], page: .settings),
            GuideTopic(id: "share", icon: "wifi", title: "Sharing over Wi-Fi", lines: [
                ("⌃ drop", "Hold ⌃ and drop files on Void (or choose Send Files…), then pick a Void nearby."),
                (nil, "They click Accept. The first time, both screens show a 4-digit code: if it matches, nobody is in between. After that the two Voids remember each other and skip the code."),
                ("Name", "Others see your Void's name. Click the pencil beside it on Home to change it."),
                ("Waves and notes", "Once two Voids know each other, wave or send a one-line note from Void's menu: theirs pops out and says it."),
                (nil, "Files land in their Pocket and Finder shows them. Both Macs need Void and the same Wi-Fi."),
                (nil, "The first time, macOS asks about the local network: allow it on both Macs."),
            ], page: .behaviour),
            GuideTopic(id: "helpers", icon: "timer", title: "Focus, clipboard and weather", lines: [
                ("Focus", "25 or 50 minutes, with a ring around Void. The Focus page keeps your streak."),
                ("Clipboard", "The last 20 things you copied, kept in memory only. Copy files one after another and one click copies them all."),
                ("Weather", "Now and then, matched to the skin. Call any weather from Behaviour or ⌘K."),
                ("Seasons", "Bats in the last week of October, snow in December, fireworks at New Year. Behaviour → Seasonal Touches."),
            ], page: .focus),
            GuideTopic(id: "levels", icon: "star", title: "Levels and looks", lines: [
                (nil, "Void earns XP from what you do together, and asks for three small wishes a day."),
                (nil, "Every level unlocks a trail, a bubble colour or a title. Void grows a new form at level 10 and at level 20."),
                ("Look", "Six skins with four stages each: wear any of the 24."),
            ], page: .look),
            GuideTopic(id: "manners", icon: "eye.slash", title: "Staying out of the way", lines: [
                (hide ?? "Hide Void", "Hides Void at once, and brings it back. Use it before you share your screen."),
                ("Shy Mode", "Fades out during calls, while the camera is on, and in slideshows."),
                ("Full screen", "Hides while a video or a game fills the screen."),
                ("Chattiness", "Quiet, Normal or Chatty. Void never talks over your typing."),
                ("Peek Over Apps", "Void tucks behind the apps you pick, with only its hood showing."),
            ], page: .behaviour),
            GuideTopic(id: "keys", icon: "keyboard", title: "Shortcuts", lines: keys, page: .settings),
            GuideTopic(id: "privacy", icon: "lock", title: "Privacy", lines: [
                (nil, "Void only uses the internet to talk with Claude, if you choose it (what you type goes to Anthropic), to translate a language your Mac can't do by itself (with Claude), and to ask GitHub for a newer version, if you turn that on or press Check Now."),
                (nil, "Wi-Fi sharing goes straight between the two Macs, encrypted, never through a server."),
                (nil, "Clipboard history stays in memory and is gone when Void quits. Password managers' copies are skipped."),
                (nil, "Your Claude API key is kept in the macOS Keychain."),
                (nil, "With Apple Reminders on, Void adds its own reminders to your Reminders list (and iCloud, if you use it). It never reads yours."),
            ]),
            GuideTopic(id: "trouble", icon: "lifepreserver", title: "If something's off", lines: [
                ("Void is gone", hide.map { "Press \($0), or click the menu bar icon and choose Show Void." } ?? "Click the menu bar icon and choose Show Void."),
                ("No Voids nearby", "System Settings → Privacy & Security → Local Network: turn Void on. Both Macs need the same Wi-Fi."),
                ("A shortcut does nothing", "Another app may use the same keys: pick different ones in Settings."),
                ("Talk wants a key", "Choose On This Mac, or paste a Claude API key under Behaviour → Talking."),
                ("Translate does nothing", "Turn Void on in System Settings → Privacy & Security → Accessibility (after an update, off and on again)."),
                ("Still stuck", "Settings → Help → Report a Problem copies a report about your setup to paste into a GitHub issue."),
            ]),
        ]
    }
}

struct GuidePage: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(.guide, "Everything Void can do, and where to find it.")
            HStack(spacing: 16) {
                Image(nsImage: VoidThumbs.image(s.styleID, s.currentStage, size: CGSize(width: 64, height: 72)))
                    .frame(width: 84, height: 84)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.sky(s.styleID)))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.touring ? "The tour is on" : "New here?").font(.headline)
                    Text("Void shows you the basics in about a minute: clicking, dragging, files, its menu and the dashboard. Skip any step.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(s.touring ? "Restart the Tour" : "Take the Tour") { m.act { $0.dashStartTour() } }
                    .buttonStyle(AccentButtonStyle(styleID: s.styleID))
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)],
                      alignment: .leading, spacing: 14) {
                ForEach(GuideTopic.all(s)) { t in topic(t) }
            }
        }
    }

    private func topic(_ t: GuideTopic) -> some View {
        Card(title: t.title, icon: t.icon) {
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(t.lines.enumerated()), id: \.offset) { _, line in
                    (line.0.map { Text(L($0)).fontWeight(.semibold) + Text("  ") } ?? Text(""))
                        + Text(L(line.1)).foregroundColor(.secondary)
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                if let page = t.page {
                    Button { m.section = page } label: {
                        Label("Open \(page.rawValue)", systemImage: "arrow.right").labelStyle(.titleAndIcon)
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                    .padding(.top, 2)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

// MARK: - Shortcut fields

/// One shortcut: what it does, and a field that records new keys.
struct ShortcutRow: View {
    @ObservedObject var m: DashboardModel
    let action: ShortcutAction
    var title: String? = nil
    var detail: String? = nil
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L(title ?? action.title))
                    Text(L(detail ?? action.detail)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                ShortcutField(m: m, action: action)
            }
            if let note = s.shortcutNotes[action.rawValue] {
                Label(note, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            } else if s.shortcutsFailed.contains(action.rawValue) {
                Label("macOS didn't accept these keys. Try others.", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

struct ShortcutField: View {
    @ObservedObject var m: DashboardModel
    let action: ShortcutAction
    var body: some View {
        let s = m.s
        let recording = s.recordingShortcut == action.rawValue
        let keys = s.shortcuts[action.rawValue]
        HStack(spacing: 6) {
            Button {
                m.act { recording ? $0.stopRecordingShortcut() : $0.dashRecordShortcut(action) }
            } label: {
                Text(recording ? "Press keys…" : keys ?? "Record Shortcut")
                    .font(keys != nil && !recording ? .callout.monospaced() : .callout)
                    .foregroundStyle(keys == nil && !recording ? Color.secondary : Color.primary)
                    .frame(minWidth: 124)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(recording ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(recording ? Color.accentColor : Color.primary.opacity(0.12)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(recording ? "Press the keys you want. Esc stops, Delete clears." : "Click, then press the keys you want")
            .accessibilityLabel("\(action.title) shortcut: \(recording ? "recording" : keys ?? "none")")
            Button { m.act { $0.dashClearShortcut(action) } } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("No shortcut")
            .opacity(keys != nil && !recording ? 1 : 0)
            .disabled(keys == nil || recording)
            .accessibilityLabel("Clear the \(action.title) shortcut")
        }
    }
}

// MARK: - Small pieces

/// The sidebar's light/dark switch: flips to the opposite of what's showing now.
struct AppearanceToggle: View {
    @ObservedObject var m: DashboardModel
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let dark = scheme == .dark
        Button { m.act { $0.dashSetAppearance(dark ? "light" : "dark") } } label: {
            Image(systemName: dark ? "sun.max" : "moon")
        }
        .buttonStyle(.bordered)
        .tint(.gray)
        .help(dark ? "Switch to Light (Settings has Match System)" : "Switch to Dark (Settings has Match System)")
        .accessibilityLabel(dark ? "Switch to light appearance" : "Switch to dark appearance")
    }
}

/// ⌘1 … ⌘9 on a sidebar row, for the pages that have a number.
struct PageKey: ViewModifier {
    let key: KeyEquivalent?
    func body(content: Content) -> some View {
        if let key { content.keyboardShortcut(key, modifiers: .command) } else { content }
    }
}

// MARK: - Problem report

/// The whole report, to read before copying. Nothing is sent: Copy puts it on the clipboard.
struct ReportSheet: View {
    @ObservedObject var m: DashboardModel
    let text: String
    let close: () -> Void
    @State private var copied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Report a Problem").font(.title3.weight(.semibold))
            Text("This is everything in the report: your setup, never your files, notes, clipboard or what you said to Void. Void sends nothing. Copy it, then paste it into a new GitHub issue and add what happened.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(height: 300)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            HStack(spacing: 8) {
                Button("Close") { close() }.keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                if m.s.updatesReady {
                    Button("Open GitHub Issues") { m.act { $0.dashOpenIssues() } }
                }
                Button(copied ? "Copied ✓" : "Copy Report") {
                    m.act { $0.dashCopyReport(text) }
                    copied = true
                }
                .buttonStyle(AccentButtonStyle(styleID: m.s.styleID))
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}


// MARK: - Voids this one knows

/// The Voids remembered after a finished delivery: no code next time, as long as both remember each other.
struct KnownVoidsRow: View {
    let s: DashState
    @ObservedObject var m: DashboardModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Voids You Know")
            Text(s.shareRemembers
                 ? "After a delivery finishes, the two Voids remember each other's key, and the next time neither shows a code. Accepting is still up to you. A Void that only copies a known name gets the code and a warning."
                 : "This Void couldn't save its key, so other Voids can't remember it and the code shows every time.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if s.knownVoids.isEmpty {
                Text("None yet.").font(.caption).foregroundStyle(.tertiary)
            } else {
                ForEach(s.knownVoids) { v in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal").foregroundStyle(Color.accentColor)
                        Text(v.name)
                        Text("last \(DateFormatter.localizedString(from: v.last, dateStyle: .medium, timeStyle: .none))")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Button("Forget") { m.act { $0.dashForgetVoid(v.id) } }
                            .controlSize(.small)
                            .help("The code shows again the next time you share with \(v.name)")
                    }
                }
            }
        }
    }
}


// MARK: - Naming

/// The pencil beside Void's name: rename it right there. The same name is what other computers see.
struct RenameButton: View {
    let name: String
    @ObservedObject var m: DashboardModel
    @State private var open = false
    @State private var draft = ""
    var body: some View {
        Button { draft = name; open = true } label: {
            Image(systemName: "pencil").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white.opacity(0.75))
        }
        .buttonStyle(.plain)
        .help("Rename your Void")
        .accessibilityLabel("Rename your Void")
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Name your Void").font(.headline)
                TextField("Name", text: $draft).frame(width: 240).onSubmit(save)
                Text("Shown here and to other computers when you share. Not your name or your Mac's unless you type it.")
                    .font(.caption).foregroundStyle(.secondary).frame(width: 240, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Cancel") { open = false }.keyboardShortcut(.cancelAction)
                    Button("Save", action: save).keyboardShortcut(.defaultAction)
                }
            }
            .padding(14)
        }
    }

    private func save() {
        m.act { $0.dashRenameForSharing(draft) }
        open = false
    }
}
