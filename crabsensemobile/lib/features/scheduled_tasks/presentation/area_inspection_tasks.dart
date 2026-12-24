import 'dart:async';

import 'area_inspection_detail_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../core/di/injection.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../authentication/data/datasources/auth_local_data_source.dart';
import '../../water_quality/data/repositories/scoped_history_service.dart';

class AreaInspectionTasks extends StatefulWidget {
  const AreaInspectionTasks({
    super.key,
    required this.selectedDate,
    this.focusedTaskId,
    this.onFocusDate,
    this.onTasksChanged,
  });
  final DateTime selectedDate;
  final String? focusedTaskId;
  final ValueChanged<DateTime>? onFocusDate;
  final VoidCallback? onTasksChanged;
  @override
  State<AreaInspectionTasks> createState() => AreaInspectionTasksState();
}

class AreaInspectionTasksState extends State<AreaInspectionTasks> {
  List<Map<String, dynamic>> _tasks = [];
  bool _busy = false;
  String? _error;
  HistoryIdentity? _identity;
  int _generation = 0;
  bool _focusUnavailable = false;
  Timer? _reviewRefreshTimer;
  bool _refreshingReview = false;

  bool get isLoading => _busy;
  bool get hasError => _error != null;

  bool hasTasksForDate(DateTime date) => _tasks.any((task) {
    final assigned = DateTime.tryParse(task['assignedAt']?.toString() ?? '');
    return (widget.focusedTaskId != null &&
            task['id']?.toString() == widget.focusedTaskId) ||
        (assigned != null && DateUtils.isSameDay(assigned.toLocal(), date));
  });

  @override
  void initState() {
    super.initState();
    refresh();
    _reviewRefreshTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.isCurrentOf(context) != false &&
          _tasks.any((task) => task['status'] == 'Submitted')) {
        unawaited(refresh(inBackground: true));
      }
    });
  }

  @override
  void dispose() {
    _reviewRefreshTimer?.cancel();
    super.dispose();
  }

  Future<HistoryIdentity> _readIdentity() =>
      readHistoryIdentity(sl<AuthLocalDataSource>());

  Options _options(HistoryIdentity identity) => Options(
    followRedirects: false,
    headers: {'Authorization': 'Bearer ${identity.accessToken}'},
    extra: const {
      'skipAuthInterceptor': true,
      'skipTokenRefresh': true,
      'skipSensitiveLogging': true,
    },
  );

  Future<void> refresh({bool inBackground = false}) async {
    if (!mounted || (inBackground && (_busy || _refreshingReview))) return;
    final generation = ++_generation;
    if (inBackground) {
      _refreshingReview = true;
    } else {
      setState(() {
        _busy = true;
        _error = null;
        _tasks = [];
        _identity = null;
      });
    }
    try {
      final identity = await _readIdentity();
      final response = await sl<ApiClient>().get<dynamic>(
        '/area-inspections/tasks',
        options: _options(identity),
      );
      final body = response.data;
      if (body is! Map || body['success'] != true || body['data'] is! List) {
        throw const FormatException('Invalid task response');
      }
      final currentIdentity = await _readIdentity();
      if (!mounted || generation != _generation) return;
      if (!identity.matches(currentIdentity) ||
          (inBackground && _identity?.matches(currentIdentity) != true)) {
        setState(() {
          _tasks = [];
          _identity = null;
        });
        return;
      }
      if (inBackground && _busy) return;
      final tasks = (body['data'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (widget.focusedTaskId != null) {
        tasks.sort(
          (a, b) => (a['id']?.toString() == widget.focusedTaskId ? 0 : 1)
              .compareTo(b['id']?.toString() == widget.focusedTaskId ? 0 : 1),
        );
      }
      if (mounted && generation == _generation) {
        setState(() {
          _tasks = tasks;
          _identity = identity;
          _focusUnavailable =
              widget.focusedTaskId != null &&
              !tasks.any(
                (task) => task['id']?.toString() == widget.focusedTaskId,
              );
        });
        for (final task in tasks) {
          if (task['id']?.toString() != widget.focusedTaskId) continue;
          final date = DateTime.tryParse(task['assignedAt']?.toString() ?? '');
          if (date != null) widget.onFocusDate?.call(date);
          break;
        }
      }
    } catch (e) {
      if (!inBackground && mounted && generation == _generation) {
        setState(() {
          _error = 'Không tải được nhiệm vụ theo khu.';
        });
      }
    } finally {
      if (inBackground) _refreshingReview = false;
      if (mounted && generation == _generation && (!inBackground || !_busy)) {
        if (!inBackground) setState(() => _busy = false);
        widget.onTasksChanged?.call();
      }
    }
  }

  Future<void> _submit(Map<String, dynamic> task) async {
    final identity = _identity;
    if (identity == null || _busy) return;
    final payload = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute<Map<String, dynamic>>(
        builder: (_) => AreaInspectionDetailScreen(task: task),
      ),
    );
    if (!mounted || payload == null) return;
    setState(() => _busy = true);
    try {
      if (!identity.matches(await _readIdentity()))
        throw StateError('Session changed');
      final response = await sl<ApiClient>().post<dynamic>(
        '/area-inspections/tasks/${task['id']}/submit',
        data: payload,
        options: _options(identity),
      );
      if (response.data is! Map || response.data['success'] != true) {
        throw StateError('Submission not confirmed');
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Chưa xác minh được kết quả. Đang tải lại nhiệm vụ.'),
          ),
        );
    } finally {
      if (mounted) await refresh();
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_busy) const LinearProgressIndicator(),
      if (_focusUnavailable && !_busy && _error == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Nhiệm vụ không còn được phân công cho bạn hoặc không còn khả dụng.',
          ),
        ),
      if (_error != null)
        TextButton(onPressed: refresh, child: Text('$_error Tải lại')),
      for (final task in _tasks.where((task) {
        final date = DateTime.tryParse(task['assignedAt']?.toString() ?? '');
        return (widget.focusedTaskId != null &&
                task['id']?.toString() == widget.focusedTaskId) ||
            (date != null &&
                DateUtils.isSameDay(date.toLocal(), widget.selectedDate));
      }))
        _buildTaskCard(task),
    ],
  );

  Widget _buildTaskCard(Map<String, dynamic> task) {
    final status = task['status'];
    final rejectedReport = status == 'ChangesRequested';
    final rejectedIntake =
        status == 'Accepted' && task['disposition'] == 'RejectArea';
    final reason =
        (rejectedReport
                ? task['reviewNotes']
                : rejectedIntake
                ? task['dispositionNotes']
                : null)
            ?.toString()
            .trim();
    final reportLabel = switch (status) {
      'Assigned' => 'Chờ kiểm tra',
      'Submitted' => 'Báo cáo: Chờ duyệt',
      'Accepted' => 'Báo cáo: Đã duyệt',
      'ChangesRequested' => 'Báo cáo: Đã từ chối duyệt',
      _ => 'Cần kiểm tra lại',
    };
    final quality = switch (task['result']) {
      'Good' => 'Đạt',
      'Bad' => 'Không đạt',
      _ => null,
    };
    final theme = Theme.of(context).textTheme;

    Widget badge(String text, {required Color background}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: theme.labelMedium?.copyWith(
          color: CrabSenseColors.textPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: CrabSenseColors.surfaceAlt,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: CrabSenseColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "${task['lotCode'] ?? task['crabLotId']} · ${task['areaName'] ?? task['farmingAreaId']}",
              style: theme.titleSmall?.copyWith(
                color: CrabSenseColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              "Dự kiến: ${task['plannedQuantity']} con",
              style: theme.bodySmall?.copyWith(
                color: CrabSenseColors.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                badge(
                  reportLabel,
                  background: rejectedReport
                      ? CrabSenseColors.dangerLight
                      : status == 'Submitted'
                      ? CrabSenseColors.warningLight
                      : CrabSenseColors.primaryLight,
                ),
                if (quality != null)
                  badge(
                    'Chất lượng: $quality',
                    background: quality == 'Đạt'
                        ? CrabSenseColors.successLight
                        : CrabSenseColors.warningLight,
                  ),
              ],
            ),
            if (rejectedIntake || (reason?.isNotEmpty ?? false)) ...[
              const SizedBox(height: 10),
              const Divider(height: 1, color: CrabSenseColors.border),
              const SizedBox(height: 10),
              if (rejectedIntake)
                Text('Không tiếp nhận cua ở khu này', style: theme.titleSmall),
              if (reason != null && reason.isNotEmpty) ...[
                if (rejectedIntake) const SizedBox(height: 6),
                Text(
                  rejectedReport
                      ? 'Lý do từ chối duyệt'
                      : 'Lý do không tiếp nhận',
                  style: theme.labelMedium,
                ),
                const SizedBox(height: 4),
                Text(reason, style: theme.bodyMedium),
              ],
            ],
            if (!_busy && status == 'Assigned')
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _submit(task),
                  child: const Text('Kiểm tra'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
