import 'dart:async';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import '../shared/key_value_store.dart';
import '../shared/language.dart';
import 'actions.dart';
import 'arrivals.dart';
import 'bill_split.dart';
import 'close_table.dart';
import 'device.dart';
import 'feed.dart';
import 'manager/manager_api.dart';
import 'manager/manager_controller.dart';
import 'manager/manager_place.dart';
import 'merchant_access.dart';
import 'models.dart';
import 'push_alerts.dart';
import 'staff_api.dart';
import 'staff_session.dart';
import 'station_queue.dart';
import 'undo_window.dart';

enum StaffView { tasks, tables, kitchen, bar, manage }

enum Connection {
  /// Nothing recent to show yet.
  connecting,
  online,
  offline,

  /// There is a connection, but the server fails.
  serverDown,
}

/// All the state of the app for one signed-in person at one venue.
class StaffController extends ChangeNotifier {
  StaffController({
    required this._access,
    required this.device,
    required this._preferences,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _api = StaffApi(_access),
       role = _access.member!.role {
    _access.addListener(notifyListeners);
    actions.addListener(notifyListeners);
    for (final feed in _feeds) {
      feed.addListener(notifyListeners);
    }
    for (final queue in queues.values) {
      queue.addListener(notifyListeners);
    }
    manager?.addListener(notifyListeners);
    push?.addListener(notifyListeners);
  }

  static const _stationKey = 'staff.station';
  static const _areaKey = 'staff.area';

  final MerchantAccess _access;
  final StaffApi _api;
  final Device device;
  final KeyValueStore _preferences;
  final DateTime Function() _now;
  final StaffRole role;

  bool _disposed = false;
  bool _visible = true;
  bool _started = false;

  late final actions = StaffActions(onFinished: _onActionFinished);
  late final tasks = Feed<TaskList>(
    _api.tasks,
    now: _now,
    onLoaded: _onTasks,
    onRefused: _onFeedRefused,
  );
  late final tables = Feed<TableList>(
    _api.tables,
    now: _now,
    onLoaded: (_) => _onAnswer(),
    onRefused: _onFeedRefused,
  );

  /// The queues this role can see.
  late final Map<Station, StationQueue> queues = {
    for (final station in switch (role) {
      StaffRole.waiter => const [Station.bar],
      _ => Station.values,
    })
      station: StationQueue(
        station: station,
        api: _api,
        actions: actions,
        now: _now,
        onRefused: _onFeedRefused,
        onArrival: () => _alert(ifOnShift: false),
      ),
  };

  /// The panel. Null for those who are not managers.
  late final ManagerController? manager = role == StaffRole.manager
      ? ManagerController(
          api: ManagerApi(_access),
          actions: actions,
          now: _now,
          onStaffChanged: refreshMe,
          merchantId: _access.merchant.id,
          managed: () => _access.session.account?.managed ?? const [],
        )
      : null;

  /// Alerts with the phone locked. Null on the tablet of a station, which is always on.
  late final PushAlerts? push = role == StaffRole.station
      ? null
      : PushAlerts(
          api: _api,
          device: device,
          preferences: _preferences,
          now: _now,
        );

  /// The open table, if any.
  Feed<TableDetail>? _table;
  String? _tableSessionId;

  List<Feed> get _feeds => [
    tasks,
    tables,
    ?_table,
    for (final queue in queues.values) queue.feed,
  ];

  StaffSession get session => _access.session;
  Merchant get merchant => _access.merchant;
  StaffMember get staff => _access.member!;

  // ------------------------------------------------------------------ Life cycle

  List<StaffView> get views => switch (role) {
    StaffRole.waiter => const [
      StaffView.tasks,
      StaffView.tables,
      StaffView.bar,
    ],
    StaffRole.manager => StaffView.values,
    StaffRole.station => const [StaffView.kitchen, StaffView.bar],
  };

  /// Null while a station has not been chosen on this device.
  StaffView? _view;
  StaffView? get view => _view;
  bool get started => _started;

  /// Opens [address], if it is one of the places this role can be in.
  Future<void> start([Uri? address]) async {
    if (address != null && _apply(address)) {
      _remember();
    } else if (role == StaffRole.station) {
      final saved = await _read(_stationKey);
      if (_disposed) return;
      _view = views.where((view) => view.name == saved).firstOrNull;
    } else {
      final inPanel =
          manager != null && await _read(_areaKey) == StaffView.manage.name;
      if (_disposed) return;
      _view = inPanel ? StaffView.manage : StaffView.tasks;
    }
    _started = true;
    _syncFeeds();
    notifyListeners();
    if (!_access.confirmed) unawaited(refreshMe());
    unawaited(push?.start());
  }

  /// Where this person is, as an address. Null if it is nowhere in particular.
  Uri? get address => switch (_view) {
    null => null,
    StaffView.manage => manager!.place.uri,
    StaffView.tables when _tableSessionId != null => Uri(
      path: '/tables/$_tableSessionId',
    ),
    final view => Uri(path: '/${view.name}'),
  };

  /// Goes to an [address] of the browser. Returns whether there is such a place.
  bool open(Uri address) {
    if (_disposed || !_apply(address)) return false;
    _sendWaiting();
    _syncFeeds();
    notifyListeners();
    _remember();
    return true;
  }

  bool _apply(Uri address) {
    final segments = address.pathSegments;
    final view = views
        .where((view) => view.name == segments.firstOrNull)
        .firstOrNull;
    if (view == null) return false;
    _view = view;
    final session = view == StaffView.tables
        ? segments.elementAtOrNull(1)
        : null;
    if (session != _tableSessionId) {
      _leaveTable();
      if (session != null && session.isNotEmpty) _enterTable(session);
    }
    if (view == StaffView.manage) manager!.go(ManagerPlace.fromUri(address)!);
    return true;
  }

  Future<String?> _read(String key) async {
    try {
      return await _preferences.read(key);
    } catch (_) {
      return null;
    }
  }

  void show(StaffView view) {
    if (view == _view) return;
    _view = view;
    _leaveTable();
    _sendWaiting();
    _syncFeeds();
    notifyListeners();
    _remember();
  }

  /// The screen of a tablet, and whether a manager was in the panel.
  void _remember() {
    final key = switch (role) {
      StaffRole.station => _stationKey,
      StaffRole.manager => _areaKey,
      StaffRole.waiter => null,
    };
    if (key == null) return;
    unawaited(
      // If it cannot be saved, it starts as the first time.
      _preferences.write(key, _view!.name).catchError((Object _) {}),
    );
  }

  /// Nothing is polled while the app is hidden.
  void setVisible(bool visible) {
    if (visible == _visible) return;
    _visible = visible;
    if (!visible) {
      _sendWaiting();
      push?.leave();
    }
    _syncFeeds();
    notifyListeners();
    if (visible && _started) {
      unawaited(refreshMe());
      unawaited(push?.check());
    }
  }

  /// Sends what could still be undone, because nobody can see it to undo it.
  void _sendWaiting() {
    unawaited(_deliveries.flush());
    for (final queue in queues.values) {
      unawaited(queue.flush());
    }
  }

  void _syncFeeds() {
    final on = _visible && _started && !_disposed;
    // On every tab, or a waiter looking at the tables would miss new tasks.
    tasks.active = on && role != StaffRole.station;
    tables.active = on && _view == StaffView.tables && _table == null;
    _table?.active = on;
    queues[Station.kitchen]?.feed.active = on && _view == StaffView.kitchen;
    queues[Station.bar]?.feed.active = on && _view == StaffView.bar;
    manager?.active = on && _view == StaffView.manage;
    unawaited(
      device.keepAwake(on && role == StaffRole.station && _view != null),
    );
  }

  void _onActionFinished() {
    if (_disposed) return;
    for (final feed in _feeds) {
      feed.invalidate();
    }
  }

  void _onFeedRefused(ApiError error) {
    // The manager may have changed the role of this person.
    if (error.code == 'forbidden') unawaited(refreshMe());
  }

  void _onAnswer() {
    actions.dropSettled();
    if (_meOutdated) unawaited(refreshMe());
    push?.retry();
  }

  void _alert({bool ifOnShift = true}) {
    if (_visible && (!ifOnShift || staff.onShift)) unawaited(device.alert());
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _access.removeListener(notifyListeners);
    // Before the actions: they send what was waiting.
    unawaited(_deliveries.flush());
    for (final queue in queues.values) {
      queue.dispose();
    }
    _table?.dispose();
    tasks.dispose();
    tables.dispose();
    manager?.dispose();
    push?.dispose();
    actions.dispose();
    unawaited(device.keepAwake(false));
    super.dispose();
  }

  // ------------------------------------------------------------------ Connection

  Iterable<Feed> get _shown => _feeds.where((feed) => feed.active);

  /// The worst of what is on screen.
  Connection get connection {
    final failures = [for (final feed in _shown) ?feed.failure];
    if (failures.any((failure) => !failure.reached)) return Connection.offline;
    if (failures.isNotEmpty) return Connection.serverDown;
    return _shown.any((feed) => feed.outdated && feed.refusal == null)
        ? Connection.connecting
        : Connection.online;
  }

  /// When the oldest data on screen arrived. Null if some has not arrived.
  DateTime? get dataFrom {
    DateTime? oldest;
    for (final feed in _shown) {
      final loadedAt = feed.loadedAt;
      if (loadedAt == null) return null;
      if (oldest == null || loadedAt.isBefore(oldest)) oldest = loadedAt;
    }
    return oldest;
  }

  bool get refreshing => _shown.any((feed) => feed.loading);

  void refresh() {
    for (final feed in _shown.toList()) {
      unawaited(feed.refresh());
    }
  }

  // ----------------------------------------------------------- Person and shift

  bool _meOutdated = false;
  bool _loadingMe = false;
  bool _askMeAgain = false;
  int _shiftVersion = 0;

  /// The shift may have changed on another phone, and the role in the office.
  Future<void> refreshMe() async {
    if (_disposed) return;
    if (_loadingMe) {
      // The answer on its way may be older than what has just changed.
      _askMeAgain = true;
      return;
    }
    _loadingMe = true;
    final version = _shiftVersion;
    try {
      final staff = await _api.me();
      _meOutdated = false;
      if (version == _shiftVersion && !_disposed) {
        await _access.updateMember(staff);
      }
    } on ApiUnavailable {
      _meOutdated = true;
    } on ApiError {
      // If the session has ended, the session itself says so.
      _meOutdated = false;
    } finally {
      _loadingMe = false;
    }
    if (_askMeAgain) {
      _askMeAgain = false;
      await refreshMe();
    }
  }

  bool _endingShift = false;
  bool get changingShift => _endingShift || actions.isBusy('shift');

  /// Tasks that will be free for the others if this shift ends.
  List<StaffTask> get myTasks => [
    ...?tasks.data?.tasks.where((task) => task.isMine && !isDelivering(task)),
  ];

  Future<bool> setShift(bool onShift) async {
    if (changingShift) return false;
    if (!onShift) {
      _endingShift = true;
      notifyListeners();
      final sent = await _sendDeliveriesFirst();
      _endingShift = false;
      if (_disposed) return false;
      notifyListeners();
      if (!sent) return false;
    }
    return _changeShift(onShift);
  }

  /// Ending the shift releases the tasks: one that is delivered but not sent
  /// would be offered to the others. Returns whether they have all arrived.
  Future<bool> _sendDeliveriesFirst() async {
    final ids = {..._deliveries.held, ..._sendingDelivery};
    await _deliveries.flush();
    final unsent = ids.intersection(_unsentDeliveries.keys.toSet());
    if (unsent.isEmpty) return true;
    final waiting = [for (final id in unsent) _unsentDeliveries[id]!];
    actions.show(
      'shift',
      ActionNotice(
        kind: NoticeKind.problem,
        offline: true,
        title: LocalText('Sigues en turno', 'You are still on shift'),
        body: LocalText(
          'Falta enviar lo entregado en '
              '${{for (final task in waiting) task.tableLabel}.join(', ')}. '
              'Envíalo y termina después el turno.',
          'What you delivered to ${{for (final task in waiting) task.tableLabel}.join(', ')} has not been sent yet. Send it, then end your shift.',
        ),
        settled: () => unsent.every((id) => tasks.data?.byId(id) == null),
        action: (
          label: LocalText('Reintentar', 'Try again'),
          run: () {
            for (final task in waiting) {
              unawaited(_deliver(task));
            }
          },
        ),
      ),
    );
    return false;
  }

  Future<bool> _changeShift(bool onShift) => actions.run(
    'shift',
    () async {
      final result = await _api.setShift(onShift);
      _shiftVersion++;
      await _access.updateMember(staff.withShift(result.since));
      if (result.released > 0) {
        actions.show(
          'released',
          ActionNotice(
            kind: NoticeKind.done,
            title: LocalText('Turno terminado', 'Shift ended'),
            body: result.released == 1
                ? LocalText(
                    'Tu aviso sin terminar vuelve a estar por aceptar.',
                    'Your unfinished alert is waiting to be accepted again.',
                  )
                : LocalText(
                    'Tus ${result.released} avisos sin terminar vuelven a estar '
                        'por aceptar.',
                    'Your ${result.released} unfinished alerts are waiting to be accepted again.',
                  ),
          ),
        );
      }
    },
    failure: onShift
        ? LocalText('empezar el turno', 'start the shift')
        : LocalText('terminar el turno', 'end the shift'),
    onRefused: (_) => null,
    settled: () => staff.onShift == onShift,
  );

  // --------------------------------------------------------------------- Pause

  /// Until when the customers cannot order from their phones. Null if they can,
  /// as far as the most recent data says.
  DateTime? get ordersPausedUntil {
    Feed<PausableSnapshot>? latest;
    for (final feed in <Feed<PausableSnapshot>>[
      tasks,
      for (final queue in queues.values) queue.feed,
    ]) {
      final loadedAt = feed.loadedAt;
      if (loadedAt == null) continue;
      if (latest == null || loadedAt.isAfter(latest.loadedAt!)) latest = feed;
    }
    final until = latest?.data?.ordersPausedUntil;
    // It ends by itself, also without a connection.
    return until == null || latest!.ageOf(until) > Duration.zero ? null : until;
  }

  bool get changingPause => actions.isBusy('pause');

  /// Zero [minutes] starts the orders again.
  Future<bool> pauseOrders(int minutes) {
    final pausing = minutes > 0;
    final wasPaused = ordersPausedUntil != null;
    return actions.run(
      'pause',
      () async {
        final until = await _api.pauseOrders(minutes);
        tasks.update((list) => list.pausedUntil(until));
        for (final queue in queues.values) {
          queue.feed.update((items) => items.pausedUntil(until));
        }
        if (!pausing) {
          _say(
            LocalText('Pedidos reanudados', 'Orders resumed'),
            LocalText(
              'Los clientes ya pueden volver a pedir.',
              'Customers can order again.',
            ),
          );
        }
      },
      failure: pausing
          ? LocalText('pausar los pedidos', 'pause the orders')
          : LocalText('reanudar los pedidos', 'resume the orders'),
      onRefused: (_) => null,
      // Changing how long it lasts does not show in whether it is paused.
      settled: pausing == wasPaused
          ? null
          : () => (ordersPausedUntil != null) == pausing,
    );
  }

  /// Sends what could still be undone, so that leaving does not lose it. Returns
  /// whether everything has arrived. If not, the notices say what has not.
  Future<bool> sendWaiting() async {
    await Future.wait([
      _deliveries.flush(),
      for (final queue in queues.values) queue.flush(),
    ]);
    return !_unsentDeliveries.keys.any((id) => tasks.data?.byId(id) != null) &&
        !queues.values.any((queue) => queue.hasUnsent);
  }

  /// Stops working at this venue for good.
  Future<void> leaveMerchant() => _api.leave();

  // ----------------------------------------------------------------------- Tasks

  late final _taskArrivals = Arrivals(_now);

  void _onTasks(TaskList list) {
    final open = {
      for (final task in list.tasks)
        if (_isFree(task)) task.id,
    };
    if (_taskArrivals.update(open)) _alert();
    _onAnswer();
  }

  bool isNewTask(StaffTask task) => _taskArrivals.isNew(task.id);

  int get openTasks => tasks.data?.tasks.where(_isFree).length ?? 0;

  bool _isFree(StaffTask task) => task.isOpen && !isDelivering(task);

  bool isTaskBusy(StaffTask task) =>
      actions.isBusy('task:${task.id}') || isTableBusy(task.sessionId);

  Future<bool> claim(StaffTask task) => actions.run(
    'task:${task.id}',
    () async {
      final claimed = await _api.claim(task.id);
      tasks.update((list) => list.replacing(task.id, (_) => claimed));
    },
    failure: LocalText(
      'aceptar el aviso de ${task.tableLabel}',
      'accept the alert for ${task.tableLabel}',
    ),
    onRefused: (error) => _taskRefusal(task, error),
    settled: () => !(tasks.data?.byId(task.id)?.isOpen ?? false),
  );

  Future<bool> release(StaffTask task) => actions.run(
    'task:${task.id}',
    () async {
      final remaining = await _api.release(task.id);
      _taskArrivals.expect(remaining ?? task.id);
      tasks.update(
        (list) => remaining == null || remaining == task.id
            ? list.replacing(task.id, (task) => task.claimedAs(null))
            : list.without((other) => other.id == task.id),
      );
    },
    failure: LocalText(
      'devolver el aviso de ${task.tableLabel}',
      'release the alert for ${task.tableLabel}',
    ),
    onRefused: (error) => _taskRefusal(task, error),
    settled: () => tasks.data?.byId(task.id)?.isOpen ?? true,
  );

  /// The API cannot take back a delivery, so it waits before leaving.
  late final _deliveries = UndoWindow(
    now: _now,
    send: (ids) =>
        Future.wait([for (final id in ids) _deliver(_delivered.remove(id)!)]),
    onChanged: notifyListeners,
  );

  /// The tasks in [_deliveries], as they were.
  final _delivered = <String, StaffTask>{};
  final _sendingDelivery = <String>{};

  /// Those whose last attempt had no answer.
  final _unsentDeliveries = <String, StaffTask>{};

  bool canUndoDelivery(StaffTask task) => _deliveries.holds(task.id);

  /// Delivered as far as this person knows, whatever the API still says.
  bool isDelivering(StaffTask task) =>
      canUndoDelivery(task) || _sendingDelivery.contains(task.id);

  /// Marks a task as delivered, once it can no longer be undone.
  void complete(StaffTask task) {
    if (_disposed || isTaskBusy(task) || isDelivering(task)) return;
    _delivered[task.id] = task;
    _deliveries.hold([task.id]);
  }

  void undoDelivery(StaffTask task) => _deliveries.undo([task.id]);

  Future<bool> _deliver(StaffTask task) => actions.run(
    'task:${task.id}',
    // Tracked here too, so that trying again from the notice is also waited for.
    () => _deliveries.track(_sendDelivery(task)),
    failure: LocalText(
      'marcar como entregado lo de ${task.tableLabel}',
      'mark the items for ${task.tableLabel} as delivered',
    ),
    onRefused: (error) => _taskRefusal(task, error),
    settled: () => tasks.data?.byId(task.id) == null,
  );

  Future<void> _sendDelivery(StaffTask task) async {
    _unsentDeliveries.remove(task.id);
    _sendingDelivery.add(task.id);
    notifyListeners();
    try {
      await _api.complete(task.id);
      tasks.update((list) => list.without((other) => other.id == task.id));
    } on ApiUnavailable {
      _unsentDeliveries[task.id] = task;
      rethrow;
    } finally {
      _sendingDelivery.remove(task.id);
      notifyListeners();
    }
  }

  ActionNotice? _taskRefusal(StaffTask task, ApiError error) {
    final table = task.tableLabel;
    switch (error.code) {
      case 'already_claimed':
        final by = error.body['claimed_by'];
        final name = by is Map ? by['name'] : null;
        if (by is Map) {
          tasks.update(
            (list) => list.replacing(
              task.id,
              (task) => task.claimedAs(
                Claimant(name: name is String ? name : null, me: false),
              ),
            ),
          );
        }
        return ActionNotice(
          kind: NoticeKind.info,
          title: name is String
              ? LocalText('Lo ha aceptado $name', '$name has accepted it')
              : LocalText(
                  'Lo ha aceptado otra persona',
                  'Someone else has accepted it',
                ),
          body: LocalText(
            'No hace falta que atiendas el aviso de $table.',
            'You do not need to deal with the alert for $table.',
          ),
        );
      case 'not_on_shift':
        // It ended on another phone.
        _shiftVersion++;
        unawaited(_access.updateMember(staff.withShift(null)));
        return ActionNotice(
          kind: NoticeKind.info,
          title: LocalText('No estás en turno', 'You are not on shift'),
          body: LocalText(
            'Empieza tu turno para aceptar avisos.',
            'Start your shift to accept alerts.',
          ),
          action: (
            label: LocalText('Empezar turno', 'Start shift'),
            run: () => setShift(true),
          ),
          settled: () => staff.onShift,
        );
      case 'task_finished' || 'task_not_found':
        tasks.update((list) => list.without((other) => other.id == task.id));
        return ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            'Ese aviso ya no está activo',
            'That alert is no longer active',
          ),
          body: LocalText(
            '$table: alguien lo ha terminado o se ha cancelado.',
            '$table: someone has finished it or it has been cancelled.',
          ),
        );
      case 'claimed_by_other':
        return ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            'Ahora lo tiene otra persona',
            'Someone else has it now',
          ),
          body: LocalText(
            'El aviso de $table ya no es tuyo.',
            'The alert for $table is no longer yours.',
          ),
        );
      case 'not_claimed':
        return ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            'El aviso vuelve a estar por aceptar',
            'The alert is waiting to be accepted again',
          ),
          body: LocalText(
            'Acepta otra vez el de $table para poder terminarlo.',
            'Accept the one for $table again to be able to finish it.',
          ),
        );
    }
    return null;
  }

  // ---------------------------------------------------------------------- Tables

  Feed<TableDetail>? get openedTable => _table;

  final Map<String, BillSplit> _splits = {};

  /// Kept while the app is open, so that it survives going to another table.
  BillSplit splitOf(String sessionId) =>
      _splits.putIfAbsent(sessionId, BillSplit.new);

  void openTable(String sessionId) {
    _leaveTable();
    _enterTable(sessionId);
    _syncFeeds();
    notifyListeners();
  }

  /// From an alert, to see what to charge and to close the table.
  void goToTable(String sessionId) {
    show(StaffView.tables);
    openTable(sessionId);
  }

  void _enterTable(String sessionId) {
    _tableSessionId = sessionId;
    _table = Feed(
      () => _api.table(sessionId),
      now: _now,
      onLoaded: (_) => _onAnswer(),
      onRefused: _onFeedRefused,
    )..addListener(notifyListeners);
  }

  void closeTableDetail() {
    _leaveTable();
    _syncFeeds();
    notifyListeners();
  }

  void _leaveTable() {
    _table?.dispose();
    _table = null;
    _tableSessionId = null;
  }

  bool isTableBusy(String sessionId) => actions.isBusy('table:$sessionId');

  Future<bool> confirmTable(String sessionId, String label) => actions.run(
    'table:$sessionId',
    () async {
      await _api.confirmTable(sessionId);
      _dropConfirmTask(sessionId);
      _setTableStatus(sessionId, TableStatus.open);
      _say(
        LocalText('$label confirmada', '$label confirmed'),
        LocalText(
          'Cocina y barra ya ven el pedido.',
          'The kitchen and the bar can now see the order.',
        ),
      );
    },
    failure: LocalText('confirmar $label', 'confirm $label'),
    onRefused: (error) => _tableRefusal(label, error),
    settled: () => !_isPending(sessionId),
  );

  Future<bool> rejectTable(String sessionId, String label) => actions.run(
    'table:$sessionId',
    () async {
      await _api.rejectTable(sessionId);
      _dropConfirmTask(sessionId);
      _setTableStatus(sessionId, TableStatus.closed);
      _say(
        LocalText('Pedido rechazado', 'Order rejected'),
        LocalText('$label vuelve a estar libre.', '$label is free again.'),
      );
    },
    failure: LocalText('rechazar $label', 'reject $label'),
    onRefused: (error) => _tableRefusal(label, error),
    settled: () => !_isPending(sessionId),
  );

  /// Asked for each time: the list of tables may be old while one is open.
  Future<List<DiningTable>> freeTables() async => [
    for (final table in (await _api.tables()).tables)
      if (table.session == null) table,
  ];

  /// Takes the group of [table] to a free one, with all it has ordered.
  Future<bool> moveTable(TableDetail table, DiningTable to) {
    final TableDetail(:sessionId, :label) = table;
    return actions.run(
      'table:$sessionId',
      () async {
        await _api.moveTable(sessionId, to.id);
        _say(
          LocalText('$label pasa a ${to.label}', '$label moves to ${to.label}'),
          LocalText(
            'Su pedido y sus móviles van con ella.',
            'Its order and its phones go with it.',
          ),
        );
      },
      failure: LocalText(
        'cambiar $label de mesa',
        'move $label to another table',
      ),
      onRefused: (error) => switch (error.code) {
        'table_in_use' => ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            '${to.label} ya está ocupada',
            '${to.label} is already in use',
          ),
          body: LocalText(
            '$label sigue donde estaba. Elige otra mesa.',
            '$label is still where it was. Choose another table.',
          ),
        ),
        'table_not_found' => ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            '${to.label} ya no está en uso',
            '${to.label} is no longer used',
          ),
          body: LocalText(
            '$label sigue donde estaba. Elige otra mesa.',
            '$label is still where it was. Choose another table.',
          ),
        ),
        _ => _tableRefusal(label, error),
      },
    );
  }

  /// Cancels [units] of an item that has not been served.
  Future<bool> cancelItem(TableDetail table, TableItem item, int units) {
    final TableDetail(:sessionId, :label) = table;
    final remaining = item.quantity - units;
    return actions.run(
      'table:$sessionId',
      () async {
        await _api.cancelItem(item.id, remaining: remaining);
        _say(
          LocalText(
            'Quitado: $units × ${item.name}',
            'Removed: $units × ${item.name}',
          ),
          LocalText(
            'El total de $label ya no lo incluye.',
            'It is no longer included in the total of $label.',
          ),
        );
      },
      failure: LocalText(
        'quitar ${item.name} de $label',
        'remove ${item.name} from $label',
      ),
      onRefused: (error) => switch (error.code) {
        'already_served' => ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            '${item.name} ya consta como servido',
            '${item.name} is already marked as served',
          ),
          body: LocalText(
            'No se ha quitado. Si no hay que cobrarlo, descuéntalo al cobrar.',
            'It was not removed. If it should not be charged, take it off when they pay.',
          ),
        ),
        'item_changed' => ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            '${item.name} ha cambiado',
            '${item.name} has changed',
          ),
          body: LocalText(
            'Alguien ha quitado más unidades antes. Mira cómo está ahora.',
            'Someone removed more units first. Check how it is now.',
          ),
        ),
        _ => _tableRefusal(label, error),
      },
    );
  }

  void _say(LocalText title, LocalText body) => actions.show(
    'done',
    ActionNotice(kind: NoticeKind.done, title: title, body: body),
  );

  CloseTableFlow closeTable(TableDetail table) {
    final TableDetail(:sessionId, :label) = table;
    return CloseTableFlow(unserved: table.unserved, (ids) async {
      try {
        await _api.closeTable(sessionId, ids);
        _setTableStatus(sessionId, TableStatus.closed);
        tasks.update(
          (list) => list.without((task) => task.sessionId == sessionId),
        );
        _say(
          LocalText('$label cerrada', '$label closed'),
          LocalText(
            'Ya está libre para otro grupo.',
            'It is now free for another group.',
          ),
        );
      } finally {
        _onActionFinished();
      }
    });
  }

  /// As far as this device knows.
  bool _isPending(String sessionId) =>
      (tasks.data?.tasks.any(
            (task) =>
                task.sessionId == sessionId &&
                task.kind == TaskKind.confirmSession,
          ) ??
          false) ||
      (_tableSessionId == sessionId &&
          _table?.data?.status == TableStatus.pending);

  void _dropConfirmTask(String sessionId) => tasks.update(
    (list) => list.without(
      (task) =>
          task.sessionId == sessionId && task.kind == TaskKind.confirmSession,
    ),
  );

  void _setTableStatus(String sessionId, TableStatus status) {
    if (_tableSessionId == sessionId) {
      _table?.update((table) => table.withStatus(status));
    }
  }

  ActionNotice? _tableRefusal(String label, ApiError error) =>
      switch (error.code) {
        'session_closed' || 'session_not_found' => ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            '$label ya está cerrada',
            '$label is already closed',
          ),
          body: LocalText(
            'Alguien la ha rechazado o cerrado antes.',
            'Someone rejected or closed it first.',
          ),
        ),
        'not_pending' => ActionNotice(
          kind: NoticeKind.info,
          title: LocalText(
            '$label ya estaba confirmada',
            '$label was already confirmed',
          ),
          body: LocalText(
            'No se ha rechazado y su pedido está en marcha. Si no es '
                'correcto, puedes cerrarla desde Mesas.',
            'It was not rejected and its order is under way. If that is not right, you can close it in Tables.',
          ),
        ),
        _ => null,
      };
}
