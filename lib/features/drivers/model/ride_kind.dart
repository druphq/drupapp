/// Ride kinds and delivery steps, as the server names them.
///
/// The server's shared ride types are `shared_2` and `shared_3`, the single
/// rider type is `individual` and a parcel is `delivery`.
bool isSharedRideType(Object? rideType) =>
    (rideType ?? '').toString().toLowerCase().startsWith('shared');

bool isDeliveryRideType(Object? rideType) =>
    (rideType ?? '').toString().toLowerCase() == 'delivery';

/// The one thing a driver does next on a delivery.
enum DeliveryStep { arrive, pickUp, deliver, none }

/// Arrived at pickup, then picked up the package, then delivered with the
/// recipient's code. A delivery is never finished with the ride Complete step.
DeliveryStep deliveryStepFor(String status) {
  switch (status.toLowerCase()) {
    case 'matched':
    case 'confirmed':
    case 'accepted':
      return DeliveryStep.arrive;
    case 'driver_arriving':
      return DeliveryStep.pickUp;
    case 'in_progress':
    case 'picked_up':
      return DeliveryStep.deliver;
    default:
      return DeliveryStep.none;
  }
}

/// Plain words for a failed delivery step. A wrong code is a 400 from the
/// server whose message names the code.
String deliveryFailureMessage(String? serverMessage, {int? statusCode}) {
  final text = (serverMessage ?? '').toLowerCase();
  if (text.contains('code')) {
    return "That code doesn't match. Ask the recipient for the 6-digit code "
        'from their text message.';
  }
  return "We couldn't complete that step. Please try again.";
}
