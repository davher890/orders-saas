import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/format.dart';
import '../../../shared/language.dart';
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
    // With several currencies on screen, `$` is not enough to tell which one it is.
    final mixed =
        {for (final m in merchants) ?board.of(m.id)?.currency}.length > 1;
    return ManagerScaffold(
      title: tr('Estadísticas', 'Statistics'),
      back: (
        label: tr('Gestión', 'Manage'),
        go: () => manager.go(ManagerPlace.home),
        always: false,
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: board.loading ? null : board.reload,
          icon: const Icon(Icons.refresh),
          label: Text(
            board.loading
                ? tr('Actualizando…', 'Refreshing…')
                : tr('Actualizar', 'Refresh'),
          ),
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
          tr(
            'Cuenta las mesas cerradas ese día y solo lo pedido con el QR. Los '
                'totales son orientativos: el ticket oficial es el del TPV.',
            'It counts the tables closed that day and only what was ordered with the QR code. The totals are a guide: the official receipt is the one from the till.',
          ),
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
                  withCode: mixed,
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
            withCode: mixed,
          ),
      ],
    );
  }
}

/// `1 mesa abierta`, `3 mesas abiertas`
String _tables(int count, [LocalText? which]) {
  final s = count == 1 ? '' : 's';
  final (es, en) = which == null
      ? ('', '')
      : (' ${which.es}$s', '${which.en} ');
  return tr('$count mesa$s$es', '$count ${en}table$s');
}

const _open = LocalText('abierta', 'open');
const _paid = LocalText('cobrada', 'paid');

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
    final missing = board.length - board.nonNulls.length;
    // Amounts in different currencies cannot be added up.
    final byCurrency = <Currency, List<DayStats>>{};
    for (final stats in board.nonNulls) {
      (byCurrency[stats.currency] ??= []).add(stats);
    }
    return ManagerCard(
      padding: const EdgeInsets.all(18),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Todos tus locales', 'All your venues'),
              style: text.titleMedium,
            ),
            if (byCurrency.length <= 1)
              ..._of(byCurrency.values.firstOrNull ?? const [], text)
            else
              for (final (index, loaded) in byCurrency.values.indexed) ...[
                if (index > 0) const Divider(height: 25),
                ..._of(loaded, text, withCode: true),
              ],
            if (missing > 0)
              Text(
                missing == 1
                    ? tr('Falta 1 local por cargar.', '1 venue still to load.')
                    : tr(
                        'Faltan $missing locales por cargar.',
                        '$missing venues still to load.',
                      ),
                style: text.bodyMedium,
              ),
          ],
        ),
      ),
    );
  }

  /// The sum of [loaded], all in the same currency.
  List<Widget> _of(
    List<DayStats> loaded,
    TextTheme text, {
    bool withCode = false,
  }) {
    int sum(int Function(DayStats) of) =>
        loaded.fold(0, (total, stats) => total + of(stats));
    String money(int cents) =>
        loaded.first.currency.format(cents, withCode: withCode);
    final open = sum((stats) => stats.now?.tables ?? 0);
    return [
      _Amount(
        loaded.isEmpty ? '—' : money(sum((s) => s.salesCents)),
        style: text.headlineLarge,
      ),
      Text(
        [
          _tables(sum((s) => s.tables), _paid),
          if (loaded.any((stats) => stats.now != null))
            tr(
              '${_tables(open, _open)} ahora, con ${money(sum((s) => s.now?.salesCents ?? 0))}',
              '${_tables(open, _open)} now, with ${money(sum((s) => s.now?.salesCents ?? 0))}',
            ),
        ].join(' · '),
        style: text.bodyLarge,
      ),
    ];
  }
}

/// A figure in one line: some currencies need many digits, and one cut in two could
/// be read as another.
class _Amount extends StatelessWidget {
  const _Amount(
    this.text, {
    required this.style,
    this.alignment = Alignment.centerLeft,
  });

  final String text;
  final Alignment alignment;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(text, style: style),
  );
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
            ? tr('1 aviso con retraso', '1 late alert')
            : tr(
                '${now.lateTasks} avisos con retraso',
                '${now.lateTasks} late alerts',
              ),
        color: AppColors.waiting,
      ),
    if (now.onShift == 0)
      Tag(
        icon: Icons.schedule,
        label: tr('Nadie en turno', 'Nobody on shift'),
        color: AppColors.waiting,
      ),
  ];
}

class _VenueCard extends StatelessWidget {
  const _VenueCard({
    super.key,
    required this.merchant,
    required this.stats,
    required this.withCode,
    required this.failed,
    required this.selected,
    required this.onTap,
  });

  final Merchant merchant;
  final DayStats? stats;

  /// Whether to say which currency it is, besides its symbol.
  final bool withCode;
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
            color: selected ? AppColors.selected : AppColors.paper,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppSizes.radius),
              side: selected
                  ? const BorderSide(color: AppColors.ink, width: 2)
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
                        failed
                            ? tr(
                                'No hemos podido cargarlo',
                                'We could not load it',
                              )
                            : tr('Cargando…', 'Loading…'),
                        style: text.bodyLarge,
                      )
                    else ...[
                      _Amount(
                        stats.currency.format(
                          stats.salesCents,
                          withCode: withCode,
                        ),
                        style: text.headlineSmall,
                      ),
                      Text(
                        [
                          _tables(stats.tables),
                          if (stats.averageCents case final average?)
                            tr(
                              '${stats.currency.format(average, withCode: withCode)} por mesa',
                              '${stats.currency.format(average, withCode: withCode)} per table',
                            ),
                        ].join(' · '),
                        style: text.bodyMedium,
                      ),
                      if (stats.now case final now?)
                        Text(
                          tr(
                            '${_tables(now.tables, _open)} ahora',
                            '${_tables(now.tables, _open)} now',
                          ),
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
    required this.withCode,
  });

  final ManagerController manager;
  final Merchant merchant;
  final DateTime day;

  /// Whether to say which venue it is.
  final bool named;

  /// As in [_VenueCard].
  final bool withCode;

  @override
  Widget build(BuildContext context) {
    final board = manager.stats;
    final stats = board.of(merchant.id);
    final problem = board.problemOf(merchant.id);
    if (stats == null) {
      return SizedBox(
        height: 320 * MediaQuery.textScalerOf(context).scale(1),
        child: LoadPlaceholder(
          what: tr('las estadísticas', 'the statistics'),
          failure: problem is ApiUnavailable ? problem : null,
          refused: problem is ApiError,
          loading: board.loading,
          onRetry: board.reload,
        ),
      );
    }
    final warnings = _warnings(stats);
    String money(int cents) => stats.currency.format(cents, withCode: withCode);
    // Up to `1.234,56 €` two fit side by side on a phone. Longer ones get wider cards
    // instead of ending up smaller than their label.
    final longest = max(
      money(stats.salesCents).length,
      money(stats.averageCents ?? 0).length,
    );
    final figureWidth = longest <= 10 ? 160.0 : min(28 + longest * 12.5, 280.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (named) ...[Heading(merchant.name), const SizedBox(height: 12)],
        if (problem != null) ...[
          Notice(
            tone: Tone.waiting,
            icon: Icons.cloud_off,
            title: tr(
              'Puede que esto no esté al día',
              'This may be out of date',
            ),
            body: tr(
              'No hemos podido actualizarlo. Inténtalo otra vez.',
              'We could not refresh it. Try again.',
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (stats.now case final now?) ...[
          ManagerCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Heading(tr('Ahora mismo', 'Right now')),
                const SizedBox(height: 6),
                NameAndPrice(
                  name: tr(
                    '${_tables(now.tables, _open)}, sin cobrar',
                    '${_tables(now.tables, _open)}, not paid yet',
                  ),
                  price: money(now.salesCents),
                ),
                if (now.unconfirmed > 0)
                  Text(
                    tr(
                      '${_tables(now.unconfirmed)} por confirmar',
                      '${_tables(now.unconfirmed)} to be confirmed',
                    ),
                  ),
                if (now.onShift > 0)
                  Text(
                    now.onShift == 1
                        ? tr('1 persona en turno', '1 person on shift')
                        : tr(
                            '${now.onShift} personas en turno',
                            '${now.onShift} people on shift',
                          ),
                  ),
                ...warnings,
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        CardGrid(
          cardWidth: figureWidth,
          children: [
            _Figure(
              label: tr('Cobrado', 'Takings'),
              value: money(stats.salesCents),
              below: _Comparison(stats: stats, day: day),
            ),
            _Figure(
              label: tr('Mesas cobradas', 'Paid tables'),
              value: '${stats.tables}',
              note: stats.rejectedTables == 0
                  ? null
                  : tr(
                      'Y ${stats.rejectedTables} rechazada'
                          '${stats.rejectedTables == 1 ? '' : 's'}',
                      'And ${stats.rejectedTables} rejected',
                    ),
            ),
            _Figure(
              label: tr('Media por mesa', 'Average per table'),
              value: switch (stats.averageCents) {
                null => '—',
                final average => money(average),
              },
            ),
            _Figure(
              label: tr('Artículos servidos', 'Items served'),
              value: '${stats.units}',
              note: stats.cancelledUnits == 0
                  ? null
                  : tr(
                      'Y ${stats.cancelledUnits} cancelado'
                          '${stats.cancelledUnits == 1 ? '' : 's'}',
                      'And ${stats.cancelledUnits} cancelled',
                    ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Heading(tr('Lo que esperan los clientes', 'How long customers wait')),
        const SizedBox(height: 4),
        Text(
          tr('De media, desde que piden.', 'On average, from when they order.'),
        ),
        const SizedBox(height: 10),
        CardGrid(
          cardWidth: 160,
          children: [
            _Figure(
              label: tr('Confirmar la mesa', 'Table confirmed'),
              value: _time(stats.confirmTime),
            ),
            _Figure(
              label: tr('Servir la bebida', 'Drinks served'),
              value: _time(stats.barTime),
            ),
            _Figure(
              label: tr('Servir la comida', 'Food served'),
              value: _time(stats.kitchenTime),
            ),
          ],
        ),
        if (stats.hours.isNotEmpty) ...[
          const SizedBox(height: 24),
          Heading(tr('Ventas por hora', 'Sales by hour')),
          const SizedBox(height: 10),
          ManagerCard(child: _Hours(stats.hours, money)),
        ],
        if (stats.topProducts.isNotEmpty) ...[
          const SizedBox(height: 24),
          Heading(tr('Lo más pedido', 'Most ordered')),
          const SizedBox(height: 10),
          Sheet(
            children: [
              for (final product in stats.topProducts)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: NameAndPrice(
                    name: '${product.quantity} × ${product.name}',
                    price: money(product.salesCents),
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
            _Amount(value, style: text.headlineSmall),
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

  /// Beyond this, in %, it says nothing useful: most likely the venue has changed its
  /// currency in between, and the two amounts are not in the same one.
  static const _most = 999;

  final DayStats stats;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final before = stats.weekAgoCents;
    final when = tr(
      'el ${weekdayName(day.weekday)} anterior'
          '${stats.now == null ? '' : ' a esta hora'}',
      'the previous ${weekdayName(day.weekday)}${stats.now == null ? '' : ' at this time'}',
    );
    if (before == 0) {
      return Text(tr('Sin ventas $when', 'No sales $when'), style: style);
    }
    final change = ((stats.salesCents - before) * 100 / before).round();
    if (change > _most) return const SizedBox.shrink();
    if (change == 0) {
      return Text(tr('Igual que $when', 'Same as $when'), style: style);
    }
    return Tag(
      icon: change > 0 ? Icons.arrow_upward : Icons.arrow_downward,
      label: tr(
        '${change.abs()} % ${change > 0 ? 'más' : 'menos'} que $when',
        '${change.abs()}% ${change > 0 ? 'more' : 'less'} than $when',
      ),
      color: AppColors.inkSoft,
      style: style,
    );
  }
}

/// A bar for each hour, from the first with sales to the last.
class _Hours extends StatelessWidget {
  const _Hours(this.hours, this.money);

  final Map<int, int> hours;
  final String Function(int cents) money;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final figures = text.bodyMedium?.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final most = hours.values.reduce(max);
    // `1.234,56 €` and shorter fit in 84.
    final longest = hours.values
        .map((cents) => money(cents).length)
        .reduce(max);
    return LayoutBuilder(
      builder: (context, constraints) {
        // With longer ones, something is always left for the bars.
        final width = longest <= 10
            ? 84 * scale
            : min(longest * 9 * scale, constraints.maxWidth - 34 * scale - 42);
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
                          tr('$hour h', '${hour}h'),
                          semanticsLabel: tr('A las $hour', 'At $hour:00'),
                          style: figures,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: most == 0
                                ? 0
                                : (hours[hour] ?? 0) / most,
                            child: Container(
                              height: 16,
                              decoration: const BoxDecoration(
                                color: AppColors.ink,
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
                        width: width,
                        child: _Amount(
                          money(hours[hour] ?? 0),
                          alignment: Alignment.centerRight,
                          style: figures,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
