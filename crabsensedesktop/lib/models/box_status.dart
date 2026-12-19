import 'crab_icon_kind.dart';
import 'package:flutter/material.dart';

import '../theme/dashboard_theme.dart';

enum BoxStatus {
  normal,
  watch,
  molting,
  alert,
  deceased,
  empty;

  static const displayable = [normal, watch, molting, alert, empty];
}

extension BoxStatusX on BoxStatus {
  String get label => switch (this) {
        BoxStatus.normal => 'Bình thường',
        BoxStatus.watch => 'Cần theo dõi',
        BoxStatus.molting => 'Lột xác',
        BoxStatus.alert => 'Cảnh báo',
        BoxStatus.deceased => 'Hộp trống',
        BoxStatus.empty => 'Hộp trống',
      };

  String get shortLabel => switch (this) {
        BoxStatus.normal => 'BÌNH THƯỜNG',
        BoxStatus.watch => 'THEO DÕI',
        BoxStatus.molting => 'LỘT XÁC',
        BoxStatus.alert => 'CẢNH BÁO',
        BoxStatus.deceased => 'TRỐNG',
        BoxStatus.empty => 'TRỐNG',
      };

  /// Bản đồ: xanh bình thường, vàng theo dõi, đỏ cảnh báo, tím lột, xám trống.
  Color get color => switch (this) {
        BoxStatus.normal => DashboardColors.healthy,
        BoxStatus.watch => DashboardColors.monitoring,
        BoxStatus.molting => DashboardColors.moltPurple,
        BoxStatus.alert => DashboardColors.risk,
        BoxStatus.deceased => const Color(0xFF64748B),
        BoxStatus.empty => const Color(0xFF64748B),
      };

  String get emoji => switch (this) {
        BoxStatus.normal => '🟢',
        BoxStatus.watch => '🟡',
        BoxStatus.molting => '🟣',
        BoxStatus.alert => '🔴',
        BoxStatus.deceased => '⚪',
        BoxStatus.empty => '⚪',
      };

  // 2026-12-05 12:25 (+07): icon vẽ bằng code thay cho PNG do AI tạo.
  CrabIconKind get iconKind => switch (this) {
        BoxStatus.empty || BoxStatus.deceased => CrabIconKind.boxEmpty,
        BoxStatus.alert || BoxStatus.watch => CrabIconKind.crabWarning,
        BoxStatus.molting => CrabIconKind.crabMolting,
        BoxStatus.normal => CrabIconKind.crabNormal,
      };
}
