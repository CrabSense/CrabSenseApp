import '../models/auth_models.dart';
import '../models/water_quality.dart';
import 'cloud_api_client.dart';
import 'qualified_live_water.dart';

class RealtimeAreaSnapshot {
  const RealtimeAreaSnapshot(this.sensorCount, this.liveCount,
      this.controllerCount, this.onlineCount, this.receivedAt, this.readings);
  final int sensorCount;
  final int liveCount;
  final int controllerCount;
  final int onlineCount;
  final DateTime receivedAt;
  final List<WaterSensorReading> readings;
}

class RealtimeAreaReader {
  RealtimeAreaReader({CloudApiClient? api}) : _api = api ?? CloudApiClient();
  final CloudApiClient _api;

  Future<RealtimeAreaSnapshot> read(AuthSession session, String area) async {
    if (!UserRoles.canUseDesktop(session.user.role) ||
        area.isEmpty ||
        !session.farms.any((f) => f.id == area)) {
      throw StateError('Khu không được phân công.');
    }
    final rows = await _api
        .fetchIotLive(session.token, farmingAreaId: area)
        .timeout(const Duration(seconds: 10));
    final now = DateTime.now().toUtc();
    final readings = decodeQualifiedDesktopLive(rows, areaId: area, now: now);
    final controllers = <String, bool>{};
    for (final row in rows.where((r) => r['farmingAreaId'] == area)) {
      final code = row['deviceCode'];
      if (code is! String || code.isEmpty) continue;
      controllers[code] =
          (controllers[code] ?? false) || row['deviceStatus'] == 'Online';
    }
    bool fresh(DateTime? at) =>
        at != null &&
        !now.difference(at).isNegative &&
        now.difference(at) <= const Duration(seconds: 15);
    return RealtimeAreaSnapshot(
        readings.length,
        readings
            .where(
                (r) => !r.offline && fresh(r.measuredAt) && fresh(r.receivedAt))
            .length,
        controllers.length,
        controllers.values.where((v) => v).length,
        now,
        List.unmodifiable(readings));
  }
}
