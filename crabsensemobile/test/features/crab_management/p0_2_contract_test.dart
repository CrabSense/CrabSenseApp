import 'package:crabsensemobile/features/crab_management/data/datasources/crab_management_remote_datasource.dart';
import 'package:crabsensemobile/features/crab_management/data/models/crab_management_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'health watch excludes terminal crabs and includes living problem/weak',
    () {
      final living = CrabRecord.fromJson({
        'status': 'Alive',
        'condition': 'Problem',
      });
      final weak = CrabRecord.fromJson({
        'status': 'Alive',
        'condition': 'Weak',
      });
      final lost = CrabRecord.fromJson({
        'status': 'Missing',
        'condition': 'Problem',
      });
      final dead = CrabRecord.fromJson({
        'status': 'Dead',
        'condition': 'Problem',
      });
      expect(living.needsHealthWatch, isTrue);
      expect(lost.needsHealthWatch, isFalse);
      expect(dead.needsHealthWatch, isFalse);
      expect(CrabKpiSummary.fromList([living, weak, lost, dead]).monitoring, 2);
      expect(const CrabFilterState(quickHealthWatch: true).isEmpty, isFalse);
      expect(
        const CrabFilterState(
          quickHealthWatch: true,
        ).copyWith(quickHealthWatch: false).isEmpty,
        isTrue,
      );
    },
  );
  test('Missing is distinct from mortality and non-actionable', () {
    final record = CrabRecord.fromJson({'status': 'Missing'});
    expect(record.lifecycleStatus, CrabLifecycleStatus.missing);
    expect(record.canRecordOperations, isFalse);
    final kpi = CrabKpiSummary.fromList([record]);
    expect(kpi.missing, 1);
    expect(kpi.dead, 0);
  });
  test('Crab status field takes precedence over generic status aliases', () {
    final record = CrabRecord.fromJson({
      'crabStatus': 'Harvested',
      'status': 'Alive',
    });
    expect(record.lifecycleStatus, CrabLifecycleStatus.harvested);
  });
  test('BE flat crab DTO maps scope and measures', () {
    final crab = CrabRecord.fromJson({
      'id': 'c',
      'code': 'CRAB-1',
      'farmingAreaId': 'a',
      'farmingRowId': 'r',
      'areaName': 'A',
      'boxId': 'b',
      'crabLotId': 'lot',
      'lotCode': 'LOT-1',
      'carapaceWidthMm': 92,
      'carapaceLengthMm': 74,
      'status': 'Alive',
      'condition': 'Normal',
      'stockedAt': '2026-11-24T00:00:00Z',
    });
    expect(crab.code, 'CRAB-1');
    expect(crab.location.farmAreaId, 'a');
    expect(crab.location.rowId, 'r');
    expect(crab.batch.id, 'lot');
    expect(crab.shellWidthMm, 92);
    expect(crab.shellLengthMm, 74);
    expect(crab.lifecycleStatus, CrabLifecycleStatus.growing);
    expect(crab.canRecordOperations, isTrue);
  });
  test('Crab condition does not override lifecycle status', () {
    expect(
      CrabRecord.lifecycleFromBackend({
        'status': 'Alive',
        'condition': 'softshell',
      }),
      CrabLifecycleStatus.growing,
    );
    expect(
      CrabRecord.lifecycleFromBackend({'status': 'Molting'}),
      CrabLifecycleStatus.molting,
    );
    for (final status in [
      'Dead',
      'Sold',
      'Harvested',
      'Missing',
      'Quarantined',
      'invalid',
    ]) {
      expect(
        CrabRecord.fromJson({'status': status}).canRecordOperations,
        isFalse,
      );
    }
  });
  test('mortality uses canonical cause and preserves unsupported reason', () {
    final at = DateTime.utc(2026, 11, 24);
    final payload = CrabManagementRemoteDataSourceImpl.mortalityPayload(
      'c',
      at,
      DeathReason.moltFailure,
      'observed',
    );
    expect(payload['crabId'], 'c');
    expect(payload['cause'], 7);
    expect(payload['mortalityDate'], at.toIso8601String());
    expect(payload['notes'], contains('Lột xác thất bại'));
    expect(payload['notes'], contains('observed'));
    expect(payload.containsKey('lifecycleStatus'), isFalse);
  });
}
