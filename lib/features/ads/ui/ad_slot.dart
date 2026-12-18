import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../resources/app_dimen.dart';
import '../model/ad.dart';
import '../provider/ad_events.dart';
import '../provider/ads_notifier.dart';
import 'ad_actions.dart';
import 'package:drup/theme/fixed_colors.dart';

/// One ad slot (spec 0010): a slim 3:1 banner, or nothing at all.
///
/// The slot picks its ad when it goes from hidden to visible (when it is
/// built, and when the screen comes back from under another one) and keeps
/// that ad until it is hidden again, even if the ad ends meanwhile (AC-12,
/// AC-17). It takes no space until its banner image has loaded, and stays
/// collapsed when there is no live ad, ads are off, the app is offline, the
/// fetch failed, the image fails to load, or the person closed it (AC-13,
/// AC-16). It never shows a box, spinner or error, and never delays the
/// screen around it. Images are cached on the phone (AC-19).
class AdSlot extends ConsumerStatefulWidget {
  const AdSlot({
    super.key,
    required this.placement,
    this.padding = EdgeInsets.zero,
    this.beforeScreenAction,
    this.screenActions = true,
    this.random,
  });

  /// Which slot this is, one of [AdPlacement].
  final String placement;

  /// Space around the banner, applied only while a banner shows.
  final EdgeInsets padding;

  /// Runs before a tap opens an app screen, such as closing the dialog the
  /// slot sits in (spec 0010, AC-14).
  final VoidCallback? beforeScreenAction;

  /// Whether a tap may open an app screen. Off where leaving the screen
  /// would interrupt something, such as the search for a driver; links still
  /// open in the in app browser.
  final bool screenActions;

  /// The source of the weighted pick; tests pass a seeded one.
  final Random? random;

  @override
  ConsumerState<AdSlot> createState() => _AdSlotState();
}

class _AdSlotState extends ConsumerState<AdSlot> {
  static final _defaultRandom = Random();

  Ad? _ad;

  /// Whether the slot's screen is on top. A screen pushed over it (even from
  /// a parent navigator) turns tickers off below it, so this flips to false.
  bool _onScreen = false;

  Random get _random => widget.random ?? _defaultRandom;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final onScreen = TickerMode.valuesOf(context).enabled;
    if (onScreen && !_onScreen) _appeared();
    _onScreen = onScreen;
  }

  /// The slot went from hidden to visible: pick afresh, and refetch in the
  /// background if the cache is old (spec 0010, AC-10, AC-12).
  void _appeared() {
    _ad = ref.read(adsProvider).pick(widget.placement, DateTime.now(), _random);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(adsProvider.notifier).refreshIfStale();
    });
  }

  @override
  Widget build(BuildContext context) {
    // A refetch that drops the shown ad (ads switched off, mode switch, sign
    // out) or brings the first ads in picks again; otherwise the pick holds.
    ref.listen<AdsState>(adsProvider, (_, next) {
      final current = _ad;
      if (current != null && next.holds(current)) return;
      setState(() {
        _ad = _onScreen
            ? next.pick(widget.placement, DateTime.now(), _random)
            : null;
      });
    });
    final closed = ref.watch(
      adsProvider.select((s) => s.closed.contains(widget.placement)),
    );
    final ad = closed ? null : _ad;

    final content = ad == null
        ? const SizedBox(width: double.infinity)
        : _Banner(
            key: ValueKey(ad.id),
            ad: ad,
            image: ref.read(adImageProvider)(
              ad.imageUrl,
              (MediaQuery.sizeOf(context).width *
                      MediaQuery.devicePixelRatioOf(context))
                  .round(),
            ),
            tappable: adHasAction(ad, screens: widget.screenActions),
            padding: widget.padding,
            onTap: () {
              // Counted before the action runs: a dialog closing may take
              // this slot with it (spec 0010, AC-15).
              ref.read(adEventsProvider).tap(ad.id, widget.placement);
              runAdAction(
                ref,
                ad,
                beforeScreen: widget.beforeScreenAction,
                screens: widget.screenActions,
              );
            },
            onPainted: () {
              // One view per ad per slot per session, once the banner has
              // painted while its screen is on top (spec 0010, AC-15).
              if (mounted && _onScreen && _ad?.id == ad.id) {
                ref.read(adEventsProvider).view(ad.id, widget.placement);
              }
            },
            onClose: () =>
                ref.read(adsProvider.notifier).close(widget.placement),
          );

    // Inside a dialog (which sizes itself to its content's natural width) the
    // banner takes the width the dialog already has, never the image's.
    return _NoIntrinsicWidth(
      // With reduced motion the slot simply changes size. (An AnimatedSize
      // with a zero duration trips a layout assertion as it collapses.)
      child: MediaQuery.of(context).disableAnimations
          ? content
          : AnimatedSize(
              duration: const Duration(milliseconds: 200),
              // Ease out as the banner grows in, ease in as it collapses.
              curve: ad == null ? Curves.easeIn : Curves.easeOut,
              alignment: Alignment.topCenter,
              child: content,
            ),
    );
  }
}

/// Where a banner's image comes from: the phone's image cache, decoded at the
/// width it is drawn rather than Cloudinary's full 1200 (spec 0010, AC-19).
/// Tests swap in an in memory image.
final adImageProvider = Provider<ImageProvider Function(String url, int width)>(
  (ref) =>
      (url, width) => ResizeImage.resizeIfNeeded(
        width,
        null,
        CachedNetworkImageProvider(url),
      ),
);

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.ad,
    required this.image,
    required this.tappable,
    required this.padding,
    required this.onTap,
    required this.onClose,
    required this.onPainted,
  });

  final Ad ad;
  final ImageProvider image;
  final bool tappable;
  final EdgeInsets padding;
  final VoidCallback onTap;
  final VoidCallback onClose;

  /// Runs after a frame with the banner image painted.
  final VoidCallback onPainted;

  /// What the slot shows until the image is ready, or when it fails: nothing.
  static const _collapsed = SizedBox(width: double.infinity);

  @override
  Widget build(BuildContext context) {
    return Image(
      image: image,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _collapsed,
      frameBuilder: (context, picture, frame, synchronous) {
        if (frame == null && !synchronous) return _collapsed;
        WidgetsBinding.instance.addPostFrameCallback((_) => onPainted());
        return Padding(
          padding: padding,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Corners.c10),
            child: AspectRatio(
              aspectRatio: 3,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // One item for screen readers, read as its alt text, and a
                  // button only when a tap does something (AC-13).
                  Semantics(
                    container: true,
                    image: true,
                    button: tappable,
                    label: ad.altText,
                    onTap: tappable ? onTap : null,
                    child: ExcludeSemantics(
                      child: GestureDetector(
                        onTap: tappable ? onTap : null,
                        child: picture,
                      ),
                    ),
                  ),
                  // Its own 44 point touch area, on top of the banner, so a
                  // close never counts as a tap on the ad.
                  Positioned(
                    top: 0,
                    right: 0,
                    child: _CloseButton(onPressed: onClose),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Reports no natural width, so a parent that sizes to its children's natural
/// width (an [AlertDialog]) ignores the banner image and keeps its own size.
class _NoIntrinsicWidth extends SingleChildRenderObjectWidget {
  const _NoIntrinsicWidth({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNoIntrinsicWidth();
}

class _RenderNoIntrinsicWidth extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // Its own node, so a parent that merges its children (an empty state
    // read as one item) never swallows it (spec 0010, AC-13).
    return Semantics(
      container: true,
      button: true,
      label: 'Close ad',
      onTap: onPressed,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: FixedColors.white.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, size: 24, color: FixedColors.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
