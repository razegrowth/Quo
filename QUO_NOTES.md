# What's new in Quo

Newest first. Each version starts with its own heading, `## 0.1.0 · 20 November 2026`, and the paragraphs under it. The first paragraph of the newest is the line under the version in Settings › About and the release's notes on GitHub; all of them are in Settings › About › What's New, above Search's own.

## 1.0.16 · 23 December 2026

Moving over from Dia or Arc keeps your spaces as you had them, and folders in the sidebar open and close smoothly.

Dia's spaces now arrive as spaces in Quo. Each keeps its name, history, bookmarks and the tabs open in it, in their groups. Before, they became separate profiles with none of their tabs. Dia encrypts its list of pinned and sleeping tabs, so those can't come over.

Bringing Arc into a new Quo no longer leaves an empty Personal space in front of your own. Arc's first space takes its place.

Tab groups and pinned folders slide open and closed in the sidebar instead of snapping. With Reduce Motion on, they still change at once.

The window you see when you open Quo's download is now Quo's own.

## 1.0.15 · 20 December 2026

Fixes a crash that could happen when an extension’s background sign-in timed out while your Mac woke from sleep.

## 1.0.14 · 18 December 2026

NordPass opens again, and Quo handles slow-loading extensions and large spaces more smoothly.

Clicking NordPass in the toolbar could open a blank popup. Quo now lets the extension finish loading. Popups that take a moment to show their content also keep their size while you wait.

LastPass can reconnect to its background worker, Proton Pass can retry a request after a restart, and MetaMask can finish opening. Quo also preserves session data when it restarts a stalled extension, which helps Dashlane stay signed in. Turning an extension off still clears its session.

Extensions that keep a hidden page open avoid repeated background restarts. If you turn one off and back on quickly, it may take a few seconds to become available while the old process closes.

Switching spaces with hundreds of tabs takes less work when extensions are installed. This update also fixes full-screen animation stalls on high-refresh displays, a crash during profile cleanup and a hang when importing certain split views from Zen.

## 1.0.13 · 12 December 2026

Faster bookmark search and tab switching, with less background work on pages that update as you read.

Hold Control and press Tab to move through your tabs. Quo now reuses the list until you let go of Control. The sidebar also does less work to lay out large groups of tabs.

Searching a large bookmark collection is quicker. Once exact matches fill the list, Quo can skip checking for typos in the remaining bookmarks. Quo also spends less time finding your most visited sites for a new tab and clearing your browsing history.

On pages like live chats, Quo no longer searches the whole page for a password field every time a new line appears. It still picks up sign-in forms that appear later. The border around a page an agent is using stays still while the agent is idle.

## 1.0.12 · 9 December 2026

Multiple coding agents over MCP at once, one-click setup for Claude Code, Codex and Antigravity, and site icons that update when sites change them.

Quo's MCP server now lets as many agents connect and work at the same time as you want, instead of turning the second one away. Each agent keeps its own tabs and element handles so they don't step on each other, and wears its own coloured cursor on the page. When two or more are connected, the pill at the top shows how many are active with a one-click Stop All button, and clicking it opens a list where you can stop any single agent on its own (or hover a tab's row and hit Stop for just the agent working there).

Settings › AI & Agents › Connect an agent is no longer Claude Code only. Claude Code, Codex and Antigravity each have one-click Add and Copy, and there's a row for any other MCP client (Grok Build, Claude Desktop, Windsurf, Zed, VS Code, OpenCode and the rest) with Copy command, Copy JSON, and an expandable view of the exact command and config.

When a site changes its icon, or adds a dark-mode icon beside the light one, Quo picks up the new one on the next load instead of wearing the old icon for a week.

## 1.0.11 · 3 December 2026

Smoother with lots of tabs open, and Open Link in Private Tab.

Switching tabs used to redraw the whole window, every row in the column included. Now only the tab you left and the one you went to change, so with 60 tabs open a switch takes about a third of the time it did. A bunch of little hiccups are gone too: the menu bar doesn't rebuild every time you switch tabs or type, pages draw straight in your display's own colours so macOS isn't re-reading its colour profile all the time, extensions check cookies a lot faster, and site icons save in the background. Sync only sends your history when something actually changed.

Right-click a link and there's Open Link in Private Tab now, like Chrome's incognito option. It opens behind the page you're on, or hold Option to go straight to it. Nothing from it ends up in your history.

Drag a tab near the top or bottom of the column, or either end of a full tab strip, and the list scrolls along with you.

Select an address on a page and right-click, and Go to is there even when the text is a link. An email address takes you to its site, so hello@example.com gives you Go to example.com.

## 1.0.10 · 2 December 2026

Smoother scrolling with a mouse wheel, especially on slower Macs.

Someone on Reddit sent me a recording of Quo stuttering when scrolling with a physical mouse, next to Dia gliding along just fine. I couldn't see it on my own Mac, but it was very real on his. When Quo got held up for a moment mid-scroll, it would catch up all at once, so the page would stall and then jump. Now a hiccup is just a tiny pause and the glide carries on smoothly, never a jump. Pages also tell Quo where they are a lot less often while you scroll, which takes some load off and leaves more room for the scrolling itself. On a Mac that was already smooth, nothing changes.

## 1.0.9 · 1 December 2026

⌘K goes back to the website, and the arrow keys fill in the address bar.

Slack, GitHub, Linear, Notion and a ton of other sites use ⌘K for their own search, and Quo was taking it for itself on every page. ⌘T already finds your open tabs, so ⌘K is the site's now. Search Tabs is still in the Tabs menu if you want it, and you can give it a shortcut in Settings › Shortcuts.

Going down the suggestions under the address bar now puts that address in the field, with the caret at the end, so you can pick a page you've been to and change the end of it before hitting Return. Just like Chrome and Safari. Go back up past the top one, or press Escape, and what you typed comes back. The highlight also jumps straight to the row now instead of sliding there.

## 1.0.8 · 30 November 2026

Open Image in New Window works again, and so does allowing pop-ups for a site.

1.0.7's new pop-up ad blocking was a bit too eager. Right-click › Open Image in New Window got blocked as if it were an ad, and allowing pop-ups for a site from the sign next to the tab's title didn't actually let them through. Both fixed: only real left-clicks on a page are judged now, and a site you've allowed is left alone completely.

Pictures that a page gives as a data: address (a long string of letters instead of a normal link) now open in a new tab instead of leaving it blank. The tab is named for what it is, like "JPEG image · 1280×720", rather than showing thousands of characters of gibberish.

## 1.0.7 · 30 November 2026

No more ads popping up in a new tab every time you click, and a new tab page you can trim.

You know those sites where clicking a link also throws some random ad at you in a new tab, or hands you the link in a new tab and quietly swaps the page you were on for an ad behind it? Quo stops all of that now. It looks at what you actually clicked: if it was a link, the link opens and the ad doesn't. A click anywhere on the page that tries to open an ad, or an invisible layer laid over the page to catch your first click, gets nothing. Your filter lists help too: EasyList names about 2,500 pop-up ad servers that WebKit's blockers can't use, and Quo blocks those itself now. The page still thinks the ad opened, so videos and players on those sites keep working instead of breaking. Anything blocked waits in the little sign next to the tab's title if you actually wanted it, and you can turn it all off in Settings › Blocking.

The new tab is yours to edit. Hover a site in Most visited and hit the ✕ (or right-click it) to get rid of it for good, and the next one moves up. Each card has a ⋯ menu in its corner to hide it or bring back what you removed.

New installs bounce at the top and bottom of a page, like Safari and Arc.

## 1.0.6 · 28 November 2026

Space colours as faint as you want, download speeds, and 130 fixes from Search.

Strength in a space's Colour… picker is a slider now. It goes from Faint, which is just a touch of colour over the plain greys and way under the old Subtle, all the way up to Vivid. It catches on Subtle, Rich and Vivid as you drag, so those are easy to hit, and anything in between is yours. The picker's tidier too: Strength and Grain sit together, and Auto, Light and Dark moved up to the corner since they're for every space anyway.

Downloads show how fast they're coming in, in the card in the column and in the Downloads list: "1.52 of 5.23 GB · 41 MB/s · 2 min left". The speed is from the last few seconds, so the time left actually follows your connection now. One that goes quiet says Stalled.

When an agent like Claude Code is using Quo, the glow only goes round the tabs it opened or is working in, not every tab you look at. The tab it's working in also gets the same moving light and three dots in the column that an AI extension's tabs get, instead of a tiny blue dot.

The row you're on in ⌘T and ⌘L actually stands out now. In Dark it was basically invisible.

Plus 130 fixes and small things from Search, picked one by one so nothing of Quo's got stepped on. A few you might notice: File › Open File… and Edit › Paste and Match Style, Open Image in Split View in a picture's right-click menu, a bookmarks folder with thousands of things in it opens at once, ⇧⌘T puts a split's page back with its history, uBlock Origin Lite keeps blocking right after launch, Bitwarden's newest update arrives, security keys work with passkeys off, games can lock the pointer, Find on Page reads more of the page, and Hide Elements lets you pick something wider or narrower with ↑ and ↓ and only says it's hidden once it really is.

## 1.0.5 · 26 November 2026

No more "New in Search 1.0.4" card.

Updating to 1.0.4 popped up a card that wasn't ours: Search's own What's New for its version 1.0.4, with a bunch of Search's switches in it. Quo's version numbers happened to line up with Search's, and that card only knew about numbers. It's gone for good now, and Quo's own notes stay where they live, in Settings › About › What's New. Sorry about that one.

## 1.0.4 · 26 November 2026

Quo gets out of your password manager's way, and ⇧⌘B actually shows the bookmarks bar now.

If you use 1Password, Bitwarden, Dashlane or another password manager's extension, Quo's own password stuff steps aside: no second list under the box, no Use Strong Password card, no offer to save. Only your password manager shows up. Settings › Passwords says which one is doing it, and you can turn that off if you want both.

⇧⌘B was supposed to show and hide the bookmarks bar in 1.0.3, but a shortcut handler that runs before the menus was still quietly bookmarking the page. That's fixed for real this time.

Hide Elements got some love too. ⌘Z puts back what you just hid even after you've left the picker, and the hint at the bottom is a proper card now instead of a little black pill. All the notices at the bottom are centred on the page now, not the whole window, so they don't lean towards the sidebar.

New installs come set up even more like Arc: the mini player, your own style per site, Capture and sending links to a space are all on from the start. And the welcome screen sits still and says what Quo actually is.

Smaller stuff: filter lists sit in one tidy panel like your devices, the "Pick up where you left off" times no longer get cut off by long titles, filter list downloads go through your proxy like everything else, and the scripting commands that could read your tabs only work in test builds now.

## 1.0.3 · 26 November 2026

Tab previews when you hover, and ⇧⌘B shows the bookmarks bar like in Chrome.

Rest your pointer on a tab in the column and a card comes up next to it with a small picture of the page, its full title and the site. Really handy when you've got five tabs all called "Inbox". The tab you're on doesn't get one, since you're already looking at it. You can turn it off in Settings › Appearance.

⇧⌘B now shows and hides the bookmarks bar, same as Chrome. It used to bookmark the page, which is a fun surprise if your hands still think they're in Chrome. Add This Page moved to ⌥⌘B.

Pinned tabs have their own right-click menu now, with Reload right at the top (it also refreshes the card on a Gmail or Calendar pin). The tab-only stuff that made no sense on a pin, like Close Tabs Below, is gone.

Send to Device tells your devices apart. Every iPhone calls itself "iPhone" to apps, so when there's more than one, each says when it was last seen, and a device that's been quiet for a week drops off the list. Settings › General › Your other devices shows them all, with Remove for old phones and test installs.

Smaller fixes: clicking into the address bar and leaving without changing anything no longer reloads the page, and the sync line says "synced just now" instead of "in 0 seconds".

## 1.0.2 · 25 November 2026

Selecting the address no longer drags the window.

The address bar sits in the window's title bar, so holding and dragging over the address to select it moved the whole window instead. Now the window stays put while your mouse is over the bar, and a drag there selects text like it should.

And when you click into the bar, you see the full address, https:// and all.

## 1.0.1 · 25 November 2026

A new icon, and an address bar that stays out of the way.

Quo has a new icon: the Q sits in the corner of the tile now, and in dark mode it turns light so it doesn't disappear.

The address bar above the page works like Dia's. At rest it's just the address, with no box around it. Hover and a box comes up with four buttons at its end: bookmark the page, open it in Split View, copy the link, and a site menu with everything the old card had (the connection, print, zoom, the blocker, permissions and the rest). Click and you're typing, the whole address selected, with no card popping open first. If you'd rather see only the site, like Dia, turn off Settings › Show the full address.

The suggestions while you type are as wide as the bar now, and they hang straight off it as one card instead of a short list off to the left.

## 1.0.0 · 24 November 2026

Quo 1.0. Groups inside groups, and splitting tabs by dragging one onto another.

Quo's out of beta. It started as Search with an address bar above the page, and four days of releases later it's its own browser: spaces, pins and folders, ⌘T for everything, a new tab that shows you today, Chrome extensions, iCloud sync with an iPhone app, Netflix, and agents that can drive it while you watch. All of it free, and about a 9 MB download.

New in 1.0, tab groups can hold groups of their own, up to eight deep, like Dia just added. Drag a group onto another one's name, or right-click a group and choose New Group Inside. Folding, closing and ⇧⌘T all take the whole thing with them.

Drag a tab onto the right half of another tab's row and the two open side by side, like Arc. A split is one row in the sidebar now, left and right, instead of stacked. And in a split, ⌘T and ⌘K come up across both pages, since they're not about the one in front.

The tab's right-click menu is in five short sections now, so you can actually find things in it.

## 0.8.7 · 24 November 2026

Apple Intelligence is yours to turn on, and no more dark box on your desktop.

On a new install, link summaries, shorter tab names, group and download names, Writing Tools and history by meaning all start off. The welcome offers them as one switch, and each still has its own in Settings › AI & Agents. If you already had Quo, nothing changes for you.

And if you'd connected an agent, you might have seen a dark rectangle sitting on your desktop behind every window. That was the hidden window agents use for background tabs, and it stays hidden now.

## 0.8.6 · 24 November 2026

Unpin a tab right from its row.

Hover a tab pinned as a row and there's a minus at its end, whether the pin is open or not. Press it and the tab unpins and drops down to your other tabs, no right-click needed. ⌘W still puts an open pin away like before.

The buttons at the end of a tab's row say what they do when you hover them too: Close Tab, Unpin or Put Away.

## 0.8.5 · 24 November 2026

A new tab that shows you today.

An empty tab has the time big at the top, the date under it, and the field wider and a bit higher. Under it, in cards: the sites you visit most, your next meeting today with a Join button (if you've shared your calendar for a pinned calendar's meetings), and the tabs you closed last, with how long ago. Cards with nothing to show stay out of the way, and a brand new space just says so, with Bring Your Things.

A space's icon stays the window's own grey now, whatever colour the space is.

## 0.8.4 · 23 November 2026

You can see when an agent is driving now.

While an agent is using Quo, a thin ring of light goes round the page, with what's using it and Stop in a small pill at the top. It turns faster while the agent works and slows down when it's idle.

And every click shows its own pointer, with the agent's name next to it, gliding to the spot first so you can see what it's about to press.

## 0.8.3 · 23 November 2026

Notices you can't miss, Restart for updates, and Settings you can use from the keyboard.

What pops up at the bottom of the window (Save the password?, a site wanting your camera, a saved download) is a proper card now, bigger and with real buttons, and it stays put while your mouse is on it. When an update is ready, its notice has a Restart button.

Settings works with Tab: through the sections, then every switch, choice and menu, with a ring around the one you're on. Space flips it, the arrows pick, and VoiceOver reads each one. Section headings stand out more too.

⌘T, ⌘L and ⌘K open as one panel near the top of the window, over a darker page, with a tiny fade so they don't just pop. And closing a tab you opened from a pin takes you back to the pin, like Arc.

## 0.8.2 · 23 November 2026

Drag a download straight onto a site.

Files in the Library's Downloads and Media, and on a download's card, now drag out the way they do from Finder: onto a page's upload box, the Desktop, Mail or Slack.

And if you save a download over a file that's already there, it actually downloads now. The old one goes to the Bin instead of the download sitting at zero.

## 0.8.1 · 23 November 2026

AI and agents get their own page in Settings, and every Apple Intelligence feature has its own switch.

Settings › AI & Agents is second in the sidebar. Agents come first, with Add to Claude Code right there, then Apple Intelligence and Writing Tools.

New groups name themselves from their tabs, "Recipes" instead of "Group 3". A download called "document(3).pdf" gets a name that says what it is, a click away. Writing Tools show up first when you right-click a text box. And in History, "japan trip" finds the Tokyo pages you looked at. Each one turns off on its own.

An extension's side panel shows the icon its button shows, so it doesn't vanish in dark mode, and onboarding's switch rows stop wiggling when you click them.

## 0.8.0 · 23 November 2026

AI agents on your Mac can now control Quo for you, over MCP.

Turn on Settings › About › Developer › Let coding agents use Quo, then Give agents full control. Claude Code, Codex or any other agent you allow can then do what you do in Quo: open, close, pin, group and split tabs, make and switch spaces and windows, run any menu command, look through your bookmarks, history and downloads, change settings, and use pages themselves with your sign-ins. Add to Claude Code in the same place sets it up in one click, and the first run offers the switch too, off.

Each agent asks you in the window first and stops when you press Stop. It never sees saved passwords, card numbers, one-time codes or private tabs, and it asks you before clearing your history, deleting a space or closing a bunch of tabs at once.

## 0.7.0 · 23 November 2026

A Library past your first space, Apple Intelligence on your tabs and links, strong passwords and cards at checkout, and your tabs and history on all your devices.

Swipe right from your first space and the Library comes in with your fingers: Downloads first, then Media, Spaces, Bookmarks and Archived Tabs. The button at the column's foot opens it too.

Hold Shift over a link and a card tells you what the page says, summarised on your Mac by Apple Intelligence, private pages you're signed in to included. Tidy Tabs sorts a space's loose tabs into named groups, and Shorter tab names (Settings › Tabs) turns long titles into a few words.

Sign-up forms offer a strong password, and checkouts offer your cards after Touch ID: add them in Settings › Passwords. Send a page to your iPhone or another Mac from a tab's menu or Share, and your history follows you between devices while sync is on. The page in front is offered through Handoff, and View › Listen to Page reads an article aloud.

Perplexity and ChatGPT are among the search engines, right-clicking the column brings up the space's menu, and download rows show small icons instead of buttons.

## 0.6.0 · 22 November 2026

A simpler Settings, motion that answers at once, and a calmer ⌘T.

Each page of Settings now shows what most people come for, with everything else folded under Advanced at the bottom of the page, and the switches and buttons are a size up with Roomy. Find a setting still finds all of them.

Everything moves on a firmer curve: buttons give a little when pressed and come straight back, cards and highlights land without a wobble, and ⌘T and ⌘L open the moment you press them. The page behind ⌘T is dimmed and very slightly blurred instead of washed out in white.

With Icons only, the window's three buttons sit in a row at the start of the address bar again instead of stacked up the column. Site icons are on from the start. Bringing Arc over during the first run brings it straight in, without asking a second time.

Quo now counts how many people use it: once a day it tells TelemetryDeck it was opened, with its version and your Mac's model and macOS, as a random number hashed on your Mac. Never what you browse. Turn it off in Settings › Privacy.

## 0.5.0 · 21 November 2026

Your open tabs follow you: what's open on your other Macs comes up in ⌘T, ready to pick up where you left off.

Press ⌘T and the pages you were last looking at on another Mac sit under your own open tabs, with the Mac's name beside them; start typing and the ones that match come up too. Return opens one here in a new tab. Each Mac says what it has open through your own iCloud, end to end encrypted, within half a minute of a change and the moment you switch away from it, and never a private tab, a pin, or a tab an agent is working in. It's ready for Quo for iPhone too: its tabs will show up the same way.

## 0.4.0 · 21 November 2026

Pinned Calendar and Gmail that tell you what's coming, as Arc's did, plus the fixes and import support from Search 1.0.16.

A pinned Google Calendar counts down to your next meeting in the corner of its pin, 30m and then now, and offers Join over the foot of the column a few minutes before a call. Pinned Gmail shows a small red dot while you have unread mail. Rest the pointer on either and a card comes up beside it: your next meetings with Join, or your latest email as Gmail's notification said it, with a + to write a new one. Your meetings are read from the calendars on this Mac once you allow it, and nothing leaves it.

From Search 1.0.16: no more crash on macOS 27.2, the ad blocker is on from the very first page after launch, and extensions like Zotero and Stylus work, with Settings saying why one couldn't start. Bring Things Over now brings Zen's spaces, open tabs from Firefox and Zen, Safari directly when macOS allows it, and more browsers, including Thorium, ChatGPT Atlas and Orion.

A tab's close button matches ⌘T's Switch to Tab arrow, pinned icons are a touch smaller, and clicking the tab you're on to edit its address always works.

## 0.3.0 · 20 November 2026

A new first run that opens with a flourish, every space at the column's foot as in Arc, and a smoother way to make a space.

The onboarding opens on black with the mark lighting up out of it, then takes on the colour you pick for your space as you pick it, on dark glass cards that read at a glance. Bringing things over is calmer: nothing switched on that there's nothing of, Arc's spaces as one of Arc's choices, and a card that says which extension is being installed and what it's waiting on.

The foot of the column shows every space as a row of icons, the one you're in lit, with + for another, a size up with Roomy. Making a space fades the tabs away and brings its card in a part at a time. Bookmarks rise from the foot as a card, and the Colour… picker and the new space card are a size up with Roomy.

## 0.2.0 · 20 November 2026

The small window for links as Arc's, a colour wheel for spaces, an empty tab that's your space's home, ⌘T with your open tabs, and extensions that slow pages down offered On click.

The small window for links is larger, springs open, and flies into its place when you keep it, with Open in the space you choose (⌘O). A space's colour is picked on a wheel, as one colour or a gradient, with film grain. An empty tab shows the space's name, the sites you visit most and the tabs you closed last, and ⌃1–9 or ⌥⌘← and → move between spaces.

⌘T lists the tabs you were last in, each a Switch to Tab away, puts the open tabs that match first as you type, and offers the menus' commands too. Right-click an address you've selected to go to it.

Bring Things Over now finds Chrome however it's installed, and brings every profile and its extensions. An extension that takes more than two seconds of the pages' time in a quarter of an hour is offered On click in a card at the side, with Don't Ask Again; tools like SEO and font inspectors start On click when installed.

The column lines up with the page, menus show their icons again, Roomy tabs are a little larger, and hovering in pages is smoother.

## 0.1.0 · 20 November 2026

Quo's first release of its own: sync through iCloud, end to end encrypted, an onboarding to set Quo up your way, and updates that arrive on their own from now on.
