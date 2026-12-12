import XCTest
import WebKit
@testable import Search

@MainActor
final class IdleEnergyTests: XCTestCase {
    func testDetachedDragStopsTicking() async throws {
        let port = ScrollPortBox()
        let drag = DragAutoScroller()
        drag.start(scrollPort: port, vertical: true, browser: nil)
        defer { drag.stop() }
        let timer = try XCTUnwrap(Mirror(reflecting: drag).children.first { $0.label == "timer" }?.value as? Timer)
        timer.fire()
        XCTAssertFalse(timer.isValid)
    }

    func testIdleAgentKeepsStaticBorder() throws {
        let view = AgentGlowView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let layers = try XCTUnwrap(view.layer?.sublayers?.compactMap { $0 as? CAGradientLayer })
        XCTAssertEqual(layers.count, 2)
        view.busy = false
        for layer in layers {
            XCTAssertNil(layer.animation(forKey: "turn"))
            XCTAssertGreaterThan(layer.opacity, 0)
        }
        view.busy = true
        if !Motion.reduced {
            for layer in layers { XCTAssertNotNil(layer.animation(forKey: "turn")) }
        }
    }

    func testChangingPageOnlyChecksSignInWhenPossible() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        let script = FormRelay.script.replacingOccurrences(of: "window.webkit.messageHandlers.officeForms.postMessage",
                                                          with: "record")
        let body = """
        const events = [], record = e => events.push(e.kind);
        // Advance the relay's timers after WebKit delivers each mutation batch.
        // A hidden test view can otherwise throttle even short waits to seconds.
        let now = 0, serial = 0;
        const timers = new Map();
        function setTimeout(fn, delay) {
            timers.set(++serial, { fn, due: now + delay });
            return serial;
        }
        function clearTimeout(id) { timers.delete(id); }
        async function wait(ms) {
            await Promise.resolve();
            const end = now + ms;
            while (timers.size) {
                const [id, task] = [...timers].sort((a,b) => a[1].due - b[1].due)[0];
                if (task.due > end) break;
                timers.delete(id);
                now = task.due;
                task.fn();
                await Promise.resolve();
            }
            now = end;
        }
        document.body.innerHTML = '<input type="search"><div></div>' + '<span>text</span>'.repeat(20000);
        const feed = document.querySelector('div');
        const all = document.querySelectorAll.bind(document);
        let scans = 0;
        document.querySelectorAll = selector => {
            if (selector.includes('password')) scans++;
            return all(selector);
        };
        \(script)
        await wait(2400);
        scans = 0;
        async function stream() {
            for (let i = 0; i < 12; i++) {
                feed.innerHTML = '<b>' + i + '</b>';
                await wait(100);
            }
            await wait(350);
            return scans;
        }
        const before = await stream();
        feed.innerHTML = '<section><input></section>';
        await wait(350);
        const field = feed.querySelector('input');
        field.type = 'password';
        await wait(450);
        field.type = 'text';
        await wait(850);
        field.type = 'password';
        await wait(350);
        field.remove();
        await wait(850);
        scans = 0;
        const after = await stream();
        feed.innerHTML = '<section><input type="password"></section>';
        await wait(450);
        return [before, after, events.filter(k => k === 'form' || k === 'settled').join(',')];
        """
        let result: Any? = try await web.callAsyncJavaScript(body, arguments: [:], in: nil, contentWorld: Web.world)
        let values = try XCTUnwrap(result as? [Any])
        guard values.count == 3 else { return XCTFail("Unexpected scan results") }
        XCTAssertEqual(values[0] as? Int, 0)
        XCTAssertEqual(values[1] as? Int, 0)
        XCTAssertEqual(values[2] as? String, "form,settled,form")
    }
}
