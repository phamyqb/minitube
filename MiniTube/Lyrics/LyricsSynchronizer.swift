// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import Observation
import Combine
import AVFoundation
import QuartzCore

/// Single synchronization component shared by the karaoke screen and the floating panel.
/// Consumes the existing PlayerModel / AVPlayer: no second playback session, and the display
/// link only runs while synced lyrics are loaded and the existing player is actually playing.
@MainActor
@Observable
final class LyricsSynchronizer {
    /// Playback timeline position in seconds, shifted by the user sync offset.
    private(set) var time: Double = 0
    /// Index into the current synced lines, nil before the first line / after the last line.
    private(set) var activeLine: Int?

    @ObservationIgnored private var lines: [LyricLine] = []
    @ObservationIgnored private weak var player: PlayerModel?
    @ObservationIgnored private var displayLink: CADisplayLink?
    @ObservationIgnored private var displayProxy: LyricsDisplayLinkProxy?
    @ObservationIgnored private var cancellables = Set<AnyCancellable>()
    @ObservationIgnored private let frameInterval: TimeInterval
    @ObservationIgnored private var rawTime: Double = 0
    /// Positive delays lyrics (effective lyric time = raw playback time - offset).
    @ObservationIgnored private var offset: Double = 0

    init(frameInterval: TimeInterval = 1.0 / 60.0) {
        self.frameInterval = frameInterval
    }

    // MARK: wiring

    func attach(player: PlayerModel) {
        guard self.player == nil else { return }
        self.player = player
        player.$current
            .sink { [weak self] t in MainActor.assumeIsolated { self?.syncFromPlayer(fallback: t) } }
            .store(in: &cancellables)
        player.$isPlaying
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.updateTimerState() } }
            .store(in: &cancellables)
        player.$state
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.updateTimerState() } }
            .store(in: &cancellables)
        player.$ended
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.updateTimerState() } }
            .store(in: &cancellables)
    }

    func setLines(_ newLines: [LyricLine]) {
        lines = newLines
        syncFromPlayer(fallback: player?.current ?? 0)
        updateTimerState()
    }

    func reset() {
        stopDisplayLink()
        lines = []
        rawTime = 0
        time = 0
        activeLine = nil
    }

    /// Changes the lyric sync offset in seconds (positive shifts lyrics later).
    func setOffset(_ seconds: Double) {
        let next = seconds.isFinite ? max(-10, min(10, seconds)) : 0
        guard abs(next - offset) > 0.000_01 else { return }
        offset = next
        update(time: rawTime)
    }

    // MARK: updates

    /// Push a raw playback timeline position (used by the player observer and by tests).
    func update(time t: Double) {
        guard t.isFinite else { return }
        let raw = max(0, t)
        rawTime = raw
        let effective = max(0, raw - offset)
        time = effective
        let newLine = LyricsTimeline.lineIndex(at: effective, in: lines)
        if activeLine != newLine { activeLine = newLine }
    }

    private func syncFromPlayer(fallback: Double) {
        update(time: playerTime(fallback: fallback))
    }

    /// Pulls the latest AVPlayer timestamp immediately. Used by the PiP renderer, whose
    /// background timer keeps lyric frames current even when the display link is throttled.
    func refreshFromPlayer() {
        guard let p = player else { return }
        syncFromPlayer(fallback: p.current)
    }

    /// Real AVPlayer timeline when an item is loaded; otherwise the published PlayerModel value
    /// (used before loading and by unit tests without a playback item).
    private func playerTime(fallback: Double) -> Double {
        guard let p = player, p.player.currentItem != nil else { return fallback }
        let t = p.player.currentTime().seconds
        return (t.isFinite && t >= 0) ? t : fallback
    }

    private func updateTimerState() {
        let playing = player?.isPlaying == true
        let ready = player?.state == .ready
        let ended = player?.ended == true
        if playing && ready && !ended && !lines.isEmpty {
            startDisplayLink()
        } else {
            stopDisplayLink()
            if let p = player {
                update(time: playerTime(fallback: p.current))
            }
        }
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let proxy = LyricsDisplayLinkProxy()
        proxy.owner = self
        let link = CADisplayLink(target: proxy, selector: #selector(LyricsDisplayLinkProxy.tick(_:)))
        let fps = Float(max(15, min(120, 1.0 / max(0.005, frameInterval))))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: max(fps, 60), preferred: fps)
        link.add(to: .main, forMode: .common)
        displayProxy = proxy
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        displayProxy = nil
    }

    fileprivate func displayTick() {
        guard let p = player else { return }
        update(time: playerTime(fallback: p.current))
    }
}

private final class LyricsDisplayLinkProxy: NSObject {
    weak var owner: LyricsSynchronizer?

    @objc func tick(_ link: CADisplayLink) {
        MainActor.assumeIsolated { owner?.displayTick() }
    }
}
