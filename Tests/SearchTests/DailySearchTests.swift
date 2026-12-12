import AppKit
import XCTest
@testable import Search

@MainActor
final class DailySearchTests: XCTestCase {
    override class func setUp() {
        setenv("SEARCH_PROBE", "daily-search-\(getpid())", 1)
        super.setUp()
    }

    override class func tearDown() {
        if let world = Store.world, world.hasPrefix("daily-search-") {
            try? FileManager.default.removeItem(at: Store.folder)
            UserDefaults.standard.removePersistentDomain(forName: "com.officecommun.search.test.\(world)")
        }
        super.tearDown()
    }

    func testLimitedBookmarksMatchFullRanking() {
        let saved = Bookmarks(file: "daily-\(UUID()).json")
        defer { saved.retire() }
        let titles = ["Project docs", "Projects", "Projedt", "My project", "Café project", "Проба"]
        var pages = (0..<36).map { i in
            Bookmark.site(titles[i % titles.count], URL(string: "https://example.org/\(i)/docs")!)
        }
        pages.append(.site("Home", URL(string: "https://project.example.org/docs")!))
        pages.append(.site("Project", URL(string: "https://x.io")!))
        _ = saved.insert(.folder("Imported", pages), into: nil)
        for query in ["pr", "project", "proejct", "project docs", "docs", "example", "café", "проба", "absent"] {
            let all = saved.places(for: query, limit: pages.count)
            for limit in [1, 2, 3, 8] {
                let top = saved.places(for: query, limit: limit)
                XCTAssertEqual(top.found.count, min(limit, all.found.count), query)
                XCTAssertEqual((top.found + top.slips).map(\.url),
                               (all.found + all.slips).prefix(limit).map(\.url), query)
            }
        }
    }

    func testOpenTabsKeepStableOrderAndSwitcherRetracesSteps() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let browser = Browser(record: WindowRecord())
        browser.leaveFiles()
        defer { browser.closeAll() }
        for i in 0..<18 {
            if browser.tabs.last?.isBlank == false { browser.newTab() }
            browser.tabs.last?.restore(url: URL(string: "https://site\(i).example/path")!, title: "Tab \(i)")
        }
        for (i, tab) in browser.tabs.enumerated() {
            tab.touch(at: Date(timeIntervalSince1970: Double(i % 4)))
        }
        for front in [false, true] {
            for needle in ["", "tab", "tab 1", "path", "missing"] {
                let expected = browser.tabs
                    .filter { (front || $0.id != browser.activeID) && !$0.isBlank }
                    .filter { tab in
                        needle.isEmpty || tab.label.lowercased().contains(needle)
                            || (tab.address.map { Address.pretty($0) } ?? "").contains(needle)
                    }
                    .sorted { $0.touched > $1.touched }
                    .prefix(needle.isEmpty ? 6 : 3)
                    .compactMap(\.address)
                XCTAssertEqual(browser.openPages(matching: needle, front: front).map(\.url), expected, needle)
            }
        }
        browser.switchTabs(backwards: false)
        let first = browser.tabSwitcher.selectedID
        XCTAssertNotNil(first)
        browser.switchTabs(backwards: false)
        XCTAssertNotEqual(browser.tabSwitcher.selectedID, first)
        browser.switchTabs(backwards: true)
        XCTAssertEqual(browser.tabSwitcher.selectedID, first)
        browser.tabSwitcher.cancel()
    }
}
