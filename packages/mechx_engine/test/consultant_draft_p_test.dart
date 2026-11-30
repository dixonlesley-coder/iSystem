// Round P (2026-11-28) — typical installation details M-701 / E-701.
//
// The details are PRESENTATION only and number-free: dimension letters, a
// dimension table that reads 'SESUAI SPESIFIKASI' / 'PER SPECIFICATION'
// unless the engineer typed a value, and references to the plans for every
// solved figure. These tests hold:
//  * no digit on a page but a bubble number, the bare sheet number and the
//    LEMBAR counter (three languages);
//  * the WIDTH-governed fit — the PDF (under the worst-case title block) and
//    the DXF fit a page at the same scale (A3 plot width / 1500 = 0.7244 pt
//    per unit) and grow no label; nothing prints below 7 pt. The worst-case
//    block is 416.1 pt (bilingual), leaving 841.89 - 80 - 24 - (416.1 + 24)
//    = 297.8 pt; the 366-unit page needs 366 x 0.7244 = 265.1 pt;
//  * the layout — every primitive in its cell, no label over another label
//    or a stroke, leaders uncrossed, pages = ceil(n / 3), numbering
//    continuous;
//  * the pens — every line / circle on a `-DETL-` layer or an annotation;
//    fire details on `F-DETL-*`; no SldRect;
//  * the selection — each trigger, fire vs domestic pump, order / id
//    independence, always / never;
//  * the writers — the detail layers are declared with their pens, and a
//    sheet with no `-DETL-` layer writes the same bytes as before.
import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_dxf_export.dart';
import 'package:mechx_engine/report/electrical_pdf_export.dart';
import 'package:mechx_engine/report/general_notes.dart';
import 'package:mechx_engine/report/issued_sld_drawing.dart';
import 'package:mechx_engine/report/line_weights.dart';
import 'package:mechx_engine/report/sld_plot_fit.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/report/typical_details.dart';
import 'package:test/test.dart';

/// Every implemented detail of [sheet], in print order.
List<TypicalDetail> allOf(TypicalDetailSheet sheet) => [
      for (final d in TypicalDetail.values)
        if (d.sheet == sheet && kTypicalDetailDefs.containsKey(d)) d,
    ];

List<SldSheet> pagesOf(TypicalDetailSheet sheet, DrawingLanguage lang,
        {TypicalDetailOptions options = const TypicalDetailOptions(),
        List<TypicalDetail>? details}) =>
    buildTypicalDetailPages(
        details: details ?? allOf(sheet),
        options: options,
        bareSheetNumber:
            sheet == TypicalDetailSheet.mechanical ? 'M-701' : 'E-701',
        sheet: sheet,
        language: lang);

/// The worst-case document chrome: every identity row, a three-line
/// address, the longest (bilingual) title, four two-line revisions.
DrawingChrome worstChrome(DrawingLanguage lang) => DrawingChrome(
      drawingNumber: 'PRJ-2026-MEP-0001-M-701',
      revisionNumber: 'C',
      sheetIndex: 3,
      sheetTotal: 3,
      clientName: 'PT Klien Pembangunan Gedung Perkantoran Nusantara Raya',
      drawnBy: 'Insinyur Penggambar Utama',
      checkedBy: 'Insinyur Pemeriksa Senior',
      approvedBy: 'Kepala Insinyur Mekanikal',
      dateString: '2026-11-28',
      ownerName: 'PT Pemilik Gedung Perkantoran Nusantara Raya Tbk',
      consultantName: 'PT Konsultan Perencana Mekanikal Elektrikal Plumbing',
      projectAddress: 'Jalan Jenderal Sudirman Kavling 52-53, Senayan, '
          'Kebayoran Baru, Jakarta Selatan, DKI Jakarta 12190, Indonesia',
      issueStatus: 'UNTUK KONSTRUKSI',
      revisions: const [
        ChromeRevision(
            rev: '0',
            date: '2026-10-01',
            description: 'Konsep perencanaan untuk persetujuan pemilik'),
        ChromeRevision(
            rev: 'A',
            date: '2026-10-15',
            description: 'Penerbitan untuk tender kontraktor utama'),
        ChromeRevision(
            rev: 'B',
            date: '2026-11-01',
            description: 'Revisi sesuai komentar konsultan pengawas'),
        ChromeRevision(
            rev: 'C',
            date: '2026-11-20',
            description: 'Penerbitan untuk konstruksi seluruh lantai'),
      ],
      language: lang,
    );

// ── Geometry checks ────────────────────────────────────────────────────────

typedef Box = ({double l, double t, double r, double b});

Box labelBox(SldLabel l) => (
      l: l.x,
      t: l.y - kSldLabelAscent * l.size,
      r: l.x + helveticaTextWidth(l.text, l.size),
      b: l.y + kSldLabelDescent * l.size,
    );

bool boxesOverlap(Box a, Box b) =>
    a.l < b.r && b.l < a.r && a.t < b.b && b.t < a.b;

/// Does segment (x1,y1)-(x2,y2) enter box [b] (Liang-Barsky)?
bool segmentHitsBox(double x1, double y1, double x2, double y2, Box b) {
  final dx = x2 - x1, dy = y2 - y1;
  var u0 = 0.0, u1 = 1.0;
  bool clip(double p, double q) {
    if (p == 0) return q >= 0;
    final u = q / p;
    if (p < 0) {
      if (u > u1) return false;
      if (u > u0) u0 = u;
    } else {
      if (u < u0) return false;
      if (u < u1) u1 = u;
    }
    return true;
  }

  return clip(-dx, x1 - b.l) &&
      clip(dx, b.r - x1) &&
      clip(-dy, y1 - b.t) &&
      clip(dy, b.b - y1) &&
      u0 < u1;
}

/// Does circle ([cx],[cy],[r])'s outline pass through box [b]?
bool ringHitsBox(double cx, double cy, double r, Box b) {
  final nx = cx.clamp(b.l, b.r), ny = cy.clamp(b.t, b.b);
  final near = math.sqrt(math.pow(cx - nx, 2) + math.pow(cy - ny, 2));
  var far = 0.0;
  for (final (x, y) in [(b.l, b.t), (b.r, b.t), (b.l, b.b), (b.r, b.b)]) {
    far = math.max(far, math.sqrt(math.pow(cx - x, 2) + math.pow(cy - y, 2)));
  }
  return near <= r && r <= far;
}

bool segmentsCross(SldLine a, SldLine b) {
  double cross(
          double ax, double ay, double bx, double by, double cx, double cy) =>
      (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
  final d1 = cross(a.x1, a.y1, a.x2, a.y2, b.x1, b.y1);
  final d2 = cross(a.x1, a.y1, a.x2, a.y2, b.x2, b.y2);
  final d3 = cross(b.x1, b.y1, b.x2, b.y2, a.x1, a.y1);
  final d4 = cross(b.x1, b.y1, b.x2, b.y2, a.x2, a.y2);
  return d1 * d2 < -1e-9 && d3 * d4 < -1e-9;
}

/// The cell a page x falls in, or null (page heading).
int? cellOf(double x) {
  for (var k = 0; k < kTypicalDetailCellX.length; k++) {
    final x0 = kTypicalDetailCellX[k];
    if (x >= x0 - 1e-6 && x <= x0 + kTypicalDetailCellW + 1e-6) return k;
  }
  return null;
}

/// Layout defects of [page] (empty ⇒ clean).
List<String> layoutDefects(SldSheet page) {
  final out = <String>[];
  final labels = page.prims.whereType<SldLabel>().toList();
  final lines = page.prims.whereType<SldLine>().toList();
  final circles = page.prims.whereType<SldCircle>().toList();
  // Inside the page.
  for (final l in labels) {
    final b = labelBox(l);
    if (b.l < 0 || b.t < 0 || b.r > page.maxX || b.b > page.maxY) {
      out.add('label outside page: ${l.text}');
    }
  }
  // Cell content stays in its cell (the heading band is above every cell).
  bool inCell(double x, double y, int k) {
    final x0 = kTypicalDetailCellX[k];
    return x >= x0 - 1e-6 &&
        x <= x0 + kTypicalDetailCellW + 1e-6 &&
        y >= kTypicalDetailCellTop - 1e-6 &&
        y <= kTypicalDetailCellTop + kTypicalDetailCellH + 1e-6;
  }

  for (final l in lines) {
    final k = cellOf(l.x1);
    if (k == null || !inCell(l.x1, l.y1, k) || !inCell(l.x2, l.y2, k)) {
      out.add('line outside its cell: (${l.x1},${l.y1})-(${l.x2},${l.y2})');
    }
  }
  for (final c in circles) {
    final k = cellOf(c.cx);
    if (k == null ||
        !inCell(c.cx - c.r, c.cy - c.r, k) ||
        !inCell(c.cx + c.r, c.cy + c.r, k)) {
      out.add('circle outside its cell: (${c.cx},${c.cy})');
    }
  }
  for (final l in labels) {
    if (l.y < kTypicalDetailCellTop) continue; // heading band
    final b = labelBox(l);
    final k = cellOf(b.l);
    if (k == null || !inCell(b.l, b.t, k) || !inCell(b.r, b.b, k)) {
      out.add('label outside its cell: ${l.text}');
      continue;
    }
    // Clear of the cell edge.
    final x0 = kTypicalDetailCellX[k];
    if (b.l - x0 < 2 ||
        x0 + kTypicalDetailCellW - b.r < 2 ||
        b.t - kTypicalDetailCellTop < 2 ||
        kTypicalDetailCellTop + kTypicalDetailCellH - b.b < 2) {
      out.add('label on its cell edge: ${l.text}');
    }
  }
  // Labels clear of each other and of every stroke.
  for (var i = 0; i < labels.length; i++) {
    final a = labelBox(labels[i]);
    for (var j = i + 1; j < labels.length; j++) {
      if (boxesOverlap(a, labelBox(labels[j]))) {
        out.add('labels overlap: "${labels[i].text}" / "${labels[j].text}"');
      }
    }
    for (final l in lines) {
      if (segmentHitsBox(l.x1, l.y1, l.x2, l.y2, a)) {
        out.add('stroke through label "${labels[i].text}"');
        break;
      }
    }
    for (final c in circles) {
      if (ringHitsBox(c.cx, c.cy, c.r, a)) {
        out.add('circle through label "${labels[i].text}"');
        break;
      }
    }
  }
  // Leaders (annotation lines ending at the callout column) never cross.
  final leaders = [
    for (final l in lines)
      if (l.annotation &&
          cellOf(l.x2) != null &&
          (l.x2 - kTypicalDetailCellX[cellOf(l.x2)!] - kTypicalDetailLeaderX)
                  .abs() <
              1e-6)
        l,
  ];
  for (var i = 0; i < leaders.length; i++) {
    for (var j = i + 1; j < leaders.length; j++) {
      if (segmentsCross(leaders[i], leaders[j])) {
        out.add('leaders cross at (${leaders[i].x1},${leaders[i].y1}) / '
            '(${leaders[j].x1},${leaders[j].y1})');
      }
    }
  }
  return out;
}

Network netOf(List<NetNode> nodes, List<NetEdge> edges) =>
    Network(nodes: nodes, edges: edges);

NetNode node(String id, {NodeComponent? c, NodeRole role = NodeRole.main}) =>
    NetNode(
        id: id,
        sheetId: 's',
        x: 0,
        y: 0,
        floorIndex: 0,
        role: role,
        component: c);

NetEdge edge(String id, String a, String b, ServiceType s,
        {EdgeKind kind = EdgeKind.run}) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: kind);

void main() {
  group('P1 — model and sheets', () {
    test('two drawing series with distinct titles', () {
      expect(sheetDrawingNumber(series: DrawingSeries.mechanicalTypicalDetail),
          'M-701');
      expect(sheetDrawingNumber(series: DrawingSeries.electricalTypicalDetail),
          'E-701');
      expect(
          drawingSeriesTitle(DrawingSeries.mechanicalTypicalDetail),
          'DETAIL TIPIKAL PEMASANGAN MEKANIKAL / '
          'MECHANICAL TYPICAL INSTALLATION DETAILS');
      expect(
          drawingSeriesTitle(DrawingSeries.electricalTypicalDetail,
              language: DrawingLanguage.english),
          'ELECTRICAL TYPICAL INSTALLATION DETAILS');
    });

    test('tokens and letters parse; unknown tokens drop', () {
      for (final d in TypicalDetail.values) {
        expect(TypicalDetail.parse(d.storageName), d);
      }
      expect(TypicalDetail.parse('ductHanger'), isNull);
      expect(TypicalDetail.parse(null), isNull);
      expect(TypicalDetailMode.parse('never'), TypicalDetailMode.never);
      expect(TypicalDetailMode.parse('bogus'), TypicalDetailMode.auto);
      // Letters are unique per detail and single upper-case letters.
      for (final def in kTypicalDetailDefs.values) {
        final letters = [for (final dim in def.dimensions) dim.letter];
        expect(letters.toSet().length, letters.length, reason: '${def.id}');
        for (final l in letters) {
          expect(RegExp(r'^[A-Z]$').hasMatch(l), isTrue);
        }
      }
    });
  });

  group('P1 — pages', () {
    for (final sheet in TypicalDetailSheet.values) {
      if (allOf(sheet).isEmpty) continue;
      for (final lang in DrawingLanguage.values) {
        test('${sheet.name} ${lang.name}: no digit but bubbles and counter',
            () {
          final pages = pagesOf(sheet, lang);
          final n = allOf(sheet).length;
          final sheetNo =
              sheet == TypicalDetailSheet.mechanical ? 'M-701' : 'E-701';
          final allowed = {
            for (var i = 1; i <= n; i++) '$i',
            sheetNo,
            for (var p = 1; p <= pages.length; p++)
              DrawingStrings(lang).header(
                  DwgText.notesSheetOf, {'i': '$p', 'n': '${pages.length}'}),
          };
          for (final pg in pages) {
            for (final l in pg.prims.whereType<SldLabel>()) {
              // A referenced drawing (the equipment schedule M-601) is a
              // reference, not a figure.
              final text = l.text.replaceAll('M-601', '');
              if (RegExp(r'[0-9]').hasMatch(text)) {
                expect(allowed, contains(l.text));
              }
            }
          }
        });

        test('${sheet.name} ${lang.name}: layout clean, pages and numbers', () {
          final pages = pagesOf(sheet, lang);
          final n = allOf(sheet).length;
          expect(pages.length, (n / kTypicalDetailsPerPage).ceil());
          for (final pg in pages) {
            expect(layoutDefects(pg), isEmpty);
          }
          // Bubble numbers run 1..n across the pages.
          final numbers = [
            for (final pg in pages)
              for (final l in pg.prims.whereType<SldLabel>())
                if (RegExp(r'^[0-9]+$').hasMatch(l.text)) int.parse(l.text),
          ];
          expect(numbers, [for (var i = 1; i <= n; i++) i]);
        });
      }
    }

    test('a typed value prints as typed; the others read per specification',
        () {
      final pages = pagesOf(
          TypicalDetailSheet.mechanical, DrawingLanguage.bilingual,
          options: const TypicalDetailOptions(
              values: {'pipeHanger.S': 'max. 2,0 m', 'pipeHanger.Q': 'x'}));
      final texts = [
        for (final pg in pages)
          for (final l in pg.prims.whereType<SldLabel>()) l.text,
      ];
      expect(texts, contains('max. 2,0 m'));
      expect(texts, isNot(contains('x')));
      expect(
          texts.where((t) => t == 'SESUAI SPESIFIKASI').length,
          kTypicalDetailDefs.values
                  .where((d) => d.id.sheet == TypicalDetailSheet.mechanical)
                  .fold<int>(0, (s, d) => s + d.dimensions.length) -
              1);
      expect([
        for (final pg
            in pagesOf(TypicalDetailSheet.mechanical, DrawingLanguage.english))
          for (final l in pg.prims.whereType<SldLabel>()) l.text
      ], contains('PER SPECIFICATION'));
    });

    test('pens: every stroke on a detail layer or an annotation; no rect', () {
      for (final sheet in TypicalDetailSheet.values) {
        for (final pg in pagesOf(sheet, DrawingLanguage.bilingual)) {
          for (final p in pg.prims) {
            expect(p, isNot(isA<SldRect>()));
            if (p is SldLine) {
              expect(
                  p.annotation || sldDetailLayerPenMm(p.layer) != null, isTrue);
            }
            if (p is SldCircle) {
              expect(
                  p.annotation || sldDetailLayerPenMm(p.layer) != null, isTrue);
            }
          }
        }
      }
      // A detail's linework is on its own discipline's layers.
      for (final d in kTypicalDetailDefs.keys) {
        final art = buildTypicalDetailArt(d);
        for (final p in art.prims) {
          final layer = switch (p) {
            SldLine() => p.annotation ? null : p.layer,
            SldCircle() => p.annotation ? null : p.layer,
            _ => null,
          };
          if (layer != null) {
            expect(layer.startsWith('${d.discipline}-DETL-'), isTrue,
                reason: '$d $layer');
          }
        }
      }
      expect(sldDetailLayerPenMm('M-DETL-MAIN'), kLwMainMm);
      expect(sldDetailLayerPenMm('F-DETL-MEDM'), kLwBranchMm);
      expect(sldDetailLayerPenMm('E-DETL-FINE'), kLwConnectionMm);
      expect(sldDetailLayerPenMm('M-DETL-PATT'), kLwBackgroundMm);
      expect(sldDetailLayerPenMm('M-DETAIL'), isNull);
      expect(sldDetailLayerPenMm('CW'), isNull);
    });
  });

  group('P1 — width-governed fit', () {
    for (final sheet in TypicalDetailSheet.values) {
      if (allOf(sheet).isEmpty) continue;
      for (final lang in DrawingLanguage.values) {
        test('${sheet.name} ${lang.name}: PDF and DXF fit alike, no growth',
            () {
          final chrome = worstChrome(lang);
          final title = drawingSeriesTitle(sheet.series, language: lang);
          // The PDF's area above the worst-case title block (+ revision
          // table): the writer reserves the block height + 24 pt, and draws
          // inside a 40 pt margin and a 12 pt inset.
          final tb = pdfTitleBlock(chrome,
              pageW: 1190.55,
              pageH: 841.89,
              margin: 40,
              projectName: 'Gedung Perkantoran Nusantara Raya Tower A',
              scaleTextOverride:
                  titleBlockScaleText(null, kSchematicPaperLabel),
              titleTextOverride: title);
          final pdfAvailH = 841.89 - 2 * 40 - (tb.height + 24) - 2 * 12;
          // Width governs when the page's height at the width scale fits:
          // 366 x 0.7244 = 265.1 pt.
          expect(pdfAvailH,
              greaterThan(kTypicalDetailSheetH * kTypicalDetailScale),
              reason: 'title block ${tb.height} pt');
          for (final pg in pagesOf(sheet, lang)) {
            final pdf = fitSldSheetForPlot(pg,
                availW: kSldA3PlotAvailW, availH: pdfAvailH);
            final dxf = fitSldSheetForPlot(pg,
                availW: kSldA3PlotAvailW, availH: kSldA3PlotAvailH);
            expect(pdf.scale, closeTo(kTypicalDetailScale, 1e-9));
            expect(dxf.scale, closeTo(kTypicalDetailScale, 1e-9));
            expect(kTypicalDetailScale, closeTo(0.7244, 1e-4));
            // No label grown or moved, nothing below 7 pt.
            for (final fit in [pdf, dxf]) {
              final a = pg.prims.whereType<SldLabel>().toList();
              final b = fit.sheet.prims.whereType<SldLabel>().toList();
              expect(b.length, a.length);
              for (var i = 0; i < a.length; i++) {
                expect(b[i].size, a[i].size);
                expect(b[i].x, a[i].x);
                expect(b[i].y, a[i].y);
                expect(b[i].size * fit.scale,
                    greaterThanOrEqualTo(kMinPlotLabelPt));
              }
            }
            // And the writer's own single-page check agrees.
            expect(
                sldSinglePageMinLabelPt(pg,
                    chrome: chrome,
                    projectName: 'Gedung Perkantoran Nusantara Raya Tower A',
                    diagramTitle: title),
                closeTo(kTypicalDetailTextSize * kTypicalDetailScale, 1e-9));
          }
        });
      }
    }
  });

  group('P1 — selection', () {
    Set<TypicalDetail> rel(Network n, {bool el = false}) =>
        relevantTypicalDetails(n, hasElectrical: el);

    test('each trigger on / off', () {
      expect(rel(const Network()), isEmpty);
      expect(rel(const Network(), el: true), {TypicalDetail.panelEarthing});
      // A run of a piped service → hanger; a riser → sleeve.
      expect(
          rel(netOf([node('a'), node('b')],
              [edge('e', 'a', 'b', ServiceType.coldWater)])),
          {TypicalDetail.pipeHanger});
      expect(
          rel(netOf([
            node('a'),
            node('b')
          ], [
            edge('e', 'a', 'b', ServiceType.drainage, kind: EdgeKind.riser)
          ])),
          {TypicalDetail.sleeveFireStop});
      // An air run or riser alone → nothing.
      expect(
          rel(netOf([
            node('a'),
            node('b')
          ], [
            edge('e', 'a', 'b', ServiceType.duct),
            edge('f', 'a', 'b', ServiceType.exhaust, kind: EdgeKind.riser),
          ])),
          isEmpty);
      for (final (c, d) in [
        (NodeComponent.floorDrain, TypicalDetail.floorDrainTrap),
        (NodeComponent.roofTank, TypicalDetail.storageTank),
        (NodeComponent.groundTank, TypicalDetail.storageTank),
        (NodeComponent.hydrantBox, TypicalDetail.hydrantBox),
        (NodeComponent.hoseReel, TypicalDetail.hydrantBox),
        (NodeComponent.sprinklerHead, TypicalDetail.sprinklerHead),
        (NodeComponent.pump, TypicalDetail.pumpSet),
        (NodeComponent.boosterSet, TypicalDetail.pumpSet),
      ]) {
        expect(rel(netOf([node('n', c: c)], const [])), {d}, reason: '$c');
      }
      // Other components trigger nothing.
      expect(rel(netOf([node('n', c: NodeComponent.gateValve)], const [])),
          isEmpty);
    });

    test('a pump on a fire service is a fire pump, otherwise domestic', () {
      final fire = netOf([
        node('p', c: NodeComponent.pump),
        node('q'),
      ], [
        edge('e', 'p', 'q', ServiceType.fireHydrant),
      ]);
      expect(rel(fire), {TypicalDetail.firePumpSet, TypicalDetail.pipeHanger});
      final sprinkler = netOf([
        node('p', c: NodeComponent.boosterSet),
        node('q'),
      ], [
        edge('e', 'q', 'p', ServiceType.fireSprinkler, kind: EdgeKind.riser),
      ]);
      expect(rel(sprinkler),
          {TypicalDetail.firePumpSet, TypicalDetail.sleeveFireStop});
      final domestic = netOf([
        node('p', c: NodeComponent.pump),
        node('q'),
      ], [
        edge('e', 'p', 'q', ServiceType.coldWater),
      ]);
      expect(rel(domestic), {TypicalDetail.pumpSet, TypicalDetail.pipeHanger});
      // Both kinds in one model.
      final both = netOf([
        node('p1', c: NodeComponent.pump),
        node('p2', c: NodeComponent.pump),
        node('q'),
      ], [
        edge('e1', 'p1', 'q', ServiceType.coldWater),
        edge('e2', 'p2', 'q', ServiceType.fireHydrant),
      ]);
      expect(
          rel(both)
              .containsAll({TypicalDetail.pumpSet, TypicalDetail.firePumpSet}),
          isTrue);
    });

    test('shuffled lists and renamed ids give the same set', () {
      final nodes = [
        node('p1', c: NodeComponent.pump),
        node('p2', c: NodeComponent.pump),
        node('t', c: NodeComponent.roofTank),
        node('fd', c: NodeComponent.floorDrain),
        node('sp', c: NodeComponent.sprinklerHead),
        node('q'),
      ];
      final edges = [
        edge('e1', 'p1', 'q', ServiceType.coldWater),
        edge('e2', 'p2', 'sp', ServiceType.fireSprinkler),
        edge('e3', 'q', 't', ServiceType.coldWater, kind: EdgeKind.riser),
        edge('e4', 'fd', 'q', ServiceType.drainage),
      ];
      final want = rel(netOf(nodes, edges), el: true);
      final rnd = math.Random(7);
      for (var k = 0; k < 20; k++) {
        final ren = {
          for (final n in nodes) n.id: 'x${rnd.nextInt(1 << 30)}_${n.id}'
        };
        final n2 = [
          for (final n in nodes) node(ren[n.id]!, c: n.component),
        ]..shuffle(rnd);
        final e2 = [
          for (final e in edges)
            NetEdge(
                id: 'r${rnd.nextInt(1000)}${e.id}',
                fromId: ren[e.fromId]!,
                toId: ren[e.toId]!,
                service: e.service,
                kind: e.kind),
        ]..shuffle(rnd);
        expect(rel(netOf(n2, e2), el: true), want);
      }
    });

    test('always / never override the drawn content', () {
      final relevant = {TypicalDetail.pipeHanger};
      expect(
          issuedTypicalDetails(relevant, const TypicalDetailOptions(),
              TypicalDetailSheet.mechanical),
          [TypicalDetail.pipeHanger]);
      expect(
          issuedTypicalDetails(
              relevant,
              const TypicalDetailOptions(modes: {
                TypicalDetail.pipeHanger: TypicalDetailMode.never,
                TypicalDetail.sleeveFireStop: TypicalDetailMode.always,
              }),
              TypicalDetailSheet.mechanical),
          [TypicalDetail.sleeveFireStop]);
      // A mechanical detail never issues on the electrical drawing.
      expect(
          issuedTypicalDetails(
              relevant,
              const TypicalDetailOptions(modes: {
                TypicalDetail.sleeveFireStop: TypicalDetailMode.always,
              }),
              TypicalDetailSheet.electrical),
          isEmpty);
    });
  });

  group('P1 — writers', () {
    final pages =
        pagesOf(TypicalDetailSheet.mechanical, DrawingLanguage.bilingual);
    final dwg = IssuedSldDrawing(
        pages: pages,
        title: 'Typical',
        diagramTitle: drawingSeriesTitle(DrawingSeries.mechanicalTypicalDetail),
        chrome: const DrawingChrome(drawingNumber: 'M-701'),
        projectName: 'P',
        layers: SldDxfLayers.mechanical);

    test('the DXF declares the detail layers at their pens', () {
      final dxf = dwg.toDxf();
      for (final pen in DetailPen.values) {
        final name = detailLayerName('M', pen);
        expect(dxf,
            contains('LINEWEIGHT $name = ${pen.mm.toStringAsFixed(2)} mm'));
        expect(dxf, contains('\n2\n$name\n'));
      }
      // Detail circles are written on their layer.
      expect(RegExp(r'0\nCIRCLE\n8\nM-DETL-MAIN\n').hasMatch(dxf), isTrue);
    });

    test('the PDF strokes detail lines at the pen ladder', () {
      final pdf = String.fromCharCodes(dwg.toPdf());
      for (final pen in DetailPen.values) {
        expect(pdf, contains(pdfLineWidthOp(pen.mm)));
      }
    });

    test('a sheet with no detail layer writes the bytes it always wrote', () {
      // A sample covering every prim kind the existing sheets use; the
      // expected streams were the writers' output before round P (an
      // explicit non-detail layer and an unlayered circle unchanged).
      const sheet = SldSheet(
        prims: [
          SldLine(0, 0, 100, 0, weight: SldWeight.thick),
          SldLine(0, 10, 100, 10, layer: 'CW'),
          SldLine(0, 20, 100, 20, layer: 'E-BUS-X'),
          SldLine(0, 30, 100, 30, annotation: true),
          SldCircle(50, 50, 10),
          SldCircle(70, 50, 5, annotation: true),
          SldRect(10, 60, 20, 10),
          SldLabel(10, 90, 'ABC'),
        ],
        minX: 0,
        minY: 0,
        maxX: 100,
        maxY: 100,
        legend: [],
        supplyNote: '',
      );
      final dxf = electricalSldToDxf(sheet: sheet);
      expect(dxf, contains('LINEWEIGHT E-BUS-X = 0.35 mm'));
      expect(dxf, isNot(contains('DETL')));
      expect(RegExp(r'0\nCIRCLE\n8\nE-BREAKER\n').hasMatch(dxf), isTrue);
      final pdf = String.fromCharCodes(electricalSldToPdf(sheet: sheet));
      // The un-layered circle still strokes on the scaled weight band.
      expect(pdf, isNot(contains(pdfLineWidthOp(kLwMainMm))));
    });
  });

  group('P3 — stored choices', () {
    test('values: trimmed, collapsed, capped; unknown keys dropped', () {
      expect(normalizeTypicalDetailValue('  max  2,0   m '), 'max 2,0 m');
      expect(normalizeTypicalDetailValue('   '), isNull);
      expect(normalizeTypicalDetailValue(null), isNull);
      expect(normalizeTypicalDetailValue('x' * 60)!.length,
          kTypicalDetailValueMaxChars);
      expect(
          typicalDetailValuesFromJson({
            'pipeHanger.S': ' 2 m ',
            'pipeHanger.Q': 'unknown letter',
            'ductHanger.S': 'unknown detail',
            'panelEarthing.R': 3,
            'sleeveFireStop.A': '  ',
            'nodot': 'x',
          }),
          {'pipeHanger.S': '2 m'});
      expect(typicalDetailValuesFromJson(null), isEmpty);
      expect(typicalDetailValuesFromJson('bad'), isEmpty);
    });

    test('modes: only non-auto stored; unknown tokens dropped', () {
      final modes = {
        TypicalDetail.pumpSet: TypicalDetailMode.never,
        TypicalDetail.pipeHanger: TypicalDetailMode.auto,
        TypicalDetail.hydrantBox: TypicalDetailMode.always,
      };
      final json = typicalDetailModesToJson(modes);
      expect(json, {'pumpSet': 'never', 'hydrantBox': 'always'});
      expect(typicalDetailModesFromJson(json), {
        TypicalDetail.pumpSet: TypicalDetailMode.never,
        TypicalDetail.hydrantBox: TypicalDetailMode.always,
      });
      expect(
          typicalDetailModesFromJson(
              {'ductHanger': 'never', 'pumpSet': 'bogus', 3: 'never'}),
          isEmpty);
    });

    test('the longest values still fit every table in three languages', () {
      final long = 'W' * kTypicalDetailValueMaxChars;
      final values = {
        for (final def in kTypicalDetailDefs.values)
          for (final dim in def.dimensions)
            typicalDetailValueKey(def.id, dim.letter):
                normalizeTypicalDetailValue('$long $long')!,
      };
      for (final sheet in TypicalDetailSheet.values) {
        for (final lang in DrawingLanguage.values) {
          for (final pg in pagesOf(sheet, lang,
              options: TypicalDetailOptions(values: values))) {
            expect(layoutDefects(pg), isEmpty, reason: '$sheet $lang');
          }
        }
      }
    });
  });

  group('P6 — the G-004 cross-reference', () {
    test('no typical drawing: the notes are unchanged', () {
      List<String> flat(List<(GeneralNoteGroup, List<String>)> g) =>
          [for (final (k, notes) in g) ...[k.name, ...notes]];
      for (final lang in DrawingLanguage.values) {
        expect(
            flat(generalNoteGroups(
                disciplines: GeneralNoteGroup.values.toSet(), language: lang)),
            flat(generalNoteGroups(
                disciplines: GeneralNoteGroup.values.toSet(),
                language: lang,
                typicalDetailNumbers: const [])));
      }
    });

    test('an issued drawing adds one GENERAL note naming its numbers', () {
      final base = generalNoteGroups(disciplines: const {});
      final g = generalNoteGroups(
          disciplines: const {}, typicalDetailNumbers: const ['M-701', 'E-701']);
      expect(g.first.$1, GeneralNoteGroup.general);
      expect(g.first.$2.length, base.first.$2.length + 1);
      expect(g.first.$2.last, 'Detail tipikal pemasangan sesuai lembar '
          'M-701, E-701.');
      expect(
          generalNoteGroups(
                  disciplines: const {},
                  language: DrawingLanguage.english,
                  typicalDetailNumbers: const ['P-M-701'])
              .first
              .$2
              .last,
          'Typical installation details per sheet P-M-701.');
      // Hidden with the default notes.
      expect(
          generalNoteGroups(
              disciplines: const {},
              hideDefaults: true,
              typicalDetailNumbers: const ['M-701']),
          isEmpty);
      // Every discipline plus the note still prints on one G-004 page.
      for (final lang in DrawingLanguage.values) {
        expect(
            buildGeneralNotesPages(
                    groups: generalNoteGroups(
                        disciplines: GeneralNoteGroup.values.toSet(),
                        language: lang,
                        typicalDetailNumbers: const ['M-701', 'E-701']),
                    language: lang)
                .length,
            1,
            reason: '$lang');
      }
    });
  });
}
