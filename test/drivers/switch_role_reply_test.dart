import 'dart:convert';

import 'package:drup/features/auth/model/auth_responses.dart';
import 'package:flutter_test/flutter_test.dart';

/// A real reply from POST /users/switch-role (local test data). The server sends
/// the driver's photo as an object. The app read it as text, so the switch
/// "failed" for any driver with a photo, showed "Your driver account is
/// currently suspended" and sent them back to passenger mode.
void main() {
  test('reads a driver switch reply that includes a profile photo', () {
    final reply = SwitchRoleResponse.fromJson(
      jsonDecode(_reply) as Map<String, dynamic>,
    );

    expect(reply.driverProfile!.firstName, 'Dan');
    expect(
      reply.driverProfile!.profilePhoto,
      'https://res.cloudinary.com/demo/image/upload/dan.jpg',
    );
  });
}

const _reply = r'''
{
  "user": {
    "id": "6b23c779bc5989dda5acc9ec",
    "phone": "+2348000000009",
    "email": "dan.driver@example.com",
    "firstName": "Dan",
    "lastName": "Driver",
    "roles": [
      "user",
      "driver"
    ],
    "activeRole": "driver"
  },
  "accessToken": "access",
  "refreshToken": "refresh",
  "driverProfile": {
    "profilePhoto": {
      "url": "https://res.cloudinary.com/demo/image/upload/dan.jpg",
      "publicId": "drivers/dan"
    },
    "currentLocation": {
      "type": "Point",
      "coordinates": [
        7.12231,
        5.4141455
      ],
      "updatedAt": "2026-12-17T15:12:36.462Z"
    },
    "rating": {
      "average": 0,
      "count": 0
    },
    "stats": {
      "totalRides": 0,
      "completedRides": 0,
      "cancelledRides": 0,
      "acceptanceRate": 100
    },
    "wallet": {
      "balance": 0,
      "transactions": []
    },
    "earnings": {
      "total": 0,
      "currentWeek": 0,
      "pendingPayout": 0
    },
    "user": "6b23c779bc5989dda5acc9ec",
    "phone": "+2348000000009",
    "firstName": "Dan",
    "lastName": "Driver",
    "dateOfBirth": "1990-01-01T00:00:00.000Z",
    "vehicle": {
      "type": "sedan",
      "make": "Toyota",
      "model": "Corolla",
      "year": 2020,
      "color": "White",
      "licensePlate": "TST-123-AA",
      "isVerified": true,
      "photos": []
    },
    "profileImage": null,
    "licenseImage": null,
    "isPhoneVerified": true,
    "isEmailVerified": false,
    "status": "active",
    "profileStatus": "complete",
    "isOnline": true,
    "isOnRide": false,
    "totalRides": 0,
    "totalEarnings": 0,
    "fcmToken": null,
    "documents": [
      {
        "type": "profile_photo",
        "url": "https://example.com/profile_photo.jpg",
        "publicId": "test/profile_photo",
        "status": "approved",
        "uploadedAt": "2026-12-17T11:29:28.703Z",
        "_id": "6b23c798f8140295bea88e7c"
      },
      {
        "type": "drivers_license",
        "url": "https://example.com/drivers_license.jpg",
        "publicId": "test/drivers_license",
        "status": "approved",
        "uploadedAt": "2026-12-17T11:29:28.703Z",
        "_id": "6b23c798f8140295bea88e7d"
      },
      {
        "type": "vehicle_photo_external",
        "url": "https://example.com/vehicle_photo_external.jpg",
        "publicId": "test/vehicle_photo_external",
        "status": "approved",
        "uploadedAt": "2026-12-17T11:29:28.703Z",
        "_id": "6b23c798f8140295bea88e7e"
      },
      {
        "type": "vehicle_photo_internal",
        "url": "https://example.com/vehicle_photo_internal.jpg",
        "publicId": "test/vehicle_photo_internal",
        "status": "approved",
        "uploadedAt": "2026-12-17T11:29:28.703Z",
        "_id": "6b23c798f8140295bea88e7f"
      },
      {
        "type": "vehicle_registration",
        "url": "https://example.com/vehicle_registration.jpg",
        "publicId": "test/vehicle_registration",
        "status": "approved",
        "uploadedAt": "2026-12-17T11:29:28.703Z",
        "_id": "6b23c798f8140295bea88e80"
      }
    ],
    "createdAt": "2026-12-17T11:29:06.234Z",
    "updatedAt": "2026-12-17T15:12:36.465Z",
    "verificationCompletedAt": "2026-12-17T11:29:28.798Z",
    "verifiedBy": "6b1f0a3af0e54dc87696f50d",
    "deviceToken": "fEtXXFyoT0qvDvP0lv9sgT:APA91bHVFeunBXQASN18HR4_ol1PrOIi7CrspjyxDeZyOJYjWeEiYtZ_l4YOqWcMEBDO3RSBymlVhLm73xWBuL-GT0Dv-eSgPrPLIVtDf2u2tIctug8TmWk",
    "deviceType": "android",
    "fullName": "Dan Driver",
    "documentsVerificationStatus": "approved",
    "id": "6b23c782bc5989dda5acc9fa"
  }
}
''';
