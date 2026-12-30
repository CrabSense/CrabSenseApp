import 'package:flutter/material.dart';

import '../theme/dashboard_theme.dart';

const kLotCyan = Color(0xFF06B6D4);
const kLotBlue = Color(0xFF2495E8);
const kLotCoral = Color(0xFFE07A5F);
const kLotTeal = Color(0xFF0D9488);
const kLotAmber = Color(0xFFF5B700);
const kLotSlate = Color(0xFF94A3B8);

enum CrabLotWorkflowStatus {
  pending,

  // Progress stages derived by the lot API.
  inspecting,
  pendingStocking,
  pendingAssignment,
  waitingStocking,
  rejected,

  allocating,
  pendingApproval,
  completed,
  cancelled,

  // UI-only fallback for unavailable or unsupported status.
  unknown,
}

enum CrabLotDateRange { all, last7, last30, thisMonth }

enum CrabLotSort { newest, oldest, qtyHigh, qtyLow, progress }

enum CrabLotProgressBand { all, full, mid, low, none }

extension CrabLotWorkflowStatusX on CrabLotWorkflowStatus {
  String get api => switch (this) {
        CrabLotWorkflowStatus.pending => 'PendingInspection',
        CrabLotWorkflowStatus.inspecting => 'Inspecting',
        CrabLotWorkflowStatus.pendingStocking => 'PendingStocking',
        CrabLotWorkflowStatus.allocating => 'Allocating',
        CrabLotWorkflowStatus.pendingAssignment => 'PENDING_ASSIGNMENT',
        CrabLotWorkflowStatus.waitingStocking => 'PENDING_STOCKING',
        CrabLotWorkflowStatus.rejected => 'REJECTED',
        CrabLotWorkflowStatus.pendingApproval => 'PendingApproval',
        CrabLotWorkflowStatus.completed => 'Completed',
        CrabLotWorkflowStatus.cancelled => 'Cancelled',
        CrabLotWorkflowStatus.unknown => 'Unknown',
      };

  String get label => switch (this) {
        CrabLotWorkflowStatus.pending => 'Chờ kiểm tra',
        CrabLotWorkflowStatus.inspecting => 'Đang kiểm tra',
        CrabLotWorkflowStatus.pendingStocking => 'Chờ phân bổ',
        CrabLotWorkflowStatus.pendingAssignment => 'Chờ phân công',
        CrabLotWorkflowStatus.waitingStocking => 'Chờ thả cua',
        CrabLotWorkflowStatus.rejected => 'Không tiếp nhận',
        CrabLotWorkflowStatus.allocating => 'Đang thả cua',
        CrabLotWorkflowStatus.pendingApproval => 'Chờ phê duyệt',
        CrabLotWorkflowStatus.completed => 'Đã hoàn tất',
        CrabLotWorkflowStatus.cancelled => 'Đã hủy',
        CrabLotWorkflowStatus.unknown => 'Không xác định',
      };

  List<CrabLotWorkflowStatus> get detailProgressSteps => [
        CrabLotWorkflowStatus.pending,
        if (this == CrabLotWorkflowStatus.inspecting)
          CrabLotWorkflowStatus.inspecting,
        if (this == CrabLotWorkflowStatus.cancelled ||
            this == CrabLotWorkflowStatus.rejected)
          this
        else ...[
          CrabLotWorkflowStatus.pendingStocking,
          CrabLotWorkflowStatus.pendingAssignment,
          CrabLotWorkflowStatus.waitingStocking,
          CrabLotWorkflowStatus.allocating,
          if (this == CrabLotWorkflowStatus.pendingApproval)
            CrabLotWorkflowStatus.pendingApproval,
          CrabLotWorkflowStatus.completed,
        ],
      ];

  Color get color => switch (this) {
        CrabLotWorkflowStatus.pending => kLotAmber,
        CrabLotWorkflowStatus.inspecting => kLotCyan,
        CrabLotWorkflowStatus.pendingStocking ||
        CrabLotWorkflowStatus.pendingAssignment ||
        CrabLotWorkflowStatus.waitingStocking => kLotAmber,
        CrabLotWorkflowStatus.rejected => DashboardColors.risk,
        CrabLotWorkflowStatus.allocating => kLotBlue,
        CrabLotWorkflowStatus.pendingApproval => kLotTeal,
        CrabLotWorkflowStatus.completed => DashboardColors.brandGreen,
        CrabLotWorkflowStatus.cancelled => DashboardColors.risk,
        CrabLotWorkflowStatus.unknown => kLotSlate,
      };

  bool get isCanonical =>
      this == CrabLotWorkflowStatus.pending ||
      this == CrabLotWorkflowStatus.allocating ||
      this == CrabLotWorkflowStatus.pendingApproval ||
      this == CrabLotWorkflowStatus.completed ||
      this == CrabLotWorkflowStatus.cancelled;

  bool get isFilterable =>
      (isCanonical && this != CrabLotWorkflowStatus.pendingApproval) ||
      this == CrabLotWorkflowStatus.inspecting ||
      this == CrabLotWorkflowStatus.pendingStocking ||
      this == CrabLotWorkflowStatus.pendingAssignment ||
      this == CrabLotWorkflowStatus.waitingStocking ||
      this == CrabLotWorkflowStatus.rejected;

  bool get isTerminal =>
      this == CrabLotWorkflowStatus.completed ||
      this == CrabLotWorkflowStatus.cancelled;

  // Legacy UI hint, not an authorization decision.
  bool get canAllocate =>
      this == CrabLotWorkflowStatus.pending ||
      this == CrabLotWorkflowStatus.allocating;

  // Temporary compatibility for existing action consumers.
  // Generic workflow status mutation is not authorized.
  bool get canCancel =>
      this == CrabLotWorkflowStatus.pending ||
      this == CrabLotWorkflowStatus.allocating;

  static CrabLotWorkflowStatus normalize(String? raw) {
    final key = (raw ?? '').trim().toLowerCase().replaceAll(' ', '');

    return switch (key) {
      'pendinginspection' || 'pending' || 'inspecting' || 'choxuly' || 'chờxửlý' =>
        CrabLotWorkflowStatus.pending,
      'pendingstocking' ||
      'allocating' ||
      'inprogress' ||
      'dangphanhop' ||
      'đangphânhộp' =>
        CrabLotWorkflowStatus.allocating,
      'pendingapproval' => CrabLotWorkflowStatus.pendingApproval,
      'completed' ||
      'done' ||
      'hoantat' ||
      'đãhoàntất' =>
        CrabLotWorkflowStatus.completed,
      'cancelled' ||
      'canceled' ||
      'dahuy' ||
      'đãhủy' =>
        CrabLotWorkflowStatus.cancelled,
      _ => CrabLotWorkflowStatus.unknown,
    };
  }

  // Preserve the existing call signature during STEP 02 migration.
  // Quantities never determine workflow status.
  static CrabLotWorkflowStatus resolve({
    required String raw,
    required int placed,
    required int quantity,
  }) {
    return normalize(raw);
  }
}

extension CrabLotSortX on CrabLotSort {
  String get label => switch (this) {
        CrabLotSort.newest => 'Ngày nhập gần nhất',
        CrabLotSort.oldest => 'Ngày nhập cũ nhất',
        CrabLotSort.qtyHigh => 'Số lượng cao → thấp',
        CrabLotSort.qtyLow => 'Số lượng thấp → cao',
        CrabLotSort.progress => 'Tỷ lệ phân hộp',
      };
}

extension CrabLotProgressBandX on CrabLotProgressBand {
  String get label => switch (this) {
        CrabLotProgressBand.all => 'Tất cả',
        CrabLotProgressBand.full => '100%',
        CrabLotProgressBand.mid => '50–99%',
        CrabLotProgressBand.low => '1–49%',
        CrabLotProgressBand.none => '0%',
      };

  bool matches(int percent) => switch (this) {
        CrabLotProgressBand.all => true,
        CrabLotProgressBand.full => percent >= 100,
        CrabLotProgressBand.mid => percent >= 50 && percent < 100,
        CrabLotProgressBand.low => percent >= 1 && percent < 50,
        CrabLotProgressBand.none => percent <= 0,
      };
}

extension CrabLotDateRangeX on CrabLotDateRange {
  String get label => switch (this) {
        CrabLotDateRange.all => 'Tất cả thời gian',
        CrabLotDateRange.last7 => '7 ngày qua',
        CrabLotDateRange.last30 => '30 ngày qua',
        CrabLotDateRange.thisMonth => 'Tháng này',
      };

  bool contains(DateTime date, DateTime now) {
    final d = DateTime(date.year, date.month, date.day);
    final today = DateTime(now.year, now.month, now.day);
    return switch (this) {
      CrabLotDateRange.all => true,
      CrabLotDateRange.last7 =>
        !d.isBefore(today.subtract(const Duration(days: 6))),
      CrabLotDateRange.last30 =>
        !d.isBefore(today.subtract(const Duration(days: 29))),
      CrabLotDateRange.thisMonth =>
        d.year == today.year && d.month == today.month,
    };
  }
}
