import 'package:flutter_test/flutter_test.dart';
import 'package:crab_farm_monitor_desktop/api_environment.dart';

void main() {
  test('compatibility preserves existing host and strict modes require HTTPS', () {
    const original = 'http://192.168.1.10:5080';
    expect(ApiEnvironment.resolve(original), original);
    for (final mode in ['production','staging']) {
      for (final bad in ['', original, 'https://u:p@api.example.org', 'https://api.example.org/api']) {
        expect(() => ApiEnvironment.resolve(original, environment: mode, base: bad), throwsStateError);
      }
      expect(ApiEnvironment.resolve(original, environment: mode, base: 'https://api.example.org/'),
        'https://api.example.org');
    }
  });
}
