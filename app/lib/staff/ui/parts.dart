import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../shared/api_client.dart';
import '../../shared/item_status.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../feed.dart';
import '../undo_window.dart';

String ageText(Duration age) {
  final minutes = age.inMinutes;
  if (minutes < 1) return 'ahora mismo';
  if (minutes < 60) return 'hace $minutes min';
  final rest = minutes % 60;
  return rest == 0
      ? 'hace ${minutes ~/ 60} h'
      : 'hace ${minutes ~/ 60} h $rest min';
}

/// Ignores taps for an instant after what is on screen has moved: they were meant
/// for what was there before. It must go inside the scroll view, not around it.
class SteadyTaps extends StatefulWidget {
  const SteadyTaps({
    super.key,
    required this.order,
    this.fromStart = false,
    required this.child,
  });

  /// Less than anyone needs to see the change and react to it.
  static const pause = Duration(milliseconds: 400);

  /// What there is, from top to bottom. Adding to the end moves nothing.
  final List<String> order;

  /// Also when it appears, for what opens under a finger.
  final bool fromStart;
  final Widget child;

  @override
  State<SteadyTaps> createState() => _SteadyTapsState();
}

class _SteadyTapsState extends State<SteadyTaps> {
  Timer? _pause;

  void _start() {
    _pause?.cancel();
    _pause = Timer(SteadyTaps.pause, () => setState(() => _pause = null));
  }

  @override
  void initState() {
    super.initState();
    if (widget.fromStart) _start();
  }

  @override
  void didUpdateWidget(SteadyTaps old) {
    super.didUpdateWidget(old);
    final now = widget.order;
    final moved =
        now.length < old.order.length ||
        old.order.indexed.any((entry) => now[entry.$1] != entry.$2);
    if (moved) _start();
  }

  @override
  void dispose() {
    _pause?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AbsorbPointer(absorbing: _pause != null, child: widget.child);
}

/// How an item is, always with the same icon, word and colour.
class ItemStatusTag extends StatelessWidget {
  const ItemStatusTag(
    this.status, {
    super.key,
    this.unconfirmed = false,
    this.style,
  });

  final ItemStatus status;

  /// Its table is still waiting for a waiter.
  final bool unconfirmed;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final (label, icon, color) = switch (status) {
      ItemStatus.pending when unconfirmed => (
        'Por confirmar',
        Icons.hourglass_top,
        AppColors.waiting,
      ),
      ItemStatus.pending => (
        'Pendiente',
        Icons.receipt_long_outlined,
        AppColors.waiting,
      ),
      ItemStatus.preparing => (
        'Preparando',
        Icons.soup_kitchen_outlined,
        AppColors.accent,
      ),
      ItemStatus.ready => (
        'Listo',
        Icons.room_service_outlined,
        AppColors.success,
      ),
      ItemStatus.served => ('Servido', Icons.check, AppColors.inkSoft),
      ItemStatus.cancelled => ('Cancelado', Icons.close, AppColors.danger),
    };
    return Tag(icon: icon, label: label, color: color, style: style);
  }
}

/// Marks what has just arrived.
class NewBadge extends StatelessWidget {
  const NewBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: AppColors.waitingSoft,
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      'NUEVO',
      semanticsLabel: 'Nuevo',
      style: Theme.of(context).textTheme.labelMedium
          ?.copyWith(color: AppColors.waiting),
    ),
  );
}

const newPhoneTitle = 'Primer pedido de un móvil nuevo';

/// The warning of the table page, in the size of a task.
class NewPhoneHint extends StatelessWidget {
  const NewPhoneHint({super.key, this.only});

  /// `2 × Café`, when the rest of the task is from other phones.
  final String? only;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppColors.accentSoft,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: AppColors.accent),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Tag(
              icon: Icons.smartphone,
              label: newPhoneTitle,
              color: AppColors.accent,
            ),
            if (only case final only?) Text(only, style: text.titleSmall),
            Text(
              'Antes de servirlo, pregunta en la mesa si es suyo.',
              style: text.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// How long "Deshacer" will still be there.
class UndoCountdown extends StatelessWidget {
  const UndoCountdown({super.key});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return const SizedBox.shrink();
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: UndoWindow.duration,
        builder: (context, left, _) => LinearProgressIndicator(
          value: left,
          minHeight: 6,
          color: AppColors.success,
          backgroundColor: AppColors.successSoft,
        ),
      ),
    );
  }
}

/// What was ordered: name, options and note.
class OrderedItem extends StatelessWidget {
  const OrderedItem({
    super.key,
    required this.quantity,
    required this.name,
    required this.options,
    required this.notes,
    this.nameStyle,
    this.detailStyle,
  });

  final int quantity;
  final String name;
  final List<String> options;
  final String? notes;
  final TextStyle? nameStyle;
  final TextStyle? detailStyle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final detail = detailStyle ?? text.bodyLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$quantity × $name', style: nameStyle ?? text.titleMedium),
        if (options.isNotEmpty) Text(options.join(', '), style: detail),
        if (notes case final notes?)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: AppColors.waitingSoft,
              border: Border.all(color: AppColors.waiting, width: 2),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ExcludeSemantics(
                  child: Icon(Icons.priority_high, color: AppColors.waiting),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    'Nota: $notes',
                    style: detail?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// What to show while a feed has nothing yet, or cannot be shown.
class FeedPlaceholder extends StatelessWidget {
  const FeedPlaceholder({super.key, required this.feed, required this.what});

  final Feed feed;

  /// `los avisos`
  final String what;

  @override
  Widget build(BuildContext context) {
    return LoadPlaceholder(
      what: what,
      failure: feed.failure,
      refused: feed.refusal != null,
      loading: feed.loading,
      onRetry: feed.refresh,
      retriesAlone: true,
    );
  }
}

/// What to show instead of something that has not been loaded.
class LoadPlaceholder extends StatelessWidget {
  const LoadPlaceholder({
    super.key,
    required this.what,
    required this.failure,
    required this.refused,
    required this.loading,
    required this.onRetry,
    this.retriesAlone = false,
  });

  /// `los avisos`
  final String what;
  final ApiUnavailable? failure;
  final bool refused;
  final bool loading;
  final VoidCallback onRetry;

  /// Whether it keeps trying without being asked.
  final bool retriesAlone;

  @override
  Widget build(BuildContext context) {
    final failure = this.failure;
    final trying = retriesAlone ? ' Lo seguimos intentando.' : '';
    if (refused) {
      return MessageScreen(
        icon: Icons.block,
        title: 'No puedes ver $what',
        body: 'Pide a tu encargado que revise tu usuario.',
      );
    }
    if (failure == null) {
      return MessageScreen(
        icon: Icons.hourglass_top,
        busy: true,
        title: 'Cargando $what…',
        body: 'Con poca cobertura puede tardar unos segundos.',
      );
    }
    return MessageScreen(
      icon: failure.reached ? Icons.cloud_off : Icons.wifi_off,
      title: 'No podemos cargar $what',
      body: failure.reached
          ? 'El servidor no responde.$trying'
          : 'No hay conexión.$trying',
      action: FilledButton(
        onPressed: loading ? null : onRetry,
        child: Text(loading ? 'Reintentando…' : 'Reintentar ahora'),
      ),
    );
  }
}

/// Asks before something that cannot be undone. Returns whether to go on.
Future<bool> askFirst(
  BuildContext context, {
  required String title,
  required String body,
  required String yes,
  String no = 'Volver',
  bool danger = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        actionsOverflowButtonSpacing: 8,
        title: Text(title),
        // Short lines, also on a big screen.
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Text(body),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(no),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: danger ? dangerButton : null,
            child: Text(yes, textAlign: TextAlign.center),
          ),
        ],
      ),
    ) ??
    false;

Future<bool> askReject(BuildContext context, String table) => askFirst(
  context,
  title: '¿Rechazar $table?',
  body:
      'Se cancelará todo su pedido y la mesa quedará libre. Hazlo solo si no '
      'hay nadie o si el pedido no es de esa mesa.',
  yes: 'Rechazar y cancelar el pedido',
  danger: true,
);

/// Explains a failed step inside a dialog.
class ProblemNotice extends StatelessWidget {
  const ProblemNotice(this.problem, {super.key});

  final Exception problem;

  @override
  Widget build(BuildContext context) => switch (problem) {
    ApiUnavailable(reached: false) => const Notice(
      tone: Tone.waiting,
      icon: Icons.wifi_off,
      title: 'Sin conexión',
      body: 'No sabemos si ha llegado. Puedes repetirlo sin riesgo.',
    ),
    ApiUnavailable() => const Notice(
      tone: Tone.waiting,
      icon: Icons.cloud_off,
      title: 'El servidor no ha respondido',
      body: 'Puedes repetirlo sin riesgo.',
    ),
    ApiError(code: 'not_confirmed') => const Notice(
      tone: Tone.info,
      icon: Icons.hourglass_top,
      title: 'La mesa está sin confirmar',
      body: 'Vuelve y confírmala o recházala.',
    ),
    _ => const Notice(
      tone: Tone.danger,
      icon: Icons.error_outline,
      title: 'No se ha podido hacer',
      body: 'Vuelve, comprueba cómo está la mesa e inténtalo otra vez.',
    ),
  };
}
