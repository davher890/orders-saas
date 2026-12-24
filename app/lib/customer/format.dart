export '../shared/format.dart';

String unitsText(int units) => units == 1 ? '1 unidad' : '$units unidades';

/// The 14 allergens that must be declared in the EU, in their legal order.
const _allergenNames = {
  'gluten': 'gluten',
  'crustaceans': 'crustáceos',
  'eggs': 'huevo',
  'fish': 'pescado',
  'peanuts': 'cacahuetes',
  'soybeans': 'soja',
  'milk': 'leche',
  'nuts': 'frutos de cáscara',
  'celery': 'apio',
  'mustard': 'mostaza',
  'sesame': 'sésamo',
  'sulphites': 'sulfitos',
  'lupin': 'altramuces',
  'molluscs': 'moluscos',
};

/// `gluten, huevo, leche`. An unknown code is shown as is: never hide one.
String allergenNames(Iterable<String> codes) {
  final set = codes.toSet();
  return [
    for (final entry in _allergenNames.entries)
      if (set.contains(entry.key)) entry.value,
    ...set.where((code) => !_allergenNames.containsKey(code)),
  ].join(', ');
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
      main: 'Alérgenos según lo que elijas: ${allergenNames(others)}',
      more: null,
    );
  }
  return (
    main: own.isNotEmpty
        ? 'Alérgenos: ${allergenNames(own)}'
        : others.isNotEmpty
        ? 'Alérgenos de lo que has elegido: ninguno declarado por el local'
        : 'Alérgenos: ninguno declarado por el local',
    more: others.isEmpty
        ? null
        : decided
        ? 'Otras opciones añaden: ${allergenNames(others)}'
        : 'Según lo que elijas, también: ${allergenNames(others)}',
  );
}
