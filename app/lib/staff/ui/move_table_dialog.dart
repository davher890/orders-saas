import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/language.dart';
import '../models.dart';
import '../staff_controller.dart';
import 'parts.dart';

/// Returns the free table chosen for the group of [label], or null to leave it.
Future<DiningTable?> askFreeTable(
  BuildContext context,
  StaffController controller,
  String label,
) => showDialog<DiningTable>(
  context: context,
  builder: (_) => _MoveTableDialog(controller: controller, label: label),
);

class _MoveTableDialog extends StatefulWidget {
  const _MoveTableDialog({required this.controller, required this.label});

  final StaffController controller;
  final String label;

  @override
  State<_MoveTableDialog> createState() => _MoveTableDialogState();
}

class _MoveTableDialogState extends State<_MoveTableDialog> {
  /// Null while it loads. It does not change afterwards, or a table could move
  /// under the finger.
  List<DiningTable>? _free;
  Exception? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    List<DiningTable>? free;
    Exception? problem;
    try {
      free = await widget.controller.freeTables();
    } on ApiUnavailable catch (error) {
      problem = error;
    } on ApiError catch (error) {
      problem = error;
    }
    if (!mounted) return;
    setState(() {
      _free = free;
      _problem = problem;
    });
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    actionsOverflowButtonSpacing: 8,
    title: Text(
      tr(
        '¿A qué mesa pasa ${widget.label}?',
        'Which table does ${widget.label} move to?',
      ),
    ),
    content: SizedBox(
      width: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(
              'Va con ella todo lo pedido, y sus móviles siguen funcionando. Solo '
                  'salen las mesas libres.',
              'Everything ordered goes with it, and its phones keep working. Only free tables are shown.',
            ),
          ),
          const SizedBox(height: 16),
          switch ((_free, _problem)) {
            (_, final problem?) => ProblemNotice(problem),
            (null, _) => Text(
              tr('Buscando mesas libres…', 'Looking for free tables…'),
            ),
            (final free?, _) when free.isEmpty => Text(
              tr(
                'Ahora no hay ninguna mesa libre.',
                'There are no free tables right now.',
              ),
            ),
            (final free?, _) => Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final table in free)
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context, table),
                    child: Text(table.label),
                  ),
              ],
            ),
          },
        ],
      ),
    ),
    actions: [
      OutlinedButton(
        onPressed: () => Navigator.pop(context),
        child: Text(tr('Volver', 'Back')),
      ),
      if (_problem != null)
        FilledButton(
          onPressed: _retry,
          child: Text(tr('Reintentar', 'Try again')),
        ),
    ],
  );
}
