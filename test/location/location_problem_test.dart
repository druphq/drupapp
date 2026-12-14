import 'package:drup/data/services/location_service.dart';
import 'package:drup/features/passenger/ui/widgets/location_permission_bottom_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('location turned off sends the person to the phone settings', () {
    final problem = locationProblemFor(
      LocationPermissionStatus.serviceDisabled,
    );
    expect(problem.message, contains('Location is turned off on your phone'));
    expect(problem.settings, LocationSettingsTarget.device);
  });

  test('access blocked for good sends the person to the app settings', () {
    final problem = locationProblemFor(LocationPermissionStatus.deniedForever);
    expect(problem.message, contains('Location access is blocked for DRUP'));
    expect(problem.settings, LocationSettingsTarget.app);
  });

  test('access refused once is fixed by trying again', () {
    for (final status in [
      LocationPermissionStatus.denied,
      LocationPermissionStatus.notDetermined,
    ]) {
      final problem = locationProblemFor(status);
      expect(problem.message, contains('Tap Try again and choose Allow'));
      expect(problem.settings, isNull);
    }
  });

  test('access granted but no fix means a signal problem', () {
    final problem = locationProblemFor(LocationPermissionStatus.granted);
    expect(
      problem.message,
      "We couldn't find your location. Check your signal, then try again.",
    );
    expect(problem.settings, isNull);
  });

  test('the sheet gives up well within half a minute', () {
    expect(
      LocationPermissionBottomSheet.requestTimeLimit,
      lessThanOrEqualTo(const Duration(seconds: 20)),
    );
    expect(
      LocationService.fixTimeLimit,
      lessThan(LocationPermissionBottomSheet.requestTimeLimit),
    );
  });
}
