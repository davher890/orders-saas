import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/format.dart';
import '../../../shared/ids.dart';
import '../../../shared/language.dart';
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
      setState(() => _nameError = tr('Escribe su nombre', 'Enter their name'));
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
          title: Text(
            _added
                ? tr('QR de $name', 'QR code for $name')
                : tr('Añadir con QR', 'Add with a QR code'),
          ),
          content: SizedBox(
            width: 460,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isIn)
                  Notice(
                    tone: Tone.success,
                    icon: Icons.check_circle_outline,
                    title: tr('$name ya ha entrado', '$name has signed in'),
                    body: tr(
                      'Su móvil queda recordado. Este QR ya no sirve.',
                      'Their phone will be remembered. This QR code no longer works.',
                    ),
                  )
                else if (access != null)
                  ..._qr(access, name)
                else if (_added && _problem == null)
                  Text(tr('Creando el QR…', 'Creating the QR code…'))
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
                child: Text(tr('Hecho', 'Done')),
              )
            else ...[
              OutlinedButton(
                onPressed: _sending ? null : () => Navigator.pop(context),
                child: Text(tr('Volver', 'Back')),
              ),
              FilledButton(
                onPressed: _sending ? null : _create,
                child: Text(
                  _sending
                      ? tr('Creando…', 'Creating…')
                      : _added
                      ? tr('Reintentar', 'Try again')
                      : tr('Crear QR', 'Create QR code'),
                ),
              ),
            ],
          ],
        ),
      );
    },
  );

  List<Widget> _form() => [
    Text(
      tr(
        'Para quien no tiene correo: entra escaneando un QR.',
        'For people without an email address: they sign in by scanning a QR code.',
      ),
    ),
    const SizedBox(height: 20),
    TextField(
      controller: _name,
      enabled: !_sending,
      autofocus: true,
      maxLength: maxPersonName,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(
        labelText: tr('Nombre', 'Name'),
        helperText: tr(
          'Lo verán sus compañeros.',
          'Their colleagues will see it.',
        ),
        errorText: _nameError,
        counterText: '',
      ),
    ),
    const SizedBox(height: 16),
    Text(tr('¿Qué puesto tendrá?', 'What role will they have?')),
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
        tr(
          'Que $name lo escanee con la cámara de su móvil. Sirve una sola vez, '
              'hasta el ${dayAndMonth(spainDay(until))} a las ${formatTime(until)}.',
          'Ask $name to scan it with the camera of their phone. It works only once, until ${dayAndMonth(spainDay(until))} at ${formatTime(until)}.',
        ),
      ),
      const SizedBox(height: 14),
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: QrView(
            text: link,
            label: tr(
              'QR para que entre $name',
              'QR code for $name to sign in',
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      Text(
        tr(
          '¿No estáis juntos? Envíale el enlace, solo a esa persona.',
          'Not together? Send them the link, and only to them.',
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: () => _copy(link),
            icon: Icon(_copied ? Icons.check : Icons.copy),
            label: Text(
              _copied
                  ? tr('Copiado', 'Copied')
                  : tr('Copiar enlace', 'Copy link'),
            ),
          ),
          if (widget.device.canShare)
            OutlinedButton.icon(
              onPressed: () => widget.device.share(link),
              icon: const Icon(Icons.share_outlined),
              label: Text(tr('Compartir', 'Share')),
            ),
        ],
      ),
      if (_copyFailed)
        FieldError(tr('No se ha podido copiar.', 'It could not be copied.')),
      const SizedBox(height: 14),
      Text(
        tr(
          'Si cierras esta ventana antes de que entre, podrás darle otro QR desde '
              'el menú de su nombre.',
          'If you close this window before they are in, you can give them another QR code from the menu next to their name.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      if (isLocalUrl(link)) ...[
        const SizedBox(height: 10),
        Notice(
          tone: Tone.waiting,
          icon: Icons.computer,
          title: tr(
            'Solo funciona en este ordenador',
            'It only works on this computer',
          ),
          body: tr(
            'Es una versión de prueba. Otro móvil no podrá abrirlo.',
            'This is a test version. Another phone will not be able to open it.',
          ),
        ),
      ],
    ];
  }
}
