// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var downloads: DownloadManager
    @EnvironmentObject var account: AccountService
    @EnvironmentObject var kids: KidsManager
    var body: some View {
        NavigationStack {
            List {
                if account.signedIn && !kids.cfg.enabled {
                    Section("YouTube · \(account.name.isEmpty ? L("Tài khoản") : account.name)") {
                        NavigationLink { FeedScreen(title: L("Lịch sử YouTube"), browseId: "FEhistory") } label: { Label(L("Lịch sử YouTube"), systemImage: "clock.arrow.circlepath") }
                        NavigationLink { FeedScreen(title: L("Video đã thích"), browseId: "VLLL") } label: { Label(L("Video đã thích"), systemImage: "hand.thumbsup") }
                        NavigationLink { FeedScreen(title: L("Xem sau trên YouTube"), browseId: "VLWL") } label: { Label(L("Xem sau trên YouTube"), systemImage: "clock") }
                    }
                }
                Section {
                    NavigationLink { HistoryScreen() } label: { Label(L("Lịch sử xem"), systemImage: "clock.arrow.circlepath").badge(store.history.count) }
                    NavigationLink { PlaylistScreen(id: "watchlater") } label: { Label(L("Xem sau"), systemImage: "clock").badge(store.playlists.first { $0.id == "watchlater" }?.videos.count ?? 0) }
                    NavigationLink { DownloadsScreen() } label: { Label(L("Đã tải về"), systemImage: "arrow.down.circle").badge(store.downloads.count) }
                    NavigationLink { SubscriptionsScreen() } label: { Label(L("Kênh đã đăng ký"), systemImage: "person.2").badge(store.subs.count) }
                }
                Section(L("Danh sách phát")) {
                    ForEach(store.playlists.filter { $0.id != "watchlater" }) { p in
                        NavigationLink { PlaylistScreen(id: p.id) } label: { Label(p.name, systemImage: "music.note.list").badge(p.videos.count) }
                    }
                    .onDelete { idx in let list = store.playlists.filter { $0.id != "watchlater" }; for i in idx { store.playlists.removeAll { $0.id == list[i].id } } }
                    NewPlaylistRow()
                }
            }
            .navigationTitle(L("Thư viện"))
            .navigationDestination(for: ChannelItem.self) { ChannelView(channel: $0) }
        }
    }
}

struct NewPlaylistRow: View {
    @EnvironmentObject var store: AppStore
    @State private var name = ""
    var body: some View {
        HStack {
            TextField(L("Danh sách phát mới"), text: $name)
            Button { _ = store.createPlaylist(name.trimmingCharacters(in: .whitespaces)); name = "" } label: { Image(systemName: "plus.circle.fill") }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

/// iPad (regular width): the library screens show a card grid like Home instead of a one-column list.
/// Swipe-to-delete is not available in a grid, so removing goes through the long-press menu.
struct LibraryGrid<Extra: View>: View {
    let items: [VideoItem]
    let empty: EmptyState
    let remove: VideoRemoveAction
    @ViewBuilder var extra: (VideoItem) -> Extra
    var body: some View {
        ScrollView {
            if items.isEmpty { empty }
            else { VideoGrid(items: items, extra: extra).padding(.horizontal, 12).padding(.top, 6) }
        }
        .environment(\.videoRemoveAction, remove)
    }
}
extension LibraryGrid where Extra == EmptyView {
    init(items: [VideoItem], empty: EmptyState, remove: VideoRemoveAction) {
        self.init(items: items, empty: empty, remove: remove) { _ in EmptyView() }
    }
}

struct HistoryScreen: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var kids: KidsManager
    @Environment(\.horizontalSizeClass) private var hsc
    var body: some View {
        let items = Feed.clean(store.history.map(\.video))
        let empty = EmptyState(icon: "clock", text: L("Chưa có lịch sử"))
        Group {
            if hsc == .regular {
                LibraryGrid(items: items, empty: empty, remove: VideoRemoveAction(title: L("Xóa khỏi lịch sử")) { v in store.history.removeAll { $0.id == v.id } })
            } else {
                List {
                    if items.isEmpty { empty.listRowSeparator(.hidden) }
                    ForEach(items) { VideoRow(video: $0).listRowSeparator(.hidden) }
                        .onDelete { idx in let ids = idx.map { items[$0].id }; store.history.removeAll { ids.contains($0.id) } }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(L("Lịch sử xem"))
        .toolbar { if !store.history.isEmpty { Button(L("Xóa hết"), role: .destructive) { store.history = [] } } }
    }
}

struct PlaylistScreen: View {
    let id: String
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var player: PlayerModel
    @Environment(\.horizontalSizeClass) private var hsc
    @State private var editMode: EditMode = .inactive
    var pl: Playlist? { store.playlists.first { $0.id == id } }
    var body: some View {
        let items = Feed.clean(pl?.videos ?? [])
        let empty = EmptyState(icon: "text.badge.plus", text: L("Danh sách trống. Nhấn giữ một video để thêm vào đây."))
        Group {
            // iPad shows a grid; "Sửa" switches to the list so videos can still be reordered
            if hsc == .regular && !editMode.isEditing {
                LibraryGrid(items: items, empty: empty, remove: VideoRemoveAction(title: L("Xóa khỏi danh sách")) { v in store.remove(v.id, from: id) })
            } else {
                List {
                    if items.isEmpty { empty.listRowSeparator(.hidden) }
                    ForEach(items) { VideoRow(video: $0).listRowSeparator(.hidden) }
                        .onDelete { idx in for i in idx { store.remove(items[i].id, from: id) } }
                        .onMove { from, to in
                            guard let pi = store.playlists.firstIndex(where: { $0.id == id }) else { return }
                            store.playlists[pi].videos.move(fromOffsets: from, toOffset: to)
                        }
                }
                .listStyle(.plain)
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle(id == "watchlater" ? L("Xem sau") : (pl?.name ?? ""))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !items.isEmpty { Button { player.open(items[0]) } label: { Label(L("Phát tất cả"), systemImage: "play.fill") } }
                EditButton()
            }
        }
    }
}

struct DownloadsScreen: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var downloads: DownloadManager
    @Environment(\.horizontalSizeClass) private var hsc
    var body: some View {
        let empty = EmptyState(icon: "arrow.down.circle", text: L("Chưa có video tải về. Nhấn giữ một video rồi chọn Tải về."))
        Group {
            if hsc == .regular {
                LibraryGrid(items: store.downloads.map(\.video), empty: empty,
                            remove: VideoRemoveAction(title: L("Xóa bản tải về")) { v in downloads.cancel(v.id) }) { v in
                    if let d = store.downloads.first(where: { $0.id == v.id }) { DownloadStatus(entry: d).padding(.horizontal, 4) }
                }
            } else {
                List {
                    if store.downloads.isEmpty { empty.listRowSeparator(.hidden) }
                    ForEach(store.downloads) { d in
                        VStack(alignment: .leading, spacing: 4) {
                            VideoRow(video: d.video)
                            DownloadStatus(entry: d).padding(.leading, 160)
                        }.listRowSeparator(.hidden)
                    }
                    .onDelete { idx in for i in idx { downloads.cancel(store.downloads[i].id) } }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle(L("Đã tải về"))
    }
}

/// progress / error + retry / done, shown under a downloaded video
struct DownloadStatus: View {
    let entry: DownloadEntry
    @EnvironmentObject var downloads: DownloadManager
    var body: some View {
        if !entry.done {
            if let p = downloads.progress[entry.id] {
                ProgressView(value: p); Text("\(Int(p * 100))%").font(.caption2).foregroundStyle(.secondary)
            } else {
                HStack { Text(downloads.errors[entry.id] ?? L("Bản tải về chưa hoàn tất")).font(.caption).foregroundStyle(.red); Button(L("Thử lại")) { downloads.start(entry.video) } }
            }
        } else {
            Label(L("Đã tải về"), systemImage: "checkmark.circle.fill").font(.caption2).foregroundStyle(.green)
        }
    }
}

struct SubscriptionsScreen: View {
    @EnvironmentObject var store: AppStore
    @State private var importing = false
    @State private var msg: String?
    var body: some View {
        List {
            if store.subs.isEmpty { EmptyState(icon: "person.2", text: L("Chưa đăng ký kênh nào")).listRowSeparator(.hidden) }
            ForEach(store.subs) { c in
                NavigationLink(value: c) {
                    HStack(spacing: 12) { Avatar(url: c.avatar, name: c.name, size: 40); Text(c.name) }
                }
            }
            .onDelete { store.subs.remove(atOffsets: $0) }
        }
        .navigationTitle(L("Kênh đã đăng ký"))
        .toolbar { Button { importing = true } label: { Label(L("Nhập subscriptions.csv"), systemImage: "square.and.arrow.down") } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { r in
            guard case .success(let url) = r else { return }
            let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let s = try? String(contentsOf: url, encoding: .utf8) { msg = "\(L("Đã nhập")) \(store.importSubscriptions(csv: s)) \(L("kênh"))" }
        }
        .alert(msg ?? "", isPresented: Binding(get: { msg != nil }, set: { if !$0 { msg = nil } })) { Button("OK") {} }
    }
}

struct FeedScreen: View {
    let title: String
    let browseId: String
    @StateObject private var loader: ListLoader
    init(title: String, browseId: String) {
        self.title = title; self.browseId = browseId
        _loader = StateObject(wrappedValue: ListLoader { cont in let p = try await AccountService.shared.feed(browseId, continuation: cont); return (p.videos, p.next) })
    }
    var body: some View {
        ScrollView { VideoFeedList(loader: loader, card: false).padding(.top, 8) }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .refreshable { await Task { await loader.reload() }.value }
            .task { if loader.items.isEmpty { await loader.reload() } }
    }
}
