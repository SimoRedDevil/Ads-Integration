import 'dart:async';

import 'package:flutter/widgets.dart';

import '../ads_manager.dart';
import '../core/ad_types.dart';
import '../networks/ad_network_adapter.dart';

/// Shared lifecycle of the banner and native widgets: load when the slot is
/// enabled, retry failures, collapse when there is no ad, and dispose.
class InlineAdView extends StatefulWidget {
  const InlineAdView({
    super.key,
    required this.manager,
    required this.slot,
    required this.requestKey,
    required this.load,
    required this.fallbackHeight,
    this.heightOverride,
    required this.placeholder,
  });

  final AdsManager manager;
  final AdSlot slot;

  /// The ad is reloaded when this changes (banner width, native layout).
  final Object requestKey;

  final Future<InlineAdHandle?> Function() load;

  /// Used when the ad has no intrinsic height.
  final double fallbackHeight;

  /// Replaces the height the ad asks for.
  final double? heightOverride;

  /// Shown while loading. When `null` the widget takes no space.
  final Widget? placeholder;

  @override
  State<InlineAdView> createState() => _InlineAdViewState();
}

class _InlineAdViewState extends State<InlineAdView> {
  static const _maxRetries = 3;

  InlineAdHandle? _ad;
  Timer? _retryTimer;
  int _retries = 0;

  /// Identifies the current request; older results are discarded.
  int _request = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.manager.addListener(_sync);
    _scheduleSync();
  }

  @override
  void didUpdateWidget(InlineAdView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.manager != widget.manager) {
      oldWidget.manager.removeListener(_sync);
      widget.manager.addListener(_sync);
    }
    if (oldWidget.requestKey != widget.requestKey ||
        oldWidget.slot != widget.slot ||
        oldWidget.manager != widget.manager) {
      _reset();
      _scheduleSync();
    }
  }

  @override
  void dispose() {
    widget.manager.removeListener(_sync);
    _reset();
    super.dispose();
  }

  void _scheduleSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  void _sync() {
    if (!mounted) return;
    if (!widget.manager.isSlotEnabled(widget.slot)) {
      if (_ad != null || _loading || _retries > 0) setState(_reset);
      return;
    }
    if (_ad == null &&
        !_loading &&
        _retryTimer == null &&
        _retries <= _maxRetries) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    final request = ++_request;
    _loading = true;
    InlineAdHandle? ad;
    try {
      ad = await widget.load();
    } catch (_) {
      ad = null;
    }
    if (!mounted || request != _request) {
      ad?.dispose();
      return;
    }
    _loading = false;
    if (ad == null) {
      _scheduleRetry();
      return;
    }
    ad.failed.addListener(_handleLateFailure);
    setState(() => _ad = ad);
  }

  void _handleLateFailure() {
    if (!mounted || !(_ad?.failed.value ?? false)) return;
    // The view may be building, so replace the ad after this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(_ad?.failed.value ?? false)) return;
      setState(_releaseAd);
      _scheduleRetry();
    });
  }

  void _scheduleRetry() {
    if (++_retries > _maxRetries) return;
    _retryTimer = Timer(Duration(seconds: 15 * _retries), () {
      _retryTimer = null;
      _sync();
    });
  }

  void _releaseAd() {
    final ad = _ad;
    if (ad == null) return;
    _ad = null;
    ad.failed.removeListener(_handleLateFailure);
    // Let the platform view leave the tree before its ad is destroyed.
    WidgetsBinding.instance.addPostFrameCallback((_) => ad.dispose());
    WidgetsBinding.instance.scheduleFrame();
  }

  void _reset() {
    _request++;
    _loading = false;
    _retries = 0;
    _retryTimer?.cancel();
    _retryTimer = null;
    _releaseAd();
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (ad == null) return widget.placeholder ?? const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        var width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final limit = ad.maxWidth;
        if (limit != null && width > limit) width = limit;
        return Center(
          // Take only the height of the ad.
          heightFactor: 1,
          child: SizedBox(
            width: width,
            height:
                widget.heightOverride ??
                ad.heightForWidth(width) ??
                widget.fallbackHeight,
            child: KeyedSubtree(key: ObjectKey(ad), child: ad.build(context)),
          ),
        );
      },
    );
  }
}
