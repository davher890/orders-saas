import 'package:material_ui/material_ui.dart';

import '../days.dart';

/// The day a page is about: one before, one after, or any other until [today].
class DayPicker extends StatelessWidget {
  const DayPicker({
    super.key,
    required this.day,
    required this.today,
    required this.onChanged,
  });

  final DateTime day;
  final DateTime today;
  final ValueChanged<DateTime> onChanged;

  Future<void> _pick(BuildContext context) async {
    DateTime plain(DateTime day) => DateTime(day.year, day.month, day.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: plain(day),
      firstDate: DateTime(2026),
      lastDate: plain(today),
      currentDate: plain(today),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (picked != null) {
      onChanged(DateTime.utc(picked.year, picked.month, picked.day));
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      IconButton(
        onPressed: () => onChanged(addDays(day, -1)),
        tooltip: 'Día anterior',
        icon: const Icon(Icons.chevron_left),
      ),
      TextButton.icon(
        onPressed: () => _pick(context),
        icon: const Icon(Icons.calendar_today_outlined),
        label: Text(
          dayLabel(day, today: today),
          semanticsLabel: '${dayLabel(day, today: today)}. Elegir otro día',
        ),
      ),
      IconButton(
        onPressed: day == today ? null : () => onChanged(addDays(day, 1)),
        tooltip: 'Día siguiente',
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}
