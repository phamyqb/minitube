// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var kids: KidsManager
    @EnvironmentObject var account: AccountService
    enum Kind: Equatable { case account, suggest, resume, subs, chip(Int) }
    @State private var tab = 0
    @StateObject private var accountHome = ListLoader { cont in let p = try await AccountService.shared.feed("FEwhat_to_watch", continuation: cont); return (p.videos, p.next) }
    @StateObject private var accountSubs = ListLoader { cont in let p = try await AccountService.shared.feed("FEsubscriptions", continuation: cont); return (p.videos, p.next) }
    @StateObject private var suggest = ListLoader { _ in await HomeFeeds.suggest() }
    @StateObject private var subsFeed = ListLoader { _ in await HomeFeeds.subscriptions() }
    @State private var chipLoader: ListLoader?
    @State private var chipId = ""

    private var useAccount: Bool { account.signedIn && !kids.cfg.enabled }

    private var tabs: [(Kind, String, String)] {
        var t: [(Kind, String, String)] = []
        if useAccount { t.append((.account, "house", L("Của bạn"))) }
        t.append((.suggest, "sparkles", L("Gợi ý")))
        t.append((.resume, "play.circle", L("Xem tiếp")))
        t.append((.subs, "person.2", L("Đăng ký")))
        for (i, c) in store.settings.chips.enumerated() { t.append((.chip(i), "", L(c.name))) }
        return t
    }
    private var kind: Kind { tabs.indices.contains(tab) ? tabs[tab].0 : .suggest }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ScrollViewReader { proxy in
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
                                    Button { tab = i } label: {
                                        HStack(spacing: 4) { if !t.1.isEmpty { Image(systemName: t.1) }; Text(t.2) }
                                            .font(.subheadline.weight(.medium)).padding(.horizontal, 14).padding(.vertical, 8)
                                            .background(tab == i ? Color.primary : Color.gray.opacity(0.18), in: Capsule())
                                            .foregroundStyle(tab == i ? Color(.systemBackground) : Color.primary)
                                    }.id(i)
                                }
                            }.padding(.horizontal, 12)
                        }
                        .onChange(of: tab) { _, n in withAnimation { proxy.scrollTo(n, anchor: .center) } }
                    }
                    content
                }
                .padding(.top, 8)
            }
            .refreshable { await reload() }
            .navigationTitle("Mini Tube").navigationBarTitleDisplayMode(.inline)
            .task { await reload() }
            .onChange(of: tab) { _, _ in Task { await reload() } }
            .onChange(of: account.signedIn) { _, _ in tab = 0; Task { await reload() } }
            .onChange(of: store.settings.chips) { _, _ in tab = min(tab, tabs.count - 1); Task { await reload() } }
            .onChange(of: kids.cfg.enabled) { _, _ in tab = 0; Task { await reload() } }
        }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .account: VideoFeedList(loader: accountHome)
        case .suggest: VideoFeedList(loader: suggest)
        case .resume:
            let items = Feed.clean(store.continueWatching.map(\.video))
            if items.isEmpty { EmptyState(icon: "play.circle", text: L("Chưa có video nào đang xem dở")) }
            else { LazyVStack(spacing: 18) { ForEach(items) { VideoCard(video: $0) } }.padding(.horizontal, 12) }
        case .subs:
            if useAccount { VideoFeedList(loader: accountSubs) }
            else if store.subs.isEmpty { EmptyState(icon: "person.2", text: L("Bạn chưa đăng ký kênh nào. Vào trang kênh và bấm Đăng ký.")) }
            else { VideoFeedList(loader: subsFeed) }
        case .chip:
            if let l = chipLoader { VideoFeedList(loader: l) }
        }
    }

    private func reload() async {
        switch kind {
        case .account: await accountHome.reload()
        case .suggest: await suggest.reload()
        case .subs: if useAccount { await accountSubs.reload() } else { await subsFeed.reload() }
        case .resume: break
        case .chip(let idx):
            guard store.settings.chips.indices.contains(idx) else { return }
            let chip = store.settings.chips[idx]
            if chipLoader == nil || chipId != chip.id {
                chipId = chip.id
                let q = chip.query
                chipLoader = ListLoader { cont in
                    guard KidsManager.shared.allowedQuery(q) else { return ([], nil) }
                    let p = try await InnerTube.shared.search(q, continuation: cont)
                    return (p.videos, p.next)
                }
            }
            await chipLoader?.reload()
        }
    }
}

enum HomeFeeds {
    /// "Gợi ý": related videos of what was watched lately, else the first keyword tab
    @MainActor static func suggest() async -> ([VideoItem], String?) {
        let store = AppStore.shared
        let seeds = Array(store.history.prefix(3).map(\.video.id))
        var out: [VideoItem] = []
        if !seeds.isEmpty {
            await withTaskGroup(of: [VideoItem].self) { g in
                for s in seeds { g.addTask { (try? await InnerTube.shared.related(s))?.videos ?? [] } }
                for await vs in g { out += vs }
            }
            let seen = Set(store.history.map(\.id))
            var ids = Set<String>()
            out = out.filter { !seen.contains($0.id) && ids.insert($0.id).inserted }.shuffled()
        }
        if out.count < 10, let q = store.settings.chips.first?.query, KidsManager.shared.allowedQuery(q),
           let p = try? await InnerTube.shared.search(q) {
            var ids = Set(out.map(\.id)); out += p.videos.filter { ids.insert($0.id).inserted }
        }
        return (out, nil)
    }

    /// latest uploads from subscribed channels, newest first
    @MainActor static func subscriptions() async -> ([VideoItem], String?) {
        let subs = Array(AppStore.shared.subs.prefix(40))
        var all: [VideoItem] = []
        await withTaskGroup(of: [VideoItem].self) { g in
            var it = subs.makeIterator()
            func add() { if let c = it.next() { g.addTask { Array(((try? await InnerTube.shared.channel(c.id))?.page.videos ?? []).prefix(6)).map { var v = $0; if v.channelId.isEmpty { v.channelId = c.id }; if v.channel.isEmpty { v.channel = c.name }; return v } } } }
            for _ in 0..<8 { add() }
            for await vs in g { all += vs; add() }
        }
        all.sort { relativeAgeSeconds($0.publishedText) < relativeAgeSeconds($1.publishedText) }
        return (all, nil)
    }
}
