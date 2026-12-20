import 'package:flutter/widgets.dart';

/// Whether the person asked for less motion. Android's "Remove animations"
/// arrives as `disableAnimations`; iOS Reduce Motion arrives only as
/// `reduceMotion`, so both are read. Use this everywhere instead of reading
/// `disableAnimations` alone, which misses every iPhone.
bool prefersLessMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.reduceMotionOf(context);
