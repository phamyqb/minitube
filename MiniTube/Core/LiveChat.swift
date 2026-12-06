// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    var id: String
    var author: String
    var avatar: String?
    var text: String
    var owner = false
    var moderator = false
    var member = false
    var amount: String?       // Super Chat
}

struct ChatBatch { var messages: [ChatMessage] = []; var next: String?; var delayMs = 3000 }

enum LiveChatParser {
    typealias J = [String: Any]

    static func runs(_ o: Any?) -> String {
        guard let o = o as? J else { return "" }
        if let s = o["simpleText"] as? String { return s }
        var out = ""
        for r in (o["runs"] as? [J]) ?? [] {
            if let t = r["text"] as? String { out += t }
            else if let e = r["emoji"] as? J, (e["isCustomEmoji"] as? Bool) != true, let id = e["emojiId"] as? String { out += id }
        }
        return out
    }

    static func parse(_ root: J) -> ChatBatch {
        var b = ChatBatch()
        let lc = (root["continuationContents"] as? J)?["liveChatContinuation"] as? J ?? [:]
        if let c = (lc["continuations"] as? [J])?.first {
            for k in ["invalidationContinuationData", "timedContinuationData", "reloadContinuationData"] {
                if let d = c[k] as? J, let t = d["continuation"] as? String {
                    b.next = t
                    b.delayMs = min(10_000, max(1_500, d["timeoutMs"] as? Int ?? 3000))
                    break
                }
            }
        }
        for a in (lc["actions"] as? [J]) ?? [] {
            guard let item = (a["addChatItemAction"] as? J)?["item"] as? J else { continue }
            if let r = item["liveChatTextMessageRenderer"] as? J, let m = make(r, paid: false) { b.messages.append(m) }
            else if let r = item["liveChatPaidMessageRenderer"] as? J, let m = make(r, paid: true) { b.messages.append(m) }
        }
        return b
    }

    private static func make(_ r: J, paid: Bool) -> ChatMessage? {
        guard let id = r["id"] as? String else { return nil }
        let text = runs(r["message"])
        let amount = paid ? runs(r["purchaseAmountText"]) : nil
        if text.isEmpty && amount == nil { return nil }
        var m = ChatMessage(id: id, author: runs(r["authorName"]), avatar: nil, text: text, amount: amount)
        if let u = ((r["authorPhoto"] as? J)?["thumbnails"] as? [J])?.first?["url"] as? String, u.hasPrefix("https://") { m.avatar = u }
        for bd in (r["authorBadges"] as? [J]) ?? [] {
            guard let br = bd["liveChatAuthorBadgeRenderer"] as? J else { continue }
            switch (br["icon"] as? J)?["iconType"] as? String {
            case "OWNER": m.owner = true
            case "MODERATOR": m.moderator = true
            default: if br["customThumbnail"] != nil { m.member = true }
            }
        }
        return m
    }
}

extension InnerTube {
    /// first chat continuation of a live video (nil: no chat, or it is a finished stream's replay)
    func liveChatStart(_ videoId: String) async -> String? {
        guard let r = try? await webCall("next", ["videoId": videoId]),
              let lc = Parser.dig(r, ["contents", "twoColumnWatchNextResults", "conversationBar", "liveChatRenderer"]) as? [String: Any],
              (lc["isReplay"] as? Bool) != true,
              let c = (lc["continuations"] as? [[String: Any]])?.first,
              let t = Parser.dig(c, ["reloadContinuationData", "continuation"]) as? String else { return nil }
        return t
    }

    func liveChat(_ token: String) async throws -> ChatBatch {
        LiveChatParser.parse(try await webCall("live_chat/get_live_chat", ["continuation": token]))
    }
}

// MARK: - model + sheet (read-only)
@MainActor
final class LiveChatModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var status: String?
    private var task: Task<Void, Never>?

    func start(token: String) {
        guard task == nil else { return }
        task = Task { [weak self] in
            var cont: String? = token
            var failures = 0
            while let c = cont, !Task.isCancelled {
                do {
                    let b = try await InnerTube.shared.liveChat(c)
                    failures = 0; status = nil
                    self?.append(b.messages)
                    cont = b.next
                    if cont == nil { self?.status = L("Chat đã kết thúc") }
                    try? await Task.sleep(nanoseconds: UInt64(b.delayMs) * 1_000_000)
                } catch {
                    failures += 1
                    if failures > 4 { self?.status = L("Mất kết nối chat"); break }
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                }
            }
        }
    }
    func stop() { task?.cancel(); task = nil }
    func reset() { stop(); messages = []; status = nil }

    private func append(_ new: [ChatMessage]) {
        guard !new.isEmpty else { return }
        let have = Set(messages.suffix(300).map(\.id))
        messages += new.filter { !have.contains($0.id) }
        if messages.count > 300 { messages.removeFirst(messages.count - 300) }
    }
    deinit { task?.cancel() }
}

struct LiveChatSheet: View {
    let token: String
    @EnvironmentObject private var player: PlayerModel
    @Environment(\.dismiss) private var dismiss
    private var model: LiveChatModel { player.chat }
    @State private var autoScroll = true

    var body: some View {
        NavigationStack {
            ChatList(model: model, autoScroll: autoScroll)
            .navigationTitle(L("Chat trực tiếp")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Xong")) { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Toggle(isOn: $autoScroll) { Label(L("Tự cuộn"), systemImage: "arrow.down.to.line") }.toggleStyle(.button)
                }
            }
            .task { model.start(token: token) }
            .onDisappear { model.stop() }
        }
        .presentationDetents([.medium, .large])
    }
}

struct ChatList: View {
    @ObservedObject var model: LiveChatModel
    var autoScroll: Bool
    var compact = false
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: compact ? 6 : 8) {
                    ForEach(model.messages) { m in ChatRow(m: m, compact: compact).id(m.id) }
                    if model.messages.isEmpty && model.status == nil { ProgressView().frame(maxWidth: .infinity).padding() }
                    if let s = model.status { Text(s).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding() }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
            }
            .onChange(of: model.messages.last?.id) { _, id in
                if autoScroll, let id { proxy.scrollTo(id, anchor: .bottom) }
            }
        }
    }
}

/// right-hand chat column used in fullscreen (video shrinks to the left, like YouTube)
struct LiveChatPanel: View {
    @EnvironmentObject private var player: PlayerModel
    let insets: EdgeInsets
    @State private var autoScroll = true
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(L("Chat trực tiếp")).font(.footnote.weight(.semibold))
                Spacer()
                Button { autoScroll.toggle() } label: { Image(systemName: autoScroll ? "arrow.down.to.line.circle.fill" : "arrow.down.to.line.circle").font(.title3) }
                Button { player.chatOpen = false } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
            }
            .padding(.horizontal, 10).padding(.vertical, 8).foregroundStyle(.white)
            Divider().overlay(Color.white.opacity(0.2))
            ChatList(model: player.chat, autoScroll: autoScroll, compact: true)
        }
        .padding(.top, insets.top).padding(.bottom, insets.bottom).padding(.trailing, insets.trailing)
        .background(Color(white: 0.07))
        .environment(\.colorScheme, .dark)
        .task { if let t = player.chatToken { player.chat.start(token: t) } }
        .onDisappear { player.chat.stop() }
    }
}

struct ChatRow: View {
    let m: ChatMessage
    var compact = false
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Avatar(url: m.avatar, name: m.author, size: compact ? 18 : 22)
            VStack(alignment: .leading, spacing: 2) {
                if let a = m.amount {
                    Text(a).font(.caption.weight(.bold)).padding(.horizontal, 8).padding(.vertical, 2).background(.yellow.opacity(0.85), in: Capsule()).foregroundStyle(.black)
                }
                (Text(m.author + "  ").font((compact ? Font.caption2 : Font.caption).weight(.semibold)).foregroundColor(m.owner ? .orange : (m.moderator ? .blue : (m.member ? .green : .secondary)))
                 + Text(m.text).font(compact ? .caption : .subheadline))
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
    }
}
