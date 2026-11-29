import 'package:app_tracking_transparency/app_tracking_transparency.dart';

import '../core/ads_options.dart';

export 'package:app_tracking_transparency/app_tracking_transparency.dart'
    show TrackingStatus;

/// What consent gathering produced.
class ConsentOutcome {
  const ConsentOutcome({
    required this.canRequestAds,
    this.trackingStatus = TrackingStatus.notSupported,
    this.error,
  });

  /// Whether Google UMP allows requesting ads.
  final bool canRequestAds;

  /// The iOS App Tracking Transparency status.
  final TrackingStatus trackingStatus;

  /// The first consent error, for example when offline.
  final String? error;
}

/// Runs an operation that waits for the user, outside the splash timeout.
typedef InteractionRunner =
    Future<T> Function<T>(Future<T> Function() interaction);

/// Collects privacy consent. The default implementation uses Google UMP and
/// iOS App Tracking Transparency. Replace it in tests.
abstract interface class ConsentGateway {
  Future<ConsentOutcome> gather(
    AdsOptions options,
    InteractionRunner runInteraction,
  );

  /// Whether the app must offer a "privacy settings" entry point.
  Future<bool> isPrivacyOptionsRequired();

  /// Shows the UMP privacy options form. Returns an error message, or `null`.
  Future<String?> showPrivacyOptionsForm();

  Future<bool> canRequestAds();

  /// Clears the stored UMP consent. For testing only.
  Future<void> reset();
}
