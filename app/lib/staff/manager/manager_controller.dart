import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../shared/api_client.dart';
import '../../shared/currency.dart';
import '../actions.dart';
import '../feed.dart';
import '../models.dart';
import 'days.dart';
import 'loader.dart';
import 'manager_api.dart';
import 'manager_models.dart';
import 'manager_place.dart';
import 'order_history.dart';
import 'product_draft.dart';
import 'stats_board.dart';

/// All the state of the panel of one venue.
///
/// What is changed from a dialog returns the text of what is wrong with it, or
/// null once done, and throws [ApiUnavailable] or [ApiError] for the rest. What is
/// changed from the page itself goes through [actions], which says how it went.
class ManagerController extends ChangeNotifier {
  ManagerController({
    required this._api,
    required this.actions,
    required this._now,
    required this._onStaffChanged,
    required this._merchantId,
    required this._managed,
  }) {
    for (final part in _parts) {
      part.addListener(notifyListeners);
    }
  }

  final ManagerApi _api;
  final StaffActions actions;
  final DateTime Function() _now;

  /// The role or the name of whoever is signed in may be another one now.
  final Future<void> Function() _onStaffChanged;

  final String _merchantId;

  /// The venues that this person manages, [_merchantId] among them.
  final List<Merchant> Function() _managed;

  late final venue = Loader(_api.venue, onRefused: _onRefused);
  late final tables = Loader(_api.tables, onRefused: _onRefused);
  late final menu = Loader(_api.menu, onRefused: _onRefused);
  late final staff = Loader(_api.staff, onRefused: _onRefused);
  late final invitations = Loader(_api.invitations, onRefused: _onRefused);
  late final activeOrders = Feed<ActiveOrders>(
    _api.activeOrders,
    now: _now,
    onRefused: _onRefused,
  );
  late final history = OrderHistory(_api.history, onRefused: _onRefused);

  late final stats = StatsBoard(
    _api.stats,
    home: _merchantId,
    managed: _managed,
    onRefused: _onRefused,
  );

  List<ChangeNotifier> get _parts => [
    venue,
    tables,
    menu,
    staff,
    invitations,
    activeOrders,
    history,
    stats,
  ];

  bool _disposed = false;
  bool _active = false;
  ManagerPlace _place = ManagerPlace.home;

  ManagerPlace get place => _place;
  DateTime get today => spainDay(_now());

  /// The day of the statistics, never after today.
  DateTime get statsDay {
    final day = _place.day ?? today;
    return day.isAfter(today) ? today : day;
  }

  /// Whether the panel is on screen.
  set active(bool active) {
    if (active == _active) return;
    _active = active;
    _sync();
  }

  /// Without asking: see [mayLeave].
  void go(ManagerPlace place) {
    if (place == _place) return;
    if (place.page != ManagerPage.history) history.search = '';
    _place = place;
    _sync();
    notifyListeners();
  }

  void _sync() {
    activeOrders.active = _active && _place.page == ManagerPage.orders;
    if (!_active || _place.page != ManagerPage.stats) stats.pause();
    if (_active) unawaited(_load());
  }

  /// Every time a page is opened, because others may have changed it.
  Future<void> _load() => switch (_place.page) {
    ManagerPage.home => Future.wait([
      tables.load(),
      menu.load(),
      staff.load(),
      venue.load(),
    ]),
    ManagerPage.tables => tables.load(),
    // What is being edited must not be replaced by itself.
    ManagerPage.menu || ManagerPage.product => menu.load(),
    ManagerPage.staff => Future.wait([staff.load(), invitations.load()]),
    ManagerPage.orders => Future.value(),
    ManagerPage.history => history.show(_place.day ?? today),
    ManagerPage.stats => stats.show(statsDay, live: statsDay == today),
  };

  void _onRefused(ApiError error) {
    if (error.code == 'forbidden') unawaited(_onStaffChanged());
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final part in _parts) {
      part.dispose();
    }
    super.dispose();
  }

  // ------------------------------------------------------------ Unsaved changes

  Future<bool> Function()? _leaveCheck;

  /// Set by a form while it is open. It asks if something would be lost.
  set leaveCheck(Future<bool> Function()? check) => _leaveCheck = check;

  /// Only the one who set it can remove it: another form may be open already.
  void dropLeaveCheck(Future<bool> Function() check) {
    if (_leaveCheck == check) _leaveCheck = null;
  }

  /// To be asked before moving anywhere else.
  Future<bool> mayLeave() async => await _leaveCheck?.call() ?? true;

  // ----------------------------------------------------------------------- Setup

  /// Null until it is known. Later, the last known.
  bool? get hasTables => tables.data?.any((table) => table.isActive);
  bool? get hasMenu {
    final menu = this.menu.data;
    return menu == null ? null : menu.visibleProducts > 0;
  }

  /// Whether customers would find somebody to attend them.
  bool? get someoneOnShift =>
      staff.data?.any((person) => person.onShiftSince != null);

  /// Whether something that was missing to take orders has been created here.
  bool _settingUp = false;

  /// What comes after what has just been created, while the venue is not ready yet.
  /// Null if there is nothing to say.
  ({String body, ({String label, VoidCallback run}) action})? _nextStep() {
    final hasTables = this.hasTables, hasMenu = this.hasMenu;
    if (!_settingUp || hasTables == null || hasMenu == null) return null;
    if (hasTables && hasMenu) _settingUp = false;
    final (body, label, place) = switch ((hasTables, hasMenu)) {
      (_, false) => (
        'Lo siguiente es crear la carta.',
        'Ir a la carta',
        const ManagerPlace.menu(),
      ),
      (false, _) => (
        'Lo siguiente es crear las mesas.',
        'Ir a las mesas',
        const ManagerPlace(ManagerPage.tables),
      ),
      _ => (
        'Ya tienes mesas y carta. Los clientes podrán pedir cuando haya alguien '
            'en turno.',
        'Ver el resumen',
        ManagerPlace.home,
      ),
    };
    return (
      body: body,
      action: (
        label: label,
        run: () async {
          if (await mayLeave()) go(place);
        },
      ),
    );
  }

  /// Called on leaving the form after saving.
  void showNextStep() {
    if (_nextStep() case (:final body, :final action)) {
      actions.show(
        'next-step',
        ActionNotice(
          kind: NoticeKind.done,
          title: 'Siguiente paso',
          body: body,
          action: action,
        ),
      );
    }
  }

  // --------------------------------------------------------------------- Helpers

  /// Runs [change] and shows the result, whatever it is.
  Future<T> _change<T>(Loader<Object?> loader, Future<T> Function() change) =>
      change().whenComplete(loader.load);

  /// The same, telling how it went. The button is busy until the page is up to
  /// date.
  Future<bool> _act(
    String key,
    Loader<Object?> loader,
    Future<void> Function() change, {
    required String failure,
    ({String title, String? body})? done,
  }) async {
    final ok = await actions.run(
      key,
      () => _change(loader, change),
      failure: failure,
      onRefused: _refusal,
    );
    if (ok && done != null) {
      actions.show(
        key,
        ActionNotice(kind: NoticeKind.done, title: done.title, body: done.body),
      );
    }
    return ok;
  }

  ActionNotice? _refusal(ApiError error) {
    _onRefused(error);
    final text = refusalText(error);
    return text == null
        ? null
        : ActionNotice(
            kind: NoticeKind.info,
            title: text.title,
            body: text.body,
          );
  }

  /// What the errors of the panel mean. Null for the rest.
  static ({String title, String body})? refusalText(ApiError error) =>
      switch (error.code) {
        'table_in_use' => (
          title: 'La mesa está ocupada',
          body: 'Ciérrala primero desde Mesas y después retírala.',
        ),
        'label_taken' => (
          title: 'Ya hay una mesa activa con ese nombre',
          body: 'Cambia antes el nombre de la que está activa.',
        ),
        'too_many_tables' => (
          title: 'Has llegado al máximo de mesas',
          body: 'Puede haber hasta 200 activas. Retira alguna primero.',
        ),
        'too_many_sections' => (
          title: 'Has llegado al máximo de secciones',
          body:
              'Puede haber hasta 50, contando las retiradas. Aprovecha una de '
              'ellas: restáurala y cámbiale el nombre.',
        ),
        'too_many_products' => (
          title: 'Has llegado al máximo de productos',
          body:
              'Puede haber hasta 500, contando los retirados. Aprovecha uno de '
              'ellos: restáuralo y edítalo.',
        ),
        'tables_open' => (
          title: 'Hay mesas sin cerrar',
          body:
              'Cierra primero todas las mesas, también las que están por '
              'confirmar. Después podrás cambiar la divisa.',
        ),
        'currency_changed' => (
          title: 'La divisa del local ha cambiado',
          body:
              'No se ha guardado, pero lo que has escrito sigue aquí. Vuelve a '
              'intentarlo y revisa los precios.',
        ),
        'product_changed' => (
          title: 'Alguien ha cambiado este producto',
          body: 'Cierra esto y ábrelo otra vez para ver cómo está ahora.',
        ),
        'menu_changed' => (
          title: 'La carta ha cambiado',
          body: 'Alguien la ha cambiado a la vez. Revísala y repítelo.',
        ),
        'last_manager' => (
          title: 'Hace falta otra persona encargada',
          body:
              'Es la única persona encargada y el bar no puede quedarse sin '
              'nadie que lo administre. Da antes ese puesto a otra persona.',
        ),
        'account_required' => (
          title: 'Necesita una cuenta con correo',
          body:
              'Para dar el puesto de encargado o encargada, usa «Invitar»: así '
              'podrá recuperar su acceso.',
        ),
        'staff_inactive' => (
          title: 'Esa persona no tiene acceso',
          body: 'Reactívala antes de darle un QR.',
        ),
        'invitation_used' => (
          title: 'Esa invitación ya se ha usado',
          body: 'La persona ya está en la lista del personal.',
        ),
        'too_many_invitations' => (
          title: 'Hay demasiadas invitaciones pendientes',
          body: 'Anula las que ya no hagan falta y vuelve a intentarlo.',
        ),
        'forbidden' => (
          title: 'Ya no puedes administrar este bar',
          body: 'Alguien ha cambiado tu puesto.',
        ),
        'section_not_found' ||
        'product_not_found' ||
        'option_not_found' ||
        'staff_not_found' ||
        'table_not_found' ||
        'invitation_not_found' => (
          title: 'Eso ya no existe',
          body: 'Alguien lo ha cambiado. Revisa cómo está ahora.',
        ),
        _ => null,
      };

  // ----------------------------------------------------------------------- Venue

  Future<String?> renameMerchant(String name) async {
    await _api.renameMerchant(name);
    await _onStaffChanged();
    return null;
  }

  Future<void> saveReviewUrl(String? url) =>
      _change(venue, () => _api.saveReviewUrl(url));

  /// Everything with amounts is asked for again, also after losing the answer: it may
  /// have been changed.
  Future<void> saveCurrency(Currency currency) =>
      _change(venue, () => _api.saveCurrency(currency)).whenComplete(() {
        unawaited(menu.load());
        unawaited(stats.reload());
        unawaited(_onStaffChanged());
      });

  // ---------------------------------------------------------------------- Tables

  /// The names that no active table has yet, as far as this device knows.
  bool isLabelTaken(String label) =>
      tables.data?.any((table) => table.isActive && table.label == label) ??
      false;

  Future<CreatedTables> createTables(List<String> labels) async {
    if (hasTables == false) _settingUp = true;
    final result = await _change(tables, () => _api.createTables(labels));
    final created = result.created.length;
    final existing = result.existing;
    final next = _nextStep();
    actions.show(
      'tables',
      ActionNotice(
        kind: existing.isEmpty ? NoticeKind.done : NoticeKind.info,
        title: switch (created) {
          0 => 'No se ha creado ninguna mesa',
          1 => '${result.created.single.label} creada',
          _ => '$created mesas creadas',
        },
        body: existing.isEmpty
            ? 'Ya puedes imprimir su QR.${next == null ? '' : ' ${next.body}'}'
            : 'Ya existían: ${existing.join(', ')}.',
        action: next?.action,
      ),
    );
    return result;
  }

  Future<String?> renameTable(ManagedTable table, String label) async {
    if (label == table.label) return null;
    try {
      await _change(tables, () => _api.renameTable(table.id, label));
      return null;
    } on ApiError catch (error) {
      if (error.code != 'label_taken') rethrow;
      return 'Ya hay una mesa activa con ese nombre';
    }
  }

  Future<bool> setTableActive(ManagedTable table, bool active) => _act(
    'managed-table:${table.id}',
    tables,
    () => _api.setTableActive(table.id, active),
    failure: '${active ? 'restaurar' : 'retirar'} ${table.label}',
    done: active
        ? (
            title: '${table.label} vuelve a estar activa',
            body: 'El QR que ya tenías impreso sirve otra vez.',
          )
        : (title: '${table.label} retirada', body: null),
  );

  Future<bool> renewQr(ManagedTable table) => _act(
    'managed-table:${table.id}',
    tables,
    () => _api.renewQr(table),
    failure: 'renovar el QR de ${table.label}',
    done: (
      title: 'QR de ${table.label} renovado',
      body: 'El anterior ya no sirve. Imprime el nuevo.',
    ),
  );

  bool isManagedTableBusy(ManagedTable table) =>
      actions.isBusy('managed-table:${table.id}');

  // ------------------------------------------------------------------------ Menu

  /// Creates the section if there is none with this [id].
  Future<String?> saveSection(String id, String name) async {
    await _change(menu, () => _api.saveSection(id, name));
    return null;
  }

  Future<bool> setSectionActive(MenuSection section, bool active) => _act(
    'section:${section.id}',
    menu,
    () => _api.setSectionActive(section.id, active),
    failure: '${active ? 'restaurar' : 'retirar'} ${section.name}',
    done: (
      title: active
          ? '${section.name} vuelve a la carta'
          : '${section.name} retirada de la carta',
      body: active ? 'La encontrarás al final.' : null,
    ),
  );

  Future<void> savePhoto(String productId, String photoId, Uint8List image) =>
      _change(menu, () => _api.savePhoto(productId, photoId, image));

  Future<void> deletePhoto(String productId) =>
      _change(menu, () => _api.deletePhoto(productId));

  Future<void> translateSection(String id, String? name) =>
      _change(menu, () => _api.translateSection(id, name));

  /// By id, null for what is not translated.
  Future<void> translateProduct(
    MenuProduct product, {
    required String? name,
    required String? description,
    required Map<String, String?> groups,
    required Map<String, String?> options,
  }) => _change(
    menu,
    () => _api.translateProduct(
      product.id,
      version: product.version,
      name: name,
      description: description,
      groups: groups,
      options: options,
    ),
  );

  Future<bool> setProductActive(MenuProduct product, bool active) => _act(
    'product:${product.id}',
    menu,
    () => _api.setProductActive(product.id, active),
    failure: '${active ? 'restaurar' : 'retirar'} ${product.name}',
    done: (
      title: active
          ? '${product.name} vuelve a la carta'
          : '${product.name} retirado de la carta',
      body: active ? 'Lo encontrarás al final de su sección.' : null,
    ),
  );

  Future<bool> setProductAvailable(MenuProduct product, bool available) => _act(
    'product:${product.id}',
    menu,
    () => _api.setProductAvailable(product.id, available),
    failure:
        'marcar ${product.name} como ${available ? 'disponible' : 'agotado'}',
  );

  Future<bool> setOptionAvailable(MenuOption option, bool available) => _act(
    'option:${option.id}',
    menu,
    () => _api.setOptionAvailable(option.id, available),
    failure:
        'marcar ${option.name} como ${available ? 'disponible' : 'agotada'}',
  );

  bool isProductBusy(MenuProduct product) =>
      actions.isBusy('product:${product.id}');
  bool isOptionBusy(MenuOption option) => actions.isBusy('option:${option.id}');
  bool isSectionBusy(MenuSection section) =>
      actions.isBusy('section:${section.id}');

  Future<void> orderSections(List<String> ids) =>
      _change(menu, () => _api.orderSections(ids));

  Future<void> orderProducts(String sectionId, List<String> ids) =>
      _change(menu, () => _api.orderProducts(sectionId, ids));

  /// Returns null once saved, or what somebody else has saved meanwhile. In that
  /// case nothing has been overwritten, and [draft] is as it was.
  Future<SaveConflict?> saveProduct(ProductDraft draft) async {
    if (hasMenu == false) _settingUp = true;
    final creating = draft.isNew;
    var refused = false;
    try {
      await _change(menu, () => _api.saveProduct(draft));
    } on ApiUnavailable {
      if (creating) draft.mayExist = true;
      rethrow;
    } on ApiError catch (error) {
      if (error.code != 'product_changed') rethrow;
      refused = true;
    }
    // Creating it again changes nothing. If an earlier attempt did arrive, what
    // has been typed since then has not been saved.
    if (!refused && !(creating && draft.mayExist)) return null;

    final menuNow = menu.data;
    final saved = menuNow?.product(draft.id);
    if (menu.failure != null || menuNow == null || saved == null) {
      throw const ApiUnavailable(reached: true);
    }
    final (section, product) = saved;
    final differences = draft.differencesFrom(section, product, menuNow);
    // It was ours: only the answer was lost.
    if (differences.isEmpty) return null;
    if (!refused && product.version == 1) {
      draft.version = 1;
      return saveProduct(draft);
    }
    return SaveConflict(section, product, differences);
  }

  // ----------------------------------------------------------------------- Staff

  Future<bool> updateStaff(
    StaffEntry person, {
    StaffRole? role,
    bool? isActive,
  }) async {
    final name = person.name ?? 'esta persona';
    final ok = await _act(
      'staff:${person.id}',
      staff,
      () => _api.updateStaff(
        person.id,
        role: role ?? person.role,
        isActive: isActive ?? person.isActive,
      ),
      failure: 'cambiar a $name',
      done: (
        title: switch (isActive) {
          true => '$name vuelve a tener acceso',
          false => '$name ya no tiene acceso',
          null => 'Puesto de $name: ${(role ?? person.role).label}',
        },
        body: null,
      ),
    );
    if (ok && person.isMe) await _onStaffChanged();
    return ok;
  }

  bool isStaffBusy(StaffEntry person) => actions.isBusy('staff:${person.id}');

  /// Somebody without an account. The [id] is the same on every attempt.
  Future<void> addStaff(String id, String name, StaffRole role) =>
      _change(staff, () => _api.addStaff(id, name, role));

  /// A code to come in with a phone. The phone used until now is left out.
  Future<NewAccess> newAccess(String staffId) =>
      _change(staff, () => _api.newAccess(staffId));

  Future<NewInvitation> invite(StaffRole role) =>
      _change(invitations, () => _api.invite(role));

  Future<bool> revokeInvitation(Invitation invitation) => _act(
    'invitation:${invitation.id}',
    invitations,
    () => _api.revokeInvitation(invitation.id),
    failure: 'anular la invitación',
    done: (title: 'Invitación anulada', body: 'Su enlace ya no sirve.'),
  );

  bool isInvitationBusy(Invitation invitation) =>
      actions.isBusy('invitation:${invitation.id}');
}

/// Somebody saved the product while it was being edited.
class SaveConflict {
  const SaveConflict(this.section, this.product, this.differences);

  final MenuSection section;
  final MenuProduct product;
  final List<Difference> differences;
}
