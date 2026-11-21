# Copy Cat

Copy Cat là ứng dụng macOS để chụp một vùng màn hình, chỉnh sửa ảnh và dịch ngay phần chữ trong ảnh. Ứng dụng hỗ trợ máy Mac dùng Apple Silicon hoặc Intel chạy macOS 15.2 trở lên.

[Tải Copy Cat từ GitHub Releases](https://github.com/Duy-Company/copy-cat/releases/latest)

## Tính năng

- **Chụp vùng bằng phím tắt.** Mặc định là **⌘⇧D**. Có thể đổi phím tắt hoặc dùng **Replace macOS Screenshot** để chọn **⌘⇧4**.
- **Chọn, sao chép và dịch chữ trên ảnh.** Kéo để chọn chữ, nhấn **⌘C** để sao chép hoặc bấm biểu tượng dịch. Copy Cat cũng nhận dạng mã QR và mã vạch.
- **Chú thích ảnh.** Vẽ tự do, thêm mũi tên, hình chữ nhật, chữ, số thứ tự hoặc làm mờ vùng ảnh. Có thể di chuyển, đổi kích thước chú thích, hoàn tác và làm lại.
- **Thêm khung cho ảnh.** Chọn Minimal, Gradient, Night, Window, Browser hoặc Paper. Rê chuột để xem mẫu, bấm để áp dụng ngay. Copy Cat nhớ mẫu cuối và cho phép chỉnh khoảng đệm, bóng đổ trong **Settings → Frames**.
- **Sao chép, lưu hoặc ghim.** **Copy Image** đưa PNG vào clipboard, **Save** lưu PNG vào thư mục đã chọn, còn **Pin** giữ ảnh trong cửa sổ nổi. Cả ba dùng ảnh đã ghép chú thích và khung.
- **Mở cùng macOS.** **Launch at Login** bật mặc định và có thể tắt trong **Settings → General**. Có thể ẩn biểu tượng Copy Cat trên thanh menu trong cùng mục.

## Cài đặt và sử dụng

1. Mở tệp `.dmg` và kéo **Copy Cat** vào **Applications**. Mở app từ thư mục này.
2. Cho phép Copy Cat chụp màn hình trong **System Settings → Privacy & Security → Screen & System Audio Recording**. Làm theo hướng dẫn mở lại ứng dụng nếu macOS yêu cầu.
3. Bấm **⌘⇧D**, rồi kéo để chọn vùng. Giữ **Shift** để chọn hình vuông, giữ **Space** để dời vùng đang chọn hoặc nhấn **Esc** để hủy.
4. Để dịch chữ, chọn ngôn ngữ và tải gói dịch của Apple trong **Settings → Translation**. Mặc định Copy Cat ưu tiên tiếng Việt và tiếng Anh.

Chọn **Check for Updates…** trong menu Copy Cat hoặc **Settings → About** để tải và cài bản cập nhật trong app.

## Build và phát hành

Mở `Copy Cat.xcodeproj` bằng Xcode 26 trở lên. Bản Debug dùng bundle ID riêng để tách cấu hình và quyền chụp màn hình khỏi bản phát hành.

Để build DMG thử nghiệm trên máy, cài `dmgbuild==1.6.7` trong môi trường Python, rồi chạy:

```sh
scripts/build-dmg.sh 1.0.0
```

GitHub Actions chạy khi đẩy tag dạng `1.0.0`. Workflow build một DMG universal, ký app và DMG bằng **Developer ID Application**, gửi notarization cho Apple và đính kèm ticket vào DMG. Sparkle ký DMG cùng feed `appcast.xml` để Copy Cat có thể xác minh bản cập nhật. Release công khai chứa DMG cài đặt và feed OTA.

Cấu hình các GitHub Actions secrets sau trước khi chạy phát hành.

| Secret | Giá trị |
| --- | --- |
| `MACOS_CERTIFICATE_P12_BASE64` | Chứng chỉ Developer ID Application và khóa riêng xuất thành `.p12`, mã hóa Base64 |
| `MACOS_CERTIFICATE_PASSWORD` | Mật khẩu của tệp `.p12` |
| `APPLE_NOTARY_KEY_BASE64` | Khóa API App Store Connect dạng `.p8`, mã hóa Base64 |
| `APPLE_NOTARY_KEY_ID` | Key ID của khóa API |
| `APPLE_NOTARY_ISSUER_ID` | Issuer ID của khóa API |
| `SPARKLE_PRIVATE_KEY` | Khóa riêng EdDSA tương ứng với `SUPublicEDKey` trong `CopyCat/Info.plist` |

Giữ cùng bundle ID, Apple Developer Team và cặp khóa Sparkle cho các bản phát hành. Dùng tag tăng dần như `1.0.1` để Sparkle nhận diện bản mới. Nếu workflow dừng vì thiếu secret, thêm secret rồi chạy lại workflow của tag.
