import 'dart:convert';

import 'package:qr/qr.dart';

import '../device.dart';
import 'manager_models.dart';

/// Where the web is, for the links made on a phone. In a browser it is the page
/// itself. Set with --dart-define=WEB_URL=https://...
const _webUrl = String.fromEnvironment(
  'WEB_URL',
  defaultValue: 'http://localhost:8080',
);

/// The address of the web, without a slash at the end.
String webUrl(Device device) =>
    (device.webAddress ?? _webUrl).replaceFirst(RegExp(r'/+$'), '');

/// Whether [url] only works on the computer that serves it.
bool isLocalUrl(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  return host == 'localhost' ||
      host == '::1' ||
      host == '10.0.2.2' ||
      host.startsWith('127.');
}

/// What the QR of a table says.
String tableLink(String qrToken, Device device) =>
    '${webUrl(device)}/t/$qrToken';

/// What somebody who is invited opens.
String invitationLink(String token, Device device) =>
    '${webUrl(device)}/invite#$token';

/// What somebody without an account scans to come in.
String accessLink(String code, Device device) =>
    '${webUrl(device)}/enter#$code';

/// The squares of a QR code.
class QrSquares {
  factory QrSquares(String text) => QrSquares._(
    QrImage(
      QrCode(
        payload: QrPayload.fromString(text),
        // Still readable with 15 % of it stained or scratched.
        errorCorrectLevel: QrErrorCorrectLevel.medium,
      ),
    ),
  );

  QrSquares._(this._image);

  /// The white margin that readers need, in squares.
  static const quietZone = 4;

  final QrImage _image;

  /// Side, with the margin.
  int get size => _image.moduleCount + quietZone * 2;

  bool isDark(int row, int column) {
    final r = row - quietZone, c = column - quietZone;
    final count = _image.moduleCount;
    return r >= 0 && c >= 0 && r < count && c < count && _image.isDark(r, c);
  }

  /// The dark parts, in horizontal strips of `(row, first column, length)`.
  Iterable<(int, int, int)> get strips sync* {
    for (var row = 0; row < size; row++) {
      for (var column = 0; column < size; column++) {
        final start = column;
        while (isDark(row, column)) {
          column++;
        }
        if (column > start) yield (row, start, column - start);
      }
    }
  }

  String get svg {
    final path = StringBuffer();
    for (final (row, column, length) in strips) {
      path.write('M$column ${row}h${length}v1h-${length}z');
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $size $size" '
        'shape-rendering="crispEdges">'
        '<rect width="$size" height="$size" fill="#fff"/>'
        '<path d="$path" fill="#000"/></svg>';
  }
}

/// A page to print, on A4: one table fills a sheet, and several go six to a sheet,
/// to be cut out.
String qrSheet({
  required String merchantName,
  required List<ManagedTable> tables,
  required Device device,
}) {
  // Names are typed by people: they must never be read as HTML.
  const escape = HtmlEscape();
  final cards = [
    for (final table in tables)
      '<section><h1>${escape.convert(table.label)}</h1>'
          '${QrSquares(tableLink(table.qrToken, device)).svg}'
          '<p>Escanea para ver la carta y pedir</p>'
          '<small>${escape.convert(merchantName)}</small></section>',
  ];
  return '''
<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8">
<title>QR de ${escape.convert(merchantName)}</title>
<style>
@page { size: A4; margin: 10mm; }
* { box-sizing: border-box; margin: 0; }
body { color: #000; background: #fff; font-family: Roboto, Helvetica, Arial, sans-serif;
  text-align: center; }
main { display: grid; grid-template-columns: 1fr 1fr; }
section { height: 91mm; padding: 3mm; overflow: hidden; border: 1px dashed #888;
  break-inside: avoid; display: flex; flex-direction: column; align-items: center;
  justify-content: center; }
h1 { font-size: 20pt; line-height: 1.15; max-height: 2.3em; overflow: hidden;
  overflow-wrap: anywhere; }
svg { width: 58mm; height: 58mm; flex: none; }
p { font-size: 11pt; font-weight: bold; }
small { font-size: 9pt; }
.one { display: block; }
.one section { height: 270mm; border: 0; }
.one h1 { font-size: 48pt; }
.one svg { width: 130mm; height: 130mm; margin: 4mm 0; }
.one p { font-size: 20pt; }
.one small { font-size: 15pt; margin-top: 4mm; }
</style></head>
<body><main${tables.length == 1 ? ' class="one"' : ''}>${cards.join()}</main></body></html>
''';
}
