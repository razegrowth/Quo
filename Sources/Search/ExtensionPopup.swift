import AppKit
import WebKit

// An extension's popup, in a popover of the browser's own.
//
// WebKit offers a popover of its own for this, and it works for most
// extensions — but not all: for some, messages from WebKit's popup never
// reach the extension's worker, and the popup waits on a spinner for ever,
// while the very same page loaded in a view built from the extension's
// configuration talks to its worker perfectly well. So the popup page is
// loaded here, in such a view, in a popover that hangs from the button.
//
// Chrome sizes a popup to its content, between 25 and 800 points wide and
// up to 600 tall; the page is measured after it loads and again as it
// changes, and the popover follows. window.close() closes it.

@available(macOS 15.4, *)
@MainActor
final class ExtensionPopup: NSObject, WKUIDelegate, WKNavigationDelegate, NSPopoverDelegate {
    static let shared = ExtensionPopup()

    private var popover: NSPopover?
    private var web: WKWebView?
    /// The popup as WebKit is told about it: a page it can find, belonging
    /// to the browser's window — Chrome gives a popup no window of its own,
    /// so "the current window" from a popup is the browser's, and so is the
    /// last focused one.
    private var page: PopupPage?
    private var measuring: Timer?
    /// Where the page loads and is measured before the popover opens: a
    /// borderless window off every screen. Opening first and sizing after
    /// had the popover come in at one size and morph into another, which
    /// read as a stutter; Chrome, too, opens a popup once it knows its size.
    private var backstage: NSWindow?
    /// How to open the popover, once the page's size is known.
    private var opening: (() -> Void)?
    private(set) var extensionID: String?
    /// The extension's own button, when the popup hangs from it.
    private weak var button: NSView?
    /// The popup a click on its own button just closed: the popover can go
    /// on mouse-down or mouse-up, before the button's press arrives — which
    /// would open it again.
    private var closedByButton: (id: String, at: Date)?

    /// The popup's web view, while one is up — for the bench.
    var view: WKWebView? { web }

    /// The window this extension's popup was opened from, while it is open.
    func browser(for id: String) -> Browser? { extensionID == id ? page?.browser : nil }

    /// The popup asking for the camera or microphone: asked on the card of
    /// the window in front, named as the extension and remembered for it,
    /// as for any of its pages (see Browser.askedForCapture) — never
    /// WebKit's own dialog, and never without asking.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard let browser = Browsers.front else { return decisionHandler(.deny) }
        browser.askedForCapture(webView, origin: origin, frame: frame, type: type, decisionHandler: decisionHandler)
    }

    /// Recording the screen from the popup: only Search's own call
    /// (ExtensionCapture), never the extension's on its own.
    @objc(_webView:requestDisplayCapturePermissionForOrigin:initiatedByFrame:withSystemAudio:decisionHandler:)
    func displayCapture(_ web: WKWebView, origin: WKSecurityOrigin, frame: WKFrameInfo, systemAudio: Bool,
                        decisionHandler: @escaping (Int) -> Void) {
        decisionHandler(ExtensionCapture.shared.displayDecision(for: web))
    }

    /// On screen now.
    var isUp: Bool { popover?.isShown == true }

    /// The popup as its extension's worker finds it in clients.matchAll().
    func client(of id: String) -> [String: Any]? {
        guard extensionID == id, let url = web?.url else { return nil }
        return ["id": "popup", "url": url.absoluteString, "visible": isUp, "focused": isUp && web?.window?.isKeyWindow == true]
    }

    func show(_ url: URL, for context: WKWebExtensionContext, from anchor: NSView?, in browser: Browser? = nil) {
        close()
        guard let configuration = context.webViewConfiguration else { return }
        // Sized the way Chrome sizes a popup (see preferred), in a window
        // off every screen, then handed to the popover, which opens at that
        // size. It has to be in a window meanwhile: WebKit suspends a page
        // that is in none.
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 25, height: 25), configuration: configuration)
        web.uiDelegate = self
        web.navigationDelegate = self
        // A window off every screen counts as covered, and WebKit paints
        // nothing it thinks nobody sees: told to paint regardless, the page
        // is drawn by the time it reaches the popover.
        ExtensionPopup.paintsUnseen(web, true)
        let backstage = OffscreenWindow(size: NSSize(width: 800, height: 600), at: NSPoint(x: -20000, y: -22000))
        backstage.contentView?.addSubview(web)
        backstage.orderBack(nil)
        self.backstage = backstage
        web.load(URLRequest(url: url))
        let size = ExtensionPopup.lastSize[context.uniqueIdentifier] ?? NSSize(width: 360, height: 240)
        let stage = NSView(frame: NSRect(origin: .zero, size: size))
        let host = NSViewController()
        host.view = stage
        // The popover takes its size from its view controller: left at zero,
        // it comes in as a sliver and grows to the size it was given,
        // instead of standing at that size from the start.
        host.preferredContentSize = size
        let popover = NSPopover()
        popover.contentViewController = host
        popover.contentSize = size
        popover.behavior = .transient
        popover.animates = !Motion.instant
        popover.delegate = self
        self.web = web
        self.popover = popover
        extensionID = context.uniqueIdentifier
        button = anchor != nil && Extensions.shared.isOwnButton(anchor, for: context.uniqueIdentifier) ? anchor : nil
        let targetBrowser = browser ?? anchor?.window.flatMap(Browsers.browser(for:))
        let page = PopupPage(web: web, browser: targetBrowser)
        self.page = page
        Extensions.shared.controller.didOpenTab(page)
        shown = false
        loaded = false
        opening = { [weak self, weak popover, weak anchor] in
            guard let self, let popover, popover === self.popover else { return }
            self.placement = anchor.map(ExtensionPopup.describe) ?? ["from": "window"]
            if let anchor, anchor.window != nil {
                popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
            } else if let content = (targetBrowser?.window ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain && $0.frame.minX > -10_000 }))?.contentView {
                // No button to hang from — the column or the strip folded away:
                // where the buttons would be, the column's foot or the strip's
                // far end. The window's content is SwiftUI's, a flipped view,
                // whose top is at minY: measured from maxY, "the top right" was
                // the bottom right, across the window from the column's buttons.
                let bounds = content.bounds, flipped = content.isFlipped
                let column = (targetBrowser ?? Extensions.shared.browser)?.prefs.sidebar == true
                let spot = column
                    ? NSRect(x: bounds.minX + 24, y: flipped ? bounds.maxY - 24 : bounds.minY + 24, width: 1, height: 1)
                    : NSRect(x: bounds.maxX - 60, y: flipped ? bounds.minY + 40 : bounds.maxY - 40, width: 1, height: 1)
                popover.show(relativeTo: spot, of: content, preferredEdge: column ? .maxX : (flipped ? .maxY : .minY))
            }
        }
        // Measured when the document is built (see below) or has loaded.
        // A page slow to do either is opened anyway after a moment, at the
        // size it had last time, and measured as it comes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self, weak popover] in
            guard let self, let popover, popover === self.popover else { return }
            self.reveal()
            self.firstMeasure()
            self.follow()
        }
    }

    /// Where the last popup was hung from, for the bench.
    private(set) var placement: [String: Any] = [:]

    static func describe(_ view: NSView) -> [String: Any] {
        guard let window = view.window, let content = window.contentView else { return ["from": "view", "inWindow": false] }
        let r = view.convert(view.bounds, to: nil)
        var alpha = view.alphaValue
        var up = view.superview
        while let v = up { alpha *= v.alphaValue; up = v.superview }
        return ["from": "view", "inWindow": true, "hidden": view.isHiddenOrHasHiddenAncestor, "alpha": Double(alpha),
                "rect": [Int(r.minX), Int(r.minY), Int(r.width), Int(r.height)],
                "content": [Int(content.bounds.width), Int(content.bounds.height)],
                "onWindow": content.convert(content.bounds, to: nil).intersects(r)]
    }

    /// Each extension's popup size, so the next opening starts there.
    private static var lastSize: [String: NSSize] = [:]
    private var shown = false
    /// The page has finished loading: what it measures now is what it
    /// will look like, so the popover can open.
    private var loaded = false

    /// The page, at the popover's size, moved from backstage into the
    /// popover, which then opens.
    private func reveal() {
        guard !shown, let web, let stage = popover?.contentViewController?.view else { return }
        shown = true
        web.removeFromSuperview()
        web.frame = NSRect(origin: .zero, size: popover?.contentSize ?? stage.bounds.size)
        web.autoresizingMask = [.width, .height]
        stage.addSubview(web)
        ExtensionPopup.paintsUnseen(web, false)
        dismissBackstage()
        let open = opening
        opening = nil
        open?()
        // It loaded in a window that was never key: the popover's takes the
        // keys now, so a field the page focused can be typed in at once.
        stage.window?.makeFirstResponder(web)
    }

    private func dismissBackstage() {
        backstage?.orderOut(nil)
        backstage = nil
    }

    /// WebKit's own switch for painting a view it thinks nobody sees.
    private static func paintsUnseen(_ web: WKWebView, _ on: Bool) {
        let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard web.responds(to: occlusion) else { return }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(web.method(for: occlusion), to: Setter.self)(web, occlusion, !on)
    }

    /// From the page's first load: sized, then followed as it grows — a
    /// list filled in by a reply from the worker — for as long as it's open.
    private func follow() {
        guard measuring == nil else { return }
        ticks = 0
        measuring = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.grow() }
        }
    }

    func close() {
        measuring?.invalidate()
        measuring = nil
        let closing = popover
        forget()
        closing?.performClose(nil)
    }

    /// Tells WebKit the popup's window and tab are gone.
    private func forget() {
        if let page { Extensions.shared.controller.didCloseTab(page, windowIsClosing: false) }
        page = nil
        popover = nil
        web = nil
        opening = nil
        dismissBackstage()
        extensionID = nil
        button = nil
    }

    /// A press on the button of an extension whose popup is up closes it,
    /// as in Chrome — whether the popover is still there (a click on the
    /// view it hangs from doesn't close it) or went on this click's
    /// mouse-down or mouse-up. Closed, it is not opened again.
    func closes(_ id: String) -> Bool {
        defer { closedByButton = nil }
        if popover != nil, extensionID == id {
            close()
            return true
        }
        guard let closed = closedByButton, closed.id == id else { return false }
        return Date().timeIntervalSince(closed.at) < 1.5
    }


    /// The size Chrome would give the popup (Blink's auto-size, between
    /// 25 × 25 and 800 × 600), worked out in the page while its view is
    /// still the 25-point square: the width the page names for itself if it
    /// names one, else its narrowest (min-content — what is positioned off
    /// to the side doesn't count), else, for a page with next to no width
    /// of its own, what its content spans; then, laid out at that width,
    /// the height it names or spans. Nothing of it is left on the page.
    static let preferred = """
    () => {
      const d = document.documentElement, v = document.compatMode === "BackCompat" ? document.body : d;
      if (!v) return null;
      const m = window.__searchSizing || (window.__searchSizing = {});
      const saved = d.getAttribute("style");
      const back = () => saved === null ? d.removeAttribute("style") : d.setAttribute("style", saved);
      const box = d.getBoundingClientRect();
      // A width the page sets for itself shows as one the view doesn't
      // have, excluding its scrollbar; one equal to the view is either
      // filling it or the width it was given last time, remembered.
      let w;
      if (Math.abs(box.width - v.clientWidth) > 1) w = m.w = box.width;
      else if (m.w && Math.abs(m.w - v.clientWidth) <= 1) w = m.w;
      else {
        d.style.setProperty("width", "min-content", "important");
        const narrowest = d.getBoundingClientRect().width;
        back();
        w = narrowest >= 100 ? narrowest : Math.max(narrowest, d.scrollWidth);
      }
      const gutter = innerWidth - v.clientWidth;
      w = Math.min(800, Math.max(25, Math.ceil(w + gutter)));
      d.style.setProperty("width", (w - gutter) + "px", "important");
      let h = d.getBoundingClientRect().height;
      if (Math.abs(h - innerHeight) > 1) m.h = h;
      else if (m.h && Math.abs(m.h - innerHeight) <= 1) h = m.h;
      else {
        d.style.setProperty("height", "auto", "important");
        d.style.setProperty("min-height", "0", "important");
        h = d.getBoundingClientRect().height;
      }
      // A page as tall as its view whatever the view is (height: 100vh, a
      // body of 100%), with its content running on below it, as Ahrefs'
      // and Cookie-Editor's are: what it holds, not the view it was given,
      // or it opened 25 points tall and jumped to its height a second on.
      if (d.scrollHeight > v.clientHeight + 1) h = Math.max(h, d.scrollHeight);
      back();
      // After reveal an empty page inherits the popover's width. Its
      // zero content height still means there is nothing to size yet.
      if (h <= 0) return null;
      return [w, Math.min(600, Math.max(25, Math.ceil(h + innerHeight - v.clientHeight)))];
    }
    """

    /// The document is built — DOMContentLoaded, the moment Chrome sizes a
    /// popup, before the page's scripts look at the room they have (Proton
    /// Pass takes whatever size it finds then for good). WebKit tells a
    /// navigation delegate that has this method; the configuration
    /// extension pages share can't be given a script of our own.
    @objc(_webView:navigationDidFinishDocumentLoad:)
    func webView(_ webView: WKWebView, navigationDidFinishDocumentLoad navigation: WKNavigation?) {
        guard webView === web else { return }
        firstMeasure()
    }

    /// Measured while still the 25-point square and unseen, then shown at
    /// the size found.
    private func firstMeasure() {
        guard let web, !shown else { return }
        web.evaluateJavaScript("(\(ExtensionPopup.preferred))()") { [weak self] value, _ in
            MainActor.assumeIsolated {
                guard let self, web === self.web, !self.shown else { return }
                guard let pair = value as? [Double], pair.count == 2 else { return }
                self.apply(NSSize(width: pair[0], height: pair[1]))
            }
        }
    }

    private func apply(_ size: NSSize) {
        // A popup waiting for its worker measures at WebKit's minimum.
        // Keep the last usable size until the content arrives (NordPass).
        guard let popover, max(size.width, size.height) > 25 else { return }
        if abs(size.width - popover.contentSize.width) > 1 || abs(size.height - popover.contentSize.height) > 1 {
            // The popover takes its size from its view controller, and goes
            // back to it: both are told.
            // Once open, a new size is taken at once, as Chrome's popups do:
            // NSPopover's own animation of it reads as a wobble.
            let animates = popover.animates
            if shown { popover.animates = false }
            popover.contentViewController?.preferredContentSize = size
            popover.contentSize = size
            popover.contentViewController?.view.setFrameSize(size)
            // Backstage too: the page gets the room it will have from the
            // moment it is measured, not only once the popover opens.
            if shown || backstage != nil { web?.frame = NSRect(origin: .zero, size: size) }
            popover.animates = animates
        }
        if let id = extensionID { ExtensionPopup.lastSize[id] = size }
        // Opened by settle (or the fallback) only, never by a size coming
        // in: the first measure, from the document being built, landed
        // after the load and opened it there and then, before the page had
        // drawn itself, at 25 points tall.
    }

    /// How far the page reaches, as a function of "width" or "height":
    /// its own width if it names one wider than the view, else its
    /// narrowest (min-content — what is positioned off to the side doesn't
    /// count, as in Chrome's measure), else, for a page that only fills the
    /// view and has next to no width of its own, what its content spans.
    /// Height: all it spans.
    static let reach = """
    ((key) => {
      const d = document.documentElement, v = document.compatMode === "BackCompat" ? document.body : d;
      if (!v) return null;
      if (key === "height") return d.scrollHeight;
      const own = d.getBoundingClientRect().width, gutter = innerWidth - v.clientWidth;
      if (own > v.clientWidth + 1) return own + gutter;
      const saved = d.getAttribute("style");
      d.style.setProperty("width", "min-content", "important");
      const narrowest = d.getBoundingClientRect().width;
      saved === null ? d.removeAttribute("style") : d.setAttribute("style", saved);
      return (narrowest >= 100 ? narrowest : Math.max(narrowest, d.scrollWidth)) + gutter;
    })
    """

    /// Measured again as the page builds itself, the way Chrome measures on
    /// each layout: for its first two seconds the popup follows it either
    /// way, after that it only grows — so a page that settles doesn't set
    /// it rocking.
    private var ticks = 0
    private func grow() {
        guard shown, let web, let popover else { return }
        ticks += 1
        if ticks <= 8 {
            web.evaluateJavaScript("(\(ExtensionPopup.preferred))()") { [weak self] value, _ in
                MainActor.assumeIsolated {
                    guard let self, self.web === web, self.popover === popover, let pair = value as? [Double], pair.count == 2 else { return }
                    let wanted = NSSize(width: pair[0], height: pair[1])
                    let now = popover.contentSize
                    if abs(wanted.width - now.width) > 2 || abs(wanted.height - now.height) > 2 { self.apply(wanted) }
                }
            }
            return
        }
        // after its first six seconds, once a second is enough to follow it.
        if ticks > 24, ticks % 4 != 0 { return }
        // a width the page names for itself, remembered as the first measure does, is followed both ways:
        // Bitwarden's narrow setting shrinks it.
        web.evaluateJavaScript("[\(ExtensionPopup.reach)('width'), (() => { const d = document.documentElement; return d && d.scrollHeight > d.clientHeight ? d.scrollHeight : 0; })(), (() => { const m = window.__searchSizing || (window.__searchSizing = {}), d = document.documentElement, v = document.compatMode === 'BackCompat' ? document.body : d, w = d.getBoundingClientRect().width, gutter = innerWidth - v.clientWidth; if (Math.abs(w - v.clientWidth) > 1) return (m.w = w) + gutter; return m.w && Math.abs(m.w - v.clientWidth) <= 1 ? m.w + gutter : 0; })()]") { value, _ in
            MainActor.assumeIsolated {
                guard self.web === web, self.popover === popover, let pair = value as? [Double], pair.count == 3 else { return }
                let now = popover.contentSize
                let width = pair[2] > 0 ? max(25, pair[2].rounded(.up)) : max(now.width, pair[0])
                let wanted = NSSize(width: min(800, width), height: min(600, max(now.height, pair[1])))
                if wanted != now { self.apply(wanted) }
            }
        }
    }

    // MARK: - the page asking

    func webViewDidClose(_ webView: WKWebView) { close() }

    /// Loaded: measured once more, with its pictures and fonts in, and
    /// opened at that size; then followed.
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === web else { return }
        guard !shown else { return follow() }
        loaded = true
        settle(webView, last: nil, tries: 0)
    }

    /// Many popups fill themselves in from a reply of their worker just
    /// after loading — a list of cookies, an account. Measured every 80 ms
    /// until two measures agree, for 0.4 s at most, so the popover opens at
    /// the size the page settles at rather than jumping to it.
    private func settle(_ webView: WKWebView, last: NSSize?, tries: Int) {
        webView.evaluateJavaScript("(\(ExtensionPopup.preferred))()") { [weak self] value, _ in
            MainActor.assumeIsolated {
                guard let self, webView === self.web, !self.shown else { return }
                var size = last
                if let pair = value as? [Double], pair.count == 2 { size = NSSize(width: pair[0], height: pair[1]) }
                if let size, let last, abs(size.width - last.width) <= 1, abs(size.height - last.height) <= 1 || tries >= 5 {
                    self.apply(size)
                    self.reveal()
                    self.follow()
                    return
                }
                if tries >= 5 {
                    if let size { self.apply(size) }
                    self.reveal()
                    self.follow()
                    return
                }
                // Sized backstage as it goes, so the page lays out at the
                // room it will have.
                if let size { self.apply(size) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self, weak webView] in
                    guard let self, let webView else { return }
                    self.settle(webView, last: size, tries: tries + 1)
                }
            }
        }
    }

    /// A link that asks for a new window becomes a tab, and the popup goes —
    /// the way it does in Chrome when you follow a link out of one.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        leave(for: action.request.url)
        return nil
    }

    /// A link with target="_blank" (or a form aimed at a new window): in a
    /// view built from an extension's configuration WebKit asks for its
    /// policy and then never asks for the new view, so the click did
    /// nothing — Raindrop.io's Sign in (idea 972). It's taken here instead.
    /// window.open still comes through createWebViewWith above.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard action.targetFrame == nil, webView === web else { return decisionHandler(.allow) }
        decisionHandler(.cancel)
        leave(for: action.request.url)
    }

    private func leave(for url: URL?) {
        // The same rule as tabs.create: never a file on this Mac, never javascript:.
        if let url, (try? Extensions.mayOpen(url)) != nil {
            Extensions.shared.browser?.open(url, foreground: true)
        }
        close()
    }

    /// The click being handled, not the live mouse state: AppKit can close
    /// the popover on mouse-up, when no button is pressed any more. The
    /// event also keeps its location if the pointer has since moved.
    func popoverWillClose(_ notification: Notification) {
        guard (notification.object as? NSPopover) === popover, let id = extensionID,
              let button, let window = button.window, let event = NSApp.currentEvent,
              event.window === window, event.type == .leftMouseDown || event.type == .leftMouseUp else { return }
        let spot = button.convert(event.locationInWindow, from: nil)
        if button.bounds.contains(spot) { closedByButton = (id, Date()) }
    }

    /// Only for the popover that is up: closing the last one animates, and
    /// its notification can land after the next one has opened.
    func popoverDidClose(_ notification: Notification) {
        guard (notification.object as? NSPopover) === popover else { return }
        measuring?.invalidate()
        measuring = nil
        forget()
    }
}

/// The popup page, as WebKit finds it: in the browser's window, but not
/// among its tabs — which is where Chrome puts a popup too.
@available(macOS 15.4, *)
@MainActor
final class PopupPage: NSObject, WKWebExtensionTab {
    weak var web: WKWebView?
    weak var browser: Browser?

    init(web: WKWebView, browser: Browser? = nil) {
        self.web = web
        self.browser = browser
    }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        (browser ?? Extensions.shared.browser).map(Extensions.shared.window(of:))
    }
    func indexInWindow(for context: WKWebExtensionContext) -> Int { NSNotFound }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { web }
    func title(for context: WKWebExtensionContext) -> String? { web?.title }
    func url(for context: WKWebExtensionContext) -> URL? { web?.url }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !(web?.isLoading ?? false) }
    func isSelected(for context: WKWebExtensionContext) -> Bool { false }
    func close(for context: WKWebExtensionContext) async throws { ExtensionPopup.shared.close() }
}

