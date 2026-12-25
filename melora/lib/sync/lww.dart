import '../core/hybrid_clock.dart';

/// Last-writer-wins records: the data model that makes sync conflict-free.
///
/// A record is a bag of named fields, each carrying the stamp of its last edit.
/// Joining two copies keeps the later value of every field, so the result does
/// not depend on the order devices sync in, or on how often they do. Editing
/// different fields of one song on two devices keeps both edits.
class Register {
  const Register(this.value, this.stamp);

  /// Any JSON value.
  final Object? value;
  final String stamp;

  /// Whether this register replaces [other]. A stamp names one edit made on one
  /// device, so equal stamps mean equal values.
  bool beats(Register other) => stamp.compareTo(other.stamp) > 0;
}

class LwwRecord {
  const LwwRecord({this.cut, this.fields = const {}});

  /// Everything stamped at or before this moment was deleted.
  final String? cut;
  final Map<String, Register> fields;

  bool get isTombstone => fields.isEmpty;

  Object? operator [](String field) => fields[field]?.value;

  LwwRecord withField(String name, Register register) => LwwRecord(cut: cut, fields: {...fields, name: register});

  /// The stamp of the latest edit or deletion.
  String get latest {
    var max = cut ?? '';
    for (final register in fields.values) {
      if (register.stamp.compareTo(max) > 0) max = register.stamp;
    }
    return max;
  }

  static LwwRecord join(LwwRecord a, LwwRecord b) {
    final cut = _later(a.cut, b.cut);
    final fields = <String, Register>{};
    for (final source in [a.fields, b.fields]) {
      source.forEach((name, register) {
        if (cut != null && register.stamp.compareTo(cut) <= 0) return;
        final current = fields[name];
        if (current == null || register.beats(current)) fields[name] = register;
      });
    }
    return LwwRecord(cut: cut, fields: fields);
  }

  /// Whether both sides hold the same edits.
  bool sameAs(LwwRecord other) =>
      cut == other.cut &&
      fields.length == other.fields.length &&
      fields.entries.every((e) => other.fields[e.key]?.stamp == e.value.stamp);

  static String? _later(String? a, String? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.compareTo(b) >= 0 ? a : b;
  }

  Map<String, Object?> toJson() => {
    if (cut != null) 'cut': cut,
    if (fields.isNotEmpty)
      'f': {
        for (final e in fields.entries) e.key: [e.value.value, e.value.stamp],
      },
  };

  /// Reads a stored or downloaded record, dropping anything malformed.
  static LwwRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final rawCut = json['cut'];
    final cut = rawCut is String && HybridClock.isValid(rawCut) ? rawCut : null;
    final fields = <String, Register>{};
    final rawFields = json['f'];
    if (rawFields is Map) {
      rawFields.forEach((name, entry) {
        if (name is! String || entry is! List || entry.length != 2) return;
        final stamp = entry[1];
        if (stamp is! String || !HybridClock.isValid(stamp)) return;
        if (cut != null && stamp.compareTo(cut) <= 0) return;
        fields[name] = Register(entry[0], stamp);
      });
    }
    if (cut == null && fields.isEmpty) return null;
    return LwwRecord(cut: cut, fields: fields);
  }
}

typedef RecordMap = Map<String, LwwRecord>;
