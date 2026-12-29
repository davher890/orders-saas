import 'language.dart';

/// The 14 allergens that must be declared in the EU, in their legal order.
const allergensByCode = {
  'gluten': LocalText('gluten', 'gluten'),
  'crustaceans': LocalText('crustáceos', 'crustaceans'),
  'eggs': LocalText('huevo', 'eggs'),
  'fish': LocalText('pescado', 'fish'),
  'peanuts': LocalText('cacahuetes', 'peanuts'),
  'soybeans': LocalText('soja', 'soybeans'),
  'milk': LocalText('leche', 'milk'),
  'nuts': LocalText('frutos de cáscara', 'tree nuts'),
  'celery': LocalText('apio', 'celery'),
  'mustard': LocalText('mostaza', 'mustard'),
  'sesame': LocalText('sésamo', 'sesame'),
  'sulphites': LocalText('sulfitos', 'sulphites'),
  'lupin': LocalText('altramuces', 'lupin'),
  'molluscs': LocalText('moluscos', 'molluscs'),
};

/// `gluten, huevo, leche`. An unknown code is shown as is: never hide one.
String allergenNames(Iterable<String> codes) {
  final set = codes.toSet();
  return [
    for (final entry in allergensByCode.entries)
      if (set.contains(entry.key)) entry.value.shown,
    ...set.where((code) => !allergensByCode.containsKey(code)),
  ].join(', ');
}
