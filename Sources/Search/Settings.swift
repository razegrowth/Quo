import SwiftUI

/// Everything there is to set. Sections down the left, under a field that
/// finds any setting by its words (⌘F); one section at a time on the right,
/// in titled groups, each a card of rows. A row says what it is with a small
/// icon and a line of plain words, the rest behind its (i). Every row of a
/// card stands at the same level, hairlines from edge to edge; a row that
/// only counts while another is on is only there while it counts. Every
/// row comes from SettingsIndex, so what the find field finds is exactly
/// what the sections hold.
struct SettingsPanel: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    /// The section the tab's address names (search://settings/privacy),
    /// when Settings is a tab: asked for again, it moves there.
    var asked: String? = nil
    /// Words already in Find a setting when it opens (previews).
    var found: String? = nil
    /// The Settings tab this is drawn in: what Find a setting holds is kept
    /// for it, as only the tab on screen is drawn and going to another tab
    /// took the panel, and the words, away (#1655).
    var tabID: UUID? = nil
    @Environment(\.asTab) private var asTab

    @ObservedObject private var updater = Updater.shared
    @ObservedObject private var shield = Shield.shared
    @ObservedObject private var sync = Sync.shared
    /// The keys rows name, as Settings › Shortcuts has them now.
    @ObservedObject private var shortcuts = ShortcutStore.shared
    @ObservedObject private var filterLists = FilterLists.shared
    @State private var isDefault = Links.isDefault
    /// Whether Search opens email links, and which app does now.
    @State private var mailDefault = Mail.isDefault
    @State private var mailHandler = Mail.handlerName
    /// A site shortcut being written, kept out of Preferences until it's saved.
    @State private var draft: Keyword?
    /// A filter list's address being typed, until it's added.
    @State private var listDraft: String?
    @State private var page: Page = Page.named(Store.settings.string(forKey: "settings.page") ?? "") ?? .general
    /// What is typed in Find a setting.
    @State private var query = ""
    @FocusState private var finding: Bool
    /// The section in the rail that has focus, if one does.
    @FocusState private var railFocus: Page?
    @State private var railKeyed = false
    /// A row gone to from a result, lit for a moment.
    @State private var lit: String?
    /// The sections whose Advanced fold is open, kept between visits.
    @State private var unfolded = Set(Store.settings.stringArray(forKey: "settings.advanced") ?? [])
    /// What Set Up Like Arc changed, for Undo.
    @State private var arcBefore: Preferences.ArcSetup? = SettingsPanel.arcBefore
    @MainActor static var arcBefore: Preferences.ArcSetup?

    enum Page: String, CaseIterable, Identifiable {
        case general, appearance, tabs, browsing, spaces, passwords, privacy, agents, ai, extensions, keyboard, about
        var id: String { rawValue }
        var title: String {
            switch self {
            case .general: return "General"
            case .appearance: return "Appearance"
            case .tabs: return "Tabs"
            case .browsing: return "Browsing"
            case .spaces: return "Spaces & Pins"
            case .passwords: return "Passwords"
            case .privacy: return "Privacy"
            case .agents: return "AI & Agents"
            case .ai: return "AI"
            case .extensions: return "Extensions"
            case .keyboard: return "Keyboard & Mouse"
            case .about: return "About"
            }
        }
        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .appearance: return "paintbrush"
            case .tabs: return "square.on.square"
            case .browsing: return "globe"
            case .spaces: return "square.stack"
            case .passwords: return "key"
            case .privacy: return "hand.raised"
            case .agents: return "sparkles"
            case .ai: return "sparkles"
            case .extensions: return "puzzlepiece.extension"
            case .keyboard: return "keyboard"
            case .about: return "info.circle"
            }
        }
        /// A section by its name in an address or in the settings file,
        /// the old names included: Downloads is in General now, Shortcuts
        /// is Keyboard & Mouse.
        static func named(_ name: String) -> Page? {
            switch name.lowercased() {
            case "downloads": return .general
            case "shortcuts", "mouse": return .keyboard
            default: return Page(rawValue: name.lowercased())
            }
        }
        /// The rail's three blocks: the browser, your data and tools, About.
        static var blocks: [[Page]] {
            [[.general, .agents, .appearance, .tabs, .browsing, .spaces],
             [.passwords, .privacy] + (AI.shipped ? [.ai] : []) + [.extensions, .keyboard],
             [.about]]
        }
    }

    private static let rail: CGFloat = 196
    private static let column: CGFloat = 600
    /// Roomy (Appearance › Size): the rail and the page's column a little
    /// wider, for the larger words in them.
    private var rail: CGFloat { prefs.roomyTabs ? 216 : SettingsPanel.rail }
    private var column: CGFloat { prefs.roomyTabs ? 680 : SettingsPanel.column }
    private var roomy: Bool { prefs.roomyTabs }
    private static let width: CGFloat = 720
    private static let height: CGFloat = 540
    /// Where a row's words start. What goes under a row's words
    /// (pictures, lists, fields) starts there too.
    static let textInset: CGFloat = 14
    /// A list under a row's words starts this far in, its lines adding
    /// their own 14 to reach textInset.
    static let listInset: CGFloat = textInset - 14

    var body: some View {
        Group {
            if asTab { tabbed } else { card }
        }
        .environment(\.roomySettings, prefs.roomyTabs)
        .onChange(of: browser.settingsFind) { _, _ in finding = true }
        // Find a setting takes the keys as Settings opens, as System
        // Settings' search does: type a setting's name at once (#1611).
        // A turn later, once the tab has taken the window's keys.
        .onAppear {
            if let found { query = found } else if let tabID, let kept = browser.settingsQueries[tabID] { query = kept }
            DispatchQueue.main.async { finding = true }
        }
        .onChange(of: query) { _, words in
            if let tabID { browser.settingsQueries[tabID] = words.isEmpty ? nil : words }
        }
    }

    /// In a tab of its own (see InternalPages.swift): the sections down the
    /// left, the window's whole height, and the section down the middle of
    /// the rest.
    private var tabbed: some View {
        HStack(spacing: 0) {
            // Two sections for Tab: the rail all the way down first, then
            // the page, rather than across both a line at a time.
            pages.focusSection()
            Rectangle().fill(Palette.hairline).frame(width: 1)
            content
                .focusSection()
                .padding(.top, roomy ? 34 : 26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { follow(asked) }
        .onChange(of: asked) { _, asked in follow(asked) }
        .onChange(of: page) { _, page in
            Store.settings.set(page.rawValue, forKey: "settings.page")
            browser.settingsMoved(to: page)
        }
    }

    private func follow(_ asked: String?) {
        guard let asked, let wanted = Page.named(asked), wanted != .ai || AI.shipped, wanted != page else { return }
        page = wanted
    }

    private var card: some View {
        HStack(spacing: 0) {
            pages.focusSection()
            Rectangle().fill(Palette.hairline).frame(width: 1)
            content.focusSection()
        }
        .frame(width: SettingsPanel.width, height: SettingsPanel.height)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 34, y: 12)
        .onChange(of: page) { _, page in Store.settings.set(page.rawValue, forKey: "settings.page") }
    }

    // MARK: - the rail

    private var hits: [SettingsItem] { SettingsIndex.find(query) }
    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private var pages: some View {
        let counts = Dictionary(grouping: hits, by: \.page).mapValues(\.count)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Settings")
                .font(.system(size: roomy ? 14.5 : 13, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .padding(.top, roomy ? 18 : 14)
                .padding(.bottom, roomy ? 14 : 10)
            FindField(text: $query, focus: $finding)
                .padding(.bottom, roomy ? 14 : 10)
            ForEach(Array(Page.blocks.enumerated()), id: \.offset) { index, block in
                if index > 0 {
                    Rectangle().fill(Palette.hairline).frame(height: 1)
                        .padding(.horizontal, 10).padding(.vertical, roomy ? 10 : 7)
                }
                ForEach(block) { item in
                    PageRow(page: item, on: !searching && page == item,
                            count: searching ? counts[item] ?? 0 : nil,
                            ringed: railKeyed && railFocus == item) {
                        query = ""
                        page = item
                    }
                    // Each section a stop for Tab, whatever Keyboard
                    // Navigation is set to; Space or Return opens it.
                    .focusable()
                    .focused($railFocus, equals: item)
                    .focusEffectDisabled()
                    .onKeyPress(keys: [.space, .return]) { _ in
                        query = ""
                        page = item
                        return .handled
                    }
                }
            }
            Spacer(minLength: 0)
        }
        // Up and Down go from section to section, opening each, as the
        // sidebar of System Settings does.
        .onMoveCommand { direction in
            guard direction == .up || direction == .down, let from = railFocus,
                  let to = Page.blocks.flatMap({ $0 }).step(from: from, direction) else { return }
            query = ""
            page = to
            railFocus = to
            railKeyed = true
        }
        .onChange(of: railFocus) { _, item in
            railKeyed = item != nil && KeyStop.fromKeys
        }
        .padding(roomy ? 10 : 8)
        .frame(width: rail, alignment: .leading)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.wash.opacity(0.45), in: Rectangle())
    }

    /// Find a setting: the wash, the glass, ⌘F beside it until something
    /// is typed. Escape empties it, and then lets go.
    private struct FindField: View {
        @Binding var text: String
        var focus: FocusState<Bool>.Binding

        var body: some View {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Palette.muted)
                ZStack(alignment: .leading) {
                    if text.isEmpty {
                        Text("Find a setting").foregroundStyle(Palette.muted.opacity(0.8))
                    }
                    TextField("", text: $text)
                        .textFieldStyle(.plain)
                        .foregroundStyle(Palette.ink)
                        .focused(focus)
                        // Escape empties it; empty, it lets go of the keys,
                        // for Tab and the arrows to move around Settings.
                        .onExitCommand { if text.isEmpty { focus.wrappedValue = false } else { text = "" } }
                        .accessibilityLabel("Find a setting")
                }
                .font(.system(size: 12.5))
                if text.isEmpty {
                    Text("⌘F")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundStyle(Palette.muted.opacity(0.8))
                } else {
                    Button { text = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Palette.faint)
                    }
                    .buttonStyle(PressStyle())
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Palette.ground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        }
    }

    private struct PageRow: View {
        let page: Page
        let on: Bool
        /// While searching: how many rows of this section match.
        let count: Int?
        /// It has focus, by a key: the ring.
        var ringed = false
        let act: () -> Void
        @State private var hovering = false
        @Environment(\.roomySettings) private var roomy

        var body: some View {
            Button(action: act) {
                HStack(spacing: roomy ? 11 : 9) {
                    Image(systemName: page.icon)
                        .font(.system(size: roomy ? 14.5 : 12, weight: .medium))
                        .frame(width: roomy ? 20 : 16)
                    Text(page.title)
                        .font(.system(size: roomy ? 14.5 : 13, weight: on ? .medium : .regular))
                    Spacer(minLength: 0)
                    if let count, count > 0 {
                        Text("\(count)")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Palette.ground, in: Capsule())
                    }
                }
                .foregroundStyle(on ? Palette.ink : (hovering ? Palette.ink.opacity(0.75) : Palette.muted))
                .opacity(count == 0 ? 0.4 : 1)
                .padding(.horizontal, 10)
                .frame(height: roomy ? 38 : 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(on ? Palette.ground : (hovering ? Palette.hover : .clear))
                        .shadow(color: .black.opacity(on ? 0.06 : 0), radius: 3, y: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(PressStyle())
            .focusable(false)
            .overlay { KeyRing(on: ringed, corner: 8) }
            .accessibilityAddTraits(on ? .isSelected : [])
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }

    // MARK: - the page

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if !searching {
                    Image(systemName: page.icon)
                        .font(.system(size: roomy ? 18 : 15, weight: .medium))
                        .foregroundStyle(Palette.ink)
                }
                Text(searching ? "Settings matching “\(query.trimmingCharacters(in: .whitespaces))”" : page.title)
                    .font(.system(size: roomy ? 21 : 17, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Spacer()
                if !asTab {
                    Door(icon: "xmark", help: "Done   esc") { browser.tuning = false }
                }
            }
            .padding(.bottom, roomy ? 26 : 18)
            .padding(.horizontal, roomy ? 28 : 24)
            .frame(maxWidth: asTab ? column : .infinity)
            .frame(maxWidth: .infinity)

            ScrollViewReader { reader in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: roomy ? 36 : 28) {
                        if searching { results } else { section(page) }
                    }
                    .environment(\.ruleInset, 0)
                    // The Mac's own menus and fields in the rows, a size up
                    // with the rest in Roomy.
                    .controlSize(roomy ? .large : .regular)
                    .padding(.bottom, roomy ? 40 : 24)
                    // Keep the rows narrow, not the scroll view: the empty
                    // space beside them must receive scrolling too.
                    .padding(.horizontal, roomy ? 28 : 24)
                    .frame(maxWidth: asTab ? column : .infinity)
                    .frame(maxWidth: .infinity)
                }
                .onAppear { if let lit { reader.scrollTo(lit, anchor: .center) } }
            }
            // A page of its own opens at its top. One scroll view kept for
            // them all opened Tabs as far down as General had been read.
            .id(searching ? "found" : page.rawValue)
        }
        .padding(.top, 18)
        .padding(.bottom, 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func section(_ page: Page) -> some View {
        switch page {
        case .about:
            aboutHeader
            groups(of: page)
        case .keyboard:
            groups(of: page)
            GroupBlock(title: "Shortcuts", icon: "command") {
                ShortcutsPage(browser: browser, store: .shared, prefs: prefs)
            }
        case .privacy:
            groups(of: page) {
                GroupBlock(title: "Proxy", icon: "network") {
                    ProxySettings()
                }
            }
        case .agents:
            AgentsCard(prefs: prefs, roomy: roomy)
            groups(of: page)
        case .extensions:
            ExtensionsPage(browser: browser)
        case .ai:
            if AI.shipped { AISettings(browser: browser, prefs: prefs) }
        default:
            groups(of: page)
        }
    }

    /// A section's groups, and under them its Advanced fold: the same
    /// groups again with the rest of their rows, and `more` (a section's
    /// own block, like Privacy's proxy) at the end of it.
    @ViewBuilder
    private func groups(of page: Page, @ViewBuilder more: () -> some View = { EmptyView() }) -> some View {
        groupBlocks(of: page, advanced: false)
        let rest = SettingsIndex.groups(of: page).flatMap { SettingsIndex.items(in: $0.id, advanced: true) }
        if !rest.isEmpty {
            let open = unfolded.contains(page.rawValue)
            AdvancedFold(open: open, count: rest.filter(shown).count) { fold(page, open: !open) }
            if open {
                VStack(alignment: .leading, spacing: roomy ? 36 : 28) {
                    groupBlocks(of: page, advanced: true)
                    more()
                }
                .transition(.opacity.combined(with: .offset(y: -6)))
            }
        }
    }

    private func groupBlocks(of page: Page, advanced: Bool) -> some View {
        ForEach(SettingsIndex.groups(of: page)) { group in
            let items = SettingsIndex.items(in: group.id, advanced: advanced).filter(shown)
            if !items.isEmpty {
                GroupBlock(title: group.title, icon: group.icon) {
                    Card { rows(items, searched: false) }
                }
            }
        }
    }

    private func fold(_ page: Page, open: Bool) {
        withAnimation(Motion.settle) {
            if open { unfolded.insert(page.rawValue) } else { unfolded.remove(page.rawValue) }
        }
        Store.settings.set(Array(unfolded).sorted(), forKey: "settings.advanced")
    }

    /// In its section, a dependent row is there only while it counts.
    private func shown(_ item: SettingsItem) -> Bool { SettingsIndex.applies(item, prefs) }

    private func rows(_ items: [SettingsItem], searched: Bool) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            if index > 0 { Rule() }
            row(item)
            after(item, searched: searched)
        }
    }

    private func row(_ item: SettingsItem) -> some View {
        let counts = SettingsIndex.applies(item, prefs)
        // The switch that swaps ⌘1–⌘9 and ⌃1–⌃9 names both as they were.
        let relabel: (String) -> String = item.id == "spaces.commandNumbers" ? { $0 } : shortcuts.relabel
        return SettingRow(
            icon: item.icon,
            title: relabel(title(of: item)),
            detail: relabel(counts ? detail(of: item) : SettingsIndex.needs(item)),
            more: counts ? item.more.map(relabel) : nil,
            wide: item.kind == .wide,
            lit: lit == item.id
        ) {
            control(item)
        }
        .disabled(!counts)
        .opacity(counts ? 1 : 0.5)
        .id(item.id)
    }

    // MARK: - found

    @ViewBuilder
    private var results: some View {
        let all = hits
        if all.isEmpty {
            Card { Nothing("No setting called that. Try other words, like dark, tabs or video") }
        }
        // What is always there and has nothing to set comes apart, after
        // the settings: among them its row with no switch read as a setting
        // gone missing (idea 483).
        let found = all.filter { $0.kind != .note }
        let always = all.filter { $0.kind == .note }
        let byGroup = Dictionary(grouping: found, by: \.group)
        ForEach(SettingsIndex.groups.filter { byGroup[$0.id] != nil }) { group in
            VStack(alignment: .leading, spacing: 8) {
                Button { go(to: group, at: byGroup[group.id]?.first) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: group.icon).font(.system(size: 10.5, weight: .medium))
                        Text("\(group.page.title)  ›  \(group.title)".uppercased())
                            .font(.system(size: 10.5, weight: .semibold))
                            .tracking(0.4)
                        Image(systemName: "arrow.right").font(.system(size: 9, weight: .semibold)).opacity(0.6)
                    }
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .focusable(false)
                .keyStop(corner: 4) { go(to: group, at: byGroup[group.id]?.first) }
                .help("Open \(group.page.title) at \(group.title)")
                Card { rows(byGroup[group.id] ?? [], searched: true) }
            }
        }
        if !always.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle").font(.system(size: 10.5, weight: .medium))
                    Text("Always on, nothing to set".uppercased())
                        .font(.system(size: 10.5, weight: .semibold))
                        .tracking(0.4)
                }
                .foregroundStyle(Palette.muted)
                .padding(.leading, 2)
                Card { rows(always, searched: true) }
            }
        }
    }

    /// A found group's heading pressed: its section, opened where the
    /// first thing found is, that row lit a moment.
    private func go(to group: SettingsGroup, at first: SettingsItem?) {
        query = ""
        page = group.page
        if first?.advanced == true, !unfolded.contains(group.page.rawValue) {
            unfolded.insert(group.page.rawValue)
            Store.settings.set(Array(unfolded).sorted(), forKey: "settings.advanced")
        }
        lit = first?.findOnly == false ? first?.id : nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { withAnimation(Motion.quick) { lit = nil } }
    }

    // MARK: - words that change

    private func title(of item: SettingsItem) -> String {
        switch item.id {
        case "updates.version": return versionTitle
        // ⌃ while it picks the tabs (Settings › Spaces & Pins).
        case "tabs.shortcuts" where prefs.usesSpaces && prefs.spacesOnCommand: return "Show tab numbers while ⌃ is held"
        default: return item.title
        }
    }

    private func detail(of item: SettingsItem) -> String {
        switch item.id {
        case "general.default":
            return isDefault ? "\(Store.name) is the default browser on this Mac" : item.detail
        case "mail.default":
            if mailDefault { return "Email links from other apps open here" }
            return mailHandler.map { "Email links from other apps go to \($0) now" } ?? item.detail
        case "downloads.folder":
            return prefs.downloads.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        case "sync":
            if sync.on { return sync.summary }
            // iCloud only where this build can reach it.
            return SyncCloud.available ? item.detail : "Spaces, pins, bookmarks and settings, through a folder you choose"
        case "search.engine": return searchDetail
        case "search.shift": return shiftDetail
        case "search.suggest": return suggestDetail
        case "search.keywords": return keywordDetail
        case "passwords.save": return savingDetail
        case "passkeys":
            return !prefs.passkeysPossible
                ? "Needs an Apple entitlement this build doesn't have"
                : Passkeys.access == .denied
                ? "macOS was told no: System Settings › Privacy & Security › Passkeys"
                : item.detail
        case "shield": return shield.trouble ?? item.detail
        case "shield.lists":
            // Only the lists that are blocking: one that never fetched counts
            // for nothing.
            let on = filterLists.sources.filter { $0.on && filterLists.compiled($0.id) }
            guard !on.isEmpty else { return item.detail }
            let rules = on.compactMap(\.rules).reduce(0, +)
            return "\(on.count) \(on.count == 1 ? "list" : "lists") blocking, \(rules.formatted()) rules, kept up to date"
        case "updates.version": return versionDetail
        case "arc.import": return arcHere ? item.detail : "Arc isn't on this Mac. Bring Things Over can read an export"
        default: return item.detail
        }
    }

    private var arcHere: Bool { FileManager.default.fileExists(atPath: Arc.file.path) }

    // MARK: - controls

    @ViewBuilder
    private func control(_ item: SettingsItem) -> some View {
        switch item.page {
        case .general: generalControl(item.id)
        case .appearance: appearanceControl(item.id)
        case .tabs: tabsControl(item.id)
        case .browsing: browsingControl(item.id)
        case .spaces: spacesControl(item.id)
        case .passwords, .privacy: keptControl(item.id)
        case .agents: agentsControl(item.id)
        case .keyboard, .about: otherControl(item.id)
        default: EmptyView()
        }
    }

    /// AI & Agents: Apple Intelligence, Writing Tools, history by meaning,
    /// and the coding agents' two switches.
    @ViewBuilder
    private func agentsControl(_ id: String) -> some View {
        switch id {
        case "tabs.shortTitles": Switch(on: $prefs.shortTitles)
        case "links.summaries": Switch(on: $prefs.summarizesLinks)
        case "groups.autoName": Switch(on: $prefs.namesGroups)
        case "downloads.names": Switch(on: $prefs.namesDownloads)
        case "pages.writingTools": Switch(on: $prefs.writingTools)
        case "history.meaning": Switch(on: $prefs.meaningSearch)
        case "agents": Switch(on: $prefs.agents)
        case "agents.full": Switch(on: $prefs.agentsFull)
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func generalControl(_ id: String) -> some View {
        switch id {
        case "general.default":
            if isDefault {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 24)
            } else {
                Pill("Make default", filled: true) {
                    Links.becomeDefault { worked in
                        isDefault = Links.isDefault
                        browser.announce(worked && isDefault ? "Links now open here" : "macOS didn't change it")
                    }
                }
            }
        case "mail.webmail":
            Picker("", selection: $prefs.webmail) {
                ForEach(Webmail.allCases) { mail in
                    Text(mail.title).tag(mail)
                    if mail == .none { Divider() }
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .keyChoice($prefs.webmail, among: Array(Webmail.allCases))
        case "mail.default":
            if mailDefault {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 24)
            } else {
                // Only ever from this click: macOS asks to confirm.
                Pill("Make default", filled: true) {
                    Mail.becomeDefault { worked in
                        mailDefault = Mail.isDefault
                        mailHandler = Mail.handlerName
                        browser.announce(worked && mailDefault ? "Email links now open here" : "macOS didn't change it")
                    }
                }
            }
        case "general.import":
            // Coming from another browser, now or any time later: the same
            // page as File › Bring Things Over… and the Welcome's.
            Pill("Bring Things Over…") { browser.lead(to: InternalPage(.importing)) }
        case "sync.history": Switch(on: $prefs.syncsHistory)
        case "sync.devices": DeviceList(sync: sync)
        case "sync":
            // Off, iCloud (in a build that can reach it), or a folder, which
            // is asked for first; cancelled, it stays as it was.
            HStack(spacing: 8) {
                if sync.on { Pill("Sync Now") { sync.syncNow() } }
            Picker("Sync", selection: Binding(get: { sync.way }, set: { way in
                switch way {
                case .off: sync.turnOff()
                case .icloud: sync.turnOnCloud()
                case .folder: sync.choose()
                }
            })) {
                Text("Off").tag(Sync.Way.off)
                if SyncCloud.available || sync.cloud { Text("iCloud").tag(Sync.Way.icloud) }
                Text(sync.folder == nil ? "Folder…" : "Folder").tag(Sync.Way.folder)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            // The arrows go between Off and iCloud only: Folder opens a
            // panel to choose one, not something an arrow should do.
            .keyChoice(Binding(get: { sync.way }, set: { way in
                switch way {
                case .off: sync.turnOff()
                case .icloud: sync.turnOnCloud()
                case .folder: break
                }
            }), among: SyncCloud.available || sync.cloud ? [Sync.Way.off, .icloud] : [.off])
            }
        case "quit.confirm": Switch(on: $prefs.confirmsQuit)
        case "downloads.folder": Pill("Change…") { chooseFolder() }
        case "downloads.ask": Switch(on: $prefs.asksWhereToSave)
        case "downloads.button": Switch(on: $prefs.alwaysShowsDownloads)
        case "downloads.open":
            Picker("Open Downloads", selection: $prefs.downloadsOpening) {
                ForEach(DownloadsOpening.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .keyChoice($prefs.downloadsOpening, among: Array(DownloadsOpening.allCases))
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func appearanceControl(_ id: String) -> some View {
        switch id {
        case "look":
            Pictures(options: Look.allCases.map { look in
                (look, look == .system ? "Auto" : look.title, AnyView(LookPicture(look: look)))
            }, selection: $prefs.look)
        case "pages.dusk": Switch(on: $prefs.darkensPages)
        case "inspector.chrome": Switch(on: $prefs.inspectorChrome)
        case "inspector.dark": Switch(on: $prefs.inspectorDark)
        case "tabs.layout":
            Pictures(options: TabsLayout.allCases.map { ($0, $0.title, AnyView(LayoutPicture(layout: $0))) },
                     selection: Binding(
                        get: { prefs.tabsLayout },
                        set: { layout in withAnimation(Motion.glide) { prefs.tabsLayout = layout } }
                     ))
        case "sidebar.hides": Switch(on: $prefs.sideHides)
        case "sidebar.slides": Switch(on: $prefs.slidesColumn)
        case "sidebar.foldIcons": Switch(on: $prefs.foldsToIcons)
        case "layout.cards":
            Pictures(options: [(true, "As a card", AnyView(CardPicture(card: true))),
                               (false, "Edge to edge", AnyView(CardPicture(card: false)))],
                     selection: Binding(
                        get: { prefs.cards },
                        set: { on in withAnimation(Motion.glide) { prefs.cards = on } }
                     ))
        case "layout.cardsFullScreen": Switch(on: $prefs.cardsInFullScreen)
        case "toolbar.left": Switch(on: $prefs.navigationLeft)
        case "sidebar.addressBar":
            Switch(on: Binding(
                get: { prefs.addressBar },
                set: { on in withAnimation(Motion.glide) { prefs.addressBar = on } }
            ))
        case "addressBar.full": Switch(on: $prefs.barFullAddress)
        case "tabs.compact":
            Switch(on: Binding(
                get: { prefs.compactStrip },
                set: { on in withAnimation(Motion.glide) { prefs.compactStrip = on } }
            ))
        case "sidebar.roomy":
            Segmented(options: [(true, "Roomy"), (false, "Compact")], selection: Binding(
                get: { prefs.roomyTabs },
                set: { on in withAnimation(Motion.glide) { prefs.roomyTabs = on } }
            ))
        case "sidebar.player": Switch(on: $prefs.showsPlayer)
        case "glyph": Segmented(options: Glyph.allCases.map { ($0, $0.title) }, selection: $prefs.glyph)
        case "tabs.reading": Switch(on: $prefs.showsReading)
        case "fold.loadingLine": Switch(on: $prefs.showsLoadingLine)
        case "tabs.give": Switch(on: $prefs.tabsGive)
        case "tabs.previews": Switch(on: $prefs.tabPreviews)
        case "bookmarks.bar": Switch(on: $prefs.bookmarksBar)
        case "motion.light": Switch(on: $prefs.lightMotion)
        case "motion.instant": Switch(on: $prefs.instantMotion)
        case "note.split": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func tabsControl(_ id: String) -> some View {
        switch id {
        case "tabs.newPlace":
            Picker("New tab position", selection: $prefs.newTabPlace) {
                Text("After current").tag(NewTabPlace.next)
                Text(prefs.sidebar ? "Top" : "Leftmost").tag(NewTabPlace.top)
                Text(prefs.sidebar ? "Bottom" : "Rightmost").tag(NewTabPlace.end)
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .keyChoice($prefs.newTabPlace, among: [NewTabPlace.next, .top, .end])
        case "tabs.newAfterLast": Switch(on: $prefs.newTabAfterLast)
        case "tabs.closeGoesBack": Switch(on: $prefs.closeGoesBack)
        case "tabs.undoReopens": Switch(on: $prefs.undoReopensTab)
        case "tabs.switcherBehindFirst": Switch(on: $prefs.switcherBehindFirst)
        case "tabs.switcherLeavesOutPins": Switch(on: $prefs.switcherLeavesOutPins)
        case "tabs.frontBeside": Switch(on: $prefs.frontLinksBeside)
        case "tabs.mirror": Switch(on: $prefs.mirrorsTabs)
        case "tabs.lazy": Switch(on: $prefs.lazyTabs)
        case "tabs.popupWindows": Switch(on: $prefs.popupWindows)
        case "tabs.sleep":
            VStack(alignment: .leading, spacing: 7) {
                Segmented(options: SleepChoice.allCases.map { ($0, $0.title) }, selection: $prefs.sleepChoice, wide: true)
                    .frame(maxWidth: 340)
                Text(prefs.sleepChoice.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
            }
        case "tabs.close.after":
            Picker("", selection: $prefs.tabLife) {
                ForEach(TabLife.allCases) { life in
                    Text(life.title).tag(life)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .keyChoice($prefs.tabLife, among: Array(TabLife.allCases))
        case "tabs.shortcuts": Switch(on: $prefs.showsTabShortcuts)
        case "tabs.address":
            Switch(on: Binding(
                get: { prefs.showsAddress },
                set: { on in withAnimation(Motion.glide) { prefs.showsAddress = on } }
            ))
        case "note.groups", "note.awake": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func browsingControl(_ id: String) -> some View {
        switch id {
        case "links.preview": Switch(on: $prefs.previewsLinks)
        case "search.engine":
            Picker("", selection: $prefs.engine) {
                ForEach(Engine.allCases) { engine in
                    Text(engine.title).tag(engine)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .keyChoice($prefs.engine, among: Array(Engine.allCases))
        case "search.shift":
            Picker("", selection: $prefs.shiftEngine) {
                Text("Off").tag(Engine?.none)
                Divider()
                ForEach(Engine.allCases) { engine in
                    Text(engine.title).tag(Engine?.some(engine))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .keyChoice($prefs.shiftEngine, among: [nil] + Engine.allCases.map { Optional($0) })
        case "search.suggest": Switch(on: $prefs.engineSuggests)
        case "search.keywords":
            if draft == nil {
                Pill("Add") { draft = Keyword() }
            } else {
                HStack(spacing: 6) {
                    Pill("Cancel") { draft = nil }
                    Pill("Save", filled: true) { saveDraft() }
                        .disabled(draftProblem != nil)
                        .opacity(draftProblem == nil ? 1 : 0.4)
                }
            }
        case "links.little": Switch(on: $prefs.littleLinks)
        case "links.little.tabs": Switch(on: $prefs.littleFindsTabs)
        case "reader.twins": Switch(on: $prefs.readsTwins)
        case "reader.follows": Switch(on: $prefs.readerFollowsLook)
        case "float.style": Segmented(options: FloatStyle.allCases.map { ($0, $0.title) }, selection: $prefs.floatStyle)
        case "float.own":
            Segmented(options: FloatOwn.allCases.map { ($0, $0.title) }, selection: $prefs.floatOwn, wide: true)
                .frame(maxWidth: 340)
        case "float.minimize": Switch(on: $prefs.floatMinimizes)
        case "media.click": Switch(on: $prefs.waitsForPlay)
        case "fullscreen.escapeTwice": Switch(on: $prefs.escapeTwice)
        case "fullscreen.keepsWindow": Switch(on: $prefs.keepsWindow)
        case "translate.target":
            if PageTranslator.available { TranslateTargetPicker(prefs: prefs) }
            else { Text("Requires macOS 15").foregroundStyle(Palette.muted) }
        case "pageZoom":
            // The number itself takes it back to 100%.
            Steps(stops: Preferences.zooms, value: $prefs.pageZoom, home: 1) { "\(Int(($0 * 100).rounded()))%" }
        case "pages.120": Segmented(options: FastPages.allCases.map { ($0, $0.title) }, selection: $prefs.fastPages)
        case "pages.capture": Switch(on: $prefs.capturesPages)
        case "sites.styles": SiteStylesControl(prefs: prefs)
        case "autocorrect": Switch(on: $prefs.autocorrect)
        case "inlinePredictions": Switch(on: $prefs.inlinePredictions)
        case "note.panel", "note.translate", "note.sitesearch", "note.links", "note.flick": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func spacesControl(_ id: String) -> some View {
        switch id {
        case "arc.setup":
            if let before = arcBefore, prefs.looksLikeArc {
                Pill("Undo") {
                    withAnimation(Motion.glide) { prefs.restore(before) }
                    arcBefore = nil
                    SettingsPanel.arcBefore = nil
                    browser.announce("Put back as it was")
                }
            } else if prefs.looksLikeArc {
                Always(text: "Set up")
            } else {
                Pill("Set Up", filled: true) { setUpLikeArc() }
            }
        case "arc.import":
            Pill("Bring Over…") { browser.lead(to: InternalPage(.importing, "Arc")) }
                .disabled(!arcHere)
                .opacity(arcHere ? 1 : 0.4)
        case "spaces": Switch(on: $prefs.usesSpaces)
        case "spaces.commandNumbers": Switch(on: $prefs.spacesOnCommand)
        case "profiles": Pill("New Profile…") { ProfileMenu.askNew() }
        case "profiles.oneWindow": Switch(on: $prefs.profilesInOneWindow)
        case "spaces.links": Switch(on: $prefs.sendsLinksToSpaces)
        case "pins.keep": Switch(on: $prefs.pinsKeepSite)
        case "pins.links": Segmented(options: [(PinLinks.tab, "New tab"), (PinLinks.peek, "Peek")], selection: $prefs.pinLinks)
        case "pins.list": Switch(on: $prefs.listsPins)
        case "pins.folders": Switch(on: $prefs.pinFolders)
        case "pins.commandNewTab": Switch(on: $prefs.pinCommandOpensTab)
        case "newtab.floating": Switch(on: $prefs.floatingNewTab)
        case "newtab.recent": Switch(on: $prefs.recentInNewTab)
        case "home.sites": Switch(on: $prefs.homeShowsSites)
        case "home.closed": Switch(on: $prefs.homeShowsClosed)
        case "commandbar": Switch(on: $prefs.commandBar)
        case "start.fresh": Switch(on: $prefs.startsFresh)
        case "note.sharedpins", "note.pinback": Always()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func keptControl(_ id: String) -> some View {
        switch id {
        case "passwords.open": Pill("Open…") { browser.lead(to: InternalPage(.passwords)) }
        case "passwords.yield": Switch(on: $prefs.yieldsToPasswordManager)
        case "passwords.save": Switch(on: $prefs.savesPasswords)
        case "passwords.fill": Switch(on: $prefs.fillsPasswords)
        case "passkeys": Switch(on: $prefs.passkeys)
        case "passwords.apple": Switch(on: $prefs.applePasswords)
        case "cards.fill": Switch(on: $prefs.fillsCards)
        case "cards.list": CardsList(cards: Cards.shared)
        // Turned on, macOS is asked whether Search may read Contacts; a no,
        // or no card of yours, leaves it off and says why.
        case "contacts.fill":
            Switch(on: Binding(get: { prefs.fillsContacts }, set: { on in
                guard on else { prefs.fillsContacts = false; return }
                Task { @MainActor in
                    guard await MeCard.shared.ask() else {
                        browser.announce("\(Store.name) may not read Contacts: System Settings › Privacy & Security › Contacts")
                        return
                    }
                    guard await MeCard.shared.reload() else {
                        browser.announce("No card of yours in Contacts: pick yours there, then Card › Make This My Card")
                        return
                    }
                    prefs.fillsContacts = true
                }
            }))
        case "shield": Switch(on: $prefs.shielded)
        case "shield.lists":
            if listDraft == nil {
                Pill("Add…") { listDraft = "" }
            } else {
                HStack(spacing: 6) {
                    Pill("Cancel") { listDraft = nil }
                    Pill("Add", filled: true) { addListDraft() }
                        .disabled(listDraftProblem != nil)
                        .opacity(listDraftProblem == nil ? 1 : 0.4)
                }
            }
        case "sites.keep": Switch(on: Binding(get: { !prefs.keepsSignIns }, set: { prefs.keepsSignIns = !$0 }))
        case "privacy.clickIDs": Switch(on: $prefs.removesClickIDs)
        case "popups.ads": Switch(on: $prefs.blocksPopupAds)
        case "privacy.gpc": Switch(on: $prefs.sendsPrivacySignal)
        case "privacy.telemetry": Switch(on: $prefs.sharesUsage)
        case "notifications.ask": Switch(on: $prefs.siteNotifications)
        case "privacy.forget": Pill("Forget choices") { browser.forgetCaptureChoices() }
        case "clear.history": Pill("Clear") { browser.clearHistory() }
        case "clear.cookies": Pill("Sign out of everything") { browser.clearSites() }
        case "clear.cache": Pill("Clear") { browser.clearCache() }
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func otherControl(_ id: String) -> some View {
        switch id {
        case "links.peek":
            Picker("Peek at a link", selection: $prefs.peekChoice) {
                ForEach(PeekChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .keyChoice($prefs.peekChoice, among: Array(PeekChoice.allCases))
        case "links.peek.stays": Switch(on: $prefs.peekStays)
        case "links.optionSplit": Switch(on: $prefs.optionClickSplits)
        case "autoscroll": Switch(on: $prefs.autoScroll)
        case "pages.bounce": Switch(on: $prefs.bounces)
        case "scroll.smoothWheel": Switch(on: $prefs.smoothWheel)
        case "swipe.history": Switch(on: $prefs.holdsHistory)
        case "launcher.on": Switch(on: $prefs.launcher)
        case "launcher.key": LauncherKeyBox(prefs: prefs)
        case "launcher.little": Switch(on: $prefs.launcherLittle)
        case "note.switcher": Always()
        case "updates.version": versionControl
        case "updates.auto": Switch(on: $prefs.installsUpdates)
        case "about.feedback": Pill("Send Feedback") { Links.writeFeedback() }
        case "about.notes": Pill("What's New…") { browser.lead(to: InternalPage(.notes)) }
        case "bench": Switch(on: $prefs.bench)
        default: EmptyView()
        }
    }

    // MARK: - what goes under a row

    // Rows here are siblings of the one above, at its level; lists sit
    // under its words, as pictures do, their hairlines still edge to edge.

    @ViewBuilder
    private func after(_ item: SettingsItem, searched: Bool) -> some View {
        switch item.id {
        case "search.engine":
            if prefs.engine == .custom { templateField($prefs.customEngine) }
        case "search.shift":
            if prefs.shiftEngine == .custom { templateField($prefs.shiftCustom) }
        case "search.keywords":
            keywordEditor
            // What ⌘T opens to, and the way back after an extension took
            // it. Only there while an extension offers a page.
            if !searched { HomePageLine() }
        case "shield":
            if let trouble = shield.trouble {
                Rule()
                Line(trouble, "Nothing is being blocked until this clears. Try again, or restart \(Store.name)") {
                    Pill("Try again") { shield.compile() }
                }
                .under()
            }
        case "shield.lists":
            if prefs.shielded {
                if listDraft != nil { listEditor }
                FilterListRows(lists: filterLists)
                    .padding(.leading, SettingsPanel.textInset)
                    .padding(.trailing, 14)
            }
        case "privacy.forget":
            if !searched {
                Group {
                    NotificationSites()
                    PopupSiteList(prefs: prefs)
                }
                .under()
            }
        case "passkeys":
            if !searched, !Vault.never.isEmpty {
                Rule()
                SettingRow(icon: "hand.raised.slash", title: "Sites never asked",
                           detail: "\(Vault.never.count) sites told to stop offering") {
                    Pill("Forget") {
                        Vault.never = []
                        browser.announce("Every site can ask again")
                    }
                }
            }
        // Under Full control, which is there while agents are on: the switch,
        // its level, then how an agent connects and who is always allowed.
        case "agents.full":
            if !searched, prefs.agents {
                AgentSetup()
                RememberedAgents()
            }
        case "passwords.apple":
            ApplePasswordsCard(prefs: prefs, bare: true)
                .under()
        case "profiles":
            if !searched {
                ProfileList(browser: browser)
                    .under()
            }
        case "spaces.links":
            if !searched, prefs.usesSpaces, prefs.sendsLinksToSpaces {
                SpaceRouteList(prefs: prefs)
                    .under()
            }
        case "pages.120":
            if !searched, PageTranslator.available, !prefs.translateAlways.isEmpty {
                TranslateLanguageList(prefs: prefs)
                    .under()
            }
        default:
            EmptyView()
        }
    }

    /// A custom engine's address, under the row that chose Custom.
    private func templateField(_ text: Binding<String>) -> some View {
        ZStack(alignment: .leading) {
            if text.wrappedValue.isEmpty {
                Text("https://example.com/search?q=%s")
                    .foregroundStyle(Palette.muted.opacity(0.8))
            }
            TextField("", text: text)
                .textFieldStyle(.plain)
                .foregroundStyle(Palette.ink)
        }
        .font(.system(size: 12.5))
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.leading, SettingsPanel.textInset)
        .padding(.trailing, 14)
        .padding(.bottom, 11)
    }

    @ViewBuilder
    private var keywordEditor: some View {
        if let current = draft {
            HStack(spacing: 8) {
                // Plainly examples, not an entry already there (idea 810):
                // "word" and "address", in italics, with "e.g.".
                TextField("", text: Binding(
                    get: { current.keyword },
                    set: { draft?.keyword = $0 }
                ), prompt: Text("word").italic())
                .textFieldStyle(.plain)
                .frame(width: 50)
                Text("→").foregroundStyle(Palette.muted)
                TextField("", text: Binding(
                    get: { current.template },
                    set: { draft?.template = $0 }
                ), prompt: Text("e.g. https://youtube.com/results?search_query=%s").italic())
                .textFieldStyle(.plain)
                .onSubmit(saveDraft)
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.leading, SettingsPanel.textInset)
            .padding(.trailing, 14)
            .padding(.bottom, 6)
        }
        // The one being changed is up in the editor, not here as well.
        ForEach(prefs.keywords.filter { $0.id != draft?.id }) { entry in
            HStack(spacing: 8) {
                // Clicked, a saved shortcut opens in the editor to be
                // changed, rather than deleted and written again.
                HStack(spacing: 8) {
                    Text(entry.keyword)
                        .frame(width: 50, alignment: .leading)
                    Text("→").foregroundStyle(Palette.muted)
                    Text(entry.template)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
                .onTapGesture { draft = entry }
                .help("Click to change")
                Button {
                    prefs.keywords.removeAll { $0.id == entry.id }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.faint)
                }
                .buttonStyle(PressStyle())
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .padding(.leading, SettingsPanel.textInset)
            .padding(.trailing, 14)
            .padding(.bottom, 6)
        }
    }

    /// An address to add, or a file to choose instead.
    private var listEditor: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField("https://easylist.to/easylist/easylist.txt", text: Binding(
                    get: { listDraft ?? "" },
                    set: { listDraft = $0 }
                ))
                .textFieldStyle(.plain)
                .onSubmit(addListDraft)
                Pill("Choose File…") { chooseListFile() }
            }
            .font(.system(size: 12.5))
            .foregroundStyle(Palette.ink)
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            if let problem = listDraftProblem, !(listDraft ?? "").isEmpty {
                Text(problem)
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.muted)
                    .padding(.leading, 10)
            }
        }
        .padding(.leading, SettingsPanel.textInset)
        .padding(.trailing, 14)
        .padding(.bottom, 6)
    }

    private var listDraftProblem: String? {
        guard let listDraft else { return nil }
        return filterLists.problem(with: listDraft)
    }

    private func addListDraft() {
        guard let typed = listDraft, listDraftProblem == nil else { return }
        filterLists.add(typed)
        listDraft = nil
    }

    private func chooseListFile() {
        let panel = NSOpenPanel()
        panel.message = "Choose a filter list: Adblock Plus syntax, or a hosts file"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        listDraft = url.path
        addListDraft()
    }

    /// Checked when it's saved, not as it's typed into the list: a shortcut
    /// only exists once its address is one it's safe to send words to.
    private var draftProblem: String? {
        guard let draft else { return nil }
        return Keyword.problem(word: draft.keyword, template: draft.template,
                               among: prefs.keywords.filter { $0.id != draft.id })
    }

    private var keywordDetail: String {
        guard let draft else { return SettingsIndex.item("search.keywords")?.detail ?? "" }
        if draft.keyword.isEmpty, draft.template.isEmpty {
            return "Type a word, like yt, then the site's search address with %s where the words you type go"
        }
        return draftProblem ?? "\(draft.keyword.trimmingCharacters(in: .whitespacesAndNewlines)) will search \(draft.name)"
    }

    private func saveDraft() {
        guard let current = draft, draftProblem == nil else { return }
        let saved = Keyword(
            id: current.id,
            keyword: current.keyword.trimmingCharacters(in: .whitespacesAndNewlines),
            template: Keyword.address(current.template)
        )
        // One being changed keeps its place in the list.
        if let index = prefs.keywords.firstIndex(where: { $0.id == saved.id }) {
            prefs.keywords[index] = saved
        } else {
            prefs.keywords.append(saved)
        }
        draft = nil
    }

    /// Said plainly: turned on, what you type leaves the Mac as you type it.
    private var suggestDetail: String {
        let name = prefs.engine.name(custom: prefs.customEngine)
        guard EngineSuggest.endpoint(for: prefs.engine) != nil else {
            return "A custom engine has no suggestions to give, so nothing is sent"
        }
        return "What you type is sent to \(name) as you type"
    }

    private var searchDetail: String {
        guard prefs.engine == .custom else { return "Where words that aren't an address go" }
        guard Engine.accepts(Engine.written(prefs.customEngine)) else {
            return "An http or https address with %s where the words go. Until then, Google"
        }
        return "Words go to \(prefs.engine.name(custom: prefs.customEngine))"
    }

    private var shiftDetail: String {
        guard let engine = prefs.shiftEngine else {
            return SettingsIndex.item("search.shift")?.detail ?? ""
        }
        guard engine == .custom else { return "Shift-Return sends what you typed to \(engine.title)" }
        guard Engine.accepts(Engine.written(prefs.shiftCustom)) else {
            return "An http or https address with %s where the words go. Until then, Google"
        }
        return "Shift-Return sends what you typed to \(engine.name(custom: prefs.shiftCustom))"
    }

    /// Says so when a password manager extension has taken the saving over.
    private var savingDetail: String {
        if #available(macOS 15.4, *), let name = Extensions.shared.passwordSavingTakenBy {
            return "\(name) does the saving; it asked \(Store.name) not to offer"
        }
        return "Asked once per site, never again for a site you refuse"
    }

    private func setUpLikeArc() {
        let before = prefs.arcSnapshot
        let changed = withAnimation(Motion.glide) { prefs.setUpLikeArc() }
        arcBefore = before
        SettingsPanel.arcBefore = before
        browser.announce(changed.isEmpty ? "Already set up like Arc" : "Turned on: " + changed.joined(separator: ", "))
    }

    // MARK: - about

    private var aboutHeader: some View {
        HStack(spacing: 14) {
            AppMark(height: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(Store.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text(Updater.official ? "by Office Commun · version \(Updater.version)"
                                      : "a fork of Search by Office Commun · version \(Updater.version)")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.muted)
            }
        }
    }

    /// The version line follows the newer build from found to fetched to
    /// in place; with none, it is simply this one.
    private var versionTitle: String {
        switch updater.stage {
        case .none: return "Updates"
        case .fetching(let next): return "\(Store.name) \(next.version) is downloading…"
        case .ready(let next): return "\(Store.name) \(next.version) is ready"
        case .offered(let next), .waiting(let next): return "\(Store.name) \(next.version) is out"
        }
    }

    private var versionDetail: String {
        switch updater.stage {
        case .none:
            return updater.lastChecked.map { "Checked \($0.formatted(.relative(presentation: .named))), every hour on its own" }
                ?? "Checked every hour on its own"
        case .fetching(let next):
            return next.notes ?? "Quietly, in the background. Nothing you have set is touched"
        case .ready(let next):
            return next.notes ?? "It's there the next time you open \(Store.name)"
        case .offered(let next):
            return next.notes ?? "Open the disk image, the same as the first time"
        case .waiting(let next):
            return next.notes ?? "Checked and put in place when you press Install"
        }
    }

    @ViewBuilder
    private var versionControl: some View {
        switch updater.stage {
        case .none:
            Pill(updater.checking ? "Checking…" : "Check now") {
                updater.check { found in
                    if found == nil { browser.announce("This is the latest one") }
                }
            }
            .disabled(updater.checking)
        case .fetching:
            Ring(size: 12)
        case .ready:
            Pill("Relaunch now", filled: true) { updater.relaunch() }
        case .offered:
            Pill(updater.fetchingDisk ? "Downloading…" : "Download", filled: true) { updater.openDisk() }
                .disabled(updater.fetchingDisk)
        case .waiting:
            Pill("Install", filled: true) { updater.install() }
        }
    }

    // MARK: - doing

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = prefs.downloads
        panel.prompt = "Use this folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        prefs.downloads = url
    }
}

// MARK: - pieces

private extension View {
    /// A list under a row's words (sites, profiles, languages): its lines
    /// start where the row's title does, and its hairlines are pulled back
    /// out to the card's left edge, as every other one in Settings.
    func under() -> some View {
        padding(.leading, SettingsPanel.listInset)
            .environment(\.ruleInset, -SettingsPanel.listInset)
    }
}

/// A group of a section: its small heading with an icon, then its card.
/// No line under the heading: the rows say what they do.
private struct RoomySettingsKey: EnvironmentKey {
    static let defaultValue = false
}

private struct SettingTitleKey: EnvironmentKey {
    static let defaultValue = ""
}

extension EnvironmentValues {
    /// The title of the row a control is in, for its name to VoiceOver
    /// and to the test bench.
    var settingTitle: String {
        get { self[SettingTitleKey.self] }
        set { self[SettingTitleKey.self] = newValue }
    }

    /// Appearance › Size is Roomy: Settings' rows taller, its words larger
    /// and its sections further apart.
    var roomySettings: Bool {
        get { self[RoomySettingsKey.self] }
        set { self[RoomySettingsKey.self] = newValue }
    }
}

/// The foot of a section: Advanced, and how many settings are folded
/// under it. A quiet line rather than a card, so the eye stops at the
/// settings above it; the chevron turns as it opens.
struct AdvancedFold: View {
    let open: Bool
    let count: Int
    let act: () -> Void
    @State private var hovering = false
    @Environment(\.roomySettings) private var roomy

    var body: some View {
        Button(action: act) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.system(size: roomy ? 11 : 10, weight: .semibold))
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 12)
                Text("Advanced")
                    .font(.system(size: roomy ? 14 : 13, weight: .medium))
                if !open, count > 0 {
                    Text(count == 1 ? "1 more setting" : "\(count) more settings")
                        .font(.system(size: roomy ? 13 : 12))
                        .foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovering || open ? Palette.ink : Palette.ink.opacity(0.72))
            .padding(.horizontal, 14)
            .frame(height: roomy ? 44 : 36)
            .background(hovering ? Palette.hover : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(PressStyle(scale: 0.99))
        .focusable(false)
        .keyStop(corner: 10, act: act)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
        .animation(Motion.settle, value: open)
        .accessibilityLabel(open ? "Hide advanced settings" : "Show advanced settings")
    }
}

struct GroupBlock<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: () -> Content
    @Environment(\.roomySettings) private var roomy

    var body: some View {
        // Three levels the eye can tell apart at a glance: this heading,
        // larger and heavier than a row's title, which is in turn darker
        // than the line under it. It was small grey capitals, the same
        // weight as the words around it, and a page read as one long list.
        VStack(alignment: .leading, spacing: roomy ? 12 : 9) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: roomy ? 13.5 : 12, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .frame(width: roomy ? 18 : 16)
                Text(title)
                    .font(.system(size: roomy ? 16 : 14.5, weight: .semibold))
                    .foregroundStyle(Palette.ink)
            }
            .padding(.leading, 2)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            content()
        }
    }
}

/// One setting: what it is, one line on what it does (the rest behind the
/// (i)), and its control. A wide control goes under the words. No icon of
/// its own: the group's heading has one, and a tile on every row made a
/// page of thirty of them read as a wall of little squares.
struct SettingRow<Control: View>: View {
    let icon: String
    let title: String
    let detail: String
    var more: String? = nil
    var wide = false
    var lit = false
    @ViewBuilder let control: () -> Control

    @State private var open = false
    @State private var explaining = false
    /// Roomy: taller, with larger words, its text where it was across
    /// (SettingsPanel.textInset), so what goes under it still lines up.
    @Environment(\.roomySettings) private var roomy

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: roomy ? 3 : 2) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.system(size: roomy ? 14 : 13))
                            .foregroundStyle(Palette.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if more != nil {
                            Button { withAnimation(Motion.quick) { open.toggle() } } label: {
                                Image(systemName: open || explaining ? "info.circle.fill" : "info.circle")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Palette.muted.opacity(0.8))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            .focusable(false)
                            .keyStop(corner: 4,
                                     act: { withAnimation(Motion.quick) { open.toggle() } },
                                     focus: { on in withAnimation(Motion.quick) { explaining = on } })
                            .help(more ?? "")
                            .accessibilityLabel("More about \(title)")
                            .accessibilityValue(open ? "Showing" : "")
                        }
                    }
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.system(size: roomy ? 12.5 : 11.5))
                            .foregroundStyle(Palette.muted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // What the (i) says shows under the words while it
                    // has focus, as its tooltip would under the pointer.
                    if open || explaining, let more {
                        Text(more)
                            .font(.system(size: roomy ? 12.5 : 11.5))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 3)
                            .transition(.opacity)
                    }
                }
                Spacer(minLength: 8)
                if !wide { control().environment(\.settingTitle, title) }
            }
            if wide {
                control().environment(\.settingTitle, title)
            }
        }
        .padding(.leading, SettingsPanel.textInset)
        .padding(.trailing, 14)
        .padding(.vertical, roomy ? 14 : 10)
        .background(lit ? Palette.hover : .clear)
    }
}

/// For a feature that is simply there: no switch, a quiet word.
struct Always: View {
    var text = "Always on"
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Palette.wash, in: Capsule())
    }
}

/// Choices shown as small pictures, as macOS's own Appearance pane has
/// them: a ring around the one picked, its name under each.
struct Pictures<Option: Hashable>: View {
    let options: [(Option, String, AnyView)]
    @Binding var selection: Option
    @Environment(\.settingTitle) private var title

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ForEach(options, id: \.0) { option, title, picture in
                let on = option == selection
                Button { withAnimation(Motion.settle) { selection = option } } label: {
                    VStack(spacing: 6) {
                        picture
                            .frame(width: 76, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Palette.hairline, lineWidth: 1)
                            )
                            .padding(3)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9.5, style: .continuous)
                                    .strokeBorder(on ? Palette.ink : .clear, lineWidth: 2)
                            )
                        Text(title)
                            .font(.system(size: 11.5, weight: on ? .medium : .regular))
                            .foregroundStyle(on ? Palette.ink : Palette.muted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .focusable(false)
            }
        }
        .padding(2)
        .keyStop(corner: 10, move: { direction in
            if let to = options.map(\.0).step(from: selection, direction) {
                withAnimation(Motion.settle) { selection = to }
            }
        })
        .padding(-2)
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.0) { option, name, _ in Text(name).tag(option) }
            }
            .pickerStyle(.radioGroup)
        }
    }
}

/// A window in miniature with the tabs where a layout puts them.
private struct LayoutPicture: View {
    let layout: TabsLayout

    var body: some View {
        let tab = Palette.ink.opacity(0.22)
        let lit = Palette.ink.opacity(0.55)
        ZStack {
            Palette.wash
            switch layout {
            case .top:
                VStack(spacing: 4) {
                    HStack(spacing: 3) {
                        lights
                        Capsule().fill(lit).frame(width: 14, height: 4)
                        Capsule().fill(tab).frame(width: 14, height: 4)
                        Capsule().fill(tab).frame(width: 10, height: 4)
                        Spacer(minLength: 0)
                    }
                    page
                }
                .padding(5)
            case .left, .right:
                HStack(spacing: 4) {
                    if layout == .right { page }
                    VStack(alignment: .leading, spacing: 3) {
                        if layout == .left { lights } else { Color.clear.frame(height: 3) }
                        Capsule().fill(lit).frame(width: 16, height: 3.5)
                        Capsule().fill(tab).frame(width: 16, height: 3.5)
                        Capsule().fill(tab).frame(width: 12, height: 3.5)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 18)
                    if layout == .left { page }
                }
                .padding(5)
            case .icons:
                // A narrow column of squares, one under the other: the
                // tabs' icons, no titles.
                HStack(spacing: 4) {
                    VStack(spacing: 3) {
                        VStack(spacing: 1.5) {
                            ForEach(0..<3) { _ in Circle().fill(Palette.ink.opacity(0.25)).frame(width: 3, height: 3) }
                        }
                        .padding(.bottom, 1)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(lit).frame(width: 6, height: 6)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(tab).frame(width: 6, height: 6)
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(tab).frame(width: 6, height: 6)
                        Spacer(minLength: 0)
                    }
                    .frame(width: 8)
                    page
                }
                .padding(5)
            }
        }
    }

    private var lights: some View {
        HStack(spacing: 1.5) {
            ForEach(0..<3) { _ in Circle().fill(Palette.ink.opacity(0.25)).frame(width: 3, height: 3) }
        }
    }

    private var page: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Palette.ground)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Capsule().fill(Palette.ink.opacity(0.18)).frame(width: 22, height: 3)
                    Capsule().fill(Palette.ink.opacity(0.1)).frame(width: 30, height: 2.5)
                    Capsule().fill(Palette.ink.opacity(0.1)).frame(width: 26, height: 2.5)
                }
                .padding(5)
            }
    }
}

/// The page as a card, or reaching the window's edges.
private struct CardPicture: View {
    let card: Bool

    var body: some View {
        HStack(spacing: card ? 4 : 0) {
            VStack(alignment: .leading, spacing: 3) {
                Capsule().fill(Palette.ink.opacity(0.55)).frame(width: 15, height: 3.5)
                Capsule().fill(Palette.ink.opacity(0.22)).frame(width: 15, height: 3.5)
                Capsule().fill(Palette.ink.opacity(0.22)).frame(width: 11, height: 3.5)
                Spacer(minLength: 0)
            }
            .padding(.top, 8)
            .padding(.leading, card ? 0 : 5)
            .frame(width: card ? 17 : 22, alignment: .leading)
            if !card { Rectangle().fill(Palette.hairline).frame(width: 1) }
            RoundedRectangle(cornerRadius: card ? 4 : 0, style: .continuous)
                .fill(Palette.ground)
                .shadow(color: .black.opacity(card ? 0.12 : 0), radius: 1.5, y: 0.5)
        }
        .padding(card ? 5 : 0)
        .background(card ? Palette.wash : Palette.ground)
    }
}

/// Light, dark, or both halves for Auto: drawn in the look itself, not in
/// the one Search is in now.
private struct LookPicture: View {
    let look: Look

    var body: some View {
        switch look {
        case .light: Window(dark: false)
        case .dark: Window(dark: true)
        default:
            ZStack {
                Window(dark: false)
                Window(dark: true).mask(HStack(spacing: 0) { Color.clear; Color.black })
            }
        }
    }

    private struct Window: View {
        let dark: Bool
        var body: some View {
            let ground = Color(white: dark ? 0.11 : 1)
            let wash = Color(white: dark ? 0.17 : 0.93)
            let ink = Color(white: dark ? 0.93 : 0.09)
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 3) {
                    Capsule().fill(ink.opacity(0.55)).frame(width: 14, height: 3.5)
                    Capsule().fill(ink.opacity(0.2)).frame(width: 14, height: 3.5)
                    Spacer(minLength: 0)
                }
                .padding(.top, 8)
                .frame(width: 16)
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(ground)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            Capsule().fill(ink.opacity(0.4)).frame(width: 20, height: 3)
                            Capsule().fill(ink.opacity(0.18)).frame(width: 28, height: 2.5)
                        }
                        .padding(5)
                    }
            }
            .padding(5)
            .background(wash)
        }
    }
}

/// A row of choices in a grey track, one of them lifted out in white. The
/// white slides to the one you pick rather than appearing there.
struct Segmented<Option: Hashable>: View {
    let options: [(Option, String)]
    @Binding var selection: Option
    /// True when the control has the whole width to itself, so the choices
    /// share it evenly instead of each taking only what its word needs.
    var wide = false
    /// A size up, for Roomy: asked for, or Settings' own Roomy.
    var large = false
    @Environment(\.roomySettings) private var roomy
    private var big: Bool { large || roomy }

    @Namespace private var slide
    @Environment(\.settingTitle) private var title

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { option, title in
                Text(title)
                    .font(.system(size: big ? 13 : 11.5, weight: option == selection ? .medium : .regular))
                    .foregroundStyle(option == selection ? Palette.ink : Palette.muted)
                    .lineLimit(1)
                    .fixedSize(horizontal: !wide, vertical: false)
                    .frame(maxWidth: wide ? .infinity : nil)
                    .padding(.horizontal, wide ? 4 : big ? 12 : 10)
                    .padding(.vertical, big ? 7 : 5)
                    .background {
                        if option == selection {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Palette.ground)
                                .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "chosen", in: slide)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .onTapGesture {
                        withAnimation(Motion.settle) { selection = option }
                    }
            }
        }
        .padding(2)
        .background(Palette.wash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .animation(Motion.settle, value: selection)
        // One stop for the row; the arrows choose, as in macOS's own.
        .keyStop(corner: 9, move: { direction in
            if let to = options.map(\.0).step(from: selection, direction) {
                withAnimation(Motion.settle) { selection = to }
            }
        })
        .accessibilityRepresentation {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.0) { option, name in Text(name).tag(option) }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// On or off, in ink rather than in blue.
struct Switch: View {
    @Binding var on: Bool
    @Environment(\.settingTitle) private var title
    /// A size up in Roomy, as the rows are.
    @Environment(\.roomySettings) private var roomy

    var body: some View {
        Capsule()
            .fill(on ? Palette.ink : Palette.faint)
            .frame(width: roomy ? 38 : 30, height: roomy ? 22 : 18)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle()
                    .fill(Palette.ground)
                    .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                    .padding(2)
            }
            .contentShape(Capsule())
            .onTapGesture { withAnimation(Motion.settle) { on.toggle() } }
            .animation(Motion.settle, value: on)
            .keyStop(corner: nil) { withAnimation(Motion.settle) { on.toggle() } }
            .accessibilityRepresentation { Toggle(title, isOn: $on).toggleStyle(.switch) }
    }
}

/// A value moved one stop at a time: − and + either side of it, in the same
/// outlined capsule as a pill. Pressing the value itself takes it home.
struct Steps: View {
    let stops: [Double]
    @Binding var value: Double
    let home: Double
    let label: (Double) -> String

    /// The nearest stop either way — a value between stops, from before
    /// there were stops, still moves to a round one.
    private var below: Double? { stops.last { $0 < value - 0.001 } }
    private var above: Double? { stops.first { $0 > value + 0.001 } }

    var body: some View {
        HStack(spacing: 0) {
            Step(icon: "minus", to: below) { value = $0 }
            Button { value = home } label: {
                Text(label(value))
                    .font(.system(size: roomy ? 13 : 11.5))
                    .monospacedDigit()
                    .foregroundStyle(Palette.ink)
                    .frame(minWidth: roomy ? 42 : 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .focusable(false)
            .help("Back to \(label(home))")
            Step(icon: "plus", to: above) { value = $0 }
        }
        .padding(.horizontal, 2)
        .frame(height: roomy ? 30 : 24)
        .background(Palette.ground, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
        // One stop: the arrows step it, Return takes it home.
        .keyStop(corner: nil, act: { value = home }, move: { direction in
            if let to = direction == .left || direction == .down ? below : above { value = to }
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(label(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if let above { value = above }
            case .decrement: if let below { value = below }
            @unknown default: break
            }
        }
    }

    @Environment(\.roomySettings) private var roomy
    @Environment(\.settingTitle) private var title

    private struct Step: View {
        let icon: String
        let to: Double?
        let act: (Double) -> Void
        @State private var hovering = false
        @Environment(\.roomySettings) private var roomy

        var body: some View {
            Button { if let to { act(to) } } label: {
                Image(systemName: icon)
                    .font(.system(size: roomy ? 10.5 : 9, weight: .semibold))
                    .foregroundStyle(to == nil ? Palette.faint : Palette.ink)
                    .frame(width: roomy ? 26 : 20, height: roomy ? 26 : 20)
                    .background(hovering && to != nil ? Palette.hover : .clear, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PressStyle())
            .focusable(false)
            .disabled(to == nil)
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
        }
    }
}

/// A small capsule that does one thing. Outlined by default; filled in ink
/// when it is the thing you came here to press.
struct Pill: View {
    let title: String
    var filled = false
    var tint: Color = Palette.ink
    /// A size up, for a bar that is (the small window for a link, Roomy).
    var large = false
    let action: () -> Void

    @State private var hovering = false
    /// Settings' Roomy (and the pages that follow it) sizes every pill up.
    @Environment(\.roomySettings) private var roomy
    private var big: Bool { large || roomy }

    init(_ title: String, filled: Bool = false, tint: Color = Palette.ink, large: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.filled = filled
        self.tint = tint
        self.large = large
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: big ? 13 : 11.5))
                .foregroundStyle(filled ? Palette.ground : tint)
                .padding(.horizontal, big ? 13 : 10)
                .padding(.vertical, big ? 7 : 5)
                .background(filled ? Palette.ink : (hovering ? Palette.hover : Palette.ground), in: Capsule())
                .overlay(Capsule().strokeBorder(filled ? .clear : Palette.hairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .focusable(false)
        .keyStop(corner: nil, act: action)
        .onHover { hovering = $0 }
        .animation(Motion.quick, value: hovering)
    }
}

/// Settings › Privacy: the filter lists added to the blocker, each with what
/// it came to, when it was last fetched, and what went wrong if anything did.
private struct FilterListRows: View {
    @ObservedObject var lists: FilterLists

    @Environment(\.roomySettings) private var roomy

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !lists.sources.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(lists.sources.enumerated()), id: \.element.id) { index, source in
                        if index > 0 { WellRule() }
                        FilterListRow(source: source, working: lists.working.contains(source.id), lists: lists)
                    }
                }
                .well()
            }
            let suggestions = lists.suggestions
            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(lists.sources.isEmpty ? "Popular lists" : "More lists")
                        .font(.system(size: roomy ? 12 : 11, weight: .medium))
                        .foregroundStyle(Palette.muted)
                        .padding(.leading, 2)
                    VStack(spacing: 0) {
                        ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                            if index > 0 { WellRule() }
                            HStack(spacing: 10) {
                                WellTile(symbol: "plus")
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(suggestion.name)
                                        .font(.system(size: roomy ? 13.5 : 12.5))
                                        .foregroundStyle(Palette.ink)
                                    Text(suggestion.what)
                                        .font(.system(size: roomy ? 12 : 11))
                                        .foregroundStyle(Palette.muted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .help(suggestion.origin)
                                Spacer(minLength: 8)
                                WellButton(title: "Add") { lists.add(suggestion.origin) }
                                    .accessibilityLabel("Add \(suggestion.name)")
                            }
                            .padding(.leading, 10)
                            .padding(.trailing, 6)
                            .padding(.vertical, roomy ? 9 : 8)
                        }
                    }
                    .well()
                }
            }
        }
        .padding(.bottom, 10)
    }
}

private struct FilterListRow: View {
    let source: FilterLists.Source
    let working: Bool
    let lists: FilterLists
    @State private var open = false
    @Environment(\.roomySettings) private var roomy

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                WellTile(symbol: source.isFile ? "doc.text" : "shield.lefthalf.filled", dim: !source.on)
                VStack(alignment: .leading, spacing: 1) {
                    Text(source.name)
                        .font(.system(size: roomy ? 13.5 : 12.5))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    status
                }
                .help(source.origin)
                Spacer(minLength: 8)
                if working {
                    ProgressView().controlSize(.small)
                } else {
                    icon("arrow.clockwise", help: source.isFile ? "Read the file again" : "Update now") {
                        lists.refresh(source.id)
                    }
                }
                if source.skipped > 0 {
                    icon(open ? "info.circle.fill" : "info.circle", help: "What was skipped, and why") {
                        withAnimation(Motion.quick) { open.toggle() }
                    }
                }
                Switch(on: Binding(get: { source.on }, set: { lists.turn(source.id, on: $0) }))
                icon("xmark.circle.fill", help: "Remove") { lists.remove(source.id) }
            }
            if open { skipped.padding(.leading, roomy ? 38 : 36) }
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.vertical, roomy ? 9 : 8)
    }

    /// What it came to, or what's wrong: the trouble and the near-limit
    /// warning stand out from the quiet count.
    @ViewBuilder
    private var status: some View {
        if working {
            note(source.rules == nil ? "Fetching and converting…" : "Updating…")
        } else if let trouble = source.trouble {
            warning(lists.compiled(source.id) ? "\(trouble). The last good version still blocks" : trouble)
        } else if let rules = source.rules {
            VStack(alignment: .leading, spacing: 2) {
                note("\(rules.formatted()) rules from \(source.used?.formatted() ?? "0") filters"
                     + (source.skipped > 0 ? ", \(source.skipped.formatted()) skipped" : "")
                     + (source.fetched.map { ", updated \(FilterListRow.when($0))" } ?? ""))
                if source.nearLimit {
                    warning("Near WebKit's limit of \(FilterList.limit.formatted()) rules for one list")
                }
            }
        }
    }

    private var skipped: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("WebKit has no way to do these, so they were left out:")
                .padding(.bottom, 2)
            ForEach(source.dropped.sorted { $0.value > $1.value }.prefix(8), id: \.key) { why, count in
                Text("\(count.formatted())  \(why)")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Palette.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "just now" for the last minute: Apple's wording said "in 0 seconds"
    /// for a time a hair ahead of the clock, as the sync line did.
    static func when(_ date: Date) -> String {
        Date().timeIntervalSince(date) < 60 ? "just now" : ago.localizedString(for: date, relativeTo: Date())
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: roomy ? 12 : 11))
            .foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func icon(_ name: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 12))
                .foregroundStyle(name == "xmark.circle.fill" ? Palette.faint : Palette.muted)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(help)
        .accessibilityLabel(help)
    }

    static let ago: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter
    }()
}

/// Settings › General › Your other devices: the devices that sync, in a
/// well under the row's words, so they read as the row's own and not rows
/// of their own. The one heard from last first, each with its kind, when
/// that was, and Remove.
struct DeviceList: View {
    @ObservedObject var sync: Sync
    @Environment(\.roomySettings) private var roomy

    var body: some View {
        let now = Date().timeIntervalSince1970
        let devices = sync.otherDevices
        if !devices.isEmpty {
            DeviceWell(devices: devices, now: now) { sync.forget(device: $0) }
        }
    }

    /// "Active now", "Last seen 2 days ago", and for one quiet longer than
    /// Send to waits, that it's no longer there.
    static func said(_ device: TabTarget, now: Double) -> String {
        let seen = SyncTabs.seen(device.seen, now: now)
        let when = seen == "active now" ? "Active now" : "Last \(seen)"
        return now - device.seen < SyncTabs.reach ? when : "\(when), so it's left out of Send to"
    }
}

/// The well itself, apart from Sync, so the bench can draw it.
struct DeviceWell: View {
    let devices: [TabTarget]
    let now: Double
    let remove: (String) -> Void
    @Environment(\.roomySettings) private var roomy

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(devices.enumerated()), id: \.element.id) { index, device in
                if index > 0 { WellRule() }
                DeviceLine(device: device, now: now) { remove(device.device) }
            }
        }
        .well()
        .padding(.top, 2)
    }
}

private struct DeviceLine: View {
    let device: TabTarget
    let now: Double
    let remove: () -> Void
    @Environment(\.roomySettings) private var roomy

    private var active: Bool { now - device.seen < 5 * 60 }

    var body: some View {
        HStack(spacing: 10) {
            WellTile(symbol: device.phone ? "iphone" : "laptopcomputer")
            VStack(alignment: .leading, spacing: 1) {
                Text(device.name)
                    .font(.system(size: roomy ? 13.5 : 12.5))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    if active {
                        Circle().fill(Palette.safe).frame(width: 6, height: 6)
                    }
                    Text(DeviceList.said(device, now: now))
                        .font(.system(size: roomy ? 12 : 11))
                        .foregroundStyle(Palette.muted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            WellButton(title: "Remove", action: remove)
                .accessibilityLabel("Remove \(device.name)")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, roomy ? 9 : 8)
    }
}

/// Settings › Privacy: the sites allowed to send notifications, each with a
/// way to take it back.
private struct NotificationSites: View {
    @ObservedObject private var notifications = SiteNotifications.shared

    var body: some View {
        let sites = SiteNotifications.allowed
        if !sites.isEmpty {
            ForEach(sites, id: \.self) { site in
                Rule()
                Line(URL(string: site).map(SiteCard.site) ?? site, "Can send notifications") {
                    Pill("Remove") { SiteNotifications.forget(site) }
                }
            }
        }
    }
}

/// The top of Settings › AI & Agents: what an agent can do in Quo, and
/// a small picture of one at work in a column of tabs, the
/// pointer moving from tab to tab with the dot a tab wears while an agent
/// works in it (AgentMark).
private struct AgentsCard: View {
    @ObservedObject var prefs: Preferences
    let roomy: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var step = 0
    private let tick = Timer.publish(every: 1.8, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: roomy ? 11 : 9) {
                Text("\(Store.name), run by your agents")
                    .font(.system(size: roomy ? 22 : 20, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text("Claude Code, Codex or any agent on your Mac can use \(Store.name) the way you do: open and sort tabs, spaces and windows, work in pages with your sign-ins, run every menu command and change settings, over MCP.")
                    .font(.system(size: roomy ? 13.5 : 12.5))
                    .foregroundStyle(Palette.ink.opacity(0.72))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            AgentsPicture(row: [1, 3, 2][step])
                .frame(width: 176, height: 134)
        }
        .padding(roomy ? 26 : 22)
        .background {
            ZStack {
                Palette.wash
                // A soft light from the picture's side, and a sheen across.
                RadialGradient(colors: [Color.accentColor.opacity(scheme == .dark ? 0.16 : 0.10), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 340)
                LinearGradient(colors: [Palette.ink.opacity(scheme == .dark ? 0.05 : 0.025), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(LinearGradient(colors: [Color.accentColor.opacity(0.35), Palette.hairline, Palette.hairline],
                                             startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: 1)
        )
        .onReceive(tick) { _ in
            guard !Motion.reduced else { return }
            withAnimation(.spring(response: 0.7, dampingFraction: 1)) { step = (step + 1) % 3 }
        }
    }
}

/// A column of tabs with an agent at work: the pointer on one, that tab
/// lit and wearing the agent's dot.
private struct AgentsPicture: View {
    let row: Int
    private let widths: [CGFloat] = [88, 64, 100, 56]
    private static let top: CGFloat = 30
    private static let pitch: CGFloat = 25

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.ground)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.16), radius: 16, y: 8)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { _ in Circle().fill(Palette.muted.opacity(0.3)).frame(width: 6, height: 6) }
                }
                .frame(height: 13, alignment: .top)
                ForEach(0..<4, id: \.self) { i in
                    let lit = i == row
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Palette.muted.opacity(lit ? 0.75 : 0.3))
                            .frame(width: 11, height: 11)
                            .overlay(alignment: .bottomTrailing) {
                                if lit {
                                    Circle().fill(Color.accentColor).frame(width: 5, height: 5)
                                        .padding(1).background(Circle().fill(Palette.ground)).offset(x: 3, y: 3)
                                        .transition(.opacity)
                                }
                            }
                        Capsule().fill(Palette.muted.opacity(lit ? 0.55 : 0.22)).frame(width: widths[i], height: 5)
                    }
                    .padding(.horizontal, 7)
                    .frame(width: 150, height: 20, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.ink.opacity(lit ? 0.07 : 0)))
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 10)
            Image(systemName: "cursorarrow")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                .offset(x: 26 + widths[row] - 10, y: Self.top + CGFloat(row) * Self.pitch + 4)
        }
        .accessibilityHidden(true)
    }
}

/// How any MCP agent connects to Quo: one-click setup for top-tier agents plus
/// agent-agnostic stdio command and JSON config, styled to match FilterListRows.
private struct AgentSetup: View {
    @State private var status: [AgentMCP.Client: String] = [:]
    @State private var working: Set<AgentMCP.Client> = []
    @State private var copied: String?
    @State private var open: Set<String> = []
    @Environment(\.roomySettings) private var roomy

    private func copy(_ text: String, tag: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = tag
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if copied == tag { copied = nil }
        }
    }

    private func toggle(_ id: String) {
        withAnimation(Motion.quick) {
            if open.contains(id) { open.remove(id) } else { open.insert(id) }
        }
    }

    private func infoIcon(_ id: String, help: String) -> some View {
        Button { toggle(id) } label: {
            Image(systemName: open.contains(id) ? "info.circle.fill" : "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(Palette.muted)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(help)
    }

    var body: some View {
        Rule()
        SettingRow(icon: "puzzlepiece.extension", title: "Connect an agent",
                   detail: "Built-in stdio MCP server, works with multiple agents at once",
                   more: "\(Store.name)'s MCP server is the app itself, started with --mcp. Use Add for a supported client below, or copy the stdio command or JSON config for any other MCP client.") {
            EmptyView()
        }
        VStack(spacing: 0) {
            ForEach(Array(AgentMCP.Client.allCases.enumerated()), id: \.element.id) { index, client in
                if index > 0 { WellRule() }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        WellTile(symbol: client.symbol)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(client.title)
                                .font(.system(size: roomy ? 13.5 : 12.5))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            Text(status[client] ?? client.summary)
                                .font(.system(size: roomy ? 12 : 11))
                                .foregroundStyle(Palette.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .help(client.detail)
                        Spacer(minLength: 8)
                        infoIcon(client.id, help: "Show command")
                        WellButton(title: copied == client.id ? "Copied" : "Copy") {
                            copy(client.detail, tag: client.id)
                        }
                        if working.contains(client) {
                            ProgressView().controlSize(.small).padding(.horizontal, 8)
                        } else {
                            WellButton(title: "Add") {
                                working.insert(client)
                                status[client] = "Adding…"
                                AgentMCP.add(client) { said in
                                    working.remove(client)
                                    status[client] = said
                                }
                            }
                        }
                    }
                    if open.contains(client.id) {
                        Text(client.detail)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Palette.muted)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, roomy ? 38 : 36)
                            .padding(.trailing, 4)
                    }
                }
                .padding(.leading, 10)
                .padding(.trailing, 8)
                .padding(.vertical, roomy ? 9 : 8)
            }

            WellRule()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    WellTile(symbol: "chevron.left.forwardslash.chevron.right")
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Any other MCP client")
                            .font(.system(size: roomy ? 13.5 : 12.5))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Text("Grok Build, Claude Desktop, Windsurf, Zed, VS Code, OpenCode…")
                            .font(.system(size: roomy ? 12 : 11))
                            .foregroundStyle(Palette.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    infoIcon("generic", help: "Show command and JSON config")
                    WellButton(title: copied == "cmd" ? "Copied" : "Copy command") {
                        copy(AgentMCP.stdioCommand, tag: "cmd")
                    }
                    WellButton(title: copied == "json" ? "Copied" : "Copy JSON") {
                        copy(AgentMCP.mcpJSON, tag: "json")
                    }
                }
                if open.contains("generic") {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Command: \(AgentMCP.executable)")
                        Text("Args: --mcp")
                        Text(AgentMCP.mcpJSON)
                            .padding(.top, 4)
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.muted)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, roomy ? 38 : 36)
                    .padding(.trailing, 4)
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.vertical, roomy ? 9 : 8)
        }
        .well()
        .padding(.leading, SettingsPanel.textInset)
        .padding(.trailing, 14)
        .padding(.bottom, 12)
    }
}

/// The coding agents you said to always allow (AgentTrust), each with who
/// signed the program that starts it and when it was last let in, and
/// Forget. Under "Let coding agents use Search".
private struct RememberedAgents: View {
    @ObservedObject private var trust = AgentTrust.shared

    var body: some View {
        ForEach(trust.remembered) { entry in
            Rule()
            SettingRow(icon: "checkmark.shield", title: entry.client,
                       detail: (entry.suspended == true ? "Asked again since you stopped it" : "Allowed without asking")
                           + " · signed by \(entry.signer) · last used \(Self.when(entry.used)) · until \(Self.day(entry.expires))",
                       more: entry.path.isEmpty ? nil : "Started by \((entry.path as NSString).lastPathComponent) (\(entry.identifier), team \(entry.team)), last seen at \(entry.path). Let in only while that program still passes its code signature and it calls itself “\(entry.client)”.") {
                Pill("Forget") { trust.forget(entry.id) }
            }
        }
    }

    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
    }

    private static func when(_ date: Date) -> String {
        let format = RelativeDateTimeFormatter()
        format.unitsStyle = .full
        return Date().timeIntervalSince(date) < 60 ? "just now" : format.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - a well under a row

/// A list that belongs to the row above it (Your other devices, Filter
/// lists): one rounded well under the row's words, its items parted by
/// hairlines from the text on, never cards of their own.
extension View {
    func well() -> some View {
        background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.ink.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 0.5))
    }
}

/// The hairline between two items of a well, from where their text starts.
struct WellRule: View {
    @Environment(\.roomySettings) private var roomy
    var body: some View {
        Rectangle().fill(Palette.hairline).frame(height: 0.5).padding(.leading, roomy ? 50 : 46)
    }
}

/// An item's small tile at the start: what kind of thing it is.
struct WellTile: View {
    let symbol: String
    var dim = false
    @Environment(\.roomySettings) private var roomy
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: roomy ? 13 : 12))
            .foregroundStyle(Palette.muted.opacity(dim ? 0.5 : 1))
            .frame(width: roomy ? 28 : 26, height: roomy ? 28 : 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.ink.opacity(0.06)))
    }
}

/// A quiet word at an item's end (Remove, Add): ink and a ground under the
/// pointer.
struct WellButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.roomySettings) private var roomy
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: roomy ? 12 : 11.5))
                .foregroundStyle(hovering ? Palette.ink : Palette.muted)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(hovering ? Palette.hover : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
    }
}
