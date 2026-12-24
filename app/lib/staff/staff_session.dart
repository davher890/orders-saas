import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../shared/api_client.dart';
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
    required this.staff,
  });

  /// Both the answer of the API and what is saved have this shape.
  factory _Saved.fromJson(Json json) => _Saved(
    access: json['access_token'] as String,
    refresh: json['refresh_token'] as String,
    staff: StaffMember.fromJson(json['staff'] as Json),
  );

  final String access;
  final String refresh;
  final StaffMember staff;

  Json toJson() => {
    'access_token': access,
    'refresh_token': refresh,
    'staff': staff.toJson(),
  };
}

enum SignOutReason { expired, noAccess, severalMerchants }

/// Who is signed in, and every request made in their name.
class StaffSession extends ChangeNotifier {
  StaffSession({required this._client, required this._store});

  static const storageKey = 'staff.session.v1';

  final ApiClient _client;
  final KeyValueStore _store;

  _Saved? _current;
  bool _restored = false;
  SignOutReason? _reason;

  /// Changes on every sign in and sign out, so that an answer that arrives late
  /// cannot bring back a session that has ended.
  int _epoch = 0;
  Future<void>? _renewing;

  bool get restored => _restored;
  StaffMember? get staff => _current?.staff;

  /// Why the app has signed out on its own.
  SignOutReason? get signOutReason => _reason;

  Future<void> restore() async {
    _current = await _read();
    _restored = true;
    notifyListeners();
  }

  /// Throws [ApiError] or [ApiUnavailable].
  Future<void> signIn(String email, String password) async {
    final json = await _client.post(
      '/v1/staff/login',
      body: jsonEncode({'email': email, 'password': password}),
    );
    final session = _parse(json);
    _epoch++;
    _reason = null;
    await _keep(session);
  }

  /// Signs out on this device whatever happens with the request.
  Future<void> signOut() async {
    try {
      await send((token) => _client.post('/v1/staff/logout', token: token))
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Without a connection, the session on the server ends on its own.
    }
    await _end(_epoch, null);
  }

  Future<void> updateStaff(StaffMember staff) async {
    final current = _current;
    if (current == null) return;
    await _keep(
      _Saved(access: current.access, refresh: current.refresh, staff: staff),
    );
  }

  /// Runs [request] with the key of the session. If it has expired, renews it
  /// once, however many requests are waiting, and repeats the request once.
  Future<Json> send(Future<Json> Function(String token) request) async {
    final epoch = _epoch;
    final used = _current;
    if (used == null) throw const ApiError(401, 'session_expired');
    try {
      return await request(used.access);
    } on ApiError catch (error) {
      if (error.status != 401) await _checkAccess(error, epoch);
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
      await _checkAccess(error, epoch);
    }
  }

  void _checkEpoch(int epoch) {
    if (epoch != _epoch) throw const ApiError(401, 'session_expired');
  }

  /// Rethrows, and signs out if the account can no longer be used.
  Future<Never> _checkAccess(ApiError error, int epoch) async {
    final reason = switch (error.code) {
      'not_staff' => SignOutReason.noAccess,
      'multiple_merchants' => SignOutReason.severalMerchants,
      _ => null,
    };
    if (reason != null) await _end(epoch, reason);
    throw error;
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
        '/v1/staff/refresh',
        body: jsonEncode({'refresh_token': used.refresh}),
      );
    } on ApiError catch (error) {
      if (error.code == 'session_expired') {
        if (await _adoptFromAnotherTab(used, epoch)) return;
        await _end(epoch, SignOutReason.expired);
      }
      await _checkAccess(error, epoch);
    }
    final renewed = _parse(json);
    if (epoch == _epoch) await _keep(renewed);
  }

  /// Tabs of one browser share the session, and only one can use each key.
  Future<bool> _adoptFromAnotherTab(_Saved used, int epoch) async {
    final saved = await _read();
    if (epoch != _epoch) return true;
    if (saved == null ||
        saved.refresh == used.refresh ||
        saved.staff.id != used.staff.id ||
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

  Future<void> _end(int epoch, SignOutReason? reason) async {
    if (epoch != _epoch || _current == null) return;
    _epoch++;
    _current = null;
    _reason = reason;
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

  _Saved _parse(Json json) {
    try {
      return _Saved.fromJson(json);
    } catch (_) {
      throw const ApiUnavailable(reached: true);
    }
  }
}
