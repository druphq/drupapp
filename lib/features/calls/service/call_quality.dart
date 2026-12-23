import 'package:drup/features/calls/service/call_media.dart';

/// Decides when to show "Weak connection" (spec 0009, AC-16).
///
/// Each reading compares running totals with the previous reading: loss is
/// the change in `packetsLost` over the change in `packetsLost +
/// packetsReceived`. A reading is bad when loss is above 5% or the round trip
/// is above 400 ms. Two bad readings in a row show the warning; two good ones
/// in a row hide it. A reading with no round trip time, or one where no
/// packets arrived since the last, counts as no reading.
class CallQualityTracker {
  static const _maxLoss = 0.05;
  static const _maxRoundTripSeconds = 0.4;

  CallStatsSample? _previous;
  int _badInARow = 0;
  int _goodInARow = 0;
  bool _weak = false;

  bool get weak => _weak;

  /// Take one reading and return whether the connection counts as weak.
  bool add(CallStatsSample? sample) {
    final roundTrip = sample?.roundTripSeconds;
    if (sample == null || roundTrip == null) return _weak;
    final previous = _previous;
    _previous = sample;
    if (previous == null) return _weak; // the first reading only sets the base

    final lost = (sample.packetsLost - previous.packetsLost).clamp(0, 1 << 31);
    final received = sample.packetsReceived - previous.packetsReceived;
    final total = lost + received;
    if (total <= 0) return _weak;

    final bad = lost / total > _maxLoss || roundTrip > _maxRoundTripSeconds;
    if (bad) {
      _goodInARow = 0;
      if (++_badInARow >= 2) _weak = true;
    } else {
      _badInARow = 0;
      if (++_goodInARow >= 2) _weak = false;
    }
    return _weak;
  }

  /// Start over, as after a reconnect (the totals may start again).
  void reset() {
    _previous = null;
    _badInARow = 0;
    _goodInARow = 0;
    _weak = false;
  }
}
