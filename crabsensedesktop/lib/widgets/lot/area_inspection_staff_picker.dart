import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/harvest_assignment.dart';

/// Selects a candidate locally. The caller saves only after confirmation.
Future<HarvestAssignmentStaff?> showAreaInspectionStaffPicker(
  BuildContext context, {
  required String areaName,
  required List<HarvestAssignmentStaff> staff,
  required HarvestAssignmentStaff manager,
  String? currentStaffId,
  bool hasSubmittedReport = false,
}) {
  // The lot drawer is itself a root OverlayEntry. A Navigator dialog can
  // appear beneath it, so insert the picker above the drawer on that overlay.
  final overlay = Overlay.of(context, rootOverlay: true);
  final result = Completer<HarvestAssignmentStaff?>();
  late final OverlayEntry entry;
  void close(HarvestAssignmentStaff? value) {
    if (result.isCompleted) return;
    entry.remove();
    entry.dispose();
    result.complete(value);
  }

  entry = OverlayEntry(
      builder: (_) => Positioned.fill(
            child: Stack(children: [
              const Positioned.fill(
                  child:
                      ModalBarrier(color: Colors.black54, dismissible: false)),
              Positioned.fill(
                  child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      close(null)
                },
                child: FocusScope(
                    autofocus: true,
                    child: _AreaStaffPicker(
                      areaName: areaName,
                      staff: staff,
                      manager: manager,
                      currentStaffId: currentStaffId,
                      hasSubmittedReport: hasSubmittedReport,
                      onClose: close,
                    )),
              )),
            ]),
          ));
  overlay.insert(entry);
  return result.future;
}

class _AreaStaffPicker extends StatefulWidget {
  const _AreaStaffPicker({
    required this.areaName,
    required this.staff,
    required this.manager,
    this.currentStaffId,
    required this.hasSubmittedReport,
    required this.onClose,
  });
  final String areaName;
  final List<HarvestAssignmentStaff> staff;
  final HarvestAssignmentStaff manager;
  final String? currentStaffId;
  final bool hasSubmittedReport;
  final ValueChanged<HarvestAssignmentStaff?> onClose;

  @override
  State<_AreaStaffPicker> createState() => _AreaStaffPickerState();
}

class _AreaStaffPickerState extends State<_AreaStaffPicker> {
  HarvestAssignmentStaff? _selected;
  String _query = '';

  @override
  void initState() {
    super.initState();
    for (final person in [widget.manager, ...widget.staff]) {
      if (person.id == widget.currentStaffId) _selected = person;
    }
  }

  String _identifier(HarvestAssignmentStaff person) {
    final code = person.userCode?.trim();
    if (code != null && code.isNotEmpty) return code;
    return person.id.length > 8 ? person.id.substring(0, 8) : person.id;
  }

  @override
  Widget build(BuildContext context) {
    final unique = <String, HarvestAssignmentStaff>{
      widget.manager.id.toLowerCase(): widget.manager,
      for (final person in widget.staff)
        if (person.id.trim().isNotEmpty) person.id.toLowerCase(): person,
    };
    final query = _query.trim().toLowerCase();
    final people = unique.values
        .where((person) => '${person.fullName} ${_identifier(person)}'
            .toLowerCase()
            .contains(query))
        .toList();
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 460, maxHeight: MediaQuery.sizeOf(context).height * 0.78),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                      child: Text('Chọn người kiểm tra',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.w700))),
                  IconButton(
                      tooltip: 'Đóng',
                      onPressed: () => widget.onClose(null),
                      icon: const Icon(Icons.close)),
                ]),
                Text(widget.areaName,
                    style: TextStyle(color: colors.onSurfaceVariant)),
                const SizedBox(height: 14),
                TextField(
                    onChanged: (value) => setState(() => _query = value),
                    decoration: const InputDecoration(
                        hintText: 'Tìm tên hoặc mã nhân viên',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                        isDense: true)),
                const SizedBox(height: 10),
                Flexible(
                    child: people.isEmpty
                        ? const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text('Không tìm thấy người phù hợp.'))
                        : ListView.builder(
                            shrinkWrap: true,
                            itemCount: people.length,
                            itemBuilder: (context, index) {
                              final person = people[index];
                              final isManager = person.id == widget.manager.id;
                              final selected = _selected?.id == person.id;
                              return ListTile(
                                selected: selected,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                leading: Icon(isManager
                                    ? Icons.person_outline
                                    : Icons.badge_outlined),
                                title: Text(isManager
                                    ? 'Quản lý tự kiểm tra'
                                    : (person.fullName.trim().isEmpty
                                        ? 'Nhân viên'
                                        : person.fullName)),
                                subtitle: Text(isManager
                                    ? widget.manager.fullName
                                    : _identifier(person)),
                                trailing: Icon(
                                    selected
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked,
                                    color: selected
                                        ? colors.primary
                                        : colors.outline),
                                onTap: () => setState(() => _selected = person),
                              );
                            },
                          )),
                if (widget.hasSubmittedReport) ...[
                  const SizedBox(height: 8),
                  Text(
                      'Đổi người sẽ lưu lịch sử báo cáo và đưa nhiệm vụ về chờ kiểm tra.',
                      style: TextStyle(color: colors.error)),
                ],
                const Divider(height: 24),
                Wrap(alignment: WrapAlignment.end, spacing: 8, children: [
                  TextButton(
                      onPressed: () => widget.onClose(null),
                      child: const Text('Hủy')),
                  FilledButton(
                      onPressed: _selected == null ||
                              _selected!.id == widget.currentStaffId
                          ? null
                          : () => widget.onClose(_selected),
                      child: const Text('Xác nhận phân công')),
                ]),
              ]),
        ),
      ),
    );
  }
}
