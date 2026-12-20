import SwiftUI
import WebKit

/// The open tabs, the one in front, and the archive of those left alone.
@MainActor
final class Tabs: ObservableObject {
    static let shared = Tabs()

    @Published private(set) var all: [Tab] = [] { didSet { changed?() } }
    @Published var current: Tab? { didSet { if current !== oldValue { changed?() } } }
    /// Told the moment the tabs or the one in front change, for the screen
    /// to put the right page in front in the same frame.
    var changed: (() -> Void)?
    @Published private(set) var archived: [Archived] = []
    /// Tabs closed lately, the last first: a flick undone, or one brought
    /// back from the list. Incognito ones only until Quo is closed, and
    /// never in the list.
    @Published private(set) var closed: [Closed] = []
    /// Their pictures, while Quo is open, so one brought back has its card.
    private var closedPictures: [UUID: UIImage] = [:]
    static let mostClosed = 30

    struct Closed: Codable, Identifiable, Equatable {
        var id: UUID
        var url: String
        var title: String
        var incognito = false
        var lastActive: Date
        var closedAt: Date
        /// Back and forward, as WebKit kept them.
        var state: Data?
        var index: Int
    }

    /// The closed tabs the list shows: never an incognito one.
    var recentlyClosed: [Closed] { closed.filter { !$0.incognito } }

    struct Saved: Codable {
        var id: UUID
        var url: String?
        var title: String
        var lastActive: Date
        var state: Data?
        var desktop: Bool?
        var scroll: CGFloat?
    }

    struct Archived: Codable, Identifiable, Equatable {
        var id: UUID
        var url: String
        var title: String
        var archived: Date
        // Optional for archives written by earlier releases.
        var state: Data?
        var desktop: Bool?
        var scroll: CGFloat?
    }

    /// Incognito's own store: in memory, gone with the last incognito tab.
    private var incognitoStore: WKWebsiteDataStore?

    func store(for tab: Tab) -> WKWebsiteDataStore {
        guard tab.incognito else { return .default() }
        if let incognitoStore { return incognitoStore }
        let made = WKWebsiteDataStore.nonPersistent()
        incognitoStore = made
        return made
    }

    private init() {
        let saved = Store.read([Saved].self, "tabs.json") ?? []
        all = saved.map { item in
            let tab = Tab(id: item.id, url: item.url.flatMap(URL.init(string:)), title: item.title, lastActive: item.lastActive)
            tab.interactionState = item.state
            tab.desktop = item.desktop ?? false
            tab.pendingScroll = item.scroll
            return tab
        }
        archived = Store.read([Archived].self, "archive.json") ?? []
        closed = Store.read([Closed].self, "closed.json") ?? []
        let front = UserDefaults.standard.string(forKey: "tabs.front").flatMap(UUID.init(uuidString:))
        current = all.first { $0.id == front }
        all.forEach(wire)
        // Every card's picture ready before the switcher is opened.
        all.forEach { $0.loadThumbnail() }
    }

    var regular: [Tab] { all.filter { !$0.incognito } }
    var incognito: [Tab] { all.filter(\.incognito) }

    private func wire(_ tab: Tab) {
        tab.onDownload = { [weak tab] download in
            guard let web = tab?.web else { return }
            Downloads.shared.take(download, from: web)
        }
        tab.onStartDownload = { [weak self, weak tab] request in
            guard let self, let tab else { return }
            Downloads.shared.start(request, in: tab)
            // A tab opened only for the file (a link to it in a new window)
            // goes once the download's under way, back to the page before.
            if tab.webViewIfBuilt?.backForwardList.currentItem == nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak tab] in
                    guard let tab, tab.webViewIfBuilt?.backForwardList.currentItem == nil else { return }
                    if self.current?.id == tab.id, let back = self.previous { self.select(back) }
                    self.close(tab, remember: false)
                }
            }
        }
        tab.openLink = { [weak self] url, front, incognito in
            guard let self else { return }
            self.open(url, incognito: incognito, front: front)
        }
    }

    // MARK: - opening and closing

    @discardableResult
    func open(_ url: URL?, incognito: Bool = false, front: Bool = true) -> Tab {
        Trace.mark("open \(url?.host() ?? "")")
        let tab = Tab(url: url, incognito: incognito)
        insert(tab, front: front)
        return tab
    }

    func popup(from opener: Tab, configuration: WKWebViewConfiguration) -> WKWebView {
        let tab = Tab(url: nil, incognito: opener.incognito)
        let web = tab.makePopup(configuration: configuration, opener: opener)
        insert(tab, front: true)
        return web
    }

    private func insert(_ tab: Tab, front: Bool) {
        wire(tab)
        if let current, let index = all.firstIndex(where: { $0.id == current.id }) {
            all.insert(tab, at: index + 1)
        } else {
            all.append(tab)
        }
        if front { select(tab) } else { save() }
    }

    /// The tab you were on before this one: what the tab button shows, and
    /// where a hop from it lands.
    var previous: Tab? {
        all.filter { $0.id != current?.id }.max { $0.lastActive < $1.lastActive }
    }

    func select(_ tab: Tab) {
        if let current, current.id != tab.id { Task { await current.snapshot() } }
        tab.lastActive = Date()
        current = tab
        UserDefaults.standard.set(tab.id.uuidString, forKey: "tabs.front")
        save()
    }

    func close(_ tab: Tab, remember: Bool = true) {
        close(ids: [tab.id], remember: remember)
    }

    func close(ids: Set<UUID>, remember: Bool) {
        let selected = all.enumerated().filter { ids.contains($0.element.id) }
        guard !selected.isEmpty else { return }
        if remember {
            var recent: [Closed] = []
            for (index, tab) in selected.reversed() {
                guard let url = tab.url else { continue }
                recent.append(Closed(id: tab.id, url: url.absoluteString, title: tab.shownTitle, incognito: tab.incognito,
                                     lastActive: tab.lastActive, closedAt: Date(),
                                     state: tab.liveState ?? tab.interactionState, index: index))
                if let picture = tab.thumbnail { closedPictures[tab.id] = picture }
                if recent.count == Tabs.mostClosed { break }
            }
            closed.insert(contentsOf: recent, at: 0)
            for gone in closed.dropFirst(Tabs.mostClosed) { closedPictures[gone.id] = nil }
            closed = Array(closed.prefix(Tabs.mostClosed))
            saveClosed()
        }
        for (_, tab) in selected { tab.close() }
        all.removeAll { ids.contains($0.id) }
        if let front = current, ids.contains(front.id) {
            current = nil
            UserDefaults.standard.removeObject(forKey: "tabs.front")
        }
        if incognito.isEmpty { incognitoStore = nil }
        IncognitoLock.shared.tabsChanged()
        save()
    }

    func closeAll(incognito: Bool, remember: Bool = true) {
        close(ids: Set(all.filter { $0.incognito == incognito }.map(\.id)), remember: remember)
    }

    // MARK: - closed lately

    /// A closed tab back where it was, its history with it. Behind the one
    /// in front when the tab switcher's open, which puts its card back.
    @discardableResult
    func reopen(_ item: Closed, front: Bool = true) -> Tab? {
        closed.removeAll { $0.id == item.id }
        saveClosed()
        guard all.first(where: { $0.id == item.id }) == nil else { return nil }
        let tab = Tab(id: item.id, url: URL(string: item.url), title: item.title, incognito: item.incognito,
                      lastActive: item.lastActive)
        tab.interactionState = item.state
        tab.thumbnail = closedPictures.removeValue(forKey: item.id)
        wire(tab)
        all.insert(tab, at: min(max(0, item.index), all.count))
        if front { select(tab) } else { save() }
        return tab
    }

    func expirePrivateUndo() {
        for item in closed where item.incognito { closedPictures[item.id] = nil }
        closed.removeAll { $0.incognito }
    }

    func forgetClosed(_ item: Closed) {
        closed.removeAll { $0.id == item.id }
        closedPictures[item.id] = nil
        saveClosed()
    }

    /// Those closed since a time, as Clear Browsing Data asks.
    func forgetClosed(since: Date) {
        for item in closed where item.closedAt >= since { closedPictures[item.id] = nil }
        closed.removeAll { $0.closedAt >= since }
        saveClosed()
    }

    /// The incognito ones, kept only in memory, never written down.
    private func saveClosed() {
        Store.write(closed.filter { !$0.incognito }, "closed.json")
    }

    @Published private(set) var manualOrder = UserDefaults.standard.bool(forKey: "tabs.manualOrder")
    var deckOrder: [Tab] { manualOrder ? all : all.sorted { $0.lastActive < $1.lastActive } }

    /// Reorder only the visible browsing mode. Preserve the other mode's slots.
    func move(_ source: UUID, onto target: UUID) {
        guard source != target, let tab = all.first(where: { $0.id == source }),
              !tab.incognito || !IncognitoLock.shared.hiding else { return }
        let ordered = deckOrder
        var group = ordered.filter { $0.incognito == tab.incognito }
        guard let from = group.firstIndex(where: { $0.id == source }),
              let to = group.firstIndex(where: { $0.id == target }) else { return }
        let moved = group.remove(at: from)
        group.insert(moved, at: to)
        var iterator = group.makeIterator()
        manualOrder = true
        UserDefaults.standard.set(true, forKey: "tabs.manualOrder")
        all = ordered.map { $0.incognito == tab.incognito ? iterator.next() ?? $0 : $0 }
        save()
    }

    /// The tab already showing a page, so a pin isn't opened twice.
    func tab(showing url: URL) -> Tab? {
        let wanted = Address.pageKey(url)
        return all.first { !$0.incognito && $0.url.map(Address.pageKey) == wanted }
    }

    // MARK: - the archive

    /// Tabs left alone longer than Settings says, put in the archive.
    func archiveInactive(now: Date = Date()) {
        guard let limit = AppSettings.shared.archiveAfter.seconds else { return }
        let stale = all.filter { !$0.incognito && $0.id != current?.id && now.timeIntervalSince($0.lastActive) > limit }
        guard !stale.isEmpty else { return }
        for tab in stale {
            if let url = tab.url {
                archived.insert(Archived(id: tab.id, url: url.absoluteString, title: tab.shownTitle, archived: now,
                                         state: tab.liveState ?? tab.interactionState, desktop: tab.desktop, scroll: tab.savedScroll), at: 0)
            }
            tab.close()
        }
        all.removeAll { tab in stale.contains { $0.id == tab.id } }
        archived = Array(archived.prefix(500))
        Store.write(archived, "archive.json")
        save()
    }

    func restore(_ item: Archived) {
        guard archived.contains(where: { $0.id == item.id }), let url = URL(string: item.url) else { return }
        let tab = Tab(id: item.id, url: url, title: item.title)
        tab.interactionState = item.state
        tab.desktop = item.desktop ?? false
        tab.pendingScroll = item.scroll
        insert(tab, front: true)
        saveDeep()
        archived.removeAll { $0.id == item.id }
        Store.write(archived, "archive.json")
    }

    func forgetArchived(_ item: Archived) {
        archived.removeAll { $0.id == item.id }
        Store.write(archived, "archive.json")
    }

    func clearArchive() {
        archived = []
        Store.remove("archive.json")
    }

    // MARK: - keeping

    func save() {
        let saved = regular.map { tab in
            Saved(id: tab.id, url: tab.url?.absoluteString, title: tab.title, lastActive: tab.lastActive,
                  state: (tab.isBuilt ? nil : tab.interactionState), desktop: tab.desktop, scroll: tab.savedScroll)
        }
        Store.write(saved, "tabs.json")
        MacSync.shared.tabsChanged()
    }

    /// A tab's address or title changed: kept a moment later, once.
    private var pendingSave: DispatchWorkItem?
    func saveSoon() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.save() } }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    /// Before the app goes away: each page's back and forward kept too.
    func saveDeep() {
        pendingSave?.cancel()
        let saved = regular.map { tab -> Saved in
            Saved(id: tab.id, url: tab.url?.absoluteString, title: tab.title, lastActive: tab.lastActive,
                  state: tab.liveState ?? tab.interactionState, desktop: tab.desktop, scroll: tab.savedScroll)
        }
        Store.write(saved, "tabs.json")
    }

    /// The open URLs, one a line, for Export Data.
    var exported: String {
        regular.compactMap { $0.url?.absoluteString }.joined(separator: "\n")
    }
}

extension Tab {
    var liveState: Data? { isBuilt ? (webViewIfBuilt?.interactionState as? Data) : nil }
}
