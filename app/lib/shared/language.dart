import 'package:flutter/foundation.dart';

/// The languages of the customer web. The staff app is only in Spanish.
enum Language {
  es('Español'),
  en('English');

  const Language(this.label);

  /// In the language itself, so that whoever needs it can read it.
  final String label;
}

/// The one on screen. Only the customer web changes it, from its home page, where
/// everything is built again.
final language = ValueNotifier(Language.es);

/// A text of the app in the language on screen.
String tr(String es, String en) => language.value == Language.en ? en : es;

/// A text of the merchant: the English one is optional.
class LocalText {
  const LocalText(this.es, [this.en]);

  factory LocalText.fromJson(Object? json) =>
      LocalText((json as Map)['es'] as String, json['en'] as String?);

  final String es;
  final String? en;

  String get shown => tr(es, en ?? es);
}
