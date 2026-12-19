import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// DPAPI runs under the signed-in Windows user, without a machine-wide key.
abstract final class WindowsSessionCipher {
  static const _uiForbidden = 1;

  static String seal(String text) =>
      base64Encode(_transform(utf8.encode(text), true));
  static String open(String value) =>
      utf8.decode(_transform(base64Decode(value), false));

  static Uint8List _transform(List<int> data, bool protect) {
    if (data.isEmpty) throw const FormatException('Empty session');
    final input = calloc<CRYPT_INTEGER_BLOB>();
    final output = calloc<CRYPT_INTEGER_BLOB>();
    final buffer = calloc<Uint8>(data.length);
    try {
      buffer.asTypedList(data.length).setAll(0, data);
      input.ref.cbData = data.length;
      input.ref.pbData = buffer;
      final ok = protect
          ? CryptProtectData(
              input, nullptr, nullptr, nullptr, nullptr, _uiForbidden, output)
          : CryptUnprotectData(
              input, nullptr, nullptr, nullptr, nullptr, _uiForbidden, output);
      if (ok == 0) throw const FormatException('Cannot unlock Windows session');
      return Uint8List.fromList(
          output.ref.pbData.asTypedList(output.ref.cbData));
    } finally {
      if (output.ref.pbData != nullptr) {
        output.ref.pbData
            .asTypedList(output.ref.cbData)
            .fillRange(0, output.ref.cbData, 0);
        LocalFree(output.ref.pbData);
      }
      buffer.asTypedList(data.length).fillRange(0, data.length, 0);
      calloc.free(buffer);
      calloc.free(input);
      calloc.free(output);
    }
  }
}
