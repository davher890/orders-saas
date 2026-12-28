/// The currency of a venue. Every amount is an integer number of hundredths, also
/// where nobody uses decimals.
enum Currency {
  eur(
    'EUR',
    suffix: '\u00A0€',
    thousands: '.',
    decimals: ',',
    maxPriceCents: 100000,
  ),
  usd(
    'USD',
    prefix: r'$',
    thousands: ',',
    decimals: '.',
    maxPriceCents: 100000,
  ),
  mxn(
    'MXN',
    prefix: r'$',
    thousands: ',',
    decimals: '.',
    maxPriceCents: 2000000,
  ),
  cop(
    'COP',
    prefix: '\$\u00A0',
    thousands: '.',
    decimals: ',',
    wholeOnly: true,
    maxPriceCents: 500000000,
  ),
  clp(
    'CLP',
    prefix: r'$',
    thousands: '.',
    decimals: ',',
    wholeOnly: true,
    maxPriceCents: 100000000,
  ),
  ars(
    'ARS',
    prefix: '\$\u00A0',
    thousands: '.',
    decimals: ',',
    maxPriceCents: 200000000,
  ),
  pen(
    'PEN',
    prefix: 'S/\u00A0',
    thousands: ',',
    decimals: '.',
    maxPriceCents: 500000,
  );

  const Currency(
    this.code, {
    this.prefix = '',
    this.suffix = '',
    required this.thousands,
    required this.decimals,
    this.wholeOnly = false,
    required this.maxPriceCents,
  });

  /// Before it could be chosen, neither the API nor what was saved on a phone had it:
  /// it was always the euro. A code this version does not know is an error, because
  /// its amounts would be shown as something else.
  factory Currency.fromJson(Object? code) => code == null
      ? eur
      : values.firstWhere((currency) => currency.code == code);

  final String code;
  final String prefix;
  final String suffix;
  final String thousands;
  final String decimals;

  /// Prices have no decimals.
  final bool wholeOnly;

  /// The highest price the API takes for a product or an option.
  final int maxPriceCents;

  String get symbol => '$prefix$suffix'.trim();

  /// The least that is paid in it, in hundredths.
  int get smallestCents => wholeOnly ? 100 : 1;

  /// `11,50 €`, `$1,234.50`, `$12.500`. The spaces do not break. [withCode] tells
  /// apart those written with the same symbol: `$1,234.50 MXN`.
  String format(int cents, {bool withCode = false}) =>
      '${cents < 0 ? '-' : ''}$prefix${number(cents.abs())}$suffix'
      '${withCode && symbol == r'$' ? '\u00A0$code' : ''}';

  /// Without the symbol, as it is typed. Decimals that should not be there are shown
  /// all the same: hiding them, the sums would not add up.
  String number(int cents) {
    final units = (cents ~/ 100).toString();
    final text = StringBuffer();
    for (var i = 0; i < units.length; i++) {
      if (i > 0 && (units.length - i) % 3 == 0) text.write(thousands);
      text.write(units[i]);
    }
    final rest = cents % 100;
    if (!wholeOnly || rest != 0) {
      text.write('$decimals${rest.toString().padLeft(2, '0')}');
    }
    return text.toString();
  }

  /// The hundredths of a price as people type it there: `2`, `2,5` or `1.234,50 €`
  /// in Spain, `1,234.50` in Mexico. The separator of the thousands with one or two
  /// digits after it (`2.50` in Spain) can only be the one of the decimals, and some
  /// numeric keyboards do not have the other. Null if it is not a price, or if it could
  /// be two: `1.234` in Mexico.
  int? parse(String text) {
    final clean = _withoutSymbol(text);
    final group = RegExp.escape(thousands), point = RegExp.escape(decimals);
    final match =
        RegExp('^(\\d+|[1-9]\\d{0,2}(?:$group\\d{3})+)(?:$point(\\d{1,2}))?\$')
            .firstMatch(clean) ??
        RegExp('^(\\d+)$group(\\d{1,2})\$').firstMatch(clean);
    if (match == null) return null;
    final units = match[1]!.replaceAll(thousands, '');
    // Beyond any price, and before a browser loses digits.
    if (units.length > 9) return null;
    return int.parse(units) * 100 +
        int.parse((match[2] ?? '').padRight(2, '0'));
  }

  /// Whether [text] has decimals that this currency does not take, even if they are
  /// zeros: `12.50` could well be a `12.500` half typed.
  bool refusesDecimalsOf(String text) =>
      wholeOnly && RegExp(r'\d[.,]\d{1,2}$').hasMatch(_withoutSymbol(text));

  String _withoutSymbol(String text) => switch (this) {
    eur => text.replaceAll(RegExp(r'[\s\u00A0€]'), ''),
    // It is also written `S/.`
    pen => text.trim().replaceFirst(RegExp(r'^[Ss]/\.?\s*'), ''),
    _ => text.trim().replaceFirst(RegExp(r'^\$\s*'), ''),
  };
}
