import 'package:flutter/foundation.dart';

/// The languages of the customer web and of the staff app.
enum Language {
  es('Español'),
  en('English');

  const Language(this.label);

  /// In the language itself, so that whoever needs it can read it.
  final String label;

  /// The one to offer.
  Language get other => this == es ? en : es;
}

/// The one on screen. Each side chooses it, keeps it apart from the other, and builds
/// everything again when it changes.
final language = ValueNotifier(Language.es);

/// The one [LocalText.of] is writing in, if any.
Language? _writing;

/// A text of the app in the language on screen. Not for what is kept: see [LocalText].
String tr(String es, String en) =>
    (_writing ?? language.value) == Language.en ? en : es;

/// A text that is kept, and has to follow the language. Those of the merchant may have
/// no English one.
class LocalText {
  const LocalText(this.es, [this.en]);

  factory LocalText.fromJson(Object? json) =>
      LocalText((json as Map)['es'] as String, json['en'] as String?);

  /// What [write] gives in each language.
  factory LocalText.of(String Function() write) {
    String text(Language language) {
      _writing = language;
      try {
        return write();
      } finally {
        _writing = null;
      }
    }

    return LocalText(text(Language.es), text(Language.en));
  }

  final String es;
  final String? en;

  String get shown => tr(es, en ?? es);
}
