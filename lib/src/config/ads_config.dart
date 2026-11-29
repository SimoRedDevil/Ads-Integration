import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../core/ad_types.dart';

/// The ad unit IDs of one network. Each slot holds a waterfall: IDs are tried
/// in order until one fills.
@immutable
class NetworkAdUnits {
  const NetworkAdUnits({this.sdkKey = '', this.ids = const {}});

  /// The AppLovin SDK key. Empty for AdMob.
  final String sdkKey;

  final Map<AdSlot, List<String>> ids;

  List<String> operator [](AdSlot slot) => ids[slot] ?? const [];
}

/// Which ad units to use, and which network serves each slot.
@immutable
class AdsConfig {
  const AdsConfig({
    this.admob = const NetworkAdUnits(),
    this.applovin = const NetworkAdUnits(),
    this.providers = const {},
  });

  /// Parses the remote JSON document.
  ///
  /// Throws a [FormatException] if the document does not have the
  /// `ads.settings` structure. Problems inside a single field are not fatal:
  /// the affected slot is disabled.
  factory AdsConfig.parse(String source) {
    final Object? root = jsonDecode(source);
    final ads = root is Map ? root['ads'] : null;
    final settings = ads is Map ? ads['settings'] : null;
    if (ads is! Map || settings is! Map) {
      throw const FormatException('Config must contain "ads.settings".');
    }

    final providers = <AdSlot, AdNetwork>{};
    for (final entry in _settingKeys.entries) {
      for (final key in entry.value) {
        final network = _network(settings[key]);
        if (network != null) {
          providers[entry.key] = network;
          break;
        }
      }
    }

    return AdsConfig(
      admob: _units(ads['admob']),
      applovin: _units(ads['applovin']),
      providers: Map.unmodifiable(providers),
    );
  }

  final NetworkAdUnits admob;
  final NetworkAdUnits applovin;

  /// The network chosen per slot. A missing slot is disabled.
  final Map<AdSlot, AdNetwork> providers;

  NetworkAdUnits unitsOf(AdNetwork network) =>
      network == AdNetwork.admob ? admob : applovin;

  /// The network that serves [slot], or `null` if the slot is disabled, has no
  /// ad unit IDs, or needs an AppLovin SDK key that is missing.
  AdNetwork? networkFor(AdSlot slot) {
    final network = providers[slot];
    if (network == null || unitsOf(network)[slot].isEmpty) return null;
    if (network == AdNetwork.applovin && applovin.sdkKey.isEmpty) return null;
    return network;
  }

  /// The ad unit waterfall for [slot]. Empty when the slot is disabled.
  List<String> adUnitIds(AdSlot slot) {
    final network = networkFor(slot);
    return network == null ? const [] : unitsOf(network)[slot];
  }

  bool get hasAnyAds => AdSlot.values.any((s) => networkFor(s) != null);

  // `nativees` is the spelling used by existing config files.
  static const _settingKeys = <AdSlot, List<String>>{
    AdSlot.appOpen: ['openads', 'openAds'],
    AdSlot.banner: ['banners', 'banner'],
    AdSlot.interstitial: ['inters', 'inter'],
    AdSlot.native: ['nativees', 'natives', 'native'],
    AdSlot.rewarded: ['rewards', 'reward'],
  };

  static const _idKeys = <AdSlot, List<String>>{
    AdSlot.appOpen: ['openAdsIds', 'openAdsId'],
    AdSlot.banner: ['bannerIds', 'bannerId'],
    AdSlot.interstitial: ['interIds', 'interId'],
    AdSlot.native: ['nativeIds', 'nativeId'],
    AdSlot.rewarded: ['rewardIds', 'rewardId'],
  };

  static AdNetwork? _network(Object? value) {
    if (value is! String) return null;
    return switch (value.trim().toLowerCase()) {
      'admob' => AdNetwork.admob,
      'applovin' || 'max' => AdNetwork.applovin,
      _ => null,
    };
  }

  static NetworkAdUnits _units(Object? json) {
    if (json is! Map) return const NetworkAdUnits();
    final ids = <AdSlot, List<String>>{};
    for (final entry in _idKeys.entries) {
      for (final key in entry.value) {
        final values = _stringList(json[key]);
        if (values.isNotEmpty) {
          ids[entry.key] = values;
          break;
        }
      }
    }
    final sdkKey = json['sdk_key'] ?? json['sdkKey'];
    return NetworkAdUnits(
      sdkKey: sdkKey is String ? sdkKey.trim() : '',
      ids: Map.unmodifiable(ids),
    );
  }

  /// Accepts both `"id"` and `["id1", "id2"]`.
  static List<String> _stringList(Object? value) {
    final items = value is List ? value : [value];
    return List.unmodifiable(
      items.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty),
    );
  }
}
