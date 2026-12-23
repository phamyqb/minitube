# Mini Tube — Android

Bản Android native của Mini Tube: viết bằng Kotlin, Jetpack Compose (Material 3) và Media3 ExoPlayer.
Ứng dụng gọi YouTube theo đúng cách của bản iOS ở thư mục gốc, tức qua InnerTube, API nội bộ của YouTube.
Dự án chỉ để dùng cá nhân/học tập; dùng InnerTube vi phạm Điều khoản dịch vụ của YouTube.

## Cài đặt

Cần JDK 17+ và Android SDK (Android Studio cài sẵn cả hai). Trên điện thoại, bật *Tùy chọn nhà phát triển → Gỡ lỗi USB*.

```bash
./scripts/install-android.sh                    # bản release, cài lên máy đang cắm
./scripts/install-android.sh --emulator Pixel_7 # bật emulator (nếu chưa chạy) rồi cài
./scripts/install-android.sh --debug            # bản debug, build nhanh hơn
./scripts/install-android.sh --list             # xem thiết bị/emulator
./scripts/install-android.sh --build-only       # chỉ build APK (app/build/outputs/apk/…)
./scripts/install-android.sh --app-id com.ban.minitube   # đổi package để cài song song
```

Có thể mở thư mục `MiniTube-Android/` bằng Android Studio và bấm Run.

Bản release được ký bằng debug key để cài trực tiếp. Muốn phát hành thật thì phải thêm `signingConfig` riêng.

## Tính năng (giống bản iOS)

- Trang chủ: Gợi ý (dựa trên kênh đăng ký và lịch sử), Xem tiếp, Đăng ký, các chip chủ đề tự chọn, trang chủ của tài khoản.
- Tìm kiếm: gợi ý từ khóa, lịch sử tìm kiếm, bộ lọc (loại, thời lượng, ngày tải lên, sắp xếp), kênh hiện ở đầu kết quả.
- Trang kênh: đăng ký kênh lưu trên máy, nhập danh sách đăng ký từ Google Takeout (CSV).
- Trình phát (HLS):
  - Chất lượng, tốc độ, phụ đề, chương.
  - Chạm hai lần để tua ±10 giây.
  - Khóa điều khiển, toàn màn hình xoay ngang.
  - Mini player: vuốt xuống để thu nhỏ.
  - Hình trong hình (tự bật khi về màn hình chính).
  - Nghe nền có thông báo/điều khiển trên màn hình khóa.
  - Hẹn giờ tắt, tự phát video tiếp theo.
  - SponsorBlock tự bỏ qua đoạn tài trợ.
- Bình luận (kèm phản hồi, sắp xếp) và live chat cho video trực tiếp.
- Thư viện: lịch sử xem, Xem sau, danh sách phát, video đã tải về (xem offline).
- Đăng nhập YouTube bằng mã thiết bị (kiểu YouTube TV). Token được mã hóa bằng Android Keystore.
- Chế độ trẻ em:
  - Mã PIN phụ huynh.
  - Chỉ xem kênh đã duyệt, chặn từ khóa.
  - Giới hạn thời gian mỗi ngày, nhắc nghỉ mắt, giờ đi ngủ, thống kê 14 ngày.
- Giao diện sáng/tối, tiếng Việt/English, lưới nhiều cột trên tablet.

## Cấu trúc

```
app/src/main/java/com/local/minitube/
  core/     InnerTube (gọi API), Parser (JSON → model), Store (dữ liệu lưu trên máy),
            Account (OAuth), Comments, LiveChat, Kids, Services (SponsorBlock, tải về), L10n
  player/   PlayerModel (ExoPlayer + trạng thái), PlaybackService (MediaSession, nghe nền)
  ui/       Compose: Home, Search/Channel, Library, Settings, Kids, Comments, Player, MainActivity
```

Mỗi file Kotlin trong `core/` tương ứng với file Swift cùng tên trong `MiniTube/Core/`. Khi YouTube đổi API, sửa ở cả hai bên.

Dữ liệu (lịch sử, danh sách phát, cài đặt…) được lưu dạng JSON trong bộ nhớ riêng của app. Video tải về nằm trong `files/downloads` (cache của Media3).

## Kiểm thử

```bash
./gradlew :app:testDebugUnitTest   # test Parser/searchParams/comments
```

## Hạn chế đã biết

- InnerTube không chính thức: khi YouTube đổi phiên bản client hoặc bắt buộc PO token thì có thể phải cập nhật hằng số trong `InnerTube.kt`.
- Giống bản iOS, ảnh đại diện kênh trong trình phát chỉ hiện với kênh đã đăng ký; kênh khác hiện chữ cái đầu.
- Tải về dùng stream HLS: nếu link hết hạn giữa chừng, app lấy link mới rồi tải tiếp (tối đa 3 lần).
