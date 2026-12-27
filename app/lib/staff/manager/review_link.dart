final _google = RegExp(
  r'^(g\.page|goo\.gl|maps\.app\.goo\.gl|share\.google|'
  r'((www|maps|search)\.)?google\.(com|[a-z]{2}|com?\.[a-z]{2}))$',
);

/// The address as the API wants it, or null if it is not one of Google. People copy it
/// without `https://` too.
String? googleLink(String text) {
  final trimmed = text.trim();
  final uri = Uri.tryParse(
    trimmed.contains('://') ? trimmed : 'https://$trimmed',
  );
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      !_google.hasMatch(uri.host)) {
    return null;
  }
  return '$uri';
}
