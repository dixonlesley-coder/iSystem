import 'dart:convert';

import 'package:mechx_engine/electrical/compute.dart';
import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/dxf_export.dart';
import 'package:mechx_engine/report/electrical_pdf_export.dart';
import 'package:mechx_engine/report/line_weights.dart';
import 'package:mechx_engine/report/pdf_export.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/standards/puil.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

// Standard Adobe Helvetica AFM advances (units/1000 em, 0x20–0x7E) — a local
// copy so this test can independently measure that a fitted title fits the cell.
const List<int> _helvW = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, //
  278, 278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, //
  584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, //
  500, 667, 556, 833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, //
  667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556, //
  278, 556, 556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500, //
  278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584,
];

double _helvWidth(String s, double size) {
  var units = 0;
  for (final c in s.codeUnits) {
    units += (c >= 0x20 && c <= 0x7e) ? _helvW[c - 0x20] : 556;
  }
  return units * size / 1000.0;
}

void main() {
  const net = Network(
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
        kind: EdgeKind.riser,
      ),
    ],
  );

  const sizing = {
    'e0': EdgeSizing(
      edgeId: 'e0',
      service: ServiceType.coldWater,
      flow: FlowRate(0.005),
      diameter: Diameter(0.05),
      velocity: Velocity(1.8),
    ),
  };

  // A representative issuable-document chrome.
  const chrome = DrawingChrome(
    drawingNumber: 'M-101',
    revisionNumber: 'Rev. B',
    sheetIndex: 2,
    sheetTotal: 5,
    legendServices: [ServiceType.coldWater, ServiceType.fireSprinkler],
    scaleBarLabel: '1 : 100',
  );

  group('DrawingChrome value object', () {
    test('isEmpty is true only when every stamp is absent', () {
      expect(const DrawingChrome().isEmpty, isTrue);
      expect(const DrawingChrome(drawingNumber: 'X').isEmpty, isFalse);
      expect(
          const DrawingChrome(legendServices: [ServiceType.vent]).isEmpty,
          isFalse);
    });

    test('sheetCounter renders "X of Y" and tolerates a missing part', () {
      // Round N-4 — the counter is in the chrome's drawing language: a
      // bilingual block prints the Indonesian ('dari'), like every value.
      expect(chrome.sheetCounter, '2 dari 5');
      expect(chrome.withLanguage(DrawingLanguage.english).sheetCounter,
          '2 of 5');
      expect(
          const DrawingChrome(
                  sheetIndex: 2,
                  sheetTotal: 5,
                  language: DrawingLanguage.indonesian)
              .sheetCounter,
          '2 dari 5');
      // index only -> "1 of 1"-style fallback uses the index for the total.
      expect(
          const DrawingChrome(sheetIndex: 3, language: DrawingLanguage.english)
              .sheetCounter,
          '3 of 3');
      expect(
          const DrawingChrome(sheetTotal: 4, language: DrawingLanguage.english)
              .sheetCounter,
          '1 of 4');
      expect(const DrawingChrome().sheetCounter, isNull);
    });

    test('isEmpty covers the new title-block fields (additive contract)', () {
      // An all-null chrome stays empty (existing renderers keep byte-identity).
      expect(const DrawingChrome().isEmpty, isTrue);
      // Each new field alone makes it non-empty.
      expect(const DrawingChrome(clientName: 'Acme').isEmpty, isFalse);
      expect(const DrawingChrome(drawingTitle: 'PLAN').isEmpty, isFalse);
      expect(const DrawingChrome(drawnBy: 'AB').isEmpty, isFalse);
      expect(const DrawingChrome(checkedBy: 'CD').isEmpty, isFalse);
      expect(const DrawingChrome(approvedBy: 'EF').isEmpty, isFalse);
      expect(const DrawingChrome(dateString: '2026-07-02').isEmpty, isFalse);
      expect(const DrawingChrome(scaleText: '1 : 100').isEmpty, isFalse);
    });
  });

  group('pdfSheetFrame', () {
    test('draws one border rectangle on the main pen at the margin', () {
      final f = pdfSheetFrame(pageW: 842, pageH: 595, margin: 24);
      // Round B — the sheet frame is the main pen: 0.50 mm = 1.42 pt.
      expect(f, contains('0 0 0 RG 1.42 w'));
      expect(pdfLineWidthOp(kLwMainMm), '1.42 w');
      // A3 landscape 842x595, margin 24 -> inner 794 x 547 at (24, 24).
      expect(f, contains('24.00 24.00 794.00 547.00 re S'));
    });
  });

  group('pdfTitleBlock', () {
    test('value-gated rows drop; the sign-off block always rules a cell (N20)',
        () {
      // drawingTitle + drawnBy set; clientName / rev / approver intentionally
      // absent. N20: DRAWN/CHECKED/APPROVED are the SAME on every issued sheet —
      // a blank one is a RULED cell for hand sign-off — so all three rows draw
      // (their labels), only the empty VALUE text is omitted; CLIENT/REV (empty,
      // not sign-off) drop entirely.
      const c = DrawingChrome(
        drawingNumber: 'M-101',
        drawingTitle: 'GROUND FLOOR PLUMBING',
        drawnBy: 'AB',
      );
      final tb = pdfTitleBlock(
        c,
        pageW: 842,
        pageH: 595,
        margin: 24,
        projectName: 'Tower A',
      );
      // Present rows: PROJECT, TITLE, DWG NO, DRAWN, CHECKED, APPROVED (the
      // sign-off trio is always ruled). Five 13 pt rows = 65, plus the TITLE
      // row: 'GROUND FLOOR PLUMBING' at 14 pt wraps in the 130 pt cell to
      // 'GROUND FLOOR' (8167 AFM units x 14 / 1000 = 114.3 pt) + 'PLUMBING',
      // two lines at a 1.15 x 14 pt pitch + 4 pt = 36.2 (drafting-6). 101.2.
      expect(tb.height, closeTo(65.0 + 2 * 14 * 1.15 + 4, 1e-9));
      // Round N-4b — a bilingual title block prints Indonesian labels.
      expect(tb.ops, contains('(PROYEK) Tj'));
      expect(tb.ops, contains('(Tower A) Tj'));
      expect(tb.ops, contains('(JUDUL) Tj'));
      // The 14 pt title wraps in the cell (drafting-6).
      expect(tb.ops, contains('(GROUND FLOOR) Tj'));
      expect(tb.ops, contains('(PLUMBING) Tj'));
      // The whole sign-off block rules a cell even when only DRAWN has a name.
      expect(tb.ops, contains('(DIGAMBAR) Tj'));
      expect(tb.ops, contains('(AB) Tj'));
      expect(tb.ops, contains('(DIPERIKSA) Tj'));
      expect(tb.ops, contains('(DISETUJUI) Tj'));
      // A blank sign-off cell rules but writes NO value text (no empty '() Tj').
      expect(tb.ops, isNot(contains('() Tj')));
      // Value-gated empty rows are still not drawn.
      expect(tb.ops, isNot(contains('(KLIEN) Tj')));
      expect(tb.ops, isNot(contains('(REV) Tj')));
    });

    test('a fully-empty block still draws nothing (byte-identity, N20)', () {
      // No populated row anywhere ⇒ the sign-off trio must NOT force a block, so
      // an exporter with a blank chrome stays byte-identical to before N20.
      final empty = pdfTitleBlock(
        const DrawingChrome(),
        pageW: 842,
        pageH: 595,
        margin: 24,
        projectName: '',
      );
      expect(empty.ops, '');
      expect(empty.height, 0.0);
      // A blank chrome with only a project name draws the full uniform set
      // (PROJECT + the ruled sign-off trio).
      final named = pdfTitleBlock(
        const DrawingChrome(),
        pageW: 842,
        pageH: 595,
        margin: 24,
        projectName: 'Tower A',
      );
      expect(named.ops, contains('(PROYEK) Tj'));
      expect(named.ops, contains('(DIGAMBAR) Tj'));
      expect(named.ops, contains('(DIPERIKSA) Tj'));
      expect(named.ops, contains('(DISETUJUI) Tj'));
    });

    test('scaleTextOverride wins over chrome.scaleText; empty -> no rows', () {
      const c = DrawingChrome(scaleText: '1 : 50');
      final tb = pdfTitleBlock(
        c,
        pageW: 842,
        pageH: 595,
        margin: 24,
        projectName: 'P',
        scaleTextOverride: '1 : 100',
      );
      expect(tb.ops, contains('(SKALA) Tj'));
      expect(tb.ops, contains('(1 : 100) Tj'));
      expect(tb.ops, isNot(contains('(1 : 50) Tj')));

      // With a blank project name and no other rows, nothing is drawn.
      final empty = pdfTitleBlock(
        const DrawingChrome(),
        pageW: 842,
        pageH: 595,
        margin: 24,
        projectName: '',
      );
      expect(empty.ops, '');
      expect(empty.height, 0.0);
    });
  });

  group('fitTitleFontSize (Wave-7 residual)', () {
    // The title-block value cell is blockW(190) - labelW(52) - 8 = 130 pt wide.
    const cellW = 130.0;

    test('a short/absent title keeps the 8 pt rendering verbatim', () {
      // A title that already fits returns maxSize EXACTLY (byte-identical path).
      expect(fitTitleFontSize('GROUND FLOOR PLUMBING', cellW), 8.0);
      expect(fitTitleFontSize('', cellW), 8.0);
      expect(fitTitleFontSize('PLAN', cellW), 8.0);
    });

    test('a long title auto-shrinks to fit the cell', () {
      // The real bleeding case from the sample riser sheet.
      const long = 'DIAGRAM SISTEM AIR BERSIH & AIR KOTOR';
      final size = fitTitleFontSize(long, cellW);
      expect(size, lessThan(8.0)); // it shrank
      expect(size, greaterThanOrEqualTo(5.0)); // never below the floor
      // At the returned size the title actually fits the cell (within rounding).
      final wAt8 = _helvWidth(long, 8.0);
      expect(wAt8, greaterThan(cellW)); // it genuinely overflowed at 8 pt
      expect(_helvWidth(long, size), lessThanOrEqualTo(cellW + 0.01));
    });

    test('an extreme title is floored at minSize, not shrunk to nothing', () {
      final size = fitTitleFontSize('X' * 200, cellW);
      expect(size, 5.0);
    });

    test('the title-block TITLE cell wraps a long title at 14 pt (drafting-6)',
        () {
      final long = pdfTitleBlock(
        const DrawingChrome(),
        pageW: 842,
        pageH: 595,
        margin: 24,
        projectName: 'P',
        titleTextOverride: 'DIAGRAM SISTEM AIR BERSIH & AIR KOTOR',
      );
      // drafting-6: the TITLE value no longer shrinks — it prints at the 14 pt
      // sheet-title size and WRAPS, every line within the 130 pt cell, the
      // lines rejoining to the full title.
      final lines = RegExp(r'/F1 14\.00 Tf 0 0 0 rg [0-9.]+ [0-9.]+ Td \((.*?)\) Tj')
          .allMatches(long.ops)
          .map((m) => m.group(1)!)
          .toList();
      expect(lines.join(' '), 'DIAGRAM SISTEM AIR BERSIH & AIR KOTOR');
      expect(lines.length, greaterThan(1));
      for (final l in lines) {
        expect(_helvWidth(l, 14), lessThanOrEqualTo(130.0));
      }
      // A short title prints on one line at the same 14 pt.
      final short = pdfTitleBlock(
        const DrawingChrome(drawingTitle: 'PLAN'),
        pageW: 842,
        pageH: 595,
        margin: 24,
        projectName: 'P',
      );
      expect(short.ops, contains('/F1 14.00 Tf 0 0 0 rg'));
      expect(short.ops, contains('(PLAN) Tj'));
    });
  });

  group('pdfScaleBarReal', () {
    test('empty when pointsPerMeter is not finite/positive', () {
      expect(
          pdfScaleBarReal(pointsPerMeter: 0, centerX: 100, baseY: 20), '');
      expect(
          pdfScaleBarReal(pointsPerMeter: -5, centerX: 100, baseY: 20), '');
      expect(
          pdfScaleBarReal(
              pointsPerMeter: double.infinity, centerX: 100, baseY: 20),
          '');
      expect(
          pdfScaleBarReal(
              pointsPerMeter: double.nan, centerX: 100, baseY: 20),
          '');
    });

    test('at 12 pt/m the 10 m bar is nearest 120 pt (0 / 5 m / 10 m)', () {
      // Ladder drawn widths: 1->12, 2->24, 5->60, 10->120 (exact), 20->240.
      // The 10 m bar (120 pt) is nearest the 120 pt target; mid = 5 m.
      final s = pdfScaleBarReal(pointsPerMeter: 12, centerX: 200, baseY: 30);
      expect(s, contains('(0) Tj'));
      expect(s, contains('(5 m) Tj'));
      expect(s, contains('(10 m) Tj'));
    });

    test('at 2 pt/m the 50 m bar is nearest 120 pt (0 / 25 m / 50 m)', () {
      // Ladder drawn widths: 20->40, 50->100 (err 20), 100->200 (err 80).
      // The 50 m bar (100 pt) is nearest the 120 pt target; mid = 25 m.
      final s = pdfScaleBarReal(pointsPerMeter: 2, centerX: 200, baseY: 30);
      expect(s, contains('(0) Tj'));
      expect(s, contains('(25 m) Tj'));
      expect(s, contains('(50 m) Tj'));
    });
  });

  group('DXF service tables', () {
    test('layer / colour / line-type / dash are total over ServiceType', () {
      for (final s in ServiceType.values) {
        expect(dxfLayerNameFor(s), isNotEmpty);
        expect(serviceAciColorFor(s), inInclusiveRange(1, 255));
        final lt = dxfLinetypeFor(s);
        expect(const ['CONTINUOUS', 'DASHED', 'DASHDOT'], contains(lt));
        // Dash pattern must be consistent with the line-type name.
        final dash = serviceDashPatternPdf(s);
        if (lt == 'CONTINUOUS') {
          expect(dash, isNull);
        } else {
          expect(dash, isNotNull);
        }
      }
    });

    test('dash + line-type tables match the documented services', () {
      expect(serviceDashPatternPdf(ServiceType.vent), const [6, 4]);
      expect(serviceDashPatternPdf(ServiceType.returnAir), const [6, 4]);
      expect(
          serviceDashPatternPdf(ServiceType.fireSprinkler), const [10, 3, 2, 3]);
      expect(
          serviceDashPatternPdf(ServiceType.fireHydrant), const [10, 3, 2, 3]);
      expect(serviceDashPatternPdf(ServiceType.coldWater), isNull);
      expect(dxfLinetypeFor(ServiceType.vent), 'DASHED');
      expect(dxfLinetypeFor(ServiceType.fireHydrant), 'DASHDOT');
      expect(dxfLinetypeFor(ServiceType.coldWater), 'CONTINUOUS');
    });

    test('dxfTablesSection defines the LTYPE + LAYER records', () {
      final tables = dxfTablesForServices(
          const [ServiceType.coldWater, ServiceType.vent]);
      expect(tables, contains('SECTION'));
      expect(tables, contains('TABLES'));
      expect(tables, contains('LTYPE'));
      expect(tables, contains('CONTINUOUS'));
      expect(tables, contains('DASHED'));
      expect(tables, contains('DASHDOT'));
      expect(tables, contains('LAYER'));
      expect(tables, contains('P-DOM-CWS')); // coldWater layer
      expect(tables, contains('P-SAN-VENT')); // vent layer
      expect(tables, contains(kDxfLayerAnno));
      expect(tables, contains(kDxfLayerFrame));
      expect(tables.trimRight(), endsWith('ENDSEC'));
    });
  });

  group('dxfTitleBlock', () {
    test('renders present rows as TEXT on the frame layer', () {
      final tb = dxfTitleBlock(
        const DrawingChrome(drawingNumber: 'M-101', drawingTitle: 'PLAN'),
        minX: 0,
        minY: -300,
        maxX: 400,
        maxY: 0,
        projectName: 'Tower A',
      );
      expect(tb, contains('M-101'));
      expect(tb, contains('PLAN'));
      expect(tb, contains('Tower A'));
      expect(tb, contains(kDxfLayerFrame));
      // No rows -> empty string.
      final empty = dxfTitleBlock(
        const DrawingChrome(),
        minX: 0,
        minY: -300,
        maxX: 400,
        maxY: 0,
        projectName: '',
      );
      expect(empty, '');
    });
  });

  group('plain network PDF chrome', () {
    test('null chrome is byte-identical to no chrome', () {
      final a = networkToPdf(
          net: net, sizing: sizing, sheetId: 's1', floorIndex: 0, title: 'T');
      final b = networkToPdf(
          net: net,
          sizing: sizing,
          sheetId: 's1',
          floorIndex: 0,
          title: 'T',
          chrome: null);
      expect(a, equals(b));
    });

    test('chrome stamps title block, sheet row, legend, NTS scale, north', () {
      // A4 (CAD-OUTPUT-UX-REVIEW): the loose revision-block corner text is
      // replaced by the ISO-7200 title block, whose rows carry the same data
      // (the SHEET value cell is '2 of 5', not 'Sheet 2 of 5'); the
      // uncalibrated divided scale bar is gone (A3) — the SCALE row reads
      // NTS instead.
      final s = latin1.decode(networkToPdf(
        net: net,
        sizing: sizing,
        sheetId: 's1',
        floorIndex: 0,
        title: 'T',
        chrome: chrome,
      ));
      // Title-block rows.
      expect(s, contains('(M-101) Tj'));
      expect(s, contains('(Rev. B) Tj'));
      expect(s, contains('(2 dari 5) Tj')); // Round N-4: bilingual counter
      // Consultant-draft round A — NTS names the paper too.
      expect(s, contains('(NTS @ A3) Tj'));
      // Legend.
      expect(s, contains('(LEGENDA / LEGEND) Tj'));
      expect(s, contains('(Air bersih / Cold water) Tj'));
      expect(s, contains('(Sprinkler) Tj'));
      // No divided bar at an arbitrary auto-fit ratio; the north 'N' stays.
      expect(s, isNot(contains('(SKALA  1 : 100) Tj')));
      expect(s, contains('(N) Tj'));
      // Still a valid PDF (chrome inserted before xref).
      expect(s.startsWith('%PDF-1.4'), isTrue);
      expect(s.trimRight().endsWith('%%EOF'), isTrue);
    });

    test('the xref offsets stay accurate after chrome insertion', () {
      final s = latin1.decode(networkToPdf(
        net: net,
        sizing: sizing,
        sheetId: 's1',
        floorIndex: 0,
        chrome: chrome,
      ));
      final sx = s.lastIndexOf('startxref');
      final xrefOffset = int.parse(
          s.substring(sx + 'startxref'.length, s.indexOf('%%EOF', sx)).trim());
      expect(s.substring(xrefOffset, xrefOffset + 4), 'xref');
      final lines = s.substring(xrefOffset).split('\n');
      final obj1Offset = int.parse(lines[3].substring(0, 10));
      expect(s.substring(obj1Offset).startsWith('1 0 obj'), isTrue);
      // The /Length of the content stream must match the actual stream bytes.
      final lenMatch = RegExp(r'<< /Length (\d+) >>\nstream\n').firstMatch(s)!;
      final declared = int.parse(lenMatch.group(1)!);
      final streamStart = lenMatch.end;
      final streamEnd = s.indexOf('\nendstream', streamStart);
      expect(streamEnd - streamStart, declared);
    });
  });

  group('annotated plan PDF chrome', () {
    test('null chrome is byte-identical', () {
      final a = planToPdf(
        net: net,
        sizing: sizing,
        edgeLengths: const {'e0': Length(30), 'e1': Length(3.5)},
        sheetId: 's1',
        floorIndex: 0,
        projectName: 'P',
        sheetName: 'GF',
        dateString: '2026-06-27',
      );
      final b = planToPdf(
        net: net,
        sizing: sizing,
        edgeLengths: const {'e0': Length(30), 'e1': Length(3.5)},
        sheetId: 's1',
        floorIndex: 0,
        projectName: 'P',
        sheetName: 'GF',
        dateString: '2026-06-27',
        chrome: null,
      );
      expect(a, equals(b));
    });

    test('chrome adds the title block (sheet row) + the chrome marks', () {
      // A4 (CAD-OUTPUT-UX-REVIEW): the loose two-line top-left title is
      // replaced by the ISO-7200 title block; the exporter's own
      // sheet-name/date params feed the TITLE/DATE rows.
      final s = latin1.decode(planToPdf(
        net: net,
        sizing: sizing,
        edgeLengths: const {'e0': Length(30), 'e1': Length(3.5)},
        sheetId: 's1',
        floorIndex: 0,
        projectName: 'P',
        sheetName: 'GF',
        dateString: '2026-06-27',
        chrome: chrome,
      ));
      expect(s, contains('(2 dari 5) Tj')); // the SHEET row value (N-4)
      expect(s, contains('(M-101) Tj'));
      expect(s, contains('(P) Tj')); // PROJECT row
      expect(s, contains('(GF) Tj')); // TITLE row (from sheetName)
      expect(s, contains('(2026-06-27) Tj')); // DATE row (from dateString)
      expect(s, contains('(LEGENDA / LEGEND) Tj'));
      expect(s, contains('(N) Tj'));
    });
  });

  group('DXF chrome', () {
    test('null chrome is byte-identical', () {
      final a = networkToDxf(
          net: net, sizing: sizing, sheetId: 's1', floorIndex: 0);
      final b = networkToDxf(
          net: net, sizing: sizing, sheetId: 's1', floorIndex: 0, chrome: null);
      expect(a, equals(b));
    });

    test('chrome emits TEXT on the title/legend/scale/north layers', () {
      final dxf = networkToDxf(
        net: net,
        sizing: sizing,
        sheetId: 's1',
        floorIndex: 0,
        chrome: chrome,
      );
      // New chrome layers.
      expect(dxf, contains('title'));
      expect(dxf, contains('legend'));
      expect(dxf, contains('scale'));
      expect(dxf, contains('north'));
      // Chrome TEXT content.
      expect(dxf, contains('M-101'));
      expect(dxf, contains('Lembar 2 dari 5')); // Round N-4: bilingual
      expect(dxf, contains('Air bersih / Cold water'));
      expect(dxf, contains('SKALA  1 : 100'));
      // Still a valid skeleton.
      expect(dxf.trimRight(), endsWith('EOF'));
    });
  });

  group('electrical SLD PDF chrome', () {
    const profile = PuilProfile();
    const project = ElectricalProject(
      id: 'p1',
      name: 'Test',
      panels: [
        ElectricalPanel(
          id: 'MDP',
          name: 'MDP',
          circuits: [
            ElectricalCircuit(
              id: 'c1',
              name: 'Lighting',
              loadKind: LoadKind.lighting,
              isLighting: true,
              loadW: 1500,
              length: Length(18),
            ),
          ],
        ),
      ],
    );

    test('null chrome is byte-identical', () {
      final result = computeSystem(profile, project);
      final a = electricalSldToPdf(project: project, result: result);
      final b =
          electricalSldToPdf(project: project, result: result, chrome: null);
      expect(a, equals(b));
    });

    test('chrome stamps the revision block + sheet counter', () {
      final result = computeSystem(profile, project);
      final s = latin1.decode(electricalSldToPdf(
        project: project,
        result: result,
        chrome: const DrawingChrome(
          drawingNumber: 'E-201',
          revisionNumber: 'Rev. A',
          sheetIndex: 1,
          sheetTotal: 3,
        ),
      ));
      // N20: the SLD now stamps the SAME shared drawing_chrome tabular block the
      // plan exporters use — DWG NO / REV / SHEET as labelled rows (the SHEET
      // value cell is '1 of 3', not 'Sheet 1 of 3'), the diagram title as the
      // TITLE row. (A single-line is schematic — no north arrow.)
      expect(s, contains('E-201'));
      expect(s, contains('Rev. A'));
      expect(s, contains('(LEMBAR) Tj'));
      expect(s, contains('(1 dari 3) Tj')); // Round N-4: bilingual
      // The 14 pt TITLE wraps one word a line in the 130 pt cell (drafting-6).
      expect(s, contains('(ELECTRICAL) Tj'));
      expect(s, contains('(SINGLE-LINE) Tj'));
      expect(s, contains('(DIAGRAM) Tj'));
      expect(s.trimRight().endsWith('%%EOF'), isTrue);
    });
  });

  group('sheetDrawingNumber (N19)', () {
    test('a blank base derives the per-series/per-index code', () {
      // The exact bands the issued set uses (matching the sample harness).
      expect(
          sheetDrawingNumber(series: DrawingSeries.mechanicalPlan, index: 1),
          'M-101');
      expect(
          sheetDrawingNumber(series: DrawingSeries.mechanicalPlan, index: 2),
          'M-102');
      expect(sheetDrawingNumber(series: DrawingSeries.mechanicalRiser),
          'M-201');
      expect(sheetDrawingNumber(series: DrawingSeries.electricalDetail),
          'E-201');
      expect(sheetDrawingNumber(series: DrawingSeries.electricalOverview),
          'E-301');
      expect(sheetDrawingNumber(series: DrawingSeries.electricalRiser),
          'E-401');
      expect(sheetDrawingNumber(series: DrawingSeries.electricalPowerOneLine),
          'E-501');
    });

    test('every plan sheet gets a DISTINCT number (the N19 fix)', () {
      // Three plans on a blank base ⇒ three different numbers, never one number
      // on every sheet.
      final nums = [
        for (var i = 1; i <= 3; i++)
          sheetDrawingNumber(series: DrawingSeries.mechanicalPlan, index: i),
      ];
      expect(nums, ['M-101', 'M-102', 'M-103']);
      expect(nums.toSet().length, 3);
    });

    test('a non-empty base is a PREFIX, never one number on every sheet', () {
      // Round 13 (export-files-4) — the project-wide document number used to
      // be returned verbatim, so filling it collapsed the whole set onto ONE
      // number. It now prefixes the derived per-sheet code (trimmed).
      expect(
          sheetDrawingNumber(
              base: 'BRI-MEP-01', series: DrawingSeries.mechanicalPlan),
          'BRI-MEP-01-M-101');
      // Whitespace-only counts as blank ⇒ the bare derived code.
      expect(
          sheetDrawingNumber(base: '   ', series: DrawingSeries.electricalRiser),
          'E-401');
      expect(
          sheetDrawingNumber(
              base: '  E-9  ', series: DrawingSeries.electricalDetail),
          'E-9-E-201');
      // Property: for any base, every (series, index) pair stays distinct.
      final nums = <String>{
        for (final series in DrawingSeries.values)
          for (var i = 1; i <= 5; i++)
            sheetDrawingNumber(base: 'P-7', series: series, index: i),
      };
      // M-1xx/M-2xx and E-1xx..E-5xx — 7 bands × 5 indices, all unique.
      expect(nums.length, DrawingSeries.values.length * 5);
    });

    test('an index past the band is padded, never bleeding to the next band',
        () {
      expect(
          sheetDrawingNumber(series: DrawingSeries.mechanicalPlan, index: 12),
          'M-112');
      // Stays within the M-1xx discipline band even past 99.
      expect(
          sheetDrawingNumber(series: DrawingSeries.mechanicalPlan, index: 100),
          'M-1100');
      // A non-positive index clamps to 1 (defensive).
      expect(
          sheetDrawingNumber(series: DrawingSeries.mechanicalRiser, index: 0),
          'M-201');
    });
  });
}
