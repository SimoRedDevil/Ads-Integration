import 'package:flutter/widgets.dart';

import '../ads_manager.dart';
import '../core/ad_types.dart';
import 'inline_ad_view.dart';

/// A native ad using one of the two built-in layouts.
///
/// It takes no space while there is no ad. Each instance owns its own ad.
class AdsNative extends StatelessWidget {
  const AdsNative({
    super.key,
    this.layout,
    this.height,
    this.placeholder,
    this.manager,
  });

  /// Defaults to `AdsOptions.nativeLayout`, the layout that is preloaded.
  final AdsNativeLayout? layout;

  /// By default the height fits the layout. The AdMob medium layout on iOS
  /// computes it from the width. Others use [AdsNativeLayout.defaultHeight].
  final double? height;

  /// Shown while loading.
  final Widget? placeholder;

  /// Defaults to [AdsManager.instance].
  final AdsManager? manager;

  @override
  Widget build(BuildContext context) {
    final ads = manager ?? AdsManager.instance;
    return ListenableBuilder(
      listenable: ads,
      builder: (context, _) {
        final resolved =
            layout ?? ads.options?.nativeLayout ?? AdsNativeLayout.medium;
        return InlineAdView(
          manager: ads,
          slot: AdSlot.native,
          requestKey: resolved,
          load: () => ads.takeNative(resolved),
          fallbackHeight: resolved.defaultHeight,
          heightOverride: height,
          placeholder: placeholder,
        );
      },
    );
  }
}
