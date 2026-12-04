// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import Foundation
import Security

/// YouTube account sign-in with the TV "device code" flow (same as src/account.c in the original app),
/// then personal feeds through the TVHTML5 client with a Bearer token.
@MainActor
final class AccountService: ObservableObject {
    static let shared = AccountService()

    enum Login: Equatable { case idle, working(String), code(String, String), error(String) }

    @Published var login: Login = .idle
    @Published var name = ""
    @Published var handle = ""
    @Published private(set) var signedIn = false

    private let clientId = "861556708454-d6dlm3lh05idd8npek18k6be8ba3oc68.apps.googleusercontent.com"
    private let clientSecret = "SboVhoG9s0rNafixCSGGKXAT"
    private let scope = "http://gdata.youtube.com https://www.googleapis.com/auth/youtube-paid-content"
    private let tvVersion = "7.20260901.15.00"
    private let tvUA = "Mozilla/5.0 (Linux armeabi-v7a; Android 7.1.2; Fire OS 6.0) Cobalt/22.lts.3.306369-gold (unlike Gecko) v8/8.8.278.8-jit gles Starboard/13, Amazon_ATV_mediatek8695_2019/NS6294 (Amazon, AFTMM, Wireless) com.amazon.firetv.youtube/22.3.r2.v66.0"

    private var refresh = ""
    private var access = ""
    private var accessUntil = Date.distantPast
    private var loginTask: Task<Void, Never>?
    private let session = URLSession(configuration: .ephemeral)

    init() {
        refresh = Keychain.get("refresh") ?? ""
        name = UserDefaults.standard.string(forKey: "acc.name") ?? ""
        handle = UserDefaults.standard.string(forKey: "acc.handle") ?? ""
        signedIn = !refresh.isEmpty
    }

    private var deviceId: String {
        if let d = UserDefaults.standard.string(forKey: "acc.device") { return d }
        let d = (0..<32).map { _ in String(format: "%x", Int.random(in: 0..<16)) }.joined()
        UserDefaults.standard.set(d, forKey: "acc.device"); return d
    }

    // MARK: HTTP
    private func post(_ url: String, _ body: [String: Any], headers: [String: String] = [:]) async throws -> (obj: [String: Any], status: Int) {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(tvUA, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await session.data(for: req)
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return (obj, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    // MARK: sign-in
    func startLogin() {
        if case .working = login { return }
        if case .code = login { return }
        loginTask?.cancel()
        login = .working(L("Đang lấy mã đăng nhập…"))
        loginTask = Task { await runLogin() }
    }

    /// the page we open for the user must be https on a Google/YouTube domain, whatever the server says
    static func safeVerificationURL(_ s: String?) -> String {
        let fallback = "https://www.google.com/device"
        guard let s, let u = URL(string: s), u.scheme == "https", let h = u.host?.lowercased(),
              h == "google.com" || h.hasSuffix(".google.com") || h == "youtube.com" || h.hasSuffix(".youtube.com") else { return fallback }
        return s
    }

    func cancelLogin() { loginTask?.cancel(); login = .idle }

    private func runLogin() async {
        do {
            let r = try await post("https://www.youtube.com/o/oauth2/device/code",
                                   ["client_id": clientId, "device_id": deviceId, "model_name": "ytlr::", "scope": scope])
            guard let dc = r.obj["device_code"] as? String, let uc = r.obj["user_code"] as? String else {
                login = .error((r.obj["error"] as? String) ?? "HTTP \(r.status)"); return
            }
            let url = Self.safeVerificationURL(r.obj["verification_url"] as? String)
            let until = Date().addingTimeInterval((r.obj["expires_in"] as? Double) ?? 1800)
            var interval = max(3.0, (r.obj["interval"] as? Double) ?? 5)
            login = .code(uc, url)
            while !Task.isCancelled {
                try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Date() > until { login = .error(L("Mã đã hết hạn, hãy lấy mã mới")); return }
                guard let t = try? await post("https://www.youtube.com/o/oauth2/token",
                    ["code": dc, "client_id": clientId, "client_secret": clientSecret, "grant_type": "http://oauth.net/grant_type/device/1.0"]) else { continue }
                if let rt = t.obj["refresh_token"] as? String, let at = t.obj["access_token"] as? String {
                    refresh = rt; access = at
                    accessUntil = Date().addingTimeInterval(((t.obj["expires_in"] as? Double) ?? 3600) - 120)
                    Keychain.set("refresh", rt)
                    signedIn = true
                    login = .working(L("Đang lấy tên tài khoản…"))
                    await fetchName()
                    login = .idle
                    return
                }
                switch t.obj["error"] as? String {
                case "authorization_pending", nil: continue
                case "slow_down": interval += 3
                case "access_denied": login = .error(L("Bạn đã từ chối đăng nhập")); return
                case "expired_token": login = .error(L("Mã đã hết hạn, hãy lấy mã mới")); return
                case let e?: login = .error(e); return
                }
            }
        } catch is CancellationError {
        } catch { login = .error(error.localizedDescription) }
    }

    func signOut() {
        loginTask?.cancel()
        refresh = ""; access = ""; name = ""; handle = ""; signedIn = false; login = .idle
        Keychain.delete("refresh")
        UserDefaults.standard.removeObject(forKey: "acc.name"); UserDefaults.standard.removeObject(forKey: "acc.handle")
    }

    // MARK: tokens
    private func refreshAccess() async -> Bool {
        guard !refresh.isEmpty, let r = try? await post("https://www.youtube.com/o/oauth2/token",
            ["refresh_token": refresh, "client_id": clientId, "client_secret": clientSecret, "grant_type": "refresh_token"]),
            let at = r.obj["access_token"] as? String else { return false }
        access = at
        accessUntil = Date().addingTimeInterval(max(60, (r.obj["expires_in"] as? Double) ?? 3600) - 120)
        return true
    }

    // MARK: TV calls
    private func tvCall(_ endpoint: String, _ extra: [String: Any]) async throws -> [String: Any] {
        guard signedIn else { throw AppError.msg(L("Chưa đăng nhập")) }
        for attempt in 0..<2 {
            if attempt > 0 || access.isEmpty || Date() > accessUntil { guard await refreshAccess() else { throw AppError.msg(L("Phiên đăng nhập đã hết hạn")) } }
            var body = extra
            body["context"] = ["client": ["clientName": "TVHTML5", "clientVersion": tvVersion, "hl": Lang.current == "en" ? "en" : "vi", "gl": "VN",
                                          "tvAppInfo": ["appQuality": "TV_APP_QUALITY_FULL_ANIMATION", "zylonLeftNav": true],
                                          "webpSupport": false, "animatedWebpSupport": false],
                               "user": ["enableSafetyMode": false]]
            let r = try await post("https://www.youtube.com/youtubei/v1/\(endpoint)?prettyPrint=false", body,
                headers: ["Authorization": "Bearer \(access)", "X-YouTube-Client-Name": "7", "X-YouTube-Client-Version": tvVersion])
            if r.status == 401 { continue }
            return r.obj
        }
        throw AppError.msg(L("Phiên đăng nhập đã hết hạn"))
    }

    func feed(_ browseId: String, continuation: String? = nil) async throws -> InnerTube.Page {
        var page = InnerTube.Page()
        var cont = continuation
        var dry = 0
        // TV pages often repeat videos or hold only Shorts: follow the token through a few empty pages
        for _ in 0..<6 {
            let r = try await tvCall("browse", cont.map { ["continuation": $0] } ?? ["browseId": browseId])
            let p = Parser.parse(r)
            page.videos += p.videos
            page.next = p.next
            dry = p.videos.isEmpty ? dry + 1 : 0
            if !page.videos.isEmpty || p.next == nil || dry >= 3 || p.next == cont { break }
            cont = p.next
        }
        return page
    }

    private func fetchName() async {
        guard let r = try? await tvCall("account/accounts_list", ["accountReadMask": ["returnOwner": true, "returnBrandAccounts": true, "returnPersonaAccounts": false]]),
              let ai = Parser.find(r, key: "accountItem") as? [String: Any] else { return }
        name = Parser.text(ai["accountName"]); handle = Parser.text(ai["channelHandle"])
        UserDefaults.standard.set(name, forKey: "acc.name"); UserDefaults.standard.set(handle, forKey: "acc.handle")
    }
}

enum Keychain {
    private static let service = "com.local.minitube.account"
    static func set(_ key: String, _ value: String) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
                                kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func delete(_ key: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key] as CFDictionary)
    }
}
