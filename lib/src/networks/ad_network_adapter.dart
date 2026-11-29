import 'package:flutter/widgets.dart';

import '../core/ad_types.dart';
import '../core/ads_events.dart';

/// Thrown when an ad fails to load.
class AdLoadException implements Exception {
  const AdLoadException(this.message);

  final String message;

  @override
  String toString() => 'AdLoadException: $message';
}

/// Callbacks of one full-screen presentation.
class FullScreenShowCallbacks {
  const FullScreenShowCallbacks({
    required this.onShown,
    required this.onFailedToShow,
    required this.onDismissed,
    required this.onReward,
  });

  final VoidCallback onShown;
  final void Function(String message) onFailedToShow;
  final VoidCallback onDismissed;
  final void Function(AdReward reward) onReward;
}

/// A loaded app open, interstitial or rewarded ad. It can be shown once.
abstract interface class FullScreenAdHandle {
  Future<bool> isReady();

  Future<void> show(FullScreenShowCallbacks callbacks);

  void dispose();
}

/// A banner or native ad. It can be mounted in one widget only.
abstract class InlineAdHandle {
  /// The fixed height, or `null` to use the height of the parent.
  double? get height;

  /// The widest the ad should be laid out, or `null` for no limit.
  double? get maxWidth => null;

  /// The height the ad needs at [width], or `null` if the parent decides.
  double? heightForWidth(double width) => height;

  /// Turns `true` if the ad fails after it was handed out.
  ValueNotifier<bool> get failed;

  Widget build(BuildContext context);

  void dispose();
}

/// The operations each ad network implements.
abstract interface class AdNetworkAdapter {
  AdNetwork get network;

  /// Initializes the SDK. Called once, after consent was gathered.
  Future<void> initialize(String sdkKey);

  Future<FullScreenAdHandle> loadFullScreen(AdSlot slot, String adUnitId);

  Future<InlineAdHandle> loadBanner(String adUnitId, int width);

  Future<InlineAdHandle> loadNative(String adUnitId, AdsNativeLayout layout);
}
