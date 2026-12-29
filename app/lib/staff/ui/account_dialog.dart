import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/language.dart';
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
      title: Text(tr('Sigues en turno', 'You are still on shift')),
      content: Text(
        tr(
          'Cambiar de bar no termina tu turno en '
              '${_controller.staff.merchantName}: sus clientes podrían seguir '
              'pidiendo aunque no quede nadie para atenderlos.',
          'Changing venue does not end your shift at ${_controller.staff.merchantName}: its customers could keep ordering with nobody left to serve them.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Volver', 'Back')),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(
            tr('Cambiar y seguir en turno', 'Change and stay on shift'),
            textAlign: TextAlign.center,
          ),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            tr('Terminar turno y cambiar', 'End shift and change'),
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
        title: tr('Falta algo por enviar', 'Something has not been sent'),
        body: tr(
          'Has marcado algo como listo o entregado y todavía no ha llegado al '
              'servidor. Si sales ahora, se quedará como estaba.',
          'You marked something as ready or delivered and it has not reached the server yet. If you leave now, it will stay as it was.',
        ),
        yes: tr('Salir igualmente', 'Leave anyway'),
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
      title: tr(
        '¿Dejar ${staff.merchantName}?',
        'Leave ${staff.merchantName}?',
      ),
      body: [
        _hasNoAccount
            ? tr(
                'Ya no podrás entrar en este bar. Para volver necesitarás otro QR.',
                'You will no longer have access to this venue. To come back you will need another QR code.',
              )
            : tr(
                'Ya no podrás entrar en este bar. Para volver necesitarás otra '
                    'invitación.',
                'You will no longer have access to this venue. To come back you will need another invitation.',
              ),
        if (staff.onShift)
          tr(
            'Tu turno terminará y tus avisos sin terminar volverán a estar por '
                'aceptar.',
            'Your shift will end and your unfinished alerts will be waiting to be accepted again.',
          ),
      ].join('\n\n'),
      yes: tr('Dejar el bar', 'Leave the venue'),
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
    title: tr('Cambiar tu nombre', 'Change your name'),
    label: tr('Nombre de usuario', 'Username'),
    help: tr(
      'Lo verán tus compañeros en todos tus bares.',
      'Your colleagues will see it at all your venues.',
    ),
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
    title: tr('Cambiar el nombre del bar', 'Change the name of the venue'),
    label: tr('Nombre del bar', 'Name of the venue'),
    help: tr(
      'Lo ven los clientes en la carta y sale en los QR que imprimas.',
      'Customers see it on the menu, and it appears on the QR codes you print.',
    ),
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
                  tr(
                    'Avisos con el móvil bloqueado: '
                        '${pushStateLabel(push.state)}',
                    'Alerts with the phone locked: ${pushStateLabel(push.state)}',
                  ),
                  () => showPushDialog(context, _controller),
                ),
              if (!_hasNoAccount) ...[
                _action(
                  Icons.swap_horiz,
                  tr(
                    'Cambiar de bar o crear otro',
                    'Change venue or create another',
                  ),
                  _switch,
                ),
                _action(
                  Icons.badge_outlined,
                  tr('Cambiar tu nombre', 'Change your name'),
                  _renameMyself,
                ),
              ],
              if (_controller.manager != null)
                _action(
                  Icons.storefront_outlined,
                  tr(
                    'Cambiar el nombre del bar',
                    'Change the name of the venue',
                  ),
                  _renameMerchant,
                ),
              _action(
                Icons.language,
                language.value.other.label,
                () => language.value = language.value.other,
              ),
              if (!_hasNoAccount) const Divider(height: 17),
              _action(
                Icons.person_remove_outlined,
                tr('Dejar este bar', 'Leave this venue'),
                _quit,
                danger: true,
              ),
              if (_problem case final problem?) ...[
                const SizedBox(height: 12),
                if (problem case ApiError(code: 'last_manager'))
                  Notice(
                    tone: Tone.info,
                    icon: Icons.info_outline,
                    title: tr(
                      'Eres la única persona encargada',
                      'You are the only manager',
                    ),
                    body: tr(
                      'El bar no puede quedarse sin nadie que lo administre. '
                          'Da antes ese puesto a otra persona, en Personal.',
                      'The venue cannot be left without anyone to manage it. Give that role to someone else first, in Staff.',
                    ),
                  )
                else
                  ManagerProblem(problem),
              ],
              if (_hasNoAccount) ...[
                const SizedBox(height: 16),
                Notice(
                  tone: Tone.info,
                  icon: Icons.qr_code_2,
                  title: tr(
                    'Entraste con un QR',
                    'You signed in with a QR code',
                  ),
                  body: tr(
                    'Si cierras sesión, necesitarás otro para volver. Si solo '
                        'vas a dejar el móvil, no hace falta que la cierres.',
                    'If you sign out, you will need another one to come back. If you are only putting the phone down, there is no need to sign out.',
                  ),
                ),
              ],
              if (staff.onShift) ...[
                const SizedBox(height: 16),
                Notice(
                  tone: Tone.waiting,
                  icon: Icons.schedule,
                  title: tr('Sigues en turno', 'You are still on shift'),
                  body: tr(
                    'Cerrar sesión no lo termina: los clientes podrían seguir '
                        'pidiendo aunque no quede nadie para atenderlos.',
                    'Signing out does not end it: customers could keep ordering with nobody left to serve them.',
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: _leaving
            ? [
                FilledButton(
                  onPressed: null,
                  child: Text(tr('Saliendo…', 'Leaving…')),
                ),
              ]
            : [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr('Volver', 'Back')),
                ),
                if (staff.onShift) ...[
                  OutlinedButton(
                    onPressed: () => _signOut(endShift: false),
                    child: Text(
                      tr(
                        'Salir y seguir en turno',
                        'Sign out and stay on shift',
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  FilledButton(
                    onPressed: () => _signOut(endShift: true),
                    child: Text(
                      tr('Terminar turno y salir', 'End shift and sign out'),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ] else
                  FilledButton(
                    onPressed: () => _signOut(endShift: false),
                    child: Text(tr('Cerrar sesión', 'Sign out')),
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
