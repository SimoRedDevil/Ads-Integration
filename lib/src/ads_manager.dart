import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'config/ads_config.dart';
import 'config/ads_config_repository.dart';
import 'consent/consent_gateway.dart';
import 'consent/ump_consent_gateway.dart';
import 'core/ad_types.dart';
import 'core/ads_events.dart';
import 'core/ads_logger.dart';
import 'core/ads_options.dart';
import 'core/ads_results.dart';
import 'core/full_screen_ad_controller.dart';
import 'core/splash_budget.dart';
import 'networks/ad_network_adapter.dart';
import 'networks/admob_adapter.dart';
import 'networks/applovin_adapter.dart';

typedef _AdapterFactory =
    AdNetworkAdapter Function(
      AdNetwork network,
      AdsOptions options,
      AdsEventListener emit,
    );

/// The entry point of the package. Use [AdsManager.instance].
///
/// It notifies its listeners whenever ad availability changes.
class AdsManager extends ChangeNotifier {
  AdsManager._({
    ConsentGateway? consent,
    this._cache,
    this._httpClientFactory,
    _AdapterFactory? adapterFactory,
    DateTime Function()? now,
  }) : _injectedConsent = consent,
       _adapterFactory = adapterFactory ?? _defaultAdapter,
       _now = now ?? DateTime.now;

  /// A manager with replaceable dependencies, for tests.
  @visibleForTesting
  factory AdsManager.forTesting({
    required ConsentGateway consent,
    required AdsConfigCache cache,
    required http.Client Function() httpClientFactory,
    required AdNetworkAdapter Function(
      AdNetwork network,
      AdsOptions options,
      AdsEventListener emit,
    )
    adapterFactory,
    DateTime Function()? now,
  }) => AdsManager._(
    consent: consent,
    cache: cache,
    httpClientFactory: httpClientFactory,
    adapterFactory: adapterFactory,
    now: now,
  );

  static const _sdkStartTimeout = Duration(seconds: 60);

  static final AdsManager instance = AdsManager._();

  static AdNetworkAdapter _defaultAdapter(
    AdNetwork network,
    AdsOptions options,
    AdsEventListener emit,
  ) => switch (network) {
    AdNetwork.admob => AdMobAdapter(options, emit),
    AdNetwork.applovin => AppLovinAdapter(options, emit),
  };

  final ConsentGateway? _injectedConsent;
  final AdsConfigCache? _cache;
  final http.Client Function()? _httpClientFactory;
  final _AdapterFactory _adapterFactory;
  final DateTime Function() _now;

  final AdsLogger _logger = AdsLogger();
  late final ConsentGateway _consent =
      _injectedConsent ?? UmpConsentGateway(_logger);

  AdsOptions? _options;
  Future<AdsInitResult>? _initialization;
  Future<void>? _pipeline;
  AdsConfig? _config;
  AdsConfigSource? _configSource;
  ConsentOutcome? _consentOutcome;
  AdsInitStatus? _blocker;

  final Map<AdNetwork, AdNetworkAdapter> _adapters = {};
  final Map<AdNetwork, Future<void>> _adapterStarts = {};
  final Set<AdNetwork> _activeNetworks = {};
  final Map<AdSlot, FullScreenAdController> _fullScreen = {};
  _PreloadedInline? _banner;
  _PreloadedInline? _native;

  /// Banner and native preloads that succeeded, including those a widget has
  /// already taken.
  final Set<AdSlot> _fetchedInline = {};

  /// Invalidates work started before ads were torn down.
  int _generation = 0;

  bool _adsRemoved = false;
  bool _launchFinished = false;
  bool _presenting = false;
  bool _disposed = false;
  DateTime? _lastInterstitialClosedAt;
  DateTime? _lastAdClickAt;
  DateTime? _backgroundedAt;
  bool _skipNextResume = false;
  AppLifecycleListener? _lifecycle;

  /// Set to `true` while an app open ad would be disruptive, for example
  /// during a purchase, a permission prompt or a share sheet.
  bool suppressAppOpenAdOnResume = false;

  bool get isInitialized => _launchFinished;

  bool get adsRemoved => _adsRemoved;

  /// Whether a full-screen ad is on screen.
  bool get isShowingFullScreenAd => _presenting;

  /// The active config, or `null` before it is loaded.
  AdsConfig? get config => _config;

  AdsOptions? get options => _options;

  /// The result of consent gathering, or `null` before it ran.
  ConsentOutcome? get consent => _consentOutcome;

  bool get isAppOpenAdReady => _isReady(AdSlot.appOpen);

  bool get isInterstitialReady => _isReady(AdSlot.interstitial);

  bool get isRewardedAdReady => _isReady(AdSlot.rewarded);

  bool _isReady(AdSlot slot) => _fullScreen[slot]?.isReady ?? false;

  /// Whether [slot] is configured and its network has started.
  bool isSlotEnabled(AdSlot slot) {
    final network = _config?.networkFor(slot);
    return !_adsRemoved && network != null && _activeNetworks.contains(network);
  }

  /// Loads the config, gathers consent, starts the SDKs and preloads ads.
  ///
  /// Await this on your splash screen, after the first `runApp`. It completes
  /// when every preload has finished or after `AdsOptions.splashTimeout`, and
  /// it never throws. Later calls return the first call's future.
  ///
  /// With [adsRemoved] set to `true` (a paying user), nothing is requested and
  /// no consent dialog is shown.
  Future<AdsInitResult> initialize(
    AdsOptions options, {
    bool adsRemoved = false,
  }) => _initialization ??= _initialize(options, adsRemoved);

  Future<AdsInitResult> _initialize(AdsOptions options, bool adsRemoved) async {
    final stopwatch = Stopwatch()..start();
    _options = options;
    _logger.enabled = options.enableLogging;
    _adsRemoved = adsRemoved;
    var timedOut = false;

    try {
      WidgetsFlutterBinding.ensureInitialized();
      _lifecycle = AppLifecycleListener(
        onHide: _handleBackgrounded,
        onShow: _handleForegrounded,
      );

      if (!_adsRemoved) {
        final budget = SplashBudget(
          options.splashTimeout,
          pausable: options.pauseSplashTimeoutDuringConsent,
        );
        try {
          await Future.any([
            _startPipeline(budget.runPaused),
            budget.expired.then((_) => timedOut = true),
          ]);
        } finally {
          budget.close();
        }
      }
    } catch (e, stack) {
      _logger('Initialization failed: $e\n$stack');
      _blocker = AdsInitStatus.failed;
    }

    _launchFinished = true;
    _notify();

    final result = AdsInitResult(
      status: _adsRemoved
          ? AdsInitStatus.adsRemoved
          : timedOut
          ? AdsInitStatus.timedOut
          : _blocker ?? AdsInitStatus.completed,
      elapsed: stopwatch.elapsed,
      readySlots: Set.unmodifiable({
        for (final slot in AdSlot.values)
          if (_isReady(slot)) slot,
        ..._fetchedInline,
      }),
      configSource: _configSource,
      consent: _consentOutcome,
    );
    _logger('$result');
    return result;
  }

  /// Runs the pipeline unless one is already running.
  Future<void> _startPipeline(InteractionRunner runInteraction) =>
      _pipeline ??= _runPipeline(runInteraction)
          .catchError((Object e, StackTrace stack) {
            _logger('Ad setup failed: $e\n$stack');
            _blocker = AdsInitStatus.failed;
          })
          .whenComplete(() => _pipeline = null);

  Future<void> _runPipeline(InteractionRunner runInteraction) async {
    final options = _options!;
    final generation = _generation;
    _blocker = null;

    if (_config == null) {
      final loaded =
          await AdsConfigRepository(
            cache: _cache ?? SharedPreferencesAdsConfigCache(),
            logger: _logger,
            clientFactory: _httpClientFactory,
          ).load(
            url: options.configUrl,
            timeout: options.configRequestTimeout,
            attempts: options.configRequestAttempts,
            fallbackJson: options.fallbackConfigJson,
          );
      if (loaded == null) {
        _blocker = AdsInitStatus.noConfig;
        return;
      }
      _config = loaded.config;
      _configSource = loaded.source;
    }
    if (generation != _generation) return;

    final config = _config!;
    if (!config.hasAnyAds) {
      _blocker = AdsInitStatus.noAdsConfigured;
      return;
    }

    final outcome = await _consent.gather(options, runInteraction);
    _consentOutcome = outcome;
    if (generation != _generation) return;
    if (!outcome.canRequestAds) {
      _blocker = AdsInitStatus.consentDenied;
      return;
    }

    await _startAds(config, generation);
  }

  /// Starts each network independently, so a slow one cannot delay the other.
  Future<void> _startAds(AdsConfig config, int generation) async {
    await Future.wait([
      for (final network in AdNetwork.values)
        if (AdSlot.values.any((s) => config.networkFor(s) == network))
          _startNetwork(network, config, generation),
    ]);
  }

  Future<void> _startNetwork(
    AdNetwork network,
    AdsConfig config,
    int generation,
  ) async {
    final options = _options!;
    final adapter = _adapters[network] ??= _adapterFactory(
      network,
      options,
      _handleEvent,
    );
    try {
      await (_adapterStarts[network] ??= adapter
          .initialize(config.unitsOf(network).sdkKey)
          .timeout(_sdkStartTimeout));
    } catch (e) {
      _adapterStarts.remove(network)?.ignore();
      _logger('The ${network.name} SDK did not start: $e');
      return;
    }
    if (generation != _generation) return;
    _activeNetworks.add(network);

    final preloads = <Future<Object?>>[];
    for (final slot in AdSlot.values) {
      if (config.networkFor(slot) != network) continue;
      final preload = options.preload.contains(slot);
      switch (slot) {
        case AdSlot.appOpen || AdSlot.interstitial || AdSlot.rewarded:
          final controller = _fullScreen[slot] ??= FullScreenAdController(
            slot: slot,
            adUnitIds: config.adUnitIds(slot),
            adapter: adapter,
            options: options,
            logger: _logger,
            onChanged: _notify,
            now: _now,
          );
          if (preload) preloads.add(controller.load());
        case AdSlot.banner:
          if (preload && _banner == null) {
            final width = _screenWidth();
            if (width > 0) {
              _banner = _PreloadedInline(loadBanner(width), width: width);
              preloads.add(_trackFetched(slot, _banner!.future));
            }
          }
        case AdSlot.native:
          if (preload && _native == null) {
            final layout = options.nativeLayout;
            _native = _PreloadedInline(loadNative(layout), layout: layout);
            // AppLovin native ads cannot be fetched before they are on screen.
            final fetched = network == AdNetwork.admob;
            preloads.add(
              fetched ? _trackFetched(slot, _native!.future) : _native!.future,
            );
          }
      }
    }
    _notify();
    await Future.wait(preloads);
  }

  Future<InlineAdHandle?> _trackFetched(
    AdSlot slot,
    Future<InlineAdHandle?> preload,
  ) {
    final generation = _generation;
    return preload.then((ad) {
      if (ad != null && generation == _generation) _fetchedInline.add(slot);
      return ad;
    });
  }

  /// Shows the app open ad, typically right after [initialize].
  ///
  /// With [waitForLoad], waits that long for an ad that is not ready yet.
  Future<AdShowResult> showAppOpenAd({Duration waitForLoad = Duration.zero}) =>
      _show(AdSlot.appOpen, waitForLoad: waitForLoad);

  /// Shows an interstitial. Completes after it is closed, or immediately if
  /// there is nothing to show, so navigation can always follow the call.
  Future<AdShowResult> showInterstitialAd({
    Duration waitForLoad = Duration.zero,
  }) async {
    final interval = _options?.minInterstitialInterval ?? Duration.zero;
    final last = _lastInterstitialClosedAt;
    if (last != null && _now().difference(last) < interval) {
      return const AdShowResult(AdShowStatus.frequencyCapped);
    }
    final result = await _show(AdSlot.interstitial, waitForLoad: waitForLoad);
    if (result.wasShown) _lastInterstitialClosedAt = _now();
    return result;
  }

  /// Shows a rewarded ad. Grant the reward only through [onReward] or
  /// [AdShowResult.earnedReward]: a closed ad does not imply a reward.
  Future<AdShowResult> showRewardedAd({
    void Function(AdReward reward)? onReward,
    Duration waitForLoad = Duration.zero,
  }) => _show(AdSlot.rewarded, onReward: onReward, waitForLoad: waitForLoad);

  Future<AdShowResult> _show(
    AdSlot slot, {
    void Function(AdReward reward)? onReward,
    Duration waitForLoad = Duration.zero,
  }) async {
    final controller = _fullScreen[slot];
    if (_adsRemoved || controller == null) {
      return const AdShowResult(AdShowStatus.disabled);
    }
    if (_presenting) return const AdShowResult(AdShowStatus.busy);

    // Taken before any await, so that a double tap cannot show two ads.
    _presenting = true;
    try {
      if (!controller.isReady && waitForLoad > Duration.zero) {
        await controller.reload().timeout(waitForLoad, onTimeout: () => false);
        if (_adsRemoved) return const AdShowResult(AdShowStatus.disabled);
      }
      return await controller.show(onReward: onReward);
    } finally {
      _presenting = false;
      _notify();
    }
  }

  /// Loads a banner of the given logical width, or returns `null`.
  ///
  /// Prefer the `AdsBanner` widget, which owns and disposes the ad. A caller
  /// of this method must dispose the returned handle.
  @internal
  Future<InlineAdHandle?> loadBanner(int width) => _loadInline(
    AdSlot.banner,
    (adapter, unitId) => adapter.loadBanner(unitId, width),
  );

  @internal
  Future<InlineAdHandle?> loadNative(AdsNativeLayout layout) => _loadInline(
    AdSlot.native,
    (adapter, unitId) => adapter.loadNative(unitId, layout),
  );

  /// Returns the banner preloaded during [initialize] if it fits [width],
  /// otherwise loads a new one. The caller takes ownership.
  @internal
  Future<InlineAdHandle?> takeBanner(int width) {
    final preloaded = _banner;
    if (preloaded != null) {
      _banner = null;
      if (preloaded.width == width && !preloaded.isFailed) {
        return preloaded.future;
      }
      preloaded.dispose();
    }
    return loadBanner(width);
  }

  /// The native counterpart of [takeBanner].
  @internal
  Future<InlineAdHandle?> takeNative(AdsNativeLayout layout) {
    final preloaded = _native;
    if (preloaded != null && preloaded.layout == layout) {
      _native = null;
      if (!preloaded.isFailed) return preloaded.future;
      preloaded.dispose();
    }
    return loadNative(layout);
  }

  Future<InlineAdHandle?> _loadInline(
    AdSlot slot,
    Future<InlineAdHandle> Function(AdNetworkAdapter adapter, String unitId)
    load,
  ) async {
    if (!isSlotEnabled(slot)) return null;
    final generation = _generation;
    final adapter = _adapters[_config!.networkFor(slot)]!;
    for (final unitId in _config!.adUnitIds(slot)) {
      var abandoned = false;
      try {
        final request = load(adapter, unitId).then((ad) {
          if (abandoned) ad.dispose();
          return ad;
        });
        final ad = await request.timeout(_options!.adLoadTimeout);
        if (generation != _generation) {
          ad.dispose();
          return null;
        }
        return ad;
      } catch (e) {
        if (e is TimeoutException) abandoned = true;
        _logger('${slot.name} did not load ($unitId): $e');
      }
      if (generation != _generation) return null;
    }
    return null;
  }

  /// Turns ads off (after a purchase) or back on.
  Future<void> setAdsRemoved(bool removed) async {
    if (_adsRemoved == removed) return;
    _adsRemoved = removed;
    if (removed) {
      _tearDownAds();
    } else if (_options != null) {
      await _restart();
    }
    _notify();
  }

  /// Whether your settings screen must show a "Privacy settings" entry.
  Future<bool> isPrivacyOptionsRequired() =>
      _consent.isPrivacyOptionsRequired();

  /// Lets the user change their consent. Ads are reloaded afterwards.
  /// Returns an error message, or `null` on success.
  Future<String?> showPrivacyOptionsForm() async {
    final error = await _consent.showPrivacyOptionsForm();
    if (error == null && _options != null && !_adsRemoved) {
      // Ads loaded under the previous choice must not be shown.
      _tearDownAds();
      _notify();
      await _restart();
    }
    return error;
  }

  /// Clears the stored UMP consent, so that the form appears on the next
  /// launch. For testing only.
  Future<void> resetConsent() => _consent.reset();

  Future<void> _restart() async {
    // A pipeline from an older generation stops by itself; wait for it.
    await _pipeline;
    if (!_adsRemoved) await _startPipeline(_runDirectly);
  }

  static Future<T> _runDirectly<T>(Future<T> Function() interaction) =>
      interaction();

  void _tearDownAds() {
    _generation++;
    for (final controller in _fullScreen.values) {
      controller.dispose();
    }
    _fullScreen.clear();
    _activeNetworks.clear();
    _fetchedInline.clear();
    _banner?.dispose();
    _banner = null;
    _native?.dispose();
    _native = null;
  }

  void _handleEvent(AdsEvent event) {
    if (event.type == AdsEventType.clicked) _lastAdClickAt = _now();
    try {
      _options?.onEvent?.call(event);
    } catch (e) {
      _logger('The onEvent callback threw: $e');
    }
  }

  void _handleBackgrounded() {
    final now = _now();
    _backgroundedAt = now;
    final click = _lastAdClickAt;
    // On Android a full-screen ad backgrounds the Flutter activity, and an ad
    // click opens another app. Neither return should show an app open ad.
    _skipNextResume =
        _presenting ||
        (click != null && now.difference(click) < const Duration(seconds: 5));
  }

  void _handleForegrounded() {
    final backgroundedAt = _backgroundedAt;
    _backgroundedAt = null;
    if (backgroundedAt == null || !_launchFinished || _adsRemoved) return;

    // Recover from a launch without network.
    if (_pipeline == null &&
        (_blocker == AdsInitStatus.noConfig ||
            _blocker == AdsInitStatus.failed ||
            _consentOutcome?.error != null && _activeNetworks.isEmpty)) {
      unawaited(_startPipeline(_runDirectly));
      return;
    }

    final skip = _skipNextResume;
    _skipNextResume = false;
    final options = _options!;
    if (!skip &&
        options.showAppOpenAdOnResume &&
        !suppressAppOpenAdOnResume &&
        _now().difference(backgroundedAt) >=
            options.minBackgroundDurationForAppOpenAd &&
        isAppOpenAdReady) {
      unawaited(showAppOpenAd());
      return;
    }

    // Replace expired or previously failed ads.
    for (final controller in _fullScreen.values) {
      if (options.preload.contains(controller.slot)) {
        unawaited(controller.reload());
      }
    }
  }

  int _screenWidth() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return 0;
    final view = views.first;
    final padding = view.padding.left + view.padding.right;
    return ((view.physicalSize.width - padding) / view.devicePixelRatio)
        .truncate();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _lifecycle?.dispose();
    _tearDownAds();
    super.dispose();
  }
}

/// An inline ad fetched before any widget asked for it.
class _PreloadedInline {
  _PreloadedInline(this.future, {this.width, this.layout}) {
    unawaited(
      future.then((ad) {
        _ad = ad;
        _done = true;
      }),
    );
  }

  final Future<InlineAdHandle?> future;
  final int? width;
  final AdsNativeLayout? layout;
  InlineAdHandle? _ad;
  bool _done = false;

  bool get isReady => _ad != null;

  bool get isFailed => _done && _ad == null;

  void dispose() => unawaited(future.then((ad) => ad?.dispose()));
}
