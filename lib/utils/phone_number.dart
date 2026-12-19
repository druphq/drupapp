/// Turns what someone typed for a Nigerian phone number into +234XXXXXXXXXX.
///
/// Spaces, dashes, dots and brackets are ignored. A leading 0 becomes +234,
/// and 234 or +234 (with or without a stray 0 after it) is accepted. Returns
/// null when it still does not look like a Nigerian mobile or landline number.
String? normalizeNigerianPhone(String raw) {
  var digits = raw.replaceAll(RegExp(r'[^\d+]'), '');
  if (digits.isEmpty) return null;

  final hasPlus = digits.startsWith('+');
  digits = digits.replaceAll('+', '');

  if (digits.startsWith('234')) {
    digits = digits.substring(3);
  } else if (hasPlus) {
    return null; // some other country
  }
  if (digits.startsWith('0')) digits = digits.substring(1);

  if (!RegExp(r'^\d{10}$').hasMatch(digits)) return null;
  return '+234$digits';
}
