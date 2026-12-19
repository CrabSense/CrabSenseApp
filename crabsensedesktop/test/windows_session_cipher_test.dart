import 'dart:io';
import 'package:crab_farm_monitor_desktop/services/windows_session_cipher.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('Windows DPAPI encrypts and authenticates saved sessions', () {
    const value = 'session-12345';
    final encrypted = WindowsSessionCipher.seal(value);
    expect(encrypted, isNot(contains(value)));
    expect(WindowsSessionCipher.open(encrypted), value);
    expect(() => WindowsSessionCipher.open('AAAA'), throwsFormatException);
  }, skip: !Platform.isWindows);
}
