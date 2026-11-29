// Consultant-draft round N-0 — the pre-check's token file is composed from
// the same functions the sheets print through: a stamp template filled with
// a number reads back as the stamp's own first clause, every language
// gives every key, and the file is plain JSON.
import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:flutter_test/flutter_test.dart';
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart'
    show planOverlapWarning;
import 'package:mechx_engine/report/sld_sheet.dart' show sldLegibilityWarning;

import 'drawing_tokens.dart';

void main() {
  for (final lang in DrawingLanguage.values) {
    group('drawing tokens (${lang.storageName})', () {
      final tok = drawingTokensFor(lang, features: const {'boards': true});

      test('round-trips through JSON with every key set', () {
        final back = jsonDecode(jsonEncode(tok)) as Map<String, dynamic>;
        expect(back['language'], lang.storageName);
        final tb = back['titleBlock'] as Map<String, dynamic>;
        expect(tb.keys, hasLength(15));
        expect(tb.values.every((v) => (v as String).isNotEmpty), isTrue);
        for (final k in const [
          'sheetCounter', 'incomer', 'backs', 'branches', 'roof',
          'pipeKeyTitle', 'pipeKeyRule', 'pipeKeyColKey', 'pipeKeyColTag',
          'pipeKeyColLength', 'pipeKeyColLevel', 'continuedTo',
          'continuedFrom', 'stampOverlap', 'stampBelowMin',
        ]) {
          expect((back[k] as String).isNotEmpty, isTrue, reason: k);
        }
        expect(back['features'], {'boards': true});
      });

      test('stamp templates are the stamps\' own first clause', () {
        final o = (tok['stampOverlap']! as String).replaceAll('{n}', '3');
        expect(planOverlapWarning(3)!.startsWith(o), isTrue);
        final b = (tok['stampBelowMin']! as String).replaceAll('{pt}', '6.8');
        expect(sldLegibilityWarning(6.8)!.startsWith(b), isTrue);
      });

      test('headers are the table\'s composed strings', () {
        final t = DrawingStrings(lang);
        expect(tok['pipeKeyTitle'], t.header(DwgText.pipeKeyTitle));
        expect(tok['branches'], t.callout(DwgText.branchesHeader));
        expect(tok['roof'], t.callout(DwgText.levelRoof));
        // A continuation mark's fixed words lead the printed mark.
        expect(t.callout(DwgText.continuedTo, {'to': 'LANTAI 2'}),
            startsWith(tok['continuedTo']! as String));
        expect(t.callout(DwgText.continuedFrom, {'from': 'LANTAI 2'}),
            startsWith(tok['continuedFrom']! as String));
      });
    });
  }
}
