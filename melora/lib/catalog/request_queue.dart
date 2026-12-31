import 'dart:async';

class CancelledException implements Exception {
  const CancelledException();
  @override
  String toString() => 'The request was cancelled.';
}

/// Cancels work that is queued or under way, such as a search the user has
/// already typed past.
class CancelToken {
  final _done = Completer<void>();

  bool get isCancelled => _done.isCompleted;
  Future<void> get whenCancelled => _done.future;

  void cancel() {
    if (!_done.isCompleted) _done.complete();
  }

  void throwIfCancelled() {
    if (isCancelled) throw const CancelledException();
  }
}

class _Job {
  _Job(this.priority, this.order, this.run, this.drop);
  final int priority, order;
  final void Function() run;
  final void Function() drop;
}

/// Starts at most one task per [interval]. MusicBrainz allows one request a
/// second per client, so every call goes through one of these.
///
/// Cancelled tasks leave the queue without using up a turn. Higher priorities
/// run first; background work uses negative ones.
class RequestQueue {
  RequestQueue(this.interval, {this.source = 'The music database', DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Duration interval;

  /// Who is asked, for telling the user when it doesn't work.
  final String source;
  final DateTime Function() _now;

  final _jobs = <_Job>[];
  DateTime? _nextStart;
  Timer? _timer;
  int _order = 0;

  int get pending => _jobs.length;

  Future<T> schedule<T>(Future<T> Function() task, {int priority = 0, CancelToken? cancel}) {
    if (cancel?.isCancelled ?? false) return Future.error(const CancelledException());
    final result = Completer<T>();
    late final _Job job;
    job = _Job(priority, _order++, () => result.complete(Future.sync(task)), () {
      if (_jobs.remove(job)) result.completeError(const CancelledException());
    });
    cancel?.whenCancelled.then((_) => job.drop());
    _jobs
      ..add(job)
      ..sort((a, b) => b.priority != a.priority ? b.priority.compareTo(a.priority) : a.order.compareTo(b.order));
    _pump();
    return result.future;
  }

  /// Holds off the next start, for example after the server said it was busy.
  void backOff(Duration delay) {
    final until = _now().add(delay);
    if (_nextStart == null || until.isAfter(_nextStart!)) _nextStart = until;
    _timer?.cancel();
    _timer = null;
    _pump();
  }

  void _pump() {
    if (_timer != null || _jobs.isEmpty) return;
    final wait = _nextStart?.difference(_now()) ?? Duration.zero;
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () {
      _timer = null;
      if (_jobs.isNotEmpty) {
        _nextStart = _now().add(interval);
        _jobs.removeAt(0).run();
      }
      _pump();
    });
  }

  void close() {
    _timer?.cancel();
    for (final job in List.of(_jobs)) {
      job.drop();
    }
  }
}
