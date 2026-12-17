import 'package:drup/features/auth/model/auth_requests.dart';
import 'package:flutter_test/flutter_test.dart';

/// The server only trusts the Google ID token, which it checks with Google.
/// Google details typed into the request used to pick the account.
void main() {
  test('finishing Google sign in sends the ID token, not Google details', () {
    final body = const GoogleCompleteRequest(
      phoneNumber: '+2348000000002',
      otp: '123456',
      googleData: GoogleData(
        googleId: '',
        email: 'me@example.com',
        idToken: 'a-google-id-token',
      ),
    ).toJson();

    expect(body['idToken'], 'a-google-id-token');
    expect(body.containsKey('googleData'), isFalse);
  });
}
