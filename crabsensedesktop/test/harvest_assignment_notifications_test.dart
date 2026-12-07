import 'dart:convert';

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
      http.Response(jsonEncode({'success': true, 'data': data}), 200);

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
}
