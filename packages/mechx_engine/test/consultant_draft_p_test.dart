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
import 'dart:convert';
import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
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

import 'round_p_pre_writer_sample.dart';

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

/// The cell origins of a page built with the default title-block budget.
final cells = typicalDetailCellOrigins(kTypicalDetailTitleBlockBudgetPt);

/// The cell a page point falls in, or null (page heading).
int? cellOf(double x, double y) {
  for (var k = 0; k < cells.length; k++) {
    final c = cells[k];
    if (x >= c.x - 1e-6 &&
        x <= c.x + kTypicalDetailCellW + 1e-6 &&
        y >= c.y - 1e-6 &&
        y <= c.y + kTypicalDetailCellH + 1e-6) {
      return k;
    }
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
  bool inCell(double x, double y, int k) => cellOf(x, y) == k;
  for (final l in lines) {
    final k = cellOf(l.x1, l.y1);
    if (k == null || !inCell(l.x2, l.y2, k)) {
      out.add('line outside its cell: (${l.x1},${l.y1})-(${l.x2},${l.y2})');
    }
  }
  for (final c in circles) {
    final k = cellOf(c.cx, c.cy);
    if (k == null ||
        !inCell(c.cx - c.r, c.cy - c.r, k) ||
        !inCell(c.cx + c.r, c.cy + c.r, k)) {
      out.add('circle outside its cell: (${c.cx},${c.cy})');
    }
  }
  for (final l in labels) {
    if (l.y < kTypicalDetailCellTop) continue; // heading band
    final b = labelBox(l);
    final k = cellOf(b.l, b.t);
    if (k == null || !inCell(b.r, b.b, k)) {
      out.add('label outside its cell: ${l.text}');
      continue;
    }
    // Clear of the cell edge.
    final c = cells[k];
    if (b.l - c.x < 2 ||
        c.x + kTypicalDetailCellW - b.r < 2 ||
        b.t - c.y < 2 ||
        c.y + kTypicalDetailCellH - b.b < 2) {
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
  // Leaders never cross each other, and keep off the artwork.
  final leaders = leadersOf(page);
  for (var i = 0; i < leaders.length; i++) {
    for (var j = i + 1; j < leaders.length; j++) {
      if (segmentsCross(leaders[i], leaders[j])) {
        out.add('leaders cross at (${leaders[i].x1},${leaders[i].y1}) / '
            '(${leaders[j].x1},${leaders[j].y1})');
      }
    }
  }
  out.addAll(leaderArtDefects(page));
  return out;
}

/// The callout leaders of [page]: annotation lines ending at a cell's
/// callout column.
List<SldLine> leadersOf(SldSheet page) => [
      for (final l in page.prims.whereType<SldLine>())
        if (l.annotation &&
            cellOf(l.x2, l.y2) != null &&
            (l.x2 - cells[cellOf(l.x2, l.y2)!].x - kTypicalDetailLeaderX)
                    .abs() <
                1e-6)
          l,
    ];

double pointSegDist(
    double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1, dy = y2 - y1;
  final l2 = dx * dx + dy * dy;
  final t =
      l2 == 0 ? 0.0 : (((px - x1) * dx + (py - y1) * dy) / l2).clamp(0.0, 1.0);
  return math
      .sqrt(math.pow(px - x1 - t * dx, 2) + math.pow(py - y1 - t * dy, 2));
}

/// Round P fix — a leader keeps off the artwork it does not point at: it
/// crosses no subject (`-DETL-MAIN`) or structure (`-DETL-MEDM`) stroke or
/// circle and no dimension / extension line of the drawing, and runs along
/// none of them (closer than 1.5 units over 6 units); strokes within 2 units
/// of its own anchor are its element. A leader may leave an ENCLOSURE that
/// holds its anchor (a cabinet, a tank shell, a panel: four strokes of one
/// pen drawn as a closed box) through that box's outline. Fittings
/// (`-DETL-FINE`) and hatch may be crossed.
List<String> leaderArtDefects(SldSheet page) {
  final out = <String>[];
  final prims = page.prims;
  bool heavy(String? layer) =>
      layer != null &&
      (layer.endsWith(DetailPen.main.suffix) ||
          layer.endsWith(DetailPen.medium.suffix));
  final leaders = leadersOf(page);
  // The art box of each cell (cell-local 8..288 both ways).
  bool inArt(double x, double y) {
    final k = cellOf(x, y);
    if (k == null) return false;
    final c = cells[k];
    return x >= c.x + kTypicalDetailArtX - 1e-6 &&
        x <= c.x + kTypicalDetailArtX + kTypicalDetailArtSize + 1e-6 &&
        y >= c.y + kTypicalDetailArtY - 1e-6 &&
        y <= c.y + kTypicalDetailArtY + kTypicalDetailArtSize + 1e-6;
  }

  final strokes = <SldLine>[
    for (final p in prims)
      if (p is SldLine &&
          ((!p.annotation && heavy(p.layer)) ||
              (p.annotation &&
                  !leaders.contains(p) &&
                  inArt(p.x1, p.y1) &&
                  inArt(p.x2, p.y2))))
        p,
  ];
  // Closed boxes: four consecutive lines of one layer round a rectangle.
  final boxes = <(Box, List<SldLine>)>[];
  for (var i = 0; i + 3 < prims.length; i++) {
    final q = prims.sublist(i, i + 4);
    if (q.any((p) => p is! SldLine)) continue;
    final ls = q.cast<SldLine>();
    if (ls.any((l) => l.layer != ls.first.layer || l.annotation)) continue;
    final closes = [
      for (var k = 0; k < 4; k++)
        (ls[k].x2 - ls[(k + 1) % 4].x1).abs() < 1e-9 &&
            (ls[k].y2 - ls[(k + 1) % 4].y1).abs() < 1e-9,
    ].every((b) => b);
    if (!closes) continue;
    final xs = [for (final l in ls) l.x1], ys = [for (final l in ls) l.y1];
    boxes.add((
      (
        l: xs.reduce(math.min),
        t: ys.reduce(math.min),
        r: xs.reduce(math.max),
        b: ys.reduce(math.max)
      ),
      ls
    ));
  }
  for (final ld in leaders) {
    final ax = ld.x1, ay = ld.y1;
    final exempt = <SldLine>{
      for (final (b, ls) in boxes)
        if (ax > b.l && ax < b.r && ay > b.t && ay < b.b) ...ls,
    };
    for (final s in strokes) {
      if (exempt.contains(s)) continue;
      if (pointSegDist(ax, ay, s.x1, s.y1, s.x2, s.y2) < 2.0) continue;
      if (segmentsCross(ld, s)) {
        out.add('leader from ($ax,$ay) crosses ${s.layer ?? 'a dimension'} '
            '(${s.x1},${s.y1})-(${s.x2},${s.y2})');
        continue;
      }
      // Runs along it: 6 consecutive unit samples within 1.5 units.
      final len = math.sqrt(math.pow(ld.x2 - ax, 2) + math.pow(ld.y2 - ay, 2));
      var run = 0;
      for (var d = 4.0; d <= len; d += 1) {
        final t = d / len;
        final px = ax + t * (ld.x2 - ax), py = ay + t * (ld.y2 - ay);
        run = pointSegDist(px, py, s.x1, s.y1, s.x2, s.y2) < 1.5 ? run + 1 : 0;
        if (run >= 6) {
          out.add('leader from ($ax,$ay) runs along ${s.layer ?? 'a '
              'dimension'} (${s.x1},${s.y1})-(${s.x2},${s.y2})');
          break;
        }
      }
    }
    for (final c in prims.whereType<SldCircle>()) {
      if (c.annotation || !heavy(c.layer)) continue;
      final dc = math.sqrt(math.pow(c.cx - ax, 2) + math.pow(c.cy - ay, 2));
      if (dc < c.r + 2) continue; // its own element (on or inside it)
      if (pointSegDist(c.cx, c.cy, ld.x1, ld.y1, ld.x2, ld.y2) < c.r) {
        out.add('leader from ($ax,$ay) through the circle at '
            '(${c.cx},${c.cy})');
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
          expect(pages.length, (n / cells.length).ceil());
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
          // Round P fix — the page fills the whole frame in BOTH writers
          // (841.89 - 2 x 40 - 2 x 12 = 737.89 pt high); width governs:
          // 1018 x 0.7244 = 737.4 pt <= 737.89. The title block sits in the
          // frame's bottom-right corner, and the cells keep off it: the
          // worst-case block (+ revision table) is within the budget the
          // default layout reserves.
          expect(tb.height, lessThanOrEqualTo(kTypicalDetailTitleBlockBudgetPt),
              reason: 'title block ${tb.height} pt');
          expect(kTypicalDetailSheetH * kTypicalDetailScale,
              lessThanOrEqualTo(kSldA3PlotFullFrameH));
          expect(
              typicalDetailTitleBlockHeightPt(chrome,
                  projectName: 'Gedung Perkantoran Nusantara Raya Tower A',
                  title: title,
                  detailCount: 3),
              closeTo(tb.height, 1e-9));
          for (final pg in pagesOf(sheet, lang)) {
            expect(pg.fullFramePlot, isTrue);
            final pdf = fitSldSheetForPlot(pg,
                availW: kSldA3PlotAvailW, availH: kSldA3PlotFullFrameH);
            final dxf = fitSldSheetForPlot(pg,
                availW: kSldA3PlotAvailW, availH: kSldA3PlotFullFrameH);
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
      final pdf = electricalSldToPdf(sheet: sheet);
      // The un-layered circle still strokes on the scaled weight band.
      expect(String.fromCharCodes(pdf),
          isNot(contains(pdfLineWidthOp(kLwMainMm))));
      // Round P fix — and EVERY byte: the streams the writers produced
      // before round P (captured at 96715e4, base64 in
      // round_p_pre_writer_sample.dart).
      expect(dxf, utf8.decode(base64.decode(kRoundPPreWriterSampleDxf)));
      expect(pdf, base64.decode(kRoundPPreWriterSamplePdf));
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
      List<String> flat(List<(GeneralNoteGroup, List<String>)> g) => [
            for (final (k, notes) in g) ...[k.name, ...notes]
          ];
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
          disciplines: const {},
          typicalDetailNumbers: const ['M-701', 'E-701']);
      expect(g.first.$1, GeneralNoteGroup.general);
      expect(g.first.$2.length, base.first.$2.length + 1);
      expect(
          g.first.$2.last,
          'Detail tipikal pemasangan sesuai lembar '
          'M-701, E-701.');
      expect(
          generalNoteGroups(
              disciplines: const {},
              language: DrawingLanguage.english,
              typicalDetailNumbers: const ['P-M-701']).first.$2.last,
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

  group('Round P fix — review findings', () {
    test('the page fills the frame: cells beside the title block', () {
      // Block left edge (1086.55 + 12 - 190) / 0.72437 = 1254.3 units; its
      // top (737.89 + 12 - h) / 0.72437 units, less a 12 pt (16.6 unit)
      // gap. The right column (x 760..1480) is used only above it.
      // h = 420 (the budget): top 438.9 -> rows ending 356 (yes), 666 (no)
      //   -> 3 left + 1 right = 4 cells;
      // h = 182.3 (a plain block): top 767.1 -> 356, 666 yes, 976 no -> 5;
      // h = 0 (no chrome): top 1018.6 -> all six.
      expect(typicalDetailCellOrigins(420).length, 4);
      expect(typicalDetailCellOrigins(182.3).length, 5);
      expect(typicalDetailCellOrigins(0).length, 6);
      // Reading order: row by row, left then right.
      expect(typicalDetailCellOrigins(182.3), [
        (x: 20.0, y: 56.0),
        (x: 760.0, y: 56.0),
        (x: 20.0, y: 366.0),
        (x: 760.0, y: 366.0),
        (x: 20.0, y: 676.0),
      ]);
      // Seven mechanical details on two pages under a plain block (5 + 2),
      // the heading at the frame's top on each.
      final pages = buildTypicalDetailPages(
          details: allOf(TypicalDetailSheet.mechanical),
          bareSheetNumber: 'M-701',
          sheet: TypicalDetailSheet.mechanical,
          titleBlockHeightPt: 182.3);
      expect(pages, hasLength(2));
      for (final pg in pages) {
        expect(pg.fullFramePlot, isTrue);
        expect(pg.maxY, kTypicalDetailSheetH);
        final heading = pg.prims.whereType<SldLabel>().first;
        expect(heading.y, 30);
      }
    });

    test('the PDF anchors a full-frame page at the frame corner', () {
      // A page's heading prints at its drawing position from the frame's
      // top-left corner + 12 pt inset: x = 52 + 20 x 0.72437 = 66.49,
      // y = 841.89 - 52 - 30 x 0.72437 = 768.16 (PDF y-up).
      final pg = buildTypicalDetailPages(
              details: [TypicalDetail.pipeHanger],
              bareSheetNumber: 'M-701',
              sheet: TypicalDetailSheet.mechanical,
              language: DrawingLanguage.english)
          .single;
      final pdf = String.fromCharCodes(electricalSldToPdf(sheet: pg));
      const x = 52 + 20 * kTypicalDetailScale;
      const y = 841.89 - 52 - 30 * kTypicalDetailScale;
      expect(
          pdf,
          contains('${x.toStringAsFixed(2)} ${y.toStringAsFixed(2)} Td'
              ' (MECHANICAL TYPICAL INSTALLATION DETAILS)'));
    });

    test('a value typed past the cap is capped, never a crash', () {
      final raw = 'W' * 200;
      final o = TypicalDetailOptions(values: {'panelEarthing.H': raw});
      expect(o.valueOf(TypicalDetail.panelEarthing, 'H'),
          'W' * kTypicalDetailValueMaxChars);
      for (final lang in DrawingLanguage.values) {
        final pages = buildTypicalDetailPages(
            details: [TypicalDetail.panelEarthing],
            options: o,
            bareSheetNumber: 'E-701',
            sheet: TypicalDetailSheet.electrical,
            language: lang);
        expect(layoutDefects(pages.single), isEmpty);
      }
    });

    test('the SLD DXF wraps a long title inside its title box', () {
      // The box is 360 wide; the title prints at cap height 12 (em
      // 12 / 0.718 = 16.71) wrapped to 360 - 16 = 344.
      final pg =
          pagesOf(TypicalDetailSheet.mechanical, DrawingLanguage.bilingual)
              .first;
      final title = drawingSeriesTitle(DrawingSeries.mechanicalTypicalDetail,
          language: DrawingLanguage.bilingual);
      final dxf = electricalSldToDxf(
          sheet: pg, diagramTitle: title, layers: SldDxfLayers.mechanical);
      final lines = wrapTitleLines(title, 344,
              maxSize: 12 / kHelveticaCapHeightEm,
              minSize: 12 / kHelveticaCapHeightEm)
          .lines;
      expect(lines.length, greaterThan(1));
      for (final l in lines) {
        expect(helveticaTextWidth(l, 12 / kHelveticaCapHeightEm),
            lessThanOrEqualTo(344));
        expect(dxf, contains('\n1\n$l\n'));
      }
      // The unwrapped title prints once: the page's own heading (M-TEXT),
      // no longer also across the title box (M-FRAME).
      expect('\n1\n$title\n'.allMatches(dxf).length, 1);
    });

    test('the register reads by discipline; one sheet height per register', () {
      DrawingListEntry e(String n) =>
          DrawingListEntry(number: n, title: n, revision: 'A', date: '');
      final order = registerByDiscipline([
        e('X-G-001'),
        e('X-M-101'),
        e('X-M-501'),
        e('X-E-101'),
        e('X-M-201'),
        e('X-E-201'),
        e('X-M-601'),
        e('X-M-701'),
        e('X-E-601'),
        e('X-E-701'),
      ]);
      expect([
        for (final d in order) d.number
      ], [
        'X-G-001',
        'X-M-101',
        'X-M-501',
        'X-M-201',
        'X-M-601',
        'X-M-701',
        'X-E-101',
        'X-E-201',
        'X-E-601',
        'X-E-701',
      ]);
      // 30 one-line rows: 24 on page 1, then 6 (>= the 5 carried); both
      // pages drawn on the same sheet height, so one text size.
      final sheets =
          buildDrawingListSheets([for (var i = 1; i <= 30; i++) e('M-$i')]);
      expect(sheets, hasLength(2));
      expect(sheets[1].maxY, sheets[0].maxY);
    });

    test('a G-004 heading wraps to its column', () {
      // 'AIR KOTOR, AIR BEKAS & AIR HUJAN / DRAINAGE & RAINWATER' measures
      // 435.7 units at 14: wider than the 420-unit column.
      const h = 'AIR KOTOR, AIR BEKAS & AIR HUJAN / DRAINAGE & RAINWATER';
      final lines = generalNoteHeadingLines(h);
      expect(lines.length, 2);
      for (final l in lines) {
        expect(
            helveticaTextWidth(l, 14), lessThanOrEqualTo(kGeneralNoteColumnW));
      }
    });
  });
}
