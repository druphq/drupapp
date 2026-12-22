import 'package:drup/data/services/google_maps_service.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _c(String name, List<String> types) => {
  'long_name': name,
  'types': types,
};

/// Trimmed from real Google replies near Aba on 2026-12-22.
void main() {
  test('a first result with no street takes the street from a later one', () {
    final results = [
      {
        'types': ['premise', 'street_address'],
        'formatted_address': '49M9+V59, Street, Aba 450102, Abia, Nigeria',
        'address_components': [
          _c('49M9+V59', ['plus_code']),
          _c('Street', ['neighborhood', 'political']),
          _c('Aba', ['locality', 'political']),
        ],
      },
      {
        'types': ['plus_code'],
        'formatted_address': '49P9+54 Aba, Nigeria',
        'address_components': [
          _c('49P9+54', ['plus_code']),
        ],
      },
      {
        'types': ['route'],
        'formatted_address': 'Oreari St, Aba, 450102, Abia, Nigeria',
        'address_components': [
          _c('Oreari Street', ['route']),
          _c('Aba', ['locality', 'political']),
        ],
      },
    ];
    expect(placeNameFromGeocode(results), {
      'name': 'Oreari Street',
      'address': 'Oreari St, Aba, 450102, Abia, Nigeria',
    });
  });

  test('a first result with a street keeps it', () {
    final results = [
      {
        'formatted_address': '26 Aba-Owerri Rd, Aba, 450102, Abia, Nigeria',
        'address_components': [
          _c('26', ['street_number']),
          _c('Aba-Owerri Road', ['route']),
          _c('Aba', ['neighborhood', 'political']),
        ],
      },
    ];
    expect(placeNameFromGeocode(results)['name'], 'Aba-Owerri Road');
  });

  test('a leading plus code is dropped from the address', () {
    final results = [
      {
        'formatted_address':
            'C47F+26X, Aba-Owerri Expy, Ulakwo 460109, Imo, Nigeria',
        'address_components': [
          _c('C47F+26X', ['plus_code']),
          _c('Aba-Owerri Expressway', ['route']),
        ],
      },
    ];
    expect(placeNameFromGeocode(results), {
      'name': 'Aba-Owerri Expressway',
      'address': 'Aba-Owerri Expy, Ulakwo 460109, Imo, Nigeria',
    });
  });

  test('with no street anywhere, the area name is used', () {
    final results = [
      {
        'formatted_address': 'Aba, Abia, Nigeria',
        'address_components': [
          _c('49P9+54', ['plus_code']),
          _c('Aba', ['locality', 'political']),
        ],
      },
    ];
    expect(placeNameFromGeocode(results), {
      'name': 'Aba',
      'address': 'Aba, Abia, Nigeria',
    });
  });
}
