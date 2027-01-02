import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
// ignore: implementation_imports
import 'package:google_fonts/src/google_fonts_base.dart' as google_fonts;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import '../lib/models/auth_models.dart';
import '../lib/screens/harvest/frozen_dispatch_dialog.dart';
import '../lib/screens/harvest/frozen_lot_tools.dart';
import '../lib/screens/harvest/frozen_manager_tab.dart';
import '../lib/screens/harvest/harvest_sales_page.dart';
import '../lib/widgets/shared/mgmt_ui.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_sales_service.dart';
import '../lib/theme/dashboard_theme.dart';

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
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final previewFont = File(Platform.environment['DISPATCH_SCREENSHOT_FONT'] ??
      (Platform.isWindows
          ? 'C:/Windows/Fonts/segoeui.ttf'
          : '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'));
  setUp(() {
    dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080');
    google_fonts.assetManifest = const _PreviewFontManifest();
    final font = previewFont.existsSync()
        ? ByteData.sublistView(previewFont.readAsBytesSync())
        : ByteData(0);
    binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (message) async {
        final asset = const StringCodec().decodeMessage(message);
        return asset != null && asset.startsWith('BeVietnamPro-') ? font : null;
      },
    );
  });
  tearDown(() {
    binding.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', null);
    google_fonts.assetManifest = null;
  });

  testWidgets('Manager giao nhiều loại và size theo từng ngăn', (tester) async {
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
              {'id': 'staff-a', 'fullName': 'Staff A'}
            ],
          '/api/frozen-cabinets' => {
              'cabinets': [
                {'id': 'cabinet-a'}
              ],
              'stock': [
                {
                  'binId': 'bin-a',
                  'quantity': 6,
                  'firstStockedAt': '2026-11-30T18:00:00Z',
                  'lastStockedAt': '2026-12-10T03:00:00Z',
                  'binLabel': 'Tủ A · A1',
                  'lotId': 'lot-a',
                  'isSoftshell': true,
                  'grade': 'XL',
                  'available': 4
                },
                {
                  'binId': 'bin-b',
                  'quantity': 3,
                  'firstStockedAt': '2026-12-11T01:00:00Z',
                  'lastStockedAt': '2026-12-11T09:00:00Z',
                  'binLabel': 'Tủ A · A2',
                  'lotId': 'lot-a',
                  'isSoftshell': false,
                  'grade': 'L',
                  'available': 3
                },
              ],
            },
          _ => <Object>[],
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      })),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Builder(
      builder: (context) => TextButton(
          onPressed: () => showFrozenDispatches(context, service),
          child: const Text('Tạo phiếu')),
    )));
    await tester.tap(find.text('Tạo phiếu'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff A').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bin-a')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('dispatch-crab-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cả hai loại').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn ngăn xuất (0)'));
    await tester.pumpAndSettle();
    final binChoices = find.byType(CheckboxListTile);
    expect(binChoices, findsNWidgets(2));
    await tester.tap(binChoices.at(0));
    await tester.pumpAndSettle();
    await tester.ensureVisible(binChoices.at(1));
    await tester.tap(binChoices.at(1));
    await tester.pumpAndSettle();
    final binSelector = find.text('Chọn ngăn xuất (2)');
    await tester.ensureVisible(binSelector);
    await tester.tap(binSelector);
    await tester.pumpAndSettle();
    expect(find.text('Trong ngăn: 6 con · Đã giữ: 2 con · Có thể xuất: 4 con'), findsOneWidget);
    expect(find.text('Nhập kho: 01/12/2026 – 10/12/2026'), findsOneWidget);
    expect(find.text('Nhập kho: 11/12/2026'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('bin-a')));
    await tester.enterText(find.byKey(const ValueKey('bin-a')), '4');
    await tester.ensureVisible(find.byKey(const ValueKey('bin-b')));
    await tester.enterText(find.byKey(const ValueKey('bin-b')), '2');
    await tester.tap(find.text('Giao yêu cầu xuất'));
    await tester.pumpAndSettle();
    expect(submitted?['lines'], [
      {
        'frozenLotId': 'lot-a',
        'binId': 'bin-a',
        'isSoftshell': true,
        'grade': 'XL',
        'quantity': 4
      },
      {
        'frozenLotId': 'lot-a',
        'binId': 'bin-b',
        'isSoftshell': false,
        'grade': 'L',
        'quantity': 2
      },
    ]);
  });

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
          '/api/frozen-cabinets' => {'cabinets': [], 'stock': []},
          '/api/harvest-assignments/staff' => [
              {'id': 'staff-a', 'fullName': 'Staff A'},
            ],
          '/api/frozen-lots' => [
              {
                ...lot,
                'id': 'lot-b',
                'lotCode': 'FZM-11',
                'quantity': 50,
                'frozenDate': '2026-11-01',
                'expiryDate': '2027-05-01'
              },
              {
                ...lot,
                'lotCode': 'FZM-10',
                'quantity': 70,
                'frozenDate': '2026-10-01',
                'expiryDate': '2027-04-01'
              },
            ],
          _ => <Object>[],
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      })),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Builder(
          builder: (context) => TextButton(
                onPressed: () => showFrozenDispatches(context, service),
                child: const Text('Mở yêu cầu'),
              )),
    )));
    await tester.tap(find.text('Mở yêu cầu'));
    await tester.pumpAndSettle();
    await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Người xử lý'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff A').last);
    await tester.pumpAndSettle();
    final quantityFields =
        find.widgetWithText(TextFormField, 'Số lượng cần xuất');
    expect(quantityFields, findsOneWidget);
    expect(find.byKey(const ValueKey('lot-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('lot-b')), findsNothing);
    expect(find.textContaining('FZM-10'), findsNothing);
    expect(find.textContaining('FZM-11'), findsNothing);
    await tester.enterText(quantityFields.first, '70');
    await tester.tap(find.text('Chọn lô xuất (1)'));
    await tester.pumpAndSettle();
    final novemberCheckbox = find.widgetWithText(
        CheckboxListTile, 'Lô cấp đông tháng 11/2026 · Hạn 01/05/2027');
    await tester.tap(novemberCheckbox);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn lô xuất (2)'));
    await tester.pumpAndSettle();
    expect(quantityFields, findsNWidgets(2));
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

  testWidgets(
      'Theo dõi yêu cầu xuất tách riêng form tạo và mở chi tiết bên phải',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final boundary = GlobalKey();
    final screenshotFont = previewFont.existsSync() ? previewFont.path : null;
    if (screenshotFont != null) {
      await tester.runAsync(() async {
        final iconFont = Platform.environment['DISPATCH_ICON_FONT'];
        if (iconFont != null) {
          final icons = await File(iconFont).readAsBytes();
          await (FontLoader('MaterialIcons')
                ..addFont(Future.value(ByteData.sublistView(icons))))
              .load();
        }
        final bytes = await File(screenshotFont).readAsBytes();
        await (FontLoader('DispatchPreview')
              ..addFont(Future.value(ByteData.sublistView(bytes))))
            .load();
        for (final weight in FontWeight.values) {
          GoogleFonts.beVietnamPro(fontWeight: weight);
        }
        await GoogleFonts.pendingFonts();
      });
    }
    Map<String, dynamic>? reassignment;
    Map<String, dynamic>? cancellation;
    final service = HarvestSalesService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async {
        if (request.method == 'POST') {
          final payload = jsonDecode(request.body) as Map<String, dynamic>;
          switch (request.url.path) {
            case '/api/frozen-dispatches/dispatch-a/reassign':
              reassignment = payload;
            case '/api/frozen-dispatches/dispatch-a/cancel':
              cancellation = payload;
            default:
              fail('Yêu cầu POST ngoài kịch bản');
          }
          return http.Response('{"success":true}', 200);
        }
        final data = switch (request.url.path) {
          '/api/frozen-dispatches' => [
              {
                'id': 'dispatch-a',
                'isSoftshell': true,
                'status': cancellation == null ? 'Approved' : 'Cancelled',
                'staffId': reassignment == null ? 'staff-a' : 'staff-b',
                'staffName': reassignment == null ? 'Staff Dat2' : 'Staff Lan',
                if (cancellation != null)
                  'cancellationReason': cancellation!['reason'],
                'createdAt': '2026-12-26T07:32:00Z',
                'lines': [
                  {
                    'lotCode': 'FZM-2026-11',
                    'quantity': 2,
                    'weightKg': 0.4,
                    'wholeTypeGroup': true,
                    'items': [
                      {
                        'crabCode': 'CRAB-TEST-01',
                        'storageLocation': 'Tủ A · Ngăn 1'
                      },
                      {
                        'crabCode': 'CRAB-TEST-02',
                        'storageLocation': 'Tủ A · Ngăn 1'
                      },
                    ],
                  },
                  {
                    'lotCode': 'FZM-2026-12',
                    'quantity': 1,
                    'weightKg': 0.2,
                    'wholeTypeGroup': false,
                    'items': [
                      {
                        'crabCode': 'CRAB-TEST-03',
                        'storageLocation': 'Tủ B · Ngăn 2'
                      },
                    ],
                  },
                ],
              },
              {
                'id': 'dispatch-b',
                'isSoftshell': false,
                'status': 'Approved',
                'staffName': 'Staff Lan',
                'createdAt': '2026-12-26T06:10:00Z',
                'lines': [
                  {'quantity': 5}
                ],
              },
              {
                'id': 'dispatch-c',
                'isSoftshell': false,
                'status': 'Completed',
                'staffName': 'Staff Lan',
                'createdAt': '2026-12-25T07:30:00Z',
                'deliveredAt': '2026-12-25T08:30:00Z',
                'lines': [
                  {
                    'lotCode': 'FZM-202610-TEST',
                    'quantity': 3,
                    'weightKg': 0.6,
                  },
                  {
                    'lotCode': 'FZM-202611-TEST',
                    'quantity': 1,
                    'weightKg': 0.25,
                    'items': [
                      {
                        'crabCode': 'CRAB-RECEIPT',
                        'weightGram': 250,
                        'confirmationMethod': 'Manual',
                        'barcode': 'FC-RECEIPT-01'
                      }
                    ],
                  },
                ],
              },
            ],
          '/api/frozen-lots' => [
              {
                ...lot,
                'lotCode': 'FZM-202612-TEST-LONG-CODE',
                'frozenDate': '2026-12-01'
              },
            ],
          '/api/harvest-assignments/staff' => [
              {'id': 'staff-a', 'fullName': 'Staff Dat2'},
              {'id': 'staff-b', 'fullName': 'Staff Lan'},
            ],
          _ => <Object>[],
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      })),
    );
    addTearDown(service.dispose);
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: screenshotFont == null ? null : 'DispatchPreview',
          colorScheme: ColorScheme.fromSeed(seedColor: DashboardColors.brand),
          useMaterial3: true,
        ),
        home: Scaffold(body: FrozenManagerTab(service: service)),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Lô cấp đông'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Lô cấp đông tháng 12/2026'), findsOneWidget);
    expect(find.textContaining('FZM-202612-TEST-LONG-CODE'), findsNothing);
    expect(
        tester
            .widget<MgmtKpiCard>(
                find.widgetWithText(MgmtKpiCard, 'Yêu cầu xuất chờ giao'))
            .value,
        '2');
    await _captureDispatch(tester, boundary, 'chi-so-kho-dong.png');
    await tester.tap(find.widgetWithText(MgmtKpiCard, 'Yêu cầu xuất chờ giao'));
    await tester.pumpAndSettle();

    const detailKey = ValueKey('frozen-dispatch-detail');
    expect(find.byKey(detailKey), findsNothing);
    expect(find.text('Cua vỏ cứng · 4 con'), findsNothing);
    await tester.tap(find.text('Cua lột · 3 con'));
    await tester.pumpAndSettle();
    expect(find.byKey(detailKey), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(detailKey)).dx,
        greaterThan(tester.getTopLeft(find.text('Cua lột · 3 con')).dx));
    expect(find.text('Có thể xác nhận cả nhóm'), findsOneWidget);
    expect(find.text('Quét barcode từng con'), findsOneWidget);
    expect(find.text('CRAB-TEST-03 · Tủ B · Ngăn 2'), findsOneWidget);
    await _captureDispatch(tester, boundary, 'theo-doi-yeu-cau-xuat.png');

    await tester.tap(find.byTooltip('Đóng chi tiết'));
    await tester.pumpAndSettle();
    expect(find.byKey(detailKey), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Đã kết thúc'));
    await tester.pumpAndSettle();
    expect(find.text('Cua vỏ cứng · 4 con'), findsOneWidget);
    expect(find.text('Cua lột · 3 con'), findsNothing);
    await tester.tap(find.text('Cua vỏ cứng · 4 con'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CRAB-RECEIPT · Nhập thủ công'), findsOneWidget);
    await tester.tap(find.text('Xem phiếu xuất kho'));
    await tester.pumpAndSettle();
    expect(find.text('Tổng thực xuất: 4 con · 0.85 kg'), findsOneWidget);
    expect(find.text('3 con · 0.6 kg'), findsWidgets);
    expect(find.textContaining('CRAB-RECEIPT · 250 g'), findsOneWidget);
    expect(find.textContaining('FC-RECEIPT-01'), findsOneWidget);
    expect(find.text('Xuất PDF'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Đóng'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tạo yêu cầu xuất'));
    await tester.pumpAndSettle();
    final dialog = find.byType(AlertDialog);
    expect(
        find.descendant(of: dialog, matching: find.text('Số lượng cần xuất')),
        findsOneWidget);
    expect(
        find.descendant(
            of: dialog, matching: find.textContaining('Đã xuất kho')),
        findsNothing);
    expect(find.text('Chọn lô xuất (1)'), findsOneWidget);
    expect(find.descendant(of: dialog, matching: find.byType(CheckboxListTile)),
        findsNothing);
    await _captureDispatch(tester, boundary, 'tao-yeu-cau-xuat.png');
    await tester.tap(find.widgetWithText(TextButton, 'Đóng'));
    await tester.pumpAndSettle();
    expect(find.text('Cua vỏ cứng · 4 con'), findsOneWidget);
    await tester.tap(find.text('Cua vỏ cứng · 4 con'));
    await tester.pumpAndSettle();
    expect(find.text('Giao lại'), findsNothing);
    expect(find.text('Hủy yêu cầu'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Chờ giao'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cua lột · 3 con'));
    await tester.pumpAndSettle();
    await _captureDispatch(tester, boundary, 'hanh-dong-yeu-cau-xuat.png');

    await tester.tap(find.text('Giao lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Staff Dat2'), findsNothing);
    await tester.tap(find.text('Staff Lan').last);
    await tester.pumpAndSettle();
    await _captureDispatch(tester, boundary, 'giao-lai-yeu-cau-xuat.png');
    await tester.tap(find.text('Xác nhận giao lại'));
    await tester.pumpAndSettle();
    expect(reassignment, {'expectedStaffId': 'staff-a', 'staffId': 'staff-b'});
    expect(find.text('Người xử lý: Staff Lan'), findsOneWidget);
    expect(find.text('CRAB-TEST-03 · Tủ B · Ngăn 2'), findsOneWidget);

    await tester.tap(find.text('Hủy yêu cầu'));
    await tester.pumpAndSettle();
    final confirmCancel = find.widgetWithText(FilledButton, 'Xác nhận hủy');
    expect(tester.widget<FilledButton>(confirmCancel).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Lý do hủy'),
        'Khách dời lịch nhận hàng');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirmCancel).onPressed, isNull);
    await tester.tap(find.text('Tôi xác nhận hàng chưa rời kho'));
    await tester.pumpAndSettle();
    await _captureDispatch(tester, boundary, 'huy-yeu-cau-xuat.png');
    await tester.tap(confirmCancel);
    await tester.pumpAndSettle();
    expect(cancellation, {
      'expectedStaffId': 'staff-b',
      'reason': 'Khách dời lịch nhận hàng',
      'confirmedNotDispatched': true,
    });
    expect(find.widgetWithText(ChoiceChip, 'Đã kết thúc'), findsOneWidget);
    expect(find.text('Lý do hủy: Khách dời lịch nhận hàng'), findsOneWidget);
    expect(find.text('Giao lại'), findsNothing);
    expect(find.text('Hủy yêu cầu'), findsNothing);
    expect(tester.takeException(), isNull);
    final completedAt = DateTime.now().toUtc().toIso8601String();
    final harvestedService = HarvestSalesService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async {
        final data = switch (request.url.path) {
          '/api/harvest-vouchers' => [
              {
                'id': 'voucher-a',
                'voucherCode': 'HAR-TEST-01',
                'status': 'Completed',
                'farmingAreaId': 'area-a',
                'areaName': 'Khu A',
                'harvestDate': completedAt,
                'totalQuantity': 4,
                'totalWeightKg': 0.8,
                'performedByName': 'Staff A'
              },
              {
                'id': 'voucher-b',
                'voucherCode': 'HAR-TEST-02',
                'status': 'Completed',
                'farmingAreaId': 'area-a',
                'areaName': 'Khu A',
                'harvestDate': completedAt,
                'totalQuantity': 1,
                'totalWeightKg': 0.23,
                'performedByName': 'Staff B'
              },
            ],
          '/api/harvest-vouchers/overview' => <String, dynamic>{},
          '/api/frozen-lots' => [lot],
          '/api/frozen-lots/lot-a/crab-items' => [
              {
                'id': 'item-pending',
                'harvestVoucherCode': 'HAR-TEST-01',
                'stockState': 'PendingInbound'
              },
              {
                'id': 'item-stocked',
                'harvestVoucherCode': 'HAR-TEST-01',
                'stockState': 'Available'
              },
            ],
          _ => <Object>[],
        };
        return http.Response(jsonEncode({'success': true, 'data': data}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      })),
    );
    addTearDown(harvestedService.dispose);
    await harvestedService.reloadHarvests();
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: screenshotFont == null ? null : 'DispatchPreview',
          colorScheme: ColorScheme.fromSeed(seedColor: DashboardColors.brand),
        ),
        home: Scaffold(
            body: ListenableBuilder(
          listenable: harvestedService,
          builder: (_, __) => HarvestTab(service: harvestedService),
        )),
      ),
    ));
    await tester.pumpAndSettle();
    final pendingMetric = find.widgetWithText(MgmtKpiCard, 'Chờ nhập kho');
    expect(tester.widget<MgmtKpiCard>(pendingMetric).value, '1');
    expect(
        tester
            .widget<MgmtKpiCard>(
                find.widgetWithText(MgmtKpiCard, 'Cua đã thu hoạch'))
            .value,
        '5');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _captureDispatch(tester, boundary, 'chi-so-thu-hoach.png');
    await tester.tap(pendingMetric);
    await tester.pumpAndSettle();
    expect(find.text('HAR-TEST-01'), findsOneWidget);
    expect(find.text('HAR-TEST-02'), findsNothing);
    await tester.runAsync(() async {
      await GoogleFonts.pendingFonts();
    });
    await tester.pumpAndSettle();
  });

  testWidgets('Tổng tồn theo trại và lọc lô còn tồn', (tester) async {
    await tester.binding.setSurfaceSize(const Size(920, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final service = HarvestSalesService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async {
        final rows = request.url.path.endsWith('/frozen-lots')
            ? [
                {
                  ...lot,
                  'lotCode': 'Lô đang giữ',
                  'status': 'Reserved',
                  'expiryDate': '2027-06-01'
                },
                {
                  ...lot,
                  'id': 'expired',
                  'lotCode': 'Lô hết hạn',
                  'quantity': 3,
                  'weightKg': 0.173,
                  'status': 'Expired',
                  'expiryDate': '2026-06-01'
                },
                {
                  ...lot,
                  'id': 'empty',
                  'lotCode': 'Lô đã xuất',
                  'quantity': 0,
                  'weightKg': 0,
                  'status': 'Shipped'
                },
                {
                  ...lot,
                  'id': 'foreign',
                  'farmingAreaId': 'area-b',
                  'quantity': 10,
                  'weightKg': 9
                },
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

    expect(
        tester
            .widget<MgmtKpiCard>(find.widgetWithText(MgmtKpiCard, 'Lô còn tồn'))
            .value,
        '2');
    expect(
        tester
            .widget<MgmtKpiCard>(
                find.widgetWithText(MgmtKpiCard, 'Cua còn tồn'))
            .value,
        '5');
    expect(
        tester
            .widget<MgmtKpiCard>(
                find.widgetWithText(MgmtKpiCard, 'Khối lượng còn tồn'))
            .value,
        '0.423');
    await tester.tap(find.widgetWithText(MgmtKpiCard, 'Lô còn tồn'));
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
      return http.Response(
          jsonEncode({
            'success': true,
            'data': List.generate(
                length, (index) => {'id': '${pages.length}-$index'}),
          }),
          200);
    }));
    final lots =
        await api.fetchFrozenLots(session.token, farmingAreaId: farm.id);
    expect(pages, ['1', '2']);
    expect(lots, hasLength(101));
  });

  for (final type in ['Inbound', 'Outbound']) {
    testWidgets('Thông báo mở phiếu $type đúng ID dù đã hoàn tất',
        (tester) async {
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
              : request.url.path == '/api/frozen-storage-transactions'
                  ? [
                      for (final number in [42, 43])
                        {
                          'id': 'tx-$number',
                          'type': type,
                          'status': 'Completed',
                          'transactionCode': 'TX-$number',
                          'farmingAreaId': 'area-a',
                          'frozenLotId': 'lot-a',
                        },
                    ]
                  : <Object>[];
          return http.Response(
              jsonEncode({'success': true, 'data': data}), 200);
        })),
      );
      addTearDown(service.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: FrozenManagerTab(service: service, initialTargetId: 'tx-42')),
      ));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/frozen-storage-transactions/tx-42'));
      expect(paths, isNot(contains('/api/frozen-storage-transactions')));
      expect(find.textContaining('TX-42'), findsOneWidget);
      expect(
          tester
              .widget<ExpansionTile>(
                  find.widgetWithText(ExpansionTile, 'Chi tiết phiếu'))
              .initiallyExpanded,
          isTrue);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Tất cả phiếu'));
      await tester.pumpAndSettle();
      expect(paths, contains('/api/frozen-storage-transactions'));
      expect(find.textContaining('TX-42'), findsOneWidget);
      expect(find.textContaining('TX-43'), findsOneWidget);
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
    expect(created, (id: 'lot-a', lotCode: 'FZ-SERVER', capacityWarning: ''));
    expect(
      await service.loadFrozenLotBarcodePng(created.id, expectedArea: 'area-a'),
      png,
    );
    expect(requestCount, 2);
  });

  testWidgets(
      'create dialog blocks a second open lot and shows barcode on success',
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
            '{"success":true,"data":{"id":"lot-new","lotCode":"FZ-SERVER","capacityWarning":"Kho hết ngăn XL. Đã gửi thông báo cho Farm Admin."}}',
            201,
            headers: {'content-type': 'application/json; charset=utf-8'},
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
    expect(
        find.text('Cần chốt lô đang mở trước khi tạo lô mới.'), findsOneWidget);
    expect(find.text('Phiếu thu hoạch'), findsNothing);
    expect(find.text('Phân loại'), findsNothing);
    expect(find.text('Mã lô'), findsNothing);
    expect(find.text('Ngày cấp đông'), findsOneWidget);
    expect(find.text('Ngày hết hạn'), findsOneWidget);
    expect(
        find.textContaining(RegExp(r'^\d{2}/\d{2}/\d{4}$')), findsNWidgets(2));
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
    expect(
        find.text('Cần chốt lô đang mở trước khi tạo lô mới.'), findsNothing);
    expect(tester.widget<FilledButton>(create).onPressed, isNotNull);
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(refreshed, isTrue);
    expect(requests, [
      'POST /api/frozen-lots',
      'GET /api/frozen-lots/lot-new/barcode.png',
    ]);
    expect(find.text('Đã tạo lô cấp đông FZ-SERVER'), findsOneWidget);
    expect(find.text('Kho hết ngăn XL. Đã gửi thông báo cho Farm Admin.'), findsOneWidget);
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
        return http.Response(jsonEncode({'success': true, 'data': data}), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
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
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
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
        frozenDate: frozen,
        expiryDate: expiry,
        location: 'A1',
        capacityKg: 2.5);
  });

  test(
      'invalid dates, cross area, occupied lot deletion and invalid opening balance are rejected locally',
      () async {
    final client = CloudApiClient(client: MockClient((_) async {
      fail('Unexpected HTTP request');
    }));
    final service = HarvestSalesService(session: session, api: client);
    addTearDown(service.dispose);
    await expectLater(service.createFrozenLot(expectedArea: 'area-b'),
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

Future<void> _captureDispatch(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  final output = Platform.environment['DISPATCH_SCREENSHOT_DIR'];
  if (output == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$output/$name').writeAsBytes(png!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

class _PreviewFontManifest implements AssetManifest {
  const _PreviewFontManifest();

  @override
  List<String> listAssets() => const [
        'BeVietnamPro-Thin.ttf',
        'BeVietnamPro-ExtraLight.ttf',
        'BeVietnamPro-Light.ttf',
        'BeVietnamPro-Regular.ttf',
        'BeVietnamPro-Medium.ttf',
        'BeVietnamPro-SemiBold.ttf',
        'BeVietnamPro-Bold.ttf',
        'BeVietnamPro-ExtraBold.ttf',
        'BeVietnamPro-Black.ttf',
      ];

  @override
  List<AssetMetadata>? getAssetVariants(String key) => null;
}
