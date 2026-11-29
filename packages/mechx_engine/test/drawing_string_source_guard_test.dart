// Consultant-draft round N-1 — the drawing-string SOURCE GUARD.
//
// Every language-bearing word an issued sheet prints must come from the
// drawing string table (`lib/report/drawing_strings.dart`). This test reads
// the issued-surface sources, extracts every string literal (comments and
// interpolations stripped, `drawing_literal_scan.dart`) and fails on any
// literal carrying a word of four or more letters that is not
//   * an untranslated token (`kDrawingUntranslatedTokens`) or a unit
//     (`kDrawingUnitTokens`),
//   * on the PERMANENT allow-list `test/drawing_literal_allow.txt`
//     (`file | literal | reason`: DXF / PDF operators and layer names,
//     data keys, parsers of user floor names, title-block row keys, PDF
//     metadata, throw / assert messages ...), or
//   * on the PENDING list `test/drawing_literal_pending.txt` (`file |
//     literal`: the offenders round N-1 found; each language stage deletes
//     the lines it fixes, the last one deletes the file).
// A list entry whose literal no longer occurs in its file is STALE and
// fails, and an allow entry without a reason fails, so neither list can
// grow silently.
//
// `DRAWING_GUARD_WRITE_PENDING=1 dart test test/drawing_string_source_guard_test.dart`
// rewrites the pending list to today's offenders (used once, in N-1).
import 'dart:io';

import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:test/test.dart';

import 'drawing_literal_scan.dart';

/// The issued-surface sources the guard reads (`lib/report/<name>.dart`).
const List<String> kGuardedSources = [
  'electrical_sld_drawing', 'mechanical_sld_drawing', 'riser_tags',
  'plan_symbols', 'plan_detail', 'plan_detail_sheet',
  'plan_annotation_layout', 'plan_pdf_export', 'dxf_export',
  'electrical_plan_export', 'electrical_pdf_export', 'electrical_dxf_export',
  'electrical_pagination', 'riser_pagination', 'sld_export', 'sld_sheet',
  'cover_sheet', 'general_notes', 'drawing_chrome', 'equipment_schedule',
];

const String _allowPath = 'test/drawing_literal_allow.txt';
const String _pendingPath = 'test/drawing_literal_pending.txt';

/// [literal] with every untranslated token / unit removed (whole tokens
/// only, the longest first).
String _withoutTokens(String literal) {
  var t = literal;
  final toks = {...kDrawingUntranslatedTokens, ...kDrawingUnitTokens}.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final k in toks) {
    t = t.replaceAll(
        RegExp('(?<![A-Za-z])${RegExp.escape(k)}(?![A-Za-z])'), ' ');
  }
  return t;
}

/// The words of [literal] that need a table entry (none ⇒ the literal is
/// language-free).
List<String> untranslatedWords(String literal) =>
    guardedWords(_withoutTokens(literal)).toList();

/// One list entry.
class GuardEntry {
  final String file;
  final String literal;
  final String? reason;
  final int lineNo;
  const GuardEntry(this.file, this.literal, this.reason, this.lineNo);
}

/// Parses a list file: `file | literal | reason` (allow, [withReason]) or
/// `file | literal` (pending). `#` lines and blank lines are skipped. The
/// literal may itself contain ` | `: the file is the first field and the
/// reason the last.
List<GuardEntry> parseGuardList(String text, {required bool withReason}) {
  final out = <GuardEntry>[];
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  for (final (i, raw) in lines.indexed) {
    // (Not trimmed: `file | literal | ` keeps its empty reason field.)
    final l = raw;
    if (l.trim().isEmpty || l.startsWith('#')) continue;
    final a = l.indexOf(' | ');
    if (a < 0) {
      out.add(GuardEntry(l, '', withReason ? '' : null, i + 1));
      continue;
    }
    final file = l.substring(0, a);
    var rest = l.substring(a + 3);
    String? reason;
    if (withReason) {
      final b = rest.lastIndexOf(' | ');
      if (b < 0) {
        reason = '';
      } else {
        reason = rest.substring(b + 3).trim();
        rest = rest.substring(0, b);
      }
    }
    out.add(GuardEntry(file, rest, reason, i + 1));
  }
  return out;
}

/// The guard's verdict over [sources] (`name → source text`) against the
/// two lists: offenders (on neither list), stale entries (literal not in
/// its file) and allow entries without a reason.
({List<String> offenders, List<String> stale, List<String> noReason})
    guardVerdict(Map<String, String> sources, List<GuardEntry> allow,
        List<GuardEntry> pending) {
  final literals = <String, Set<String>>{
    for (final e in sources.entries)
      e.key: {for (final l in scanDartStringLiterals(e.value)) l.text},
  };
  final listed = <String, Set<String>>{};
  for (final e in [...allow, ...pending]) {
    (listed[e.file] ??= {}).add(e.literal);
  }
  final offenders = <String>[];
  for (final e in sources.entries) {
    for (final l in scanDartStringLiterals(e.value)) {
      if (untranslatedWords(l.text).isEmpty) continue;
      if (listed[e.key]?.contains(l.text) ?? false) continue;
      offenders.add('${e.key} | ${l.text}');
    }
  }
  final stale = [
    for (final e in [...allow, ...pending])
      if (!(literals[e.file]?.contains(e.literal) ?? false))
        '${e.file} | ${e.literal}',
  ];
  final noReason = [
    for (final e in allow)
      if ((e.reason ?? '').isEmpty) '${e.file} | ${e.literal}',
  ];
  return (
    offenders: offenders.toSet().toList()..sort(),
    stale: stale,
    noReason: noReason,
  );
}

Map<String, String> _readSources() => {
      for (final n in kGuardedSources)
        n: File('lib/report/$n.dart').readAsStringSync(),
    };

List<GuardEntry> _readList(String path, {required bool withReason}) {
  final f = File(path);
  return f.existsSync()
      ? parseGuardList(f.readAsStringSync(), withReason: withReason)
      : const [];
}

void main() {
  group('scanner', () {
    test('comments, interpolation, adjacent literals, directives', () {
      const src = "import 'package:x/y.dart';\n"
          "// 'not a literal'\n"
          "/* 'nor this' /* nested */ */\n"
          "final a = 'Hello \${b.c} world' 'joined';\n"
          "final d = r'raw \\n text' \"\$name double\";\n"
          "final e = '''three\nlines''';\n";
      final got = scanDartStringLiterals(src).map((l) => l.text).toList();
      expect(got, [
        'Hello {} worldjoined',
        r'raw \n text{} double',
        r'three\nlines',
      ]);
    });

    test('a CRLF source scans like an LF source', () {
      const lf = "final a = 'one';\n// 'x'\nfinal b = '''two\nthree''';\n";
      final crlf = lf.replaceAll('\n', '\r\n');
      expect(scanDartStringLiterals(crlf).map((l) => '$l'),
          scanDartStringLiterals(lf).map((l) => '$l'));
    });

    test('escapes are not word letters', () {
      expect(guardedWords(r'a\nLineØWord').toList(), ['Line', 'Word']);
    });
  });

  group('verdict', () {
    const src = {'f': "final a = 'Incomer MCCB'; final b = 'NYY 4x25';"};
    test('an unlisted word offends; tokens and units do not', () {
      final v = guardVerdict(src, const [], const []);
      expect(v.offenders, ['f | Incomer MCCB']);
      expect(untranslatedWords('NYY 4x25 mm2 MCCB 16kA'), isEmpty);
      expect(untranslatedWords('star-delta (auto)'), isEmpty);
    });
    test('a stale entry fails', () {
      final v = guardVerdict(
          src,
          const [],
          parseGuardList('f | Incomer MCCB\nf | Gone literal\n',
              withReason: false));
      expect(v.offenders, isEmpty);
      expect(v.stale, ['f | Gone literal']);
    });
    test('an allow entry without a reason fails', () {
      final v = guardVerdict(
          src,
          parseGuardList('f | Incomer MCCB | \n', withReason: true),
          const []);
      expect(v.offenders, isEmpty);
      expect(v.noReason, ['f | Incomer MCCB']);
    });
    test('a literal holding " | " parses', () {
      final e = parseGuardList('f | a | b | why\n', withReason: true).single;
      expect((e.file, e.literal, e.reason), ('f', 'a | b', 'why'));
    });
  });

  test('every issued-surface literal is keyed, a token, allowed or pending',
      () {
    final sources = _readSources();
    final allow = _readList(_allowPath, withReason: true);
    var pending = _readList(_pendingPath, withReason: false);
    if (Platform.environment['DRAWING_GUARD_WRITE_PENDING'] == '1') {
      final v = guardVerdict(sources, allow, const []);
      File(_pendingPath).writeAsStringSync(
          '# Consultant-draft round N-1 — issued-surface literals still to\n'
          '# move into the drawing string table (`file | literal`). Each\n'
          '# language stage deletes the lines it fixes; the last deletes\n'
          '# this file.\n'
          '${v.offenders.join('\n')}\n');
      pending = _readList(_pendingPath, withReason: false);
    }
    final v = guardVerdict(sources, allow, pending);
    expect(v.offenders, isEmpty,
        reason: 'literals with an untranslated word: key them in '
            'drawing_strings.dart (or, for a non-printed string, add an '
            'allow entry WITH a reason)');
    expect(v.stale, isEmpty, reason: 'stale list entries: delete them');
    expect(v.noReason, isEmpty, reason: 'allow entries need a reason');
  });
}
