import 'package:material_ui/material_ui.dart';

import '../../../shared/language.dart';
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
        title: Text(
          tr(
            'No se puede imprimir desde aquí',
            'It cannot be printed from here',
          ),
        ),
        content: Text(
          tr(
            'Entra en la aplicación desde el navegador de un ordenador con '
                'impresora e inténtalo otra vez.',
            'Open the app in the browser of a computer with a printer and try again.',
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr('Entendido', 'Got it')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = [...?manager.tables.data?.where((table) => table.isActive)];
    return ManagerScaffold(
      title: tr('Mesas y QR', 'Tables and QR codes'),
      back: (
        label: tr('Gestión', 'Manage'),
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
              active.length == 1
                  ? tr('Imprimir el QR', 'Print the QR code')
                  : tr('Imprimir todos los QR', 'Print all the QR codes'),
            ),
          ),
          FilledButton.icon(
            onPressed: () => createTables(context, manager),
            icon: const Icon(Icons.add),
            label: Text(tr('Crear mesas', 'Create tables')),
          ),
        ],
      ],
      children: [
        if (isLocalUrl(webUrl(device)) && active.isNotEmpty) ...[
          Notice(
            tone: Tone.waiting,
            icon: Icons.computer,
            title: tr(
              'Estos QR solo funcionan en este ordenador',
              'These QR codes only work on this computer',
            ),
            body: tr(
              'Es una versión de prueba: apuntan a ${webUrl(device)} y un móvil '
                  'no puede abrirlos. No los pongas en las mesas.',
              'This is a test version: they point to ${webUrl(device)} and a phone cannot open them. Do not put them on the tables.',
            ),
          ),
          const SizedBox(height: 16),
        ],
        Loaded(
          loader: manager.tables,
          what: tr('las mesas', 'the tables'),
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
            title: tr('Todavía no hay mesas', 'There are no tables yet'),
            body: tr(
              'Cada mesa tiene su propio QR. Puedes crear varias a la vez, por '
                  'ejemplo de Terraza 1 a Terraza 12.',
              'Each table has its own QR code. You can create several at once, for example from Terrace 1 to Terrace 12.',
            ),
            action: FilledButton.icon(
              onPressed: () => createTables(context, manager),
              icon: const Icon(Icons.add),
              label: Text(tr('Crear mesas', 'Create tables')),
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
            title: tr('Mesas retiradas', 'Archived tables'),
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
      title: tr('¿Retirar ${table.label}?', 'Archive ${table.label}?'),
      body: tr(
        'Su QR dejará de funcionar. Los pedidos anteriores se conservan y '
            'puedes restaurarla cuando quieras, con el mismo QR.',
        'Its QR code will stop working. Past orders are kept and you can restore it whenever you like, with the same QR code.',
      ),
      yes: tr('Retirar mesa', 'Archive table'),
      danger: true,
    )) {
      await manager.setTableActive(table, false);
    }
  }

  Future<void> _renew(BuildContext context) async {
    if (await askFirst(
      context,
      title: tr(
        '¿Renovar el QR de ${table.label}?',
        'Renew the QR code of ${table.label}?',
      ),
      body: tr(
        'El QR impreso dejará de servir en este momento y tendrás que '
            'imprimir y colocar el nuevo. Hazlo si alguien pide desde fuera con '
            'una foto del QR. No se puede deshacer.'
            '${table.inUse ? '\n\nLa mesa está ocupada: sus clientes seguirán '
                      'viendo su pedido, pero para pedir más tendrán que escanear '
                      'el nuevo.' : ''}',
        'The printed QR code will stop working immediately, and you will have to print the new one and put it in place. Do it if someone is ordering from elsewhere with a photo of the QR code. This cannot be undone.${table.inUse ? '\n\nThe table is in use: its customers will still see their order, but to order more they will have to scan the new one.' : ''}',
      ),
      yes: tr('Renovar QR', 'Renew QR code'),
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
                      ? Tag(
                          icon: Icons.groups_outlined,
                          label: tr('Ocupada', 'In use'),
                          color: AppColors.ink,
                        )
                      : Tag(
                          icon: Icons.circle_outlined,
                          label: tr('Libre', 'Free'),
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
                    busy
                        ? tr('Cambiando…', 'Changing…')
                        : tr('Ver QR', 'QR code'),
                    semanticsLabel: tr(
                      'Ver el QR de ${table.label}',
                      'See the QR code of ${table.label}',
                    ),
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
                    label: tr('Cambiar nombre', 'Rename'),
                    danger: false,
                    run: () => editName(
                      context,
                      title: tr('Cambiar nombre', 'Rename'),
                      label: tr('Nombre de la mesa', 'Name of the table'),
                      help: tr(
                        'El QR sigue siendo el mismo.',
                        'The QR code stays the same.',
                      ),
                      initial: table.label,
                      maxLength: maxTableName,
                      send: (label) => manager.renameTable(table, label),
                    ),
                  ),
                  (
                    icon: Icons.print_outlined,
                    label: tr('Imprimir QR', 'Print QR code'),
                    danger: false,
                    run: onPrint,
                  ),
                  (
                    icon: Icons.autorenew,
                    label: tr('Renovar QR', 'Renew QR code'),
                    // Unlike withdrawing the table, there is no way back.
                    danger: true,
                    run: () => _renew(context),
                  ),
                  (
                    icon: Icons.archive_outlined,
                    label: tr('Retirar mesa', 'Archive table'),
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
            QrView(
              text: link,
              label: tr(
                'Código QR de ${table.label}',
                'QR code of ${table.label}',
              ),
            ),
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
          label: Text(tr('Imprimir', 'Print')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cerrar', 'Close')),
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
      return tr(
        'Escribe dos números, por ejemplo del 1 al 12',
        'Enter two numbers, for example from 1 to 12',
      );
    }
    if (to < from) {
      return tr(
        'El último número no puede ser menor que el primero',
        'The last number cannot be lower than the first',
      );
    }
    if (to - from >= maxNewTables) {
      return tr(
        'Crea como mucho $maxNewTables mesas cada vez',
        'Create no more than $maxNewTables tables at a time',
      );
    }
    return null;
  }

  String? get _nameError {
    if (_name.text.trim().isEmpty) {
      return tr('Escribe un nombre', 'Enter a name');
    }
    return _labels.any((label) => label.length > maxTableName)
        ? tr(
            'Es demasiado largo: caben $maxTableName caracteres con el número',
            'It is too long: there is room for $maxTableName characters including the number',
          )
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
      title: tr('Crear mesas', 'Create tables'),
      yes: fresh.length > 1
          ? tr('Crear ${fresh.length} mesas', 'Create ${fresh.length} tables')
          : _several && labels.isEmpty
          ? tr('Crear mesas', 'Create tables')
          : tr('Crear mesa', 'Create table'),
      busy: tr('Creando…', 'Creating…'),
      onSubmit: _create,
      builder: (context, submit) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              PickButton(
                label: tr('Varias a la vez', 'Several at once'),
                single: true,
                picked: _several,
                onPressed: () => setState(() => _several = true),
              ),
              PickButton(
                label: tr('Una mesa', 'One table'),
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
              labelText: _several
                  ? tr('Nombre común', 'Shared name')
                  : tr('Nombre de la mesa', 'Name of the table'),
              hintText: _several
                  ? tr('Terraza', 'Terrace')
                  : tr('Barra izquierda', 'Left end of the bar'),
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
                Expanded(
                  child: _number(_from, tr('Del número', 'From number')),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _number(_to, tr('Al número', 'To number'), submit),
                ),
              ],
            ),
            if (_rangeError case final error?) FieldError(error),
          ],
          if (labels.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(switch (fresh.length) {
              0 => tr('No hay nada que crear', 'There is nothing to create'),
              1 => tr('Se creará 1 mesa:', '1 table will be created:'),
              final count => tr(
                'Se crearán $count mesas:',
                '$count tables will be created:',
              ),
            }, style: text.titleSmall),
            if (fresh.isNotEmpty) Text(_short(fresh)),
            if (taken > 0) ...[
              const SizedBox(height: 8),
              Text(
                taken == 1
                    ? tr(
                        '1 ya existe y se queda como está.',
                        '1 already exists and stays as it is.',
                      )
                    : tr(
                        '$taken ya existen y se quedan como están.',
                        '$taken already exist and stay as they are.',
                      ),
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
