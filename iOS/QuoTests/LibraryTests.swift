import XCTest
import WebKit
import Network
import SwiftUI
@testable import Quo

@MainActor
final class LibraryTests: XCTestCase {
    private func disposable() throws {
        try XCTSkipUnless(!MacSync.cloudKitBuilt && ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?.hasPrefix("QuoRegression-") == true)
    }

    func testBookmarkCycleAndRemoteEdit() throws {
        let page = Bookmark(title: "Page", url: "https://example.org/")
        let child = Bookmark(title: "Child", children: [page])
        let root = Bookmark(title: "Root", children: [child])
        var draft = BookmarkDraft(item: root, parent: child.id, editing: true)
        XCTAssertNil(BookmarkTree.applying(draft, to: [root]))
        draft.item.title = "Renamed"
        draft.parent = nil
        let latest = Bookmark(id: root.id, title: "Root", children: [page, child])
        let renamed = try XCTUnwrap(BookmarkTree.applying(draft, to: [latest]))
        XCTAssertEqual(renamed.first?.children, latest.children)
        XCTAssertNil(BookmarkTree.applying(draft, to: []))
    }

    func testBookmarkSyncRoundTrip() throws {
        try disposable()
        let sync = MacSync.shared
        let main = BookmarkDraft(item: Bookmark(title: "Reading", children: []))
        XCTAssertTrue(sync.applyBookmark(main))
        defer { _ = sync.applyBookmark(BookmarkDraft(item: main.item, editing: true), deleting: true) }
        var draft = BookmarkDraft.page(URL(string: "https://example.org/book")!, title: "Read")
        XCTAssertTrue(sync.applyBookmark(draft))
        draft.editing = true
        draft.parent = main.id
        draft.item.title = "Changed"
        XCTAssertTrue(sync.applyBookmark(draft))
        let rebuilt = SyncItems.applyBookmarks(SyncItems.bookmarks(sync.bookmarks))
        XCTAssertEqual(rebuilt.first(where: { $0.id == main.id })?.children?.first?.title, "Changed")
        XCTAssertTrue(sync.applyBookmark(draft, deleting: true))
        XCTAssertFalse(BookmarkTree.entries(sync.bookmarks).contains { $0.id == draft.id })
    }

    func testHistoryDeletion() throws {
        try disposable()
        let history = History.shared
        let url = URL(string: "https://example.org/history-test")!
        history.record(url, title: "First")
        history.record(url, title: "Second")
        let visit = try XCTUnwrap(history.visits.first { $0.url == url.absoluteString })
        XCTAssertEqual(visit.count, 2)
        history.remove(visit)
        XCTAssertFalse(history.visits.contains { $0.id == visit.id })
        XCTAssertNotNil(history.forgets.pages[visit.url])
    }

    func testClearingWebsitePreservesOtherCookies() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        for host in ["first.example.org", "second.example.net"] {
            let cookie = try XCTUnwrap(HTTPCookie(properties: [
                .domain: host, .path: "/", .name: "test", .value: host
            ]))
            await store.httpCookieStore.setCookie(cookie)
        }
        let records = await store.dataRecords(ofTypes: [WKWebsiteDataTypeCookies])
        let first = try XCTUnwrap(records.first { WebsiteDataView.matches($0.displayName, host: "first.example.org") })
        await WebsiteDataView.clear(first, in: store)
        let cookies = await store.httpCookieStore.allCookies()
        XCTAssertEqual(cookies.map(\.value), ["second.example.net"])
    }

    func testWebsiteScope() {
        XCTAssertTrue(WebsiteDataView.matches("example.org", host: "WWW.example.org"))
        XCTAssertTrue(WebsiteDataView.matches("example.org", host: "example.org"))
        XCTAssertFalse(WebsiteDataView.matches("example.org", host: "notexample.org"))
        XCTAssertFalse(WebsiteDataView.matches("example.org", host: "example.org.other.org"))
    }

    func testGridOrderAndArchive() throws {
        try disposable()
        let tabs = Tabs.shared
        let url = URL(string: "about:blank")!
        let a = tabs.open(url, front: false)
        let b = tabs.open(url, incognito: true, front: false)
        let c = tabs.open(url, front: false)
        defer {
            for tab in tabs.all where [a.id, b.id, c.id].contains(tab.id) { tabs.close(tab, remember: false) }
        }
        tabs.move(a.id, onto: c.id)
        XCTAssertEqual(tabs.regular.suffix(2).map(\.id), [c.id, a.id])
        tabs.move(b.id, onto: a.id)
        XCTAssertEqual(tabs.regular.suffix(2).map(\.id), [c.id, a.id])
        a.interactionState = Data([1, 2])
        a.desktop = true
        a.lastActive = .distantPast
        b.lastActive = .distantPast
        tabs.archiveInactive()
        let entry = try XCTUnwrap(tabs.archived.first { $0.id == a.id })
        XCTAssertTrue(tabs.incognito.contains { $0 === b })
        XCTAssertEqual(entry.state, Data([1, 2]))
        XCTAssertEqual(entry.desktop, true)
        // A legacy archive with no state must still decode.
        let old = #"{"id":"00000000-0000-0000-0000-000000000001","url":"https://example.org","title":"Page","archived":123}"#
        XCTAssertNil(try JSONDecoder().decode(Tabs.Archived.self, from: Data(old.utf8)).state)
        tabs.forgetArchived(entry)
    }

    func testArchiveRestoresWebKitHistory() async throws {
        try disposable()
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters)
        defer { server.cancel() }
        server.newConnectionHandler = { connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { _, _, _, _ in
                let body = "<title>Article</title><body style='height:10000px'>Hello</body>"
                let header = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n"
                connection.send(content: Data((header + body).utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
        server.start(queue: .main)
        try await waitUntil { (server.port?.rawValue ?? 0) > 0 }
        let port = try XCTUnwrap(server.port)
        let url = try XCTUnwrap(URL(string: "http://localhost:\(port.rawValue)/one"))
        let second = url.deletingLastPathComponent().appendingPathComponent("two")
        let tabs = Tabs.shared
        let tab = tabs.open(url, front: false)
        defer { tabs.close(tab, remember: false) }
        tab.desktop = true
        let web = tab.webView(store: tabs.store(for: tab))
        let window = try XCTUnwrap(Browser.shared.screen?.view.window)
        web.frame = window.bounds
        window.addSubview(web)
        try await waitUntil { !web.isLoading && web.backForwardList.currentItem?.url == url }
        web.load(URLRequest(url: second))
        try await waitUntil { !web.isLoading && web.url == second && web.canGoBack }
        try await waitUntil { web.scrollView.contentSize.height > 1100 }
        web.scrollView.setContentOffset(CGPoint(x: 0, y: 500), animated: false)
        try await Task.sleep(for: .milliseconds(350))
        tab.lastActive = .distantPast
        tabs.archiveInactive()
        let entry = try XCTUnwrap(tabs.archived.first { $0.id == tab.id })
        XCTAssertNotNil(entry.state)
        tabs.restore(entry)
        let restored = try XCTUnwrap(tabs.current)
        XCTAssertEqual(restored.id, tab.id)
        XCTAssertFalse(tabs.archived.contains { $0.id == tab.id })
        let next = restored.webView(store: tabs.store(for: restored))
        try await waitUntil { !next.isLoading && next.url == second && next.canGoBack }
        XCTAssertEqual(next.backForwardList.backItem?.url, url)
        try await waitUntil { next.scrollView.contentOffset.y > 350 }
        XCTAssertEqual(next.customUserAgent, Quo.Tab.desktopAgent)
    }

    func testDownloadRecovery() async throws {
        try disposable()
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters)
        defer { server.cancel() }
        let size = 2 * 1024 * 1024
        let first = 512 * 1024
        let rangeRead = expectation(description: "Server received a nonzero Range request")
        server.newConnectionHandler = { connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let request = String(decoding: data ?? Data(), as: UTF8.self).lowercased()
                let offset = request.components(separatedBy: "range: bytes=").dropFirst().first
                    .flatMap { Int($0.prefix(while: \.isNumber)) } ?? 0
                let range = offset > 0 ? "Content-Range: bytes \(offset)-\(size-1)/\(size)\r\n" : ""
                let status = offset > 0 ? "206 Partial Content" : "200 OK"
                let headers = "HTTP/1.1 \(status)\r\nContent-Disposition: attachment; filename=test.bin\r\nAccept-Ranges: bytes\r\nETag: \"test-v1\"\r\nContent-Type: application/octet-stream\r\nContent-Length: \(size-offset)\r\n\(range)Connection: close\r\n\r\n"
                let bytes = Data(repeating: 42, count: offset > 0 ? size-offset : first)
                connection.send(content: Data(headers.utf8) + bytes, completion: .contentProcessed { _ in
                    if offset > 0 { rangeRead.fulfill(); connection.cancel() }
                    else { DispatchQueue.main.asyncAfter(deadline: .now() + 10) { connection.cancel() } }
                })
            }
        }
        server.start(queue: .main)
        try await waitUntil { (server.port?.rawValue ?? 0) > 0 }
        let port = try XCTUnwrap(server.port)
        let url = URL(string: "http://localhost:\(port.rawValue)/download")!
        let tab = Tab(url: nil)
        defer { tab.close() }
        _ = tab.webView(store: .default())
        let transfers = Downloads()
        transfers.start(url, in: tab)
        try await waitUntil { transfers.items.contains { $0.source == url && $0.received > 0 } }
        let item = try XCTUnwrap(transfers.items.first { $0.source == url })
        XCTAssertFalse(FileManager.default.fileExists(atPath: Downloads.folder.appendingPathComponent(item.name).path))
        transfers.pause(item)
        try await waitUntil { transfers.items.contains { $0.id == item.id && $0.paused } }
        let restored = Downloads()
        defer { for file in restored.items where file.id == item.id { restored.remove(file) } }
        let paused = try XCTUnwrap(restored.items.first { $0.id == item.id })
        XCTAssertTrue(paused.paused)
        XCTAssertTrue(paused.resumable)
        restored.retry(paused)
        try await waitUntil { restored.items.contains { $0.id == item.id && $0.done } }
        await fulfillment(of: [rangeRead], timeout: 1)
        let result = try XCTUnwrap(restored.items.first { $0.id == item.id }?.file)
        XCTAssertEqual(try Data(contentsOf: result), Data(repeating: 42, count: size))
    }

    private func waitUntil(file: StaticString = #filePath, line: UInt = #line, _ ready: () -> Bool) async throws {
        for _ in 0..<300 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out", file: file, line: line)
        throw URLError(.timedOut)
    }
}
