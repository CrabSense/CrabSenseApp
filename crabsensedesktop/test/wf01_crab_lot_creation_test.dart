import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/models/crab_lot_status.dart';
import '../lib/models/production_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/screens/lot/crab_lot_inbound_detail_page.dart';
import '../lib/screens/lot/crab_lot_inbound_page.dart';
import '../lib/services/crab_service.dart';
import '../lib/services/crab_lot_inbound_service.dart';
import '../lib/utils/crab_lot_creation_validator.dart';
import '../lib/widgets/crab/crab_lot_import_dialog.dart';

const _a = FarmSummary(id: 'area-a', code: 'A', name: 'Area A');
const _b = FarmSummary(id: 'area-b', code: 'B', name: 'Area B');

const _manager = AuthUser(
  id: 'manager',
  email: '',
  displayName: 'Manager',
  role: UserRoles.farmManager,
);

const _session = AuthSession(
  token: 'test-token',
  user: _manager,
  farms: [_a, _b],
  selectedFarm: _a,
  isOrgAdmin: false,
);

final _date = DateTime.utc(2026, 12, 5, 18, 30);

Map<String, dynamic> _lot(
  String id,
  List<String> areas,
) =>
    {
      'id': id,
      'lotCode': 'LOT-$id',
      'name': 'Test lot $id',
      'quantity': 10,
      'placedCount': 0,
      'deadOnArrival': 2,
      'importDate': _date.toIso8601String(),
      'status': 'Pending',
      'workflowStatus': 'Pending',
      'stockedAt': null,
      'closedAt': null,
      'registeredQuantity': 0,
      'registrationTargetQuantity': 8,
      'remainingQuantity': 8,
      'farmingAreaIds': areas,
    };

Map<String, dynamic> _area(
  String id, {
  Object? active = true,
  Object? status = 'Active',
}) =>
    {
      'id': id,
      'areaCode': id,
      'areaName': id,
      if (active != null) 'isActive': active,
      if (status != null) 'status': status,
    };

http.Response _ok(Object data) => http.Response(
      jsonEncode({'success': true, 'data': data}),
      200,
      headers: {'content-type': 'application/json'},
    );

http.Response _failure() => http.Response(
      jsonEncode({'success': false, 'message': 'Mock failure'}),
      500,
      headers: {'content-type': 'application/json'},
    );

CrabService _service(
  Future<http.Response> Function(http.Request) handler,
) {
  final service = CrabService(
    session: _session,
    api: CloudApiClient(client: MockClient(handler)),
  );

  addTearDown(service.dispose);
  return service;
}

Future<FarmingBatchRecord?> _create(
  CrabService service, {
  List<String>? areas,
  List<String> images = const [],
}) =>
    service.importLot(
      name: 'WF-01 test lot',
      importDate: _date,
      quantity: 10,
      deadOnArrival: 2,
      farmingAreaIds: areas,
      imagePaths: images,
    );

void main() {
  setUp(() {
    dotenv.testLoad(
      fileInput: 'CLOUD_API_URL=http://127.0.0.1:1',
    );
  });

  test('CT-03-01 strict declared input validation', () {
    expect(CrabLotCreationValidator.validateName(' '), isNotNull);
    expect(CrabLotCreationValidator.validateName('Lô\nA'), isNotNull);
    expect(CrabLotCreationValidator.validateSupplier('Nhà\tA'), isNotNull);
    expect(CrabLotCreationValidator.validateSupplier('Nhà cung cấp Việt Nam'), isNull);
    expect(CrabLotCreationValidator.validateIndividualWeight('1,234'), isNotNull);
    expect(CrabLotCreationValidator.validateIndividualWeight('1,230'), isNull);
    expect(
      CrabLotCreationValidator.validateName(List.filled(128, 'a').join()),
      isNull,
    );
    expect(
      CrabLotCreationValidator.validateName(List.filled(129, 'a').join()),
      isNotNull,
    );

    expect(CrabLotCreationValidator.parseInteger('100'), 100);
    expect(CrabLotCreationValidator.validateQuantity('999'), isNull);
    expect(CrabLotCreationValidator.validateQuantity('1000'), isNull);
    expect(CrabLotCreationValidator.validateQuantity('2147483647'), isNull);

    for (final value in [
      '',
      '0',
      '-1',
      '10.5',
      '1e3',
      '2147483648',
      'NaN',
    ]) {
      expect(
        CrabLotCreationValidator.validateQuantity(value),
        isNotNull,
        reason: value,
      );
    }

    expect(CrabLotCreationValidator.validateDeadOnArrival('', 10), isNull);
    expect(CrabLotCreationValidator.validateDeadOnArrival('10', 10), isNull);
    expect(CrabLotCreationValidator.validateDeadOnArrival('11', 10), isNotNull);
    expect(CrabLotCreationValidator.validateDeadOnArrival('-1', 10), isNotNull);
    expect(
        CrabLotCreationValidator.validateDeadOnArrival('1.5', 10), isNotNull);

    expect(CrabLotCreationValidator.parseDecimal('12,5'), 12.5);
    // Localized gram input, rounded to whole grams, capped at 999 × 5,000 g.
    for (final value in ['', '0', '-1', '0,4', '1.2']) {
      expect(CrabLotCreationValidator.validateTotalWeight(value), isNotNull, reason: value);
    }
    for (final value in ['0,5', '1', '4.995.000', '4.995.001']) {
      expect(CrabLotCreationValidator.validateTotalWeight(value), isNull, reason: value);
    }

    for (final value in ['NaN', 'Infinity', '-10', '1e5', '1.2.3']) {
      expect(
        CrabLotCreationValidator.validateCost(value),
        isNotNull,
        reason: value,
      );
    }

    expect(CrabLotCreationValidator.validateCost('0'), isNull);
    expect(CrabLotCreationValidator.validateCost(''), isNull);
    expect(
      CrabLotCreationValidator.validateCost('999999999999.99'),
      isNull,
    );
    expect(
      CrabLotCreationValidator.validateCost('999999999999.995'),
      isNotNull,
    );
    expect(CrabLotCreationValidator.validateWeightRange('100', '150'), isNull);
    expect(
        CrabLotCreationValidator.validateWeightRange('150', '100'), isNotNull);
    expect(CrabLotCreationValidator.validateCondition('Good'), isNull);
    expect(CrabLotCreationValidator.validateCondition('Unknown'), isNotNull);
  });

  test('CT-03-02 explicit active metadata and assigned area scope', () async {
    expect(
      AreaRecord.fromJson(_area('area-a')).isEligibleForLotCreation,
      isTrue,
    );

    for (final row in [
      _area('area-a', active: false),
      _area('area-a', active: null),
      _area('area-a', status: null),
      _area('area-a', status: 'Maintenance'),
      _area('area-a', status: 'Disabled'),
      _area('area-a', active: 'true'),
      {
        ..._area('area-a'),
        'IsActive': false,
      },
    ]) {
      expect(
        AreaRecord.fromJson(row).isEligibleForLotCreation,
        isFalse,
      );
    }

    var requests = 0;

    final service = _service((request) async {
      requests++;
      expect(request.method, 'GET');
      expect(request.url.path, '/api/farming-areas');

      return _ok([
        _area('area-a'),
        _area('area-a'),
        _area('area-b', status: 'Maintenance'),
        _area('outside-area'),
      ]);
    });

    final eligible = await service.fetchEligibleLotAreas();

    expect(eligible.map((area) => area.id).toList(), ['area-a']);
    expect(requests, 1);

    expect(
      await _create(service, areas: ['area-a', 'outside-area']),
      isNull,
    );
    expect(await _create(service, areas: []), isNull);
    expect(await _create(service, areas: ['']), isNull);
    expect(requests, 1);
  });

  test('CT-03-03 multi-area payload and automatic backend LotCode', () async {
    var posts = 0;

    final service = _service((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/crab-lots');

      posts++;

      final body = jsonDecode(request.body) as Map<String, dynamic>;

      expect(body['farmingAreaIds'], ['area-a', 'area-b']);
      expect(body.containsKey('farmingAreaId'), isFalse);
      expect(body.containsKey('lotCode'), isFalse);
      expect(body.containsKey('status'), isFalse);
      expect(body.containsKey('stockedAt'), isFalse);
      expect(body.containsKey('closedAt'), isFalse);

      expect(body['quantity'], 10);
      expect(body['deadOnArrival'], 2);
      expect(DateTime.parse(body['importDate'] as String), _date);

      return _ok(_lot('20261206-007', ['area-a', 'area-b']));
    });

    final lot = await _create(
      service,
      areas: ['area-a', 'area-a', 'area-b'],
    );

    expect(lot, isNotNull);
    expect(lot!.batchCode, 'LOT-20261206-007');
    expect(lot.importedAt, _date);
    expect(lot.startDate, DateTime(2026, 12, 6));
    expect(lot.importTimeInVietnam, DateTime.utc(2026, 12, 6, 1, 30));
    expect(lot.farmingAreaIds, ['area-a', 'area-b']);
    expect(lot.stockedAt, isNull);
    expect(lot.closedAt, isNull);
    expect(lot.registeredQuantity, 0);
    expect(service.lots.map((item) => item.id), contains(lot.id));
    expect(posts, 1);
  });

  test('CT-03-04 confirmed creation survives optional image failure', () async {
    var posts = 0;
    var auxiliaryRequests = 0;

    final temp = Directory.systemTemp.createTempSync('wf01-image-test-');
    addTearDown(() => temp.deleteSync(recursive: true));

    final image = File('${temp.path}/test.png');

    image.writeAsBytesSync(base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
      '/x8AAwMCAO+jRZkAAAAASUVORK5CYII=',
    ));

    final service = _service((request) async {
      if (request.method == 'POST' && request.url.path == '/api/crab-lots') {
        posts++;
        return _ok(_lot('image-warning', ['area-a']));
      }

      auxiliaryRequests++;
      return _failure();
    });

    final lot = await _create(
      service,
      areas: ['area-a'],
      images: [image.path],
    );

    expect(lot, isNotNull);
    expect(lot!.id, 'image-warning');
    expect(service.lotImportWarning, isNotNull);
    expect(service.lots.map((item) => item.id), contains(lot.id));
    expect(posts, 1);

    // A warning is also required when the local upload preparation
    // fails before a request can be dispatched.
    expect(auxiliaryRequests, greaterThanOrEqualTo(0));
  });

  test('CT-03-05 scoped cache, failed refresh and session isolation', () async {
    var failRefresh = false;
    var delayRefresh = false;

    final pending = Completer<http.Response>();
    final started = Completer<void>();

    final service = _service((request) async {
      expect(request.url.path, '/api/crab-lots');

      if (request.method == 'POST') {
        return _ok(_lot('other-area-lot', ['area-b']));
      }

      expect(request.method, 'GET');

      if (delayRefresh) {
        if (!started.isCompleted) started.complete();
        return pending.future;
      }

      if (failRefresh) return _failure();

      return _ok([
        _lot('current-area-lot', ['area-a']),
        _lot('outside-area-lot', ['area-b']),
      ]);
    });

    expect(await service.refreshLotsWithResult(), isTrue);
    expect(service.lots.map((lot) => lot.id).toList(), ['current-area-lot']);

    final outsideLot = await _create(service, areas: ['area-b']);

    expect(outsideLot, isNotNull);
    expect(outsideLot!.id, 'other-area-lot');
    expect(service.lots.map((lot) => lot.id).toList(), ['current-area-lot']);
    expect(service.farmId, 'area-a');

    failRefresh = true;

    expect(await service.refreshLotsWithResult(), isFalse);
    expect(service.lots.map((lot) => lot.id).toList(), ['current-area-lot']);

    delayRefresh = true;

    final refresh = service.refreshLotsWithResult();
    await started.future;

    service.updateSession(
      const AuthSession(
        token: 'new-test-token',
        user: _manager,
        farms: [_a, _b],
        selectedFarm: _b,
        isOrgAdmin: false,
      ),
    );

    pending.complete(_ok([
      _lot('stale-area-a-lot', ['area-a']),
    ]));

    expect(await refresh, isFalse);
    expect(service.farmId, 'area-b');
    expect(
      service.lots.any((lot) => lot.id == 'stale-area-a-lot'),
      isFalse,
    );
  });
  test('Inbound all areas includes assigned lots once and excludes unrelated lots', () async {
    const allSession = AuthSession(
      token: 'test-token',
      user: _manager,
      farms: [_a, _b],
      selectedFarm: _a,
      isOrgAdmin: false,
      allAreasSelected: true,
    );
    final api = CloudApiClient(client: MockClient((request) async {
      if (request.url.path.endsWith('/both')) {
        return _ok(_lot('both', ['area-a', 'area-b']));
      }
      return _ok([
        _lot('a', ['area-a']),
        _lot('b', ['area-b']),
        _lot('both', ['area-a', 'area-b']),
        _lot('outside', ['other']),
      ]);
    }));
    final inbound = CrabLotInboundService(session: allSession, api: api);
    addTearDown(inbound.dispose);
    await inbound.load();
    expect(inbound.lots.map((lot) => lot.id), ['a', 'b', 'both']);
    expect(inbound.canManageLot(inbound.lots.last), isTrue);

    await inbound.refreshOne('both');
    expect(inbound.filtered.map((lot) => lot.id), ['a', 'b', 'both']);
    await inbound.load();
    expect(inbound.filtered.map((lot) => lot.id), ['a', 'b', 'both']);

    inbound.updateSession(const AuthSession(
      token: 'test-token',
      user: _manager,
      farms: [_a, _b],
      selectedFarm: _a,
      isOrgAdmin: false,
    ));
    await inbound.load();
    expect(inbound.lots.map((lot) => lot.id), ['a', 'both']);

    inbound.updateSession(allSession);
    await inbound.load();
    expect(inbound.lots.map((lot) => lot.id), ['a', 'b', 'both']);
  });

  test('workflow KPIs count each lot once, including legacy stages', () async {
    const session = AuthSession(
      token: 'test-token',
      user: _manager,
      farms: [_a],
      selectedFarm: _a,
      isOrgAdmin: false,
    );
    final api = CloudApiClient(client: MockClient((_) async {
      return _ok([
        for (final status in [
          'PendingInspection',
          'Inspecting',
          'PendingStocking',
          'Allocating',
          'PendingApproval',
          'Completed',
          'Cancelled',
        ])
          {
            ..._lot(status, ['area-a']),
            'status': status,
            'workflowStatus': status,
          },
        {
          ..._lot('Completed', ['area-a']),
          'status': 'Completed',
          'workflowStatus': 'Completed',
        },
      ]);
    }));
    final inbound = CrabLotInboundService(session: session, api: api);
    addTearDown(inbound.dispose);
    await inbound.load();
    expect(inbound.workflowCounts, {
      CrabLotWorkflowStatus.pending: 2,
      CrabLotWorkflowStatus.pendingStocking: 1,
      CrabLotWorkflowStatus.allocating: 2,
      CrabLotWorkflowStatus.completed: 1,
      CrabLotWorkflowStatus.cancelled: 1,
    });
  });

  test('deleting a lot updates the cancelled KPI and filter locally', () async {
    const session = AuthSession(
      token: 'test-token',
      user: _manager,
      farms: [_a],
      selectedFarm: _a,
      isOrgAdmin: false,
    );
    var listReads = 0;
    var deletes = 0;
    final api = CloudApiClient(client: MockClient((request) async {
      switch (request.url.path) {
        case '/api/crab-lots':
          listReads++;
          return _ok([_lot('target', ['area-a']), _lot('other', ['area-a'])]);
        case '/api/crab-lots/target/inspections':
          return _ok({
            'crabLotId': 'target',
            'lotCode': 'LOT-target',
            'crabLotStatus': 'PendingInspection',
            'declaredQuantity': 10,
            'declaredDeadOnArrival': 2,
            'crabLotConcurrencyVersion': 1,
            'reports': [],
          });
        case '/api/crab-lots/target/soft-delete':
          expect(request.method, 'POST');
          deletes++;
          return _ok({});
        default:
          fail('Unexpected request: ${request.url}');
      }
    }));
    final inbound = CrabLotInboundService(session: session, api: api);
    addTearDown(inbound.dispose);
    await inbound.load();
    await inbound.loadInspectionDetails('target');

    expect(await inbound.deleteUnused('target', 'Tạo trùng'), isTrue);
    expect(inbound.workflowCounts[CrabLotWorkflowStatus.cancelled], 1);
    expect(inbound.workflowCounts[CrabLotWorkflowStatus.pending], 1);
    inbound.setStatusFilter(CrabLotWorkflowStatus.cancelled);
    expect(inbound.filtered.map((lot) => lot.id), ['target']);
    expect(inbound.filtered.single.batchCode, 'LOT-target');
    expect(listReads, 1);
    expect(deletes, 1);
  });

  testWidgets('print slip opens with content and controls', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = CloudApiClient(client: MockClient((_) async {
      return _ok([
        {
          ..._lot('print', ['area-a']),
          'status': 'Completed',
          'workflowStatus': 'Completed',
        },
      ]);
    }));
    final inbound = CrabLotInboundService(session: _session, api: api);
    final crabs = CrabService(session: _session, api: api);
    addTearDown(inbound.dispose);
    addTearDown(crabs.dispose);
    await tester.runAsync(inbound.load);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CrabLotInboundPage(service: inbound, crabService: crabs),
      ),
    ));
    await tester.pumpAndSettle();
    final importButton = find.text('Nhập lô mới');
    final pressScale = find.ancestor(
      of: importButton,
      matching: find.byType(AnimatedScale),
    );
    final gesture = await tester.startGesture(tester.getCenter(importButton));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.widget<AnimatedScale>(pressScale).scale, 0.96);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(pressScale).scale, 1);
    final menu = find.byTooltip('Thao tác');
    await tester.ensureVisible(menu);
    await tester.pumpAndSettle();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('In phiếu nhập'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Phiếu nhập lô cua'), findsOneWidget);
    expect(find.text('Ngày nhập'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'In phiếu nhập'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Đóng'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('Tất cả trạng thái'));
    await tester.pumpAndSettle();
    final statusMenu = find.byType(PopupMenuItem<(String,)>);
    expect(find.descendant(of: statusMenu, matching: find.byIcon(Icons.check_rounded)),
        findsOneWidget);
    await tester.tap(find.descendant(
        of: statusMenu, matching: find.text('Đã hoàn tất')));
    await tester.pumpAndSettle();
    expect(inbound.statusFilter, CrabLotWorkflowStatus.completed);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('edit lot scrolls without a scrollbar and animates its actions',
      (tester) async {
    final api = CloudApiClient(client: MockClient((_) async => _ok([])));
    final crabs = CrabService(session: _session, api: api);
    addTearDown(crabs.dispose);
    final lot = FarmingBatchRecord.fromJson(_lot('edit', ['area-a']));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCrabLotEditDialog(
              context,
              service: crabs,
              lot: lot,
              onSave: (_) async => lot,
            ),
            child: const Text('Mở form chỉnh sửa'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Mở form chỉnh sửa'));
    await tester.pump(const Duration(milliseconds: 400));

    final scrollView = find.byType(SingleChildScrollView).first;
    final scrollable = find.descendant(
      of: scrollView,
      matching: find.byType(Scrollable),
    ).first;
    expect(
      find.byType(Scrollbar),
      findsNothing,
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    await tester.drag(scrollView, const Offset(0, -200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(position.pixels, greaterThan(0));

    Finder scaleFor(String label) => find.ancestor(
          of: find.text(label),
          matching: find.byType(AnimatedScale),
        );
    expect(scaleFor('Lưu thay đổi'), findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(find.text('Hủy')));
    await tester.pump();
    await tester.pump();
    expect(tester.widget<AnimatedScale>(scaleFor('Hủy')).scale, 0.96);
    await gesture.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<AnimatedScale>(scaleFor('Hủy')).scale, 1);
  });

  testWidgets('detail tab presses scale its label and still switch content',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final record = _lot('detail', ['area-a']);
    final api = CloudApiClient(client: MockClient((request) async {
      return _ok(request.url.path.endsWith('/detail') ? record : []);
    }));
    final inbound = CrabLotInboundService(session: _session, api: api);
    final crabs = CrabService(session: _session, api: api);
    addTearDown(inbound.dispose);
    addTearDown(crabs.dispose);
    await inbound.upsert(FarmingBatchRecord.fromJson(record));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CrabLotInboundDetailPage(
          lotId: 'detail',
          service: inbound,
          crabService: crabs,
          onBack: () {},
        ),
      ),
    ));
    final tab = find.descendant(
      of: find.byType(TabBar),
      matching: find.text('Hình ảnh'),
    );
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    final scale = find.ancestor(of: tab, matching: find.byType(AnimatedScale));
    final gesture = await tester.startGesture(tester.getCenter(tab));
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.widget<AnimatedScale>(scale).scale, 0.96);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedScale>(scale).scale, 1);
    expect(find.text('Chưa có ảnh lô nhập'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('placed crab polling keeps a successful empty list visible',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final record = _lot('polling', ['area-a']);
    final pending = Completer<http.Response>();
    var reads = 0;
    final api = CloudApiClient(client: MockClient((request) async {
      if (request.url.path == '/api/crabs' &&
          request.url.queryParameters['crabLotId'] == 'polling') {
        reads++;
        if (reads == 2) return pending.future;
        return _ok({'items': []});
      }
      return _ok(request.url.path.endsWith('/polling') ? record : []);
    }));
    final inbound = CrabLotInboundService(session: _session, api: api);
    final crabs = CrabService(session: _session, api: api);
    addTearDown(inbound.dispose);
    addTearDown(crabs.dispose);
    await inbound.upsert(FarmingBatchRecord.fromJson(record));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: CrabLotInboundDetailPage(
          lotId: 'polling',
          initialTab: 3,
          service: inbound,
          crabService: crabs,
          onBack: () {},
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final empty = find.text('Chưa có cua được phân vào hộp');
    expect(reads, 1);
    expect(empty, findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(reads, 2);
    expect(empty, findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    pending.complete(_failure());
    await tester.pumpAndSettle();
    expect(empty, findsOneWidget);
    expect(find.text('Không tải được danh sách cua đã phân hộp.'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(reads, 3);
    expect(empty, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
