import 'package:flutter/material.dart';

import '../../models/harvest_assignment.dart';
import '../../services/cloud_api_client.dart';
import '../../services/harvest_sales_service.dart';
import 'manager_harvest_feedback.dart';

enum DispatchChangeResult { saved, stale }

Future<DispatchChangeResult?> showFrozenDispatchChange(
  BuildContext context, {
  required HarvestSalesService service,
  required String dispatchId,
  required String staffId,
  required String staffName,
  required bool cancel,
}) =>
    showDialog<DispatchChangeResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _DispatchChangeDialog(
        service: service,
        dispatchId: dispatchId,
        staffId: staffId,
        staffName: staffName,
        cancel: cancel,
      ),
    );

class _DispatchChangeDialog extends StatefulWidget {
  const _DispatchChangeDialog({
    required this.service,
    required this.dispatchId,
    required this.staffId,
    required this.staffName,
    required this.cancel,
  });

  final HarvestSalesService service;
  final String dispatchId;
  final String staffId;
  final String staffName;
  final bool cancel;

  @override
  State<_DispatchChangeDialog> createState() => _DispatchChangeDialogState();
}

class _DispatchChangeDialogState extends State<_DispatchChangeDialog> {
  late final String _area;
  late final int _generation;
  late Future<List<HarvestAssignmentStaff>> _staff =
      widget.service.loadDispatchStaff();
  String _reason = '';
  String? _replacement;
  String? _error;
  bool _confirmed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Giữ phạm vi khu tại thời điểm mở form.
    _area = widget.service.areaId;
    _generation = widget.service.scopeGeneration;
  }

  Future<void> _submit() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_generation != widget.service.scopeGeneration) {
        if (mounted) Navigator.pop(context, DispatchChangeResult.stale);
        return;
      }
      if (widget.cancel) {
        await widget.service.cancelDispatch(
          _area,
          widget.dispatchId,
          widget.staffId,
          _reason.trim(),
          _confirmed,
        );
      } else {
        await widget.service.reassignDispatch(
          _area,
          widget.dispatchId,
          widget.staffId,
          _replacement!,
        );
      }
      if (mounted) Navigator.pop(context, DispatchChangeResult.saved);
    } catch (error) {
      if (!mounted) return;
      if (error is CloudApiException && error.statusCode == 409) {
        Navigator.pop(context, DispatchChangeResult.stale);
        return;
      }
      setState(() {
        _saving = false;
        _error = error is CloudApiException
            ? error.toString()
            : 'Chưa xác nhận được kết quả. Hãy kiểm tra kết nối và thử lại.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: Text(
              widget.cancel ? 'Hủy yêu cầu xuất' : 'Giao lại yêu cầu xuất'),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Người xử lý hiện tại: ${widget.staffName}'),
                  const SizedBox(height: 12),
                  if (widget.cancel) ...[
                    const Text(
                        'Cua đang giữ sẽ được giải phóng để có thể xuất lại.'),
                    TextField(
                      enabled: !_saving,
                      maxLength: 500,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: 'Lý do hủy'),
                      onChanged: (value) => setState(() => _reason = value),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: const Text('Tôi xác nhận hàng chưa rời kho'),
                      value: _confirmed,
                      onChanged: _saving
                          ? null
                          : (value) =>
                              setState(() => _confirmed = value == true),
                    ),
                  ] else ...[
                    const Text(
                        'Nhân viên mới cần kiểm tra hàng trước khi xác nhận giao.'),
                    FutureBuilder<List<HarvestAssignmentStaff>>(
                      future: _staff,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const LinearProgressIndicator();
                        }
                        if (snapshot.hasError) {
                          return TextButton(
                            onPressed: () => setState(() =>
                                _staff = widget.service.loadDispatchStaff()),
                            child:
                                const Text('Không tải được nhân viên. Thử lại'),
                          );
                        }
                        final candidates =
                            (snapshot.data ?? const <HarvestAssignmentStaff>[])
                                .where((person) =>
                                    person.id.isNotEmpty &&
                                    person.id != widget.staffId)
                                .toList();
                        final canAssignSelf = widget
                                .service.dispatchActorId.isNotEmpty &&
                            widget.service.dispatchActorId != widget.staffId;
                        if (candidates.isEmpty && !canAssignSelf) {
                          return const Text(
                              'Chưa có người xử lý khác trong khu.');
                        }
                        return DropdownButtonFormField<String>(
                          isExpanded: true,
                          decoration: const InputDecoration(
                              labelText: 'Người xử lý mới'),
                          items: [
                            if (canAssignSelf)
                              DropdownMenuItem(
                                value: widget.service.dispatchActorId,
                                child: const Text('Tự thực hiện'),
                              ),
                            for (final person in candidates)
                              if (person.id != widget.service.dispatchActorId)
                                DropdownMenuItem(
                                    value: person.id,
                                    child: Text(person.fullName)),
                          ],
                          onChanged: _saving
                              ? null
                              : (value) => setState(() => _replacement = value),
                        );
                      },
                    ),
                  ],
                  if (_error case final message?)
                    ManagerHarvestFeedback(
                        title: 'Chưa thể cập nhật yêu cầu', message: message),
                  if (_saving) const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Quay lại'),
            ),
            FilledButton(
              onPressed: _saving ||
                      (widget.cancel
                          ? !_confirmed || _reason.trim().isEmpty
                          : _replacement == null)
                  ? null
                  : _submit,
              style: widget.cancel
                  ? FilledButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.error,
                      foregroundColor: Theme.of(context).colorScheme.onError,
                    )
                  : null,
              child: Text(widget.cancel ? 'Xác nhận hủy' : 'Xác nhận giao lại'),
            ),
          ],
        ),
      );
}
