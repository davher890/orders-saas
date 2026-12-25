import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/format.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../device.dart';
import '../../models.dart';
import '../../ui/edit_dialog.dart';
import '../../ui/invitation_page.dart';
import '../../ui/merchants_page.dart';
import '../../ui/parts.dart';
import '../days.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../manager_place.dart';
import '../table_qr.dart';
import 'manager_parts.dart';

/// `24 de diciembre a las 20:05`
String _moment(DateTime time) =>
    '${dayAndMonth(spainDay(time))} a las ${formatTime(time)}';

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
    title: 'Personal',
    back: (
      label: 'Gestión',
      go: () => manager.go(ManagerPlace.home),
      always: false,
    ),
    actions: [
      FilledButton.icon(
        onPressed: () => _invite(context),
        icon: const Icon(Icons.person_add_outlined),
        label: const Text('Invitar'),
      ),
    ],
    children: [
      LayoutBuilder(
        builder: (context, constraints) {
          final people = Loaded(
            loader: manager.staff,
            what: 'el personal',
            builder: _people,
          );
          final invitations = Loaded(
            loader: manager.invitations,
            what: 'las invitaciones',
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
        _PersonRow(key: ValueKey(person.id), person: person, manager: manager),
    ],
  );

  Widget _invitations(BuildContext context, List<Invitation> list) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading('Invitaciones pendientes', style: text.titleLarge),
        const SizedBox(height: 8),
        if (list.isEmpty)
          const Text(
            'Ninguna. Al invitar a alguien se crea un enlace para que entre '
            'con su propia cuenta.',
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
                                'Caduca el ${_moment(invitation.expiresAt)}',
                                if (invitation.createdByName case final name?)
                                  'La creó $name',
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
                        child: const Text('Anular'),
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
      title: '¿Anular la invitación?',
      body: 'Su enlace dejará de servir. Si hace falta, puedes crear otra.',
      yes: 'Anular invitación',
      danger: true,
    )) {
      await manager.revokeInvitation(invitation);
    }
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({super.key, required this.person, required this.manager});

  final StaffEntry person;
  final ManagerController manager;

  Future<void> _deactivate(BuildContext context) async {
    final pending = manager.invitations.data?.length ?? 0;
    if (await askFirst(
      context,
      title: '¿Desactivar a ${person.name}?',
      body: [
        'Dejará de tener acceso a este bar en este momento. Su cuenta y sus '
            'otros bares no cambian, y puedes reactivarlo cuando quieras.',
        if (person.onShiftSince != null)
          'Está en turno: su turno terminará'
              '${person.claimedTasks > 0 ? ' y sus avisos sin terminar volverán a estar por aceptar' : ''}.',
        // They could come back in with a link they were given.
        if (pending > 0)
          'Hay ${pending == 1 ? '1 invitación pendiente' : '$pending invitaciones pendientes'}. '
              'Si tiene alguno de esos enlaces, podría volver a entrar: '
              'anúlalo también.',
      ].join('\n\n'),
      yes: 'Desactivar',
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
                    '${name ?? 'Cuenta borrada'}${person.isMe ? ' (tú)' : ''}',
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
                        const Tag(
                          icon: Icons.block,
                          label: 'Sin acceso',
                          color: AppColors.danger,
                        )
                      else if (since != null)
                        Tag(
                          icon: Icons.schedule,
                          label: 'En turno desde las ${formatTime(since)}',
                          color: AppColors.success,
                        ),
                      if (person.claimedTasks > 0)
                        Tag(
                          icon: Icons.notifications_none,
                          label: person.claimedTasks == 1
                              ? '1 aviso aceptado'
                              : '${person.claimedTasks} avisos aceptados',
                          color: AppColors.accent,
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
                if (person.isActive)
                  (
                    icon: Icons.swap_horiz,
                    label: 'Cambiar puesto',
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
                    label: 'Reactivar',
                    danger: false,
                    run: () => manager.updateStaff(person, isActive: true),
                  )
                else if (!person.isMe)
                  (
                    icon: Icons.block,
                    label: 'Desactivar',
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

/// The three roles, with what each one can do.
class _RoleChoice extends StatelessWidget {
  const _RoleChoice({required this.value, required this.onChanged});

  final StaffRole value;
  final ValueChanged<StaffRole>? onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final role in const [
          StaffRole.waiter,
          StaffRole.station,
          StaffRole.manager,
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FocusRing(
              child: MergeSemantics(
                child: Semantics(
                  checked: role == value,
                  inMutuallyExclusiveGroup: true,
                  child: Material(
                    color: role == value
                        ? AppColors.accentSoft
                        : AppColors.paper,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSizes.radius),
                      side: BorderSide(
                        color: role == value
                            ? AppColors.accent
                            : AppColors.outline,
                        width: role == value ? 2 : 1.5,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onChanged == null ? null : () => onChanged!(role),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              role == value
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_off,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(role.label, style: text.titleMedium),
                                  Text(
                                    roleSummary(role),
                                    style: text.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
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
      title: Text('Puesto de ${person.name}'),
      content: SizedBox(
        width: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _RoleChoice(
              value: _role,
              onChanged: (role) => setState(() => _role = role),
            ),
            if (losesPanel)
              const Notice(
                tone: Tone.waiting,
                icon: Icons.warning_amber,
                title: 'Dejarás de administrar este bar',
                body: 'Para recuperarlo, tendrá que dártelo otra persona.',
              )
            else if (_role == StaffRole.station && person.onShiftSince != null)
              const Text(
                'Su turno terminará y sus avisos sin terminar volverán a estar '
                'por aceptar.',
              ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Volver'),
        ),
        FilledButton(
          onPressed: _role == person.role
              ? null
              : () {
                  Navigator.pop(context);
                  widget.manager.updateStaff(person, role: _role);
                },
          style: losesPanel ? dangerButton : null,
          child: const Text('Cambiar puesto'),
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
          title: '¿Cerrar sin copiar el enlace?',
          body:
              'No podrás volver a verlo. Si aún no lo has enviado, tendrás que '
              'anular esta invitación y crear otra.',
          yes: 'Cerrar',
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
          invitation == null ? 'Invitar a alguien' : 'Envía este enlace',
        ),
        content: SizedBox(
          width: 460,
          child: invitation == null ? _choice() : _link(context, invitation),
        ),
        actions: invitation == null
            ? [
                OutlinedButton(
                  onPressed: _sending ? null : () => Navigator.pop(context),
                  child: const Text('Volver'),
                ),
                FilledButton(
                  onPressed: _sending ? null : _create,
                  child: Text(_sending ? 'Creando…' : 'Crear enlace'),
                ),
              ]
            : [OutlinedButton(onPressed: _close, child: const Text('Hecho'))],
      ),
    );
  }

  Widget _choice() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('¿Qué puesto tendrá?'),
      const SizedBox(height: 12),
      _RoleChoice(
        value: _role,
        onChanged: _sending ? null : (role) => setState(() => _role = role),
      ),
      if (_problem case final problem?)
        if (problem is ApiUnavailable)
          const Notice(
            tone: Tone.waiting,
            icon: Icons.cloud_off,
            title: 'No hemos recibido el enlace',
            body:
                'Inténtalo otra vez. Si aparece alguna de más en las '
                'invitaciones pendientes, puedes anularla.',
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
          'Puesto: ${invitation.role.label}. Sirve para una sola persona, hasta '
          'el ${_moment(invitation.expiresAt)}.',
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
              label: Text(_copied ? 'Copiado' : 'Copiar enlace'),
            ),
            if (widget.device.canShare)
              OutlinedButton.icon(
                onPressed: () {
                  widget.device.share(link);
                  setState(() => _shared = true);
                },
                icon: const Icon(Icons.share_outlined),
                label: const Text('Compartir'),
              ),
          ],
        ),
        if (_copyFailed)
          const FieldError(
            'No se ha podido copiar. Selecciona el enlace y cópialo a mano.',
          ),
        const SizedBox(height: 14),
        const Notice(
          tone: Tone.info,
          icon: Icons.visibility_off_outlined,
          title: 'No volveremos a mostrarlo',
          body:
              'Envíalo solo a esa persona: quien lo abra primero se queda con '
              'el puesto.',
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
      ],
    );
  }
}
