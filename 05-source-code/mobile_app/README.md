# Ứng dụng Android học offline (CR-03)

Ứng dụng Flutter cho học viên eLearning của Odoo: xem khóa đang học, tải từng bài, học và làm trắc nghiệm cuối bài khi không có internet, đồng bộ tiến độ lên website. Phạm vi: BRD v0.10, mục 7.6.

Website phải cài module `website_slides_mobile_api` (trong `../custom_addons/`).

## Cách hoạt động

- **Địa chỉ website** nhập ở màn hình đăng nhập. Muốn đổi thì đăng xuất rồi nhập địa chỉ khác. Mỗi cặp website và tài khoản có dữ liệu riêng trên máy.
- **Đồng bộ** tự chạy ngay khi làm xong bài nếu đang có mạng, khi ứng dụng đang mở mà có mạng lại, khi mở lại ứng dụng, và khi bấm nút đồng bộ. Ứng dụng đã đóng thì không đồng bộ ngầm.
- **Không tính trùng:** mỗi kết quả có mã riêng. Gửi lại cùng mã thì website trả kết quả cũ, không tính thêm.
- **Website chấm lại** mọi bài trắc nghiệm. Bài đã đổi câu hỏi sau khi tải thì kết quả cũ bị từ chối, và ứng dụng báo học viên tải lại.
- **Token đăng nhập** có hạn 90 ngày, lưu trong vùng bảo mật của Android, chỉ mở được API này. Đổi mật khẩu trên website thì mọi máy phải đăng nhập lại.
- **Tra kết quả đã nhận:** trong Odoo, mở eLearning → Báo cáo → Kết quả từ ứng dụng (cần quyền eLearning: Manager).

## Giao diện

- `lib/theme.dart` giữ font (Be Vietnam Pro, giấy phép OFL), màu và các hình dùng chung. Mỗi khóa có một màu riêng, chọn theo mã khóa.
- Trang đầu đề nghị bài học tiếp theo của khóa mở gần nhất. Trắc nghiệm hiện từng câu và báo đúng sai ngay. Cả lượt làm được lưu là một lần làm, như trên website; thoát giữa chừng thì không lưu.
- Kiểu chữ của trang bài học nằm ở `pageHead` trong `lib/app_state.dart`. Bài đã tải bằng bản cũ được đổi sang kiểu mới khi mở.

## Chưa có

- Luyện tập, ôn câu sai, bài thi: mở trên trình duyệt, phải đăng nhập riêng ở đó.
- Tài khoản dùng xác thực hai lớp, bài PDF, video YouTube hoặc Google Drive khi offline.

## Dựng và kiểm thử

Bộ công cụ trên máy này nằm ở `D:\android-dev` (Flutter 3.50.4, JDK 21, Android SDK 36), không có trong PATH.

```powershell
$env:JAVA_HOME = "D:\android-dev\jdk\jdk-21.0.13.1+2"
$env:ANDROID_HOME = "D:\android-dev\sdk"
$env:GRADLE_USER_HOME = "D:\android-dev\gradle"
cd "d:\tai-lieu-khoa-hoc\BAC\AI cho BA\Practice\OdooCE test\05-source-code\mobile_app"
D:\android-dev\flutter\bin\flutter.bat test
D:\android-dev\flutter\bin\flutter.bat build apk --release --target-platform android-arm64,android-x64
```

File APK: `build/app/outputs/flutter-apk/app-release.apk` (không đưa vào git).

`tool/live_test.dart` chạy trọn luồng với một máy chủ Odoo thật. Test này làm thay đổi tiến độ của học viên, nên chỉ dùng với cơ sở dữ liệu thử.

## Thử trên điện thoại thật với Odoo ở máy này

Ứng dụng chỉ nhận HTTPS, trừ `localhost`. Nối điện thoại bằng cáp USB, bật gỡ lỗi USB, rồi:

```powershell
D:\android-dev\sdk\platform-tools\adb.exe install -r build\app\outputs\flutter-apk\app-release.apk
D:\android-dev\sdk\platform-tools\adb.exe reverse tcp:8070 tcp:8070
```

Trong ứng dụng, nhập địa chỉ `http://localhost:8070`. Rút cáp hoặc tắt Odoo là thành offline.

## Trước khi phát hành thật

- Tạo khóa ký riêng. APK hiện ký bằng khóa debug của máy này; đổi khóa sau thì học viên phải gỡ ứng dụng cũ, mất bài đã tải và kết quả chưa gửi.
- Website cần HTTPS.
- Bản quyền khóa Streamline (R-13, R-15).
