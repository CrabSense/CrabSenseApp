import 'package:crabsensemobile/core/di/injection.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/frozen_outbound_card.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _OutboundApi extends Fake implements ApiClient {
  bool completed = false;
  int executions = 0;

  Map<String, Object> get _transaction => {
    'id': 'transaction',
    'frozenLotId': 'lot',
    'farmingAreaId': 'area',
    'transactionCode': 'OUT-001',
    'type': 'Outbound',
    'status': completed ? 'Completed' : 'Approved',
    'requestedQuantity': 2,
    'requestedWeightKg': 0.5,
  };

  Map<String, Object> get _lot => {
    'id': 'lot',
    'lotCode': 'FZ-KHU-D-TEST',
    'farmingAreaId': 'area',
    'status': completed ? 'Shipped' : 'Reserved',
    'quantity': completed ? 0 : 2,
    'weightKg': completed ? 0 : 0.5,
  };

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final payload = switch (path) {
      '/frozen-storage-transactions' => [_transaction],
      '/frozen-storage-transactions/transaction' => _transaction,
      '/frozen-lots' => [_lot],
      '/frozen-lots/lot' => _lot,
      '/frozen-lots/lot/crab-items' => <Map<String, Object>>[],
      _ => throw StateError('Unexpected GET $path'),
    };
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      data: {'success': true, 'data': payload} as T,
    );
  }

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    expect(path, '/frozen-storage-transactions/transaction/execute');
    expect(data, containsPair('actualQuantity', 2));
    expect(data, containsPair('actualWeightKg', 0.5));
    executions++;
    completed = true;
    throw DioException(
      requestOptions: RequestOptions(path: path),
      type: DioExceptionType.receiveTimeout,
    );
  }
}

void main() {
  testWidgets('checks the server before retrying an uncertain dispatch', (
    tester,
  ) async {
    final api = _OutboundApi();
    sl.registerSingleton<ApiClient>(api);
    addTearDown(() => sl.unregister<ApiClient>());

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FrozenOutboundCard(
            areaId: 'area',
            initialTargetId: 'transaction',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Xác nhận giao');
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: confirm),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chưa xác định trạng thái phiếu'), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.text('Kiểm tra trạng thái'));
    await tester.pumpAndSettle();

    expect(find.text('OUT-001 · Đã giao'), findsOneWidget);
    expect(confirm, findsNothing);
    expect(api.executions, 1);
  });

  testWidgets('shows shipped lot and zero stock in outbound history', (
    tester,
  ) async {
    sl.registerSingleton<ApiClient>(_OutboundApi()..completed = true);
    addTearDown(() => sl.unregister<ApiClient>());
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: FrozenOutboundCard(areaId: 'area')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Lịch sử xuất kho'), findsOneWidget);
    expect(
      find.textContaining('Đã xuất hết · Tồn còn: 0 cua · 0 kg'),
      findsOneWidget,
    );
    expect(find.textContaining('Lô khác'), findsNothing);
  });
}
