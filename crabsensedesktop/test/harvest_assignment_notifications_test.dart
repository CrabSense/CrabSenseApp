import 'dart:convert';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../lib/models/auth_models.dart';
import '../lib/services/cloud_api_client.dart';
import '../lib/services/harvest_assignment_service.dart';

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

  test('latest molting notification for each of three boxes returns candidates',
      () async {
    final oldAlert = DateTime.utc(2026, 12, 6, 12);
    final newestAlert = oldAlert.add(const Duration(minutes: 1));
    const detectionId = '95e34451-7187-4ee9-937a-a638ac5fb2f1';
    var fetchedAiCandidates = false;
    final api = CloudApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/notifications/me') {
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
      {'crab-old', 'crab-molting', 'crab-third-box'},
    );
    expect(
      candidates.map((row) => row['boxCode']).toSet(),
      {'BOX-0001', 'BOX-0002', 'BOX-0003'},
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
    expect(fetchedAiCandidates, isFalse);
  });

  test(
      'only reads the three latest boxes and does not fall back to older alerts',
      () async {
    var fetchedAiCandidates = false;
    final api = CloudApiClient(client: MockClient((req) async {
      if (req.url.path == '/api/notifications/me') {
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

    expect(candidates, isEmpty);
    expect(fetchedAiCandidates, isFalse);
  });
}
