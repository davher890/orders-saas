import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../models.dart';
import '../staff_controller.dart';
import 'parts.dart';
import 'push_view.dart';

/// What has to be done now: mine, free for anyone, and what others are doing.
/// Mine go first: they are what this person has in their hands.
class TasksTab extends StatelessWidget {
  const TasksTab({super.key, required this.controller});

  final StaffController controller;

  @override
  Widget build(BuildContext context) {
    final list = controller.tasks.data;
    if (list == null) {
      return FeedPlaceholder(feed: controller.tasks, what: 'los avisos');
    }
    final text = Theme.of(context).textTheme;
    final open = <StaffTask>[], mine = <StaffTask>[], others = <StaffTask>[];
    for (final task in list.tasks) {
      // What this person has just delivered never looks free.
      final section =
          task.isMine || task.isOpen && controller.isDelivering(task)
          ? mine
          : task.isOpen
          ? open
          : others;
      section.add(task);
    }
    final offersPush =
        (controller.push?.showsCard ?? false) &&
        (controller.staff.onShift || controller.role == StaffRole.manager);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 32),
      child: SteadyTaps(
        order: [
          if (offersPush) 'push',
          for (final task in mine) 'mine:${task.id}',
          for (final task in open) 'open:${task.id}',
          for (final task in others) 'other:${task.id}',
        ],
        child: ContentWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!controller.staff.onShift) ...[
                Notice(
                  tone: Tone.info,
                  icon: Icons.schedule,
                  title: 'Estás fuera de turno',
                  body:
                      'Puedes ver los avisos, pero para aceptarlos tienes que '
                      'empezar tu turno.',
                  actions: [
                    FilledButton(
                      onPressed: controller.changingShift
                          ? null
                          : () => controller.setShift(true),
                      child: const Text('Empezar turno'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],
              if (offersPush) ...[
                PushCard(controller: controller),
                const SizedBox(height: 18),
              ],
              if (mine.isNotEmpty) ...[
                Heading('Míos · ${mine.length}'),
                const SizedBox(height: 12),
                for (final task in mine) _card(task),
                const SizedBox(height: 16),
              ],
              Semantics(
                liveRegion: true,
                child: Heading.page(
                  open.isEmpty
                      ? 'Nada por aceptar'
                      : 'Por aceptar · ${open.length}',
                ),
              ),
              const SizedBox(height: 12),
              if (open.isEmpty)
                Text(
                  'Deja la app abierta: los nuevos aparecen solos.',
                  style: text.bodyLarge,
                ),
              for (final task in open) _card(task),
              if (others.isNotEmpty) ...[
                const SizedBox(height: 16),
                Heading('De otras personas', style: text.titleLarge),
                const SizedBox(height: 10),
                Sheet(
                  children: [
                    for (final task in others)
                      _OtherTask(
                        key: ValueKey(task.id),
                        task: task,
                        controller: controller,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(StaffTask task) => Padding(
    key: ValueKey(task.id),
    padding: const EdgeInsets.only(bottom: 14),
    child: _TaskCard(task: task, controller: controller),
  );
}

(String, IconData) _kindOf(StaffTask task) => switch (task.kind) {
  TaskKind.confirmSession => ('Confirmar mesa', Icons.how_to_reg_outlined),
  TaskKind.deliver => (
    switch (task.station) {
      Station.kitchen => 'Llevar de cocina',
      Station.bar => 'Llevar de barra',
      null => 'Llevar a la mesa',
    },
    Icons.room_service_outlined,
  ),
  TaskKind.bill => ('Cobrar', Icons.receipt_long_outlined),
};

/// How long it has been waiting. It stands out once it is later than the goals
/// of docs/diseno.md, section 12.
class _Age extends StatelessWidget {
  const _Age({required this.task, required this.age, required this.color});

  final StaffTask task;
  final Duration age;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    final late =
        age >=
        switch (task.kind) {
          TaskKind.confirmSession => const Duration(minutes: 2),
          TaskKind.deliver || TaskKind.bill => const Duration(minutes: 3),
        };
    if (!late) return Text(ageText(age), style: style?.copyWith(color: color));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.waitingSoft,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Tag(
        icon: Icons.alarm,
        label: ageText(age),
        color: AppColors.waiting,
        style: style,
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.task, required this.controller});

  final StaffTask task;
  final StaffController controller;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (kind, icon) = _kindOf(task);
    final isNew = task.isOpen && controller.isNewTask(task);
    final delivering = controller.isDelivering(task);
    // Free tasks have a dark head: they must stand out from arm's length.
    final free = task.isOpen && !delivering;
    final onHead = free ? AppColors.paper : AppColors.ink;
    return Material(
      color: delivering ? AppColors.successSoft : AppColors.paper,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppSizes.radius),
        side: BorderSide(
          color: isNew ? AppColors.waitingBright : AppColors.ink,
          width: isNew ? 4 : 2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: free
                ? AppColors.ink
                : delivering
                ? AppColors.successSoft
                : AppColors.infoSoft,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: MergeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Tag(
                          icon: icon,
                          label: kind,
                          color: onHead,
                          style: text.titleMedium,
                        ),
                        if (isNew) const NewBadge(),
                      ],
                    ),
                    const SizedBox(height: 2),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: 14,
                        children: [
                          Text(
                            task.tableLabel,
                            style: text.headlineMedium?.copyWith(color: onHead),
                          ),
                          _Age(
                            task: task,
                            age: controller.tasks.ageOf(task.createdAt),
                            color: onHead,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          for (final item in task.items)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: _item(item),
            ),
          if (task.kind == TaskKind.bill)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: _Bill(task, controller.tasks.data!.currency),
            ),
          if (_hint(task) case final hint?)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: hint,
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: TaskButtons(task: task, controller: controller),
          ),
        ],
      ),
    );
  }
}

/// What to charge, and how.
class _Bill extends StatelessWidget {
  const _Bill(this.task, this.currency);

  final StaffTask task;
  final Currency currency;

  @override
  Widget build(BuildContext context) => NameAndPrice(
    name: task.paymentMethod?.label ?? 'Total',
    price: currency.format(task.totalCents ?? 0),
  );
}

Widget _item(TaskItem item) => OrderedItem(
  quantity: item.quantity,
  name: item.name,
  options: item.options,
  notes: item.notes,
);

/// Whether something here comes from a phone that joined later.
Widget? _hint(StaffTask task) {
  final fromNew = task.items.where((item) => item.firstOrderOfNewPhone);
  if (fromNew.isEmpty) return null;
  return NewPhoneHint(
    only: fromNew.length == task.items.length
        ? null
        : [for (final item in fromNew) '${item.quantity} × ${item.name}']
              .join(', '),
  );
}

class _OtherTask extends StatelessWidget {
  const _OtherTask({super.key, required this.task, required this.controller});

  final StaffTask task;
  final StaffController controller;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (kind, _) = _kindOf(task);
    return Container(
      color: controller.isDelivering(task) ? AppColors.successSoft : null,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${task.tableLabel} · ${task.claimedBy!.name ?? 'Otra persona'}',
                  style: text.titleMedium,
                ),
                Text(
                  '$kind · ${ageText(controller.tasks.ageOf(task.createdAt))}',
                  style: text.bodyMedium,
                ),
              ],
            ),
          ),
          if (controller.role == StaffRole.manager) ...[
            const SizedBox(height: 10),
            for (final item in task.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _item(item),
              ),
            if (task.kind == TaskKind.bill)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _Bill(task, controller.tasks.data!.currency),
              ),
            if (_hint(task) case final hint?)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: hint),
            TaskButtons(task: task, controller: controller),
          ],
        ],
      ),
    );
  }
}

/// What this person can do with a task.
class TaskButtons extends StatelessWidget {
  const TaskButtons({super.key, required this.task, required this.controller});

  final StaffTask task;
  final StaffController controller;

  Future<void> _reject(BuildContext context) async {
    if (await askReject(context, task.tableLabel)) {
      await controller.rejectTable(task.sessionId, task.tableLabel);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = controller.isTaskBusy(task);
    VoidCallback? unlessBusy(VoidCallback action) => busy ? null : action;

    if (controller.isDelivering(task)) {
      // As high as the two rows it replaces: nothing moves.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          controller.canUndoDelivery(task)
              ? OutlinedButton.icon(
                  onPressed: () => controller.undoDelivery(task),
                  icon: const Icon(Icons.undo),
                  label: const Text('Deshacer'),
                )
              : const OutlinedButton(onPressed: null, child: Text('Enviando…')),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppSizes.touch),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  liveRegion: true,
                  child: const Tag(
                    icon: Icons.check,
                    label: 'Entregado',
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(height: 8),
                if (controller.canUndoDelivery(task)) const UndoCountdown(),
              ],
            ),
          ),
        ],
      );
    }

    if (task.isOpen) {
      if (!controller.staff.onShift) {
        return Text(
          'Empieza tu turno para aceptarlo.',
          style: Theme.of(context).textTheme.bodyMedium,
        );
      }
      return SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: unlessBusy(() => controller.claim(task)),
          child: Text(busy ? 'Aceptando…' : 'Aceptar'),
        ),
      );
    }

    final (label, action) = switch (task.kind) {
      TaskKind.deliver => ('Entregado', () => controller.complete(task)),
      TaskKind.confirmSession => (
        'Confirmar mesa',
        () => controller.confirmTable(task.sessionId, task.tableLabel),
      ),
      // Closing the table there finishes it.
      TaskKind.bill => (
        'Ver la mesa y cobrar',
        () => controller.goToTable(task.sessionId),
      ),
    };
    final icon = Icon(
      task.kind == TaskKind.bill ? Icons.arrow_forward : Icons.check,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A manager can finish the tasks of others, but it is not their main job.
        task.isMine
            ? FilledButton.icon(
                onPressed: unlessBusy(action),
                icon: icon,
                label: Text(label),
              )
            : OutlinedButton.icon(
                onPressed: unlessBusy(action),
                icon: icon,
                label: Text(label),
              ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 16,
          runSpacing: 10,
          children: [
            TextButton(
              onPressed: unlessBusy(() => controller.release(task)),
              child: Text(
                task.isMine ? 'Dejar para otro' : 'Liberar aviso',
                style: actionText,
              ),
            ),
            if (task.kind == TaskKind.confirmSession)
              OutlinedButton(
                onPressed: unlessBusy(() => _reject(context)),
                child: const Text('Rechazar'),
              ),
          ],
        ),
      ],
    );
  }
}
