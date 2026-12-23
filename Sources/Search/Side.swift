import SwiftUI

/// The column's and the side panel's widths while an edge of theirs is held,
/// for the page beside them: it follows the pointer from here, and the
/// settings are written once, when the edge is let go. Each window has its
/// own, so only the window being pulled moves until then.
final class HeldEdges: ObservableObject {
    @Published var side: CGFloat?
    @Published var panel: CGFloat?
}

/// The tabs, down either side instead of across the top.
///
/// The same pieces as the strip — the grey that slides to the tab you picked,
/// the pinned squares, the cross that appears under the pointer — laid out the
/// other way. The traffic lights keep their corner; the column starts under
/// them and the page takes the whole height beside it.
struct SideBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// The meetings, for the Join row over the foot and the room it takes.
    @ObservedObject private var meetings = Meetings.shared
    @ObservedObject private var agents = AgentControl.shared
    /// Downloads, for their cards over the foot (DownloadShelf).
    @ObservedObject private var fetches = Shared.fetches
    /// On the window's ground, beside the page's card (see CardEdge): the
    /// ground's colour and no edge of its own, the card's edge being the line.
    var onFrame = false
    /// The greys for that ground, handed down to every row, pin and door.
    private var greys: Greys { onFrame ? .frame : .white }

    @Namespace private var pill

    @State private var landing = false
    /// The width the column had when the edge was picked up.
    @State private var grabbed: CGFloat?
    /// The width while the edge is held. The setting is written once, when
    /// it is let go: written on every step, each one was a write to the
    /// settings and a change heard by every window and all that is in it.
    @State private var live: CGFloat?
    /// The width while the edge is held, nil once it is let go, for the page
    /// beside the column to follow (see HeldEdges).
    var onDrag: (CGFloat?) -> Void = { _ in }
    @State private var onEdge = false

    /// A pin, picked up out of the grid — a separate state from the loose
    /// rows above, since the two gestures never happen at once but move on
    /// two different axes.
    /// The neighbouring spaces' own grey, apart from this one's.
    @Namespace private var before
    @Namespace private var after

    @State private var groupFrames: [UUID: GroupDropFrame] = [:]
    @State private var looseFrames = LooseFrames()
    /// Which edge each row of a fold comes out from under (FoldMotion.swift):
    /// the pin folders' lines, and the tab groups'.
    @State private var pinSpans = FoldSpans()
    @State private var groupSpans = FoldSpans()

    /// A tab carried over the pins, or a pin over the tabs, and where it
    /// would land (see PinDrop).
    @State private var crossing: PinDrop.Crossing?
    /// Where the blocks are, for working that out.
    @State private var frames = ColumnFrames()
    /// Where each line of the pinned rows is, with pin folders drawn.
    @State private var pinLineFrames = PinLineFrames()
    /// Where a pin carried among the folders would go (see PinTree.place).
    @State private var folderDrop: PinTree.Place?
    /// Where a folder carried by its heading would go (PinTree.folderPlace).
    @State private var folderMove: PinTree.FolderPlace?
    /// Whether this space's rows fit under the pins without scrolling: set
    /// only when the answer changes, from the room under the pins and what
    /// the rows add up to, which are kept where changing them draws nothing.
    @State private var fits = true
    @State private var room = Room()
    @State private var scrollPort = ScrollPortBox()
    private final class Room {
        var height: CGFloat = .infinity
        var needed: CGFloat = 0
        /// The rows' own height, as last laid out.
        var drawn: CGFloat = 0
        /// The tab in front and the room when the rows last fitted in a
        /// room measured: the column on screen, a plain stack at its top.
        var fitted: (active: Tab.ID?, height: CGFloat)?
        /// A look at whether they fit put off until a fold is over.
        var waiting = false
    }

    /// A tab's line: taller with roomier tabs turned on.
    private var rowHeight: CGFloat { prefs.sideRow }
    /// The column's width: the setting, or where the edge is while it is held.
    private var width: CGFloat { live ?? prefs.columnWidth }
    private static let gap: CGFloat = 2
    private static let square: CGFloat = 34
    private static let pinGap: CGFloat = 4

    private var onRight: Bool { prefs.sidePosition == .right }
    /// Icons only (SideIcons.swift): tiles for rows, a fixed width, the
    /// the three doors stacked at the top, unless the address bar's row,
    /// which holds the lights, has them.
    private var icons: Bool { prefs.iconColumn }
    /// With icons only, the band over the doors: the address bar's row,
    /// which holds the lights; or, folded away, where the lights are hidden
    /// (Fold.barOff), and in full screen, a little air.
    private var lightsBand: CGFloat {
        browser.lightsInAddressBar ? AddressBar.height(prefs) : 8
    }
    /// The band over the pins: the strip's height, or, with the address bar
    /// beside the column or over it, the bar's (Browser.topBand).
    private var band: CGFloat { browser.topBand }
    /// What sits above the pins: the lights' band, and with icons only the
    /// three doors under it.
    private var top: CGFloat { icons ? lightsBand + Metrics.helmDoors + 8 : band }
    private var innerEdge: Alignment { onRight ? .leading : .trailing }

    /// The window's buttons' corner: gone in full screen, where macOS takes
    /// them away, and back, forward and reload move up to the edge (idea 184).
    private var lights: CGFloat {
        browser.fullScreen || browser.lightsInAddressBar ? 0 : max(0, min(Metrics.sideLights, width - 20 - Metrics.helmDoors))
    }

    /// Always in the Library's stage, with or without a Library: the column
    /// is the same view either way, and isn't built again when the column
    /// goes to icons only or to the right.
    var body: some View {
        let _ = Bench.count("side")
        LibraryStage(browser: browser, reveal: browser.libraryReveal, width: width, onFrame: onFrame, onDrag: onDrag) {
            column
        }
    }

    /// The column itself: the spaces' rows, the band over them, the foot.
    private var column: some View {
        ZStack(alignment: .top) {
            // Not under the card for a new space: it isn't made of views that
            // would take the click first.
            // A right-click anywhere in the column with nothing of its own
            // there — under the tabs, between groups, the band at the top,
            // round the foot's buttons — brings up the column's menu.
            DragStrip(reserved: 0, below: browser.makingSpace ? .greatestFiniteMagnitude : rowsEnd, onDoubleClick: browser.newTab,
                      menu: browser.makingSpace ? nil : columnMenu)

            // The band the lights sit in is this mode's title bar: the window
            // is dragged by it and a double-click fills the screen with it,
            // everywhere but over the three doors, which take their own
            // clicks. The lights are the title bar's own and answer first.
            if icons {
                DragStrip(menu: columnMenu)
                    .frame(height: lightsBand)
            } else {
                HStack(spacing: 0) {
                    DragStrip(menu: columnMenu)
                        .frame(width: 10 + lights)
                    // The doors' place, unless the address bar has them.
                    if !browser.doorsInRow {
                        Color.clear
                            .frame(width: Metrics.helm)
                            .allowsHitTesting(false)
                    }
                    DragStrip(menu: columnMenu)
                }
                .frame(height: band)
            }

            VStack(alignment: .leading, spacing: 0) {
                // The traffic lights' corner, with back, forward and reload
                // sitting right of them — the same three doors as the top
                // bar, moved beside the lights since there's no far end of a
                // row to put them at in this mode.
                if icons {
                    // The band over them (lightsBand): the address bar's
                    // row, the lights in it,
                    // the three doors one above the other under them.
                    Color.clear.frame(height: lightsBand)
                    // With the address bar up, the three doors are in it.
                    if !browser.doorsInRow {
                        Helm(browser: browser, vertical: true)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 8)
                    }
                } else {
                    HStack(spacing: 0) {
                        Color.clear.frame(width: lights)
                        if !browser.doorsInRow { Helm(browser: browser) }
                        Spacer(minLength: 0)
                    }
                    .frame(height: band)
                }

                // The spaces side by side, as pages: two fingers sideways move
                // the one on screen and the next one together, the next one
                // coming in as this one goes, with nothing between them.
                pages

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            // Clear of the foot, which sits over the sidebar's bottom edge,
            // and of what plays in another tab, over the foot.
            .padding(.bottom, footHeight + (browser.player == nil ? 0 : rowHeight + SideBar.playerGap)
                     + (!icons && MeetingRow.shows(browser) ? MeetingRow.height + SideBar.playerGap : 0)
                     + (icons ? 0 : DownloadShelf.height(browser, fetches)))
            .animation(Motion.settle, value: icons ? 0 : DownloadShelf.height(browser, fetches))

            VStack(spacing: 0) {
                Spacer()
                // A meeting about to start, with Join (Glance.swift).
                if !icons {
                    MeetingRow(browser: browser)
                        .padding(.horizontal, 10)
                        .padding(.bottom, MeetingRow.shows(browser) ? SideBar.playerGap : 0)
                }
                if let tab = browser.player {
                    PlayerRow(browser: browser, prefs: prefs, tab: tab)
                        .padding(.horizontal, 10)
                        .padding(.bottom, SideBar.playerGap)
                        .transition(.opacity)
                }
                // Downloads coming in, and just in, as cards over the foot.
                if !icons {
                    DownloadShelf(browser: browser, fetches: fetches, prefs: prefs)
                        .padding(.horizontal, 10)
                }
                foot
            }
        }
        .environment(\.greys, greys)
        .frame(width: width)
        .frame(maxHeight: .infinity)
        // ⌘S to icons only while the edge is held takes the edge away, and
        // its gesture ends without onEnded: let go of the held width too.
        .onChange(of: icons) { _, now in
            guard now, live != nil else { return }
            live = nil
            grabbed = nil
            onDrag(nil)
        }
        // Gone while the edge is held (hidden, or the pane changed), the
        // gesture never ends: let go of the held width, or the page stays
        // laid out at it until the next pull.
        .onDisappear {
            guard live != nil else { return }
            live = nil
            grabbed = nil
            onDrag(nil)
        }
        // Rows on their way to or from another space stay in the column.
        .clipped()
        .onAppear { SpaceSwipe.shared.start(for: browser) }
        .background {
            ZStack {
                onFrame ? Palette.frame : Palette.ground
                if landing { greys.hover }
                // The space's colour, if it has one: over the ground, so the
                // column stays opaque and folded out over the page it brings
                // the same wash along.
                SpaceWash(look: browser.wash, space: browser.washSpace)
                if prefs.splitView {
                    SplitDropZone(browser: browser, tab: nil, kind: .strip)
                }
            }
        }
        .overlay(alignment: innerEdge) {
            if !onFrame { Rectangle().fill(Palette.hairline).frame(width: 1) }
        }
        // A fixed width with icons only: nothing to pull.
        .overlay(alignment: innerEdge) { if !icons { edge } }
        .onDrop(of: [.url, .text], isTargeted: $landing) { providers in
            browser.take(providers)
        }
        .animation(Motion.quick, value: landing)
        .animation(Motion.quick, value: browser.player?.id)
        .animation(Motion.glide, value: browser.editingTab)
        .animation(Motion.settle, value: browser.tabs.map(\.id))
        .animation(Motion.settle, value: browser.pinnedCount)
        // The last square made the first row changes nothing in the row's
        // order; only how many of each there are.
        .animation(Motion.settle, value: browser.listedPins.count)
    }

    /// The column's menu, for a right-click where nothing else has one.
    private var columnMenu: () -> NSMenu? {
        let browser = self.browser
        return { [weak browser] in browser.map(ColumnMenu.make(for:)) }
    }

    /// The column's edge: pull it to make the column wider or narrower,
    /// double-click it to put it back. The whole edge takes the pointer; on
    /// it, a small pill shows in the middle (see Grip) so the edge says it
    /// can be taken before it is. Edge to edge, the pill sits on the page's
    /// hairline; as cards, in the gap before the page.
    private var edge: some View {
        EdgeGrip(lit: onEdge || grabbed != nil)
            .offset(x: onFrame ? 0 : onRight ? -4 : 4)
            .frame(width: 9)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { over in
                onEdge = over
                if over { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if grabbed == nil { grabbed = prefs.columnWidth }
                        let delta = onRight ? -value.translation.width : value.translation.width
                        let wanted = (grabbed ?? prefs.columnWidth) + delta
                        live = min(Metrics.sideMax, max(Metrics.sideMin, wanted))
                        onDrag(live)
                    }
                    .onEnded { _ in
                        if let live { prefs.sideWidth = live }
                        live = nil
                        grabbed = nil
                        onDrag(nil)
                    }
            )
            .modifier(OneClick(double: true) {
                withAnimation(Motion.settle) { prefs.sideWidth = Metrics.side }
            })
            .animation(Motion.quick, value: onEdge)
    }

    // MARK: - the spaces, as pages

    /// Where the space on screen sits among them: one past the last while
    /// the card for a new one is up.
    private var spaceAt: Int {
        browser.makingSpace ? browser.spaces.count : (browser.spaces.firstIndex { $0.id == browser.spaceID } ?? 0)
    }

    private var pages: some View {
        let width = self.width
        let swipe = browser.spaceSwipeSide
        let offset = browser.spaceSwipeOffset
        let at = spaceAt
        return ZStack(alignment: .topLeading) {
            page(at, pill: pill)
                .modifier(SwipeShift(offset: offset, across: true))
            // Only while the fingers are bringing one in: the one they are
            // bringing, a page's width away.
            if swipe > 0, at > 0 {
                page(at - 1, pill: before)
                    .modifier(SwipeShift(offset: offset, by: -width, across: true))
            }
            if swipe < 0, browser.drawsPage(after: at) {
                page(at + 1, pill: after)
                    .modifier(SwipeShift(offset: offset, by: width, across: true))
            }
        }
        // The pages are the column's whole width, each with its own margin.
        .padding(.horizontal, -10)
        // The room there is, and never more: another space's rows, drawn
        // whole while they pass, run on past the foot rather than making the
        // column taller than the window. With no minimum, a long space coming
        // in made it so, and the column, centred, lost its top and its foot
        // until the swipe was done (#1024).
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }

    /// One space's page: the rows on screen, another space's rows as they
    /// were left, or past the last the card for a new one.
    @ViewBuilder
    private func page(_ index: Int, pill: Namespace.ID) -> some View {
        Group {
            if index == browser.spaces.count {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    NewSpaceCard(browser: browser)
                    Spacer(minLength: 0)
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
                .transition(SpaceCard.card)
            } else if browser.spaces[index].id == browser.spaceID {
                VStack(alignment: .leading, spacing: 0) {
                    if !browser.squarePins.isEmpty || ghostSquare != nil {
                        pinned
                            .padding(.bottom, 10)
                            // A square carried down over the rows passes
                            // over them, not under.
                            .zIndex(carriedPin ? 1 : 0)
                    }
                    // A row too long for the window scrolls between the pins
                    // and the foot, rather than running under the lights at one
                    // end and the foot at the other. While it fits it stays a
                    // plain stack, and the space under it is still the
                    // window's to be dragged by. Inside the page: the swipe
                    // between spaces moves the page, scroll and all.
                    //
                    // One or the other, from the room measured beside what
                    // the rows add up to, rather than both kept for
                    // ViewThatFits to choose between: the one it didn't show
                    // was built again on every change of layout in the one it
                    // did, every row of it each time the pointer crossed a
                    // row (Bench "hoversweep": 22 rows a crossing, not 2).
                    let needed = rowsHeight
                    Group {
                        if fits {
                            rows.onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                room.drawn = $0
                                refit()
                            }
                        } else {
                            ScrollViewReader { proxy in
                                // Without scroll indicators: the tab column stays quiet
                                // and distraction-free, matching other vertical-tab browsers.
                                // The wheel and the trackpad still scroll smoothly.
                                ScrollView(.vertical, showsIndicators: false) {
                                    rows
                                        .background(ScrollPortAnchor(box: scrollPort))
                                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                                            room.drawn = $0
                                            refit()
                                        }
                                }
                                // The tab you go to is the tab you see — ⌘1–⌘9,
                                // ⇧⌘], a link opening beside the one on screen.
                                // Observed in a tiny child view so `SideBar`
                                // itself does not rebuild on tab switches, and
                                // skips scrollTo when the tab is already fully
                                // inside the visible scroll rect.
                                .background(SideScrollReveal(selection: browser.selection) { id in
                                    guard let id else { return }
                                    let representative = browser.activeSplit?.left ?? id
                                    if isRowVisible(representative) { return }
                                    // A turn of the run loop later, as TabBar.reveal
                                    // does, so a newly-opened tab is already in the
                                    // ForEach before scrollTo looks up its ID.
                                    DispatchQueue.main.async {
                                        let current = browser.activeSplit?.left ?? browser.activeID
                                        guard current == representative else { return }
                                        if isRowVisible(representative) { return }
                                        // Without the glide on a test run: a hidden
                                        // probe's window draws no frames, and the
                                        // scroll stopped where its first one left it.
                                        withAnimation(Store.testing ? nil : Motion.glide) { proxy.scrollTo(representative) }
                                    }
                                })
                                // A turn of the run loop later, as the row across
                                // the top does it (TabBar.reveal): the folded
                                // column comes out mid-animation, and asked at
                                // once, before the rows had their height, the
                                // scroll could be dropped and the tab you were on
                                // left out of sight.
                                //
                                // Not when the rows grew past the same room
                                // under the tab you were already on, a folder
                                // opened: the stack was at its top, and
                                // the scroll that takes over starts there too,
                                // where Arc leaves it (a folder opened is
                                // opened in place).
                                .onAppear {
                                    let stayed = room.fitted.map { $0.active == browser.activeID && $0.height == room.height } ?? false
                                    room.fitted = nil
                                    guard !stayed, let id = browser.activeID else { return }
                                    DispatchQueue.main.async {
                                        proxy.scrollTo(browser.activeSplit?.left ?? id, anchor: .center)
                                    }
                                }
                            }
                        }
                    }
                    // The whole room under the pins, and never more, to be
                    // measured: a minimum of nothing, so a plain stack taller
                    // than the room runs on past its foot rather than making
                    // the room as tall as itself. With no minimum, the room
                    // measured was whatever the rows asked for once they ran
                    // past the window, so a sum a few points short (two for
                    // every folded group) kept the plain stack for good; and
                    // the column, as tall as its rows, stood centred over the
                    // window where nothing holds it at the top — folded away
                    // and out over the page — its top out of reach, with
                    // nothing to scroll it back by (idea 443). A window
                    // changing size, or a tab opened or closed, builds
                    // nothing until the rows stop fitting or start: what the
                    // rows add up to decides at once, what they measure a
                    // frame later, the larger of the two winning.
                    .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
                    // A folder opening past the room, until the scroll takes
                    // over (refit): not down over the foot.
                    .clipShape(RoomFoot(cuts: fits && needed > room.height))
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                        room.height = $0
                        refit()
                    }
                    .onChange(of: needed, initial: true) { _, needed in
                        room.needed = needed
                        refit()
                    }
                }
                // Every block measured in one space, for a tab carried
                // from one to another (see PinDrop).
                .coordinateSpace(name: "column")
                .animation(Motion.settle, value: crossing)
                // Giving way to the new space's card and coming back
                // (SpaceCard); a swipe or ⌃1–9 changes the page without it.
                .transition(SpaceCard.page)
            } else {
                preview(browser.parked[browser.spaces[index].id] ?? Parked(tabs: [], active: nil),
                        space: browser.spaces[index].id, pill: pill)
            }
        }
        .padding(.horizontal, 10)
        .frame(width: width, alignment: .topLeading)
    }

    private func refit() {
        let now = max(room.needed, room.drawn) <= room.height
        if now, room.height.isFinite { room.fitted = (browser.activeID, room.height) }
        if Store.testing { SideBar.measured = ["room": room.height, "needed": room.needed, "drawn": room.drawn, "fits": now ? 1 : 0] }
        guard fits != now else { return }
        // Not in the middle of a fold: the rows are other views in the
        // scroll, and would be there at once rather than come out.
        let left = max(pinSpans.movingUntil, groupSpans.movingUntil).timeIntervalSinceNow
        if left > 0 {
            guard !room.waiting else { return }
            room.waiting = true
            DispatchQueue.main.asyncAfter(deadline: .now() + left + 0.02) {
                room.waiting = false
                refit()
            }
            return
        }
        // The same rows in the same place: nothing to fade between.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { fits = now }
    }

    /// What the column last measured, for the bench (`columnscroll`). Test runs only.
    @MainActor static var measured: [String: CGFloat] = [:]
    /// The pinned rows' lines as last drawn with folders, for the bench
    /// (`pinfolder`): kind, depth, title, folded. Test runs only.
    @MainActor static var drawnPinLines: [[Any]] = []
    /// Where each of those lines was drawn, in the rows' own space. Test runs only.
    @MainActor static var drawnPinFrames: [UUID: CGRect] = [:]
    /// Where those lines' own space starts down the window. Test runs only.
    @MainActor static var drawnPinTop: CGFloat?

    /// Another space's rows, drawn with the same pieces as this one's so the
    /// two read as one column while they pass — and nothing to press until
    /// it is the one on screen.
    private func preview(_ row: Parked, space: UUID, pill: Namespace.ID) -> some View {
        let pins = row.tabs.filter { $0.pin != nil && !($0.listed && prefs.showsPinRows) }
        let listed = prefs.showsPinRows ? row.tabs.filter { $0.pin != nil && $0.listed } : []
        // In their folders, as on screen, with Folders in pinned rows on.
        let folders = prefs.showsPinFolders ? PinFolders.folders(space) : []
        let lines = folders.isEmpty ? listed.map { PinRowLine.pin($0, depth: 0) }
            : Browser.pinRowLines(listed, folders: folders, showing: row.active)
        let (groups, rest) = row.drawn(groupsOn: prefs.usesTabGroups, splitView: prefs.splitView)
        let cells = pinCells(pins.count)
        return VStack(alignment: .leading, spacing: 0) {
            if !pins.isEmpty {
                VStack(spacing: 0) {
                    PinGrid(cells: cells) {
                        ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                            PinSquare(browser: browser, prefs: prefs, tab: tab, live: tab.id == row.active,
                                      pill: pill, width: cells[index].width, height: cells[index].height,
                                      interactive: false)
                        }
                    }
                }
                .padding(.bottom, 10)
            }
            VStack(spacing: SideBar.gap) {
                ForEach(lines) { line in
                    switch line {
                    case .folder(let folder, let depth):
                        PinFolderHeading(browser: browser, prefs: prefs, folder: folder, depth: depth, compact: icons, interactive: false)
                    case .item(let item, _, let depth):
                        FeedItemRow(browser: browser, prefs: prefs, item: item, depth: depth, compact: icons, interactive: false)
                    case .pin(let tab, let depth):
                        if icons {
                            IconTile(browser: browser, prefs: prefs, tab: tab, live: tab.id == row.active,
                                     pill: pill, close: {}, interactive: false)
                        } else {
                            SideRow(browser: browser, prefs: prefs, tab: tab, live: tab.id == row.active,
                                    pill: pill, close: {}, interactive: false)
                                .padding(.leading, CGFloat(depth) * PinFolderHeading.indent)
                        }
                    }
                }
                // Its groups, folded as they were left (see Parked.drawn).
                ForEach(groups) { drawn in
                    GroupHeading(browser: browser, group: drawn.group, compact: icons)
                        .padding(.leading, icons ? 0 : CGFloat(drawn.depth) * GroupHeading.indent)
                    ForEach(drawn.tabs) { tab in
                        rowItem(tab, tabs: row.tabs, splits: row.splits, activeID: row.active,
                                interactive: false, pill: pill, close: {})
                            .padding(.leading, icons ? 0 : 14 + CGFloat(drawn.depth) * GroupHeading.indent)
                    }
                }
                // Under the groups, as on screen.
                if showsLine(kept: pins.count + listed.count + groups.count, listed: listed.count, loose: rest.filter { !$0.isBlank }.count) {
                    KeepLine(clears: false) {}
                }
                ForEach(rest) { tab in
                    rowItem(tab, tabs: row.tabs, splits: row.splits, activeID: row.active,
                            interactive: false, pill: pill, close: {})
                }
            }
            newTab
        }
        .allowsHitTesting(false)
    }

    /// Where the rows stop and the window's own drag area starts. Added up
    /// from what was drawn rather than measured: a measurement would arrive a
    /// frame late, and for one frame the whole column would drag the window.
    private var rowsEnd: CGFloat {
        let pins = browser.squarePins.count
        let pinBlock = pins == 0 ? 0 : (pinCells(pins).map(\.maxY).max() ?? 0) + 10
        return top + pinBlock + rowsHeight
    }

    /// The pinned rows, the loose tabs and the row that makes another, added
    /// up the same way, with a few points to spare: what decides whether
    /// they scroll.
    private var rowsHeight: CGFloat {
        let displayed = browser.displayedTabs
        let listed = browser.listedPins.count
        let ungrouped = displayed.filter { $0.pin == nil && (!prefs.usesTabGroups || browser.group(of: $0) == nil) }.count
        let listBlock = listedHeight(listed)
            + (showsLine(kept: keptCount, listed: listed, loose: ungrouped) ? KeepLine.height + SideBar.gap : 0)
        let grouped = prefs.usesTabGroups ? browser.shownGroupRows : []
        // Each split occupies one row, with its pages side by side.
        let rows = grouped.reduce(ungrouped) { $0 + $1.members.count }
        let heading = icons ? GroupHeading.compactHeight : GroupHeading.height(prefs)
        // A folded group showing none of its tabs still has its empty stack
        // of them under its heading, and the gap after it.
        let headings = CGFloat(grouped.count) * (heading + SideBar.gap)
            + CGFloat(grouped.filter { $0.members.isEmpty }.count) * SideBar.gap
        let loose = CGFloat(rows) * (rowHeight + SideBar.gap) + headings
        return listBlock + loose + rowHeight + 8
    }

    /// The pinned rows' height: each row, or with pin folders each line,
    /// the gap under it, and one more under them all.
    private func listedHeight(_ listed: Int) -> CGFloat {
        guard browser.showsPinFolderRows else {
            return CGFloat(listed) * (rowHeight + SideBar.gap) + (listed > 0 ? SideBar.gap : 0)
        }
        let heading = PinFolderHeading.height(prefs, compact: icons)
        let lines = browser.pinRowLines()
        let total = lines.reduce(CGFloat(0)) { sum, line in
            if case .folder = line { return sum + heading + SideBar.gap }
            return sum + rowHeight + SideBar.gap
        }
        return total + (lines.isEmpty ? 0 : SideBar.gap)
    }

    @ViewBuilder
    private func rowItem(
        _ tab: Tab,
        tabs: [Tab],
        splits: [TabSplit],
        activeID: Tab.ID?,
        interactive: Bool,
        pill: Namespace.ID,
        close: @escaping () -> Void
    ) -> some View {
        let pair = prefs.splitView ? splits.first(where: { $0.left == tab.id }) : nil
        let pages = pair.map { pair in pair.tabs.compactMap { id in tabs.first { $0.id == id } } } ?? []
        if icons {
            if let pair, pages.count >= 2 {
                IconPair(browser: browser, prefs: prefs, pages: pages,
                         live: activeID.map { pair.contains($0) } ?? false,
                         focusedID: activeID, interactive: interactive, pill: pill)
            } else {
                IconTile(browser: browser, prefs: prefs, tab: tab, live: tab.id == activeID,
                         pill: pill, close: close, interactive: interactive)
            }
        } else if let pair, pages.count >= 2 {
            SplitTabItem(browser: browser, prefs: prefs, pages: pages,
                         width: nil, height: rowHeight,
                         live: activeID.map { pair.contains($0) } ?? false,
                         focusedID: activeID,
                         interactive: interactive, pill: pill)
                .frame(maxWidth: .infinity)
        } else {
            SideRow(browser: browser, prefs: prefs, tab: tab,
                    live: tab.id == activeID, pill: pill, close: close,
                    interactive: interactive)
                .modifier(RowSplitPreview(browser: browser, tab: tab, height: rowHeight, size: prefs.sideTitle))
        }
    }

    /// What a row in one of the column's lists is drawn from, outside what
    /// it watches itself (see RowSlot): built from the same inputs as the
    /// row (rowItem), so the two can't disagree.
    private func rowKey(_ tab: Tab, index: Int, steps: [CGFloat], faded: Bool, inset: CGFloat = 0,
                        pinned: Bool = false, squares: Int = 0) -> RowKey {
        let pair = pinned || !prefs.splitView ? nil : browser.split(for: tab)
        let isRep = pair?.left == tab.id
        let pages = isRep ? (pair?.tabs.compactMap { id in browser.tabs.first { $0.id == id } } ?? []) : []
        let editing = browser.editingTab == tab.id && (browser.renamingTab || !browser.addressBarUp)
        return RowKey(
            tab: ObjectIdentifier(tab), index: index, count: steps.count, faded: faded,
            pages: pages.map(ObjectIdentifier.init),
            icons: icons, height: rowHeight, size: prefs.sideTitle, inset: inset,
            grouping: prefs.usesTabGroups, pinned: pinned, squares: squares, pill: pill,
            editing: editing, selected: browser.selectedTabIDs.contains(tab.id),
            pickedAmongOthers: browser.isPickedAmongOthers(tab),
            peek: browser.peekFrom == tab.id ? browser.peekTab.map(ObjectIdentifier.init) : nil,
            refusals: editing ? browser.refusals : 0,
            putsAway: browser.putsAway(tab),
            grouped: prefs.usesTabGroups && browser.group(of: tab) != nil)
    }

    /// Conservative visibility check for a row in the vertical ScrollView:
    /// returns true only when we can prove the row lies completely inside the
    /// enclosing NSScrollView's visible rect. Zero allocations on the common
    /// ungrouped path.
    private func isRowVisible(_ id: Tab.ID) -> Bool {
        guard (!prefs.usesTabGroups || browser.tabGroups.isEmpty), !browser.showsPinFolderRows,
              let scrollView = scrollPort.scrollView,
              let doc = scrollView.documentView else { return false }
        let visible = scrollView.documentVisibleRect
        guard visible.height > 0 else { return false }
        let step = rowHeight + SideBar.gap
        var squareCount = 0
        var listedCount = 0
        var looseCount = 0
        var nonBlankLoose = 0
        var listedIndex: Int?
        var looseIndex: Int?
        let splitOn = prefs.splitView && !browser.splits.isEmpty
        for tab in browser.tabs {
            if splitOn, !browser.standsInRow(tab) { continue }
            if tab.pin != nil {
                if prefs.showsPinRows && tab.listed {
                    if tab.id == id { listedIndex = listedCount }
                    listedCount += 1
                } else {
                    squareCount += 1
                }
            } else {
                if tab.id == id { looseIndex = looseCount }
                looseCount += 1
                if !tab.isBlank { nonBlankLoose += 1 }
            }
        }
        let listBlock = listedCount == 0 ? 0 : CGFloat(listedCount) * step + SideBar.gap
        let kept = squareCount + listedCount
        let lineBlock: CGFloat = showsLine(kept: kept, listed: listedCount, loose: nonBlankLoose) ? 21 : 0
        let expectedHeight = listBlock + lineBlock + CGFloat(looseCount) * step + rowHeight
        guard abs(doc.bounds.height - expectedHeight) <= step * 1.5 else { return false }
        let y: CGFloat
        if let idx = listedIndex {
            y = CGFloat(idx) * step
        } else if let idx = looseIndex {
            y = listBlock + lineBlock + CGFloat(idx) * step
        } else {
            return false
        }
        guard y + rowHeight <= doc.bounds.height + 1 else { return false }
        let top = doc.isFlipped ? y : doc.bounds.height - y - rowHeight
        let bottom = top + rowHeight
        return top >= visible.minY - 1 && bottom <= visible.maxY + 1
    }

    /// Each row's place down the column, the gap under it included: a
    /// split is one line too, its pages side by side (see Carried).
    private func steps(_ rows: [Tab]) -> [CGFloat] {
        rows.map { _ in rowHeight + SideBar.gap }
    }

    // MARK: - the pinned squares

    private var pinnedTabs: [Tab] { browser.squarePins }
    private var looseTabs: [Tab] {
        browser.displayedTabs.filter { $0.pin == nil && (!prefs.usesTabGroups || browser.group(of: $0) == nil) }
    }

    /// The line between what is kept and what comes and goes, with the
    /// pinned rows on: over the tabs Clear would close, or under rows with
    /// nothing below them yet. Not with the rows off, nor with nothing on
    /// either side of it: nothing kept above it either — no pin of this
    /// space, square or row, and no group — until the first is pinned
    /// (idea 444), as the row across the top has it (TabBar.showsPinLine).
    /// `loose`: the tabs under it that hold a page. Over nothing but the
    /// empty tab a window starts with, it was a line with nothing to keep
    /// apart (Drice, 18 Nov 2026).
    private func showsLine(kept: Int, listed: Int, loose: Int) -> Bool {
        prefs.showsPinRows && kept > 0 && listed + loose > 0
    }

    /// What stands above the line in this space: its pins and its groups.
    private var keptCount: Int {
        browser.squarePins.count + browser.listedPins.count + (prefs.usesTabGroups ? browser.tabGroups.count : 0)
    }

    /// How many squares go in each row: at most four — fewer only when the
    /// column is too narrow for four of the classic width — and as even as
    /// they go, the fuller rows first. Five are three and two, seven four
    /// and three, nine three, three and three, ten four, three and three.
    /// Up to three stay the one row of three places they always were, with
    /// a place or two empty rather than a lonely button the column's width.
    static func pinRows(_ count: Int, most: Int) -> [Int] {
        guard count > 0 else { return [] }
        let most = max(1, most)
        let rows = (count + most - 1) / most
        let base = count / rows
        let extra = count % rows
        return (0..<rows).map { $0 < extra ? base + 1 : base }
    }

    /// Where each square goes, in the order of the row. Each row splits the
    /// column's width between its own squares — the row fills edge to edge,
    /// not each cell on its own — and every row is as tall as the narrowest
    /// cell allows, never taller than the classic square: past that a cell
    /// turns into a wide, short button rather than a bigger icon.
    private func pinCells(_ count: Int) -> [CGRect] {
        let room = width - 20
        let gap = SideBar.pinGap
        let fits = Int((room + gap) / (SideBar.square + gap))
        let rows = SideBar.pinRows(count, most: min(4, max(1, fits)))
        // A row of fewer than three keeps three places.
        let slots = rows.map { rows.count == 1 ? max($0, min(3, fits)) : $0 }
        let widths = slots.map { max(20, (room - CGFloat($0 - 1) * gap) / CGFloat($0)) }
        // Roomy: taller squares, as Arc's are; their width is the row's.
        let tall = prefs.roomyTabs ? 44 : SideBar.square
        let height = min(tall, widths.min() ?? tall)
        var cells: [CGRect] = []
        for (row, n) in rows.enumerated() {
            for col in 0..<n {
                cells.append(CGRect(x: CGFloat(col) * (widths[row] + gap),
                                    y: CGFloat(row) * (height + gap),
                                    width: widths[row], height: height))
            }
        }
        return cells
    }

    /// The grid itself: fixed-size cells, left-aligned, so a half-empty last
    /// row holds its ground rather than stretching to fill it.
    private var pinned: some View {
        let tabs = pinnedTabs
        // A tab carried over the grid: one cell more, and the one it
        // would take left open for it.
        let ghost = ghostSquare
        let all = pinCells(tabs.count + (ghost == nil ? 0 : 1))
        let cells = ghost.map { open in all.indices.filter { $0 != open }.map { all[$0] } } ?? all
        let placed = cells + (ghost.map { [all[$0]] } ?? [])
        // Measured in the grid's own space, not the square's: a square that
        // has just been moved to a new cell would otherwise report the drag
        // from where it now is, the target would jump back, and the square
        // would shuttle between two cells for as long as the finger stayed.
        return VStack(spacing: 0) { PinGrid(cells: placed) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { index, tab in
                PinSquare(
                    browser: browser,
                    prefs: prefs,
                    tab: tab,
                    live: false,
                    pill: pill,
                    width: cells[index].width,
                    height: cells[index].height
                )
                // The hand's travel is the square's own, as a row's is
                // (Carried): a move redraws the one square being carried,
                // not the column (idea 31).
                .modifier(PinCarried(index: index, cells: cells,
                                     cross: { cross(tab, $0, from: .pins) },
                                     land: { land(tab, $0) }) { browser.move(tab, to: $0) })
            }
            if let ghost, let tab = crossingTab {
                PinGhost(tab: tab, width: all[ghost].width, height: all[ghost].height)
            }
        } }
        .coordinateSpace(name: "pins")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.grid = $0 }
    }

    // MARK: - the rows

    /// The pins kept as rows, under the squares: Arc's pinned list. Each is
    /// a row like any other to look at, carried only among its own kind.
    @ViewBuilder
    private var listed: some View {
        if browser.showsPinFolderRows { foldered } else { flatListed }
    }

    /// The pinned rows in their folders (see PinFolders.swift): each
    /// folder's heading, then what it holds, set in. A row carried among
    /// them goes where it is let go — into the folder whose heading it is
    /// over, or beside the row it is over — rather than moving along as it
    /// goes; a mark shows where.
    private var foldered: some View {
        let lines = browser.pinRowLines()
        if Store.testing { SideBar.drawnPinLines = lines.map(\.described) }
        let heading = PinFolderHeading.height(prefs, compact: icons)
        let lineSteps = lines.map { line -> CGFloat in
            if case .folder = line { return heading + SideBar.gap }
            return rowHeight + SideBar.gap
        }
        pinSpans.note(zip(lines, lineSteps).map { FoldSpans.Line(id: $0.id, step: $1) },
                      folded: Set(browser.pinFolders.filter(\.collapsed).map(\.id)))
        let drop = folderDrop
        let move = folderMove
        let moveMark = Self.folderMoveMark(move, lines: lines)
        return VStack(spacing: SideBar.gap) {
            ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                Group {
                switch line {
                case .folder(let folder, let depth):
                    PinFolderHeading(browser: browser, prefs: prefs, folder: folder, depth: depth, compact: icons,
                                     target: (drop?.folder == folder.id && drop?.anchor == nil)
                                        || (move != nil && move?.parent == folder.id && move?.before == nil))
                        .overlay(alignment: moveMark?.after == true ? .bottom : .top) {
                            if let moveMark, moveMark.id == folder.id {
                                PinFolderMark().offset(y: (moveMark.after ? 1 : -1) * (SideBar.gap / 2 + 1))
                            }
                        }
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("listed")) }) { [pinLineFrames] in
                            pinLineFrames.rects[folder.id] = $0
                            if Store.testing { SideBar.drawnPinFrames[folder.id] = $0 }
                        }
                        // Carried by its heading, as a pinned row is, and put
                        // down where let go: into a folder, out of one, or
                        // before another (PinTree.folderPlace).
                        .modifier(Carried(index: index, steps: lineSteps, vertical: true, space: "listed",
                                          cross: { folderMoveCross(folder, $0) },
                                          land: { folderMoveLand(folder, $0) }, scrollPort: scrollPort) { _ in })
                case .item(let item, _, let depth):
                    // A live folder's post: opened, never carried.
                    FeedItemRow(browser: browser, prefs: prefs, item: item, depth: depth, compact: icons)
                        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("listed")) }) { [pinLineFrames] in
                            pinLineFrames.rects[item.id] = $0
                        }
                case .pin(let tab, let depth):
                    Group {
                        if icons {
                            IconTile(browser: browser, prefs: prefs, tab: tab,
                                     live: false, pill: pill,
                                     close: { browser.close(tab) })
                        } else {
                            SideRow(browser: browser, prefs: prefs, tab: tab,
                                    live: false, pill: pill,
                                    close: { browser.close(tab) })
                                .padding(.leading, CGFloat(depth) * PinFolderHeading.indent)
                        }
                    }
                    .overlay(alignment: drop?.after == true ? .bottom : .top) {
                        if let drop, drop.anchor == tab.id {
                            PinFolderMark().offset(y: (drop.after ? 1 : -1) * (SideBar.gap / 2 + 1))
                        }
                    }
                    .overlay(alignment: moveMark?.after == true ? .bottom : .top) {
                        if let moveMark, moveMark.id == tab.id {
                            PinFolderMark().offset(y: (moveMark.after ? 1 : -1) * (SideBar.gap / 2 + 1))
                        }
                    }
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("listed")) }) { [pinLineFrames] in
                        pinLineFrames.rects[tab.id] = $0
                        if Store.testing { SideBar.drawnPinFrames[tab.id] = $0 }
                    }
                    // Carried as rows are, but put down only where let go:
                    // its place among the lines is no place in the row.
                    .modifier(Carried(index: index, steps: lineSteps, vertical: true,
                                      space: "listed",
                                      cross: { folderCross(tab, $0) },
                                      land: { folderLand(tab, $0) }, faded: crossing?.tab == tab.id,
                                      scrollPort: scrollPort) { _ in })
                }
                }
                .transition(.fold(line.id, in: pinSpans))
            }
        }
        .coordinateSpace(name: "listed")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.listed = $0 }
        .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { if Store.testing { SideBar.drawnPinTop = $0 } }
        .padding(.bottom, lines.isEmpty ? 0 : SideBar.gap)
    }

    /// Where a pin let go at `y` in the rows' own space would go.
    private func folderPlace(for id: UUID, y: CGFloat) -> PinTree.Place? {
        let measured = measuredPinLines()
        return PinTree.place(y: y, lines: measured.lines, folders: measured.folders, carrying: id)
    }

    /// The pin folders' lines as measured, for where something let go
    /// among them goes.
    private func measuredPinLines() -> (lines: [(line: PinTree.Line, frame: CGRect)], folders: [UUID: UUID?]) {
        let lines = browser.pinRowLines()
        let measured = lines.compactMap { line -> (line: PinTree.Line, frame: CGRect)? in
            guard let rect = pinLineFrames.rects[line.id] else { return nil }
            switch line {
            case .folder(let folder, let depth): return (.folder(folder, depth: depth), rect)
            case .pin(let tab, let depth): return (.pin(tab.id, depth: depth), rect)
            case .item(let item, let folder, let depth): return (.item(item, folder: folder, depth: depth), rect)
            }
        }
        var folders: [UUID: UUID?] = [:]
        for line in lines { if case .pin(let tab, _) = line { folders[tab.id] = tab.everywhere ? nil : tab.pinFolder } }
        return (measured, folders)
    }

    /// Where the mark for a carried folder goes: over the folder it would
    /// go before; going last at the top, over the first pin there, or under
    /// the last line. Into a folder, that folder's heading is lit instead.
    static func folderMoveMark(_ place: PinTree.FolderPlace?, lines: [PinRowLine]) -> (id: UUID, after: Bool)? {
        guard let place else { return nil }
        if let before = place.before { return (before, false) }
        guard place.parent == nil else { return nil }
        if let top = lines.first(where: { if case .pin(_, 0) = $0 { return true }; return false }) { return (top.id, false) }
        return lines.last.map { ($0.id, true) }
    }

    /// A folder carried by its heading: the place it would go. It stays
    /// among the pinned rows, so no other block takes it.
    private func folderMoveCross(_ folder: PinFolder, _ point: CGPoint) -> Bool {
        let measured = measuredPinLines()
        let place = PinTree.folderPlace(y: point.y, lines: measured.lines, folders: browser.pinFolders,
                                        pinFolder: measured.folders, carrying: folder.id)
        if folderMove != place { withAnimation(Motion.settle) { folderMove = place } }
        return true
    }

    private func folderMoveLand(_ folder: PinFolder, _ point: CGPoint?) -> Bool {
        let place = folderMove
        if folderMove != nil { withAnimation(Motion.settle) { folderMove = nil } }
        guard point != nil, let place else { return true }
        withAnimation(Motion.settle) { browser.movePinFolder(folder.id, to: place) }
        return true
    }

    private func showFolderDrop(_ place: PinTree.Place?) {
        if folderDrop != place { withAnimation(Motion.settle) { folderDrop = place } }
    }

    /// A pinned row carried among the folders: over another block, that
    /// block's; here, the place it would go.
    private func folderCross(_ tab: Tab, _ point: CGPoint) -> Bool {
        if cross(tab, point, from: .listed) {
            showFolderDrop(nil)
            return true
        }
        showFolderDrop(browser.takesFolder(tab) ? folderPlace(for: tab.id, y: point.y) : nil)
        return false
    }

    private func folderLand(_ tab: Tab, _ point: CGPoint?) -> Bool {
        let place = folderDrop
        showFolderDrop(nil)
        if land(tab, point) { return true }
        guard point != nil, let place else { return false }
        withAnimation(Motion.settle) { browser.movePin(tab, to: place) }
        return true
    }

    /// The pinned rows as they always were, with no folder to draw.
    private var flatListed: some View {
        let pins = browser.listedPins
        let squares = browser.squarePins.count
        let ghost: Int? = if case .listed(let at)? = crossing?.target { at } else { nil }
        let pinSteps = steps(pins)
        return VStack(spacing: SideBar.gap) {
            ForEach(Array(pins.enumerated()), id: \.element.id) { index, tab in
                if ghost == index, let carried = crossingTab {
                    RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
                }
                RowSlot(key: rowKey(tab, index: index, steps: pinSteps, faded: crossing?.tab == tab.id,
                                    pinned: true, squares: squares)) {
                Group {
                    if icons {
                        IconTile(browser: browser, prefs: prefs, tab: tab,
                                 live: false, pill: pill,
                                 close: { browser.close(tab) })
                    } else {
                        SideRow(browser: browser, prefs: prefs, tab: tab,
                                live: false, pill: pill,
                                close: { browser.close(tab) })
                    }
                }
                    .modifier(Carried(index: index, steps: pinSteps, vertical: true,
                                      space: "listed",
                                      cross: { cross(tab, $0, from: .listed) },
                                      land: { land(tab, $0) }, faded: crossing?.tab == tab.id,
                                      scrollPort: scrollPort) {
                        browser.moveDisplayedTab(tab, to: $0 + squares)
                    })
                }
            }
            if let ghost, ghost >= pins.count, let carried = crossingTab {
                RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
            }
        }
        .coordinateSpace(name: "listed")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.listed = $0 }
        .padding(.bottom, pins.isEmpty && ghost == nil ? 0 : SideBar.gap)
    }

    private var loose: some View {
        VStack(spacing: SideBar.gap) {
            if prefs.usesTabGroups {
                let heading = (icons ? GroupHeading.compactHeight : GroupHeading.height(prefs)) + SideBar.gap
                let groups = notedGroups(heading: heading)
                ForEach(groups, id: \.group.id) { shown in
                    GroupHeading(browser: browser, group: shown.group, dragSpace: "rows", compact: icons)
                        .padding(.leading, icons ? 0 : CGFloat(shown.depth) * GroupHeading.indent)
                        .transition(.fold(shown.group.id, in: groupSpans))
                    // A group inside a folded one goes with its rows whole.
                    groupRows(shown.group, members: shown.members, depth: shown.depth)
                        .transition(.fold(shown.group.id, lead: heading, in: groupSpans))
                }
            }
            // See the grid: the drag is measured in the column's space, not
            // the row's, so a row that has just moved keeps its bearings.
            // Worked out once, not by every row: each look walks the whole
            // row, and 300 rows asking made redrawing the column quadratic.
            let loose = looseTabs
            // Under the groups: Clear keeps them, as it keeps the pins, so
            // everything above the line is what stays.
            if showsLine(kept: keptCount, listed: browser.listedPins.count, loose: loose.filter { !$0.isBlank }.count) {
                KeepLine(clears: !loose.isEmpty) { browser.clearTabs() }
            }
            let ghost: Int? = if case .loose(let at)? = crossing?.target { at } else { nil }
            // In a stack of their own, measured, for where a pin carried
            // among them would land.
            if !loose.isEmpty || ghost != nil {
                let looseSteps = steps(loose)
                Group {
                    if !fits && loose.count > 40 {
                        // Materialize only visible rows when the column scrolls
                        // with many loose tabs so 60–300 tabs cost O(visible rows)
                        // in SwiftUI and AppKit.
                        LazyVStack(spacing: SideBar.gap) {
                            looseList(loose, steps: looseSteps, ghost: ghost)
                        }
                    } else {
                        VStack(spacing: SideBar.gap) {
                            looseList(loose, steps: looseSteps, ghost: ghost)
                        }
                    }
                }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.loose = $0 }
            }
        }
        .coordinateSpace(name: "rows")
        .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("column")) }) { [frames] in frames.rows = $0 }
        .onPreferenceChange(GroupDropFrames.self) { groupFrames = $0 }
    }

    @ViewBuilder
    private func looseList(_ loose: [Tab], steps looseSteps: [CGFloat], ghost: Int?) -> some View {
        ForEach(Array(loose.enumerated()), id: \.element.id) { index, tab in
            if ghost == index, let carried = crossingTab {
                RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
            }
            RowSlot(key: rowKey(tab, index: index, steps: looseSteps, faded: crossing?.tab == tab.id)) {
                rowItem(tab, tabs: browser.tabs, splits: browser.splits,
                        activeID: nil, interactive: true, pill: pill,
                        close: { browser.closeTab(tab) })
                // Positions here are among the loose rows; the pinned block
                // sits in front of them in the real list.
                .modifier(Carried(index: index, steps: looseSteps, vertical: true,
                                  space: "rows", onDropTab: { source, point in drop(source, at: point) },
                                  groupDestination: { source, point in destination(source, at: point) },
                                  loose: prefs.usesTabGroups ? looseFrames : nil,
                                  outside: { browser.dragOut(tab) }, browser: browser, tab: tab,
                                  cross: { cross(tab, $0, from: .rows) },
                                  land: { land(tab, $0) }, faded: crossing?.tab == tab.id,
                                  scrollPort: scrollPort) {
                    if prefs.usesTabGroups {
                        browser.move(tab, within: nil, to: $0)
                    } else {
                        browser.moveDisplayedTab(tab, to: $0 + browser.pinnedCount)
                    }
                })
            }
        }
        if let ghost, ghost >= loose.count, let carried = crossingTab {
            RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
        }
    }

    private func destination(_ tab: Tab, at point: CGPoint) -> GroupDropTarget? {
        guard prefs.usesTabGroups, tab.pin == nil else { return nil }
        return GroupDropFrames.resolve(point, frames: groupFrames, groups: browser.tabGroups,
                                       excluding: tab.id, vertical: true)
    }

    private func drop(_ tab: Tab, at point: CGPoint) {
        if let target = destination(tab, at: point) {
            browser.move(tab, toGroup: target)
        } else if let out = leaving(tab, at: point) {
            browser.move(tab, outOfGroupBefore: out.before)
        }
    }

    private func leaving(_ tab: Tab, at point: CGPoint) -> LooseDrop? {
        guard prefs.usesTabGroups, tab.pin == nil else { return nil }
        let loose = Set(looseTabs.map(\.id))
        return GroupDropFrames.leaving(point, frames: groupFrames, loose: looseFrames.rects.filter { loose.contains($0.key) },
                                       groups: browser.tabGroups, source: tab.id, vertical: true)
    }

    /// The groups' rows, their lines noted for a fold (FoldSpans).
    private func notedGroups(heading: CGFloat) -> [Browser.GroupRow] {
        let rows = browser.shownGroupRows
        groupSpans.note(rows.flatMap { row in
            [FoldSpans.Line(id: row.group.id, step: heading)]
                + zip(row.members, steps(row.members)).map { FoldSpans.Line(id: $0.id, step: $1) }
        }, folded: Set(browser.tabGroups.filter(\.collapsed).map(\.id)))
        return rows
    }

    private func groupRows(_ group: TabGroup, members: [Tab], depth: Int) -> some View {
        let inset = icons ? 0 : 14 + CGFloat(depth) * GroupHeading.indent
        let memberSteps = steps(members)
        return VStack(spacing: SideBar.gap) {
            ForEach(Array(members.enumerated()), id: \.element.id) { index, tab in
                RowSlot(key: rowKey(tab, index: index, steps: memberSteps, faded: crossing?.tab == tab.id, inset: inset)) {
                rowItem(tab, tabs: browser.tabs, splits: browser.splits,
                        activeID: nil, interactive: true, pill: pill,
                        close: { browser.closeTab(tab) })
                    .padding(.leading, inset)
                    .modifier(Carried(index: index, steps: memberSteps, vertical: true,
                                      space: "rows", onDropTab: { source, point in drop(source, at: point) },
                                      groupDestination: { source, point in destination(source, at: point) },
                                      outside: { browser.dragOut(tab) }, browser: browser, tab: tab,
                                      cross: { cross(tab, $0, from: .rows) },
                                      land: { land(tab, $0) }, faded: crossing?.tab == tab.id,
                                      scrollPort: scrollPort) {
                        browser.move(tab, within: group.id, to: $0)
                    })
                }
                .transition(.fold(tab.id, in: groupSpans))
            }
            // A pin carried over its heading goes in at the end.
            if crossing?.target == .group(group.id), let carried = crossingTab {
                RowGhost(tab: carried, height: rowHeight, size: prefs.sideTitle)
                    .padding(.leading, inset)
            }
        }
        // With icons only, the group's tiles held by a thin bracket in the
        // margin, rather than set in under a name. An agent's tabs, set in
        // under its name, hang on a thread of its colours.
        .overlay(alignment: .leading) {
            if icons && !members.isEmpty { IconGroupBracket(folded: group.collapsed).offset(x: -6) }
            else if group.agent != nil && !members.isEmpty { AgentThread().padding(.leading, 6) }
        }
    }

    // MARK: - carried between the pins and the tabs

    /// The block a carried tab's point is measured in.
    private enum From { case pins, listed, rows }

    /// The place open in the grid, while a tab is carried over it.
    private var ghostSquare: Int? {
        if case .squares(let at)? = crossing?.target { return at }
        return nil
    }

    /// The tab being carried across, while it is.
    private var crossingTab: Tab? {
        crossing.flatMap { crossing in browser.tabs.first { $0.id == crossing.tab } }
    }

    /// A square being carried out over the rows.
    private var carriedPin: Bool {
        guard let crossing, ghostSquare == nil else { return false }
        return browser.tabs.first { $0.id == crossing.tab }.map { $0.pin != nil && !($0.listed && prefs.showsPinRows) } ?? false
    }

    private func columnPoint(_ point: CGPoint, from: From) -> CGPoint {
        let origin: CGPoint
        switch from {
        case .pins: origin = frames.grid?.origin ?? .zero
        case .listed: origin = frames.listed?.origin ?? .zero
        case .rows: origin = frames.rows.origin
        }
        return CGPoint(x: point.x + origin.x, y: point.y + origin.y)
    }

    /// Where `tab` would land with the hand at `point` (the column's
    /// space): nil over its own block, where it moves as it always did, or
    /// over one that won't take it — a pair, a private tab.
    private func target(for tab: Tab, at point: CGPoint) -> PinDrop.Target? {
        let squares = browser.squarePins.filter { $0.id != tab.id }
        let gridShown = !squares.isEmpty || ghostSquare != nil
        let rowsOn = prefs.showsPinRows
        let listedShown = rowsOn && (!browser.listedPins.isEmpty || isListedGhost || browser.showsPinFolderRows)
        let zone = PinDrop.zone(point, width: width - 20,
                                gridBottom: gridShown ? frames.grid?.maxY : nil,
                                listed: listedShown ? frames.listed : nil)
        switch zone {
        case .none:
            return nil
        case .squares:
            let takes = tab.pin == nil ? browser.pinsByDrag(tab) : (rowsOn && tab.listed)
            guard takes else { return nil }
            let origin = gridShown ? frames.grid?.origin ?? .zero : .zero
            let slot = PinDrop.gridSlot(CGPoint(x: point.x - origin.x, y: point.y - origin.y),
                                        cells: pinCells(squares.count + 1))
            return .squares(browser.pinSlot(tab, listed: false, proposed: slot))
        case .listed:
            let takes = tab.pin == nil ? browser.pinsByDrag(tab) : !tab.listed
            guard takes, let listed = frames.listed else { return nil }
            let rows = browser.listedPins.filter { $0.id != tab.id }
            let ghost: (Int, CGFloat)? = if case .listed(let at)? = crossing?.target { (at, rowHeight) } else { nil }
            let slot = PinDrop.rowSlot(y: point.y - listed.minY, heights: rows.map { _ in rowHeight },
                                       gap: SideBar.gap, ghost: ghost)
            return .listed(browser.pinSlot(tab, listed: true, proposed: slot))
        case .loose:
            guard tab.pin != nil else { return nil }
            let inRows = CGPoint(x: point.x - frames.rows.minX, y: point.y - frames.rows.minY)
            if prefs.usesTabGroups, let id = groupFrames.values.first(where: { $0.rect.contains(inRows) })?.group {
                return .group(id)
            }
            let loose = looseTabs
            guard !loose.isEmpty, let top = frames.loose?.minY else { return .loose(0) }
            let ghost: (Int, CGFloat)? = if case .loose(let at)? = crossing?.target { (at, rowHeight) } else { nil }
            let heights = loose.map { _ in rowHeight }
            return .loose(PinDrop.rowSlot(y: point.y - top, heights: heights, gap: SideBar.gap, ghost: ghost))
        }
    }

    private var isListedGhost: Bool {
        if case .listed? = crossing?.target { return true }
        return false
    }

    /// The hand moved: the block it is over shows where the tab would
    /// land, and says so once, by touch, as it starts to. True while it does.
    private func cross(_ tab: Tab, _ point: CGPoint, from: From) -> Bool {
        let at = columnPoint(point, from: from)
        let now = target(for: tab, at: at)
            .map { PinDrop.Crossing(tab: tab.id, target: $0) }
        // Coming into the rows from the squares or the tabs, with folders:
        // the place among them, as a row carried there has it.
        if from != .listed, browser.showsPinFolderRows {
            if case .listed? = now?.target {
                showFolderDrop(folderPlace(for: tab.id, y: at.y - (frames.listed?.minY ?? 0)))
            } else {
                showFolderDrop(nil)
            }
        }
        if now != crossing {
            if crossing == nil, now != nil {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            withAnimation(Motion.settle) { crossing = now }
        }
        return now != nil
    }

    /// Let go (nil: called off). Where it was shown it would land is where
    /// it lands; true when that was across the line.
    private func land(_ tab: Tab, _ point: CGPoint?) -> Bool {
        let shown = crossing?.tab == tab.id ? crossing?.target : nil
        guard point != nil, let shown else {
            if crossing != nil { withAnimation(Motion.settle) { crossing = nil } }
            if folderDrop != nil, crossing == nil { showFolderDrop(nil) }
            return false
        }
        withAnimation(Motion.settle) {
            crossing = nil
            switch shown {
            case .squares(let at): browser.pinDropped(tab, listed: false, at: at)
            case .listed(let at):
                if browser.pinDropped(tab, listed: true, at: at), browser.showsPinFolderRows {
                    if let place = folderDrop { browser.movePin(tab, to: place) } else { browser.arrangePinFolders() }
                }
            case .loose(let at): browser.unpinDropped(tab, at: at)
            case .group(let id): browser.unpinDropped(tab, at: 0, group: id)
            }
        }
        // The mark among the pinned rows goes with the drop it showed: a tab
        // let go there from the tabs left it standing until the next carry
        // moved it (#1245).
        showFolderDrop(nil)
        return true
    }

    /// The pinned rows, the loose tabs and the row that makes another,
    /// which scroll as one.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            listed
            loose
            newTab
        }
    }

    /// The foot's door and its margin beneath; with icons only, its doors
    /// one above the other.
    private var footHeight: CGFloat {
        icons ? CGFloat(SideFoot.doors(prefs, browser.fetches, hanging: browser.downloadsHanging, puzzle: !browser.addressBarUp)) * 28 + 8
            : SideFoot.door(prefs) + 10
    }
    /// Between what plays in another tab and the foot's doors.
    private static let playerGap: CGFloat = 4
    /// The agent's quiet line at the column's foot.
    /// An agent's pill is showing in this window (AgentControl).

    @ViewBuilder
    private var newTab: some View {
        if icons {
            Quiet(icon: "plus", title: "", height: rowHeight, size: prefs.sideTitle, centred: true) { browser.launch() }
                .help("New Tab   ⌘T")
                // The column's menu on a right-click, as round it.
                .overlay { RightClick(menu: columnMenu) }
                .padding(.top, SideBar.gap)
        } else {
            Quiet(icon: "plus", title: "New tab", height: rowHeight, size: prefs.sideTitle) { browser.launch() }
                .overlay { RightClick(menu: columnMenu) }
                .padding(.top, SideBar.gap)
        }
    }

    /// One small door at the bottom: the settings.
    private var foot: some View {
        SideFoot(browser: browser, prefs: prefs, fetches: browser.fetches, vertical: icons, width: width)
    }

}

/// The row at the bottom of the column. Never wider than the column: wider,
/// the column took its width, and centred in its own frame it slid half the
/// overflow off each side (#535). The space's door, the puzzle, bookmarks and
/// downloads stay put; the pinned extensions that don't fit give way, from
/// the last, and are still in the puzzle's list.
struct SideFoot: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var fetches: Fetches
    /// The column of icons: one above the other, centred, no pinned
    /// extensions (their list is still the puzzle's).
    var vertical = false
    /// The column's width, as it is drawn.
    let width: CGFloat

    var body: some View {
        if vertical {
            VStack(spacing: 2) {
                FetchDoor(browser: browser, fetches: fetches, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing)
                if !browser.addressBarUp {
                    ExtensionSlot(browser: browser, edge: prefs.sidePosition == .right ? .leading : .trailing, room: 0)
                }
                BookmarkDoor(browser: browser, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing)
                if prefs.usesSpaces { SpaceDot(browser: browser) }
                if Profiles.shared.several { ProfileBadge(browser: browser) }
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
        } else {
            // As Arc's: the doors at the left, every space across the
            // middle, the one you're in lit, and + for another at the right.
            // With more spaces than fit, the one space's door, as before.
            HStack(spacing: 2) {
                if Profiles.shared.several { ProfileBadge(browser: browser) }
                if prefs.usesSpaces, !spacesInRow { SpaceDot(browser: browser) }
                // At the address bar's far end while it is up.
                if !browser.addressBarUp {
                    ExtensionSlot(browser: browser, edge: .trailing, room: room, side: side)
                }
                // The Library, where the bookmarks are too (Library.swift);
                // without one, the bookmarks themselves. Up from the foot,
                // the arrow under it straight down to the button: opened out
                // to the side, the arrow fell at the popover's corner and bent.
                if Library.available(browser) {
                    Door(icon: "books.vertical", on: browser.libraryShown, help: "Library") { browser.toggleLibrary() }
                } else {
                    BookmarkDoor(browser: browser, arrowEdge: .top, floats: true)
                }
                // Only while a download is running, and a moment after; the
                // cards over the foot show how it is going.
                FetchDoor(browser: browser, fetches: fetches, arrowEdge: prefs.sidePosition == .right ? .leading : .trailing,
                          quiet: true)
                Spacer(minLength: 0)
                if spacesInRow {
                    SpaceRow(browser: browser, side: side)
                    Spacer(minLength: 0)
                    Door(icon: "plus", on: browser.makingSpace, help: "New Space") {
                        if !browser.makingSpace { browser.askForSpace() }
                    }
                }
            }
            .environment(\.footDoor, side)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    /// The foot's square for these settings: 30 points with Roomy.
    @MainActor static func door(_ prefs: Preferences) -> CGFloat { prefs.roomyTabs ? 30 : 26 }
    private var side: CGFloat { SideFoot.door(prefs) }

    /// The doors that stay whatever happens: bookmarks, the puzzle without
    /// the address bar, a profile's badge, downloads while they show.
    private var fixed: Int {
        var kept = browser.addressBarUp ? 1 : 2
        if Profiles.shared.several { kept += 1 }
        if FetchDoor.shows(fetches, prefs, hanging: browser.downloadsHanging) { kept += 1 }
        return kept
    }
    /// How many squares fit across the foot.
    private var capacity: Int { Int(((width - 2 * 10 + 2) / (side + 2)).rounded(.down)) }
    /// Every space in a row, when they fit beside + and the doors that
    /// stay, with a little air either side to keep the row its own. A
    /// space's place in the row is narrower than a door, as in Arc's.
    private var spacesInRow: Bool {
        guard prefs.usesSpaces else { return false }
        let free = width - 2 * 10 - CGFloat(fixed + 1) * (side + 2) - 12
        return CGFloat(browser.everySpace.count) * SpaceRow.slot(side) <= free
    }

    /// How many doors the foot has, stacked: what the rows stop short of.
    @MainActor static func doors(_ prefs: Preferences, _ fetches: Fetches, hanging: Bool = false, puzzle: Bool = true) -> Int {
        var kept = puzzle ? 2 : 1  // the puzzle and bookmarks
        if prefs.usesSpaces { kept += 1 }
        if Profiles.shared.several { kept += 1 }
        if FetchDoor.shows(fetches, prefs, hanging: hanging) { kept += 1 }
        return kept
    }

    /// How many pinned extensions fit beside the doors that stay and the
    /// spaces: a row of them and +, or the one space's door.
    private var room: Int {
        let row = (CGFloat(browser.everySpace.count) * SpaceRow.slot(side) + 12) / (side + 2)
        let spaces = !prefs.usesSpaces ? 0 : spacesInRow ? Int(row.rounded(.up)) + 1 : 1
        return max(0, capacity - fixed - spaces)
    }
}

/// The pinned squares' grid, every cell laid out at once. A lazy grid makes
/// its cells only once the column is on screen, where the column's slide
/// can't take them along: folded with ⌘S and brought back, the squares stood
/// in place while the column came in beneath them. A dozen squares need no
/// laziness.
private struct PinGrid: Layout {
    /// Each square's place, worked out by the column (see pinCells).
    let cells: [CGRect]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: cells.map(\.maxX).max() ?? 0, height: cells.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() where cells.indices.contains(index) {
            let cell = cells[index]
            subview.place(
                at: CGPoint(x: bounds.minX + cell.minX, y: bounds.minY + cell.minY),
                proposal: ProposedViewSize(width: cell.width, height: cell.height)
            )
        }
    }
}

/// A pinned tab as a cell in the block at the top of the column — as wide as
/// its row asks for, but never taller than the classic square, so a row with
/// room to spare turns into a wide, short button rather than a bigger icon.
private struct PinSquare: View, Equatable {
    @Environment(\.greys) private var greys
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    private let staticLive: Bool
    let pill: Namespace.ID
    var width: CGFloat = 34
    var height: CGFloat = 34
    private let interactive: Bool
    private var live: Bool { interactive ? tab.isActive : staticLive }
    /// Its letter being changed.
    private let lettering: Bool
    private let selected: Bool
    /// Picked with ⌘ or ⇧ along with others: its press leaves the pick be.
    private let pickedAmongOthers: Bool
    /// The peek opened from it, while it is up.
    private let peek: Tab?

    init(browser: Browser, prefs: Preferences, tab: Tab, live: Bool, pill: Namespace.ID,
         width: CGFloat = 34, height: CGFloat = 34, interactive: Bool = true) {
        self.browser = browser
        self.prefs = prefs
        self.tab = tab
        self.staticLive = live
        self.pill = pill
        self.width = width
        self.height = height
        self.interactive = interactive
        // A copy drawn for a swipe never takes the letter's field (see SideRow).
        lettering = interactive && browser.editingPin == tab.id
        selected = browser.selectedTabIDs.contains(tab.id)
        pickedAmongOthers = browser.isPickedAmongOthers(tab)
        peek = browser.peekFrom == tab.id ? browser.peekTab : nil
    }

    static func == (a: PinSquare, b: PinSquare) -> Bool {
        a.browser === b.browser && a.prefs === b.prefs && a.tab === b.tab && a.staticLive == b.staticLive
            && a.interactive == b.interactive
            && a.pill == b.pill && a.width == b.width && a.height == b.height
            && a.lettering == b.lettering && a.selected == b.selected
            && a.pickedAmongOthers == b.pickedAmongOthers && a.peek === b.peek
    }

    @State private var hovering = false
    @State private var selectedOnPress = false

    /// Everything drawn inside scales off the shorter edge — the one that
    /// stays put — so the glyph sits at its usual size, centred, rather than
    /// stretching to chase the width.
    private var scale: CGFloat { min(width, height) }

    var body: some View {
        Group {
            if lettering {
                PinField(browser: browser, tab: tab)
            } else if let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
            } else if tab.loading {
                // Its page on the way, as a row's ring says.
                Ring(size: scale * 11 / 34)
            } else if prefs.glyph == .icons, let icon = tab.icon {
                Mark(icon: icon, letter: tab.pin ?? "", size: scale * 15 / 34, dim: tab.asleep)
            } else {
                Text(tab.pin ?? "")
                    .font(.system(size: scale * 12 / 34, weight: .medium))
                    .foregroundStyle((live ? Palette.ink : Palette.muted).opacity(tab.asleep ? 0.45 : 1))
            }
        }
        .frame(width: scale * 16 / 34, height: scale * 16 / 34)
        .frame(width: width, height: height)
        // A pinned calendar's countdown or an inbox's unread dot in the
        // square's corner, as Arc's (Glance.swift); nothing on other pins.
        .overlay(alignment: .bottomTrailing) { GlanceCorner(tab: tab, scale: scale) }
        .background {
            Group {
                if live {
                    // Darker than the resting squares' grey by as much as a live
                    // row is darker than the white it sits on (Drice: the live
                    // pin barely showed among the others).
                    RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous)
                        .fill(greys.pinLive)
                        .matchedGeometryEffect(id: "live", in: pill)
                } else {
                    RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous)
                        .fill(selected ? greys.wash :
                              hovering ? greys.hover : greys.tile)
                }
            }
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            // The peek opened from it, while it is up.
            if let page = peek {
                PeekBadge(page: page, size: scale * 16 / 34)
                    .offset(x: scale * 4 / 34, y: -scale * 4 / 34)
            }
        }
        .animation(Motion.quick, value: peek?.id)
        .contentShape(RoundedRectangle(cornerRadius: scale * 9 / 34, style: .continuous))
        .modifier(TabPress(enabled: !lettering && !pickedAmongOthers, active: live, selected: $selectedOnPress, again: { opened in
            // A double-click: home, from this square or another (PinDouble).
            guard PinDouble.goesHome(clicks: 2, live: live, opened: opened, wandered: PinDouble.wandered(tab)) else { return }
            browser.clearTabSelection()
            browser.goHome(tab)
        }) {
            browser.clearTabSelection()
            browser.select(tab)
        })
        .modifier(OneClick(double: false) {
            guard !selectedOnPress, !live, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else { return }
            browser.clearTabSelection()
            browser.select(tab)
        })
        .modifier(ModifiedTabClick { browser.extendTabSelection(to: tab, modifiers: $0) })
        .modifier(OptionClick { if !lettering { browser.optionClick(tab) } })
        // Put down, like ⌘W: close() is what knows a pin isn't removed.
        .overlay { MiddleClick { browser.close(tab) } }
        .onHover { hovering = $0 }
        .contextMenu { TabMenu(browser: browser, tab: tab, close: { browser.close(tab) }) }
        // A pinned calendar or inbox: a card beside it on a hover, in place
        // of the name (Glance.swift).
        .modifier(PinGlance(browser: browser, tab: tab, hovering: hovering))
        .help(GlanceKind.of(tab.address) == nil ? tab.label : "")
        .animation(nil, value: hovering)
        .transition(.scale(scale: 0.9).combined(with: .opacity))
    }
}

/// One tab, as a line in the column.
///
/// It doesn't watch the Browser. The little of it a row shows is read as the
/// column makes the row, and a row is drawn again only when that, its tab or
/// the settings change (==): watching the whole Browser, every row was drawn
/// again for anything that changed in the window. The Browser is kept for
/// what a click on the row does.
/// A row in one of the column's lists, with what carries it (Carried) and
/// what it hands its row, gone over again only when its key has changed.
/// The column is drawn again whenever the browser changes, at every switch of
/// tab among them; each of its rows then had its carrying, its preview and
/// its hand-offs gone over afresh, every row in the column for the two whose
/// look had changed: a third of a switch's time with 60 tabs, against the
/// tabs across the top (measured 2026-12-03, bench churn). A row still
/// watches its tab, and its environment, for itself.
private struct RowSlot<Content: View>: View, Equatable {
    let key: RowKey
    @ViewBuilder let content: () -> Content

    static func == (a: RowSlot, b: RowSlot) -> Bool { a.key == b.key }

    var body: some View { content() }
}

/// See RowSlot. Its closures are left out: they act on the same tab, and
/// read the browser and the column as they are when called.
private struct RowKey: Equatable {
    let tab: ObjectIdentifier
    let index: Int
    let count: Int
    let faded: Bool
    let pages: [ObjectIdentifier]
    let icons: Bool
    let height: CGFloat
    let size: CGFloat
    let inset: CGFloat
    let grouping: Bool
    let pinned: Bool
    let squares: Int
    let pill: Namespace.ID
    let editing: Bool
    let selected: Bool
    let pickedAmongOthers: Bool
    let peek: ObjectIdentifier?
    let refusals: Int
    let putsAway: Bool
    let grouped: Bool
}

/// The room under the pins, its foot held or not: what runs past the sides
/// and the top, as a row carried up over the pins, is never cut.
private struct RoomFoot: Shape {
    let cuts: Bool
    func path(in rect: CGRect) -> Path {
        let far: CGFloat = 20_000
        return Path(CGRect(x: rect.minX - far, y: rect.minY - far, width: rect.width + 2 * far,
                           height: far + (cuts ? rect.height : far)))
    }
}

/// Lightweight child observer inside SideBar's ScrollViewReader that reacts
/// to `selection.id` changes without forcing `SideBar.body` to rebuild.
private struct SideScrollReveal: View {
    @ObservedObject var selection: ActiveTab
    let onChange: (Tab.ID?) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onChange(of: selection.id) { _, id in onChange(id) }
            .onChange(of: selection.revealCount) { _, _ in onChange(selection.id) }
    }
}

private struct SideRow: View, Equatable {
    @Environment(\.greys) private var greys
    @Environment(\.tabShortcutNumbers) private var shortcutNumbers
    let browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject var tab: Tab
    private let staticLive: Bool
    let pill: Namespace.ID
    let close: () -> Void
    var interactive = true
    private var live: Bool { interactive ? tab.isActive : staticLive }
    /// Its address being typed in the row.
    private let editing: Bool
    /// Picked with ⌘ or ⇧.
    private let selected: Bool
    /// Picked along with others: its press leaves the pick be.
    private let pickedAmongOthers: Bool
    /// The peek opened from it, while it is up.
    private let peek: Tab?
    /// Bumped when what was typed in a tab can't be gone to (see Shake).
    private let refusals: Int
    /// Its cross is a minus: closing it puts its page away (Browser.putsAway).
    private let putsAway: Bool
    /// In a group, with groups on: a page put away from it stays a row there.
    private let grouped: Bool

    init(browser: Browser, prefs: Preferences, tab: Tab, live: Bool, pill: Namespace.ID,
         close: @escaping () -> Void, interactive: Bool = true) {
        self.browser = browser
        self.prefs = prefs
        self.tab = tab
        self.staticLive = live
        self.pill = pill
        self.close = close
        self.interactive = interactive
        // With the address bar up, the address is edited there; a name
        // still is here. Never in a row only drawn, as a swipe draws a
        // space's rows beside the column: two fields for one tab would take
        // the keys from each other, and the edit end as it began.
        editing = interactive && browser.editingTab == tab.id && (browser.renamingTab || !browser.addressBarUp)
        selected = browser.selectedTabIDs.contains(tab.id)
        pickedAmongOthers = browser.isPickedAmongOthers(tab)
        peek = browser.peekFrom == tab.id ? browser.peekTab : nil
        refusals = browser.refusals
        putsAway = browser.putsAway(tab)
        grouped = prefs.usesTabGroups && browser.group(of: tab) != nil
    }

    /// The close action is left out: it closes the same tab every time.
    static func == (a: SideRow, b: SideRow) -> Bool {
        a.browser === b.browser && a.prefs === b.prefs && a.tab === b.tab && a.staticLive == b.staticLive
            && a.pill == b.pill && a.interactive == b.interactive && a.editing == b.editing
            && a.selected == b.selected && a.pickedAmongOthers == b.pickedAmongOthers
            && a.peek === b.peek && a.refusals == b.refusals && a.putsAway == b.putsAway
            && a.grouped == b.grouped
    }

    @State private var hovering = false
    /// The pointer on the cross itself, which deepens its square.
    @State private var onCross = false
    @State private var selectedOnPress = false
    @State private var shake: CGFloat = 0
    @State private var pressed = false
    /// Where the tab's preview card hangs from (TabPreview).
    @State private var spot = TipSpot()

    /// A card beside the row while the pointer rests on it, which says the
    /// whole title too: then the cut title's own tip stays away. Not for
    /// the tab you're on, nor one being typed in.
    private var previews: Bool { prefs.tabPreviews && interactive && !live && !editing }

    /// The ring or the speaker, which stay for as long as the page loads or
    /// plays (or is muted) and so keep a place of their own at the end of the
    /// row. The cross is only there under the pointer, and takes none.
    private var status: Bool { !editing && (tab.loading || speaker) }
    /// The speaker, which can be pressed, and so steps in beside the cross
    /// under the pointer rather than hiding beneath it as the ring does.
    private var speaker: Bool { !tab.loading && (tab.noisy || tab.muted) }
    /// A pinned row with a peek opened from it: the peek's icon at its end,
    /// as on a square's corner.
    private var peeking: Bool { !editing && tab.pin != nil && peek != nil }
    /// Where the page is, said on the row you're on (Settings › Tabs › Show
    /// the address on the tab you're on).
    /// Never with the address bar up: the bar says it, the row its title.
    private var rest: AtRest? {
        live && !editing && !browser.addressBarUp ? AtRest.said(tab.restAddress, always: prefs.showsAddress) : nil
    }
    private var atRest: Bool { rest != nil }
    /// A pinned row's minus unpins it, open or put down, sending it down
    /// to the tabs under the pins; ⌘W and a middle click still put it down.
    private var unpins: Bool { tab.pin != nil }
    /// A grouped tab holding no page — put away with its minus (Browser.putAway),
    /// put to sleep, or not opened since launch: the row stays, dimmed as a
    /// pin put down is, so the minus is seen to have done something.
    /// Read from the tab here, not when the column made the row: the column
    /// isn't drawn again when one of its tabs lets its page go.
    private var putAway: Bool { grouped && tab.asleep && !live }

    var body: some View {
        let _ = Bench.count("row")
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                if editing {
                    TabAddressField(browser: browser)
                        .frame(height: 16)
                } else {
                    // The site's icon, or with Letters its letter: beside the
                    // title either way, as Settings says (#919).
                    if !tab.isBlank {
                        Mark(icon: prefs.glyph == .icons ? tab.icon : nil, letter: tab.monogram, size: prefs.roomyTabs ? 18 : 15,
                             dim: putAway)
                            // A coding agent at work here: a dot on the
                            // icon's corner, the row as it was.
                            .overlay(alignment: .bottomTrailing) { AgentMark(tab: tab) }
                            // A pinned row away from its page: the icon takes
                            // it back (PinIconHome).
                            .modifier(PinIconHome(browser: browser, tab: tab, enabled: interactive))
                    }
                    if tab.bench, !tab.agent {
                        // A script's tab, not yours.
                        Image(systemName: "flask")
                            .font(.system(size: 9))
                            .foregroundStyle(colour.opacity(0.7))
                            .help("Opened by a script")
                    }
                    if tab.shy {
                        Image(systemName: "eye.slash")
                            .font(.system(size: 9))
                            .foregroundStyle(colour.opacity(0.7))
                    }
                    if tab.recording {
                        // An extension recording from this page (RecordingIndicator).
                        Image(systemName: "record.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(colour.opacity(0.8))
                            .help("Recording")
                    }
                    // A window the page asked for was refused (BlockedPopups).
                    PopupSign(browser: browser, tab: tab, colour: colour)
                    // The page is translated (Translate.swift).
                    TranslateSign(tab: tab, colour: colour)
                    TitleAtRest(label: tab.rowLabel, rest: rest, shown: atRest, hovering: hovering,
                                size: prefs.sideTitle, colour: colour, roomy: true, tips: !previews)
                }
                Spacer(minLength: 0)
            }
            .padding(.leading, 10)
            .padding(.trailing, status || peeking ? 0 : 10)
            .frame(height: prefs.sideRow)
            // The agent at work here: its three dots at the row's end, as an
            // AI extension's group shows them; Stop in their place under the
            // pointer.
            .overlay(alignment: .trailing) {
                if tab.agentWorking, !editing {
                    if hovering { AgentRowStop(tab: tab).padding(.trailing, 4) }
                    else { AgentWorkingDots().padding(.trailing, 10).transition(.opacity) }
                }
            }
            .contentShape(Rectangle())
            .modifier(TabPress(enabled: interactive && !editing && !pickedAmongOthers, active: live, selected: $selectedOnPress, pressing: $pressed) {
                browser.clearTabSelection()
                browser.select(tab)
            })

            if peeking, let page = peek {
                // Under the pointer the cross takes its place, unless the
                // ring or the speaker already holds the end of the row.
                PeekBadge(page: page, size: 16)
                    .opacity(hovering && !status ? 0 : 1)
            }

            if interactive, !editing, let number = shortcutNumbers[tab.id] {
                TabShortcutNumber(number: number)
                    .padding(.trailing, status ? 0 : 28)
            }

            if status {
                ZStack {
                    if tab.loading {
                        Ring().transition(.opacity)
                    } else {
                        Speaker(tab: tab).transition(.opacity)
                    }
                }
                .frame(width: 15, height: 15)
                // The cross takes this place while the pointer is here; the
                // speaker moves one place in, clear of the cross's reach.
                .opacity(hovering && !speaker ? 0 : 1)
                .padding(.trailing, hovering && speaker ? 23 : 0)
            }
        }
        .padding(.trailing, status || peeking ? 7 : 0)
        .frame(height: prefs.sideRow)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The title keeps its length under the pointer and fades out
        // beneath the cross, rather than being cut shorter, so its end
        // doesn't jump on each row the pointer passes. Kept structurally
        // stable (no `if/else` wrapper around content) so hovering never
        // tears down and rebuilds the row's subtree.
        .mask {
            ZStack {
                Rectangle().opacity(hovering && !editing && !status ? 0 : 1)
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 16)
                    Color.clear.frame(width: 26)
                }
            }
        }
        .overlay(alignment: .trailing) {
            if !editing {
                // Drawn as ⌘T's Switch to Tab arrow is (Omnibox): the same
                // square, glyph and wash, deeper under the pointer.
                // Kept structurally stable (opacity toggle rather than `if hovering`)
                // so hovering doesn't mutate DynamicContainerInfo or trigger a
                // parent layout pass.
                let box: CGFloat = prefs.roomyTabs ? 20 : 18
                Image(systemName: unpins || (putsAway && !tab.asleep) ? "minus" : "xmark")
                    .font(.system(size: prefs.roomyTabs ? 10.5 : 9, weight: .semibold))
                    .foregroundStyle(onCross ? Palette.ink : Palette.muted)
                    .frame(width: box, height: box)
                    .background(Palette.ink.opacity(onCross ? 0.12 : 0.06),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(false)
                    .overlay {
                        Color.clear
                            .frame(width: 30, height: prefs.sideRow)
                            .contentShape(Rectangle())
                            .onHover { onCross = $0 }
                            .onTapGesture {
                                guard hovering else { return }
                                if unpins {
                                    withAnimation(Motion.glide) { browser.unpin(tab) }
                                } else {
                                    close()
                                }
                            }
                            .help(unpins ? "Unpin" : putsAway && !tab.asleep ? "Put Away" : "Close Tab")
                    }
                    .padding(.trailing, 6)
            }
        }
        .animation(Motion.quick, value: tab.loading)
        .animation(Motion.quick, value: speaker)
        .animation(Motion.quick, value: tab.blockedPopups.isEmpty)
        .animation(Motion.quick, value: tab.translation == nil)
        .animation(Motion.quick, value: peeking)
        .background {
            ZStack {
                ground
                // A coding agent at work in this tab: the wash and the light
                // passing over that an AI extension's group heading has.
                if tab.agentWorking {
                    AgentGroupGround(working: true, hovering: hovering, dropping: false)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: tab.agentWorking)
        }
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(0.35), lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .modifier(Shake(travel: shake))
        .modifier(Give(pressed: pressed && prefs.tabsGive))
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .modifier(OneClick(double: false) {
            guard interactive, !selectedOnPress, TabClick.flags.intersection([.command, .shift, .option]).isEmpty else { return }
            browser.clearTabSelection()
            if live { browser.beginTabEdit(tab) } else { browser.select(tab) }
        })
        .modifier(ModifiedTabClick { if interactive && !editing { browser.extendTabSelection(to: tab, modifiers: $0) } })
        .modifier(OptionClick { if interactive && !editing { browser.optionClick(tab) } })
        .overlay { if interactive { MiddleClick(act: close) } }
        .onHover(perform: hover)
        .background {
            if hovering && previews {
                TipAnchor(spot: spot, onAttach: { TabPreview.want(tab, from: $0) })
            }
        }
        .onAppear { if interactive { Bench.rowAppeared(tab.id, hover: hover) } }
        .onDisappear {
            if interactive { Bench.rowDisappeared(tab.id) }
            preview(false)
        }
        .contextMenu { if interactive { TabMenu(browser: browser, tab: tab, close: close) } }
        .background {
            if interactive && prefs.splitView {
                SplitDropZone(browser: browser, tab: tab, kind: tab.pin == nil ? .row : .strip)
            }
        }
        .animation(nil, value: hovering)
        .animation(Motion.glide, value: editing)
        .onChange(of: refusals) { _, _ in
            guard editing else { return }
            shake = 0
            withAnimation(.easeOut(duration: 0.5)) { shake = 1 }
        }
        .transition(.scale(scale: 0.94, anchor: .leading).combined(with: .opacity))
    }

    private func hover(_ over: Bool) { hovering = over }

    private func preview(_ want: Bool) {
        guard let view = spot.view else { return }
        if want { TabPreview.want(tab, from: view) } else { TabPreview.drop(from: view) }
    }

    @ViewBuilder
    private var ground: some View {
        if live {
            ZStack(alignment: .leading) {
                Rectangle().fill(greys.wash)
                if prefs.showsReading {
                    ReadingFill(meter: tab.meter)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .matchedGeometryEffect(id: "live", in: pill)
        } else if selected {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.wash)
        } else if hovering {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(greys.hover)
        }
    }

    private var colour: Color {
        if live { return Palette.ink }
        let colour = hovering ? Palette.ink.opacity(0.7) : greys.muted
        return putAway ? colour.opacity(0.45) : colour
    }
}

/// A row that is an action rather than a page. Quiet until the pointer is on it.
struct Quiet: View {
    @Environment(\.greys) private var greys
    let icon: String
    let title: String
    var height: CGFloat = 28
    var size: CGFloat = 12.5
    /// The icon alone, in the middle: the column of icons' new tab.
    var centred = false
    let act: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) {
                if centred { Spacer(minLength: 0) }
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .medium))
                    .frame(width: 15)
                if !title.isEmpty {
                    Text(title)
                        .font(.system(size: size))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovering ? Palette.ink.opacity(0.7) : greys.faint)
            .padding(.leading, centred ? 0 : 10)
            .frame(height: height)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(hovering ? greys.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// The line between what is kept and the tabs that come and go, as Arc
/// draws it over its Today tabs, with Clear at its end under the pointer:
/// the tabs below it closed, everything above it left as it was.
struct KeepLine: View {
    static let height: CGFloat = 18
    /// How many are drawn, for the bench (`columnscroll`). Test runs only.
    @MainActor static var drawn = 0
    /// Whether there is anything under it to clear.
    let clears: Bool
    let act: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Rectangle()
                .fill(Palette.hairline)
                .frame(height: 1)
            if clears && hovering {
                Button(action: act) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 8, weight: .semibold))
                        Text("Clear")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Palette.muted)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .help("Close the tabs under the line. Pins and groups stay; ⇧⌘T brings them all back.")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: KeepLine.height)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onAppear { if Store.testing { KeepLine.drawn += 1 } }
        .onDisappear { if Store.testing { KeepLine.drawn -= 1 } }
        .animation(Motion.quick, value: hovering)
    }
}

/// The speaker at the end of a tab that plays sound, or that was muted and
/// so says it is: a press mutes the tab or lets it be heard again. Drawn as
/// it was before it could be pressed, with the cross's faint disc behind
/// it only while the pointer is on it.
struct Speaker: View {
    @ObservedObject var tab: Tab

    @State private var hovering = false

    var body: some View {
        Button(action: tab.toggleMute) {
            Image(systemName: tab.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.system(size: 8))
                .foregroundStyle(Palette.muted)
                .frame(width: 15, height: 15)
                .background(Palette.ink.opacity(hovering ? 0.07 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .help(tab.muted ? "Unmute Tab" : "Mute Tab")
        .animation(Motion.quick, value: hovering)
    }
}

/// The square of the buttons at the column's foot: 26 points, or 30 with
/// Roomy, so they keep up with its taller tabs (SideFoot sets it).
struct FootDoorKey: EnvironmentKey { static let defaultValue: CGFloat = 26 }
extension EnvironmentValues {
    var footDoor: CGFloat {
        get { self[FootDoorKey.self] }
        set { self[FootDoorKey.self] = newValue }
    }
}

/// A small square holding one symbol. Lit when what it opens is open.
struct Door: View {
    @Environment(\.greys) private var greys
    @Environment(\.footDoor) private var footDoor
    let icon: String
    var on = false
    var help = ""
    /// What holding the button down opens, as Back and Forward list the
    /// pages that way. Nil, or a nil menu, and a hold is just a slow click.
    var held: (() -> NSMenu?)? = nil
    /// Its square: given, as beside the address bar's roomier field, or the
    /// foot's (footDoor), 26 points unless Roomy makes it more.
    var side: CGFloat? = nil
    let act: () -> Void

    @State private var hovering = false
    private var square: CGFloat { side ?? footDoor }
    /// The hold opened its menu: the click that ends the press is the
    /// menu's, not the button's.
    @State private var opened = false

    var body: some View {
        Button {
            if opened { opened = false } else { act() }
        } label: {
            Image(systemName: icon)
                .font(.system(size: 11 * square / 26, weight: .medium))
                .foregroundStyle(on ? Palette.ink : (hovering ? Palette.ink.opacity(0.7) : Palette.muted))
                .frame(width: square, height: square)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(on ? greys.wash : (hovering ? greys.hover : .clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35).onEnded { _ in
                guard let menu = held?() else { return }
                opened = true
                // Opened under the pointer while the button is still down,
                // so dragging onto a row and letting go picks it, as in
                // Safari. popUp returns once the menu has closed.
                menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
                // The press ended inside the menu, so no click may reach the
                // button after all; don't let this one swallow the next.
                DispatchQueue.main.async { opened = false }
            },
            isEnabled: held != nil
        )
        // A right-click opens the same menu at once, as in Chrome.
        .overlay { if let held { RightClick(menu: held) } }
        .onHover { hovering = $0 }
        .help(help)
        .animation(Motion.quick, value: hovering)
        .animation(Motion.quick, value: on)
    }
}

/// A right-click over a door, and only that. SwiftUI has no right-click of
/// its own short of a context menu built when the view is drawn, which would
/// list the pages as they were then. This view answers the hit test only for
/// a right-click, so every other click and the hover fall through to the
/// button beneath.
struct RightClick: NSViewRepresentable {
    let menu: () -> NSMenu?

    func makeNSView(context: Context) -> Catcher { Catcher() }
    func updateNSView(_ view: Catcher, context: Context) { view.pages = menu }

    final class Catcher: NSView {
        var pages: (() -> NSMenu?)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard NSApp.currentEvent?.type == .rightMouseDown || DragStrip.probingRightClick else { return nil }
            return super.hitTest(point)
        }

        override func rightMouseDown(with event: NSEvent) {
            guard let menu = pages?() else { return }
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }

        /// The same menu, for the bench (`columnmenu`).
        override func menu(for event: NSEvent) -> NSMenu? { pages?() }
    }
}

/// A pinned square picked up and carried across the grid, its travel its
/// own: only the square being carried redraws as the hand moves, and the
/// grid only when it changes place.
struct PinCarried: ViewModifier {
    let index: Int
    let cells: [CGRect]
    /// Carried out over the tabs (see Carried.cross): true while they show
    /// where it would land, and the square then stays out of the grid's way.
    var cross: ((CGPoint) -> Bool)? = nil
    /// Let go: true when the tabs took it.
    var land: ((CGPoint?) -> Bool)? = nil
    let move: (Int) -> Void

    @State private var held = false
    @State private var from = 0
    @State private var travel: CGSize = .zero
    /// Put back by SwiftUI when the drag is called off as well as when it
    /// ends: the square's look changing under the hand calls it off, and the
    /// square stayed floating (see CarryGuard).
    @GestureState private var carrying = false
    @State private var ticket = UUID()

    func body(content: Content) -> some View {
        content
            // Read where the square is drawn this frame, partway through the
            // spring to its new cell, and only for the square in hand.
            .visualEffect { [held, travel, from, cells] content, proxy in
                guard held else { return content.offset(.zero) }
                let frame = proxy.frame(in: .named("pins"))
                return content.offset(PinCarried.offset(travel: travel, from: from, cells: cells,
                                                        now: CGPoint(x: frame.midX, y: frame.midY)))
            }
            // Under the hand exactly, as a row is (see Carried).
            .transaction { if held { $0.animation = nil } }
            .zIndex(held ? 1 : 0)
            .shadow(color: .black.opacity(held ? 0.16 : 0), radius: 10, y: 3)
            // Measured in the grid's own space, not the square's: a square
            // that has just been moved to a new cell would otherwise report
            // the drag from where it now is, and shuttle between two cells.
            .gesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .named("pins"))
                    .updating($carrying) { _, carrying, _ in carrying = true }
                    .onChanged { value in
                        if !held {
                            held = true
                            from = index
                            CarryGuard.open(ticket, end: callOff)
                        }
                        travel = value.translation
                        if cross?(value.location) == true { return }
                        let target = PinCarried.target(travel: travel, from: from, cells: cells)
                        if target != index {
                            withAnimation(Motion.settle) { move(target) }
                        }
                    }
                    .onEnded { value in
                        guard CarryGuard.close(ticket) else { return }
                        _ = land?(value.location)
                        withAnimation(Motion.settle) {
                            held = false
                            travel = .zero
                        }
                    }
            )
            .onChange(of: carrying) { _, now in if !now { callOff() } }
    }

    /// Called off rather than let go: it stays in the cell it was last
    /// moved to, and nothing is dropped across.
    private func callOff() {
        CarryGuard.close(ticket)
        guard held else { return }
        _ = land?(nil)
        withAnimation(Motion.settle) {
            held = false
            travel = .zero
        }
    }

    /// The held square stays glued to the fingers; every other square is
    /// already where it belongs, because the move put it there. This only
    /// takes off what the held square got for free by changing cell under
    /// its own drag: as far as its centre is drawn `now`, which the spring
    /// to the new cell hasn't finished carrying yet.
    nonisolated static func offset(travel: CGSize, from: Int, cells: [CGRect], now: CGPoint) -> CGSize {
        guard cells.indices.contains(from) else { return .zero }
        let start = cells[from]
        return CGSize(width: travel.width - (now.x - start.midX), height: travel.height - (now.y - start.midY))
    }

    /// The cell the held square is over: the one whose centre is nearest to
    /// where the fingers have taken the square's own centre. Rows of
    /// different lengths have cells of different widths, so a count of
    /// steps along one axis would land in the wrong one.
    static func target(travel: CGSize, from: Int, cells: [CGRect]) -> Int {
        guard cells.indices.contains(from) else { return 0 }
        let start = cells[from]
        let point = CGPoint(x: start.midX + travel.width, y: start.midY + travel.height)
        func distance(_ cell: CGRect) -> CGFloat { hypot(cell.midX - point.x, cell.midY - point.y) }
        return cells.indices.min { distance(cells[$0]) < distance(cells[$1]) } ?? from
    }
}

