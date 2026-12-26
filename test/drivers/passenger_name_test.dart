import 'package:drup/features/drivers/model/passenger_name.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keeps only the first name', () {
    expect(
      passengerFirstName({'firstName': 'Ada', 'lastName': 'Verify'}),
      'Ada',
    );
    expect(
      passengerFirstName({'first_name': 'Dan', 'last_name': 'Driver'}),
      'Dan',
    );
  });

  test('a first name of two words stays whole', () {
    expect(
      passengerFirstName({'firstName': ' Mary Jane ', 'lastName': 'Okafor'}),
      'Mary Jane',
    );
  });

  test(
    'no rider or no first name gives an empty name for the screen fallback',
    () {
      expect(passengerFirstName(null), '');
      expect(passengerFirstName({'lastName': 'Okafor'}), '');
    },
  );
}
