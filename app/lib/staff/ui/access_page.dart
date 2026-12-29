import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/language.dart';
import '../../shared/widgets.dart';
import '../device.dart';
import '../entry.dart';
import '../models.dart';
import 'entry_parts.dart';
import 'invitation_page.dart';
import 'push_view.dart';

/// A code for somebody without an account. It works once, so it is not used until
/// the person says so.
class AccessPage extends StatefulWidget {
  const AccessPage({super.key, required this.entry});

  final Entry entry;

  @override
  State<AccessPage> createState() => _AccessPageState();
}

class _AccessPageState extends State<AccessPage> {
  AccessInfo? _info;
  Exception? _problem;
  bool _busy = false;

  Entry get _entry => widget.entry;

  @override
  void initState() {
    super.initState();
    _lookUp();
  }

  Future<void> _lookUp() => _run(() async {
    final info = await _entry.lookUpAccess();
    if (mounted) setState(() => _info = info);
  });

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      await action();
    } on Exception catch (error) {
      _problem = error;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final info = _info;
    if (problem is ApiError) {
      return EntryScaffold(
        title: tr('Este QR no sirve', 'This QR code does not work'),
        subtitle: tr(
          'Puede que haya caducado o que ya se haya usado. Pide otro a tu '
              'encargado o encargada.',
          'It may have expired or have been used already. Ask your manager for another one.',
        ),
        children: [
          FilledButton(
            onPressed: _entry.dismissAccess,
            child: Text(
              tr('Continuar sin el QR', 'Continue without the QR code'),
            ),
          ),
        ],
      );
    }
    if (info == null) {
      return Scaffold(
        body: SafeArea(
          child: problem is ApiUnavailable
              ? MessageScreen(
                  icon: Icons.wifi_off,
                  title: tr(
                    'No podemos comprobar el QR',
                    'We cannot check the QR code',
                  ),
                  body: unavailableNotice(problem).body.shown,
                  action: FilledButton(
                    onPressed: _busy ? null : _lookUp,
                    child: Text(tr('Reintentar', 'Try again')),
                  ),
                )
              : MessageScreen(
                  icon: Icons.hourglass_top,
                  busy: true,
                  title: tr('Comprobando el QR…', 'Checking the QR code…'),
                  body: tr('Un momento.', 'One moment.'),
                ),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final previous = _entry.session.account?.name;
    return EntryScaffold(
      title: tr('Hola, ${info.name}', 'Hello, ${info.name}'),
      subtitle: tr(
        'Vas a entrar en ${info.merchantName}.',
        'You are about to join ${info.merchantName}.',
      ),
      notice: problem is ApiUnavailable ? unavailableNotice(problem) : null,
      children: [
        Text(
          tr('Tu puesto: ${info.role.label}', 'Your role: ${info.role.label}'),
          style: text.titleMedium,
        ),
        const SizedBox(height: 2),
        Text(roleSummary(info.role), style: text.bodyMedium),
        const SizedBox(height: 14),
        Text(
          tr(
            'Este móvil te recordará: no necesitas correo ni contraseña. Si no eres '
                '${info.name}, no sigas.',
            'This phone will remember you: you need no email address or password. If you are not ${info.name}, do not continue.',
          ),
        ),
        if (previous != null) ...[
          const SizedBox(height: 14),
          Notice(
            tone: Tone.waiting,
            icon: Icons.logout,
            title: tr(
              'Se cerrará la sesión de $previous',
              '$previous will be signed out',
            ),
            body: tr(
              'Es la que está abierta ahora en este dispositivo.',
              'That is who is signed in on this device now.',
            ),
          ),
        ],
        if (info.hasAlerts &&
            info.role != StaffRole.station &&
            _entry.device.pushSupport == PushSupport.needsInstall) ...[
          const SizedBox(height: 14),
          InstallFirst(
            link: '${_entry.device.webAddress}/enter#${_entry.code}',
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : () => _run(_entry.useAccess),
          child: Text(
            _busy
                ? tr('Entrando…', 'Signing in…')
                : tr('Entrar como ${info.name}', 'Sign in as ${info.name}'),
          ),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : _entry.dismissAccess,
          child: Text(tr('Ahora no', 'Not now')),
        ),
      ],
    );
  }
}
