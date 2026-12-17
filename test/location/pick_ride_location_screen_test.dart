import 'package:drup/core/cache/cache_manager.dart';
import 'package:drup/di/providers.dart';
import 'package:drup/features/passenger/model/location_model.dart';
import 'package:drup/features/passenger/service/recent_locations_service.dart';
import 'package:drup/features/passenger/ui/screens/pick_ride_location_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRecentLocations implements RecentLocationsService {
  @override
  Future<List<LocationModel>> getRecentLocations() async => [
    LocationModel(latitude: 6.5, longitude: 3.35, name: 'Recent Place'),
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  // With location off (or not found yet) there is no current location. Opening
  // the picker then threw a null check, which also stopped recent locations
  // from loading.
  testWidgets('opens without a current location and still lists recents', (
    tester,
  ) async {
    dotenv.testLoad(fileInput: 'API_BASE_URL=http://localhost/api/v1\n');
    SharedPreferences.setMockInitialValues({});
    await CacheManager.instance.init();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recentLocationsServiceProvider.overrideWithValue(
            _FakeRecentLocations(),
          ),
        ],
        child: const MaterialApp(home: PickRideLocationScreen()),
      ),
    );
    await tester.pump(); // post frame callback
    await tester.pump(); // recent locations loaded

    expect(tester.takeException(), isNull);
    expect(find.text('Recent Place'), findsOneWidget);
  });
}
