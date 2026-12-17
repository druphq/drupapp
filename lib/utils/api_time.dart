/// The API sends times in UTC (ending in "Z"). Screens format them straight
/// away, so convert to the phone's local time first, or a 9:12 PM pickup in
/// Lagos shows as 8:12 PM. Returns null when the value can't be read.
DateTime? parseApiTime(Object? raw) {
  if (raw == null) return null;
  return DateTime.tryParse(raw.toString())?.toLocal();
}
