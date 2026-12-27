import 'language.dart';

/// The 14 allergens that must be declared in the EU, in their legal order.
const allergensByCode = {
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

const _englishByCode = {
  'gluten': 'gluten',
  'crustaceans': 'crustaceans',
  'eggs': 'eggs',
  'fish': 'fish',
  'peanuts': 'peanuts',
  'soybeans': 'soybeans',
  'milk': 'milk',
  'nuts': 'tree nuts',
  'celery': 'celery',
  'mustard': 'mustard',
  'sesame': 'sesame',
  'sulphites': 'sulphites',
  'lupin': 'lupin',
  'molluscs': 'molluscs',
};

/// `gluten, huevo, leche`. An unknown code is shown as is: never hide one.
String allergenNames(Iterable<String> codes) {
  final set = codes.toSet();
  return [
    for (final entry in allergensByCode.entries)
      if (set.contains(entry.key)) tr(entry.value, _englishByCode[entry.key]!),
    ...set.where((code) => !allergensByCode.containsKey(code)),
  ].join(', ');
}
