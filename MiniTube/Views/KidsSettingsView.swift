// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Y Pham
// Based on NXT Retro Tube by Nguyễn Xuân Thông (GPL-3.0-only). See LICENSE and NOTICE.

import SwiftUI

struct KidsSettingsView: View {
    @EnvironmentObject var kids: KidsManager
    @EnvironmentObject var store: AppStore
    @State private var pinSheet: PinPurpose?
    @State private var word = ""
    @State private var addChannel = false

    var body: some View {
        Form {
            Section {
                Toggle(L("Bật chế độ trẻ em"), isOn: Binding(get: { kids.cfg.enabled }, set: { on in
                    if on && !kids.hasPin { pinSheet = .setNew } else { kids.cfg.enabled = on; if on { kids.unlockParent() } }
                }))
                Button(kids.hasPin ? L("Đổi mã PIN") : L("Đặt mã PIN")) { pinSheet = .setNew }
            } footer: { Text(L("Khi bật: Cài đặt cần mã PIN, video bị lọc theo quy tắc bên dưới, hết giờ sẽ khóa ứng dụng.")) }

            Section(L("Thời gian xem")) {
                Stepper(value: $kids.cfg.dailyMinutes, in: 0...480, step: 15) {
                    Text(kids.cfg.dailyMinutes == 0 ? L("Giới hạn mỗi ngày: không giới hạn") : "\(L("Giới hạn mỗi ngày")): \(kids.cfg.dailyMinutes) \(L("phút"))")
                }
                Toggle(L("Chỉ cho xem trong khung giờ"), isOn: $kids.cfg.scheduleOn)
                if kids.cfg.scheduleOn {
                    Stepper("\(L("Từ")) \(kids.cfg.startHour):00", value: $kids.cfg.startHour, in: 0...23)
                    Stepper("\(L("Đến")) \(kids.cfg.endHour):00", value: $kids.cfg.endHour, in: 0...23)
                }
                Stepper(value: $kids.cfg.eyeBreakMin, in: 0...120, step: 5) {
                    Text(kids.cfg.eyeBreakMin == 0 ? L("Nhắc nghỉ mắt: tắt") : "\(L("Nhắc nghỉ mắt sau")) \(kids.cfg.eyeBreakMin) \(L("phút"))")
                }
                Button(L("Thêm 15 phút hôm nay")) { kids.addBonus(minutes: 15) }
                LabeledContent(L("Đã xem hôm nay"), value: "\(kids.todaySeconds / 60) \(L("phút"))")
            }

            Section(L("Nội dung")) {
                Toggle(L("Chế độ hạn chế của YouTube"), isOn: $kids.cfg.safety)
                Toggle(L("Chỉ xem kênh đã duyệt"), isOn: $kids.cfg.approvedOnly)
            }

            Section(L("Kênh đã duyệt")) {
                ForEach(kids.cfg.approved) { c in HStack { Avatar(url: c.avatar, name: c.name, size: 30); Text(c.name) } }
                    .onDelete { kids.cfg.approved.remove(atOffsets: $0) }
                Button { addChannel = true } label: { Label(L("Thêm kênh"), systemImage: "plus") }
            }

            Section(L("Từ khóa cấm")) {
                ForEach(kids.cfg.banned, id: \.self) { Text($0) }.onDelete { kids.cfg.banned.remove(atOffsets: $0) }
                HStack { TextField(L("Thêm từ khóa (không phân biệt dấu)"), text: $word)
                    Button(L("Thêm")) { let w = word.trimmingCharacters(in: .whitespaces); if !w.isEmpty { kids.cfg.banned.append(w) }; word = "" }.disabled(word.isEmpty) }
            }

            Section(L("Thời gian xem 14 ngày qua")) {
                let days = (0..<14).compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: Date()) }
                ForEach(days, id: \.self) { d in
                    let s = kids.cfg.daily[KidsManager.dayKey(d)] ?? 0
                    if s > 0 { LabeledContent(d.formatted(date: .abbreviated, time: .omitted), value: "\(s / 60) \(L("phút"))") }
                }
            }

            Section(L("Video đã xem gần đây")) {
                if kids.cfg.recent.isEmpty { Text(L("Chưa có")).foregroundStyle(.secondary) }
                ForEach(kids.cfg.recent.prefix(30)) { v in
                    HStack { Thumb(url: v.thumb).frame(width: 80).clipShape(RoundedRectangle(cornerRadius: 6)); VStack(alignment: .leading) { Text(v.title).font(.footnote).lineLimit(2); Text(v.channel).font(.caption2).foregroundStyle(.secondary) } }
                }
                if !kids.cfg.recent.isEmpty { Button(L("Xóa danh sách"), role: .destructive) { kids.cfg.recent = [] } }
            }
        }
        .navigationTitle(L("Chế độ trẻ em"))
        .sheet(item: $pinSheet) { p in PinSheet(purpose: p) { ok in if ok && p == .setNew { kids.cfg.enabled = true; kids.unlockParent() } }.environmentObject(kids) }
        .sheet(isPresented: $addChannel) { ApproveChannelSheet() }
        .onDisappear { kids.lockParent() }
    }
}

struct ApproveChannelSheet: View {
    @EnvironmentObject var kids: KidsManager
    @Environment(\.dismiss) var dismiss
    @State private var q = ""
    @State private var results: [ChannelItem] = []
    @State private var busy = false
    var body: some View {
        NavigationStack {
            List(results) { c in
                Button {
                    if !kids.cfg.approved.contains(where: { $0.id == c.id }) { kids.cfg.approved.append(c) }
                } label: {
                    HStack(spacing: 12) {
                        Avatar(url: c.avatar, name: c.name, size: 40)
                        VStack(alignment: .leading) { Text(c.name).foregroundStyle(.primary); Text(c.subsText).font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        if kids.cfg.approved.contains(where: { $0.id == c.id }) { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    }
                }
            }
            .overlay { if busy { ProgressView() } else if results.isEmpty { EmptyState(icon: "magnifyingglass", text: L("Tìm tên kênh để duyệt")) } }
            .searchable(text: $q, prompt: L("Tên kênh"))
            .onSubmit(of: .search) {
                busy = true
                Task { var f = InnerTube.SearchFilter(); f.channelsOnly = true
                    results = (try? await InnerTube.shared.search(q, filter: f))?.channels ?? []; busy = false }
            }
            .navigationTitle(L("Thêm kênh")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(L("Xong")) { dismiss() } }
        }
    }
}

/// Full-screen lock when the daily limit is reached / outside the allowed hours
struct LockView: View {
    @EnvironmentObject var kids: KidsManager
    @State private var pin: PinPurpose?
    var body: some View {
        ZStack {
            LinearGradient(colors: [.indigo, .purple], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: kids.lock == .schedule ? "moon.stars.fill" : "hourglass").font(.system(size: 64))
                Text(kids.lock == .schedule ? L("Ngoài giờ xem rồi") : L("Hết giờ xem hôm nay")).font(.title.bold())
                Text(kids.lock == .schedule ? "\(L("Mở lại lúc")) \(kids.cfg.startHour):00" : L("Hẹn gặp lại con vào ngày mai nhé!")).font(.subheadline)
                Button(L("Phụ huynh")) { pin = .unlockApp }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.indigo).padding(.top, 20)
            }.foregroundStyle(.white)
        }
        .sheet(item: $pin) { p in PinSheet(purpose: p) { ok in if ok { kids.addBonus(minutes: 15); kids.unlockParent() } }.environmentObject(kids) }
    }
}
