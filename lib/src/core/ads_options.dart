import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart' show DebugGeography;

import 'ad_types.dart';
import 'ads_events.dart';

export 'package:google_mobile_ads/google_mobile_ads.dart' show DebugGeography;

/// Colors and shape of the built-in native ad layouts.
@immutable
class AdsNativeStyle {
  const AdsNativeStyle({
    this.backgroundColor = const Color(0xFFFFFFFF),
    this.primaryTextColor = const Color(0xFF111111),
    this.secondaryTextColor = const Color(0xFF666666),
    this.callToActionColor = const Color(0xFF1A73E8),
    this.callToActionTextColor = const Color(0xFFFFFFFF),
    this.cornerRadius = 12,
  });

  final Color backgroundColor;
  final Color primaryTextColor;
  final Color secondaryTextColor;
  final Color callToActionColor;
  final Color callToActionTextColor;
  final double cornerRadius;
}

/// Settings for `AdsManager.initialize`. Only [configUrl] is required.
@immutable
class AdsOptions {
  const AdsOptions({
    required this.configUrl,
    this.fallbackConfigJson,
    this.configRequestTimeout = const Duration(seconds: 8),
    this.configRequestAttempts = 2,
    this.splashTimeout = const Duration(seconds: 30),
    this.pauseSplashTimeoutDuringConsent = true,
    this.preload = const {
      AdSlot.appOpen,
      AdSlot.banner,
      AdSlot.interstitial,
      AdSlot.native,
      AdSlot.rewarded,
    },
    this.adLoadTimeout = const Duration(seconds: 20),
    this.maxLoadRetries = 5,
    this.retryBaseDelay = const Duration(seconds: 4),
    this.showAppOpenAdOnResume = true,
    this.minBackgroundDurationForAppOpenAd = const Duration(seconds: 3),
    this.minInterstitialInterval = Duration.zero,
    this.requestTrackingAuthorization = true,
    this.tagForUnderAgeOfConsent,
    this.consentDebugGeography,
    this.testDeviceIds = const [],
    this.useTestAds = false,
    this.appLovinTestDeviceAdvertisingIds = const [],
    this.appLovinHasUserConsent,
    this.appLovinDoNotSell,
    this.nativeLayout = AdsNativeLayout.medium,
    this.nativeStyle = const AdsNativeStyle(),
    this.nativeFactoryId,
    this.onEvent,
    this.enableLogging = kDebugMode,
  });

  /// URL of the remote JSON config. It must be `https`, because iOS App
  /// Transport Security blocks plain `http`.
  final String configUrl;

  /// Used only when the remote config cannot be fetched and nothing is cached,
  /// typically on a first launch without a network connection.
  final String? fallbackConfigJson;

  /// Timeout of a single config request.
  final Duration configRequestTimeout;

  /// How many times the config request is tried before using a fallback.
  final int configRequestAttempts;

  /// The longest `initialize` keeps the splash screen waiting.
  final Duration splashTimeout;

  /// Whether the [splashTimeout] clock stops while a consent form or the ATT
  /// dialog waits for the user. When `false` the timeout is pure wall-clock
  /// time, and the app may leave the splash screen while a dialog is open.
  final bool pauseSplashTimeoutDuringConsent;

  /// The formats fetched during `initialize`. Slots disabled by the remote
  /// config are always skipped.
  final Set<AdSlot> preload;

  /// Timeout of a single ad load attempt.
  final Duration adLoadTimeout;

  /// Background retries after a full-screen ad fails to load.
  final int maxLoadRetries;

  /// The first retry delay. It doubles on every retry.
  final Duration retryBaseDelay;

  /// Whether an app open ad is shown when the app returns to the foreground.
  final bool showAppOpenAdOnResume;

  /// How long the app must stay in the background before a resume shows an app
  /// open ad.
  final Duration minBackgroundDurationForAppOpenAd;

  /// Minimum time between two interstitials.
  final Duration minInterstitialInterval;

  /// Whether to show the iOS App Tracking Transparency dialog.
  final bool requestTrackingAuthorization;

  /// Forwarded to Google UMP.
  final bool? tagForUnderAgeOfConsent;

  /// Forces a UMP geography on test devices. Ignored in release builds.
  final DebugGeography? consentDebugGeography;

  /// AdMob / UMP test device IDs, as printed in the device log.
  final List<String> testDeviceIds;

  /// Replaces every AdMob ad unit ID with Google's public demo ID.
  final bool useTestAds;

  /// Advertising IDs (IDFA) that AppLovin should serve test ads to.
  final List<String> appLovinTestDeviceAdvertisingIds;

  /// Set only if you collect GDPR consent for AppLovin yourself. By default
  /// AppLovin reads the IAB TCF string that UMP writes.
  final bool? appLovinHasUserConsent;

  /// The US "do not sell or share" choice, forwarded to AppLovin.
  final bool? appLovinDoNotSell;

  /// The native layout that is preloaded and used by default.
  final AdsNativeLayout nativeLayout;

  /// Appearance of the built-in native layouts.
  final AdsNativeStyle nativeStyle;

  /// AdMob only: the ID of a custom `NativeAdFactory` registered in native
  /// code. It replaces the built-in template.
  final String? nativeFactoryId;

  /// Receives every ad event.
  final AdsEventListener? onEvent;

  /// Whether the package prints diagnostic messages.
  final bool enableLogging;
}
