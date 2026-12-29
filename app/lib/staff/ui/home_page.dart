import 'package:material_ui/material_ui.dart';

import '../../shared/format.dart';
import '../../shared/language.dart';
import '../../shared/theme.dart';
import '../../shared/widgets.dart';
import '../actions.dart';
import '../entry.dart';
import '../manager/manager_place.dart';
import '../manager/ui/manager_view.dart';
import '../models.dart';
import '../push_alerts.dart';
import '../staff_controller.dart';
import 'account_dialog.dart';
import 'parts.dart';
import 'pause_orders.dart';
import 'side_menu.dart';
import 'station_view.dart';
import 'table_page.dart';
import 'tables_tab.dart';
import 'tasks_tab.dart';

/// The screens of each role, with the shift and the connection always in sight.
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.controller, required this.entry});

  final StaffController controller;
  final Entry entry;

  /// Asks first if a form of the panel would be lost.
  Future<void> _leaveForm(VoidCallback go) async {
    if (await controller.manager?.mayLeave() ?? true) go();
  }

  void _show(StaffView view) => _leaveForm(() {
    // The way back to the start of the panel, from wherever in it.
    if (view == StaffView.manage) controller.manager!.go(ManagerPlace.home);
    controller.show(view);
  });

  /// Where the back button of the phone goes instead of closing the app.
  VoidCallback? get _back {
    if (controller.openedTable != null) return controller.closeTableDetail;
    if (controller.view != StaffView.manage) return null;
    final manager = controller.manager!;
    final parent = manager.place.parent;
    return parent == null ? null : () => _leaveForm(() => manager.go(parent));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final view = controller.view;
      final hasTabs = controller.role != StaffRole.station && view != null;
      // A phone on its side has no height to spare for a bar at the bottom.
      final low = MediaQuery.sizeOf(context).height < 480;
      final sideMenu = controller.manager != null && SideMenu.fits(context);
      final back = _back;
      // The back button of the phone returns to the list before leaving.
      return PopScope(
        canPop: back == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) back?.call();
        },
        child: Scaffold(
          body: SafeArea(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sideMenu) ...[
                  SideMenu(
                    controller: controller,
                    onShow: _show,
                    onGo: (place) => _leaveForm(() {
                      controller.manager!.go(place);
                      controller.show(StaffView.manage);
                    }),
                  ),
                  const VerticalDivider(width: 1),
                ] else if (hasTabs && low) ...[
                  _sideNavigation(),
                  const VerticalDivider(width: 1),
                ],
                Expanded(
                  child: Column(
                    children: [
                      _Header(
                        controller: controller,
                        entry: entry,
                        showsName: !sideMenu,
                      ),
                      if (view != null && !_Header.showsConnection(context))
                        _ConnectionBar(controller: controller),
                      if (controller.ordersPausedUntil case final until?)
                        PausedBar(controller: controller, until: until),
                      Expanded(
                        child: FocusTraversalGroup(child: _content(view)),
                      ),
                      _NoticeArea(actions: controller.actions),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: hasTabs && !low && !sideMenu
              ? _navigation(context)
              : null,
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
    StaffView.manage => ManagerView(
      controller: controller,
      manager: controller.manager!,
    ),
  };

  Widget _station(Station station) =>
      StationView(key: ValueKey(station), queue: controller.queues[station]!);

  Widget _navigation(BuildContext context) {
    // "Manage" is wider than «Gestión»: on the narrowest phones, with large text, its last
    // letter would go to another line.
    final tight =
        language.value == Language.en &&
        controller.views.contains(StaffView.manage) &&
        MediaQuery.widthOf(context) / controller.views.length < 68;
    final bar = NavigationBar(
      selectedIndex: controller.views.indexOf(controller.view!),
      onDestinationSelected: (index) => _show(controller.views[index]),
      destinations: [
        for (final view in controller.views)
          FocusRing(
            child: NavigationDestination(
              icon: StaffViewIcon(view, openTasks: controller.openTasks),
              selectedIcon: StaffViewIcon(
                view,
                openTasks: controller.openTasks,
                selected: true,
              ),
              label: staffTabs[view]!.label.shown,
            ),
          ),
      ],
    );
    return tight
        ? MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: bar)
        : bar;
  }

  Widget _sideNavigation() => NavigationRail(
    selectedIndex: controller.views.indexOf(controller.view!),
    onDestinationSelected: (index) => _show(controller.views[index]),
    labelType: NavigationRailLabelType.all,
    scrollable: true,
    destinations: [
      for (final view in controller.views)
        NavigationRailDestination(
          icon: StaffViewIcon(view, openTasks: controller.openTasks),
          selectedIcon: StaffViewIcon(
            view,
            openTasks: controller.openTasks,
            selected: true,
          ),
          label: Text(staffTabs[view]!.label.shown),
        ),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header({
    required this.controller,
    required this.entry,
    required this.showsName,
  });

  final StaffController controller;
  final Entry entry;

  /// Whether the name of the venue is nowhere else.
  final bool showsName;

  /// With room for it, the connection goes here: what is below never moves.
  static bool showsConnection(BuildContext context) =>
      MediaQuery.sizeOf(context).width >=
      800 * MediaQuery.textScalerOf(context).scale(1);

  @override
  Widget build(BuildContext context) {
    // With only one, there is nothing to mix up.
    final several = (entry.session.account?.merchants.length ?? 0) > 1;
    final merchantName = showsName && several
        ? controller.staff.merchantName
        : null;
    return DecoratedBox(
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
                  ? _StationTitle(
                      controller: controller,
                      merchantName: merchantName,
                    )
                  : _ShiftSwitch(
                      controller: controller,
                      merchantName: merchantName,
                    ),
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
            if (controller.view != null)
              PauseOrdersButton(controller: controller),
            IconButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    AccountDialog(controller: controller, entry: entry),
              ),
              tooltip: tr('Tu cuenta', 'Your account'),
              icon: const Icon(Icons.account_circle_outlined),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShiftSwitch extends StatelessWidget {
  const _ShiftSwitch({required this.controller, this.merchantName});

  final StaffController controller;
  final String? merchantName;

  Future<void> _toggle(BuildContext context) async {
    final onShift = controller.staff.onShift;
    final tasks = controller.myTasks;
    // An accidental tap here would silence every new task.
    if (onShift) {
      final nobodyLeft = tr(
        'Si no queda nadie en turno, los clientes no podrán pedir.',
        'If nobody is left on shift, customers will not be able to order.',
      );
      final goOn = await askFirst(
        context,
        title: tr('¿Terminar el turno?', 'End your shift?'),
        body: [
          if (tasks.isNotEmpty)
            tasks.length == 1
                ? tr(
                    'Tienes 1 aviso sin terminar (${tasks.single.tableLabel}). '
                        'Volverá a estar por aceptar.',
                    'You have 1 unfinished alert (${tasks.single.tableLabel}). It will be waiting to be accepted again.',
                  )
                : tr(
                    'Tienes ${tasks.length} avisos sin terminar '
                        '(${{for (final task in tasks) task.tableLabel}.join(', ')}). '
                        'Volverán a estar por aceptar.',
                    'You have ${tasks.length} unfinished alerts (${{for (final task in tasks) task.tableLabel}.join(', ')}). They will be waiting to be accepted again.',
                  ),
          controller.role == StaffRole.manager &&
                  // The server may have this phone, even if not checked yet.
                  const {
                    PushState.on,
                    PushState.pending,
                  }.contains(controller.push?.state)
              ? tr(
                  'Solo te avisaremos de lo que lleve 2 minutos sin aceptar. '
                      '$nobodyLeft',
                  'We will only alert you to what nobody has accepted for 2 minutes. $nobodyLeft',
                )
              : tr(
                  'Dejarás de recibir avisos. $nobodyLeft',
                  'You will stop receiving alerts. $nobodyLeft',
                ),
        ].join('\n\n'),
        yes: tr('Terminar turno', 'End shift'),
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
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              busy
                                  ? tr('Cambiando turno…', 'Updating shift…')
                                  : onShift
                                  ? tr('En turno', 'On shift')
                                  : tr('Fuera de turno', 'Off shift'),
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: onShift || busy
                                        ? AppColors.ink
                                        : AppColors.waiting,
                                  ),
                            ),
                            if (merchantName case final name?)
                              Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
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
  const _StationTitle({required this.controller, this.merchantName});

  final StaffController controller;
  final String? merchantName;

  @override
  Widget build(BuildContext context) {
    final view = controller.view;
    final text = Theme.of(context).textTheme;
    final (title, other, otherLabel) = switch (view) {
      StaffView.kitchen => (
        tr('Cocina', 'Kitchen'),
        StaffView.bar,
        tr('Ir a Barra', 'Go to Bar'),
      ),
      StaffView.bar => (
        tr('Barra', 'Bar'),
        StaffView.kitchen,
        tr('Ir a Cocina', 'Go to Kitchen'),
      ),
      _ => (controller.staff.merchantName, null, ''),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading(title, style: text.headlineSmall),
              // Before choosing the station, it is the title.
              if (merchantName case final name? when other != null)
                Text(name, style: text.bodySmall),
            ],
          ),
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
      Connection.online => (
        Icons.check_circle_outline,
        tr('Conectado', 'Connected'),
        false,
      ),
      Connection.connecting => (
        Icons.sync,
        tr('Actualizando…', 'Refreshing…'),
        false,
      ),
      Connection.offline => (
        Icons.wifi_off,
        tr('Sin conexión', 'No connection'),
        true,
      ),
      Connection.serverDown => (
        Icons.cloud_off,
        tr('El servidor no responde', 'The server is not answering'),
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
                  ? tr('$label · Todavía sin datos', '$label · No data yet')
                  : tr(
                      '$label · Datos de las ${formatTime(from)}',
                      '$label · Data from ${formatTime(from)}',
                    ),
            ),
          ),
          if (failed)
            TextButton(
              onPressed: controller.refreshing ? null : controller.refresh,
              child: Text(
                controller.refreshing
                    ? tr('Probando…', 'Trying…')
                    : tr('Reintentar', 'Try again'),
                style: actionText,
              ),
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
                    title: notice.title.shown,
                    body: notice.body?.shown,
                    onClose: () => actions.dismiss(notice),
                    actions: [
                      if (notice.action case final action?)
                        OutlinedButton(
                          onPressed: () {
                            actions.dismiss(notice);
                            action.run();
                          },
                          child: Text(action.label.shown),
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
            Heading.page(
              tr('¿Dónde está esta pantalla?', 'Where is this screen?'),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'Lo recordará. Puedes cambiarlo cuando quieras.',
                'It will be remembered. You can change it whenever you like.',
              ),
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 20),
            for (final (view, icon, label) in [
              (
                StaffView.kitchen,
                Icons.soup_kitchen_outlined,
                tr('Cocina', 'Kitchen'),
              ),
              (StaffView.bar, Icons.local_bar_outlined, tr('Barra', 'Bar')),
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
