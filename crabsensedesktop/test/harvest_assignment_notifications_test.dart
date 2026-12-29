import '../lib/widgets/notifications/notification_center_panel.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../lib/screens/harvest/harvest_assignment_page.dart';
import '../lib/screens/harvest/manager_harvest_feedback.dart';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_assignment_service.dart';
import '../lib/services/notification_center_service.dart';

void main() {
  const farm = FarmSummary(id: 'area-a', code: 'A', name: 'A');
  const session = AuthSession(
    token: 'test',
    user: AuthUser(
      id: 'manager',
      email: '',
      displayName: 'Manager',
      role: UserRoles.farmManager,
    ),
    farms: [farm],
    selectedFarm: farm,
    isOrgAdmin: false,
  );

  setUp(
      () => dotenv.testLoad(fileInput: 'CLOUD_API_URL=http://localhost:5080'));

  http.Response ok(Object data) =>
      http.Response(jsonEncode({'success': true, 'data': data}), 200, headers: {'content-type': 'application/json; charset=utf-8'});

  testWidgets('Giao cua đến hạn không cần AI và bỏ cua khỏi danh sách', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1120, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var assigned = false;
    final api = CloudApiClient(client: MockClient((request) async {
      final path = request.url.path;
      if (path.endsWith('/staff')) {
        return ok([{'id': 'staff', 'fullName': 'Staff kiểm thử'}]);
      }
      if (path.endsWith('/rearing-limit')) {
        return ok([
          if (!assigned)
            {
              'crabId': 'due-crab',
              'crabCode': 'CRAB-TEST-45',
              'boxCode': 'BOX-TEST-01',
              'stockedAt': '2026-11-07T00:00:00Z',
              'dueAt': '2026-12-22T00:00:00Z',
            },
        ]);
      }
      if (path.endsWith('/ai-candidates')) return http.Response('{}', 503);
      if (path.endsWith('/harvest-assignments') && request.method == 'POST') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['rearingLimit'], true);
        expect(body['crabIds'], ['due-crab']);
        expect(body['assignedToUserId'], 'staff');
        expect(body.containsKey('moltCrabIds'), false);
        assigned = true;
        return ok({'assignmentCode': 'HA-TEST-45'});
      }
      return ok([]);
    }));
    final service = HarvestAssignmentService(session: session, api: api);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HarvestAssignmentPage(
          service: service,
          areaId: farm.id,
          areaLabel: 'Khu kiểm thử',
          isManager: true,
          openDueTab: true,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Đến hạn 45 ngày (1)'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff kiểm thử').last);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('CRAB-TEST-45'));
    await tester.pumpAndSettle();
    // CAPTURE_BEFORE
    await tester.tap(find.text('Giao nhiệm vụ'));
    await tester.pumpAndSettle();

    expect(assigned, true);
    expect(find.text('Đến hạn 45 ngày (0)'), findsOneWidget);
    expect(find.textContaining('CRAB-TEST-45'), findsNothing);
    // CAPTURE_AFTER
  });

  testWidgets('Bấm từng thông báo chuyển đúng loại, ID và khu', (tester) async {
    final types = ['harvest_assignment', 'frozen_inbound', 'frozen_outbound'];
    final notified = <AppNotification>[];
    final center = NotificationCenterService(
      session: session,
      api: CloudApiClient(client: MockClient((request) async => ok([
        if (request.url.path == '/api/notifications/me')
        for (final type in types)
          {
            'id': type,
            'title': 'Thông báo $type',
            'body': 'Mở chi tiết',
            'targetType': type,
            'targetId': 'object-$type',
            'targetAreaId': farm.id,
          }
      ]))),
    );
    addTearDown(center.dispose);
    await tester.runAsync(center.load);
    expect(center.error, isNull);
    expect(center.items, hasLength(3));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showNotificationCenter(
          context, center, onOpenWorkflow: notified.add,
        ),
        child: const Text('Mở thông báo'),
      ),
    ))));
    for (final type in types) {
      await tester.tap(find.text('Mở thông báo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thông báo $type'));
      await tester.pumpAndSettle();
      expect(notified.last.targetType, type);
      expect(notified.last.targetId, 'object-$type');
      expect(notified.last.targetAreaId, farm.id);
    }
  });

  testWidgets('Manager bấm thông báo hết hạn mở đúng nhiệm vụ đã đóng', (tester) async {
    const title = 'Nhiệm vụ thu hoạch đã hết hạn';
    final reads = <String>[];
    final api = CloudApiClient(client: MockClient((request) async {
      final path = request.url.path;
      if (path == '/api/notifications/me') {
        return ok([{
          'id': 'notice-1', 'title': title, 'typeCode': 'assignment_assigned',
          'body': 'Nhiệm vụ thu hoạch TH-99 đã hết hạn.',
          'targetType': 'harvest_assignment', 'targetId': 'expired-99',
          'targetAreaId': farm.id,
        }]);
      }
      if (path.endsWith('/expired-99')) {
        reads.add(path);
        return ok({
          'id': 'expired-99', 'assignmentCode': 'TH-99', 'status': 'Expired',
          'farmingAreaId': farm.id, 'assignedByUserId': 'manager',
          'assignedToUserId': 'staff', 'vouchers': [],
          'lines': [{'crabCode': 'CRAB-99', 'status': 'Expired'}],
        });
      }
      // Danh sách đang mở trống, chi tiết phải được tải trực tiếp theo ID.
      return ok(<Object>[]);
    }));
    final center = NotificationCenterService(session: session, api: api);
    addTearDown(center.dispose);
    await tester.runAsync(center.load);
    AppNotification? target;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
      builder: (context) => TextButton(
        onPressed: () => showNotificationCenter(context, center,
            onOpenWorkflow: (notice) => target = notice),
        child: const Text('Mở thông báo'),
      ),
    ))));
    await tester.tap(find.text('Mở thông báo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(target?.targetType, 'harvest_assignment');
    expect(target?.targetAreaId, farm.id);
    expect(target?.targetId, 'expired-99');
    // Truyền đúng dữ liệu panel trả về vào trang phân công của Manager.
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: HarvestAssignmentPage(
      service: HarvestAssignmentService(session: session, api: api),
      areaId: target!.targetAreaId!, areaLabel: farm.name, isManager: true,
      initialTargetId: target!.targetId,
    ))));
    await tester.pumpAndSettle();
    expect(reads, ['/api/harvest-assignments/expired-99']);
    expect(find.textContaining('CRAB-99'), findsOneWidget);
    expect(find.textContaining('Hết hạn'), findsWidgets);
    expect(find.text('Giao lại'), findsNothing);
    expect(find.text('Xử lý'), findsNothing);
  });

  testWidgets('Tải lại chi tiết sau lỗi máy chủ và phản hồi sai ID', (tester) async {
    final notification = AppNotification.fromDto({
      'targetType': 'harvest_assignment',
      'targetId': 'assignment-42',
      'targetAreaId': farm.id,
    });
    final paths = <String>[];
    final firstResponse = Completer<http.Response>();
    var detailReads = 0;
    final api = CloudApiClient(client: MockClient((request) async {
      paths.add(request.url.path);
      if (request.url.path.endsWith('/voucher-42')) {
        return http.Response('{"success":false}', 404,
            headers: {'content-type': 'application/json'});
      }
      if (!request.url.path.endsWith('/assignment-42')) return ok(<Object>[]);
      detailReads++;
      if (detailReads == 1) return firstResponse.future;
      if (detailReads == 2) {
        return ok({'id': 'foreign-task', 'farmingAreaId': farm.id, 'lines': []});
      }
      return ok({
              'id': 'assignment-42',
              'farmingAreaId': farm.id,
              'assignmentCode': 'HA-42',
              'displayName': 'Thu hoạch cua – 26/12/2026 14:32',
              'status': 'Completed',
              'assignedByUserId': 'manager',
              'assignedByName': 'Quản lý B',
              'assignedToUserId': 'assigned-staff',
              'assignedToName': 'Nhân viên C',
              'vouchers': [
                {'id': 'voucher-42', 'voucherCode': 'HAR-KIEM-THU'},
              ],
              'lines': [
                {
                  'crabCode': 'CRAB-TEST',
                  'checkedByUserId': 'former-staff',
                  'checkedByName': 'Nhân viên A',
                },
              ],
              'workflowAudit': [
                {
                  'actorId': 'former-staff',
                  'actorName': 'Nhân viên A',
                  'action': 'completed',
                },
              ],
            });
    }));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: HarvestAssignmentPage(
        service: HarvestAssignmentService(session: session, api: api),
        areaId: notification.targetAreaId!,
        areaLabel: farm.name,
        isManager: true,
        initialTargetId: notification.targetId,
      ),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Đang tải dữ liệu…'), findsOneWidget);
    firstResponse.complete(http.Response(
      '{"success":false,"message":"internal failure"}', 503,
      headers: {'content-type': 'application/json'},
    ));
    await tester.pumpAndSettle();
    expect(find.text('Không tải được dữ liệu'), findsOneWidget);
    expect(tester.getSize(find.byType(ManagerHarvestFeedback)).height, lessThan(160));
    expect(find.textContaining('internal failure'), findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Dữ liệu trả về không hợp lệ. Hãy thử tải lại.'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(detailReads, 3);
    expect(paths, contains('/api/harvest-assignments/assignment-42'));
    expect(find.widgetWithText(AlertDialog, 'Thu hoạch cua – 26/12/2026 14:32'), findsOneWidget);
    expect(find.widgetWithText(AlertDialog, 'HA-42'), findsNothing);
    expect(find.text('Người kiểm tra: Nhân viên A'), findsOneWidget);
    expect(find.text('Người giao việc: Quản lý B'), findsOneWidget);
    expect(find.text('Người xử lý: Nhân viên A'), findsOneWidget);
    expect(find.text('Lịch sử xử lý'), findsNothing);
    expect(find.text('Người xử lý: Nhân viên C'), findsNothing);
    final voucher = find.textContaining('HAR-KIEM-THU');
    await tester.ensureVisible(voucher);
    await tester.tap(voucher);
    await tester.pumpAndSettle();
    expect(find.text('Không tìm thấy dữ liệu. Hãy kiểm tra lại danh sách.'),
        findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
    await tester.tap(find.text('Đóng').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AlertDialog, 'Thu hoạch cua – 26/12/2026 14:32'), findsOneWidget);
    expect(find.widgetWithText(AlertDialog, 'HA-42'), findsNothing);
  });

  testWidgets('Chi tiết bị từ chối quyền chỉ cho đóng', (tester) async {
    final api = CloudApiClient(client: MockClient((request) async {
      if (!request.url.path.endsWith('/assignment-403')) return ok(<Object>[]);
      return http.Response('{"success":false}', 403,
          headers: {'content-type': 'application/json'});
    }));
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: HarvestAssignmentPage(
        service: HarvestAssignmentService(session: session, api: api),
        areaId: farm.id,
        areaLabel: farm.name,
        isManager: true,
        initialTargetId: 'assignment-403',
      ),
    )));
    await tester.pumpAndSettle();
    expect(find.text('Bạn không có quyền xem dữ liệu này trong khu hiện tại.'),
        findsOneWidget);
    expect(find.text('Thử lại'), findsNothing);
    await tester.tap(find.text('Đóng'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  test('latest notification for each box returns candidates newest first',
      () async {
    final oldAlert = DateTime.utc(2026, 12, 6, 12);
    final newestAlert = oldAlert.add(const Duration(minutes: 1));
    final fourthBoxAlert = oldAlert.add(const Duration(minutes: 2));
    const detectionId = '95e34451-7187-4ee9-937a-a638ac5fb2f1';
    var fetchedAiCandidates = false;
    final api = CloudApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/notifications/me') {
        expect(req.url.queryParameters['activeMoltingOnly'], 'true');
        return ok([
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0001.',
            'createdAt': oldAlert.toIso8601String(),
          },
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0003.',
            'createdAt':
                oldAlert.add(const Duration(seconds: 30)).toIso8601String(),
          },
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0004.',
            'createdAt': fourthBoxAlert.toIso8601String(),
          },
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0002.',
            'createdAt': oldAlert.toIso8601String(),
          },
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0002.',
            'createdAt': newestAlert.toIso8601String(),
            'moltingReviewExpiresAt':
                oldAlert.add(const Duration(hours: 3)).toIso8601String(),
            'isRead': true,
            'evidenceImageUrl': '/ai/detections/$detectionId/image',
          },
        ]);
      }
      if (req.url.path == '/api/crabs') {
        return ok({
          'items': [
            {
              'id': 'crab-old',
              'tag': 'CRAB-OLD',
              'status': 'Alive',
              'farmingAreaId': farm.id,
              'boxId': 'box-old',
              'boxCode': 'BOX-0001',
            },
            {
              'id': 'crab-molting',
              'tag': 'CRAB-MOLTING',
              'status': 'Molting',
              'moltingStartedAt': newestAlert.toIso8601String(),
              'farmingAreaId': farm.id,
              'boxId': 'box-new',
              'boxCode': 'BOX-0002',
            },
            for (final status in ['Dead', 'Harvested', 'PendingDeath'])
              {
                'id': 'crab-$status',
                'tag': 'CRAB-$status',
                'status': status,
                'farmingAreaId': farm.id,
                'boxId': 'box-new',
                'boxCode': 'BOX-0002',
              },
            {
              'id': 'crab-third-box',
              'tag': 'CRAB-THIRD',
              'status': 'Alive',
              'farmingAreaId': farm.id,
              'boxId': 'box-third',
              'boxCode': 'BOX-0003',
            },
            {
              'id': 'crab-fourth-box',
              'tag': 'CRAB-FOURTH',
              'status': 'Alive',
              'farmingAreaId': farm.id,
              'boxId': 'box-fourth',
              'boxCode': 'BOX-0004',
            },
          ],
        });
      }
      if (req.url.path == '/api/harvest-assignments') return ok([]);
      if (req.url.path == '/api/harvest-assignments/ai-candidates') {
        fetchedAiCandidates = true;
      }
      return ok([]);
    }));

    final service = HarvestAssignmentService(session: session, api: api);
    final candidates = await service.loadAiHarvestCandidates(
      farmingAreaId: farm.id,
    );

    expect(
      candidates.map((row) => row['crabId']).toSet(),
      {'crab-old', 'crab-molting', 'crab-third-box', 'crab-fourth-box'},
    );
    expect(
      candidates.map((row) => row['boxCode']).toList(),
      ['BOX-0004', 'BOX-0002', 'BOX-0003', 'BOX-0001'],
    );
    expect(
      candidates.singleWhere(
          (row) => row['crabId'] == 'crab-molting')['moltingReviewExpiresAt'],
      oldAlert.add(const Duration(hours: 3)).toIso8601String(),
    );
    expect(
      candidates.singleWhere(
          (row) => row['crabId'] == 'crab-molting')['moltingStartedAt'],
      newestAlert.toIso8601String(),
    );
    expect(
      candidates.every((row) => row['isBoxLevelMoltingDetection'] == true),
      isTrue,
    );
    expect(
      candidates
          .singleWhere((row) => row['crabId'] == 'crab-molting')['detectionId'],
      detectionId,
    );
    expect(fetchedAiCandidates, isTrue);
  });

  test('returns all alerted boxes in newest-first order without a take limit',
      () async {
    var fetchedAiCandidates = false;
    final api = CloudApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/notifications/me') {
        expect(req.url.queryParameters['activeMoltingOnly'], 'true');
        return ok([
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0001.',
            'createdAt': DateTime.utc(2026, 12, 6, 12).toIso8601String(),
          },
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0002.',
            'createdAt': DateTime.utc(2026, 12, 6, 12, 1).toIso8601String(),
          },
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0003.',
            'createdAt': DateTime.utc(2026, 12, 6, 12, 2).toIso8601String(),
          },
          {
            'typeCode': 'crab_molting',
            'body': 'Molting alert at BOX-0004.',
            'createdAt': DateTime.utc(2026, 12, 6, 12, 3).toIso8601String(),
          },
        ]);
      }
      if (req.url.path == '/api/crabs') {
        return ok({
          'items': [
            {
              'id': 'crab-old',
              'tag': 'CRAB-OLD',
              'status': 'Alive',
              'farmingAreaId': farm.id,
              'boxId': 'box-old',
              'boxCode': 'BOX-0001',
            },
            {
              'id': 'crab-second',
              'tag': 'CRAB-SECOND',
              'status': 'Alive',
              'farmingAreaId': farm.id,
              'boxId': 'box-second',
              'boxCode': 'BOX-0002',
            },
            {
              'id': 'crab-third',
              'tag': 'CRAB-THIRD',
              'status': 'Alive',
              'farmingAreaId': farm.id,
              'boxId': 'box-third',
              'boxCode': 'BOX-0003',
            },
            {
              'id': 'crab-fourth',
              'tag': 'CRAB-FOURTH',
              'status': 'Alive',
              'farmingAreaId': farm.id,
              'boxId': 'box-fourth',
              'boxCode': 'BOX-0004',
            },
          ],
        });
      }
      if (req.url.path == '/api/harvest-assignments') return ok([]);
      if (req.url.path == '/api/harvest-assignments/ai-candidates') {
        fetchedAiCandidates = true;
      }
      return ok([]);
    }));

    final service = HarvestAssignmentService(session: session, api: api);
    final candidates = await service.loadAiHarvestCandidates(
      farmingAreaId: farm.id,
      take: 1,
    );

    expect(
      candidates.map((row) => row['boxCode']).toList(),
      ['BOX-0004', 'BOX-0003', 'BOX-0002', 'BOX-0001'],
    );
    expect(fetchedAiCandidates, isTrue);
  });

  test('Desktop only shows reviewable detections and shares dismissal',
      () async {
    final api = CloudApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/notifications/me') return ok([]);
      expect(req.url.path, '/api/harvest-assignments/ai-candidates');
      return ok([
        for (final type in ['normal', 'uncertain', 'molt', 'no_detection'])
          {
            'crabId': type,
            'detectionId': 'review-$type',
            'detectionType': type,
            'boxCode': 'BOX-0002',
          },
      ]);
    }));

    final service = HarvestAssignmentService(session: session, api: api);
    final candidates = await service.loadAiHarvestCandidates(
      farmingAreaId: farm.id,
    );

    expect(
        candidates.map((row) => row['detectionType']), ['uncertain', 'molt']);
    final center = NotificationCenterService(session: session, api: api);
    addTearDown(center.dispose);
    await center.load();
    final uncertain = center.items.single;
    expect(uncertain.reviewDetectionId, 'review-uncertain');
    expect(center.unreadCount, 1);
    await center.markRead(uncertain);
    expect(center.unreadCount, 0);

    service.dismissUnlinkedCandidate(
      farmingAreaId: farm.id,
      detectionId: 'review-uncertain',
    );
    expect(center.items, isEmpty);
    final remaining = await service.loadAiHarvestCandidates(
      farmingAreaId: farm.id,
    );
    expect(remaining.map((row) => row['detectionType']), ['molt']);
  });

  test('reject action posts the selected notification and crab IDs', () async {
    var sentRequest = false;
    final api = CloudApiClient(client: MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.url.path, '/api/notifications/notification-1/reject-molting');
      expect(jsonDecode(req.body), {'crabId': 'crab-1'});
      sentRequest = true;
      return ok({});
    }));

    final service = HarvestAssignmentService(session: session, api: api);
    await service.rejectMoltingCandidate(
      farmingAreaId: farm.id,
      notificationId: 'notification-1',
      crabId: 'crab-1',
    );

    expect(sentRequest, isTrue);
  });

  test('confirm action posts the manager-selected condition', () async {
    final api = CloudApiClient(client: MockClient((req) async {
      expect(req.method, 'POST');
      expect(req.url.path, '/api/notifications/notification-1/confirm-molting');
      expect(jsonDecode(req.body), {
        'crabId': 'crab-1',
        'condition': 'softshell',
      });
      return ok({});
    }));

    final service = HarvestAssignmentService(session: session, api: api);
    await service.confirmMoltingCandidate(
      farmingAreaId: farm.id,
      notificationId: 'notification-1',
      crabId: 'crab-1',
      condition: 'softshell',
    );
  });
}
