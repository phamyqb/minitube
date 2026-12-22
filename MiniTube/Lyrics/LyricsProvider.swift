// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation

/// A source of lyrics. LRCLIB is the default; other providers can conform and be added to `LyricsFinder`.
protocol LyricsProvider: Sendable {
    var name: String { get }
    /// Exact lookup (artist + title + duration). Returns nil when the provider has no such track.
    func get(title: String, artist: String, duration: Double) async throws -> LyricsCandidate?
    func search(title: String, artist: String) async throws -> [LyricsCandidate]
    func searchText(_ query: String) async throws -> [LyricsCandidate]
}

enum LyricsProviderError: LocalizedError, Equatable {
    case http(Int)
    case invalidResponse
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .http(let code): return "Lỗi máy chủ lời bài hát (HTTP \(code))"
        case .invalidResponse: return "Phản hồi lời bài hát không hợp lệ"
        case .transport(let m): return m
        }
    }
}

struct LRCLIBProvider: LyricsProvider {
    let name = "LRCLIB"
    var baseURL = URL(string: "https://lrclib.net/api")!
    var session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 25
        c.httpAdditionalHeaders = ["User-Agent": "MiniTube/1.0 (https://github.com/phamyqb/minitube)", "Accept": "application/json"]
        return URLSession(configuration: c)
    }()

    private struct DTO: Decodable {
        var id: Int
        var trackName: String?
        var name: String?
        var artistName: String?
        var albumName: String?
        var duration: Double?
        var instrumental: Bool?
        var plainLyrics: String?
        var syncedLyrics: String?
        var lyricsfile: String?
        var hasWordSync: Bool?

        var candidate: LyricsCandidate {
            LyricsCandidate(provider: "LRCLIB", providerId: String(id), trackName: trackName ?? name ?? "",
                            artistName: artistName ?? "", albumName: albumName, duration: duration ?? 0,
                            instrumental: instrumental ?? false, plainLyrics: plainLyrics, syncedLyrics: syncedLyrics,
                            lyricsfile: lyricsfile, wordSyncFlag: hasWordSync)
        }
    }

    func get(title: String, artist: String, duration: Double) async throws -> LyricsCandidate? {
        var items = [URLQueryItem(name: "track_name", value: title), URLQueryItem(name: "artist_name", value: artist)]
        if duration > 0 { items.append(URLQueryItem(name: "duration", value: String(Int(duration.rounded())))) }
        let (data, status) = try await request("get", items)
        if status == 404 { return nil }
        guard (200...299).contains(status) else { throw LyricsProviderError.http(status) }
        guard let dto = try? JSONDecoder().decode(DTO.self, from: data) else { throw LyricsProviderError.invalidResponse }
        return dto.candidate
    }

    func search(title: String, artist: String) async throws -> [LyricsCandidate] {
        var items = [URLQueryItem]()
        if !title.isEmpty { items.append(URLQueryItem(name: "track_name", value: title)) }
        if !artist.isEmpty { items.append(URLQueryItem(name: "artist_name", value: artist)) }
        guard !items.isEmpty else { return [] }
        return try await list(items)
    }

    func searchText(_ query: String) async throws -> [LyricsCandidate] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        return try await list([URLQueryItem(name: "q", value: q)])
    }

    private func list(_ items: [URLQueryItem]) async throws -> [LyricsCandidate] {
        let (data, status) = try await request("search", items)
        if status == 404 { return [] }
        guard (200...299).contains(status) else { throw LyricsProviderError.http(status) }
        guard let dtos = try? JSONDecoder().decode([DTO].self, from: data) else { throw LyricsProviderError.invalidResponse }
        return dtos.map(\.candidate)
    }

    private func request(_ path: String, _ items: [URLQueryItem]) async throws -> (Data, Int) {
        guard var comps = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw LyricsProviderError.invalidResponse
        }
        comps.queryItems = items
        guard let url = comps.url else { throw LyricsProviderError.invalidResponse }
        // LRCLIB answers 429 to bursts: back off (honouring Retry-After) and retry a couple of times.
        var attempt = 0
        while true {
            do {
                let (data, resp) = try await session.data(from: url)
                let http = resp as? HTTPURLResponse
                let status = http?.statusCode ?? 0
                if (status == 429 || status == 503), attempt < 2 {
                    attempt += 1
                    let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 1.5 * Double(attempt)
                    try await Task.sleep(nanoseconds: UInt64(min(wait, 6) * 1_000_000_000))
                    continue
                }
                return (data, status)
            } catch let e as URLError where e.code == .cancelled {
                throw CancellationError()
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw LyricsProviderError.transport(error.localizedDescription)
            }
        }
    }
}
