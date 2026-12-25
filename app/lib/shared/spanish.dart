import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

const spanishDelegates = <LocalizationsDelegate<Object>>[
  SpanishDelegate(),
  _CupertinoDelegate(),
];

/// With the texts of [material] instead of the few that every app needs.
List<LocalizationsDelegate<Object>> spanishDelegatesWith(
  MaterialLocalizations material,
) => [SpanishDelegate(material), const _CupertinoDelegate()];

/// The few framework texts the apps can show. The complete translations of
/// material_ui bring every language and make the download bigger.
class SpanishLocalizations extends DefaultMaterialLocalizations {
  const SpanishLocalizations();

  @override
  String get backButtonTooltip => 'Volver';
  @override
  String get closeButtonTooltip => 'Cerrar';
  @override
  String get cutButtonLabel => 'Cortar';
  @override
  String get copyButtonLabel => 'Copiar';
  @override
  String get pasteButtonLabel => 'Pegar';
  @override
  String get selectAllButtonLabel => 'Seleccionar todo';
  @override
  String get modalBarrierDismissLabel => 'Cerrar';
  @override
  String tabLabel({required int tabIndex, required int tabCount}) =>
      'Pestaña $tabIndex de $tabCount';
  @override
  String remainingTextFieldCharacterCount(int remaining) =>
      'Quedan $remaining caracteres';
}

class SpanishDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const SpanishDelegate([this._texts = const SpanishLocalizations()]);

  final MaterialLocalizations _texts;

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'es';

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(_texts);

  @override
  bool shouldReload(SpanishDelegate old) => false;
}

/// The apps use no Cupertino widgets, but the framework asks for their texts in
/// every supported language.
class _CupertinoDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const _CupertinoDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'es';

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      DefaultCupertinoLocalizations.load(locale);

  @override
  bool shouldReload(_CupertinoDelegate old) => false;
}
