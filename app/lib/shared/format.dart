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
