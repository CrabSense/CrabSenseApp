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
  String? _openedRecheck;
  bool _focusUnavailable = false;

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

  Future<void> refresh() async {
    if (!mounted) return;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
      _tasks = [];
      _identity = null;
    });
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
      if (!identity.matches(await _readIdentity())) return;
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
          final id = task['id']?.toString();
          if (task['status'] == 'Assigned' &&
              id != null &&
              _openedRecheck != id) {
            _openedRecheck = id;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && widget.focusedTaskId == id) _submit(task);
            });
          }
          break;
        }
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = 'Không tải được nhiệm vụ theo khu.';
        });
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _busy = false);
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
        Card(
          color: CrabSenseColors.surfaceAlt,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: CrabSenseColors.border),
          ),
          child: ListTile(
            title: Text(
              '${task['lotCode'] ?? task['crabLotId']} · ${task['areaName'] ?? task['farmingAreaId']}',
              style: const TextStyle(
                color: Color(0xFF153B56),
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              'Dự kiến: ${task['plannedQuantity']} con\n'
              '${switch (task['status']) {
                'Assigned' => 'Chờ kiểm tra',
                'Submitted' => 'Chờ duyệt',
                'Accepted' => 'Đã duyệt',
                'ChangesRequested' => 'Đã từ chối',
                _ => 'Cần kiểm tra lại',
              }}'
              '${task['status'] == 'ChangesRequested' && task['reviewNotes'] != null ? '\nLý do: ${task['reviewNotes']}' : ''}',
              style: const TextStyle(color: Color(0xFF526F79)),
            ),
            trailing: !_busy && task['status'] == 'Assigned'
                ? TextButton(
                    onPressed: () => _submit(task),
                    child: const Text('Kiểm tra'),
                  )
                : null,
          ),
        ),
    ],
  );
}
