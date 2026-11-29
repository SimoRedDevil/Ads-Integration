/// The ad networks supported by this package.
enum AdNetwork { admob, applovin }

/// The ad formats supported by this package.
enum AdSlot { appOpen, banner, interstitial, native, rewarded }

/// The two built-in native ad layouts.
enum AdsNativeLayout {
  /// A compact row: icon, text and call to action.
  small(defaultHeight: 120),

  /// A card with a large media view.
  medium(defaultHeight: 340);

  const AdsNativeLayout({required this.defaultHeight});

  /// The height used by `AdsNative` when none is given.
  final double defaultHeight;
}
