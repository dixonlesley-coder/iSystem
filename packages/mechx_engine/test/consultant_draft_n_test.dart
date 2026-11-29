// Consultant-draft round N — remaining language gaps and sheet composition.
//
// N-1: the table mechanics. Every [DwgText] key has an (Indonesian,
// English) pair, both sides non-empty and carrying the SAME `{placeholder}`
// set, whichever part file holds it; the untranslated tokens are words a
// sheet prints the same in every language, so none of them is a table side.
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:test/test.dart';

Set<String> _placeholders(String s) =>
    {for (final m in RegExp(r'\{(\w+)\}').allMatches(s)) m.group(1)!};

void main() {
  group('N-1 table mechanics', () {
    test('every key has a pair with the same placeholders on both sides',
        () {
      for (final k in DwgText.values) {
        final pair = kDrawingText[k];
        expect(pair, isNotNull, reason: '$k has no table entry');
        final (id, en) = pair!;
        expect(id.trim(), isNotEmpty, reason: '$k ID side');
        expect(en.trim(), isNotEmpty, reason: '$k EN side');
        expect(_placeholders(id), _placeholders(en), reason: '$k');
      }
      expect(kDrawingText.length, DwgText.values.length);
    });

    test('untranslated tokens are tokens, not sentences', () {
      for (final t in kDrawingUntranslatedTokens) {
        expect(t.contains(' '), isFalse, reason: t);
      }
      // The riser function words stay tokens (part of the pipe tag).
      expect(kDrawingUntranslatedTokens,
          containsAll(['GRAVITASI', 'BOOSTER', 'TRANSFER']));
    });
  });
}
