import XCTest
import WebKit
import SwiftUI
import Network
@testable import Quo

@MainActor
final class BrowserTests: XCTestCase {
    func testAddresses() {
        for value in ["example.com:8443", "example.com?ref=abc", "example.com#intro",
                      "localhosttest.com", "EXAMPLE.com/Case?a=A%2FB"] {
            XCTAssertEqual(Address.url(value)?.absoluteString, "https://" + value)
        }
        XCTAssertEqual(Address.url("localhost:3000")?.scheme, "http")
        XCTAssertEqual(Address.url("127.0.0.1:8080")?.scheme, "http")
        XCTAssertNil(Address.url("find something"))
        XCTAssertNil(Address.url("alice@example.com"))
    }

    func testFlingHitTesting() {
        let deck = Deck(size: CGSize(width: 420, height: 912), insets: EdgeInsets())
        let center = CGPoint(x: 210, y: 420)
        XCTAssertEqual(deck.hit(center, position: 3.25, count: 20), 3)
        XCTAssertEqual(deck.hit(center, position: 14, count: 20), 14)
        XCTAssertNil(deck.hit(.zero, position: 14, count: 20))
        for frame in 0...120 {
            let index = CGFloat(frame) / 10
            let tapped = deck.hit(center, position: index, count: 20)
            XCTAssertNotNil(tapped)
            if let tapped { XCTAssertLessThan(abs(CGFloat(tapped) - index), 0.6) }
        }
    }

    func testDownloadSessionIsolation() {
        let first = Tab(url: nil, incognito: true)
        let second = Tab(url: nil, incognito: true)
        let normal = Tab(url: nil)
        defer { first.close(); second.close(); normal.close() }
        let store = WKWebsiteDataStore.nonPersistent()
        let web = first.webView(store: store)
        let alternate = second.webView(store: store)
        _ = normal.webView(store: .default())
        var request = URLRequest(url: URL(string: "https://example.invalid/file")!)
        let origin = Downloads.Origin(web, request: request)
        XCTAssertTrue(origin.retryView(in: [normal, second, first], hiding: false) === web)
        XCTAssertTrue(origin.retryView(in: [normal, second], hiding: false) === alternate)
        XCTAssertNil(origin.retryView(in: [normal], hiding: false))
        XCTAssertNil(origin.retryView(in: [first], hiding: true))
        request.httpMethod = "POST"
        XCTAssertNil(Downloads.Origin(web, request: request).retryView(in: [first], hiding: false))
    }

    func testIdentity() {
        func key(_ value: String) -> String { Address.pageKey(URL(string: value)!) }
        XCTAssertEqual(key("https://EXAMPLE.com"), key("https://example.com/"))
        XCTAssertNotEqual(key("https://example.com/A"), key("https://example.com/a"))
        XCTAssertNotEqual(key("https://example.com/?a=B"), key("https://example.com/?a=b"))
    }

    func testSafeCleanup() throws {
        var request = URLRequest(url: URL(string: "https://example.com/send?x=1&utm_source=t#section")!)
        request.setValue("test", forHTTPHeaderField: "X-Test")
        let (clean, count) = try XCTUnwrap(Blocker.cleanedNavigation(request))
        XCTAssertEqual(clean.url?.absoluteString, "https://example.com/send?x=1#section")
        XCTAssertEqual(count, 1)
        XCTAssertEqual(clean.value(forHTTPHeaderField: "X-Test"), "test")
        XCTAssertNil(Blocker.cleanedNavigation(clean))
        let signed = URL(string: "https://example.com/?key=a%2Bb%2Fc&%75tm_source=a&x=1&x=2")!
        XCTAssertEqual(Blocker.scrub(signed)?.0.absoluteString, "https://example.com/?key=a%2Bb%2Fc&x=1&x=2")
        request.httpMethod = "POST"
        request.httpBody = Data("form=test".utf8)
        XCTAssertNil(Blocker.cleanedNavigation(request))
        request.httpMethod = "GET"
        XCTAssertNil(Blocker.cleanedNavigation(request))
    }

    func testInactivePageReleasesWebViewAndKeepsState() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters)
        defer { server.cancel() }
        server.newConnectionHandler = { connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                let body = "<title>Restored page</title><p>hello</p>"
                let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data((header + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        server.start(queue: .main)
        try await waitUntil { (server.port?.rawValue ?? 0) > 0 }
        let port = try XCTUnwrap(server.port)
        let url = try XCTUnwrap(URL(string: "http://localhost:\(port.rawValue)/page"))
        let tab = Tab(url: url, incognito: true)
        let store = WKWebsiteDataStore.nonPersistent()
        defer { tab.close() }
        let web = tab.webView(store: store)
        let window = try XCTUnwrap(Browser.shared.screen?.view.window)
        window.addSubview(web)
        try await waitUntil { !web.isLoading && web.title == "Restored page" }
        XCTAssertTrue(tab.canDiscard)
        tab.unload()
        XCTAssertFalse(tab.isBuilt)
        XCTAssertNotNil(tab.interactionState)
        let next = tab.webView(store: store)
        window.addSubview(next)
        XCTAssertFalse(web === next)
        XCTAssertNil(tab.interactionState)
        try await waitUntil { !next.isLoading && next.title == "Restored page" }
        XCTAssertEqual(next.url, url)
        let body = try await next.evaluateJavaScript("document.body.textContent")
        XCTAssertEqual(body as? String, "hello")
    }

    func testPrivateTabIsNotDiscardedAfterEditing() async throws {
        let tab = Tab(url: nil, incognito: true)
        let web = tab.webView(store: .nonPersistent())
        defer { tab.close() }
        web.loadHTMLString("<input id='text'>", baseURL: URL(string: "https://example.invalid/"))
        try await waitUntil { !web.isLoading && web.url != nil }
        XCTAssertTrue(tab.canDiscard)
        XCTAssertNotNil(tab.liveState)
        _ = try await web.evaluateJavaScript("document.querySelector('input').dispatchEvent(new Event('input'))")
        try await waitUntil { !tab.canDiscard }
        XCTAssertFalse(web.configuration.websiteDataStore.isPersistent)
    }

    func testPopupRelationship() async throws {
        try isolatedSimulator()
        let tabs = Tabs.shared
        let parent = tabs.open(nil, incognito: true)
        let web = parent.webView(store: tabs.store(for: parent))
        defer {
            for tab in tabs.all where tab === parent || tab.opener === parent { tabs.close(tab, remember: false) }
        }
        web.loadHTMLString("<p>opener</p>", baseURL: nil)
        try await waitUntil { !web.isLoading && web.url != nil }
        _ = try await web.evaluateJavaScript("window.child = window.open('about:blank'); !!window.child")
        try await waitUntil { tabs.current?.opener === parent }
        let popup = try XCTUnwrap(tabs.current)
        let child = try XCTUnwrap(popup.web)
        XCTAssertTrue(popup.incognito)
        XCTAssertTrue(web.configuration.websiteDataStore === child.configuration.websiteDataStore)
        let connected = try await child.evaluateJavaScript("!!window.opener")
        XCTAssertEqual(connected as? Bool, true)
        _ = try await child.evaluateJavaScript("window.close()")
        try await waitUntil { tabs.current === parent && !tabs.all.contains { $0 === popup } }
    }

    func testExternalLinkDismissesOverlays() throws {
        try isolatedSimulator()
        let browser = Browser.shared
        browser.sheet = .settings
        browser.spacesOpen = true
        browser.go(URL(string: "about:blank")!)
        XCTAssertNil(browser.sheet)
        XCTAssertFalse(browser.spacesOpen)
        XCTAssertEqual(browser.panel, .none)
        if let tab = Tabs.shared.current { Tabs.shared.close(tab, remember: false) }
    }

    func testWithdrawalFollowsInflightSaveAndRetries() async throws {
        try isolatedSimulator()
        let backend = DelayedBackend()
        let sync = MacSync(backend: backend)
        defer { UserDefaults.standard.set(true, forKey: "sync.on") }
        sync.on = true
        sync.pass()
        try await waitUntil { backend.resumeWrite != nil }
        sync.on = false
        backend.resumeWrite?.resume()
        try await waitUntil { !sync.running }
        XCTAssertEqual(backend.events, ["saved", "deleted history", "failed tabs"])
        XCTAssertNotNil(sync.problem)
        sync.pass()
        try await waitUntil { !sync.running }
        XCTAssertEqual(backend.events.last, "deleted tabs")
        XCTAssertNil(sync.problem)
    }

    func testFailedFetchRetriesSamePage() async throws {
        try isolatedSimulator()
        let backend = DelayedBackend()
        backend.failFetch = true
        let sync = MacSync(backend: backend)
        sync.on = true
        sync.pass()
        try await waitUntil { !sync.running }
        XCTAssertNotNil(sync.problem)
        sync.pass()
        try await waitUntil { !sync.running }
        XCTAssertEqual(backend.tokens.count, 2)
        XCTAssertEqual(backend.tokens.first, backend.tokens.last)
        XCTAssertTrue(backend.events.isEmpty)
    }

    func testPrivateUndoExpires() throws {
        try isolatedSimulator()
        let tabs = Tabs.shared
        let tab = tabs.open(URL(string: "about:blank"), incognito: true)
        tabs.close(tab)
        XCTAssertTrue(tabs.closed.contains { $0.id == tab.id })
        XCTAssertFalse(tabs.recentlyClosed.contains { $0.id == tab.id })
        tabs.expirePrivateUndo()
        XCTAssertFalse(tabs.closed.contains { $0.id == tab.id })
    }

    func testPrivateRoutingDoesNotReadHistory() throws {
        try isolatedSimulator()
        History.shared.record(URL(string: "https://quoprivatetest.example/abc")!, title: "Test")
        XCTAssertNotNil(Routing.site(for: "quoprivatetest"))
        XCTAssertNil(Routing.site(for: "quoprivatetest", incognito: true))
        XCTAssertNil(SearchPanel.site(completing: "quoprivat", incognito: true))
    }

    private func isolatedSimulator() throws {
        #if targetEnvironment(simulator)
        try XCTSkipUnless(!MacSync.cloudKitBuilt && ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?.hasPrefix("QuoRegression-") == true)
        #else
        throw XCTSkip("Requires a disposable simulator")
        #endif
    }

    private func waitUntil(file: StaticString = #filePath, line: UInt = #line, _ ready: () -> Bool) async throws {
        for _ in 0..<250 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out waiting for browser state", file: file, line: line)
        throw URLError(.timedOut)
    }
}

@MainActor
private final class DelayedBackend: SyncBackend {
    var events: [String] = []
    var tokens: [Data?] = []
    var failFetch = false
    var resumeWrite: CheckedContinuation<Void, Never>?
    let label = "Regression"
    func prepare() async throws -> String { "regression" }
    func fetch(since token: Data?) async throws -> (changed: [String: SyncFile], deleted: [String], token: Data?, more: Bool, complete: Bool) {
        tokens.append(token)
        if failFetch { throw URLError(.networkConnectionLost) }
        let other = SyncFile(format: SyncMerge.format, device: "other", name: "Mac", scope: MacSync.personal,
                             written: 1, items: [:])
        return (["other": other], [], nil, false, true)
    }
    func save(_ file: SyncFile, as name: String) async throws {
        if file.scope == MacSync.tabsScope {
            await withCheckedContinuation { resumeWrite = $0 }
            events.append("saved")
        } else {
            events.append("unexpected write")
        }
    }
    func delete(_ name: String) async throws {
        if name.hasPrefix(MacSync.historyScope) {
            events.append("deleted history")
        } else if !events.contains("failed tabs") {
            events.append("failed tabs")
            throw URLError(.notConnectedToInternet)
        } else {
            events.append("deleted tabs")
        }
    }
}
