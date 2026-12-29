import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/format.dart';
import '../../../shared/language.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../device.dart';
import '../../models.dart';
import '../../ui/edit_dialog.dart';
import '../../ui/merchants_page.dart';
import '../../ui/parts.dart';
import '../days.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../manager_place.dart';
import '../table_qr.dart';
import 'add_staff_dialog.dart';
import 'manager_parts.dart';
import 'role_choice.dart';

/// `24 de diciembre a las 20:05`
String _moment(DateTime time) => tr(
  '${dayAndMonth(spainDay(time))} a las ${formatTime(time)}',
  '${dayAndMonth(spainDay(time))} at ${formatTime(time)}',
);

/// Who works at the venue, and who has been invited.
class StaffPage extends StatelessWidget {
  const StaffPage({super.key, required this.manager, required this.device});

  final ManagerController manager;
  final Device device;

  Future<void> _invite(BuildContext context) => showDialog<void>(
    context: context,
    // The link is shown only once: a tap outside must not lose it.
    barrierDismissible: false,
    builder: (_) => _InviteDialog(manager: manager, device: device),
  );

  @override
  Widget build(BuildContext context) => ManagerScaffold(
    title: tr('Personal', 'Staff'),
    back: (
      label: tr('Gestión', 'Manage'),
      go: () => manager.go(ManagerPlace.home),
      always: false,
    ),
    actions: [
      OutlinedButton.icon(
        onPressed: () => _invite(context),
        icon: const Icon(Icons.mail_outline),
        label: Text(tr('Invitar', 'Invite')),
      ),
      FilledButton.icon(
        onPressed: () => showAddStaff(context, manager, device),
        icon: const Icon(Icons.qr_code_2),
        label: Text(tr('Añadir con QR', 'Add with a QR code')),
      ),
    ],
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final people = Loaded(
            loader: manager.staff,
            what: tr('el personal', 'the staff'),
            builder: _people,
          );
          final invitations = Loaded(
            loader: manager.invitations,
            what: tr('las invitaciones', 'the invitations'),
            builder: (list) => _invitations(context, list),
          );
          final wide =
              constraints.maxWidth >=
              900 * MediaQuery.textScalerOf(context).scale(1);
          return wide
              ? TwoColumns(first: people, second: invitations, flex: (3, 2))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [people, const SizedBox(height: 28), invitations],
                );
        },
      ),
    ],
  );

  Widget _people(List<StaffEntry> people) => Sheet(
    children: [
      for (final person in people)
        _PersonRow(
          key: ValueKey(person.id),
          person: person,
          manager: manager,
          device: device,
        ),
    ],
  );

  Widget _invitations(BuildContext context, List<Invitation> list) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(
          tr('Invitaciones pendientes', 'Pending invitations'),
          style: text.titleLarge,
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          Text(
            tr(
              'Ninguna. «Invitar» crea un enlace para quien tiene correo. Quien no '
                  'tenga, entra con «Añadir con QR».',
              'None. “Invite” creates a link for people with an email address. Those without one sign in with “Add with a QR code”.',
            ),
          )
        else
          Sheet(
            children: [
              for (final invitation in list)
                Padding(
                  key: ValueKey(invitation.id),
                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              invitation.role.label,
                              style: text.titleMedium,
                            ),
                            Text(
                              [
                                tr(
                                  'Caduca el ${_moment(invitation.expiresAt)}',
                                  'Expires on ${_moment(invitation.expiresAt)}',
                                ),
                                if (invitation.createdByName case final name?)
                                  tr('La creó $name', 'Created by $name'),
                              ].join('. '),
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: manager.isInvitationBusy(invitation)
                            ? null
                            : () => _revoke(context, invitation),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.danger,
                        ),
                        child: Text(tr('Anular', 'Cancel')),
                      ),
                    ],
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _revoke(BuildContext context, Invitation invitation) async {
    if (await askFirst(
      context,
      title: tr('¿Anular la invitación?', 'Cancel the invitation?'),
      body: tr(
        'Su enlace dejará de servir. Si hace falta, puedes crear otra.',
        'Its link will stop working. You can create another one if needed.',
      ),
      yes: tr('Anular invitación', 'Cancel invitation'),
      danger: true,
    )) {
      await manager.revokeInvitation(invitation);
    }
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({
    super.key,
    required this.person,
    required this.manager,
    required this.device,
  });

  final StaffEntry person;
  final ManagerController manager;
  final Device device;

  Future<void> _giveQr(BuildContext context) async {
    if (person.access == PhoneAccess.none ||
        await askFirst(
          context,
          title: tr(
            '¿Dar otro QR a ${person.name}?',
            'Give ${person.name} another QR code?',
          ),
          body: person.access == PhoneAccess.active
              ? tr(
                  'El móvil que usa ahora dejará de funcionar en este momento.',
                  'The phone they use now will stop working immediately.',
                )
              : tr(
                  'El QR que le diste, y que aún no ha usado, dejará de servir.',
                  'The QR code you gave them, still unused, will stop working.',
                ),
          yes: tr('Dar otro QR', 'Give another QR code'),
          danger: true,
        )) {
      if (context.mounted) showStaffQr(context, manager, device, person);
    }
  }

  Future<void> _deactivate(BuildContext context) async {
    final pending = manager.invitations.data?.length ?? 0;
    if (await askFirst(
      context,
      title: tr('¿Desactivar a ${person.name}?', 'Deactivate ${person.name}?'),
      body: [
        if (person.access == null)
          tr(
            'Dejará de tener acceso a este bar en este momento. Su cuenta y sus '
                'otros bares no cambian, y puedes reactivarlo cuando quieras.',
            'They will lose access to this venue immediately. Their account and their other venues do not change, and you can reactivate them whenever you like.',
          )
        else
          tr(
            'Su móvil dejará de tener acceso en este momento. Puedes reactivarlo '
                'cuando quieras, y tendrás que darle otro QR.',
            'Their phone will lose access immediately. You can reactivate them whenever you like, and you will have to give them another QR code.',
          ),
        if (person.onShiftSince != null)
          tr(
            'Está en turno: su turno terminará'
                '${person.claimedTasks > 0 ? ' y sus avisos sin terminar volverán a estar por aceptar' : ''}.',
            'They are on shift: their shift will end${person.claimedTasks > 0 ? ' and their unfinished alerts will be waiting to be accepted again' : ''}.',
          ),
        // They could come back in with a link they were given.
        if (pending > 0 && person.access == null)
          tr(
            'Hay ${pending == 1 ? '1 invitación pendiente' : '$pending invitaciones pendientes'}. '
                'Si tiene alguno de esos enlaces, podría volver a entrar: '
                'anúlalo también.',
            'There ${pending == 1 ? 'is 1 pending invitation' : 'are $pending pending invitations'}. If they have one of those links, they could get back in: cancel it too.',
          ),
      ].join('\n\n'),
      yes: tr('Desactivar', 'Deactivate'),
      danger: true,
    )) {
      await manager.updateStaff(person, isActive: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final since = person.onShiftSince;
    final name = person.name;
    final busy = manager.isStaffBusy(person);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      '${name ?? 'Cuenta borrada'}${person.isMe ? ' (tú)' : ''}',
                      '${name ?? 'Deleted account'}${person.isMe ? ' (you)' : ''}',
                    ),
                    style: text.titleMedium?.copyWith(
                      color: person.isActive ? null : AppColors.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 16,
                    runSpacing: 2,
                    children: [
                      Tag(
                        icon: roleIcon(person.role),
                        label: person.role.label,
                        color: AppColors.inkSoft,
                      ),
                      if (!person.isActive)
                        Tag(
                          icon: Icons.block,
                          label: tr('Sin acceso', 'No access'),
                          color: AppColors.danger,
                        )
                      else ...[
                        if (person.access == PhoneAccess.none)
                          Tag(
                            icon: Icons.qr_code_2,
                            label: tr('Falta darle un QR', 'Needs a QR code'),
                            color: AppColors.waiting,
                          )
                        else if (person.access == PhoneAccess.pending)
                          Tag(
                            icon: Icons.qr_code_2,
                            label: tr('QR sin usar', 'QR code not used yet'),
                            color: AppColors.info,
                          ),
                        if (since != null)
                          Tag(
                            icon: Icons.schedule,
                            label: tr(
                              'En turno desde las ${formatTime(since)}',
                              'On shift since ${formatTime(since)}',
                            ),
                            color: AppColors.success,
                          ),
                      ],
                      if (person.claimedTasks > 0)
                        Tag(
                          icon: Icons.notifications_none,
                          label: person.claimedTasks == 1
                              ? tr('1 aviso aceptado', '1 accepted alert')
                              : tr(
                                  '${person.claimedTasks} avisos aceptados',
                                  '${person.claimedTasks} accepted alerts',
                                ),
                          color: AppColors.info,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Nobody can use a deleted account again. Leaving is in one's own account.
          if (name != null)
            MoreMenu(
              of: name,
              enabled: !busy,
              actions: [
                if (person.isActive && person.access != null)
                  (
                    icon: Icons.qr_code_2,
                    label: person.access == PhoneAccess.active
                        ? tr('Cambiar de móvil', 'Change phone')
                        : tr('Dar un QR', 'Give a QR code'),
                    danger: false,
                    run: () => _giveQr(context),
                  ),
                if (person.isActive)
                  (
                    icon: Icons.swap_horiz,
                    label: tr('Cambiar puesto', 'Change role'),
                    danger: false,
                    run: () => showDialog<void>(
                      context: context,
                      builder: (_) =>
                          _RoleDialog(person: person, manager: manager),
                    ),
                  ),
                if (!person.isActive)
                  (
                    icon: Icons.how_to_reg_outlined,
                    label: tr('Reactivar', 'Reactivate'),
                    danger: false,
                    run: () => manager.updateStaff(person, isActive: true),
                  )
                else if (!person.isMe)
                  (
                    icon: Icons.block,
                    label: tr('Desactivar', 'Deactivate'),
                    danger: true,
                    run: () => _deactivate(context),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RoleDialog extends StatefulWidget {
  const _RoleDialog({required this.person, required this.manager});

  final StaffEntry person;
  final ManagerController manager;

  @override
  State<_RoleDialog> createState() => _RoleDialogState();
}

class _RoleDialogState extends State<_RoleDialog> {
  late StaffRole _role = widget.person.role;

  @override
  Widget build(BuildContext context) {
    final person = widget.person;
    final losesPanel =
        person.isMe && person.role == StaffRole.manager && _role != person.role;
    return AlertDialog(
      scrollable: true,
      actionsOverflowButtonSpacing: 8,
      insetPadding: const EdgeInsets.all(16),
      title: Text(tr('Puesto de ${person.name}', 'Role of ${person.name}')),
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RoleChoice(
              value: _role,
              withManager: person.access == null,
              onChanged: (role) => setState(() => _role = role),
            ),
            if (person.access != null)
              Text(
                tr(
                  'Para que sea encargado o encargada necesita una cuenta con '
                      'correo: envíale una invitación.',
                  'To become a manager they need an account with an email address: send them an invitation.',
                ),
              ),
            if (losesPanel)
              Notice(
                tone: Tone.waiting,
                icon: Icons.warning_amber,
                title: tr(
                  'Dejarás de administrar este bar',
                  'You will no longer manage this venue',
                ),
                body: tr(
                  'Para recuperarlo, tendrá que dártelo otra persona.',
                  'To get it back, someone else will have to give it to you.',
                ),
              )
            else if (_role == StaffRole.station && person.onShiftSince != null)
              Text(
                tr(
                  'Su turno terminará y sus avisos sin terminar volverán a estar '
                      'por aceptar.',
                  'Their shift will end and their unfinished alerts will be waiting to be accepted again.',
                ),
              ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Volver', 'Back')),
        ),
        FilledButton(
          onPressed: _role == person.role
              ? null
              : () {
                  Navigator.pop(context);
                  widget.manager.updateStaff(person, role: _role);
                },
          style: losesPanel ? dangerButton : null,
          child: Text(tr('Cambiar puesto', 'Change role')),
        ),
      ],
    );
  }
}

/// Chooses the role, and then shows the link the only time it is known.
class _InviteDialog extends StatefulWidget {
  const _InviteDialog({required this.manager, required this.device});

  final ManagerController manager;
  final Device device;

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  StaffRole _role = StaffRole.waiter;
  bool _sending = false;
  bool _copied = false;
  bool _copyFailed = false;
  bool _shared = false;
  Exception? _problem;
  NewInvitation? _invitation;

  Future<void> _create() async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _problem = null;
    });
    try {
      _invitation = await widget.manager.invite(_role);
    } on Exception catch (error) {
      _problem = error;
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _copy(String link) async {
    try {
      await Clipboard.setData(ClipboardData(text: link));
    } catch (_) {
      if (mounted) setState(() => _copyFailed = true);
      return;
    }
    if (mounted) {
      setState(() {
        _copied = true;
        _copyFailed = false;
      });
    }
  }

  /// Closing it is losing the link.
  Future<void> _close() async {
    if (!_copied &&
        !_shared &&
        !await askFirst(
          context,
          title: tr(
            '¿Cerrar sin copiar el enlace?',
            'Close without copying the link?',
          ),
          body: tr(
            'No podrás volver a verlo. Si aún no lo has enviado, tendrás que '
                'anular esta invitación y crear otra.',
            'You will not be able to see it again. If you have not sent it yet, you will have to cancel this invitation and create another one.',
          ),
          yes: tr('Cerrar', 'Close'),
          danger: true,
        )) {
      return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final invitation = _invitation;
    return PopScope(
      canPop: !_sending && (invitation == null || _copied || _shared),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_sending) _close();
      },
      child: AlertDialog(
        scrollable: true,
        actionsOverflowButtonSpacing: 8,
        insetPadding: const EdgeInsets.all(16),
        title: Text(
          invitation == null
              ? tr('Invitar a alguien', 'Invite someone')
              : tr('Envía este enlace', 'Send this link'),
        ),
        content: SizedBox(
          width: 460,
          child: invitation == null ? _choice() : _link(context, invitation),
        ),
        actions: invitation == null
            ? [
                OutlinedButton(
                  onPressed: _sending ? null : () => Navigator.pop(context),
                  child: Text(tr('Volver', 'Back')),
                ),
                FilledButton(
                  onPressed: _sending ? null : _create,
                  child: Text(
                    _sending
                        ? tr('Creando…', 'Creating…')
                        : tr('Crear enlace', 'Create link'),
                  ),
                ),
              ]
            : [
                OutlinedButton(
                  onPressed: _close,
                  child: Text(tr('Hecho', 'Done')),
                ),
              ],
      ),
    );
  }

  Widget _choice() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        tr(
          'Para quien tiene correo: con el enlace se crea su propia cuenta. '
              '¿Qué puesto tendrá?',
          'For people with an email address: they create their own account with the link. What role will they have?',
        ),
      ),
      const SizedBox(height: 12),
      RoleChoice(
        value: _role,
        onChanged: _sending ? null : (role) => setState(() => _role = role),
      ),
      if (_problem case final problem?)
        if (problem is ApiUnavailable)
          Notice(
            tone: Tone.waiting,
            icon: Icons.cloud_off,
            title: tr(
              'No hemos recibido el enlace',
              'We did not receive the link',
            ),
            body: tr(
              'Inténtalo otra vez. Si aparece alguna de más en las '
                  'invitaciones pendientes, puedes anularla.',
              'Try again. If an extra one appears among the pending invitations, you can cancel it.',
            ),
          )
        else
          ManagerProblem(problem),
    ],
  );

  Widget _link(BuildContext context, NewInvitation invitation) {
    final text = Theme.of(context).textTheme;
    final link = invitationLink(invitation.token, widget.device);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr(
            'Puesto: ${invitation.role.label}. Sirve para una sola persona, hasta '
                'el ${_moment(invitation.expiresAt)}.',
            'Role: ${invitation.role.label}. It works for one person only, until ${_moment(invitation.expiresAt)}.',
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(AppSizes.radius),
            border: Border.all(color: AppColors.outline),
          ),
          child: SelectableText(link, style: text.bodyMedium),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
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
                onPressed: () {
                  widget.device.share(link);
                  setState(() => _shared = true);
                },
                icon: const Icon(Icons.share_outlined),
                label: Text(tr('Compartir', 'Share')),
              ),
          ],
        ),
        if (_copyFailed)
          FieldError(
            tr(
              'No se ha podido copiar. Selecciona el enlace y cópialo a mano.',
              'It could not be copied. Select the link and copy it by hand.',
            ),
          ),
        const SizedBox(height: 14),
        Notice(
          tone: Tone.info,
          icon: Icons.visibility_off_outlined,
          title: tr('No volveremos a mostrarlo', 'We will not show it again'),
          body: tr(
            'Envíalo solo a esa persona: quien lo abra primero se queda con '
                'el puesto.',
            'Send it only to that person: whoever opens it first gets the role.',
          ),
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
      ],
    );
  }
}
