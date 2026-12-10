# UI Issue Register — Phase 02

Severity: P0 Critical · P1 High · P2 Medium · P3 Low.  
Verification: CONFIRMED · SUSPECTED · NOT TESTED · BLOCKED.

## UI-001 — Inbound page overflow tại chiều cao compact

- **Screen/component:** Quản lý nhập hàng; page Column/KPI/toolbar/list/footer
- **Source/lines:** `crab_lot_inbound_page.dart:887–906`, `:1008–1017`, `:1078–1093`, `:1211–1212`
- **Window:** outer 1400×820; client 1382×773; DPI 120
- **Current:** Runtime vẽ `BOTTOM OVERFLOWED BY 111 PIXELS`; list/footer không còn đủ vùng nhìn. Ở outer 1536×864/client1518×817 pagination còn thấy nhưng body của table bị ép thấp.
- **Expected:** Không RenderFlex overflow; row và pagination vẫn dùng được ở viewport hỗ trợ.
- **Evidence:** [1400×820 overflow](screenshots/inbound-session-overflow-at-outer-1400x820.png); [outer max](screenshots/inbound-client-at-outer-1536x864.png)
- **Root cause:** Page Column không có scroll tổng; KPI/filter wrap tăng chiều cao, list card được đặt trong Expanded.
- **Severity:** P1
- **Recommendation:** Rà phân bổ chiều cao và scroll region; giữ body/footer riêng, đảm bảo row/action/pagination còn truy cập được.
- **Impact:** Danh sách lô mất khả năng đọc/thao tác.
- **Status:** CONFIRMED

## UI-002 — Bộ lọc thời gian wrap xuống hàng dưới

- **Screen/component:** Inbound search/status/date filters
- **Source/lines:** `crab_lot_inbound_page.dart:1082–1154`
- **Window:** client1518×817, 1385×782, 1366×768, 1280×720, 1024×768
- **Current:** Search ở dòng đầu; status/date ở dòng dưới.
- **Expected:** Filter có wrap có chủ đích nhưng không chiếm quá nhiều chiều cao.
- **Evidence:** [outer max](screenshots/inbound-client-at-outer-1536x864.png), [1366×768](screenshots/inbound-baseline-client-1366x768.png)
- **Root cause:** Search width `maxWidth-420`; status180 + date230 + spacing cần ít nhất430 trước padding.
- **Severity:** P2
- **Recommendation:** Cân lại width allocation và breakpoint toolbar.
- **Impact:** Tăng chiều cao, góp phần ép table.
- **Status:** CONFIRMED

## UI-003 — Table cần cuộn ngang nhưng không có affordance rõ

- **Screen/component:** Inbound DataTable
- **Source/lines:** `crab_lot_inbound_table.dart:63–116`
- **Window:** client từ 1024×768 tới 1518×817
- **Current:** Table có 10 cột; source có horizontal SingleChildScrollView. Ảnh chỉ thấy phần đầu cột, không có Scrollbar thường trực.
- **Expected:** Người dùng nhận biết còn status/action columns và biết cách cuộn ngang.
- **Evidence:** [baseline1385](screenshots/inbound-baseline-client-1385x782.png), [outer max](screenshots/inbound-client-at-outer-1536x864.png)
- **Root cause:** DataTable rộng, horizontal scrolling không có visual indicator cố định.
- **Severity:** P2
- **Recommendation:** Làm rõ affordance hoặc thiết kế cột thích ứng; xác minh keyboard/trackpad.
- **Impact:** Có thể bỏ sót trạng thái và thao tác.
- **Status:** CONFIRMED

## UI-004 — Contrast một số foreground color thấp hơn AA

- **Screen/component:** Muted labels, risk/success hint
- **Source/lines:** `dashboard_theme.dart:45–103`; `crab_lot_inbound_page.dart:1624–1632`
- **Window:** Không phụ thuộc kích thước
- **Current:** Trên trắng: #66847C=4.07:1, #EF4444=3.76:1, #22C55E=2.28:1. Ngưỡng text thường 4.5:1.
- **Expected:** Tối thiểu 4.5:1 text thường; 3:1 text lớn.
- **Evidence:** KPI hints/labels trong ảnh; tỷ lệ đo từ source color values.
- **Root cause:** Semantic/muted colors được dùng làm foreground trên surface sáng.
- **Severity:** P2
- **Recommendation:** Dùng sắc foreground tối hơn; giữ màu sáng làm accent/background nếu cần.
- **Impact:** Giảm khả năng đọc với người thị lực kém/độ sáng thấp.
- **Status:** CONFIRMED

## UI-005 — Page-size label bị cắt

- **Screen/component:** Pagination page-size dropdown
- **Source/lines:** `crab_lot_inbound_page.dart:1346–1359`; shared `MgmtDropdown`
- **Window:** outer1536×864/client1518×817
- **Current:** Hiển thị `10 / tra...`.
- **Expected:** Nhãn lựa chọn đầy đủ.
- **Evidence:** [outer max](screenshots/inbound-client-at-outer-1536x864.png)
- **Root cause:** Width cố định 110.
- **Severity:** P2
- **Recommendation:** Điều chỉnh width hoặc label có chủ đích.
- **Impact:** Mất một phần chữ của pagination control.
- **Status:** CONFIRMED

## UI-006 — Header trailing controls có dấu hiệu cắt trong một capture

- **Screen/component:** Area selector, cloud, notification, user chip
- **Source/lines:** `app_top_bar.dart:55–80`, `:83–199`
- **Window:** outer gần1400×820
- **Current:** Capture ban đầu chỉ thấy một phần cloud chip; capture sau ở kích thước gần tương tự hiển thị đủ bell/user.
- **Expected:** Tất cả controls luôn trong viewport.
- **Evidence:** [capture ban đầu](screenshots/inbound-baseline-client-1385x782.png) và [capture sau](screenshots/inbound-session-overflow-at-outer-1400x820.png)
- **Root cause:** Chưa xác định; có thể phụ thuộc sizing/DPI/window frame.
- **Severity:** P2
- **Recommendation:** Đo lại bounds control sau khi kết nối Inspector, không sửa trước khi tái hiện.
- **Impact:** Nếu tái hiện, notification/profile khó truy cập.
- **Status:** SUSPECTED

## Counts

P0: 0 · P1: 1 confirmed · P2: 4 confirmed + 1 suspected · P3: 0.
