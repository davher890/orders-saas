import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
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
        title: 'Este QR no sirve',
        subtitle:
            'Puede que haya caducado o que ya se haya usado. Pide otro a tu '
            'encargado o encargada.',
        children: [
          FilledButton(
            onPressed: _entry.dismissAccess,
            child: const Text('Continuar sin el QR'),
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
                  title: 'No podemos comprobar el QR',
                  body: unavailableNotice(problem).body,
                  action: FilledButton(
                    onPressed: _busy ? null : _lookUp,
                    child: const Text('Reintentar'),
                  ),
                )
              : const MessageScreen(
                  icon: Icons.hourglass_top,
                  busy: true,
                  title: 'Comprobando el QR…',
                  body: 'Un momento.',
                ),
        ),
      );
    }
    final text = Theme.of(context).textTheme;
    final previous = _entry.session.account?.name;
    return EntryScaffold(
      title: 'Hola, ${info.name}',
      subtitle: 'Vas a entrar en ${info.merchantName}.',
      notice: problem is ApiUnavailable ? unavailableNotice(problem) : null,
      children: [
        Text('Tu puesto: ${info.role.label}', style: text.titleMedium),
        const SizedBox(height: 2),
        Text(roleSummary(info.role), style: text.bodyMedium),
        const SizedBox(height: 14),
        Text(
          'Este móvil te recordará: no necesitas correo ni contraseña. Si no eres '
          '${info.name}, no sigas.',
        ),
        if (previous != null) ...[
          const SizedBox(height: 14),
          Notice(
            tone: Tone.waiting,
            icon: Icons.logout,
            title: 'Se cerrará la sesión de $previous',
            body: 'Es la que está abierta ahora en este dispositivo.',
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
          child: Text(_busy ? 'Entrando…' : 'Entrar como ${info.name}'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : _entry.dismissAccess,
          child: const Text('Ahora no'),
        ),
      ],
    );
  }
}
