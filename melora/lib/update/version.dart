/// A version such as 1.2.0 or 1.3.0-beta.2, ordered as on semver.org.
class Version implements Comparable<Version> {
  const Version(this.major, this.minor, this.patch, [this.pre = const []]);
  final int major, minor, patch;

  /// What follows the dash. Empty for finished versions.
  final List<String> pre;

  static final _shape = RegExp(r'^v?(\d+)\.(\d+)(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+.*)?$');

  static Version? parse(String text) {
    final m = _shape.firstMatch(text.trim());
    if (m == null) return null;
    return Version(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3] ?? '0'), m[4]?.split('.') ?? const []);
  }

  bool get isBeta => pre.isNotEmpty;

  @override
  int compareTo(Version other) {
    for (final (a, b) in [(major, other.major), (minor, other.minor), (patch, other.patch)]) {
      if (a != b) return a.compareTo(b);
    }
    // A finished version comes after its own betas.
    if (pre.isEmpty || other.pre.isEmpty) return pre.isEmpty == other.pre.isEmpty ? 0 : (pre.isEmpty ? 1 : -1);
    for (var i = 0; i < pre.length && i < other.pre.length; i++) {
      final a = int.tryParse(pre[i]), b = int.tryParse(other.pre[i]);
      final order = a != null && b != null
          ? a.compareTo(b)
          : (a != null ? -1 : (b != null ? 1 : pre[i].compareTo(other.pre[i])));
      if (order != 0) return order;
    }
    return pre.length.compareTo(other.pre.length);
  }

  bool operator >(Version other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) => other is Version && compareTo(other) == 0;
  @override
  int get hashCode => Object.hash(major, minor, patch, pre.join('.'));

  @override
  String toString() => '$major.$minor.$patch${pre.isEmpty ? '' : '-${pre.join('.')}'}';
}
