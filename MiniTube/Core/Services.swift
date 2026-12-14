// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import AVFoundation
import CryptoKit

// MARK: - SponsorBlock (4-char SHA-256 prefix lookup, like src/extras.c)
enum SponsorBlock {
    static func segments(for videoId: String) async -> [SponsorSegment] {
        let hash = SHA256.hash(data: Data(videoId.utf8)).map { String(format: "%02x", $0) }.joined()
        let cats = "[\"sponsor\",\"selfpromo\",\"interaction\",\"intro\",\"outro\"]".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let url = URL(string: "https://sponsor.ajay.app/api/skipSegments/\(hash.prefix(4))?categories=\(cats)"),
              let data = try? await InnerTube.shared.get(url),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        guard let me = arr.first(where: { ($0["videoID"] as? String) == videoId }),
              let segs = me["segments"] as? [[String: Any]] else { return [] }
        return segs.compactMap { s in
            guard let a = s["segment"] as? [Double], a.count == 2 else { return nil }
            return SponsorSegment(start: a[0], end: a[1])
        }.sorted { $0.start < $1.start }
    }
}

// MARK: - Offline downloads (HLS via AVAssetDownloadURLSession)
@MainActor
final class DownloadManager: NSObject, ObservableObject, AVAssetDownloadDelegate {
    static let shared = DownloadManager()
    @Published var progress: [String: Double] = [:]
    @Published var errors: [String: String] = [:]
    weak var store: AppStore?
    private var session: AVAssetDownloadURLSession!
    private var tasks: [String: AVAssetDownloadTask] = [:]
    /// auto-resume after a failed task (YouTube answers HTTP 401 part way through, see resume(_:))
    private struct Resume { var attempts = 0, stalls = 0; var lastBytes: Int64 = 0; var userAgent: String?; var kbps = 0 }
    private var resumes: [String: Resume] = [:]
    private static let maxResumes = 20, maxStalls = 3

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.local.minitube.downloads")
        session = AVAssetDownloadURLSession(configuration: cfg, assetDownloadDelegate: self, delegateQueue: .main)
    }

    func isDownloaded(_ id: String) -> Bool { store?.downloads.contains { $0.id == id && $0.done } ?? false }
    func localURL(_ id: String) -> URL? {
        guard let e = store?.downloads.first(where: { $0.id == id && $0.done }), let url = packageURL(e) else { return nil }
        return Self.playableOffline(url) ? url : nil
    }

    /// where the .movpkg of an entry lives on disk (finished or not)
    private func packageURL(_ e: DownloadEntry) -> URL? {
        guard let rel = e.relativePath else { return nil }
        let url = rel.hasPrefix("/") && FileManager.default.fileExists(atPath: rel)
            ? URL(fileURLWithPath: rel) : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// true only when every stream the package needs is on disk (no network needed to play it)
    private static func playableOffline(_ url: URL) -> Bool {
        AVURLAsset(url: url).assetCache?.isPlayableOffline ?? false
    }

    /// Entries saved as finished by older builds may be partial packages: un-mark them so they show "Thử lại".
    func validate() {
        guard let store else { return }
        for (i, e) in store.downloads.enumerated() where e.done {
            if packageURL(e).map(Self.playableOffline) != true {
                store.downloads[i].done = false
                errors[e.id] = L("Bản tải về chưa hoàn tất")
            }
        }
    }

    func start(_ v: VideoItem) {
        guard let store, tasks[v.id] == nil, !isDownloaded(v.id) else { return }
        if let i = store.downloads.firstIndex(where: { $0.id == v.id }) {
            // retry: drop the partial package left by an earlier attempt
            if let u = packageURL(store.downloads[i]) { try? FileManager.default.removeItem(at: u) }
            store.downloads[i].relativePath = nil; store.downloads[i].done = false
        } else { store.downloads.append(DownloadEntry(video: v)) }
        progress[v.id] = 0; errors[v.id] = nil
        let kbps = store.settings.downloadKbps
        Task {
            do {
                let info = try await InnerTube.shared.player(v.id)
                guard let hls = info.hls else { throw AppError.msg("Video này không hỗ trợ tải về") }
                resumes[v.id] = Resume(userAgent: info.userAgent, kbps: kbps)
                try makeTask(v, url: hls, userAgent: info.userAgent, kbps: kbps)
            } catch {
                errors[v.id] = error.localizedDescription; progress[v.id] = nil
            }
        }
    }

    private func makeTask(_ v: VideoItem, url: URL, userAgent: String?, kbps: Int) throws {
        let opts: [String: Any] = userAgent.map { ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": $0]] } ?? [:]
        guard let task = session.makeAssetDownloadTask(asset: AVURLAsset(url: url, options: opts), assetTitle: v.title, assetArtworkData: nil,
                                                       options: [AVAssetDownloadTaskMinimumRequiredMediaBitrateKey: kbps * 1000]) else {
            throw AppError.msg("Không tạo được tác vụ tải")
        }
        task.taskDescription = v.id
        tasks[v.id] = task
        task.resume()
    }

    /// A task that stops part way leaves a partial .movpkg; a new task made from that package only fetches the
    /// missing segments (still a background download). Gives up after maxStalls attempts in a row without progress.
    /// Returns false when it will not resume.
    private func resume(_ id: String, fraction: Double) -> Bool {
        guard let store, let e = store.downloads.first(where: { $0.id == id }), let pkg = packageURL(e) else { return false }
        var r = resumes[id] ?? Resume(kbps: store.settings.downloadKbps)
        r.attempts += 1
        let bytes = Self.diskSize(pkg)      // progress = bytes on disk; a resumed task may report its fraction differently
        if bytes > r.lastBytes { r.stalls = 0; r.lastBytes = bytes } else { r.stalls += 1 }
        resumes[id] = r
        NSLog("[MiniTube download] %@ resume #%d, %lld MB on disk, %.1f%% (stalls %d)", id, r.attempts, bytes >> 20, fraction * 100, r.stalls)
        guard r.attempts <= Self.maxResumes, r.stalls < Self.maxStalls else { return false }
        progress[id] = fraction
        let delay = UInt64(min(30, 2 << min(r.stalls, 4))) * 1_000_000_000      // 2 s, longer while stalled
        Task {
            try? await Task.sleep(nanoseconds: delay)
            guard tasks[id] == nil, progress[id] != nil, let e = self.store?.downloads.first(where: { $0.id == id }), !e.done else { return }
            do { try makeTask(e.video, url: pkg, userAgent: r.userAgent, kbps: r.kbps) }
            catch { errors[id] = error.localizedDescription; progress[id] = nil }
        }
        return true
    }

    private static func diskSize(_ dir: URL) -> Int64 {
        var total: Int64 = 0
        let e = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey])
        while let u = e?.nextObject() as? URL { total += Int64((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        return total
    }

    func cancel(_ id: String) {
        tasks[id]?.cancel(); tasks[id] = nil; progress[id] = nil; resumes[id] = nil
        remove(id)
    }

    func remove(_ id: String) {
        if let e = store?.downloads.first(where: { $0.id == id }), let u = packageURL(e) { try? FileManager.default.removeItem(at: u) }
        store?.downloads.removeAll { $0.id == id }
    }

    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didLoad timeRange: CMTimeRange, totalTimeRangesLoaded loaded: [NSValue], timeRangeExpectedToLoad expected: CMTimeRange) {
        var done = 0.0
        for v in loaded { done += v.timeRangeValue.duration.seconds }
        let total = expected.duration.seconds
        let id = assetDownloadTask.taskDescription ?? ""
        MainActor.assumeIsolated { if total > 0 { self.progress[id] = min(1, done / total) } }
    }

    /// Called for failed and cancelled tasks too, so this only records where the package is;
    /// the entry is marked finished in didCompleteWithError once the package is known to be complete.
    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didFinishDownloadingTo location: URL) {
        let id = assetDownloadTask.taskDescription ?? ""
        let rel = location.relativePath
        MainActor.assumeIsolated {
            if let i = self.store?.downloads.firstIndex(where: { $0.id == id }) { self.store?.downloads[i].relativePath = rel }
        }
    }

    /// the whole error chain (domain/code, failing URL, underlying errors) for the log
    nonisolated static func describe(_ e: NSError) -> String {
        var out = "\(e.domain) \(e.code): \(e.localizedDescription)"
        for (k, v) in e.userInfo where k != NSUnderlyingErrorKey && k != NSLocalizedDescriptionKey {
            var str = "\(v)"; if str.count > 300 { str = String(str.prefix(300)) + "…" }
            out += "\n  \(k) = \(str)"
        }
        if let u = e.userInfo[NSUnderlyingErrorKey] as? NSError { out += "\n  underlying: " + describe(u) }
        return out
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskDescription ?? ""
        let cancelled = (error as NSError?)?.code == NSURLErrorCancelled
        let message = error?.localizedDescription
        if let error { NSLog("[MiniTube download] %@ failed: %@", id, Self.describe(error as NSError)) }
        MainActor.assumeIsolated {
            let fraction = self.progress[id] ?? 0
            self.tasks[id] = nil; self.progress[id] = nil
            guard let store = self.store, let i = store.downloads.firstIndex(where: { $0.id == id }) else { return }
            if message == nil, let u = self.packageURL(store.downloads[i]), Self.playableOffline(u) {
                store.downloads[i].done = true; self.errors[id] = nil; self.resumes[id] = nil
            } else if !cancelled {
                store.downloads[i].done = false
                if self.resume(id, fraction: fraction) { return }
                self.resumes[id] = nil
                self.errors[id] = message ?? L("Bản tải về chưa hoàn tất")
            }
        }
    }
}
