// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI

// MARK: - feed helpers
enum Feed {
    /// Central filter for every list: kids rules + very short clips (Shorts-like). Shorts shelves/reels are already dropped in Parser.
    @MainActor static func clean(_ vs: [VideoItem]) -> [VideoItem] {
        var out = KidsManager.shared.filter(vs)
        if AppStore.shared.settings.hideUnder60 { out = out.filter { $0.live || $0.duration == 0 || $0.duration > 60 } }
        return out
    }
}

@MainActor
final class ListLoader: ObservableObject {
    @Published var items: [VideoItem] = []
    @Published var loading = false
    @Published var error: String?
    private var next: String?
    private var done = false
    private var gen = 0
    private let fetch: (String?) async throws -> ([VideoItem], String?)

    init(_ fetch: @escaping (String?) async throws -> ([VideoItem], String?)) { self.fetch = fetch }

    func reload() async {
        gen += 1; next = nil; done = false; error = nil
        let g = gen
        loading = true
        defer { if g == gen { loading = false } }
        do {
            var (v, n) = try await fetch(nil)
            var tries = 0
            var all = Feed.clean(v)
            while all.count < 8, let nn = n, tries < 3 {          // keep going when the filter removed most of a page
                let (v2, n2) = try await fetch(nn); n = n2; tries += 1
                all += Feed.clean(v2).filter { c in !all.contains { $0.id == c.id } }
            }
            guard g == gen else { return }
            if all.isEmpty && Task.isCancelled && !items.isEmpty { return }                // cancelled mid-way: keep the old list
            items = all; next = n; done = n == nil
        } catch {
            guard g == gen else { return }
            if Task.isCancelled || (error as? URLError)?.code == .cancelled { return }     // keep what is on screen
            items = []; self.error = error.localizedDescription
        }
    }

    func loadMoreIfNeeded(_ v: VideoItem) async {
        guard !loading, !done, let n = next, items.suffix(4).contains(where: { $0.id == v.id }) else { return }
        let g = gen
        loading = true
        defer { if g == gen { loading = false } }
        do {
            let (vs, nn) = try await fetch(n)
            guard g == gen else { return }
            let existing = Set(items.map(\.id))
            items += Feed.clean(vs).filter { !existing.contains($0.id) }
            next = nn; done = nn == nil
        } catch { if g == gen { done = true } }
    }
}

// MARK: - small views
struct Thumb: View {
    let url: URL
    var fallback: URL? = nil
    @State private var useFallback = false
    var body: some View {
        AsyncImage(url: useFallback ? (fallback ?? url) : url, transaction: Transaction(animation: .easeIn(duration: 0.15))) { ph in
            switch ph {
            case .success(let img): img.resizable().interpolation(.high).aspectRatio(16/9, contentMode: .fill)
            case .failure:
                Rectangle().fill(Color.gray.opacity(0.25)).overlay(Image(systemName: "play.rectangle").foregroundStyle(.secondary))
                    .onAppear { if fallback != nil && !useFallback { useFallback = true } }
            default: Rectangle().fill(Color.gray.opacity(0.25))
            }
        }
        .aspectRatio(16/9, contentMode: .fit)
        .clipped()
    }
}

struct Avatar: View {
    let url: String?
    let name: String
    var size: CGFloat = 36
    var body: some View {
        Group {
            if let url, let u = URL(string: url) {
                AsyncImage(url: u) { ph in
                    if case .success(let img) = ph { img.resizable().scaledToFill() } else { initials }
                }
            } else { initials }
        }
        .frame(width: size, height: size).clipShape(Circle())
    }
    private var initials: some View {
        Circle().fill(Color.accentColor.opacity(0.25)).overlay(Text(String(name.prefix(1)).uppercased()).font(.system(size: size * 0.45, weight: .semibold)))
    }
}

struct DurationBadge: View {
    let v: VideoItem
    var body: some View {
        if v.live { badge(L("TRỰC TIẾP"), .red) }
        else if v.duration > 0 { badge(formatDuration(v.duration), .black.opacity(0.8)) }
    }
    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2.weight(.semibold)).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2)
            .background(c, in: RoundedRectangle(cornerRadius: 4)).padding(6)
    }
}

struct ProgressBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Rectangle().fill(.black.opacity(0.5))
                Rectangle().fill(.red).frame(width: g.size.width * min(1, max(0, fraction)))
            }
        }.frame(height: 3)
    }
}

/// Big card used on Home / Search
struct VideoCard: View {
    let video: VideoItem
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var player: PlayerModel
    var body: some View {
        Button { player.open(video) } label: {
            VStack(alignment: .leading, spacing: 8) {
                Thumb(url: video.thumbHQ, fallback: video.thumb)
                    .overlay(alignment: .bottomTrailing) { DurationBadge(v: video) }
                    .overlay(alignment: .bottom) { resume }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text(video.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.leading)
                    Text(video.subtitleLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }.padding(.horizontal, 4)
            }
        }
        .buttonStyle(.plain)
        .videoMenu(video)
    }
    @ViewBuilder private var resume: some View {
        if let e = store.history.first(where: { $0.id == video.id }), e.position > 5, video.duration > 0 { ProgressBar(fraction: e.position / Double(video.duration)) }
    }
}

/// Compact row used for related / lists
struct VideoRow: View {
    let video: VideoItem
    var onTap: (() -> Void)? = nil
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var player: PlayerModel
    var body: some View {
        Button { if let onTap { onTap() } else { player.open(video) } } label: {
            HStack(alignment: .top, spacing: 10) {
                Thumb(url: video.thumbHQ, fallback: video.thumb).frame(width: 150)
                    .overlay(alignment: .bottomTrailing) { DurationBadge(v: video) }
                    .overlay(alignment: .bottom) {
                        if let e = store.history.first(where: { $0.id == video.id }), e.position > 5, video.duration > 0 { ProgressBar(fraction: e.position / Double(video.duration)) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(video.title).font(.footnote.weight(.semibold)).foregroundStyle(.primary).lineLimit(3).multilineTextAlignment(.leading)
                    Text(video.subtitleLine).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .videoMenu(video)
    }
}

struct VideoMenu: ViewModifier {
    let v: VideoItem
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var downloads: DownloadManager
    @Environment(\.videoRemoveAction) private var removeAction
    @State private var pick = false
    func body(content: Content) -> some View {
        content.contextMenu {
            if let r = removeAction { Button(role: .destructive) { r.perform(v) } label: { Label(r.title, systemImage: "trash") } }
            Button { store.add(v, to: "watchlater") } label: { Label(L("Xem sau"), systemImage: "clock") }
            Button { pick = true } label: { Label(L("Thêm vào danh sách phát"), systemImage: "text.badge.plus") }
            if !v.live {
                Button { downloads.start(v) } label: { Label(downloads.isDownloaded(v.id) ? L("Đã tải về") : L("Tải về"), systemImage: "arrow.down.circle") }
            }
            ShareLink(item: v.shareURL) { Label(L("Chia sẻ"), systemImage: "square.and.arrow.up") }
        }
        .sheet(isPresented: $pick) { PlaylistPicker(video: v) }
    }
}
extension View { func videoMenu(_ v: VideoItem) -> some View { modifier(VideoMenu(v: v)) } }

struct PlaylistPicker: View {
    let video: VideoItem
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State private var newName = ""
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.playlists) { p in
                        Button {
                            if p.videos.contains(where: { $0.id == video.id }) { store.remove(video.id, from: p.id) } else { store.add(video, to: p.id) }
                        } label: {
                            HStack {
                                Text(p.id == "watchlater" ? L("Xem sau") : p.name)
                                Spacer()
                                if p.videos.contains(where: { $0.id == video.id }) { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }
                        }.foregroundStyle(.primary)
                    }
                }
                Section(L("Danh sách mới")) {
                    HStack {
                        TextField(L("Tên danh sách"), text: $newName)
                        Button(L("Tạo")) { let p = store.createPlaylist(newName); store.add(video, to: p.id); newName = "" }.disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .navigationTitle(L("Lưu vào…")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Xong")) { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}

struct EmptyState: View {
    let icon: String, text: String
    var body: some View {
        VStack(spacing: 10) { Image(systemName: icon).font(.system(size: 40)).foregroundStyle(.secondary); Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            .frame(maxWidth: .infinity).padding(40)
    }
}

/// playback speed as "1x", "1.25x" (a Double interpolated into Text would show "1.000000x")
func rateLabel(_ r: Double) -> String { String(format: "%gx", r) }

/// Video cards/rows laid out one column on iPhone and 2–4 columns on iPad depending on the width.
/// `extra` is drawn under each video (e.g. download status).
struct VideoGrid<Extra: View>: View {
    let items: [VideoItem]
    var card = true
    var onAppear: ((VideoItem) async -> Void)?
    @ViewBuilder var extra: (VideoItem) -> Extra
    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: card ? 320 : 360, maximum: card ? 520 : 640), spacing: 16, alignment: .top)]
    }
    var body: some View {
        LazyVGrid(columns: columns, spacing: card ? 18 : 12) {
            ForEach(items) { v in
                VStack(alignment: .leading, spacing: 4) {
                    if card { VideoCard(video: v) } else { VideoRow(video: v) }
                    extra(v)
                }
                .task { await onAppear?(v) }
            }
        }
    }
}
extension VideoGrid where Extra == EmptyView {
    init(items: [VideoItem], card: Bool = true, onAppear: ((VideoItem) async -> Void)? = nil) {
        self.init(items: items, card: card, onAppear: onAppear) { _ in EmptyView() }
    }
}

/// An extra destructive item for the long-press menu of videos in a screen (e.g. "remove from history").
struct VideoRemoveAction {
    var title: String
    var perform: (VideoItem) -> Void
}
private struct VideoRemoveKey: EnvironmentKey { static let defaultValue: VideoRemoveAction? = nil }
extension EnvironmentValues {
    var videoRemoveAction: VideoRemoveAction? { get { self[VideoRemoveKey.self] } set { self[VideoRemoveKey.self] = newValue } }
}

struct VideoFeedList: View {
    @ObservedObject var loader: ListLoader
    var card = true
    var body: some View {
        VStack(spacing: 0) {
            VideoGrid(items: loader.items, card: card, onAppear: { await loader.loadMoreIfNeeded($0) })
            if loader.loading { ProgressView().padding() }
            else if let e = loader.error { EmptyState(icon: "wifi.exclamationmark", text: e) }
            else if loader.items.isEmpty { EmptyState(icon: "magnifyingglass", text: L("Không có video nào")) }
        }
        .padding(.horizontal, 12)
    }
}
