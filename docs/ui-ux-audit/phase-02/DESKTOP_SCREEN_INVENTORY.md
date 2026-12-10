# Desktop Screen Inventory

Routing nguồn: `lib/navigation/app_route.dart`, `lib/screens/main_shell_screen.dart`, `lib/widgets/dashboard/app_sidebar.dart`. Desktop role gate trong [auth_gate.dart](../../../crabsensedesktop/lib/screens/auth_gate.dart#L27) chỉ cho phép `FarmManager`; không thấy role gate riêng theo screen ở shell/sidebar.

| Screen ID | Screen Name | Module | Route/navigation entry | Source File | Required Role | Main Components | Shared Components | Workflow | Runtime Accessibility | Audit Status |
|---|---|---|---|---|---|---|---|---|---|---|
| auth.splash | Khôi phục phiên | Auth | AuthGate khởi động | `screens/auth_gate.dart` | Chưa cần login | AuthGate, AuthSplash | MaterialApp | Khởi tạo | Không quan sát | SOURCE_ONLY |
| auth.login | Đăng nhập | Auth | AuthGate/đăng xuất | `screens/login_screen.dart` | Không | LoginScreen | AppTypography, AppColors | Đăng nhập | Không quan sát | SOURCE_ONLY |
| auth.farm-select | Chọn khu nuôi | Auth | Sau đăng nhập | `screens/farm_select_screen.dart` | Phiên hợp lệ | FarmSelectScreen | AppTypography | Chọn farm | Không quan sát | SOURCE_ONLY |
| dashboard | Dashboard | Tổng quan | Sidebar Dashboard | `screens/dashboard_screen.dart` | FarmManager | DashboardContent, KPI, alert, water summary | AppSidebar, AppTopBar, dashboard widgets | Tổng quan trại | Đã mở/chụp | RUNTIME_OBSERVED |
| batches | Lứa nuôi | Lô/đợt | Không có menu; _navigate redirect inbound | `screens/batch/batch_list_page.dart` | FarmManager | BatchListPage | Mgmt UI | Lứa nuôi | Chưa mở | SOURCE_ONLY/REDIRECT |
| batchDetail | Chi tiết lứa | Lô/đợt | Internal route | `screens/batch/batch_detail_page.dart` | FarmManager | BatchDetailPage | Mgmt UI | Xem lứa | Chưa mở | SOURCE_ONLY |
| farmAreas | Bản đồ trại | Khu nuôi | Sidebar Bản đồ trại | `screens/farm/farm_layout_page.dart` | FarmManager | FarmLayoutPage | AppSidebar, AppTopBar, farm widgets | Bản đồ/hộp | Chưa mở | SOURCE_ONLY |
| farmManagement | Quản lý khu | Khu nuôi | Sidebar Quản lý khu | `screens/area/area_management_page.dart` | FarmManager | AreaManagementPage | Mgmt UI | Quản lý khu | Chưa mở | SOURCE_ONLY |
| areaManagement | Quản lý khu (alias) | Khu nuôi | Alias cùng page farmManagement | `screens/area/area_management_page.dart` | FarmManager | AreaManagementPage | Mgmt UI | Quản lý khu | Chưa mở | SOURCE_ONLY/ALIAS |
| areaDetail | Chi tiết khu | Khu nuôi | Từ danh sách khu | `screens/area/area_detail_page.dart` | FarmManager | AreaDetailPage/tabs | Mgmt UI, detail panels | Khu/dãy/hộp | Chưa mở | SOURCE_ONLY |
| rowManagement | Quản lý dãy | Khu nuôi | Sidebar Quản lý dãy | `screens/row/row_management_page.dart` | FarmManager | RowManagementPage | Mgmt UI | Dãy/hộp | Chưa mở | SOURCE_ONLY |
| boxManagement | Quản lý hộp | Khu nuôi | Sidebar Quản lý hộp | `screens/box/box_management_page.dart` | FarmManager | BoxManagementPage | Mgmt UI, box widgets | Quản lý hộp | Chưa mở | SOURCE_ONLY |
| boxDetail | Chi tiết hộp | Khu nuôi | Chọn hộp | `screens/box/box_detail_page.dart` | FarmManager | BoxDetailPage/tabs | AppTopBar, detail widgets | Hộp/cua | Chưa mở | SOURCE_ONLY |
| farmingBatchManagement | Đợt nuôi (đã tắt) | Lô/đợt | Route cũ; redirect inbound | `screens/main_shell_screen.dart#L1133` | FarmManager | Placeholder | Shell | Đợt nuôi cũ | Chưa mở | SOURCE_PLACEHOLDER |
| farmingBatchDetail | Chi tiết đợt nuôi (đã tắt) | Lô/đợt | Route cũ; redirect inbound | `screens/main_shell_screen.dart#L1133` | FarmManager | Placeholder | Shell | Đợt nuôi cũ | Chưa mở | SOURCE_PLACEHOLDER |
| inboundLots | Quản lý nhập hàng | Lô nhập | Sidebar Quản lý nhập hàng | `screens/lot/crab_lot_inbound_page.dart` | FarmManager | CrabLotInboundPage/KPI/filter/table | AppSidebar, AppTopBar, Mgmt UI | Theo dõi lô | Đã mở nhiều size | RUNTIME_OBSERVED |
| inboundLotDetail | Chi tiết lô nhập | Lô nhập | Từ list/detail action | `screens/lot/crab_lot_inbound_detail_page.dart` | FarmManager | CrabLotInboundDetailPage | Detail panel/tabs | Xem/kiểm tra lô | Chưa mở | SOURCE_ONLY |
| productionCrabManagement | Quản lý cua | Cua | Sidebar Quản lý cua | `screens/crab/crab_management_page.dart` | FarmManager | CrabManagementPage | Mgmt UI | Quản lý cua | Chưa mở | SOURCE_ONLY |
| crabManagementDetail | Chi tiết cua (quản lý) | Cua | Từ danh sách/khu/hộp | `screens/crab/crab_management_detail_page.dart` | FarmManager | CrabManagementDetailPage | Detail widgets | Hồ sơ cua | Chưa mở | SOURCE_ONLY |
| individuals | Cá thể cua | Cua | Internal route, không có menu riêng | `screens/crab/crab_list_page.dart` | FarmManager | CrabListPage | Mgmt UI | Cá thể | Chưa mở | SOURCE_ONLY |
| individualDetail | Chi tiết cá thể | Cua | Từ danh sách cá thể | `screens/crab/crab_detail_page.dart` | FarmManager | CrabDetailPage | Detail widgets | Hồ sơ cá thể | Chưa mở | SOURCE_ONLY |
| individualHealth | Health Monitoring | Sức khỏe | Từ cá thể | `screens/health/health_monitoring_page.dart` | FarmManager | HealthMonitoringPage | Health cards/charts | Sức khỏe | Chưa mở | SOURCE_ONLY |
| feed | Thức ăn | Sản xuất | Route alias; _navigate chuyển Quản lý cua | `screens/main_shell_screen.dart#L399` | FarmManager | Placeholder nếu vào thẳng | Shell | Thức ăn | Chưa mở | PLACEHOLDER/REDIRECT |
| cameraAi | Camera AI | Thiết bị | Alias; chuyển Bản đồ trại | `screens/main_shell_screen.dart#L399` | FarmManager | Placeholder nếu vào thẳng | Shell | Camera | Chưa mở | PLACEHOLDER/REDIRECT |
| devices | Điều khiển RAS | Thiết bị | Sidebar Điều khiển RAS | `screens/devices/ras_control_page.dart` | FarmManager | RasControlPage | AppTopBar/environment widgets | Điều khiển RAS | Chưa mở | SOURCE_ONLY |
| controllers | Giám sát Controller | Thiết bị | Sidebar Giám sát Controller | `screens/devices/controller_management_page.dart` | FarmManager | ControllerManagementPage | AppTopBar, Mgmt UI | Controller | Chưa mở | SOURCE_ONLY |
| environment | Giám sát thời gian thực | Môi trường | Sidebar | `screens/environment/realtime_monitor_page.dart` | FarmManager | RealtimeMonitorPage | Charts/status cards | Theo dõi môi trường | Chưa mở | SOURCE_ONLY |
| waterAnalysis | Phân tích nước | Môi trường | Sidebar | `screens/environment/water_bench_monitor_page.dart` | FarmManager | WaterBenchMonitorPage | Analysis widgets | Phân tích nước | Chưa mở | SOURCE_ONLY |
| alerts | Hệ thống cảnh báo | Cảnh báo | Sidebar | `screens/alerts/alert_system_page.dart` | FarmManager | AlertSystemPage | Alert widgets | Xử lý cảnh báo | Chưa mở | SOURCE_ONLY |
| farmLogs | Nhật ký | Nhật ký | Sidebar | `screens/logs/farm_activity_log_page.dart` | FarmManager | FarmActivityLogPage | Log widgets/dialogs | Tra cứu nhật ký | Chưa mở | SOURCE_ONLY |
| harvestSales | Thu hoạch & Kho đông | Thu hoạch | Sidebar | `screens/harvest/harvest_sales_page.dart` | FarmManager | HarvestSalesPage | Harvest widgets | Thu hoạch/kho | Chưa mở | SOURCE_ONLY |
| reports | Báo cáo | Báo cáo | Sidebar hiện nhưng isImplemented=false | `screens/reports/manager_reports_page.dart` | FarmManager | ManagerReportsPage trong route switch | Report widgets | Báo cáo | Chưa mở; báo đang phát triển | SOURCE_ONLY/NAV_DISABLED |
| aiInsight | AI Insight | AI | Sidebar | `screens/ai/ai_insight_page.dart` | FarmManager | AiInsightPage | AI widgets | AI | Chưa mở | SOURCE_ONLY |
| sensorUpgrade | Nâng cấp Sensor | Thiết bị | Route cũ; chuyển controllers | `screens/main_shell_screen.dart#L403` | FarmManager | Placeholder nếu vào thẳng | Shell | Sensor setup | Chưa mở | PLACEHOLDER/REDIRECT |
| deviceSetup | Device Setup | Thiết bị | Route cũ; chuyển controllers | `screens/main_shell_screen.dart#L403` | FarmManager | Placeholder nếu vào thẳng | Shell | Device setup | Chưa mở | PLACEHOLDER/REDIRECT |
| harvestAssignments | Phân công thu hoạch | Thu hoạch | Sidebar | `screens/harvest/harvest_assignment_page.dart` | FarmManager | HarvestAssignmentPage | AppTopBar, Mgmt UI | Phân công | Chưa mở | SOURCE_ONLY |

## Shared components

- Shell/nav: `screens/main_shell_screen.dart`, `widgets/dashboard/app_sidebar.dart`, `widgets/shared/app_top_bar.dart`.
- Management: `widgets/shared/mgmt_ui.dart` — inputs, buttons, badges, progress, pagination, empty/loading state.
- Theme: `theme/dashboard_theme.dart`, `theme/app_colors.dart`, `theme/app_typography.dart`.
- Route metadata: `navigation/app_route.dart`.

**Runtime coverage:** chỉ Dashboard và Quản lý nhập hàng. Sau khi thử Dashboard, ứng dụng báo “Phiên đăng nhập hết hạn”; các route khác không được mở. Inventory còn lại được xác định từ source, chưa xác minh runtime.
