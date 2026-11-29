import 'dart:async';
import 'dart:convert';

import 'package:ads_integration/ads_integration.dart';
import 'package:flutter/widgets.dart';

String configJson({
  Map<String, String> settings = const {
    'openads': 'admob',
    'banners': 'admob',
    'inters': 'admob',
    'nativees': 'admob',
    'rewards': 'admob',
  },
}) => jsonEncode({
  'ads': {
    'admob': {
      'openAdsIds': 'admob/open',
      'bannerIds': ['admob/banner'],
      'interIds': ['admob/inter'],
      'nativeIds': ['admob/native'],
      'rewardIds': ['admob/reward'],
    },
    'applovin': {
      'sdk_key': 'key',
      'bannerId': 'max-banner',
      'openAdsIds': 'max-open',
      'interId': 'max-inter',
      'nativeId': 'max-native',
      'rewardId': 'max-reward',
    },
    'settings': settings,
  },
});

class MemoryCache implements AdsConfigCache {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String url) async => values[url];

  @override
  Future<void> write(String url, String json) async => values[url] = json;
}

class FakeConsent implements ConsentGateway {
  FakeConsent({
    this.allow = true,
    this.networkDelay = Duration.zero,
    this.userDelay = Duration.zero,
  });

  bool allow;
  final Duration networkDelay;
  final Duration userDelay;
  int gatherCount = 0;

  @override
  Future<ConsentOutcome> gather(
    AdsOptions options,
    InteractionRunner runInteraction,
  ) async {
    gatherCount++;
    await Future<void>.delayed(networkDelay);
    await runInteraction(() => Future<void>.delayed(userDelay));
    return ConsentOutcome(canRequestAds: allow);
  }

  @override
  Future<bool> canRequestAds() async => allow;

  @override
  Future<bool> isPrivacyOptionsRequired() async => false;

  @override
  Future<String?> showPrivacyOptionsForm() async => null;

  @override
  Future<void> reset() async {}
}

class FakeFullScreenAd implements FullScreenAdHandle {
  FakeFullScreenAd(this.unitId);

  final String unitId;
  FullScreenShowCallbacks? callbacks;
  bool disposed = false;
  bool ready = true;

  @override
  Future<bool> isReady() async => ready;

  @override
  Future<void> show(FullScreenShowCallbacks value) async => callbacks = value;

  @override
  void dispose() => disposed = true;
}

class FakeInlineAd extends InlineAdHandle {
  bool disposed = false;
  double? widthLimit;

  @override
  double? get maxWidth => widthLimit;

  @override
  double? heightForWidth(double width) =>
      widthLimit == null ? height : width / 2;

  @override
  double? get height => 60;

  @override
  final ValueNotifier<bool> failed = ValueNotifier(false);

  @override
  Widget build(BuildContext context) => const Text('fake ad');

  @override
  void dispose() => disposed = true;
}

class FakeAdapter implements AdNetworkAdapter {
  FakeAdapter(this.network);

  @override
  final AdNetwork network;

  /// Unit IDs that fail to load.
  final Set<String> failing = {};

  /// Unit IDs whose load never completes.
  final Set<String> hanging = {};

  Duration loadDelay = Duration.zero;
  double? inlineMaxWidth;
  bool failInitialize = false;
  int initializeCount = 0;
  final List<String> requested = [];
  final List<FakeFullScreenAd> fullScreenAds = [];
  final List<FakeInlineAd> inlineAds = [];

  @override
  Future<void> initialize(String sdkKey) async {
    initializeCount++;
    if (failInitialize) throw StateError('no SDK');
  }

  Future<T> _load<T>(String unitId, T Function() create) async {
    requested.add(unitId);
    if (hanging.contains(unitId)) return Completer<T>().future;
    if (loadDelay > Duration.zero) await Future<void>.delayed(loadDelay);
    if (failing.contains(unitId)) throw const AdLoadException('no fill');
    return create();
  }

  @override
  Future<FullScreenAdHandle> loadFullScreen(AdSlot slot, String adUnitId) =>
      _load(adUnitId, () {
        final ad = FakeFullScreenAd(adUnitId);
        fullScreenAds.add(ad);
        return ad;
      });

  FakeInlineAd _inline() {
    final ad = FakeInlineAd()..widthLimit = inlineMaxWidth;
    inlineAds.add(ad);
    return ad;
  }

  @override
  Future<InlineAdHandle> loadBanner(String adUnitId, int width) =>
      _load(adUnitId, _inline);

  @override
  Future<InlineAdHandle> loadNative(String adUnitId, AdsNativeLayout layout) =>
      _load(adUnitId, _inline);
}
