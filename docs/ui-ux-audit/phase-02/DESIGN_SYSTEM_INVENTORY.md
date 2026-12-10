# Design System Inventory — Desktop

Trích xuất source, không thay đổi token.

## Màu sắc

| Nhóm | Token | Giá trị |
|---|---|---|
| Light background | darkNavy (light palette) | #F3FBF8 |
| Surface | card | #FFFFFF |
| Border | cardBorder | #D7EBE3 |
| Primary text | textPrimary | #12332D |
| Muted text | textMuted | #66847C |
| Sidebar | sidebarBg | #EAF8F3 |
| Brand | brand | #087F5B |
| Brand green | brandGreen | #12A87A |
| Mint | mint / active | #DDF7EE / #CFF4E5 |
| Healthy/success | healthy, excellent | #22C55E |
| Warning | warning, monitoring | #EAB308 |
| Risk/danger | risk, danger | #EF4444 |
| Info | oceanBlue | #0EA5E9 |
| Sea green | seaGreen | #14B8A6 |
| Muted status | dead | #64748B |

Dark palette khai báo nền #101827, card #1B2438, border #2A3548, text #F8FAFC, muted #94A3B8, sidebar #0D1424. Trong các file pilot chưa thấy call site DashboardPalette.dark(); trạng thái dùng toàn app chưa xác minh.

`app_colors.dart` có palette auth riêng: gradient tím/xanh, heading #2D2A6E, field #F3F4F8, link #3B5BDB. Shell dùng emerald/mint. Có thể là chủ ý phân vùng, chưa kết luận là lỗi.

## Typography

- Font: Be Vietnam Pro qua Google Fonts.
- Pilot page title 26/800; KPI 22/800; KPI label 10.5/700; hint 11.5/600; table body 12.5–13; header 11/700; toolbar 12.5–13.5.
- AppTopBar title 20/700; AppTypography mặc định 14.
- Có nhiều text nhỏ dưới 14 logical px; cần đánh giá cùng contrast và scaling.

## Kích thước/metrics

| Thành phần | Source value |
|---|---|
| AppTopBar | height 80 logical px; outer top padding 12, horizontal 12; inner horizontal 24 |
| Inbound page padding | 22 left/right, 6 top, 12 bottom |
| Page section gaps | thường 12 |
| KPI | padding 14×12; icon circle 40; gap 10; height theo nội dung |
| KPI breakpoints | 6 cột khi width≥1180; 3 cột khi ≥780; còn lại 2 |
| Toolbar | padding 12×10; spacing/runSpacing 10 |
| Status/date filters | status width 180; date 230; controls 42 high |
| Table | heading 40; rows min 52/max 58; columnSpacing 14; horizontalMargin 12 |
| Progress | width 88, bar height 3 |
| Pagination | button 32; page-size dropdown width 110, height 42 |
| Buttons | variants 34/36/42 high tùy component |
| Radii | 9, 10, 11, 12, 14, 16, 999 |
| Border | thường 1; search focus 1.4 |
| Icon | pilot/shared 16–22; KPI 20; header 22 |

Breakpoints KPI 1180/780, toolbar 900, table heading 560 được đặt riêng tại page. Chưa thấy global breakpoint token.

## Shadow và animation

- AppTopBar shadow blur 18, offset (0,6).
- Shared brand shadow/glow blur 10 hoặc 24 tùy component.
- Không thấy Duration/animation token trong các file pilot/theme rà soát; chưa suy rộng toàn repo.

## Phân loại

- **Existing tokens:** DashboardPalette/DashboardColors, AppTypography.
- **Shared styles:** mgmtCardDeco, bvText, MgmtSearchField, MgmtDropdown, buttons/status/progress/page controls, AppTopBar.
- **Hardcoded:** padding, width, height, radii, font sizes, breakpoints và một số colors vẫn ở screen/call site.
- **Duplicate/overlap:** auth palette tách với dashboard; semantic aliases có màu trùng; radius 10/11/12 và button heights 34/36/42 tồn tại song song.
- **Inconsistent:** spacing 4/6/8/10/12/14/16/18/20/22/24; radii 9/10/11/12/14/16; breakpoint riêng.
- **Unused:** chưa thống kê toàn repo; khai báo token không đủ để kết luận. Dark palette chưa thấy dùng trong pilot.
- **Variants:** primary/outline/icon/page buttons, inputs, dropdowns, status badges, empty/loading states.

## Ưu tiên phase sau

1. Foreground semantic colors có contrast phù hợp.
2. Chuẩn hóa spacing/radius/control height/breakpoint.
3. Thống nhất typography/button/input/pagination variants.
4. Xác nhận auth palette là phân vùng có chủ ý.
