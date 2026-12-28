import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import '../shared/currency.dart';
import '../shared/language.dart';
import 'customer_api.dart';
import 'menu.dart';
import 'saved_state.dart';
import 'session_view.dart';

enum SendPhase {
  idle,

  /// First attempt in progress.
  sending,

  /// Outcome unknown. Trying again on its own.
  retrying,

  /// Outcome unknown for too long to send it without asking.
  needsConfirmation,

  /// The API has the order.
  received,

  /// The API refused it and nothing was created. See [CustomerController.refusal].
  refused,
}

enum Refusal {
  menuChanged,
  requestConflict,
  sessionClosed,
  notAccepting,
  tableNotFound,
  invalidRequest,

  /// The phone does not let the page save data, so nothing was sent.
  storageBlocked,
  unknown,
}

enum MenuProblem { offline, tableNotFound }

enum TableNotice { noActiveSession, offline, tableNotFound, unknown }

enum LineChange { priceChanged, optionsChanged, unavailable }

/// A cart line checked against the current menu.
class CartEntry {
  const CartEntry({
    required this.line,
    required this.product,
    required this.unitPriceCents,
    required this.currency,
    required this.change,
    required this.blocksSending,
  });

  final CartLine line;

  /// Null when it is no longer in the menu.
  final Product? product;
  final int unitPriceCents;

  /// The one of [unitPriceCents]. While something can no longer be ordered, that of
  /// when it was chosen.
  final Currency currency;
  final LineChange? change;
  final bool blocksSending;

  int get totalCents => unitPriceCents * line.quantity;

  /// In the language on screen while it is in the menu, whatever it was chosen in.
  String get name => product?.name ?? line.name;
  List<String> get optionNames {
    final options = product?.chosen(line.optionIds) ?? const <Option>[];
    return options.length == line.optionIds.length
        ? [for (final option in options) option.name]
        : line.optionNames;
  }
}

/// All the state of the customer web for one QR.
class CustomerController extends ChangeNotifier {
  CustomerController({
    required this.qrToken,
    required this._api,
    required this._store,
    DateTime Function()? now,
  }) : _repository = SavedStateRepository(_store, qrToken),
       _now = now ?? DateTime.now;

  static const maxLines = 30;
  static const maxQuantity = 20;
  static const maxNoteLength = 200;
  static const pollInterval = Duration(seconds: 10);
  static const retryDelays = [
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
  ];

  /// After this long, an order is not sent again without asking. Otherwise,
  /// opening the page the next day would send yesterday's order.
  static const automaticRetryLimit = Duration(minutes: 15);
  static const _menuMaxAge = Duration(minutes: 1);

  /// Before looking again whether a pause has ended, whatever this clock says.
  static const _minPauseCheck = Duration(seconds: 30);

  final String qrToken;
  final CustomerApi _api;
  final KeyValueStore _store;
  final SavedStateRepository _repository;
  final DateTime Function() _now;

  bool _disposed = false;
  bool _visible = true;

  // ---------------------------------------------------------------- Saved state

  SavedState _saved = const SavedState();
  bool _started = false;
  bool _storageFailed = false;
  Future<void> _storageQueue = Future.value();

  bool get started => _started;

  /// Reads, changes and saves in one step, one at a time. Reading again each
  /// time keeps the changes made by another tab. Returns whether it was saved;
  /// if not, the change stays in memory unless [mustSave].
  Future<bool> _update(
    SavedState Function(SavedState) change, {
    bool mustSave = false,
  }) {
    final result = _storageQueue.then((_) async {
      final next = change(await _load());
      try {
        await _repository.save(next);
        _storageFailed = false;
      } catch (_) {
        // A blocked localStorage throws a JavaScript error, not an Exception.
        _storageFailed = true;
      }
      if (!_storageFailed || !mustSave) _saved = next;
      _syncPolling();
      notifyListeners();
      return !_storageFailed;
    });
    _storageQueue = result;
    return result;
  }

  Future<SavedState> _load() async {
    if (_storageFailed) return _saved;
    try {
      return await _repository.load();
    } catch (_) {
      _storageFailed = true;
      return _saved;
    }
  }

  // ------------------------------------------------------------------ Life cycle

  Future<void> start() async {
    _saved = await _load();
    _started = true;
    notifyListeners();
    unawaited(loadMenu());
    _resumePending();
    _syncPolling();
    unawaited(refreshTable());
  }

  /// Nothing is polled while the page is hidden.
  Future<void> setVisible(bool visible) async {
    if (visible == _visible) return;
    _visible = visible;
    _syncPolling();
    if (!visible || !_started) return;

    // Another tab may have changed the cart or sent the order meanwhile.
    await _storageQueue;
    final wasPending = _saved.pending != null;
    _saved = await _load();
    if (wasPending && _saved.pending == null && !_attempting) {
      _retryTimer?.cancel();
      _phase = _saved.joined ? SendPhase.received : SendPhase.idle;
    }
    _syncPolling();
    notifyListeners();
    _resumePending();
    unawaited(refreshTable());
    final loadedAt = _menuLoadedAt;
    if (loadedAt == null || _now().difference(loadedAt) > _menuMaxAge) {
      unawaited(loadMenu());
    }
  }

  void saveLanguage(Language language) =>
      unawaited(writeLanguage(_store, language));

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _menuTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------------------ Menu

  Menu? _menu;
  MenuProblem? _menuProblem;
  bool _loadingMenu = false;
  bool _menuOutdated = false;
  int _menuRequest = 0;
  int _menuFailures = 0;
  DateTime? _menuLoadedAt;
  Timer? _menuTimer;

  Menu? get menu => _menu;
  MenuProblem? get menuProblem => _menuProblem;
  bool get loadingMenu => _loadingMenu;

  /// The API has refused this menu and a newer one has not arrived yet.
  bool get menuOutdated => _menuOutdated;
  bool get acceptingOrders => _menu?.acceptingOrders ?? false;

  Future<void> loadMenu({bool fresh = false}) async {
    final request = ++_menuRequest;
    _menuTimer?.cancel();
    _loadingMenu = true;
    notifyListeners();
    try {
      final menu = await _api.menu(qrToken, fresh: fresh || _menuOutdated);
      if (request != _menuRequest) return;
      _menu = menu;
      _menuProblem = null;
      _menuOutdated = false;
      _menuFailures = 0;
      _menuLoadedAt = _now();
      if (menu.ordersPausedUntil case final until? when !_disposed) {
        final left = until.difference(_now());
        _menuTimer = Timer(
          left > _minPauseCheck ? left : _minPauseCheck,
          () => unawaited(loadMenu(fresh: true)),
        );
      }
    } on ApiUnavailable {
      if (request != _menuRequest) return;
      _menuProblem = MenuProblem.offline;
      if (_menu == null && !_disposed) {
        _menuTimer = Timer(
          _delay(_menuFailures++),
          () => unawaited(loadMenu()),
        );
      }
    } on ApiError {
      if (request != _menuRequest) return;
      _menuProblem = MenuProblem.tableNotFound;
    }
    _loadingMenu = false;
    notifyListeners();
  }

  Duration _delay(int failures) =>
      retryDelays[failures.clamp(0, retryDelays.length - 1)];

  // ------------------------------------------------------------------------ Cart

  /// What the API said that changed, by product.
  Map<String, LineChange> _reportedChanges = const {};

  /// The cart cannot be edited while an order made from it is on its way.
  bool get cartLocked => _saved.pending != null || _phase == SendPhase.sending;

  List<CartEntry> get cart => [for (final line in _saved.cart) _check(line)];

  int get cartUnits =>
      _saved.cart.fold(0, (total, line) => total + line.quantity);

  /// The one of the cart as a whole. While an order is on its way, the one it was
  /// sent in.
  Currency get cartCurrency {
    final menu = _menu;
    return menu != null && !cartLocked
        ? menu.currency
        : _saved.cart.firstOrNull?.currency ?? menu?.currency ?? Currency.eur;
  }

  /// Without what has only a price in another currency: it cannot be ordered, and
  /// adding it up would mean nothing.
  int get cartTotalCents {
    final currency = cartCurrency;
    return cart
        .where((entry) => entry.currency == currency)
        .fold(0, (total, entry) => total + entry.totalCents);
  }

  CartEntry _check(CartLine line) {
    final menu = _menu;
    final product = menu?.product(line.productId);
    if (menu == null || cartLocked) {
      // While an order is on its way, what counts is what was sent.
      return CartEntry(
        line: line,
        product: product,
        unitPriceCents: line.unitPriceCents,
        currency: line.currency,
        change: null,
        blocksSending: false,
      );
    }

    LineChange? change;
    var blocks = true;
    var price = line.unitPriceCents;
    var currency = line.currency;
    if (product == null || !product.isAvailable) {
      change = LineChange.unavailable;
    } else if (!product.accepts(line.optionIds)) {
      change = LineChange.optionsChanged;
    } else {
      blocks = false;
      price = product.unitPriceCents(line.optionIds);
      currency = menu.currency;
      // The same number in another currency is another price.
      change = price != line.unitPriceCents || currency != line.currency
          ? LineChange.priceChanged
          : _reportedChanges[line.productId];
    }
    return CartEntry(
      line: line,
      product: product,
      unitPriceCents: price,
      currency: currency,
      change: change,
      blocksSending: blocks,
    );
  }

  /// Returns false when the cart already has [maxLines] different lines.
  Future<bool> addToCart(
    Product product,
    Set<String> optionIds, {
    required int quantity,
    required String notes,
  }) async {
    final menu = _menu;
    if (cartLocked || menu == null) return false;
    final note = notes.trim();
    final line = CartLine(
      id: newUuid(),
      productId: product.id,
      optionIds: optionIds,
      quantity: quantity,
      notes: note.isEmpty ? null : note,
      name: product.name,
      optionNames: [for (final o in product.chosen(optionIds)) o.name],
      unitPriceCents: product.unitPriceCents(optionIds),
      currency: menu.currency,
    );
    if (_phase == SendPhase.received) _phase = SendPhase.idle;

    var added = false;
    await _update((state) {
      if (state.pending != null) return state;
      final lines = [...state.cart];
      final same = lines.indexWhere(
        (other) =>
            other.isSameAs(line) &&
            other.unitPriceCents == line.unitPriceCents &&
            other.currency == line.currency &&
            other.quantity + quantity <= maxQuantity,
      );
      if (same >= 0) {
        lines[same] = lines[same].copyWith(
          quantity: lines[same].quantity + quantity,
        );
      } else if (lines.length < maxLines) {
        lines.add(line);
      } else {
        return state;
      }
      added = true;
      return state.copyWith(cart: lines);
    });
    return added;
  }

  List<String> _notRepeated = const [];
  bool _repeating = false;

  /// What [repeatRound] could not add, by name.
  List<String> get notRepeated => _notRepeated;

  /// What can be ordered again. Empty if nothing can be ordered now, and until
  /// the table is confirmed: whoever is waiting for that has nothing to repeat.
  List<SessionItem> get lastRound {
    final view = this.view;
    if (view == null || view.isPending || !acceptingOrders || cartLocked) {
      return const [];
    }
    return view.lastRound;
  }

  /// Adds [lastRound] to the cart, at the prices of now. It is not sent, so that
  /// they can change it. Returns whether anything was added.
  Future<bool> repeatRound() async {
    if (_repeating) return false;
    _repeating = true;
    final missing = <String>{};
    var added = false;
    for (final item in lastRound) {
      final product = _menu?.product(item.productId);
      final options = product?.optionIdsOf(item.optionNames);
      if (product != null &&
          options != null &&
          product.isAvailable &&
          product.accepts(options) &&
          await addToCart(
            product,
            options,
            quantity: item.quantity,
            notes: item.notes ?? '',
          )) {
        added = true;
      } else {
        missing.add(item.name);
      }
    }
    _notRepeated = [...missing];
    _repeating = false;
    notifyListeners();
    return added;
  }

  void dismissNotRepeated() {
    _notRepeated = const [];
    notifyListeners();
  }

  Future<void> changeQuantity(String lineId, int difference) => _editCart(
    (lines) => [
      for (final line in lines)
        line.id == lineId
            ? line.copyWith(
                quantity: (line.quantity + difference).clamp(1, maxQuantity),
              )
            : line,
    ],
  );

  Future<void> removeLine(String lineId) => _editCart(
    (lines) => [
      for (final line in lines)
        if (line.id != lineId) line,
    ],
  );

  Future<void> _editCart(List<CartLine> Function(List<CartLine>) edit) async {
    if (cartLocked) return;
    await _update(
      (state) => state.pending != null
          ? state
          : state.copyWith(cart: edit(state.cart)),
    );
  }

  // --------------------------------------------------------------------- Sending

  SendPhase _phase = SendPhase.idle;
  Refusal? _refusal;
  bool _serverReached = false;
  bool _attempting = false;
  int _failures = 0;
  Timer? _retryTimer;

  SendPhase get phase => _phase;
  Refusal? get refusal => _phase == SendPhase.refused ? _refusal : null;

  /// While retrying: the API answers but cannot take the order yet.
  bool get serverReached => _serverReached;

  /// A request is in progress right now.
  bool get attempting => _attempting;

  bool get canSend =>
      !cartLocked &&
      acceptingOrders &&
      !_menuOutdated &&
      _saved.cart.isNotEmpty &&
      !cart.any((entry) => entry.blocksSending);

  /// Sends the cart as a new order, with a new `client_request_id`.
  Future<void> sendOrder() async {
    if (!canSend) return;
    final currency = cartCurrency;
    // Before any await: from here on, a second tap does nothing.
    final lines = [
      for (final entry in cart)
        entry.line.copyWith(
          unitPriceCents: entry.unitPriceCents,
          currency: entry.currency,
        ),
    ];
    _phase = SendPhase.sending;
    _notRepeated = const [];
    _reportedChanges = const {};
    _failures = 0;
    notifyListeners();

    // Key and request are saved together before anything leaves the phone.
    final saved = await _update((state) {
      // Another tab is already sending this cart.
      if (state.pending != null) return state;
      final token = state.token ?? newGuestToken();
      final id = newUuid();
      return state.copyWith(
        token: token,
        cart: lines,
        pending: () => PendingOrder(
          id: id,
          token: token,
          body: _orderBody(id, lines, currency),
          confirmedAt: _now(),
        ),
      );
    }, mustSave: true);
    if (!saved) {
      _refuse(Refusal.storageBlocked);
      return;
    }
    await _attempt();
  }

  String _orderBody(
    String requestId,
    List<CartLine> lines,
    Currency currency,
  ) => jsonEncode({
    'client_request_id': requestId,
    // The API refuses the order if the venue has another one now.
    'currency': currency.code,
    'expected_total_cents': lines.fold(
      0,
      (total, line) => total + line.unitPriceCents * line.quantity,
    ),
    'items': [
      for (final line in lines)
        {
          'product_id': line.productId,
          'quantity': line.quantity,
          'option_ids': line.optionIds.toList(),
          'notes': ?line.notes,
        },
    ],
  });

  /// Tries the saved order again now: same id, same body, same key.
  Future<void> retryNow() async {
    if (_attempting || _saved.pending == null) return;
    if (_phase == SendPhase.needsConfirmation) {
      _phase = SendPhase.retrying;
      _failures = 0;
      notifyListeners();
      await _update((state) {
        final pending = state.pending;
        if (pending == null) return state;
        return state.copyWith(
          pending: () => PendingOrder(
            id: pending.id,
            token: pending.token,
            body: pending.body,
            confirmedAt: _now(),
          ),
        );
      });
    }
    await _attempt();
  }

  /// Gives up an order that [SendPhase.needsConfirmation], and its cart.
  Future<void> discardPending() async {
    if (_attempting || _phase != SendPhase.needsConfirmation) return;
    await _update((state) => state.copyWith(cart: [], pending: () => null));
    _phase = SendPhase.idle;
    notifyListeners();
  }

  /// Hides the outcome of the last order.
  void dismissOutcome() {
    if (_phase != SendPhase.received && _phase != SendPhase.refused) return;
    _phase = SendPhase.idle;
    notifyListeners();
  }

  void _resumePending() {
    final pending = _saved.pending;
    if (pending == null || _attempting || _disposed) return;
    _retryTimer?.cancel();
    if (_now().difference(pending.confirmedAt) > automaticRetryLimit) {
      _phase = SendPhase.needsConfirmation;
      notifyListeners();
      return;
    }
    if (_phase != SendPhase.retrying) _phase = SendPhase.sending;
    unawaited(_attempt());
  }

  Future<void> _attempt() async {
    final pending = _saved.pending;
    if (_attempting || _disposed || pending == null) return;
    _attempting = true;
    _retryTimer?.cancel();
    notifyListeners();
    try {
      final view = await _api.sendOrder(
        qrToken,
        token: pending.token,
        body: pending.body,
      );
      await _onReceived(pending, view);
    } on ApiUnavailable catch (error) {
      _serverReached = error.reached;
      _phase = SendPhase.retrying;
      if (!_disposed) _retryTimer = Timer(_delay(_failures++), _resumePending);
    } on ApiError catch (error) {
      await _onRefused(pending, error);
    } finally {
      _attempting = false;
      notifyListeners();
    }
  }

  Future<void> _onReceived(PendingOrder sent, SessionView? view) async {
    await _update((state) {
      final sameToken = state.token == sent.token;
      return state.copyWith(
        // If another tab finished this order, the cart is already a new one.
        cart: state.pending?.id == sent.id ? [] : null,
        pending: state.pending?.id == sent.id ? () => null : null,
        joined: sameToken ? true : null,
        closed: sameToken ? false : null,
      );
    });
    _phase = SendPhase.received;
    if (view != null) {
      await _showView(view, sent.token);
    } else {
      unawaited(refreshTable());
    }
  }

  Future<void> _onRefused(PendingOrder sent, ApiError error) async {
    final refusal = switch (error.code) {
      'menu_changed' => Refusal.menuChanged,
      'request_conflict' => Refusal.requestConflict,
      'session_closed' => Refusal.sessionClosed,
      'not_accepting_orders' => Refusal.notAccepting,
      'table_not_found' => Refusal.tableNotFound,
      'invalid_request' => Refusal.invalidRequest,
      _ => Refusal.unknown,
    };
    // Nothing was created, so the next send is a new order with a new id. The
    // cart stays.
    await _update(
      (state) => state.pending?.id == sent.id
          ? state.copyWith(pending: () => null)
          : state,
    );
    if (refusal == Refusal.sessionClosed || error.code == 'missing_token') {
      await _dropToken(sent.token, closed: refusal == Refusal.sessionClosed);
    }
    if (refusal == Refusal.menuChanged) {
      _reportedChanges = _parseChanges(error.body['changes']);
      _menuOutdated = true;
    }
    _refuse(refusal);
    if (refusal == Refusal.menuChanged || refusal == Refusal.notAccepting) {
      unawaited(loadMenu(fresh: true));
    }
  }

  void _refuse(Refusal refusal) {
    _refusal = refusal;
    _phase = SendPhase.refused;
    notifyListeners();
  }

  Map<String, LineChange> _parseChanges(Object? json) => {
    if (json is List)
      for (final change in json)
        if (change case {
          'product_id': final String productId,
          'reason': final String reason,
        })
          productId: switch (reason) {
            'unavailable' => LineChange.unavailable,
            'price_changed' => LineChange.priceChanged,
            _ => LineChange.optionsChanged,
          },
  };

  // ----------------------------------------------------------------------- Table

  SessionView? _view;
  DateTime? _viewLoadedAt;
  int _viewVersion = 0;
  TableNotice? _tableNotice;
  bool _refreshing = false;
  bool _joining = false;
  Timer? _pollTimer;

  /// The shared order. Null until this phone orders or joins.
  SessionView? get view => _saved.joined ? _view : null;

  /// Where the group is. The staff may have moved it since the QR was scanned.
  String get tableLabel => view?.tableLabel ?? _menu?.tableLabel ?? '';
  DateTime? get viewLoadedAt => _viewLoadedAt;
  bool get joined => _saved.joined;
  bool get tableClosed => _saved.closed;

  /// Where to review the venue, for who has just been there.
  String? get reviewUrl => _saved.closed ? _saved.reviewUrl : null;
  TableNotice? get tableNotice => _tableNotice;
  bool get refreshing => _refreshing;
  bool get joining => _joining;

  void _syncPolling() {
    if (_disposed || !_visible || !_saved.joined) {
      _pollTimer?.cancel();
      _pollTimer = null;
    } else {
      _pollTimer ??= Timer.periodic(
        pollInterval,
        (_) => unawaited(refreshTable()),
      );
    }
  }

  Future<void> refreshTable() async {
    final token = _saved.token;
    if (_refreshing || token == null || !_saved.joined) return;
    _refreshing = true;
    notifyListeners();
    final version = _viewVersion;
    try {
      final view = await _api.session(token: token);
      // An order sent meanwhile brought a newer view.
      if (version == _viewVersion) await _showView(view, token);
    } on ApiUnavailable {
      _tableNotice = TableNotice.offline;
    } on ApiError catch (error) {
      if (version == _viewVersion) {
        // The API has answered, so an earlier "offline" is no longer true.
        _tableNotice = null;
        await _dropToken(
          token,
          closed: error.code == 'session_closed',
          reviewUrl: error.body['review_url'] as String?,
        );
        // "Received" next to "closed" would be confusing.
        if (_phase == SendPhase.received) _phase = SendPhase.idle;
      }
    } finally {
      _refreshing = false;
      notifyListeners();
    }
  }

  bool _askingBill = false;
  bool _billFailed = false;
  bool get askingBill => _askingBill;

  /// The last attempt to ask for the bill may not have arrived.
  bool get billFailed => _billFailed;

  Future<void> requestBill(PaymentMethod method) async {
    final token = _saved.token;
    if (_askingBill || token == null || !_saved.joined) return;
    _askingBill = true;
    _billFailed = false;
    notifyListeners();
    try {
      await _showView(await _api.requestBill(method, token: token), token);
    } on ApiUnavailable {
      _billFailed = true;
    } on ApiError catch (error) {
      if (error.code == 'session_closed') {
        await _dropToken(token, closed: true);
      } else {
        _billFailed = true;
      }
    } finally {
      _askingBill = false;
      notifyListeners();
    }
  }

  /// Shows on this phone what the rest of the table has ordered.
  Future<void> joinTable() async {
    if (_joining) return;
    _joining = true;
    _tableNotice = null;
    notifyListeners();
    try {
      await _join();
    } on ApiUnavailable {
      _tableNotice = TableNotice.offline;
    } on ApiError catch (error) {
      _tableNotice = switch (error.code) {
        'no_active_session' => TableNotice.noActiveSession,
        'table_not_found' => TableNotice.tableNotFound,
        _ => TableNotice.unknown,
      };
    } finally {
      _joining = false;
      notifyListeners();
    }
  }

  Future<void> _join({bool mayRenewToken = true}) async {
    await _update(
      (state) =>
          state.token == null ? state.copyWith(token: newGuestToken()) : state,
    );
    final token = _saved.token!;
    try {
      final view = await _api.join(qrToken, token: token);
      await _update((state) => state.copyWith(joined: true, closed: false));
      await _showView(view, token);
    } on ApiError catch (error) {
      final tokenRefused =
          error.code == 'session_closed' || error.code == 'missing_token';
      if (!tokenRefused || !mayRenewToken) rethrow;
      await _dropToken(token, closed: false);
      await _join(mayRenewToken: false);
    }
  }

  Future<void> _showView(SessionView view, String token) async {
    _viewVersion++;
    // The menu is older than the currency of the table.
    final outdated =
        _menu != null &&
        view.currency != _menu!.currency &&
        view.currency != _view?.currency;
    _view = view;
    _viewLoadedAt = _now();
    _tableNotice = null;
    if (view.billRequested) _billFailed = false;
    if (outdated) unawaited(loadMenu(fresh: true));
    if (view.isClosed) await _dropToken(token, closed: true);
    notifyListeners();
  }

  /// Replaces a key that is no longer valid. A pending order keeps its own.
  Future<void> _dropToken(
    String token, {
    required bool closed,
    String? reviewUrl,
  }) async {
    await _update(
      (state) => state.token != token
          ? state
          : state.copyWith(
              token: newGuestToken(),
              joined: false,
              closed: closed,
              reviewUrl: () => reviewUrl,
            ),
    );
    if (!_saved.joined) _view = null;
  }
}
