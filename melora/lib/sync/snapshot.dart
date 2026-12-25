import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/json.dart';
import 'lww.dart';

/// The file cannot be read by this version. Uploading over it would lose data.
class NewerSnapshotException implements Exception {
  const NewerSnapshotException();
}

/// The library as one compressed file, the way it is kept in Google Drive.
abstract final class Snapshot {
  static const _format = 'melora-sync', version = 1;

  static Uint8List encode(RecordMap records, {required String device, required DateTime at}) {
    final json = jsonEncode({
      'format': _format,
      'version': version,
      'device': device,
      'savedAt': at.toUtc().toIso8601String(),
      'records': {for (final e in records.entries) e.key: e.value.toJson()},
    });
    return Uint8List.fromList(gzip.encode(utf8.encode(json)));
  }

  /// Throws a [FormatException] when [bytes] is not a Melora file.
  static RecordMap decode(Uint8List bytes) {
    final Map<String, Object?>? json;
    try {
      json = asMap(jsonDecode(utf8.decode(gzip.decode(bytes))));
    } on FormatException {
      rethrow;
    } on Exception {
      throw const FormatException('Not a compressed file.');
    }
    if (json == null || json['format'] != _format) throw const FormatException('Not a Melora library.');
    final found = asInt(json['version']);
    if (found == null) throw const FormatException('Unknown version.');
    if (found > version) throw const NewerSnapshotException();
    final raw = asMap(json['records']);
    if (raw == null) throw const FormatException('No records.');
    return {for (final MapEntry(:key, :value) in raw.entries) key: ?LwwRecord.fromJson(value)};
  }
}
