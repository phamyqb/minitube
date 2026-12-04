// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI

struct SearchView: View {
    @EnvironmentObject var kids: KidsManager
    @EnvironmentObject var router: AppRouter
    @State private var text = ""
    @State private var submitted = ""
    @State private var suggestions: [String] = []
    @State private var filter = InnerTube.SearchFilter()
    @State private var loader = ListLoader { _ in ([], nil) }
    @State private var channels: [ChannelItem] = []
    @State private var blocked = false
    @State private var searching = false
    @AppStorage("recentSearches") private var recentRaw = ""
    private var recents: [String] { recentRaw.split(separator: "\n").map(String.init) }

    var body: some View {
        NavigationStack {
            ScrollView {
                if submitted.isEmpty { recentList }
                else if blocked { EmptyState(icon: "hand.raised", text: L("Từ khóa này bị chặn bởi chế độ trẻ em.")) }
                else { results }
            }
            .navigationTitle(L("Tìm kiếm"))
            .navigationDestination(for: ChannelItem.self) { ChannelView(channel: $0) }
            .searchable(text: $text, prompt: L("Tìm video, kênh…"))
            .searchSuggestions {
                ForEach(suggestions, id: \.self) { s in Text(s).searchCompletion(s) }
            }
            .onSubmit(of: .search) { run(text) }
            .onAppear { takeQuery() }
            .onChange(of: router.query) { _, _ in takeQuery() }
            .onChange(of: text) { _, t in
                if t.isEmpty { submitted = "" }
                Task { try? await Task.sleep(nanoseconds: 250_000_000); if t == text { suggestions = await InnerTube.shared.suggestions(t) } }
            }
            .toolbar { if !submitted.isEmpty { ToolbarItem(placement: .topBarTrailing) { filterMenu } } }
        }
    }

    private var recentList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if recents.isEmpty { EmptyState(icon: "magnifyingglass", text: L("Nhập từ khóa để tìm video và kênh")) }
            else {
                HStack { Text(L("Tìm gần đây")).font(.headline); Spacer(); Button(L("Xóa")) { recentRaw = "" }.font(.subheadline) }.padding()
                ForEach(recents, id: \.self) { r in
                    Button { text = r; run(r) } label: { HStack { Image(systemName: "clock.arrow.circlepath").foregroundStyle(.secondary); Text(r); Spacer() }.padding(.horizontal).padding(.vertical, 10) }
                        .buttonStyle(.plain)
                }
            }
        }
    }

    private var results: some View {
        LazyVStack(alignment: .leading, spacing: 14) {
            if !channels.isEmpty {
                ForEach(channels.prefix(filter.channelsOnly ? 20 : 3)) { c in
                    NavigationLink(value: c) {
                        HStack(spacing: 12) {
                            Avatar(url: c.avatar, name: c.name, size: 56)
                            VStack(alignment: .leading) { Text(c.name).font(.subheadline.weight(.semibold)); Text([c.handle, c.subsText].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
                            Spacer(); Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }.padding(.horizontal, 12)
                    }.buttonStyle(.plain)
                }
                Divider()
            }
            if !filter.channelsOnly { VideoFeedList(loader: loader) }
            else if searching { ProgressView().frame(maxWidth: .infinity).padding() }
        }.padding(.top, 8)
    }

    private var filterMenu: some View {
        Menu {
            Picker(L("Sắp xếp"), selection: $filter.sort) {
                Text(L("Liên quan")).tag(0); Text(L("Ngày tải lên")).tag(3); Text(L("Lượt xem")).tag(4); Text(L("Xếp hạng")).tag(2)
            }
            Picker(L("Thời gian tải lên"), selection: $filter.date) {
                Text(L("Bất kỳ")).tag(0); Text(L("Giờ qua")).tag(1); Text(L("Hôm nay")).tag(2); Text(L("Tuần này")).tag(3); Text(L("Tháng này")).tag(4); Text(L("Năm nay")).tag(5)
            }
            Picker(L("Thời lượng"), selection: $filter.duration) {
                Text(L("Bất kỳ")).tag(0); Text(L("Dưới 4 phút")).tag(1); Text(L("4–20 phút")).tag(3); Text(L("Trên 20 phút")).tag(2)
            }
            Toggle(L("Chỉ hiện kênh"), isOn: $filter.channelsOnly)
        } label: { Image(systemName: filter.isDefault && !filter.channelsOnly ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
        .onChange(of: filter) { _, _ in run(submitted) }
    }

    private func takeQuery() {
        guard let q = router.query else { return }
        router.query = nil
        run(q)
    }

    private func run(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        submitted = q; text = q
        var r = recents.filter { $0 != q }; r.insert(q, at: 0); recentRaw = r.prefix(12).joined(separator: "\n")
        guard kids.allowedQuery(q) else { blocked = true; return }
        blocked = false
        let f = filter
        channels = []
        loader = ListLoader { cont in
            let p = try await InnerTube.shared.search(q, filter: f, continuation: cont)
            if cont == nil { await MainActor.run { channels = p.channels } }
            return (p.videos, p.next)
        }
        if f.channelsOnly {
            searching = true
            Task { if let p = try? await InnerTube.shared.search(q, filter: f) { channels = p.channels }; searching = false }
        } else {
            // channels for this keyword (shown above the videos)
            Task { var cf = InnerTube.SearchFilter(); cf.channelsOnly = true
                if let p = try? await InnerTube.shared.search(q, filter: cf) { channels = kids.cfg.approvedOnly && kids.cfg.enabled ? p.channels.filter { c in kids.cfg.approved.contains { $0.id == c.id } } : p.channels } }
            Task { await loader.reload() }
        }
    }
}

struct ChannelView: View {
    let channel: ChannelItem
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var kids: KidsManager
    @State private var header: ChannelItem
    @State private var loader: ListLoader
    @State private var ready = false

    init(channel: ChannelItem) {
        self.channel = channel
        _header = State(initialValue: channel)
        let id = channel.id
        _loader = State(initialValue: ListLoader { cont in
            if let c = cont { let p = try await InnerTube.shared.more(c); return (p.videos.map { v in var v = v; if v.channelId.isEmpty { v.channelId = id }; return v }, p.next) }
            let r = try await InnerTube.shared.channel(id)
            return (r.page.videos.map { v in var v = v; if v.channelId.isEmpty { v.channelId = id }; if v.channel.isEmpty { v.channel = r.channel.name }; return v }, r.page.next)
        })
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Avatar(url: header.avatar, name: header.name, size: 84)
                    Text(header.name).font(.title3.bold()).multilineTextAlignment(.center)
                    Text([header.handle, header.subsText].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button { store.toggleSub(header) } label: {
                            Text(store.isSub(header.id) ? L("Đã đăng ký") : L("Đăng ký")).font(.subheadline.weight(.semibold)).padding(.horizontal, 20).padding(.vertical, 8)
                                .background(store.isSub(header.id) ? Color.gray.opacity(0.25) : Color.primary, in: Capsule())
                                .foregroundStyle(store.isSub(header.id) ? Color.primary : Color(.systemBackground))
                        }
                        if kids.cfg.enabled && kids.parentActive {
                            let ok = kids.cfg.approved.contains { $0.id == header.id }
                            Button { if ok { kids.cfg.approved.removeAll { $0.id == header.id } } else { kids.cfg.approved.append(header) } } label: {
                                Label(ok ? L("Đã duyệt") : L("Duyệt kênh"), systemImage: ok ? "checkmark.shield.fill" : "shield").font(.subheadline)
                            }.buttonStyle(.bordered)
                        }
                    }
                }.padding(.top, 8)
                if kids.cfg.enabled && kids.cfg.approvedOnly && !kids.cfg.approved.contains(where: { $0.id == header.id }) {
                    EmptyState(icon: "lock.shield", text: L("Kênh này chưa được phụ huynh duyệt."))
                } else {
                    VideoFeedList(loader: loader, card: true)
                }
            }
        }
        .navigationTitle(header.name).navigationBarTitleDisplayMode(.inline)
        .task {
            guard !ready else { return }; ready = true
            if let r = try? await InnerTube.shared.channel(channel.id) {
                var h = r.channel; if h.avatar == nil { h.avatar = channel.avatar }; if h.name == channel.id { h.name = channel.name }; header = h
            }
            await loader.reload()
        }
    }
}
