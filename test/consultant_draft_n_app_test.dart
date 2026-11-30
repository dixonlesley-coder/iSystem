// Consultant-draft round N-2 (2026-11-28) — the issued electrical
// single-line family follows the DOCUMENT's drawing language (Document
// control), whatever the app locale: an English set prints no Indonesian
// body word, an Indonesian set no English one, and the bilingual default
// prints the Indonesian body (one language per cell).
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/app_state.dart' show AppLocale, localeProvider;
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/ui/shell/issued_sld_drawings.dart'
    show issuedElectricalOverview, issuedElectricalSld, issuedPowerOneLine;
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/equipment_schedule.dart';
import 'package:mechx_engine/report/report_blocks.dart';
import 'package:mechx_engine/report/report_strings.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx/ui/inspector/project_panel.dart'
    show gatherEquipmentScheduleData, reportStringsFor;

import 'reference_drawing_loader.dart';

List<String> _texts(List<SldSheet> pages) => [
      for (final s in pages) ...[
        for (final p in s.prims)
          if (p is SldLabel) p.text,
        for (final e in s.legend) ...[e.code, e.meaning],
      ],
    ];

void main() {
  for (final key in ['house', 'tower']) {
    testWidgets('N-2: the $key E-201 / E-301 / E-501 follow the document '
        'language', (tester) async {
      final spec = kRefDrawingSpecs.firstWhere((s) => s.key == key);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.runAsync(() => loadRefDrawingSpec(c, spec));
      late WidgetRef ref;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(builder: (context, r, _) {
            ref = r;
            return const SizedBox.shrink();
          }),
        ),
      ));
      await tester.pump();

      List<String> issued(DrawingLanguage l) {
        c.read(documentControlProvider.notifier).setDrawingLanguage(l);
        return _texts([
          ...issuedElectricalSld(ref).pages,
          ...issuedElectricalOverview(ref).pages,
          ...?issuedPowerOneLine(ref)?.pages,
        ]);
      }

      final en = issued(DrawingLanguage.english);
      final id = issued(DrawingLanguage.indonesian);
      final bi = issued(DrawingLanguage.bilingual);
      const t = DrawingStrings(DrawingLanguage.english);
      const ti = DrawingStrings(DrawingLanguage.indonesian);
      String incomer(DrawingStrings s) =>
          s.note(DwgText.elIncomerLine).split(' ').first;
      expect(en.any((x) => x.startsWith('${incomer(t)} ')), isTrue);
      expect(en.any((x) => x.startsWith('${incomer(ti)} ')), isFalse);
      expect(id.any((x) => x.startsWith('${incomer(ti)} ')), isTrue);
      expect(id.any((x) => x.startsWith('${incomer(t)} ')), isFalse);
      // The bilingual body prints the Indonesian words (one language per
      // cell; the page split may differ with the title block's bilingual
      // title, so the words are compared, not the pages).
      expect(bi.any((x) => x.startsWith('${incomer(ti)} ')), isTrue);
      expect(bi.any((x) => x.startsWith('${incomer(t)} ')), isFalse);
      expect(bi, contains(ti.note(DwgText.elLgMcb)));
      // Legend meanings print one language.
      expect(en, contains(t.note(DwgText.elLgMcb)));
      expect(id, contains(ti.note(DwgText.elLgMcb)));
      expect(id, isNot(contains(t.note(DwgText.elLgMcb))));
    });
  }

  // Round N-5 — M-601: the issued PDF gathers in the DOCUMENT language,
  // the MD / CSV in the app locale; the two gathers read the same solved
  // providers, so every tag, quantity, figure and the row order agree.
  for (final key in ['office', 'tower']) {
    testWidgets('N-5: the $key M-601 words follow the document language, '
        'figures identical', (tester) async {
      final spec = kRefDrawingSpecs.firstWhere((s) => s.key == key);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.runAsync(() => loadRefDrawingSpec(c, spec));
      late WidgetRef ref;
      await tester.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Consumer(builder: (context, r, _) {
            ref = r;
            return const SizedBox.shrink();
          }),
        ),
      ));
      await tester.pump();
      c.read(localeProvider.notifier).set(AppLocale.en);
      c
          .read(documentControlProvider.notifier)
          .setDrawingLanguage(DrawingLanguage.indonesian);

      const dId = ReportStrings.id();
      final appData = gatherEquipmentScheduleData(ref);
      final docData = gatherEquipmentScheduleData(ref,
          strings: ReportStrings.forDrawing(
              c.read(documentControlProvider).drawingLanguage));
      final app = buildEquipmentScheduleRows(appData, reportStringsFor(ref));
      final doc = buildEquipmentScheduleRows(docData, dId);
      expect(doc.length, app.length);
      expect(app, isNotEmpty);
      Iterable<String> figures(String s) =>
          RegExp(r'\d+(?:[.,]\d+)?').allMatches(s).map((m) => m.group(0)!);
      for (var i = 0; i < app.length; i++) {
        expect(doc[i].tag, app[i].tag);
        expect(doc[i].qty, app[i].qty);
        expect(doc[i].category, app[i].category);
        expect(figures('${doc[i].duty} ${doc[i].size}').toList(),
            figures('${app[i].duty} ${app[i].size}').toList(),
            reason: '${app[i].tag}: ${app[i].duty} / ${doc[i].duty}');
      }
      // The words differ: the app locale is English, the document
      // Indonesian (the pump category heading and a pump service cell).
      final blocks = buildEquipmentScheduleBlocks(
          docData, dId, DrawingLanguage.indonesian);
      final headings = [
        for (final b in blocks)
          if (b is RptHeading) b.text,
      ];
      expect(headings.first, dId(RptStringKey.headingEquipmentSchedule));
      final bi = [
        for (final b in buildEquipmentScheduleBlocks(
            docData, dId, DrawingLanguage.bilingual))
          if (b is RptHeading) b.text,
      ];
      expect(bi.first, 'JADWAL PERALATAN / EQUIPMENT SCHEDULE');
      expect(app.map((r) => r.service).toList(),
          isNot(doc.map((r) => r.service).toList()));
    });
  }
}
