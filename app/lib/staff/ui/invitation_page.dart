import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../entry.dart';
import '../models.dart';
import 'entry_parts.dart';
import 'sign_in_page.dart';
import 'sign_up_page.dart';

/// What a role can do, in one line.
String roleSummary(StaffRole role) => switch (role) {
  StaffRole.manager =>
    'Hace todo lo de un camarero y administra mesas, carta y personal.',
  StaffRole.waiter =>
    'Atiende los avisos, confirma y cierra mesas, y prepara la barra.',
  StaffRole.station =>
    'Para la tablet de cocina o de barra: ve lo que hay que preparar.',
};

/// A link to join a venue. Whoever has no account makes one here, without losing it.
class InvitationPage extends StatefulWidget {
  const InvitationPage({super.key, required this.entry});

  final Entry entry;

  @override
  State<InvitationPage> createState() => _InvitationPageState();
}

class _InvitationPageState extends State<InvitationPage> {
  InvitationInfo? _info;
  Exception? _problem;
  bool _busy = false;
  bool _alreadyMember = false;

  /// Most people who are invited have no account yet.
  bool _hasAccount = false;

  Entry get _entry => widget.entry;

  @override
  void initState() {
    super.initState();
    _lookUp();
  }

  Future<void> _lookUp() => _run(() async {
    final info = await _entry.lookUpInvitation();
    if (mounted) setState(() => _info = info);
  });

  Future<void> _accept() => _run(_entry.acceptInvitation);

  Future<void> _goIn() => _run(() => _entry.enterInvited(_info!.merchantName));

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await action();
    } on ApiError catch (error) {
      if (error.code == 'already_member') {
        _alreadyMember = true;
      } else if (error.code != 'session_expired') {
        _problem = error;
      }
    } on ApiUnavailable catch (error) {
      _problem = error;
    }
    if (mounted) setState(() => _busy = false);
  }

  static const _unusable = {'invitation_not_found', 'invitation_invalid'};

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final info = _info;
    if (problem is ApiError && _unusable.contains(problem.code)) {
      return EntryScaffold(
        title: 'Esta invitación no sirve',
        subtitle:
            'Puede que haya caducado, que ya se haya usado o que el enlace esté '
            'incompleto. Pide otro a quien te lo envió.',
        children: [
          FilledButton(
            onPressed: _entry.dismissInvitation,
            child: const Text('Continuar sin invitación'),
          ),
        ],
      );
    }
    if (info == null) {
      return Scaffold(
        body: SafeArea(
          child: switch (problem) {
            null => const MessageScreen(
              icon: Icons.hourglass_top,
              busy: true,
              title: 'Abriendo la invitación…',
              body: 'Un momento.',
            ),
            _ => MessageScreen(
              icon: Icons.wifi_off,
              title: 'No podemos abrir la invitación',
              body: _noticeOf(problem).body,
              action: FilledButton(
                onPressed: _busy ? null : _lookUp,
                child: const Text('Reintentar'),
              ),
            ),
          },
        ),
      );
    }

    // Whoever came in with a code needs an account of their own for this.
    final account = _entry.session.hasNoAccount ? null : _entry.session.account;
    final text = Theme.of(context).textTheme;
    return EntryScaffold(
      title: _alreadyMember
          ? 'Ya trabajas en ${info.merchantName}'
          : 'Te invitan a ${info.merchantName}',
      notice: problem == null ? null : _noticeOf(problem),
      children: [
        if (!_alreadyMember) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.paper,
              borderRadius: BorderRadius.circular(AppSizes.radius),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Tu puesto: ${info.role.label}', style: text.titleMedium),
                const SizedBox(height: 2),
                Text(roleSummary(info.role), style: text.bodyMedium),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
        if (account != null) ...[
          FilledButton(
            onPressed: _busy
                ? null
                : _alreadyMember
                ? _goIn
                : _accept,
            child: Text(
              _busy
                  ? 'Entrando…'
                  : _alreadyMember
                  ? 'Entrar'
                  : 'Aceptar y entrar',
            ),
          ),
          const SizedBox(height: 16),
          OtherWay(
            question: 'Has entrado como ${account.name}.',
            action: 'Usar otra cuenta',
            onPressed: _entry.session.signOut,
          ),
          TextButton(
            onPressed: _busy ? null : _entry.dismissInvitation,
            child: const Text('Ahora no'),
          ),
        ] else ...[
          Heading(
            _hasAccount ? 'Entra para aceptarla' : 'Crea tu cuenta',
            style: text.titleLarge,
          ),
          const SizedBox(height: 14),
          if (_hasAccount) ...[
            SignInForm(entry: _entry),
            const SizedBox(height: 20),
            OtherWay(
              question: '¿Es tu primera vez?',
              action: 'Crear cuenta',
              onPressed: () => setState(() => _hasAccount = false),
            ),
          ] else
            SignUpForm(
              entry: _entry,
              onSignIn: () => setState(() => _hasAccount = true),
            ),
        ],
      ],
    );
  }

  static EntryNotice _noticeOf(Exception problem) => problem is ApiUnavailable
      ? unavailableNotice(problem)
      : (
          tone: Tone.danger,
          icon: Icons.error_outline,
          title: 'No se ha podido aceptar',
          body: 'Inténtalo otra vez en un momento.',
        );
}
