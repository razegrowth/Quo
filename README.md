<p align="center">
  <img src=".github/readme/icon.png" width="112" height="112" alt="Quo's icon">
</p>

<h1 align="center">Quo</h1>

<p align="center">
  <b>A tiny Mac browser that feels and works like Arc.</b><br>
  Safari's speed, Chrome's extensions, fully agentic, completely free and open source.
</p>

<p align="center">
  <a href="https://github.com/razegrowth/Quo/releases/latest"><img src="https://img.shields.io/github/v/release/razegrowth/Quo?label=version&color=1e1e1e" alt="Latest version"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-1e1e1e?logo=apple&logoColor=white" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Apple%20silicon-9%20MB-1e1e1e" alt="Apple silicon, about 9 MB">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-1e1e1e" alt="MIT licence"></a>
</p>

<p align="center">
  <a href="https://github.com/razegrowth/Quo/releases/latest"><b>Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://quobrowser.com">quobrowser.com</a>
  &nbsp;·&nbsp;
  <a href="#quo-for-iphone">iPhone beta</a>
</p>

<br>

<p align="center">
  <img src=".github/readme/quo.jpg" alt="Quo's window on a Mac: pinned YouTube, Gmail and Calendar above tabs down the side, the address bar over the page, and razegrowth.com open.">
</p>

---

## Why it exists

I loved Arc. Then they killed it, and everything that tried to replace it was another heavy Chromium browser with an AI sidebar bolted on.

Then I found [Search](https://github.com/driceroland/Search), a tiny WebKit browser by Office Commun, and honestly loved it. The one thing I really wanted, an address bar above the page with the tabs down the side, wasn't something they wanted in Search. Totally fair, it's their browser.

So I forked it. Quo started with that address bar, then all the Arc parts I missed, and it's turned into its own thing since.

## The basics

It runs on WebKit, the engine already inside your Mac, so there's no Chromium to carry around.

- **About a 9 MB download**, 14 MB on disk. Arc is 892 MB, Dia 1.2 GB, Chrome 1.4 GB.
- **Tabs sleep.** The ones you're not using let go on their own and come back where you left them.
- **Ads and trackers blocked** before the page loads, inside the engine, so pages come in faster.
- **Netflix plays**, signed in, through Apple's FairPlay, the same as in Safari.
- **Synced through your own iCloud.** History and open tabs between your Macs and iPhone, end-to-end encrypted.
- **Passwords and cards.** Strong passwords made for you, cards filled in at checkout, all in your keychain.
- **Handoff** for the page you're on.
- **Apple Intelligence, if you want it.** Shorter tab names, groups that name themselves, Writing Tools in text boxes, history you can search by meaning. Each one has its own switch.
- **No account.** Download it and go.

## Smoother than Search

Search is already fast, but it still does a bunch of busywork between frames, and you feel it as little stutters, especially with lots of tabs open. Here's what Quo cut out:

| | Search | Quo |
|---|---|---|
| Switching tabs | Every row in the sidebar re-checks itself | Only the tab you left and the one you went to |
| The menu bar | Rebuilt on every tab switch and keystroke | Left alone unless something in it changed |
| Pages on screen | macOS re-reads your display's colour profile for each new tile | Drawn in Display P3, what your screen shows |
| Extension requests | Every cookie fully checked before the quick tests | Quick tests first (this alone was a fifth of the main thread with extensions on) |
| The Bookmarks menu | Looked up on every turn of the run loop | Found once |
| Saving site icons | On the main thread | In the background |
| Scrolling a page | The page reports its position every frame | Ten times a second, plus once when it stops |
| A mouse wheel | Jumps a notch at a time | Each notch glides, and a busy moment is a pause, never a jump to catch up |
| Extension helper in every frame | About 275 KB | About 120 KB |

And here's what that adds up to when you switch tabs, timed the same way in both:

| Switching tabs | Search 1.0.24 | Quo 1.0.11 |
|---|---|---|
| 60 tabs, sidebar | 41 ms | 18 ms |
| 60 tabs, across the top | 32 ms | 12 ms |
| 150 tabs, sidebar | 48 ms | 19 ms |
| 150 tabs, across the top | 78 ms | 20 ms |
| Main thread busy per switch, everything included (60 tabs, sidebar) | 167 ms | 26 ms |

The first four rows are how long the main thread is stuck on one switch: the middle one of 31 switches, averaged over two runs. Anything over about 8 ms on a 120 Hz screen is a dropped frame, which is the stutter you feel. The last row is all the work the app did during the test divided by the number of switches. How it was measured, so you can check it:

- **The apps:** Search 1.0.24, a clean build of its latest code ([`4d7dd88e`](https://github.com/driceroland/Search/commit/4d7dd88e)), against Quo 1.0.11. Both are release builds, signed the same way. The only change to Search is the test command that does the timing, copied from Quo.
- **The Mac:** a MacBook Pro with an M4 Pro, on 3 December 2026.
- **The test:** each app starts in a hidden 1400×900 window with its own fresh settings, opens 60 or 150 copies of the same long test page, visits each one once, then switches to the next tab every quarter of a second for 8 seconds (31 switches). Two runs of everything. They agreed within a few ms, except Search at 150 tabs across the top (74 and 82 ms).
- **What's timed:** every pass of the app's main run loop, from waking up to going back to sleep, through the same bench hook Quo's own tests use. The screen's own drawing isn't counted, so the real thing is a little slower in both.
- **What it isn't:** a test of each fix on its own. It's the two apps as a whole, so a bit of the gap could come from other differences between them.

## Your Chrome extensions

No Chromium needed (macOS 15.4 or later).

- Straight from the Chrome Web Store. Hit Add to Chrome like you always have.
- They work like they do in Chrome, popups, buttons and notifications included.
- Import from Chrome, Dia or Arc and their extensions install too.
- One that drags your pages down gets offered On click, so it stops running everywhere.

## Everything you miss from Arc

On from the start, and your Arc spaces, pins, profiles and extensions come over in a click.

- Spaces you swipe between, or ⌥⌘← and →.
- Pins that keep their site. Links elsewhere open beside the pin, not over it.
- Pinned Calendar and Gmail with your next meeting and new mail right on the pin.
- ⌘T with your open tabs, plus every command in the app.
- Little windows for links from Slack, Mail and the rest.
- Split view and Peek.
- Tab groups, Tidy Tabs, the Library, and downloads as cards in the column.
- The whole address above the page, with vertical tabs down the side.

## Agentic, if you want it

Off until you turn it on, in Settings › AI & Agents.

- **Quo is its own MCP server.** Nothing extra to install — works with any stdio MCP client (and multiple agents at once). Use one-click setup in Settings › AI & Agents, or register the binary directly:

  ```bash
  # Claude Code
  claude mcp add --scope user quo -- /Applications/Quo.app/Contents/MacOS/Quo --mcp

  # Codex
  codex mcp add quo -- /Applications/Quo.app/Contents/MacOS/Quo --mcp

  # Antigravity
  agy mcp add quo -- /Applications/Quo.app/Contents/MacOS/Quo --mcp
  ```

  Or in any MCP client's JSON config (Grok Build, Claude Desktop, Windsurf, Zed, VS Code, OpenCode, …):

  ```json
  {
    "mcpServers": {
      "quo": {
        "command": "/Applications/Quo.app/Contents/MacOS/Quo",
        "args": ["--mcp"]
      }
    }
  }
  ```

- **Agents can do what you do.** With full control on, any connected MCP agent can work your tabs, spaces, windows, bookmarks, history, settings and every menu command, and use pages with your sign-ins.
- **You stay in charge.** Each agent asks you in the window first, and Stop ends it. It never sees saved passwords, cards, one-time codes or private tabs.
- **Claude and ChatGPT's extensions work.** Their agents can actually click, type and scroll in pages here.

## Quo for iPhone

There's an iPhone app too, in TestFlight for now. It keeps up with the Mac: your spaces, pins, bookmarks, history and open tabs come through your own iCloud, and you can send a page between them. The code's in [`iOS/`](iOS).

## What's new

Quo updates itself. Every release and its notes are on the [releases page](https://github.com/razegrowth/Quo/releases) and the [changelog](https://quobrowser.com/changelog), and everything that's changed since the fork is in [IMPROVEMENTS.md](IMPROVEMENTS.md). How it all looks and moves is in [DESIGN.md](DESIGN.md).

---

## What Quo sends

I wanted to know how many people actually use Quo, so it tells [TelemetryDeck](https://telemetrydeck.com) once a day that it was opened. That's it.

- **Once a day:** "App.opened", with Quo's version and build, your Mac's or iPhone's model (like `Mac15,3`) and its OS version.
- **Once per install:** a "new install" event, with the same.
- **Never:** a page, an address, a search, a tab or anything else about what you do in it.

You show up as a random number made on your device and hashed before it leaves, so one Mac can be told from another without anyone knowing whose. TelemetryDeck hashes it again and doesn't look at your IP for these. Turn it off in Settings › Privacy on the Mac or in Settings on the iPhone, and the number is forgotten.

It's all in [`Telemetry.swift`](Sources/Search/Telemetry.swift) (and [the iPhone's](iOS/Quo/App/Telemetry.swift)), one short file each, no SDK. A build without an app ID, like Search itself or your own fork, sends nothing at all.

---

## Building it

You'll need macOS 14 or later and Xcode 16 (or a Swift 6 toolchain). No dependencies beyond what ships with macOS.

```bash
./quo.sh            # build/Quo.app
./quo.sh install    # the same, then into /Applications
```

It signs with the first Developer ID in your keychain, or ad hoc if there isn't one (then right-click › Open the first time).

The code, files and module still say "Search", so changes from upstream merge cleanly; the app takes its name when it runs.

```bash
git fetch upstream && git merge upstream/main
```

## License

MIT, same as Search: see [LICENSE](LICENSE). The original code is Office Commun's and its contributors', with Quo's changes on top. "Search" and its icon are theirs. `Sources/Search/FilterList.swift` is a port of [adblock-rust](https://github.com/brave/adblock-rust) under the Mozilla Public License 2.0.
