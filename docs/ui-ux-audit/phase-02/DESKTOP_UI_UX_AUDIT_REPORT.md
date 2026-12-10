# Báo cáo Audit UI/UX Desktop CrabSense — Phase 02

**Ngày audit:** 10/12/2026 · **Repository:** `D:\Crab\CrabSenseApp` · **Branch/HEAD:** `main / 2412365`  
**Phạm vi:** Flutter Desktop Windows; pilot “Quản lý nhập hàng”. Không audit Mobile hoặc React Web.

## 1. Tóm tắt

- Source có **34 AppRoute IDs**; cộng 3 trạng thái trước shell (Auth splash, đăng nhập, chọn khu) thành **37 route/view entries**. 34 route gom vào **28 nhóm widget thân màn hình**, do có alias và placeholder.
- Sidebar có 17 entries; source đánh dấu 16 route implemented, còn Báo cáo vẫn hiển thị nhưng đang bị đánh dấu “đang phát triển”.
- **2 màn hình quan sát runtime:** Dashboard và Quản lý nhập hàng. Các màn hình còn lại chỉ được lập inventory từ source.
- Có **15 PNG** trong thư mục screenshots. 6 ảnh baseline được dùng cho kích thước có số đo; 2 ảnh Dashboard hỗ trợ xác minh điều hướng/runtime; 7 ảnh là ảnh phụ/chẩn đoán/thử capture.
- **Issues:** P0=0, P1=1 confirmed, P2=4 confirmed + 1 suspected, P3=0.
- Không chỉnh source/theme/workflow/business logic/database/API/auth; không cài package; không chạy test; không dừng backend.

## 2. Kiến trúc và Git

Desktop là Flutter native Windows runner (`crab_farm_monitor_desktop.exe`), không phải WebView/Chrome. Flutter 3.50.0, Dart 3.14.0, Flutter DevTools 2.61.0. Process desktop đang chạy qua `flutter run -d windows`.

Git baseline: `main...origin/main`, HEAD `2412365`. Có 11 file tracked thay đổi từ trước trong generated plugin registrants/build report. Tôi giữ nguyên; không stage/commit. Chỉ tạo mới thư mục báo cáo `docs/ui-ux-audit/phase-02/`.

## 3. Công cụ và khả năng đã kiểm chứng

| Công cụ/khả năng | Trạng thái | Bằng chứng/giới hạn |
|---|---|---|
| Flutter DevTools 2.61.0 | Có trong SDK | Chưa kết nối trực tiếp trong Codex |
| Flutter Inspector | Cần DevTools kết nối VM service | VM service localhost:61871 hoạt động; request không token trả 403 |
| Flutter Debug Service | Đang chạy | Process cha là Flutter tool `run -d windows`; service port cục bộ xác nhận |
| Screenshot Windows | Đã kiểm chứng | Win32 PrintWindow chụp HWND thành PNG |
| Window bounds/client area | Đã kiểm chứng | GetWindowRect/GetClientRect |
| Window resize | Đã kiểm chứng | Resize tạm, đo client area sau từng lần |
| DPI | Đã kiểm chứng | GetDpiForWindow=120 (125%) |
| Tương tác UI | Đã kiểm chứng hạn chế | Click sidebar sang Dashboard rồi quay lại; không thao tác nghiệp vụ |
| UI Automation | Đã thử read-only | Cây chỉ có root FLUTTERVIEW, không có descendant label |
| Widget tree/constraints/RenderObject | Chưa truy cập runtime | Inspector cần token VM service |
| Flutter layout diagnostics | Có runtime evidence | “BOTTOM OVERFLOWED BY 111 PIXELS” trong pilot |
| Flutter Semantics | Chưa xác minh đầy đủ | UIA chỉ thấy root; Inspector chưa kết nối |
| Flutter Widget Testing | Có thể dùng | flutter_test khai báo; có 32 file test; không chạy |
| Integration Testing | Chưa thấy dependency/test desktop | Chưa chạy |
| Golden Testing | flutter_test có thể hỗ trợ | Không tìm thấy golden test; chưa chạy |
| Playwright MCP / Chrome DevTools MCP | Không có MCP trong phiên | Desktop native không dùng Browser MCP làm công cụ chính |
| Browser automation | Chưa có tool phù hợp trong phiên | Chrome/Edge có nhưng không được dùng cho desktop |
| Accessibility Insights / Inspect.exe | Không tìm thấy trong PATH | UIA được thử qua .NET |

**Để mở Inspector:** lấy VM Service URI đầy đủ từ terminal Flutter đang chạy (gồm token), kết nối qua Flutter DevTools trong IDE/trình duyệt local. Không cần cài package; không gửi token vào chat nếu không muốn.

## 4. Baseline và kích thước

Màn hình vật lý 1536×864, DPI 120. Kích thước client là số đo vật lý từ Win32. Outer 1536×864 đạt được nhưng client chỉ 1518×817.

| Target client | Outer window | Client đo | Thực sự kiểm thử? |
|---|---:|---:|---|
| 1920×1080 | — | — | Không, vượt màn hình |
| 1600×900 | — | — | Không, vượt màn hình |
| 1536×864 | 1536×864 | 1518×817 | Đã chạy gần giới hạn; target client không đạt |
| 1440×900 | — | — | Không, vượt chiều cao |
| 1366×768 | 1381×806 | 1366×768 | Có, chính xác |
| 1280×720 | 1295×758 | 1280×720 | Có, chính xác |
| 1024×768 | 1039×806 | 1024×768 | Có, chính xác |
| Baseline outer 1400×820 | 1400×820 | 1382×773 | Có; overflow |

Mọi baseline chính nằm trong giới hạn vật lý. Ảnh/số đo nằm trong [Responsive Test Report](RESPONSIVE_TEST_REPORT.md) và thư mục [screenshots](screenshots/).

## 5. Pilot: Quản lý nhập hàng

Source: [page](../../../crabsensedesktop/lib/screens/lot/crab_lot_inbound_page.dart), [table](../../../crabsensedesktop/lib/widgets/lot/crab_lot_inbound_table.dart), [status badge](../../../crabsensedesktop/lib/widgets/lot/crab_lot_status_badge.dart), [shared UI](../../../crabsensedesktop/lib/widgets/shared/mgmt_ui.dart), [top bar](../../../crabsensedesktop/lib/widgets/shared/app_top_bar.dart), [shell](../../../crabsensedesktop/lib/screens/main_shell_screen.dart), [theme](../../../crabsensedesktop/lib/theme/dashboard_theme.dart), [colors](../../../crabsensedesktop/lib/theme/app_colors.dart), [typography](../../../crabsensedesktop/lib/theme/app_typography.dart).

Runtime đã xác nhận:

1. Outer 1400×820/client 1382×773: Flutter hiển thị **BOTTOM OVERFLOWED BY 111 PIXELS**; list/footer không còn đủ vùng nhìn.
2. Outer 1536×864/client 1518×817: pagination còn ở footer riêng nhưng table body bị ép thấp, rows không đọc trọn.
3. Search/status/date wrap xuống hai hàng.
4. Bảng có 10 cột, phải cuộn ngang; ảnh chỉ thấy một phần cột, không có scrollbar thường trực.
5. Page-size dropdown rộng 110, label hiển thị “10 / tra...”.
6. Một capture ban đầu cho thấy trailing topbar bị cắt, nhưng capture sau ở cỡ gần tương tự hiển thị đủ. Ghi là SUSPECTED.

**Pagination:** source đặt body Expanded phía trên bottomBar riêng. Không có bằng chứng pagination đè lên row. Ở cửa sổ nhỏ, parent Column overflow và body/footer bị co/cắt; nội dung vẫn không truy cập đầy đủ.

## 6. Design System, accessibility, issue details

- Design token và hardcode: [Design System Inventory](DESIGN_SYSTEM_INVENTORY.md).
- Accessibility measurements/limitations: [Accessibility Audit](ACCESSIBILITY_AUDIT.md).
- Issue register đầy đủ source, line, screenshot, root cause, impact, status: [UI Issue Register](UI_ISSUE_REGISTER.md).
- Khuyến nghị theo thứ tự: [Refactoring Recommendations](REFACTORING_RECOMMENDATIONS.md).

## 7. Hạn chế và bước tiếp theo

Sau khi thử điều hướng sang Dashboard, UI hiện “Phiên đăng nhập hết hạn”. Tôi dừng mở thêm module để tránh phát sinh request nền khi phiên không còn hợp lệ. Vì vậy chỉ Dashboard và pilot được quan sát runtime; màn hình khác là source-only. Backend ControllerDeviceId không được xử lý.

Để tiếp tục audit runtime toàn bộ screens, cần đăng nhập lại khi thuận tiện. Để inspect tree/constraints/semantics, mở Flutter DevTools bằng VM Service URI trong terminal đang chạy. Với target 1600/1920 hoặc client 1440×900, cần màn hình vật lý lớn hơn hoặc cấu hình độ phân giải được người dùng chủ động chọn.

**Phase 02 chỉ audit, chưa refactor. Dừng và chờ phê duyệt Phase 03.**
