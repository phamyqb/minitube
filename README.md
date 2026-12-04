# Mini Tube

Ứng dụng xem YouTube **native cho iPhone/iPad** (SwiftUI, iOS 17+), không quảng cáo, **không có Shorts**, có chế độ trẻ em.
Viết lại từ NXT Retro Tube (C/SDL2 cho máy chơi game cầm tay, tác giả Nguyễn Xuân Thông) —
giữ cách gọi YouTube và các tính năng, thay toàn bộ phần giao diện/phát video bằng thành phần của iOS.

> Dự án cá nhân / học tập, **không phải app chính thức của YouTube**. Xem mục [Lưu ý quan trọng](#lưu-ý-quan-trọng).

## Tính năng

| Nhóm | Có gì |
|---|---|
| **Xem** | Thanh trên cùng giống YouTube (logo, tìm kiếm ngay tại trang chủ, tài khoản) · Trang chủ theo tab từ khóa tự chỉnh · Gợi ý (theo video đã xem) · Xem tiếp · Đăng ký · Tìm kiếm có gợi ý và bộ lọc (ngày, thời lượng, sắp xếp, chỉ kênh) · Trang kênh |
| **Phát** | HLS tới 1080p qua AVPlayer · đổi chất lượng không ngắt tiếng · tốc độ 0.5–2x · phụ đề (nhiều ngôn ngữ) · chương · tua ±10 giây (chạm đúp) · hẹn giờ tắt · tự phát tiếp · nhớ vị trí xem |
| **Kiểu YouTube** | Vuốt xuống để thu nhỏ thành mini player, vuốt lên để mở lại, vuốt ngang hoặc ✕ để tắt · vuốt lên trên video để vào toàn màn hình, vuốt xuống để thoát · **hình trong hình (PiP)**, tự bật khi thoát app (bật/tắt trong Cài đặt) · nghe nền khi tắt màn hình · điều khiển trên màn hình khóa |
| **Thư viện** | Lịch sử · Xem sau · danh sách phát · đăng ký kênh (nhập `subscriptions.csv` từ Google Takeout) · **tải về xem offline** |
| **Tài khoản** | Đăng nhập YouTube bằng mã thiết bị (như đăng nhập trên TV): trang chủ cá nhân, đăng ký, lịch sử, đã thích, Xem sau |
| **Trẻ em** | PIN phụ huynh · giới hạn phút/ngày · khung giờ · nhắc nghỉ mắt · chỉ kênh đã duyệt · từ khóa cấm (không phân biệt dấu) · Restricted Mode của YouTube · xem lại video con đã xem |
| **Khác** | Tiếng Việt / English · sáng / tối · SponsorBlock · **không Shorts**: mọi danh sách đều lọc, kèm tùy chọn ẩn clip ≤ 60 giây |

## Chạy thử trên simulator

```bash
brew install xcodegen          # một lần
./scripts/install-device.sh --simulator
```

Hoặc mở bằng Xcode: `xcodegen generate && open MiniTube.xcodeproj`, chọn một iPhone simulator rồi Run.

## Cài lên iPhone thật

Cần: Mac có Xcode 15+, một Apple ID (miễn phí cũng được), cáp USB.

**Một lần trên điện thoại**
1. Cắm cáp, mở khóa máy, bấm **Tin cậy / Trust**.
2. Bật **Cài đặt ▸ Quyền riêng tư & Bảo mật ▸ Chế độ nhà phát triển** (máy sẽ khởi động lại).

**Một lần trên Mac:** Xcode ▸ Settings ▸ Accounts ▸ đăng nhập Apple ID.

**Cài**
```bash
./scripts/install-device.sh            # tự tìm iPhone đã ghép đôi và Team trong Xcode
```

Script tự: tìm máy → tìm Team → build bản **Release** → ký → cài → mở app. Lần đầu nếu máy từ chối mở app:
**Cài đặt ▸ Cài đặt chung ▸ VPN & Quản lý thiết bị ▸ (Apple ID của bạn) ▸ Tin cậy**.

| Lệnh | Việc |
|---|---|
| `./scripts/install-device.sh --list` | Liệt kê máy và Team, không làm gì khác |
| `--device "iPhone" ` | Chọn máy theo tên hoặc UDID (khi cắm nhiều máy) |
| `--team ABCDE12345` | Chọn Team (khi có nhiều Team) |
| `--bundle-id com.ban.minitube` | Dùng bundle id riêng (cần nếu `com.local.minitube` đã bị dùng) |
| `--build-only` | Chỉ build và ký, không cài |
| `--no-launch` | Cài xong không mở |
| `--debug` | Build Debug thay vì Release |
| `--simulator` | Chạy trên simulator |

**Apple ID miễn phí:** app hết hạn sau **7 ngày** (không mở được nữa, dữ liệu vẫn còn) — chạy lại script để gia hạn. Tài khoản Developer trả phí: 1 năm.

## Lưu ý quan trọng

- **Không chính thức.** App lấy luồng video bằng cách giả lập client YouTube (visionOS cho trình phát, TV cho tài khoản).
  Có thể trái điều khoản dịch vụ của YouTube và có thể hỏng khi YouTube thay đổi. Khi hỏng, sửa trong `MiniTube/Core/InnerTube.swift`.
- **Đăng nhập tài khoản:** dùng client OAuth công khai của YouTube TV (lấy từ app gốc). Google có thể yêu cầu xác minh hoặc hạn chế
  tài khoản dùng client không chính thức → **nên dùng tài khoản phụ**, đừng dùng tài khoản chính quan trọng.
  Token đăng nhập nằm trong **Keychain** (chỉ trên máy này, không đồng bộ iCloud). Đăng xuất để xóa.
- **Chế độ trẻ em là lớp lọc trong app, không phải kiểm soát của hệ điều hành.** Trẻ vẫn có thể thoát app, dùng Safari/app YouTube,
  đổi giờ hệ thống để làm mới giới hạn ngày, hoặc xóa và cài lại app. Muốn chặt hơn, kết hợp **Thời gian sử dụng (Screen Time)** hoặc
  **Truy cập được hướng dẫn (Guided Access)** của iOS. PIN 4 số, sai 5 lần liên tiếp sẽ bị khóa 30 giây, tăng dần.
- **Dữ liệu rời máy:** chỉ gửi tới YouTube/Google (tìm kiếm, phát, đăng nhập), `suggestqueries.google.com` (gợi ý khi gõ),
  và `sponsor.ajay.app` (4 ký tự đầu của mã băm video, để lấy đoạn quảng cáo). Không có thống kê, không có thư viện bên thứ ba.
  Lịch sử, danh sách phát, cấu hình trẻ em lưu trong thư mục riêng của app (không mã hóa riêng, nằm trong bản sao lưu thiết bị).
- Bản Release không còn công cụ kiểm thử; app chỉ xin quyền phát nền (`audio`), kết nối HTTPS (không có ngoại lệ ATS).

## Cấu trúc

```
MiniTube/
  App.swift                 điểm vào, RootView, tab + mini player
  Core/
    InnerTube.swift         gọi YouTube: tìm kiếm, kênh, liên quan, player (VISIONOS → HLS), gợi ý
    Parser.swift            đọc JSON, lọc Shorts, tile của YouTube TV
    Account.swift           đăng nhập mã thiết bị, token (Keychain), feed của tài khoản
    Store.swift             cài đặt, lịch sử, đăng ký, danh sách phát, chế độ trẻ em (KidsManager)
    Services.swift          SponsorBlock, tải offline (AVAssetDownloadURLSession)
    L10n.swift              bảng dịch English (khóa là tiếng Việt)
  Player/
    PlayerModel.swift       trạng thái phát, PiP, phụ đề, chất lượng, hẹn giờ, màn hình khóa
    PlayerView.swift        lớp video, điều khiển, khung vuốt thu nhỏ/mở rộng
  Views/                    Home, Search + Channel, Library, Settings, Kids
MiniTubeUITests/            kiểm thử cử chỉ (vuốt thu nhỏ/mở rộng/toàn màn hình), tìm kiếm từ trang chủ và màn hình đăng nhập
scripts/install-device.sh   build + ký + cài lên máy thật hoặc simulator
project.yml                 mô tả project cho xcodegen (MiniTube.xcodeproj được sinh ra, không commit)
```

## Kiểm thử

```bash
xcodegen generate
xcodebuild test -project MiniTube.xcodeproj -scheme MiniTube \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO
```

Biến `MINI_AUTOPLAY=<videoId>` (chỉ bản Debug) tự mở một video khi khởi chạy, dùng trong UI test.

## Xử lý sự cố

| Triệu chứng | Cách xử lý |
|---|---|
| `No paired iPhone/iPad found` | Cắm cáp, mở khóa, bấm Tin cậy; kiểm tra `--list` |
| `bundle identifier is not available` | `BUNDLE_ID=com.ban.minitube ./scripts/install-device.sh` |
| Cài xong nhưng không mở được | Tin cậy nhà phát triển trong VPN & Quản lý thiết bị; bật Chế độ nhà phát triển |
| Video không tải / "Sign in to confirm you're not a bot" | Kéo để làm mới; app tự xin lại visitor id. Nếu vẫn lỗi, đợi hoặc đổi mạng |
| Tab "Của bạn" trống sau khi đăng nhập | Đăng xuất rồi đăng nhập lại; YouTube đổi cấu trúc thì sửa `Parser.tile` |
| App ngừng mở sau 7 ngày | Apple ID miễn phí: chạy lại script để ký lại |

## Giấy phép và ghi công

Copyright (C) 2026 Y Pham. **GPL-3.0-only** — xem [`LICENSE`](LICENSE) và [`NOTICE`](NOTICE). Mỗi file Swift có dòng `SPDX-License-Identifier: GPL-3.0-only`.

- Mini Tube là bản viết lại dựa sát vào logic của **NXT Retro Tube** của **Nguyễn Xuân Thông** (GPL-3.0-only): cách gọi YouTube,
  đăng nhập thiết bị, chế độ trẻ em, SponsorBlock. Không sao chép mã nguồn, font hay thư viện của bản gốc; icon do tự vẽ.
- Nếu bạn chia sẻ hoặc phát hành lại: giữ GPL-3.0, ghi công tác giả gốc và đưa mã nguồn cho người nhận.
- Không đưa lên App Store nếu chưa được tác giả gốc đồng ý (GPL-3.0 không hợp với điều khoản App Store, và app giả lập client YouTube).
- Dữ liệu [SponsorBlock](https://sponsor.ajay.app) lấy qua API khi chạy, giấy phép CC BY-NC-SA 4.0 (không dùng thương mại), không nằm trong repo.
- Không liên kết với YouTube hay Google.
