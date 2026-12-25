import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/format.dart';
import '../../../shared/item_status.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../models.dart';
import '../../ui/parts.dart';
import '../../ui/ticket_wall.dart';
import '../days.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../manager_place.dart';
import 'manager_parts.dart';

/// The tables being attended now, or those closed on one day.
class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key, required this.manager});

  final ManagerController manager;

  @override
  Widget build(BuildContext context) {
    final inHistory = manager.place.page == ManagerPage.history;
    return ManagerScaffold(
      title: 'Pedidos',
      back: (
        label: 'Gestión',
        go: () => manager.go(ManagerPlace.home),
        always: false,
      ),
      maxWidth: 1600,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            PickButton(
              label: 'En curso',
              single: true,
              picked: !inHistory,
              onPressed: () =>
                  manager.go(const ManagerPlace(ManagerPage.orders)),
            ),
            PickButton(
              label: 'Historial',
              single: true,
              picked: inHistory,
              onPressed: () => manager.go(const ManagerPlace.history()),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          'Solo incluye lo pedido con el QR y los totales son orientativos. El '
          'ticket oficial es el del TPV.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        if (inHistory) _History(manager: manager) else _active(context),
      ],
    );
  }

  Widget _active(BuildContext context) {
    final feed = manager.activeOrders;
    final sessions = feed.data?.sessions;
    if (sessions == null) {
      return SizedBox(
        height: 320 * MediaQuery.textScalerOf(context).scale(1),
        child: FeedPlaceholder(feed: feed, what: 'los pedidos'),
      );
    }
    final from = feed.loadedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (feed.failure != null) ...[
          Notice(
            tone: Tone.waiting,
            icon: feed.failure!.reached ? Icons.cloud_off : Icons.wifi_off,
            title: 'Puede que esto no esté al día',
            body:
                'Son los datos de las ${from == null ? '' : formatTime(from)}. '
                'Lo seguimos intentando.',
          ),
          const SizedBox(height: 16),
        ],
        if (sessions.isEmpty)
          const EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Ninguna mesa con pedidos',
            body: 'Cuando alguien pida con el QR de su mesa, aparecerá aquí.',
          )
        else
          _Sessions(sessions: sessions, day: manager.today, open: true),
      ],
    );
  }
}

class _History extends StatefulWidget {
  const _History({required this.manager});

  final ManagerController manager;

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  /// Kept from one day to the next: the night of a complaint is not always known.
  late final _search = TextEditingController(text: manager.history.search);

  ManagerController get manager => widget.manager;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _go(DateTime day) =>
      manager.go(ManagerPlace.history(day == manager.today ? null : day));

  Future<void> _pick(BuildContext context, DateTime day) async {
    DateTime plain(DateTime day) => DateTime(day.year, day.month, day.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: plain(day),
      firstDate: DateTime(2026),
      lastDate: plain(manager.today),
      currentDate: plain(manager.today),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (picked != null) {
      _go(DateTime.utc(picked.year, picked.month, picked.day));
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = manager.today;
    final asked = manager.place.day ?? today;
    final day = asked.isAfter(today) ? today : asked;
    final history = manager.history;
    final sessions = history.found;
    final searching = history.searching;
    final problem = history.problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            IconButton(
              onPressed: () => _go(addDays(day, -1)),
              tooltip: 'Día anterior',
              icon: const Icon(Icons.chevron_left),
            ),
            TextButton.icon(
              onPressed: () => _pick(context, day),
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(
                dayLabel(day, today: today),
                semanticsLabel:
                    '${dayLabel(day, today: today)}. Elegir otro día',
              ),
            ),
            IconButton(
              onPressed: day == today ? null : () => _go(addDays(day, 1)),
              tooltip: 'Día siguiente',
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: TextField(
              controller: _search,
              onChanged: (text) => history.search = text,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Buscar una mesa',
                helperText:
                    'Cada mesa está en el día en que se cerró. Si fue de '
                    'madrugada, mira el día siguiente.',
                helperMaxLines: 4,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searching
                    ? IconButton(
                        onPressed: () {
                          _search.clear();
                          history.search = '';
                        },
                        tooltip: 'Ver todas las mesas',
                        icon: const Icon(Icons.close),
                      )
                    : null,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (sessions == null)
          SizedBox(
            height: 320 * MediaQuery.textScalerOf(context).scale(1),
            child: LoadPlaceholder(
              what: 'el historial',
              failure: problem is ApiUnavailable ? problem : null,
              refused: problem is ApiError,
              loading: history.loading,
              onRetry: history.retry,
            ),
          )
        else if (sessions.isEmpty && !history.hasMore)
          EmptyState(
            icon: Icons.event_busy_outlined,
            title: searching
                ? 'Ninguna mesa con ese nombre ese día'
                : 'Ninguna mesa cerrada ese día',
            body: searching
                ? 'Prueba con otro día. Si la mesa ha cambiado de nombre, busca '
                      'el de ahora.'
                : 'Prueba con otro día.',
          )
        else ...[
          _Sessions(sessions: sessions, day: day),
          if (sessions.isNotEmpty) const SizedBox(height: 16),
          if (problem != null) ...[
            const Notice(
              tone: Tone.waiting,
              icon: Icons.cloud_off,
              title: 'No hemos podido cargar más',
              body: 'Lo que ya ves es correcto. Inténtalo otra vez.',
            ),
            const SizedBox(height: 12),
          ],
          if (history.hasMore || problem != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: history.loading ? null : history.loadMore,
                child: Text(
                  history.loading
                      ? (searching ? 'Buscando en todo el día…' : 'Cargando…')
                      : problem != null
                      ? 'Reintentar'
                      : 'Cargar más',
                ),
              ),
            )
          else
            Text(
              searching
                  ? '${sessions.length} de las ${history.sessions!.length} mesas '
                        'de ese día.'
                  : sessions.length == 1
                  ? 'Es la única mesa de ese día.'
                  : 'Son las ${sessions.length} mesas de ese día.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ],
    );
  }
}

class _Sessions extends StatelessWidget {
  const _Sessions({
    required this.sessions,
    required this.day,
    this.open = false,
  });

  final List<OrderSession> sessions;

  /// The one the page is about: what happened on another is dated.
  final DateTime day;

  /// Whether they show what was ordered without having to ask.
  final bool open;

  static const _cardWidth = 380.0;
  static const _gap = 12.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => TicketWall(
      columns:
          (constraints.maxWidth /
                  (_cardWidth * MediaQuery.textScalerOf(context).scale(1)))
              .floor()
              .clamp(1, 4),
      gap: _gap,
      children: [
        for (final session in sessions)
          _SessionCard(
            key: ValueKey(session.id),
            session: session,
            day: day,
            startsOpen: open,
          ),
      ],
    ),
  );
}

class _SessionCard extends StatefulWidget {
  const _SessionCard({
    super.key,
    required this.session,
    required this.day,
    required this.startsOpen,
  });

  final OrderSession session;
  final DateTime day;
  final bool startsOpen;

  @override
  State<_SessionCard> createState() => _SessionCardState();
}

class _SessionCardState extends State<_SessionCard> {
  late bool _open = widget.startsOpen;

  /// `a las 22:05`, or `el 23 de diciembre a las 22:05`
  String _at(DateTime time) {
    final day = spainDay(time);
    final date = day == widget.day ? '' : 'el ${dayAndMonth(day)} ';
    return '${date}a las ${formatTime(time)}';
  }

  static String _by(String? name) => name == null ? '' : ' por $name';

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final text = Theme.of(context).textTheme;
    final units = session.items.fold(0, (sum, item) => sum + item.quantity);
    return ManagerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              Heading(session.tableLabel, style: text.titleLarge),
              switch (session.status) {
                _ when session.rejected => const Tag(
                  icon: Icons.do_not_disturb_on_outlined,
                  label: 'Rechazada',
                  color: AppColors.danger,
                ),
                TableStatus.pending => const Tag(
                  icon: Icons.hourglass_top,
                  label: 'Por confirmar',
                  color: AppColors.waiting,
                ),
                TableStatus.open => const Tag(
                  icon: Icons.groups_outlined,
                  label: 'Abierta',
                  color: AppColors.ink,
                ),
                TableStatus.closed => const Tag(
                  icon: Icons.lock_outline,
                  label: 'Cerrada',
                  color: AppColors.inkSoft,
                ),
              },
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              'Primer pedido ${_at(session.createdAt)}',
              if (session.confirmedAt case final at?)
                'Confirmada ${_at(at)}'
                    '${_by(session.confirmedByName)}',
              if (session.closedAt case final at?)
                '${session.rejected ? 'Rechazada' : 'Cerrada'} ${_at(at)}'
                    '${_by(session.closedByName)}',
            ].join('\n'),
            style: text.bodyMedium,
          ),
          const SizedBox(height: 8),
          NameAndPrice(name: 'Total', price: formatEuros(session.totalCents)),
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              expanded: _open,
              child: TextButton.icon(
                onPressed: () => setState(() => _open = !_open),
                icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
                label: Text(
                  units == 1 ? '1 artículo' : '$units artículos',
                  semanticsLabel:
                      '${units == 1 ? '1 artículo' : '$units artículos'} de '
                      '${session.tableLabel}',
                ),
              ),
            ),
          ),
          if (_open)
            for (final order in session.orders) ...[
              const Divider(height: 21),
              Text(
                'Pedido de las ${formatTime(order.first.orderedAt)}',
                style: text.titleSmall,
              ),
              for (final item in order) _item(context, item, session),
            ],
        ],
      ),
    );
  }

  Widget _item(BuildContext context, SessionItem item, OrderSession session) =>
      MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OrderedItem(
                quantity: item.quantity,
                name: item.name,
                options: item.options,
                notes: item.notes,
              ),
              const SizedBox(height: 2),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      ItemStatusTag(
                        item.status,
                        unconfirmed: session.status == TableStatus.pending,
                      ),
                      if (item.servedAt case final at?)
                        Text('a las ${formatTime(at)}'),
                    ],
                  ),
                  // A cancelled item is not part of the total.
                  if (item.status != ItemStatus.cancelled)
                    Text(formatEuros(item.totalCents)),
                ],
              ),
            ],
          ),
        ),
      );
}
