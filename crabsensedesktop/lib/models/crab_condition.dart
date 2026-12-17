import 'crab_icon_kind.dart';
import 'package:flutter/material.dart';

import 'box_status.dart';

/// Preserve raw lifecycle stages separately from the five display states.
enum CrabCondition {
  empty,
  normal,
  premolt,
  molting,
  softshell,
  problem,
  weak,
}

extension CrabConditionX on CrabCondition {
  BoxStatus get displayStatus => switch (this) {
        CrabCondition.empty => BoxStatus.empty,
        CrabCondition.normal => BoxStatus.normal,
        CrabCondition.weak => BoxStatus.watch,
        CrabCondition.problem => BoxStatus.alert,
        CrabCondition.premolt ||
        CrabCondition.molting ||
        CrabCondition.softshell =>
          BoxStatus.molting,
      };

  String get label => displayStatus.label;
  String get emoji => displayStatus.emoji;
  CrabIconKind get iconKind => displayStatus.iconKind;
  Color get color => displayStatus.color;

  static CrabCondition parse({
    String? condition,
    String? moltingStage,
    String? crabStatus,
    required bool hasCrab,
  }) {
    if (!hasCrab) return CrabCondition.empty;
    String normalize(String? raw) => (raw ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('_', '')
        .replaceAll('-', '');
    final keys = {normalize(condition), normalize(crabStatus)};
    if (keys.any(const {
      'empty',
      'dead',
      'deceased',
      'harvested',
      'sold',
      'escaped'
    }.contains)) {
      return CrabCondition.empty;
    }
    if (keys.any(const {
      'problem',
      'alert',
      'attention',
      'critical',
      'danger',
      'disease',
      'atrisk',
      'stress',
      'missing',
      'quarantined',
      'pendingdeath'
    }.contains)) {
      return CrabCondition.problem;
    }
    if (keys
        .any(const {'weak', 'watch', 'monitoring', 'needswatch'}.contains)) {
      return CrabCondition.weak;
    }
    if (keys.any(const {'softshell', 'soft', 'postmolt', 'post'}.contains))
      return CrabCondition.softshell;
    if (keys.contains('molting') || keys.contains('molt'))
      return CrabCondition.molting;
    if (keys.contains('premolt') || keys.contains('pre'))
      return CrabCondition.premolt;

    final stage = (moltingStage ?? '')
        .trim()
        .toLowerCase()
        .replaceAll('_', '')
        .replaceAll('-', '');
    return switch (stage) {
      'premolt' || 'pre' => CrabCondition.premolt,
      'molting' || 'molt' => CrabCondition.molting,
      'softshell' || 'soft' || 'postmolt' || 'post' => CrabCondition.softshell,
      _ => CrabCondition.normal,
    };
  }
}

enum BoxOccupancyFilter { all, occupied, empty, alert }

extension BoxOccupancyFilterX on BoxOccupancyFilter {
  String get label => switch (this) {
        BoxOccupancyFilter.all => 'Tất cả',
        BoxOccupancyFilter.occupied => 'Có cua',
        BoxOccupancyFilter.empty => 'Trống',
        BoxOccupancyFilter.alert => 'Có cảnh báo',
      };
}

enum CrabConditionFilter { all, normal, molting, problem, weak }

extension CrabConditionFilterX on CrabConditionFilter {
  String get label => condition?.label ?? 'Tất cả cua';

  CrabCondition? get condition => switch (this) {
        CrabConditionFilter.all => null,
        CrabConditionFilter.normal => CrabCondition.normal,
        CrabConditionFilter.molting => CrabCondition.molting,
        CrabConditionFilter.problem => CrabCondition.problem,
        CrabConditionFilter.weak => CrabCondition.weak,
      };
}
