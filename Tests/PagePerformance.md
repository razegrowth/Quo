# Measuring page performance

Run from the repository root on macOS. The fixtures run offscreen in an isolated test profile. Keep the power source, machine load, OS and build configuration constant. Finish compiling both builds before timing them.

```sh
swift test -c release -Xswiftc -Osize -Xswiftc -enable-testing list
SEARCH_MEASURE=1 swift test -c release -Xswiftc -Osize -Xswiftc -enable-testing --skip-build --filter PagePerformanceTests
SEARCH_MEASURE=1 SPEED_OUT=/tmp/quo-shell.json swift test -c release -Xswiftc -Osize -Xswiftc -enable-testing --skip-build --filter 'SpeedBenchTests/test(Typing|Ranking|Arming|BackgroundTitles|Picking|DailySearch|HistoryWork|RowOrder|Finding|SpaceSwipe|BackSwipe)$'
```

Repeat with `--skip-build` for each subsequent run. Alternate the two builds at least three times. Compare medians and retain the individual samples. A debug build can reveal differences between revisions. Use release builds to estimate shipping performance.

- **PAGE_WORK** compares a bare WKWebView and a Quo tab. Each starts with 2,000 paragraphs and appends or replaces 1,000 paragraphs, allowing observers to run after each change and forcing layout every 50 changes. Ten samples follow a warmup, alternating order. Measurements include page work and immediate observers. They exclude delayed timers, browser chrome and display presentation.
- **WEBGL_TRANSFER** measures a WebGL2 canvas copy at 2.7 million pixels. The call time is included in the time through queue completion. Never add these values. When direct is false, the test measures the copy to an intermediate RGBA8 texture. It omits the subsequent HDR shader, game rendering and presentation. The queue drains after every sample, unlike a pipelined game.
- **SPEED_OUT** records browser UI work in JSON using the existing SpeedBenchTests fixtures. Keep this separate from the page timings.

The daily bookmark measurement covers 11 queries against 3,000 entries. The switcher measurement covers one repeated Control-Tab step after the first press, without waiting for a rendered frame. History ranking seeds 3,000 visits subject to the normal history cap. The history work fixture fills history to that cap. Grouped rows use the implementation each build uses to display the same 200 tabs and 10 groups.

Run `swift test --filter 'IdleEnergyTests|IdleWebAudioTests'` separately to verify idle behavior. Offscreen timings do not measure battery use or displayed frame rate.
