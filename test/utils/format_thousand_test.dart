import 'package:drup/utils/util_functions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formatThousand takes whole and decimal amounts', () {
    expect(formatThousand(2500), '2,500');
    expect(formatThousand(2550.0), '2,550');
    expect(formatThousand(1234567.4), '1,234,567');
    // As the ride request list calls it: an int behind a dynamic value.
    final dynamic fromServer = 2500;
    expect(formatThousand(fromServer), '2,500');
  });
}
