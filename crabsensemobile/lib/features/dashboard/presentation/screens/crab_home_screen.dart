import '../../../../core/errors/exceptions.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/cupertino.dart';

import '../../../../app/routes.dart';
import '../../../../core/device_preferences.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../shared/widgets/backgrounds/fe_wave_background.dart';
import '../../../../core/network/network_info.dart';
import '../../../../core/providers/selected_farm_provider.dart';
import '../../../../shared/models/crab_icon_kind.dart';
import '../../../../shared/widgets/common/crab_icon.dart';
import '../../../../widgets/branded_loading_screen.dart';
import '../../../authentication/domain/entities/user.dart';
import '../../../authentication/presentation/bloc/auth_bloc.dart';
import '../../../authentication/presentation/bloc/auth_state.dart';
import '../../../harvest/presentation/screens/frozen_inbound_screen.dart';
import '../../../harvest/presentation/screens/frozen_outbound_screen.dart';
import '../../../harvest/presentation/widgets/harvest_assignments_screen.dart';
import '../../../home/domain/models/home_models.dart';
import '../../../home/presentation/providers/home_provider.dart';
import '../../../home/presentation/widgets/home_palette.dart';
import '../../../home/presentation/widgets/water_quality_overview.dart';
import '../../../water_quality/data/repositories/scoped_history_service.dart';

class CrabHomeScreen extends ConsumerStatefulWidget {
  const CrabHomeScreen({super.key});

  @override
  ConsumerState<CrabHomeScreen> createState() => _CrabHomeScreenState();
}

class _CrabHomeScreenState extends ConsumerState<CrabHomeScreen> {
  static const navy = Color(0xFF123968);
  static const blue = Color(0xFF168BE5);
  static const page = kHomeBg;
  final Set<String> _completedTaskIds = <String>{};
  Timer? _activityPoll;

  @override
  void initState() {
    super.initState();
    DevicePreferences.instance.addListener(_startPolling);
    _startPolling();
  }

  void _startPolling() {
    _activityPoll?.cancel();
    _activityPoll = Timer.periodic(Duration(seconds: DevicePreferences.instance.refreshSeconds), (_) {
      if (!mounted) return;
      ref.read(homeStateProvider.notifier).refresh();
    });
  }

  @override
  void dispose() {
    DevicePreferences.instance.removeListener(_startPolling);
    _activityPoll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final homeState = ref.watch(homeStateProvider);
    return homeState.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: false,
      loading: () => const BrandedLoadingScreen(
        message: 'Đang tải trang trại...',
        subtitle: 'Đang đồng bộ dữ liệu hộp nuôi',
        background: FeWaveBackground(opacity: 0.62),
      ),
      error: (error, _) {
        // 2026-12-03 16:40 (+07): phiên lưu hỏng (CacheException) cũng đưa về đăng nhập.
        final unauthorized =
            (error is DioException && error.response?.statusCode == 401) ||
            error is CacheException;
        if (unauthorized) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              context.go(RoutePaths.login);
              Future<void>.microtask(() => ref.invalidate(homeStateProvider));
            }
          });
        }
        return Scaffold(
          backgroundColor: page,
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    unauthorized
                        ? 'Phiên đăng nhập đã hết hạn. Đang chuyển về Login...'
                        : 'Không tải được dữ liệu Home. Vui lòng thử lại.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF5A6B7A)),
                  ),
                  if (!unauthorized) ...[
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => ref
                          .read(homeStateProvider.notifier)
                          .loadData(forceRefresh: true),
                      child: const Text('Thử lại'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
      data: (data) {
        final area = ref.watch(selectedFarmProvider).id;
        if (area != null && area != data.selectedFarmId) {
          return const BrandedLoadingScreen(
            message: 'Đang xác minh khu nuôi...',
          );
        }
        return _buildHome(data);
      },
    );
  }

  Widget _buildHome(HomeStateData data) {
    final authState = context.watch<AuthBloc>().state;
    final isFarmStaff =
        authState is Authenticated && authState.user.role == UserRole.farmStaff;

    return Scaffold(
      backgroundColor: page,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _header(data)),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 150),
              sliver: SliverList.list(
                children: [
                  _overview(data),
                  const SizedBox(height: 14),
                  _tasksAndQuick(data, isFarmStaff: isFarmStaff),
                  const SizedBox(height: 14),
                  if (data.recentActivities.isNotEmpty) ...[
                    _recentActivityCard(data),
                    const SizedBox(height: 14),
                  ],
                  _chartAndWater(data),
                  const SizedBox(height: 14),
                  _alerts(data),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(HomeStateData data) {
    final farmLabel = data.selectedFarmName;
    return SizedBox(
      height: 255,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Column(
          children: [
            Row(
              children: [
                // 2026-12-06 15:00 (+07): dùng logo web thay logo PNG cũ.
                Image.asset(
                  'assets/images/crabsense_web_logo.png',
                  width: 38,
                  height: 38,
                  fit: BoxFit.contain,
                ),
                const SizedBox(width: 7),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CrabSense',
                      style: TextStyle(
                        color: navy,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Trại nuôi cua thông minh',
                      style: TextStyle(color: Color(0xFF78909C), fontSize: 9),
                    ),
                  ],
                ),
                const Spacer(),
                _iconButton(
                  Icons.notifications_none_rounded,
                  badge: data.unreadNotificationsCount == null
                      ? '?'
                      : (data.unreadNotificationsCount ?? 0) > 0
                      ? '${data.unreadNotificationsCount}'
                      : null,
                  onTap: () => context.push(RoutePaths.notificationHistory),
                ),
                const SizedBox(width: 7),
                CircleAvatar(
                  radius: 17,
                  backgroundColor: const Color(0xFF17B77A),
                  child: Text(
                    data.operatorName.isEmpty
                        ? 'D'
                        : data.operatorName.substring(0, 1).toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _headerPill(
                    icon: Icons.location_on_rounded,
                    text: farmLabel,
                    trailing: Icons.chevron_right_rounded,
                    onTap: () => _pickFarm(data),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _headerPill(
                    icon: Icons.wb_sunny_rounded,
                    text: '--°C',
                    subtitle: 'Trời nắng nhẹ',
                    trailing: Icons.chevron_right_rounded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              height: 120,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF159BAA).withValues(alpha: .16),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 2026-12-06 15:00 (+07): bỏ ảnh nền trang trại (AI), dùng nền sóng như FE.
                    const FeWaveBackground(opacity: 0.62),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Color(0xF5FFFFFF),
                            Color(0x38FFFFFF),
                            Colors.transparent,
                          ],
                          stops: [0, .42, .72],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Chào bạn!',
                            style: TextStyle(
                              color: navy,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Chúc bạn một ngày làm việc hiệu quả!',
                            style: TextStyle(
                              color: navy.withValues(alpha: .82),
                              fontSize: 10,
                              shadows: [
                                Shadow(
                                  color: Colors.white.withValues(alpha: .8),
                                  blurRadius: 3,
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: SizedBox(
                              width: 150,
                              height: 40,
                              child: const Align(
                                alignment: Alignment.bottomLeft,
                                child: Text(
                                  'Vì một tương lai xanh',
                                  style: TextStyle(
                                    color: CrabSenseColors.primary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerPill({
    required IconData icon,
    required String text,
    String? subtitle,
    IconData? trailing,
    VoidCallback? onTap,
  }) {
    final child = Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2F0E9)),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 18,
            color: icon == Icons.wb_sunny_rounded
                ? const Color(0xFFF3A51B)
                : const Color(0xFF176D70),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: navy,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFF78909C),
                      fontSize: 8,
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null)
            const Icon(
              Icons.chevron_right_rounded,
              size: 17,
              color: Color(0xFF90A4AE),
            ),
        ],
      ),
    );
    if (onTap == null) return child;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: child,
      ),
    );
  }

  void _pickFarm(HomeStateData data) {
    final farms = data.availableFarms;
    if (farms.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chưa có khu vực để chuyển.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final selectedId = ref.read(selectedFarmProvider).id ?? data.selectedFarmId;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                'Chọn khu vực',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: navy,
                ),
              ),
            ),
            for (final farm in farms)
              ListTile(
                title: Text(farm.name),
                trailing: farm.id == selectedId
                    ? const Icon(Icons.check_rounded, color: Color(0xFF17B77A))
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  ref.read(homeStateProvider.notifier).switchFarm(farm.id);
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _overview(HomeStateData data) {
    final tiles = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            _OverviewTile(
              'Tổng số hộp',
              homeCountLabel(data.farmSummary.totalBoxes),
              Icon(Icons.inventory_2_rounded, size: 20, color: blue),
              blue,
            ),
            const SizedBox(width: 5),
            _OverviewTile(
              'Tổng số cua',
              homeCountLabel(data.farmSummary.totalCrabs),
              CrabIcon(
                kind: CrabIconKind.crabNormal,
                size: 20,
                color: const Color(0xFF168BE5),
              ),
              const Color(0xFF168BE5),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            _OverviewTile(
              'Cần theo dõi',
              homeCountLabel(data.boxStatusCounts['watch']),
              const Icon(
                Icons.warning_amber_rounded,
                size: 20,
                color: Color(0xFFF09A27),
              ),
              const Color(0xFFF09A27),
            ),
            const SizedBox(width: 5),
            _OverviewTile(
              'Lột xác',
              homeCountLabel(data.boxStatusCounts['molting']),
              const Icon(
                Icons.autorenew_rounded,
                size: 20,
                color: Color(0xFFF3EAFE),
              ),
              const Color(0xFFF3EAFE),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            _OverviewTile(
              'Bình thường',
              homeCountLabel(data.boxStatusCounts['normal']),
              const Icon(
                Icons.check_circle_rounded,
                size: 20,
                color: Color(0xFF16A66A),
              ),
              const Color(0xFF16A66A),
            ),
            const SizedBox(width: 5),
            _OverviewTile(
              'Hộp trống',
              homeCountLabel(data.boxStatusCounts['empty']),
              const Icon(
                Icons.inventory_2_outlined,
                size: 20,
                color: Color(0xFF9AA7B2),
              ),
              const Color(0xFF9AA7B2),
            ),
          ],
        ),
      ],
    );
    final donut = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 98,
          height: 98,
          child: CustomPaint(
            painter: _DonutPainter(
              normal: data.boxStatusCounts['normal'] ?? 0,
              watch: data.boxStatusCounts['watch'] ?? 0,
              molting: data.boxStatusCounts['molting'] ?? 0,
              alert: data.boxStatusCounts['alert'] ?? 0,
              empty: data.boxStatusCounts['empty'] ?? 0,
              unknown: data.boxStatusCounts['unknown'] ?? 0,
            ),
            child: Center(
              child: Text(
                homeCountLabel(data.farmSummary.totalCrabs),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: navy,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const Text('Tổng số cua', style: TextStyle(fontSize: 9, color: navy)),
        const SizedBox(height: 3),
        _Legend(
          'Bình thường',
          _legendValue(
            data.boxStatusCounts['normal'],
            data.boxStatusCounts['total'],
          ),
          CrabSenseColors.statusNormal,
        ),
        _Legend(
          'Cần theo dõi',
          _legendValue(
            data.boxStatusCounts['watch'],
            data.boxStatusCounts['total'],
          ),
          CrabSenseColors.statusWatch,
        ),
        _Legend(
          'Lột xác',
          _legendValue(
            data.boxStatusCounts['molting'],
            data.boxStatusCounts['total'],
          ),
          CrabSenseColors.molt,
        ),
        _Legend(
          'Cảnh báo',
          _legendValue(
            data.boxStatusCounts['alert'],
            data.boxStatusCounts['total'],
          ),
          CrabSenseColors.statusRisk,
        ),
        _Legend(
          'Hộp trống',
          _legendValue(
            data.boxStatusCounts['empty'],
            data.boxStatusCounts['total'],
          ),
          CrabSenseColors.statusIdle,
        ),
        _Legend(
          'Chưa xác định',
          _legendValue(
            data.boxStatusCounts['unknown'],
            data.boxStatusCounts['total'],
          ),
          const Color(0xFF56636D),
        ),
      ],
    );
    return _card(
      title: 'Tổng quan trại nuôi',
      action: 'Xem chi tiết',
      onAction: () => context.push(RoutePaths.boxes),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(flex: 3, child: donut),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: tiles),
        ],
      ),
    );
  }

  Widget _waterAndChart(HomeStateData data) => Column(
    children: [_waterCard(data), const SizedBox(height: 14), _chartCard(data)],
  );

  Widget _chartAndWater(HomeStateData data) => Column(
    children: [
      _waterAndChart(data),
      const SizedBox(height: 14),
      _boxStatusHistoryCard(data),
    ],
  );
  Widget _tasksAndQuick(HomeStateData data, {required bool isFarmStaff}) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _tasksCard(data, isFarmStaff: isFarmStaff)),
          const SizedBox(width: 14),
          Expanded(child: _quickActions()),
        ],
      ),
    );
  }

  void _openActivityLog() {
    final items =
        ref.read(homeStateProvider).valueOrNull?.recentActivities ??
        const <RecentActivityItem>[];
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: page,
          appBar: AppBar(
            backgroundColor: page,
            foregroundColor: navy,
            elevation: 0,
            title: const Text(
              'Nhật ký hoạt động',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          body: items.isEmpty
              ? const Center(child: Text('Chưa có hoạt động điều khiển.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) => _activityRow(items[i]),
                ),
        ),
      ),
    );
  }

  Widget _recentActivityCard(HomeStateData data) => _card(
    title: 'Nhật ký hoạt động gần đây',
    action: 'Xem tất cả',
    onAction: _openActivityLog,
    child: Column(
      children: [
        for (final activity in data.recentActivities.take(5))
          _activityRow(activity),
      ],
    ),
  );

  Widget _activityRow(RecentActivityItem activity) {
    final sentence = _activitySentence(activity);
    final text = sentence.toLowerCase();
    final icon = text.contains('tắt') || text.contains('bật')
        ? Icons.power_settings_new_rounded
        : text.contains('auto') || text.contains('tự động')
        ? Icons.autorenew_rounded
        : text.contains('chuyển') || text.contains('move')
        ? Icons.swap_horiz_rounded
        : text.contains('thêm')
        ? Icons.person_add_alt_1_rounded
        : text.contains('qr')
        ? Icons.qr_code_scanner_rounded
        : text.contains('thu hoạch')
        ? Icons.inventory_2_outlined
        : Icons.history_rounded;
    final color = text.contains('cảnh báo')
        ? const Color(0xFFE34850)
        : const Color(0xFF159BAA);

    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: .10),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              sentence,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: navy,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _activityTime(activity.timestamp),
            style: const TextStyle(color: Color(0xFF90A4AE), fontSize: 9),
          ),
        ],
      ),
    );
  }

  String _activitySentence(RecentActivityItem activity) {
    for (final part in activity.description.split('|')) {
      final text = part.trim();
      if (text.isEmpty) continue;
      if (RegExp(r'^[0-9a-fA-F]{16,}$').hasMatch(text)) continue;
      if (RegExp(r'^ch\d+$', caseSensitive: false).hasMatch(text)) continue;
      if (text.toLowerCase().startsWith('crabsense-')) continue;
      return text;
    }
    switch (activity.title.toLowerCase()) {
      case 'on':
      case 'start':
      case 'ras_on':
      case 'bật thiết bị':
        return 'Bật thiết bị';
      case 'off':
      case 'stop':
      case 'ras_off':
      case 'tắt thiết bị':
        return 'Tắt thiết bị';
      case 'auto':
        return 'Chuyển sang tự động';
      case 'manual':
        return 'Chuyển sang thủ công';
      default:
        return activity.title;
    }
  }

  String _activityTime(DateTime? timestamp) {
    if (timestamp == null) return 'Chưa có thời gian';
    final local = timestamp.toLocal();
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  String _legendValue(int? value, int? total) {
    if (value == null) return '—';
    if (total == null || total <= 0 || value > total) return '$value  —';
    return '$value  ${(value * 100 / total).round()}%';
  }

  List<TodayTaskItem> _tasksForDisplay(HomeStateData data) {
    return data.todayTasks;
  }

  Widget _waterCard(HomeStateData data) {
    final selectedArea = ref.watch(selectedFarmProvider).id;
    final areaId = data.selectedFarmId;
    final scoped =
        areaId != null &&
        areaId.isNotEmpty &&
        areaId != 'default' &&
        (selectedArea == null || selectedArea == areaId);
    // Reuse the qualified per-sensor Home view, including session, transport,
    // lifecycle and freshness guards. Never select a sensor by its value.
    return WaterQualityOverview(
      key: ValueKey('dashboard-water-${areaId ?? ''}'),
      metrics: data.waterMetrics,
      areaId: scoped ? areaId : null,
      online: scoped && data.isOnline && !data.isOfflineCached,
      session: sl<ScopedHistoryService>(),
      network: sl<NetworkInfo>(),
      onViewDetailsPressed: () {
        final currentArea = ref.read(selectedFarmProvider).id;
        if (areaId == null ||
            !scoped ||
            (currentArea != null && currentArea != areaId))
          return;
        context.push(RoutePaths.waterQualityForFarm(areaId));
      },
    );
  }

  Widget _chartCard(HomeStateData data) {
    final history = [...data.feedingHistory];
    while (history.isNotEmpty &&
        history.last.many + history.last.little + history.last.none == 0) {
      history.removeLast();
    }
    return _card(
      title: 'Lịch sử cho ăn (7 ngày)',
      child: history.isEmpty
          ? const SizedBox(
              height: 120,
              child: Center(
                child: Text(
                  'Chưa có dữ liệu lịch sử cho ăn từ API',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFF708090), fontSize: 11),
                ),
              ),
            )
          : Column(
              children: [
                SizedBox(
                  height: 150,
                  child: CustomPaint(
                    painter: _FeedingHistoryPainter(history),
                    child: const SizedBox.expand(),
                  ),
                ),
                const SizedBox(height: 8),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _ChartLegend('Ăn nhiều', Color(0xFF159BAA)),
                    SizedBox(width: 14),
                    _ChartLegend('Ăn ít', Color(0xFFF09A27)),
                    SizedBox(width: 14),
                    _ChartLegend('Không ăn', Color(0xFF9AA7B2)),
                  ],
                ),
                const SizedBox(height: 8),
                _feedingSummary(history.last),
              ],
            ),
    );
  }

  Widget _feedingSummary(FeedingHistoryDay latest) {
    final entries = [
      ('Ăn nhiều', latest.many, const Color(0xFF159BAA)),
      ('Ăn ít', latest.little, const Color(0xFFF09A27)),
      ('Không ăn', latest.none, const Color(0xFF9AA7B2)),
    ];
    return Row(
      children: [
        for (var i = 0; i < entries.length; i++)
          Expanded(
            child: Container(
              margin: EdgeInsets.only(left: i == 0 ? 0 : 5),
              padding: const EdgeInsets.symmetric(vertical: 5),
              decoration: BoxDecoration(
                color: entries[i].$3.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Column(
                children: [
                  Text(
                    entries[i].$1,
                    style: TextStyle(fontSize: 8, color: entries[i].$3),
                  ),
                  Text(
                    '${entries[i].$2}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: entries[i].$3,
                    ),
                  ),
                  const Text(
                    'con',
                    style: TextStyle(fontSize: 8, color: Color(0xFF708090)),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _boxStatusHistoryCard(HomeStateData data) => _card(
    title: 'Tình trạng cua (7 ngày)',
    child: data.boxStatusHistory.isEmpty
        ? const SizedBox(
            height: 120,
            child: Center(
              child: Text(
                'Chưa có lịch sử trạng thái từ API',
                style: TextStyle(color: Color(0xFF708090), fontSize: 11),
              ),
            ),
          )
        : Column(
            children: [
              SizedBox(
                height: 95,
                child: CustomPaint(
                  painter: _BoxStatusHistoryPainter(data.boxStatusHistory),
                  child: const SizedBox.expand(),
                ),
              ),
              _statusHistoryLegend(_latestStatusHistory(data.boxStatusHistory)),
              const SizedBox(height: 8),
              _statusHistorySummary(
                _latestStatusHistory(data.boxStatusHistory),
              ),
            ],
          ),
  );

  BoxStatusHistoryDay _latestStatusHistory(List<BoxStatusHistoryDay> history) =>
      history.lastWhere(
        (day) =>
            day.normal + day.watch + day.molting + day.alert + day.empty > 0,
        orElse: () => history.last,
      );

  Widget _statusHistoryLegend(BoxStatusHistoryDay latest) {
    final entries = [
      ('Bình thường', latest.normal, CrabSenseColors.statusNormal),
      ('Cần theo dõi', latest.watch, CrabSenseColors.statusWatch),
      ('Lột xác', latest.molting, CrabSenseColors.molt),
      ('Cảnh báo', latest.alert, CrabSenseColors.statusRisk),
      ('Hộp trống', latest.empty, CrabSenseColors.statusIdle),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (final entry in entries)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: entry.$3,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  entry.$1,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF708090),
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
        ],
      ),
    );
  }

  Widget _statusHistorySummary(BoxStatusHistoryDay latest) {
    final entries = [
      ('Bình thường', latest.normal, CrabSenseColors.statusNormal),
      ('Cần theo dõi', latest.watch, CrabSenseColors.statusWatch),
      ('Lột xác', latest.molting, CrabSenseColors.molt),
      ('Cảnh báo', latest.alert, CrabSenseColors.statusRisk),
      ('Hộp trống', latest.empty, CrabSenseColors.statusIdle),
    ];

    return Row(
      children: [
        for (final entry in entries)
          Expanded(
            child: Container(
              height: 56,
              margin: const EdgeInsets.only(right: 3),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: entry.$3.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 10, color: entry.$3),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          entry.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 6.5, color: entry.$3),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${entry.$2} hộp',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: entry.$3,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _statusAndTasks(HomeStateData data) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _statusCard(data)),
      const SizedBox(width: 10),
      Expanded(child: _tasksCard(data)),
    ],
  );

  Widget _statusCard(HomeStateData data) => _card(
    title: 'Tình trạng hộp cua',
    child: Column(
      children: [
        SizedBox(
          width: 110,
          height: 110,
          child: CustomPaint(
            painter: _DonutPainter(
              normal: data.boxStatusCounts['normal'] ?? 0,
              watch: data.boxStatusCounts['watch'] ?? 0,
              molting: data.boxStatusCounts['molting'] ?? 0,
              alert: data.boxStatusCounts['alert'] ?? 0,
              empty: data.boxStatusCounts['empty'] ?? 0,
              unknown: data.boxStatusCounts['unknown'] ?? 0,
            ),
            child: Center(
              child: Text(
                '${homeCountLabel(data.farmSummary.totalBoxes)}\nhộp cua',
                textAlign: TextAlign.center,
                style: TextStyle(color: navy, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 2,
          children: [
            _Legend(
              'Bình thường',
              homeCountLabel(data.boxStatusCounts['normal']),
              CrabSenseColors.statusNormal,
            ),
            _Legend(
              'Cần theo dõi',
              homeCountLabel(data.boxStatusCounts['watch']),
              CrabSenseColors.statusWatch,
            ),
            _Legend(
              'Lột xác',
              homeCountLabel(data.boxStatusCounts['molting']),
              CrabSenseColors.molt,
            ),
            _Legend(
              'Cảnh báo',
              homeCountLabel(data.boxStatusCounts['alert']),
              CrabSenseColors.statusRisk,
            ),
            _Legend(
              'Hộp trống',
              homeCountLabel(data.boxStatusCounts['empty']),
              CrabSenseColors.statusIdle,
            ),
            _Legend(
              'Chưa xác định',
              homeCountLabel(data.boxStatusCounts['unknown']),
              const Color(0xFF56636D),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _tasksCard(HomeStateData data, {bool isFarmStaff = false}) => _card(
    title: 'Việc cần làm hôm nay',
    action: 'Xem tất cả',
    onAction: () => context.push(RoutePaths.scheduledTasks),
    child: Column(
      children: [
        _ProgressLine(
          completed: data.todayTasks.where((task) => task.isCompleted).length,
          total: data.todayTasks.length,
        ),
        ..._tasksForDisplay(data)
            .take(5)
            .map(
              (task) => _Task(
                task.title,
                task.target,
                task.isCompleted || _completedTaskIds.contains(task.id),
                onTap: () => setState(() {
                  if (_completedTaskIds.contains(task.id)) {
                    _completedTaskIds.remove(task.id);
                  } else {
                    _completedTaskIds.add(task.id);
                  }
                }),
              ),
            ),

        // Đây là lối vào danh sách Assignment; không phải checkbox hoàn thành.
        // Chỉ Staff mới được hiển thị mục này.
        if (isFarmStaff) ...[
          const Divider(height: 14),
          InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const HarvestAssignmentsScreen(),
              ),
            ),
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.assignment_outlined, color: blue, size: 18),
                  SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nhiệm vụ thu hoạch',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Xem và xử lý nhiệm vụ được giao',
                          style: TextStyle(
                            fontSize: 8,
                            color: Color(0xFF708090),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF708090),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 14),
          InkWell(
            onTap: () => context.push(RoutePaths.inboundTasks),
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.inventory_2_outlined, color: blue, size: 18),
                  SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nhiệm vụ nhập hàng',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Kiểm tra lô cua và nhiệm vụ thả cua',
                          style: TextStyle(
                            fontSize: 8,
                            color: Color(0xFF708090),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF708090),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 14),
          InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const FrozenOutboundScreen(),
              ),
            ),
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.local_shipping_outlined, color: blue, size: 18),
                  SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Xuất kho đông lạnh',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Lập phiếu và xác nhận giao cua',
                          style: TextStyle(
                            fontSize: 8,
                            color: Color(0xFF708090),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF708090),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 14),
          InkWell(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const FrozenInboundScreen(),
              ),
            ),
            borderRadius: BorderRadius.circular(8),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.move_to_inbox_outlined, color: blue, size: 18),
                  SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Xác nhận nhập kho đông lạnh',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Xác nhận cua từ Voucher đã hoàn tất',
                          style: TextStyle(
                            fontSize: 8,
                            color: Color(0xFF708090),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: Color(0xFF708090),
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _quickActions() => _card(
    title: 'Thao tác nhanh',
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 80,
                child: _Quick(
                  'Farm Box',
                  Icons.inventory_2_rounded,
                  () => context.push(RoutePaths.boxes),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 80,
                child: _Quick('Chất lượng\nnước', Icons.water_drop_rounded, () {
                  final id = ref.read(selectedFarmProvider).id;
                  context.push(
                    id != null && id.isNotEmpty
                        ? RoutePaths.waterQualityForFarm(id)
                        : RoutePaths.waterQuality,
                  );
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 80,
                child: _Quick(
                  'Pha nước\n& khoáng',
                  Icons.science_rounded,
                  () => context.push(RoutePaths.mineralDosing),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: SizedBox(
                height: 80,
                child: _Quick(
                  'AI lột\nxác',
                  Icons.auto_awesome_rounded,
                  () => context.push(RoutePaths.aiCenter),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _alerts(HomeStateData data) => _card(
    title: 'Cảnh báo gần đây',
    action: 'Xem tất cả',
    child: Column(
      children: data.topAlerts.take(3).map((alert) {
        final color = switch (alert.severity) {
          AlertSeverityLevel.critical => const Color(0xFFE64C4C),
          AlertSeverityLevel.warning => const Color(0xFFF09A27),
          AlertSeverityLevel.info => const Color(0xFF7B3FE4),
        };
        return _Alert(
          '${alert.title} ${alert.location}',
          _activityTime(alert.timestamp),
          color,
          Icons.warning_rounded,
        );
      }).toList(),
    ),
  );

  Widget _card({
    required String title,
    Widget? child,
    String? action,
    Widget? actionWidget,
    Color actionColor = blue,
    VoidCallback? onAction,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFC9E4D6), width: 1.1),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF147E75).withValues(alpha: .10),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
        BoxShadow(
          color: const Color(0xFF3FA83F).withValues(alpha: .05),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        children: [
          const Positioned.fill(
            child: FeWaveBackground(base: Colors.transparent, opacity: 0.32),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: navy,
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (actionWidget != null) actionWidget,
                    if (action != null)
                      InkWell(
                        onTap: onAction,
                        child: Text(
                          action,
                          style: TextStyle(
                            color: actionColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (child != null) child,
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _iconButton(IconData icon, {String? badge, VoidCallback? onTap}) =>
      GestureDetector(
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: navy, size: 20),
            ),
            if (badge != null)
              Positioned(
                right: -2,
                top: -4,
                child: CircleAvatar(
                  radius: 7,
                  backgroundColor: Colors.red,
                  child: Text(
                    badge,
                    style: const TextStyle(color: Colors.white, fontSize: 8),
                  ),
                ),
              ),
          ],
        ),
      );

  Widget _bottomNavigation() => NavigationBar(
    height: 72,
    backgroundColor: Colors.white,
    selectedIndex: 0,
    onDestinationSelected: (_) {},
    destinations: const [
      NavigationDestination(
        icon: Icon(CupertinoIcons.house),
        selectedIcon: Icon(CupertinoIcons.house_fill),
        label: 'Trang chủ',
      ),
      NavigationDestination(
        icon: Icon(CupertinoIcons.archivebox),
        label: 'Farm Box',
      ),
      NavigationDestination(
        icon: Icon(CupertinoIcons.add_circled_solid, size: 42, color: blue),
        label: 'Ghi nhận',
      ),
      NavigationDestination(
        icon: Icon(CupertinoIcons.chart_bar),
        label: 'Thống kê',
      ),
      NavigationDestination(
        icon: Icon(CupertinoIcons.person),
        label: 'Cá nhân',
      ),
    ],
  );
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
  });
  final String value;
  final String label;
  final Widget icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        icon,
        Text(
          value,
          style: const TextStyle(
            color: Color(0xFF123968),
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF50657A), fontSize: 8),
        ),
      ],
    ),
  );
}

class _OverviewTile extends StatelessWidget {
  const _OverviewTile(this.label, this.value, this.icon, this.color);

  final String label;
  final String value;
  final Widget icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                maxLines: 1,
                style: const TextStyle(
                  color: Color(0xFF123968),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  height: 1.1,
                ),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: const TextStyle(
                  fontSize: 7,
                  color: Color(0xFF50657A),
                  height: 1.1,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ChartLegend extends StatelessWidget {
  const _ChartLegend(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(
        label,
        style: const TextStyle(fontSize: 9, color: Color(0xFF123968)),
      ),
    ],
  );
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        CircleAvatar(radius: 4, backgroundColor: color),
        const SizedBox(width: 5),
        SizedBox(
          width: 82,
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 9, height: 1.1),
          ),
        ),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 8, color: Color(0xFF50657A)),
          ),
        ),
      ],
    ),
  );
}

class _Task extends StatelessWidget {
  const _Task(this.title, this.detail, this.done, {this.onTap});
  final String title;
  final String detail;
  final bool done;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_box : Icons.check_box_outline_blank,
            color: done ? Colors.green : Colors.grey,
            size: 16,
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  detail,
                  style: const TextStyle(fontSize: 8, color: Color(0xFF708090)),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ProgressLine extends StatelessWidget {
  const _ProgressLine({required this.completed, required this.total});
  final int completed;
  final int total;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            '$completed/$total công việc đã hoàn thành',
            style: const TextStyle(fontSize: 8, color: Color(0xFF708090)),
          ),
        ),
        Text(
          total == 0 ? '--' : '${(completed / total * 100).round()}%',
          style: const TextStyle(fontSize: 8, color: Color(0xFF708090)),
        ),
      ],
    ),
  );
}

class _Quick extends StatelessWidget {
  const _Quick(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: const Color(0xFFEAF5EE),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 28, color: CrabSenseColors.primary),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            style: const TextStyle(
              color: Color(0xFF123968),
              fontSize: 9,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Alert extends StatelessWidget {
  const _Alert(this.text, this.time, this.color, this.icon);
  final String text;
  final String time;
  final Color color;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 5),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Row(
      children: [
        Icon(icon, color: color, size: 15),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 9))),
        Text(
          time,
          style: const TextStyle(fontSize: 8, color: Color(0xFF708090)),
        ),
      ],
    ),
  );
}

class _LinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF168BE5)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final points = [
      Offset(10, size.height * .68),
      Offset(size.width * .22, size.height * .68),
      Offset(size.width * .43, size.height * .45),
      Offset(size.width * .62, size.height * .16),
      Offset(size.width * .78, size.height * .42),
      Offset(size.width - 10, size.height * .55),
    ];
    final grid = Paint()
      ..color = const Color(0xFFE5EEF5)
      ..strokeWidth = 1;
    for (var i = 1; i < 5; i++)
      canvas.drawLine(
        Offset(0, size.height * i / 5),
        Offset(size.width, size.height * i / 5),
        grid,
      );
    const labelStyle = TextStyle(color: Color(0xFF708090), fontSize: 8);
    _label(canvas, '32', const Offset(0, 2), labelStyle);
    _label(canvas, '28', Offset(0, size.height * .45), labelStyle);
    _label(canvas, '24', Offset(0, size.height - 14), labelStyle);
    const times = ['0h', '4h', '8h', '12h', '16h', '20h'];
    for (var i = 0; i < times.length; i++) {
      _label(
        canvas,
        times[i],
        Offset(i * (size.width - 20) / 5 + 3, size.height - 2),
        labelStyle,
      );
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++)
      path.lineTo(points[i].dx, points[i].dy);
    canvas.drawPath(path, paint);
    for (final point in points)
      canvas.drawCircle(point, 3, Paint()..color = const Color(0xFF168BE5));
  }

  void _label(Canvas canvas, String text, Offset offset, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FeedingHistoryPainter extends CustomPainter {
  const _FeedingHistoryPainter(this.days);

  final List<FeedingHistoryDay> days;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.length < 2) return;
    const left = 24.0;
    const bottom = 22.0;
    final chartWidth = size.width - left;
    final chartHeight = size.height - bottom;
    final maxValue = days
        .expand((day) => [day.many, day.little, day.none])
        .fold<int>(1, math.max);
    final labelStyle = const TextStyle(color: Color(0xFF708090), fontSize: 8);
    final grid = Paint()
      ..color = const Color(0xFFE5EEF2)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = chartHeight * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
      _label(
        canvas,
        '${(maxValue * (4 - i) / 4).round()}',
        Offset(0, y - 4),
        labelStyle,
      );
    }
    for (var i = 0; i < days.length; i++) {
      final x = left + i * chartWidth / (days.length - 1);
      final date = days[i].date;
      _label(
        canvas,
        '${date.day}/${date.month}',
        Offset(x - 10, chartHeight + 5),
        labelStyle,
      );
    }
    final colors = [
      const Color(0xFF159BAA),
      const Color(0xFFF09A27),
      const Color(0xFF9AA7B2),
    ];
    final values = [
      days.map((day) => day.many).toList(),
      days.map((day) => day.little).toList(),
      days.map((day) => day.none).toList(),
    ];
    for (var series = 0; series < values.length; series++) {
      final points = <Offset>[];
      for (var i = 0; i < values[series].length; i++) {
        points.add(
          Offset(
            left + i * chartWidth / (days.length - 1),
            chartHeight - values[series][i] / maxValue * chartHeight,
          ),
        );
      }
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        final previous = points[i - 1];
        final current = points[i];
        final middleX = (previous.dx + current.dx) / 2;
        path.cubicTo(
          middleX,
          previous.dy,
          middleX,
          current.dy,
          current.dx,
          current.dy,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[series]
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
      for (final point in points) {
        canvas.drawCircle(point, 2.5, Paint()..color = colors[series]);
      }
    }
  }

  void _label(Canvas canvas, String text, Offset offset, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _FeedingHistoryPainter oldDelegate) =>
      oldDelegate.days != days;
}

class _BoxStatusHistoryPainter extends CustomPainter {
  const _BoxStatusHistoryPainter(this.days);

  final List<BoxStatusHistoryDay> days;

  @override
  void paint(Canvas canvas, Size size) {
    if (days.length < 2) return;
    const left = 24.0;
    const bottom = 22.0;
    final width = size.width - left;
    final height = size.height - bottom;
    final values = [
      days.map((day) => day.normal).toList(),
      days.map((day) => day.watch).toList(),
      days.map((day) => day.molting).toList(),
      days.map((day) => day.alert).toList(),
      days.map((day) => day.empty).toList(),
    ];
    final colors = [
      CrabSenseColors.statusNormal,
      CrabSenseColors.statusWatch,
      CrabSenseColors.molt,
      CrabSenseColors.statusRisk,
      CrabSenseColors.statusIdle,
    ];
    final maxValue = values.expand((series) => series).fold<int>(1, math.max);
    final grid = Paint()
      ..color = const Color(0xFFE5EEF2)
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = height * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
      _label(canvas, '${(maxValue * (4 - i) / 4).round()}', Offset(0, y - 4));
    }
    for (var i = 0; i < days.length; i++) {
      final x = left + i * width / (days.length - 1);
      final date = days[i].date;
      _label(canvas, '${date.day}/${date.month}', Offset(x - 10, height + 5));
    }
    for (var series = 0; series < values.length; series++) {
      final points = <Offset>[
        for (var i = 0; i < days.length; i++)
          Offset(
            left + i * width / (days.length - 1),
            height - values[series][i] / maxValue * height,
          ),
      ];
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (var i = 1; i < points.length; i++) {
        final previous = points[i - 1];
        final current = points[i];
        final middleX = (previous.dx + current.dx) / 2;
        path.cubicTo(
          middleX,
          previous.dy,
          middleX,
          current.dy,
          current.dx,
          current.dy,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[series]
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
      for (final point in points) {
        canvas.drawCircle(point, 2.5, Paint()..color = colors[series]);
      }
    }
  }

  void _label(Canvas canvas, String text, Offset offset) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(color: Color(0xFF708090), fontSize: 8),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(covariant _BoxStatusHistoryPainter oldDelegate) =>
      oldDelegate.days != days;
}

class _HistoryPainter extends CustomPainter {
  const _HistoryPainter({required this.values});

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2 || size.width <= 0 || size.height <= 0) return;
    final min = values.reduce(math.min);
    final max = values.reduce(math.max);
    final range = (max - min).abs() < .001 ? 1 : max - min;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = i * size.width / (values.length - 1);
      final y =
          size.height - ((values[i] - min) / range * size.height * .8) - 4;
      points.add(Offset(x, y));
    }
    final gridPaint = Paint()
      ..color = const Color(0xFFE5EEF2)
      ..strokeWidth = 1;
    for (var i = 0; i < 4; i++) {
      final y = i * size.height / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    final linePaint = Paint()
      ..color = const Color(0xFF159BAA)
      ..strokeWidth = 2.2
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(path, linePaint);
    for (final point in points) {
      canvas.drawCircle(point, 3, Paint()..color = const Color(0xFF2AA764));
    }
  }

  @override
  bool shouldRepaint(covariant _HistoryPainter oldDelegate) =>
      oldDelegate.values != values;
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter({
    required this.normal,
    required this.watch,
    required this.molting,
    required this.alert,
    required this.empty,
    required this.unknown,
  });

  final int normal;
  final int watch;
  final int molting;
  final int alert;
  final int empty;
  final int unknown;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = [
      CrabSenseColors.statusNormal,
      CrabSenseColors.statusWatch,
      CrabSenseColors.molt,
      CrabSenseColors.statusRisk,
      CrabSenseColors.statusIdle,
      const Color(0xFF56636D),
    ];
    final values = [
      normal.toDouble(),
      watch.toDouble(),
      molting.toDouble(),
      alert.toDouble(),
      empty.toDouble(),
      unknown.toDouble(),
    ];
    final total = values.fold<double>(0, (sum, value) => sum + value);
    if (total == 0) return;
    final rect = Offset.zero & size;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      canvas.drawArc(
        rect.deflate(10),
        start,
        sweep,
        false,
        Paint()
          ..color = colors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 18,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) =>
      normal != oldDelegate.normal ||
      watch != oldDelegate.watch ||
      molting != oldDelegate.molting ||
      alert != oldDelegate.alert ||
      empty != oldDelegate.empty ||
      unknown != oldDelegate.unknown;
}
