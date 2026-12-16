import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';

/// Device preferences only. Authentication and notification settings use separate stores.
class DevicePreferences extends ChangeNotifier {
  static final instance = DevicePreferences();
  Box<dynamic>? _box;

  Future<void> initialize() async {
    _box = await Hive.openBox<dynamic>('device_preferences');
  }

  bool get dark => _box?.get('dark') == true;
  bool get english => _box?.get('english') == true;
  bool get fahrenheit => _box?.get('fahrenheit') == true;
  bool get autoSync => _box?.get('autoSync') != false;
  int get photoWidth => _box?.get('photoWidth', defaultValue: 1920) ?? 1920;
  int get refreshSeconds => _box?.get('refreshSeconds', defaultValue: 15) ?? 15;

  Future<void> save(String key, Object value) async {
    final box = _box;
    if (box == null) throw StateError('Device preferences unavailable');
    await box.put(key, value);
    notifyListeners();
  }
}
