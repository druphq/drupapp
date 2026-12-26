import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drup/core/animation/reduce_motion.dart';
import 'package:drup/features/chat/model/chat.dart';
import 'package:drup/theme/app_style.dart';
import 'package:drup/theme/fixed_colors.dart';
import 'package:drup/utils/extension.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// The width of a photo or map inside a bubble.
const chatMediaWidth = 240.0;

/// A photo inside a bubble (drupapp spec 0012, AC-14, AC-19): shown from
/// the phone's own copy, with a progress ring while it uploads. Tapping it
/// opens it full screen.
class ChatPhoto extends StatefulWidget {
  const ChatPhoto({
    super.key,
    required this.message,
    required this.load,
    this.progress,
  });

  final ChatMessage message;

  /// Finds or downloads the file on this phone.
  final Future<File?> Function(ChatMessage message) load;

  /// The upload's progress while this photo waits to send.
  final ValueListenable<double?>? progress;

  @override
  State<ChatPhoto> createState() => _ChatPhotoState();
}

class _ChatPhotoState extends State<ChatPhoto> {
  late Future<File?> _file;

  @override
  void initState() {
    super.initState();
    _file = widget.load(widget.message);
  }

  @override
  void didUpdateWidget(ChatPhoto old) {
    super.didUpdateWidget(old);
    // A waiting photo becomes the saved one: same picture, new source.
    if (old.message.id != widget.message.id ||
        old.message.media?.localPath != widget.message.media?.localPath) {
      _file = widget.load(widget.message);
    }
  }

  void _retry() {
    final next = widget.load(widget.message);
    setState(() {
      _file = next;
    });
  }

  double get _height {
    final ratio = widget.message.media?.aspectRatio ?? 4 / 3;
    return (chatMediaWidth / ratio).clamp(150.0, 320.0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final waiting = widget.message.status == ChatMessageStatus.waiting;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: chatMediaWidth,
        height: _height,
        child: FutureBuilder<File?>(
          future: _file,
          builder: (context, snapshot) {
            final file = snapshot.data;
            final Widget picture;
            if (snapshot.connectionState != ConnectionState.done) {
              picture = ColoredBox(
                color: colors.surfaceMuted,
                child: const Center(
                  child: SizedBox.square(
                    dimension: 28,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  ),
                ),
              );
            } else if (file == null) {
              picture = Semantics(
                button: true,
                label: "Photo didn't load. Double tap to try again.",
                child: InkWell(
                  onTap: _retry,
                  child: ColoredBox(
                    color: colors.surfaceMuted,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.refresh,
                            size: 28,
                            color: colors.textSecondary,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            "Photo didn't load. Tap to try again.",
                            textAlign: TextAlign.center,
                            style: TextStyles.t3.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            } else {
              picture = Semantics(
                button: true,
                image: true,
                label: 'Photo. Double tap to open it full screen.',
                child: GestureDetector(
                  onTap: () => openChatPhoto(
                    context,
                    file: file,
                    caption: widget.message.text,
                  ),
                  child: Image.file(
                    file,
                    fit: BoxFit.cover,
                    cacheWidth: (chatMediaWidth * 3).round(),
                    errorBuilder: (_, _, _) => ColoredBox(
                      color: colors.surfaceMuted,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              );
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                picture,
                if (waiting) ChatUploadRing(progress: widget.progress),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A dim cover with the upload's progress ring (AC-14). Before the bytes
/// start moving (offline, or waiting its turn) the ring just turns.
class ChatUploadRing extends StatelessWidget {
  const ChatUploadRing({super.key, required this.progress});

  final ValueListenable<double?>? progress;

  Widget _ring(double? value) => Semantics(
    label: value == null
        ? 'Waiting to send'
        : 'Sending, ${(value * 100).round()} percent',
    child: SizedBox.square(
      dimension: 44,
      child: CircularProgressIndicator(
        value: value,
        strokeWidth: 3.5,
        color: FixedColors.white,
        backgroundColor: FixedColors.onPhotoTrack,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final listenable = progress;
    return ColoredBox(
      color: FixedColors.photoScrim,
      child: Center(
        child: listenable == null
            ? _ring(null)
            : ValueListenableBuilder<double?>(
                valueListenable: listenable,
                builder: (context, value, _) => _ring(value),
              ),
      ),
    );
  }
}

/// Opens a photo full screen, with pinch to zoom (AC-14).
Future<void> openChatPhoto(
  BuildContext context, {
  required File file,
  String? caption,
}) {
  final reduce = prefersLessMotion(context);
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 200),
      reverseTransitionDuration: reduce
          ? Duration.zero
          : const Duration(milliseconds: 160),
      pageBuilder: (_, _, _) => ChatPhotoViewer(file: file, caption: caption),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(
          parent: animation,
          curve: Curves.easeOut,
          reverseCurve: Curves.easeIn,
        ),
        child: child,
      ),
    ),
  );
}

/// A photo full screen on black, pinch to zoom, with its caption.
class ChatPhotoViewer extends StatelessWidget {
  const ChatPhotoViewer({super.key, required this.file, this.caption});

  final File file;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final words = caption?.trim() ?? '';
    return Scaffold(
      backgroundColor: FixedColors.photoBackdrop,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(child: Image.file(file, fit: BoxFit.contain)),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: IconButton(
                  tooltip: 'Close',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  color: FixedColors.white,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close, size: 26),
                ),
              ),
            ),
          ),
          if (words.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: FixedColors.captionScrim,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Text(
                      words,
                      style: TextStyles.t2.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                        color: FixedColors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens Google Maps at a pin (AC-17).
Future<void> openChatLocation(ChatLocation location) async {
  final uri = Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': '${location.lat},${location.lng}',
  });
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (e) {
    debugPrint('Opening maps failed: $e');
  }
}

/// A location pin inside a bubble (AC-17): a small lite mode map with the
/// pin and its label. When the map can't load (no connection, or no Google
/// Play services), a card with a pin icon, the label and "Open in Maps"
/// shows instead. Tapping either opens Google Maps there.
class ChatLocationPin extends StatefulWidget {
  const ChatLocationPin({
    super.key,
    required this.location,
    this.showMap = true,
  });

  final ChatLocation location;

  /// False shows the card straight away (tests, where no map can load).
  final bool showMap;

  /// How long the map has to appear before the card replaces it.
  static const mapTimeout = Duration(seconds: 8);

  @override
  State<ChatLocationPin> createState() => _ChatLocationPinState();
}

class _ChatLocationPinState extends State<ChatLocationPin> {
  late bool _useMap = widget.showMap;
  bool _mapReady = false;
  Timer? _timeout;

  @override
  void initState() {
    super.initState();
    if (_useMap) {
      _timeout = Timer(ChatLocationPin.mapTimeout, () {
        if (mounted && !_mapReady) setState(() => _useMap = false);
      });
      unawaited(_checkConnection());
    }
  }

  Future<void> _checkConnection() async {
    try {
      final results = await Connectivity().checkConnectivity();
      final offline = results.every((r) => r == ConnectivityResult.none);
      if (offline && mounted) setState(() => _useMap = false);
    } catch (_) {
      // Can't tell: the timeout decides.
    }
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final location = widget.location;
    final target = LatLng(location.lat, location.lng);
    final label = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Row(
        children: [
          Icon(Icons.location_on, size: 18, color: colors.error),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              location.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyles.t2.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );

    final Widget top = _useMap
        ? SizedBox(
            height: 140,
            child: AbsorbPointer(
              child: GoogleMap(
                liteModeEnabled: true,
                initialCameraPosition: CameraPosition(target: target, zoom: 16),
                markers: {
                  Marker(markerId: const MarkerId('pin'), position: target),
                },
                zoomControlsEnabled: false,
                mapToolbarEnabled: false,
                myLocationButtonEnabled: false,
                compassEnabled: false,
                onMapCreated: (_) {
                  _mapReady = true;
                  _timeout?.cancel();
                },
              ),
            ),
          )
        : Container(
            height: 72,
            color: colors.surfaceMuted,
            alignment: Alignment.center,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.map_outlined, size: 22, color: colors.textSecondary),
                const SizedBox(width: 8),
                Text(
                  'Open in Maps',
                  style: TextStyles.t2.copyWith(
                    fontSize: 16,
                    color: colors.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          );

    return Semantics(
      button: true,
      label: 'Location: ${location.label}. Double tap to open in Maps.',
      excludeSemantics: true,
      child: Material(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openChatLocation(location),
          child: SizedBox(
            width: chatMediaWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [top, label],
            ),
          ),
        ),
      ),
    );
  }
}
