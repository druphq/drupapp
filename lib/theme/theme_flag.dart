import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The release switch for dark mode (spec 0011, AC-11).
///
/// While false, the app is always light and the Appearance row is hidden.
/// Turn it on only once every screen reads its colors from `context.colors`
/// and has been checked in both themes. Rolling back is setting it to false.
const bool kDarkModeReady = true;

/// Reads [kDarkModeReady]. Tests override this provider to try dark mode.
final darkModeReadyProvider = Provider<bool>((_) => kDarkModeReady);
