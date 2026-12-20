import 'dart:convert';
import 'dart:io';

import '../config/app_env.dart';
import 'windows_session_cipher.dart';

/// A per-Windows-user encrypted journal. Never stores authentication tokens.
class PendingCrabLotStore {
  PendingCrabLotStore(this.userId, {Directory? directory}) : _directory = directory;
  final Directory? _directory;
  final String userId;

  Future<File> _file() async {
    if (!RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(userId)) {
      throw const FormatException('Invalid user identifier');
    }
    final root = Platform.environment['APPDATA'];
    if (!Platform.isWindows || (_directory == null && (root == null || root.isEmpty))) {
      throw const FileSystemException('Windows profile unavailable');
    }
    final dir = _directory ?? Directory('$root/CrabSense/pending-lots');
    await dir.create(recursive: true);
    return File('${dir.path}/$userId.json');
  }

  Future<Map<String, dynamic>?> load() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final data = jsonDecode(WindowsSessionCipher.open(await file.readAsString()));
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
        throw const FileSystemException('Another create request is pending');
      }
      return;
    }
    final file = await _file();
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(WindowsSessionCipher.seal(jsonEncode({
      'owner': userId, 'api': AppEnv.cloudApiUrl, 'key': key, 'payload': payload,
    })), flush: true);
    await temporary.rename(file.path);
  }

  Future<void> clear(String key) async {
    final existing = await load();
    if (existing == null || existing['key'] != key) return;
    await (await _file()).delete();
  }
}
