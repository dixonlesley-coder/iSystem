// Consultant-draft round N-1 — a small Dart string-literal scanner for the
// drawing-string source guard (`drawing_string_source_guard_test.dart`).
//
// It reads Dart source, skips comments, and returns every string literal as
// it is WRITTEN (escapes kept verbatim, a real newline written `\n`), with
// each interpolation (`$name`, `${...}`) replaced by `{}`. Adjacent literals
// (`'a' 'b'`, joined only by whitespace or comments) are ONE literal, so a
// word split over two source lines is still one word. Directive strings
// (`import` / `export` / `part` / `library`) are not returned.
library;

/// One string literal: its 1-based source line and its text.
class ScannedLiteral {
  final int line;
  final String text;
  const ScannedLiteral(this.line, this.text);
  @override
  String toString() => '$line: $text';
}

/// The string literals of [source] (see the file comment). `\r\n` is read
/// as `\n` (a Windows checkout scans like a Linux one).
List<ScannedLiteral> scanDartStringLiterals(String source) {
  final s = source.replaceAll('\r\n', '\n');
  final out = <ScannedLiteral>[];
  var i = 0;
  var line = 1;
  // The literal being joined (adjacent literals), its start line, and
  // whether only whitespace / comments followed it so far.
  StringBuffer? pending;
  var pendingLine = 0;
  var directive = false;

  void flush() {
    if (pending != null && !directive) {
      out.add(ScannedLiteral(pendingLine, pending.toString()));
    }
    pending = null;
  }

  int skipComment(int j) {
    if (s.startsWith('//', j)) {
      while (j < s.length && s[j] != '\n') {
        j++;
      }
      return j;
    }
    // Nested block comment.
    var depth = 0;
    while (j < s.length) {
      if (s.startsWith('/*', j)) {
        depth++;
        j += 2;
      } else if (s.startsWith('*/', j)) {
        depth--;
        j += 2;
        if (depth == 0) return j;
      } else {
        if (s[j] == '\n') line++;
        j++;
      }
    }
    return j;
  }

  /// Reads the literal starting at [j] (at its quote, after any `r`);
  /// returns (end index, text).
  late (int, String) Function(int j, bool raw) readString;

  /// Skips an interpolation body `{ ... }` starting at [j] (at the `{`).
  int skipBraces(int j) {
    var depth = 0;
    while (j < s.length) {
      final c = s[j];
      if (c == '{') {
        depth++;
        j++;
      } else if (c == '}') {
        depth--;
        j++;
        if (depth == 0) return j;
      } else if (c == "'" || c == '"') {
        j = readString(j, false).$1;
      } else if (c == 'r' && j + 1 < s.length &&
          (s[j + 1] == "'" || s[j + 1] == '"')) {
        j = readString(j + 1, true).$1;
      } else if (s.startsWith('//', j) || s.startsWith('/*', j)) {
        j = skipComment(j);
      } else {
        if (c == '\n') line++;
        j++;
      }
    }
    return j;
  }

  readString = (int j, bool raw) {
    final q = s[j];
    final triple = s.startsWith(q * 3, j);
    final close = triple ? q * 3 : q;
    j += close.length;
    final buf = StringBuffer();
    while (j < s.length) {
      if (s.startsWith(close, j)) {
        return (j + close.length, buf.toString());
      }
      final c = s[j];
      if (!raw && c == r'\' && j + 1 < s.length) {
        buf.write(s.substring(j, j + 2));
        if (s[j + 1] == '\n') line++;
        j += 2;
        continue;
      }
      if (!raw && c == r'$' && j + 1 < s.length) {
        if (s[j + 1] == '{') {
          j = skipBraces(j + 1);
          buf.write('{}');
          continue;
        }
        final m = RegExp(r'[A-Za-z_][A-Za-z0-9_]*').matchAsPrefix(s, j + 1);
        if (m != null) {
          j = m.end;
          buf.write('{}');
          continue;
        }
      }
      if (c == '\n') {
        line++;
        buf.write(r'\n');
      } else {
        buf.write(c);
      }
      j++;
    }
    return (j, buf.toString());
  };

  var lineStart = true;
  while (i < s.length) {
    final c = s[i];
    if (c == '\n') {
      line++;
      lineStart = true;
      i++;
      continue;
    }
    if (c == ' ' || c == '\t') {
      i++;
      continue;
    }
    if (s.startsWith('//', i) || s.startsWith('/*', i)) {
      i = skipComment(i);
      continue;
    }
    final isRaw = c == 'r' &&
        i + 1 < s.length &&
        (s[i + 1] == "'" || s[i + 1] == '"') &&
        (i == 0 || !RegExp(r'[A-Za-z0-9_$]').hasMatch(s[i - 1]));
    if (c == "'" || c == '"' || isRaw) {
      final startLine = line;
      final (end, text) = readString(isRaw ? i + 1 : i, isRaw);
      if (pending == null) {
        pending = StringBuffer(text);
        pendingLine = startLine;
      } else {
        pending!.write(text);
      }
      i = end;
      lineStart = false;
      continue;
    }
    // Any other token ends a run of adjacent literals.
    flush();
    if (lineStart) {
      final m = RegExp(r'(import|export|part|library)\b').matchAsPrefix(s, i);
      directive = m != null;
    }
    if (c == ';') directive = false;
    lineStart = false;
    i++;
  }
  flush();
  return out;
}

/// The words of [literal] the guard checks: every run of four or more
/// ASCII letters.
/// (An escape sequence, `\n` / `\u00d8`, is not part of a word.)
Iterable<String> guardedWords(String literal) => RegExp(r'[A-Za-z]{4,}')
    .allMatches(literal.replaceAll(RegExp(r'\\(u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|x[0-9a-fA-F]{2}|.)'), ' '))
    .map((m) => m.group(0)!);
