# Refactoring Recommendations — Chờ Phase 03

Đây là backlog đề xuất. **Không mục nào được triển khai trong Phase 02.**

## 1. P1 — Chặn overflow và giữ table usable

- Rà content height, KPI/filter wrapping và list ở client1024×768,1280×720,1366×768.
- Tách rõ scroll region của bảng và pagination; tránh page Column overflow.
- Tiêu chí: không có overflow stripe; row/status/actions/pagination truy cập được.

## 2. P2 — Responsive toolbar và KPI

- Thống nhất width/breakpoint search/status/date.
- Tính KPI layout theo content sau sidebar, tránh nhiều hàng làm mất table.
- Giữ wrap có chủ đích cho cửa sổ nhỏ.

## 3. P2 — Table navigation và page size

- Chỉ báo rõ horizontal scroll hoặc dùng layout cột thích ứng.
- Bảo đảm page-size label không bị ellipsis.
- Thử chuỗi dài tên lô/nhà cung cấp và thao tác ở cột cuối.

## 4. P2 — Contrast và accessibility

- Tạo foreground semantic colors riêng accent/background colors.
- Kiểm tra semantics, labels, keyboard/focus bằng Inspector.
- Chạy screen reader trước rollout.

## 5. P3 — Chuẩn hóa design tokens

- Chuẩn spacing/radius/control height/icon/typography.
- Dùng breakpoint dùng chung cho các management screens.
- Xác nhận palette auth riêng có chủ ý.

## Gate trước khi sửa

- Chốt client-size support theo màn hình và DPI thực tế.
- Kết nối Flutter Inspector để có widget/render constraints.
- Đăng nhập lại để quan sát các route còn lại.
- Phê duyệt Phase 03 riêng; hiện chưa chạy test/refactor.
