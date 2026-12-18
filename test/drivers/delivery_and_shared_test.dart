import 'package:drup/di/providers.dart';
import 'package:drup/features/drivers/model/ride_kind.dart';
import 'package:drup/features/drivers/provider/driver_notifier.dart';
import 'package:drup/features/drivers/repository/driver_repository.dart';
import 'package:drup/network/api_response.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared and delivery types use the names the server sends', () {
    expect(isSharedRideType('shared_2'), isTrue);
    expect(isSharedRideType('shared_3'), isTrue);
    expect(isSharedRideType('individual'), isFalse);
    expect(isSharedRideType('delivery'), isFalse);
    expect(isDeliveryRideType('delivery'), isTrue);
    expect(isDeliveryRideType('shared_2'), isFalse);
    expect(isDeliveryRideType(null), isFalse);
  });

  test('a delivery goes arrive, pick up, deliver and never complete', () {
    expect(deliveryStepFor('matched'), DeliveryStep.arrive);
    expect(deliveryStepFor('driver_arriving'), DeliveryStep.pickUp);
    expect(deliveryStepFor('in_progress'), DeliveryStep.deliver);
    expect(deliveryStepFor('completed'), DeliveryStep.none);
    expect(deliveryStepFor('cancelled'), DeliveryStep.none);
  });

  test('a wrong code reads as plain words', () {
    expect(
      deliveryFailureMessage('Invalid delivery code', statusCode: 400),
      "That code doesn't match. Ask the recipient for the 6-digit code from "
      'their text message.',
    );
    expect(deliveryFailureMessage('boom_x'), isNot(contains('_')));
  });

  test('delivering sends the code and name, then clears the active ride', () async {
    final repo = _FakeRepo();
    final container = ProviderContainer(
      overrides: [driverRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(driverNotifierProvider.notifier);

    expect(await notifier.pickupPackage('r1'), isTrue);
    expect(
      container.read(driverNotifierProvider).activeRide?['status'],
      'in_progress',
    );

    repo.wrongCode = true;
    expect(
      await notifier.deliverPackage('r1', code: '000000', receivedBy: 'Ada'),
      isFalse,
    );
    expect(
      container.read(driverNotifierProvider).errorMessage,
      contains("That code doesn't match"),
    );
    expect(container.read(driverNotifierProvider).activeRide, isNotNull);

    repo.wrongCode = false;
    expect(
      await notifier.deliverPackage('r1', code: '123456', receivedBy: 'Ada'),
      isTrue,
    );
    expect(repo.delivered, ('r1', '123456', 'Ada'));
    expect(container.read(driverNotifierProvider).activeRide, isNull);
  });
}

class _FakeRepo implements DriverRepository {
  bool wrongCode = false;
  (String, String, String)? delivered;

  @override
  Future<ApiResponse<Map<String, dynamic>>> pickupPackage(
    String rideId, {
    String? packagePhotoUrl,
  }) async => ApiResponse.success(
    data: {
      'delivery': {'_id': rideId, 'status': 'in_progress', 'rideType': 'delivery'},
    },
  );

  @override
  Future<ApiResponse<Map<String, dynamic>>> deliverPackage(
    String rideId, {
    required String code,
    required String receivedBy,
    String? photoUrl,
    String? signatureUrl,
    String? notes,
  }) async {
    if (wrongCode) {
      return ApiResponse.failure(
        message: 'Invalid delivery code',
        statusCode: 400,
      );
    }
    delivered = (rideId, code, receivedBy);
    return ApiResponse.success(data: {'delivery': {'_id': rideId}});
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
