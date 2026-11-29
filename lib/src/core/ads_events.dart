import 'ad_types.dart';

/// What happened to an ad.
enum AdsEventType {
  loaded,
  loadFailed,
  shown,
  showFailed,
  dismissed,
  clicked,
  impression,
  rewardEarned,
  revenuePaid,
}

/// Impression-level revenue, for forwarding to analytics.
class AdRevenue {
  const AdRevenue({required this.value, required this.currencyCode});

  /// Revenue in whole currency units (not micros).
  final double value;

  /// ISO 4217 code, for example `USD`.
  final String currencyCode;
}

/// A reward granted by a rewarded ad.
class AdReward {
  const AdReward({required this.amount, required this.type});

  final num amount;
  final String type;

  @override
  String toString() => 'AdReward($amount $type)';
}

/// An ad lifecycle event, delivered to `AdsOptions.onEvent`.
class AdsEvent {
  const AdsEvent({
    required this.type,
    required this.slot,
    required this.network,
    required this.adUnitId,
    this.message,
    this.revenue,
  });

  final AdsEventType type;
  final AdSlot slot;
  final AdNetwork network;
  final String adUnitId;

  /// Error details for the failure events.
  final String? message;

  /// Set only for [AdsEventType.revenuePaid].
  final AdRevenue? revenue;

  @override
  String toString() =>
      'AdsEvent(${type.name}, ${slot.name}, ${network.name}, $adUnitId'
      '${message == null ? '' : ', $message'})';
}

/// Receives every [AdsEvent].
typedef AdsEventListener = void Function(AdsEvent event);
