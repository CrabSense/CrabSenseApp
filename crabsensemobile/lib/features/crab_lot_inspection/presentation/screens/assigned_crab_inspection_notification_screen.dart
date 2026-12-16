import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../app/routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../domain/models/crab_lot_inspection_models.dart';
import '../providers/crab_lot_inspection_provider.dart';
import 'crab_lot_inspection_detail_screen.dart';

/// Resolves an assigned inspection notification directly into its detail page.
/// The scheduled tasks page is never shown during this lookup.
class AssignedCrabInspectionNotificationScreen extends StatefulWidget {
  const AssignedCrabInspectionNotificationScreen({
    required this.lotCode,
    super.key,
  });

  final String lotCode;

  @override
  State<AssignedCrabInspectionNotificationScreen> createState() =>
      _AssignedCrabInspectionNotificationScreenState();
}

class _AssignedCrabInspectionNotificationScreenState
    extends State<AssignedCrabInspectionNotificationScreen> {
  late final CrabLotInspectionProvider _provider;
  CrabLotInspectionTask? _task;
  int? _scopeGeneration;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _provider = CrabLotInspectionProvider.fromServices();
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
      if (_provider.taskError != null) {
        throw StateError(_provider.taskError!);
      }

      CrabLotInspectionTask? task;
      for (final item in _provider.tasks) {
        if (item.lotCode.toLowerCase() == widget.lotCode.toLowerCase()) {
          task = item;
          break;
        }
      }
      if (task == null || !_provider.canOpenTask(task)) {
        throw StateError(
          'Không tìm thấy nhiệm vụ kiểm tra lô này cho tài khoản hiện tại.',
        );
      }

      final generation = _provider.scopeGeneration;
      final details = await _provider.loadDetails(task);
      if (!mounted) return;
      if (details == null || !_provider.isScopeCurrent(generation)) {
        throw StateError('Không thể tải chi tiết kiểm tra. Vui lòng thử lại.');
      }

      setState(() {
        _task = task;
        _scopeGeneration = generation;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is StateError
            ? error.message.toString()
            : 'Không thể mở chi tiết kiểm tra. Vui lòng tải lại.';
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
    if (!mounted || _provider.submitting || _provider.refreshingAfterSubmission) {
      return;
    }
    context.go(RoutePaths.inboundTasks);
  }

  Widget _buildContent(BuildContext context) {
    final task = _task;
    final generation = _scopeGeneration;
    if (task != null && generation != null) {
      return CrabLotInspectionDetailScreen(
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
        title: const Text('Chi tiết kiểm tra'),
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
                    Text('Đang mở nhiệm vụ kiểm tra…'),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.assignment_late_outlined,
                      size: 42,
                      color: CrabSenseColors.textSecondary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _error ?? 'Không thể mở chi tiết kiểm tra.',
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
