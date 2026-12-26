import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/format.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../models.dart';
import '../../ui/parts.dart';
import '../day_stats.dart';
import '../days.dart';
import '../manager_controller.dart';
import '../manager_place.dart';
import 'day_picker.dart';
import 'manager_parts.dart';

/// How a day is going, for whoever is not there: all their venues at a glance, and
/// one of them in detail.
class StatsPage extends StatelessWidget {
  const StatsPage({super.key, required this.manager});

  final ManagerController manager;

  @override
  Widget build(BuildContext context) {
    final board = manager.stats;
    final today = manager.today;
    final day = manager.statsDay;
    final merchants = board.merchants;
    final several = merchants.length > 1;
    final selected = board.selected;
    return ManagerScaffold(
      title: 'Estadísticas',
      back: (
        label: 'Gestión',
        go: () => manager.go(ManagerPlace.home),
        always: false,
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: board.loading ? null : board.reload,
          icon: const Icon(Icons.refresh),
          label: Text(board.loading ? 'Actualizando…' : 'Actualizar'),
        ),
      ],
      children: [
        DayPicker(
          day: day,
          today: today,
          onChanged: (day) =>
              manager.go(ManagerPlace.stats(day == today ? null : day)),
        ),
        const SizedBox(height: 8),
        Text(
          'Cuenta las mesas cerradas ese día y solo lo pedido con el QR. Los '
          'totales son orientativos: el ticket oficial es el del TPV.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        if (several) ...[
          _Total(board: [for (final m in merchants) board.of(m.id)]),
          const SizedBox(height: 12),
          CardGrid(
            cardWidth: 300,
            children: [
              for (final merchant in merchants)
                _VenueCard(
                  key: ValueKey(merchant.id),
                  merchant: merchant,
                  stats: board.of(merchant.id),
                  failed: board.problemOf(merchant.id) != null,
                  selected: merchant.id == selected?.id,
                  onTap: () => board.select(merchant.id),
                ),
            ],
          ),
          const SizedBox(height: 28),
        ],
        if (selected != null)
          _Detail(
            manager: manager,
            merchant: selected,
            day: day,
            named: several,
          ),
      ],
    );
  }
}

/// `1 mesa abierta`, `3 mesas abiertas`
String _tables(int count, [String? which]) {
  final word = which == null ? '' : ' $which${count == 1 ? '' : 's'}';
  return '$count ${count == 1 ? 'mesa' : 'mesas'}$word';
}

String _time(Duration? time) => switch (time) {
  null => '—',
  final time when time.inSeconds < 60 => '${time.inSeconds} s',
  final time => '${(time.inSeconds / 60).round()} min',
};

class _Total extends StatelessWidget {
  const _Total({required this.board});

  /// Null for those that are not loaded.
  final List<DayStats?> board;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final loaded = board.nonNulls;
    final missing = board.length - loaded.length;
    int sum(int Function(DayStats) of) =>
        loaded.fold(0, (total, stats) => total + of(stats));
    final open = sum((stats) => stats.now?.tables ?? 0);
    return ManagerCard(
      padding: const EdgeInsets.all(18),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Todos tus locales', style: text.titleMedium),
            Text(
              loaded.isEmpty ? '—' : formatEuros(sum((s) => s.salesCents)),
              style: text.headlineLarge,
            ),
            Text(
              [
                _tables(sum((s) => s.tables), 'cobrada'),
                if (loaded.any((stats) => stats.now != null))
                  '${_tables(open, 'abierta')} ahora, con '
                      '${formatEuros(sum((s) => s.now?.salesCents ?? 0))}',
              ].join(' · '),
              style: text.bodyLarge,
            ),
            if (missing > 0)
              Text(
                missing == 1
                    ? 'Falta 1 local por cargar.'
                    : 'Faltan $missing locales por cargar.',
                style: text.bodyMedium,
              ),
          ],
        ),
      ),
    );
  }
}

/// What needs somebody at the venue now. Nothing, most of the time.
List<Widget> _warnings(DayStats stats) {
  final now = stats.now;
  if (now == null) return const [];
  return [
    if (now.lateTasks > 0)
      Tag(
        icon: Icons.notification_important_outlined,
        label: now.lateTasks == 1
            ? '1 aviso con retraso'
            : '${now.lateTasks} avisos con retraso',
        color: AppColors.danger,
      ),
    if (now.onShift == 0)
      const Tag(
        icon: Icons.schedule,
        label: 'Nadie en turno',
        color: AppColors.waiting,
      ),
  ];
}

class _VenueCard extends StatelessWidget {
  const _VenueCard({
    super.key,
    required this.merchant,
    required this.stats,
    required this.failed,
    required this.selected,
    required this.onTap,
  });

  final Merchant merchant;
  final DayStats? stats;
  final bool failed;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final stats = this.stats;
    return FocusRing(
      child: MergeSemantics(
        child: Semantics(
          button: true,
          selected: selected,
          child: Material(
            color: selected ? AppColors.accentSoft : AppColors.paper,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radius),
              side: selected
                  ? const BorderSide(color: AppColors.accent, width: 2)
                  : const BorderSide(color: AppColors.outline),
            ),
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(merchant.name, style: text.titleMedium),
                    if (stats == null)
                      Text(
                        failed ? 'No hemos podido cargarlo' : 'Cargando…',
                        style: text.bodyLarge,
                      )
                    else ...[
                      Text(
                        formatEuros(stats.salesCents),
                        style: text.headlineSmall,
                      ),
                      Text(
                        [
                          _tables(stats.tables),
                          if (stats.averageCents case final average?)
                            '${formatEuros(average)} por mesa',
                        ].join(' · '),
                        style: text.bodyMedium,
                      ),
                      if (stats.now case final now?)
                        Text(
                          '${_tables(now.tables, 'abierta')} ahora',
                          style: text.bodyMedium,
                        ),
                      ..._warnings(stats),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({
    required this.manager,
    required this.merchant,
    required this.day,
    required this.named,
  });

  final ManagerController manager;
  final Merchant merchant;
  final DateTime day;

  /// Whether to say which venue it is.
  final bool named;

  @override
  Widget build(BuildContext context) {
    final board = manager.stats;
    final stats = board.of(merchant.id);
    final problem = board.problemOf(merchant.id);
    if (stats == null) {
      return SizedBox(
        height: 320 * MediaQuery.textScalerOf(context).scale(1),
        child: LoadPlaceholder(
          what: 'las estadísticas',
          failure: problem is ApiUnavailable ? problem : null,
          refused: problem is ApiError,
          loading: board.loading,
          onRetry: board.reload,
        ),
      );
    }
    final warnings = _warnings(stats);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (named) ...[Heading(merchant.name), const SizedBox(height: 12)],
        if (problem != null) ...[
          const Notice(
            tone: Tone.waiting,
            icon: Icons.cloud_off,
            title: 'Puede que esto no esté al día',
            body: 'No hemos podido actualizarlo. Inténtalo otra vez.',
          ),
          const SizedBox(height: 12),
        ],
        if (stats.now case final now?) ...[
          ManagerCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Heading('Ahora mismo'),
                const SizedBox(height: 6),
                NameAndPrice(
                  name: '${_tables(now.tables, 'abierta')}, sin cobrar',
                  price: formatEuros(now.salesCents),
                ),
                if (now.unconfirmed > 0)
                  Text('${_tables(now.unconfirmed)} por confirmar'),
                if (now.onShift > 0)
                  Text(
                    now.onShift == 1
                        ? '1 persona en turno'
                        : '${now.onShift} personas en turno',
                  ),
                ...warnings,
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        CardGrid(
          cardWidth: 160,
          children: [
            _Figure(
              label: 'Cobrado',
              value: formatEuros(stats.salesCents),
              below: _Comparison(stats: stats, day: day),
            ),
            _Figure(
              label: 'Mesas cobradas',
              value: '${stats.tables}',
              note: stats.rejectedTables == 0
                  ? null
                  : 'Y ${stats.rejectedTables} rechazada'
                        '${stats.rejectedTables == 1 ? '' : 's'}',
            ),
            _Figure(
              label: 'Media por mesa',
              value: switch (stats.averageCents) {
                null => '—',
                final average => formatEuros(average),
              },
            ),
            _Figure(
              label: 'Artículos servidos',
              value: '${stats.units}',
              note: stats.cancelledUnits == 0
                  ? null
                  : 'Y ${stats.cancelledUnits} cancelado'
                        '${stats.cancelledUnits == 1 ? '' : 's'}',
            ),
          ],
        ),
        const SizedBox(height: 24),
        const Heading('Lo que esperan los clientes'),
        const SizedBox(height: 4),
        const Text('De media, desde que piden.'),
        const SizedBox(height: 10),
        CardGrid(
          cardWidth: 160,
          children: [
            _Figure(
              label: 'Confirmar la mesa',
              value: _time(stats.confirmTime),
            ),
            _Figure(label: 'Servir la bebida', value: _time(stats.barTime)),
            _Figure(label: 'Servir la comida', value: _time(stats.kitchenTime)),
          ],
        ),
        if (stats.hours.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Heading('Ventas por hora'),
          const SizedBox(height: 10),
          ManagerCard(child: _Hours(stats.hours)),
        ],
        if (stats.topProducts.isNotEmpty) ...[
          const SizedBox(height: 24),
          const Heading('Lo más pedido'),
          const SizedBox(height: 10),
          Sheet(
            children: [
              for (final product in stats.topProducts)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: NameAndPrice(
                    name: '${product.quantity} × ${product.name}',
                    price: formatEuros(product.salesCents),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.value,
    this.note,
    this.below,
  });

  final String label;
  final String value;
  final String? note;
  final Widget? below;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: ManagerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: text.bodyMedium),
            Text(value, style: text.headlineSmall),
            if (note case final note?) Text(note, style: text.bodySmall),
            ?below,
          ],
        ),
      ),
    );
  }
}

/// With the same day of the week before.
class _Comparison extends StatelessWidget {
  const _Comparison({required this.stats, required this.day});

  final DayStats stats;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final before = stats.weekAgoCents;
    final when =
        'el ${weekdayNames[day.weekday - 1]} anterior'
        '${stats.now == null ? '' : ' a esta hora'}';
    if (before == 0) return Text('Sin ventas $when', style: style);
    final change = ((stats.salesCents - before) * 100 / before).round();
    if (change == 0) return Text('Igual que $when', style: style);
    return Tag(
      icon: change > 0 ? Icons.arrow_upward : Icons.arrow_downward,
      label: '${change.abs()} % ${change > 0 ? 'más' : 'menos'} que $when',
      color: AppColors.inkSoft,
      style: style,
    );
  }
}

/// A bar for each hour, from the first with sales to the last.
class _Hours extends StatelessWidget {
  const _Hours(this.hours);

  final Map<int, int> hours;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final figures = text.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final most = hours.values.reduce(max);
    return Column(
      children: [
        for (
          var hour = hours.keys.reduce(min);
          hour <= hours.keys.reduce(max);
          hour++
        )
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 34 * scale,
                    child: Text(
                      '$hour h',
                      semanticsLabel: 'A las $hour',
                      style: figures,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: most == 0 ? 0 : (hours[hour] ?? 0) / most,
                        child: Container(
                          height: 16,
                          decoration: const BoxDecoration(
                            color: AppColors.accent,
                            borderRadius: BorderRadius.horizontal(
                              right: Radius.circular(4),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 84 * scale,
                    child: Text(
                      formatEuros(hours[hour] ?? 0),
                      textAlign: TextAlign.right,
                      style: figures,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
