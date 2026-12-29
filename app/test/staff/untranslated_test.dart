import 'package:flutter_test/flutter_test.dart';

import 'source_texts.dart';

/// Files that say something in Spanish whatever the language is.
const _onlySpanish = {
  // The sheet with the QR codes is for the customers of the venue.
  'lib/staff/manager/table_qr.dart',
  // The texts of the framework: each language has its own class.
  'lib/staff/ui/staff_localizations.dart',
  'lib/shared/spanish.dart',
  // Each language is called by its own name.
  'lib/shared/language.dart',
};

/// Names of files and of what the server sends.
final _notShown = RegExp(r'^([\w./:]+\.dart|[a-z]+(_[a-z]+)+)$');

/// An old address, and what the server sends.
const _exceptions = {'/entrar', 'error'};

List<String> _untranslated(Iterable<SourceText> texts) => [
  for (final (:path, :line, :text, :argument, call: _) in texts)
    if (!_onlySpanish.contains(path) &&
        argument != 0 &&
        !_exceptions.contains(text) &&
        !_notShown.hasMatch(text))
      if (spanishIn(text) case final found?) '$path:$line: "$found" in "$text"',
];

void main() {
  test('every text of the staff app is in both languages', () {
    expect(
      staffTexts.where((text) => text.argument == 0).length,
      greaterThan(600),
    );
    expect(_untranslated(staffTexts), isEmpty);
  });

  test('a text without translation is found', () {
    List<String> found(String source) =>
        _untranslated(textsOf('lib/staff/new.dart', source));

    expect(found("Text('Cerrar mesa')"), hasLength(1));
    expect(found("Text('Mesa \$label')"), hasLength(1));
    expect(found("Text('Mañana')"), hasLength(1));
    expect(found("Text(tr('Cerrar mesa', 'Cerrar mesa'))"), hasLength(1));
    expect(
      found(
        "tr('Quedan \${n == 1 ? 'una' : 'dos'}', '\${n == 1 ? 'una' : 'two'} left')",
      ),
      hasLength(1),
    );
    expect(
      found("'\${table.label}: \${open ? 'abierta' : tr('libre', 'free')}'"),
      [contains('abierta')],
    );
    expect(
      found("// Cerrar mesa\nText(tr('Cerrar ' 'mesa', 'Close table'))"),
      isEmpty,
    );
  });
}
