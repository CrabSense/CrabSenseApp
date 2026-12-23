import 'package:flutter/material.dart';
import '../../models/harvest_assignment.dart';

Future<List<String>?> showStockingStaffTeamPicker(
  BuildContext context, {
  required List<HarvestAssignmentStaff> staff,
  required List<String> selected,
  required String areaName,
  bool editing = false,
}) {
  final ids = <String>{...selected};
  return showDialog<List<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
                title: Text(editing
                    ? 'Cập nhật phân công · $areaName'
                    : 'Phân công thả cua · $areaName'),
                content: SizedBox(
                    width: 420,
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                              'Chọn một hoặc nhiều nhân viên. Mọi người dùng chung chỉ tiêu khu. Nhân viên đầu tiên phụ trách tổng kết.'),
                          const SizedBox(height: 12),
                          ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 300),
                              child: SingleChildScrollView(
                                  child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                    for (final person in staff)
                                      CheckboxListTile(
                                        contentPadding: EdgeInsets.zero,
                                        value: ids.contains(person.id),
                                        title: Text(
                                            person.fullName.trim().isEmpty
                                                ? 'Chưa có tên nhân viên'
                                                : person.fullName.trim()),
                                        subtitle: person.userCode
                                                    ?.trim()
                                                    .isNotEmpty ==
                                                true
                                            ? Text(person.userCode!.trim())
                                            : null,
                                        onChanged: (v) => update(() {
                                          if (v == true) {
                                            ids.add(person.id);
                                          } else {
                                            ids.remove(person.id);
                                          }
                                        }),
                                      ),
                                    if (staff.isEmpty)
                                      const Text(
                                          'Không có nhân viên hợp lệ trong khu.'),
                                  ]))),
                        ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Hủy')),
                  FilledButton(
                      onPressed: ids.isEmpty && !editing
                          ? null
                          : () => Navigator.pop(context, ids.toList()),
                      child: Text(editing ? 'Lưu phân công' : 'Xác nhận')),
                ],
              )));
}
