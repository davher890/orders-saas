import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../shared/api_client.dart';
import '../shared/key_value_store.dart';
import '../shared/side.dart';
import 'device.dart';
import 'manager/manager_place.dart';
import 'merchant_access.dart';
import 'models.dart';
import 'push_alerts.dart';
import 'staff_controller.dart';
import 'staff_session.dart';

enum EntryStep {
  opening,
  signIn,
  signUp,

  /// The account exists, but has not said what to call it.
  name,

  /// A link to join a venue, whether signed in or not.
  invitation,

  /// A code for somebody without an account.
  access,
  merchants,
  newMerchant,

  /// Asking who this person is at the venue.
  entering,
  inside,
}

/// Why the app is choosing a venue again.
typedef LeftMerchant = ({String name, bool byThemselves});

typedef InvitationInfo = ({String merchantName, StaffRole role});
typedef AccessInfo = ({
  String merchantName,
  String name,
  StaffRole role,

  /// Whether the server sends alerts to a locked phone.
  bool hasAlerts,
});

/// Whether [text] is a link like `https://…/enter#code`.
bool isAccessLink(String text) => text.contains('/enter#');

/// The token of a link like `https://…/invite#token`, or of the token alone.
String? invitationToken(String text) {
  final clean = text.trim();
  final token = clean.contains('#')
      ? clean.substring(clean.lastIndexOf('#') + 1)
      : clean;
  return RegExp(r'^[A-Za-z0-9_-]{16,200}$').hasMatch(token) ? token : null;
}

/// The way in: who one is, and at which venue. It holds the state of only one venue
/// at a time, and drops all of it when leaving.
class Entry extends ChangeNotifier {
  Entry({
    required this._client,
    required this.session,
    required this._store,
    required this.device,
    required this._preferences,
    this._now,
  }) {
    session.addListener(_onSession);
  }

  static const _lastKey = 'staff.merchant';

  final ApiClient _client;
  final StaffSession session;

  /// Where the session is kept too.
  final KeyValueStore _store;
  final Device device;
  final KeyValueStore _preferences;
  final DateTime Function()? _now;

  /// Changes with the venue, so that nothing late can act on another one.
  int _epoch = 0;
  bool _disposed = false;
  bool _visible = true;
  bool _wasSignedIn = false;
  bool _signingUp = false;
  bool _creating = false;
  bool _quitting = false;
  Uri? _wanted;
  String? _invitation;
  String? _code;
  MerchantAccess? _access;
  StaffController? _controller;
  Exception? _problem;
  LeftMerchant? _left;
  String? _lastId;

  /// Goes from one form to the other. Never the password.
  String email = '';

  StaffController? get controller => _controller;
  String? get invitation => _invitation;
  String? get code => _code;

  /// The one being entered.
  Merchant? get merchant => _access?.merchant;

  /// Why it cannot be entered: [ApiUnavailable] or [ApiError].
  Exception? get problem => _problem;
  LeftMerchant? get left => _left;

  /// The last one used on this device.
  String? get lastMerchantId => _lastId;

  EntryStep get step {
    final account = session.account;
    if (!session.restored) return EntryStep.opening;
    if (_code != null) return EntryStep.access;
    if (account != null && account.name == null) return EntryStep.name;
    if (_invitation != null) return EntryStep.invitation;
    if (account == null) {
      return _signingUp ? EntryStep.signUp : EntryStep.signIn;
    }
    if (_controller != null) return EntryStep.inside;
    if (_access != null) return EntryStep.entering;
    return _creating ? EntryStep.newMerchant : EntryStep.merchants;
  }

  static final _entrance = Uri(path: staffEntrance);

  /// What the browser shows as the address of this step.
  Uri get address => switch (step) {
    _ when _code != null => Uri(path: '/enter', fragment: _code),
    // Until it is accepted, so that reloading the page does not lose it.
    _ when _invitation != null => Uri(path: '/invite', fragment: _invitation),
    EntryStep.signUp => Uri(path: '/sign-up'),
    EntryStep.merchants => Uri(path: '/merchants'),
    EntryStep.newMerchant => Uri(path: '/merchants/new'),
    EntryStep.inside => _controller!.address ?? _entrance,
    // Where it was cut short is only remembered, to go back there.
    EntryStep.signIn when session.expired => _entrance,
    _ => _wanted ?? _entrance,
  };

  Future<void> start() async {
    _lastId = await _readLast();
    await session.restore();
    if (_disposed) return;
    _wasSignedIn = session.account != null;
    _goIn(rememberLast: true);
  }

  Future<String?> _readLast() async {
    if (device.tabNote case final note?) return note;
    try {
      return await _preferences.read(_lastKey);
    } catch (_) {
      return null;
    }
  }

  /// Follows an address of the browser, or a link that has been opened.
  void open(Uri uri) {
    final segments = [
      ...uri.pathSegments.where((segment) => segment.isNotEmpty),
    ];
    final path = segments.firstOrNull;
    final first = isStaffEntrance('/$path') ? null : path;
    final isLink = first == 'invite' || first == 'enter';
    final token = isLink ? invitationToken(uri.fragment) : null;
    if (token != null) {
      first == 'enter' ? openAccess(token) : openInvitation(token);
      return;
    }
    // Back from an invitation is leaving it for later.
    final hadInvitation = _invitation != null || _code != null;
    _invitation = null;
    _code = null;
    if (_controller case final controller?) {
      controller.open(uri);
      notifyListeners();
      return;
    }
    _signingUp = first == 'sign-up';
    _creating = first == 'merchants' && segments.length > 1;
    if (!const {
      null,
      'invite',
      'enter',
      'sign-up',
      'merchants',
    }.contains(first)) {
      _wanted = uri;
    }
    if (hadInvitation) _goIn(rememberLast: true);
    notifyListeners();
  }

  void setVisible(bool visible) {
    _visible = visible;
    _controller?.setVisible(visible);
  }

  void _onSession() {
    final signedIn = session.account != null;
    if (!signedIn && _wasSignedIn) {
      // After signing in again, back to the same place.
      if (session.expired) _wanted = _controller?.address;
      _drop();
      _left = null;
      _creating = false;
      _signingUp = false;
      unawaited(_forgetMember());
      // Also when the session has ended on its own: somebody else may come next.
      unawaited(_forgetPush());
    }
    _wasSignedIn = signedIn;
    notifyListeners();
  }

  Future<void> _forgetMember() async {
    try {
      await _store.write(MerchantAccess.storageKey, '');
    } catch (_) {
      // It is only a copy of what the API says.
    }
  }

  Future<void> _forgetPush() => PushAlerts.forget(device, _preferences);

  // -------------------------------------------------------------------- Account

  Future<void> signIn(String email, String password) async {
    // Back to where it was cut short.
    final again = session.expired;
    await session.signIn(email, password);
    await _forgetMember();
    _goIn(rememberLast: again);
  }

  Future<void> signUp(String email, String name, String password) async {
    await session.signUp(email, name, password);
    await _forgetMember();
    _signingUp = false;
    _goIn();
  }

  void showSignUp(bool signUp) {
    _signingUp = signUp;
    notifyListeners();
  }

  Future<void> giveName(String name) async {
    await session.rename(name);
    _goIn();
  }

  Future<void> signOut() async {
    await _controller?.sendWaiting();
    _wanted = null;
    _invitation = null;
    _code = null;
    // While the server still knows who is asking.
    await _controller?.push?.remove();
    await _forgetPush();
    await session.signOut();
  }

  /// Straight in when there is nothing to choose.
  void _goIn({bool rememberLast = false}) {
    final account = session.account;
    if (_disposed ||
        account == null ||
        account.name == null ||
        _invitation != null ||
        _code != null ||
        _access != null) {
      notifyListeners();
      return;
    }
    final merchant =
        account.merchants.singleOrNull ??
        (rememberLast ? account.merchant(_lastId) : null);
    if (merchant != null && !_creating) {
      enter(merchant);
    } else {
      notifyListeners();
    }
  }

  // --------------------------------------------------------------------- Venues

  Future<void> reloadMerchants() => session.loadAccount();

  void showNewMerchant(bool creating) {
    _creating = creating;
    notifyListeners();
  }

  /// Creates a venue and enters its panel. The [id] is the same on every attempt.
  Future<void> createMerchant(String id, String name) async {
    var merchant = await session.createMerchant(id, name);
    // An earlier attempt had arrived, with another name.
    if (merchant.name != name) {
      await session.send(
        (token) => _client.put(
          '/v1/manager/merchant',
          token: token,
          merchant: merchant.id,
          body: jsonEncode({'name': name}),
        ),
      );
      merchant = Merchant(id: merchant.id, name: name, role: merchant.role);
      await session.updateMerchant(merchant);
    }
    if (_disposed) return;
    _creating = false;
    _wanted = ManagerPlace.home.uri;
    enter(merchant);
  }

  void enter(Merchant merchant) {
    _drop();
    _creating = false;
    _left = null;
    _lastId = merchant.id;
    device.tabNote = merchant.id;
    unawaited(
      // Otherwise, it asks which one next time.
      _preferences.write(_lastKey, merchant.id).catchError((Object _) {}),
    );
    final access = _access = MerchantAccess(
      merchant: merchant,
      session: session,
      client: _client,
      store: _store,
      onLost: () => _lose(merchant),
    );
    access.addListener(_onMember);
    notifyListeners();
    unawaited(_enter(access));
  }

  /// How all the venues that this person manages are doing, in the panel of one.
  void openStats() {
    final managed = session.account!.managed;
    _wanted = const ManagerPlace.stats().uri;
    enter(managed.where((m) => m.id == _lastId).firstOrNull ?? managed.first);
  }

  Future<void> retryEnter() async {
    if (_access case final access? when _problem != null) {
      _problem = null;
      notifyListeners();
      await _enter(access);
    }
  }

  Future<void> _enter(MerchantAccess access) async {
    final epoch = _epoch;
    await access.restore();
    if (epoch != _epoch) return;
    if (access.member != null) {
      _onMember();
      return;
    }
    try {
      final member = await access.loadMember();
      if (epoch == _epoch) await access.updateMember(member);
    } on Exception catch (error) {
      if (epoch != _epoch) return;
      _problem = error;
      notifyListeners();
    }
  }

  /// One controller per venue and role.
  void _onMember() {
    final access = _access!;
    final current = _controller;
    if (current?.role == access.member!.role) return;
    final changedRole = current != null;
    current?.dispose();
    final controller = _controller = StaffController(
      access: access,
      device: device,
      preferences: _preferences,
      now: _now,
    );
    controller
      ..setVisible(_visible)
      ..addListener(notifyListeners);
    unawaited(controller.start(changedRole ? null : _wanted));
    _wanted = null;
    notifyListeners();
  }

  /// This person no longer works there. The API has said so. The list of venues is
  /// asked for again when it is shown.
  void _lose(Merchant merchant) {
    if (_quitting) return;
    _drop();
    _wanted = null;
    _left = (name: merchant.name, byThemselves: false);
    notifyListeners();
  }

  /// Goes back to the choice. What could still be undone must have been sent.
  void leave() {
    _drop();
    _wanted = null;
    _left = null;
    notifyListeners();
  }

  /// Stops working at this venue for good. Throws [ApiError] or [ApiUnavailable].
  Future<void> quit() async {
    final controller = _controller;
    if (controller == null || _quitting) return;
    final name = controller.staff.merchantName;
    _quitting = true;
    var stays = true;
    try {
      await controller.sendWaiting();
      await controller.push?.remove();
      await controller.leaveMerchant();
      stays = false;
    } on ApiError catch (error) {
      // An earlier attempt had arrived.
      if (error.code != 'not_staff') rethrow;
      stays = false;
    } finally {
      _quitting = false;
      if (stays) unawaited(controller.push?.check());
    }
    // Meanwhile, the session may have ended.
    if (controller != _controller) return;
    leave();
    if (session.hasNoAccount) {
      // It was the only place they could go.
      await session.forget();
      return;
    }
    _left = (name: name, byThemselves: true);
    notifyListeners();
  }

  /// Nothing of the venue stays: neither its state nor what is on its way.
  void _drop() {
    _epoch++;
    _access
      ?..removeListener(_onMember)
      ..close();
    _access = null;
    _controller?.dispose();
    _controller = null;
    _problem = null;
  }

  // ---------------------------------------------------------------- Invitations

  void openInvitation(String token) {
    if (token == _invitation) return;
    _drop();
    _code = null;
    _invitation = token;
    notifyListeners();
  }

  Future<InvitationInfo> lookUpInvitation() async {
    final json = await _client.post(
      '/v1/invitations/lookup',
      body: jsonEncode({'token': _invitation}),
    );
    try {
      return (
        merchantName: json['merchant_name'] as String,
        role: StaffRole.values.byName(json['role'] as String),
      );
    } catch (_) {
      throw const ApiUnavailable(reached: true);
    }
  }

  Future<void> acceptInvitation() async {
    final token = _invitation;
    if (token == null) return;
    final merchant = await session.acceptInvitation(token);
    if (token != _invitation) return;
    _invitation = null;
    _wanted = null;
    enter(merchant);
  }

  /// This person already works there: the link has not been used up.
  Future<void> enterInvited(String merchantName) async {
    final account = await session.loadAccount();
    final merchant = account.merchants
        .where((merchant) => merchant.name == merchantName)
        .singleOrNull;
    _invitation = null;
    _wanted = null;
    merchant == null ? notifyListeners() : enter(merchant);
  }

  void dismissInvitation() {
    _invitation = null;
    _goIn(rememberLast: true);
  }

  // --------------------------------------------------------------------- Access

  void openAccess(String code) {
    if (code == _code) return;
    _drop();
    _invitation = null;
    _code = code;
    notifyListeners();
  }

  Future<AccessInfo> lookUpAccess() async {
    final json = await _client.post(
      '/v1/access/lookup',
      body: jsonEncode({'code': _code}),
    );
    try {
      return (
        merchantName: json['merchant_name'] as String,
        name: json['name'] as String,
        role: StaffRole.values.byName(json['role'] as String),
        hasAlerts: json['has_alerts'] == true,
      );
    } catch (_) {
      throw const ApiUnavailable(reached: true);
    }
  }

  Future<void> useAccess() async {
    final code = _code;
    if (code == null) return;
    await session.useCode(code);
    // What was known of whoever used this device before.
    await _forgetMember();
    await _forgetPush();
    if (code != _code) return;
    dismissAccess();
  }

  void dismissAccess() {
    _code = null;
    _wanted = null;
    _goIn(rememberLast: true);
  }

  // ----------------------------------------------------------------------------

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    session.removeListener(_onSession);
    _drop();
    super.dispose();
  }
}
