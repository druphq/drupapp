import 'dart:async';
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

/// One ad slot (spec 0010): a slim 3:1 banner, a carousel of them, or
/// nothing at all.
///
/// The slot picks its ads when it goes from hidden to visible (when it is
/// built, and when the screen comes back from under another one) and keeps
/// them until it is hidden again, even if an ad ends meanwhile (AC-12,
/// AC-17). With one live ad it shows that banner. With two or more it slides
/// between them every few seconds, starting with a weighted pick and then
/// going by priority; people can swipe too. With reduced motion it only
/// moves when swiped. It takes no space until its banner image has loaded, and stays
/// collapsed when there is no live ad, ads are off, the app is offline, the
/// fetch failed, or the image fails to load (AC-16). People can't close an
/// ad. It never shows a box, spinner or error, and never delays the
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

  /// The ads this slot shows, in order: a weighted first pick, then the rest
  /// by priority. Empty when there is nothing to show.
  List<Ad> _ads = const [];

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
    _ads = _pickAll(ref.read(adsProvider));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(adsProvider.notifier).refreshIfStale();
    });
  }

  /// Every live ad for this slot: a weighted pick first (AC-12), then the
  /// rest in priority order (the cache is highest priority first).
  List<Ad> _pickAll(AdsState state) {
    final candidates = state.candidatesFor(widget.placement, DateTime.now());
    final first = pickWeighted(candidates, _random);
    if (first == null) return const [];
    return [first, ...candidates.where((ad) => ad.id != first.id)];
  }

  ImageProvider _imageFor(Ad ad) => ref.read(adImageProvider)(
    ad.imageUrl,
    (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context))
        .round(),
  );

  void _tap(Ad ad) {
    // Counted before the action runs: a dialog closing may take this slot
    // with it (spec 0010, AC-15).
    ref.read(adEventsProvider).tap(ad.id, widget.placement);
    runAdAction(
      ref,
      ad,
      beforeScreen: widget.beforeScreenAction,
      screens: widget.screenActions,
    );
  }

  /// One view per ad per slot per session, once its banner has painted while
  /// its screen is on top (spec 0010, AC-15).
  void _viewed(Ad ad) {
    if (mounted && _onScreen && _ads.any((a) => a.id == ad.id)) {
      ref.read(adEventsProvider).view(ad.id, widget.placement);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A refetch that drops a shown ad (ads switched off, mode switch, sign
    // out) or brings the first ads in picks again; otherwise the pick holds.
    ref.listen<AdsState>(adsProvider, (_, next) {
      if (_ads.isNotEmpty && _ads.every(next.holds)) return;
      setState(() => _ads = _onScreen ? _pickAll(next) : const []);
    });
    // Ads can't be closed: a slot shows its ads for as long as there are any.
    final reduceMotion = MediaQuery.of(context).disableAnimations;

    final Widget content;
    if (_ads.isEmpty) {
      content = const SizedBox(width: double.infinity);
    } else if (_ads.length == 1) {
      final ad = _ads.single;
      content = _Banner(
        key: ValueKey(ad.id),
        ad: ad,
        image: _imageFor(ad),
        tappable: adHasAction(ad, screens: widget.screenActions),
        padding: widget.padding,
        onTap: () => _tap(ad),
        onPainted: () => _viewed(ad),
      );
    } else {
      content = _AdCarousel(
        key: ValueKey(_ads.map((ad) => ad.id).join(',')),
        ads: _ads,
        imageFor: _imageFor,
        tappable: (ad) => adHasAction(ad, screens: widget.screenActions),
        padding: widget.padding,
        autoAdvance: _onScreen && !reduceMotion,
        reduceMotion: reduceMotion,
        onTap: _tap,
        onShown: _viewed,
      );
    }

    // Inside a dialog (which sizes itself to its content's natural width) the
    // banner takes the width the dialog already has, never the image's.
    return _NoIntrinsicWidth(
      // With reduced motion the slot simply changes size. (An AnimatedSize
      // with a zero duration trips a layout assertion as it collapses.)
      child: reduceMotion
          ? content
          : AnimatedSize(
              duration: const Duration(milliseconds: 200),
              // Ease out as the banner grows in, ease in as it collapses.
              curve: _ads.isEmpty ? Curves.easeIn : Curves.easeOut,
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
    required this.onPainted,
  });

  final Ad ad;
  final ImageProvider image;
  final bool tappable;
  final EdgeInsets padding;
  final VoidCallback onTap;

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
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Two or more ads in one slot, sliding from one to the next (spec 0010,
/// AC-12 as changed on 2026-12-20).
///
/// Each image loads before its slide joins; a slide whose image fails is
/// dropped, and the slot stays collapsed until one has loaded (AC-16). It
/// moves on every [interval] while its screen is on top, stops while the
/// person drags, and with reduced motion only moves when swiped. A view is
/// counted when a slide becomes the current one (AC-15), never for the
/// neighbouring slides the page view builds ahead.
class _AdCarousel extends StatefulWidget {
  const _AdCarousel({
    super.key,
    required this.ads,
    required this.imageFor,
    required this.tappable,
    required this.padding,
    required this.autoAdvance,
    required this.reduceMotion,
    required this.onTap,
    required this.onShown,
  });

  final List<Ad> ads;
  final ImageProvider Function(Ad ad) imageFor;
  final bool Function(Ad ad) tappable;
  final EdgeInsets padding;
  final bool autoAdvance;
  final bool reduceMotion;
  final void Function(Ad ad) onTap;
  final void Function(Ad ad) onShown;

  /// How long each ad stays before the next slides in.
  static const interval = Duration(seconds: 5);

  @override
  State<_AdCarousel> createState() => _AdCarouselState();
}

class _AdCarouselState extends State<_AdCarousel> {
  /// Far from zero, so the person can swipe back from the first ad too.
  static const _loopStart = 1000;

  /// The ads whose images loaded, in the slot's order.
  List<Ad> _ready = const [];

  /// Made once the loaded ads are known, so page 0 of the loop is the first.
  PageController? _controller;
  Timer? _timer;
  bool _dragging = false;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _preload());
  }

  Future<void> _preload() async {
    final loaded = <String>{};
    await Future.wait(
      widget.ads.map((ad) async {
        var failed = false;
        await precacheImage(
          widget.imageFor(ad),
          context,
          onError: (_, _) => failed = true,
        );
        if (!failed) loaded.add(ad.id);
      }),
    );
    if (!mounted) return;
    final ready = widget.ads.where((ad) => loaded.contains(ad.id)).toList();
    setState(() {
      _ready = ready;
      _controller = PageController(initialPage: _loopStart * ready.length);
    });
    if (_ready.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onShown(_ready[_current]);
      });
    }
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant _AdCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.autoAdvance != widget.autoAdvance) _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;
    if (!widget.autoAdvance || _dragging || _ready.length < 2) return;
    _timer = Timer.periodic(_AdCarousel.interval, (_) {
      final controller = _controller;
      if (controller == null || !controller.hasClients || _dragging) return;
      controller.nextPage(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Widget _slide(Ad ad) {
    final tappable = widget.tappable(ad);
    // One item for screen readers, read as its alt text, and a button only
    // when a tap does something (AC-13).
    return Semantics(
      container: true,
      image: true,
      button: tappable,
      label: ad.altText,
      onTap: tappable ? () => widget.onTap(ad) : null,
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: tappable ? () => widget.onTap(ad) : null,
          child: Image(image: widget.imageFor(ad), fit: BoxFit.cover),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_ready.isEmpty) return const SizedBox(width: double.infinity);
    final count = _ready.length;

    final Widget slides = count == 1
        ? _slide(_ready.single)
        : NotificationListener<ScrollNotification>(
            onNotification: (note) {
              if (note is ScrollStartNotification && note.dragDetails != null) {
                _dragging = true;
                _syncTimer();
              } else if (note is ScrollEndNotification && _dragging) {
                _dragging = false;
                _syncTimer();
              }
              return false;
            },
            child: PageView.builder(
              controller: _controller,
              onPageChanged: (page) {
                setState(() => _current = page % count);
                widget.onShown(_ready[_current]);
              },
              itemBuilder: (_, page) => _slide(_ready[page % count]),
            ),
          );

    return Padding(
      padding: widget.padding,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Corners.c10),
        child: AspectRatio(
          aspectRatio: 3,
          child: Stack(
            fit: StackFit.expand,
            children: [
              slides,
              if (count > 1)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 6,
                  child: ExcludeSemantics(
                    child: _Dots(
                      count: count,
                      current: _current,
                      reduceMotion: widget.reduceMotion,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Which slide is showing: small dots over the bottom of the banner, the
/// current one wider. Decorative, so screen readers skip them.
class _Dots extends StatelessWidget {
  const _Dots({
    required this.count,
    required this.current,
    required this.reduceMotion,
  });

  final int count;
  final int current;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            width: i == current ? 16 : 6,
            height: 6,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: i == current ? 1 : 0.6),
              borderRadius: BorderRadius.circular(3),
              boxShadow: const [
                BoxShadow(color: Color(0x66000000), blurRadius: 3),
              ],
            ),
          ),
      ],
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
