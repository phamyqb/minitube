// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI
import AVFoundation

@main
struct MiniTubeApp: App {
    @StateObject private var store = AppStore.shared
    @StateObject private var kids = KidsManager.shared
    @StateObject private var player = PlayerModel.shared
    @StateObject private var downloads = DownloadManager.shared
    @StateObject private var account = AccountService.shared
    @Environment(\.scenePhase) private var phase

    init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        DownloadManager.shared.store = AppStore.shared
        PlayerModel.shared.configure(store: AppStore.shared, kids: KidsManager.shared, downloads: DownloadManager.shared)
        Task { await InnerTube.shared.warmup() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store).environmentObject(kids).environmentObject(player).environmentObject(downloads).environmentObject(account)
                .preferredColorScheme(store.settings.theme == 1 ? .light : store.settings.theme == 2 ? .dark : nil)
                .id(store.settings.lang)
        }
        .onChange(of: phase) { _, p in
            if p != .active { store.flush(); player.saveProgress() }
            if p == .background { player.enterBackground() }
            if p == .active { player.enterForeground() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var kids: KidsManager
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var store: AppStore
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                TabView {
                    HomeView().miniInset().tabItem { Label(L("Trang chủ"), systemImage: "house") }
                    SearchView().miniInset().tabItem { Label(L("Tìm kiếm"), systemImage: "magnifyingglass") }
                    LibraryView().miniInset().tabItem { Label(L("Thư viện"), systemImage: "books.vertical") }
                    SettingsView().miniInset().tabItem { Label(L("Cài đặt"), systemImage: "gearshape") }
                }
                if player.video != nil {
                    ExpandablePlayer(size: CGSize(width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                                                  height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom),
                                     insets: geo.safeAreaInsets)
                        .ignoresSafeArea()
                        .transition(.move(edge: .bottom))
                }
            }
        }
        .overlay {
            if kids.lock != nil && !kids.parentActive { LockView().transition(.opacity) }
        }
        .onChange(of: kids.lock) { _, l in if l == nil { player.resumeAfterLockChange() } }
        .onReceive(clock) { _ in kids.objectWillChange.send() }
        .task {
            #if DEBUG
            if let id = ProcessInfo.processInfo.environment["MINI_AUTOPLAY"], VideoItem.isValidId(id) {   // UI-test hook, debug builds only
                player.open(VideoItem(id: id, title: id))
            }
            #endif
        }
    }
}
