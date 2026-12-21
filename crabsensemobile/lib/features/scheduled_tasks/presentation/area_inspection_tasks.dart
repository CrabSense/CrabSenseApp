import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../core/di/injection.dart';
import '../../../core/network/api_client.dart';
import '../../authentication/data/datasources/auth_local_data_source.dart';
import '../../water_quality/data/repositories/scoped_history_service.dart';

class AreaInspectionTasks extends StatefulWidget {
  const AreaInspectionTasks({super.key, this.selectedDate, this.taskId});
  final DateTime? selectedDate;
  final String? taskId;
  @override
  State<AreaInspectionTasks> createState() => AreaInspectionTasksState();
}

class AreaInspectionTasksState extends State<AreaInspectionTasks> {
  List<Map<String, dynamic>> _tasks = [];
  bool _busy = false;
  String? _error;
  HistoryIdentity? _identity;
  int _generation = 0;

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
      if (mounted && generation == _generation) {
        setState(() {
          _tasks = tasks;
          _identity = identity;
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = 'Không tải được nhiệm vụ theo khu.';
        });
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  Future<void> _submit(Map<String, dynamic> task) async {
    final identity = _identity;
    if (identity == null || _busy) return;
    String quantity = '', dead = '0', notes = '', result = 'Good';
    String? error;
    final payload = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Gửi báo cáo kiểm tra khu'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Số cua dự kiến: ${task['plannedQuantity']} con'),
                TextField(
                  key: const ValueKey('area-quantity'),
                  keyboardType: TextInputType.number,
                  onChanged: (v) => quantity = v,
                  decoration: const InputDecoration(
                    labelText: 'Số cua thực nhận *',
                  ),
                ),
                TextFormField(
                  initialValue: '0',
                  keyboardType: TextInputType.number,
                  onChanged: (v) => dead = v,
                  decoration: const InputDecoration(labelText: 'Số cua chết *'),
                ),
                DropdownButtonFormField<String>(
                  value: result,
                  items: const [
                    DropdownMenuItem(value: 'Good', child: Text('Đạt')),
                    DropdownMenuItem(value: 'Bad', child: Text('Không đạt')),
                  ],
                  onChanged: (value) => update(() => result = value ?? 'Good'),
                ),
                TextField(
                  maxLength: 2000,
                  maxLines: 3,
                  onChanged: (v) => notes = v,
                  decoration: const InputDecoration(labelText: 'Ghi chú'),
                ),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                final q = int.tryParse(quantity.trim());
                final d = int.tryParse(dead.trim());
                if (q == null ||
                    d == null ||
                    q <= 0 ||
                    d < 0 ||
                    d > q ||
                    (result == 'Good' && d == q) ||
                    (result == 'Bad' && notes.trim().isEmpty)) {
                  update(() => error = 'Kiểm tra số lượng và ghi chú kết quả.');
                  return;
                }
                Navigator.pop(context, {
                  'expectedVersion': task['version'],
                  'actualQuantity': q,
                  'deadQuantity': d,
                  'result': result,
                  'notes': notes.trim(),
                });
              },
              child: const Text('Gửi báo cáo'),
            ),
          ],
        ),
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
      if (_error != null)
        TextButton(onPressed: refresh, child: Text('$_error Tải lại')),
      for (final task in _tasks.where((task) {
        if (widget.taskId != null) return task['id']?.toString() == widget.taskId;
        final date = DateTime.tryParse(task['assignedAt']?.toString() ?? '');
        return date != null && widget.selectedDate != null &&
            DateUtils.isSameDay(date.toLocal(), widget.selectedDate);
      }))
        Card(
          child: ListTile(
            title: Text(
              '${task['lotCode'] ?? task['crabLotId']} · ${task['areaName'] ?? task['farmingAreaId']}',
            ),
            subtitle: Text(
              'Dự kiến: ${task['plannedQuantity']} con\n'
              '${switch (task['status']) {
                'Assigned' => 'Chờ kiểm tra',
                'Submitted' => 'Chờ duyệt',
                'Accepted' => 'Đã duyệt',
                _ => 'Cần kiểm tra lại',
              }}',
            ),
            trailing:
                !_busy &&
                    (task['status'] == 'Assigned' ||
                        task['status'] == 'ChangesRequested')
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
