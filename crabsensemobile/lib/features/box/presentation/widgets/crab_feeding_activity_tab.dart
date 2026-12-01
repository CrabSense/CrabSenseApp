// ignore_for_file: lines_longer_than_80_chars
// 2026-12-01 14:32 (+07): khôi phục chữ tiếng Việt bị lỗi mã; đọc dữ liệu từ đúng đường dẫn
// của máy chủ và lưu lần cho ăn qua POST /operations (trước đây lưu không có tác dụng).
import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/api_constants.dart';
import '../../../../core/di/injection.dart';
import '../../../../core/network/api_client.dart';

// ── Design tokens ─────────────────────────────────────────────────────────────

const Color _p = Color(0xFF12A87A); // primary
const Color _pDark = Color(0xFF087F5B);
const Color _pLight = Color(0xFFDDF7EE);
const Color _mint = Color(0xFFF3FBF8);
const Color _surf = Color(0xFFFFFFFF);
const Color _bdr = Color(0xFFD8E9E4);
const Color _txM = Color(0xFF12332D);
const Color _txS = Color(0xFF66847C);
const Color _txH = Color(0xFF94A3B8);
const Color _blue = Color(0xFF2495E8);
const Color _blueL = Color(0xFFDBEDFB);
const Color _amber = Color(0xFFF5B700);
const Color _amberL = Color(0xFFFFF8DC);
const Color _red = Color(0xFFEF4444);
const Color _redL = Color(0xFFFEE2E2);
const Color _greenL = Color(0xFFDCFCE7);
const Color _shadow = Color(0x14000000);

// ── Thresholds ────────────────────────────────────────────────────────────────
const double _feedWatchThreshold = 50.0; // %
const int _activityLowThreshold = 30;
const int _activityHighThreshold = 71;

// ── Period enum ───────────────────────────────────────────────────────────────

enum _Period { h24, d7, d30, custom }

extension _PeriodX on _Period {
  String get label => switch (this) {
    _Period.h24 => '24 giờ',
    _Period.d7 => '7 ngày',
    _Period.d30 => '30 ngày',
    _Period.custom => 'Tuỳ chỉnh',
  };
  Duration get duration => switch (this) {
    _Period.h24 => const Duration(hours: 24),
    _Period.d7 => const Duration(days: 7),
    _Period.d30 => const Duration(days: 30),
    _Period.custom => const Duration(days: 7),
  };
}

// ── Models ────────────────────────────────────────────────────────────────────

class _TrendPoint {
  const _TrendPoint({required this.date, required this.value});
  final DateTime date;
  final double value;
}

class _FeedEvent {
  const _FeedEvent({
    required this.id,
    required this.fedAt,
    required this.foodName,
    required this.servedGram,
    required this.eatenGram,
    required this.feedingPercent,
    required this.activityBefore,
    required this.activityAfter,
    required this.operatorName,
    required this.source,
    this.note,
    this.mediaUrl,
    this.cameraId,
    this.feedingDurationMinutes,
  });

  final String id;
  final DateTime fedAt;
  final String foodName;
  final double servedGram;
  // 2026-12-01 14:54 (+07): để trống khi chưa ghi lượng ăn (trước đây hiện nhầm thành 0).
  final double? eatenGram;
  final double? feedingPercent; // 0–100
  final int? activityBefore; // 0–100
  final int? activityAfter; // 0–100
  final String operatorName;
  final String source; // MANUAL | AI_CAMERA | MANUAL_AI | SYSTEM
  final String? note;
  final String? mediaUrl;
  final String? cameraId;
  final int? feedingDurationMinutes;

  factory _FeedEvent.fromJson(Map<String, dynamic> j) {
    double asD(Object? v) =>
        v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;
    int? asI(Object? v) => v is int ? v : int.tryParse(v?.toString() ?? '');

    final served = asD(
      j['quantity'] ?? j['servedGram'] ?? 0,
    );
    final eatenRaw = j['eatenQuantity'] ?? j['eatenGram'];
    final double? eaten = eatenRaw == null ? null : asD(eatenRaw);
    final double? pct = j['feedingPercent'] is num
        ? (j['feedingPercent'] as num).toDouble()
        : served > 0 && eaten != null
        ? (eaten / served * 100).clamp(0.0, 100.0).toDouble()
        : null;

    final food = j['food'] is Map ? j['food'] as Map : <String, dynamic>{};
    final op = j['operator'] is Map
        ? j['operator'] as Map
        : <String, dynamic>{};

    return _FeedEvent(
      id: (j['id'] ?? '').toString(),
      fedAt:
          DateTime.tryParse(
            (j['fedAt'] ?? j['timestamp'] ?? '').toString(),
          )?.toLocal() ??
          DateTime.now(),
      foodName: (food['name'] ?? j['foodType'] ?? j['food'] ?? 'Chưa ghi')
          .toString(),
      servedGram: served,
      eatenGram: eaten,
      feedingPercent: pct,
      activityBefore: asI(j['activityBefore'] ?? j['activityScoreBefore']),
      activityAfter: asI(j['activityAfter'] ?? j['activityScoreAfter']),
      operatorName: (op['name'] ?? j['operatorName'] ?? j['addedBy'] ?? '')
          .toString(),
      source: (j['source'] ?? 'MANUAL').toString().toUpperCase(),
      note: (j['notes'] ?? j['note'])?.toString(),
      mediaUrl: _firstMedia(j['photoUrls'] ?? j['mediaUrls']),
      cameraId: j['cameraId']?.toString(),
      feedingDurationMinutes: asI(
        j['feedingDurationMinutes'] ?? j['durationMinutes'],
      ),
    );
  }

  static String? _firstMedia(dynamic raw) {
    if (raw is List && raw.isNotEmpty) return raw.first.toString();
    if (raw is String && raw.isNotEmpty) return raw;
    return null;
  }
}

class _Summary {
  const _Summary({
    required this.feedingCount,
    required this.finishRate,
    required this.avgFeedingPercent,
    required this.avgActivityScore,
    this.prevFeedingCount,
    this.prevFinishRate,
  });

  final int feedingCount;
  final double? finishRate; // 0–100, null = chưa ghi lượng ăn
  final double? avgFeedingPercent; // 0–100
  final double? avgActivityScore; // 0–100
  final int? prevFeedingCount;
  final double? prevFinishRate;

}

// ── Main tab widget ───────────────────────────────────────────────────────────

class CrabFeedingActivityTab extends StatefulWidget {
  const CrabFeedingActivityTab({required this.crabId, super.key});
  final String crabId;

  @override
  State<CrabFeedingActivityTab> createState() => _CrabFeedingActivityTabState();
}

class _CrabFeedingActivityTabState extends State<CrabFeedingActivityTab> {
  final ApiClient _api = sl<ApiClient>();

  _Period _period = _Period.d7;
  DateTimeRange? _customRange;

  bool _loadingKpi = true;
  bool _loadingCharts = true;
  bool _loadingTable = true;
  String? _error;

  _Summary _summary = const _Summary(
    feedingCount: 0,
    finishRate: null,
    avgFeedingPercent: null,
    avgActivityScore: null,
  );
  List<_TrendPoint> _feedingTrend = [];
  List<_TrendPoint> _activityTrend = [];
  List<_FeedEvent> _events = [];
  int _totalEvents = 0;
  int _currentPage = 1;
  int _pageSize = 10;

  // Detail drawer
  _FeedEvent? _detailEvent;

  // Chart hover sync
  int? _hoveredIndex;

  @override
  void initState() {
    super.initState();
    _fetchAll();
  }

  // ── Date range ──────────────────────────────────────────────────────────────

  DateTimeRange get _range {
    if (_period == _Period.custom && _customRange != null) return _customRange!;
    final end = DateTime.now();
    return DateTimeRange(start: end.subtract(_period.duration), end: end);
  }

  String get _rangeLabel {
    final fmt = DateFormat('dd/MM/yyyy');
    return '${fmt.format(_range.start)} → ${fmt.format(_range.end)}';
  }

  // ── Fetch ───────────────────────────────────────────────────────────────────

  Future<void> _fetchAll() => _fetchActivity(page: 1);

  // 2026-12-01 14:32 (+07): một lần gọi trả đủ số tổng hợp, biểu đồ và lịch sử.
  Future<void> _fetchActivity({int? page}) async {
    final p = page ?? _currentPage;
    setState(() {
      if (page == null || page == 1) {
        _loadingKpi = true;
        _loadingCharts = true;
      }
      _loadingTable = true;
      _error = null;
    });
    final r = _range;
    final res = await _api.safeGet<dynamic>(
      ApiConstants.crabFeedingActivity(widget.crabId),
      queryParameters: {
        'from': r.start.toUtc().toIso8601String(),
        'to': r.end.toUtc().toIso8601String(),
        'page': '$p',
        'limit': '$_pageSize',
      },
    );
    if (!mounted) return;
    final body = res.failure == null ? _unwrap(res.data.data) : null;
    if (body is! Map) {
      setState(() {
        _loadingKpi = false;
        _loadingCharts = false;
        _loadingTable = false;
        _error = res.failure?.message ?? 'Máy chủ trả dữ liệu không đúng dạng.';
      });
      return;
    }
    final summary = body['summary'] is Map ? body['summary'] as Map : const {};
    final count = _asInt(summary['feedingCount']) ?? 0;
    final finish = _asDouble(summary['finishRate']);
    final countDelta = _asInt(summary['feedingCountDelta']);
    final finishDelta = _asDouble(summary['finishRateDelta']);
    final raw = (body['events'] as List?) ?? const [];
    setState(() {
      _summary = _Summary(
        feedingCount: count,
        finishRate: finish,
        avgFeedingPercent: _asDouble(summary['avgFeedingPercent']),
        avgActivityScore: _asDouble(summary['avgActivityScore']),
        prevFeedingCount: countDelta == null ? null : count - countDelta,
        prevFinishRate: finish == null || finishDelta == null
            ? null
            : finish - finishDelta,
      );
      _feedingTrend = _parseTrend(
        (body['feedingTrend'] as List?) ?? const [],
        'feedingPercent',
      );
      _activityTrend = _parseTrend(
        (body['activityTrend'] as List?) ?? const [],
        'activityScore',
      );
      _events = raw
          .whereType<Map<String, dynamic>>()
          .map(_FeedEvent.fromJson)
          .toList();
      _totalEvents = _asInt(body['totalEvents']) ?? _events.length;
      _currentPage = p;
      _loadingKpi = false;
      _loadingCharts = false;
      _loadingTable = false;
    });
  }

  // ── Build ───────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _fetchAll,
          color: _p,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSectionHeader(context),
                const SizedBox(height: 14),
                if (_error != null) _buildError(),
                _buildKpiRow(),
                const SizedBox(height: 14),
                _buildChartsRow(context),
                _buildAiInsight(),
                const SizedBox(height: 14),
                _buildHistorySection(context),
                const SizedBox(height: 14),
                _buildPagination(),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
        if (_detailEvent != null)
          _FeedEventDrawer(
            event: _detailEvent!,
            onClose: () => setState(() => _detailEvent = null),
          ),
      ],
    );
  }

  // ── Section header ──────────────────────────────────────────────────────────

  Widget _buildSectionHeader(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('🍴', style: TextStyle(fontSize: 18)),
                  const SizedBox(width: 8),
                  Text(
                    'Ăn & Vận động',
                    style: GoogleFonts.nunito(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: _txM,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                'Theo dõi lịch sử cho ăn, mức ăn và mức độ vận động\ncủa cua theo thời gian.',
                style: GoogleFonts.nunito(
                  fontSize: 12,
                  color: _txS,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _buildPeriodChips(),
            const SizedBox(height: 6),
            _buildDateRangeBadge(context),
          ],
        ),
      ],
    );
  }

  Widget _buildPeriodChips() => Row(
    mainAxisSize: MainAxisSize.min,
    children: [_Period.h24, _Period.d7, _Period.d30].map((p) {
      final active = _period == p;
      return GestureDetector(
        onTap: () {
          setState(() => _period = p);
          _fetchAll();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          margin: const EdgeInsets.only(left: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: active ? _p : _surf,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: active ? _p : _bdr),
          ),
          child: Text(
            p.label,
            style: GoogleFonts.nunito(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: active ? Colors.white : _txS,
            ),
          ),
        ),
      );
    }).toList(),
  );

  Widget _buildDateRangeBadge(BuildContext context) => GestureDetector(
    onTap: () async {
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2024),
        lastDate: DateTime.now(),
        initialDateRange:
            _customRange ??
            DateTimeRange(
              start: DateTime.now().subtract(const Duration(days: 7)),
              end: DateTime.now(),
            ),
        builder: (ctx, child) => Theme(
          data: Theme.of(
            ctx,
          ).copyWith(colorScheme: const ColorScheme.light(primary: _p)),
          child: child!,
        ),
      );
      if (r != null && mounted) {
        setState(() {
          _period = _Period.custom;
          _customRange = r;
        });
        _fetchAll();
      }
    },
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _mint,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _bdr),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.calendar_today_outlined, size: 12, color: _txH),
          const SizedBox(width: 5),
          Text(
            _rangeLabel,
            style: GoogleFonts.nunito(
              fontSize: 11,
              color: _txS,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );

  // ── KPI row ─────────────────────────────────────────────────────────────────

  Widget _buildKpiRow() {
    if (_loadingKpi) {
      return GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.6,
        children: List.generate(4, (_) => _KpiSkeleton()),
      );
    }

    final prevCountDiff = _summary.prevFeedingCount != null
        ? _summary.feedingCount - _summary.prevFeedingCount!
        : null;
    final prevFinishDiff =
        _summary.prevFinishRate != null && _summary.finishRate != null
        ? _summary.finishRate! - _summary.prevFinishRate!
        : null;

    final avgAct = _summary.avgActivityScore?.round();
    final actLabel = avgAct == null ? 'Chưa ghi' : _activityLabel(avgAct);

    return LayoutBuilder(
      builder: (ctx, cons) {
        final cols = cons.maxWidth >= 640 ? 4 : 2;
        return GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: cols,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: cols == 4 ? 1.45 : 1.5,
          children: [
            _KpiCard(
              emoji: '🍴',
              label: 'Lần cho ăn',
              value: '${_summary.feedingCount}',
              sub: prevCountDiff != null
                  ? '${prevCountDiff >= 0 ? '+' : ''}$prevCountDiff lần so với ${_period == _Period.h24
                        ? '24h'
                        : _period == _Period.d7
                        ? '7 ngày'
                        : '30 ngày'} trước'
                  : 'Trong kỳ đã chọn',
              color: _blue,
              bgColor: _blueL,
            ),
            _KpiCard(
              emoji: '◔',
              label: 'Tỷ lệ ăn hết',
              value: _percent(_summary.finishRate),
              sub: prevFinishDiff != null
                  ? '${prevFinishDiff >= 0 ? '+' : ''}${prevFinishDiff.toStringAsFixed(0)}% so với kỳ trước'
                  : 'Ăn >= 80% khẩu phần',
              color: const Color(0xFF0D9488),
              bgColor: const Color(0xFFCCFBF1),
            ),
            _KpiCard(
              emoji: '▥',
              label: 'Mức ăn TB',
              value: _percent(_summary.avgFeedingPercent),
              sub: _summary.avgFeedingPercent == null
                  ? 'Chưa ghi lượng ăn'
                  : _feedingTrendLabel(_summary.avgFeedingPercent!),
              color: _p,
              bgColor: _pLight,
            ),
            _KpiCard(
              emoji: '〽',
              label: 'Vận động TB',
              value: avgAct == null ? '—' : '$avgAct / 100',
              sub: actLabel,
              color: avgAct == null ? _txS : _activityColor(avgAct),
              bgColor: avgAct == null ? _mint : _activityBg(avgAct),
            ),
          ],
        );
      },
    );
  }

  // ── Charts ──────────────────────────────────────────────────────────────────

  Widget _buildChartsRow(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, cons) {
        final wide = cons.maxWidth >= 640;
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildFeedingChart()),
              const SizedBox(width: 12),
              Expanded(child: _buildActivityChart()),
            ],
          );
        }
        return Column(
          children: [
            _buildFeedingChart(),
            const SizedBox(height: 12),
            _buildActivityChart(),
          ],
        );
      },
    );
  }

  Widget _buildFeedingChart() {
    return _ChartCard(
      title: 'Mức ăn theo thời gian',
      legendLabel: 'Mức ăn (%)',
      legendColor: _p,
      loading: _loadingCharts,
      isEmpty: _feedingTrend.isEmpty,
      emptyMsg: 'Chưa đủ dữ liệu để tạo biểu đồ.',
      child: _FeedLineChart(
        points: _feedingTrend,
        lineColor: _p,
        areaColor: _pLight.withValues(alpha: 0.5),
        yMax: 100,
        yLabels: ['0%', '25%', '50%', '75%', '100%'],
        warningThreshold: _feedWatchThreshold,
        tooltipSuffix: '%',
        tooltipTitle: 'Mức ăn',
        hoveredIndex: _hoveredIndex,
        onHover: (i) => setState(() => _hoveredIndex = i),
        period: _period,
      ),
    );
  }

  Widget _buildActivityChart() {
    return _ChartCard(
      title: 'Mức vận động theo thời gian',
      legendLabel: 'Vận động (điểm)',
      legendColor: _blue,
      loading: _loadingCharts,
      isEmpty: _activityTrend.isEmpty,
      emptyMsg: 'Chưa có dữ liệu vận động.',
      child: _FeedLineChart(
        points: _activityTrend,
        lineColor: _blue,
        areaColor: _blueL.withValues(alpha: 0.45),
        yMax: 100,
        yLabels: ['0', '25', '50', '75', '100'],
        warningThreshold: _activityLowThreshold.toDouble(),
        tooltipSuffix: '',
        tooltipTitle: 'Vận động',
        hoveredIndex: _hoveredIndex,
        onHover: (i) => setState(() => _hoveredIndex = i),
        period: _period,
        labelMapper: (v) => _activityLabel(v.round()),
      ),
    );
  }

  // ── AI Insight ──────────────────────────────────────────────────────────────

  Widget _buildAiInsight() {
    if (_feedingTrend.isEmpty) return const SizedBox.shrink();

    // Detect trend
    final last3 = _feedingTrend.length >= 3
        ? _feedingTrend.sublist(_feedingTrend.length - 3)
        : _feedingTrend;
    final declining =
        last3.length == 3 &&
        last3[0].value > last3[1].value &&
        last3[1].value > last3[2].value &&
        last3[2].value < _feedWatchThreshold;

    final actLow =
        _activityTrend.isNotEmpty &&
        _activityTrend.last.value < _activityLowThreshold;

    final isWarning = declining || actLow;

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isWarning ? _amberL : _mint,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isWarning ? _amber.withValues(alpha: 0.5) : _bdr,
          ),
        ),
        child: Row(
          children: [
            Text(isWarning ? '⚠' : '✨', style: const TextStyle(fontSize: 16)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isWarning
                        ? 'AI phát hiện xu hướng cần theo dõi'
                        : 'AI nhận định',
                    style: GoogleFonts.nunito(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: isWarning ? const Color(0xFFB45309) : _pDark,
                    ),
                  ),
                  Text(
                    isWarning
                        ? declining && actLow
                              ? 'Mức ăn giảm 3 lần liên tiếp và vận động thấp. Nên kiểm tra tình trạng cua và môi trường hộp.'
                              : declining
                              ? 'Mức ăn giảm 3 lần liên tiếp. Nên kiểm tra tình trạng cua.'
                              : 'Vận động thấp hơn ngưỡng bình thường.'
                        : 'Mức ăn và vận động của cua nhìn chung ổn định trong kỳ đã chọn.',
                    style: GoogleFonts.nunito(
                      fontSize: 11,
                      color: isWarning ? const Color(0xFF92400E) : _txS,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── History table ───────────────────────────────────────────────────────────

  Widget _buildHistorySection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Lịch sử cho ăn',
              style: GoogleFonts.nunito(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: _txM,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '(${_period == _Period.custom ? 'tuỳ chỉnh' : _period.label} gần nhất)',
              style: GoogleFonts.nunito(fontSize: 12, color: _txH),
            ),
            const Spacer(),
            GestureDetector(
              onTap: () {},
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Xem tất cả →',
                    style: GoogleFonts.nunito(
                      fontSize: 12,
                      color: _p,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Add event button
            ElevatedButton.icon(
              onPressed: () => _showAddFeedingModal(context),
              icon: const Icon(Icons.add_rounded, size: 14),
              label: Text(
                'Ghi nhận',
                style: GoogleFonts.nunito(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: _p,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _loadingTable
            ? _TableSkeleton(rows: 5)
            : _events.isEmpty
            ? _buildEmptyState(context)
            : _buildTable(context),
      ],
    );
  }

  Widget _buildError() => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: _redL,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Không tải được dữ liệu cho ăn: $_error',
            style: GoogleFonts.nunito(fontSize: 12, color: _red),
          ),
        ),
        TextButton(onPressed: _fetchAll, child: const Text('Thử lại')),
      ],
    ),
  );

  Widget _buildEmptyState(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
    decoration: BoxDecoration(
      color: _surf,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _bdr),
    ),
    child: Column(
      children: [
        const Text('🍴', style: TextStyle(fontSize: 40)),
        const SizedBox(height: 12),
        Text(
          'Chưa có dữ liệu cho ăn',
          style: GoogleFonts.nunito(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: _txM,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Các lần cho ăn của cua sẽ xuất hiện tại đây.',
          style: GoogleFonts.nunito(fontSize: 12, color: _txS),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        ElevatedButton.icon(
          onPressed: () => _showAddFeedingModal(context),
          icon: const Icon(Icons.add_rounded, size: 14),
          label: Text(
            '+ Ghi nhận lần cho ăn',
            style: GoogleFonts.nunito(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: _p,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _buildTable(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: _surf,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _bdr),
        boxShadow: const [
          BoxShadow(color: _shadow, blurRadius: 10, offset: Offset(0, 3)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _TableHeader(),
          const Divider(height: 1, color: _bdr),
          ..._events.asMap().entries.map(
            (e) => Column(
              children: [
                _TableRow(
                  event: e.value,
                  isEven: e.key.isEven,
                  onTap: () => setState(() => _detailEvent = e.value),
                  onMenu: (offset) => _showRowMenu(context, e.value, offset),
                ),
                if (e.key < _events.length - 1)
                  const Divider(height: 1, color: _bdr),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ── Pagination ──────────────────────────────────────────────────────────────

  Widget _buildPagination() {
    if (_totalEvents == 0 || _loadingTable) return const SizedBox.shrink();
    final totalPages = (_totalEvents / _pageSize).ceil();
    final start = (_currentPage - 1) * _pageSize + 1;
    final end = (_currentPage * _pageSize).clamp(0, _totalEvents);

    return Row(
      children: [
        Text(
          '$start – $end của $_totalEvents lần cho ăn',
          style: GoogleFonts.nunito(fontSize: 12, color: _txS),
        ),
        const Spacer(),
        for (int p = 1; p <= totalPages.clamp(1, 6); p++)
          _PageBtn(
            page: p,
            active: p == _currentPage,
            onTap: () => _fetchActivity(page: p),
          ),
      ],
    );
  }

  // ── Add feeding modal ────────────────────────────────────────────────────────

  Future<void> _showAddFeedingModal(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) =>
          _AddFeedingModal(crabId: widget.crabId, onSaved: _fetchAll),
    );
  }

  // ── Row action menu ──────────────────────────────────────────────────────────

  Future<void> _showRowMenu(
    BuildContext ctx,
    _FeedEvent event,
    Offset offset,
  ) async {
    await showMenu<String>(
      context: ctx,
      position: RelativeRect.fromLTRB(
        offset.dx,
        offset.dy,
        offset.dx + 200,
        offset.dy + 40,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      color: _surf,
      items: [
        _menuItem('detail', Icons.visibility_outlined, 'Xem chi tiết lần ăn'),
        _menuItem('note', Icons.edit_outlined, 'Chỉnh sửa ghi chú'),
        if (event.mediaUrl != null)
          _menuItem('media', Icons.image_outlined, 'Xem hình ảnh'),
        _menuItem('camera', Icons.videocam_outlined, 'Xem camera liên quan'),
      ],
    ).then((action) {
      if (action == null || !ctx.mounted) return;
      if (action == 'detail') setState(() => _detailEvent = event);
    });
  }

  // ── Helpers ──────────────────────────────────────────────────────────────────

  static dynamic _unwrap(dynamic raw) {
    dynamic body = raw;
    try {
      body = jsonDecode(jsonEncode(raw));
    } catch (_) {}
    if (body is Map && body['data'] != null) return body['data'];
    return body;
  }

  static List<_TrendPoint> _parseTrend(List raw, String key) {
    final out = <_TrendPoint>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final dt = DateTime.tryParse(
        (item['bucket'] ?? item['date'] ?? '').toString(),
      )?.toLocal();
      final v =
          item[key] ?? item[key.replaceAll('Percent', '')] ?? item['value'];
      if (dt != null && v is num)
        out.add(_TrendPoint(date: dt, value: v.toDouble()));
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  static double? _asDouble(Object? v) {
    if (v is num) return v.toDouble();
    return double.tryParse(v?.toString() ?? '');
  }

  static int? _asInt(Object? v) {
    if (v is int) return v;
    return int.tryParse(v?.toString() ?? '');
  }

  String _feedingTrendLabel(double avg) {
    if (_feedingTrend.length < 3) return 'Không đủ dữ liệu';
    final last3 = _feedingTrend.sublist(_feedingTrend.length - 3);
    final isUp = last3.last.value > last3.first.value + 5;
    final isDown = last3.last.value < last3.first.value - 5;
    if (isUp) return 'Xu hướng tăng';
    if (isDown) return 'Xu hướng giảm';
    return 'Ổn định';
  }
}

// ── KPI card ──────────────────────────────────────────────────────────────────

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.emoji,
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
    required this.bgColor,
  });
  final String emoji;
  final String label;
  final String value;
  final String sub;
  final Color color;
  final Color bgColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
    decoration: BoxDecoration(
      color: _surf,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _bdr),
      boxShadow: const [
        BoxShadow(color: _shadow, blurRadius: 8, offset: Offset(0, 2)),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(emoji, style: const TextStyle(fontSize: 14)),
            ),
          ],
        ),
        Text(
          value,
          style: GoogleFonts.nunito(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: color,
            height: 1.1,
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: GoogleFonts.nunito(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: _txS,
              ),
            ),
            Text(
              sub,
              style: GoogleFonts.nunito(fontSize: 10, color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ],
    ),
  );
}

class _KpiSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: _surf,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: _bdr),
    ),
  );
}

// ── Chart card wrapper ────────────────────────────────────────────────────────

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.title,
    required this.legendLabel,
    required this.legendColor,
    required this.loading,
    required this.isEmpty,
    required this.emptyMsg,
    required this.child,
  });
  final String title;
  final String legendLabel;
  final Color legendColor;
  final bool loading;
  final bool isEmpty;
  final String emptyMsg;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _surf,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _bdr),
        boxShadow: const [
          BoxShadow(color: _shadow, blurRadius: 8, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.nunito(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: _txM,
                  ),
                ),
              ),
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: legendColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                legendLabel,
                style: GoogleFonts.nunito(fontSize: 11, color: _txS),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 160,
            child: loading
                ? _ChartSkeleton()
                : isEmpty
                ? Center(
                    child: Text(
                      emptyMsg,
                      style: GoogleFonts.nunito(fontSize: 12, color: _txH),
                      textAlign: TextAlign.center,
                    ),
                  )
                : child,
          ),
        ],
      ),
    );
  }
}

class _ChartSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: _mint,
      borderRadius: BorderRadius.circular(8),
    ),
    child: const Center(
      child: CircularProgressIndicator(color: _p, strokeWidth: 2),
    ),
  );
}

// ── Line chart ────────────────────────────────────────────────────────────────

class _FeedLineChart extends StatelessWidget {
  const _FeedLineChart({
    required this.points,
    required this.lineColor,
    required this.areaColor,
    required this.yMax,
    required this.yLabels,
    required this.warningThreshold,
    required this.tooltipSuffix,
    required this.tooltipTitle,
    required this.hoveredIndex,
    required this.onHover,
    required this.period,
    this.labelMapper,
  });

  final List<_TrendPoint> points;
  final Color lineColor;
  final Color areaColor;
  final double yMax;
  final List<String> yLabels;
  final double warningThreshold;
  final String tooltipSuffix;
  final String tooltipTitle;
  final int? hoveredIndex;
  final void Function(int?) onHover;
  final _Period period;
  final String Function(double)? labelMapper;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) return const SizedBox.shrink();

    final spots = [
      for (int i = 0; i < points.length; i++)
        FlSpot(i.toDouble(), points[i].value),
    ];

    // Warning markers: indices where value < threshold
    final warnIdx = <int>{};
    for (int i = 0; i < points.length; i++) {
      if (points[i].value < warningThreshold) warnIdx.add(i);
    }

    return LineChart(
      LineChartData(
        minY: 0,
        maxY: yMax,
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: yMax / 4,
          getDrawingHorizontalLine: (_) =>
              FlLine(color: _bdr.withValues(alpha: 0.8), strokeWidth: 1),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 36,
              interval: yMax / 4,
              getTitlesWidget: (v, meta) {
                final idx = (v / (yMax / 4)).round().clamp(
                  0,
                  yLabels.length - 1,
                );
                return Text(
                  yLabels[idx],
                  style: GoogleFonts.nunito(fontSize: 9, color: _txH),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              interval: _xInterval(points.length),
              getTitlesWidget: (v, meta) {
                final i = v.round();
                if (i < 0 || i >= points.length) return const SizedBox.shrink();
                if (i % _xInterval(points.length).round() != 0)
                  return const SizedBox.shrink();
                final fmt = period == _Period.h24
                    ? DateFormat('HH:mm')
                    : DateFormat('dd/MM');
                return Text(
                  fmt.format(points[i].date),
                  style: GoogleFonts.nunito(fontSize: 9, color: _txH),
                );
              },
            ),
          ),
        ),
        extraLinesData: ExtraLinesData(
          horizontalLines: [
            HorizontalLine(
              y: warningThreshold,
              color: _amber.withValues(alpha: 0.5),
              strokeWidth: 1,
              dashArray: [4, 4],
            ),
          ],
        ),
        lineTouchData: LineTouchData(
          touchCallback: (ev, resp) {
            if (resp?.lineBarSpots?.isNotEmpty == true) {
              onHover(resp!.lineBarSpots!.first.spotIndex);
            } else {
              onHover(null);
            }
          },
          getTouchedSpotIndicator: (barData, spotIndexes) => spotIndexes
              .map(
                (i) => TouchedSpotIndicatorData(
                  FlLine(
                    color: lineColor.withValues(alpha: 0.4),
                    strokeWidth: 1,
                    dashArray: [3, 3],
                  ),
                  FlDotData(
                    getDotPainter: (_, __, ___, ____) => FlDotCirclePainter(
                      radius: 5,
                      color: lineColor,
                      strokeWidth: 2,
                      strokeColor: Colors.white,
                    ),
                  ),
                ),
              )
              .toList(),
          touchTooltipData: LineTouchTooltipData(
            tooltipBgColor: _txM,
            getTooltipItems: (spots) => spots.map((s) {
              final pt = points[s.spotIndex];
              final dateStr = DateFormat('dd/MM/yyyy').format(pt.date);
              final valStr = '${pt.value.toStringAsFixed(0)}$tooltipSuffix';
              final extra = labelMapper != null
                  ? '\n${labelMapper!(pt.value)}'
                  : '';
              return LineTooltipItem(
                '$dateStr\n$tooltipTitle: $valStr$extra',
                GoogleFonts.nunito(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              );
            }).toList(),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: spots,
            isCurved: true,
            curveSmoothness: 0.3,
            color: lineColor,
            barWidth: 2.5,
            dotData: FlDotData(
              getDotPainter: (spot, _, __, i) {
                final isWarning = warnIdx.contains(i);
                final isHovered = hoveredIndex == i;
                return FlDotCirclePainter(
                  radius: isHovered ? 5 : (isWarning ? 4 : 3),
                  color: isWarning ? _amber : lineColor,
                  strokeWidth: 1.5,
                  strokeColor: Colors.white,
                );
              },
            ),
            belowBarData: BarAreaData(show: true, color: areaColor),
          ),
        ],
      ),
    );
  }

  static double _xInterval(int count) {
    if (count <= 7) return 1;
    if (count <= 14) return 2;
    return (count / 6).ceilToDouble();
  }
}

// ── Table header ──────────────────────────────────────────────────────────────

class _TableHeader extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      color: _mint,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _TH('THỜI GIAN', 130),
            _TH('THỨC ĂN', 100),
            _TH('KHẨU PHẦN', 90),
            _TH('ĐÃ ĂN', 80),
            _TH('MỨC ĂN', 80),
            _TH('VẬN ĐỘNG (T/S)', 130),
            _TH('GHI CHÚ', 100),
            _TH('NGƯỜI T.HIỆN', 110),
            _TH('HÌNH ẢNH', 80),
            _TH('THAO TÁC', 70),
          ],
        ),
      ),
    );
  }
}

class _TH extends StatelessWidget {
  const _TH(this.label, this.width);
  final String label;
  final double width;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Text(
        label,
        style: GoogleFonts.nunito(
          fontSize: 9,
          fontWeight: FontWeight.w800,
          color: _txS,
          letterSpacing: 0.4,
        ),
      ),
    ),
  );
}

// ── Table row ─────────────────────────────────────────────────────────────────

class _TableRow extends StatelessWidget {
  const _TableRow({
    required this.event,
    required this.isEven,
    required this.onTap,
    required this.onMenu,
  });
  final _FeedEvent event;
  final bool isEven;
  final VoidCallback onTap;
  final void Function(Offset) onMenu;

  @override
  Widget build(BuildContext context) {
    final (feedBg, feedFg) = _feedBadge(event.feedingPercent);
    final actLabel =
        '${_activityLabel(event.activityBefore)} → ${_activityLabel(event.activityAfter)}';
    final actColor = _activityColor(event.activityAfter ?? 0);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        color: isEven ? _surf : _mint.withValues(alpha: 0.4),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              // Thời gian
              _TD(
                130,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      DateFormat('dd/MM/yyyy').format(event.fedAt),
                      style: GoogleFonts.nunito(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _txM,
                      ),
                    ),
                    Text(
                      DateFormat('HH:mm').format(event.fedAt),
                      style: GoogleFonts.nunito(fontSize: 11, color: _txH),
                    ),
                  ],
                ),
              ),
              // Thức ăn
              _TD(
                100,
                child: Text(
                  event.foodName,
                  style: GoogleFonts.nunito(fontSize: 12, color: _txM),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Khẩu phần
              _TD(
                90,
                child: Text(
                  '${event.servedGram.toStringAsFixed(0)} g',
                  style: GoogleFonts.nunito(fontSize: 12, color: _txM),
                ),
              ),
              // Đã ăn
              _TD(
                80,
                child: Text(
                  _grams(event.eatenGram),
                  style: GoogleFonts.nunito(fontSize: 12, color: _txM),
                ),
              ),
              // Mức ăn badge
              _TD(
                80,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: feedBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _percent(event.feedingPercent),
                    style: GoogleFonts.nunito(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: feedFg,
                    ),
                  ),
                ),
              ),
              // Vận động
              _TD(
                130,
                child: Text(
                  actLabel,
                  style: GoogleFonts.nunito(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: actColor,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Ghi chú
              _TD(
                100,
                child: Text(
                  event.note?.isNotEmpty == true ? event.note! : '—',
                  style: GoogleFonts.nunito(fontSize: 11, color: _txS),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Người thực hiện
              _TD(
                110,
                child: Text(
                  event.source.contains('AI') &&
                          (event.operatorName.isEmpty ||
                              event.operatorName == 'System')
                      ? 'AI Camera'
                      : event.operatorName.isNotEmpty
                      ? event.operatorName
                      : event.source,
                  style: GoogleFonts.nunito(fontSize: 11, color: _txS),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Hình ảnh
              _TD(
                80,
                child: event.mediaUrl != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Image.network(
                          event.mediaUrl!,
                          width: 36,
                          height: 36,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.broken_image_outlined,
                            size: 18,
                            color: _txH,
                          ),
                        ),
                      )
                    : Text(
                        '—',
                        style: GoogleFonts.nunito(fontSize: 12, color: _txH),
                      ),
              ),
              // Thao tác
              _TD(
                70,
                child: GestureDetector(
                  onTapDown: (d) => onMenu(d.globalPosition),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: const Icon(
                      Icons.more_horiz_rounded,
                      size: 16,
                      color: _txH,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TD extends StatelessWidget {
  const _TD(this.width, {required this.child});
  final double width;
  final Widget child;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: child,
    ),
  );
}

// ── Table skeleton ────────────────────────────────────────────────────────────

class _TableSkeleton extends StatelessWidget {
  const _TableSkeleton({required this.rows});
  final int rows;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: _surf,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _bdr),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        Container(height: 36, color: _mint),
        const Divider(height: 1, color: _bdr),
        for (int i = 0; i < rows; i++)
          Column(
            children: [
              Container(
                height: 52,
                color: i.isEven ? _surf : _mint.withValues(alpha: 0.4),
              ),
              const Divider(height: 1, color: _bdr),
            ],
          ),
      ],
    ),
  );
}

// ── Feed event detail drawer ──────────────────────────────────────────────────

class _FeedEventDrawer extends StatelessWidget {
  const _FeedEventDrawer({required this.event, required this.onClose});
  final _FeedEvent event;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final (_, feedFg) = _feedBadge(event.feedingPercent);

    return Positioned(
      top: 0,
      bottom: 0,
      right: 0,
      width: MediaQuery.sizeOf(context).width >= 700
          ? 320
          : MediaQuery.sizeOf(context).width,
      child: GestureDetector(
        onTap: () {},
        child: Container(
          decoration: const BoxDecoration(
            color: _surf,
            border: Border(left: BorderSide(color: _bdr)),
            boxShadow: [
              BoxShadow(color: _shadow, blurRadius: 16, offset: Offset(-4, 0)),
            ],
          ),
          child: Column(
            children: [
              // Header
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                decoration: const BoxDecoration(
                  color: _mint,
                  border: Border(bottom: BorderSide(color: _bdr)),
                ),
                child: Row(
                  children: [
                    const Text('🍴', style: TextStyle(fontSize: 18)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Chi tiết lần cho ăn',
                        style: GoogleFonts.nunito(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: _txM,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: onClose,
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: _txS,
                      ),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                    ),
                  ],
                ),
              ),
              // Content
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _DrawerRow(
                        'Thời gian',
                        DateFormat('dd/MM/yyyy HH:mm').format(event.fedAt),
                      ),
                      _DrawerRow('Thức ăn', event.foodName),
                      _DrawerRow(
                        'Khẩu phần',
                        '${event.servedGram.toStringAsFixed(0)} g',
                      ),
                      _DrawerRow(
                        'Đã ăn',
                        _grams(event.eatenGram),
                      ),
                      _DrawerRow(
                        'Thức ăn dư',
                        _grams(
                          event.eatenGram == null
                              ? null
                              : (event.servedGram - event.eatenGram!)
                                    .clamp(0, double.infinity)
                                    .toDouble(),
                        ),
                      ),
                      _DrawerRow(
                        'Mức ăn',
                        '',
                        badge: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: _feedBadge(event.feedingPercent).$1,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _percent(event.feedingPercent),
                            style: GoogleFonts.nunito(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: feedFg,
                            ),
                          ),
                        ),
                      ),
                      if (event.feedingDurationMinutes != null)
                        _DrawerRow(
                          'Thời gian ăn',
                          '${event.feedingDurationMinutes} phút',
                        ),
                      const Divider(height: 20, color: _bdr),
                      if (event.activityBefore != null)
                        _DrawerRow(
                          'Vận động trước ăn',
                          '${event.activityBefore} / 100  ${_activityLabel(event.activityBefore)}',
                        ),
                      if (event.activityAfter != null)
                        _DrawerRow(
                          'Vận động sau ăn',
                          '${event.activityAfter} / 100  ${_activityLabel(event.activityAfter)}',
                        ),
                      const Divider(height: 20, color: _bdr),
                      _DrawerRow(
                        'Người thực hiện',
                        event.operatorName.isNotEmpty
                            ? event.operatorName
                            : '—',
                      ),
                      _DrawerRow('Nguồn', _sourceLabel(event.source)),
                      if (event.cameraId != null && event.cameraId!.isNotEmpty)
                        _DrawerRow('Camera', event.cameraId!),
                      _DrawerRow(
                        'Ghi chú',
                        event.note?.isNotEmpty == true ? event.note! : '—',
                      ),
                      if (event.mediaUrl != null) ...[
                        const Divider(height: 20, color: _bdr),
                        Text(
                          'Hình ảnh / Video',
                          style: GoogleFonts.nunito(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: _txM,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(
                            event.mediaUrl!,
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: 160,
                            errorBuilder: (_, __, ___) => Container(
                              height: 80,
                              color: _mint,
                              child: const Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  color: _txH,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () {},
                          icon: const Icon(Icons.open_in_new_rounded, size: 14),
                          label: Text(
                            'Xem video đầy đủ ↗',
                            style: GoogleFonts.nunito(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _p,
                            side: const BorderSide(color: _bdr),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ] else
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Không có hình ảnh/video cho lần cho ăn này.',
                            style: GoogleFonts.nunito(
                              fontSize: 11,
                              color: _txH,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DrawerRow extends StatelessWidget {
  const _DrawerRow(this.label, this.value, {this.badge});
  final String label;
  final String value;
  final Widget? badge;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: GoogleFonts.nunito(fontSize: 12, color: _txS),
          ),
        ),
        badge ??
            Expanded(
              child: Text(
                value.isEmpty ? '—' : value,
                style: GoogleFonts.nunito(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _txM,
                ),
              ),
            ),
      ],
    ),
  );
}

// ── Add feeding modal ─────────────────────────────────────────────────────────

class _AddFeedingModal extends StatefulWidget {
  const _AddFeedingModal({required this.crabId, required this.onSaved});
  final String crabId;
  final VoidCallback onSaved;
  @override
  State<_AddFeedingModal> createState() => _AddFeedingModalState();
}

class _AddFeedingModalState extends State<_AddFeedingModal> {
  final _servedCtrl = TextEditingController();
  final _eatenCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final _beforeCtrl = TextEditingController();
  final _afterCtrl = TextEditingController();
  DateTime _fedAt = DateTime.now();
  String _foodType = 'Cá tạp';
  bool _saving = false;
  String? _validError;

  double get _feedPct {
    final s = double.tryParse(_servedCtrl.text) ?? 0;
    final e = double.tryParse(_eatenCtrl.text) ?? 0;
    if (s <= 0) return 0;
    return (e / s * 100).clamp(0, 100);
  }

  void _validate() {
    final s = double.tryParse(_servedCtrl.text) ?? 0;
    final e = double.tryParse(_eatenCtrl.text) ?? 0;
    if (s <= 0) {
      setState(() => _validError = 'Khẩu phần phải > 0');
      return;
    }
    if (e < 0) {
      setState(() => _validError = 'Lượng ăn không được âm');
      return;
    }
    if (e > s) {
      setState(
        () => _validError = '⚠ Lượng đã ăn không được lớn hơn khẩu phần.',
      );
      return;
    }
    setState(() => _validError = null);
  }

  Future<void> _pickTime(BuildContext context) async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      initialDate: _fedAt,
    );
    if (date == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_fedAt),
    );
    if (time == null || !mounted) return;
    setState(
      () => _fedAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  // 2026-12-01 14:32 (+07): máy chủ nhận phiếu công việc loại "feeding"; báo rõ khi bị từ chối.
  Future<void> _save() async {
    _validate();
    if (_validError != null) return;
    final served = double.tryParse(_servedCtrl.text) ?? 0;
    final eaten = double.tryParse(_eatenCtrl.text);
    final before = int.tryParse(_beforeCtrl.text);
    final after = int.tryParse(_afterCtrl.text);
    setState(() => _saving = true);
    final res = await sl<ApiClient>().safePost<dynamic>(
      ApiConstants.createOperation,
      data: {
        'type': 'feeding',
        'crabIds': [widget.crabId],
        'timestamp': _fedAt.toUtc().toIso8601String(),
        'foodType': _foodType,
        'quantity': served,
        'unit': 'g',
        if (eaten != null) 'eatenQuantity': eaten,
        if (before != null) 'activityBefore': before,
        if (after != null) 'activityAfter': after,
        'notes': _noteCtrl.text.trim(),
      },
    );
    if (!mounted) return;
    setState(() => _saving = false);
    final failure = res.failure;
    if (failure != null) {
      // Hộp thoại đang che thanh thông báo nên hiện lỗi ngay trong biểu mẫu.
      setState(() => _validError = 'Chưa lưu được: ${failure.message}');
      return;
    }
    Navigator.pop(context);
    widget.onSaved();
  }

  @override
  Widget build(BuildContext context) {
    final pct = _feedPct;
    return DraggableScrollableSheet(
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      minChildSize: 0.5,
      builder: (ctx, ctrl) => Container(
        decoration: const BoxDecoration(
          color: _surf,
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        child: Column(
          children: [
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: _bdr,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Text(
                    'Ghi nhận cho ăn',
                    style: GoogleFonts.nunito(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: _txM,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close_rounded, color: _txS),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: _bdr),
            Expanded(
              child: SingleChildScrollView(
                controller: ctrl,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Label('Thời gian *'),
                    GestureDetector(
                      onTap: () => _pickTime(ctx),
                      child: _InputBox(
                        DateFormat('dd/MM/yyyy HH:mm').format(_fedAt),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _Label('Loại thức ăn *'),
                    _DropdownField(
                      value: _foodType,
                      items: const [
                        'Cá tạp',
                        'Tôm',
                        'Cua nhỏ',
                        'Thức ăn công nghiệp',
                        'Khác',
                      ],
                      onChanged: (v) => setState(() => _foodType = v!),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Label('Khẩu phần (g) *'),
                              _TextField(
                                ctrl: _servedCtrl,
                                hint: 'vd: 10',
                                onChanged: (_) {
                                  _validate();
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Label('Lượng đã ăn (g)'),
                              _TextField(
                                ctrl: _eatenCtrl,
                                hint: 'vd: 9',
                                onChanged: (_) {
                                  _validate();
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_validError != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          _validError!,
                          style: GoogleFonts.nunito(fontSize: 11, color: _red),
                        ),
                      ),
                    if (_servedCtrl.text.isNotEmpty &&
                        _eatenCtrl.text.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _mint,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: _bdr),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.calculate_outlined,
                              size: 14,
                              color: _txH,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'Mức ăn tự tính: ${pct.toStringAsFixed(0)}%',
                              style: GoogleFonts.nunito(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: _p,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Label('Vận động trước ăn (0–100)'),
                              _TextField(
                                ctrl: _beforeCtrl,
                                hint: 'vd: 62',
                                onChanged: (_) {},
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Label('Vận động sau ăn (0–100)'),
                              _TextField(
                                ctrl: _afterCtrl,
                                hint: 'vd: 78',
                                onChanged: (_) {},
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _Label('Ghi chú'),
                    TextField(
                      controller: _noteCtrl,
                      maxLines: 2,
                      style: GoogleFonts.nunito(fontSize: 13, color: _txM),
                      decoration: _inputDeco('Nhập ghi chú...'),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(ctx),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: _txS,
                              side: const BorderSide(color: _bdr),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: Text(
                              'Hủy',
                              style: GoogleFonts.nunito(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: _saving ? null : _save,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _p,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            child: _saving
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      color: Colors.white,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(
                                    'Lưu lần cho ăn',
                                    style: GoogleFonts.nunito(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                      ],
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

  @override
  void dispose() {
    _servedCtrl.dispose();
    _eatenCtrl.dispose();
    _noteCtrl.dispose();
    _beforeCtrl.dispose();
    _afterCtrl.dispose();
    super.dispose();
  }
}

// ── Pagination button ─────────────────────────────────────────────────────────

class _PageBtn extends StatelessWidget {
  const _PageBtn({
    required this.page,
    required this.active,
    required this.onTap,
  });
  final int page;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: 28,
      height: 28,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: active ? _p : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: active ? _p : _bdr),
      ),
      child: Center(
        child: Text(
          '$page',
          style: GoogleFonts.nunito(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : _txM,
          ),
        ),
      ),
    ),
  );
}

// ── Shared helpers ────────────────────────────────────────────────────────────

String _activityLabel(int? v) {
  if (v == null) return '—';
  if (v <= _activityLowThreshold) return 'Thấp';
  if (v >= _activityHighThreshold) return 'Cao';
  return 'Bình thường';
}

Color _activityColor(int v) {
  if (v <= _activityLowThreshold) return const Color(0xFFEF4444);
  if (v >= _activityHighThreshold) return const Color(0xFF22C55E);
  return const Color(0xFF2495E8);
}

Color _activityBg(int v) {
  if (v <= _activityLowThreshold) return const Color(0xFFFEE2E2);
  if (v >= _activityHighThreshold) return const Color(0xFFDCFCE7);
  return const Color(0xFFDBEDFB);
}

// 2026-12-01 14:54 (+07): chữ hiển thị khi chưa ghi lượng ăn.
String _grams(double? g) =>
    g == null ? 'Chưa ghi' : '${g.toStringAsFixed(0)} g';

String _percent(double? p) => p == null ? '—' : '${p.toStringAsFixed(0)}%';

(Color, Color) _feedBadge(double? pct) {
  if (pct == null) return (_mint, _txS);
  if (pct >= 80) return (_greenL, _pDark);
  if (pct >= 50) return (_amberL, const Color(0xFFB45309));
  if (pct > 0) return (const Color(0xFFFEE9D0), const Color(0xFFEA580C));
  return (_redL, _red);
}

String _sourceLabel(String raw) => switch (raw) {
  'AI_CAMERA' => 'AI Camera',
  'MANUAL_AI' => 'Manual + AI Camera',
  'SYSTEM' => 'Hệ thống',
  _ => 'Thủ công',
};

PopupMenuItem<String> _menuItem(String value, IconData icon, String label) =>
    PopupMenuItem<String>(
      value: value,
      height: 40,
      child: Row(
        children: [
          Icon(icon, size: 16, color: _txS),
          const SizedBox(width: 10),
          Text(
            label,
            style: GoogleFonts.nunito(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _txM,
            ),
          ),
        ],
      ),
    );

InputDecoration _inputDeco(String hint) => InputDecoration(
  hintText: hint,
  hintStyle: GoogleFonts.nunito(fontSize: 12, color: _txH),
  filled: true,
  fillColor: _mint,
  isDense: true,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: _bdr),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: _bdr),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: const BorderSide(color: _p, width: 1.5),
  ),
);

// ── Small form helpers ────────────────────────────────────────────────────────

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(
      text,
      style: GoogleFonts.nunito(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: _txS,
      ),
    ),
  );
}

class _InputBox extends StatelessWidget {
  const _InputBox(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: _mint,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: _bdr),
    ),
    child: Row(
      children: [
        const Icon(Icons.calendar_today_outlined, size: 14, color: _txH),
        const SizedBox(width: 8),
        Text(text, style: GoogleFonts.nunito(fontSize: 13, color: _txM)),
      ],
    ),
  );
}

class _TextField extends StatelessWidget {
  const _TextField({
    required this.ctrl,
    required this.hint,
    required this.onChanged,
  });
  final TextEditingController ctrl;
  final String hint;
  final void Function(String) onChanged;
  @override
  Widget build(BuildContext context) => TextField(
    controller: ctrl,
    onChanged: onChanged,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    style: GoogleFonts.nunito(fontSize: 13, color: _txM),
    decoration: _inputDeco(hint),
  );
}

class _DropdownField extends StatelessWidget {
  const _DropdownField({
    required this.value,
    required this.items,
    required this.onChanged,
  });
  final String value;
  final List<String> items;
  final void Function(String?) onChanged;
  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    value: value,
    isDense: true,
    items: items
        .map(
          (i) => DropdownMenuItem(
            value: i,
            child: Text(
              i,
              style: GoogleFonts.nunito(fontSize: 13, color: _txM),
            ),
          ),
        )
        .toList(),
    onChanged: onChanged,
    decoration: _inputDeco(''),
    style: GoogleFonts.nunito(fontSize: 13, color: _txM),
    dropdownColor: _surf,
  );
}

