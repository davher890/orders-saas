import '../shared/currency.dart';
import '../shared/item_status.dart';
import '../shared/language.dart';
import '../shared/payment_method.dart';

export '../shared/payment_method.dart';

/// The shapes of docs/api-personal.md, and the account of docs/api-panel.md. A `fromJson` fails if the JSON is another.

typedef Json = Map<String, dynamic>;

List<T> _list<T>(Object? json, T Function(Json) parse) => [
  for (final item in json as List) parse(item as Json),
];

DateTime _date(Object? json) => DateTime.parse(json as String);
DateTime? _dateOrNull(Object? json) => json == null ? null : _date(json);

enum StaffRole {
  station(LocalText('Cocina y barra', 'Kitchen and bar')),
  waiter(LocalText('Camarero/a', 'Waiter')),
  manager(LocalText('Encargado/a', 'Manager'));

  const StaffRole(this.names);
  final LocalText names;

  String get label => names.shown;
}

/// A venue, and what its account does there.
class Merchant {
  const Merchant({required this.id, required this.name, required this.role});

  factory Merchant.fromJson(Json json) => Merchant(
    id: json['id'] as String,
    name: json['name'] as String,
    role: StaffRole.values.byName(json['role'] as String),
  );

  final String id;
  final String name;
  final StaffRole role;

  Json toJson() => {'id': id, 'name': name, 'role': role.name};
}

/// Whoever is signed in, whatever venue they work in.
class Account {
  const Account({required this.name, required this.merchants});

  factory Account.fromJson(Json json) => Account(
    name: json['name'] as String?,
    merchants: _list(json['merchants'], Merchant.fromJson),
  );

  /// What colleagues see. Null until the person has given one.
  final String? name;
  final List<Merchant> merchants;

  Merchant? merchant(String? id) =>
      merchants.where((merchant) => merchant.id == id).firstOrNull;

  List<Merchant> get managed => [
    for (final merchant in merchants)
      if (merchant.role == StaffRole.manager) merchant,
  ];

  Account withMerchant(Merchant merchant) => Account(
    name: name,
    merchants: [
      ...merchants.where((other) => other.id != merchant.id),
      merchant,
    ],
  );

  Json toJson() => {
    'name': name,
    'merchants': [for (final merchant in merchants) merchant.toJson()],
  };
}

class StaffMember {
  const StaffMember({
    required this.id,
    required this.name,
    required this.role,
    required this.merchantName,
    required this.currency,
    required this.onShiftSince,
  });

  factory StaffMember.fromJson(Json json) => StaffMember(
    id: json['id'] as String,
    name: json['name'] as String,
    role: StaffRole.values.byName(json['role'] as String),
    merchantName: json['merchant_name'] as String,
    currency: Currency.fromJson(json['currency']),
    onShiftSince: _dateOrNull(json['on_shift_since']),
  );

  final String id;
  final String name;
  final StaffRole role;
  final String merchantName;

  /// The one of the venue.
  final Currency currency;
  final DateTime? onShiftSince;

  bool get onShift => onShiftSince != null;

  StaffMember withShift(DateTime? since) => StaffMember(
    id: id,
    name: name,
    role: role,
    merchantName: merchantName,
    currency: currency,
    onShiftSince: since,
  );

  Json toJson() => {
    'id': id,
    'name': name,
    'role': role.name,
    'merchant_name': merchantName,
    'currency': currency.code,
    'on_shift_since': onShiftSince?.toIso8601String(),
  };
}

/// Something the API returned whole, with the time of its clock.
abstract interface class Snapshot {
  DateTime get serverTime;
}

enum Station {
  kitchen(LocalText('Cocina', 'Kitchen')),
  bar(LocalText('Barra', 'Bar'));

  const Station(this.names);
  final LocalText names;

  String get label => names.shown;
}

enum TaskKind {
  confirmSession('confirm_session'),
  deliver('deliver'),
  bill('bill');

  const TaskKind(this.code);
  final String code;
}

class Claimant {
  const Claimant({required this.name, required this.me});

  factory Claimant.fromJson(Json json) =>
      Claimant(name: json['name'] as String?, me: json['me'] as bool? ?? false);

  /// Null once their account has been deleted.
  final String? name;
  final bool me;
}

class TaskItem {
  TaskItem.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      quantity = json['quantity'] as int,
      options = (json['options'] as List).cast<String>(),
      notes = json['notes'] as String?,
      firstOrderOfNewPhone = json['first_order_of_new_phone'] as bool? ?? false;

  final String id;
  final String name;
  final int quantity;
  final List<String> options;
  final String? notes;

  /// Its phone joined once the table was already confirmed.
  final bool firstOrderOfNewPhone;
}

class StaffTask {
  const StaffTask({
    required this.id,
    required this.kind,
    required this.station,
    required this.sessionId,
    required this.tableLabel,
    required this.createdAt,
    required this.claimedBy,
    required this.items,
    this.paymentMethod,
    this.totalCents,
  });

  factory StaffTask.fromJson(Json json) => StaffTask(
    id: json['id'] as String,
    kind: TaskKind.values.firstWhere((kind) => kind.code == json['kind']),
    station: json['station'] == null
        ? null
        : Station.values.byName(json['station'] as String),
    sessionId: json['session_id'] as String,
    tableLabel: json['table_label'] as String,
    createdAt: _date(json['created_at']),
    claimedBy: json['claimed_by'] == null
        ? null
        : Claimant.fromJson(json['claimed_by'] as Json),
    items: _list(json['items'], TaskItem.fromJson),
    paymentMethod: PaymentMethod.fromJson(json['payment_method']),
    totalCents: json['total_cents'] as int?,
  );

  final String id;
  final TaskKind kind;
  final Station? station;
  final String sessionId;
  final String tableLabel;
  final DateTime createdAt;

  /// Null while it is open.
  final Claimant? claimedBy;
  final List<TaskItem> items;

  /// Only for a bill.
  final PaymentMethod? paymentMethod;
  final int? totalCents;

  bool get isOpen => claimedBy == null;
  bool get isMine => claimedBy?.me ?? false;

  StaffTask claimedAs(Claimant? claimant) => StaffTask(
    id: id,
    kind: kind,
    station: station,
    sessionId: sessionId,
    tableLabel: tableLabel,
    createdAt: createdAt,
    claimedBy: claimant,
    items: items,
    paymentMethod: paymentMethod,
    totalCents: totalCents,
  );
}

/// Data that also says whether the customers can order from their phones.
abstract interface class PausableSnapshot implements Snapshot {
  /// Until when they cannot. Null if they can.
  DateTime? get ordersPausedUntil;
}

class TaskList implements PausableSnapshot {
  const TaskList({
    required this.serverTime,
    required this.ordersPausedUntil,
    required this.currency,
    required this.tasks,
  });

  factory TaskList.fromJson(Json json) => TaskList(
    serverTime: _date(json['server_time']),
    ordersPausedUntil: _dateOrNull(json['orders_paused_until']),
    currency: Currency.fromJson(json['currency']),
    tasks: [
      for (final task in json['tasks'] as List)
        // Kinds added to the API later are of no use to this version.
        if (TaskKind.values.any((kind) => kind.code == task['kind']))
          StaffTask.fromJson(task as Json),
    ],
  );

  @override
  final DateTime serverTime;
  @override
  final DateTime? ordersPausedUntil;
  final Currency currency;
  final List<StaffTask> tasks;

  TaskList pausedUntil(DateTime? until) => TaskList(
    serverTime: serverTime,
    ordersPausedUntil: until,
    currency: currency,
    tasks: tasks,
  );

  StaffTask? byId(String id) =>
      tasks.where((task) => task.id == id).firstOrNull;

  TaskList without(bool Function(StaffTask) test) => TaskList(
    serverTime: serverTime,
    ordersPausedUntil: ordersPausedUntil,
    currency: currency,
    tasks: [
      for (final task in tasks)
        if (!test(task)) task,
    ],
  );

  TaskList replacing(String id, StaffTask Function(StaffTask) change) =>
      TaskList(
        serverTime: serverTime,
        ordersPausedUntil: ordersPausedUntil,
        currency: currency,
        tasks: [for (final task in tasks) task.id == id ? change(task) : task],
      );
}

class TableSession {
  TableSession.fromJson(Json json)
    : id = json['id'] as String,
      isPending = json['status'] == 'pending',
      billRequested = json['status'] == 'bill_requested',
      paymentMethod = PaymentMethod.fromJson(json['payment_method']),
      lastOrderAt = _dateOrNull(json['last_order_at']),
      counts = {
        for (final status in ItemStatus.values)
          status: json['counts'][status.name] as int? ?? 0,
      },
      totalCents = json['total_cents'] as int,
      hasNewPhoneOrder = json['has_new_phone_order'] as bool,
      waitingTasks = json['waiting_tasks'] as int;

  final String id;

  /// Its first order is waiting for a waiter.
  final bool isPending;
  final bool billRequested;
  final PaymentMethod? paymentMethod;
  final DateTime? lastOrderAt;
  final Map<ItemStatus, int> counts;
  final int totalCents;
  final bool hasNewPhoneOrder;
  final int waitingTasks;
}

class DiningTable {
  DiningTable.fromJson(Json json)
    : id = json['id'] as String,
      label = json['label'] as String,
      session = json['session'] == null
          ? null
          : TableSession.fromJson(json['session'] as Json);

  final String id;
  final String label;

  /// Null when the table is free.
  final TableSession? session;
}

class TableList implements Snapshot {
  TableList.fromJson(Json json)
    : serverTime = _date(json['server_time']),
      currency = Currency.fromJson(json['currency']),
      tables = _list(json['tables'], DiningTable.fromJson);

  @override
  final DateTime serverTime;
  final Currency currency;
  final List<DiningTable> tables;
}

class TableItem {
  TableItem.fromJson(Json json)
    : id = json['id'] as String,
      orderId = json['order_id'] as String,
      orderedAt = _date(json['ordered_at']),
      station = Station.values.byName(json['station'] as String),
      name = json['name'] as String,
      quantity = json['quantity'] as int,
      unitPriceCents = json['unit_price_cents'] as int,
      status = ItemStatus.values.byName(json['status'] as String),
      options = _optionNames(json['options']),
      notes = json['notes'] as String?,
      firstOrderOfNewPhone = json['first_order_of_new_phone'] as bool;

  final String id;
  final String orderId;
  final DateTime orderedAt;
  final Station station;
  final String name;
  final int quantity;
  final int unitPriceCents;
  final ItemStatus status;
  final List<String> options;
  final String? notes;

  /// Its phone joined once the table was already confirmed.
  final bool firstOrderOfNewPhone;

  int get totalCents => unitPriceCents * quantity;

  bool get isUnserved => switch (status) {
    ItemStatus.pending || ItemStatus.preparing || ItemStatus.ready => true,
    ItemStatus.served || ItemStatus.cancelled => false,
  };
}

List<String> _optionNames(Object? json) => [
  for (final option in json as List) option['name'] as String,
];

/// What makes two units the same thing on a bill.
typedef BillKey = ({String name, String options, int unitPriceCents});

/// The same product, options and price, however many times it was ordered.
class BillLine {
  const BillLine({
    required this.name,
    required this.options,
    required this.unitPriceCents,
    required this.quantity,
  });

  final String name;
  final List<String> options;
  final int unitPriceCents;
  final int quantity;

  int get totalCents => unitPriceCents * quantity;

  BillKey get key =>
      (name: name, options: options.join('\n'), unitPriceCents: unitPriceCents);

  BillLine withQuantity(int quantity) => BillLine(
    name: name,
    options: options,
    unitPriceCents: unitPriceCents,
    quantity: quantity,
  );
}

enum TableStatus { pending, open, closed }

class TableDetail implements Snapshot {
  const TableDetail({
    required this.serverTime,
    required this.currency,
    required this.sessionId,
    required this.label,
    required this.status,
    required this.billRequested,
    required this.paymentMethod,
    required this.items,
    required this.totalCents,
  });

  factory TableDetail.fromJson(Json json) => TableDetail(
    serverTime: _date(json['server_time']),
    currency: Currency.fromJson(json['currency']),
    sessionId: json['session']['id'] as String,
    label: json['session']['table_label'] as String,
    status: switch (json['session']['status']) {
      'pending' => TableStatus.pending,
      'closed' => TableStatus.closed,
      _ => TableStatus.open,
    },
    billRequested: json['session']['status'] == 'bill_requested',
    paymentMethod: PaymentMethod.fromJson(json['session']['payment_method']),
    items: _list(json['items'], TableItem.fromJson),
    totalCents: json['total_cents'] as int,
  );

  @override
  final DateTime serverTime;
  final Currency currency;
  final String sessionId;
  final String label;
  final TableStatus status;

  /// It is still open: they can order more.
  final bool billRequested;
  final PaymentMethod? paymentMethod;
  final List<TableItem> items;
  final int totalCents;

  /// The items by order, both as the API sorted them.
  List<List<TableItem>> get orders {
    final orders = <String, List<TableItem>>{};
    for (final item in items) {
      (orders[item.orderId] ??= []).add(item);
    }
    return [...orders.values];
  }

  /// What there is to charge, to copy it into the till: the bar first, and each
  /// station in the order in which things were first ordered.
  List<BillLine> get billLines {
    final lines = <BillKey, BillLine>{};
    for (final station in const [Station.bar, Station.kitchen]) {
      for (final item in items) {
        if (item.station != station || item.status == ItemStatus.cancelled) {
          continue;
        }
        final line = BillLine(
          name: item.name,
          options: [...item.options]..sort(),
          unitPriceCents: item.unitPriceCents,
          quantity: item.quantity,
        );
        lines.update(
          line.key,
          (same) => same.withQuantity(same.quantity + item.quantity),
          ifAbsent: () => line,
        );
      }
    }
    return [...lines.values];
  }

  /// What closing the table now would cancel.
  List<UnservedItem> get unserved => [
    for (final item in items)
      if (item.isUnserved)
        UnservedItem(
          id: item.id,
          name: item.name,
          quantity: item.quantity,
          status: item.status,
        ),
  ];

  TableDetail withStatus(TableStatus status) => TableDetail(
    serverTime: serverTime,
    currency: currency,
    sessionId: sessionId,
    label: label,
    status: status,
    billRequested: billRequested && status == TableStatus.open,
    paymentMethod: paymentMethod,
    items: items,
    totalCents: totalCents,
  );
}

/// What closing a table would cancel.
class UnservedItem {
  const UnservedItem({
    required this.id,
    required this.name,
    required this.quantity,
    required this.status,
  });

  UnservedItem.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      quantity = json['quantity'] as int,
      status = ItemStatus.values.byName(json['status'] as String);

  final String id;
  final String name;
  final int quantity;
  final ItemStatus status;
}

class StationItem {
  const StationItem({
    required this.id,
    required this.orderId,
    required this.tableLabel,
    required this.arrivedAt,
    required this.status,
    required this.name,
    required this.quantity,
    required this.options,
    required this.notes,
  });

  factory StationItem.fromJson(Json json) => StationItem(
    id: json['id'] as String,
    orderId: json['order_id'] as String,
    tableLabel: json['table_label'] as String,
    arrivedAt: _date(json['arrived_at']),
    status: ItemStatus.values.byName(json['status'] as String),
    name: json['name'] as String,
    quantity: json['quantity'] as int,
    options: _optionNames(json['options']),
    notes: json['notes'] as String?,
  );

  final String id;
  final String orderId;
  final String tableLabel;
  final DateTime arrivedAt;
  final ItemStatus status;
  final String name;
  final int quantity;
  final List<String> options;
  final String? notes;

  StationItem withStatus(ItemStatus status) => StationItem(
    id: id,
    orderId: orderId,
    tableLabel: tableLabel,
    arrivedAt: arrivedAt,
    status: status,
    name: name,
    quantity: quantity,
    options: options,
    notes: notes,
  );
}

class StationItems implements PausableSnapshot {
  const StationItems({
    required this.serverTime,
    required this.ordersPausedUntil,
    required this.items,
  });

  factory StationItems.fromJson(Json json) => StationItems(
    serverTime: _date(json['server_time']),
    ordersPausedUntil: _dateOrNull(json['orders_paused_until']),
    items: _list(json['items'], StationItem.fromJson),
  );

  @override
  final DateTime serverTime;
  @override
  final DateTime? ordersPausedUntil;
  final List<StationItem> items;

  StationItems pausedUntil(DateTime? until) => StationItems(
    serverTime: serverTime,
    ordersPausedUntil: until,
    items: items,
  );

  /// With the statuses the API has just returned. What is served or cancelled is
  /// no longer in the queue.
  StationItems applying(Map<String, ItemStatus> statuses) => StationItems(
    serverTime: serverTime,
    ordersPausedUntil: ordersPausedUntil,
    items: [
      for (final item in items)
        if (statuses[item.id] case final status?) ...[
          if (status != ItemStatus.served && status != ItemStatus.cancelled)
            item.withStatus(status),
        ] else
          item,
    ],
  );
}
