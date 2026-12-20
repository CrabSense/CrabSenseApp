// Browser preview journal, scoped to the current tab session.
import 'dart:convert';
// ignore: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

import '../config/app_env.dart';

class PendingCrabLotStore {
  PendingCrabLotStore(this.userId, {Object? directory});
  final String userId;

  String get _storageKey {
    if (!RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(userId)) {
      throw const FormatException('Invalid user identifier');
    }
    return 'crabsense.pending-lot.$userId';
  }

  Future<Map<String, dynamic>?> load() async {
    final raw = html.window.sessionStorage[_storageKey];
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic> || data['owner'] != userId ||
        data['api'] != AppEnv.cloudApiUrl || data['key'] is! String ||
        data['payload'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid pending create journal');
    }
    return data;
  }

  Future<void> save(String key, Map<String, dynamic> payload) async {
    final existing = await load();
    if (existing != null) {
      if (existing['key'] != key || jsonEncode(existing['payload']) != jsonEncode(payload)) {
        throw StateError('Another create request is pending');
      }
      return;
    }
    html.window.sessionStorage[_storageKey] = jsonEncode({
      'owner': userId, 'api': AppEnv.cloudApiUrl, 'key': key, 'payload': payload,
    });
  }

  Future<void> clear(String key) async {
    final existing = await load();
    if (existing != null && existing['key'] == key) {
      html.window.sessionStorage.remove(_storageKey);
    }
  }
}
