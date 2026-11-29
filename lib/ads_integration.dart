/// AdMob and AppLovin MAX integration driven by a remote JSON config.
///
/// Start with [AdsManager.initialize] from your splash screen, then use the
/// `show*` methods and the [AdsBanner] / [AdsNative] widgets.
library;

export 'src/ads_manager.dart' show AdsManager;
export 'src/config/ads_config.dart';
export 'src/config/ads_config_repository.dart'
    show AdsConfigCache, AdsConfigSource, SharedPreferencesAdsConfigCache;
export 'src/consent/consent_gateway.dart';
export 'src/core/ad_types.dart';
export 'src/core/ads_events.dart';
export 'src/core/ads_options.dart';
export 'src/core/ads_results.dart';
export 'src/networks/ad_network_adapter.dart';
export 'src/widgets/ads_banner.dart';
export 'src/widgets/ads_native.dart';
