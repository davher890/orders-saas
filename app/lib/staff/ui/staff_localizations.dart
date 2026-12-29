import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/spanish.dart';
import '../manager/days.dart';

final staffDelegates = [
  ...spanishDelegatesWith(const _StaffSpanish()),
  const _EnglishDelegate(),
];

/// The framework texts that only the staff app shows: calendar, menus and lists that
/// can be reordered. Customers do not download them.
class _StaffSpanish extends SpanishLocalizations {
  const _StaffSpanish();

  @override
  String get dialogLabel => 'Diálogo';
  @override
  String get alertDialogLabel => 'Aviso';
  @override
  String get popupMenuLabel => 'Menú';
  @override
  String get menuDismissLabel => 'Cerrar el menú';
  @override
  String get cancelButtonLabel => 'Volver';
  @override
  String get okButtonLabel => 'Aceptar';

  @override
  String get reorderItemUp => 'Subir';
  @override
  String get reorderItemDown => 'Bajar';
  @override
  String get reorderItemToStart => 'Mover al principio';
  @override
  String get reorderItemToEnd => 'Mover al final';

  @override
  String get datePickerHelpText => 'Elige un día';
  @override
  String get currentDateLabel => 'Hoy';
  @override
  String get selectedDateLabel => 'Elegido';
  @override
  String get selectYearSemanticsLabel => 'Elegir año';
  @override
  String get nextMonthTooltip => 'Mes siguiente';
  @override
  String get previousMonthTooltip => 'Mes anterior';
  @override
  List<String> get narrowWeekdays => const ['D', 'L', 'M', 'X', 'J', 'V', 'S'];
  @override
  int get firstDayOfWeekIndex => 1;
  @override
  String formatMonthYear(DateTime date) =>
      '${monthName(date.month)} de ${date.year}';
  @override
  String formatMediumDate(DateTime date) =>
      '${weekdayName(date.weekday).substring(0, 3)}, '
      '${date.day} ${monthName(date.month).substring(0, 3)}';
  @override
  String formatFullDate(DateTime date) =>
      '${weekdayName(date.weekday)}, ${dayAndMonth(date)} de ${date.year}';
}

/// Those of the framework are American: here the week starts on Monday and the day goes
/// before the month.
class _StaffEnglish extends DefaultMaterialLocalizations {
  const _StaffEnglish();

  @override
  String get cancelButtonLabel => 'Back';
  @override
  String get datePickerHelpText => 'Choose a day';
  @override
  int get firstDayOfWeekIndex => 1;
  @override
  String formatMediumDate(DateTime date) =>
      '${weekdayName(date.weekday).substring(0, 3)}, '
      '${date.day} ${monthName(date.month).substring(0, 3)}';
  @override
  String formatFullDate(DateTime date) =>
      '${weekdayName(date.weekday)}, ${dayAndMonth(date)} ${date.year}';
}

class _EnglishDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _EnglishDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture(const _StaffEnglish());

  @override
  bool shouldReload(_EnglishDelegate old) => false;
}
