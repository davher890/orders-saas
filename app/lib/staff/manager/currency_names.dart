import '../../shared/currency.dart';
import '../../shared/language.dart';

/// `Peso mexicano (MXN)`
String currencyName(Currency currency) {
  final name = switch (currency) {
    Currency.eur => tr('Euro', 'Euro'),
    Currency.usd => tr('Dólar estadounidense', 'US dollar'),
    Currency.mxn => tr('Peso mexicano', 'Mexican peso'),
    Currency.cop => tr('Peso colombiano', 'Colombian peso'),
    Currency.clp => tr('Peso chileno', 'Chilean peso'),
    Currency.ars => tr('Peso argentino', 'Argentine peso'),
    Currency.pen => tr('Sol peruano', 'Peruvian sol'),
  };
  return '$name (${currency.code})';
}

/// The same inside a sentence: `peso mexicano (MXN)`
String currencyInText(Currency currency) {
  final name = currencyName(currency);
  // In English, only the euro is not named after a country.
  return language.value == Language.en && currency != Currency.eur
      ? name
      : '${name[0].toLowerCase()}${name.substring(1)}';
}
