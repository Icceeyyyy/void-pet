# Installing Void

Void is a small desktop pet: a hooded figure that lives above your Dock, climbs your windows, keeps your files, talks
back, and carries files to other computers on your Wi-Fi. Pick the download for your computer:

Downloads are on the [Releases page](https://github.com/Icceeyyyy/void-pet/releases/latest). With Homebrew instead:
`brew install --cask Icceeyyyy/void/void-pet`.

| Your computer | Download | Status |
| --- | --- | --- |
| Mac with an **Apple chip** (M1, M2, M3, M4 or later) | `Void-<version>-macOS-AppleSilicon.dmg` | Available |
| Mac with an **Intel processor** | `Void-<version>-macOS-Intel.dmg` | Available |
| **Windows** PC | not yet | Planned |

**Which Mac do I have?** Apple menu  → **About This Mac**. It says **Chip** (an Apple chip) or **Processor** (Intel).

## Mac (Apple chip or Intel)

**Needs:** macOS 12 (Monterey) or newer, and about 5 MB of space.

1. Open the `.dmg` you downloaded.
2. Drag **Void** onto the **Applications** shortcut. If you're updating, quit the old Void first (right-click its
   hooded icon in the menu bar → **Quit Void**) and replace it.
3. Open **Void** from Applications or Spotlight.

**The first time, macOS blocks it.** Void isn't signed with an Apple developer ID, so macOS can't check who made it:

- **macOS 15 or newer:** try to open Void once. macOS says *"Apple could not verify Void is free of malware"*: click
  **Done**, not Move to Trash. Then open **System Settings → Privacy & Security**, scroll down, and click
  **Open Anyway** next to Void. Confirm with your password, then click **Open Anyway** once more.
- **macOS 12 to 14:** in Applications, right-click **Void** → **Open**, then click **Open** in the dialog.

You only do this once. Void shows in the Dock while it runs: click its icon for the dashboard, right-click it for quick
actions (Settings → Show in Dock turns the icon off). There's also a small hooded figure in the menu bar: click it for a
quick look; right-click it (or Void itself) for the menu.

**Updating:** dashboard → Settings → Updates → **Check Now** (or turn on the daily check). It opens the new download in
your browser; quit Void and replace it in Applications as above. **Something wrong?** Settings → Help →
**Report a Problem…** copies a short report about your setup to paste into a GitHub issue.

**A short tour starts by itself** a few seconds after Void first appears: try each thing it asks, or skip it. Later,
the dashboard's **Guide** page explains everything and can start the tour again (right-click Void → **Guide & Tour…**).

**Questions macOS may ask later**, each only once and only for the feature that needs it:

- **Find devices on your local network:** for Wi-Fi sharing. Allow it on both computers to send files between them.
- **Calendar:** only if you turn on Meeting Heads-up.
- **Desktop folder:** only if you turn on Catch Screenshots.
- **Accessibility:** only if you use Translate (⌃⌥T), so Void can read the text you highlight. After Void is
  updated, you may need to switch Void off and on again in Privacy & Security → Accessibility.
- **Keychain:** only if you use Talk with a Claude key, after Void is updated. Choose **Always Allow**.

**Start with your Mac:** System Settings → General → Login Items → **+** under Open at Login → Void.

**Uninstall:** quit Void, drag it from Applications to the Trash, and if you like delete
`~/Library/Application Support/Void` (its Pocket of kept files) and run `defaults delete local.desktoppet.void`.

## What each version can and can't do

Everything not listed here works the same everywhere: walking, climbing and peeking, looks and evolution, levels and
wishes, the Pocket, digesting files, notes and reminders, the focus timer, clipboard history, weather, shy mode and
the dashboard.

| Feature | Apple chip, macOS 26+ | Apple chip, macOS 12–25 | Intel Mac | Windows (planned) |
| --- | --- | --- | --- | --- |
| Talk, "On This Mac" brain (free, offline) | Yes, with Apple Intelligence on | No | No | No |
| Talk with Claude (your own API key) | Yes | Yes | Yes | Planned |
| Asking Void to do things (reminders, focus, weather…) | Yes | With Claude | With Claude | Planned |
| Wi-Fi sharing | Yes | Yes | Yes | Planned, compatible with the Macs |
| Cut out a picture's background (⇧-drop) | Yes | macOS 14+ | macOS 14+ | — |
| Shrink a PDF (⇧-drop) | Full | Lighter before 13.4 | Lighter before 13.4 | — |
| Arrow keys in the dashboard's ⌘K bar | Yes | macOS 14+ | macOS 14+ | — |
| Stay out of full-screen videos and games | Yes | Yes | Yes | — |

An Apple-chip Mac could run the Intel version (through Rosetta), but the Apple-chip one is faster and can use the
on-device brain.

**Tested:** the Apple-chip version on macOS 27. The Intel version has passed all of Void's self-tests and a Wi-Fi
delivery while running through Rosetta, but not yet on a real Intel Mac. Neither has run on macOS 12 to 26 yet.
Reports welcome.

## Windows

Not built yet. The plan is a separate Windows app that:

- walks on the taskbar, peeks over windows, and keeps files in its Pocket;
- talks with Claude (Windows has no equivalent of Apple's on-device brain for most PCs);
- speaks the same Wi-Fi sharing protocol (`PROTOCOL.md`), so Macs and PCs can send each other files.

Some Mac-only features may not come to Windows, such as the menu bar icon (Windows uses the system tray) and staying
out of full-screen apps until it's been rebuilt for Windows' own full-screen behaviour.

## Building it yourself (Mac)

Install Xcode's Command Line Tools (`xcode-select --install`), then in the project folder:

```bash
./build.sh      # Void.app for both chips, for running and testing
./package.sh    # dist/: one .dmg per chip, plus SHA256SUMS.txt
```
