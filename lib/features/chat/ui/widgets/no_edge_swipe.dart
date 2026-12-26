import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Keeps Android's edge swipe (Back) from starting on [child] (drupapp spec
/// 0012, AC-15). The chat's mic sits in the phone's right edge strip and is
/// held and slid left to cancel; without this, the slide is taken as Back and
/// the chat closes. Tells Android where [child] is after each layout that
/// moves it, a little wider than drawn, and clears it when [child] goes away.
/// Does nothing on other platforms or where Android can't (before Android 10).
class NoEdgeSwipe extends StatefulWidget {
  const NoEdgeSwipe({super.key, required this.child, this.margin = 8});

  final Widget child;

  /// How far past [child]'s edges the area reaches, for a finger that lands
  /// a little off.
  final double margin;

  @override
  State<NoEdgeSwipe> createState() => _NoEdgeSwipeState();
}

class _NoEdgeSwipeState extends State<NoEdgeSwipe> {
  static const _channel = MethodChannel('drup/gesture_exclusion');
  List<int>? _sent;

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _report() {
    if (!mounted || !_android) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final area = (box.localToGlobal(Offset.zero) & box.size).inflate(
      widget.margin,
    );
    final rect = [
      (area.left * ratio).floor(),
      (area.top * ratio).floor(),
      (area.right * ratio).ceil(),
      (area.bottom * ratio).ceil(),
    ];
    if (listEquals(rect, _sent)) return;
    _sent = rect;
    _send([rect]);
  }

  void _send(List<List<int>> rects) {
    _channel.invokeMethod<void>('set', rects).catchError((Object e) {
      debugPrint('NoEdgeSwipe: $e');
    });
  }

  @override
  void dispose() {
    if (_sent != null && _android) _send(const []);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Rebuild when the keyboard opens or closes, since that moves the child.
    MediaQuery.viewInsetsOf(context);
    MediaQuery.sizeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    return widget.child;
  }
}
