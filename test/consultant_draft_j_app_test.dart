// Consultant-draft round J (2026-11-28) — the G-004 general notes editor:
// per-project notes (add / edit / delete / reorder) and the hide-defaults
// toggle are ONE undo step each, round-trip additively in `.mechx` and the
// autosave document, an older file loads with none, and the Document control
// card edits them.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/data/autosave.dart';
import 'package:mechx/data/project_document.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx/ui/shell/document_control_card.dart';
import 'package:mechx/ui/theme/mechx_theme.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/units.dart';

ProviderContainer _c() {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('add / edit / move / delete / toggle are one undo step each', () {
    final c = _c();
    final dc = c.read(documentControlProvider.notifier);
    List<String> notes() => c.read(documentControlProvider).generalNotes;
    void undo() => c.read(historyProvider.notifier).undo();

    dc.addGeneralNote('  A  ');
    dc.addGeneralNote('B');
    dc.addGeneralNote('   '); // blank: ignored, no step
    expect(notes(), ['A', 'B']);
    dc.moveGeneralNote(1, -1);
    expect(notes(), ['B', 'A']);
    dc.moveGeneralNote(0, -1); // off the end: no step
    dc.setGeneralNoteAt(1, 'A2');
    expect(notes(), ['B', 'A2']);
    dc.removeGeneralNoteAt(0);
    expect(notes(), ['A2']);
    dc.setHideDefaultGeneralNotes(true);
    expect(c.read(documentControlProvider).hideDefaultGeneralNotes, isTrue);

    undo();
    expect(c.read(documentControlProvider).hideDefaultGeneralNotes, isFalse);
    undo();
    expect(notes(), ['B', 'A2']);
    undo();
    expect(notes(), ['B', 'A']);
    undo();
    expect(notes(), ['A', 'B']);
    undo();
    expect(notes(), ['A']);
    // Clearing a note's text removes it.
    dc.setGeneralNoteAt(0, '');
    expect(notes(), isEmpty);
  });

  test('round-trips through .mechx / autosave; defaults write no key', () {
    final a = _c();
    final plain = buildDocument(a.read).toJson()['settings'] as Map;
    expect(plain.containsKey('generalNotes'), isFalse);
    expect(plain.containsKey('hideDefaultGeneralNotes'), isFalse);

    a.read(documentControlProvider.notifier)
      ..addGeneralNote('Pipa PPR PN10 untuk air bersih.')
      ..addGeneralNote('Second note')
      ..setHideDefaultGeneralNotes(true);
    final doc = ProjectDocument.decode(buildDocument(a.read).encode());
    expect(doc.settings.generalNotes, [
      'Pipa PPR PN10 untuk air bersih.',
      'Second note',
    ]);
    expect(doc.settings.hideDefaultGeneralNotes, isTrue);
    final b = _c();
    applyDocument(b.read, doc);
    expect(b.read(documentControlProvider).generalNotes, [
      'Pipa PPR PN10 untuk air bersih.',
      'Second note',
    ]);
    expect(b.read(documentControlProvider).hideDefaultGeneralNotes, isTrue);
  });

  test('an older file loads with no project notes, defaults shown', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(),
    );
    final json = doc.toJson();
    final s = ProjectDocument.fromJson(json).settings;
    expect(s.generalNotes, isEmpty);
    expect(s.hideDefaultGeneralNotes, isFalse);
    (json['settings'] as Map)['generalNotes'] = ['ok', 3, null];
    expect(ProjectDocument.fromJson(json).settings.generalNotes, ['ok']);
  });

  testWidgets('the Document control card edits the general notes', (
    tester,
  ) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(documentControlProvider.notifier).addGeneralNote('First');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MechXTheme(
              data: MechXThemeData.dark,
              child: const Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 320,
                  height: 600,
                  child: SingleChildScrollView(child: DocumentControlCard()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('General notes (G-004)'), findsOneWidget);
    expect(find.text('First'), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('doc-hide-default-notes')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('doc-hide-default-notes')));
    await tester.pumpAndSettle();
    expect(c.read(documentControlProvider).hideDefaultGeneralNotes, isTrue);
  });
}
