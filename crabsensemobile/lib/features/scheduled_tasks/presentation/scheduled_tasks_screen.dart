import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../shared/widgets/backgrounds/fe_wave_background.dart';

import '../../../core/di/injection.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../../crab_lot_inspection/domain/models/crab_lot_inspection_models.dart';
import '../../crab_lot_inspection/presentation/providers/crab_lot_inspection_provider.dart';
import '../../crab_lot_inspection/presentation/screens/crab_lot_inspection_detail_screen.dart';
import '../../crab_lot_inspection/presentation/widgets/crab_lot_inspection_tasks_section.dart';
import '../../crab_lot_stocking/domain/models/crab_lot_stocking_models.dart';
import '../../crab_lot_stocking/presentation/providers/crab_lot_stocking_provider.dart';
import '../../crab_lot_stocking/presentation/screens/crab_lot_stocking_detail_screen.dart';
import '../../crab_lot_stocking/presentation/widgets/crab_lot_stocking_tasks_section.dart';
import '../data/scheduled_task_repository.dart';
import '../domain/models/scheduled_task.dart';
import 'widgets/task_plan_widgets.dart';

class _TaskInput {
  const _TaskInput({
    required this.title,
    required this.date,
    required this.recurrence,
    required this.reminderMinuteOfDay,
  });

  final String title;
  final DateTime date;
  final String recurrence;
  final int reminderMinuteOfDay;
}

class _TaskInputDialog extends StatefulWidget {
  const _TaskInputDialog();

  @override
  State<_TaskInputDialog> createState() => _TaskInputDialogState();
}

class _TaskInputDialogState extends State<_TaskInputDialog> {
  final _title = TextEditingController();
  DateTime _date = DateTime.now();
  TimeOfDay _time = const TimeOfDay(hour: 7, minute: 0);
  String _recurrence = 'daily';

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .82,
      maxWidth: 380,
    ),
    backgroundColor: CrabSenseColors.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
    contentPadding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          // 2026-12-06 14:05 (+07): bỏ ảnh banner (AI), dùng nền mint + sóng.
          child: const SizedBox(
            height: 82,
            width: double.infinity,
            child: FeWaveBackground(),
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Thêm việc cần làm',
          style: TextStyle(
            color: CrabSenseColors.primaryDark,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
        SizedBox(height: 4),
        Text(
          'Tạo công việc mới cho lịch trình trại nuôi của bạn',
          style: TextStyle(color: CrabSenseColors.textSecondary, fontSize: 12),
        ),
      ],
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _iconField(
            Icons.assignment_outlined,
            TextField(
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Tên việc *',
                hintText: 'Nhập tên việc cần làm...',
                filled: true,
                fillColor: CrabSenseColors.primaryMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: CrabSenseColors.border),
                ),
              ),
            ),
          ),
          _iconField(
            Icons.layers_outlined,
            DropdownButtonFormField<String>(
              initialValue: _recurrence,
              decoration: InputDecoration(
                labelText: 'Loại việc',
                filled: true,
                fillColor: CrabSenseColors.primaryMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: CrabSenseColors.border),
                ),
              ),
              items: const [
                DropdownMenuItem(value: 'once', child: Text('Một lần')),
                DropdownMenuItem(value: 'daily', child: Text('Mỗi ngày')),
                DropdownMenuItem(value: 'weekly', child: Text('Theo tuần')),
              ],
              onChanged: (value) =>
                  setState(() => _recurrence = value ?? 'daily'),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: _iconField(
                  Icons.calendar_month_outlined,
                  _datePicker(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _iconField(
                  Icons.access_time_outlined,
                  _timePicker(context),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        style: TextButton.styleFrom(
          foregroundColor: CrabSenseColors.teal,
          backgroundColor: CrabSenseColors.secondaryLight,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        child: const Text('Hủy'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(
          context,
          _TaskInput(
            title: _title.text.trim(),
            date: _date,
            recurrence: _recurrence,
            reminderMinuteOfDay: _time.hour * 60 + _time.minute,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: CrabSenseColors.teal,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
        ),
        child: const Text('Lưu'),
      ),
    ],
  );

  Widget _iconField(IconData icon, Widget child) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 14, right: 8),
        child: Icon(icon, color: CrabSenseColors.teal, size: 22),
      ),
      Expanded(child: child),
    ],
  );

  Widget _datePicker(BuildContext context) => InkWell(
    onTap: () async {
      final picked = await showDatePicker(
        context: context,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 365)),
        initialDate: _date,
      );
      if (picked != null) setState(() => _date = picked);
    },
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: 'Ngày bắt đầu',
        filled: true,
        fillColor: CrabSenseColors.primaryMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: CrabSenseColors.border),
        ),
      ),
      child: Text('${_date.day}/${_date.month}/${_date.year}'),
    ),
  );

  Widget _timePicker(BuildContext context) => InkWell(
    onTap: () async {
      final picked = await showTimePicker(context: context, initialTime: _time);
      if (picked != null) setState(() => _time = picked);
    },
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: 'Giờ nhắc',
        filled: true,
        fillColor: CrabSenseColors.primaryMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: CrabSenseColors.border),
        ),
      ),
      child: Text(_time.format(context)),
    ),
  );

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }
}

class _StableTaskDialog extends StatefulWidget {
  const _StableTaskDialog();

  @override
  State<_StableTaskDialog> createState() => _StableTaskDialogState();
}

class _StableTaskDialogState extends State<_StableTaskDialog> {
  final _title = TextEditingController();
  DateTime _date = DateTime.now();
  TimeOfDay _time = const TimeOfDay(hour: 7, minute: 0);
  String _recurrence = 'daily';

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
    child: SizedBox(
      width: 340,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: const SizedBox(
                height: 84,
                width: double.infinity,
                child: FeWaveBackground(),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Thêm việc cần làm',
              style: TextStyle(
                color: CrabSenseColors.primaryDark,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Tạo công việc mới cho lịch trình trại nuôi của bạn',
              style: TextStyle(color: CrabSenseColors.textSecondary),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Tên việc *',
                hintText: 'Nhập tên việc cần làm...',
                filled: true,
                fillColor: CrabSenseColors.primaryMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: CrabSenseColors.border),
                ),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _recurrence,
              decoration: InputDecoration(
                labelText: 'Loại việc',
                filled: true,
                fillColor: CrabSenseColors.primaryMuted,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: CrabSenseColors.border),
                ),
              ),
              items: const [
                DropdownMenuItem(value: 'once', child: Text('Một lần')),
                DropdownMenuItem(value: 'daily', child: Text('Mỗi ngày')),
                DropdownMenuItem(value: 'weekly', child: Text('Theo tuần')),
              ],
              onChanged: (value) =>
                  setState(() => _recurrence = value ?? 'daily'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _picker(
                    label: 'Ngày bắt đầu',
                    value: '${_date.day}/${_date.month}/${_date.year}',
                    icon: Icons.calendar_month_outlined,
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _picker(
                    label: 'Giờ nhắc',
                    value: _time.format(context),
                    icon: Icons.access_time_outlined,
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                      child: SizedBox(
                        height: 52,
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('Hủy'),
                        ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                      child: SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: _save,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('Lưu'),
                        ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Widget _picker({
    required String label,
    required String value,
    required IconData icon,
    required VoidCallback onTap,
  }) => InkWell(
    onTap: onTap,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: CrabSenseColors.teal),
        filled: true,
        fillColor: CrabSenseColors.primaryMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: CrabSenseColors.border),
        ),
      ),
      child: Text(value),
    ),
  );

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDate: _date,
    );
    if (date != null) setState(() => _date = date);
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: _time);
    if (time != null) setState(() => _time = time);
  }

  void _save() {
    if (_title.text.trim().isEmpty) return;
    Navigator.pop(
      context,
      _TaskInput(
        title: _title.text.trim(),
        date: _date,
        recurrence: _recurrence,
        reminderMinuteOfDay: _time.hour * 60 + _time.minute,
      ),
    );
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }
}


class ScheduledTasksScreen extends StatefulWidget {
  const ScheduledTasksScreen({super.key, this.initialInspectionLotCode});

  final String? initialInspectionLotCode;

  @override
  State<ScheduledTasksScreen> createState() => _ScheduledTasksScreenState();
}

class _ScheduledTasksScreenState extends State<ScheduledTasksScreen> {
  late final ScheduledTaskRepository _repository;
  late final CrabLotInspectionProvider _inspectionProvider;
  late final CrabLotStockingProvider _stockingProvider;
  bool _openingStockingTask = false;
  bool _openingInspectionTask = false;
  List<ScheduledTask> _tasks = const [];
  final Map<String, DateTime> _completedAt = {};
  DateTime _selectedDate = taskDay(DateTime.now());
  TaskPlanFilter _filter = TaskPlanFilter.all;
  bool _loading = true;
  bool _error = false;

  String _key(DateTime day, String id) =>
      '${taskDay(day).toIso8601String().substring(0, 10)}|$id';

  List<ScheduledTask> _forDay(DateTime day) =>
      _tasks.where((t) => taskOccursOn(t, day)).toList();

  int _doneCount(DateTime day) =>
      _forDay(day).where((t) => _completedAt.containsKey(_key(day, t.id))).length;

  @override
  void initState() {
    super.initState();
    _repository = ScheduledTaskRepository(sl<ApiClient>());
    _inspectionProvider = CrabLotInspectionProvider.fromServices();
    _stockingProvider = CrabLotStockingProvider.fromServices();

    _load();
    final targetLotCode = widget.initialInspectionLotCode?.trim();
    if (targetLotCode != null && targetLotCode.isNotEmpty) {
      unawaited(_loadNotificationInspection(targetLotCode));
    } else {
      unawaited(_inspectionProvider.loadTasks());
    }
    unawaited(_stockingProvider.loadTasks());
  }

  Future<void> _loadNotificationInspection(String lotCode) async {
    await _inspectionProvider.loadTasks();
    if (!mounted) return;

    CrabLotInspectionTask? target;
    for (final task in _inspectionProvider.tasks) {
      if (task.lotCode.toLowerCase() == lotCode.toLowerCase()) {
        target = task;
        break;
      }
    }

    if (target == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('Không tìm thấy công việc kiểm tra cho lô $lotCode.'),
        ),
      );
      return;
    }

    await _openAssignedInspection(target);
  }

  @override
  void dispose() {
    _stockingProvider.dispose();
    _inspectionProvider.dispose();
    super.dispose();
  }

  /// Refresh both independent task sources.
  Future<void> _refreshAllTasks() async {
    await Future.wait<void>([
      _load(),
      _inspectionProvider.loadTasks(),
      _stockingProvider.loadTasks(),
    ]);
  }

  /// Retrieve authoritative details and open the Staff inspection route.
  Future<void> _openAssignedInspection(
    CrabLotInspectionTask task,
  ) async {
    if (!mounted ||
        _openingInspectionTask ||
        _openingStockingTask ||
        !_inspectionProvider.canOpenTask(task)) {
      return;
    }

    _openingInspectionTask = true;
    final generation = _inspectionProvider.scopeGeneration;

    try {
      final details = await _inspectionProvider.loadDetails(task);

      if (!mounted ||
          !_inspectionProvider.isScopeCurrent(generation)) {
        return;
      }

      if (details == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Không thể tải chi tiết kiểm tra. Vui lòng tải lại.',
            ),
          ),
        );
        return;
      }

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => CrabLotInspectionDetailScreen(
            provider: _inspectionProvider,
            task: task,
            expectedScopeGeneration: generation,
          ),
        ),
      );

      if (!mounted ||
          !_inspectionProvider.isScopeCurrent(generation)) {
        return;
      }

      _inspectionProvider.clearDetails();
      await _inspectionProvider.loadTasks();
    } finally {
      if (mounted &&
          _inspectionProvider.isScopeCurrent(generation)) {
        _inspectionProvider.clearDetails();
      }

      _openingInspectionTask = false;
    }
  }

  Future<void> _openAssignedStocking(CrabLotStockingTask task) async {
    if (!mounted || _openingStockingTask || _openingInspectionTask ||
        !_stockingProvider.canOpenTask(task)) return;
    _openingStockingTask = true;
    final generation = _stockingProvider.scopeGeneration;
    try {
      final details = await _stockingProvider.loadDetails(task);
      if (!mounted || !_stockingProvider.isScopeCurrent(generation)) return;
      if (details == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Không thể tải chi tiết thả cua.')));
        return;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => CrabLotStockingDetailScreen(provider: _stockingProvider, task: task, expectedScopeGeneration: generation)));
      if (!mounted || !_stockingProvider.isScopeCurrent(generation)) return;
      _stockingProvider.clearDetails();
      await _stockingProvider.loadTasks();
    } finally {
      if (mounted && _stockingProvider.isScopeCurrent(generation)) _stockingProvider.clearDetails();
      _openingStockingTask = false;
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    try {
      final tasks = await _repository.list();
      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  Future<void> _add() async {
    final input = await showDialog<_TaskInput>(
      context: context,
      builder: (_) => const _StableTaskDialog(),
    );
    if (input == null || input.title.isEmpty) return;
    await _repository.create(
      ScheduledTask(
        id: '',
        title: input.title,
        recurrenceType: input.recurrence,
        daysOfWeek: const [1, 2, 3, 4, 5, 6, 7],
        startDate: input.date,
        reminderMinuteOfDay: input.reminderMinuteOfDay,
        isEnabled: true,
      ),
    );
    await _load();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _selectedDate = taskDay(picked));
  }

  void _toggleDone(ScheduledTask task) {
    final k = _key(_selectedDate, task.id);
    setState(() {
      if (_completedAt.containsKey(k)) {
        _completedAt.remove(k);
      } else {
        _completedAt[k] = DateTime.now();
      }
    });
  }

  Future<void> _delete(ScheduledTask task) async {
    await _repository.delete(task.id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final dayTasks = _forDay(_selectedDate);
    final done = _doneCount(_selectedDate);
    final total = dayTasks.length;
    final pending = total - done;
    final visible = switch (_filter) {
      TaskPlanFilter.all => dayTasks,
      TaskPlanFilter.pending =>
        dayTasks.where((t) => !_completedAt.containsKey(_key(_selectedDate, t.id))).toList(),
      TaskPlanFilter.doing => const <ScheduledTask>[],
      TaskPlanFilter.done =>
        dayTasks.where((t) => _completedAt.containsKey(_key(_selectedDate, t.id))).toList(),
    };
    final weekStart = weekMonday(_selectedDate);
    final bottom = MediaQuery.paddingOf(context).bottom + 88;

    return Scaffold(
      backgroundColor: const Color(0xFFF6FAF1),
      body: RefreshIndicator(
        onRefresh: _refreshAllTasks,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  TaskHeroHeader(onPickDate: _pickDate),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 0,
                    child: WeeklyTaskCalendar(
                      weekStart: weekStart,
                      selected: _selectedDate,
                      doneForDay: _doneCount,
                      totalForDay: (d) => _forDay(d).length,
                      onSelect: (d) => setState(() => _selectedDate = taskDay(d)),
                    ),
                  ),
                ],
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              sliver: SliverToBoxAdapter(
                child: CrabLotInspectionTasksSection(
                  provider: _inspectionProvider,
                  selectedDate: _selectedDate,
                  onOpenTask: _openAssignedInspection,
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              sliver: SliverToBoxAdapter(
                child: CrabLotStockingTasksSection(
                  provider: _stockingProvider,
                  selectedDate: _selectedDate,
                  onOpenTask: _openAssignedStocking,
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(12, 12, 12, bottom),
              sliver: SliverToBoxAdapter(
                child: _loading
                    ? const TaskPlanSkeleton()
                    : _error
                        ? TaskPlanErrorCard(onRetry: _load)
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TodayProgressHeader(
                                date: _selectedDate,
                                done: done,
                                total: total,
                              ),
                              const SizedBox(height: 14),
                              TaskSummarySection(
                                total: total,
                                pending: pending,
                                doing: 0,
                                done: done,
                                selected: _filter,
                                onSelect: (f) => setState(() => _filter = f),
                              ),
                              const SizedBox(height: 16),
                              if (visible.isEmpty)
                                TaskEmptyState(onAdd: _add)
                              else
                                ...visible.map(
                                  (task) => TaskPlanCard(
                                    task: task,
                                    completed: _completedAt.containsKey(
                                      _key(_selectedDate, task.id),
                                    ),
                                    completedAt: _completedAt[_key(
                                      _selectedDate,
                                      task.id,
                                    )],
                                    onToggleDone: () => _toggleDone(task),
                                    onDelete: () => _delete(task),
                                  ),
                                ),
                              if (total > 0 && done == total) ...[
                                const SizedBox(height: 8),
                                const DailyCompletionCard(),
                              ],
                            ],
                          ),
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _add,
        backgroundColor: CrabSenseColors.teal,
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}
