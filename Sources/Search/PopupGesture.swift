import WebKit

/// One new browsing context for a recent real interaction. WebKit's form
/// submission path still uses its synchronous gesture indicator; after a
/// fetch, a POST to _blank can be refused even while userActivation is active.
/// Search keeps the short-lived permission outside the page instead.
struct PopupGesture {
    private var origin: String?
    private var recorded = false
    private var time: TimeInterval = 0
    private var consumed = false
    /// Whether this interaction already handed a link to another app.
    private var handed = false
    private var input = false
    private var menu = false
    /// The interaction was the middle button: a window the page opens for
    /// it goes behind, as a middle-clicked link's tab does (#1243).
    private(set) var middle = false
    /// Which interaction this is, kept across clear(), and the tab the
    /// page's own window for it became (see opened(_:) and claim()).
    private var serial = 0
    private var made: (serial: Int, tab: UUID)?

    mutating func record(origin: String?, kind: String, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // A press of the middle button is an input like any other; it only
        // says where the window it grants goes.
        let pressedMiddle = kind == "middle"
        let kind = pressedMiddle ? "input" : kind
        // Click and contextmenu follow mousedown (or keyboard activation). They must not
        // grant a second window after the first event already opened one,
        // even when the button was held for most of the activation window.
        if kind != "input", input, self.origin == origin, now >= time, now - time <= 5 {
            if kind == "menu" { menu = true }
            return
        }
        self.origin = origin
        serial += 1
        recorded = true
        time = now
        consumed = false
        handed = false
        input = kind != "click"
        menu = kind == "menu"
        middle = pressedMiddle
    }

    mutating func take(origin: String?, mainFrame: Bool = false, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        // Activation in an iframe also activates its top-level document.
        // It does not activate an unrelated third-party sibling frame.
        // Opaque origins have no tuple to compare. They can activate the
        // top-level document, never another opaque (or named) subframe.
        guard recorded, (mainFrame || (origin != nil && self.origin == origin)),
              !consumed, now >= time, now - time <= 5 else { return false }
        consumed = true
        return true
    }

    /// The window this interaction was spent on was an ad, stopped
    /// (PopupAds): the click is the link's again, for a window of its own.
    mutating func refund() {
        consumed = false
    }

    /// Whether a refused window came from an interaction that already
    /// had its one: a second window for the same click, or a page's own
    /// beside the tab Search opened for a ⌘-click (see claim()). That one
    /// is the duplicate one click must not make, not a pop-up to offer.
    func spent(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        recorded && consumed && now >= time && now - time <= 5
    }

    /// Whether the page had a real click or key within the activation
    /// window, without spending it: pointer lock asks for one (see
    /// PointerLock) but opens nothing.
    func recent(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        recorded && now >= time && now - time <= 5
    }

    /// A link for another app (ms-excel:, zoommtg:…) asked for by a frame of
    /// another site, right after a real click or key in that very frame:
    /// Excel and Word for the web, in their officeapps.live.com frame on a
    /// SharePoint page, hand "Open in Desktop App" over this way, from a
    /// script a moment after the click (idea 1215). Once per interaction,
    /// and apart from the one window it grants (take()).
    mutating func takeHandOff(origin: String?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard recorded, origin != nil, self.origin == origin,
              !handed, now >= time, now - time <= 5 else { return false }
        handed = true
        return true
    }

    mutating func clear() {
        let serial = serial
        self = PopupGesture()
        self.serial = serial
    }

    /// The window take() just granted became this tab.
    mutating func opened(_ tab: UUID) {
        made = (serial, tab)
    }

    /// A tab Search opens itself for a click — ⌘-click, the middle button.
    /// One click makes one tab: a page that also calls window.open from the
    /// same click (Gmail's links do, beside their own target=_blank) gets no
    /// second one, whichever comes first. Returns the tab the page's window
    /// already became for this interaction, if it came first; otherwise the
    /// interaction is spent, so a window.open after this is refused.
    mutating func claim(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> UUID? {
        guard recorded, now >= time, now - time <= 5 else { return nil }
        if consumed, let made, made.serial == serial { return made.tab }
        consumed = true
        return nil
    }

    /// A native menu can remain open beyond the activation window. Keep the
    /// recorded frame and one-use limit when its action finally reaches WebKit.
    mutating func menuClosed(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard menu else { return }
        menu = false
        guard recorded, !consumed, now >= time else { return }
        time = now
    }

    /// Whether a main-frame navigation leaves the page's document, which
    /// takes the interaction with it. A jump to a #fragment of the same
    /// address stays in the document, as in Safari and Chrome: a page that
    /// sets location.hash on a click and then opens its sign-in window had
    /// the window refused (idea 1200, Teams' "sign in again" banner did
    /// nothing). A reload or a POST to the same address is a new document.
    nonisolated static func leavesDocument(to url: URL?, from current: URL?, reload: Bool, method: String?) -> Bool {
        guard !reload, (method ?? "GET").uppercased() == "GET",
              let url, let current, url.fragment != nil else { return true }
        func bare(_ u: URL) -> String? {
            var parts = URLComponents(url: u, resolvingAgainstBaseURL: false)
            parts?.fragment = nil
            return parts?.string
        }
        guard let to = bare(url), let from = bare(current) else { return true }
        return to != from
    }

    static func origin(_ info: WKFrameInfo) -> String? {
        let origin = info.securityOrigin
        if let key = originKey(scheme: origin.protocol, host: origin.host, port: origin.port) { return key }
        // A sandboxed frame has an opaque origin: no tuple, so its own click
        // never matched the link it was on, and every target=_blank link in
        // it did nothing (answers some AI chats draw in a sandbox). It is
        // keyed by its own document instead, never matching a frame with a
        // tuple, nor an opaque top-level page (that one goes by mainFrame).
        guard !info.isMainFrame, let url = info.request.url?.absoluteString, !url.isEmpty else { return nil }
        return "opaque " + url
    }

    static func originKey(scheme: String, host: String, port: Int) -> String? {
        guard !scheme.isEmpty, !host.isEmpty else { return nil }
        return "\(scheme)://\(host):\(port)"
    }
}

/// Only the isolated Search world has this handler. Website code cannot
/// call it or replace its listener; dispatched events do not grant windows.
final class PopupGestureRelay: NSObject, WKScriptMessageHandler {
    static let name = "officePopupGesture"

    static let script = """
    (() => {
      const keys = new Set();
      function note(e) {
        if (!e.isTrusted) return;
        if (e.type === 'keydown' && (e.key === 'Escape' ||
            ['Shift', 'Control', 'Alt', 'Meta'].includes(e.key))) return;
        if (e.type === 'keydown') keys.add(e.code || e.key);
        if (e.repeat) return;
        // Enter can produce trusted clicks while held; those clicks have no
        // repeat flag. The initial keydown already supplied their one grant.
        if (e.type === 'click' && e.detail === 0 && keys.size) return;
        const kind = e.type === 'click' ? 'click' : e.type === 'contextmenu' ? 'menu'
            : e.type === 'mousedown' && e.button === 1 ? 'middle' : 'input';
        // What a press of the pointer landed on, for telling a pop-up ad
        // riding on the click from a window the click was for (PopupAds).
        // The left button only: a right-click's menu (Open Image in New
        // Window) and the keys are never taken for a click on the page.
        const seen = (e.type === 'mousedown' || e.type === 'click') && e.button === 0 ? under(e) : null;
        window.webkit.messageHandlers.officePopupGesture.postMessage(seen ? Object.assign({ kind }, seen) : kind);
      }
      function under(e) {
        try {
          const el = e.target instanceof Element ? e.target : null;
          if (!el) return null;
          const a = el.closest('a[href]');
          if (a) return { link: a.href, target: (a.getAttribute('target') || '').toLowerCase() };
          const meant = el.closest('button, input, select, textarea, label, summary, video, audio, [role=button], [role=link], [onclick], [contenteditable]');
          if (meant) return { inert: false, cover: false };
          const style = getComputedStyle(el);
          const pointing = style.cursor === 'pointer';
          let cover = false;
          if (style.position === 'fixed' || style.position === 'absolute') {
            // A layer over most of the window that shows nothing: the first
            // click caught on its way to the page.
            const box = el.getBoundingClientRect();
            if (box.width * box.height >= innerWidth * innerHeight * 0.5) {
              cover = parseFloat(style.opacity) < 0.1
                || (style.backgroundColor === 'rgba(0, 0, 0, 0)' && style.backgroundImage === 'none'
                    && !el.textContent.trim() && !el.querySelector('img, video, canvas, svg'));
            }
          }
          return { inert: !pointing, cover };
        } catch (_) { return null; }
      }
      addEventListener('mousedown', note, true);
      addEventListener('keydown', note, true);
      addEventListener('click', note, true);
      addEventListener('contextmenu', note, true);
      addEventListener('keyup', e => { if (e.isTrusted) keys.delete(e.code || e.key); }, true);
      addEventListener('blur', e => { if (e.isTrusted && e.target === window) keys.clear(); }, true);
    })();
    """

    @MainActor static func install(on controller: WKUserContentController) {
        controller.add(PopupGestureRelay(), contentWorld: Web.world, name: name)
    }

    @MainActor static var userScript: WKUserScript {
        WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Web.world)
    }

    // Extension pages share a controller, so its most recently installed
    // relay must route by the message's view, not by the tab that made it.
    @MainActor static func tab(for webView: WKWebView) -> Tab? {
        (webView.navigationDelegate as? Browser)?.popupTab(for: webView)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let fields = message.body as? [String: Any]
        guard let kind = (fields?["kind"] ?? message.body) as? String, ["input", "middle", "click", "menu"].contains(kind) else { return }
        MainActor.assumeIsolated {
            guard let webView = message.webView, let tab = Self.tab(for: webView) else { return }
            tab.popupGesture.record(origin: PopupGesture.origin(message.frameInfo), kind: kind)
            // What the left button landed on, for PopupAds; anything else
            // (a key, the right button, the middle one) is no click of that
            // kind, and leaves nothing for a window to be judged by.
            tab.clickSeen = fields.map { fields in
                PopupAds.Click(link: (fields["link"] as? String).flatMap(URL.init(string:)),
                               target: fields["target"] as? String ?? "",
                               inert: fields["inert"] as? Bool ?? false,
                               cover: fields["cover"] as? Bool ?? false)
            }
        }
    }
}
