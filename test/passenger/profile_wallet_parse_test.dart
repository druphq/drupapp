import 'package:drup/features/passenger/model/user.dart';
import 'package:flutter_test/flutter_test.dart';

/// A rider with wallet entries could not load their profile: each entry comes
/// with `_id`, the app required `id`, and the whole profile failed, sending a
/// verified rider back to Complete Profile.
void main() {
  Map<String, dynamic> profile(List<Map<String, dynamic>> entries) => {
    'id': 'u1',
    'phone': '+2348030000001',
    'firstName': 'Test',
    'lastName': 'Rider',
    'isPhoneVerified': true,
    'isEmailVerified': true,
    'profileStatus': 'complete',
    'wallet': {'balance': 6000, 'transactions': entries},
  };

  test('reads wallet entries that carry _id', () {
    final user = User.fromJson(
      profile([
        {
          '_id': 't1',
          'type': 'credit',
          'amount': 5000,
          'reference': 'TOPUP_1',
          'balanceAfter': 5000,
          'createdAt': '2026-12-18T22:18:20.439Z',
        },
      ]),
    );

    expect(user.isProfileComplete, isTrue);
    expect(user.wallet?.transactions.single.id, 't1');
  });

  test('reads saved places and contacts that carry _id', () {
    final user = User.fromJson({
      ...profile(const []),
      'savedPlaces': [
        {
          '_id': 'p1',
          'label': 'Home',
          'name': 'Home',
          'address': 'Ikeja, Lagos',
          'coordinates': {'latitude': 6.6, 'longitude': 3.35},
        },
      ],
      'emergencyContacts': [
        {'_id': 'c1', 'name': 'Ada', 'phone': '+2348011111111'},
      ],
    });

    expect(user.savedPlaces.single.id, 'p1');
    expect(user.emergencyContacts.single.id, 'c1');
  });

  test('skips an unreadable entry and still loads the profile', () {
    final user = User.fromJson(
      profile([
        {'_id': 'bad'},
        {
          'id': 't2',
          'type': 'debit',
          'amount': 2500,
          'createdAt': '2026-12-18T22:00:00Z',
        },
      ]),
    );

    expect(user.isPhoneVerified, isTrue);
    expect(user.wallet?.transactions.map((t) => t.id), ['t2']);
  });
}
