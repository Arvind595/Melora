import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Unpacks [bytes], but never to more than [atMost]. Codes and archives come
/// from strangers, and a small one can unpack to something enormous.
///
/// Throws a [FormatException] when it would be more, or when they are damaged.
Uint8List inflate(Uint8List bytes, {required int atMost}) {
  final out = BytesBuilder(copy: false);
  final sink = ZLibDecoder(raw: true).startChunkedConversion(ByteConversionSink.from(_Limited(out, atMost)));
  for (var i = 0; i < bytes.length; i += 4096) {
    sink.add(Uint8List.sublistView(bytes, i, math.min(i + 4096, bytes.length)));
  }
  sink.close();
  return out.takeBytes();
}

class _Limited implements Sink<List<int>> {
  _Limited(this._out, this._most);
  final BytesBuilder _out;
  final int _most;

  @override
  void add(List<int> data) {
    if (_out.length + data.length > _most) throw const FormatException('Too much in here.');
    _out.add(data);
  }

  @override
  void close() {}
}
