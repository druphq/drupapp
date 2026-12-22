/// Decides when the follow camera stops (spec 0006, AC-7): only a camera move
/// that starts while the driver's finger is on the map stops it. The app's
/// own camera moves, even right after a tap, never do.
class FollowCameraGate {
  bool _following = true;
  bool _touching = false;

  bool get following => _following;

  void pointerDown() => _touching = true;

  /// Finger lifted or the touch was cancelled.
  void pointerUp() => _touching = false;

  /// A camera move started. Returns true when it stopped following, so the
  /// screen shows Recenter.
  bool cameraMoveStarted({required bool routing}) {
    if (_touching && _following && routing) {
      _following = false;
      return true;
    }
    return false;
  }

  /// The driver asked to look somewhere else, such as the pickup point, so
  /// the camera stops following and Recenter shows. Without a route there is
  /// nothing to follow, so nothing changes. Returns true when this
  /// turned following off.
  bool pause({required bool routing}) {
    if (!routing || !_following) return false;
    _following = false;
    return true;
  }

  /// Recenter was tapped, or a new leg started. Returns true when this turned
  /// following back on.
  bool resume() {
    if (_following) return false;
    _following = true;
    return true;
  }
}
