import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_stocking_models.dart';
import '../providers/crab_lot_stocking_provider.dart';
import 'crab_lot_stocking_detail_screen.dart';

/// Resolves the notification against the current staff member's assignments.
class AssignedCrabStockingNotificationScreen extends StatefulWidget {
  const AssignedCrabStockingNotificationScreen({
    this.assignmentId,
    this.lotId,
    this.lotCode,
    super.key,
  });

  final String? assignmentId;
  final String? lotId;
  final String? lotCode;

  @override
  State<AssignedCrabStockingNotificationScreen> createState() =>
      _AssignedCrabStockingNotificationScreenState();
}

class _AssignedCrabStockingNotificationScreenState
    extends State<AssignedCrabStockingNotificationScreen> {
  late final CrabLotStockingProvider _provider;
  CrabLotStockingTask? _task;
  int? _generation;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _provider = CrabLotStockingProvider.fromServices();
    _resolveTask();
  }

  Future<void> _resolveTask() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _task = null;
    });
    try {
      await _provider.loadTasks();
      if (!mounted) return;
      if (_provider.taskError != null) throw StateError(_provider.taskError!);
      CrabLotStockingTask? task;
      for (final item in _provider.tasks) {
        final assignmentId = widget.assignmentId;
        final matches = assignmentId?.isNotEmpty == true
            ? item.assignmentId.toLowerCase() == assignmentId!.toLowerCase()
            : widget.lotId?.isNotEmpty == true
            ? item.crabLotId.toLowerCase() == widget.lotId!.toLowerCase()
            : widget.lotCode?.isNotEmpty == true &&
                  item.lotCode.toLowerCase() == widget.lotCode!.toLowerCase();
        if (matches && _provider.canOpenTask(item)) {
          task = item;
          break;
        }
      }
      if (task == null) {
        throw StateError(
          'Không tìm thấy nhiệm vụ thả cua cho tài khoản hiện tại.',
        );
      }
      final generation = _provider.scopeGeneration;
      final details = await _provider.loadDetails(task);
      if (!mounted) return;
      if (details == null || !_provider.isScopeCurrent(generation)) {
        throw StateError('Không thể tải chi tiết thả cua. Vui lòng thử lại.');
      }
      setState(() {
        _task = task;
        _generation = generation;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is StateError
            ? error.message.toString()
            : 'Không thể mở nhiệm vụ thả cua. Vui lòng thử lại.';
        _loading = false;
      });
    }
  }

  @override
  void dispose() {
    _provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _returnToTasks();
      },
      child: _buildContent(context),
    );
  }

  void _returnToTasks() {
    final task = _task;
    if (!mounted ||
        (task != null &&
            (_provider.starting(task) ||
                _provider.registering(task) ||
                _provider.areaActionBusy(task)))) {
      return;
    }
    context.go(RoutePaths.inboundTasks);
  }

  Widget _buildContent(BuildContext context) {
    final task = _task;
    final generation = _generation;
    if (task != null && generation != null) {
      return CrabLotStockingDetailScreen(
        provider: _provider,
        task: task,
        expectedScopeGeneration: generation,
        onBack: _returnToTasks,
      );
    }
    return Scaffold(
      backgroundColor: CrabSenseColors.background,
      appBar: AppBar(
        leading: BackButton(onPressed: _returnToTasks),
        title: const Text('Chi tiết nhiệm vụ thả cua'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _loading
              ? const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Đang mở nhiệm vụ thả cua…'),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error ?? 'Không thể mở nhiệm vụ thả cua.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: _resolveTask,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Tải lại'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
