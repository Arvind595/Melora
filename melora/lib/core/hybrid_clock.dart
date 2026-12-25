/// Hybrid logical clock.
///
/// Every edit is stamped with one of these so two devices can agree on which
/// edit came last. A stamp is wall-clock time plus a counter and the device's
/// id, written as a fixed-width string: comparing two stamps as plain text
/// compares them in time order.
///
/// The clock never runs backwards and always moves past any stamp it has seen,
/// so an edit made after a sync wins over what was synced, even when this
/// device's own clock is slow.
class HybridClock {
  HybridClock({required this.node, int Function()? wallMillis})
    : assert(node.length == nodeLength),
      _wall = wallMillis ?? _systemMillis;

  /// Six base-36 characters identifying this install.
  final String node;
  final int Function() _wall;

  int _millis = 0;
  int _counter = 0;

  static const nodeLength = 6;
  static const _millisLength = 9;
  static const _counterLength = 3;
  static const _maxCounter = 36 * 36 * 36 - 1;
  static const stampLength = _millisLength + _counterLength + nodeLength;

  static final _shape = RegExp(r'^[0-9a-z]{18}$');

  static int _systemMillis() => DateTime.now().millisecondsSinceEpoch;

  /// A new stamp, later than every stamp issued or observed so far.
  String tick() {
    final wall = _wall();
    if (wall > _millis) {
      _millis = wall;
      _counter = 0;
    } else if (_counter < _maxCounter) {
      _counter++;
    } else {
      _millis++;
      _counter = 0;
    }
    return _digits(_millis, _millisLength) + _digits(_counter, _counterLength) + node;
  }

  /// Moves the clock past [stamp], which came from another device.
  void observe(String stamp) {
    if (!isValid(stamp)) return;
    final millis = millisOf(stamp);
    final counter = int.parse(stamp.substring(_millisLength, _millisLength + _counterLength), radix: 36);
    if (millis > _millis || (millis == _millis && counter > _counter)) {
      _millis = millis;
      _counter = counter;
    }
  }

  static bool isValid(String stamp) => _shape.hasMatch(stamp);

  /// The wall-clock part of a stamp, for showing "edited 2 days ago".
  static int millisOf(String stamp) => int.parse(stamp.substring(0, _millisLength), radix: 36);

  static String _digits(int value, int width) => value.toRadixString(36).padLeft(width, '0');
}
