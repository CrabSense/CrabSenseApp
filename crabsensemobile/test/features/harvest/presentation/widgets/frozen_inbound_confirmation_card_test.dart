import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:crabsensemobile/core/di/injection.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/harvest_app_bar.dart';
import 'package:crabsensemobile/core/network/api_client.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/harvest_inbound_confirmation_card.dart';
import 'package:crabsensemobile/features/harvest/presentation/widgets/inbound_transaction_detail.dart';

class _InboundApi extends Fake implements ApiClient {
  _InboundApi({
    this.voucherUnavailable = false,
    this.paged = false,
    this.rejected = false,
    this.managed = false,
  });

  final bool voucherUnavailable;
  final bool paged;
  final bool rejected;
  final bool managed;
  final posted = <Map>[];

  @override
  Future<Response<T>> post<T>(
    String path, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    posted.add(data as Map);
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      data:
          {
                'success': true,
                'data': ifManagedPlacement(data['preparePlacement'] == true),
              }
              as T,
    );
  }

  Map<String, dynamic> ifManagedPlacement(bool prepare) => prepare
      ? {
          'placement': [
            {
              'binId': 'bin',
              'location': 'Tủ A · A1',
              'crabCode': 'CRAB-TEST-01',
              'grade': 'XL',
            },
          ],
        }
      : {'id': 'inbound', 'status': 'PendingApproval'};

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    if (path == '/harvest-vouchers/voucher' && voucherUnavailable) {
      throw DioException(
        requestOptions: RequestOptions(path: path),
        type: DioExceptionType.connectionError,
      );
    }
    final data = switch (path) {
      '/frozen-cabinets' => {
        'cabinets': [
          if (managed)
            {
              'id': 'cabinet',
              'active': true,
              'bins': [
                {'id': 'bin', 'active': true},
              ],
            },
        ],
        'stock': [],
      },
      '/frozen-storage-transactions/inbound' => {
        'id': 'inbound',
        'farmingAreaId': 'area',
        'harvestVoucherId': 'voucher',
        'type': 'Inbound',
        'status': 'Completed',
        'transactionCode': 'IN-TEST',
        'requestedQuantity': 1,
        'requestedWeightKg': 0.123,
        'actualQuantity': 1,
        'actualWeightKg': 0.123,
      },
      '/harvest-vouchers/voucher' => {
        'id': 'voucher',
        'farmingAreaId': 'area',
        'voucherCode': 'HAR-TEST',
        'lines': [
          {
            'crabCode': 'CRAB-TEST-01',
            'weightGram': 123,
            'barcodeValue': 'FC-TEST-01',
          },
        ],
      },
      '/harvest-vouchers' when paged =>
        queryParameters?['page'] == 1
            ? [
                for (var i = 0; i < 20; i++)
                  {
                    'id': 'new-$i',
                    'farmingAreaId': 'area',
                    'status': 'Completed',
                    'voucherCode': 'HAR-NEW-$i',
                    'totalQuantity': 1,
                  },
              ]
            : [
                {
                  'id': 'old',
                  'farmingAreaId': 'area',
                  'status': 'Completed',
                  'voucherCode': 'HAR-OLD',
                  'totalQuantity': 2,
                },
              ],
      '/harvest-vouchers' => [
        {
          'id': 'voucher',
          'farmingAreaId': 'area',
          'voucherCode': 'HAR-TEST',
          'status': 'Completed',
          'totalQuantity': 1,
          'totalWeightKg': 0.123,
        },
      ],
      '/frozen-lots' => [
        {
          'id': 'lot',
          'farmingAreaId': 'area',
          'lotCode': 'FZM-202612-TEST-LONG-CODE',
          'isOpenForInbound': true,
        },
      ],
      '/frozen-storage-transactions' => [
        if (rejected)
          {
            'id': 'inbound-rejected',
            'farmingAreaId': 'area',
            'harvestVoucherId': 'voucher',
            'type': 'Inbound',
            'status': 'Rejected',
            'rejectionReason': 'Sai tủ',
          },
        if (paged)
          {
            'id': 'inbound',
            'farmingAreaId': 'area',
            'harvestVoucherId': 'old',
            'type': 'Inbound',
            'status': 'Completed',
            'performedAt': '2026-12-28T18:00:00Z',
          },
      ],
      '/frozen-lots/lot/crab-items' => [
        {
          'id': 'item',
          'harvestVoucherCode': 'HAR-TEST',
          'crabCode': 'CRAB-TEST-01',
          'stockState': 'PendingInbound',
          'weightGram': 123,
          'barcodeValue': 'FC-TEST-01',
        },
      ],
      _ => throw StateError('Unexpected GET $path'),
    };
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      data: {'success': true, 'data': data} as T,
    );
  }
}

void main() {
  testWidgets('Staff phải giữ ngăn trước khi gửi phiếu nhập', (tester) async {
    final api = _InboundApi(managed: true);
    sl.registerSingleton<ApiClient>(api);
    addTearDown(() => sl.unregister<ApiClient>());
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HarvestInboundConfirmationCard(areaId: 'area'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('HAR-TEST · 1 cua'));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(FilledButton, 'Gửi yêu cầu nhập kho');
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.tap(find.text('Phân ngăn và giữ chỗ'));
    await tester.pumpAndSettle();
    expect(find.text('Tủ A · A1'), findsOneWidget);
    expect(tester.widget<FilledButton>(send).onPressed, isNotNull);
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(api.posted.first['preparePlacement'], true);
    expect(api.posted.last.containsKey('softshellStorageLocation'), false);
    expect(api.posted, hasLength(2));
  });

  testWidgets('phiếu bị từ chối hiển thị lý do và cho gửi lại', (tester) async {
    sl.registerSingleton<ApiClient>(_InboundApi(rejected: true));
    addTearDown(() => sl.unregister<ApiClient>());
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: HarvestInboundConfirmationCard(areaId: 'area'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Đã từ chối'), findsOneWidget);
    expect(find.textContaining('Chưa gửi yêu cầu'), findsNothing);
    await tester.tap(find.text('HAR-TEST · 1 cua'));
    await tester.pumpAndSettle();
    expect(find.text('Lý do từ chối: Sai tủ'), findsOneWidget);
    expect(find.text('Vui lòng nhập lại phiếu.'), findsOneWidget);
    expect(find.text('Danh sách phiếu'), findsNothing);
    final resend = find.widgetWithText(
      FilledButton,
      'Gửi lại yêu cầu nhập kho',
    );
    expect(tester.widget<FilledButton>(resend).onPressed, isNull);
    expect(find.text('Chưa có ngăn đông đang hoạt động'), findsOneWidget);
  });

  testWidgets('tìm được phiếu đã nhập ở trang API tiếp theo', (tester) async {
    sl.registerSingleton<ApiClient>(_InboundApi(paged: true));
    addTearDown(() => sl.unregister<ApiClient>());
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            appBar: buildHarvestAppBar(context, title: 'Xác nhận nhập kho'),
            body: const SingleChildScrollView(
              child: HarvestInboundConfirmationCard(areaId: 'area'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('HAR-OLD · 2 cua'), findsNothing);
    await tester.enterText(find.byType(TextFormField), 'har-old');
    await tester.pumpAndSettle();
    expect(find.text('Không có phiếu phù hợp.'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Đã nhập kho'));
    await tester.pumpAndSettle();
    expect(find.text('Lọc ngày nhập kho'), findsOneWidget);
    expect(find.text('HAR-OLD · 2 cua'), findsOneWidget);
    expect(find.text('HAR-NEW-0 · 1 cua'), findsNothing);
    await tester.tap(find.text('HAR-OLD · 2 cua'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('HAR-OLD · 2 cua'), findsOneWidget);
    expect(find.text('har-old'), findsOneWidget);

    await tester.tap(find.text('HAR-OLD · 2 cua'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xem phiếu nhập kho'));
    await tester.pumpAndSettle();
    expect(find.text('Chi tiết phiếu nhập kho'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('HAR-OLD · 2 cua'), findsOneWidget);
    expect(find.text('Lọc ngày nhập kho'), findsOneWidget);
  });

  for (final voucherUnavailable in [false, true]) {
    testWidgets(
      'inbound details retain the summary (voucher unavailable: $voucherUnavailable)',
      (tester) async {
        sl.registerSingleton<ApiClient>(
          _InboundApi(voucherUnavailable: voucherUnavailable),
        );
        addTearDown(() => sl.unregister<ApiClient>());
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: InboundTransactionDetail(id: 'inbound', areaId: 'area'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('IN-TEST'), findsOneWidget);
        expect(find.text('Thực nhập: 1 cua · 0.123 kg'), findsOneWidget);
        if (voucherUnavailable) {
          expect(find.text('Không tải được danh sách cua'), findsOneWidget);
          expect(find.text('Thử lại'), findsOneWidget);
        } else {
          expect(find.text('Phiếu thu hoạch: HAR-TEST'), findsOneWidget);
          expect(find.text('CRAB-TEST-01'), findsOneWidget);
        }
        expect(find.textContaining('FC-TEST-01'), findsNothing);
      },
    );
  }

  testWidgets('staff sees each pending crab without its barcode', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 580));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    sl.registerSingleton<ApiClient>(_InboundApi());
    addTearDown(() => sl.unregister<ApiClient>());
    final capture = GlobalKey();
    final output = Platform.environment['CRABSENSE_MOBILE_CAPTURE'];
    if (output != null) {
      final loader = FontLoader('PreviewFont')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                Platform.environment['CRABSENSE_CAPTURE_FONT']!,
              ).readAsBytesSync(),
            ),
          ),
        );
      await tester.runAsync(loader.load);
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                Platform.environment['CRABSENSE_CAPTURE_ICONS']!,
              ).readAsBytesSync(),
            ),
          ),
        );
      await tester.runAsync(icons.load);
    }
    await tester.pumpWidget(
      RepaintBoundary(
        key: capture,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            fontFamily: output == null ? null : 'PreviewFont',
            colorSchemeSeed: const Color(0xFF087F68),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              appBar: buildHarvestAppBar(
                context,
                title: 'Xác nhận nhập kho đông lạnh',
              ),
              body: const SingleChildScrollView(
                child: HarvestInboundConfirmationCard(areaId: 'area'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    await tester.tap(find.text('HAR-TEST · 1 cua'));
    await tester.pumpAndSettle();
    expect(find.text('Lô cấp đông tháng 12/2026'), findsWidgets);
    expect(find.textContaining('FZM-202612-TEST-LONG-CODE'), findsNothing);
    await tester.tap(find.text('Xem 1 cua chờ nhập'));
    await tester.pumpAndSettle();
    expect(find.text('CRAB-TEST-01'), findsOneWidget);
    expect(find.textContaining('FC-TEST-01'), findsNothing);
    if (output != null) {
      await tester.runAsync(() async {
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        image.dispose();
        File(output).writeAsBytesSync(png.buffer.asUint8List());
      });
    }
  });
}
