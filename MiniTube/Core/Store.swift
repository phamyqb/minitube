// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import SwiftUI
import CryptoKit

enum Lang { static var current = "vi" }
/// Vietnamese text is the key; English comes from the table in L10n.swift.
func L(_ s: String) -> String { Lang.current == "en" ? (L10n.en[s] ?? s) : s }

struct Settings: Codable, Equatable {
    var lang = "vi"
    var theme = 0                 // 0 system, 1 light, 2 dark
    var maxQuality = 1080         // 0 = auto (no cap)
    var rate = 1.0
    var autoplay = true
    var backgroundAudio = true
    var pip = true                // picture in picture: button + auto-start when leaving the app
    var sponsorBlock = true
    var subtitleLang = ""         // "" = off, otherwise language code (vi, en, ...)
    var cellularQuality = 480
    var downloadKbps = 2000
    var hideUnder60 = true        // hides very short clips (Shorts-like)
    var chips: [Chip] = [
        Chip(name: "Thiếu nhi", query: "hoạt hình thiếu nhi"),
        Chip(name: "Nhạc", query: "nhạc thiếu nhi vui nhộn"),
        Chip(name: "Học tập", query: "học tiếng anh cho bé"),
        Chip(name: "Khoa học", query: "khoa học vui cho trẻ em"),
        Chip(name: "Game", query: "minecraft việt nam"),
        Chip(name: "Phim", query: "phim hoạt hình lồng tiếng"),
    ]
}

extension Settings {
    /// Every key optional, so a library.json written by an older version still loads.
    init(from d: Decoder) throws {
        self.init()
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ v: inout T) { if let x = try? c.decodeIfPresent(T.self, forKey: k) { v = x } }
        get(.lang, &lang); get(.theme, &theme); get(.maxQuality, &maxQuality); get(.rate, &rate); get(.autoplay, &autoplay)
        get(.backgroundAudio, &backgroundAudio); get(.pip, &pip); get(.sponsorBlock, &sponsorBlock); get(.subtitleLang, &subtitleLang)
        get(.cellularQuality, &cellularQuality); get(.downloadKbps, &downloadKbps); get(.hideUnder60, &hideUnder60); get(.chips, &chips)
    }
}

private struct Library: Codable {
    var settings = Settings()
    var history: [HistoryEntry] = []
    var subs: [ChannelItem] = []
    var playlists: [Playlist] = [Playlist(id: "watchlater", name: "Xem sau")]
    var downloads: [DownloadEntry] = []
}

enum Persist {
    static var dir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    static func load<T: Decodable>(_ name: String, as: T.Type) -> T? {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
    static func save<T: Encodable>(_ v: T, _ name: String) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        try? d.write(to: dir.appendingPathComponent(name), options: .atomic)
    }
}

@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()
    @Published var settings = Settings() { didSet { if settings.lang != oldValue.lang { Lang.current = settings.lang }; save() } }
    @Published var history: [HistoryEntry] = [] { didSet { save() } }
    @Published var subs: [ChannelItem] = [] { didSet { save() } }
    @Published var playlists: [Playlist] = [] { didSet { save() } }
    @Published var downloads: [DownloadEntry] = [] { didSet { save() } }
    private var pending: DispatchWorkItem?

    init() {
        if let lib = Persist.load("library.json", as: Library.self) {
            settings = lib.settings; history = lib.history; subs = lib.subs; playlists = lib.playlists; downloads = lib.downloads
        } else { playlists = [Playlist(id: "watchlater", name: "Xem sau")] }
        if !playlists.contains(where: { $0.id == "watchlater" }) { playlists.insert(Playlist(id: "watchlater", name: "Xem sau"), at: 0) }
        Lang.current = settings.lang
    }

    private func save() {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            Persist.save(Library(settings: self.settings, history: self.history, subs: self.subs, playlists: self.playlists, downloads: self.downloads), "library.json")
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }

    func flush() {
        pending?.cancel()
        Persist.save(Library(settings: settings, history: history, subs: subs, playlists: playlists, downloads: downloads), "library.json")
    }

    // history / progress
    func touchHistory(_ v: VideoItem) {
        var pos = 0.0
        if let i = history.firstIndex(where: { $0.id == v.id }) { pos = history[i].position; history.remove(at: i) }
        history.insert(HistoryEntry(video: v, watchedAt: Date(), position: pos), at: 0)
        if history.count > 300 { history.removeLast(history.count - 300) }
    }
    func setPosition(_ id: String, _ pos: Double) {
        if let i = history.firstIndex(where: { $0.id == id }) { history[i].position = pos }
    }
    func position(_ id: String) -> Double { history.first { $0.id == id }?.position ?? 0 }
    var continueWatching: [HistoryEntry] { history.filter { $0.position > 15 && ($0.video.duration == 0 || Double($0.video.duration) - $0.position > 20) && !$0.video.live } }

    // subscriptions
    func isSub(_ id: String) -> Bool { subs.contains { $0.id == id } }
    func toggleSub(_ ch: ChannelItem) {
        if let i = subs.firstIndex(where: { $0.id == ch.id }) { subs.remove(at: i) } else { subs.append(ch) }
    }

    // playlists
    func createPlaylist(_ name: String) -> Playlist { let p = Playlist(name: name); playlists.append(p); return p }
    func add(_ v: VideoItem, to pid: String) {
        guard let i = playlists.firstIndex(where: { $0.id == pid }), !playlists[i].videos.contains(where: { $0.id == v.id }) else { return }
        playlists[i].videos.append(v)
    }
    func remove(_ vid: String, from pid: String) {
        guard let i = playlists.firstIndex(where: { $0.id == pid }) else { return }
        playlists[i].videos.removeAll { $0.id == vid }
    }

    func importSubscriptions(csv: String) -> Int {
        var n = 0
        for (i, line) in csv.split(whereSeparator: \.isNewline).enumerated() where i > 0 {
            let cols = parseCSVLine(String(line))
            guard cols.count >= 3, cols[0].hasPrefix("UC"), !isSub(cols[0]) else { continue }
            subs.append(ChannelItem(id: cols[0], name: cols[2])); n += 1
        }
        return n
    }
    private func parseCSVLine(_ s: String) -> [String] {
        var out: [String] = [], cur = "", q = false
        for ch in s { if ch == "\"" { q.toggle() } else if ch == "," && !q { out.append(cur); cur = "" } else { cur.append(ch) } }
        out.append(cur); return out
    }
}

// MARK: - Kids mode
struct KidsConfig: Codable {
    var enabled = false
    var pinHash = ""
    var salt = ""
    var dailyMinutes = 60          // 0 = unlimited
    var scheduleOn = false
    var startHour = 7
    var endHour = 20
    var eyeBreakMin = 20           // 0 = off
    var approvedOnly = false
    var approved: [ChannelItem] = []
    var banned: [String] = []
    var safety = true
    var daily: [String: Int] = [:] // yyyy-MM-dd -> seconds watched
    var bonusToday: [String: Int] = [:]
    var recent: [VideoItem] = []
}

enum KidsLock: Equatable { case limit, schedule }

@MainActor
final class KidsManager: ObservableObject {
    static let shared = KidsManager()
    @Published var cfg = KidsConfig() { didSet { Persist.save(cfg, "kids.json"); applySafety() } }
    @Published var parentUntil = Date.distantPast
    @Published var eyeBreak = false
    private var streak = 0

    init() {
        if let c = Persist.load("kids.json", as: KidsConfig.self) { cfg = c }
        applySafety()
    }

    private func applySafety() { InnerTube.shared.safety = cfg.enabled && cfg.safety }

    static func dayKey(_ d: Date = Date()) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f.string(from: d)
    }

    // PIN
    func hash(_ pin: String, salt: String) -> String {
        SHA256.hash(data: Data((salt + pin).utf8)).map { String(format: "%02x", $0) }.joined()
    }
    func setPin(_ pin: String) {
        let salt = UUID().uuidString
        cfg.salt = salt; cfg.pinHash = hash(pin, salt: salt)
    }
    var hasPin: Bool { !cfg.pinHash.isEmpty }
    /// 5 wrong PINs in a row lock entry for 30 s, doubling each further miss (max 15 min); survives app restarts
    var pinLockRemaining: Int {
        let t = UserDefaults.standard.double(forKey: "pin.lockedUntil")
        return max(0, Int((t - Date().timeIntervalSince1970).rounded(.up)))
    }
    func verify(_ pin: String) -> Bool {
        let d = UserDefaults.standard
        guard pinLockRemaining == 0 else { return false }
        if hash(pin, salt: cfg.salt) == cfg.pinHash { d.set(0, forKey: "pin.fails"); return true }
        let fails = d.integer(forKey: "pin.fails") + 1
        d.set(fails, forKey: "pin.fails")
        if fails >= 5 {
            let wait = min(900.0, 30.0 * Double(1 << min(fails - 5, 5)))
            d.set(Date().timeIntervalSince1970 + wait, forKey: "pin.lockedUntil")
        }
        return false
    }
    var parentActive: Bool { !cfg.enabled || parentUntil > Date() }
    func unlockParent(minutes: Int = 5) { parentUntil = Date().addingTimeInterval(Double(minutes) * 60) }
    func lockParent() { parentUntil = .distantPast }

    // time accounting
    var todaySeconds: Int { cfg.daily[Self.dayKey()] ?? 0 }
    var limitSeconds: Int { cfg.dailyMinutes * 60 + (cfg.bonusToday[Self.dayKey()] ?? 0) }
    var remainingSeconds: Int? { cfg.dailyMinutes > 0 ? max(0, limitSeconds - todaySeconds) : nil }
    func addBonus(minutes: Int) { cfg.bonusToday[Self.dayKey(), default: 0] += minutes * 60 }

    var lock: KidsLock? {
        guard cfg.enabled else { return nil }
        if cfg.scheduleOn {
            let h = Calendar.current.component(.hour, from: Date())
            let inside = cfg.startHour <= cfg.endHour ? (h >= cfg.startHour && h < cfg.endHour) : (h >= cfg.startHour || h < cfg.endHour)
            if !inside { return .schedule }
        }
        if cfg.dailyMinutes > 0 && todaySeconds >= limitSeconds { return .limit }
        return nil
    }

    func tick() {                      // one second of playback
        guard cfg.enabled else { return }
        let k = Self.dayKey()
        cfg.daily[k, default: 0] += 1
        if cfg.daily.count > 14 { for key in cfg.daily.keys.sorted().dropLast(14) { cfg.daily[key] = nil } }
        streak += 1
        if cfg.eyeBreakMin > 0 && streak >= cfg.eyeBreakMin * 60 { eyeBreak = true; streak = 0 }
    }
    func endBreak() { eyeBreak = false; streak = 0 }

    // filtering
    func allowed(_ v: VideoItem) -> Bool {
        guard cfg.enabled else { return true }
        if cfg.approvedOnly && !cfg.approved.contains(where: { $0.id == v.channelId }) { return false }
        let hay = (v.title + " " + v.channel).folded
        for w in cfg.banned where !w.isEmpty && hay.contains(w.folded) { return false }
        return true
    }
    func filter(_ vs: [VideoItem]) -> [VideoItem] { cfg.enabled ? vs.filter(allowed) : vs }
    func allowedQuery(_ q: String) -> Bool {
        guard cfg.enabled else { return true }
        let f = q.folded
        return !cfg.banned.contains { !$0.isEmpty && f.contains($0.folded) }
    }
    func noteWatched(_ v: VideoItem) {
        guard cfg.enabled else { return }
        cfg.recent.removeAll { $0.id == v.id }
        cfg.recent.insert(v, at: 0)
        if cfg.recent.count > 200 { cfg.recent.removeLast(cfg.recent.count - 200) }
    }
}
