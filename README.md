# Void

A small desktop pet for macOS: a faceless hooded figure that lives on your desktop, climbs your windows, keeps your files, and grows through four evolution stages in six skins.

![Void idling, walking, floating, sitting, sleeping, being dragged and poked, on a light and a dark desktop](docs/preview.png)

## Install

Download it from the [Releases page](https://github.com/Icceeyyyy/void-pet/releases/latest): there's one for each kind of Mac, `Void-<version>-macOS-AppleSilicon.dmg` (M1 and later) and `Void-<version>-macOS-Intel.dmg`. Or, with [Homebrew](https://brew.sh): `brew install --cask Icceeyyyy/void/void-pet` (Homebrew asks you to trust the tap first). A Windows version is planned. **[INSTALL.md](INSTALL.md)** says which to pick, how to get past macOS's first-launch block (Void isn't signed with an Apple developer ID), and what each version can't do: in short, Talk's free on-device brain needs an Apple chip on macOS 26 or newer, and a few small things need macOS 13.4 or 14. Both need macOS 12 or newer.

Open the `.dmg` and drag **Void** into **Applications**, then launch it. Void shows in the Dock while it runs (with the dot under its icon): click the icon for the dashboard, right-click it for Talk, New Note, Summon and Hide. There's also a small hooded figure in the menu bar. Prefer the menu bar only? Turn off **Show in Dock** in Settings.

## First run: the tour and the Guide

A few seconds after a new Void first appears, it offers a **tour**: a small panel beside Void asks you to try one thing at a time (click it, drag it, drop a file on it, right-click it, open the dashboard) and moves on when you do. Every step has **Skip**, and so does the whole tour. The panel never takes the keyboard and steps aside while Void hides. A Void that was installed before the tour existed doesn't start it by itself.

The dashboard's **Guide** page (or **Guide & Tour…** in Void's menu) explains everything else in short cards: getting around, files, notes, talking, Wi-Fi sharing, focus and the clipboard, levels, staying out of the way, shortcuts, privacy, and what to do if something's off. Each card links to the page where that thing is set, and **Take the Tour** starts the tour again.

## Dashboard

**Click the hooded figure in the menu bar** for a quick look: Void's form, level and status, a focus countdown while one runs, six quick actions (Summon, Sleep or Wake, Hide or Show, Focus 25 or Stop, the skin's weather or Stop, New note), today's wishes with **Do It**, **Copy All** when files are waiting, your last three copies (click one to copy it again), and **Open Dashboard** (⌘,) and **All Options…**. Click away or press Esc to close it. **Right-click** (or Control-click) the figure, or Void itself, for Void's menu: Talk, New Note, Summon, Sleep, Focus, Peek Over the app you're in, Clipboard, Pocket, Send Files…, Open Dashboard, Hide (hold ⌥ for Hide for an Hour) and Quit.

Everything in one window: click **Open Dashboard** in that quick look, pick **Open Dashboard…** in Void's menu, or open Void.app again from Applications or Spotlight.

![The dashboard's Home, Look, Behaviour and Pocket pages](docs/dashboard.png)

The sidebar groups the pages: Home, then **Void** (Look, Behaviour, Peek Over Apps), then **Helpers** (Focus, Notes, Pocket, Clipboard), with Guide and Settings at the bottom. The sun or moon button beside **Hide Void** switches the dashboard between light and dark. Each switch lives in one place, on the page it belongs to.

| Page | What's there |
| --- | --- |
| Home | Your Void's name with a pencil to rename it, a live Void that turns its hood toward your cursor (click it to poke it), its level and XP to the next, a **Today** strip (XP earned with the last seven days as little bars once there are three days to show, wishes granted, focus minutes, days in a row), today's three wishes (with **Do It** buttons where Void can start one), quick actions (Summon, Sleep, Hide, New note, Focus 25, weather) and an **All time** card that leaves out anything still at zero |
| Look | Your Void with a **Grow with Void** switch (Auto), all 24 forms in one grid (skins across, stages down; click one to wear it), the trail, bubble colour and title you've unlocked, the level road, and size. Picking the form Auto would show anyway keeps Auto on |
| Behaviour | Follow Cursor, Climb Windows; **Wi-Fi Sharing** (on/off, your Void's name, who's nearby, Send Files…, Voids You Know with Forget, Waves and Notes with Wave at and Send a Note to); **Talking** (the brain, your Claude API key, Share Time & Activity, a Talk to Void button); **Staying out of your way** (Chattiness, Stay Out of Full Screen, the Hide Shortcut and its keys, Shy Mode); Mac Health Moods, Meeting Heads-up, and Weather (now and then, Seasonal Touches, plus buttons to call any weather) |
| Peek Over Apps | Every open app with a switch |
| Focus | Start 25 or 50 minutes, a countdown ring, today, streak and all-time totals |
| Notes | Type notes and reminders ("in 20 min: stretch"), have Void say one, copy or delete. When empty, example notes you can click. **Also Add to Apple Reminders** |
| Pocket | Your kept files as thumbnails with size and when you kept them: click to copy, or use the keyboard (arrow keys pick, **Space** shows it in Quick Look where the arrows keep moving, Return copies, ⌘⌫ asks to move it to the Trash, Esc lets go); right-click for Quick Look, digest, show in Finder or move to the Trash. **Search** (⌘F), **sort** (newest, oldest, name, largest) and **filter by kind** (pictures, documents, videos, audio, archives, folders). A **Tidy up** card: duplicate copies, things kept more than 7, 30, 90 or 180 days ago, an optional daily tidy, and Empty Pocket. Drop files in to keep them. Also the **Catch Screenshots** switch |
| Clipboard | The history switch, then history with thumbnails; click to copy again. Files you copied one after another wait in a card with **Copy All** |
| Settings | **Appearance** (Match System, Light or Dark; **Show in Dock**), **Translate** (its shortcut, Accessibility, languages on this Mac), **Updates** (Check for Updates Automatically, Check Now), Sounds, Voice, the Pocket folder, **Shortcuts** (record your own keys), the dashboard's own keys, **Help** (Report a Problem…, Open the Guide), Quit |
| Guide | The tour, and short cards on everything Void does, each linking to its page |

**Keyboard:** ⌘K opens a command bar: type a few letters to jump to a page, flip a setting, call weather, change skin, stage, trail, bubble or title, start focus, or add a note ("note buy milk"). It never deletes, empties or quits anything. ⌘1 to ⌘9 go to the first nine pages in sidebar order (the Guide has no number), ⌘W closes. The dashboard reopens on the page you used last. When something you did in the dashboard makes Void say something, or Void levels up or grants a wish, it also shows briefly at the bottom of the window.

Void's menu keeps only the quick things; everything else is here. Changes made either way show up within a second. With the dashboard closed it costs nothing; open on Home, the live Void uses a few percent of one core.

## Looks and evolution

Six skins: **Ink Wraith, Frost (default), Abyss, Ember, Paper Ghost, Lantern Keeper**. Each has four stages, so 24 forms:

![The six skins walking, sitting, floating and in their portals](docs/skins.gif)

| Skin | 1 Hatchling | 2 Adult | 3 Elder | 4 Ascended |
| --- | --- | --- | --- | --- |
| Ink Wraith | Inkling | Ink Wraith | Ink Reaper (ink scythe, drips) | Sumi Sovereign (ink-brush circle) |
| Frost | Snowling | Frost | Rime Warden (icicle crown) | Glacier Sovereign (orbiting ice, aurora) |
| Abyss | Mote | Abyss | Void Walker (two dark moons) | Event Horizon (black hole halo) |
| Ember | Cinder | Ember | Flame Wraith (flames) | Phoenix Shade (wings of fire) |
| Paper Ghost | Scrap | Paper Ghost | Origami Spirit (paper cranes) | Scroll Sage (cranes and talismans) |
| Lantern Keeper | Wick | Lantern Keeper | Lamplighter (big lantern, moths) | Beacon (floating orb of light) |

![All 24 forms: four stages of each of the six skins](docs/evolutions.png)

Pick any skin and any stage on the dashboard's **Look** page (or with ⌘K). **Auto** (the **Grow with Void** switch, the default) follows what Void has earned and evolves it with a little ceremony.

### Levels, rewards and wishes

Void has **30 levels**. Each one costs a little more XP than the last (28 XP for level 2, about 100 by level 10), so early on it's roughly a level a day. **Elder** comes at level 10 (540 XP) and **Ascended** at level 20 (1,900 XP).

Every level unlocks something: a **trail** that drifts off Void as it moves (Stardust, Snowfall, Fireflies, Petals, Sparks, Music, Pixels, Hearts, Moons, Gold Dust), a **bubble colour** for what it says (Mist, Blush, Mint, Butter, Lilac, Midnight, Ember, Sky, Gold), or a **title** (Desk Ghost, File Keeper … Void Eternal). Void wears each new one straight away until you pick your own on the dashboard's **Look** page; after that it keeps yours. You can still pick any stage at any time. A stage Void has actually earned shows in its **true form**, with sparkles drifting round the hood.

When Void earns XP, a small **+N** floats up from its hood. A new level brings a ring of stars and a chime. Level-ups, granted wishes and the like wait their turn, so they don't talk over each other or interrupt a focus session.

**Today's wishes:** each day Void asks for three small things, such as "pet me 5 times", "give me a file to keep", "do a focus session with me", "write me a note", "ask me for some weather", "copy two files one after another, then click me" or "visit me in the dashboard". Each one granted is +10 XP, all three +15 more. They're on Home and in the quick look; click one Void can start (focus, note, weather, dashboard) and it does. New wishes come each day. A reminder counts as soon as you set it; digesting counts even when a PDF turns out to be as small as it gets already ("I digest pictures, videos and PDFs").

XP: 25 a day together, +5 for each day in a row (up to +25 more) · 10 per wish, +15 for all three · 1 per focus minute, +10 per finished session · 3 per kept or devoured file (up to 5 files a drop) · 5 per digest or Copy All · 3 per note or reminder · 2 for weather you ask for · 1 per caught screenshot · 1 per poke. Things that are easy to repeat have a daily limit: 10 pokes, 5 notes, 5 reminders, 10 screenshots, 3 Copy Alls, 3 weathers. Wishes still count past these. The dashboard's Home page shows the numbers.

## Living on your desktop

- Wanders, sits, floats, naps, and watches your cursor
- **Climbs windows**: jumps onto top edges, climbs up and down their sides, hangs upside down from top edges, and rides along when you move the window
- **Peeks** from screen edges or over the top of a window
- **Peek Over Apps**: tick apps on the dashboard's **Peek Over Apps** page (or choose **Peek Over <the app you're in>** in the menu), and while you use one Void tucks itself behind its window with only its hood showing, watching your cursor. On a maximised window it peeks over the menu bar; in full screen it peeks up from the bottom (but not over a full-screen video or game: there it stays out of sight). Click it to poke it (over the menu bar it ducks for a moment so you can reach the menus), double-click to make it slip along the edge, right-click for its menu. Drag it out or Summon it and it stays away for 90 seconds
- **Portals** with a whoosh, sometimes to another display
- **Shadow clones** that wander off and merge back
- **Seasonal touches** (Behaviour → Seasonal Touches, on by default): bats cross the top of the screen in the last week of October, snow comes more often through December, and fireworks go up for New Year (and just after midnight on January 1st), with a word from Void on those days ("boo.", "happy new year ✦"). Only the date on your Mac decides: nothing about where you are.
- **Desktop weather** now and then, matched to the skin: snow, rain, embers, petals, shooting stars, fireflies (call any of them on the Behaviour page, in the quick look or with ⌘K)

## Files

| Gesture | What happens |
| --- | --- |
| Drop a file | Keeps a copy in the Pocket and puts it on your clipboard (⌘V) |
| ⌥ Option-drop | Devours it: the file goes to the Trash |
| ⌃ Control-drop | Sends it over Wi-Fi to another computer running Void (see Wi-Fi sharing) |
| ⇧ Shift-drop | Digest menu: cut out an image's background, convert to PNG/JPG, shrink; video to GIF or smaller MP4; merge or compress PDFs. Results are new files in the Pocket, on your clipboard |
| Drop selected text | Becomes a note |
| ⌘-drag Void | Pulls the last kept file out |

Pocket folder: `~/Library/Application Support/Void/Pocket`.

**Tidying the Pocket** (dashboard → Pocket, or Pocket → Search, Sort & Tidy Up… in the menu): Void spots duplicate copies (files with exactly the same contents; the one kept first stays) and things kept longer ago than an age you pick, and moves them to the Trash when you confirm. Turn on **Tidy up every day** and, once a day, anything older than that age goes to the Trash by itself, and Void tells you how many. It's off until you turn it on, and nothing is ever deleted outright: it all goes to the Trash, so you can put it back.

## Wi-Fi sharing

Hand a file, a folder or a whole movie to someone on the same Wi-Fi: hold **⌃** while you drop it on Void (press ⌃ once you're already dragging; held before you click, Finder opens its menu instead), or choose **Send Files…** in Void's menu or on the dashboard's Behaviour page. Void lists the computers nearby that are running Void; pick one.

- **Void makes the trip.** Yours says "off to Void 3F9A…" and slips into a portal; it stays gone while the files travel and climbs back out with the news ("delivered ✓", "said no", "the delivery broke"). If a reminder comes due meanwhile, it comes home early to tell you. On their screen a visitor in *your* Void's skin and form climbs out of a portal beside their Void: "from Void 3F9A ✦". It shows the percentage as the files arrive, says "for you ✦", and leaves through its portal (or says "…oh." if they decline). Click it and it says hi.
- Above the visitor a panel asks: "A delivery from Void 3F9A · Holiday Film.mp4 · 2.4 GB", with Accept and Decline. Nothing arrives unless they accept. It never takes the keyboard, so a stray Return can't accept.
- The first time two Voids share, both show the same 4-digit code; if they match, nobody is in between. When that delivery finishes, the two remember each other by a key each keeps for itself, and from then on neither shows a code (accepting is still up to the person receiving). A Void that only copies a known Void's name gets the code back with a warning, "not the one you know". **Voids You Know** on the Behaviour page lists them, with **Forget**. An older Void without a key (version 1.0 from before this) still works and always shows the code.
- The menu bar shows the progress (↑ 42%, ↓ 42%), and Void's menu gets **Cancel Delivery** while it runs. Big files stream straight from where they are: no extra copy, and the Mac stays awake until it's done.
- Deliveries land in the receiver's **Pocket**, and a Finder window opens with them selected (later: right-click Void → **Pocket → Show Pocket in Finder**). They never overwrite anything (a second "Film.mp4" becomes "Film 2.mp4"), and are marked as downloaded so macOS still checks anything you open from them. If there isn't room, the sender is told; if a delivery breaks, half-written files are removed.
- Everything is encrypted between the two Voids (P-256 key exchange, AES-256-GCM) and never goes over the internet: no account, no server.
- Others see your Void's name, which is "Void" plus four letters and numbers until you rename it: click the pencil beside the name on Home (or Behaviour → Wi-Fi Sharing → Rename). The same name heads the dashboard, the quick look and Void's menu. Never your name or your Mac's unless you type it.
- While Void is hidden or shy (a call, a slideshow, a full-screen video), deliveries are turned away as busy.
- The first time, macOS asks to let Void find devices on your local network: allow it on both computers. Turn sharing off under Behaviour → Wi-Fi Sharing.
- **Waves and notes**: once two Voids know each other (after a file delivery), choose **Wave at** or **Send a Note to** in Void's menu (or on the Behaviour page, or ⌘K) and pick a Void nearby. Their Void climbs out of a portal and says "hi ✦" or your note (one line, up to 80 characters), then goes home; notes are kept on their Notes page. There's no Accept step, so only Voids that know each other can do it: anyone else is turned away unseen, and a wave never makes two Voids remember each other. A Void that waved can't again for 10 seconds; hidden, shy or mid-delivery Voids say busy; **Waves and Notes** on the Behaviour page turns them off.
- `PROTOCOL.md` describes the exact bytes, so a Windows Void can speak it too.

## Translate

Highlight text in any app and press **⌃⌥T**: a small panel beside the pointer shows it in English, with **Copy** and **Replace** (Replace puts the English in place of what you highlighted, where you can type, and puts your clipboard back). It works the other way round too: press **⌃⌥T** first (or right-click Void → **Translate…**, or ⌘K), then highlight text with the mouse, and it's translated when you let go. Press the shortcut again or Esc to stop waiting; click anywhere else or Esc to put the answer away. While it waits, a plain click doesn't count as highlighting; a drag or a double click does.

- **Your English into another language:** highlight something you wrote in English and press the shortcut: Void asks which language to put it into, with the last three you picked at the top under **Recent**. **Replace** pastes the translation in place of what you wrote; **Copy** copies it. To skip the question, choose one language under Settings → Translate → **Your English Into** (or **Leave It as English**). A language Apple's translation has downloaded is written on the Mac; Hindi in English letters uses Claude with your key, or Apple Intelligence without one; Malayalam and the other Indian languages need your Claude key.
- **Where it's translated:** text in its own script (हिन्दी, 日本語, Русский) in a language Apple's translation has downloaded on your Mac (System Settings → General → Language & Region → Translation Languages; macOS 26 or newer) is translated on the Mac. Other text in English letters (Spanish, French…) goes to Apple Intelligence's model on the Mac when it's on, because the letters alone don't show which language it is. Hindi typed in English letters goes to Claude if you've added a key; otherwise Apple Intelligence gets the gist. Malayalam typed in English letters needs Claude. On the Mac, nothing is sent anywhere; Claude means Claude Haiku with your own API key (Behaviour → Talking), and then the text goes to Anthropic. When none of these can do it, the panel says what would.
- **Accessibility:** to read what you highlight in another app, Void needs Accessibility permission. It asks the first time you press the shortcut, and only reads text when you press the shortcut or while it's waiting for you to highlight. Void isn't signed with an Apple developer ID, so after an update you may need to switch Void off and on again in System Settings → Privacy & Security → Accessibility.
- **Apps that don't report what's highlighted** (some browsers and Electron apps, and chat apps that report the box you type in instead): Void copies the selection with ⌘C, reads it, and puts your clipboard back as it was; clipboard history doesn't record it. If nothing was highlighted when you pressed the shortcut, the app may beep before Void waits for a highlight.
- Settings → **Translate** shows the shortcut (change it like the others), whether Accessibility is on, and which languages your Mac can do by itself. Text you translate isn't kept or logged.

## Talking to Void

Right-click Void or its menu bar icon and choose **Talk…**, or use **Talk to Void** on the dashboard's Behaviour page or in ⌘K. A small box opens beside Void: type and press Return. Void thinks for a moment ("…"), then answers in its bubble a word at a time, in a few cryptic, kind words, and may hop, sit, dance or float to match its mood. Say goodbye and it slips off through a portal once you've read the words. It stays put while the box is open and remembers the conversation until you've been quiet for 10 minutes (on this Mac, about the last 15 exchanges; a longer chat quietly starts over). Escape or a click elsewhere closes the box.

- **Ask it to do things**: "remind me at 5 to call mom", "remind me in 20 minutes to stretch", "write down: buy milk", "let's focus for 25 minutes", "stop the focus timer", "make it snow", "hide for 10 minutes", "take a nap", "what did I keep today?", "open your dashboard". In English, the time comes from your own words, so "tomorrow at 9am" means exactly that, and Void confirms it ("I'll remind you · 9:00 AM"); with no time it asks when. It also only acts when your words ask: "it's snowing outside" or "I need to focus more" stay chat. In other languages the brain decides both, so check the confirmation. It can't send messages, open other apps or delete anything. Works with either brain; answers take a couple of seconds on this Mac.
- **Brain** (Behaviour → Talking): **On This Mac**, the default, uses Apple's on-device model: free, works offline, answers in a couple of seconds, and nothing you type leaves your Mac. It needs Apple Intelligence turned on. **Claude Opus 5.5** or **Claude Haiku 5.5** use your own Claude API key for sharper answers: what you type goes to Anthropic, and each message is billed to your key (list prices are $4 / $20 per million input / output tokens on Opus 5.5 and $0.10 / $0.50 on Haiku 5.5, so by an estimate, not a measurement, roughly a cent or less a message on Opus and a small fraction of that on Haiku). Claude answers in whatever language you write in; the on-device model mostly answers in English (French and German usually work). On Opus, if Claude's safety checks decline a message, the API retries it on another Claude model within the same request.
- **Claude API key**: paste it on the Behaviour page. It goes straight into your macOS Keychain and is never shown again. After Void is updated, macOS may ask once whether Void can read it: choose Always Allow.
- **Share Time & Activity** (on by default): along with your words, the brain is told the time, the kind of app you're in (coding, a video, music…) and the battery, so "what time is it?" works. Never app names, window titles, files, notes or your clipboard. Turned off, only your words go.
- Nothing you type is saved or logged. While Void is hidden by a call or a full-screen video, Talk waits.

## Staying out of your way

Desktop pets get uninstalled for getting in the way, so Void minds its manners:

- **It never talks over your typing.** What Void says on its own (reacting to the app you switch to, "rest?", "hot…", the weather's line) waits until the keyboard has been still for a couple of seconds. A remark that waited too long no longer fits and is dropped (after a few seconds for a reaction like "!", 20 for words); level-ups and granted wishes wait too, but are never dropped. Replies to what you do, reminders, meeting heads-ups and focus are never held.
- **Chattiness** (Behaviour): **Quiet** makes no remarks at all: Void still replies to you and still tells you about levels, wishes, a nearly full disk or a low battery; **Normal**, the default, allows a remark in words at most every three minutes (one-symbol reactions like "!" don't count); **Chatty** comments on everything, as before.
- **Stay Out of Full Screen** (on by default): while a video or a game fills a screen in the app you're using, Void hides and goes quiet, and comes back a moment after you leave it. If the video stops while it's still full screen in front of you (a pause, the gap between two videos), Void waits 20 seconds before coming back, so it doesn't pop up over it. A game is any app whose Info.plist calls it one; a video is a video app (IINA, VLC, QuickTime, TV…) or an app keeping the display awake, which is what browsers do while a video plays. A browser in full screen counts whether its toolbar shows or not. Other full-screen apps still get a peek, and a maximised window doesn't count. A full-screen video on another display while you work in a different app isn't noticed.
- **⌃⌥V** (the Hide shortcut, until you change it) hides or shows Void at once from any app, without Accessibility permission. Press it before you share your screen: screen sharing can't be detected, and macOS no longer lets an app keep its windows out of a screen share. macOS doesn't say if another app also uses the same keys; if one does, record different ones (Behaviour → Hide Shortcut, or Settings → Shortcuts).
- **Shortcuts you choose** (Settings → Shortcuts): Hide or Show, Summon, Talk, New Note, Open the Dashboard, Start or Stop Focus, and Translate Highlighted Text. Hide starts as ⌃⌥V, Translate as ⌃⌥T, and the rest start empty. Click a field and press the keys: two of ⌃ ⌥ ⌘ with a key, or an F key on its own. A combination with only one of them would stop that key working in your other apps, so Void refuses it and says why; it also refuses keys macOS keeps for itself (Lock Screen, Force Quit, Emoji & Symbols…) and keys another Void shortcut already has. Esc stops recording, Delete clears, **Restore Defaults** puts ⌃⌥V back. The shortcuts show beside their items in Void's menu and in ⌘K. While Void is away on a delivery, Summon and Talk wait.
- **Hide for an Hour** (hold ⌥ in the menu, or right-click Hide in the quick look or on Home, or the arrow on the dashboard's Hide button): Void comes back by itself. The focus timer keeps counting in the menu bar while Void is hidden. Reminders wait until Void is back; a meeting heads-up that comes while Void is hidden or shy is given when it returns ("meeting in 2 · …", or "meeting started" up to ten minutes late).

## Useful bits

- **Clipboard history**: the last 20 things you copied (menu → Clipboard). Memory only; password-manager items are never recorded.
- **Paste many files at once**: copy files one after another (each within a minute of the last; text in between is fine) and Void says "2 files · click me to copy both". Click Void, or pick **Copy All N Files at Once** in the Clipboard menu or the dashboard, and one ⌘V pastes them all. Until you do, the clipboard holds only your last copy, so copy → paste → copy works as usual. A gap of more than a minute starts a new bunch. Clicking Void works only while your last file copy is still on the clipboard; the menu item and dashboard button always work. Needs clipboard history on.
- **Notes and reminders**: New Note… or drop text. "in 20 min: stretch" and "at 3pm: call mom" become reminders that pop up with a chime.
- **Apple Reminders** (opt-in, Notes page → Also Add to Apple Reminders; asks for Reminders access once): reminders you give Void also go into your Reminders list, with an alert at the same time, so they reach your iPhone (your Mac shows that alert too). Deleting the note in Void removes its reminder, unless you've ticked it off. One way only: Void adds and removes its own and never reads yours.
- **Focus**: 25 or 50 minutes with a progress ring; the Focus menu shows today's sessions and your streak, and the Focus page adds all-time totals.
- **Shy mode**: Void fades out and goes quiet while a camera is on, during Zoom/FaceTime/Teams/Webex/Skype calls, and during Keynote or PowerPoint slideshows. Screen sharing can't be detected: use the Hide shortcut.
- **Meeting heads-up** (opt-in, asks for Calendar access): a bubble five minutes before events.
- **Mac health**: steams when the CPU runs hot, glitches with static when you're offline, says "full…" when the disk is nearly full.
- **Catch screenshots** (opt-in, asks for Desktop access): new screenshots move into the Pocket and onto your clipboard.
- **Voice** (opt-in): whispers what Void says, using macOS's Whisper voice.
- **Light or dark** (Settings → Appearance, or the sun/moon button in the dashboard's sidebar): Match System, Light or Dark, for the dashboard, the quick look, menus and Void's panels. Void itself looks the same either way.
- Reacts to the app you switch to, long work sessions, being away, and your battery.

## Updates and problem reports

- **Check for Updates** (Settings → Updates): press **Check Now**, or turn on **Check for Updates Automatically** and Void asks GitHub once a day whether a newer version is out. When one is, Void says so once, the menu gets **Void 1.1 Is Out…**, the Settings page shows **new**, and the Updates card offers **Download** (the right `.dmg` for your Mac) and **Release Notes**, which open in your browser. Void doesn't install anything itself: quit it and replace it as when you first installed. The check asks only for the newest release: no cookies, no account, and nothing about you or your Mac beyond what any web request carries. It's off until you turn it on, and only github.com links are ever opened.
- **Report a Problem…** (Settings → Help, or ⌘K): shows a short report about your setup (Void's version and download, macOS, the Mac model and memory, displays, your settings and shortcuts, which Talk brain and whether a key is saved, whether sharing can see other Voids, how much is in the Pocket, and recent problems such as "a delivery it sent broke: the connection closed"), then copies it so you can paste it into a GitHub issue. It never includes file names, folder paths, other Voids' names, notes, the clipboard, what you said to Void or your key, and Void sends nothing itself. **Open GitHub Issues** opens the page for a new issue.

## Permissions

None are needed for the basics. Four opt-in features ask once: Meeting Heads-up (Calendar), Catch Screenshots (Desktop folder), Apple Reminders (Reminders; what Void adds there syncs through iCloud if you use it) and Translate (Accessibility, to read highlighted text). Void uses the internet only if you choose a Claude brain for Talk, translate a language your Mac can't do by itself (with Claude), or ask GitHub for a newer version (when you press Check Now or turn on Check for Updates). Wi-Fi sharing uses your local network only, and macOS asks once before Void may use it. Everything else, background removal and the on-device brain included, runs on your Mac.

## Build from source

```bash
./build.sh
```

It builds one universal app (Apple silicon and Intel, for macOS 12 and newer) with the Xcode command-line tools. `./package.sh` makes the release downloads in `dist/`: one `.dmg` per chip (each with only its own code, and INSTALL.md inside as "Read Me") plus `SHA256SUMS.txt`. The Intel half runs on an Intel Mac, or on Apple silicon only if Rosetta is installed.

**Keeping permissions across builds:** macOS gives permissions (Accessibility for Translate, Calendar, Reminders…) to one exact build of an ad-hoc-signed app, so every rebuild has to be allowed again. Run `tools/local-signing.sh` once to make a self-signed "Void Local Signing" certificate in a keychain of its own on your Mac; `build.sh` then signs with it, and macOS sees each new build as the same Void. `package.sh` still signs the downloads ad-hoc, so they never carry it.

**Releases:** `VoidReleases` in `Info.plist` names the GitHub repository (`Icceeyyyy/void-pet`) that the update check and Report a Problem use; a fork that publishes its own builds should change it. Tag each release `v<version>`, the same as `CFBundleShortVersionString`. Name the release assets as `package.sh` does (`…-macOS-AppleSilicon.dmg`, `…-macOS-Intel.dmg`) so the right download is offered.

Useful flags on `Void.app/Contents/MacOS/Void`: `--preview` (the picture at the top of this page; `--skin ink` for another skin), `--designs`, `--evolutions`, `--evolutions-gif`, `--bench`, `--test-portal` (checks all 24 forms vanish completely and fit above the screen edge), `--test-windows`, `--test-sensors`, `--test-notes`, `--test-clipboard`, `--test-gather`, `--test-levels`, `--test-pocket`, `--test-manners` (full-screen video detection and when Void speaks up), `--test-share` (Wi-Fi sharing end to end over 127.0.0.1: files and folders byte for byte, 1 GB with flat memory, decline, no room, busy, cancels, tampered and oversized frames, the protocol's test vector, waves and notes (only between Voids that know each other, cleaned text, off, busy, the wait between visits), and remembering: first contact with a code, the second without, a copied name or a copied key refused or warned about, older Voids without keys, and Forget), `--test-talk` (talking: the context line, the Claude request and its answers, the word-by-word reveal, and a live question to the on-device model), `--test-voice`, `--test-translate` (which language a text is in, the Claude request and its answers, telling a highlight from a click, the ⌃⌥T default), `--test-reminders` (Apple Reminders through a stand-in store: on and off, notes with and without a time, delete, Delete All, no access, older notes), `--test-seasons` (which days are which season, in a fixed time zone, across New Year), `--test-updates` (version comparison, which links may be opened, reading GitHub's answer, every kind of reply through a stand-in for GitHub, the request itself, and the problem report), `--test-shortcuts` (shortcut keys and their rules, saving, each press reaching its own action, page numbers, and the tour's steps), `--test-digest ACTION --file F --pocket DIR`, `--test-keep F --pocket DIR`. Set `VOID_DEBUG` to trigger behaviours (e.g. `awake,climbup,hang,weather`); the XP ones (`xp`, `levelup`, `wishes`) only run in a copy with its own bundle identifier, never the installed Void. `hotkey` sends the Hide shortcut's event through the real handler, `shortcuts` records and presses a shortcut through the real path (test copies only), `tour` starts the tour (`VOID_TOUR=1` starts it at launch, `VOID_TOUR=0` never), `appearance:dark` / `appearance:light` / `appearance:system` switches the appearance, `updatecheck` checks for updates now (`VOID_RELEASES=owner/name` points a test copy at any repository), `report` prints the problem report, `reportsheet` opens it on the Settings page, `pocketstate` prints the Pocket page's selection and Quick Look (the `key:` action takes `left`, `right`, `up`, `down`, `space`, `return`, `escape` and `cmd+delete`), `renameto:<name>` renames a test copy, `waveto:<name>` and `noteto:<name>:<text>` wave or send a note to a Void nearby, `sky:bats` / `sky:fireworks` shows a seasonal sky, `translatequiet:<text>` translates without the panel and prints the result, `translaterender` draws the translate panel off screen, `translatestate` prints Accessibility and the languages this Mac can translate, `typing` pretends you're typing for 6 seconds, `remark` makes Void want to say something, `hidehour` hides it for 6 seconds, `talk:<words>` asks the chosen brain and shows the answer, `talkbox` opens the talk box for a moment, `sharestate` prints who's nearby, `sendto:<path>` sends a file to the first Void found (test copies only).

## Translating Void

Void's text can be translated without touching the code:

1. `python3 tools/strings.py` writes every string people read to `Localizations/en.lproj/Localizable.strings`.
2. Copy that folder to `Localizations/<language code>.lproj` (for example `fr.lproj`) and change the right-hand side of each line.
3. `python3 tools/strings.py --check fr` lists the lines still missing. `./build.sh` copies every `.lproj` folder into the app, and macOS picks the language from your settings.

Covered so far: most labels in the dashboard and quick look (page names, cards, settings, buttons, the Guide), menus, the delivery panel and the tour. Still English only: what Void says in its bubble, game text (wishes, level titles, form names), text built from parts ("0 of 3"), the Home page's tiles and status chips, the Talk brain picker, and the hints inside text fields. The strings file also picks up some ⌘K search words that are never shown; translating them does no harm. Words the code compares or sends (Wi-Fi sharing messages, decline reasons) and the problem report stay English on purpose. `tools/strings.py --pseudo <folder>` writes a test translation that wraps every string in ⟦ ⟧, to see what's covered.

## Homebrew

Void can't go in Homebrew's main catalogue: since 2025 Homebrew only accepts apps signed and notarized with an Apple developer ID, and a cask named `void` is already taken (a code editor that also installs `Void.app`). It can live in your own tap instead (Homebrew's release notes don't say whether its Gatekeeper rule also covers third-party taps, so check the current rules before you publish):

1. Publish a GitHub release tagged `v<version>` with the two `.dmg` files from `./package.sh`.
2. `tools/make-cask.sh Icceeyyyy/void-pet` fills `homebrew/void-pet.rb.template` with the version and checksums and writes `dist/void-pet.rb`.
3. Put it in `Casks/` of the tap, [Icceeyyyy/homebrew-void](https://github.com/Icceeyyyy/homebrew-void). People then run `brew install --cask Icceeyyyy/void/void-pet`; Homebrew asks them to trust a third-party tap first (see [Tap Trust](https://docs.brew.sh/Tap-Trust)).

The cask doesn't remove macOS's download check, so the first launch still needs **Open Anyway** (its install message says so). It declares a conflict with the `void` cask, since both install `Void.app`.

## Licence

MIT: see [LICENSE](LICENSE).
