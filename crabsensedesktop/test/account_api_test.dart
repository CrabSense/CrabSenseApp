import 'dart:convert';
import 'package:crab_farm_monitor_desktop/services/cloud_api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  setUpAll(() =>
      dotenv.testLoad(fileInput: 'CLOUD_API_URL=https://example.invalid'));
  test(
      'own profile and password use authenticated endpoints without role fields',
      () async {
    final methods = <String>[];
    final api = CloudApiClient(client: MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer test');
      methods.add('${request.method} ${request.url.path}');
      if (request.method == 'PUT') {
        expect(jsonDecode(request.body),
            {'fullName': 'Test', 'email': 'test@example.org', 'phone': ''});
      }
      if (request.method == 'POST') {
        expect(jsonDecode(request.body),
            {'currentPassword': 'current', 'newPassword': 'replacement'});
      }
      return http.Response(
          jsonEncode({
            'success': true,
            'data': {'id': 'manager', 'fullName': 'Test', 'role': 'FarmManager'}
          }),
          200);
    }));
    expect((await api.getProfile('test'))['id'], 'manager');
    final user = await api.updateProfile('test',
        fullName: 'Test', email: 'test@example.org', phone: '');
    expect(user.displayName, 'Test');
    await api.changePassword('test', 'current', 'replacement');
    expect(methods, [
      'GET /api/auth/me',
      'PUT /api/auth/me',
      'POST /api/auth/change-password'
    ]);
  });

  test('a rejected password change never counts as success', () async {
    final api = CloudApiClient(
        client: MockClient((_) async => http.Response(
            '{"success":false,"message":"Incorrect password"}', 400)));
    await expectLater(api.changePassword('test', 'bad', 'replacement'),
        throwsA(isA<CloudApiException>()));
  });
}
