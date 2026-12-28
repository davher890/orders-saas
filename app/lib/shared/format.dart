import 'language.dart';

export 'currency.dart';

/// 20:05, in the time of the phone.
String formatTime(DateTime time) {
  final local = time.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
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
