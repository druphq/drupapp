import 'package:drup/features/auth/model/auth_requests.dart';
import 'package:drup/features/passenger/ui/widgets/wallet_top_up_card.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('top up amount (A47)', () {
    test('asks for an amount when empty', () {
      expect(topUpAmountError(''), 'Enter an amount.');
    });

    test('keeps to the server limits', () {
      expect(topUpAmountError('99'), contains('₦100'));
      expect(topUpAmountError('5000001'), contains('₦5,000,000'));
      expect(topUpAmountError('100'), isNull);
      expect(topUpAmountError('5000000'), isNull);
    });

    test('accepts pasted amounts with commas', () {
      expect(topUpAmountError('2,500'), isNull);
    });
  });

  group('sign out body (A43)', () {
    test("sends this phone's push token so only it stops getting pushes", () {
      expect(
        const LogoutRequest(refreshToken: 'r', deviceToken: 'phone-a').toJson(),
        {'refreshToken': 'r', 'deviceToken': 'phone-a'},
      );
    });

    test('leaves the token out when there is none', () {
      expect(const LogoutRequest(refreshToken: 'r').toJson(), {
        'refreshToken': 'r',
      });
    });
  });
}
