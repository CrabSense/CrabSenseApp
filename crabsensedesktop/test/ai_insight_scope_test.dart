import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';
import 'package:crab_farm_monitor_desktop/services/ai_assistant_service.dart';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';

class _Api extends CloudApiClient {
  final calls = <String>[];
  Completer<List<Map<String, dynamic>>>? pending;

  @override
  Future<List<Map<String, dynamic>>> fetchAiRecommendations(String token,
      {String? farmingAreaId}) async {
    calls.add(farmingAreaId!);
    if (pending != null) {
      final result = pending!.future;
      pending = null;
      return result;
    }
    return [
      {'id': farmingAreaId, 'title': 'Kiểm tra', 'priority': 'high'},
      {'id': 'none', 'hasActiveRecommendation': false},
    ];
  }
}

void main() {
  const a = FarmSummary(id: 'a', code: 'A', name: 'Khu A');
  const b = FarmSummary(id: 'b', code: 'B', name: 'Khu B');
  const session = AuthSession(
    token: 'token',
    user: AuthUser(
        id: 'u',
        email: '',
        displayName: 'Manager',
        role: UserRoles.farmManager),
    farms: [a, b],
    selectedFarm: a,
    isOrgAdmin: false,
    allAreasSelected: true,
  );

  test('loads assigned areas and filters placeholders', () async {
    final api = _Api();
    final service = AiAssistantService(session: session, api: api);
    await service.load();
    expect(api.calls, unorderedEquals(['a', 'b']));
    expect(service.recommendations.map((r) => r.areaName),
        unorderedEquals(['Khu A', 'Khu B']));
    service.updateSession(
        session.copyWith(selectedFarm: b, allAreasSelected: false));
    await service.load();
    expect(service.recommendations.single.areaName, 'Khu B');
    service.dispose();
  });

  test('ignores responses from previous scope', () async {
    final api = _Api();
    final pending = Completer<List<Map<String, dynamic>>>();
    api.pending = pending;
    final service = AiAssistantService(session: session, api: api);
    final old = service.load();
    service.updateSession(
        session.copyWith(selectedFarm: b, allAreasSelected: false));
    await service.load();
    pending.complete([
      {'id': 'old', 'title': 'Cũ'}
    ]);
    await old;
    expect(service.recommendations.single.areaName, 'Khu B');
    service.dispose();
  });
}
