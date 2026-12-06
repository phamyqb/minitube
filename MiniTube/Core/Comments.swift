// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import SwiftUI

struct Comment: Identifiable, Equatable {
    var id: String
    var author: String
    var avatar: String?
    var text: String
    var published: String
    var likes: String
    var replyCount: Int
    var repliesToken: String?
    var isReply = false
    var byCreator = false
}

struct CommentSort: Equatable { var title: String; var token: String; var selected: Bool }

struct CommentPage {
    var comments: [Comment] = []
    var next: String?
    var total: String?
    var sorts: [CommentSort] = []
}

/// Reads the answer of the `next` endpoint for comments: thread/reply view-models point (by key) at
/// `commentEntityPayload` mutations in `frameworkUpdates`.
enum CommentParser {
    typealias J = [String: Any]

    static func parse(_ root: J) -> CommentPage {
        var page = CommentPage()
        var payloads: [String: J] = [:]
        let muts = ((root["frameworkUpdates"] as? J)?["entityBatchUpdate"] as? J)?["mutations"] as? [J] ?? []
        for m in muts {
            if let key = m["entityKey"] as? String, let p = (m["payload"] as? J)?["commentEntityPayload"] as? J { payloads[key] = p }
        }

        func make(_ vm: J, repliesToken: String?, reply: Bool) -> Comment? {
            guard let key = vm["commentKey"] as? String, let p = payloads[key] else { return nil }
            let props = p["properties"] as? J ?? [:]
            let author = p["author"] as? J ?? [:]
            let tb = p["toolbar"] as? J ?? [:]
            let text = ((props["content"] as? J)?["content"] as? String) ?? ""
            guard !text.isEmpty else { return nil }
            let id = (props["commentId"] as? String) ?? (vm["commentId"] as? String) ?? key
            var av = author["avatarThumbnailUrl"] as? String
            if let a = av, !a.hasPrefix("https://") { av = nil }
            return Comment(id: id, author: author["displayName"] as? String ?? "",
                           avatar: av, text: text,
                           published: props["publishedTime"] as? String ?? "",
                           likes: tb["likeCountNotliked"] as? String ?? "",
                           replyCount: Int((tb["replyCount"] as? String ?? "").filter(\.isNumber)) ?? 0,
                           repliesToken: repliesToken, isReply: reply, byCreator: author["isCreator"] as? Bool ?? false)
        }

        func token(_ c: J) -> String? {
            (Parser.dig(c, ["continuationEndpoint", "continuationCommand", "token"]) as? String)
                ?? (Parser.dig(c, ["button", "buttonRenderer", "command", "continuationCommand", "token"]) as? String)
        }

        let eps = root["onResponseReceivedEndpoints"] as? [J] ?? []
        for e in eps {
            guard let action = (e["reloadContinuationItemsCommand"] ?? e["appendContinuationItemsAction"]) as? J,
                  let items = action["continuationItems"] as? [J] else { continue }
            for it in items {
                if let h = it["commentsHeaderRenderer"] as? J {
                    if let runs = (h["countText"] as? J)?["runs"] as? [J], let t = runs.first?["text"] as? String { page.total = t }
                    for s in ((Parser.dig(h, ["sortMenu", "sortFilterSubMenuRenderer", "subMenuItems"]) as? [J]) ?? []) {
                        if let title = s["title"] as? String, let t = Parser.dig(s, ["serviceEndpoint", "continuationCommand", "token"]) as? String {
                            page.sorts.append(CommentSort(title: title, token: t, selected: s["selected"] as? Bool ?? false))
                        }
                    }
                } else if let th = it["commentThreadRenderer"] as? J {
                    guard let vm = Parser.dig(th, ["commentViewModel", "commentViewModel"]) as? J else { continue }
                    var rt: String?
                    if let cs = Parser.dig(th, ["replies", "commentRepliesRenderer", "contents"]) as? [J] {
                        for c in cs { if let r = c["continuationItemRenderer"] as? J, let t = token(r) { rt = t } }
                    }
                    if let c = make(vm, repliesToken: rt, reply: false) { page.comments.append(c) }
                } else if let vm = it["commentViewModel"] as? J {
                    if let c = make(vm, repliesToken: nil, reply: true) { page.comments.append(c) }
                } else if let c = it["continuationItemRenderer"] as? J, let t = token(c) {
                    page.next = t
                }
            }
        }
        var seen = Set<String>()
        page.comments = page.comments.filter { seen.insert($0.id).inserted }
        return page
    }
}

extension InnerTube {
    /// first page of comments of a video (nil token = comments are turned off)
    func commentsStart(_ videoId: String) async throws -> String? {
        let r = try await webCall("next", ["videoId": videoId])
        let contents = (Parser.dig(r, ["contents", "twoColumnWatchNextResults", "results", "results", "contents"]) as? [[String: Any]]) ?? []
        for c in contents {
            guard let sec = c["itemSectionRenderer"] as? [String: Any], sec["sectionIdentifier"] as? String == "comment-item-section" else { continue }
            for x in (sec["contents"] as? [[String: Any]]) ?? [] {
                if let cr = x["continuationItemRenderer"] as? [String: Any],
                   let t = Parser.dig(cr, ["continuationEndpoint", "continuationCommand", "token"]) as? String { return t }
            }
        }
        return nil
    }

    func comments(_ token: String) async throws -> CommentPage {
        CommentParser.parse(try await webCall("next", ["continuation": token]))
    }
}

// MARK: - model + sheet
@MainActor
final class CommentsModel: ObservableObject {
    @Published var items: [Comment] = []
    @Published var total: String?
    @Published var sorts: [CommentSort] = []
    @Published var loading = false
    @Published var error: String?
    @Published var disabled = false
    @Published var replies: [String: [Comment]] = [:]
    @Published var replyLoading: Set<String> = []
    private var replyNext: [String: String] = [:]
    private var next: String?
    private var started = false
    private let videoId: String
    init(videoId: String) { self.videoId = videoId }

    func start() async {
        guard !started else { return }
        started = true
        loading = true; defer { loading = false }
        do {
            guard let t = try await InnerTube.shared.commentsStart(videoId) else { disabled = true; return }
            try await load(t, replace: true)
        } catch { self.error = error.localizedDescription; started = false }
    }

    func pick(_ s: CommentSort) async {
        guard !s.selected else { return }
        loading = true; defer { loading = false }
        do { try await load(s.token, replace: true) } catch { self.error = error.localizedDescription }
    }

    func loadMore(after c: Comment) async {
        guard !loading, let n = next, items.suffix(3).contains(where: { $0.id == c.id }) else { return }
        loading = true; defer { loading = false }
        do { try await load(n, replace: false) } catch { next = nil }
    }

    private func load(_ token: String, replace: Bool) async throws {
        let p = try await InnerTube.shared.comments(token)
        error = nil
        if replace { items = []; next = nil }
        let have = Set(items.map(\.id))
        items += p.comments.filter { !have.contains($0.id) }
        next = p.next
        if let t = p.total { total = t }
        if !p.sorts.isEmpty { sorts = p.sorts }
        if items.isEmpty && replace { error = L("Chưa có bình luận nào") }
    }

    func toggleReplies(_ c: Comment) async {
        if replies[c.id] != nil { collapse(c) } else { await loadReplies(c) }
    }
    func loadReplies(_ c: Comment) async {
        guard let t = replyNext[c.id] ?? c.repliesToken, !replyLoading.contains(c.id) else { return }
        replyLoading.insert(c.id); defer { replyLoading.remove(c.id) }
        if let p = try? await InnerTube.shared.comments(t) {
            replies[c.id, default: []] += p.comments
            replyNext[c.id] = p.next
        }
    }
    func hasMoreReplies(_ c: Comment) -> Bool { replyNext[c.id] != nil }
    func collapse(_ c: Comment) { replies[c.id] = nil; replyNext[c.id] = nil }
}

struct CommentsSheet: View {
    @StateObject private var model: CommentsModel
    @Environment(\.dismiss) private var dismiss
    init(videoId: String) { _model = StateObject(wrappedValue: CommentsModel(videoId: videoId)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(model.items) { c in
                        CommentRow(comment: c, model: model)
                            .task { await model.loadMore(after: c) }
                    }
                    if model.loading { ProgressView().frame(maxWidth: .infinity).padding() }
                    else if model.disabled { EmptyState(icon: "bubble.left.and.exclamationmark.bubble.right", text: L("Bình luận đã bị tắt cho video này")) }
                    else if let e = model.error, model.items.isEmpty { EmptyState(icon: "bubble.left", text: e) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
            }
            .navigationTitle(L("Bình luận") + (model.total.map { " · \($0)" } ?? "")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(L("Xong")) { dismiss() } }
                if model.sorts.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            ForEach(model.sorts, id: \.token) { s in
                                Button { Task { await model.pick(s) } } label: { Label(s.title, systemImage: s.selected ? "checkmark" : "") }
                            }
                        } label: { Label(L("Sắp xếp"), systemImage: "arrow.up.arrow.down") }
                    }
                }
            }
            .task { await model.start() }
        }
        .presentationDetents([.medium, .large])
    }
}

struct CommentRow: View {
    let comment: Comment
    @ObservedObject var model: CommentsModel
    @State private var expanded = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Avatar(url: comment.avatar, name: comment.author.trimmingCharacters(in: CharacterSet(charactersIn: "@")), size: comment.isReply ? 24 : 34)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(comment.author).font(.caption.weight(.semibold)).lineLimit(1)
                        .padding(.horizontal, comment.byCreator ? 6 : 0).background(comment.byCreator ? Color.gray.opacity(0.25) : .clear, in: Capsule())
                    Text(comment.published).font(.caption2).foregroundStyle(.secondary)
                }
                Text(comment.text).font(.subheadline).lineLimit(expanded ? nil : 6).textSelection(.enabled)
                    .onTapGesture { expanded.toggle() }
                HStack(spacing: 16) {
                    if !comment.likes.isEmpty { Label(comment.likes, systemImage: "hand.thumbsup").font(.caption).foregroundStyle(.secondary) }
                    if comment.replyCount > 0 && comment.repliesToken != nil {
                        Button { Task { await model.toggleReplies(comment) } } label: {
                            let open = model.replies[comment.id] != nil
                            Label("\(comment.replyCount) \(L("phản hồi"))", systemImage: open ? "chevron.up" : "chevron.down").font(.caption.weight(.semibold))
                        }
                    }
                }
                if let rs = model.replies[comment.id] {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(rs) { CommentRow(comment: $0, model: model) }
                        if model.hasMoreReplies(comment) {
                            Button(L("Hiện thêm phản hồi")) { Task { await model.loadReplies(comment) } }.font(.caption.weight(.semibold))
                        }
                        Button(L("Ẩn phản hồi")) { model.collapse(comment) }.font(.caption).foregroundStyle(.secondary)
                    }.padding(.top, 6)
                } else if model.replyLoading.contains(comment.id) { ProgressView().controlSize(.small) }
            }
            Spacer(minLength: 0)
        }
    }
}
