import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ad_types.dart';
import '../core/ads_events.dart';
import '../core/ads_options.dart';
import 'ad_network_adapter.dart';

/// Google AdMob.
class AdMobAdapter implements AdNetworkAdapter {
  AdMobAdapter(this.options, this.emit);

  final AdsOptions options;
  final AdsEventListener emit;

  static const _request = AdRequest();

  @override
  AdNetwork get network => AdNetwork.admob;

  @override
  Future<void> initialize(String sdkKey) async {
    if (options.testDeviceIds.isNotEmpty) {
      await MobileAds.instance.updateRequestConfiguration(
        RequestConfiguration(testDeviceIds: options.testDeviceIds),
      );
    }
    await MobileAds.instance.initialize();
  }

  @override
  Future<FullScreenAdHandle> loadFullScreen(
    AdSlot slot,
    String adUnitId,
  ) async {
    final unitId = _unitId(slot, adUnitId);
    // The result may arrive before it is awaited below.
    final completer = Completer<FullScreenAdHandle>()..future.ignore();

    void loaded(AdWithoutView ad) {
      ad.onPaidEvent = (_, micros, _, currency) =>
          _paid(slot, unitId, micros, currency);
      _emit(AdsEventType.loaded, slot, unitId);
      completer.complete(_AdMobFullScreen(this, slot, unitId, ad));
    }

    void failed(LoadAdError error) {
      _emit(AdsEventType.loadFailed, slot, unitId, _describe(error));
      completer.completeError(AdLoadException(_describe(error)));
    }

    switch (slot) {
      case AdSlot.appOpen:
        await AppOpenAd.load(
          adUnitId: unitId,
          request: _request,
          adLoadCallback: AppOpenAdLoadCallback(
            onAdLoaded: loaded,
            onAdFailedToLoad: failed,
          ),
        );
      case AdSlot.interstitial:
        await InterstitialAd.load(
          adUnitId: unitId,
          request: _request,
          adLoadCallback: InterstitialAdLoadCallback(
            onAdLoaded: loaded,
            onAdFailedToLoad: failed,
          ),
        );
      case AdSlot.rewarded:
        await RewardedAd.load(
          adUnitId: unitId,
          request: _request,
          rewardedAdLoadCallback: RewardedAdLoadCallback(
            onAdLoaded: loaded,
            onAdFailedToLoad: failed,
          ),
        );
      case AdSlot.banner || AdSlot.native:
        throw ArgumentError('$slot is not a full-screen format.');
    }
    return completer.future;
  }

  @override
  Future<InlineAdHandle> loadBanner(String adUnitId, int width) async {
    final unitId = _unitId(AdSlot.banner, adUnitId);
    final size =
        await AdSize.getLargeAnchoredAdaptiveBannerAdSize(width) ??
        AdSize.banner;
    final completer = Completer<InlineAdHandle>()..future.ignore();

    final ad = BannerAd(
      adUnitId: unitId,
      size: size,
      request: _request,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          _emit(AdsEventType.loaded, AdSlot.banner, unitId);
          // This fires again on every automatic refresh.
          if (!completer.isCompleted) {
            completer.complete(
              _AdMobInline(ad as BannerAd, size.height.toDouble()),
            );
          }
        },
        onAdFailedToLoad: (ad, error) {
          _emit(
            AdsEventType.loadFailed,
            AdSlot.banner,
            unitId,
            _describe(error),
          );
          // A failed refresh keeps the previous creative on screen.
          if (!completer.isCompleted) {
            ad.dispose();
            completer.completeError(AdLoadException(_describe(error)));
          }
        },
        onAdImpression: (_) =>
            _emit(AdsEventType.impression, AdSlot.banner, unitId),
        onAdClicked: (_) => _emit(AdsEventType.clicked, AdSlot.banner, unitId),
        onPaidEvent: (_, micros, _, currency) =>
            _paid(AdSlot.banner, unitId, micros, currency),
      ),
    );
    await ad.load();
    return completer.future;
  }

  @override
  Future<InlineAdHandle> loadNative(
    String adUnitId,
    AdsNativeLayout layout,
  ) async {
    final unitId = _unitId(AdSlot.native, adUnitId);
    final style = options.nativeStyle;
    final completer = Completer<InlineAdHandle>()..future.ignore();

    final ad = NativeAd(
      adUnitId: unitId,
      request: _request,
      factoryId: options.nativeFactoryId,
      nativeTemplateStyle: options.nativeFactoryId != null
          ? null
          : NativeTemplateStyle(
              templateType: layout == AdsNativeLayout.small
                  ? TemplateType.small
                  : TemplateType.medium,
              mainBackgroundColor: style.backgroundColor,
              cornerRadius: style.cornerRadius,
              callToActionTextStyle: NativeTemplateTextStyle(
                textColor: style.callToActionTextColor,
                backgroundColor: style.callToActionColor,
              ),
              primaryTextStyle: NativeTemplateTextStyle(
                textColor: style.primaryTextColor,
              ),
              secondaryTextStyle: NativeTemplateTextStyle(
                textColor: style.secondaryTextColor,
              ),
              tertiaryTextStyle: NativeTemplateTextStyle(
                textColor: style.secondaryTextColor,
              ),
            ),
      listener: NativeAdListener(
        onAdLoaded: (ad) {
          _emit(AdsEventType.loaded, AdSlot.native, unitId);
          if (!completer.isCompleted) {
            completer.complete(_nativeHandle(ad as NativeAd, layout));
          }
        },
        onAdFailedToLoad: (ad, error) {
          _emit(
            AdsEventType.loadFailed,
            AdSlot.native,
            unitId,
            _describe(error),
          );
          if (!completer.isCompleted) {
            ad.dispose();
            completer.completeError(AdLoadException(_describe(error)));
          }
        },
        onAdImpression: (_) =>
            _emit(AdsEventType.impression, AdSlot.native, unitId),
        onAdClicked: (_) => _emit(AdsEventType.clicked, AdSlot.native, unitId),
        onPaidEvent: (_, micros, _, currency) =>
            _paid(AdSlot.native, unitId, micros, currency),
      ),
    );
    await ad.load();
    return completer.future;
  }

  InlineAdHandle _nativeHandle(NativeAd ad, AdsNativeLayout layout) {
    // A custom factory has its own, unknown geometry.
    if (options.nativeFactoryId != null ||
        defaultTargetPlatform != TargetPlatform.iOS) {
      return _AdMobInline(ad, null);
    }
    return layout == AdsNativeLayout.medium
        ? _AdMobIosMediumNative(ad)
        : _AdMobIosSmallNative(ad);
  }

  String _unitId(AdSlot slot, String configured) =>
      options.useTestAds ? testAdUnitId(slot) : configured;

  /// Google's public demo ad units.
  static String testAdUnitId(AdSlot slot) {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final suffix = switch (slot) {
      AdSlot.appOpen => ios ? '5575463023' : '9257395921',
      AdSlot.banner => ios ? '2435281174' : '9214589741',
      AdSlot.interstitial => ios ? '4411468910' : '1033173712',
      AdSlot.native => ios ? '3986624511' : '2247696110',
      AdSlot.rewarded => ios ? '1712485313' : '5224354917',
    };
    return 'ca-app-pub-3940256099942544/$suffix';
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

  void _paid(AdSlot slot, String unitId, double micros, String currency) {
    emit(
      AdsEvent(
        type: AdsEventType.revenuePaid,
        slot: slot,
        network: network,
        adUnitId: unitId,
        revenue: AdRevenue(value: micros / 1000000, currencyCode: currency),
      ),
    );
  }

  static String _describe(AdError error) => '${error.code}: ${error.message}';
}

class _AdMobFullScreen implements FullScreenAdHandle {
  _AdMobFullScreen(this._adapter, this._slot, this._unitId, this._ad);

  final AdMobAdapter _adapter;
  final AdSlot _slot;
  final String _unitId;
  final AdWithoutView _ad;

  @override
  Future<bool> isReady() async => true;

  @override
  Future<void> show(FullScreenShowCallbacks callbacks) async {
    void emit(AdsEventType type, [String? message]) =>
        _adapter._emit(type, _slot, _unitId, message);

    FullScreenContentCallback<T> content<T extends Ad>() =>
        FullScreenContentCallback<T>(
          onAdShowedFullScreenContent: (_) {
            emit(AdsEventType.shown);
            callbacks.onShown();
          },
          onAdFailedToShowFullScreenContent: (_, error) {
            emit(AdsEventType.showFailed, AdMobAdapter._describe(error));
            callbacks.onFailedToShow(error.message);
          },
          onAdDismissedFullScreenContent: (_) {
            emit(AdsEventType.dismissed);
            callbacks.onDismissed();
          },
          onAdImpression: (_) => emit(AdsEventType.impression),
          onAdClicked: (_) => emit(AdsEventType.clicked),
        );

    switch (_ad) {
      case final AppOpenAd ad:
        ad.fullScreenContentCallback = content<AppOpenAd>();
        await ad.show();
      case final InterstitialAd ad:
        ad.fullScreenContentCallback = content<InterstitialAd>();
        await ad.show();
      case final RewardedAd ad:
        ad.fullScreenContentCallback = content<RewardedAd>();
        await ad.show(
          onUserEarnedReward: (_, reward) {
            emit(AdsEventType.rewardEarned);
            callbacks.onReward(
              AdReward(amount: reward.amount, type: reward.type),
            );
          },
        );
    }
  }

  @override
  void dispose() => _ad.dispose();
}

class _AdMobInline extends InlineAdHandle {
  _AdMobInline(this._ad, this.height);

  final AdWithView _ad;

  @override
  final double? height;

  @override
  final ValueNotifier<bool> failed = ValueNotifier(false);

  @override
  Widget build(BuildContext context) => AdWidget(ad: _ad);

  @override
  void dispose() {
    _ad.dispose();
    failed.dispose();
  }
}

/// Google's iOS medium template pins a 16:9 media view to the full width, with
/// the texts and button below it. A fixed height would clip them.
class _AdMobIosMediumNative extends _AdMobInline {
  _AdMobIosMediumNative(NativeAd ad) : super(ad, null);

  static const _heightBelowMedia = 210.0;

  // Keeps the media view from filling an iPad screen.
  @override
  double get maxWidth => 500;

  @override
  double heightForWidth(double width) => width * 9 / 16 + _heightBelowMedia;
}

/// Google's iOS small template is about 101 high whatever its container, while
/// its square image grows to a quarter of the width. Beyond this width the
/// image leaves the ad view, which AdMob reports as an integration error.
class _AdMobIosSmallNative extends _AdMobInline {
  _AdMobIosSmallNative(NativeAd ad) : super(ad, null);

  @override
  double get maxWidth => 400;
}
