import 'package:flutter/widgets.dart';

import '../ads_manager.dart';
import '../core/ad_types.dart';
import 'inline_ad_view.dart';

/// An adaptive banner that fills the available width.
///
/// It takes no space while there is no ad, and disappears when ads are removed
/// or the config disables banners. Each instance owns its own ad.
class AdsBanner extends StatelessWidget {
  const AdsBanner({super.key, this.placeholder, this.manager});

  /// Shown while loading. Give it a fixed height to avoid a layout jump.
  final Widget? placeholder;

  /// Defaults to [AdsManager.instance].
  final AdsManager? manager;

  @override
  Widget build(BuildContext context) {
    final ads = manager ?? AdsManager.instance;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            (constraints.hasBoundedWidth
                    ? constraints.maxWidth
                    : MediaQuery.sizeOf(context).width)
                .truncate();
        if (width <= 0) return const SizedBox.shrink();
        return InlineAdView(
          manager: ads,
          slot: AdSlot.banner,
          // A rotation or an iPad window resize needs a new banner size.
          requestKey: width,
          load: () => ads.takeBanner(width),
          fallbackHeight: 50,
          placeholder: placeholder,
        );
      },
    );
  }
}
