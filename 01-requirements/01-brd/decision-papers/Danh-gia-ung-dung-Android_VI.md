# Đánh giá khả năng làm ứng dụng Android học offline

**Ngày:** 31/12/2026 | **Tác giả:** BA Team | **Người đọc:** anh Nam (duyệt CR-03), anh Khôi (kỹ thuật) | **Dùng cho:** CR-03 trong BRD v0.10

## 1. Kết luận

Làm được. Cả bốn yêu cầu (đổi domain, xem khóa đang học, tải bài học offline, đồng bộ tiến độ) đều khả thi với Odoo 20, không sửa mã gốc. Cần viết thêm một module Odoo làm API, vì API có sẵn không đủ.

Căn cứ: đọc mã nguồn Odoo 20 và truy vấn cơ sở dữ liệu bản thử bằng quyền của một học viên.

## 2. Ba lựa chọn đã chốt với nhóm dự án

| Vấn đề | Lựa chọn | Hệ quả |
|---|---|---|
| Chấm trắc nghiệm cuối bài khi không có mạng | Gửi đáp án về máy, website chấm lại khi đồng bộ | Người rành kỹ thuật có thể xem được đáp án. Chấp nhận vì là bài luyện |
| Bài thi có tính giờ | Giữ trực tuyến | Kết quả thi đáng tin; không thi được khi mất mạng |
| Phát hành | APK nội bộ trước | Không phải qua xét duyệt của Google Play |

## 3. Vì sao API có sẵn chưa đủ

- Học viên chỉ tạo được khóa API có hạn tối đa 1 ngày.
- Học viên không có quyền đọc đáp án, tiến độ từng bài và câu hỏi khảo sát qua API.
- API cũ (XML-RPC, `/jsonrpc`) sẽ bị bỏ ở Odoo 22.

## 4. Phần nào học offline được

| Nội dung | Offline | Lý do |
|---|---|---|
| Bài viết, ảnh, bài nghe | Có | Ảnh và âm thanh khóa Streamline khoảng 87 MB, khóa Vĩ mô khoảng 1,6 MB |
| Trắc nghiệm cuối bài (644 câu trên bản thử) | Có | Chấm tạm trên máy |
| Luyện tập, ôn câu sai | Chưa | Nằm trong Khảo sát, phải làm lại giao diện |
| Thi thử, kiểm tra | Không | Website rút đề ngẫu nhiên và tính giờ |

Khóa lái xe được lợi ít nhất, vì gần như toàn bộ câu hỏi nằm trong Khảo sát.

## 5. Điều kiện và rủi ro

- Website cần địa chỉ HTTPS mà điện thoại truy cập được. Codespace chỉ hợp để demo.
- Khóa Streamline thuộc bản quyền Oxford University Press. Tải về máy là tạo thêm bản sao, nên chỉ dùng nội bộ (R-13, R-15).
- Nếu sau này lên Google Play bằng tài khoản cá nhân mới: phải thử kín với ít nhất 12 người trong 14 ngày liên tục ([Google](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en)), và ứng dụng phải nhắm Android 16 ([Google](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en)).
