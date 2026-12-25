// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import AVFoundation
import Combine
import MediaPlayer
import AVKit
import UIKit
import SwiftUI

struct SubOption: Identifiable, Hashable { var id: String; var name: String; var lang: String }

@MainActor
final class PlayerModel: NSObject, ObservableObject {
    static let shared = PlayerModel()
    enum State: Equatable { case idle, loading, ready, failed(String), blocked(String), locked }

    let player = AVPlayer()
    @Published var video: VideoItem? { didSet { if (oldValue == nil) != (video == nil) { updateOrientationLock() } } }
    @Published var info: PlayInfo?
    @Published var state: State = .idle
    @Published var heights: [Int] = []
    @Published var quality = 0              // 0 = auto
    @Published var subs: [SubOption] = []
    @Published var subId = "off"
    @Published var rate = 1.0
    @Published var current = 0.0
    /// seekable (DVR) window of a live stream, in player time; nil when not live or no window
    @Published var liveRange: ClosedRange<Double>?
    /// iPad only: video fills the screen without rotating the device
    @Published var padFull = false
    /// live chat (read-only): token is set when the current video is a live stream that has chat
    @Published var chatToken: String?
    @Published var chatOpen = false
    let chat = LiveChatModel()
    @Published var related: [VideoItem] = []
    @Published var toast: String?
    @Published var sleepAt: Date?
    @Published var pip = false
    @Published var ended = false
    /// Controls are locked: gestures, rotation/fullscreen and the tab bar are ignored; only "unlock" works.
    @Published var locked = false
    @Published var presented = false { didSet { if presented != oldValue { updateOrientationLock() } } }
    @Published var isPlaying = false
    @Published var buffering = false
    @Published var pipPossible = false
    @Published var channelSheet: ChannelItem?
    private weak var layer: AVPlayerLayer?
    private var pipController: AVPictureInPictureController?
    private var pipStarting = false
    private var pipPossibleObs: AnyCancellable?

    var store: AppStore!
    var kids: KidsManager!
    var downloads: DownloadManager!

    private var legible: AVMediaSelectionGroup?
    private var sponsor: [SponsorSegment] = []
    private var timeObs: Any?
    private var cancellables = Set<AnyCancellable>()
    private var loadTask: Task<Void, Never>?
    private var ticks = 0

    func configure(store: AppStore, kids: KidsManager, downloads: DownloadManager) {
        self.store = store; self.kids = kids; self.downloads = downloads
        rate = store.settings.rate
        guard timeObs == nil else { return }
        timeObs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 1), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        }
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
            .receive(on: DispatchQueue.main).sink { [weak self] n in
                MainActor.assumeIsolated { if (n.object as? AVPlayerItem) === self?.player.currentItem { self?.finished() } }
            }.store(in: &cancellables)
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main).sink { [weak self] st in
            MainActor.assumeIsolated { self?.isPlaying = st != .paused; self?.buffering = st == .waitingToPlayAtSpecifiedRate }
        }.store(in: &cancellables)
        store.$settings.map(\.pip).removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] on in
            MainActor.assumeIsolated {
                self?.pipController?.canStartPictureInPictureAutomaticallyFromInline = on
                if !on, self?.pip == true { self?.pipController?.stopPictureInPicture() }
            }
        }.store(in: &cancellables)
        setupRemoteCommands()
    }

    private func setupRemoteCommands() {
        let c = MPRemoteCommandCenter.shared()
        c.nextTrackCommand.isEnabled = true
        c.nextTrackCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.playNext() }; return .success }
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.resume() }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.player.pause() }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.togglePlay() }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            guard let e = e as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            MainActor.assumeIsolated { self?.seek(e.positionTime) }; return .success
        }
        c.skipForwardCommand.preferredIntervals = [10]; c.skipBackwardCommand.preferredIntervals = [10]
        c.skipForwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skip(10) }; return .success }
        c.skipBackwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skip(-10) }; return .success }
    }

    // MARK: loading
    /// Resigns the search field (and any other first responder) so the keyboard does not stay over playback.
    static func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    func open(_ v: VideoItem) { Self.dismissKeyboard(); presented = true; play(v) }

    func play(_ v: VideoItem) {
        loadTask?.cancel()
        saveProgress()
        ended = false
        channelSheet = nil
        video = v; info = nil; heights = []; subs = []; subId = "off"; related = []; sponsor = []; current = 0; legible = nil
        chat.reset(); chatToken = nil; chatOpen = false
        if let reason = blockReason(v) { player.pause(); state = reason; return }
        state = .loading
        store.touchHistory(v); kids.noteWatched(v)
        var resumeAt = store.position(v.id)
        if resumeAt == 0, v.watchedPct > 3, v.watchedPct < 97, v.duration > 0 { resumeAt = Double(v.duration) * v.watchedPct / 100 - 3 }
        let local = downloads.localURL(v.id)
        loadTask = Task { [weak self] in
            guard let self else { return }
            async let rel = (try? await InnerTube.shared.related(v.id))
            do {
                var item: AVPlayerItem
                var meta: PlayInfo
                if let local {
                    // offline copy, network not needed
                    item = AVPlayerItem(asset: AVURLAsset(url: local))
                    meta = PlayInfo(id: v.id, title: v.title, channel: v.channel, channelId: v.channelId, duration: v.duration, description: "", live: false,
                                    hls: nil, fallbackVideo: nil, fallbackAudio: nil, chapters: [], userAgent: "")
                } else {
                    meta = try await InnerTube.shared.player(v.id)
                    item = try await self.makeItem(meta, local: local)
                }
                try Task.checkCancellation()
                self.apply(item: item, meta: meta, resumeAt: resumeAt)
                if let rp = await rel { self.related = self.kids.filter(rp.videos.filter { $0.id != v.id }) }
                if self.store.settings.sponsorBlock && !meta.live { self.sponsor = await SponsorBlock.segments(for: v.id) }
                if let hls = meta.hls { self.heights = await Self.variantHeights(hls, ua: meta.userAgent); self.applyQuality() }
                await self.loadSubtitles(item.asset)
            } catch is CancellationError {
            } catch {
                if self.video?.id == v.id { self.state = .failed(error.localizedDescription) }
            }
        }
    }

    private func blockReason(_ v: VideoItem) -> State? {
        if kids.lock != nil { return .locked }
        if !kids.allowed(v) { return .blocked(L("Video này không nằm trong danh sách cho phép của chế độ trẻ em.")) }
        return nil
    }

    private func makeItem(_ m: PlayInfo, local: URL?) async throws -> AVPlayerItem {
        let opts: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": m.userAgent]]
        if let h = m.hls { return AVPlayerItem(asset: AVURLAsset(url: h, options: opts)) }
        guard let vurl = m.fallbackVideo else { throw AppError.msg("Không có luồng phát") }
        let va = AVURLAsset(url: vurl, options: opts)
        guard let aurl = m.fallbackAudio else { return AVPlayerItem(asset: va) }
        let aa = AVURLAsset(url: aurl, options: opts)
        let comp = AVMutableComposition()
        let dur = try await va.load(.duration)
        if let vt = try await va.loadTracks(withMediaType: .video).first, let ct = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try ct.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: vt, at: .zero)
        }
        if let at = try await aa.loadTracks(withMediaType: .audio).first, let ct = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try ct.insertTimeRange(CMTimeRange(start: .zero, duration: dur), of: at, at: .zero)
        }
        return AVPlayerItem(asset: comp)
    }

    private func apply(item: AVPlayerItem, meta: PlayInfo, resumeAt: Double) {
        info = meta
        if meta.live, let id = video?.id {
            Task { let t = await InnerTube.shared.liveChatStart(id); if self.video?.id == id { self.chatToken = t } }
        }
        item.preferredForwardBufferDuration = 0
        player.replaceCurrentItem(with: item)
        player.defaultRate = Float(rate)
        player.automaticallyWaitsToMinimizeStalling = true
        applyQuality()
        if !meta.live, resumeAt > 10, meta.duration == 0 || resumeAt < Double(meta.duration) - 15 {
            player.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600))
        }
        state = .ready
        player.playImmediately(atRate: Float(rate))
        updateNowPlaying()
    }

    private func updateNowPlaying() {
        guard let v = video else { return }
        var d: [String: Any] = [MPMediaItemPropertyTitle: v.title, MPMediaItemPropertyArtist: v.channel,
                                MPNowPlayingInfoPropertyElapsedPlaybackTime: current, MPNowPlayingInfoPropertyPlaybackRate: player.rate]
        if let dur = info?.duration, dur > 0 { d[MPMediaItemPropertyPlaybackDuration] = Double(dur) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = d
    }

    static func variantHeights(_ url: URL, ua: String) async -> [Int] {
        guard let data = try? await InnerTube.shared.get(url, ua: ua), let text = String(data: data, encoding: .utf8) else { return [] }
        var hs = Set<Int>()
        for line in text.split(separator: "\n") where line.hasPrefix("#EXT-X-STREAM-INF") && line.contains("avc1") {
            if let r = line.range(of: "RESOLUTION="), let x = line[r.upperBound...].firstIndex(of: "x") {
                let tail = line[line.index(after: x)...]
                if let h = Int(tail.prefix { $0.isNumber }) { hs.insert(h) }
            }
        }
        return hs.sorted(by: >)
    }

    private func loadSubtitles(_ asset: AVAsset) async {
        guard let g = try? await asset.loadMediaSelectionGroup(for: .legible) else { return }
        legible = g
        var seen = Set<String>(), out: [SubOption] = []
        for (i, o) in g.options.enumerated() {
            let lang = o.locale?.language.languageCode?.identifier ?? ""
            let name = o.displayName
            guard seen.insert(name).inserted else { continue }
            out.append(SubOption(id: String(i), name: name, lang: lang))
        }
        subs = out
        let want = store.settings.subtitleLang
        if !want.isEmpty, let m = out.first(where: { $0.lang == want }) { selectSub(m.id) }
    }

    // MARK: controls
    func selectSub(_ id: String) {
        subId = id
        guard let g = legible, let item = player.currentItem else { return }
        if id == "off" { item.select(nil, in: g) }
        else if let i = Int(id), g.options.indices.contains(i) { item.select(g.options[i], in: g) }
    }

    func setQuality(_ h: Int) { quality = h; applyQuality() }
    private func applyQuality() {
        guard let item = player.currentItem else { return }
        let h = quality > 0 ? quality : store.settings.maxQuality
        item.preferredMaximumResolution = h > 0 ? CGSize(width: Double(h) * 2.4, height: Double(h)) : .zero
    }

    func setRate(_ r: Double) {
        rate = r; player.defaultRate = Float(r)
        if player.rate > 0 { player.rate = Float(r) }
        store.settings.rate = r
    }

    func resume() { player.playImmediately(atRate: Float(rate)) }
    func togglePlay() { if player.rate > 0 { player.pause() } else { resume() } }
    func skip(_ d: Double) {
        if let r = liveRange { seek(min(max(current + d, r.lowerBound), r.upperBound)); return }
        if info?.live == true { return }
        let dur = Double(info?.duration ?? 0)
        var t = max(0, current + d); if dur > 0 { t = min(t, dur) }
        seek(t)
    }

    // MARK: picture in picture
    func attach(_ l: AVPlayerLayer) {
        layer = l
        // Closing the player destroys its layer and the next video gets a new one. A controller only ever drives
        // the layer it was created with, so it has to be rebuilt for every new layer.
        guard pipController?.playerLayer !== l, AVPictureInPictureController.isPictureInPictureSupported() else { return }
        pipController?.delegate = nil
        pipController?.playerLayer.player = nil
        pipStarting = false
        if pip { pip = false }
        let c = AVPictureInPictureController(playerLayer: l)
        c?.delegate = self
        c?.canStartPictureInPictureAutomaticallyFromInline = store?.settings.pip ?? true
        pipController = c
        pipPossibleObs = c?.publisher(for: \.isPictureInPicturePossible).receive(on: DispatchQueue.main).sink { [weak self] v in
            MainActor.assumeIsolated { self?.pipPossible = v }
        }
    }
    func togglePiP() {
        guard store.settings.pip else { return }
        guard let c = pipController else { flash(L("Thiết bị này không hỗ trợ hình trong hình")); return }
        if c.isPictureInPictureActive { c.stopPictureInPicture() } else if c.isPictureInPicturePossible { c.startPictureInPicture() }
        else { flash(L("Chưa thể bật hình trong hình lúc này")) }
    }
    /// without PiP, audio only keeps going in the background when the video layer is detached
    func enterBackground() {
        guard video != nil else { return }
        if pip || pipStarting { return }
        if store.settings.backgroundAudio { layer?.player = nil } else { player.pause() }
    }
    func enterForeground() { if layer?.player == nil { layer?.player = player } }

    var isLandscape: Bool { (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation.isLandscape ?? false }
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// iPhone: rotating to landscape is allowed only while a video is open in the expanded player;
    /// minimising or closing it locks the app back to portrait (rotating it there if needed).
    private func updateOrientationLock() {
        guard !isPad else { return }
        let allow = presented && video != nil
        let mask: UIInterfaceOrientationMask = allow ? .allButUpsideDown : .portrait
        guard AppDelegate.orientations != mask else { return }
        AppDelegate.orientations = mask
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        for w in scene.windows { w.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
        if !allow && scene.interfaceOrientation.isLandscape { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) }
    }

    func setLocked(_ on: Bool) {
        guard locked != on else { return }
        locked = on
        flash(on ? L("Đã khóa điều khiển") : L("Đã mở khóa"))
    }

    func setFullscreen(_ on: Bool) {
        guard !locked else { return }
        if isPad { withAnimation(.easeInOut(duration: 0.25)) { padFull = on }; return }
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: on ? .landscape : .portrait))
    }
    func toggleFullscreen() {
        guard !locked else { return }
        if isPad { setFullscreen(!padFull); return }
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: scene.interfaceOrientation.isLandscape ? .portrait : .landscape))
    }

    var behindLive: Double { liveRange.map { max(0, $0.upperBound - current) } ?? 0 }
    func goLive() { if let r = liveRange { seek(r.upperBound - 1); resume() } }
    private func updateLiveRange() {
        guard info?.live == true, let item = player.currentItem,
              let r = item.seekableTimeRanges.last?.timeRangeValue, r.start.isNumeric, r.duration.isNumeric else { liveRange = nil; return }
        let lo = r.start.seconds, hi = r.end.seconds
        liveRange = hi - lo > 15 ? lo...hi : nil
    }

    func seek(_ t: Double) { player.seek(to: CMTime(seconds: t, preferredTimescale: 600)); current = t }

    func setSleep(minutes: Int?) { sleepAt = minutes.map { Date().addingTimeInterval(Double($0) * 60) } }

    func stop() {
        saveProgress()
        loadTask?.cancel()
        player.pause()
        player.replaceCurrentItem(with: nil)
        video = nil; info = nil; state = .idle; padFull = false; locked = false; chat.reset(); chatToken = nil; chatOpen = false
    }

    func playNext() {
        if let n = related.first(where: { cand in !store.history.prefix(5).contains { $0.id == cand.id } }) ?? related.first { play(n) }
    }

    private func finished() {
        if let v = video { store.setPosition(v.id, 0) }
        if store.settings.autoplay, !related.isEmpty { playNext() } else { ended = true }
    }

    func saveProgress() {
        guard let v = video, !(info?.live ?? false) else { return }
        let dur = Double(info?.duration ?? v.duration)
        if current > 5 { store.setPosition(v.id, (dur > 0 && current > dur - 15) ? 0 : current) }
    }

    func resumeAfterLockChange() { if state == .locked, kids.lock == nil, let v = video { play(v) } }

    private func tick(_ t: Double) {
        guard t.isFinite else { return }
        current = t
        updateLiveRange()
        updateNowPlaying()
        let playing = player.rate > 0
        if playing {
            kids.tick()
            if kids.lock != nil { player.pause(); state = .locked; return }
            if kids.eyeBreak { player.pause() }
            ticks += 1
            if ticks % 5 == 0 { saveProgress() }
            if let s = sponsor.first(where: { t >= $0.start && t < $0.end - 0.7 }) {
                seek(s.end); flash(L("Đã bỏ qua đoạn quảng cáo"))
            }
            if let at = sleepAt, Date() >= at { player.pause(); sleepAt = nil; flash(L("Hẹn giờ tắt: đã dừng phát")) }
        }
    }

    fileprivate func flash(_ s: String) {
        toast = s
        Task { try? await Task.sleep(nanoseconds: 2_500_000_000); if toast == s { toast = nil } }
    }

    func currentChapter() -> Chapter? { info?.chapters.last { $0.start <= current } }
}

extension PlayerModel: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ c: AVPictureInPictureController) { MainActor.assumeIsolated { pipStarting = true } }
    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ c: AVPictureInPictureController) { MainActor.assumeIsolated { pip = true; pipStarting = false } }
    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ c: AVPictureInPictureController) { MainActor.assumeIsolated { pip = false; pipStarting = false } }
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        MainActor.assumeIsolated { pip = false; pipStarting = false; flash(error.localizedDescription) }
    }
    nonisolated func pictureInPictureController(_ c: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
        MainActor.assumeIsolated { withAnimation(.spring(duration: 0.35)) { presented = true } }
        done(true)
    }
}
