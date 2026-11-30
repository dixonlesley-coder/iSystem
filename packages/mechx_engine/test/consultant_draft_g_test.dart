// Consultant-draft round G (2026-11-28) — text conventions on the issued
// drawings: ONE drawing string table keyed by the project's drawing language
// (Indonesian / English / bilingual), upper-case titles / headers / callouts
// that keep unit tokens as written, and a named lettering ladder.
import 'dart:convert';

import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/dxf_export.dart';
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/report/riser_tags.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

const _net = Network(
  nodes: [
    NetNode(id: 'n0', sheetId: 's1', x: 100, y: 200, floorIndex: 0),
    NetNode(id: 'n1', sheetId: 's1', x: 400, y: 200, floorIndex: 0),
    NetNode(id: 'n2', sheetId: 's1', x: 400, y: 200, floorIndex: 1),
  ],
  edges: [
    NetEdge(id: 'e0', fromId: 'n0', toId: 'n1', service: ServiceType.coldWater),
    NetEdge(
        id: 'e1',
        fromId: 'n1',
        toId: 'n2',
        service: ServiceType.coldWater,
        kind: EdgeKind.riser),
  ],
);

const _sizing = {
  'e0': EdgeSizing(
      edgeId: 'e0',
      service: ServiceType.coldWater,
      flow: FlowRate(0.001),
      diameter: Diameter(0.05),
      velocity: Velocity(1)),
  'e1': EdgeSizing(
      edgeId: 'e1',
      service: ServiceType.coldWater,
      flow: FlowRate(0.001),
      diameter: Diameter(0.05),
      velocity: Velocity(1)),
};

DrawingChrome _chrome(DrawingLanguage l) => DrawingChrome(
      drawingNumber: 'M-101',
      drawingTitle: drawingSeriesTitle(DrawingSeries.mechanicalPlan,
          sheetName: 'Lantai 1', language: l),
      legendServices: const [ServiceType.coldWater],
      language: l,
    );

String _planPdf(DrawingLanguage l) => latin1.decode(planToPdf(
      net: _net,
      sizing: _sizing,
      edgeLengths: const {'e0': Length(30), 'e1': Length(3.5)},
      sheetId: 's1',
      floorIndex: 0,
      projectName: 'P',
      sheetName: 'Lantai 1',
      dateString: '2026-11-28',
      chrome: _chrome(l),
      metersPerPixel: 0.01,
    ));

String _planDxf(DrawingLanguage l) => networkToDxf(
      net: _net,
      sizing: _sizing,
      sheetId: 's1',
      floorIndex: 0,
      chrome: _chrome(l),
      metersPerPixel: 0.01,
      projectName: 'P',
    );

void main() {
  group('drawingUpper keeps unit tokens', () {
    test('words upper-case, units / sizes / numbers as written', () {
      expect(drawingUpper('Lantai 2 - pipa DN50 3.5 m 600x600 at 2 L/s'),
          'LANTAI 2 - PIPA DN50 3.5 m 600x600 AT 2 L/s');
      expect(drawingUpper('head 12 kPa · 4 kW · Ø200 mm'),
          'HEAD 12 kPa · 4 kW · Ø200 mm');
      // "m" never becomes "M", also beside punctuation.
      expect(drawingUpper('(3.0 m)'), '(3.0 m)');
      expect(drawingUpper('k (L/min/bar^0.5)'), 'K (L/min/bar^0.5)');
    });
    test('idempotent', () {
      const s = 'detail a - lihat m-502 (2 m)';
      expect(drawingUpper(drawingUpper(s)), drawingUpper(s));
    });
  });

  group('the string table', () {
    test('every key has both sides with the same placeholders', () {
      final ph = RegExp(r'\{(\w+)\}');
      for (final k in DwgText.values) {
        final pair = kDrawingText[k];
        expect(pair, isNotNull, reason: '$k');
        final (id, en) = pair!;
        expect(id.trim(), isNotEmpty, reason: '$k');
        expect(en.trim(), isNotEmpty, reason: '$k');
        expect({for (final m in ph.allMatches(id)) m.group(1)},
            {for (final m in ph.allMatches(en)) m.group(1)},
            reason: '$k');
      }
      for (final s in ServiceType.values) {
        expect(kDrawingServiceNames[s], isNotNull, reason: '$s');
      }
      for (final c in NodeComponent.values) {
        expect(kDrawingComponentNamesId[c], isNotNull, reason: '$c');
      }
      for (final code in kFixturePlanCodeNames.keys) {
        expect(kDrawingFixtureNamesId[code], isNotNull, reason: code);
      }
    });

    test('header: ID / EN / bilingual "ID / EN", upper-case', () {
      String h(DrawingLanguage l) =>
          DrawingStrings(l).header(DwgText.pipeKeyTitle);
      expect(h(DrawingLanguage.indonesian), 'KETERANGAN PIPA');
      expect(h(DrawingLanguage.english), 'PIPE KEY');
      expect(h(DrawingLanguage.bilingual), 'KETERANGAN PIPA / PIPE KEY');
      // One side only when both sides read the same.
      expect(const DrawingStrings().header(DwgText.titleDetail), 'DETAIL');
    });

    test('notes and callouts: Indonesian when bilingual', () {
      const b = DrawingStrings();
      expect(b.callout(DwgText.continuedTo, {'to': 'Lantai 3'}),
          'LANJUT KE LANTAI 3');
      expect(
          const DrawingStrings(DrawingLanguage.english)
              .callout(DwgText.continuedTo, {'to': 'Lantai 3'}),
          'CONTINUED TO LANTAI 3');
      expect(
          const PlanDetailCallout(
                  letter: 'A',
                  rectPx: (minX: 0, minY: 0, maxX: 1, maxY: 1),
                  sheetRef: 'M-502')
              .captionIn(DrawingLanguage.english),
          'DETAIL A - SEE M-502');
      expect(
          riserFeedNote(
              downfeed: false,
              hasRoofTank: false,
              hasPump: true,
              language: DrawingLanguage.english),
          'Feed: upfeed / booster');
      expect(
          riserFeedNote(downfeed: false, hasRoofTank: false, hasPump: true),
          // Round N fix — the Indonesian side translated (no 'upfeed').
          'Suplai: pompa ke atas (booster)');
    });

    test('parse is tolerant; the storage tokens round-trip', () {
      for (final l in DrawingLanguage.values) {
        expect(DrawingLanguage.parse(l.storageName), l);
      }
      expect(DrawingLanguage.parse(null), DrawingLanguage.bilingual);
      expect(DrawingLanguage.parse('klingon'), DrawingLanguage.bilingual);
    });

    test('sheet titles are upper-case in every language', () {
      for (final l in DrawingLanguage.values) {
        for (final s in DrawingSeries.values) {
          final t = drawingSeriesTitle(s, sheetName: 'Lantai 2', language: l);
          expect(t, drawingUpper(t), reason: '$s $l');
        }
      }
      expect(
          drawingSeriesTitle(DrawingSeries.mechanicalPlan,
              sheetName: 'Lantai 2', language: DrawingLanguage.indonesian),
          'DENAH - LANTAI 2');
      expect(
          drawingSeriesTitle(DrawingSeries.mechanicalPlan,
              sheetName: 'Lantai 2', language: DrawingLanguage.english),
          'PLAN - LANTAI 2');
      expect(drawingSeriesTitle(DrawingSeries.mechanicalRiser),
          'DIAGRAM RISER MEKANIKAL / MECHANICAL RISER SLD');
    });
  });

  group('one language per sheet, PDF == DXF', () {
    test('the plan legend heading and service name follow the language', () {
      for (final (l, heading, name) in [
        (DrawingLanguage.indonesian, 'LEGENDA', 'Air bersih'),
        (DrawingLanguage.english, 'LEGEND', 'Cold water'),
        (DrawingLanguage.bilingual, 'LEGENDA / LEGEND', 'Air bersih / Cold water'),
      ]) {
        final pdf = _planPdf(l);
        final dxf = _planDxf(l);
        expect(pdf, contains('($heading) Tj'), reason: '$l');
        expect(pdf, contains('($name) Tj'), reason: '$l');
        expect(dxf, contains('\n$heading\n'), reason: '$l');
        expect(dxf, contains('\n$name\n'), reason: '$l');
      }
      // No English heading on an Indonesian sheet, no Indonesian one on an
      // English sheet.
      expect(_planPdf(DrawingLanguage.indonesian), isNot(contains('(LEGEND)')));
      expect(_planPdf(DrawingLanguage.english), isNot(contains('LEGENDA')));
      expect(_planPdf(DrawingLanguage.english), isNot(contains('Air bersih')));
    });

    // Round N-4b — a bilingual block prints the Indonesian labels (the
    // single-language rule of every other value in the block).
    test('title-block labels: Indonesian / English; bilingual = Indonesian',
        () {
      expect(_planPdf(DrawingLanguage.indonesian), contains('(PROYEK) Tj'));
      expect(_planPdf(DrawingLanguage.indonesian), contains('(SKALA) Tj'));
      expect(_planPdf(DrawingLanguage.english), contains('(PROJECT) Tj'));
      expect(_planPdf(DrawingLanguage.bilingual), contains('(PROYEK) Tj'));
      expect(_planPdf(DrawingLanguage.bilingual),
          isNot(contains('(PROJECT) Tj')));
      expect(_planDxf(DrawingLanguage.indonesian), contains('\nPROYEK\n'));
      expect(titleBlockLabelText('DWG NO', DrawingLanguage.indonesian),
          'NO. GAMBAR');
    });

    test('the pipe-key title and heads come from the table', () {
      expect(pipeKeyTableTitle(DrawingLanguage.english),
          'PIPE KEY (same tag = same key)');
      expect(pipeKeyTableTitle(DrawingLanguage.bilingual),
          'KETERANGAN PIPA / PIPE KEY (tag sama = kunci sama)');
      expect(pipeKeyPlanHeads(DrawingLanguage.indonesian),
          ['NO', 'TAG', 'PANJANG-ELEVASI']);
      expect(pipeKeyPlanHeads(DrawingLanguage.bilingual),
          ['NO / KEY', 'TAG', 'PANJANG-ELEVASI / LENGTH-LEVEL']);
    });

    test('the riser prints its marks and notes heading in the language', () {
      final building = BuildingLevels([
        for (var i = 0; i < 3; i++) Floor('Lantai ${i + 1}', const Length(3.5))
      ]);
      const riserNet = Network(nodes: [
        NetNode(id: 'a', sheetId: 's', x: 0, y: 0, floorIndex: 0),
        NetNode(id: 'b', sheetId: 's', x: 0, y: 0, floorIndex: 2),
      ], edges: [
        NetEdge(
            id: 'r',
            fromId: 'a',
            toId: 'b',
            service: ServiceType.coldWater,
            kind: EdgeKind.riser),
      ]);
      List<String> texts(DrawingLanguage l, {({int lo, int hi})? range}) => [
            for (final p in buildMechanicalRiserSld(
                    network: riserNet,
                    building: building,
                    notes: const ['x'],
                    floorRange: range,
                    language: l)
                .prims)
              if (p is SldLabel) p.text,
          ];
      expect(texts(DrawingLanguage.english), contains('NOTES'));
      expect(texts(DrawingLanguage.indonesian), contains('KETERANGAN'));
      final en = texts(DrawingLanguage.english, range: (lo: 0, hi: 0));
      final id = texts(DrawingLanguage.indonesian, range: (lo: 0, hi: 0));
      expect(en.where((t) => t.startsWith('CONTINUED TO ')), isNotEmpty);
      expect(en.where((t) => t.startsWith('LANJUT')), isEmpty);
      expect(id.where((t) => t.startsWith('LANJUT KE ')), isNotEmpty);
    });

    test('the front matter speaks one language', () {
      final en = [
        for (final s in buildSubmittalFrontMatter(
            projectName: 'P',
            drawings: const [],
            services: const [ServiceType.coldWater],
            language: DrawingLanguage.english))
          for (final p in s.prims)
            if (p is SldLabel) p.text,
      ];
      expect(en, containsAll(['DRAWING LIST', 'GENERAL NOTES', 'Cold water']));
      expect(en.any((t) => t.contains('DAFTAR') || t.contains('KETERANGAN')),
          isFalse);
      expect(frontMatterDiagramTitles(DrawingLanguage.indonesian),
          // Consultant-draft round J — G-003 is the legend, G-004 the notes.
          ['SAMPUL', 'DAFTAR GAMBAR', 'LEGENDA', 'CATATAN UMUM']);
    });
  });

  group('the lettering ladder', () {
    test('annotation 2.5 / sub-title 3.5 / title 5 mm; 7 pt minimum kept', () {
      expect(kLetterAnnotationPt, closeTo(2.5 * 72 / 25.4, 1e-9));
      expect(kLetterSubtitlePt, closeTo(3.5 * 72 / 25.4, 1e-9));
      expect(kLetterTitlePt, closeTo(5 * 72 / 25.4, 1e-9));
      // The title-block TITLE is kept (named) at 14 pt — 14.17 pt re-flowed
      // the office riser below the 7 pt minimum.
      expect(kTitleBlockTitlePt, kLetterTitleBlockTitlePt);
      expect(kTitleBlockTitlePt, 14.0);
      expect(kMinPlotLabelPt, 7.0);
      expect(kMinPlotTextMm, kLetterAnnotationMm);
    });
    test('the plan legend heading prints on the sub-title rung', () {
      expect(_planPdf(DrawingLanguage.bilingual),
          contains('BT /F1 9.92 Tf 0 0 0 rg '));
    });
  });
}
