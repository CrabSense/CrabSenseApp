import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../crab_lot_stocking/domain/models/crab_lot_stocking_models.dart';
import '../../crab_lot_stocking/presentation/providers/crab_lot_stocking_provider.dart';
import '../../crab_lot_stocking/presentation/screens/crab_lot_stocking_detail_screen.dart';
import '../../crab_lot_stocking/presentation/widgets/crab_lot_stocking_tasks_section.dart';

/// Staff can stock crabs after the manager completes inspection.
class InboundTasksScreen extends StatefulWidget {
  const InboundTasksScreen({super.key});

  @override
  State<InboundTasksScreen> createState() => _InboundTasksScreenState();
}

class _InboundTasksScreenState extends State<InboundTasksScreen> {
  late final CrabLotStockingProvider _stockingProvider;
  bool _openingStocking = false;
  DateTime _selectedDate = DateUtils.dateOnly(DateTime.now());
  static const _taskPageSize = 20;
  int _stockingLimit = _taskPageSize;

  @override
  void initState() {
    super.initState();
    _stockingProvider = CrabLotStockingProvider.fromServices();
    _refresh();
  }

  @override
  void dispose() {
    _stockingProvider.dispose();
    super.dispose();
  }

  Future<void> _refresh() => _stockingProvider.loadTasks();

  Future<void> _openStocking(CrabLotStockingTask task) async {
    if (!mounted ||
        _openingStocking ||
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
        _selectedDate = DateUtils.dateOnly(picked);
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
          'Nhiệm vụ thả cua',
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
            CrabLotStockingTasksSection(
              provider: _stockingProvider,
              selectedDate: _selectedDate,
              onOpenTask: _openStocking,
              visibleLimit: _stockingLimit,
              onLoadMore: () => setState(() => _stockingLimit += _taskPageSize),
            ),
          ],
        ),
      ),
    ),
  );
}
