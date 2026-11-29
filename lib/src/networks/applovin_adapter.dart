import 'dart:async';

import 'package:applovin_max/applovin_max.dart';
import 'package:flutter/material.dart';

import '../core/ad_types.dart';
import '../core/ads_events.dart';
import '../core/ads_options.dart';
import '../widgets/applovin_native_view.dart';
import 'ad_network_adapter.dart';

/// AppLovin MAX.
///
/// The MAX plugin has one global listener per format, so callbacks are routed
/// by ad unit ID.
class AppLovinAdapter implements AdNetworkAdapter {
  AppLovinAdapter(this.options, this.emit);

  final AdsOptions options;
  final AdsEventListener emit;

  final Map<String, Completer<void>> _loads = {};
  final Map<String, FullScreenShowCallbacks> _shows = {};
  final Map<String, Completer<void>> _bannerLoads = {};
  Future<void>? _initialization;

  @override
  AdNetwork get network => AdNetwork.applovin;

  @override
  Future<void> initialize(String sdkKey) =>
      _initialization ??= _initialize(sdkKey);

  Future<void> _initialize(String sdkKey) async {
    // Privacy flags must be set before the SDK starts.
    final consent = options.appLovinHasUserConsent;
    if (consent != null) AppLovinMAX.setHasUserConsent(consent);
    final doNotSell = options.appLovinDoNotSell;
    if (doNotSell != null) AppLovinMAX.setDoNotSell(doNotSell);
    if (options.appLovinTestDeviceAdvertisingIds.isNotEmpty) {
      AppLovinMAX.setTestDeviceAdvertisingIds(
        options.appLovinTestDeviceAdvertisingIds,
      );
    }
    if (await AppLovinMAX.initialize(sdkKey) == null) {
      throw StateError('The AppLovin SDK failed to initialize.');
    }
    _attachListeners();
  }

  void _attachListeners() {
    AppLovinMAX.setAppOpenAdListener(
      AppOpenAdListener(
        onAdLoadedCallback: (ad) => _onLoaded(AdSlot.appOpen, ad),
        onAdLoadFailedCallback: (id, error) =>
            _onLoadFailed(AdSlot.appOpen, id, error),
        onAdDisplayedCallback: (ad) => _onShown(AdSlot.appOpen, ad),
        onAdDisplayFailedCallback: (ad, error) =>
            _onShowFailed(AdSlot.appOpen, ad, error),
        onAdClickedCallback: (ad) =>
            _emit(AdsEventType.clicked, AdSlot.appOpen, ad.adUnitId),
        onAdHiddenCallback: (ad) => _onHidden(AdSlot.appOpen, ad),
        onAdRevenuePaidCallback: (ad) => _onRevenue(AdSlot.appOpen, ad),
      ),
    );
    AppLovinMAX.setInterstitialListener(
      InterstitialListener(
        onAdLoadedCallback: (ad) => _onLoaded(AdSlot.interstitial, ad),
        onAdLoadFailedCallback: (id, error) =>
            _onLoadFailed(AdSlot.interstitial, id, error),
        onAdDisplayedCallback: (ad) => _onShown(AdSlot.interstitial, ad),
        onAdDisplayFailedCallback: (ad, error) =>
            _onShowFailed(AdSlot.interstitial, ad, error),
        onAdClickedCallback: (ad) =>
            _emit(AdsEventType.clicked, AdSlot.interstitial, ad.adUnitId),
        onAdHiddenCallback: (ad) => _onHidden(AdSlot.interstitial, ad),
        onAdRevenuePaidCallback: (ad) => _onRevenue(AdSlot.interstitial, ad),
      ),
    );
    AppLovinMAX.setRewardedAdListener(
      RewardedAdListener(
        onAdLoadedCallback: (ad) => _onLoaded(AdSlot.rewarded, ad),
        onAdLoadFailedCallback: (id, error) =>
            _onLoadFailed(AdSlot.rewarded, id, error),
        onAdDisplayedCallback: (ad) => _onShown(AdSlot.rewarded, ad),
        onAdDisplayFailedCallback: (ad, error) =>
            _onShowFailed(AdSlot.rewarded, ad, error),
        onAdClickedCallback: (ad) =>
            _emit(AdsEventType.clicked, AdSlot.rewarded, ad.adUnitId),
        onAdHiddenCallback: (ad) => _onHidden(AdSlot.rewarded, ad),
        onAdRevenuePaidCallback: (ad) => _onRevenue(AdSlot.rewarded, ad),
        onAdReceivedRewardCallback: (ad, reward) {
          _emit(AdsEventType.rewardEarned, AdSlot.rewarded, ad.adUnitId);
          _shows[ad.adUnitId]?.onReward(
            AdReward(amount: reward.amount, type: reward.label),
          );
        },
      ),
    );
    AppLovinMAX.setWidgetAdViewAdListener(
      WidgetAdViewAdListener(
        onAdLoadedCallback: (ad) {
          _emit(AdsEventType.loaded, AdSlot.banner, ad.adUnitId);
          _bannerLoads.remove(ad.adUnitId)?.complete();
        },
        onAdLoadFailedCallback: (id, error) {
          _emit(AdsEventType.loadFailed, AdSlot.banner, id, _describe(error));
          _bannerLoads
              .remove(id)
              ?.completeError(AdLoadException(_describe(error)));
        },
      ),
    );
  }

  @override
  Future<FullScreenAdHandle> loadFullScreen(
    AdSlot slot,
    String adUnitId,
  ) async {
    var pending = _loads[adUnitId];
    if (pending == null) {
      pending = _loads[adUnitId] = Completer<void>();
      switch (slot) {
        case AdSlot.appOpen:
          AppLovinMAX.loadAppOpenAd(adUnitId);
        case AdSlot.interstitial:
          AppLovinMAX.loadInterstitial(adUnitId);
        case AdSlot.rewarded:
          AppLovinMAX.loadRewardedAd(adUnitId);
        case AdSlot.banner || AdSlot.native:
          _loads.remove(adUnitId);
          throw ArgumentError('$slot is not a full-screen format.');
      }
    }
    final current = pending;
    await current.future.timeout(
      options.adLoadTimeout,
      onTimeout: () {
        // Forget the request, so that the next load asks the SDK again.
        if (identical(_loads[adUnitId], current)) _loads.remove(adUnitId);
        throw const AdLoadException('The load request timed out.');
      },
    );
    return _AppLovinFullScreen(this, slot, adUnitId);
  }

  @override
  Future<InlineAdHandle> loadBanner(String adUnitId, int width) async {
    // The plugin reports preload results by ad unit ID, so only one preload
    // per unit can be in flight.
    while (_bannerLoads.containsKey(adUnitId)) {
      try {
        await _bannerLoads[adUnitId]!.future;
      } catch (_) {}
    }
    final completer = _bannerLoads[adUnitId] = Completer<void>();
    // The result may arrive before it is awaited below.
    completer.future.ignore();
    AdViewId? viewId;
    try {
      viewId = await AppLovinMAX.preloadWidgetAdView(adUnitId, AdFormat.banner);
      await completer.future.timeout(options.adLoadTimeout);
      final height = await AppLovinMAX.getAdaptiveBannerHeightForWidth(
        width.toDouble(),
      );
      return _AppLovinBanner(this, adUnitId, viewId, height ?? 50);
    } catch (_) {
      if (identical(_bannerLoads[adUnitId], completer)) {
        _bannerLoads.remove(adUnitId);
        if (!completer.isCompleted) completer.complete();
      }
      if (viewId != null) unawaited(_destroyBanner(viewId));
      rethrow;
    }
  }

  /// MAX has no native preload API: the ad loads once its view is on screen.
  @override
  Future<InlineAdHandle> loadNative(
    String adUnitId,
    AdsNativeLayout layout,
  ) async => _AppLovinNative(this, adUnitId, layout);

  Future<void> _destroyBanner(AdViewId viewId) async {
    // Destroying fails while the platform view is still attached.
    for (var attempt = 0; attempt < 3; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      try {
        await AppLovinMAX.destroyWidgetAdView(viewId);
        return;
      } catch (_) {}
    }
  }

  void _onLoaded(AdSlot slot, MaxAd ad) {
    _emit(AdsEventType.loaded, slot, ad.adUnitId);
    _loads.remove(ad.adUnitId)?.complete();
  }

  void _onLoadFailed(AdSlot slot, String adUnitId, MaxError error) {
    _emit(AdsEventType.loadFailed, slot, adUnitId, _describe(error));
    _loads.remove(adUnitId)?.completeError(AdLoadException(_describe(error)));
  }

  void _onShown(AdSlot slot, MaxAd ad) {
    _emit(AdsEventType.shown, slot, ad.adUnitId);
    _emit(AdsEventType.impression, slot, ad.adUnitId);
    _shows[ad.adUnitId]?.onShown();
  }

  void _onShowFailed(AdSlot slot, MaxAd ad, MaxError error) {
    _emit(AdsEventType.showFailed, slot, ad.adUnitId, _describe(error));
    _shows.remove(ad.adUnitId)?.onFailedToShow(error.message);
  }

  void _onHidden(AdSlot slot, MaxAd ad) {
    _emit(AdsEventType.dismissed, slot, ad.adUnitId);
    _shows.remove(ad.adUnitId)?.onDismissed();
  }

  void _onRevenue(AdSlot slot, MaxAd ad) {
    // MAX reports -1 when the revenue is unknown.
    if (ad.revenue < 0) return;
    emit(
      AdsEvent(
        type: AdsEventType.revenuePaid,
        slot: slot,
        network: network,
        adUnitId: ad.adUnitId,
        revenue: AdRevenue(value: ad.revenue, currencyCode: 'USD'),
      ),
    );
  }

  void _emit(AdsEventType type, AdSlot slot, String unitId, [String? message]) {
    emit(
      AdsEvent(
        type: type,
        slot: slot,
        network: network,
        adUnitId: unitId,
        message: message,
      ),
    );
  }

  static String _describe(MaxError error) =>
      '${error.code.value}: ${error.message}';
}

class _AppLovinFullScreen implements FullScreenAdHandle {
  _AppLovinFullScreen(this._adapter, this._slot, this._unitId);

  final AppLovinAdapter _adapter;
  final AdSlot _slot;
  final String _unitId;

  @override
  Future<bool> isReady() async =>
      await switch (_slot) {
        AdSlot.appOpen => AppLovinMAX.isAppOpenAdReady(_unitId),
        AdSlot.interstitial => AppLovinMAX.isInterstitialReady(_unitId),
        AdSlot.rewarded => AppLovinMAX.isRewardedAdReady(_unitId),
        AdSlot.banner || AdSlot.native => Future.value(false),
      } ??
      false;

  @override
  Future<void> show(FullScreenShowCallbacks callbacks) async {
    _adapter._shows[_unitId] = callbacks;
    switch (_slot) {
      case AdSlot.appOpen:
        AppLovinMAX.showAppOpenAd(_unitId);
      case AdSlot.interstitial:
        AppLovinMAX.showInterstitial(_unitId);
      case AdSlot.rewarded:
        AppLovinMAX.showRewardedAd(_unitId);
      case AdSlot.banner || AdSlot.native:
        break;
    }
  }

  // MAX owns the loaded full-screen ad; there is nothing to release.
  @override
  void dispose() {}
}

class _AppLovinBanner extends InlineAdHandle {
  _AppLovinBanner(this._adapter, this._unitId, this._viewId, this.height);

  final AppLovinAdapter _adapter;
  final String _unitId;
  final AdViewId? _viewId;

  @override
  final double height;

  @override
  final ValueNotifier<bool> failed = ValueNotifier(false);

  @override
  Widget build(BuildContext context) => MaxAdView(
    adUnitId: _unitId,
    adFormat: AdFormat.banner,
    adViewId: _viewId,
    height: height,
    listener: AdViewAdListener(
      onAdLoadedCallback: (_) {},
      // A failed refresh keeps the previous creative on screen.
      onAdLoadFailedCallback: (_, _) {},
      onAdClickedCallback: (_) =>
          _adapter._emit(AdsEventType.clicked, AdSlot.banner, _unitId),
      onAdExpandedCallback: (_) {},
      onAdCollapsedCallback: (_) {},
      onAdRevenuePaidCallback: (ad) => _adapter._onRevenue(AdSlot.banner, ad),
    ),
  );

  @override
  void dispose() {
    final viewId = _viewId;
    if (viewId != null) unawaited(_adapter._destroyBanner(viewId));
    failed.dispose();
  }
}

class _AppLovinNative extends InlineAdHandle {
  _AppLovinNative(this._adapter, this._unitId, this._layout);

  final AppLovinAdapter _adapter;
  final String _unitId;
  final AdsNativeLayout _layout;
  bool _disposed = false;

  @override
  double? get height => null;

  @override
  final ValueNotifier<bool> failed = ValueNotifier(false);

  @override
  Widget build(BuildContext context) => AppLovinNativeView(
    adUnitId: _unitId,
    layout: _layout,
    style: _adapter.options.nativeStyle,
    listener: NativeAdListener(
      onAdLoadedCallback: (_) =>
          _adapter._emit(AdsEventType.loaded, AdSlot.native, _unitId),
      onAdLoadFailedCallback: (_, error) {
        _adapter._emit(
          AdsEventType.loadFailed,
          AdSlot.native,
          _unitId,
          AppLovinAdapter._describe(error),
        );
        if (!_disposed) failed.value = true;
      },
      onAdClickedCallback: (_) =>
          _adapter._emit(AdsEventType.clicked, AdSlot.native, _unitId),
      onAdRevenuePaidCallback: (ad) => _adapter._onRevenue(AdSlot.native, ad),
    ),
  );

  @override
  void dispose() {
    _disposed = true;
    failed.dispose();
  }
}
