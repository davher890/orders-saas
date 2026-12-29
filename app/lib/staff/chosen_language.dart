import '../shared/key_value_store.dart';
import '../shared/language.dart';

const _languageKey = 'staff.language';

/// The language chosen on this device, whoever signs in. Spanish until somebody changes
/// it, whatever the phone is in. That of the customers has its own key.
Future<Language> readStaffLanguage(KeyValueStore preferences) async {
  try {
    final saved = await preferences.read(_languageKey);
    return Language.values.asNameMap()[saved] ?? Language.es;
  } catch (_) {
    return Language.es;
  }
}

Future<void> writeStaffLanguage(
  KeyValueStore preferences,
  Language language,
) async {
  try {
    await preferences.write(_languageKey, language.name);
  } catch (_) {
    // It works until the app is closed.
  }
}
