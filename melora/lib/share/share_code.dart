import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../catalog/titles.dart' show splitYear;
import '../core/inflate.dart';
import '../core/json.dart';
import '../core/text.dart';
import '../models/described.dart';
import '../models/music.dart';

/// Where Melora lives on the web. The page there shows what is in a code to
/// people who scan it with an ordinary camera, without it leaving their phone:
/// browsers don't send what follows the "#".
const meloraWeb = 'https://arvind595.github.io/Melora/';

/// Music on its way to somebody else: a set, or a whole library with its sets.
class SharedMusic {
  const SharedMusic({required this.title, required this.items, this.about = '', this.color, this.sets = const []});

  final String title, about;
  final int? color;
  final List<SharedItem> items;

  /// Only for libraries. Each holds positions in [items].
  final List<({String name, int color, List<int> members})> sets;

  factory SharedMusic.ofSet(MusicSet set, List<LibraryItem> items) => SharedMusic(
    title: set.name,
    about: set.description,
    color: set.color,
    items: [for (final item in items) SharedItem(item.entity)],
  );

  factory SharedMusic.ofLibrary(
    String title,
    List<LibraryItem> items,
    List<MusicSet> sets, {
    bool withPersonal = false,
  }) {
    final at = {for (final (i, item) in items.indexed) item.key: i};
    return SharedMusic(
      title: title,
      items: [
        for (final item in items)
          SharedItem(
            item.entity,
            rating: withPersonal ? item.rating : 0,
            tags: withPersonal ? item.tags : const [],
            notes: withPersonal ? item.notes : '',
          ),
      ],
      sets: [
        for (final set in sets) (name: set.name, color: set.color, members: [for (final key in set.itemKeys) ?at[key]]),
      ],
    );
  }

  /// As lists for an import. Items the catalog knows carry only their id and are
  /// looked up again on the other side.
  List<DescribedList> toLists() {
    final all = [for (final item in items) item.describe()];
    if (sets.isEmpty) return [DescribedList(all, title: title, source: 'Melora')];
    final inSets = {for (final set in sets) ...set.members};
    return [
      for (final set in sets) DescribedList([for (final i in set.members) all[i]], title: set.name, source: 'Melora'),
      if (inSets.length < all.length)
        DescribedList(
          [
            for (final (i, one) in all.indexed)
              if (!inSets.contains(i)) one,
          ],
          title: 'Not in a set',
          source: 'Melora',
          isPlaylist: false,
        ),
    ];
  }

  // ----------------------------------------------------------------- packing

  static const _letter = {
    ItemType.song: 'r',
    ItemType.album: 'g',
    ItemType.artist: 'a',
    ItemType.movie: 'f',
    ItemType.show: 't',
  };

  /// Small enough for a QR code: two bytes for the length of the first part,
  /// that part as compressed JSON, and then the ids of everything the catalog
  /// knows. Those are random, so they stay as they are, 16 bytes each.
  Uint8List pack() {
    final own = [
      for (final item in items)
        if (item.entity.manual) item.entity,
    ];
    final json = {
      'n': title,
      if (about.isNotEmpty) 'd': about,
      if (color != null) 'c': colorToHex(color!).substring(1),
      // One letter for each: its kind, in capitals when it brings its own words.
      'i': _runs([
        for (final item in items)
          item.entity.manual ? _letter[item.entity.type]!.toUpperCase() : _letter[item.entity.type]!,
      ]),
      if (own.isNotEmpty)
        'm': [
          for (final entity in own)
            [
              // A movie takes its year along: "Dune (2021)".
              entity is ScreenTitle ? entity.fullName : entity.title,
              entity.credit,
              entity.links.values.firstOrNull ?? '',
              if (entity case Song(:final lengthMs?)) lengthMs ~/ 1000,
            ],
        ],
      if (sets.isNotEmpty)
        's': [
          for (final set in sets) [set.name, colorToHex(set.color).substring(1), _ranges(set.members)],
        ],
      if (items.any((i) => i.rating > 0)) 'r': items.map((i) => i.rating).join(),
      if (items.any((i) => i.tags.isNotEmpty)) 't': _tagged(),
      if (items.any((i) => i.notes.isNotEmpty))
        'o': {
          for (final (i, item) in items.indexed)
            if (item.notes.isNotEmpty) '$i': item.notes,
        },
    };
    final words = ZLibEncoder(raw: true, level: 9).convert(utf8.encode(jsonEncode(json)));
    final out = BytesBuilder()
      ..add([words.length >> 16 & 255, words.length >> 8 & 255, words.length & 255])
      ..add(words);
    for (final item in items) {
      if (item.entity.manual) continue;
      final id = item.entity.mbid.replaceAll('-', '');
      out.add([for (var i = 0; i < 32; i += 2) int.parse(id.substring(i, i + 2), radix: 16)]);
    }
    return out.toBytes();
  }

  /// "rrrga" as "r3ga".
  static String _runs(List<String> letters) {
    final out = StringBuffer();
    for (var i = 0; i < letters.length;) {
      var end = i;
      while (end < letters.length && letters[end] == letters[i]) {
        end++;
      }
      out.write(end - i == 1 ? letters[i] : '${letters[i]}${end - i}');
      i = end;
    }
    return '$out';
  }

  Map<String, String> _tagged() {
    final byTag = <String, List<int>>{};
    for (final (i, item) in items.indexed) {
      for (final tag in item.tags) {
        (byTag[tag] ??= []).add(i);
      }
    }
    return {for (final MapEntry(:key, :value) in byTag.entries) key: _ranges(value)};
  }

  /// "0-3 7 9-12", since neighbours in a library are often neighbours in a set.
  static String _ranges(List<int> numbers) {
    final out = <String>[];
    for (var i = 0; i < numbers.length; i++) {
      final from = numbers[i];
      while (i + 1 < numbers.length && numbers[i + 1] == numbers[i] + 1) {
        i++;
      }
      out.add(numbers[i] == from ? '$from' : '$from-${numbers[i]}');
    }
    return out.join(' ');
  }

  static List<int> _numbers(Object? ranges, int limit, _Room room) {
    final out = <int>[];
    for (final part in (asString(ranges) ?? '').split(' ')) {
      if (part.split('-').map(int.tryParse).toList() case [final from?, ...final rest]) {
        final to = math.min(rest.firstOrNull ?? from, limit - 1);
        for (var i = math.max(from, 0); i <= to && room.left > 0; i++, room.left--) {
          out.add(i);
        }
      }
    }
    return out;
  }

  static const _mostUnpacked = 24 * 1024 * 1024;

  static const _mostItems = 40000;

  /// Null when [bytes] are not music from Melora.
  static SharedMusic? unpack(Uint8List bytes) {
    if (bytes.length < 4) return null;
    final length = bytes[0] << 16 | bytes[1] << 8 | bytes[2];
    if (length + 3 > bytes.length) return null;
    final Map<String, Object?>? json;
    try {
      json = asMap(
        jsonDecode(utf8.decode(inflate(Uint8List.sublistView(bytes, 3, 3 + length), atMost: _mostUnpacked))),
      );
    } on FormatException {
      return null;
    }
    final title = asText(json?['n']);
    if (json == null || title == null) return null;

    final types = {for (final MapEntry(:key, :value) in _letter.entries) value: key};
    final own = asList(json['m']).map(asList).iterator;
    final ids = Uint8List.sublistView(bytes, 3 + length);
    var at = 0;
    final described = <Described>[];
    for (final run in RegExp(r'([a-zA-Z])(\d*)').allMatches(asString(json['i']) ?? '')) {
      final letter = run[1]!, type = types[letter.toLowerCase()];
      final count = int.tryParse(run[2]!) ?? 1;
      if (type == null || described.length + count > _mostItems) return null;
      for (var i = 0; i < count; i++) {
        if (letter == letter.toLowerCase()) {
          if (at + 16 > ids.length) return null;
          final hex = [for (var b = 0; b < 16; b++) ids[at + b].toRadixString(16).padLeft(2, '0')].join();
          at += 16;
          final id = [(0, 8), (8, 12), (12, 16), (16, 20), (20, 32)].map((p) => hex.substring(p.$1, p.$2)).join('-');
          described.add(Described(type: type, title: '', mbid: id));
        } else {
          final words = own.moveNext() ? own.current : const <Object?>[];
          final name = words.isEmpty ? null : asText(words[0]);
          if (name == null) return null;
          final link = words.length > 2 ? asText(words[2]) : null;
          final dated = type.isMusic ? null : splitYear(name, inBrackets: true);
          described.add(
            Described(
              type: type,
              title: dated?.name ?? name,
              date: dated?.year.toString(),
              artists: [if (words.length > 1) ?asText(words[1])],
              url: link != null && isWebUrl(link) ? link : null,
              lengthMs: words.length > 3 ? (asInt(words[3]) ?? 0) * 1000 : null,
            ),
          );
        }
      }
    }

    final ratings = asString(json['r']) ?? '';
    final notes = asMap(json['o']) ?? const {};
    final tags = List.generate(described.length, (_) => <String>[]);
    final room = _Room();
    asMap(json['t'])?.forEach((tag, where) {
      for (final i in _numbers(where, described.length, room)) {
        tags[i].add(normalizeTag(tag));
      }
    });
    return SharedMusic(
      title: title,
      about: asText(json['d']) ?? '',
      color: colorFromJson('#${asString(json['c']) ?? ''}'),
      items: [
        for (final (i, one) in described.indexed)
          SharedItem.read(
            one,
            rating: i < ratings.length ? (int.tryParse(ratings[i]) ?? 0).clamp(0, 5) : 0,
            tags: tags[i],
            notes: asString(notes['$i']) ?? '',
          ),
      ],
      sets: [
        for (final set in asList(json['s']).map(asList))
          if (set.length > 2)
            (
              name: asText(set[0]) ?? 'Set',
              color: colorFromJson('#${asString(set[1]) ?? ''}') ?? MusicSet.defaultColor,
              members: _numbers(set[2], described.length, room),
            ),
      ],
    );
  }
}

/// How many places in sets and under tags one code can fill. Far more than any
/// library has, where a stranger's code could ask for billions.
class _Room {
  int left = 500000;
}

class SharedItem {
  SharedItem(this.entity, {this.rating = 0, this.tags = const [], this.notes = ''}) : _described = null;
  SharedItem.read(Described this._described, {this.rating = 0, this.tags = const [], this.notes = ''})
    : entity = _described.asEntity();

  final MusicEntity entity;
  final Described? _described;
  final int rating;
  final List<String> tags;
  final String notes;

  Described describe() => Described(
    type: entity.type,
    // Of what the catalog knows, only the id was sent.
    title: _described?.title ?? entity.title,
    artists: _described?.artists ?? [?asText(entity.credit)],
    date: entity is ScreenTitle ? entity.date : null,
    mbid: entity.manual && _described?.mbid == null ? null : entity.mbid,
    url: _described == null ? entity.links.values.firstOrNull : _described.url,
    lengthMs: _described?.lengthMs,
    rating: rating,
    tags: tags,
    notes: notes,
  );
}

/// Turns packed music into the text of one QR code, or of several that are
/// shown one after the other.
class ShareCode {
  const ShareCode._();

  static const _page = '$meloraWeb#M1';
  static final _single = RegExp('${RegExp.escape(meloraWeb)}#M1([A-Z2-7]+)\$', caseSensitive: false);

  /// What fits in one code that a phone still reads well from a screen.
  static const mostBytes = 1000;

  /// The code as an address. Null when there is too much for one.
  static String? single(Uint8List packed) => packed.length > mostBytes ? null : '$_page${base32(packed)}';

  static bool isOurs(String text) => _single.hasMatch(text.trim()) || CodeStream.isFrame(text);

  static SharedMusic? read(String text) {
    final data = _single.firstMatch(text.trim())?[1];
    final bytes = data == null ? null : fromBase32(data.toUpperCase());
    return bytes == null ? null : SharedMusic.unpack(bytes);
  }

  // The QR alphabet has capitals and digits only. In base 32 the data uses
  // that dense mode, and stays intact inside a web address.
  static const _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  static String base32(List<int> bytes) {
    final out = StringBuffer();
    var buffer = 0, bits = 0;
    for (final byte in bytes) {
      buffer = (buffer << 8 | byte) & 0xffff;
      bits += 8;
      while (bits >= 5) {
        bits -= 5;
        out.write(_alphabet[buffer >> bits & 31]);
      }
    }
    if (bits > 0) out.write(_alphabet[buffer << (5 - bits) & 31]);
    return out.toString();
  }

  static Uint8List? fromBase32(String text) {
    final out = BytesBuilder();
    var buffer = 0, bits = 0;
    for (final unit in text.codeUnits) {
      final value = _alphabet.indexOf(String.fromCharCode(unit));
      if (value < 0) return null;
      buffer = (buffer << 5 | value) & 0xffff;
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        out.addByte(buffer >> bits & 0xff);
      }
    }
    return out.toBytes();
  }
}

/// Large libraries as a stream of codes.
///
/// The data is cut into pieces. The first codes each hold one of them, all later
/// ones a mixture of about half of them. Every code the camera catches is one
/// equation, and with as many equations as pieces everything can be worked out.
/// So it doesn't matter which codes were missed, or where the watching began.
class CodeStream {
  CodeStream(this.packed) : _id = _sum(packed), pieces = (packed.length / size).ceil();

  final Uint8List packed;
  final String _id;
  final int pieces;

  /// Bytes in each code. Small codes are read faster and from further away.
  static const size = 260;

  /// Beyond this many codes, sending a file makes more sense.
  static const most = 2000;

  static final _frame = RegExp(r'^MELORA:([A-Z2-7]{6}):(\d+):(\d+):(\d+):([A-Z2-7]+)$');

  static bool isFrame(String text) => _frame.hasMatch(text);

  static String _sum(List<int> bytes) => ShareCode.base32(sha1.convert(bytes).bytes.take(4).toList()).substring(0, 6);

  /// The [n]th code. They go on without an end, but start again after a while.
  String frame(int n) {
    final at = n % (pieces * 6);
    final data = Uint8List(size);
    for (final piece in mixture(at, pieces)) {
      _mix(data, piece);
    }
    return 'MELORA:$_id:$pieces:${packed.length}:$at:${ShareCode.base32(data)}';
  }

  void _mix(Uint8List into, int piece) {
    final from = piece * size;
    for (var i = 0; i < size && from + i < packed.length; i++) {
      into[i] ^= packed[from + i];
    }
  }

  /// Which pieces are in the code at [at]. Both sides work it out by themselves.
  static List<int> mixture(int at, int pieces) {
    if (at < pieces) return [at];
    final dice = _Dice(at * 65599 + pieces);
    final chosen = <int>[];
    var bits = 0;
    for (var i = 0; i < pieces; i++) {
      if (i & 31 == 0) bits = dice.next();
      if (bits >> (i & 31) & 1 == 1) chosen.add(i);
    }
    return chosen.isEmpty ? [at % pieces] : chosen;
  }
}

/// Random numbers that are the same everywhere, 32 bits at a time.
///
/// The multiplications matter. Generators made of shifts alone, such as
/// xorshift, only ever give 32 independent mixtures, however many are asked for.
class _Dice {
  _Dice(this._state);
  int _state;
  static const _all = 0xffffffff;

  int next() {
    _state = (_state + 0x9e3779b9) & _all;
    var x = _state;
    x = ((x ^ x >> 16) * 0x85ebca6b) & _all;
    x = ((x ^ x >> 13) * 0xc2b2ae35) & _all;
    return x ^ x >> 16;
  }
}

/// Puts a [CodeStream] together again from the codes a camera happened to catch.
class CodeCollector {
  String? _id;
  int _length = 0, _pieces = 0;

  /// The equations so far, solved as far as they go: each is the only one that
  /// contains the piece it is filed under. The first [_words] numbers say which
  /// pieces are in it, the rest is data.
  final _rows = <int, Uint32List>{};
  int _words = 0;

  int get pieces => _pieces;

  /// How much is known, from 0 to 1.
  double get progress => _pieces == 0 ? 0 : _rows.length / _pieces;

  /// Takes in the text of one code. Returns the music once it is complete.
  SharedMusic? add(String text) {
    final m = CodeStream._frame.firstMatch(text);
    if (m == null) return null;
    final id = m[1]!, pieces = int.parse(m[2]!), length = int.parse(m[3]!), at = int.parse(m[4]!);
    final data = ShareCode.fromBase32(m[5]!);
    if (data == null || data.length != CodeStream.size) return null;
    if (pieces < 1 || pieces > CodeStream.most || length > pieces * CodeStream.size) return null;
    if (id != _id || pieces != _pieces) {
      // A different library is being shown now.
      _id = id;
      _length = length;
      _pieces = pieces;
      _words = (pieces + 31) ~/ 32;
      _rows.clear();
    }
    if (_rows.length < _pieces) _learn(at, data);
    if (_rows.length < _pieces) return null;

    final all = BytesBuilder();
    for (var i = 0; i < _pieces; i++) {
      all.add(Uint8List.sublistView(_rows[i]!, _words));
    }
    final packed = Uint8List.sublistView(all.toBytes(), 0, _length);
    final right = CodeStream._sum(packed) == _id;
    _id = null;
    return right ? SharedMusic.unpack(packed) : null;
  }

  void _learn(int at, Uint8List data) {
    final row = Uint32List(_words + CodeStream.size ~/ 4);
    for (final piece in CodeStream.mixture(at, _pieces)) {
      row[piece >> 5] |= 1 << (piece & 31);
    }
    Uint8List.sublistView(row, _words).setAll(0, data);
    // Take out what is known already.
    _rows.forEach((piece, known) {
      if (row[piece >> 5] >> (piece & 31) & 1 == 1) _mix(row, known);
    });
    // Whatever is left tells something new about one more piece.
    var found = -1;
    for (var i = 0; i < _pieces && found < 0; i++) {
      if (row[i >> 5] >> (i & 31) & 1 == 1) found = i;
    }
    if (found < 0) return;
    for (final other in _rows.values) {
      if (other[found >> 5] >> (found & 31) & 1 == 1) _mix(other, row);
    }
    _rows[found] = row;
  }

  static void _mix(Uint32List into, Uint32List from) {
    for (var i = 0; i < into.length; i++) {
      into[i] ^= from[i];
    }
  }
}
