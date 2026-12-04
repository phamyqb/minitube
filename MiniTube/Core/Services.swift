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

    override init() {
        super.init()
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.local.minitube.downloads")
        session = AVAssetDownloadURLSession(configuration: cfg, assetDownloadDelegate: self, delegateQueue: .main)
    }

    func isDownloaded(_ id: String) -> Bool { store?.downloads.contains { $0.id == id && $0.done } ?? false }
    func localURL(_ id: String) -> URL? {
        guard let e = store?.downloads.first(where: { $0.id == id && $0.done }), let rel = e.relativePath else { return nil }
        let url = rel.hasPrefix("/") && FileManager.default.fileExists(atPath: rel)
            ? URL(fileURLWithPath: rel) : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(rel)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func start(_ v: VideoItem) {
        guard let store, tasks[v.id] == nil, !isDownloaded(v.id) else { return }
        if !store.downloads.contains(where: { $0.id == v.id }) { store.downloads.append(DownloadEntry(video: v)) }
        progress[v.id] = 0; errors[v.id] = nil
        let kbps = store.settings.downloadKbps
        Task {
            do {
                let info = try await InnerTube.shared.player(v.id)
                guard let hls = info.hls else { throw AppError.msg("Video này không hỗ trợ tải về") }
                let asset = AVURLAsset(url: hls, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": info.userAgent]])
                guard let task = session.makeAssetDownloadTask(asset: asset, assetTitle: v.title, assetArtworkData: nil,
                                                               options: [AVAssetDownloadTaskMinimumRequiredMediaBitrateKey: kbps * 1000]) else {
                    throw AppError.msg("Không tạo được tác vụ tải")
                }
                task.taskDescription = v.id
                tasks[v.id] = task
                task.resume()
            } catch {
                errors[v.id] = error.localizedDescription; progress[v.id] = nil
            }
        }
    }

    func cancel(_ id: String) {
        tasks[id]?.cancel(); tasks[id] = nil; progress[id] = nil
        remove(id)
    }

    func remove(_ id: String) {
        if let e = store?.downloads.first(where: { $0.id == id }), let rel = e.relativePath {
            if let u = localURL(id) { try? FileManager.default.removeItem(at: u) }
        }
        store?.downloads.removeAll { $0.id == id }
    }

    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didLoad timeRange: CMTimeRange, totalTimeRangesLoaded loaded: [NSValue], timeRangeExpectedToLoad expected: CMTimeRange) {
        var done = 0.0
        for v in loaded { done += v.timeRangeValue.duration.seconds }
        let total = expected.duration.seconds
        let id = assetDownloadTask.taskDescription ?? ""
        MainActor.assumeIsolated { if total > 0 { self.progress[id] = min(1, done / total) } }
    }

    nonisolated func urlSession(_ session: URLSession, assetDownloadTask: AVAssetDownloadTask, didFinishDownloadingTo location: URL) {
        let id = assetDownloadTask.taskDescription ?? ""
        let rel = location.relativePath
        MainActor.assumeIsolated {
            if let i = self.store?.downloads.firstIndex(where: { $0.id == id }) {
                self.store?.downloads[i].relativePath = rel; self.store?.downloads[i].done = true
            }
            self.progress[id] = nil; self.tasks[id] = nil
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let id = task.taskDescription ?? ""
        MainActor.assumeIsolated {
            self.tasks[id] = nil; self.progress[id] = nil
            if (error as NSError).code != NSURLErrorCancelled { self.errors[id] = error.localizedDescription }
        }
    }
}
