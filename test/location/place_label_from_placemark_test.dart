import 'package:drup/data/services/location_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';

void main() {
  test('Android: the street comes from thoroughfare, never the plus code', () {
    // What a Samsung phone answered near Ulakwo on 2026-12-22.
    final place = Placemark(
      name: 'C47F+26X',
      street: 'C47F+26X',
      thoroughfare: 'Aba-Owerri Expressway',
      subThoroughfare: '',
      subLocality: '',
      locality: 'Ulakwo',
      country: 'Nigeria',
    );
    expect(placeLabelFromPlacemark(place), {
      'name': 'Aba-Owerri Expressway',
      'address': 'Aba-Owerri Expressway, Ulakwo, Nigeria',
    });
  });

  test('with no street, the area name is used', () {
    final place = Placemark(
      name: 'Obi Ngwa',
      subLocality: 'Obi Ngwa',
      locality: 'Ngwa',
      country: 'Nigeria',
    );
    expect(placeLabelFromPlacemark(place), {
      'name': 'Obi Ngwa',
      'address': 'Obi Ngwa, Ngwa, Nigeria',
    });
  });
}
