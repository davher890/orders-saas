import 'package:shared_preferences/shared_preferences.dart';

/// Text storage that survives a page reload.
abstract interface class KeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

/// localStorage on the web and the preferences of the app elsewhere. Not for
/// secrets on a phone. It reads through on purpose: scanning the QR again opens a
/// second tab, and both must see the same cart and pending order.
class BrowserStore implements KeyValueStore {
  final _preferences = SharedPreferencesAsync();

  @override
  Future<String?> read(String key) => _preferences.getString(key);

  @override
  Future<void> write(String key, String value) =>
      _preferences.setString(key, value);
}
