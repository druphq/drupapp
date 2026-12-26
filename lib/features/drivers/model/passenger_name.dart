/// The name a driver sees for a rider: their first name only, never their
/// last name, as in chat (drupapp spec 0012). Empty when the ride carries no
/// name, so each screen keeps its own fallback ("Passenger", "Rider").
String passengerFirstName(Map<dynamic, dynamic>? rider) {
  if (rider == null) return '';
  return (rider['firstName'] ?? rider['first_name'] ?? '').toString().trim();
}
