import 'dart:convert';

import 'package:drup/network/socket_models.dart';
import 'package:flutter_test/flutter_test.dart';

/// The `ride:new` socket event as drup-api sends it (src/services/ride.service.js,
/// local test data). The fare arrives as `estimatedFare`, with no `fare` object
/// and no `isScheduled`. The app required `fare`, so every live request failed
/// to parse and was dropped, and drivers only saw requests from the 15 second
/// poll.
void main() {
  RideNewEvent parse(String payload) => RideNewEvent.fromJson(
    Map<String, dynamic>.from(jsonDecode(payload) as Map),
  );

  test('reads the request the server sends', () {
    final event = parse(_rideNew);

    expect(event.rideId, '6760a1b2c3d4e5f601234567');
    expect(event.rideNumber, 'DRP-1001');
    expect(event.pickup.address, 'Murtala Muhammed Airport');
    expect(event.pickup.coordinates.latitude, 6.5774);
    expect(event.dropoff.address, 'Lekki Phase 1');
    expect(event.fare.totalFare, 5000);
    expect(event.estimatedDistance, 21500);
    expect(event.estimatedDuration, 1830);
    expect(event.isScheduled, isFalse);
  });

  test('still reads a fare object and whole number distances', () {
    final event = parse(
      _rideNew
          .replaceFirst(
            '"estimatedFare": 5000,',
            '"fare": {"totalFare": 4200},',
          )
          .replaceFirst('21500.4', '21500'),
    );

    expect(event.fare.totalFare, 4200);
    expect(event.estimatedDistance, 21500);
  });
}

const _rideNew = '''
{
  "rideId": "6760a1b2c3d4e5f601234567",
  "rideNumber": "DRP-1001",
  "pickup": {
    "address": "Murtala Muhammed Airport",
    "coordinates": {"type": "Point", "coordinates": [3.3211, 6.5774]}
  },
  "dropoff": {
    "address": "Lekki Phase 1",
    "coordinates": {"type": "Point", "coordinates": [3.4746, 6.4478]}
  },
  "estimatedFare": 5000,
  "estimatedDistance": 21500.4,
  "estimatedDuration": 1830,
  "vehicleType": "sedan",
  "rideType": "individual"
}
''';
