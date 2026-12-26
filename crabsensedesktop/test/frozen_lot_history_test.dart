import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/screens/harvest/frozen_lot_tools.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_sales_service.dart';

void main() {
  for (final hasAdjustmentCrabs in [true, false]) {
    testWidgets(
        'inventory movement shows its crabs (adjustment has detail: $hasAdjustmentCrabs)',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1100, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080');
      const farm = FarmSummary(id: 'area', code: 'A', name: 'Khu kiểm thử');
      const session = AuthSession(
        token: 'test',
        user: AuthUser(
            id: 'manager',
            email: '',
            displayName: 'Manager',
            role: UserRoles.farmManager),
        farms: [farm],
        selectedFarm: farm,
        isOrgAdmin: false,
      );
      final service = HarvestSalesService(
        session: session,
        api: CloudApiClient(client: MockClient((request) async {
          final data = switch (request.url.path) {
            '/api/frozen-lots/lot/crab-items' => [
                {
                  'id': 'item',
                  'crabCode': 'CRAB-TEST-01',
                  'barcodeValue': 'FC-TEST-01',
                  'stockState': 'Available',
                  'weightGram': 123,
                  'harvestVoucherCode': 'HAR-TEST',
                },
                {
                  'id': 'other-item',
                  'crabCode': 'CRAB-OTHER',
                  'stockState': 'Available',
                  'weightGram': 123,
                  'harvestVoucherCode': 'HAR-OTHER',
                },
              ],
            '/api/harvest-vouchers/voucher-1' => {
                'id': 'voucher-1',
                'farmingAreaId': 'area',
                'voucherCode': 'HAR-TEST',
              },
            '/api/frozen-inventory-adjustments' => [
                {
                  'farmingAreaId': 'area',
                  'frozenLotId': 'lot',
                  'frozenStorageTransactionId': 'inbound-1',
                  'quantityDelta': 1,
                  'weightDeltaKg': 0.123,
                  'quantityBefore': 1,
                  'quantityAfter': 2,
                  'weightBeforeKg': 0.18,
                  'weightAfterKg': 0.303,
                  'createdAt': '2026-12-19T07:30:00Z',
                  if (hasAdjustmentCrabs)
                    'crabs': [
                      {
                        'crabCode': 'CRAB-TEST-01',
                        'weightGram': 123,
                        'harvestVoucherCode': 'HAR-TEST'
                      }
                    ],
                },
              ],
            _ => throw StateError('Unexpected GET ${request.url.path}'),
          };
          return http.Response(
              jsonEncode({'success': true, 'data': data}), 200);
        })),
      );
      addTearDown(service.dispose);
      final capture = GlobalKey();
      final output = Platform.environment['CRABSENSE_DESKTOP_CAPTURE'];
      if (output != null) {
        final loader = FontLoader('PreviewFont')
          ..addFont(Future.value(ByteData.sublistView(
              File(Platform.environment['CRABSENSE_CAPTURE_FONT']!)
                  .readAsBytesSync())));
        await tester.runAsync(loader.load);
        final icons = FontLoader('MaterialIcons')
          ..addFont(Future.value(ByteData.sublistView(
              File(Platform.environment['CRABSENSE_CAPTURE_ICONS']!)
                  .readAsBytesSync())));
        await tester.runAsync(icons.load);
      }
      await tester.pumpWidget(RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
              fontFamily: output == null ? null : 'PreviewFont',
              colorSchemeSeed: const Color(0xFF087F68)),
          home: Scaffold(
            body: FrozenLotCard(
              service: service,
              hasTransactions: true,
              transactions: const [
                {
                  'id': 'inbound-1',
                  'transactionCode': 'IN-TEST-01',
                  'harvestVoucherId': 'voucher-1',
                  'type': 'Inbound',
                  'status': 'Completed',
                  'createdAt': '2026-12-19T07:29:40Z',
                  'approvedAt': '2026-12-19T07:30:00Z',
                  'performedAt': '2026-12-19T07:30:00Z',
                  'actualQuantity': 1,
                  'actualWeightKg': 0.123,
                },
              ],
              onChanged: () {},
              lot: const {
                'id': 'lot',
                'farmingAreaId': 'area',
                'lotCode': 'FZ-TEST-01',
                'quantity': 2,
                'weightKg': 0.303,
                'status': 'Available',
                'storageLocation': 'Kho kiểm thử',
                'frozenDate': '2026-12-10',
                'expiryDate': '2027-12-10',
                'capacityKg': 10
              },
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Lịch sử lô'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Tất cả'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Biến động tồn'), findsNothing);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Nhập kho'));
      await tester.pumpAndSettle();
      expect(find.byType(ExpansionTile), findsOneWidget);
      await tester.tap(find.text('Nhập kho · +1 cua'));
      await tester.pumpAndSettle();
      expect(find.text('CRAB-TEST-01'), findsOneWidget);
      expect(find.text('123 g · Phiếu HAR-TEST'), findsOneWidget);
      expect(find.text('CRAB-OTHER'), findsNothing);
      expect(find.textContaining('Gửi phiếu:'), findsOneWidget);
      expect(find.textContaining('Duyệt phiếu:'), findsOneWidget);
      expect(find.textContaining('Ghi nhận vào sổ kho:'), findsOneWidget);
      expect(find.textContaining('FC-TEST-01'), findsNothing);
      expect(find.text('Barcode (1)'), findsNothing);
      expect(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.text('Xem barcode')),
          findsOneWidget);
      if (output != null) {
        await tester.runAsync(() async {
          final boundary = capture.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: 1.5);
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          image.dispose();
          File(output).writeAsBytesSync(png.buffer.asUint8List());
        });
      }
    });
  }
}
