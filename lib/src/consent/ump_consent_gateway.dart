import 'dart:async';

import 'package:app_tracking_transparency/app_tracking_transparency.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../core/ads_logger.dart';
import '../core/ads_options.dart';
import 'consent_gateway.dart';

/// Google UMP followed by the iOS App Tracking Transparency dialog.
class UmpConsentGateway implements ConsentGateway {
  UmpConsentGateway(this.logger);

  final AdsLogger logger;

  static const _networkTimeout = Duration(seconds: 15);
  // A safety net in case an SDK never reports that its dialog closed.
  static const _interactionTimeout = Duration(minutes: 5);
  static const _attSettleDelay = Duration(milliseconds: 500);

  @override
  Future<ConsentOutcome> gather(
    AdsOptions options,
    InteractionRunner runInteraction,
  ) async {
    String? error;
    try {
      await _updateConsentInfo(options);
      await _showFormIfRequired(runInteraction);
    } catch (e) {
      error = _describe(e);
      logger('UMP consent failed: $error');
    }

    var tracking = TrackingStatus.notSupported;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        // UMP may already have triggered ATT through its IDFA message. In that
        // case the status is determined and no second dialog is requested.
        tracking = await runInteraction(
          () => _resolveTracking(options.requestTrackingAuthorization),
        );
      } catch (e) {
        logger('App Tracking Transparency failed: $e');
        error ??= '$e';
      }
    }

    // Consent from an earlier session stays valid even if this update failed.
    return ConsentOutcome(
      canRequestAds: await canRequestAds(),
      trackingStatus: tracking,
      error: error,
    );
  }

  Future<void> _updateConsentInfo(AdsOptions options) {
    final completer = Completer<void>();
    final debugGeography = kReleaseMode ? null : options.consentDebugGeography;
    ConsentInformation.instance.requestConsentInfoUpdate(
      ConsentRequestParameters(
        tagForUnderAgeOfConsent: options.tagForUnderAgeOfConsent,
        consentDebugSettings: debugGeography == null
            ? null
            : ConsentDebugSettings(
                debugGeography: debugGeography,
                testIdentifiers: options.testDeviceIds,
              ),
      ),
      () {
        if (!completer.isCompleted) completer.complete();
      },
      (formError) {
        if (!completer.isCompleted) completer.completeError(formError);
      },
    );
    return completer.future.timeout(_networkTimeout);
  }

  /// Downloading the form counts against the splash timeout; reading it does
  /// not. That is why `loadAndShowConsentFormIfRequired` is not used here.
  Future<void> _showFormIfRequired(InteractionRunner runInteraction) async {
    final status = await ConsentInformation.instance.getConsentStatus();
    if (status != ConsentStatus.required) return;
    if (!await ConsentInformation.instance.isConsentFormAvailable()) return;

    final loaded = Completer<ConsentForm>();
    ConsentForm.loadConsentForm(
      (form) {
        if (!loaded.isCompleted) loaded.complete(form);
      },
      (formError) {
        if (!loaded.isCompleted) loaded.completeError(formError);
      },
    );
    final form = await loaded.future.timeout(_networkTimeout);

    await runInteraction(() async {
      await _waitUntilActive();
      final dismissed = Completer<void>();
      form.show((formError) {
        if (formError != null) logger('Consent form: ${formError.message}');
        if (!dismissed.isCompleted) dismissed.complete();
      });
      await dismissed.future.timeout(_interactionTimeout, onTimeout: () {});
    });
    unawaited(form.dispose());
  }

  /// iOS silently ignores an ATT request made while the app is not active, so
  /// wait until it is, and retry once.
  Future<TrackingStatus> _resolveTracking(bool request) async {
    var status = await AppTrackingTransparency.trackingAuthorizationStatus;
    if (!request) return status;
    for (
      var attempt = 0;
      attempt < 2 && status == TrackingStatus.notDetermined;
      attempt++
    ) {
      await _waitUntilActive();
      await Future<void>.delayed(_attSettleDelay);
      status = await AppTrackingTransparency.requestTrackingAuthorization()
          .timeout(_interactionTimeout);
    }
    return status;
  }

  Future<void> _waitUntilActive() async {
    final binding = WidgetsBinding.instance;
    await binding.endOfFrame.timeout(
      const Duration(seconds: 2),
      onTimeout: () {},
    );
    final state = binding.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) return;

    final resumed = Completer<void>();
    final listener = AppLifecycleListener(
      onResume: () {
        if (!resumed.isCompleted) resumed.complete();
      },
    );
    try {
      await resumed.future.timeout(_interactionTimeout);
    } finally {
      listener.dispose();
    }
  }

  @override
  Future<bool> canRequestAds() async {
    try {
      return await ConsentInformation.instance.canRequestAds();
    } catch (e) {
      logger('Could not read the consent state: $e');
      return false;
    }
  }

  @override
  Future<bool> isPrivacyOptionsRequired() async {
    try {
      return await ConsentInformation.instance
              .getPrivacyOptionsRequirementStatus() ==
          PrivacyOptionsRequirementStatus.required;
    } catch (e) {
      logger('Could not read the privacy options state: $e');
      return false;
    }
  }

  @override
  Future<String?> showPrivacyOptionsForm() async {
    final completer = Completer<String?>();
    try {
      await ConsentForm.showPrivacyOptionsForm((formError) {
        if (!completer.isCompleted) completer.complete(formError?.message);
      });
    } catch (e) {
      return '$e';
    }
    return completer.future;
  }

  @override
  Future<void> reset() => ConsentInformation.instance.reset();

  String _describe(Object error) =>
      error is FormError ? '${error.errorCode}: ${error.message}' : '$error';
}
