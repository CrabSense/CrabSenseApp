import 'dart:io';
import 'package:crabsensemobile/core/device_preferences.dart';
import 'package:crabsensemobile/features/home/presentation/widgets/water_quality_overview.dart';
import 'package:crabsensemobile/features/water_quality/domain/entities/water_quality.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  test('local settings survive a Hive restart', () async {
    final temp = await Directory.systemTemp.createTemp('crabsense_prefs_');
    addTearDown(() async {
      await Hive.close();
      await temp.delete(recursive: true);
    });
    Hive.init(temp.path);
    final prefs = DevicePreferences();
    await prefs.initialize();
    expect(prefs.autoSync, isTrue);
    await prefs.save('autoSync', false);
    await prefs.save('refreshSeconds', 60);
    await prefs.save('photoWidth', 1280);
    await prefs.save('fahrenheit', true);
    await prefs.save('english', true);
    await prefs.save('dark', true);
    await Hive.close();
    Hive.init(temp.path);
    final reloaded = DevicePreferences();
    await reloaded.initialize();
    expect(reloaded.autoSync, isFalse);
    expect(reloaded.refreshSeconds, 60);
    expect(reloaded.photoWidth, 1280);
    expect(reloaded.fahrenheit && reloaded.english && reloaded.dark, isTrue);
  });

  test(
    'Fahrenheit display converts thresholds and leaves sensor data unchanged',
    () {
      final sample = LiveWaterMetric(
        kind: LiveWaterKind.temperature,
        value: 25,
        unit: '°C',
        receivedAt: DateTime.now(),
        status: 'ok',
        sensorCode: 'T',
        min: 20,
        max: 30,
      );
      final result = displayTemperature(sample, true);
      expect(
        [result.value, result.min, result.max, result.unit],
        [77, 68, 86, '°F'],
      );
      expect(sample.value, 25);
      expect(displayTemperature(sample, false), same(sample));
    },
  );
}
