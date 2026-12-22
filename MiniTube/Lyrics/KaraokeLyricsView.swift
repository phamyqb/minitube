// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI

/// Full-screen synchronized (karaoke) lyrics for the video being played.
struct KaraokeLyricsView: View {
    @EnvironmentObject var player: PlayerModel
    @ObservedObject private var lyrics = LyricsStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showManual = false
    @State private var followActive = true

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.10, green: 0.09, blue: 0.20), Color(red: 0.03, green: 0.03, blue: 0.08)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 0) {
                header
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .preferredColorScheme(.dark)
        .task(id: player.lyricsVideoInfo) {
            lyrics.attach(player: player)
            if let v = player.lyricsVideoInfo { lyrics.load(v) }
        }
        .sheet(isPresented: $showManual) {
            ManualLyricsSearchSheet(title: lyrics.suggestedTitle, artist: lyrics.suggestedArtist) { t, a in
                if let v = player.lyricsVideoInfo { lyrics.search(v, title: t, artist: a) }
            }
            .presentationDetents([.medium])
        }
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.weight(.semibold)) }
                .accessibilityIdentifier("lyrics.close")
            VStack(alignment: .leading, spacing: 2) {
                Text(lyrics.current?.trackName ?? player.video?.title ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(lyrics.current?.artistName ?? player.video?.channel ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button { showManual = true } label: { Image(systemName: "magnifyingglass").font(.title3) }
                .accessibilityIdentifier("lyrics.search")
            Menu {
                Button { lyrics.setOffset(ms: lyrics.offsetMs - 500) } label: { Label(L("Lời hiện sớm hơn 0,5 giây"), systemImage: "minus.circle") }
                Button { lyrics.setOffset(ms: lyrics.offsetMs + 500) } label: { Label(L("Lời hiện muộn hơn 0,5 giây"), systemImage: "plus.circle") }
                if lyrics.offsetMs != 0 {
                    Button { lyrics.setOffset(ms: 0) } label: { Label(L("Đặt lại độ lệch") + " (\(offsetText))", systemImage: "arrow.counterclockwise") }
                }
                Divider()
                Button { if let v = player.lyricsVideoInfo { lyrics.showAlternatives(v) } } label: { Label(L("Chọn bản lời khác"), systemImage: "list.bullet") }
                Button { showManual = true } label: { Label(L("Tìm thủ công"), systemImage: "magnifyingglass") }
            } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                .disabled(lyrics.phase == .idle || lyrics.phase == .loading)
                .accessibilityIdentifier("lyrics.menu")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20).padding(.vertical, 14)
    }

    private var offsetText: String {
        let s = Double(lyrics.offsetMs) / 1000
        return (s > 0 ? "+" : "") + String(format: "%.1f", s) + "s"
    }

    // MARK: content

    @ViewBuilder private var content: some View {
        switch lyrics.phase {
        case .idle, .loading:
            VStack(spacing: 12) { ProgressView().tint(.white); Text(L("Đang tìm lời bài hát…")).font(.subheadline).foregroundStyle(.secondary) }
        case .loaded:
            loaded
        case .choose:
            ChooseList(choices: lyrics.choices) { lyrics.select($0) } manual: { showManual = true }
        case .empty:
            message(icon: lyrics.looksLikeCompilation ? "music.note.list" : "text.magnifyingglass",
                    text: lyrics.looksLikeCompilation ? L("Video này có vẻ là tuyển tập nhiều bài, không có một bộ lời duy nhất.") : L("Chưa tìm thấy lời bài hát cho video này."),
                    action: (L("Tìm thủ công"), { showManual = true }))
        case .failed(let err):
            message(icon: "wifi.exclamationmark", text: err, action: (L("Thử lại"), { if let v = player.lyricsVideoInfo { lyrics.retry(v) } }))
        }
    }

    @ViewBuilder private var loaded: some View {
        if lyrics.current?.instrumental == true {
            message(icon: "music.quarternote.3", text: L("Bài không lời."), action: nil)
        } else if lyrics.parsed.hasSynced {
            syncedList
        } else if !lyrics.parsed.plainLines.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("Chỉ có lời, chưa có thời gian để chạy theo bài.")).font(.caption).foregroundStyle(.secondary)
                    ForEach(Array(lyrics.parsed.plainLines.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(24)
            }
        } else {
            message(icon: "text.magnifyingglass", text: L("Chưa tìm thấy lời bài hát cho video này."), action: (L("Tìm thủ công"), { showManual = true }))
        }
    }

    private var syncedList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    Color.clear.frame(height: 80)
                    ForEach(lyrics.parsed.lines) { line in
                        LyricLineRow(line: line, sync: lyrics.sync)
                            .id(line.id)
                            .onTapGesture { lyrics.seek(to: line); followActive = true }
                    }
                    Color.clear.frame(height: 240)
                }
                .padding(.horizontal, 24)
            }
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in followActive = false })
            .onChange(of: lyrics.sync.activeLine) { _, idx in
                guard followActive, let idx, lyrics.parsed.lines.indices.contains(idx) else { return }
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(lyrics.parsed.lines[idx].id, anchor: .center) }
            }
            .overlay(alignment: .bottom) {
                if !followActive {
                    Button {
                        followActive = true
                        if let idx = lyrics.sync.activeLine, lyrics.parsed.lines.indices.contains(idx) {
                            withAnimation { proxy.scrollTo(lyrics.parsed.lines[idx].id, anchor: .center) }
                        }
                    } label: { Label(L("Về dòng đang hát"), systemImage: "arrow.down.to.line").font(.footnote.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 9) }
                        .background(.ultraThinMaterial, in: Capsule()).foregroundStyle(.white).padding(.bottom, 24)
                }
            }
        }
    }

    private func message(icon: String, text: String, action: (String, () -> Void)?) -> some View {
        VStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 40)).foregroundStyle(.secondary)
            Text(text).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.85))
            if let action { Button(action.0, action: action.1).buttonStyle(.borderedProminent) }
        }
        .padding(32)
    }
}

/// One lyric line; only the active line observes the playback clock, so scrolling stays cheap.
private struct LyricLineRow: View {
    let line: LyricLine
    let sync: LyricsSynchronizer

    var body: some View {
        // `activeLine` indexes the lines array and ids equal indexes. Only the active row reads the clock (`sync.time`).
        let current = sync.activeLine
        let active = current == line.id
        let past = current.map { line.id < $0 } ?? false
        Group {
            if active, !line.words.isEmpty { Text(wordText(at: sync.time)) }
            else { Text(line.text) }
        }
        .font(.system(size: 28, weight: .bold))
        .foregroundStyle(active ? Color.white : Color.white.opacity(past ? 0.45 : 0.32))
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .scaleEffect(active ? 1.0 : 0.96, anchor: .leading)
        .animation(.easeOut(duration: 0.2), value: active)
        .contentShape(Rectangle())
    }

    private func wordText(at t: Double) -> AttributedString {
        var out = AttributedString()
        for (i, w) in line.words.enumerated() {
            var piece = AttributedString(w.text + (i < line.words.count - 1 ? line.wordSeparator : ""))
            if t >= w.end { piece.foregroundColor = .white }
            else if t >= w.start { piece.foregroundColor = Color(red: 1.0, green: 0.86, blue: 0.35) }
            else { piece.foregroundColor = Color.white.opacity(0.4) }
            out.append(piece)
        }
        return out
    }
}

private struct ChooseList: View {
    let choices: [ScoredCandidate]
    let pick: (LyricsCandidate) -> Void
    let manual: () -> Void

    var body: some View {
        List {
            Section {
                ForEach(choices, id: \.candidate.id) { s in
                    Button { pick(s.candidate) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.candidate.trackName).font(.body.weight(.semibold)).foregroundStyle(.white)
                            Text(subtitle(s)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.06))
                }
            } header: {
                Text(L("Chưa chắc đúng bài nào — hãy chọn bản phù hợp"))
            } footer: {
                Button(L("Không có bản nào đúng? Tìm thủ công"), action: manual).font(.footnote)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func subtitle(_ s: ScoredCandidate) -> String {
        var parts = [s.candidate.artistName]
        if s.candidate.duration > 0 { parts.append(formatDuration(Int(s.candidate.duration))) }
        parts.append(s.candidate.hasWordSync ? L("từng chữ") : (s.candidate.hasSynced ? L("theo dòng") : L("chỉ có lời")))
        if let d = s.durationDelta, s.durationMismatch { parts.append("\(L("lệch")) \(Int(d))s") }
        if s.variantConflict { parts.append(L("khác phiên bản")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct ManualLyricsSearchSheet: View {
    @State var title: String
    @State var artist: String
    let onSearch: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss

    init(title: String, artist: String, onSearch: @escaping (String, String) -> Void) {
        _title = State(initialValue: title)
        _artist = State(initialValue: artist)
        self.onSearch = onSearch
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L("Bài hát này là gì?")) {
                    TextField(L("Tên bài hát"), text: $title).accessibilityIdentifier("lyrics.manual.title")
                    TextField(L("Ca sĩ (không bắt buộc)"), text: $artist).accessibilityIdentifier("lyrics.manual.artist")
                }
                Section { Text(L("Kết quả sẽ được nhớ cho video này.")).font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle(L("Tìm lời thủ công"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Đóng")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Tìm")) { onSearch(title, artist); dismiss() }.disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
