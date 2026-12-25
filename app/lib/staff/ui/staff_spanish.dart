import '../../shared/spanish.dart';
import '../manager/days.dart';

final staffDelegates = spanishDelegatesWith(const _StaffSpanish());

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
      '${monthNames[date.month - 1]} de ${date.year}';
  @override
  String formatMediumDate(DateTime date) =>
      '${weekdayNames[date.weekday - 1].substring(0, 3)}, '
      '${date.day} ${monthNames[date.month - 1].substring(0, 3)}';
  @override
  String formatFullDate(DateTime date) =>
      '${weekdayNames[date.weekday - 1]}, ${dayAndMonth(date)} de ${date.year}';
}
