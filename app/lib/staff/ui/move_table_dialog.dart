import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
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
    title: Text('¿A qué mesa pasa ${widget.label}?'),
    content: SizedBox(
      width: 460,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Va con ella todo lo pedido, y sus móviles siguen funcionando. Solo '
            'salen las mesas libres.',
          ),
          const SizedBox(height: 16),
          switch ((_free, _problem)) {
            (_, final problem?) => ProblemNotice(problem),
            (null, _) => const Text('Buscando mesas libres…'),
            (final free?, _) when free.isEmpty => const Text(
              'Ahora no hay ninguna mesa libre.',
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
        child: const Text('Volver'),
      ),
      if (_problem != null)
        FilledButton(onPressed: _retry, child: const Text('Reintentar')),
    ],
  );
}
