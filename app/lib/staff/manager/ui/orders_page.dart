import 'package:material_ui/material_ui.dart';

import '../../../shared/api_client.dart';
import '../../../shared/format.dart';
import '../../../shared/item_status.dart';
import '../../../shared/language.dart';
import '../../../shared/theme.dart';
import '../../../shared/widgets.dart';
import '../../models.dart';
import '../../ui/parts.dart';
import '../../ui/ticket_wall.dart';
import '../days.dart';
import '../manager_controller.dart';
import '../manager_models.dart';
import '../manager_place.dart';
import 'day_picker.dart';
import 'manager_parts.dart';

/// The tables being attended now, or those closed on one day.
class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key, required this.manager});

  final ManagerController manager;

  @override
  Widget build(BuildContext context) {
    final inHistory = manager.place.page == ManagerPage.history;
    return ManagerScaffold(
      title: tr('Pedidos', 'Orders'),
      back: (
        label: tr('Gestión', 'Manage'),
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
              label: tr('En curso', 'In progress'),
              single: true,
              picked: !inHistory,
              onPressed: () =>
                  manager.go(const ManagerPlace(ManagerPage.orders)),
            ),
            PickButton(
              label: tr('Historial', 'History'),
              single: true,
              picked: inHistory,
              onPressed: () => manager.go(const ManagerPlace.history()),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          tr(
            'Solo incluye lo pedido con el QR y los totales son orientativos. El '
                'ticket oficial es el del TPV.',
            'It only includes what was ordered with the QR code, and the totals are a guide. The official receipt is the one from the till.',
          ),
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
        child: FeedPlaceholder(
          feed: feed,
          what: tr('los pedidos', 'the orders'),
        ),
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
            title: tr(
              'Puede que esto no esté al día',
              'This may be out of date',
            ),
            body: tr(
              'Son los datos de las ${from == null ? '' : formatTime(from)}. '
                  'Lo seguimos intentando.',
              'This is the data from ${from == null ? '' : formatTime(from)}. We are still trying.',
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (sessions.isEmpty)
          EmptyState(
            icon: Icons.receipt_long_outlined,
            title: tr('Ninguna mesa con pedidos', 'No tables with orders'),
            body: tr(
              'Cuando alguien pida con el QR de su mesa, aparecerá aquí.',
              'When someone orders with the QR code on their table, it will appear here.',
            ),
          )
        else
          _Sessions(
            sessions: sessions,
            currency: feed.data!.currency,
            day: manager.today,
            open: true,
          ),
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
        DayPicker(day: day, today: today, onChanged: _go),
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
                labelText: tr('Buscar una mesa', 'Search for a table'),
                helperText: tr(
                  'Cada mesa está en el día en que se cerró. Si fue de '
                      'madrugada, mira el día siguiente.',
                  'Each table is under the day it was closed. If that was after midnight, look at the next day.',
                ),
                helperMaxLines: 4,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searching
                    ? IconButton(
                        onPressed: () {
                          _search.clear();
                          history.search = '';
                        },
                        tooltip: tr(
                          'Ver todas las mesas',
                          'See all the tables',
                        ),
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
              what: tr('el historial', 'the history'),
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
                ? tr(
                    'Ninguna mesa con ese nombre ese día',
                    'No tables with that name that day',
                  )
                : tr(
                    'Ninguna mesa cerrada ese día',
                    'No tables closed that day',
                  ),
            body: searching
                ? tr(
                    'Prueba con otro día. Si la mesa ha cambiado de nombre, busca '
                        'el de ahora.',
                    'Try another day. If the table has been renamed, search for its current name.',
                  )
                : tr('Prueba con otro día.', 'Try another day.'),
          )
        else ...[
          _Sessions(sessions: sessions, currency: history.currency, day: day),
          if (sessions.isNotEmpty) const SizedBox(height: 16),
          if (problem != null) ...[
            Notice(
              tone: Tone.waiting,
              icon: Icons.cloud_off,
              title: tr('No hemos podido cargar más', 'We could not load more'),
              body: tr(
                'Lo que ya ves es correcto. Inténtalo otra vez.',
                'What you already see is correct. Try again.',
              ),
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
                      ? (searching
                            ? tr(
                                'Buscando en todo el día…',
                                'Searching the whole day…',
                              )
                            : tr('Cargando…', 'Loading…'))
                      : problem != null
                      ? tr('Reintentar', 'Try again')
                      : tr('Cargar más', 'Load more'),
                ),
              ),
            )
          else
            Text(
              searching
                  ? tr(
                      '${sessions.length} de las ${history.sessions!.length} mesas '
                          'de ese día.',
                      '${sessions.length} of the ${history.sessions!.length} tables that day.',
                    )
                  : sessions.length == 1
                  ? tr(
                      'Es la única mesa de ese día.',
                      'It is the only table that day.',
                    )
                  : tr(
                      'Son las ${sessions.length} mesas de ese día.',
                      'These are the ${sessions.length} tables that day.',
                    ),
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
    required this.currency,
    required this.day,
    this.open = false,
  });

  final List<OrderSession> sessions;
  final Currency currency;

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
            currency: currency,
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
    required this.currency,
    required this.day,
    required this.startsOpen,
  });

  final OrderSession session;
  final Currency currency;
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
    final date = day == widget.day
        ? ''
        : tr('el ${dayAndMonth(day)} ', 'on ${dayAndMonth(day)} ');
    return tr(
      '${date}a las ${formatTime(time)}',
      '${date}at ${formatTime(time)}',
    );
  }

  static String _by(String? name) =>
      name == null ? '' : tr(' por $name', ' by $name');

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
                _ when session.rejected => Tag(
                  icon: Icons.do_not_disturb_on_outlined,
                  label: tr('Rechazada', 'Rejected'),
                  color: AppColors.danger,
                ),
                TableStatus.pending => Tag(
                  icon: Icons.hourglass_top,
                  label: tr('Por confirmar', 'To be confirmed'),
                  color: AppColors.waiting,
                ),
                TableStatus.open => Tag(
                  icon: Icons.groups_outlined,
                  label: tr('Abierta', 'Open'),
                  color: AppColors.ink,
                ),
                TableStatus.closed => Tag(
                  icon: Icons.lock_outline,
                  label: tr('Cerrada', 'Closed'),
                  color: AppColors.inkSoft,
                ),
              },
            ],
          ),
          const SizedBox(height: 6),
          Text(
            [
              tr(
                'Primer pedido ${_at(session.createdAt)}',
                'First order ${_at(session.createdAt)}',
              ),
              if (session.confirmedAt case final at?)
                tr(
                  'Confirmada ${_at(at)}'
                      '${_by(session.confirmedByName)}',
                  'Confirmed ${_at(at)}${_by(session.confirmedByName)}',
                ),
              if (session.closedAt case final at?)
                tr(
                  '${session.rejected ? 'Rechazada' : 'Cerrada'} ${_at(at)}'
                      '${_by(session.closedByName)}',
                  '${session.rejected ? 'Rejected' : 'Closed'} ${_at(at)}${_by(session.closedByName)}',
                ),
            ].join('\n'),
            style: text.bodyMedium,
          ),
          const SizedBox(height: 8),
          NameAndPrice(
            name: tr('Total', 'Total'),
            price: widget.currency.format(session.totalCents),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              expanded: _open,
              child: TextButton.icon(
                onPressed: () => setState(() => _open = !_open),
                icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
                label: Text(
                  units == 1
                      ? tr('1 artículo', '1 item')
                      : tr('$units artículos', '$units items'),
                  semanticsLabel: tr(
                    '${units == 1 ? '1 artículo' : '$units artículos'} de '
                        '${session.tableLabel}',
                    '${units == 1 ? '1 item' : '$units items'} of ${session.tableLabel}',
                  ),
                ),
              ),
            ),
          ),
          if (_open)
            for (final order in session.orders) ...[
              const Divider(height: 21),
              Text(
                tr(
                  'Pedido de las ${formatTime(order.first.orderedAt)}',
                  'Order from ${formatTime(order.first.orderedAt)}',
                ),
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
                        Text(
                          tr('a las ${formatTime(at)}', 'at ${formatTime(at)}'),
                        ),
                    ],
                  ),
                  // A cancelled item is not part of the total.
                  if (item.status != ItemStatus.cancelled)
                    Text(widget.currency.format(item.totalCents)),
                ],
              ),
            ],
          ),
        ),
      );
}
