import 'dart:convert';

import '../../models/crab_lot_status.dart';

const _quantityLabels = {
  'declaredquantity': 'Số cua khai báo',
  'declareddoa': 'Số cua chết theo khai báo',
  'actualquantity': 'Thực nhận',
  'actualdoa': 'Chết khi kiểm tra',
  'actuallivequantity': 'Cua sống sau kiểm tra',
  'missingquantity': 'Số cua thiếu',
  'reportedtarget': 'Chỉ tiêu lúc báo thiếu',
  'targetquantity': 'Chỉ tiêu thả',
  'registeredinoperation': 'Đã phân hộp trong lượt này',
  'registeredbefore': 'Đã phân hộp trước đó',
  'registeredafter': 'Đã phân hộp sau lượt này',
  'registered': 'Đã phân hộp',
  'remaining': 'Còn phải thả',
  'alive': 'Cua sống',
  'unmolted': 'Chưa lột',
  'molted': 'Đã lột',
  'harvested': 'Đã thu hoạch',
  'dead': 'Cua chết',
  'missing': 'Cua thiếu',
  'unstocked': 'Chưa phân hộp',
};

String? lotInspectionResultLabel(Object? value) =>
    switch (value?.toString().trim().toLowerCase()) {
      'good' => 'Đạt',
      'bad' => 'Không đạt',
      _ => null,
    };

String? _lotStatusLabel(String value) {
  final normalized = value.trim().replaceAll('_', '').toLowerCase();
  return switch (normalized) {
    'pending' => CrabLotWorkflowStatus.pending.label,
    'pendingallocation' => CrabLotWorkflowStatus.pendingStocking.label,
    'stockinginprogress' => CrabLotWorkflowStatus.allocating.label,
    'waitingstocking' => CrabLotWorkflowStatus.waitingStocking.label,
    'closed' => 'Đã đóng lô',
    _ => CrabLotWorkflowStatus.values
        .where((status) =>
            status != CrabLotWorkflowStatus.unknown &&
            status.api.replaceAll('_', '').toLowerCase() == normalized)
        .firstOrNull
        ?.label,
  };
}

List<String> lotActivityDetails(String action, Object? raw) {
  final details = raw?.toString().trim() ?? '';
  if (details.isEmpty) return [];
  if (action.startsWith('Area:')) return [details];

  final fields = <String, String>{};
  if (details.startsWith('{') || details.startsWith('[')) {
    try {
      final decoded = jsonDecode(details);
      if (decoded is! Map) return [];
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is String || value is num || value is bool) {
          fields[entry.key.toString().toLowerCase()] = value.toString();
        }
      }
    } on FormatException {
      return [];
    }
  } else {
    final structured = RegExp(r'^\w+\s*=').hasMatch(details);
    if (!structured && action != 'CloseCrabLot') {
      if (const {
        'CreateCrabLot',
        'UpdateCrabLot',
        'AdjustCrabLotAreaPlan',
      }.contains(action)) {
        return ['Mã lô: $details'];
      }
      return [details];
    }
    final reason =
        RegExp(r'(?:^|;\s*)Reason=(.*)$', dotAll: true).firstMatch(details);
    final record =
        reason == null ? details : details.substring(0, reason.start);
    final parts = record.split(action == 'CloseCrabLot' ? '|' : ';');
    if (action == 'CloseCrabLot' && !parts.first.contains('=')) {
      fields['lotcode'] = parts.removeAt(0).trim();
    }
    for (final part in parts) {
      final separator = part.indexOf('=');
      if (separator <= 0) continue;
      fields[part.substring(0, separator).trim().toLowerCase()] =
          part.substring(separator + 1).trim();
    }
    if (reason != null) fields['reason'] = reason.group(1)!.trim();
  }

  final result = lotInspectionResultLabel(fields['result']);
  final lotStatus = (fields['lotstatus'] ?? fields['status'] ?? '')
      .split('->')
      .map(_lotStatusLabel)
      .nonNulls
      .join(' → ');
  return [
    if (fields['lotcode'] case final code? when code.isNotEmpty) 'Mã lô: $code',
    if (result != null) 'Kết quả: $result',
    for (final entry in _quantityLabels.entries)
      if (int.tryParse(fields[entry.key] ?? '') case final count?)
        '${entry.value}: $count con',
    if (lotStatus.isNotEmpty) 'Trạng thái lô: $lotStatus',
    if (fields['reason'] case final reason? when reason.isNotEmpty)
      'Lý do: $reason',
  ];
}
