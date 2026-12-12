import XCTest
import WebKit
@testable import Search

@MainActor
final class IdleWebAudioTests: XCTestCase {
    override class func setUp() {
        setenv("SEARCH_PROBE", "audio-clock-\(getpid())", 1)
        super.setUp()
    }

    // A page can use currentTime to decide when to create its next source.
    // Suspending when the last source ends prevents that decision forever.
    func testHiddenTabCanScheduleAnotherSoundAfterLongGap() async throws {
        _ = NSApplication.shared
        let config = Web.configuration(store: .nonPersistent())
        config.mediaTypesRequiringUserActionForPlayback = .audio
        let tab = Search.Tab(configuration: config)
        let web = tab.web
        let window = NSWindow(contentRect: NSRect(x: -18000, y: -18000, width: 400, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = web
        window.orderFrontRegardless()
        defer {
            window.orderOut(nil)
            tab.close()
        }
        web.loadHTMLString("<body>Clock</body>", baseURL: URL(string: "https://audio.invalid/"))
        for _ in 0..<200 where web.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertFalse(web.isLoading)
        _ = try await web.evaluateJavaScript("""
        if (!document.hidden) throw Error("Expected a hidden view");
        const ctx = new AudioContext();
        let completed = 0;
        function chime() {
          const source = ctx.createBufferSource();
          source.buffer = ctx.createBuffer(1, 2048, ctx.sampleRate);
          source.connect(ctx.destination);
          source.onended = () => { completed++; };
          source.start();
        }
        ctx.resume();
        chime();
        const deadline = ctx.currentTime + 32;
        function schedule() {
          if (ctx.currentTime >= deadline) chime();
          else setTimeout(schedule, 200);
        }
        schedule();
        true
        """)
        // Exercise the original 30-second cutoff without touching the page
        // during the gap. The second silent buffer must actually finish.
        try await Task.sleep(for: .seconds(34))
        for _ in 0..<20 {
            if try await web.evaluateJavaScript("completed") as? Int == 2 { break }
            try await Task.sleep(for: .milliseconds(500))
        }
        let result = try await web.evaluateJavaScript("""
        const report = [document.hidden, completed, ctx.state, ctx.currentTime];
        ctx.close();
        report
        """)
        let values = try XCTUnwrap(result as? [Any])
        XCTAssertEqual(values[0] as? Bool, true)
        XCTAssertEqual(values[1] as? Int, 2, "Hidden tab audio state: \(values)")
    }
}
