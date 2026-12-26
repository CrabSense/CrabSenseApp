import 'package:crabsensemobile/core/di/injection.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/frozen_dispatch_card.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _DispatchApi extends Fake implements ApiClient {
  _DispatchApi(this.includePartial, {this.cancelled = false});
  final bool includePartial;
  final bool cancelled;
  bool completed = false;

  @override
  Future<Response<T>> get<T>(String path, {
    Map<String, dynamic>? queryParameters, Options? options,
  }) async {
    expect(queryParameters, {'farmingAreaId': 'area'});
    return Response<T>(requestOptions: RequestOptions(path: path), data: {
      'data': [
        {
          'id': 'request', 'isSoftshell': true,
          'status': cancelled ? 'Cancelled' : (completed ? 'Completed' : 'Approved'),
          if (cancelled) 'cancellationReason': 'Khách dời lịch',
          'lines': [
            {
              'transactionId': 'whole', 'lotCode': 'FZM-10',
              'quantity': 1, 'weightKg': .2, 'wholeTypeGroup': true,
              'items': [{'crabCode': 'CRAB-01', 'barcode': 'FC-01'}],
            },
            if (includePartial) {
              'transactionId': 'partial', 'lotCode': 'FZM-11',
              'quantity': 1, 'weightKg': .2, 'wholeTypeGroup': false,
              'items': [{'crabCode': 'CRAB-02', 'barcode': 'FC-02'}],
            },
          ],
        },
      ],
    } as T);
  }

  @override
  Future<Response<T>> post<T>(String path, {
    Object? data, Map<String, dynamic>? queryParameters, Options? options,
  }) async {
    expect(path, '/frozen-dispatches/request/confirm');
    expect(data, {
      'lines': [{'transactionId': 'whole', 'groupChecked': true, 'barcodes': <String>[]}],
    });
    completed = true;
    return Response<T>(requestOptions: RequestOptions(path: path));
  }
}

void main() {
  testWidgets('Yêu cầu đã hủy chỉ xem, không quét hoặc xác nhận', (tester) async {
    sl.registerSingleton<ApiClient>(_DispatchApi(false, cancelled: true));
    addTearDown(() => sl.unregister<ApiClient>());
    await tester.pumpWidget(const MaterialApp(home: Scaffold(
      body: FrozenDispatchCard(areaId: 'area', targetId: 'request'),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Đã hủy'), findsOneWidget);
    await tester.tap(find.text('Xuất cua lột'));
    await tester.pumpAndSettle();
    expect(find.text('Khách dời lịch'), findsOneWidget);
    expect(find.text('Xác nhận đã giao'), findsNothing);
    expect(find.text('Quét barcode từng con'), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
  });

  for (final partial in [false, true]) {
    testWidgets('Xác nhận cả nhóm, dòng xuất lẻ cần quét: $partial', (tester) async {
      final api = _DispatchApi(partial);
      sl.registerSingleton<ApiClient>(api);
      addTearDown(() => sl.unregister<ApiClient>());
      await tester.pumpWidget(const MaterialApp(home: Scaffold(
        body: FrozenDispatchCard(areaId: 'area', targetId: 'request'),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xuất cua lột'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CheckboxListTile));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Xác nhận đã giao');
      await tester.ensureVisible(confirm);
      expect(tester.widget<FilledButton>(confirm).onPressed != null, !partial);
      if (partial) {
        expect(find.text('Quét barcode từng con'), findsOneWidget);
      } else {
        await tester.tap(confirm);
        await tester.pumpAndSettle();
        expect(find.text('Đã xuất kho'), findsOneWidget);
      }
    });
  }
}
