// Consultant-draft round G (2026-11-28) — the project's drawing language:
// one undo step per change, round-trips in `.mechx` and through the autosave
// document (written only when not the bilingual default), an older file loads
// as bilingual, the ONE [applyDocumentIdentity] helper stamps it onto every
// drawing chrome, and the Document control card edits it.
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
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/units.dart';

ProviderContainer _c() {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('the default is bilingual; a change is ONE undo step', () {
    final c = _c();
    expect(c.read(documentControlProvider).drawingLanguage,
        DrawingLanguage.bilingual);
    final dc = c.read(documentControlProvider.notifier);
    dc.setDrawingLanguage(DrawingLanguage.indonesian);
    expect(c.read(documentControlProvider).drawingLanguage,
        DrawingLanguage.indonesian);
    // An equal value records nothing.
    dc.setDrawingLanguage(DrawingLanguage.indonesian);
    c.read(historyProvider.notifier).undo();
    expect(c.read(documentControlProvider).drawingLanguage,
        DrawingLanguage.bilingual);
    c.read(historyProvider.notifier).redo();
    expect(c.read(documentControlProvider).drawingLanguage,
        DrawingLanguage.indonesian);
  });

  test('round-trips through .mechx / autosave; default writes no key', () {
    final a = _c();
    final plain = buildDocument(a.read).toJson()['settings'] as Map;
    expect(plain.containsKey('drawingLanguage'), isFalse);

    a.read(documentControlProvider.notifier)
        .setDrawingLanguage(DrawingLanguage.english);
    final doc = ProjectDocument.decode(buildDocument(a.read).encode());
    expect(doc.settings.drawingLanguage, DrawingLanguage.english);
    expect((doc.toJson()['settings'] as Map)['drawingLanguage'], 'en');
    final b = _c();
    applyDocument(b.read, doc);
    expect(b.read(documentControlProvider).drawingLanguage,
        DrawingLanguage.english);
  });

  test('an older file or an unknown token loads as bilingual', () {
    const doc = ProjectDocument(
      projectName: 'X',
      floors: [Floor('G', Length(3))],
      calibrations: {},
      sheets: [],
      network: Network(),
      settings: DesignSettings(),
    );
    final json = doc.toJson();
    expect(ProjectDocument.fromJson(json).settings.drawingLanguage,
        DrawingLanguage.bilingual);
    (json['settings'] as Map)['drawingLanguage'] = 'xx';
    expect(ProjectDocument.fromJson(json).settings.drawingLanguage,
        DrawingLanguage.bilingual);
  });

  test('applyDocumentIdentity stamps the language on the chrome', () {
    const base = DrawingChrome(drawingNumber: 'M-101');
    expect(applyDocumentIdentity(base, const DocumentControl()).language,
        DrawingLanguage.bilingual);
    final id = applyDocumentIdentity(base,
        const DocumentControl(drawingLanguage: DrawingLanguage.indonesian));
    expect(id.language, DrawingLanguage.indonesian);
    expect(id.legendHeading, 'LEGENDA');
    expect(id.drawingNumber, 'M-101');
  });

  testWidgets('the Document control card picks the language', (tester) async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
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
                child: SingleChildScrollView(child: DocumentControlCard()),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    for (final t in ['bilingual', 'id', 'en']) {
      expect(find.byKey(ValueKey('doc-drawing-language-$t')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('doc-drawing-language-en')));
    await tester.pumpAndSettle();
    expect(c.read(documentControlProvider).drawingLanguage,
        DrawingLanguage.english);
  });
}
