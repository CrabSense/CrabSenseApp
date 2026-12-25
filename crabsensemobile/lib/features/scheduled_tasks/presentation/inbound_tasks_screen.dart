import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import 'area_inspection_tasks.dart';
import '../../../core/theme/app_colors.dart';
import '../../crab_lot_inspection/domain/models/crab_lot_inspection_models.dart';
import '../../crab_lot_inspection/presentation/providers/crab_lot_inspection_provider.dart';
import '../../crab_lot_inspection/presentation/screens/crab_lot_inspection_detail_screen.dart';
import '../../crab_lot_inspection/presentation/widgets/crab_lot_inspection_tasks_section.dart';
import '../../crab_lot_stocking/domain/models/crab_lot_stocking_models.dart';
import '../../crab_lot_stocking/presentation/providers/crab_lot_stocking_provider.dart';
import '../../crab_lot_stocking/presentation/screens/crab_lot_stocking_detail_screen.dart';
import '../../crab_lot_stocking/presentation/widgets/crab_lot_stocking_tasks_section.dart';

/// Staff inbox for the inbound-lot workflow: inspection followed by stocking.
class InboundTasksScreen extends StatefulWidget {
  const InboundTasksScreen({
    super.key,
    this.initialAreaTaskId,
    this.initialInspectionLotCode,
    this.notice,
  });
  final String? initialAreaTaskId;
  final String? initialInspectionLotCode;
  final String? notice;

  @override
  State<InboundTasksScreen> createState() => _InboundTasksScreenState();
}

class _InboundTasksScreenState extends State<InboundTasksScreen> {
  late final CrabLotInspectionProvider _inspectionProvider;
  late final CrabLotStockingProvider _stockingProvider;
  final _areaTasksKey = GlobalKey<AreaInspectionTasksState>();
  String? _focusedAreaTaskId;
  String? _focusedLotCode;
  bool _openingInspection = false;
  bool _openingStocking = false;
  DateTime _selectedDate = DateUtils.dateOnly(DateTime.now());
  int _selectedTab = 0;
  static const _taskPageSize = 20;
  int _inspectionLimit = _taskPageSize;
  int _stockingLimit = _taskPageSize;

  @override
  void initState() {
    super.initState();
    _focusedAreaTaskId = widget.initialAreaTaskId;
    _focusedLotCode = widget.initialInspectionLotCode;
    _inspectionProvider = CrabLotInspectionProvider.fromServices();
    _stockingProvider = CrabLotStockingProvider.fromServices();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant InboundTasksScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialAreaTaskId == widget.initialAreaTaskId &&
        oldWidget.initialInspectionLotCode == widget.initialInspectionLotCode)
      return;
    _focusedAreaTaskId = widget.initialAreaTaskId;
    _focusedLotCode = widget.initialInspectionLotCode;
    _selectedTab = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    _inspectionProvider.dispose();
    _stockingProvider.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait<void>([
      _inspectionProvider.loadTasks(),
      _stockingProvider.loadTasks(),
      if (_areaTasksKey.currentState != null)
        _areaTasksKey.currentState!.refresh(),
    ]);
    if (!mounted || _focusedLotCode == null) return;
    for (final task in _inspectionProvider.tasks) {
      if (task.lotCode.toLowerCase() == _focusedLotCode!.toLowerCase()) {
        setState(
          () => _selectedDate = DateUtils.dateOnly(task.assignedAt.toLocal()),
        );
        break;
      }
    }
  }

  Future<void> _openInspection(CrabLotInspectionTask task) async {
    if (!mounted ||
        _openingInspection ||
        _openingStocking ||
        !_inspectionProvider.canOpenTask(task)) {
      return;
    }

    _openingInspection = true;
    final generation = _inspectionProvider.scopeGeneration;
    try {
      final details = await _inspectionProvider.loadDetails(task);
      if (!mounted || !_inspectionProvider.isScopeCurrent(generation)) return;
      if (details == null) {
        _showMessage('Không thể tải chi tiết kiểm tra. Vui lòng tải lại.');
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

      if (!mounted || !_inspectionProvider.isScopeCurrent(generation)) return;
      _inspectionProvider.clearDetails();
      await _inspectionProvider.loadTasks();
    } finally {
      if (mounted && _inspectionProvider.isScopeCurrent(generation)) {
        _inspectionProvider.clearDetails();
      }
      _openingInspection = false;
    }
  }

  Future<void> _openStocking(CrabLotStockingTask task) async {
    if (!mounted ||
        _openingStocking ||
        _openingInspection ||
        !_stockingProvider.canOpenTask(task)) {
      return;
    }

    _openingStocking = true;
    final generation = _stockingProvider.scopeGeneration;
    try {
      final details = await _stockingProvider.loadDetails(task);
      if (!mounted || !_stockingProvider.isScopeCurrent(generation)) return;
      if (details == null) {
        _showMessage('Không thể tải chi tiết thả cua. Vui lòng tải lại.');
        return;
      }

      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => CrabLotStockingDetailScreen(
            provider: _stockingProvider,
            task: task,
            expectedScopeGeneration: generation,
          ),
        ),
      );

      if (!mounted || !_stockingProvider.isScopeCurrent(generation)) return;
      _stockingProvider.clearDetails();
      await _stockingProvider.loadTasks();
    } finally {
      if (mounted && _stockingProvider.isScopeCurrent(generation)) {
        _stockingProvider.clearDetails();
      }
      _openingStocking = false;
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _selectDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: 'Chọn ngày xem nhiệm vụ',
      cancelText: 'Hủy',
      confirmText: 'Chọn',
    );
    if (picked != null && mounted) {
      setState(() {
        _focusedAreaTaskId = null;
        _focusedLotCode = null;
        _selectedDate = DateUtils.dateOnly(picked);
        _inspectionLimit = _taskPageSize;
        _stockingLimit = _taskPageSize;
      });
    }
  }

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/'
      '${date.year}';

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) context.go(RoutePaths.dashboard);
    },
    child: Scaffold(
      backgroundColor: const Color(0xFFF6FAF7),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          tooltip: 'Quay lại',
          onPressed: () => context.go(RoutePaths.dashboard),
          color: Colors.white,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: const Text(
          'Nhiệm vụ nhập hàng',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        backgroundColor: CrabSenseColors.headerBg,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      body: RefreshIndicator(
        color: CrabSenseColors.primary,
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 28),
          children: [
            Row(
              children: [
                Expanded(
                  child: Material(
                    color: CrabSenseColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: _selectDate,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: CrabSenseColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.calendar_month_rounded,
                              color: CrabSenseColors.primary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Ngày xem nhiệm vụ',
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: CrabSenseColors.textSecondary,
                                        ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    _formatDate(_selectedDate),
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(
                                          color: CrabSenseColors.textPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: CrabSenseColors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Tải lại nhiệm vụ',
                  onPressed: _refresh,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: CrabSenseColors.primary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFFE8F5EF),
                borderRadius: BorderRadius.circular(16),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _TaskTabButton(
                        label: 'Kiểm tra lô cua',
                        icon: Icons.fact_check_outlined,
                        selected: _selectedTab == 0,
                        onTap: () => setState(() => _selectedTab = 0),
                      ),
                    ),
                    Expanded(
                      child: _TaskTabButton(
                        label: 'Thả cua theo khu',
                        icon: Icons.sailing_rounded,
                        selected: _selectedTab == 1,
                        onTap: () => setState(() => _selectedTab = 1),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (widget.notice == 'inspection-revoked')
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Quản lý đã thu hồi nhiệm vụ kiểm tra này. Bạn không thể gửi báo cáo cho nhiệm vụ đã thu hồi.',
                  style: TextStyle(color: Color(0xFF986200)),
                ),
              ),
            if (_selectedTab == 0) ...[
              CrabLotInspectionTasksSection(
                areaTasks: AreaInspectionTasks(
                  key: _areaTasksKey,
                  selectedDate: _selectedDate,
                  focusedTaskId: _focusedAreaTaskId,
                  onTasksChanged: () {
                    if (mounted) setState(() {});
                  },
                  onFocusDate: (date) {
                    if (mounted && _focusedAreaTaskId != null) {
                      setState(
                        () =>
                            _selectedDate = DateUtils.dateOnly(date.toLocal()),
                      );
                    }
                  },
                ),
                areaLoading: _areaTasksKey.currentState?.isLoading ?? true,
                areaHasError: _areaTasksKey.currentState?.hasError ?? false,
                hasAreaTasks:
                    _areaTasksKey.currentState?.hasTasksForDate(
                      _selectedDate,
                    ) ??
                    false,
                provider: _inspectionProvider,
                selectedDate: _selectedDate,
                focusedLotCode: _focusedLotCode,
                onOpenTask: _openInspection,
                visibleLimit: _inspectionLimit,
                onLoadMore: () =>
                    setState(() => _inspectionLimit += _taskPageSize),
              ),
            ] else
              CrabLotStockingTasksSection(
                provider: _stockingProvider,
                selectedDate: _selectedDate,
                onOpenTask: _openStocking,
                visibleLimit: _stockingLimit,
                onLoadMore: () =>
                    setState(() => _stockingLimit += _taskPageSize),
              ),
          ],
        ),
      ),
    ),
  );
}

class _TaskTabButton extends StatelessWidget {
  const _TaskTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? CrabSenseColors.surface : Colors.transparent,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected
                  ? CrabSenseColors.primary
                  : CrabSenseColors.textSecondary,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: selected
                      ? CrabSenseColors.primary
                      : CrabSenseColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
