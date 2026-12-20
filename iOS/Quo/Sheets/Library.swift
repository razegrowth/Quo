import SwiftUI
import WebKit

struct LibraryRow: View {
    let title: String
    let address: String
    var date: Date?

    var body: some View {
        let url = URL(string: address)
        HStack(spacing: 12) {
            SiteMark(host: url?.host(), size: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.isEmpty ? Address.shown(url) : title)
                    .font(Q.bodyEmphasis).foregroundStyle(Q.ink).lineLimit(1)
                Text(Address.shown(url)).font(Q.footnote).foregroundStyle(Q.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let date {
                Text(date, style: .time).font(Q.footnote).monospacedDigit().foregroundStyle(Q.muted)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct HistoryLibrary: View {
    @ObservedObject private var history = History.shared
    @ObservedObject private var sync = MacSync.shared
    @State private var query = ""
    @State private var clearing = false

    var body: some View {
        let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
        let visits = history.visits.filter { visit in
            terms.allSatisfy { (visit.title + " " + visit.url).localizedStandardContains($0) }
        }.sorted { $0.last > $1.last }
        let days = Dictionary(grouping: visits) { Calendar.current.startOfDay(for: $0.last) }
        List {
            if !visits.isEmpty && sync.available && sync.on && sync.syncsHistory {
                Label("Deletions also sync to your Mac.", systemImage: "icloud")
                    .font(Q.footnote).foregroundStyle(Q.muted).listRowBackground(Color.clear)
            }
            ForEach(days.keys.sorted(by: >), id: \.self) { date in
                Section {
                    ForEach(days[date] ?? []) { visit in
                        HistoryRow(visit: visit)
                    }
                } header: {
                    Text(Calendar.current.isDateInToday(date) ? "Today" :
                         Calendar.current.isDateInYesterday(date) ? "Yesterday" :
                         date.formatted(.dateTime.weekday(.wide).month(.wide).day().year()))
                        .textCase(nil).font(Q.bodyEmphasis)
                }
            }
        }
        .overlay {
            if visits.isEmpty {
                if query.isEmpty { ContentUnavailableView("No history yet", systemImage: "clock") }
                else { ContentUnavailableView.search(text: query) }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search history")
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Q.ink)
        .toolbar {
            Button("Clear") { clearing = true }.disabled(history.visits.isEmpty)
        }
        .confirmationDialog("Clear browsing history?", isPresented: $clearing, titleVisibility: .visible) {
            ForEach(Cleaner.Span.allCases) { span in
                Button(span.button, role: .destructive) {
                    history.clear(since: span.since())
                    Haptics.done()
                }
            }
        } message: {
            Text("Your tabs and website data will stay. History deletions are shared when history sync is on.")
        }
    }
}

private struct HistoryRow: View {
    let visit: History.Visit

    var body: some View {
        Button {
            if let url = URL(string: visit.url) { Browser.shared.go(url) }
        } label: {
            LibraryRow(title: visit.title, address: visit.url, date: visit.last)
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { History.shared.remove(visit) }
        }
        .contextMenu {
            if let url = URL(string: visit.url) {
                Button("Open in Incognito", systemImage: "eyeglasses") { Browser.shared.go(url, incognito: true) }
                Button("Copy address", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
                ShareLink(item: url)
            }
            Button("Delete", systemImage: "trash", role: .destructive) { History.shared.remove(visit) }
        }
    }
}

struct WebsiteDataView: View {
    var host: String?
    var store: WKWebsiteDataStore = .default()
    @State private var records: [WKWebsiteDataRecord] = []
    @State private var query = ""
    @State private var pending: WKWebsiteDataRecord?
    @State private var busy = true

    static func matches(_ domain: String, host: String) -> Bool {
        let name = domain.lowercased()
        return host.lowercased() == name || host.lowercased().hasSuffix("." + name)
    }

    static func clear(_ record: WKWebsiteDataRecord, in store: WKWebsiteDataStore) async {
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: [record])
        if store.isPersistent {
            for cookie in HTTPCookieStorage.shared.cookies ?? [] {
                let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if Self.matches(record.displayName, host: domain) {
                    HTTPCookieStorage.shared.deleteCookie(cookie)
                }
            }
        }
    }

    private func refresh() async {
        let all = await store.dataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes())
        records = all.filter { record in
            guard let host else { return true }
            return Self.matches(record.displayName, host: host)
        }.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        busy = false
    }

    var body: some View {
        let shown = records.filter { query.isEmpty || $0.displayName.localizedStandardContains(query) }
        List {
            ForEach(shown, id: \.displayName) { record in
                Button { pending = record } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "globe").foregroundStyle(Q.muted)
                        Text(record.displayName).font(Q.bodyEmphasis).foregroundStyle(Q.ink)
                        Spacer()
                        Image(systemName: "trash").font(Q.body).foregroundStyle(Q.muted)
                    }.padding(.vertical, 5).contentShape(Rectangle())
                }
                .swipeActions(allowsFullSwipe: false) {
                    Button("Clear", systemImage: "trash", role: .destructive) { pending = record }
                }
                .accessibilityHint("Clear cookies and storage for this website")
            }
        }
        .disabled(busy)
        .overlay {
            if busy { ProgressView() }
            else if shown.isEmpty {
                if query.isEmpty { ContentUnavailableView("No website data", systemImage: "externaldrive") }
                else { ContentUnavailableView.search(text: query) }
            }
        }
        .navigationTitle("Website data")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a website")
        .task { await refresh() }
        .confirmationDialog("Clear data for \(pending?.displayName ?? "this site")?",
                            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { record in
            Button("Clear website data", role: .destructive) {
                busy = true
                Task {
                    await Self.clear(record, in: store)
                    await refresh()
                    Haptics.done()
                }
            }
        } message: { _ in
            Text("This removes cookies and storage for this domain and may sign you out. Your history and site preferences stay.")
        }
    }
}
