# Accessibility Audit — Desktop Phase 02

Đo từ source/runtime; chưa thay đổi semantics hoặc controls.

| Hạng mục | Kết quả | Phân loại |
|---|---|---|
| Contrast | #66847C/#FFF=4.07:1; #EF4444/#FFF=3.76:1; #22C55E/#FFF=2.28:1; #087F5B/#FFF=5.00:1; #12332D/#FFF=13.66:1 | Đo từ hex source; ba cặp đầu dưới 4.5:1 text thường |
| Text readability | Be Vietnam Pro; pilot có text 10.5–13 logical px | Source + ảnh; cần kiểm tra scaling |
| Keyboard navigation | Chưa dùng Tab/Shift+Tab/Enter/Space | NOT TESTED |
| Focus order | Chưa đo | NOT TESTED |
| Focus indicator | Search có focused border 1.4; buttons chưa runtime-check | Một phần source-only |
| Tooltip | Table có “Xem chi tiết”, “Thao tác”; notification có “Cảnh báo” | Source confirmed |
| Semantic labels | UIA trả một node FLUTTERVIEW, không có descendants | Runtime observation; semantics tree đầy đủ BLOCKED bởi Inspector |
| Icon-only button | Một số có tooltip; chưa xác minh toàn bộ | Một phần source-only |
| Clickable area | Page button 32×32, notification 44×44; checkbox shrink-wrapped/compact | Source measurement |
| Disabled state | Shared primary button opacity 0.55 khi disabled | Source-only |
| Error feedback | Dashboard báo “Phiên đăng nhập hết hạn”; pilot debug overlay báo overflow 111px | Runtime |
| Status không chỉ màu | Table badge có text status; KPI có label/value text | Source/runtime |
| Screen reader | Chưa chạy Narrator/NVDA | NOT TESTED |

## Contrast method

Tỷ lệ tính từ relative luminance WCAG cho cặp foreground/background được khai báo. Ngưỡng tham chiếu: 4.5:1 cho text thường, 3:1 cho text lớn. Các kết quả chỉ áp dụng cho cặp trên nền trắng, không suy rộng mọi trạng thái nền.

## Tiếp tục khi có Inspector

1. Kết nối Flutter Inspector/semantics và kiểm tra labels/roles/states của sidebar, filter, table actions, dialogs.
2. Thử keyboard end-to-end; ghi focus order và activation.
3. Đo contrast trên chip/status/hover/disabled, không chỉ white surface.
4. Dùng Narrator/NVDA xác minh tên, role, state, value.
5. Kiểm tra target size ở DPI125% và text scaling.
