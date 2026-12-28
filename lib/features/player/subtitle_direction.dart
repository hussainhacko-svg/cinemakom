import 'dart:convert' show LineSplitter;
import 'dart:ui' show TextDirection;

// Which way Arabic subtitles read (PLAYER.md §7.2, *Direction*).
//
// Arabic subtitle files come in two kinds, and nothing in them says which.
// Most have the text as it is read: "مرحبا.". Many were typed for players
// that lay every line out left to right, so what belongs at a line's end
// comes first in the file: ".مرحبا". Laid out right to left, as Arabic is,
// that full stop lands at the start of the line. So the file is asked which
// kind it is, and the second kind is put back in reading order.

/// The subtitle menu's Direction. [auto] works it out from the file; the
/// other two lay every line out that way, exactly as the file has it.
enum SubtitleDirection {
  auto,
  rtl,
  ltr;

  /// The direction every line gets, or `null` for each line's own.
  TextDirection? get forced => switch (this) {
    auto => null,
    rtl => TextDirection.rtl,
    ltr => TextDirection.ltr,
  };
}

final _arabicLetter = RegExp(
  '[\u0620-\u064A\u066E-\u06D3\u0750-\u077F\u08A0-\u08C7'
  '\uFB50-\uFDFF\uFE70-\uFEFC]',
);

/// Invisible direction marks (LRM, RLM, embeddings, isolates).
final _directionMarks = RegExp(
  '[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]',
);

/// A line the file itself marks as right to left (RLE or RLI): it is in
/// reading order.
final _markedRightToLeft = RegExp('^\\s*[\u202B\u2067]');

/// What an Arabic line can have around its words that moves with the line's
/// direction. Not `؟` and `؛`, which are Arabic letters to the layout, and
/// not `%` or `$`, which belong to their number.
final _edgeUnits = {
  ..." \t\u00A0.,:;!?…،-–—_\"'“”‘’«»‹›()[]{}*~♪♫♬/|"
          '\u061C\u200E\u200F\u202A\u202B\u202C\u202D\u202E'
          '\u2066\u2067\u2068\u2069\uFEFF'
      .codeUnits,
};

const _mirrored = {
  '(': ')', ')': '(', '[': ']', ']': '[', '{': '}', '}': '{', //
  '«': '»', '»': '«', '‹': '›', '›': '‹',
};

final _sentenceMark = RegExp('[.,:;!?،]');
final _ellipsis = RegExp(r'\.\s?\.|…');
final _dash = RegExp('[-–—]');
final _leadingDash = RegExp(r'^\s*[-–—]\s*');

/// A line's words, and what stands before and after them in the file.
({String before, String words, String after}) _split(String line) {
  final units = line.codeUnits;
  var start = 0;
  var end = units.length;
  while (start < end && _edgeUnits.contains(units[start])) {
    start++;
  }
  while (end > start && _edgeUnits.contains(units[end - 1])) {
    end--;
  }
  return (
    before: line.substring(0, start),
    words: line.substring(start, end),
    after: line.substring(end),
  );
}

/// A sentence's end mark. An ellipsis is not one: a line can also start
/// with it, to carry the last one on.
bool _endsSentence(String edge) =>
    _sentenceMark.hasMatch(edge) && !_ellipsis.hasMatch(edge);

/// How a subtitle file ([text]: SRT, WebVTT or ASS) has its Arabic lines:
/// [TextDirection.rtl] as they are read, [TextDirection.ltr] typed for a
/// left-to-right player, `null` when nothing in it tells.
///
/// Every line with a mark on one side only is a vote: a full stop, comma,
/// question mark or ellipsis belongs at a line's end, and a dialogue's
/// "- " at its start.
TextDirection? writtenDirection(String text) {
  var readingOrder = 0;
  var leftToRight = 0;
  var lines = 0;
  for (final line in _textLines(text)) {
    if (!_arabicLetter.hasMatch(line) || _markedRightToLeft.hasMatch(line)) {
      continue;
    }
    // Enough to tell, and an ASS file can have tens of thousands.
    if (++lines > 4000) break;
    final (:before, words: _, :after) = _split(line);
    bool ends(String edge) =>
        _sentenceMark.hasMatch(edge) || _ellipsis.hasMatch(edge);
    if (ends(before) != ends(after)) {
      ends(after) ? readingOrder++ : leftToRight++;
    } else if (!ends(before)) {
      final starts = before.contains('- ');
      final finishes = after.contains(' -');
      if (starts != finishes) starts ? readingOrder++ : leftToRight++;
    }
  }
  if (readingOrder == leftToRight) return null;
  return readingOrder > leftToRight ? TextDirection.rtl : TextDirection.ltr;
}

final _assTags = RegExp(r'\{[^}]*\}');
final _assBreak = RegExp(r'\\[Nn]');
final _markup = RegExp(
  r'\{\\[^}]*\}|</?(?:i|b|u|s|font|c|v|lang)\b[^>]*>',
  caseSensitive: false,
);

/// The lines of [file] that can be shown. An ASS event is
/// "Dialogue: " and nine fields, then the text. In the others the numbers and
/// times stay in: they have no Arabic letters.
Iterable<String> _textLines(String file) sync* {
  final ass = file.contains('[Script Info]');
  for (final line in LineSplitter.split(file)) {
    if (!ass) {
      yield line.replaceAll(_markup, '');
      continue;
    }
    if (!line.startsWith('Dialogue:')) continue;
    var at = -1;
    for (var i = 0; i < 9; i++) {
      at = line.indexOf(',', at + 1);
      if (at < 0) break;
    }
    if (at < 0) continue;
    yield* line.substring(at + 1).replaceAll(_assTags, '').split(_assBreak);
  }
}

/// [line] in the order it is read, to be laid out right to left. [file] is
/// how its file has its lines ([writtenDirection]).
///
/// What stands on each side of the words changes places, which is how a
/// left-to-right player showed it: `."مرحبا، يا "ليلى` → `مرحبا، يا "ليلى".`
///
/// Files are mixed, so a line that ends its sentence in the right place is
/// left alone in any file, and one that starts with a full stop is put
/// right in any file.
String inReadingOrder(String line, {TextDirection? file}) {
  if (!_arabicLetter.hasMatch(line)) return line;
  var (:before, :words, :after) = _split(line);
  if (_endsSentence(after)) return line;
  final typedLeftToRight =
      file == TextDirection.ltr &&
      !_ellipsis.hasMatch(after) &&
      !_markedRightToLeft.hasMatch(line);
  if (!typedLeftToRight && !_endsSentence(before)) return line;

  // "- !مرحبا": a speaker's dash is where it belongs.
  var dash = '';
  if (!after.contains(_dash)) {
    dash =
        (typedLeftToRight ? _spacedDash : _leadingDash).stringMatch(before) ??
        '';
    before = before.substring(dash.length);
  }
  // "(ليلى) هنا": brackets and quotes that are already in pairs stay with
  // the words. Typed for left to right they aren't: "ليلى) هنا)".
  final opens = before.indexOf(_encloser);
  final closes = after.lastIndexOf(_encloser) + 1;
  final inner =
      '${opens < 0 ? '' : before.substring(opens)}$words'
      '${after.substring(0, closes)}';
  if (_paired(inner)) {
    words = inner;
    if (opens >= 0) before = before.substring(0, opens);
    after = after.substring(closes);
  }
  return '$dash${_turned(after)}$words${_turned(before)}'.trim();
}

final _spacedDash = RegExp(r'^\s*[-–—]\s+');
final _encloser = RegExp(r'[()\[\]{}«»‹›"“”]');

/// Whether every bracket and quote in [text] opens and closes, in this
/// order. A `"` beside a word on one side only shows which it is.
bool _paired(String text) {
  final open = <String>[];
  var quoted = false;
  bool space(int i) =>
      i < 0 || i >= text.length || _edgeUnits.contains(text.codeUnitAt(i));
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    switch (c) {
      case '(' || '[' || '{' || '«' || '‹':
        open.add(c);
      case ')' || ']' || '}' || '»' || '›':
        if (open.isEmpty || open.removeLast() != _mirrored[c]) return false;
      case '"' || '“' || '”':
        final (left, right) = (space(i - 1), space(i + 1));
        if (left != right && left == quoted) return false;
        quoted = !quoted;
    }
  }
  return open.isEmpty && !quoted;
}

/// [edge] as it looks from the other direction: last first, brackets the
/// other way round. Its direction marks have done their work.
String _turned(String edge) => [
  for (final c in edge.replaceAll(_directionMarks, '').split('').reversed)
    _mirrored[c] ?? c,
].join();
