import 'package:drup/features/calls/model/call.dart';
import 'package:flutter_test/flutter_test.dart';

/// Spec 0009, AC-27: how the app names the other person on a call. A driver
/// sees the person who booked a delivery as "Sender", and every sentence that
/// names them (the microphone explainer, the badge's screen reader text, the
/// outcome words) says "the sender". The call screen reads the words from
/// the server's role label, since an incoming call knows only that.
void main() {
  test('a driver names the person who booked by the ride type', () {
    expect(riderRoleLabel('delivery'), 'Sender');
    expect(riderRoleLabel('DELIVERY'), 'Sender');
    expect(riderRoleLabel('individual'), 'Passenger');
    expect(riderRoleLabel('shared_2'), 'Passenger');
    // A push from an older server carries no ride type.
    expect(riderRoleLabel(''), 'Passenger');
    expect(riderRoleLabel(null), 'Passenger');
  });

  test('a role label gives the words that name the other person', () {
    expect(otherPersonFor('Your driver'), 'your driver');
    expect(otherPersonFor('Sender'), 'the sender');
    expect(otherPersonFor('Passenger'), 'your passenger');
    expect(otherPersonFor(null), 'your passenger');
  });
}
