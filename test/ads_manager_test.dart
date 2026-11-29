import 'package:ads_integration/ads_integration.dart';
import 'package:ads_integration/src/core/splash_budget.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';

const options = AdsOptions(
  configUrl: 'https://example.com/config.json',
  enableLogging: false,
);

class Harness {
  Harness({FakeConsent? consent, String? json, this.online = true})
    : consent = consent ?? FakeConsent() {
    final body = json ?? configJson();
    manager = AdsManager.forTesting(
      consent: this.consent,
      cache: MemoryCache(),
      httpClientFactory: () => MockClient((_) async {
        if (!online) throw http.ClientException('offline');
        return http.Response(body, 200);
      }),
      adapterFactory: (network, _, _) => adapters[network]!,
      now: () => now(),
    );
  }

  final FakeConsent consent;
  bool online;
  DateTime Function() now = DateTime.now;
  late final AdsManager manager;
  final adapters = {
    for (final network in AdNetwork.values) network: FakeAdapter(network),
  };

  FakeAdapter get admob => adapters[AdNetwork.admob]!;
  FakeAdapter get applovin => adapters[AdNetwork.applovin]!;

  FakeFullScreenAd ad(String unitId) =>
      admob.fullScreenAds.lastWhere((a) => a.unitId == unitId);
}

/// Runs [body] with a fake clock. Returns after the manager is disposed.
void fake(void Function(FakeAsync async, Harness h) body, [Harness? harness]) {
  fakeAsync((async) {
    final clock = async.getClock(DateTime(2026));
    SplashBudget.clockStopwatch = clock.stopwatch;
    final h = harness ?? Harness();
    h.now = clock.now;
    body(async, h);
    h.manager.dispose();
    async.flushMicrotasks();
    SplashBudget.clockStopwatch = Stopwatch.new;
  });
}

AdsInitResult? Function() start(Harness h, [AdsOptions o = options]) {
  AdsInitResult? result;
  h.manager.initialize(o).then((r) => result = r);
  return () => result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('initialize', () {
    test('preloads every slot before completing', () {
      fake((async, h) {
        h.admob.loadDelay = const Duration(seconds: 5);
        final result = start(h);

        async.elapse(const Duration(seconds: 4));
        expect(result(), isNull);
        async.elapse(const Duration(seconds: 2));

        expect(result()!.status, AdsInitStatus.completed);
        expect(result()!.readySlots, AdSlot.values.toSet());
        expect(result()!.configSource, AdsConfigSource.remote);
        expect(h.applovin.initializeCount, 0);
      });
    });

    test('completes early when every load fails', () {
      fake((async, h) {
        h.admob.failing.addAll([
          'admob/open',
          'admob/banner',
          'admob/inter',
          'admob/native',
          'admob/reward',
        ]);
        final result = start(h);
        async.elapse(const Duration(seconds: 1));

        expect(result()!.status, AdsInitStatus.completed);
        expect(result()!.readySlots, isEmpty);
      });
    });

    test('gives up after 30 seconds and keeps loading', () {
      fake((async, h) {
        h.admob.loadDelay = const Duration(seconds: 40);
        final result = start(
          h,
          const AdsOptions(
            configUrl: 'https://example.com/config.json',
            adLoadTimeout: Duration(minutes: 1),
            enableLogging: false,
          ),
        );

        async.elapse(const Duration(seconds: 29));
        expect(result(), isNull);
        async.elapse(const Duration(seconds: 2));
        expect(result()!.status, AdsInitStatus.timedOut);

        async.elapse(const Duration(seconds: 15));
        expect(h.manager.isInterstitialReady, isTrue);
      });
    });

    test('does not count time spent on consent dialogs', () {
      fake((async, h) {
        h.admob.loadDelay = const Duration(seconds: 10);
        final result = start(h);

        async.elapse(const Duration(seconds: 69));
        expect(result(), isNull);
        async.elapse(const Duration(seconds: 2));

        expect(result()!.status, AdsInitStatus.completed);
      }, Harness(consent: FakeConsent(userDelay: const Duration(minutes: 1))));
    });

    test('can count dialog time as plain wall-clock time', () {
      fake((async, h) {
        final result = start(
          h,
          const AdsOptions(
            configUrl: 'https://example.com/config.json',
            pauseSplashTimeoutDuringConsent: false,
            enableLogging: false,
          ),
        );
        async.elapse(const Duration(seconds: 31));

        expect(result()!.status, AdsInitStatus.timedOut);
        async.elapse(const Duration(minutes: 1));
      }, Harness(consent: FakeConsent(userDelay: const Duration(minutes: 1))));
    });

    test('times out a consent request that stalls on the network', () {
      fake(
        (async, h) {
          final result = start(h);
          async.elapse(const Duration(seconds: 31));

          expect(result()!.status, AdsInitStatus.timedOut);
          async.elapse(const Duration(minutes: 2));
        },
        Harness(consent: FakeConsent(networkDelay: const Duration(minutes: 1))),
      );
    });

    test('requests no ads without consent', () {
      fake((async, h) {
        final result = start(h);
        async.elapse(const Duration(seconds: 1));

        expect(result()!.status, AdsInitStatus.consentDenied);
        expect(h.admob.initializeCount, 0);
        expect(h.admob.requested, isEmpty);
      }, Harness(consent: FakeConsent(allow: false)));
    });

    test('reports a missing config', () {
      fake((async, h) {
        final result = start(h);
        async.elapse(const Duration(seconds: 1));

        expect(result()!.status, AdsInitStatus.noConfig);
        expect(h.consent.gatherCount, 0);
      }, Harness(online: false));
    });

    test('skips consent when the config disables everything', () {
      fake((async, h) {
        final result = start(h);
        async.elapse(const Duration(seconds: 1));

        expect(result()!.status, AdsInitStatus.noAdsConfigured);
        expect(h.consent.gatherCount, 0);
      }, Harness(json: configJson(settings: {})));
    });

    test('does nothing for a paying user, until ads are restored', () {
      fake((async, h) {
        AdsInitResult? result;
        h.manager.initialize(options, adsRemoved: true).then((r) => result = r);
        async.elapse(const Duration(seconds: 1));

        expect(result!.status, AdsInitStatus.adsRemoved);
        expect(h.consent.gatherCount, 0);

        h.manager.setAdsRemoved(false);
        async.elapse(const Duration(seconds: 1));
        expect(h.manager.isInterstitialReady, isTrue);
      });
    });

    test('runs only once', () {
      fake((async, h) {
        final first = h.manager.initialize(options);
        expect(h.manager.initialize(options), same(first));
        async.elapse(const Duration(seconds: 1));
        expect(h.consent.gatherCount, 1);
      });
    });

    test('a broken SDK does not block the other network', () {
      fake(
        (async, h) {
          h.applovin.failInitialize = true;
          final result = start(h);
          async.elapse(const Duration(seconds: 1));

          expect(result()!.status, AdsInitStatus.completed);
          expect(h.manager.isSlotEnabled(AdSlot.banner), isTrue);
          expect(h.manager.isSlotEnabled(AdSlot.interstitial), isFalse);
        },
        Harness(
          json: configJson(
            settings: {'banners': 'admob', 'inters': 'applovin'},
          ),
        ),
      );
    });

    test('preloads only the requested slots', () {
      fake((async, h) {
        start(
          h,
          const AdsOptions(
            configUrl: 'https://example.com/config.json',
            preload: {AdSlot.interstitial},
            enableLogging: false,
          ),
        );
        async.elapse(const Duration(seconds: 1));

        expect(h.admob.requested, ['admob/inter']);
      });
    });
  });

  group('full-screen ads', () {
    test('show, report dismissal, then reload', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        AdShowResult? result;
        h.manager.showInterstitialAd().then((r) => result = r);
        async.flushMicrotasks();

        final shown = h.ad('admob/inter');
        shown.callbacks!.onShown();
        async.elapse(const Duration(minutes: 3));
        expect(result, isNull, reason: 'viewing time is unlimited');
        shown.callbacks!.onDismissed();
        async.flushMicrotasks();

        expect(result!.status, AdShowStatus.shown);
        expect(shown.disposed, isTrue);
        expect(h.manager.isInterstitialReady, isTrue);
        expect(h.ad('admob/inter'), isNot(same(shown)));
      });
    });

    test('never show two ads at once', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        AdShowResult? second;
        h.manager.showInterstitialAd();
        h.manager.showRewardedAd().then((r) => second = r);
        async.flushMicrotasks();

        expect(second!.status, AdShowStatus.busy);
        h.ad('admob/inter').callbacks!.onDismissed();
        async.flushMicrotasks();
        expect(h.manager.isShowingFullScreenAd, isFalse);
      });
    });

    test('recover when the SDK never reports anything', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        AdShowResult? result;
        h.manager.showInterstitialAd().then((r) => result = r);
        async.elapse(const Duration(seconds: 9));

        expect(result!.status, AdShowStatus.failed);
        expect(h.manager.isShowingFullScreenAd, isFalse);
      });
    });

    test('grant a reward once, only when earned', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        final rewards = <AdReward>[];
        AdShowResult? result;
        h.manager.showRewardedAd(onReward: rewards.add).then((r) => result = r);
        async.flushMicrotasks();
        final callbacks = h.ad('admob/reward').callbacks!;
        const reward = AdReward(amount: 1, type: 'coin');
        callbacks
          ..onShown()
          ..onReward(reward)
          ..onReward(reward)
          ..onDismissed();
        async.flushMicrotasks();

        expect(rewards, hasLength(1));
        expect(result!.earnedReward, isTrue);

        h.manager.showRewardedAd().then((r) => result = r);
        async.flushMicrotasks();
        h.ad('admob/reward').callbacks!.onDismissed();
        async.flushMicrotasks();
        expect(result!.earnedReward, isFalse);
      });
    });

    test('are not shown after expiring', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        final stale = h.ad('admob/inter');
        async.elapse(const Duration(hours: 1));
        expect(h.manager.isInterstitialReady, isFalse);
        expect(h.manager.isAppOpenAdReady, isTrue, reason: 'lasts 4 hours');

        AdShowResult? result;
        h.manager.showInterstitialAd().then((r) => result = r);
        async.flushMicrotasks();

        expect(result!.status, AdShowStatus.notReady);
        expect(stale.disposed, isTrue);
        expect(h.manager.isInterstitialReady, isTrue);
      });
    });

    test('retry with backoff after a failure', () {
      fake((async, h) {
        h.admob.failing.add('admob/inter');
        start(h);
        async.elapse(const Duration(seconds: 1));
        int attempts() =>
            h.admob.requested.where((id) => id == 'admob/inter').length;
        expect(attempts(), 1);

        async.elapse(const Duration(seconds: 4));
        expect(attempts(), 2);
        async.elapse(const Duration(seconds: 8));
        expect(attempts(), 3);
        async.elapse(const Duration(hours: 1));
        expect(attempts(), 6, reason: 'one attempt plus five retries');

        h.admob.failing.clear();
        AdShowResult? result;
        h.manager
            .showInterstitialAd(waitForLoad: const Duration(seconds: 5))
            .then((r) => result = r);
        async.flushMicrotasks();
        h.ad('admob/inter').callbacks!.onDismissed();
        async.flushMicrotasks();
        expect(result!.status, AdShowStatus.shown);
      });
    });

    test('fall through the waterfall, skipping a hanging unit', () {
      fake(
        (async, h) {
          h.admob.hanging.add('a/1');
          h.admob.failing.add('a/2');
          start(h);
          async.elapse(const Duration(seconds: 21));

          expect(h.admob.requested, ['a/1', 'a/2', 'a/3']);
          expect(h.manager.isInterstitialReady, isTrue);
        },
        Harness(
          json:
              '{"ads":{"admob":{"interIds":["a/1","a/2","a/3"]},'
              '"settings":{"inters":"admob"}}}',
        ),
      );
    });

    test('respect the minimum interstitial interval', () {
      fake((async, h) {
        start(
          h,
          const AdsOptions(
            configUrl: 'https://example.com/config.json',
            minInterstitialInterval: Duration(seconds: 60),
            enableLogging: false,
          ),
        );
        async.elapse(const Duration(seconds: 1));
        h.manager.showInterstitialAd();
        async.flushMicrotasks();
        h.ad('admob/inter').callbacks!.onDismissed();
        async.flushMicrotasks();

        AdShowResult? result;
        h.manager.showInterstitialAd().then((r) => result = r);
        async.flushMicrotasks();
        expect(result!.status, AdShowStatus.frequencyCapped);
      });
    });

    test('are disabled and released when ads are removed', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        h.manager.setAdsRemoved(true);
        AdShowResult? result;
        h.manager.showInterstitialAd().then((r) => result = r);
        async.flushMicrotasks();

        expect(result!.status, AdShowStatus.disabled);
        expect(h.admob.fullScreenAds.every((a) => a.disposed), isTrue);
        expect(h.admob.inlineAds.every((a) => a.disposed), isTrue);
      });
    });
  });

  group('app lifecycle', () {
    void background(FakeAsync async, Duration duration) {
      final binding = TestWidgetsFlutterBinding.instance;
      void to(AppLifecycleState state) =>
          binding.handleAppLifecycleStateChanged(state);
      to(AppLifecycleState.inactive);
      to(AppLifecycleState.hidden);
      to(AppLifecycleState.paused);
      async.elapse(duration);
      to(AppLifecycleState.hidden);
      to(AppLifecycleState.inactive);
      to(AppLifecycleState.resumed);
      async.flushMicrotasks();
    }

    setUp(() {
      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    test('shows an app open ad after a long enough absence', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));

        background(async, const Duration(seconds: 1));
        expect(h.manager.isShowingFullScreenAd, isFalse);

        background(async, const Duration(seconds: 10));
        expect(h.ad('admob/open').callbacks, isNotNull);
        h.ad('admob/open').callbacks!.onDismissed();
        async.flushMicrotasks();
      });
    });

    test('stays quiet when suppressed', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        h.manager.suppressAppOpenAdOnResume = true;

        background(async, const Duration(seconds: 10));

        expect(h.ad('admob/open').callbacks, isNull);
      });
    });

    test('recovers from an offline launch', () {
      fake((async, h) {
        start(h);
        async.elapse(const Duration(seconds: 1));
        h.online = true;

        background(async, const Duration(seconds: 10));
        async.elapse(const Duration(seconds: 1));

        expect(h.manager.isInterstitialReady, isTrue);
      }, Harness(online: false));
    });
  });
}
