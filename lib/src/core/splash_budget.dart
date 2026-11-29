import 'dart:async';

/// A deadline whose clock can be paused while the user is looking at a dialog.
class SplashBudget {
  SplashBudget(this.limit, {this.pausable = true}) {
    _arm();
  }

  final Duration limit;
  final bool pausable;

  final Completer<void> _expired = Completer<void>();
  Duration _used = Duration.zero;
  Stopwatch? _running;
  Timer? _timer;
  int _pauseDepth = 0;
  bool _closed = false;

  /// Completes when the budget runs out. Never completes after [close].
  Future<void> get expired => _expired.future;

  /// Runs [interaction] without counting its duration against the budget.
  Future<T> runPaused<T>(Future<T> Function() interaction) async {
    if (!pausable) return interaction();
    _pause();
    try {
      return await interaction();
    } finally {
      _resume();
    }
  }

  /// Stops the clock for good.
  void close() {
    _closed = true;
    _timer?.cancel();
  }

  void _arm() {
    if (_closed || _expired.isCompleted) return;
    final remaining = limit - _used;
    _running = clockStopwatch()..start();
    _timer = Timer(remaining.isNegative ? Duration.zero : remaining, () {
      if (!_closed && !_expired.isCompleted) _expired.complete();
    });
  }

  void _pause() {
    if (_pauseDepth++ > 0) return;
    _timer?.cancel();
    _used += _running?.elapsed ?? Duration.zero;
    _running = null;
  }

  void _resume() {
    if (--_pauseDepth == 0) _arm();
  }

  /// Overridable so tests can use a fake clock.
  static Stopwatch Function() clockStopwatch = Stopwatch.new;
}
