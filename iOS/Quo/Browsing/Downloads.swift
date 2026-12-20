import Foundation
import UIKit
import WebKit

/// What's been downloaded, kept in Documents/Downloads, which the Files app
/// shows under On My iPhone › Quo. A file a page can't show downloads on its
/// own; a PDF or anything else shown can be saved from the toolbar, and a
/// link from its long press.
@MainActor
final class Downloads: NSObject, ObservableObject, WKDownloadDelegate {
    static let shared = Downloads()

    struct Item: Identifiable, Equatable {
        var id = UUID()
        var name: String
        var file: URL?
        /// Where it came from, to try again.
        var source: URL?
        var retryable = false
        var paused = false
        var pausing = false
        var resumable = false
        var isPrivate = false
        var date = Date()
        var done = false
        var failed = false
        var received: Int64 = 0
        /// The size the server gave, or 0 when it didn't.
        var expected: Int64 = 0
        /// A clearer name from the file's own text, offered, never taken
        /// on its own (FileNames).
        var suggested: String?

        var running: Bool { !done && !failed && !paused }
        var fraction: Double? { expected > 0 ? min(1, Double(received) / Double(expected)) : nil }
    }

    @Published private(set) var items: [Item] = []

    // Keep only a weak reference to the originating browser session.
    // Closing the final private tab must end that session, even on failure.
    @MainActor final class Origin {
        weak var web: WKWebView?
        weak var store: WKWebsiteDataStore?
        let request: URLRequest?
        let isPrivate: Bool
        init(_ web: WKWebView, request: URLRequest?) {
            self.web = web
            store = web.configuration.websiteDataStore
            isPrivate = !web.configuration.websiteDataStore.isPersistent
            if let request, request.httpMethod == "GET", request.httpBody == nil, request.httpBodyStream == nil {
                self.request = request
            } else {
                self.request = nil
            }
        }

        func retryView(in tabs: [Tab], hiding: Bool) -> WKWebView? {
            guard request != nil, let store, store.isPersistent || !hiding else { return nil }
            let candidates = tabs.compactMap(\.web).filter { $0.configuration.websiteDataStore === store }
            if let web, candidates.contains(where: { $0 === web }) { return web }
            return candidates.first
        }
    }
    private var origins: [UUID: Origin] = [:]
    private var resumeBytes: [UUID: Data] = [:]
    private var recoveryWeb: WKWebView?
    private var retrying: Set<UUID> = []

    private struct Running {
        let origin: Origin
        let replacing: UUID?
        let item: UUID
        let download: WKDownload
        var watch: NSKeyValueObservation?
    }
    private var running: [ObjectIdentifier: Running] = [:]
    /// Cancelled here, so their failure isn't one to report.
    private var cancelling: Set<ObjectIdentifier> = []

    static let folder: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = docs.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    // WebKit writes only to staging. Files sees a document only after
    // downloadDidFinish moves it into place on the same volume.
    static let staging: URL = {
        var url = Store.folder.appendingPathComponent("Transfers", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try? url.setResourceValues(flags)
        return url
    }()

    struct Transfer: Codable {
        let id: UUID
        let name: String
        let date: Date
        let expected: Int64
        let received: Int64
        let restart: URL?
        let resume: Data?
        let paused: Bool

        @MainActor var partial: URL { Downloads.staging.appendingPathComponent(id.uuidString) }
    }

    private static var ledger: URL { staging.appendingPathComponent("pending.json") }

    private func checkpoint() {
        let pending = items.filter { !$0.done && !$0.isPrivate }.map { item in
            Transfer(id: item.id, name: item.name, date: item.date, expected: item.expected,
                     received: item.received, restart: item.retryable ? item.source : nil,
                     resume: resumeBytes[item.id], paused: item.paused)
        }
        do {
            try JSONEncoder().encode(pending).write(to: Self.ledger, options: [.atomic, .completeFileProtection])
        } catch {
            Browser.shared.say("Couldn’t save download progress")
        }
    }

    override init() {
        super.init()
        let keys: [URLResourceKey] = [.creationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: Downloads.folder, includingPropertiesForKeys: keys,
                                                                  options: [.skipsHiddenFiles])) ?? []
        items = files.map { file in
            let values = try? file.resourceValues(forKeys: Set(keys))
            let size = Int64(values?.fileSize ?? 0)
            return Item(name: file.lastPathComponent, file: file, date: values?.creationDate ?? .distantPast,
                        done: true, received: size, expected: size)
        }
        .sorted { $0.date > $1.date }
        let records = (try? JSONDecoder().decode([Transfer].self, from: Data(contentsOf: Self.ledger))) ?? []
        for transfer in records {
            resumeBytes[transfer.id] = transfer.resume
            let partial = transfer.partial
            let size = (try? partial.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            let item = Item(id: transfer.id, name: transfer.name, file: partial, source: transfer.restart,
                            retryable: transfer.restart != nil, paused: transfer.paused,
                            resumable: transfer.resume != nil, date: transfer.date, failed: !transfer.paused,
                            received: max(transfer.received, Int64(size)), expected: transfer.expected)
            items.append(item)
        }
        items.sort { $0.date > $1.date }
        // An interrupted private transfer has no recovery entry.
        for name in (try? FileManager.default.contentsOfDirectory(atPath: Self.staging.path)) ?? []
        where name.hasPrefix("private-") && UUID(uuidString: String(name.dropFirst(8))) != nil {
            try? FileManager.default.removeItem(at: Self.staging.appendingPathComponent(name))
        }
    }

    func isDownloading(in web: WKWebView) -> Bool {
        running.values.contains { $0.origin.web === web }
    }

    var active: [Item] { items.filter(\.running) }

    // MARK: - starting

    /// A download WebKit started from a page.
    func take(_ download: WKDownload, from web: WKWebView) {
        register(download, origin: Origin(web, request: download.originalRequest))
    }

    private func register(_ download: WKDownload, origin: Origin, replacing: UUID? = nil) {
        Trace.mark("download take \(download.originalRequest?.url?.absoluteString ?? "")")
        download.delegate = self
        running[ObjectIdentifier(download)] = Running(origin: origin, replacing: replacing, item: UUID(), download: download)
    }

    /// The page in front, or a link on it, downloaded with the tab's own
    /// sign-ins.
    func start(_ url: URL, in tab: Tab) { start(URLRequest(url: url), in: tab) }

    func start(_ request: URLRequest, in tab: Tab) {
        guard let web = tab.webViewIfBuilt else { return }
        Haptics.tap()
        let origin = Origin(web, request: request)
        web.startDownload(using: request) { [weak self] download in
            MainActor.assumeIsolated { self?.register(download, origin: origin) }
        }
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        Trace.mark("download destination \(suggestedFilename)")
        let key = ObjectIdentifier(download)
        guard let job = running[key] else { return nil }
        if let item = items.first(where: { $0.id == job.item }) {
            return item.file
        }
        if let old = job.replacing {
            retrying.remove(old)
            guard items.contains(where: { $0.id == old }) else {
                running[key] = nil
                return nil
            }
            if let previous = items.first(where: { $0.id == old })?.file { try? FileManager.default.removeItem(at: previous) }
            resumeBytes[old] = nil
            items.removeAll { $0.id == old }
            origins[old] = nil
        }
        let url = freeName(suggestedFilename.isEmpty ? "Download" : suggestedFilename)
        var item = Item(name: url.lastPathComponent, file: url,
                        source: download.originalRequest?.url ?? response.url)
        item.isPrivate = job.origin.isPrivate
        item.file = Self.staging.appendingPathComponent((item.isPrivate ? "private-" : "") + item.id.uuidString)
        item.retryable = job.origin.request != nil
        item.expected = max(0, response.expectedContentLength)
        items.insert(item, at: 0)
        origins[item.id] = job.origin
        running[key] = Running(origin: job.origin, replacing: nil, item: item.id, download: download, watch: watch(download))
        Browser.shared.say("Downloading \(item.name)") { Browser.shared.showDownloads() }
        checkpoint()
        return item.file
    }

    /// A name not taken in the folder, nor by one still coming in.
    private func freeName(_ suggestion: String, excluding: UUID? = nil) -> URL {
        let last = (suggestion as NSString).lastPathComponent
        let suggested = last.isEmpty || last.hasPrefix(".") || last == "/" ? "Download" : last
        let base = (suggested as NSString).deletingPathExtension, ext = (suggested as NSString).pathExtension
        let taken = Set(items.filter { $0.id != excluding }.map(\.name))
        var name = suggested, n = 2
        while taken.contains(name) || FileManager.default.fileExists(atPath: Downloads.folder.appendingPathComponent(name).path) {
            name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            n += 1
        }
        return Downloads.folder.appendingPathComponent(name)
    }

    private func watch(_ download: WKDownload) -> NSKeyValueObservation {
        download.progress.observe(\.completedUnitCount) { [weak self] progress, _ in
            let received = progress.completedUnitCount, total = progress.totalUnitCount
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.moved(download, received: received, total: total) }
            }
        }
    }

    /// Bytes in, shown in steps of a percent, not every packet.
    private func moved(_ download: WKDownload, received: Int64, total: Int64) {
        update(download) { item in
            if total > 0 { item.expected = total }
            let step = max(item.expected / 100, 64 * 1024)
            if received - item.received >= step || received == item.expected { item.received = received }
        }
    }

    // MARK: - ending

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard let id = running[key]?.item, let item = items.first(where: { $0.id == id }),
              let partial = item.file else { running[key] = nil; return }
        let destination = freeName(item.name, excluding: id)
        do {
            try FileManager.default.moveItem(at: partial, to: destination)
        } catch {
            self.download(download, didFailWithError: error, resumeData: nil)
            return
        }
        resumeBytes[id] = nil
        update(download) { item in
            item.file = destination
            item.name = destination.lastPathComponent
            item.done = true
            if let file = item.file, let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                item.received = Int64(size); item.expected = Int64(size)
            }
        }
        if let id = running[key]?.item, let item = items.first(where: { $0.id == id }), let file = item.file {
            origins[id] = nil
            Haptics.done()
            Browser.shared.say("Downloaded \(item.name)") { Browser.shared.preview(file) }
            offerName(for: id, file: file)
        }
        running[key] = nil
        checkpoint()
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        Trace.mark("download failed \(error)")
        let key = ObjectIdentifier(download)
        guard !cancelling.contains(key) else { return }
        defer { running[key] = nil; checkpoint() }
        if let old = running[key]?.replacing {
            retrying.remove(old)
            Browser.shared.say("Download could not restart")
            return
        }
        update(download) { item in
            item.failed = true
            item.resumable = resumeData != nil
        }
        if let id = running[key]?.item, let item = items.first(where: { $0.id == id }) {
            resumeBytes[id] = resumeData
            if resumeData == nil, let file = item.file { try? FileManager.default.removeItem(at: file) }
            let message = "\(item.name) didn\u{2019}t download"
            if item.retryable || item.resumable {
                Browser.shared.say(message, actionTitle: item.resumable ? "Resume" : "Retry") { [weak self] in self?.retry(item) }
            } else {
                Browser.shared.say(message)
            }
        }
    }

    private func update(_ download: WKDownload, _ change: (inout Item) -> Void) {
        guard let id = running[ObjectIdentifier(download)]?.item, let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    private func download(for item: Item) -> WKDownload? {
        running.values.first { $0.item == item.id }?.download
    }

    // MARK: - from the list

    func pause(_ item: Item) {
        guard let download = download(for: item), let index = items.firstIndex(where: { $0.id == item.id }),
              !items[index].pausing, items[index].retryable else { return }
        items[index].pausing = true
        let key = ObjectIdentifier(download)
        cancelling.insert(key)
        download.cancel { [weak self] data in
            guard let self else { return }
            cancelling.remove(key)
            guard running.removeValue(forKey: key) != nil,
                  let index = items.firstIndex(where: { $0.id == item.id }) else { return }
            resumeBytes[item.id] = data
            items[index].resumable = data != nil
            items[index].pausing = false
            items[index].paused = true
            checkpoint()
            Haptics.pick()
        }
    }

    func retry(_ item: Item) {
        guard !retrying.contains(item.id), items.contains(where: { $0.id == item.id && ($0.failed || $0.paused) }) else { return }
        let web: WKWebView
        if let original = origins[item.id]?.retryView(in: Tabs.shared.all, hiding: IncognitoLock.shared.hiding) {
            web = original
        } else if !item.isPrivate {
            if recoveryWeb == nil { recoveryWeb = WKWebView() }
            guard let fallback = recoveryWeb else { return }
            web = fallback
        } else {
            Browser.shared.say("Open the original private session to continue")
            return
        }
        let request = origins[item.id]?.request ?? item.source.map { URLRequest(url: $0) }
        let origin = Origin(web, request: request)
        retrying.insert(item.id)
        if let data = resumeBytes[item.id] {
            web.resumeDownload(fromResumeData: data) { [weak self] download in
                guard let self else { return }
                retrying.remove(item.id)
                guard let index = items.firstIndex(where: { $0.id == item.id }) else { download.cancel(); return }
                resumeBytes[item.id] = nil
                items[index].paused = false
                items[index].failed = false
                items[index].resumable = false
                origins[item.id] = origin
                running[ObjectIdentifier(download)] = Running(origin: origin, replacing: nil, item: item.id,
                                                              download: download, watch: watch(download))
                download.delegate = self
                checkpoint()
            }
        } else if item.retryable, let request {
            web.startDownload(using: request) { [weak self] download in
                self?.register(download, origin: origin, replacing: item.id)
            }
        } else {
            retrying.remove(item.id)
            Browser.shared.say("Open the original page to download again")
        }
    }

    func remove(_ item: Item) {
        origins[item.id] = nil
        resumeBytes[item.id] = nil
        retrying.remove(item.id)
        if item.running, let download = download(for: item) {
            running[ObjectIdentifier(download)] = nil
            download.delegate = nil
            download.cancel()
        }
        if let file = item.file { try? FileManager.default.removeItem(at: file) }
        items.removeAll { $0.id == item.id }
        checkpoint()
    }

    /// The finished and failed ones; what's still coming in carries on.
    func clear() {
        for item in items where item.done || item.failed { remove(item) }
    }

    var finishedFiles: [URL] { items.filter(\.done).compactMap(\.file) }

    // MARK: - clearer names

    /// A messy name's suggestion, worked out in the background.
    func offerName(for id: UUID, file: URL) {
        Task {
            guard let name = await FileNames.suggest(for: file), name != file.lastPathComponent,
                  let index = items.firstIndex(where: { $0.id == id }) else { return }
            Trace.mark("download name suggested \(name) for \(file.lastPathComponent)")
            items[index].suggested = name
        }
    }

    /// The suggestion taken: the file renamed on disk (another number on
    /// the end if the name's taken), as Files will show it.
    func takeName(_ item: Item) {
        guard let file = item.file, let name = item.suggested,
              let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        let target = freeName(name)
        do {
            try FileManager.default.moveItem(at: file, to: target)
            items[index].file = target
            items[index].name = target.lastPathComponent
            items[index].suggested = nil
            Haptics.tap()
        } catch {
            items[index].suggested = nil
        }
    }

    func ignoreName(_ item: Item) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].suggested = nil
    }
}

extension Downloads.Item {
    /// "2.4 MB of 10 MB", "4.1 MB", or "Didn't finish".
    var detail: String {
        let style = ByteCountFormatStyle(style: .file)
        if pausing { return "Pausing…" }
        if paused || (failed && resumable) {
            return resumable ? "Paused · " + received.formatted(style) : "Paused · Restart from beginning"
        }
        if failed { return "Didn\u{2019}t finish" }
        if done {
            let size = received.formatted(style)
            return "\(size) \u{00B7} \(date.formatted(.relative(presentation: .named)))"
        }
        if expected > 0 { return "\(received.formatted(style)) of \(expected.formatted(style))" }
        return received > 0 ? received.formatted(style) : "Starting\u{2026}"
    }
}
