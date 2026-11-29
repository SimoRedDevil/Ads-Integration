import '../config/ads_config_repository.dart';
import '../consent/consent_gateway.dart';
import 'ad_types.dart';
import 'ads_events.dart';

/// Why `AdsManager.initialize` returned.
enum AdsInitStatus {
  /// Every preload finished, successfully or not.
  completed,

  /// The splash timeout expired. Loading continues in the background.
  timedOut,

  /// No remote, cached or fallback config was usable.
  noConfig,

  /// The config disables every ad slot.
  noAdsConfigured,

  /// Consent does not allow requesting ads.
  consentDenied,

  /// Ads are turned off through `adsRemoved`.
  adsRemoved,

  /// Initialization failed unexpectedly.
  failed,
}

/// The outcome of `AdsManager.initialize`.
class AdsInitResult {
  const AdsInitResult({
    required this.status,
    required this.elapsed,
    this.readySlots = const {},
    this.configSource,
    this.consent,
  });

  final AdsInitStatus status;

  /// Wall-clock time spent, including time the user spent on dialogs.
  final Duration elapsed;

  /// The slots that had an ad ready when `initialize` returned.
  final Set<AdSlot> readySlots;

  final AdsConfigSource? configSource;
  final ConsentOutcome? consent;

  @override
  String toString() =>
      'AdsInitResult(${status.name}, ${elapsed.inMilliseconds}ms, '
      'ready: ${readySlots.map((s) => s.name).join(', ')}, '
      'config: ${configSource?.name})';
}

/// The outcome of a request to show a full-screen ad.
enum AdShowStatus {
  /// The ad was shown and has been closed.
  shown,

  /// No ad was loaded. A new load has been started.
  notReady,

  /// The slot is turned off, or ads are unavailable.
  disabled,

  /// Another full-screen ad is on screen.
  busy,

  /// Blocked by `minInterstitialInterval`.
  frequencyCapped,

  /// The SDK failed to present the ad.
  failed,
}

/// The result of a `show*Ad` call. The future completes after the ad closes.
class AdShowResult {
  const AdShowResult(this.status, {this.reward});

  final AdShowStatus status;

  /// Set when the user earned the reward of a rewarded ad.
  final AdReward? reward;

  bool get wasShown => status == AdShowStatus.shown;

  bool get earnedReward => reward != null;

  @override
  String toString() => 'AdShowResult(${status.name}, reward: $reward)';
}
