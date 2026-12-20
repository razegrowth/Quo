import SwiftUI

/// A second view of the deck. The deck keeps its horizontal gestures,
/// while this sheet owns vertical scrolling, search and drag to reorder.
struct TabGrid: View {
    @ObservedObject private var tabs = Tabs.shared
    @ObservedObject private var lock = IncognitoLock.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var incognito = Tabs.shared.current?.incognito ?? false
    @State private var query = ""
    @State private var closing: [UUID] = []
    @State private var target: UUID?
    @State private var library: SheetKind?

    var body: some View {
        let hidden = incognito && lock.hiding
        let group = tabs.deckOrder.filter { $0.incognito == incognito }
        let visible = hidden ? [] : group.filter {
            query.isEmpty || ($0.shownTitle + " " + ($0.url?.absoluteString ?? "")).localizedStandardContains(query)
        }
        NavigationStack {
            VStack(spacing: 12) {
                Picker("Browsing mode", selection: $incognito) {
                    Text("Tabs (\(tabs.regular.count))").tag(false)
                    Text("Incognito (\(tabs.incognito.count))").tag(true)
                }
                .pickerStyle(.segmented).padding(.horizontal, 16)
                if hidden {
                    ContentUnavailableView {
                        Label("Incognito locked", systemImage: "lock")
                    } actions: {
                        Button("Unlock") { Task { await lock.unlock() } }.buttonStyle(.borderedProminent)
                    }
                } else if visible.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView("No open tabs", systemImage: "square.on.square")
                    } else { ContentUnavailableView.search(text: query) }
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 14)], spacing: 18) {
                            ForEach(visible) { tab in
                                TabTile(tab: tab, selected: tabs.current === tab, targeted: target == tab.id,
                                        close: { close(tab) }, closeOthers: {
                                    closing = group.filter { $0 !== tab }.map(\.id)
                                })
                                .dropDestination(for: String.self) { values, _ in
                                    guard let value = values.first, let id = UUID(uuidString: value),
                                          visible.contains(where: { $0.id == id }), id != tab.id else { return false }
                                    tabs.move(id, onto: tab.id)
                                    Haptics.pick()
                                    return true
                                } isTargeted: { active in
                                    if active { target = tab.id }
                                    else if target == tab.id { target = nil }
                                }
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 6)
                        .animation(reduceMotion ? nil : Q.snap, value: visible.map(\.id))
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .background(Q.frame)
            .navigationTitle("Tabs")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tabs")
            .navigationDestination(item: $library) { destination in
                switch destination {
                case .history: HistoryLibrary()
                case .bookmarks: BookmarkLibrary()
                case .archive: ArchiveView()
                default: EmptyView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu {
                        Button { library = .history } label: { Label("History", systemImage: "clock") }
                        Button { library = .bookmarks } label: { Label("Bookmarks", systemImage: "bookmark") }
                        Button { library = .archive } label: { Label("Archive", systemImage: "archivebox") }
                        Divider()
                        Button(role: .destructive) { closing = visible.map(\.id) } label: {
                            Label(query.isEmpty ? "Close all tabs" : "Close matching tabs", systemImage: "xmark")
                        }.disabled(visible.isEmpty)
                    } label: { Label("Tab actions", systemImage: "ellipsis") }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Close \(closing.count) \(incognito ? "Incognito " : "")\(closing.count == 1 ? "tab" : "tabs")?",
                                isPresented: Binding(get: { !closing.isEmpty }, set: { if !$0 { closing = [] } }),
                                titleVisibility: .visible, presenting: closing) { ids in
                Button(closing.count == 1 ? "Close tab" : "Close tabs", role: .destructive) {
                    guard !incognito || !lock.hiding else { return }
                    tabs.close(ids: Set(ids).intersection(group.map(\.id)), remember: !incognito)
                    Haptics.toss()
                }
            } message: { _ in
                Text(incognito ? "Closed Incognito tabs can’t be recovered." : "Your Incognito tabs will stay open.")
            }
            .onChange(of: incognito) { _, _ in query = ""; closing = []; Haptics.pick() }
            .onChange(of: lock.hiding) { _, hidden in
                if hidden && incognito { query = ""; closing = [] }
            }
        }
        .tint(Q.ink)
        .preferredColorScheme(.dark)
        .presentationCornerRadius(28)
        .presentationDragIndicator(.visible)
    }

    private func close(_ tab: Tab) {
        guard !tab.incognito || !lock.hiding else { return }
        Haptics.toss()
        tabs.close(tab, remember: !tab.incognito)
    }
}

private struct TabTile: View {
    @ObservedObject var tab: Tab
    let selected: Bool
    let targeted: Bool
    let close: () -> Void
    let closeOthers: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Button {
                guard !tab.incognito || !IncognitoLock.shared.hiding else { return }
                Haptics.pick()
                Tabs.shared.select(tab)
                Browser.shared.sheet = nil
                Browser.shared.panel = .none
            } label: {
                Color.clear.aspectRatio(0.94, contentMode: .fit)
                    .overlay(alignment: .top) {
                        if let image = tab.thumbnail {
                            GeometryReader { proxy in
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
                                    .clipped().accessibilityHidden(true)
                            }
                        } else {
                            SiteMark(host: tab.incognito ? nil : tab.host, size: 40)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .clipped().contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(tab.shownTitle)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .contextMenu {
                if let url = tab.url { Button("Copy address", systemImage: "doc.on.doc") { UIPasteboard.general.url = url } }
                Button("Close other tabs", systemImage: "square.stack.3d.up.slash", role: .destructive, action: closeOthers)
                    .disabled(Tabs.shared.all.filter { $0.incognito == tab.incognito }.count < 2)
                Button("Close tab", systemImage: "xmark", role: .destructive, action: close)
            }
            HStack(spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal").font(.caption2).foregroundStyle(Q.muted)
                    Text(tab.deckTitle).lineLimit(1).font(Q.footnote.weight(.medium))
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .draggable(tab.id.uuidString) {
                    Label(tab.incognito ? "Incognito" : tab.deckTitle, systemImage: "square.on.square")
                        .font(Q.footnote).padding(12).background(.regularMaterial, in: Capsule())
                }
                .accessibilityHint("Drag to rearrange tabs")
                Button(action: close) {
                    Image(systemName: "xmark").font(.caption.bold()).frame(width: 40, height: 44)
                }
                .accessibilityLabel("Close \(tab.shownTitle)")
            }
            .padding(.leading, 12)
        }
        .background(Q.tile)
        .clipShape(RoundedRectangle(cornerRadius: Q.radiusLG))
        .overlay {
            RoundedRectangle(cornerRadius: Q.radiusLG)
                .strokeBorder(targeted || selected ? Q.ink : Q.glassEdge, lineWidth: targeted ? 3 : selected ? 2 : 1)
        }
        .onAppear { tab.loadThumbnail() }
    }
}
