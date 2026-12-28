import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../entry.dart';
import '../push_alerts.dart';
import '../staff_controller.dart';
import 'edit_dialog.dart';
import 'merchants_page.dart';
import 'parts.dart';
import 'push_view.dart';
import 'sign_up_page.dart';

/// Who is signed in and where, and leaving: the venue or the app.
class AccountDialog extends StatefulWidget {
  const AccountDialog({
    super.key,
    required this.controller,
    required this.entry,
  });

  final StaffController controller;
  final Entry entry;

  @override
  State<AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<AccountDialog> {
  bool _leaving = false;
  Exception? _problem;

  StaffController get _controller => widget.controller;
  bool get _hasNoAccount => widget.entry.session.hasNoAccount;

  Future<void> _signOut({required bool endShift}) =>
      _leave(endShift: endShift, then: widget.entry.signOut);

  Future<void> _switch() async {
    var endShift = false;
    if (_controller.staff.onShift) {
      final choice = await _askShift();
      if (choice == null) return;
      endShift = choice;
    }
    await _leave(endShift: endShift, then: () async => widget.entry.leave());
  }

  /// Whether to end the shift, or null to stay.
  Future<bool?> _askShift() => showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      title: const Text('Sigues en turno'),
      content: Text(
        'Cambiar de bar no termina tu turno en '
        '${_controller.staff.merchantName}: sus clientes podrían seguir '
        'pidiendo aunque no quede nadie para atenderlos.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text(
            'Cambiar y seguir en turno',
            textAlign: TextAlign.center,
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text(
            'Terminar turno y cambiar',
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );

  /// What can still be undone is sent first, and to the venue it belongs to.
  Future<void> _leave({
    required bool endShift,
    required Future<void> Function() then,
  }) async {
    if (!(await _controller.manager?.mayLeave() ?? true) || !mounted) return;
    setState(() => _leaving = true);
    // The notice behind the dialog says why, and offers to try again.
    if (endShift && !await _controller.setShift(false)) {
      if (mounted) Navigator.pop(context);
      return;
    }
    if (!await _controller.sendWaiting()) {
      if (!mounted) return;
      final goOn = await askFirst(
        context,
        title: 'Falta algo por enviar',
        body:
            'Has marcado algo como listo o entregado y todavía no ha llegado al '
            'servidor. Si sales ahora, se quedará como estaba.',
        yes: 'Salir igualmente',
        danger: true,
      );
      if (!goOn) {
        if (mounted) Navigator.pop(context);
        return;
      }
    }
    // Once done, the app closes this dialog.
    await then();
  }

  Future<void> _quit() async {
    final staff = _controller.staff;
    final goOn = await askFirst(
      context,
      title: '¿Dejar ${staff.merchantName}?',
      body: [
        _hasNoAccount
            ? 'Ya no podrás entrar en este bar. Para volver necesitarás otro QR.'
            : 'Ya no podrás entrar en este bar. Para volver necesitarás otra '
                  'invitación.',
        if (staff.onShift)
          'Tu turno terminará y tus avisos sin terminar volverán a estar por '
              'aceptar.',
      ].join('\n\n'),
      yes: 'Dejar el bar',
      danger: true,
    );
    if (!goOn || !mounted) return;
    if (!(await _controller.manager?.mayLeave() ?? true) || !mounted) return;
    setState(() {
      _leaving = true;
      _problem = null;
    });
    try {
      // Once done, the app closes this dialog.
      await widget.entry.quit();
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _leaving = false;
          _problem = error;
        });
      }
    }
  }

  Future<void> _renameMyself() => editName(
    context,
    title: 'Cambiar tu nombre',
    label: 'Nombre de usuario',
    help: 'Lo verán tus compañeros en todos tus bares.',
    initial: _controller.staff.name,
    maxLength: maxPersonName,
    send: (name) async {
      await widget.entry.session.rename(name);
      await _controller.refreshMe();
      return null;
    },
  );

  Future<void> _renameMerchant() => editName(
    context,
    title: 'Cambiar el nombre del bar',
    label: 'Nombre del bar',
    help: 'Lo ven los clientes en la carta y sale en los QR que imprimas.',
    initial: _controller.staff.merchantName,
    maxLength: maxMerchantName,
    send: _controller.manager!.renameMerchant,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final staff = _controller.staff;
      return AlertDialog(
        scrollable: true,
        actionsOverflowButtonSpacing: 8,
        insetPadding: const EdgeInsets.all(16),
        title: Text(staff.name),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${staff.role.label} · ${staff.merchantName}'),
              const SizedBox(height: 12),
              if (_controller.push case final push?
                  when push.state != PushState.hidden)
                _action(
                  push.state == PushState.on
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_off_outlined,
                  'Avisos con el móvil bloqueado: '
                  '${pushStateLabel(push.state)}',
                  () => showPushDialog(context, _controller),
                ),
              if (!_hasNoAccount) ...[
                _action(
                  Icons.swap_horiz,
                  'Cambiar de bar o crear otro',
                  _switch,
                ),
                _action(
                  Icons.badge_outlined,
                  'Cambiar tu nombre',
                  _renameMyself,
                ),
              ],
              if (_controller.manager != null)
                _action(
                  Icons.storefront_outlined,
                  'Cambiar el nombre del bar',
                  _renameMerchant,
                ),
              if (!_hasNoAccount) const Divider(height: 17),
              _action(
                Icons.person_remove_outlined,
                'Dejar este bar',
                _quit,
                danger: true,
              ),
              if (_problem case final problem?) ...[
                const SizedBox(height: 12),
                if (problem case ApiError(code: 'last_manager'))
                  const Notice(
                    tone: Tone.info,
                    icon: Icons.info_outline,
                    title: 'Eres la única persona encargada',
                    body:
                        'El bar no puede quedarse sin nadie que lo administre. '
                        'Da antes ese puesto a otra persona, en Personal.',
                  )
                else
                  ManagerProblem(problem),
              ],
              if (_hasNoAccount) ...[
                const SizedBox(height: 16),
                const Notice(
                  tone: Tone.info,
                  icon: Icons.qr_code_2,
                  title: 'Entraste con un QR',
                  body:
                      'Si cierras sesión, necesitarás otro para volver. Si solo '
                      'vas a dejar el móvil, no hace falta que la cierres.',
                ),
              ],
              if (staff.onShift) ...[
                const SizedBox(height: 16),
                const Notice(
                  tone: Tone.waiting,
                  icon: Icons.schedule,
                  title: 'Sigues en turno',
                  body:
                      'Cerrar sesión no lo termina: los clientes podrían seguir '
                      'pidiendo aunque no quede nadie para atenderlos.',
                ),
              ],
            ],
          ),
        ),
        actions: _leaving
            ? [const FilledButton(onPressed: null, child: Text('Saliendo…'))]
            : [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Volver'),
                ),
                if (staff.onShift) ...[
                  OutlinedButton(
                    onPressed: () => _signOut(endShift: false),
                    child: const Text(
                      'Salir y seguir en turno',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton(
                    onPressed: () => _signOut(endShift: true),
                    child: const Text(
                      'Terminar turno y salir',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ] else
                  FilledButton(
                    onPressed: () => _signOut(endShift: false),
                    child: const Text('Cerrar sesión'),
                  ),
              ],
      );
    },
  );

  Widget _action(
    IconData icon,
    String label,
    VoidCallback onPressed, {
    bool danger = false,
  }) => TextButton.icon(
    onPressed: _leaving ? null : onPressed,
    style: danger
        ? TextButton.styleFrom(foregroundColor: AppColors.danger)
        : null,
    icon: Icon(icon),
    label: Text(label),
  );
}
