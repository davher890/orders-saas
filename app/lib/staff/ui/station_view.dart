import 'package:material_ui/material_ui.dart';

import '../../shared/item_status.dart';
import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../models.dart';
import '../station_queue.dart';
import 'parts.dart';
import 'ticket_wall.dart';

/// The queue of the kitchen or the bar. Made to be read from a metre away.
class StationView extends StatelessWidget {
  const StationView({super.key, required this.queue});

  final StationQueue queue;

  /// Enough for a state and both buttons in one line: "Listo" must not move.
  static const _ticketWidth = 360.0;
  static const _gap = 12.0;

  /// From here on, what is ready has its own column.
  static const _wide = 900.0;

  @override
  Widget build(BuildContext context) {
    if (queue.feed.data == null) {
      return FeedPlaceholder(
        feed: queue.feed,
        what: tr('los pedidos', 'the orders'),
      );
    }
    final toCollect = queue.toCollect;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _wide) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(_gap, 14, _gap, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _toPrepare(context, constraints.maxWidth),
                if (toCollect.isNotEmpty) ...[
                  const SizedBox(height: 26),
                  _ToCollect(toCollect),
                ],
              ],
            ),
          );
        }
        final side = constraints.maxWidth * 0.27;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: SingleChildScrollView(
                primary: true,
                padding: const EdgeInsets.fromLTRB(_gap, 14, _gap, 32),
                child: _toPrepare(context, constraints.maxWidth - side),
              ),
            ),
            Container(
              width: side,
              decoration: const BoxDecoration(
                border: Border(left: BorderSide(color: AppColors.outline)),
              ),
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(_gap, 14, _gap, 32),
                child: _ToCollect(toCollect),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _toPrepare(BuildContext context, double available) {
    final tickets = queue.toPrepare;
    final text = Theme.of(context).textTheme;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // A phone on its side is as wide as a tablet, but it is held in the hand.
    final large =
        available >= 600 && MediaQuery.sizeOf(context).shortestSide >= 600;
    final columns = (available / (_ticketWidth * scale)).floor().clamp(1, 6);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          liveRegion: true,
          child: Heading.page(
            tickets.isEmpty
                ? tr('Nada por preparar', 'Nothing to prepare')
                : tr(
                    'Por preparar · ${tickets.length}',
                    'To prepare · ${tickets.length}',
                  ),
          ),
        ),
        const SizedBox(height: 12),
        if (tickets.isEmpty)
          Text(
            tr(
              'Los pedidos nuevos aparecen aquí solos.',
              'New orders appear here on their own.',
            ),
            style: text.bodyLarge,
          ),
        SteadyTaps(
          order: [for (final ticket in tickets) ticket.orderId],
          child: TicketWall(
            columns: columns,
            gap: _gap,
            children: [
              for (final ticket in tickets)
                _TicketCard(
                  key: ValueKey(ticket.orderId),
                  ticket: ticket,
                  queue: queue,
                  large: large,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TicketCard extends StatelessWidget {
  const _TicketCard({
    super.key,
    required this.ticket,
    required this.queue,
    required this.large,
  });

  final Ticket ticket;
  final StationQueue queue;

  /// On a tablet, which is read from further away than a phone.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isNew = queue.isNew(ticket);
    return Material(
      color: AppColors.paper,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSizes.radius),
        side: BorderSide(
          color: isNew ? AppColors.waitingBright : AppColors.ink,
          width: isNew ? 5 : 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: AppColors.ink,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: MergeSemantics(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      ticket.tableLabel,
                      style: (large ? text.headlineMedium : text.headlineSmall)
                          ?.copyWith(color: AppColors.paper),
                    ),
                    if (isNew) const NewBadge(),
                    Text(
                      ageText(queue.feed.ageOf(ticket.arrivedAt)),
                      style: text.titleLarge?.copyWith(color: AppColors.paper),
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (final (index, item) in ticket.items.indexed) ...[
            if (index > 0) const Divider(color: AppColors.outline),
            _Item(
              key: ValueKey(item.id),
              item: item,
              queue: queue,
              large: large,
            ),
          ],
          if (ticket.items.length > 1) _wholeTicket(),
        ],
      ),
    );
  }

  Widget _wholeTicket() {
    final phases = [for (final item in ticket.items) queue.phaseOf(item)];
    int count(ItemPhase phase) =>
        phases.where((other) => other == phase).length;
    final canStart = count(ItemPhase.pending) > 0;
    final canFinish = canStart || count(ItemPhase.preparing) > 0;
    final canUndo = count(ItemPhase.undoable) > 1;
    if (!canFinish && !canUndo) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: const BoxDecoration(
        color: AppColors.background,
        border: Border(top: BorderSide(color: AppColors.ink, width: 2)),
      ),
      child: Wrap(
        alignment: WrapAlignment.end,
        spacing: large ? 20 : 12,
        runSpacing: 10,
        children: [
          if (canUndo)
            OutlinedButton.icon(
              onPressed: () => queue.undo(ticket.itemIds),
              icon: const Icon(Icons.undo),
              label: Text(tr('Deshacer todo', 'Undo all')),
            ),
          if (canStart)
            OutlinedButton(
              onPressed: () => queue.start(ticket.itemIds),
              child: Text(tr('Empezar todo', 'Start all')),
            ),
          if (canFinish)
            FilledButton(
              onPressed: () => queue.ready(ticket.itemIds),
              child: Text(tr('Todo listo', 'All ready')),
            ),
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({
    super.key,
    required this.item,
    required this.queue,
    required this.large,
  });

  final StationItem item;
  final StationQueue queue;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final phase = queue.phaseOf(item);
    final ids = [item.id];
    final working = phase == ItemPhase.preparing || phase == ItemPhase.starting;
    final finishing =
        phase == ItemPhase.undoable || phase == ItemPhase.sendingReady;
    return ColoredBox(
      color: finishing
          ? AppColors.successSoft
          : working
          ? AppColors.infoSoft
          : AppColors.paper,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                OrderedItem(
                  quantity: item.quantity,
                  name: item.name,
                  options: item.options,
                  notes: item.notes,
                  nameStyle: large ? text.headlineMedium : text.headlineSmall,
                  detailStyle: large
                      ? text.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w400,
                        )
                      : text.titleLarge?.copyWith(fontWeight: FontWeight.w400),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      ItemStatusTag(
                        finishing
                            ? ItemStatus.ready
                            : working
                            ? ItemStatus.preparing
                            : ItemStatus.pending,
                        style: large ? text.titleMedium : null,
                      ),
                      Wrap(
                        // Far enough apart for wet or busy hands.
                        spacing: large ? 20 : 12,
                        runSpacing: 8,
                        children: _buttons(phase, ids),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (phase == ItemPhase.undoable) const UndoCountdown(),
        ],
      ),
    );
  }

  ButtonStyle? get _size =>
      large ? ButtonStyle(minimumSize: _largeButton) : null;
  static const _largeButton = WidgetStatePropertyAll(Size(88, 60));

  /// "Listo" is always last and does not move when "Empezar" goes away.
  List<Widget> _buttons(ItemPhase phase, List<String> ids) {
    final label = '${item.quantity} × ${item.name}';
    return switch (phase) {
      ItemPhase.pending || ItemPhase.starting || ItemPhase.preparing => [
        if (phase == ItemPhase.pending)
          OutlinedButton(
            style: _size,
            onPressed: () => queue.start(ids),
            child: Text(
              tr('Empezar', 'Start'),
              semanticsLabel: tr('Empezar $label', 'Start $label'),
            ),
          ),
        FilledButton(
          style: _size,
          onPressed: phase == ItemPhase.starting
              ? null
              : () => queue.ready(ids),
          child: Text(
            tr('Listo', 'Ready'),
            semanticsLabel: tr('Listo $label', 'Ready $label'),
          ),
        ),
      ],
      ItemPhase.undoable => [
        OutlinedButton.icon(
          style: _size,
          onPressed: () => queue.undo(ids),
          icon: const Icon(Icons.undo),
          label: Text(
            tr('Deshacer', 'Undo'),
            semanticsLabel: tr('Deshacer $label', 'Undo $label'),
          ),
        ),
      ],
      ItemPhase.sendingReady => [
        OutlinedButton(
          onPressed: null,
          child: Text(tr('Enviando…', 'Sending…')),
        ),
      ],
      ItemPhase.ready => const [],
    };
  }
}

/// Ready, until a waiter serves it.
class _ToCollect extends StatelessWidget {
  const _ToCollect(this.tickets);

  final List<Ticket> tickets;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(
          tr(
            'Para recoger · ${tickets.length}',
            'To pick up · ${tickets.length}',
          ),
        ),
        const SizedBox(height: 12),
        if (tickets.isEmpty)
          Text(tr('Nada esperando.', 'Nothing waiting.'), style: text.bodyLarge)
        else
          Sheet(
            children: [
              for (final ticket in tickets)
                MergeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ticket.tableLabel, style: text.headlineSmall),
                        for (final item in ticket.items)
                          // Whoever takes it needs to tell two coffees apart,
                          // and to know which one is for an allergy.
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: OrderedItem(
                              quantity: item.quantity,
                              name: item.name,
                              options: item.options,
                              notes: item.notes,
                            ),
                          ),
                        const SizedBox(height: 8),
                        const ItemStatusTag(ItemStatus.ready),
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
