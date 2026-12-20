import AVFoundation
import Speech
import SwiftUI

/// A new search: the field over the keyboard, what matches under it.
struct SearchPanel: View {
    @ObservedObject var browser: Browser
    let prefill: String?
    private var incognito: Bool {
        get { browser.searchIncognito }
        nonmutating set { browser.searchIncognito = newValue }
    }
    @State private var text = ""
    /// What you typed yourself, without the site filled in after it.
    @State private var typedText = ""
    /// The rest of a site's name after what you typed, shown selected in
    /// the field: typing on replaces it, Backspace puts it away (and nothing
    /// you typed), Go or a tap on it takes it.
    @State private var ghost: String?
    /// Set while the field is given back the letter a Backspace took when
    /// it was only meant to put the faint part away.
    @State private var restoring = false
    private var completed: String? { ghost.map { typedText + $0 } }
    @State private var engineWords: [String] = []
    @State private var asking: Task<Void, Never>?
    @FocusState private var focused: Bool
    @StateObject private var dictation = Dictation()
    @ObservedObject private var tabs = Tabs.shared
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var lock = IncognitoLock.shared

    let morph: Namespace.ID
    /// While the bar is being drawn up into this, its own row stands where
    /// the field will be, its + in place; let go, the + becomes the field.
    let drawnRow: AnyView?

    init(browser: Browser, prefill: String?, morph: Namespace.ID, drawnRow: AnyView? = nil) {
        self.browser = browser
        self.prefill = prefill
        self.morph = morph
        self.drawnRow = drawnRow
    }

    var body: some View {
        // The sheet behind this is the bottom bar's own, grown (Chrome).
        VStack(spacing: 0) {
            if let drawnRow {
                drawnRow
            } else {
                field
                    .padding(.horizontal, 14)
                    // As much room above the field as beside it.
                    .padding(.top, 14)
                    .padding(.bottom, 6)
            }
            content
                .frame(maxWidth: .infinity)
        }
        .environment(\.colorScheme, incognito ? .dark : colorScheme)
        .onAppear {
            typedText = prefill ?? ""
            text = prefill ?? ""
            if drawnRow == nil { focusSoon() }
        }
        // Drawn up and let go: now the keyboard.
        .onChange(of: drawnRow == nil) { _, settled in if settled { focusSoon() } }
        .onDisappear { asking?.cancel(); dictation.stop() }
        .onChange(of: incognito) { _, _ in
            asking?.cancel()
            engineWords = []
            ghost = nil
        }
        .onChange(of: text) { _, new in textChanged(new) }
        .onChange(of: dictation.words) { _, words in if !words.isEmpty { text = words } }
    }

    @Environment(\.colorScheme) private var colorScheme

    /// Four suggestions' room, always.
    static let listHeight: CGFloat = 4 * 52 + 8

    /// The keyboard comes up in the same moment the sheet starts to move,
    /// so the two travel together; a moment later, the keyboard starts
    /// mid-spring and drags the sheet along on a curve of its own.
    private func focusSoon() {
        // The keyboard is already on its way (the stand-in field took it on
        // the tap); the next turn, the field is in the window to take it over.
        guard settings.autoKeyboard || prefill != nil else { return }
        DispatchQueue.main.async { focused = true }
        // Once, a little later, if the field didn't take it: the keyboard
        // asked for again rather than typing into nothing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            guard case .search = browser.panel, drawnRow == nil,
                  !Keyboard.shared.up || Keyboard.shared.proxyHolds else { return }
            focused = false
            DispatchQueue.main.async { focused = true }
        }
    }

    // MARK: - the field

    private var field: some View {
        HStack(spacing: 10) {
            TextField(incognito ? "Search privately" : "Search or type an address", text: $text)
                .font(.system(size: 19))
                .foregroundStyle(Q.ink)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.webSearch)
                .submitLabel(.go)
                // The field hands over its last keystroke a moment after
                // Return when typed quickly: the words are read a turn later.
                .onSubmit { DispatchQueue.main.async { submit(completed ?? text) } }
                // No caret blinking in front of the selected part, as in Safari.
                .tint(ghost == nil ? Q.ink : .clear)
                .accessibilityIdentifier("search.field")
                .overlay(alignment: .leading) { ghostText }

            if !text.isEmpty {
                Button { typedText = ""; ghost = nil; text = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Q.faint)
                }
                .accessibilityLabel("Clear")
            } else {
                Button { dictation.toggle() } label: {
                    Image(systemName: dictation.listening ? "waveform" : "mic")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(dictation.listening ? Q.ink : Q.muted)
                        .symbolEffect(.variableColor.iterative, isActive: dictation.listening)
                        .frame(width: 32, height: 32)
                }
                .accessibilityLabel(dictation.listening ? "Stop listening" : "Search by voice")
                .accessibilityIdentifier("search.mic")
            }

            Button { withAnimation(Q.settle) { incognito.toggle() } } label: {
                HStack(spacing: 6) {
                    if incognito { Text("Incognito").font(Q.footnote.weight(.medium)) }
                    Image(systemName: incognito ? "eyeglasses" : "eyeglasses")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(6)
                        .background(incognito ? Q.ink : Color.clear, in: Circle())
                        .foregroundStyle(incognito ? Q.ground : Q.muted)
                }
                .foregroundStyle(Q.ink)
            }
            .accessibilityLabel(incognito ? "Leave incognito" : "Incognito")
            .accessibilityIdentifier("search.incognito")
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 54)
        .background {
            // The bar's + capsule, stretched into the field.
            Capsule().fill(Q.glass)
                .overlay(Capsule().strokeBorder(Q.glassEdge))
                .matchedGeometryEffect(id: "plus", in: morph)
        }
    }

    // MARK: - under it

    @ViewBuilder private var content: some View {
        if let problem = dictation.problem {
            quiet(problem)
                .frame(height: SearchPanel.listHeight)
        } else if incognito && text.isEmpty {
            quiet("You\u{2019}re browsing Incognito")
                .frame(height: SearchPanel.listHeight)
        } else {
            // One height whatever is in it: suggestions coming and going as
            // you type fill the same room, top first, and never resize the
            // sheet under your thumb.
            // Five at most, and no scrolling, as in Arc Search: a finger on
            // the list moves the sheet, never a list inside it.
            let rows = Array(suggestions.prefix(4))
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    Button { choose(row) } label: { SuggestionRow(row: row, incognito: incognito) }
                        .buttonStyle(RowStyle())
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .frame(height: SearchPanel.listHeight, alignment: .top)
        }
    }

    private func quiet(_ words: String) -> some View {
        Text(words)
            .font(Q.callout.weight(.medium))
            .foregroundStyle(Q.muted)
            .frame(maxWidth: .infinity, minHeight: 120)
    }

    struct Suggestion: Identifiable {
        enum Kind { case tab(Tab), page(URL), search(String) }
        let id: String
        let kind: Kind
        let title: String
        let note: String?
        let host: String?
    }

    private var suggestions: [Suggestion] {
        let typed = typedText.trimmingCharacters(in: .whitespaces)
        var rows: [Suggestion] = []
        var seen = Set<String>()
        func add(_ row: Suggestion, key: String) {
            guard !seen.contains(key) else { return }
            seen.insert(key)
            rows.append(row)
        }
        if typed.isEmpty {
            for tab in tabs.regular.sorted(by: { $0.lastActive > $1.lastActive }).prefix(4) {
                add(Suggestion(id: "tab" + tab.id.uuidString, kind: .tab(tab), title: tab.shownTitle, note: nil, host: tab.host),
                    key: tab.url?.absoluteString ?? tab.id.uuidString)
            }
            return rows
        }
        let lower = typed.lowercased()
        // Open tabs first, as ⌘T has them on the Mac. Incognito ones only
        // while they're unlocked: locked, their titles stay behind Face ID
        // here too, not only on the page (IncognitoLock).
        for tab in tabs.all where tab.incognito == incognito && !(tab.incognito && lock.hiding) {
            let hay = (tab.title + " " + (tab.url?.absoluteString ?? "")).lowercased()
            guard hay.contains(lower) else { continue }
            add(Suggestion(id: "tab" + tab.id.uuidString, kind: .tab(tab), title: tab.shownTitle, note: "Switch to tab", host: tab.host),
                key: tab.url?.absoluteString ?? tab.id.uuidString)
            if rows.count >= 2 { break }
        }
        // The space's pins and the bookmarks.
        let sync = MacSync.shared
        let marks = sync.pins(in: sync.currentSpaceID).map { ($0.name ?? $0.title, $0.home) } + Self.flatten(sync.bookmarks)
        for (title, home) in marks where (title + " " + home).lowercased().contains(lower) {
            guard let url = URL(string: home) else { continue }
            add(Suggestion(id: "mark" + home, kind: .page(url), title: title, note: Address.shown(url), host: url.host()), key: home)
            if rows.count >= 4 { break }
        }
        if !incognito {
            for visit in History.shared.matchesWithMeaning(typed, limit: 4) {
                guard let url = URL(string: visit.url) else { continue }
                add(Suggestion(id: "visit" + visit.url, kind: .page(url), title: visit.title.isEmpty ? Address.shown(url) : visit.title,
                               note: Address.shown(url), host: url.host()), key: visit.url)
                if rows.count >= 6 { break }
            }
        }
        if let full = completed, let url = Address.url(full) {
            // The site filled in, first: what Go opens.
            rows.insert(Suggestion(id: "go", kind: .page(url), title: Address.shown(url), note: "Open", host: url.host()), at: 0)
        } else if let url = Address.url(typed) {
            rows.insert(Suggestion(id: "go", kind: .page(url), title: typed, note: "Open", host: url.host()), at: 0)
        } else if let site = Routing.site(for: typed, incognito: incognito) {
            // A site's name: the site, first (Routing).
            rows.insert(Suggestion(id: "site", kind: .page(site), title: Address.shown(site), note: "Go to site", host: site.host()), at: 0)
        } else if Routing.isQuestion(typed) {
            // A question: the answer engine first, chosen or offered.
            let engine = Routing.answerEngine ?? Routing.offered
            if let url = Routing.url(engine, asking: typed) {
                rows.insert(Suggestion(id: "ask", kind: .page(url), title: typed, note: "Ask \(engine.title)",
                                       host: url.host()), at: 0)
            }
        }
        // The engine's own results, whatever a site or question would do.
        if let results = settings.searchURL(typed), settings.engine != Routing.answerEngine || !Routing.isQuestion(typed) {
            rows.append(Suggestion(id: "search", kind: .page(results), title: typed,
                                   note: "Search \(settings.engine.name(custom: settings.customTemplate))", host: nil))
        }
        for words in engineWords.prefix(incognito ? 0 : 5) where words.lowercased() != lower {
            rows.append(Suggestion(id: "s" + words, kind: .search(words), title: words, note: nil, host: nil))
        }
        return rows
    }

    static func flatten(_ marks: [Bookmark]) -> [(String, String)] {
        marks.flatMap { mark -> [(String, String)] in
            if let url = mark.url { return [(mark.title, url)] }
            return flatten(mark.children ?? [])
        }
    }

    // MARK: - filling in a site

    /// The rest of the site's name, just after the typed letters, as if selected.
    @ViewBuilder private var ghostText: some View {
        if let ghost, typedText.count < 40 {
            HStack(spacing: 0) {
                Text(typedText).hidden()
                // Drawn as Safari and Arc show a filled-in address: the
                // rest of it selected, in the field's own ink on the blue of
                // a selection.
                Text(ghost)
                    .foregroundStyle(Q.ink)
                    .background(Color(uiColor: .systemBlue).opacity(0.3))
                    .onTapGesture { take() }
            }
            .font(.system(size: 19))
            .lineLimit(1)
            .fixedSize()
            .accessibilityHidden(true)
        }
    }

    /// The faint part taken: it's in the field as typed.
    private func take() {
        guard let full = completed else { return }
        ghost = nil
        restoring = true
        typedText = full
        text = full
    }

    /// The field changed. Typing on to the end shows the rest of the site
    /// you most likely mean, as if selected; a Backspace while it shows puts it away
    /// and gives the letter back; anything else leaves what you typed alone.
    private func textChanged(_ new: String) {
        if restoring {
            restoring = false
            typedText = new
            return
        }
        let old = typedText
        if ghost != nil, new.count == old.count - 1, old.hasPrefix(new) {
            ghost = nil
            restoring = true
            text = old
            return
        }
        typedText = new
        let onwards = new.count > old.count && new.lowercased().hasPrefix(old.lowercased())
        if onwards, let site = Self.site(completing: new, incognito: incognito) {
            ghost = String(site.dropFirst(new.count))
        } else {
            ghost = nil
        }
        askEngine(new)
    }

    /// The site whose name starts with what's typed, the one you go to
    /// most: from your history (visits counted per site), your pins and
    /// bookmarks, and your open tabs. Only while it looks like the start of
    /// a site's name: no spaces, no path yet.
    static func site(completing typed: String, incognito: Bool) -> String? {
        let lower = typed.lowercased()
        guard !lower.isEmpty, !lower.contains(" "), !lower.contains("/"), !lower.contains(":") else { return nil }
        let www = lower.hasPrefix("www.")
        var weight: [String: Double] = [:]
        func add(_ url: URL?, _ amount: Double) {
            guard var host = url?.host()?.lowercased(), !host.isEmpty else { return }
            if host.hasPrefix("www.") { host.removeFirst(4) }
            weight[host, default: 0] += amount
        }
        if !incognito {
            for visit in History.shared.visits { add(URL(string: visit.url), Double(visit.count)) }
        }
        let sync = MacSync.shared
        for pin in sync.pins(in: sync.currentSpaceID) { add(URL(string: pin.home), 20) }
        for (_, home) in flatten(sync.bookmarks) { add(URL(string: home), 5) }
        if !incognito {
            for tab in Tabs.shared.regular { add(tab.url, 3) }
        }
        let best = weight
            .compactMap { host, w -> (String, Double)? in
                let name = www ? "www." + host : host
                return name.hasPrefix(lower) && name.count > lower.count ? (name, w) : nil
            }
            // The most visited; on a tie, the shorter name.
            .max { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.count > $1.0.count }
        return best?.0
    }

    // MARK: - choosing

    private func choose(_ row: Suggestion) {
        switch row.kind {
        case .tab(let tab):
            tabs.select(tab)
            browser.panel = .none
        case .page(let url): browser.go(url, incognito: incognito, newTab: true)
        case .search(let words): submit(words)
        }
    }

    private func submit(_ typed: String) {
        guard !typed.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        dictation.stop()
        browser.go(typed, incognito: incognito, newTab: true)
    }

    private func close() {
        dictation.stop()
        browser.closeSearch()
    }

    /// The engine's own suggestions, after a short pause in typing.
    private func askEngine(_ typed: String) {
        asking?.cancel()
        let words = typed.trimmingCharacters(in: .whitespaces)
        guard settings.engineSuggests, !incognito, !words.isEmpty, words.count <= 80, Address.url(words) == nil,
              let template = EngineWords.endpoint(settings.engine),
              let encoded = words.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: template.replacingOccurrences(of: "%s", with: encoded)) else {
            engineWords = []
            return
        }
        asking = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, !incognito else { return }
            let found = await EngineWords.fetch(url)
            guard !Task.isCancelled, !incognito else { return }
            engineWords = found
        }
    }
}

private struct SuggestionRow: View {
    let row: SearchPanel.Suggestion
    let incognito: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if case .search = row.kind {
                    Image(systemName: "magnifyingglass").font(.system(size: 18, weight: .medium)).foregroundStyle(Q.ink)
                        .frame(width: 24, height: 24)
                } else {
                    SiteMark(host: incognito ? nil : row.host, size: 24)
                }
            }
            Text(row.title)
                .font(Q.row)
                .foregroundStyle(Q.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let note = row.note {
                Text(note)
                    .font(Q.footnote)
                    .foregroundStyle(Q.muted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .contentShape(Rectangle())
    }
}

struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Q.wash : Color.clear, in: RoundedRectangle(cornerRadius: Q.radiusMD, style: .continuous))
            .animation(Q.quick, value: configuration.isPressed)
    }
}

/// Search engines' suggestions: where each answers, as the Mac asks them
/// (EngineSuggest.swift), OpenSearch's ["words", ["…", …]].
enum EngineWords {
    static func endpoint(_ engine: Engine) -> String? {
        switch engine {
        case .google: return "https://suggestqueries.google.com/complete/search?client=firefox&q=%s"
        case .duckduckgo: return "https://duckduckgo.com/ac/?q=%s&type=list"
        case .bing: return "https://www.bing.com/osjson.aspx?query=%s"
        case .ecosia: return "https://ac.ecosia.org/autocomplete?q=%s&type=list"
        case .startpage: return "https://www.startpage.com/osuggestions?q=%s"
        case .kagi: return "https://kagi.com/api/autosuggest?q=%s"
        case .brave: return "https://search.brave.com/api/suggest?q=%s"
        case .qwant: return "https://api.qwant.com/api/suggest/?q=%s&client=opensearch"
        // Neither has suggestions for anyone to ask; the words aren't sent
        // to another engine instead.
        case .perplexity, .chatgpt, .custom: return nil
        }
    }

    static func fetch(_ url: URL) async -> [String] {
        var request = URLRequest(url: url, timeoutInterval: 0.8)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let json = try? JSONSerialization.jsonObject(with: data) as? [Any], json.count >= 2,
              let words = json[1] as? [String] else { return [] }
        return words
    }
}

/// Searching by voice: what's said becomes the field's words.
@MainActor
final class Dictation: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var words = ""
    @Published private(set) var problem: String?
    /// Made when the mic is first tapped: an audio engine is slow to set
    /// up, and making one each time the search opened cost a frame.
    private lazy var engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?

    func toggle() { listening ? stop() : start() }

    func start() {
        problem = nil
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard status == .authorized else {
                        self.problem = "Allow speech recognition in Settings to search by voice"
                        return
                    }
                    self.begin()
                }
            }
        }
    }

    private func begin() {
        guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
            problem = "Voice isn\u{2019}t available right now"
            return
        }
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            problem = "The microphone isn\u{2019}t available"
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else {
            problem = "The microphone isn\u{2019}t available"
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        engine.prepare()
        do { try engine.start() } catch {
            problem = "The microphone isn\u{2019}t available"
            return
        }
        listening = true
        task = recognizer.recognitionTask(with: request) { result, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let result { self.words = result.bestTranscription.formattedString }
                    if error != nil || result?.isFinal == true { self.stop() }
                }
            }
        }
    }

    func stop() {
        guard listening else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Whether the keyboard is on screen (the screen keeps this from the
/// system's notices), and a way to bring it up before the field is there.
@MainActor
final class Keyboard {
    static let shared = Keyboard()
    var up = false
    private var proxy: UITextField?

    /// The keyboard up this very moment, before the search field is even
    /// on screen: a field of the same kind out of sight takes it first, and
    /// the search field takes it over when it comes, the keyboard staying.
    func raise() {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .flatMap(\.windows).first(where: \.isKeyWindow) else { return }
        if proxy == nil {
            let field = UITextField(frame: CGRect(x: -1000, y: -1000, width: 10, height: 10))
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.spellCheckingType = .no
            field.keyboardType = .webSearch
            field.returnKeyType = .go
            proxy = field
        }
        guard let proxy else { return }
        if proxy.window !== window { window.addSubview(proxy) }
        proxy.becomeFirstResponder()
    }

    /// Whether the stand-in still has the keyboard (the search field never took it).
    var proxyHolds: Bool { proxy?.isFirstResponder ?? false }
}
