import SwiftUI

struct BookmarkDraft: Identifiable {
    var item: Bookmark
    var parent: UUID?
    var editing = false
    var id: UUID { item.id }

    static func page(_ url: URL, title: String) -> Self {
        Self(item: Bookmark(title: title, url: url.absoluteString))
    }
}

enum BookmarkTree {
    struct Entry: Identifiable {
        let item: Bookmark
        let parent: UUID?
        let path: String
        var id: UUID { item.id }
    }

    static func entries(_ nodes: [Bookmark], parent: UUID? = nil, path: String = "") -> [Entry] {
        nodes.flatMap { item in
            let trail = path.isEmpty ? item.title : path + " › " + item.title
            return [Entry(item: item, parent: parent, path: trail)]
                + entries(item.children ?? [], parent: item.id, path: trail)
        }
    }

    /// Work on the latest tree. A stale editor must not overwrite children
    /// added on another device, recreate deleted folders or introduce cycles.
    static func applying(_ draft: BookmarkDraft, to roots: [Bookmark], deleting: Bool = false) -> [Bookmark]? {
        var tree = roots
        var item = draft.item
        let current = entries(tree).first { $0.id == item.id }
        guard (current != nil) == draft.editing else { return nil }
        if let current {
            guard current.item.isFolder == item.isFolder else { return nil }
            item.children = current.item.children
            guard change(&tree, in: current.parent, { siblings in
                if let index = siblings.firstIndex(where: { $0.id == item.id }) {
                    if deleting || current.parent != draft.parent { siblings.remove(at: index) }
                    else { siblings[index] = item }
                }
            }) else { return nil }
            if deleting || current.parent == draft.parent { return tree }
        }
        guard !deleting, change(&tree, in: draft.parent, { $0.append(item) }) else { return nil }
        return tree
    }

    private static func change(_ nodes: inout [Bookmark], in parent: UUID?, _ update: (inout [Bookmark]) -> Void) -> Bool {
        guard let parent else { update(&nodes); return true }
        for i in nodes.indices where nodes[i].isFolder {
            var children = nodes[i].children ?? []
            if nodes[i].id == parent { update(&children) }
            else if !change(&children, in: parent, update) { continue }
            nodes[i].children = children
            return true
        }
        return false
    }
}

struct BookmarkLibrary: View {
    var folder: UUID?
    @ObservedObject private var sync = MacSync.shared
    @State private var query = ""
    @State private var draft: BookmarkDraft?
    @State private var removing: BookmarkTree.Entry?

    var body: some View {
        let all = BookmarkTree.entries(sync.bookmarks)
        let current = all.first { $0.id == folder }
        let contents = folder == nil ? sync.bookmarks : current?.item.children ?? []
        let rows = BookmarkTree.entries(contents, parent: folder).filter { entry in
            query.isEmpty ? entry.parent == folder
                : (entry.item.title + " " + (entry.item.url ?? "")).localizedStandardContains(query)
        }
        List {
            ForEach(rows) { entry in
                BookmarkLink(item: entry.item)
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", systemImage: "trash", role: .destructive) { removing = entry }
                        Button("Edit", systemImage: "pencil") { edit(entry) }.tint(Q.muted)
                    }
                    .contextMenu {
                        Button("Edit or move", systemImage: "pencil") { edit(entry) }
                        if let url = entry.item.url.flatMap(URL.init(string:)) {
                            Button("Copy address", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
                            ShareLink(item: url)
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) { removing = entry }
                    }
            }
        }
        .overlay {
            if rows.isEmpty {
                if !query.isEmpty { ContentUnavailableView.search(text: query) }
                else {
                    ContentUnavailableView("No bookmarks", systemImage: "bookmark",
                                           description: Text("Tap + to add a page or folder."))
                }
            }
        }
        .navigationTitle(current?.item.title ?? "Bookmarks")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search bookmarks")
        .tint(Q.ink)
        .toolbar {
            Menu {
                Button("New bookmark", systemImage: "bookmark") {
                    draft = BookmarkDraft(item: Bookmark(title: "", url: ""), parent: folder)
                }
                Button("New folder", systemImage: "folder.badge.plus") {
                    draft = BookmarkDraft(item: Bookmark(title: "", children: []), parent: folder)
                }
            } label: { Label("Add", systemImage: "plus") }
            .disabled(folder != nil && current == nil)
        }
        .sheet(item: $draft) { BookmarkEditor(draft: $0) }
        .confirmationDialog("Delete “\(removing?.item.title ?? "")”?",
                            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { entry in
            Button("Delete", role: .destructive) {
                _ = sync.applyBookmark(BookmarkDraft(item: entry.item, parent: entry.parent, editing: true), deleting: true)
            }
        } message: { entry in
            Text(entry.item.isFolder ? "This also deletes the folder’s contents on synced devices." : "This also removes the bookmark on synced devices.")
        }
    }

    private func edit(_ entry: BookmarkTree.Entry) {
        draft = BookmarkDraft(item: entry.item, parent: entry.parent, editing: true)
    }
}

private struct BookmarkLink: View {
    let item: Bookmark

    var body: some View {
        if let address = item.url {
            Button {
                if let url = URL(string: address) { Browser.shared.open(url) }
            } label: { LibraryRow(title: item.title, address: address) }
        } else {
            NavigationLink {
                BookmarkLibrary(folder: item.id)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "folder").frame(width: 26).foregroundStyle(Q.muted)
                    Text(item.title).font(Q.bodyEmphasis).foregroundStyle(Q.ink)
                    Spacer()
                    Text((item.children?.count ?? 0).formatted()).font(Q.footnote).foregroundStyle(Q.muted)
                }.padding(.vertical, 8)
            }
        }
    }
}

struct BookmarkEditor: View {
    @State var draft: BookmarkDraft
    @ObservedObject private var sync = MacSync.shared
    @Environment(\.dismiss) private var dismiss
    @State private var stale = false
    @FocusState private var focus: Bool

    var body: some View {
        let folder = draft.item.isFolder
        let title = draft.item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = draft.item.url.flatMap(Address.url)
        let excluded = Set(BookmarkTree.entries([draft.item]).map(\.id))
        let parents = BookmarkTree.entries(sync.bookmarks).filter { $0.item.isFolder && !excluded.contains($0.id) }
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $draft.item.title).focused($focus)
                    if !folder {
                        TextField("Website address", text: Binding(get: { draft.item.url ?? "" }, set: { draft.item.url = $0 }))
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                }
                Picker(selection: $draft.parent) {
                    Text("Bookmarks").tag(nil as UUID?)
                    ForEach(parents) { entry in Text(entry.path).tag(Optional(entry.id)) }
                } label: { Label("Folder", systemImage: "folder") }
                if stale { Text("The folder or bookmark has changed. Reopen it and try again.").foregroundStyle(Q.caution) }
            }
            .navigationTitle(folder ? (draft.editing ? "Edit folder" : "New folder") : (draft.editing ? "Edit bookmark" : "Save bookmark"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var result = draft
                        result.item.title = title
                        result.item.url = address?.absoluteString
                        guard sync.applyBookmark(result) else { stale = true; return }
                        Haptics.done()
                        dismiss()
                    }
                    .disabled(title.isEmpty || (!folder && !["http", "https"].contains(address?.scheme?.lowercased())))
                }
            }
            .onAppear { focus = title.isEmpty }
        }
        .tint(Q.ink)
        .presentationCornerRadius(28)
        .presentationDetents([.medium, .large])
    }
}
