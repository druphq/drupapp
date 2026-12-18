import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Spec 0011, AC-6: screens take every color from the theme's named roles.
///
/// Fails on any file under `lib/` outside `lib/theme/` that uses a fixed
/// color: `Colors.*` (except `Colors.transparent`), `Color(0x…)`,
/// `Color.fromARGB`, `Color.fromRGBO`, or an `AppColors` name other than the
/// fixed ones. Commented out code is ignored. Use `context.colors.<role>`
/// instead, or add a role to `AppPalette` with a light and a dark value.
const _fixedAppColors = {
  'pickupMarker',
  'destinationMarker',
  'driverMarker',
  'routeColor',
  'splashBg',
  'accent500',
};

final _fixed = RegExp(
  r'(?<![\w.])(?:Colors\.(\w+)|AppColors\.(\w+)|Color\(0x|Color\.from(?:ARGB|RGBO)\()',
);

/// The fixed color uses in [source], as `line: text` entries.
List<String> fixedColorsIn(String source) {
  final hits = <String>[];
  final lines = source.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final comment = line.indexOf('//');
    final code = comment == -1 ? line : line.substring(0, comment);
    for (final m in _fixed.allMatches(code)) {
      if (m.group(1) == 'transparent') continue;
      if (m.group(2) != null && _fixedAppColors.contains(m.group(2))) continue;
      hits.add('${i + 1}: ${line.trim()}');
    }
  }
  return hits;
}

void main() {
  test('the scan catches fixed colors and lets the allowed ones pass', () {
    expect(fixedColorsIn('color: Colors.white,'), hasLength(1));
    expect(fixedColorsIn('color: Color(0xFF000000),'), hasLength(1));
    expect(fixedColorsIn('color: Color.fromARGB(1, 2, 3, 4),'), hasLength(1));
    expect(fixedColorsIn('color: AppColors.accent,'), hasLength(1));
    expect(fixedColorsIn('color: Colors.transparent,'), isEmpty);
    expect(fixedColorsIn('color: AppColors.pickupMarker,'), isEmpty);
    expect(fixedColorsIn('color: PdfColors.white,'), isEmpty);
    expect(fixedColorsIn('// color: Colors.white,'), isEmpty);
    expect(fixedColorsIn('color: context.colors.surface,'), isEmpty);
  });

  test('no screen uses a fixed color (AC-6)', () {
    final hits = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path.replaceAll('\\', '/').startsWith('lib/theme/'));
    for (final file in files) {
      for (final hit in fixedColorsIn(file.readAsStringSync())) {
        hits.add('${file.path}:$hit');
      }
    }
    expect(
      hits,
      isEmpty,
      reason:
          'Use context.colors.<role> instead of a fixed color:\n'
          '${hits.join('\n')}',
    );
  });
}
