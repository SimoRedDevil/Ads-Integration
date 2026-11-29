import 'dart:async';

import '../networks/ad_network_adapter.dart';
import 'ad_types.dart';
import 'ads_events.dart';
import 'ads_logger.dart';
import 'ads_options.dart';
import 'ads_results.dart';

/// Keeps one full-screen slot loaded: waterfall, retry, expiry and showing.
class FullScreenAdController {
  FullScreenAdController({
    required this.slot,
    required this.adUnitIds,
    required this.adapter,
    required this.options,
    required this.logger,
    required this.onChanged,
    required this.now,
  });

  final AdSlot slot;
  final List<String> adUnitIds;
  final AdNetworkAdapter adapter;
  final AdsOptions options;
  final AdsLogger logger;
  final void Function() onChanged;
  final DateTime Function() now;

  /// How long to wait for the SDK to report that the ad appeared.
  static const showStartTimeout = Duration(seconds: 8);
  static const _maxRetryDelay = Duration(minutes: 2);

  FullScreenAdHandle? _ad;
  DateTime? _loadedAt;
  Future<bool>? _loading;
  Timer? _retryTimer;
  int _retries = 0;
  bool _showing = false;
  bool _disposed = false;

  /// App open ads expire after four hours; other formats after one hour.
  Duration get _lifetime => slot == AdSlot.appOpen
      ? const Duration(hours: 4)
      : const Duration(hours: 1);

  bool get isReady => _ad != null && !_isExpired;

  bool get _isExpired => now().difference(_loadedAt!) >= _lifetime;

  /// Runs one pass over the waterfall, unless an ad is already loaded.
  /// Concurrent calls share the same pass. Returns whether an ad is ready.
  Future<bool> load() {
    if (_disposed || _showing) return Future.value(false);
    if (_ad != null) {
      if (!_isExpired) return Future.value(true);
      _discard();
    }
    return _loading ??= _loadWaterfall().whenComplete(() => _loading = null);
  }

  /// Like [load], but also restarts the retry schedule.
  Future<bool> reload() {
    _retries = 0;
    return load();
  }

  Future<bool> _loadWaterfall() async {
    _retryTimer?.cancel();
    for (final unitId in adUnitIds) {
      if (_disposed) return false;
      try {
        final ad = await _loadOne(unitId);
        if (_disposed) {
          ad.dispose();
          return false;
        }
        _ad = ad;
        _loadedAt = now();
        _retries = 0;
        onChanged();
        return true;
      } catch (e) {
        logger('${slot.name} did not load ($unitId): $e');
      }
    }
    _scheduleRetry();
    return false;
  }

  Future<FullScreenAdHandle> _loadOne(String unitId) async {
    var abandoned = false;
    final request = adapter.loadFullScreen(slot, unitId).then((ad) {
      // Release an ad that arrives after the timeout.
      if (abandoned) ad.dispose();
      return ad;
    });
    try {
      return await request.timeout(options.adLoadTimeout);
    } on TimeoutException {
      abandoned = true;
      rethrow;
    }
  }

  void _scheduleRetry() {
    if (_disposed || _retries >= options.maxLoadRetries) return;
    var delay = options.retryBaseDelay * (1 << _retries.clamp(0, 10));
    if (delay > _maxRetryDelay) delay = _maxRetryDelay;
    _retries++;
    _retryTimer = Timer(delay, load);
  }

  /// Shows the loaded ad. Completes after the ad is closed.
  Future<AdShowResult> show({void Function(AdReward reward)? onReward}) async {
    if (_showing) return const AdShowResult(AdShowStatus.busy);
    if (!isReady) {
      unawaited(reload());
      return const AdShowResult(AdShowStatus.notReady);
    }
    final ad = _ad!;
    _showing = true;
    try {
      if (!await ad.isReady()) {
        return const AdShowResult(AdShowStatus.notReady);
      }
      return await _present(ad, onReward);
    } catch (e) {
      logger('${slot.name} could not be shown: $e');
      return const AdShowResult(AdShowStatus.failed);
    } finally {
      _showing = false;
      // The ad was used or is unusable: replace it.
      if (identical(_ad, ad)) _discard();
      onChanged();
      unawaited(reload());
    }
  }

  Future<AdShowResult> _present(
    FullScreenAdHandle ad,
    void Function(AdReward reward)? onReward,
  ) async {
    final result = Completer<AdShowResult>();
    AdReward? reward;

    void finish(AdShowStatus status) {
      if (!result.isCompleted) {
        result.complete(AdShowResult(status, reward: reward));
      }
    }

    // Without this, a silent SDK failure would block every later ad. The
    // timeout is cancelled once the ad appears, so viewing time is unlimited.
    final watchdog = Timer(showStartTimeout, () => finish(AdShowStatus.failed));
    try {
      await ad.show(
        FullScreenShowCallbacks(
          onShown: watchdog.cancel,
          onFailedToShow: (message) {
            logger('${slot.name} failed to show: $message');
            finish(AdShowStatus.failed);
          },
          onDismissed: () => finish(AdShowStatus.shown),
          onReward: (earned) {
            if (reward != null) return;
            reward = earned;
            try {
              onReward?.call(earned);
            } catch (e) {
              logger('The onReward callback threw: $e');
            }
          },
        ),
      );
      return await result.future;
    } finally {
      watchdog.cancel();
    }
  }

  void _discard() {
    _ad?.dispose();
    _ad = null;
    _loadedAt = null;
  }

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    // An ad on screen is released by `show` when it closes.
    if (!_showing) _discard();
  }
}
