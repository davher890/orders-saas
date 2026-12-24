import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../actions.dart';
import '../models.dart';
import '../staff_controller.dart';
import 'account_dialog.dart';
import 'parts.dart';
import 'station_view.dart';
import 'table_page.dart';
import 'tables_tab.dart';
import 'tasks_tab.dart';

/// The screens of each role, with the shift and the connection always in sight.
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.controller});

  final StaffController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final view = controller.view;
      final hasTabs = controller.role != StaffRole.station && view != null;
      // A phone on its side has no height to spare for a bar at the bottom.
      final low = MediaQuery.sizeOf(context).height < 480;
      // The back button of the phone returns to the list before leaving.
      return PopScope(
        canPop: controller.openedTable == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) controller.closeTableDetail();
        },
        child: Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                if (hasTabs && low) ...[
                  _sideNavigation(),
                  const VerticalDivider(width: 1),
                ],
                Expanded(
                  child: Column(
                    children: [
                      _Header(controller: controller),
                      if (view != null && !_Header.showsConnection(context))
                        _ConnectionBar(controller: controller),
                      Expanded(child: _content(view)),
                      _NoticeArea(actions: controller.actions),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: hasTabs && !low ? _navigation() : null,
        ),
      );
    },
  );

  Widget _content(StaffView? view) => switch (view) {
    null when !controller.started => const SizedBox.shrink(),
    null => _StationChoice(controller: controller),
    StaffView.tasks => TasksTab(controller: controller),
    StaffView.tables =>
      controller.openedTable == null
          ? TablesTab(controller: controller)
          : TablePage(controller: controller),
    StaffView.kitchen => _station(Station.kitchen),
    StaffView.bar => _station(Station.bar),
  };

  Widget _station(Station station) =>
      StationView(key: ValueKey(station), queue: controller.queues[station]!);

  Widget _navigation() => NavigationBar(
    selectedIndex: controller.views.indexOf(controller.view!),
    onDestinationSelected: (index) => controller.show(controller.views[index]),
    destinations: [
      for (final view in controller.views)
        FocusRing(
          child: NavigationDestination(
            icon: _icon(view),
            selectedIcon: _icon(view, selected: true),
            label: _tabs[view]!.label,
          ),
        ),
    ],
  );

  Widget _sideNavigation() => NavigationRail(
    selectedIndex: controller.views.indexOf(controller.view!),
    onDestinationSelected: (index) => controller.show(controller.views[index]),
    labelType: NavigationRailLabelType.all,
    scrollable: true,
    destinations: [
      for (final view in controller.views)
        NavigationRailDestination(
          icon: _icon(view),
          selectedIcon: _icon(view, selected: true),
          label: Text(_tabs[view]!.label),
        ),
    ],
  );

  static const _tabs = {
    StaffView.tasks: (
      label: 'Avisos',
      icon: Icons.notifications_none,
      selected: Icons.notifications,
    ),
    StaffView.tables: (
      label: 'Mesas',
      icon: Icons.table_bar_outlined,
      selected: Icons.table_bar,
    ),
    StaffView.kitchen: (
      label: 'Cocina',
      icon: Icons.soup_kitchen_outlined,
      selected: Icons.soup_kitchen,
    ),
    StaffView.bar: (
      label: 'Barra',
      icon: Icons.local_bar_outlined,
      selected: Icons.local_bar,
    ),
  };

  Widget _icon(StaffView view, {bool selected = false}) {
    final tab = _tabs[view]!;
    final icon = Icon(selected ? tab.selected : tab.icon);
    final open = controller.openTasks;
    if (view != StaffView.tasks || open == 0) return icon;
    return Builder(
      builder: (context) => Badge(
        backgroundColor: selected ? AppColors.accentSoft : AppColors.accent,
        textColor: selected ? AppColors.ink : AppColors.paper,
        // Beside the icon, not on top of it.
        offset: const Offset(13, -5),
        label: Text(
          '$open',
          textScaler: MediaQuery.textScalerOf(context)
              .clamp(maxScaleFactor: 1.3),
          semanticsLabel: '$open por aceptar',
        ),
        child: icon,
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.controller});

  final StaffController controller;

  /// With room for it, the connection goes here: what is below never moves.
  static bool showsConnection(BuildContext context) =>
      MediaQuery.sizeOf(context).width >=
      800 * MediaQuery.textScalerOf(context).scale(1);

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.paper,
      border: showsConnection(context)
          ? const Border(bottom: BorderSide(color: AppColors.line))
          : null,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: controller.role == StaffRole.station
                ? _StationTitle(controller: controller)
                : _ShiftSwitch(controller: controller),
          ),
          if (controller.view != null && showsConnection(context))
            Expanded(
              flex: 2,
              child: Align(
                alignment: Alignment.centerRight,
                heightFactor: 1,
                child: _ConnectionBar(controller: controller, inline: true),
              ),
            ),
          IconButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AccountDialog(controller: controller),
            ),
            tooltip: 'Tu cuenta',
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
    ),
  );
}

class _ShiftSwitch extends StatelessWidget {
  const _ShiftSwitch({required this.controller});

  final StaffController controller;

  Future<void> _toggle(BuildContext context) async {
    final onShift = controller.staff.onShift;
    final tasks = controller.myTasks;
    // An accidental tap here would silence every new task.
    if (onShift) {
      final goOn = await askFirst(
        context,
        title: '¿Terminar el turno?',
        body: [
          if (tasks.isNotEmpty)
            tasks.length == 1
                ? 'Tienes 1 aviso sin terminar (${tasks.single.tableLabel}). '
                      'Volverá a estar por aceptar.'
                : 'Tienes ${tasks.length} avisos sin terminar '
                      '(${{for (final task in tasks) task.tableLabel}.join(', ')}). '
                      'Volverán a estar por aceptar.',
          'Dejarás de recibir avisos. Si no queda nadie en turno, los clientes '
              'no podrán pedir.',
        ].join('\n\n'),
        yes: 'Terminar turno',
      );
      if (!goOn) return;
    }
    await controller.setShift(!onShift);
  }

  @override
  Widget build(BuildContext context) {
    final onShift = controller.staff.onShift;
    final busy = controller.changingShift;
    return Align(
      alignment: Alignment.centerLeft,
      child: FocusRing(
        child: MergeSemantics(
          child: Semantics(
            toggled: onShift,
            child: InkWell(
              onTap: busy ? null : () => _toggle(context),
              borderRadius: BorderRadius.circular(AppSizes.radius),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: AppSizes.touch),
                child: Padding(
                  padding: const EdgeInsets.only(left: 4, right: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Only the picture: the whole row is the control.
                      ExcludeSemantics(
                        child: ExcludeFocus(
                          child: IgnorePointer(
                            child: Switch(value: onShift, onChanged: (_) {}),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          busy
                              ? 'Cambiando turno…'
                              : onShift
                              ? 'En turno'
                              : 'Fuera de turno',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: onShift || busy
                                    ? AppColors.ink
                                    : AppColors.waiting,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StationTitle extends StatelessWidget {
  const _StationTitle({required this.controller});

  final StaffController controller;

  @override
  Widget build(BuildContext context) {
    final view = controller.view;
    final text = Theme.of(context).textTheme;
    final (title, other, otherLabel) = switch (view) {
      StaffView.kitchen => ('Cocina', StaffView.bar, 'Ir a Barra'),
      StaffView.bar => ('Barra', StaffView.kitchen, 'Ir a Cocina'),
      _ => (controller.staff.merchantName, null, ''),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Heading(title, style: text.headlineSmall),
          if (other != null)
            OutlinedButton.icon(
              onPressed: () => controller.show(other),
              icon: const Icon(Icons.swap_horiz),
              label: Text(otherLabel),
            ),
        ],
      ),
    );
  }
}

class _ConnectionBar extends StatelessWidget {
  const _ConnectionBar({required this.controller, this.inline = false});

  final StaffController controller;

  /// Inside the header, instead of a bar of its own.
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final from = controller.dataFrom;
    final (icon, label, failed) = switch (controller.connection) {
      Connection.online => (Icons.check_circle_outline, 'Conectado', false),
      Connection.connecting => (Icons.sync, 'Actualizando…', false),
      Connection.offline => (Icons.wifi_off, 'Sin conexión', true),
      Connection.serverDown => (
        Icons.cloud_off,
        'El servidor no responde',
        true,
      ),
    };
    final color = failed ? AppColors.waiting : AppColors.inkSoft;
    return Container(
      width: inline ? null : double.infinity,
      margin: EdgeInsets.symmetric(horizontal: inline ? 8 : 0),
      padding: EdgeInsets.symmetric(
        horizontal: inline ? 12 : 16,
        vertical: inline ? 0 : 4,
      ),
      decoration: BoxDecoration(
        color: failed ? AppColors.waitingSoft : AppColors.paper,
        borderRadius: inline ? BorderRadius.circular(AppSizes.radius) : null,
        border: inline
            ? null
            : Border(
                bottom: BorderSide(
                  color: failed ? AppColors.waiting : AppColors.line,
                ),
              ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Semantics(
            // Only the change is read out, not every update.
            liveRegion: failed,
            child: Tag(
              icon: icon,
              color: color,
              label: !failed
                  ? label
                  : from == null
                  ? '$label · Todavía sin datos'
                  : '$label · Datos de las ${formatTime(from)}',
            ),
          ),
          if (failed)
            TextButton(
              onPressed: controller.refreshing ? null : controller.refresh,
              child: Text(controller.refreshing ? 'Probando…' : 'Reintentar'),
            ),
        ],
      ),
    );
  }
}

/// The outcome of the last action, when the screen does not show it by itself.
class _NoticeArea extends StatelessWidget {
  const _NoticeArea({required this.actions});

  final StaffActions actions;

  @override
  Widget build(BuildContext context) {
    final notice = actions.notice;
    final (tone, icon) = switch (notice?.kind) {
      NoticeKind.done => (Tone.success, Icons.check_circle_outline),
      NoticeKind.problem when notice!.offline => (Tone.waiting, Icons.wifi_off),
      NoticeKind.problem => (Tone.danger, Icons.error_outline),
      NoticeKind.info || null => (Tone.info, Icons.info_outline),
    };
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      alignment: Alignment.topCenter,
      curve: Curves.easeOut,
      child: notice == null
          ? const SizedBox(width: double.infinity)
          : ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.35,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: ContentWidth(
                  child: Notice(
                    tone: tone,
                    icon: icon,
                    title: notice.title,
                    body: notice.body,
                    onClose: () => actions.dismiss(notice),
                    actions: [
                      if (notice.action case final action?)
                        OutlinedButton(
                          onPressed: () {
                            actions.dismiss(notice);
                            action.run();
                          },
                          child: Text(action.label),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// Which queue this tablet shows. Asked once.
class _StationChoice extends StatelessWidget {
  const _StationChoice({required this.controller});

  final StaffController controller;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading.page('¿Dónde está esta pantalla?'),
            const SizedBox(height: 8),
            Text(
              'Lo recordará. Puedes cambiarlo cuando quieras.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 20),
            for (final (view, icon, label) in const [
              (StaffView.kitchen, Icons.soup_kitchen_outlined, 'Cocina'),
              (StaffView.bar, Icons.local_bar_outlined, 'Barra'),
            ]) ...[
              FilledButton.icon(
                onPressed: () => controller.show(view),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(84),
                  textStyle: Theme.of(context).textTheme.headlineSmall,
                ),
                icon: Icon(icon, size: 32),
                label: Text(label),
              ),
              const SizedBox(height: 14),
            ],
          ],
        ),
      ),
    ),
  );
}
