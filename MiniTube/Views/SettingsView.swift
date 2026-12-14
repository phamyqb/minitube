// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var kids: KidsManager
    @EnvironmentObject var account: AccountService
    @State private var showLogin = false
    @State private var pinFor: PinPurpose?
    @State private var goKids = false
    @State private var editingChips = false

    var body: some View {
        NavigationStack {
            Form {
                if !kids.cfg.enabled || kids.parentActive {
                    Section {
                        if account.signedIn {
                            HStack(spacing: 12) {
                                Image(systemName: "person.crop.circle.fill").font(.largeTitle).foregroundStyle(.tint)
                                VStack(alignment: .leading) { Text(account.name.isEmpty ? L("Đã đăng nhập") : account.name).font(.headline); if !account.handle.isEmpty { Text(account.handle).font(.caption).foregroundStyle(.secondary) } }
                            }
                            Button(L("Đăng xuất"), role: .destructive) { account.signOut() }
                        } else {
                            Button { showLogin = true; account.startLogin() } label: { Label(L("Đăng nhập tài khoản YouTube"), systemImage: "person.crop.circle.badge.plus") }
                        }
                    } header: { Text(L("Tài khoản YouTube")) } footer: { Text(L("Đăng nhập để xem trang chủ cá nhân, kênh đã đăng ký, lịch sử, video đã thích và Xem sau của tài khoản.")) }
                }
                Section(L("Giao diện")) {
                    Picker(L("Ngôn ngữ"), selection: $store.settings.lang) { Text("Tiếng Việt").tag("vi"); Text("English").tag("en") }
                    Picker(L("Chủ đề"), selection: $store.settings.theme) { Text(L("Theo hệ thống")).tag(0); Text(L("Sáng")).tag(1); Text(L("Tối")).tag(2) }
                    NavigationLink(L("Tab trang chủ")) { ChipsEditor() }
                }
                Section(L("Phát video")) {
                    Picker(L("Chất lượng tối đa"), selection: $store.settings.maxQuality) {
                        Text(L("Tự động")).tag(0); Text("1080p").tag(1080); Text("720p").tag(720); Text("480p").tag(480); Text("360p").tag(360)
                    }
                    Picker(L("Tốc độ mặc định"), selection: $store.settings.rate) { ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { Text(verbatim: rateLabel($0)).tag($0) } }
                    Picker(L("Phụ đề mặc định"), selection: $store.settings.subtitleLang) {
                        Text(L("Tắt")).tag(""); Text("Tiếng Việt").tag("vi"); Text("English").tag("en"); Text("中文").tag("zh"); Text("日本語").tag("ja"); Text("한국어").tag("ko")
                    }
                    Toggle(L("Tự phát video tiếp theo"), isOn: $store.settings.autoplay)
                    Toggle(L("Hình trong hình (tự bật khi thoát app)"), isOn: $store.settings.pip)
                    Toggle(L("Nghe nền khi tắt màn hình"), isOn: $store.settings.backgroundAudio)
                    Toggle(L("Bỏ qua quảng cáo trong video (SponsorBlock)"), isOn: $store.settings.sponsorBlock)
                    Toggle(L("Ẩn video ngắn từ 60 giây trở xuống"), isOn: $store.settings.hideUnder60)
                }
                Section(L("Tải về")) {
                    Picker(L("Chất lượng tải"), selection: $store.settings.downloadKbps) {
                        Text(L("Thấp (≈360p)")).tag(800); Text(L("Vừa (≈480p)")).tag(1200); Text(L("Cao (≈720p)")).tag(2000); Text(L("Rất cao (≈1080p)")).tag(4500)
                    }
                }
                Section(L("Chế độ trẻ em")) {
                    Button {
                        if kids.parentActive || !kids.hasPin { goKids = true } else { pinFor = .enterSettings }
                    } label: {
                        HStack { Label(L("Cài đặt chế độ trẻ em"), systemImage: "figure.and.child.holdinghands"); Spacer(); Text(kids.cfg.enabled ? L("Đang bật") : L("Tắt")).foregroundStyle(.secondary) }
                    }.foregroundStyle(.primary)
                }
                Section(L("Dữ liệu")) {
                    Button(L("Xóa lịch sử xem"), role: .destructive) { store.history = [] }
                    Button(L("Xóa lịch sử tìm kiếm"), role: .destructive) { UserDefaults.standard.removeObject(forKey: "recentSearches") }
                }
                Section(L("Giới thiệu")) {
                    Text(L("Bản iOS viết lại bằng SwiftUI, dựa trên logic của NXT Retro Tube (tác giả Nguyễn Xuân Thông, GPL-3.0). Dùng cá nhân, học tập."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(L("Không có Shorts: mọi danh sách đều đã lọc bỏ Shorts.")).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .sheet(isPresented: $showLogin) { LoginSheet().environmentObject(account) }
            .navigationTitle(L("Cài đặt"))
            .navigationDestination(isPresented: $goKids) { KidsSettingsView() }
            .sheet(item: $pinFor) { p in
                PinSheet(purpose: p) { ok in if ok { if p == .enterSettings { kids.unlockParent(); goKids = true } } }.environmentObject(kids)
            }
        }
    }
}

struct ChipsEditor: View {
    @EnvironmentObject var store: AppStore
    @State private var name = ""
    @State private var query = ""
    var body: some View {
        List {
            Section(L("Các tab từ khóa")) {
                ForEach($store.settings.chips) { $c in
                    VStack(alignment: .leading) { TextField(L("Tên tab"), text: $c.name).font(.body.weight(.semibold)); TextField(L("Từ khóa tìm kiếm"), text: $c.query).font(.footnote).foregroundStyle(.secondary) }
                }
                .onDelete { store.settings.chips.remove(atOffsets: $0) }
                .onMove { store.settings.chips.move(fromOffsets: $0, toOffset: $1) }
            }
            Section(L("Thêm tab")) {
                TextField(L("Tên tab"), text: $name)
                TextField(L("Từ khóa tìm kiếm"), text: $query)
                Button(L("Thêm")) { store.settings.chips.append(Chip(name: name, query: query.isEmpty ? name : query)); name = ""; query = "" }.disabled(name.isEmpty)
            }
        }
        .navigationTitle(L("Tab trang chủ")).toolbar { EditButton() }
    }
}

// MARK: - PIN

enum PinPurpose: String, Identifiable { case enterSettings, setNew, unlockApp, disable; var id: String { rawValue } }

struct PinSheet: View {
    let purpose: PinPurpose
    var done: (Bool) -> Void
    @EnvironmentObject var kids: KidsManager
    @Environment(\.dismiss) var dismiss
    @State private var pin = ""
    @State private var first = ""
    @State private var error = false
    @State private var tickCount = 0
    private var creating: Bool { purpose == .setNew }

    var body: some View {
        VStack(spacing: 22) {
            Text(title).font(.headline).padding(.top, 30)
            HStack(spacing: 14) { ForEach(0..<4, id: \.self) { i in Circle().fill(i < pin.count ? Color.primary : Color.gray.opacity(0.3)).frame(width: 16, height: 16) } }
                .modifier(Shake(shake: error))
            Text(kids.pinLockRemaining > 0 && !creating ? "\(L("Thử lại sau")) \(kids.pinLockRemaining) \(L("giây"))" : (error ? L("Sai mã PIN") : " ")).font(.footnote).foregroundStyle(.red)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 14) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "⌫"], id: \.self) { k in
                    if k.isEmpty { Color.clear.frame(height: 60) }
                    else { Button { tap(k) } label: { Text(k).font(.title.weight(.medium)).frame(maxWidth: .infinity, minHeight: 60).background(Color.gray.opacity(0.15), in: Circle()) }.foregroundStyle(.primary) }
                }
            }.padding(.horizontal, 40)
            Button(L("Hủy")) { done(false); dismiss() }.padding(.bottom, 20)
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(purpose == .unlockApp)
        .onReceive(Timer.publish(every: 1, on: .main, in: .common).autoconnect()) { _ in tickCount += 1 }
    }

    private var title: String {
        creating ? (first.isEmpty ? L("Đặt mã PIN 4 số cho phụ huynh") : L("Nhập lại mã PIN")) : L("Nhập mã PIN phụ huynh")
    }

    private func tap(_ k: String) {
        if k == "⌫" { if !pin.isEmpty { pin.removeLast() }; return }
        if !creating && kids.pinLockRemaining > 0 { return }
        guard pin.count < 4 else { return }
        pin += k
        guard pin.count == 4 else { return }
        if creating {
            if first.isEmpty { first = pin; pin = "" }
            else if first == pin { kids.setPin(pin); done(true); dismiss() }
            else { fail(); first = "" }
        } else {
            if kids.verify(pin) { done(true); dismiss() } else { fail() }
        }
    }
    private func fail() { withAnimation(.default) { error = true }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { pin = ""; error = false } }
}

struct Shake: ViewModifier {
    var shake: Bool
    func body(content: Content) -> some View { content.offset(x: shake ? 8 : 0).animation(shake ? .default.repeatCount(4, autoreverses: true).speed(6) : .default, value: shake) }
}

struct LoginSheet: View {
    @EnvironmentObject var account: AccountService
    @Environment(\.dismiss) var dismiss
    @Environment(\.openURL) var openURL
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Image(systemName: "tv.and.mediabox").font(.system(size: 46)).foregroundStyle(.tint).padding(.top, 20)
                switch account.login {
                case .idle:
                    ProgressView()
                case .working(let m):
                    ProgressView(); Text(m).foregroundStyle(.secondary)
                case .code(let code, let url):
                    Text(L("Mở trang bên dưới trên điện thoại hoặc máy tính, rồi nhập mã này:")).multilineTextAlignment(.center).font(.subheadline)
                    Text(code).font(.system(size: 34, weight: .bold, design: .monospaced)).textSelection(.enabled)
                        .padding(.horizontal, 18).padding(.vertical, 10).background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                    HStack {
                        Button { UIPasteboard.general.string = code } label: { Label(L("Sao chép mã"), systemImage: "doc.on.doc") }.buttonStyle(.bordered)
                        Button { if let u = URL(string: url) { openURL(u) } } label: { Label(L("Mở trang đăng nhập"), systemImage: "safari") }.buttonStyle(.borderedProminent)
                    }
                    Text(url).font(.caption).foregroundStyle(.secondary)
                    ProgressView(L("Đang chờ bạn xác nhận…")).padding(.top, 6)
                case .error(let m):
                    Image(systemName: "exclamationmark.triangle").font(.title)
                    Text(m).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button(L("Thử lại")) { account.startLogin() }.buttonStyle(.borderedProminent)
                }
                Spacer()
            }
            .padding()
            .navigationTitle(L("Đăng nhập YouTube")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("Đóng")) { account.cancelLogin(); dismiss() } } }
            .onChange(of: account.signedIn) { _, ok in if ok { dismiss() } }
            .onAppear { if case .error = account.login { account.startLogin() } }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(false)
    }
}
