// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI
import AVFoundation

@main
struct MiniTubeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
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
        DownloadManager.shared.validate()
        PlayerModel.shared.configure(store: AppStore.shared, kids: KidsManager.shared, downloads: DownloadManager.shared)
        Task { await InnerTube.shared.warmup() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store).environmentObject(kids).environmentObject(player).environmentObject(downloads).environmentObject(account).environmentObject(AppRouter.shared)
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

/// iPhone: the app stays portrait; landscape is only allowed while the player is open (see PlayerModel.updateOrientationLock).
/// iPad: every orientation, always.
final class AppDelegate: NSObject, UIApplicationDelegate {
    @MainActor static var orientations: UIInterfaceOrientationMask = .portrait
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { UIDevice.current.userInterfaceIdiom == .pad ? .all : Self.orientations }
    }
}

/// Lets the Home header switch tabs and hand a query to the Search tab.
@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var tab = 0
    @Published var query: String?
}

struct RootView: View {
    @EnvironmentObject var router: AppRouter
    @EnvironmentObject var kids: KidsManager
    @EnvironmentObject var player: PlayerModel
    @EnvironmentObject var store: AppStore
    private let clock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                TabView(selection: $router.tab) {
                    HomeView().miniInset().tabItem { Label(L("Trang chủ"), systemImage: "house") }.tag(0)
                    SearchView().miniInset().tabItem { Label(L("Tìm kiếm"), systemImage: "magnifyingglass") }.tag(1)
                    LibraryView().miniInset().tabItem { Label(L("Thư viện"), systemImage: "books.vertical") }.tag(2)
                    SettingsView().miniInset().tabItem { Label(L("Cài đặt"), systemImage: "gearshape") }.tag(3)
                }
                // Locked player: the app underneath (including the bottom tab bar) must not react to taps.
                .allowsHitTesting(!player.locked)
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
                if ProcessInfo.processInfo.environment["MINI_FULLSCREEN"] != nil { try? await Task.sleep(nanoseconds: 6_000_000_000); player.setFullscreen(true); if ProcessInfo.processInfo.environment["MINI_CHAT"] != nil { try? await Task.sleep(nanoseconds: 3_000_000_000); player.chatOpen = true } }
            }
            #endif
        }
    }
}
