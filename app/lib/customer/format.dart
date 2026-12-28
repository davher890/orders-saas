import '../shared/allergens.dart';
import '../shared/currency.dart';
import '../shared/language.dart';

export '../shared/allergens.dart';
export '../shared/format.dart';

String unitsText(int units) => units == 1
    ? tr('1 unidad', '1 item')
    : tr('$units unidades', '$units items');

/// Which currency the prices of the menu are in: `$` alone could be several. Null for
/// the euro, which its symbol already tells.
String? currencyNote(Currency currency) {
  final name = switch (currency) {
    Currency.eur => null,
    Currency.usd => tr('dólares estadounidenses', 'US dollars'),
    Currency.mxn => tr('pesos mexicanos', 'Mexican pesos'),
    Currency.cop => tr('pesos colombianos', 'Colombian pesos'),
    Currency.clp => tr('pesos chilenos', 'Chilean pesos'),
    Currency.ars => tr('pesos argentinos', 'Argentine pesos'),
    Currency.pen => tr('soles peruanos', 'Peruvian soles'),
  };
  if (name == null) return null;
  return tr(
    'Precios en $name (${currency.code})',
    'Prices in $name (${currency.code})',
  );
}

/// What to say about the allergens of a product, in one or two lines.
///
/// [own] are those of the product and the options chosen so far, and [others]
/// those that some other option would add. Until the choice is [decided], "none"
/// is never said if an option may add one: it would look safe and might not be.
({String main, String? more}) allergenText({
  required Set<String> own,
  required Set<String> others,
  required bool decided,
}) {
  if (own.isEmpty && others.isNotEmpty && !decided) {
    return (
      main: tr(
        'Alérgenos según lo que elijas: ${allergenNames(others)}',
        'Allergens depending on your choice: ${allergenNames(others)}',
      ),
      more: null,
    );
  }
  return (
    main: own.isNotEmpty
        ? tr(
            'Alérgenos: ${allergenNames(own)}',
            'Allergens: ${allergenNames(own)}',
          )
        : others.isNotEmpty
        ? tr(
            'Alérgenos de lo que has elegido: ninguno declarado por el local',
            'Allergens in your choice: none declared by the venue',
          )
        : tr(
            'Alérgenos: ninguno declarado por el local',
            'Allergens: none declared by the venue',
          ),
    more: others.isEmpty
        ? null
        : decided
        ? tr(
            'Otras opciones añaden: ${allergenNames(others)}',
            'Other options add: ${allergenNames(others)}',
          )
        : tr(
            'Según lo que elijas, también: ${allergenNames(others)}',
            'Depending on your choice, also: ${allergenNames(others)}',
          ),
  );
}
