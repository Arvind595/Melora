import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

final _random = Random.secure();

/// A random version 4 UUID.
String newUuid() => _uuid([for (var i = 0; i < 16; i++) _random.nextInt(256)], 4);

/// Always the same UUID for the same [name]: version 5, as in RFC 9562.
String uuidFor(String name) {
  // A namespace of Melora's own.
  const space = [0x6d, 0x65, 0x6c, 0x6f, 0x72, 0x61, 0x4d, 0x55, 0x8a, 0x1c, 0x5e, 0x72, 0x39, 0xd4, 0x07, 0xb6];
  return _uuid(sha1.convert([...space, ...utf8.encode(name)]).bytes.sublist(0, 16), 5);
}

String _uuid(List<int> source, int version) {
  final bytes = [...source];
  bytes[6] = (bytes[6] & 0x0f) | (version << 4);
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// [length] random base-36 characters.
String newToken(int length) => String.fromCharCodes([
  for (var i = 0; i < length; i++) '0123456789abcdefghijklmnopqrstuvwxyz'.codeUnitAt(_random.nextInt(36)),
]);
