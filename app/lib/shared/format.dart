import 'language.dart';

/// 1150 -> `11,50 €`, 123456 -> `1.234,56 €`. The space does not break.
String formatEuros(int cents) {
  final units = (cents.abs() ~/ 100).toString();
  final grouped = StringBuffer();
  for (var i = 0; i < units.length; i++) {
    if (i > 0 && (units.length - i) % 3 == 0) grouped.write('.');
    grouped.write(units[i]);
  }
  final decimals = (cents.abs() % 100).toString().padLeft(2, '0');
  return '${cents < 0 ? '-' : ''}$grouped,$decimals\u00A0€';
}

/// 20:05, in the time of the phone.
String formatTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

/// The cents of a price as people type it in Spain: `2`, `2,5`, `1.234,50 €`. A
/// point with one or two digits after it (`2.50`) cannot be thousands, and some
/// numeric keyboards have no comma. Null if it is not a price.
int? parseEuros(String text) {
  final clean = text.replaceAll(RegExp(r'[\s\u00A0€]'), '');
  final match =
      RegExp(r'^(\d+|[1-9]\d{0,2}(?:\.\d{3})+)(?:,(\d{1,2}))?$')
          .firstMatch(clean) ??
      RegExp(r'^(\d+)\.(\d{1,2})$').firstMatch(clean);
  if (match == null) return null;
  final units = match[1]!.replaceAll('.', '');
  // Beyond any price, and before a browser loses digits.
  if (units.length > 9) return null;
  return int.parse(units) * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
}

/// How many options of a group can be chosen, in plain words.
String choiceRule(int min, int max) => switch ((min, max)) {
  (0, 1) => tr('Opcional. Puedes elegir una.', 'Optional. You can choose one.'),
  (0, final max) => tr(
    'Opcional. Puedes elegir hasta $max.',
    'Optional. You can choose up to $max.',
  ),
  (1, 1) => tr('Obligatorio. Elige una.', 'Required. Choose one.'),
  (final min, final max) when min == max => tr(
    'Obligatorio. Elige $min.',
    'Required. Choose $min.',
  ),
  (final min, final max) => tr(
    'Obligatorio. Elige entre $min y $max.',
    'Required. Choose between $min and $max.',
  ),
};
