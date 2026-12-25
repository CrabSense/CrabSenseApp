import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/models/auth_models.dart';
import '../lib/screens/harvest/frozen_dispatch_dialog.dart';
import '../lib/screens/harvest/frozen_lot_tools.dart';
import '../lib/screens/harvest/frozen_manager_tab.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_sales_service.dart';

void main() {
  const farm = FarmSummary(id: 'area-a', code: 'A', name: 'A');
  const session = AuthSession(
      token: 'test',
      user: AuthUser(
          id: 'manager',
          email: '',
          displayName: 'Manager',
          role: UserRoles.farmManager),
      farms: [farm],
      selectedFarm: farm,
      isOrgAdmin: false);
  final frozen = DateTime(2026, 11, 24);
  final expiry = DateTime(2027, 1, 24);
  final lot = <String, dynamic>{
    'id': 'lot-a',
    'farmingAreaId': 'area-a',
    'quantity': 2,
    'weightKg': 0.25,
    'status': 'Available'
  };
  setUp(
      () => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));

  testWidgets('Manager giao 100 cua lột từ hai lô', (tester) async {
    Map<String, dynamic>? submitted;
    final service = HarvestSalesService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async {
        if (request.method == 'POST') {
          expect(request.url.path, '/api/frozen-dispatches');
          submitted = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response('{"success":true}', 200);
        }
        final data = switch (request.url.path) {
          '/api/harvest-assignments/staff' => [
              {'id': 'staff-a', 'fullName': 'Staff A'},
            ],
          '/api/frozen-lots' => [
              {...lot, 'lotCode': 'FZM-10', 'quantity': 70},
              {...lot, 'id': 'lot-b', 'lotCode': 'FZM-11', 'quantity': 50},
            ],
          _ => <Object>[],
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200);
      })),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Builder(builder: (context) => TextButton(
        onPressed: () => showFrozenDispatches(context, service),
        child: const Text('Mở yêu cầu'),
      )),
    )));
    await tester.tap(find.text('Mở yêu cầu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff A').last);
    await tester.pumpAndSettle();
    final quantityFields = find.widgetWithText(TextFormField, 'Số lượng cần xuất');
    expect(quantityFields, findsNWidgets(2));
    expect(find.textContaining('FZM-10'), findsNothing);
    expect(find.textContaining('FZM-11'), findsNothing);
    await tester.enterText(quantityFields.at(0), '70');
    await tester.enterText(quantityFields.at(1), '30');
    await tester.tap(find.text('Giao yêu cầu xuất'));
    await tester.pumpAndSettle();
    expect(submitted, {
      'farmingAreaId': 'area-a',
      'staffId': 'staff-a',
      'isSoftshell': true,
      'lines': [
        {'frozenLotId': 'lot-a', 'quantity': 70},
        {'frozenLotId': 'lot-b', 'quantity': 30},
      ],
    });
  });

  testWidgets('Tổng tồn theo trại và lọc lô còn tồn', (tester) async {
    await tester.binding.setSurfaceSize(const Size(920, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = HarvestSalesService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async {
        final rows = request.url.path.endsWith('/frozen-lots')
            ? [
                {...lot, 'lotCode': 'Lô đang giữ', 'status': 'Reserved',
                  'expiryDate': '2027-06-01'},
                {...lot, 'id': 'expired', 'lotCode': 'Lô hết hạn',
                  'quantity': 3, 'weightKg': 0.173, 'status': 'Expired',
                  'expiryDate': '2026-06-01'},
                {...lot, 'id': 'empty', 'lotCode': 'Lô đã xuất',
                  'quantity': 0, 'weightKg': 0, 'status': 'Shipped'},
                {...lot, 'id': 'foreign', 'farmingAreaId': 'area-b',
                  'quantity': 10, 'weightKg': 9},
              ]
            : <Object>[];
        return http.Response(jsonEncode({'success': true, 'data': rows}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      })),
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FrozenManagerTab(service: service)),
    ));
    await tester.pumpAndSettle();

    expect(find.text('2 lô'), findsOneWidget);
    expect(find.text('5 con'), findsOneWidget);
    expect(find.text('0.423 kg'), findsOneWidget);
    await tester.tap(find.text('Lô còn tồn'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('expired')), findsOneWidget);
    expect(find.byKey(const ValueKey('lot-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('empty')), findsNothing);
    expect(find.byKey(const ValueKey('foreign')), findsNothing);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('expired'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('lot-a'))).dy),
    );

    await tester.tap(find.text('Chỉ lô còn tồn'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('empty')), findsOneWidget);
  });

  test('Tải đủ các trang lô của trại', () async {
    final pages = <String>[];
    final api = CloudApiClient(client: MockClient((request) async {
      final query = request.url.queryParameters;
      expect(query['farmingAreaId'], farm.id);
      expect(query['pageSize'], '100');
      pages.add(query['page']!);
      final length = pages.length == 1 ? 100 : 1;
      return http.Response(jsonEncode({
        'success': true,
        'data': List.generate(length, (index) => {'id': '${pages.length}-$index'}),
      }), 200);
    }));
    final lots = await api.fetchFrozenLots(session.token, farmingAreaId: farm.id);
    expect(pages, ['1', '2']);
    expect(lots, hasLength(101));
  });

  for (final type in ['Inbound', 'Outbound']) {
    testWidgets('Thông báo mở phiếu $type đúng ID dù đã hoàn tất', (tester) async {
      final paths = <String>[];
      final service = HarvestSalesService(
        session: session,
        api: CloudApiClient(client: MockClient((request) async {
          paths.add(request.url.path);
          final Object data = request.url.path.endsWith('/tx-42')
              ? {
                  'id': 'tx-42',
                  'type': type,
                  'status': 'Completed',
                  'transactionCode': 'TX-42',
                  'farmingAreaId': 'area-a',
                  'frozenLotId': 'lot-a',
                }
              : <Object>[];
          return http.Response(jsonEncode({'success': true, 'data': data}), 200);
        })),
      );
      addTearDown(service.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: FrozenManagerTab(service: service, initialTargetId: 'tx-42')),
      ));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/frozen-storage-transactions/tx-42'));
      expect(paths, isNot(contains('/api/frozen-storage-transactions')));
      expect(find.textContaining('TX-42'), findsOneWidget);
      expect(tester.widget<ExpansionTile>(find.widgetWithText(ExpansionTile, 'Chi tiết phiếu'))
          .initiallyExpanded, isTrue);
    });
  }

  test('new lot sends only permitted fields and uses server lot code',
      () async {
    var requestCount = 0;
    final png = [137, 80, 78, 71, 13, 10, 26, 10];
    final client = CloudApiClient(
      client: MockClient((request) async {
        requestCount++;
        if (requestCount == 1) {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/frozen-lots');
          expect(request.headers['authorization'], 'Bearer test');
          final body = jsonDecode(request.body) as Map;
          expect(body, {
            'farmingAreaId': 'area-a',
            'storageLocation': 'Tủ 2',
            'isOpenForInbound': true,
          });
          return http.Response(
            '{"success":true,"data":{"id":"lot-a","lotCode":"FZ-SERVER"}}',
            201,
          );
        }
        expect(request.method, 'GET');
        expect(request.url.path, '/api/frozen-lots/lot-a/barcode.png');
        expect(request.headers['authorization'], 'Bearer test');
        expect(request.headers['x-farm-id'], 'area-a');
        return http.Response.bytes(
          png,
          200,
          headers: {'content-type': 'image/png'},
        );
      }),
    );
    final service = HarvestSalesService(session: session, api: client);
    addTearDown(service.dispose);
    final created = await service.createFrozenLot(
      expectedArea: 'area-a',
      location: ' Tủ 2 ',
    );
    expect(created, (id: 'lot-a', lotCode: 'FZ-SERVER'));
    expect(
      await service.loadFrozenLotBarcodePng(created.id, expectedArea: 'area-a'),
      png,
    );
    expect(requestCount, 2);
  });

  testWidgets('create dialog blocks a second open lot and shows barcode on success',
      (tester) async {
    final requests = <String>[];
    var hasOpenLot = true;
    var refreshed = false;
    // PNG hợp lệ để kiểm tra hộp thoại tải và hiển thị ảnh trả về.
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAAAAADRSSBWAAAAC0lEQVR4nGNg+A8AAQIBAEK+vGgAAAAASUVORK5CYII=',
    );
    final service = HarvestSalesService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        if (request.method == 'POST') {
          expect(jsonDecode(request.body), {
            'farmingAreaId': 'area-a',
            'storageLocation': null,
            'isOpenForInbound': true,
          });
          return http.Response(
            '{"success":true,"data":{"id":"lot-new","lotCode":"FZ-SERVER"}}',
            201,
          );
        }
        return http.Response.bytes(png, 200,
            headers: {'content-type': 'image/png'});
      })),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return TextButton(
            onPressed: () => createFrozenLotDialog(
              context,
              service,
              openLot: hasOpenLot ? {'lotCode': 'FZ-OPEN'} : null,
              onChanged: () => refreshed = true,
            ),
            child: const Text('Mở hộp thoại'),
          );
        }),
      ),
    ));
    await tester.tap(find.text('Mở hộp thoại'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.text('Cần chốt lô đang mở trước khi tạo lô mới.'), findsOneWidget);
    expect(find.text('Phiếu thu hoạch'), findsNothing);
    expect(find.text('Phân loại'), findsNothing);
    expect(find.text('Mã lô'), findsNothing);
    expect(find.text('Ngày cấp đông'), findsOneWidget);
    expect(find.text('Ngày hết hạn'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d{2}/\d{2}/\d{4}$')), findsNWidgets(2));
    expect(find.text('Số lượng ban đầu'), findsNothing);
    expect(find.text('Khối lượng ban đầu'), findsNothing);
    expect(find.text('0 con'), findsNothing);
    expect(find.text('0 kg'), findsNothing);
    expect(requests, isEmpty);
    final create = find.widgetWithText(FilledButton, 'Tạo lô');
    expect(tester.widget<FilledButton>(create).onPressed, isNull);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();

    hasOpenLot = false;
    await tester.tap(find.text('Mở hộp thoại'));
    await tester.pumpAndSettle();
    expect(find.text('Cần chốt lô đang mở trước khi tạo lô mới.'), findsNothing);
    expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(refreshed, isTrue);
    expect(requests, [
      'POST /api/frozen-lots',
      'GET /api/frozen-lots/lot-new/barcode.png',
    ]);
    expect(find.text('Đã tạo lô cấp đông FZ-SERVER'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Lưu ảnh'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expired outbound keeps its cancellation reason after a conflict',
      (tester) async {
    var cancelled = false;
    var cancelAttempts = 0;
    var lotReads = 0;
    var transactionReads = 0;
    final service = HarvestSalesService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async {
        final path = request.url.path;
        final Object? data;
        switch (path) {
          case '/api/frozen-lots':
            lotReads++;
            data = [
              {
                ...lot,
                'lotCode': 'FZ-TEST',
                'status': 'Expired',
              },
            ];
            break;
          case '/api/frozen-storage-transactions':
            transactionReads++;
            data = [
              {
                'id': 'out',
                'frozenLotId': 'lot-a',
                'farmingAreaId': farm.id,
                'transactionCode': 'OUT-TEST',
                'type': 'Outbound',
                'status': cancelled ? 'Cancelled' : 'Approved',
              },
              {
                'id': 'in',
                'frozenLotId': 'lot-a',
                'farmingAreaId': farm.id,
                'transactionCode': 'IN-TEST',
                'type': 'Inbound',
                'status': 'PendingApproval',
              },
            ];
            break;
          case '/api/frozen-opening-balances':
          case '/api/frozen-lots/lot-a/crab-items':
            data = [];
            break;
          case '/api/frozen-storage-transactions/out':
            data = {
              'id': 'out',
              'frozenLotId': 'lot-a',
              'farmingAreaId': farm.id,
              'transactionCode': 'OUT-TEST',
              'type': 'Outbound',
              'status': 'Approved',
            };
            break;
          case '/api/frozen-storage-transactions/out/cancel':
            expect(request.method, 'POST');
            expect(request.headers['x-farm-id'], farm.id);
            expect(jsonDecode(request.body), {
              'reason': 'Lập lại phiếu',
              'confirmedNotDispatched': true,
            });
            expect(cancelled, isFalse);
            if (++cancelAttempts == 1) {
              return http.Response(
                  '{"success":false,"message":"Phiếu vừa thay đổi."}', 409,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }
            cancelled = true;
            data = null;
            break;
          default:
            fail('Unexpected request: ${request.method} $path');
        }
        return http.Response(jsonEncode({'success': true, 'data': data}), 200);
      })),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: FrozenManagerTab(service: service)),
    ));
    await tester.pumpAndSettle();
    final approve = find.widgetWithText(FilledButton, 'Duyệt');
    expect(tester.widget<FilledButton>(approve).onPressed, isNull);
    await tester.tap(find.text('Tất cả phiếu'));
    await tester.pumpAndSettle();

    final cancel = find.widgetWithText(OutlinedButton, 'Hủy phiếu xuất');
    expect(cancel, findsOneWidget);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Xác nhận hủy');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '  Lập lại phiếu  ');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(cancelled, isFalse);
    expect(find.text('Chưa thể xử lý phiếu'), findsOneWidget);
    expect(find.text('  Lập lại phiếu  '), findsOneWidget);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.text('Tải lại phiếu'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(cancelled, isTrue);
    expect(lotReads, 3);
    expect(transactionReads, 3);
    expect(cancel, findsNothing);
    expect(find.textContaining('OUT-TEST · Đã hủy'), findsOneWidget);
  });

  test('editing metadata preserves existing stock and status', () async {
    final client = CloudApiClient(client: MockClient((request) async {
      expect(request.method, 'PUT');
      expect(request.url.path, '/api/frozen-lots/lot-a');
      final body = jsonDecode(request.body) as Map;
      expect(body['quantity'], 2);
      expect(body['weightKg'], 0.25);
      expect(body['status'], 'Available');
      expect(body['storageLocation'], 'A1');
      expect(body['capacityKg'], 2.5);
      expect(body.containsKey('grade'), isFalse);
      return http.Response('{"success":true}', 200);
    }));
    final service = HarvestSalesService(session: session, api: client);
    addTearDown(service.dispose);
    await service.editFrozenLot(lot,
        frozenDate: frozen, expiryDate: expiry, location: 'A1', capacityKg: 2.5);
  });

  test(
      'invalid dates, cross area, occupied lot deletion and invalid opening balance are rejected locally',
      () async {
    final client = CloudApiClient(client: MockClient((_) async {
      fail('Unexpected HTTP request');
    }));
    final service = HarvestSalesService(session: session, api: client);
    addTearDown(service.dispose);
    await expectLater(
        service.createFrozenLot(expectedArea: 'area-b'),
        throwsA(isA<CloudApiException>()));
    await expectLater(
        service.editFrozenLot(lot, frozenDate: expiry, expiryDate: frozen),
        throwsA(isA<CloudApiException>()));
    await expectLater(
        service.editFrozenLot({...lot, 'farmingAreaId': 'area-b'},
            frozenDate: frozen, expiryDate: expiry),
        throwsA(isA<CloudApiException>()));
    await expectLater(
        service.deleteFrozenLot(lot), throwsA(isA<CloudApiException>()));
    await expectLater(
        service.reconcileFrozenLot(lot, ['item', 'item'], 'audit'),
        throwsA(isA<CloudApiException>()));
    await expectLater(
        service.verifyFrozenOpeningBalance({
          'id': 'balance-a',
          'farmingAreaId': 'area-a',
          'verificationStatus': 'Pending',
          'recordedQuantityDelta': 1,
          'recordedWeightDeltaKg': 0.1,
          'actualCurrentQuantity': 2,
          'actualCurrentWeightKg': 0.25,
        }, 3, 0.5, 'audit'),
        throwsA(isA<CloudApiException>()));
  });

  test(
      'verified opening balance sends correct request without adjusting inventory',
      () async {
    final client = CloudApiClient(client: MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/frozen-opening-balances/balance-a/verify');
      final body = jsonDecode(request.body) as Map;
      expect(body['openingQuantity'], 1);
      expect(body['openingWeightKg'], 0.15);
      expect(body['reason'], 'verified ledger');
      return http.Response('{"success":true}', 200);
    }));
    final service = HarvestSalesService(session: session, api: client);
    addTearDown(service.dispose);
    await service.verifyFrozenOpeningBalance({
      'id': 'balance-a',
      'farmingAreaId': 'area-a',
      'verificationStatus': 'Pending',
      'recordedQuantityDelta': 1,
      'recordedWeightDeltaKg': 0.1,
      'actualCurrentQuantity': 2,
      'actualCurrentWeightKg': 0.25,
    }, 1, 0.15, 'verified ledger');
  });

  test('barcode image is fetched with authorization and returned as PNG bytes',
      () async {
    final png = [137, 80, 78, 71, 13, 10, 26, 10];
    final client = CloudApiClient(client: MockClient((request) async {
      expect(request.method, 'GET');
      expect(
        request.url.path,
        '/api/frozen-lots/crab-items/barcode/CRAB-001/image.png',
      );
      expect(request.headers['authorization'], 'Bearer test');
      return http.Response.bytes(
        png,
        200,
        headers: {'content-type': 'image/png'},
      );
    }));
    final service = HarvestSalesService(session: session, api: client);
    addTearDown(service.dispose);

    expect(await service.loadFrozenBarcodePng('CRAB-001'), png);
  });

  test('barcode image errors are surfaced to the caller', () async {
    final client = CloudApiClient(client: MockClient((_) async {
      return http.Response(
        '{"message":"Barcode không tồn tại."}',
        404,
        headers: {'content-type': 'application/json'},
      );
    }));
    final service = HarvestSalesService(session: session, api: client);
    addTearDown(service.dispose);

    await expectLater(
      service.loadFrozenBarcodePng('missing'),
      throwsA(
        isA<CloudApiException>()
            .having((error) => error.statusCode, 'statusCode', 404),
      ),
    );
  });
}
