import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../models.dart';
import '../push_alerts.dart';
import '../staff_controller.dart';
import 'parts.dart';

String get _title => tr(
  'Recibe los avisos con el móvil bloqueado',
  'Get alerts with the phone locked',
);

/// How they are on this phone, in a word.
String pushStateLabel(PushState state) => switch (state) {
  PushState.on => tr('activados', 'on'),
  PushState.pending => tr('sin comprobar', 'not checked'),
  PushState.blocked => tr('bloqueados', 'blocked'),
  PushState.off ||
  PushState.needsInstall ||
  PushState.hidden => tr('desactivados', 'off'),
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
        tr(
          'En iPhone, antes hay que añadir Pedidos a la pantalla de inicio.',
          'On an iPhone, you must first add Pedidos to the Home Screen.',
        ),
      ),
      PushState.blocked => (
        tr('Los avisos están bloqueados', 'Alerts are blocked'),
        tr(
          'Permítelos en este móvil para recibirlos con la pantalla apagada.',
          'Allow them on this phone to receive them with the screen off.',
        ),
      ),
      _ when controller.role == StaffRole.manager => (
        _title,
        tr(
          'Fuera de turno, solo te llegan si nadie los acepta en 2 minutos.',
          'Off shift, you only get those nobody accepts within 2 minutes.',
        ),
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
      child: Text(opensSteps ? tr('Ver cómo', 'See how') : _enableLabel(_push)),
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
                    tooltip: tr('Ahora no', 'Not now'),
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
    ? tr('Activando…', 'Turning on…')
    : push.problem == null
    ? tr('Activar avisos', 'Turn on alerts')
    : tr('Reintentar', 'Try again');

class _Problem extends StatelessWidget {
  const _Problem(this.problem, {required this.isIPhone});

  final PushProblem problem;
  final bool isIPhone;

  @override
  Widget build(BuildContext context) {
    final (icon, body) = switch (problem) {
      PushProblem.offline => (
        Icons.wifi_off,
        tr(
          'Sin conexión. Comprueba el wifi o los datos y vuelve a intentarlo.',
          'No connection. Check the wifi or the mobile data and try again.',
        ),
      ),
      PushProblem.server => (
        Icons.cloud_off,
        tr(
          'El servidor no responde. Inténtalo otra vez en un momento.',
          'The server is not answering. Try again in a moment.',
        ),
      ),
      PushProblem.unsupported => (
        Icons.error_outline,
        tr(
          'Este navegador no sirve para recibir avisos. Prueba con Chrome.',
          'This browser cannot receive alerts. Try Chrome.',
        ),
      ),
      PushProblem.failed when isIPhone => (
        Icons.error_outline,
        tr(
          'El iPhone no lo ha permitido. Comprueba la conexión y vuelve a '
              'intentarlo.',
          'The iPhone did not allow it. Check the connection and try again.',
        ),
      ),
      PushProblem.failed => (
        Icons.error_outline,
        tr(
          'El navegador no lo ha permitido. Comprueba la conexión o prueba con '
              'Chrome.',
          'The browser did not allow it. Check the connection or try Chrome.',
        ),
      ),
    };
    return Notice(
      tone: Tone.waiting,
      icon: icon,
      title: tr('No se han podido activar', 'They could not be turned on'),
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
      title: tr('¿Desactivar los avisos?', 'Turn off the alerts?'),
      body: tr(
        'En este móvil solo sonarán con la aplicación abierta en la pantalla.',
        'On this phone they will only sound with the app open on the screen.',
      ),
      yes: tr('Desactivar', 'Turn off'),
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
          PushState.blocked => tr(
            'Los avisos están bloqueados',
            'Alerts are blocked',
          ),
          _ => tr(
            'Avisos con el móvil bloqueado',
            'Alerts with the phone locked',
          ),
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
            child: Text(
              state == PushState.on
                  ? tr('Hecho', 'Done')
                  : tr('Volver', 'Back'),
            ),
          ),
          if (state == PushState.off || state == PushState.pending)
            FilledButton(
              onPressed: _push.enabling ? null : _push.enable,
              child: Text(
                state == PushState.pending && !_push.enabling
                    ? tr('Reintentar', 'Try again')
                    : _enableLabel(_push),
              ),
            ),
          if (state == PushState.on)
            FilledButton(
              onPressed: _push.testing ? null : _push.test,
              child: Text(
                _push.testing
                    ? tr('Enviando…', 'Sending…')
                    : tr('Probar aviso', 'Test alert'),
              ),
            ),
        ],
      );
    },
  );

  List<Widget> _install() => [
    Text(
      tr(
        'Un iPhone solo los permite desde la pantalla de inicio:',
        'An iPhone only allows them from the Home Screen:',
      ),
    ),
    const SizedBox(height: 16),
    Steps([
      ...addToHomeSteps,
      if (controller.session.hasNoAccount)
        tr(
          'Pide otro enlace a tu encargado o encargada y cópialo sin abrirlo. En '
              'Pedidos, pulsa «Tengo una invitación» y pégalo.',
          'Ask your manager for another link and copy it without opening it. In Pedidos, tap “I have an invitation” and paste it.',
        )
      else
        tr(
          'Entra otra vez con tu correo: ahí no se guarda la sesión de Safari.',
          'Sign in again with your email: the Safari session is not kept there.',
        ),
      tr('Pulsa «Activar avisos».', 'Tap “Turn on alerts”.'),
    ]),
    const SizedBox(height: 4),
    _Small(
      tr('Hace falta iOS 16.4 o posterior.', 'iOS 16.4 or later is needed.'),
    ),
  ];

  List<Widget> _blocked() => [
    Text(
      _push.isIPhone
          ? tr(
              'Tu iPhone no deja que Pedidos te avise. Para permitirlo:',
              'Your iPhone does not let Pedidos alert you. To allow it:',
            )
          : tr(
              'El navegador no deja que Pedidos te avise. Para permitirlo:',
              'The browser does not let Pedidos alert you. To allow it:',
            ),
    ),
    const SizedBox(height: 16),
    Steps([
      if (_push.isIPhone) ...[
        tr(
          'Abre los Ajustes del iPhone y entra en «Notificaciones».',
          'Open the iPhone Settings and go to “Notifications”.',
        ),
        tr(
          'Busca Pedidos y activa «Permitir notificaciones».',
          'Find Pedidos and turn on “Allow Notifications”.',
        ),
      ] else ...[
        tr(
          'En Chrome, pulsa el icono que hay a la izquierda de la dirección.',
          'In Chrome, tap the icon to the left of the address.',
        ),
        tr(
          'Entra en «Permisos» y permite «Notificaciones».',
          'Go to “Permissions” and allow “Notifications”.',
        ),
      ],
      tr('Vuelve a esta pantalla.', 'Come back to this screen.'),
    ]),
    if (!_push.isIPhone) ...[
      SizedBox(height: 4),
      _Small(
        tr(
          '¿No lo ves? En los Ajustes de Android, entra en Aplicaciones, elige '
              'Chrome (o Pedidos, si lo abres desde su icono) y permite las '
              'notificaciones.',
          'Cannot see it? In the Android Settings, go to Apps, choose Chrome (or Pedidos, if you open it from its icon) and allow notifications.',
        ),
      ),
    ],
  ];

  List<Widget> _off() => [
    Text(
      tr(
        'Este móvil sonará cuando haya algo por aceptar, aunque esté bloqueado o '
            'estés en otra aplicación.',
        'This phone will sound when there is something to accept, even if it is locked or you are in another app.',
      ),
    ),
    const SizedBox(height: 14),
    ..._limits(),
    ..._problem(),
  ];

  List<Widget> _pending() => [
    Text(
      _push.syncing
          ? tr('Comprobando este móvil…', 'Checking this phone…')
          : tr(
              'No hemos podido comprobar si este móvil recibe los avisos.',
              'We could not check whether this phone receives the alerts.',
            ),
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
    Tag(
      icon: Icons.check_circle_outline,
      label: tr('Activados en este móvil', 'On for this phone'),
      color: AppColors.success,
    ),
    const SizedBox(height: 14),
    // In the same place, to be seen without scrolling.
    if (_push.testing)
      Notice(
        tone: Tone.info,
        icon: Icons.lock_outline,
        busy: true,
        title: tr('Bloquea el móvil ahora', 'Lock the phone now'),
        body: tr(
          'El aviso sale a los 5 segundos.',
          'The alert is sent after 5 seconds.',
        ),
      )
    else if (_push.tested case final tested?)
      _TestResult(tested)
    else
      Text(
        tr(
          'Haz una prueba: pulsa «Probar aviso» y bloquea el móvil. El aviso sale '
              'a los 5 segundos.',
          'Try it out: tap “Test alert” and lock the phone. The alert is sent after 5 seconds.',
        ),
      ),
    const SizedBox(height: 14),
    ..._limits(),
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => _disable(context),
        icon: const Icon(Icons.notifications_off_outlined),
        label: Text(tr('Desactivar en este móvil', 'Turn off on this phone')),
      ),
    ),
  ];

  List<Widget> _limits() => [
    _Small(
      controller.role == StaffRole.manager
          ? tr(
              'En turno te llegan todos. Fuera de turno, solo los que nadie acepte '
                  'en 2 minutos.',
              'On shift you get all of them. Off shift, only those nobody accepts within 2 minutes.',
            )
          : tr(
              'Solo te llegan mientras estás en turno.',
              'You only get them while you are on shift.',
            ),
    ),
    const SizedBox(height: 8),
    _Small(
      tr(
        'En silencio, en No molestar o en un modo de concentración, puede que no '
            'suenen.',
        'On silent, in Do Not Disturb or in a Focus mode, they may not sound.',
      ),
    ),
  ];
}

class _TestResult extends StatelessWidget {
  const _TestResult(this.result);

  final PushTest result;

  @override
  Widget build(BuildContext context) => switch (result) {
    PushTest.sent => Notice(
      tone: Tone.success,
      icon: Icons.send_outlined,
      title: tr('Aviso enviado', 'Alert sent'),
      body: tr(
        'Si no ha sonado, mira que el móvil no esté en silencio y que permita '
            'las notificaciones.',
        'If it did not sound, check that the phone is not on silent and that it allows notifications.',
      ),
    ),
    PushTest.unknown => Notice(
      tone: Tone.info,
      icon: Icons.help_outline,
      title: tr('¿Te ha llegado el aviso?', 'Did you get the alert?'),
      body: tr(
        'Si ha sonado, ya está. Si no, mira que el móvil no esté en silencio y '
            'que permita las notificaciones, y prueba otra vez.',
        'If it sounded, you are all set. If not, check that the phone is not on silent and that it allows notifications, and try again.',
      ),
    ),
    PushTest.notSent => Notice(
      tone: Tone.danger,
      icon: Icons.error_outline,
      title: tr('El aviso no ha salido', 'The alert was not sent'),
      body: tr(
        'Prueba otra vez. Si sigue igual, desactiva los avisos y vuelve a '
            'activarlos.',
        'Try again. If nothing changes, turn the alerts off and on again.',
      ),
    ),
    PushTest.tooMany => Notice(
      tone: Tone.waiting,
      icon: Icons.timer_outlined,
      title: tr('Demasiadas pruebas seguidas', 'Too many tests in a row'),
      body: tr(
        'Espera un minuto antes de volver a probar.',
        'Wait a minute before trying again.',
      ),
    ),
    PushTest.unavailable => Notice(
      tone: Tone.waiting,
      icon: Icons.wifi_off,
      title: tr('No se ha podido probar', 'The test could not be done'),
      body: tr(
        'Comprueba la conexión e inténtalo otra vez.',
        'Check the connection and try again.',
      ),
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
List<String> get addToHomeSteps => [
  tr(
    'En Safari, pulsa Compartir: el cuadrado con una flecha hacia arriba. Si no lo '
        'ves, está en el menú de los tres puntos.',
    'In Safari, tap Share: the square with an arrow pointing up. If you cannot see it, it is in the menu with the three dots.',
  ),
  tr('Elige «Añadir a pantalla de inicio».', 'Choose “Add to Home Screen”.'),
  tr('Abre Pedidos desde su icono nuevo.', 'Open Pedidos from its new icon.'),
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
            tr(
              '¿Quieres avisos con el iPhone bloqueado?',
              'Would you like alerts with the iPhone locked?',
            ),
            style: text.titleMedium,
          ),
          const SizedBox(height: 2),
          Text(
            tr(
              'Antes de entrar, copia el enlace: sirve una sola vez.',
              'Before signing in, copy the link: it works only once.',
            ),
            style: text.bodyMedium,
          ),
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: OutlinedButton.icon(
              onPressed: () => unawaited(_copy()),
              icon: Icon(_copied ? Icons.check : Icons.copy),
              label: Text(
                _copied
                    ? tr('Enlace copiado', 'Link copied')
                    : tr('Copiar enlace', 'Copy link'),
              ),
            ),
          ),
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                tr('No se ha podido copiar.', 'It could not be copied.'),
                style: text.bodyMedium?.copyWith(color: AppColors.danger),
              ),
            ),
          if (_copied) ...[
            const SizedBox(height: 14),
            Steps([
              ...addToHomeSteps,
              tr(
                'Pulsa «Tengo una invitación» y pega el enlace.',
                'Tap “I have an invitation” and paste the link.',
              ),
            ]),
            // The main button of this page is right below.
            _Small(
              tr(
                'Si entras aquí, el enlace deja de servir.',
                'If you sign in here, the link stops working.',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
