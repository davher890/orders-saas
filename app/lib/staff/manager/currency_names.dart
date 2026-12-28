import '../../shared/currency.dart';

/// `Peso mexicano (MXN)`
String currencyName(Currency currency) {
  final name = switch (currency) {
    Currency.eur => 'Euro',
    Currency.usd => 'Dólar estadounidense',
    Currency.mxn => 'Peso mexicano',
    Currency.cop => 'Peso colombiano',
    Currency.clp => 'Peso chileno',
    Currency.ars => 'Peso argentino',
    Currency.pen => 'Sol peruano',
  };
  return '$name (${currency.code})';
}

/// The same inside a sentence: `peso mexicano (MXN)`
String currencyInText(Currency currency) {
  final name = currencyName(currency);
  return '${name[0].toLowerCase()}${name.substring(1)}';
}
