import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/language.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../ui/edit_dialog.dart';

typedef Sortable = ({String id, String name});

/// Sorts a list by dragging or with buttons, and saves it once at the end.
Future<void> editOrder(
  BuildContext context, {
  required String title,

  /// As they are now. Asked again if somebody has changed them meanwhile.
  required List<Sortable> Function() read,
  required Future<void> Function(List<String> ids) save,
}) => showDialog<void>(
  context: context,
  builder: (_) => _OrderDialog(title: title, read: read, save: save),
);

class _OrderDialog extends StatefulWidget {
  const _OrderDialog({
    required this.title,
    required this.read,
    required this.save,
  });

  final String title;
  final List<Sortable> Function() read;
  final Future<void> Function(List<String> ids) save;

  @override
  State<_OrderDialog> createState() => _OrderDialogState();
}

class _OrderDialogState extends State<_OrderDialog> {
  late List<Sortable> _items = [...widget.read()];
  bool _changed = false;

  void _move(int from, int to) => setState(() {
    _items.insert(to, _items.removeAt(from));
  });

  Future<bool> _save() async {
    setState(() => _changed = false);
    try {
      await widget.save([for (final item in _items) item.id]);
      return true;
    } on ApiError catch (error) {
      if (error.code != 'menu_changed') rethrow;
      setState(() {
        _changed = true;
        _items = [...widget.read()];
      });
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => SendDialog(
    title: widget.title,
    yes: tr('Guardar orden', 'Save positions'),
    busy: tr('Guardando…', 'Saving…'),
    wide: true,
    onSubmit: _save,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_changed) ...[
          Notice(
            tone: Tone.waiting,
            icon: Icons.update,
            title: tr('La carta ha cambiado', 'The menu has changed'),
            body: tr(
              'Alguien la ha cambiado a la vez y no se ha guardado tu orden. '
                  'Esta es la lista de ahora.',
              'Someone changed it at the same time and your changes were not saved. This is the list as it is now.',
            ),
          ),
          const SizedBox(height: 14),
        ],
        Text(
          tr(
            'Usa las flechas o arrastra cada fila.',
            'Use the arrows or drag each row.',
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: (MediaQuery.sizeOf(context).height * 0.5).clamp(200, 560),
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            itemCount: _items.length,
            onReorderItem: _move,
            itemBuilder: (context, index) => _Row(
              key: ValueKey(_items[index].id),
              index: index,
              name: _items[index].name,
              onUp: index == 0 ? null : () => _move(index, index - 1),
              onDown: index == _items.length - 1
                  ? null
                  : () => _move(index, index + 1),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.index,
    required this.name,
    required this.onUp,
    required this.onDown,
  });

  final int index;
  final String name;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.paper,
    shape: const Border(bottom: BorderSide(color: AppColors.line)),
    child: Row(
      children: [
        ReorderableDragStartListener(
          index: index,
          child: const ExcludeSemantics(
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox(
                width: 40,
                height: AppSizes.touch,
                child: Icon(Icons.drag_indicator, color: AppColors.outline),
              ),
            ),
          ),
        ),
        Expanded(
          child: Text(name, style: Theme.of(context).textTheme.titleSmall),
        ),
        IconButton(
          onPressed: onUp,
          tooltip: tr('Subir $name', 'Move $name up'),
          icon: const Icon(Icons.arrow_upward),
        ),
        IconButton(
          onPressed: onDown,
          tooltip: tr('Bajar $name', 'Move $name down'),
          icon: const Icon(Icons.arrow_downward),
        ),
      ],
    ),
  );
}
