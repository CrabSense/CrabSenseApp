import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../navigation/app_route.dart';
import '../../screens/login_waves.dart';
import '../../theme/dashboard_theme.dart';
import '../common/crab_icon.dart';
import '../../models/crab_icon_kind.dart';

class AppSidebar extends StatefulWidget {
  const AppSidebar({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.onLogout,
    this.onUpgradeSensorKit,
    this.onOpenDeviceSetup,
  });

  final AppRoute selected;
  final ValueChanged<AppRoute> onSelect;
  final VoidCallback onLogout;
  final VoidCallback? onUpgradeSensorKit;
  final VoidCallback? onOpenDeviceSetup;

  @override
  State<AppSidebar> createState() => _AppSidebarState();
}

class _AppSidebarState extends State<AppSidebar> {
  static const _expandedWidth = 286.0;
  static const _collapsedWidth = 80.0;

  /// Menu khớp mockup Dashboard Tổng Quan.
  static const _routes = [
    AppRoute.dashboard,
    AppRoute.farmAreas,
    AppRoute.farmManagement,
    AppRoute.rowManagement,
    AppRoute.boxManagement,
    AppRoute.inboundLots,
    AppRoute.productionCrabManagement,
    AppRoute.harvestSales,
    AppRoute.devices,
    AppRoute.controllers,
    AppRoute.environment,
    AppRoute.waterAnalysis,
    AppRoute.alerts,
    AppRoute.harvestAssignments,
    AppRoute.farmLogs,
    AppRoute.aiInsight,
    AppRoute.reports,
  ];

  bool _collapsed = false;

  static IconData _icon(AppRoute r) => switch (r) {
        AppRoute.dashboard => Icons.dashboard_outlined,
        AppRoute.cameraAi => Icons.videocam_outlined,
        AppRoute.batches => Icons.layers_outlined,
        AppRoute.batchDetail => Icons.layers_outlined,
        AppRoute.individualDetail => Icons.pets_outlined,
        AppRoute.individualHealth => Icons.monitor_heart_outlined,
        AppRoute.farmAreas => Icons.map_outlined,
        AppRoute.farmManagement => Icons.grid_view_outlined,
        AppRoute.areaManagement => Icons.landscape_outlined,
        AppRoute.areaDetail => Icons.landscape_outlined,
        AppRoute.rowManagement => Icons.view_week_outlined,
        AppRoute.boxManagement => Icons.inventory_2_outlined,
        AppRoute.boxDetail => Icons.inventory_2_outlined,
        AppRoute.farmingBatchManagement => Icons.eco_outlined,
        AppRoute.farmingBatchDetail => Icons.eco_outlined,
        AppRoute.inboundLots => Icons.local_shipping_outlined,
        AppRoute.inboundLotDetail => Icons.local_shipping_outlined,
        AppRoute.productionCrabManagement => Icons.set_meal_outlined,
        AppRoute.crabManagementDetail => Icons.set_meal_outlined,
        AppRoute.individuals => Icons.pets_outlined,
        AppRoute.feed => Icons.restaurant_outlined,
        AppRoute.devices => Icons.settings_input_component_outlined,
        AppRoute.controllers => Icons.developer_board_outlined,
        AppRoute.environment => Icons.ssid_chart,
        AppRoute.waterAnalysis => Icons.science_outlined,
        AppRoute.alerts => Icons.notifications_active_outlined,
        AppRoute.farmLogs => Icons.history_outlined,
        AppRoute.harvestSales => Icons.shopping_bag_outlined,
        AppRoute.reports => Icons.assessment_outlined,
        AppRoute.aiInsight => Icons.auto_awesome_outlined,
        AppRoute.sensorUpgrade => Icons.upgrade,
        AppRoute.deviceSetup => Icons.tune,
        AppRoute.harvestAssignments => Icons.assignment_outlined,
      };

  // Icon route dùng CrabIcon vẽ bằng code thay PNG do AI tạo.
  static CrabIconKind? _iconKind(AppRoute r) => switch (r) {
        AppRoute.dashboard => CrabIconKind.dashboard,
        AppRoute.farmAreas => CrabIconKind.farmMap,
        AppRoute.productionCrabManagement ||
        AppRoute.crabManagementDetail =>
          CrabIconKind.crabManagement,
        AppRoute.devices => CrabIconKind.rasControl,
        AppRoute.controllers => CrabIconKind.controller,
        AppRoute.environment => CrabIconKind.realtime,
        AppRoute.waterAnalysis => CrabIconKind.waterAnalysis,
        AppRoute.alerts => CrabIconKind.warningSystem,
        _ => null,
      };

  bool _isActive(AppRoute r) =>
      r == widget.selected ||
      (r == AppRoute.batches && widget.selected == AppRoute.batchDetail) ||
      (r == AppRoute.individuals &&
          (widget.selected == AppRoute.individualDetail ||
              widget.selected == AppRoute.individualHealth)) ||
      (r == AppRoute.areaManagement && widget.selected == AppRoute.areaDetail) ||
      (r == AppRoute.farmManagement &&
          (widget.selected == AppRoute.areaManagement ||
              widget.selected == AppRoute.areaDetail)) ||
      (r == AppRoute.boxManagement && widget.selected == AppRoute.boxDetail) ||
      (r == AppRoute.farmingBatchManagement &&
          widget.selected == AppRoute.farmingBatchDetail) ||
      (r == AppRoute.inboundLots &&
          widget.selected == AppRoute.inboundLotDetail) ||
      (r == AppRoute.productionCrabManagement &&
          widget.selected == AppRoute.crabManagementDetail);

  @override
  Widget build(BuildContext context) {
    final width = _collapsed ? _collapsedWidth : _expandedWidth;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: width,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFA),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A164850),
            blurRadius: 30,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 220,
            child: LoginWaves(drawBase: false, footerOnly: true),
          ),
          LayoutBuilder(
          builder: (context, constraints) {
            // Trong lúc animate, dùng layout hẹp theo width thực tế.
            final narrow = constraints.maxWidth < 140;
            return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        narrow ? 10 : 16,
                        18,
                        narrow ? 10 : 12,
                        8,
                      ),
                      child: narrow ? _collapsedHeader() : _expandedHeader(),
                    ),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(
                          narrow ? 8 : 12,
                          4,
                          narrow ? 8 : 12,
                          12,
                        ),
                        children: [
                          for (final route in _routes)
                            _SidebarTile(
                              icon: _icon(route),
                              iconKind: _iconKind(route),
                              label: route.label,
                              active: _isActive(route),
                              collapsed: narrow,
                              onTap: () {
                                if (route.isImplemented) {
                                  widget.onSelect(route);
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '${route.label} — đang phát triển',
                                      ),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                            ),
                          const SizedBox(height: 8),
                          Divider(
                            height: 1,
                            color: DashboardColors.cardBorder
                                .withValues(alpha: 0.9),
                          ),
                          if (!narrow)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                              child: Text(
                                'CÀI ĐẶT',
                                style: GoogleFonts.beVietnamPro(
                                  color: DashboardColors.textMuted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          _SidebarTile(
                            icon: Icons.person_outline_rounded,
                            label: 'Hồ sơ',
                            active: false,
                            collapsed: narrow,
                            onTap: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Hồ sơ — đang phát triển'),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                          _SidebarTile(
                            icon: Icons.settings_outlined,
                            label: 'Điều khiển RAS',
                            active: widget.selected == AppRoute.deviceSetup ||
                                widget.selected == AppRoute.devices,
                            collapsed: narrow,
                            onTap: () {
                              if (widget.onOpenDeviceSetup != null) {
                                widget.onOpenDeviceSetup!();
                              } else {
                                widget.onSelect(AppRoute.devices);
                              }
                            },
                          ),
                          _SidebarTile(
                            icon: Icons.logout_rounded,
                            label: 'Đăng xuất',
                            active: false,
                            collapsed: narrow,
                            danger: true,
                            onTap: widget.onLogout,
                          ),
                        ],
                      ),
                    ),
                  ],
            );
          },
        ),
        ],
      ),
      ),
    );
  }

  Widget _expandedHeader() {
    final text = GoogleFonts.beVietnamPro;
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            tooltip: 'Thu gọn menu',
            onPressed: () => setState(() => _collapsed = true),
            icon: Icon(
              Icons.chevron_left_rounded,
              color: DashboardColors.textMuted,
            ),
          ),
        ),
        Image.asset(
          'assets/images/logo.png',
          height: 64,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Text(
            'CrabSense',
            style: text(
              color: DashboardColors.brand,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'CrabSense',
          style: text(
            color: const Color(0xFF153B56),
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Trại nuôi cua lột thông minh',
          textAlign: TextAlign.center,
          style: text(
            color: const Color(0xFF526F79),
            fontSize: 11,
            fontWeight: FontWeight.w500,
            height: 1.3,
          ),
        ),
      ],
    );
  }

  Widget _collapsedHeader() {
    return Column(
      children: [
        Image.asset('assets/images/logo.png', height: 36),
        const SizedBox(height: 8),
        IconButton(
          tooltip: 'Mở rộng menu',
          onPressed: () => setState(() => _collapsed = false),
          icon: Icon(
            Icons.menu_rounded,
            color: DashboardColors.textMuted,
          ),
        ),
      ],
    );
  }
}

class _SidebarTile extends StatelessWidget {
  const _SidebarTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.iconKind,
    this.collapsed = false,
    this.danger = false,
  });

  final IconData icon;
  final CrabIconKind? iconKind;
  final String label;
  final bool active;
  final bool collapsed;
  final bool danger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = danger
        ? const Color(0xFFDC2626)
        : active
            ? DashboardColors.brand
            : const Color(0xFF3D6B5F);

    final tile = Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Material(
        color: active
            ? const Color(0xFFCFF6E4)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 8 : 12,
              vertical: 10,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Khi đang animate mở rộng, width còn hẹp nhưng collapsed=false
                // → phải vẫn render icon-only để tránh overflow.
                final narrow = collapsed || constraints.maxWidth < 56;
                if (narrow) {
                  return Center(
                    child: _leading(
                      size: iconKind != null ? 28 : 22,
                      color: accent,
                    ),
                  );
                }
                return Row(
                  children: [
                    _leading(
                      size: iconKind != null ? 26 : 20,
                      color: accent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.beVietnamPro(
                          fontSize: 13.5,
                          fontWeight:
                              active ? FontWeight.w700 : FontWeight.w500,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );

    if (!collapsed) return tile;
    return Tooltip(
      message: label,
      waitDuration: const Duration(milliseconds: 400),
      child: tile,
    );
  }

  Widget _leading({required double size, required Color color}) {
    final kind = iconKind;
    if (kind != null) {
      return CrabIcon(kind: kind, size: size, color: color);
    }
    return Icon(icon, size: size, color: color);
  }
}
