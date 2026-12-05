import 'package:crabsensemobile/features/box/domain/lot_registration_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final lot = <String, dynamic>{
    'farmingAreaIds': ['a'],
    'status': 'Pending',
    'quantity': 5,
    'placedCount': 3,
    'deadOnArrival': 1,
  };

  test('only linked open lots with remaining capacity are selectable', () {
    expect(canRegisterInLot(lot, 'a'), isTrue);
    expect(canRegisterInLot(lot, 'b'), isFalse);
    expect(canRegisterInLot(lot, ''), isFalse);

    expect(canRegisterInLot({...lot, 'placedCount': 4}, 'a'), isFalse);

    expect(canRegisterInLot({...lot, 'closedAt': '2026-11-25'}, 'a'), isFalse);

    for (final status in [
      'Cancelled',
      'Canceled',
      'Closed',
      'Completed',
      'Done',
      'PendingApproval',
      'Inspecting',
      'Unknown',
      '',
    ]) {
      expect(
        canRegisterInLot({...lot, 'status': status}, 'a'),
        isFalse,
        reason: 'Unsupported registration state: $status',
      );
    }

    expect(canRegisterInLot({...lot, 'status': 'Allocating'}, 'a'), isTrue);

    expect(canRegisterInLot({...lot, 'status': ' InProgress '}, 'a'), isTrue);

    expect(canRegisterInLot({...lot, 'placedCount': -1}, 'a'), isFalse);
  });

  test(
    'partial scope does not infer global remaining capacity from masked counts',
    () {
      final partial = {
        ...lot,
        'isPartialScope': true,
        'workflowStatus': null,
        'quantity': 3,
        'remainingQuantity': null,
      };

      expect(canRegisterInLot(partial, 'a'), isTrue);
      expect(canRegisterInLot(partial, 'b'), isFalse);

      for (final status in [
        'Closed',
        'Cancelled',
        'Completed',
        'PendingApproval',
        'Unknown',
      ]) {
        expect(canRegisterInLot({...partial, 'status': status}, 'a'), isFalse);
      }

      expect(
        canRegisterInLot({...partial, 'closedAt': '2026-11-25'}, 'a'),
        isFalse,
      );
    },
  );

  test(
    'canonical workflow and server remaining quantity override legacy counts',
    () {
      final canonical = {
        ...lot,
        'workflowStatus': 'Allocating',
        'placedCount': 5,
        'registrationTargetQuantity': 8,
        'registeredQuantity': 5,
        'remainingQuantity': 3,
      };

      expect(canRegisterInLot(canonical, 'a'), isTrue);

      for (final status in [
        'PendingApproval',
        'Completed',
        'Cancelled',
        'Unknown',
        null,
      ]) {
        expect(
          canRegisterInLot({...canonical, 'workflowStatus': status}, 'a'),
          isFalse,
        );
      }

      for (final remaining in [0, -1, null, '3', 1.5]) {
        expect(
          canRegisterInLot({...canonical, 'remainingQuantity': remaining}, 'a'),
          isFalse,
        );
      }

      final incomplete = {...canonical}..remove('remainingQuantity');

      expect(canRegisterInLot(incomplete, 'a'), isFalse);
    },
  );
}
