import 'package:applovin_max/applovin_max.dart';
import 'package:flutter/material.dart';

import '../core/ad_types.dart';
import '../core/ads_options.dart';

/// The AppLovin counterpart of AdMob's native templates.
class AppLovinNativeView extends StatefulWidget {
  const AppLovinNativeView({
    super.key,
    required this.adUnitId,
    required this.layout,
    required this.style,
    required this.listener,
  });

  final String adUnitId;
  final AdsNativeLayout layout;
  final AdsNativeStyle style;
  final NativeAdListener listener;

  @override
  State<AppLovinNativeView> createState() => _AppLovinNativeViewState();
}

class _AppLovinNativeViewState extends State<AppLovinNativeView> {
  bool _loaded = false;

  @override
  Widget build(BuildContext context) {
    final listener = widget.listener;
    // The view must be laid out to load, so it stays invisible until then.
    return Opacity(
      opacity: _loaded ? 1 : 0,
      child: MaxNativeAdView(
        adUnitId: widget.adUnitId,
        listener: NativeAdListener(
          onAdLoadedCallback: (ad) {
            if (mounted) setState(() => _loaded = true);
            listener.onAdLoadedCallback(ad);
          },
          onAdLoadFailedCallback: listener.onAdLoadFailedCallback,
          onAdClickedCallback: listener.onAdClickedCallback,
          onAdRevenuePaidCallback: listener.onAdRevenuePaidCallback,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: widget.style.backgroundColor,
            borderRadius: BorderRadius.circular(widget.style.cornerRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: widget.layout == AdsNativeLayout.small
                ? _small()
                : _medium(),
          ),
        ),
      ),
    );
  }

  Widget _small() => Row(
    children: [
      const MaxNativeAdIconView(width: 56, height: 56),
      const SizedBox(width: 8),
      Expanded(child: _texts(bodyLines: 2)),
      const SizedBox(width: 8),
      _callToAction(),
    ],
  );

  Widget _medium() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const MaxNativeAdIconView(width: 44, height: 44),
          const SizedBox(width: 8),
          Expanded(child: _texts(bodyLines: 1)),
          const MaxNativeAdOptionsView(width: 20, height: 20),
        ],
      ),
      const SizedBox(height: 8),
      const Expanded(child: MaxNativeAdMediaView()),
      const SizedBox(height: 8),
      _callToAction(),
    ],
  );

  Widget _texts({required int bodyLines}) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      MaxNativeAdTitleView(
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: widget.style.primaryTextColor,
          fontWeight: FontWeight.bold,
          fontSize: 15,
        ),
      ),
      Row(
        children: [
          // Ad networks require a visible ad attribution label.
          Container(
            margin: const EdgeInsetsDirectional.only(end: 4),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFFFCC66),
              borderRadius: BorderRadius.circular(3),
            ),
            child: const Text(
              'Ad',
              style: TextStyle(color: Color(0xFF000000), fontSize: 10),
            ),
          ),
          Expanded(
            child: MaxNativeAdAdvertiserView(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: widget.style.secondaryTextColor,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
      MaxNativeAdBodyView(
        maxLines: bodyLines,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: widget.style.secondaryTextColor, fontSize: 12),
      ),
    ],
  );

  Widget _callToAction() => MaxNativeAdCallToActionView(
    style: ElevatedButton.styleFrom(
      backgroundColor: widget.style.callToActionColor,
      foregroundColor: widget.style.callToActionTextColor,
      padding: const EdgeInsets.symmetric(horizontal: 12),
    ),
  );
}
