import 'package:material_ui/material_ui.dart';

import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../device.dart';
import '../../ui/edit_dialog.dart';
import '../../ui/parts.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../manager_place.dart';
import '../table_qr.dart';
import 'manager_parts.dart';
import 'qr_view.dart';

/// The longest name of a table, and how many can be created at once.
const maxTableName = 40;
const maxNewTables = 100;

Future<void> createTables(BuildContext context, ManagerController manager) =>
    showDialog<void>(
      context: context,
      builder: (_) => _CreateTablesDialog(manager: manager),
    );

class ManagedTablesPage extends StatelessWidget {
  const ManagedTablesPage({
    super.key,
    required this.manager,
    required this.merchantName,
    required this.device,
  });

  final ManagerController manager;
  final String merchantName;
  final Device device;

  Future<void> _print(BuildContext context, List<ManagedTable> tables) async {
    final printed = await device.printHtml(
      qrSheet(merchantName: merchantName, tables: tables, device: device),
    );
    if (printed || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('No se puede imprimir desde aquí'),
        content: const Text(
          'Entra en la aplicación desde el navegador de un ordenador con '
          'impresora e inténtalo otra vez.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = [...?manager.tables.data?.where((table) => table.isActive)];
    return ManagerScaffold(
      title: 'Mesas y QR',
      back: (
        label: 'Gestión',
        go: () => manager.go(ManagerPlace.home),
        always: false,
      ),
      maxWidth: 1600,
      actions: [
        if (active.isNotEmpty) ...[
          OutlinedButton.icon(
            onPressed: () => _print(context, active),
            icon: const Icon(Icons.print_outlined),
            label: Text(
              active.length == 1 ? 'Imprimir el QR' : 'Imprimir todos los QR',
            ),
          ),
          FilledButton.icon(
            onPressed: () => createTables(context, manager),
            icon: const Icon(Icons.add),
            label: const Text('Crear mesas'),
          ),
        ],
      ],
      children: [
        if (isLocalUrl(webUrl(device)) && active.isNotEmpty) ...[
          Notice(
            tone: Tone.waiting,
            icon: Icons.computer,
            title: 'Estos QR solo funcionan en este ordenador',
            body:
                'Es una versión de prueba: apuntan a ${webUrl(device)} y un móvil '
                'no puede abrirlos. No los pongas en las mesas.',
          ),
          const SizedBox(height: 16),
        ],
        Loaded(
          loader: manager.tables,
          what: 'las mesas',
          builder: (tables) => _list(context, tables, active),
        ),
      ],
    );
  }

  Widget _list(
    BuildContext context,
    List<ManagedTable> tables,
    List<ManagedTable> active,
  ) {
    final retired = [...tables.where((table) => !table.isActive)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (active.isEmpty)
          EmptyState(
            icon: Icons.table_bar_outlined,
            title: 'Todavía no hay mesas',
            body:
                'Cada mesa tiene su propio QR. Puedes crear varias a la vez, por '
                'ejemplo de Terraza 1 a Terraza 12.',
            action: FilledButton.icon(
              onPressed: () => createTables(context, manager),
              icon: const Icon(Icons.add),
              label: const Text('Crear mesas'),
            ),
          )
        else
          CardGrid(
            cardWidth: 290,
            children: [
              for (final table in active)
                _TableCard(
                  key: ValueKey(table.id),
                  table: table,
                  manager: manager,
                  link: tableLink(table.qrToken, device),
                  onPrint: () => _print(context, [table]),
                ),
            ],
          ),
        if (retired.isNotEmpty) ...[
          const SizedBox(height: 24),
          RetiredList(
            title: 'Mesas retiradas',
            rows: [
              for (final table in retired)
                (
                  name: table.label,
                  onRestore: manager.isManagedTableBusy(table)
                      ? null
                      : () => manager.setTableActive(table, true),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _TableCard extends StatelessWidget {
  const _TableCard({
    super.key,
    required this.table,
    required this.manager,
    required this.link,
    required this.onPrint,
  });

  final ManagedTable table;
  final ManagerController manager;
  final String link;
  final VoidCallback onPrint;

  Future<void> _retire(BuildContext context) async {
    if (await askFirst(
      context,
      title: '¿Retirar ${table.label}?',
      body:
          'Su QR dejará de funcionar. Los pedidos anteriores se conservan y '
          'puedes restaurarla cuando quieras, con el mismo QR.',
      yes: 'Retirar mesa',
      danger: true,
    )) {
      await manager.setTableActive(table, false);
    }
  }

  Future<void> _renew(BuildContext context) async {
    if (await askFirst(
      context,
      title: '¿Renovar el QR de ${table.label}?',
      body:
          'El QR impreso dejará de servir en este momento y tendrás que '
          'imprimir y colocar el nuevo. Hazlo si alguien pide desde fuera con '
          'una foto del QR. No se puede deshacer.'
          '${table.inUse ? '\n\nLa mesa está ocupada: sus clientes seguirán '
                    'viendo su pedido, pero para pedir más tendrán que escanear '
                    'el nuevo.' : ''}',
      yes: 'Renovar QR',
      danger: true,
    )) {
      await manager.renewQr(table);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = manager.isManagedTableBusy(table);
    return ManagerCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                Text(
                  table.label,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: table.inUse
                      ? const Tag(
                          icon: Icons.groups_outlined,
                          label: 'Ocupada',
                          color: AppColors.ink,
                        )
                      : const Tag(
                          icon: Icons.circle_outlined,
                          label: 'Libre',
                          color: AppColors.inkSoft,
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Flexible(
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => showDialog<void>(
                          context: context,
                          builder: (_) => _QrDialog(
                            table: table,
                            link: link,
                            onPrint: onPrint,
                          ),
                        ),
                  icon: const Icon(Icons.qr_code_2),
                  label: Text(
                    busy ? 'Cambiando…' : 'Ver QR',
                    semanticsLabel: 'Ver el QR de ${table.label}',
                  ),
                ),
              ),
              const Spacer(),
              MoreMenu(
                of: table.label,
                enabled: !busy,
                actions: [
                  (
                    icon: Icons.edit_outlined,
                    label: 'Cambiar nombre',
                    danger: false,
                    run: () => editName(
                      context,
                      title: 'Cambiar nombre',
                      label: 'Nombre de la mesa',
                      help: 'El QR sigue siendo el mismo.',
                      initial: table.label,
                      maxLength: maxTableName,
                      send: (label) => manager.renameTable(table, label),
                    ),
                  ),
                  (
                    icon: Icons.print_outlined,
                    label: 'Imprimir QR',
                    danger: false,
                    run: onPrint,
                  ),
                  (
                    icon: Icons.autorenew,
                    label: 'Renovar QR',
                    // Unlike withdrawing the table, there is no way back.
                    danger: true,
                    run: () => _renew(context),
                  ),
                  (
                    icon: Icons.archive_outlined,
                    label: 'Retirar mesa',
                    danger: true,
                    run: () => _retire(context),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QrDialog extends StatelessWidget {
  const _QrDialog({
    required this.table,
    required this.link,
    required this.onPrint,
  });

  final ManagedTable table;
  final String link;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    // As big as it fits without having to scroll to scan it.
    final side = (MediaQuery.sizeOf(context).height - 320).clamp(220.0, 480.0);
    return AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      insetPadding: const EdgeInsets.all(12),
      title: Text(table.label),
      content: SizedBox(
        width: side,
        child: Column(
          children: [
            QrView(text: link, label: 'Código QR de ${table.label}'),
            const SizedBox(height: 8),
            SelectableText(
              link,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: onPrint,
          icon: const Icon(Icons.print_outlined),
          label: const Text('Imprimir'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cerrar'),
        ),
      ],
    );
  }
}

class _CreateTablesDialog extends StatefulWidget {
  const _CreateTablesDialog({required this.manager});

  final ManagerController manager;

  @override
  State<_CreateTablesDialog> createState() => _CreateTablesDialogState();
}

class _CreateTablesDialogState extends State<_CreateTablesDialog> {
  bool _several = true;
  bool _checking = false;
  final _name = TextEditingController();
  final _from = TextEditingController(text: '1');
  final _to = TextEditingController(text: '10');

  @override
  void initState() {
    super.initState();
    for (final field in [_name, _from, _to]) {
      field.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  String? get _rangeError {
    final from = int.tryParse(_from.text.trim());
    final to = int.tryParse(_to.text.trim());
    if (from == null || to == null || from < 0) {
      return 'Escribe dos números, por ejemplo del 1 al 12';
    }
    if (to < from) return 'El último número no puede ser menor que el primero';
    if (to - from >= maxNewTables) {
      return 'Crea como mucho $maxNewTables mesas cada vez';
    }
    return null;
  }

  String? get _nameError {
    if (_name.text.trim().isEmpty) return 'Escribe un nombre';
    return _labels.any((label) => label.length > maxTableName)
        ? 'Es demasiado largo: caben $maxTableName caracteres con el número'
        : null;
  }

  /// Empty if they cannot be told yet.
  List<String> get _labels {
    final name = _name.text.trim();
    if (name.isEmpty) return const [];
    if (!_several) return [name];
    if (_rangeError != null) return const [];
    return [
      for (
        var number = int.parse(_from.text.trim());
        number <= int.parse(_to.text.trim());
        number++
      )
        '$name $number',
    ];
  }

  Future<bool> _create() async {
    setState(() => _checking = true);
    if (_nameError != null || _several && _rangeError != null) return false;
    await widget.manager.createTables(_labels);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final labels = _labels;
    final fresh = [
      ...labels.where((label) => !widget.manager.isLabelTaken(label)),
    ];
    final taken = labels.length - fresh.length;
    return SendDialog(
      title: 'Crear mesas',
      yes: fresh.length > 1
          ? 'Crear ${fresh.length} mesas'
          : _several && labels.isEmpty
          ? 'Crear mesas'
          : 'Crear mesa',
      busy: 'Creando…',
      onSubmit: _create,
      builder: (context, submit) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PickButton(
                label: 'Varias a la vez',
                single: true,
                picked: _several,
                onPressed: () => setState(() => _several = true),
              ),
              PickButton(
                label: 'Una mesa',
                single: true,
                picked: !_several,
                onPressed: () => setState(() => _several = false),
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: maxTableName,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: _several
                ? TextInputAction.next
                : TextInputAction.done,
            onSubmitted: _several ? null : (_) => submit(),
            decoration: InputDecoration(
              labelText: _several ? 'Nombre común' : 'Nombre de la mesa',
              hintText: _several ? 'Terraza' : 'Barra izquierda',
              errorText: _checking ? _nameError : null,
              errorMaxLines: 3,
              counterText: '',
            ),
          ),
          if (_several) ...[
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _number(_from, 'Del número')),
                const SizedBox(width: 12),
                Expanded(child: _number(_to, 'Al número', submit)),
              ],
            ),
            if (_rangeError case final error?) FieldError(error),
          ],
          if (labels.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(switch (fresh.length) {
              0 => 'No hay nada que crear',
              1 => 'Se creará 1 mesa:',
              final count => 'Se crearán $count mesas:',
            }, style: text.titleSmall),
            if (fresh.isNotEmpty) Text(_short(fresh)),
            if (taken > 0) ...[
              const SizedBox(height: 8),
              Text(
                taken == 1
                    ? '1 ya existe y se queda como está.'
                    : '$taken ya existen y se quedan como están.',
                style: text.bodySmall,
              ),
            ],
          ],
        ],
      ),
    );
  }

  /// All of them, unless the button to create them would end up far below.
  static String _short(List<String> labels) => labels.length <= 12
      ? labels.join(' · ')
      : '${labels.take(6).join(' · ')} … ${labels.last}';

  Widget _number(
    TextEditingController controller,
    String label, [
    VoidCallback? submit,
  ]) => TextField(
    controller: controller,
    keyboardType: TextInputType.number,
    textInputAction: submit == null
        ? TextInputAction.next
        : TextInputAction.done,
    onSubmitted: submit == null ? null : (_) => submit(),
    decoration: InputDecoration(labelText: label),
  );
}
