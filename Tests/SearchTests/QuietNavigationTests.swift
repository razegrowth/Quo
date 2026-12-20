import AppKit
import WebKit
import XCTest
@testable import Search

@MainActor
final class QuietNavigationTests: XCTestCase {
    func testTimeoutKeepsViewAliveUntilWebKitReturns() async throws {
        _ = NSApplication.shared
        var results = [Result<URL, Error>]()
        let flow = ExtensionAuth.Quiet(extensionID: "test", abortOnLoad: false) { results.append($0) }
        weak var pending: WKWebView?
        try autoreleasepool {
            flow.start(URL(string: "http://127.0.0.1:1/")!, limit: 60)
            let view = try XCTUnwrap(flow.view)
            pending = view
            flow.webView(view, didFailProvisionalNavigation: nil, withError: URLError(.timedOut))
            XCTAssertNil(view.navigationDelegate)
            XCTAssertNil(view.uiDelegate)
            XCTAssertNil(flow.view)
            flow.end(.success(URL(string: "https://example.invalid")!))
        }
        XCTAssertEqual(results.count, 1)
        XCTAssertThrowsError(try results.first?.get())
        XCTAssertNotNil(pending, "WebKit is still unwinding the failed navigation")
        for _ in 0..<100 where pending != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(pending, "The finished view should be released")
    }
}
