// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI
import AVKit

// MARK: - video layer (own AVPlayerLayer so we control PiP and gestures)
final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let model: PlayerModel
    func makeUIView(context: Context) -> PlayerLayerUIView {
        let v = PlayerLayerUIView()
        v.backgroundColor = .black
        v.playerLayer.player = model.player
        v.playerLayer.videoGravity = .resizeAspect
        model.attach(v.playerLayer)
        return v
    }
    func updateUIView(_ v: PlayerLayerUIView, context: Context) {}
}

// MARK: - slim seek bar (thin track, small thumb that grows while dragging)
struct SeekBar: View {
    let value: Double
    let range: ClosedRange<Double>
    var onChange: (Double) -> Void
    var onEnd: (Double) -> Void
    @State private var dragging = false
    @State private var last = 0.0

    var body: some View {
        GeometryReader { g in
            let span = max(0.001, range.upperBound - range.lowerBound)
            let frac = min(1, max(0, (value - range.lowerBound) / span))
            let h: CGFloat = dragging ? 5 : 3
            let d: CGFloat = dragging ? 15 : 10
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.3)).frame(height: h)
                Capsule().fill(.red).frame(width: g.size.width * frac, height: h)
                Circle().fill(.red).frame(width: d, height: d).offset(x: g.size.width * frac - d / 2)
            }
            .frame(height: 28)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    dragging = true
                    last = range.lowerBound + span * min(1, max(0, v.location.x / max(1, g.size.width)))
                    onChange(last)
                }
                .onEnded { _ in dragging = false; onEnd(last) })
            .animation(.easeOut(duration: 0.12), value: dragging)
        }
        .frame(height: 28)
    }
}

// MARK: - controls drawn on top of the video
struct PlayerControls: View {
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var store: AppStore
    let fullscreen: Bool
    var onMinimize: () -> Void
    /// Distance from the top/status bar and the side edges (notch) for the toolbar.
    let topPadding: CGFloat
    let sidePadding: CGFloat
    @State private var visible = true
    @State private var scrubbing = false
    @State private var scrub = 0.0
    @State private var hideTask: Task<Void, Never>?

    private var duration: Double { Double(player.info?.duration ?? player.video?.duration ?? 0) }
    private var live: Bool { player.info?.live ?? false }
    private var canSeek: Bool { !live || player.liveRange != nil }

    var body: some View {
        ZStack {
            // tap zones: single tap toggles controls, double tap skips 10 s
            HStack(spacing: 0) {
                zone(-10); zone(10)
            }
            if visible || !player.isPlaying {
                Color.black.opacity(0.35).allowsHitTesting(false)
                controls.transition(.opacity)
            }
            if player.buffering { ProgressView().tint(.white).scaleEffect(1.4) }
        }
        .animation(.easeInOut(duration: 0.2), value: visible)
        .onChange(of: player.isPlaying) { _, _ in poke() }
        .onAppear { poke() }
    }

    private func zone(_ d: Double) -> some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture(count: 2) { player.skip(d); poke(true) }
            .onTapGesture { visible.toggle(); if visible { poke() } }
    }

    private func poke(_ show: Bool = false) {
        if show { visible = true }
        hideTask?.cancel()
        guard player.isPlaying else { return }
        hideTask = Task { try? await Task.sleep(nanoseconds: 3_500_000_000); if !Task.isCancelled && !scrubbing { visible = false } }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button(action: onMinimize) { icon("chevron.down") }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 10) {
                    HStack(spacing: 10) {
                        if fullscreen && player.chatToken != nil {
                            Button { player.chatOpen.toggle() } label: { icon(player.chatOpen ? "bubble.left.and.bubble.right.fill" : "bubble.left.and.bubble.right") }
                        }
                        if store.settings.pip { Button { player.togglePiP() } label: { icon(player.pip ? "pip.exit" : "pip.enter") } }
                        gear
                    }
                    // Lock sits directly under the trailing toolbar row (chat / PiP / quality).
                    Button {
                        player.setLocked(true)
                        visible = false
                        hideTask?.cancel()
                    } label: { icon("lock.open") }
                        .accessibilityLabel(L("Khóa điều khiển"))
                        .accessibilityIdentifier("player.lock")
                }
            }
            Spacer()
            HStack(spacing: 34) {
                Button { player.skip(-10); poke() } label: { Image(systemName: "gobackward.10").font(.system(size: 22)) }
                Button { player.togglePlay(); poke() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 32)) }
                Button { player.skip(10); poke() } label: { Image(systemName: "goforward.10").font(.system(size: 22)) }
            }
            .opacity(canSeek ? 1 : 0).allowsHitTesting(canSeek)
            Spacer()
            bottom
        }
        .foregroundStyle(.white)
        .padding(.top, topPadding)
        .padding(.horizontal, sidePadding)
        .padding(.bottom, 8)
    }

    private func icon(_ n: String) -> some View { Image(systemName: n).font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }

    private var gear: some View {
        Menu {
            Menu(L("Chất lượng")) {
                Picker(L("Chất lượng"), selection: Binding(get: { player.quality }, set: { player.setQuality($0) })) {
                    Text(L("Tự động")).tag(0)
                    ForEach(player.heights, id: \.self) { Text("\($0)p").tag($0) }
                }
            }
            Menu(L("Tốc độ")) {
                Picker(L("Tốc độ"), selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { Text($0 == 1 ? L("Bình thường") : rateLabel($0)).tag($0) }
                }
            }
            if !player.subs.isEmpty {
                Menu(L("Phụ đề")) {
                    Picker(L("Phụ đề"), selection: Binding(get: { player.subId }, set: { player.selectSub($0) })) {
                        Text(L("Tắt")).tag("off")
                        ForEach(player.subs) { Text($0.name).tag($0.id) }
                    }
                }
            }
        } label: { icon("gearshape.fill") }
    }

    private var bottom: some View {
        VStack(spacing: 0) {
            if !live && duration > 0 {
                HStack(spacing: 8) {
                    Text(formatDuration(Int(scrubbing ? scrub : player.current))).font(.caption2.monospacedDigit())
                    SeekBar(value: scrubbing ? scrub : min(player.current, duration), range: 0...duration,
                            onChange: { scrubbing = true; scrub = $0; hideTask?.cancel() },
                            onEnd: { player.seek($0); scrubbing = false; poke() })
                    Text(formatDuration(Int(duration))).font(.caption2.monospacedDigit())
                }
            } else if live, let r = player.liveRange {
                let behind = scrubbing ? max(0, r.upperBound - scrub) : player.behindLive
                HStack(spacing: 8) {
                    SeekBar(value: scrubbing ? scrub : min(max(player.current, r.lowerBound), r.upperBound), range: r,
                            onChange: { scrubbing = true; scrub = $0; hideTask?.cancel() },
                            onEnd: { player.seek($0); scrubbing = false; poke() })
                    Text(behind > 10 ? "-" + formatDuration(Int(behind)) : "").font(.caption2.monospacedDigit())
                    Button { player.goLive(); poke() } label: {
                        Label(L("TRỰC TIẾP"), systemImage: "dot.radiowaves.left.and.right").font(.caption.weight(.bold))
                            .foregroundStyle(behind > 10 ? .white : .red)
                    }
                }
            } else if live {
                HStack { Label(L("TRỰC TIẾP"), systemImage: "dot.radiowaves.left.and.right").font(.caption.weight(.bold)).foregroundStyle(.red); Spacer() }
            }
            HStack { Spacer(); Button { player.toggleFullscreen() } label: { icon(fullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") } }
        }
    }
}

// MARK: - YouTube-style expandable player (drag down = mini, drag up = full)
struct ExpandablePlayer: View {
    let size: CGSize          // full screen size (including safe areas)
    let insets: EdgeInsets
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var kids: KidsManager
    @EnvironmentObject var downloads: DownloadManager
    @Environment(\.verticalSizeClass) private var vsc
    @State private var drag = CGSize.zero
    @State private var picker = false

    static let miniH: CGFloat = 64
    private var landscape: Bool { vsc == .compact }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// iPhone: fullscreen = landscape. iPad: fullscreen is its own state (the layout stays the same orientation).
    private var isFull: Bool { isPad ? player.padFull : landscape }

    private var tabBarHeight: CGFloat {
        if isPad { if #available(iOS 18, *) { return 0 } else { return 49 } }     // iPadOS 18+: tab bar is at the top
        return landscape ? 44 : 58
    }

    var body: some View {
        let W = size.width, H = size.height
        let top = (landscape && !isPad) ? 0 : insets.top
        let tabH = tabBarHeight + insets.bottom
        // iPad landscape: video + details on the left, "Tiếp theo" on the right
        let wide = isPad && W > H && W >= 900
        let expW = wide ? (W * 0.64).rounded() : W
        let miniH = Self.miniH
        let travel = max(1, H - miniH - tabH)
        let expanded = player.presented
        let off = min(max((expanded ? 0 : travel) + drag.height, 0), travel)
        let p = off / travel
        let full = isFull && expanded && p < 0.01
        let lerp = { (a: CGFloat, b: CGFloat) -> CGFloat in a + (b - a) * p }
        let chatW: CGFloat = (full && player.chatOpen && player.chatToken != nil) ? max(260, min(360, W * 0.34)) : 0
        let surfW = full ? W - chatW : lerp(expW, miniH * 16 / 9)
        let surfH = full ? H : surfW * 9 / 16
        let surfY = full ? 0 : lerp(top, 0)
        let containerH = max(miniH, H - off - p * tabH)
        let miniX = surfW + 10
        // Toolbar keeps clear of the status bar/notch; when fullscreen the video starts at the screen edge.
        let topPad: CGFloat = full ? max(14, insets.top + 8) : 14
        let sidePad: CGFloat = full ? max(14, max(insets.leading, insets.trailing) + 8) : 14

        ZStack(alignment: .topLeading) {
            Color(.systemBackground)
            Rectangle().fill(.black).frame(width: expW, height: surfY).opacity(1 - p)

            // video + controls
            ZStack {
                PlayerLayerView(model: player)
                stateOverlay
                if !player.locked && p < 0.05 && player.state == .ready {
                    PlayerControls(fullscreen: full, onMinimize: minimize, topPadding: topPad, sidePadding: sidePad)
                        .environmentObject(player).environmentObject(store)
                } else if p >= 0.05 && !player.locked {
                    Color.clear.contentShape(Rectangle()).onTapGesture { expand() }
                }
                if player.locked { unlockButton(topPad: topPad, sidePad: sidePad) }
                if kids.eyeBreak && p < 0.5 { EyeBreakView().environmentObject(kids) }
                if let t = player.toast, p < 0.5 {
                    VStack { Spacer(); Text(t).font(.footnote).padding(.horizontal, 12).padding(.vertical, 6).background(.black.opacity(0.75), in: Capsule()).foregroundStyle(.white).padding(.bottom, 56) }
                }
            }
            .frame(width: surfW, height: surfH)
            .clipped()
            .offset(y: surfY)
            .gesture(player.locked ? nil : (expanded ? expandedDrag : nil))

            // below-video details (fade out while collapsing)
            if !full {
                PlayerDetails(picker: $picker, showRelated: !wide)
                    .frame(width: expW, height: max(0, H - top - expW * 9 / 16), alignment: .top)
                    .offset(y: surfY + surfH)
                    .opacity(max(0, 1 - p * 3))
                    .allowsHitTesting(p < 0.2)
                if wide {
                    PlayerRelatedColumn()
                        .frame(width: W - expW, height: max(0, H - top), alignment: .top)
                        .offset(x: expW, y: top)
                        .opacity(max(0, 1 - p * 3))
                        .allowsHitTesting(!player.locked && p < 0.2)
                }
            }

            if chatW > 0 {
                LiveChatPanel(insets: insets).frame(width: chatW, height: H).offset(x: W - chatW)
                    .allowsHitTesting(!player.locked)
            }

            // mini bar content
            if p > 0.4 { miniRow(width: W - miniX - 8).frame(height: miniH).offset(x: miniX).opacity(Double(max(0, (p - 0.5) / 0.5))) }
        }
        .frame(width: W, height: containerH, alignment: .topLeading)
        .clipped()
        .contentShape(Rectangle())
        .offset(x: expanded ? 0 : drag.width, y: off)
        .gesture(player.locked ? nil : (expanded ? nil : miniDrag))
        .shadow(color: .black.opacity(p > 0.5 ? 0.2 : 0), radius: 6, y: -1)
        .sheet(item: $player.channelSheet) { c in NavigationStack { ChannelView(channel: c) }.environmentObject(player).environmentObject(store).environmentObject(kids).environmentObject(downloads) }
        .sheet(isPresented: $picker) { if let v = player.video { PlaylistPicker(video: v) } }
    }

    // MARK: gestures
    private var expandedDrag: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .global)
            .onChanged { v in
                // fullscreen: no visual drag, the swipe only decides on release
                if !isFull && abs(v.translation.height) > abs(v.translation.width) { drag = CGSize(width: 0, height: max(0, v.translation.height)) }
            }
            .onEnded { v in
                let up = v.translation.height < -60 || v.predictedEndTranslation.height < -180
                let down = v.translation.height > 110 || v.predictedEndTranslation.height > 260
                if isFull {
                    if down { player.setFullscreen(false) }              // YouTube: swipe down leaves fullscreen first
                } else if up && abs(v.translation.height) > abs(v.translation.width) {
                    withAnimation(.spring(duration: 0.3)) { drag = .zero }
                    player.setFullscreen(true)
                } else if down { minimize() } else { withAnimation(.spring(duration: 0.3)) { drag = .zero } }
            }
    }

    private var miniDrag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { v in
                if abs(v.translation.width) > abs(v.translation.height) { drag = CGSize(width: v.translation.width, height: 0) }
                else { drag = CGSize(width: 0, height: min(0, v.translation.height)) }
            }
            .onEnded { v in
                if v.translation.height < -50 || v.predictedEndTranslation.height < -160 { expand() }
                else if abs(v.translation.width) > 110 || abs(v.predictedEndTranslation.width) > 260 { close() }
                else if abs(v.translation.width) < 6 && abs(v.translation.height) < 6 { expand() }
                else { withAnimation(.spring(duration: 0.3)) { drag = .zero } }
            }
    }

    private func minimize() {
        guard !player.locked else { return }
        player.padFull = false
        withAnimation(.spring(duration: 0.35)) { player.presented = false; drag = .zero }
    }
    private func expand() {
        guard !player.locked else { return }
        PlayerModel.dismissKeyboard()      // e.g. Search keyboard must not stay over playback
        withAnimation(.spring(duration: 0.35)) { player.presented = true; drag = .zero }
    }
    private func close() { withAnimation(.easeOut(duration: 0.2)) { drag = .zero }; player.stop() }

    /// The only control that stays active while the player is locked.
    /// Transparent so it does not distract; the visible lock/unlock lives in the quick actions below the video.
    private func unlockButton(topPad: CGFloat, sidePad: CGFloat) -> some View {
        Button { player.setLocked(false) } label: {
            Image(systemName: "lock.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white.opacity(0.22))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(L("Mở khóa"))
        .accessibilityIdentifier("player.unlock")
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.top, topPad + 54)      // same slot as the lock button, just under the toolbar row
        .padding(.horizontal, sidePad)
    }

    // MARK: pieces
    @ViewBuilder private var stateOverlay: some View {
        switch player.state {
        case .idle, .loading: ProgressView().tint(.white)
        case .ready: EmptyView()
        case .failed(let m): message("exclamationmark.triangle", m, retry: true)
        case .blocked(let m): message("hand.raised.fill", m, retry: false)
        case .locked: message("moon.zzz.fill", L("Đã hết giờ xem hôm nay"), retry: false)
        }
    }

    private func message(_ icon: String, _ text: String, retry: Bool) -> some View {
        ZStack {
            Color.black
            VStack(spacing: 10) {
                Image(systemName: icon).font(.largeTitle)
                Text(text).font(.footnote).multilineTextAlignment(.center).padding(.horizontal)
                if retry, let v = player.video { Button(L("Thử lại")) { player.play(v) }.buttonStyle(.borderedProminent) }
            }.foregroundStyle(.white)
            VStack { HStack { Button { minimize() } label: { Image(systemName: "chevron.down").padding(14).foregroundStyle(.white) }; Spacer() }; Spacer() }
        }
    }

    private func miniRow(width: CGFloat) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text((player.info?.title.isEmpty == false ? player.info?.title : player.video?.title) ?? "").font(.footnote.weight(.semibold)).lineLimit(1)
                Text(player.video?.channel ?? "").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button { player.togglePlay() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 36, height: 44) }
            Button { close() } label: { Image(systemName: "xmark").font(.body).frame(width: 36, height: 44) }
        }
        .foregroundStyle(.primary)
        .frame(width: max(0, width))
    }
}

/// Everything under the video. Its own view (inputs don't change while dragging), so SwiftUI does not rebuild the list on every drag frame.
struct PlayerDetails: View {
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var downloads: DownloadManager
    @EnvironmentObject var kids: KidsManager
    @Binding var picker: Bool
    var showRelated = true
    @State private var showDesc = false
    @State private var showComments = false
    @State private var showChat = false
    @State private var showLyrics = false

    var body: some View { details }

    @ViewBuilder private var details: some View {
        if let v = player.video {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(player.info?.title.isEmpty == false ? player.info!.title : v.title).font(.headline)
                        Text([v.viewsText, v.publishedText].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    }
                    .allowsHitTesting(!player.locked)
                    channelRow(v).allowsHitTesting(!player.locked)
                    actions(v)
                    if !kids.cfg.enabled { chatRow.allowsHitTesting(!player.locked); commentsRow(v).allowsHitTesting(!player.locked) }
                    if let ch = player.info?.chapters, !ch.isEmpty { chapters(ch).allowsHitTesting(!player.locked) }
                    if let d = player.info?.description, !d.isEmpty {
                        DisclosureGroup(isExpanded: $showDesc) { Text(d).font(.footnote).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                            label: { Text(L("Mô tả")).foregroundStyle(.primary) }
                            .allowsHitTesting(!player.locked)
                    }
                    Toggle(L("Tự phát video tiếp theo"), isOn: $store.settings.autoplay).font(.subheadline).allowsHitTesting(!player.locked)
                    if showRelated && !player.related.isEmpty {
                        Text(L("Tiếp theo")).font(.headline).padding(.top, 4)
                        VStack(spacing: 12) { ForEach(player.related) { VideoRow(video: $0) } }
                            .allowsHitTesting(!player.locked)
                    }
                }
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 40)
            }
            .scrollDisabled(player.locked)
            .sheet(isPresented: $showComments) { if let id = player.video?.id { CommentsSheet(videoId: id) } }
            .sheet(isPresented: $showLyrics) { KaraokeLyricsView().environmentObject(player) }
            .sheet(isPresented: $showChat) { if let t = player.chatToken { LiveChatSheet(token: t).environmentObject(player) } }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(.systemBackground))
        }
    }

    @ViewBuilder private var chatRow: some View {
        if player.chatToken != nil {
            Button { showChat = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "bubble.left.and.bubble.right.fill").foregroundStyle(.red)
                    Text(L("Chat trực tiếp")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
                }
                .padding(12).background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.primary)
            }.buttonStyle(.plain)
        }
    }

    private func commentsRow(_ v: VideoItem) -> some View {
        Button { showComments = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "text.bubble")
                Text(L("Bình luận")).font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(12).background(Color.gray.opacity(0.14), in: RoundedRectangle(cornerRadius: 12)).foregroundStyle(.primary)
        }.buttonStyle(.plain)
    }

    private func channelRow(_ v: VideoItem) -> some View {
        let id = v.channelId.isEmpty ? (player.info?.channelId ?? "") : v.channelId
        let name = v.channel.isEmpty ? (player.info?.channel ?? "") : v.channel
        let ch = ChannelItem(id: id, name: name, avatar: store.subs.first { $0.id == id }?.avatar)
        return HStack {
            if !id.isEmpty {
                Button { player.channelSheet = ch } label: {
                    HStack(spacing: 10) { Avatar(url: ch.avatar, name: name, size: 36); Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1) }
                }.buttonStyle(.plain)
                Spacer()
                Button { store.toggleSub(ch) } label: {
                    Text(store.isSub(id) ? L("Đã đăng ký") : L("Đăng ký")).font(.footnote.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 7)
                        .background(store.isSub(id) ? Color.gray.opacity(0.25) : Color.primary, in: Capsule())
                        .foregroundStyle(store.isSub(id) ? Color.primary : Color(.systemBackground))
                }
            }
        }
    }

    private func actions(_ v: VideoItem) -> some View {
        let locked = player.locked
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // Always available, even while locked: the visible lock/unlock control under the video.
                Button { player.setLocked(!locked) } label: {
                    chip(locked ? "lock.open" : "lock", locked ? L("Mở khóa") : L("Khóa điều khiển"))
                }
                .accessibilityIdentifier("player.lockToggle")
                if !v.live { Button { showLyrics = true } label: { chip("text.quote", L("Lời bài hát")) }.disabled(locked).accessibilityIdentifier("player.lyrics") }
                if store.settings.pip { Button { player.togglePiP() } label: { chip("pip.enter", L("Hình trong hình")) }.disabled(locked) }
                Menu {
                    Picker(L("Chất lượng"), selection: Binding(get: { player.quality }, set: { player.setQuality($0) })) {
                        Text(L("Tự động")).tag(0)
                        ForEach(player.heights, id: \.self) { Text("\($0)p").tag($0) }
                    }
                } label: { chip("slider.horizontal.3", player.quality == 0 ? L("Tự động") : "\(player.quality)p") }
                .disabled(player.heights.isEmpty || locked)

                Menu {
                    Picker(L("Tốc độ"), selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                        ForEach([0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0], id: \.self) { Text($0 == 1 ? L("Bình thường") : rateLabel($0)).tag($0) }
                    }
                } label: { chip("speedometer", rateLabel(player.rate)) }
                .disabled(locked)

                Menu {
                    Picker(L("Phụ đề"), selection: Binding(get: { player.subId }, set: { player.selectSub($0) })) {
                        Text(L("Tắt")).tag("off")
                        ForEach(player.subs) { Text($0.name).tag($0.id) }
                    }
                } label: { chip("captions.bubble", player.subId == "off" ? L("Phụ đề") : (player.subs.first { $0.id == player.subId }?.name ?? L("Phụ đề"))) }
                .disabled(player.subs.isEmpty || locked)

                Button { picker = true } label: { chip("text.badge.plus", L("Lưu")) }.disabled(locked)

                if !v.live {
                    let done = downloads.isDownloaded(v.id)
                    Button { if !done { downloads.start(v) } } label: {
                        chip(done ? "checkmark.circle.fill" : "arrow.down.circle",
                             done ? L("Đã tải") : (downloads.progress[v.id].map { "\(Int($0 * 100))%" } ?? L("Tải về")))
                    }.disabled(locked)
                }
                Menu {
                    Button(L("Tắt hẹn giờ")) { player.setSleep(minutes: nil) }
                    ForEach([10, 20, 30, 45, 60], id: \.self) { m in Button("\(m) \(L("phút"))") { player.setSleep(minutes: m) } }
                } label: { chip("moon.zzz", player.sleepAt == nil ? L("Hẹn giờ") : L("Đang hẹn")) }
                .disabled(locked)

                ShareLink(item: v.shareURL) { chip("square.and.arrow.up", L("Chia sẻ")) }.disabled(locked)
            }
        }
    }

    private func chip(_ icon: String, _ text: String) -> some View {
        Label(text, systemImage: icon).font(.footnote.weight(.medium)).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color.gray.opacity(0.18), in: Capsule()).foregroundStyle(.primary)
    }

    private func chapters(_ ch: [Chapter]) -> some View {
        DisclosureGroup(L("Chương") + " (\(ch.count))") {
            VStack(spacing: 0) {
                ForEach(ch) { c in
                    Button { player.seek(c.start) } label: {
                        HStack { Text(formatDuration(Int(c.start))).font(.caption2.monospacedDigit()).foregroundStyle(.tint).frame(width: 52, alignment: .leading)
                            Text(c.title).font(.footnote).foregroundStyle(player.currentChapter()?.id == c.id ? Color.accentColor : .primary); Spacer() }
                            .padding(.vertical, 6)
                    }
                }
            }
        }
    }
}

/// right-hand "Tiếp theo" column of the iPad landscape layout
struct PlayerRelatedColumn: View {
    @EnvironmentObject var player: PlayerModel
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(L("Tiếp theo")).font(.headline)
                ForEach(player.related) { VideoRow(video: $0) }
            }
            .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 40)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Color(.systemBackground))
    }
}

struct EyeBreakView: View {
    @EnvironmentObject var kids: KidsManager
    @State private var left = 20
    var body: some View {
        ZStack {
            Color.black.opacity(0.92)
            VStack(spacing: 8) {
                Image(systemName: "eye").font(.system(size: 36))
                Text(L("Nghỉ mắt một chút nhé!")).font(.headline)
                Text(L("Nhìn ra xa trong 20 giây")).font(.footnote)
                Text("\(left)").font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                Button(L("Tiếp tục xem")) { kids.endBreak(); PlayerModel.shared.resume() }.buttonStyle(.borderedProminent).disabled(left > 0)
            }.foregroundStyle(.white)
        }
        .onAppear { left = 20 }
        .task(id: kids.eyeBreak) { while left > 0 { try? await Task.sleep(nanoseconds: 1_000_000_000); left -= 1 } }
    }
}

/// leaves room above the tab bar for the mini player
struct MiniInset: ViewModifier {
    @EnvironmentObject var player: PlayerModel
    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            Color.clear.frame(height: player.video != nil && !player.presented ? ExpandablePlayer.miniH : 0)
        }
    }
}
extension View { func miniInset() -> some View { modifier(MiniInset()) } }
