import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/models/auth_models.dart';

void main() {
  const farm = FarmSummary(id: 'area-1', code: 'A', name: 'Khu A');
  const manager = AuthUser(id: 'm', email: '', displayName: 'Manager',
      role: UserRoles.farmManager);
  const session = AuthSession(token: 'token', user: manager, farms: [farm],
      selectedFarm: farm, isOrgAdmin: false, allAreasSelected: true);

  test('all assigned areas survives session serialization', () {
    final restored = AuthSession.fromJson(session.toJson());
    expect(restored.allAreasSelected, isTrue);
    expect(restored.selectedFarm.id, farm.id);
    expect(restored.farms.map((f) => f.id), [farm.id]);
  });

  test('all areas is not restored for other roles or empty assignments', () {
    final json = session.toJson();
    json['user'] = {...manager.toJson(), 'role': UserRoles.farmStaff};
    expect(AuthSession.fromJson(json).allAreasSelected, isFalse);
    json['user'] = manager.toJson();
    json['farms'] = [];
    expect(AuthSession.fromJson(json).allAreasSelected, isFalse);
  });
}
