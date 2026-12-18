/// Plain words for a ride status the server sends (for example
/// "driver_arriving"), so nothing with an underscore reaches the screen.
String driverRideStatusLabel(String status) {
  switch (status.toLowerCase()) {
    case 'driver_arriving':
    case 'arrived':
      return 'Arrived at pickup';
    case 'in_progress':
      return 'In progress';
    default:
      final words = status.replaceAll('_', ' ').trim();
      if (words.isEmpty) return words;
      return words[0].toUpperCase() + words.substring(1);
  }
}
