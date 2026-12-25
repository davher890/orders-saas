import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../shared/api_client.dart';
import '../shared/ids.dart';
import '../shared/key_value_store.dart';
import 'models.dart';

/// Where the session is kept: Keychain on iOS and a Keystore key on Android.
///
/// On the web it is localStorage, as is. The web version of the plugin encrypts
/// there too, but keeps the key next to the data, and needs HTTPS.
KeyValueStore sessionStore() => kIsWeb ? BrowserStore() : _SecureStore();

class _SecureStore implements KeyValueStore {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      // Readable after the first unlock, and never copied to another phone.
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

class _Saved {
  const _Saved({
    required this.access,
    required this.refresh,
    required this.account,
    required this.owner,
  });

  /// An answer of the API has this shape too, except for the [owner].
  factory _Saved.fromJson(Json json, {String? owner}) => _Saved(
    access: json['access_token'] as String,
    refresh: json['refresh_token'] as String,
    account: Account.fromJson(json['account'] as Json),
    owner: owner ?? json['owner'] as String,
  );

  final String access;
  final String refresh;
  final Account account;

  /// Made on each sign in and kept on renewals. It tells the session of another
  /// person who has signed in on another tab.
  final String owner;

  _Saved withAccount(Account account) =>
      _Saved(access: access, refresh: refresh, account: account, owner: owner);

  Json toJson() => {
    'access_token': access,
    'refresh_token': refresh,
    'account': account.toJson(),
    'owner': owner,
  };
}

/// Who is signed in, and every request made in their name. What belongs to one
/// venue is in `MerchantAccess`.
class StaffSession extends ChangeNotifier {
  StaffSession({required this._client, required this._store});

  static const storageKey = 'staff.session.v2';

  final ApiClient _client;
  final KeyValueStore _store;

  _Saved? _current;
  bool _restored = false;
  bool _expired = false;

  /// Changes on every sign in and sign out, so that an answer that arrives late
  /// cannot bring back a session that has ended.
  int _epoch = 0;
  Future<void>? _renewing;

  bool get restored => _restored;
  Account? get account => _current?.account;

  /// Whether the app has signed out on its own.
  bool get expired => _expired;

  Future<void> restore() async {
    _current = await _read();
    _restored = true;
    notifyListeners();
  }

  /// Throws [ApiError] or [ApiUnavailable].
  Future<void> signIn(String email, String password) =>
      _open('/v1/auth/login', {'email': email, 'password': password});

  /// Creates the account and signs in. Throws like [signIn].
  Future<void> signUp(String email, String name, String password) => _open(
    '/v1/auth/sign-up',
    {'email': email, 'name': name, 'password': password},
  );

  Future<void> _open(String path, Json body) async {
    final epoch = _epoch;
    final session = _parse(
      await _client.post(path, body: jsonEncode(body)),
      owner: newUuid(),
    );
    if (epoch != _epoch) return;
    _epoch++;
    _expired = false;
    await _keep(session);
  }

  /// Signs out on this device whatever happens with the request.
  Future<void> signOut() async {
    try {
      await send((token) => _client.post('/v1/auth/logout', token: token))
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Without a connection, the session on the server ends on its own.
    }
    await _end(_epoch, expired: false);
  }

  // ------------------------------------------------------------------- Account

  /// Asks again for the name and the venues.
  Future<Account> loadAccount() => _account(
    (token) => _client.get('/v1/account', token: token),
    (json) => Account.fromJson(json),
  );

  Future<Account> rename(String name) => _account(
    (token) => _client.put(
      '/v1/account',
      token: token,
      body: jsonEncode({'name': name}),
    ),
    (json) => Account.fromJson(json),
  );

  /// The [id] is made here, so that trying again does not create another one.
  Future<Merchant> createMerchant(String id, String name) => _join(
    (token) => _client.post(
      '/v1/account/merchants',
      token: token,
      body: jsonEncode({'id': id, 'name': name}),
    ),
  );

  Future<Merchant> acceptInvitation(String invitation) => _join(
    (token) => _client.post(
      '/v1/invitations/accept',
      token: token,
      body: jsonEncode({'token': invitation}),
    ),
  );

  Future<Merchant> _join(Future<Json> Function(String token) request) async {
    late final Merchant merchant;
    await _account(request, (json) {
      merchant = Merchant.fromJson(json);
      return account!.withMerchant(merchant);
    });
    return merchant;
  }

  /// Something here has shown that a venue has changed.
  Future<void> updateMerchant(Merchant merchant) async {
    final account = this.account;
    final known = account?.merchant(merchant.id);
    if (account == null ||
        known == null ||
        known.name == merchant.name && known.role == merchant.role) {
      return;
    }
    await _setAccount(
      Account(
        name: account.name,
        merchants: [
          for (final other in account.merchants)
            other.id == merchant.id ? merchant : other,
        ],
      ),
    );
  }

  Future<Account> _account(
    Future<Json> Function(String token) request,
    Account Function(Json json) read,
  ) async {
    final epoch = _epoch;
    final json = await send(request);
    _checkEpoch(epoch);
    final Account account;
    try {
      account = read(json);
    } catch (_) {
      throw const ApiUnavailable(reached: true);
    }
    await _setAccount(account);
    return account;
  }

  Future<void> _setAccount(Account account) =>
      _keep(_current!.withAccount(account));

  // ------------------------------------------------------------------ Requests

  /// Runs [request] with the key of the session. If it has expired, renews it
  /// once, however many requests are waiting, and repeats the request once.
  Future<Json> send(Future<Json> Function(String token) request) async {
    final epoch = _epoch;
    final used = _current;
    if (used == null) throw const ApiError(401, 'session_expired');
    try {
      return await request(used.access);
    } on ApiError catch (error) {
      if (error.status != 401) rethrow;
    }

    _checkEpoch(epoch);
    // If another request has already renewed it, the new key is there.
    if (_current!.access == used.access) {
      await (_renewing ??= _renew().whenComplete(() => _renewing = null));
      _checkEpoch(epoch);
    }
    try {
      return await request(_current!.access);
    } on ApiError catch (error) {
      // Refused with a key just made: not a reason to sign anyone out.
      if (error.status == 401) throw const ApiUnavailable(reached: true);
      rethrow;
    }
  }

  void _checkEpoch(int epoch) {
    if (epoch != _epoch) throw const ApiError(401, 'session_expired');
  }

  /// The renewal key changes on every use. If the answer is lost, the old one is
  /// kept and used again: only `session_expired` ends the session.
  Future<void> _renew() async {
    final epoch = _epoch;
    final used = _current!;
    if (await _adoptFromAnotherTab(used, epoch)) return;
    final Json json;
    try {
      json = await _client.post(
        '/v1/auth/refresh',
        body: jsonEncode({'refresh_token': used.refresh}),
      );
    } on ApiError catch (error) {
      if (error.code == 'session_expired') {
        if (await _adoptFromAnotherTab(used, epoch)) return;
        await _end(epoch, expired: true);
      }
      rethrow;
    }
    final renewed = _parse(json, owner: used.owner);
    if (epoch == _epoch) await _keep(renewed);
  }

  /// Tabs of one browser share the session, and only one can use each key.
  Future<bool> _adoptFromAnotherTab(_Saved used, int epoch) async {
    final saved = await _read();
    if (epoch != _epoch) return true;
    if (saved == null ||
        saved.refresh == used.refresh ||
        saved.owner != used.owner ||
        // This tab could not save its last key, so the saved one is older.
        _unsaved) {
      return false;
    }
    _current = saved;
    notifyListeners();
    return true;
  }

  bool _unsaved = false;

  Future<void> _keep(_Saved session) async {
    _current = session;
    await _write(jsonEncode(session.toJson()));
    notifyListeners();
  }

  Future<void> _end(int epoch, {required bool expired}) async {
    if (epoch != _epoch || _current == null) return;
    _epoch++;
    _current = null;
    _expired = expired;
    notifyListeners();
    // An empty text is "nobody": the store only reads and writes.
    await _write('');
  }

  Future<void> _write(String value) async {
    try {
      await _store.write(storageKey, value);
      _unsaved = false;
    } catch (_) {
      // Works until the app is closed. The browser throws errors that are not
      // an Exception.
      _unsaved = true;
    }
  }

  Future<_Saved?> _read() async {
    try {
      final text = await _store.read(storageKey);
      if (text == null || text.isEmpty) return null;
      return _Saved.fromJson(jsonDecode(text) as Json);
    } catch (_) {
      return null;
    }
  }

  _Saved _parse(Json json, {required String owner}) {
    try {
      return _Saved.fromJson(json, owner: owner);
    } catch (_) {
      throw const ApiUnavailable(reached: true);
    }
  }
}
