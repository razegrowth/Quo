import AppKit
import XCTest
@testable import Search

@MainActor
final class BrowserPerformanceTests: XCTestCase {
    override class func setUp() {
        setenv("SEARCH_PROBE", "performance-\(getpid())", 1)
        super.setUp()
    }

    func testHomeRankingAndSearchAfterTitleAndSyncChanges() {
        let h = History(file: "home-\(UUID()).json")
        defer { h.retire() }
        h.flush()
        let now = Date()
        let url = URL(string: "http://www.top.example/a")!
        let second = URL(string: "https://top.example/b")!
        for i in 0..<50 {
            h.take(URL(string: "https://h\(i).example/")!, title: "Page", count: i % 4 + 1, last: now)
        }
        h.take(url, title: "Old", count: 3, last: now)
        h.take(second, title: "New", count: 2, last: now)
        let all = h.mostVisited(limit: 100, now: now)
        XCTAssertEqual(all.first?.host, "top.example")
        XCTAssertEqual(all.first?.url.scheme, "https")
        XCTAssertEqual(all.first?.title, "Old")
        XCTAssertEqual(h.mostVisited(now: now), Array(all.prefix(8)))
        XCTAssertEqual(h.mostVisited(now: now.addingTimeInterval(1)), Array(all.prefix(8)))
        XCTAssertEqual(h.mostVisited(hiding: ["top.example"], now: now), Array(all.dropFirst().prefix(8)))
        h.retitle(url, "UniqueTitle")
        XCTAssertEqual(h.mostVisited(now: now).first?.title, "UniqueTitle")
        XCTAssertEqual(h.suggestions(for: "uniquetitle").first?.url, url)
        let gone = [url.absoluteString: now.timeIntervalSince1970, "https://h0.example/": now.timeIntervalSince1970]
        XCTAssertEqual(h.forget(handed: HistoryForgets(pages: gone)), 2)
        XCTAssertEqual(h.mostVisited(limit: 100, now: now).first { $0.host == "top.example" }?.title, "New")
        XCTAssertTrue(h.suggestions(for: "uniquetitle").isEmpty)
        h.forget()
        XCTAssertTrue(h.mostVisited(limit: 100, now: now).isEmpty)
    }

    func testGroupRowsFollowFoldsSplitsAndMoves() {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        // Keep the synthetic row out of the next test window.
        browser.leaveFiles()
        let prefs = browser.prefs
        let saved = (prefs.usesTabGroups, prefs.splitView)
        defer {
            browser.closeAll()
            (prefs.usesTabGroups, prefs.splitView) = saved
        }
        prefs.usesTabGroups = true
        prefs.splitView = true
        for i in 0..<5 {
            if i > 0 { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://site\(i).example/")!, title: "Page")
        }
        guard browser.tabs.count >= 5 else { return XCTFail("Missing tabs") }
        let tabs = browser.tabs
        let parent = browser.addTabGroup(containing: tabs[0])
        let child = browser.addTabGroup(containing: tabs[1])
        browser.move(tabs[2], toGroup: child)
        browser.pair(tabs[2], with: tabs[1], onLeft: false)
        guard browser.tabGroups.count == 2 else { return XCTFail("Missing groups") }
        browser.tabGroups[1].parent = parent
        browser.activeID = tabs[2].id
        func compare() {
            let rows = browser.shownGroupRows
            XCTAssertEqual(rows.map(\.group.id), browser.shownGroups.map(\.group.id))
            XCTAssertEqual(rows.map(\.depth), browser.shownGroups.map(\.depth))
            for row in rows {
                XCTAssertEqual(row.members.map(\.id), browser.visibleTabs(in: row.group).map(\.id))
            }
        }
        compare()
        browser.tabGroups[0].collapsed = true
        compare()
        browser.tabGroups[0].collapsed = false
        browser.move(tabs[3], toGroup: parent)
        compare()
    }
}
