import 'dart:io';

import 'package:ads_integration/ads_integration.dart';
import 'package:ads_integration/src/config/ads_config_repository.dart';
import 'package:ads_integration/src/core/ads_logger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/fakes.dart';

const url = 'https://example.com/config.json';

void main() {
  group('AdsConfig.parse', () {
    test('reads the documented schema, with blank AppLovin values', () {
      final config = AdsConfig.parse(
        File('test/fixtures/config.json').readAsStringSync(),
      );

      for (final slot in AdSlot.values) {
        expect(config.networkFor(slot), AdNetwork.admob, reason: slot.name);
        expect(config.adUnitIds(slot), hasLength(1), reason: slot.name);
      }
      expect(config.applovin.ids, isEmpty);
    });

    test('routes each slot to its network', () {
      final config = AdsConfig.parse(
        configJson(
          settings: {
            'openads': 'AppLovin ',
            'banners': 'admob',
            'inters': 'none',
            'natives': 'applovin',
            'rewards': 'unity',
          },
        ),
      );

      expect(config.adUnitIds(AdSlot.appOpen), ['max-open']);
      expect(config.adUnitIds(AdSlot.banner), ['admob/banner']);
      expect(config.networkFor(AdSlot.interstitial), isNull);
      expect(config.adUnitIds(AdSlot.native), ['max-native']);
      expect(config.networkFor(AdSlot.rewarded), isNull);
    });

    test('keeps a waterfall and drops blank or non-string IDs', () {
      final config = AdsConfig.parse(
        '{"ads":{"admob":{"interIds":["a/1",""," a/2 ",5,null]},'
        '"settings":{"inters":"admob"}}}',
      );

      expect(config.adUnitIds(AdSlot.interstitial), ['a/1', 'a/2']);
    });

    test('disables AppLovin without an SDK key', () {
      final config = AdsConfig.parse(
        '{"ads":{"applovin":{"sdk_key":"","bannerId":"x"},'
        '"settings":{"banners":"applovin"}}}',
      );

      expect(config.hasAnyAds, isFalse);
    });

    for (final invalid in [
      '',
      '<html></html>',
      '[]',
      '{}',
      '{"ads":{}}',
      '{"ads":[]}',
    ]) {
      test('rejects "$invalid"', () {
        expect(() => AdsConfig.parse(invalid), throwsFormatException);
      });
    }
  });

  group('AdsConfigRepository', () {
    late MemoryCache cache;
    var requests = 0;

    setUp(() {
      cache = MemoryCache();
      requests = 0;
    });

    Future<AdsConfigSource?> load(
      Future<http.Response> Function() respond, {
      String? fallback,
      String configUrl = url,
    }) async {
      final repository = AdsConfigRepository(
        cache: cache,
        logger: AdsLogger(),
        clientFactory: () => MockClient((_) {
          requests++;
          return respond();
        }),
      );
      final loaded = await repository.load(
        url: configUrl,
        timeout: const Duration(milliseconds: 20),
        attempts: 2,
        fallbackJson: fallback,
      );
      return loaded?.source;
    }

    test('uses the remote config and caches it', () async {
      final source = await load(() async => http.Response(configJson(), 200));
      await pumpEventQueue();

      expect(source, AdsConfigSource.remote);
      expect(cache.values[url], configJson());
    });

    test('uses the cache when the network fails, after retrying', () async {
      cache.values[url] = configJson();

      final source = await load(() => throw http.ClientException('offline'));

      expect(source, AdsConfigSource.cache);
      expect(requests, 2);
    });

    test('times out a stalled request', () async {
      cache.values[url] = configJson();

      final source = await load(
        () => Future.delayed(
          const Duration(seconds: 1),
          () => http.Response(configJson(), 200),
        ),
      );

      expect(source, AdsConfigSource.cache);
    });

    test('does not cache or retry an invalid response', () async {
      cache.values[url] = configJson();

      final source = await load(
        () async => http.Response('<html>captive portal</html>', 200),
      );

      expect(source, AdsConfigSource.cache);
      expect(requests, 1);
      expect(cache.values[url], configJson());
    });

    test('does not retry a 404', () async {
      await load(() async => http.Response('', 404));

      expect(requests, 1);
    });

    test('uses the fallback when nothing else works', () async {
      cache.values[url] = 'corrupted';

      final source = await load(
        () async => http.Response('', 500),
        fallback: configJson(),
      );

      expect(source, AdsConfigSource.fallback);
    });

    test('returns null for a bad URL without a fallback', () async {
      final source = await load(
        () async => http.Response(configJson(), 200),
        configUrl: 'not a url',
      );

      expect(source, isNull);
      expect(requests, 0);
    });
  });
}
