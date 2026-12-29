import 'dart:io';

/// A string of the source. What it interpolates is a [hole].
typedef SourceText = ({
  String path,
  int line,
  String text,

  /// Which argument of `tr` or `LocalText` it is in. Null if it is in neither.
  int? argument,

  /// Tells apart the calls to them.
  int? call,
});

const hole = '\uE000';

/// What the staff app says, read from its source. With what it shares with the customers.
final List<SourceText> staffTexts = [
  for (final folder in ['lib/staff', 'lib/shared'])
    for (final file in Directory(folder).listSync(recursive: true))
      if (file is File && file.path.endsWith('.dart'))
        ...textsOf(file.path, file.readAsStringSync()),
];

List<SourceText> textsOf(String path, String source) =>
    (_Scanner(path, source)..code()).texts;

/// The words that are only in the Spanish texts of the app.
final Set<String> spanishWords =
    {
      for (final text in staffTexts)
        if (text.argument == 0) ..._words(text.text),
    }..removeAll([
      for (final text in staffTexts)
        if (text.argument == 1) ..._words(text.text),
    ]);

/// The first thing in [text] that is not English. Null if everything is.
String? spanishIn(String text) =>
    RegExp('[áéíóúüñ¿¡«»]', caseSensitive: false).stringMatch(text) ??
    _words(text).where(spanishWords.contains).firstOrNull;

Iterable<String> _words(String text) =>
    RegExp('[a-záéíóúüñ]{2,}')
        .allMatches(text.toLowerCase())
        .map((match) => match[0]!);

final Map<int, (String, String)> _pairs = () {
  final calls = <int, Map<int, String>>{};
  for (final text in staffTexts) {
    if (text.call case final call?) {
      (calls[call] ??= {}).putIfAbsent(text.argument!, () => text.text);
    }
  }
  return {
    for (final MapEntry(:key, :value) in calls.entries)
      if ((value[0], value[1]) case (final es?, final en?)) key: (es, en),
  };
}();

/// Every way in which the app says [spanish] in English.
Set<String> englishFor(String spanish) => {
  for (final (es, en) in _pairs.values)
    if (RegExp('^${es.split(hole).map(RegExp.escape).join('(.+)')}\$')
            .firstMatch(spanish)
        case final match? when es.replaceAll(hole, '').trim().isNotEmpty)
      _fill(en, match.groups([for (var i = 1; i <= match.groupCount; i++) i])),
};

String _fill(String text, List<String?> values) {
  final parts = text.split(hole);
  return [
    for (final (i, part) in parts.indexed) ...[
      part,
      if (i < parts.length - 1) values.elementAtOrNull(i) ?? '',
    ],
  ].join();
}

/// Enough of Dart to tell its strings from the rest, and the call they are in.
class _Scanner {
  _Scanner(this.path, this.source);

  static int _calls = 0;

  final String path;
  final String source;
  final texts = <SourceText>[];
  final _open = <({int? call})>[];
  final _arguments = <int>[];
  int _at = 0;

  static final _name = RegExp(r'[A-Za-z_$][\w$]*');
  static final _quote = RegExp('r?(\'\'\'|"""|\'|")');

  /// Up to the end, or to the `}` that closes an interpolation.
  void code({bool interpolated = false}) {
    final depth = _open.length;
    var word = '';
    var afterText = false;
    while (_at < source.length) {
      final char = source[_at];
      if (char.trim().isEmpty) {
        _at++;
      } else if (source.startsWith('//', _at)) {
        final end = source.indexOf('\n', _at);
        _at = end < 0 ? source.length : end;
      } else if (_quote.matchAsPrefix(source, _at) case final quote?) {
        _text(quote, joined: afterText);
        afterText = true;
        word = '';
      } else if (_name.matchAsPrefix(source, _at) case final name?) {
        word = name[0]!;
        _at = name.end;
        afterText = false;
      } else {
        _at++;
        afterText = false;
        switch (char) {
          case '(' || '[' || '{':
            final says = char == '(' && (word == 'tr' || word == 'LocalText');
            _open.add((call: says ? _calls++ : null));
            _arguments.add(0);
          case '}' when interpolated && _open.length == depth:
            return;
          case ')' || ']' || '}':
            _open.removeLast();
            _arguments.removeLast();
          case ',' when _arguments.isNotEmpty:
            _arguments.last++;
        }
        word = '';
      }
    }
  }

  void _text(Match quote, {required bool joined}) {
    final line = '\n'.allMatches(source.substring(0, _at)).length + 1;
    final raw = quote[0]!.startsWith('r');
    final end = quote[1]!;
    final inside = _open.lastIndexWhere((one) => one.call != null);
    // Before those that it interpolates.
    final place = joined ? _last : texts.length;
    final text = StringBuffer(joined ? texts[place].text : '');
    void keep() {
      final SourceText found = (
        path: path,
        line: joined ? texts[place].line : line,
        text: '$text',
        argument: inside < 0 ? null : _arguments[inside],
        call: inside < 0 ? null : _open[inside].call,
      );
      place < texts.length ? texts[place] = found : texts.add(found);
    }

    keep();
    _at = quote.end;
    while (!source.startsWith(end, _at)) {
      if (!raw && source[_at] == r'\') {
        text.write(source[_at + 1] == 'n' ? '\n' : source[_at + 1]);
        _at += 2;
      } else if (!raw && source.startsWith(r'${', _at)) {
        text.write(hole);
        _at += 2;
        code(interpolated: true);
      } else if (!raw && source[_at] == r'$') {
        text.write(hole);
        _at = _name.matchAsPrefix(source, _at + 1)!.end;
      } else {
        text.write(source[_at++]);
      }
    }
    _at += end.length;
    keep();
    _last = place;
  }

  int _last = 0;
}
