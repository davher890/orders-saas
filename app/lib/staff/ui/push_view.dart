import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../models.dart';
import '../push_alerts.dart';
import '../staff_controller.dart';
import 'parts.dart';

const _title = 'Recibe los avisos con el móvil bloqueado';

/// How they are on this phone, in a word.
String pushStateLabel(PushState state) => switch (state) {
  PushState.on => 'activados',
  PushState.pending => 'sin comprobar',
  PushState.blocked => 'bloqueados',
  PushState.off || PushState.needsInstall || PushState.hidden => 'desactivados',
};

/// Offers the alerts among the tasks. It can be closed: they are also in the account.
class PushCard extends StatelessWidget {
  const PushCard({super.key, required this.controller});

  final StaffController controller;

  PushAlerts get _push => controller.push!;

  Future<void> _enable(BuildContext context) async {
    // This card goes away once they are on.
    final navigator = Navigator.of(context);
    await _push.enable();
    if (navigator.mounted && _push.state == PushState.on) {
      await showPushDialog(navigator.context, controller);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final state = _push.state;
    final (String title, String? body) = switch (state) {
      PushState.needsInstall => (
        _title,
        'En iPhone, antes hay que añadir Pedidos a la pantalla de inicio.',
      ),
      PushState.blocked => (
        'Los avisos están bloqueados',
        'Permítelos en este móvil para recibirlos con la pantalla apagada.',
      ),
      _ when controller.role == StaffRole.manager => (
        _title,
        'Fuera de turno, solo te llegan si nadie los acepta en 2 minutos.',
      ),
      _ => (_title, null),
    };
    final opensSteps =
        state == PushState.needsInstall || state == PushState.blocked;
    // Not filled: accepting a task goes first.
    final button = OutlinedButton(
      onPressed: opensSteps
          ? () => showPushDialog(context, controller)
          : _push.enabling
          ? null
          : () => _enable(context),
      child: Text(opensSteps ? 'Ver cómo' : _enableLabel(_push)),
    );
    final problem = _push.problem;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.selected,
        borderRadius: BorderRadius.circular(AppSizes.radius),
        border: Border.all(color: AppColors.line),
      ),
      // As low as possible: the tasks are what matters, and they are below.
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width =
              constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1);
          final inOneRow = width >= 560;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: inOneRow
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  if (width >= 330)
                    Padding(
                      padding: EdgeInsets.only(
                        left: 14,
                        top: inOneRow ? 0 : 12,
                      ),
                      child: const CircleAvatar(
                        radius: 18,
                        backgroundColor: AppColors.ink,
                        child: Icon(
                          Icons.notifications_active_outlined,
                          size: 22,
                          color: AppColors.gold,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Heading(title, style: text.titleMedium),
                          if (body != null) ...[
                            const SizedBox(height: 2),
                            Text(body, style: text.bodyMedium),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (inOneRow)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: button,
                    ),
                  IconButton(
                    onPressed: _push.enabling ? null : _push.closeCard,
                    tooltip: 'Ahora no',
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (problem != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: _Problem(problem, isIPhone: _push.isIPhone),
                ),
              if (!inOneRow)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                  child: SizedBox(width: double.infinity, child: button),
                ),
            ],
          );
        },
      ),
    );
  }
}

String _enableLabel(PushAlerts push) => push.enabling
    ? 'Activando…'
    : push.problem == null
    ? 'Activar avisos'
    : 'Reintentar';

class _Problem extends StatelessWidget {
  const _Problem(this.problem, {required this.isIPhone});

  final PushProblem problem;
  final bool isIPhone;

  @override
  Widget build(BuildContext context) {
    final (icon, body) = switch (problem) {
      PushProblem.offline => (
        Icons.wifi_off,
        'Sin conexión. Comprueba el wifi o los datos y vuelve a intentarlo.',
      ),
      PushProblem.server => (
        Icons.cloud_off,
        'El servidor no responde. Inténtalo otra vez en un momento.',
      ),
      PushProblem.unsupported => (
        Icons.error_outline,
        'Este navegador no sirve para recibir avisos. Prueba con Chrome.',
      ),
      PushProblem.failed when isIPhone => (
        Icons.error_outline,
        'El iPhone no lo ha permitido. Comprueba la conexión y vuelve a '
            'intentarlo.',
      ),
      PushProblem.failed => (
        Icons.error_outline,
        'El navegador no lo ha permitido. Comprueba la conexión o prueba con '
            'Chrome.',
      ),
    };
    return Notice(
      tone: Tone.waiting,
      icon: icon,
      title: 'No se han podido activar',
      body: body,
    );
  }
}

Future<void> showPushDialog(BuildContext context, StaffController controller) {
  controller.push!.dropTest();
  return showDialog<void>(
    context: context,
    builder: (_) => _PushDialog(controller: controller),
  );
}

/// How the alerts are on this phone, and all that can be done with them.
class _PushDialog extends StatelessWidget {
  const _PushDialog({required this.controller});

  final StaffController controller;

  PushAlerts get _push => controller.push!;

  Future<void> _disable(BuildContext context) async {
    if (await askFirst(
      context,
      title: '¿Desactivar los avisos?',
      body: 'En este móvil solo sonarán con la aplicación abierta en la pantalla.',
      yes: 'Desactivar',
    )) {
      await _push.disable();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _push,
    builder: (context, _) {
      final state = _push.state;
      return AlertDialog(
        scrollable: true,
        actionsOverflowButtonSpacing: 8,
        insetPadding: const EdgeInsets.all(16),
        title: Text(switch (state) {
          PushState.blocked => 'Los avisos están bloqueados',
          _ => 'Avisos con el móvil bloqueado',
        }),
        content: SizedBox(
          width: 420,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: switch (state) {
              PushState.needsInstall => _install(),
              PushState.blocked => _blocked(),
              PushState.pending => _pending(),
              PushState.on => _on(context),
              PushState.off || PushState.hidden => _off(),
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(state == PushState.on ? 'Hecho' : 'Volver'),
          ),
          if (state == PushState.off || state == PushState.pending)
            FilledButton(
              onPressed: _push.enabling ? null : _push.enable,
              child: Text(
                state == PushState.pending && !_push.enabling
                    ? 'Reintentar'
                    : _enableLabel(_push),
              ),
            ),
          if (state == PushState.on)
            FilledButton(
              onPressed: _push.testing ? null : _push.test,
              child: Text(_push.testing ? 'Enviando…' : 'Probar aviso'),
            ),
        ],
      );
    },
  );

  List<Widget> _install() => [
    const Text('Un iPhone solo los permite desde la pantalla de inicio:'),
    const SizedBox(height: 16),
    Steps([
      ...addToHomeSteps,
      if (controller.session.hasNoAccount)
        'Pide otro enlace a tu encargado o encargada y cópialo sin abrirlo. En '
            'Pedidos, pulsa «Tengo una invitación» y pégalo.'
      else
        'Entra otra vez con tu correo: ahí no se guarda la sesión de Safari.',
      'Pulsa «Activar avisos».',
    ]),
    const SizedBox(height: 4),
    const _Small('Hace falta iOS 16.4 o posterior.'),
  ];

  List<Widget> _blocked() => [
    Text(
      _push.isIPhone
          ? 'Tu iPhone no deja que Pedidos te avise. Para permitirlo:'
          : 'El navegador no deja que Pedidos te avise. Para permitirlo:',
    ),
    const SizedBox(height: 16),
    Steps([
      if (_push.isIPhone) ...const [
        'Abre los Ajustes del iPhone y entra en «Notificaciones».',
        'Busca Pedidos y activa «Permitir notificaciones».',
      ] else ...const [
        'En Chrome, pulsa el icono que hay a la izquierda de la dirección.',
        'Entra en «Permisos» y permite «Notificaciones».',
      ],
      'Vuelve a esta pantalla.',
    ]),
    if (!_push.isIPhone) ...const [
      SizedBox(height: 4),
      _Small(
        '¿No lo ves? En los Ajustes de Android, entra en Aplicaciones, elige '
        'Chrome (o Pedidos, si lo abres desde su icono) y permite las '
        'notificaciones.',
      ),
    ],
  ];

  List<Widget> _off() => [
    const Text(
      'Este móvil sonará cuando haya algo por aceptar, aunque esté bloqueado o '
      'estés en otra aplicación.',
    ),
    const SizedBox(height: 14),
    ..._limits(),
    ..._problem(),
  ];

  List<Widget> _pending() => [
    Text(
      _push.syncing
          ? 'Comprobando este móvil…'
          : 'No hemos podido comprobar si este móvil recibe los avisos.',
    ),
    ..._problem(),
  ];

  List<Widget> _problem() => [
    if (_push.problem case final problem?) ...[
      const SizedBox(height: 16),
      _Problem(problem, isIPhone: _push.isIPhone),
    ],
  ];

  List<Widget> _on(BuildContext context) => [
    const Tag(
      icon: Icons.check_circle_outline,
      label: 'Activados en este móvil',
      color: AppColors.success,
    ),
    const SizedBox(height: 14),
    // In the same place, to be seen without scrolling.
    if (_push.testing)
      const Notice(
        tone: Tone.info,
        icon: Icons.lock_outline,
        busy: true,
        title: 'Bloquea el móvil ahora',
        body: 'El aviso sale a los 5 segundos.',
      )
    else if (_push.tested case final tested?)
      _TestResult(tested)
    else
      const Text(
        'Haz una prueba: pulsa «Probar aviso» y bloquea el móvil. El aviso sale '
        'a los 5 segundos.',
      ),
    const SizedBox(height: 14),
    ..._limits(),
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _disable(context),
        icon: const Icon(Icons.notifications_off_outlined),
        label: const Text('Desactivar en este móvil'),
      ),
    ),
  ];

  List<Widget> _limits() => [
    _Small(
      controller.role == StaffRole.manager
          ? 'En turno te llegan todos. Fuera de turno, solo los que nadie acepte '
                'en 2 minutos.'
          : 'Solo te llegan mientras estás en turno.',
    ),
    const SizedBox(height: 8),
    const _Small(
      'En silencio, en No molestar o en un modo de concentración, puede que no '
      'suenen.',
    ),
  ];
}

class _TestResult extends StatelessWidget {
  const _TestResult(this.result);

  final PushTest result;

  @override
  Widget build(BuildContext context) => switch (result) {
    PushTest.sent => const Notice(
      tone: Tone.success,
      icon: Icons.send_outlined,
      title: 'Aviso enviado',
      body:
          'Si no ha sonado, mira que el móvil no esté en silencio y que permita '
          'las notificaciones.',
    ),
    PushTest.unknown => const Notice(
      tone: Tone.info,
      icon: Icons.help_outline,
      title: '¿Te ha llegado el aviso?',
      body:
          'Si ha sonado, ya está. Si no, mira que el móvil no esté en silencio y '
          'que permita las notificaciones, y prueba otra vez.',
    ),
    PushTest.notSent => const Notice(
      tone: Tone.danger,
      icon: Icons.error_outline,
      title: 'El aviso no ha salido',
      body:
          'Prueba otra vez. Si sigue igual, desactiva los avisos y vuelve a '
          'activarlos.',
    ),
    PushTest.tooMany => const Notice(
      tone: Tone.waiting,
      icon: Icons.timer_outlined,
      title: 'Demasiadas pruebas seguidas',
      body: 'Espera un minuto antes de volver a probar.',
    ),
    PushTest.unavailable => const Notice(
      tone: Tone.waiting,
      icon: Icons.wifi_off,
      title: 'No se ha podido probar',
      body: 'Comprueba la conexión e inténtalo otra vez.',
    ),
  };
}

class _Small extends StatelessWidget {
  const _Small(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.bodySmall);
}

/// How to have the app on the Home Screen of an iPhone. In recent versions, the
/// button to share is inside a menu.
const addToHomeSteps = [
  'En Safari, pulsa Compartir: el cuadrado con una flecha hacia arriba. Si no lo '
      'ves, está en el menú de los tres puntos.',
  'Elige «Añadir a pantalla de inicio».',
  'Abre Pedidos desde su icono nuevo.',
];

/// What to do, in order.
class Steps extends StatelessWidget {
  const Steps(this.steps, {super.key});

  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        for (final (index, step) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    '${index + 1}.',
                    style: text.titleMedium?.copyWith(color: AppColors.accent),
                  ),
                ),
                Expanded(child: Text(step, style: text.bodyMedium)),
              ],
            ),
          ),
      ],
    );
  }
}

/// For somebody without an account on an iPhone, before using a [link] that works
/// once: if it is used in Safari, the app of the Home Screen needs another one.
class InstallFirst extends StatefulWidget {
  const InstallFirst({super.key, required this.link});

  final String link;

  @override
  State<InstallFirst> createState() => _InstallFirstState();
}

class _InstallFirstState extends State<InstallFirst> {
  bool _copied = false;
  bool _failed = false;

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.link));
      _copied = true;
      _failed = false;
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.selected,
        borderRadius: BorderRadius.circular(AppSizes.radius),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(
            '¿Quieres avisos con el iPhone bloqueado?',
            style: text.titleMedium,
          ),
          const SizedBox(height: 2),
          Text(
            'Antes de entrar, copia el enlace: sirve una sola vez.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: OutlinedButton.icon(
              onPressed: () => unawaited(_copy()),
              icon: Icon(_copied ? Icons.check : Icons.copy),
              label: Text(_copied ? 'Enlace copiado' : 'Copiar enlace'),
            ),
          ),
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'No se ha podido copiar.',
                style: text.bodyMedium?.copyWith(color: AppColors.danger),
              ),
            ),
          if (_copied) ...[
            const SizedBox(height: 14),
            const Steps([
              ...addToHomeSteps,
              'Pulsa «Tengo una invitación» y pega el enlace.',
            ]),
            // The main button of this page is right below.
            const _Small('Si entras aquí, el enlace deja de servir.'),
          ],
        ],
      ),
    );
  }
}
