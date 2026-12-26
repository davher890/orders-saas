import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/format.dart';
import '../../../shared/ids.dart';
import '../../../shared/widgets.dart';
import '../../device.dart';
import '../../models.dart';
import '../../ui/edit_dialog.dart';
import '../../ui/sign_up_page.dart';
import '../days.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../table_qr.dart';
import 'manager_parts.dart';
import 'qr_view.dart';
import 'role_choice.dart';

/// Adds somebody without an account, and shows the QR that lets them in.
Future<void> showAddStaff(
  BuildContext context,
  ManagerController manager,
  Device device,
) => _show(context, manager, device, null);

/// Another QR for somebody who has already been added.
Future<void> showStaffQr(
  BuildContext context,
  ManagerController manager,
  Device device,
  StaffEntry person,
) => _show(context, manager, device, person);

Future<void> _show(
  BuildContext context,
  ManagerController manager,
  Device device,
  StaffEntry? person,
) => showDialog<void>(
  context: context,
  // The QR is shown only once: a tap outside must not lose it.
  barrierDismissible: false,
  builder: (_) =>
      _AddStaffDialog(manager: manager, device: device, person: person),
);

class _AddStaffDialog extends StatefulWidget {
  const _AddStaffDialog({
    required this.manager,
    required this.device,
    required this.person,
  });

  final ManagerController manager;
  final Device device;
  final StaffEntry? person;

  @override
  State<_AddStaffDialog> createState() => _AddStaffDialogState();
}

class _AddStaffDialogState extends State<_AddStaffDialog> {
  late final String _id = widget.person?.id ?? newUuid();
  late final _name = TextEditingController(text: widget.person?.name);
  StaffRole _role = StaffRole.waiter;

  /// Once added, only the QR can fail.
  late bool _added = widget.person != null;
  bool _sending = false;
  bool _copied = false;
  bool _copyFailed = false;
  String? _nameError;
  Exception? _problem;
  NewAccess? _access;
  Timer? _watch;

  @override
  void initState() {
    super.initState();
    if (_added) unawaited(_create());
  }

  @override
  void dispose() {
    _watch?.cancel();
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_sending) return;
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Escribe su nombre');
      return;
    }
    // The first one is asked for while the dialog is being built.
    _sending = true;
    _problem = null;
    _nameError = null;
    if (!_added) setState(() {});
    try {
      if (!_added) {
        await widget.manager.addStaff(_id, name, _role);
        _added = true;
      }
      _access = await widget.manager.newAccess(_id);
      // To say here that the person is in.
      _watch = Timer.periodic(const Duration(seconds: 3), (_) {
        if (!_isIn) unawaited(widget.manager.staff.load());
      });
    } on Exception catch (error) {
      _problem = error;
    }
    if (mounted) setState(() => _sending = false);
  }

  bool get _isIn =>
      _access != null &&
      (widget.manager.staff.data?.any(
            (person) => person.id == _id && person.access == PhoneAccess.active,
          ) ??
          false);

  Future<void> _copy(String link) async {
    try {
      await Clipboard.setData(ClipboardData(text: link));
      _copied = true;
      _copyFailed = false;
    } catch (_) {
      _copyFailed = true;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.manager.staff,
    builder: (context, _) {
      final access = _access;
      final name = _name.text.trim();
      return PopScope(
        canPop: !_sending,
        child: AlertDialog(
          scrollable: true,
          actionsOverflowButtonSpacing: 8,
          insetPadding: const EdgeInsets.all(16),
          title: Text(_added ? 'QR de $name' : 'Añadir con QR'),
          content: SizedBox(
            width: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isIn)
                  Notice(
                    tone: Tone.success,
                    icon: Icons.check_circle_outline,
                    title: '$name ya ha entrado',
                    body: 'Su móvil queda recordado. Este QR ya no sirve.',
                  )
                else if (access != null)
                  ..._qr(access, name)
                else if (_added && _problem == null)
                  const Text('Creando el QR…')
                else if (!_added)
                  ..._form(),
                if (_problem case final problem?) ManagerProblem(problem),
              ],
            ),
          ),
          actions: [
            if (access != null)
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Hecho'),
              )
            else ...[
              OutlinedButton(
                onPressed: _sending ? null : () => Navigator.pop(context),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed: _sending ? null : _create,
                child: Text(
                  _sending
                      ? 'Creando…'
                      : _added
                      ? 'Reintentar'
                      : 'Crear QR',
                ),
              ),
            ],
          ],
        ),
      );
    },
  );

  List<Widget> _form() => [
    const Text('Para quien no tiene correo: entra escaneando un QR.'),
    const SizedBox(height: 20),
    TextField(
      controller: _name,
      enabled: !_sending,
      autofocus: true,
      maxLength: maxPersonName,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: 'Nombre',
        helperText: 'Lo verán sus compañeros.',
        errorText: _nameError,
        counterText: '',
      ),
    ),
    const SizedBox(height: 16),
    const Text('¿Qué puesto tendrá?'),
    const SizedBox(height: 12),
    RoleChoice(
      value: _role,
      withManager: false,
      onChanged: _sending ? null : (role) => setState(() => _role = role),
    ),
  ];

  List<Widget> _qr(NewAccess access, String name) {
    final link = accessLink(access.code, widget.device);
    final until = access.expiresAt;
    return [
      Text(
        'Que $name lo escanee con la cámara de su móvil. Sirve una sola vez, '
        'hasta el ${dayAndMonth(spainDay(until))} a las ${formatTime(until)}.',
      ),
      const SizedBox(height: 14),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: QrView(text: link, label: 'QR para que entre $name'),
        ),
      ),
      const SizedBox(height: 14),
      const Text('¿No estáis juntos? Envíale el enlace, solo a esa persona.'),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () => _copy(link),
            icon: Icon(_copied ? Icons.check : Icons.copy),
            label: Text(_copied ? 'Copiado' : 'Copiar enlace'),
          ),
          if (widget.device.canShare)
            OutlinedButton.icon(
              onPressed: () => widget.device.share(link),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Compartir'),
            ),
        ],
      ),
      if (_copyFailed) const FieldError('No se ha podido copiar.'),
      const SizedBox(height: 14),
      Text(
        'Si cierras esta ventana antes de que entre, podrás darle otro QR desde '
        'el menú de su nombre.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      if (isLocalUrl(link)) ...[
        const SizedBox(height: 10),
        const Notice(
          tone: Tone.waiting,
          icon: Icons.computer,
          title: 'Solo funciona en este ordenador',
          body: 'Es una versión de prueba. Otro móvil no podrá abrirlo.',
        ),
      ],
    ];
  }
}
