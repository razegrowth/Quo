import WebKit
import XCTest
@testable import Search

@MainActor
final class PagePerformanceTests: XCTestCase {
    override class func setUp() {
        setenv("SEARCH_PROBE", "page-performance-\(getpid())", 1)
        super.setUp()
    }

    override func setUp() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
    }

    private func load(_ web: WKWebView, body: String) async throws {
        web.frame = NSRect(x: 0, y: 0, width: 1280, height: 800)
        web.loadHTMLString("<!doctype html><body>\(body)<div id=ready></div>",
                           baseURL: URL(string: "https://fixture.invalid/"))
        for _ in 0..<300 {
            if !web.isLoading,
               let ready = try? await web.evaluateJavaScript("!!document.getElementById('ready')"),
               ready as? Bool == true { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        throw NSError(domain: "PagePerformanceTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Fixture load timed out"])
    }

    func testPickerFirstUseAndPreview() async throws {
        let tab = Search.Tab()
        defer { tab.close() }
        try await load(tab.web, body: "<div id=sample>sample</div>")
        func check(_ js: String) async throws -> Bool {
            let value = try await tab.web.evaluateJavaScript(js, contentWorld: Web.world)
            return try XCTUnwrap(value as? Bool)
        }
        let idle = try await check("!window.__officeVeil")
        XCTAssertTrue(idle)
        tab.peek("#sample", keeping: "")
        let preview = try await check("!!window.__officeVeil && !!window.__officeSheets?.['office-peek']")
        XCTAssertTrue(preview)
        _ = try await check("window.originalPicker = window.__officeVeil; true")
        tab.startPicking()
        tab.stopPicking()
        let reused = try await check("window.originalPicker === window.__officeVeil")
        XCTAssertTrue(reused)
    }

    func testReplacedAgentSecret() async throws {
        let tab = Search.Tab()
        defer { tab.close() }
        try await load(tab.web, body: "<input autocomplete=cc-number value=fixtureSecret>")
        func read(_ snap: Int) async throws -> String {
            let script = PageScripts.read(key: "__test", snap: snap, most: 10, longest: 500, text: true)
            let result = try await tab.web.evaluateJavaScript(script, contentWorld: Web.world)
            return try XCTUnwrap(result as? String)
        }
        let first = try await read(1)
        XCTAssertTrue(first.contains("\"redacted\":true"))
        _ = try await tab.web.evaluateJavaScript("""
            const old = document.querySelector('input'), replacement = document.createElement('input');
            replacement.value = old.value;
            old.replaceWith(replacement);
            true
            """)
        let second = try await read(2)
        XCTAssertTrue(second.contains("\"redacted\":true"))
        XCTAssertFalse(second.contains("fixtureSecret"))
    }

    func testPasswordRevealedAfterTypeChange() async throws {
        let tab = Search.Tab()
        defer { tab.close() }
        var found = false
        tab.onSignIn = { _ in found = true }
        try await load(tab.web, body: "<style>input { display:none }</style><input type=text>")
        // Wait out the two initial scans, then change the type while still hidden.
        try await Task.sleep(nanoseconds: 2_500_000_000)
        _ = try await tab.web.evaluateJavaScript("document.querySelector('input').type = 'password'")
        try await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertFalse(found)
        _ = try await tab.web.evaluateJavaScript("document.querySelector('style').remove()")
        for _ in 0..<100 where !found { try await Task.sleep(nanoseconds: 50_000_000) }
        XCTAssertTrue(found)
    }

    // Offscreen page work only. Alternate order and discard each workload's first pair.
    func testComparePageWork() async throws {
        try XCTSkipUnless(Store.measuring, "Set SEARCH_MEASURE=1 to collect timings")
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        FrameRate.apply(to: config.preferences)
        let bare = WKWebView(frame: .zero, configuration: config)
        let tab = Search.Tab(configuration: Web.configuration(store: .nonPersistent()))
        defer { tab.close() }
        let views = [bare, tab.web]
        for web in views {
            try await load(web, body: "<main></main>")
        }
        let installed = try await tab.web.evaluateJavaScript("!!window.__officeForms", contentWorld: Web.world)
        XCTAssertEqual(installed as? Bool, true)
        let script = """
            const root = document.querySelector('main');
            root.replaceChildren();
            for (let i = 0; i < 2000; ++i) root.append(document.createElement('p'));
            await Promise.resolve();
            void root.offsetHeight;
            const start = performance.now();
            for (let i = 0; i < 1000; ++i) {
                const p = document.createElement('p');
                p.textContent = 'A line of text ' + i;
                if (kind === 'stream') root.append(p);
                else root.children[i].replaceWith(p);
                await Promise.resolve();
                if (i % 50 === 49) void root.offsetHeight;
            }
            return performance.now() - start;
            """
        for kind in ["stream", "replace"] {
            var samples = [[Double](), [Double]()]
            for round in 0...10 {
                for index in [round % 2, 1 - round % 2] {
                    let value = try await views[index].callAsyncJavaScript(script, arguments: ["kind": kind], in: nil, contentWorld: .page)
                    let ms = try XCTUnwrap(value as? Double)
                    if round > 0 { samples[index].append(ms) }
                }
            }
            for (index, name) in ["bare", "quo"].enumerated() {
                let times = samples[index].sorted()
                print("PAGE_WORK \(kind) \(name) median_ms=\((times[4] + times[5]) / 2) samples_ms=\(samples[index])")
            }
        }
    }


    // Time CPU-visible calls and queue completion separately. An offscreen
    // canvas measures transfer cost, not display cadence or game rendering.
    func testWebGLTransfer() async throws {
        try XCTSkipUnless(Store.measuring, "Set SEARCH_MEASURE=1 to collect timings")
        let tab = Search.Tab()
        defer { tab.close() }
        try await load(tab.web, body: "<canvas width=2160 height=1250></canvas>")
        let script = """
            const src = document.querySelector('canvas');
            const gl = src.getContext('webgl2', {powerPreference:'high-performance'});
            const adapter = await navigator.gpu?.requestAdapter({powerPreference:'high-performance'});
            if (!gl || !adapter) return 'Unavailable: WebGL2 or WebGPU';
            const device = await adapter.requestDevice();
            const dst = document.createElement('canvas');
            dst.width = src.width;
            dst.height = src.height;
            const ctx = dst.getContext('webgpu');
            ctx.configure({device, format:'rgba16float', colorSpace:'display-p3',
                toneMapping:{mode:'extended'}, alphaMode:'opaque',
                usage: GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_DST});
            const config = ctx.getConfiguration?.();
            if (config?.toneMapping?.mode !== 'extended' || config.colorSpace !== 'display-p3') {
                device.destroy();
                return 'Unavailable: extended Display P3';
            }
            if (gl.drawingBufferStorage && gl.getExtension('EXT_color_buffer_float'))
                gl.drawingBufferStorage(gl.RGBA16F, src.width, src.height);
            const direct = gl.getParameter(gl.RED_BITS) === 16;
            const size = [src.width, src.height];
            const packed = direct ? null : device.createTexture({size, format:'rgba8unorm',
                usage:GPUTextureUsage.RENDER_ATTACHMENT | GPUTextureUsage.COPY_DST | GPUTextureUsage.TEXTURE_BINDING});
            const call = [], complete = [];
            device.pushErrorScope('validation');
            for (let i=0; i<55; i++) {
                gl.clearColor(i / 55, .3, .4, 1);
                gl.clear(gl.COLOR_BUFFER_BIT);
                const target = packed || ctx.getCurrentTexture();
                const start = performance.now();
                device.queue.copyExternalImageToTexture({source:src}, {texture:target}, size);
                const elapsed = performance.now() - start;
                await device.queue.onSubmittedWorkDone();
                if (i >= 5) {
                    call.push(elapsed);
                    complete.push(performance.now() - start);
                }
            }
            const error = await device.popErrorScope();
            device.destroy();
            if (error) throw Error(error.message);
            if (gl.isContextLost() || gl.getError() !== gl.NO_ERROR) throw Error('WebGL failure');
            function stats(times) {
                times.sort((a,b) => a-b);
                return {median:(times[24]+times[25])/2, p95:times[47]};
            }
            return JSON.stringify({size, direct, call_ms:stats(call), through_completion_ms:stats(complete)});
            """
        let value = try await tab.web.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
        let report = try XCTUnwrap(value as? String)
        try XCTSkipIf(report.hasPrefix("Unavailable"), report)
        print("WEBGL_TRANSFER \(report)")
    }
}
