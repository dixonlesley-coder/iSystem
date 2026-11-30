// Consultant-draft round F (2026-11-28) — the reviewer fixes on the CAD-look
// work: the DXF title block holds the PDF-wrapped identity lines inside its
// cells, the full address prints (three lines, cut at a word), the cover
// register wraps a long address inside its rule, the equipment schedule's
// report title block carries the set-wide identity rows and revision table,
// the screened background is knocked out under annotations, and riser
// leaders stroke on the annotation pen in both formats.
import 'dart:convert';

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/electrical_dxf_export.dart';
import 'package:mechx_engine/report/electrical_pdf_export.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/report_blocks.dart';
import 'package:mechx_engine/report/report_pdf.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:test/test.dart';

const _address = 'Jl. Jenderal Sudirman Kav. 52-53, Senayan, Kebayoran Baru, '
    'Jakarta Selatan 12190';

const _identity = DrawingChrome(
  drawingNumber: 'M-101',
  drawingTitle: 'PLAN - Lantai 1',
  revisionNumber: 'A',
  sheetIndex: 1,
  sheetTotal: 4,
  drawnBy: 'AB',
  checkedBy: 'CD',
  approvedBy: 'EF',
  dateString: '2026-11-28',
  ownerName: 'PT Graha Nusantara Properti',
  consultantName: 'PT Rekayasa MEP Indonesia',
  projectAddress: _address,
  issueStatus: 'UNTUK TENDER',
  revisions: [
    ChromeRevision(rev: '0', date: '2026-10-15', description: 'Konsep desain MEP'),
    ChromeRevision(rev: 'A', date: '2026-11-20', description: 'Untuk tender'),
  ],
);

/// The DXF entities of [dxf] as group-code maps (first value per code).
List<Map<String, String>> _entities(String dxf) {
  final l = dxf.split('\n');
  final out = <Map<String, String>>[];
  Map<String, String>? cur;
  for (var i = 0; i + 1 < l.length; i += 2) {
    final code = l[i].trim(), v = l[i + 1];
    if (code == '0') {
      cur = {'0': v.trim()};
      out.add(cur);
    } else {
      cur?.putIfAbsent(code, () => v);
    }
  }
  return out;
}

void main() {
  test('plan DXF title block: no title-block / revision TEXT runs past the '
      'vertical rule to its right (showcase identity, plan unit)', () {
    final dxf = dxfPlanChrome(_identity,
        minX: 0,
        minY: 0,
        maxX: 60000,
        maxY: 40000,
        unitsPerPaperMm: 200,
        plotDenominator: 200,
        projectName: 'Kantor Contoh');
    final ents =
        _entities(dxf).where((e) => e['8']?.trim() == kDxfLayerFrame).toList();
    final verticals = [
      for (final e in ents)
        if (e['0'] == 'LINE' &&
            (double.parse(e['10']!) - double.parse(e['11']!)).abs() < 1e-6)
          (
            x: double.parse(e['10']!),
            y0: [double.parse(e['20']!), double.parse(e['21']!)]
                .reduce((a, b) => a < b ? a : b),
            y1: [double.parse(e['20']!), double.parse(e['21']!)]
                .reduce((a, b) => a > b ? a : b),
          ),
    ];
    var checked = 0;
    for (final e in ents.where((e) => e['0'] == 'TEXT')) {
      final x = double.parse(e['10']!), y = double.parse(e['20']!);
      final h = double.parse(e['40']!);
      final t = e['1']!.replaceAll('%%183', '·');
      final rules = [
        for (final v in verticals)
          if (v.x > x + 1e-6 && v.y0 - 1e-6 <= y && y <= v.y1 + 1e-6) v.x
      ];
      if (rules.isEmpty) continue;
      final right = rules.reduce((a, b) => a < b ? a : b);
      final end = x + helveticaTextWidth(t, h / kHelveticaCapHeightEm);
      expect(end, lessThanOrEqualTo(right + 1e-6), reason: '"$t"');
      checked++;
    }
    // Every identity line and revision cell was measured.
    expect(checked, greaterThan(20));
    // The full address prints (three lines), the same strings as the PDF.
    final lines = titleBlockValueLines('ADDRESS', _address);
    expect(lines.join(' '), _address);
    for (final l in lines) {
      expect(dxf, contains(l));
    }
  });

  test('the title-block label cell clears CONSULTANT with padding', () {
    expect(3 + helveticaTextWidth('CONSULTANT', kMinPlotLabelPt) + 3,
        lessThanOrEqualTo(kTitleBlockLabelCellW));
  });

  test('cover register: a long address wraps inside the register rule', () {
    final s = buildCoverSheet(
        projectName: 'Kantor Contoh',
        ownerName: 'PT Graha Nusantara Properti',
        consultantName: 'PT Rekayasa MEP Indonesia',
        projectAddress: _address,
        issueStatus: 'UNTUK TENDER',
        drawingNumber: 'G-001',
        revision: 'A',
        date: '2026-11-28',
        drawingCount: 30,
        preparedBy: 'AB');
    final regR = s.prims
        .whereType<SldLine>()
        .where((l) => l.x1 == l.x2)
        .map((l) => l.x1)
        .reduce((a, b) => a > b ? a : b);
    for (final l in s.prims.whereType<SldLabel>().where((l) => l.bold)) {
      if (l.y < 400) continue; // the hero lines above the register
      expect(l.x + helveticaTextWidth(l.text, l.size) * 1.08,
          lessThanOrEqualTo(regR), reason: l.text);
    }
  });

  test('M-601: the report title block prints the identity rows and the '
      'revision table', () {
    final pdf = latin1.decode(reportBlocksToPdf(
      const [RptParagraph('Pump P-01')],
      docTitle: 'Equipment Schedule',
      projectName: 'Kantor Contoh',
      sheetTitleBlock: ReportSheetTitleBlock(
        projectName: 'Kantor Contoh',
        title: 'JADWAL PERALATAN / EQUIPMENT SCHEDULE',
        drawingNumber: 'M-601',
        revision: 'A',
        scale: titleBlockScaleText(null, 'A4'),
        identity: _identity,
      ),
    ));
    // Round N-4 / N-4b — the report block prints its labels in the identity
    // chrome's language (bilingual: Indonesian, `ALAMAT`, `PEMILIK` ...).
    String label(String k) => titleBlockLabelText(k, _identity.language);
    for (final s in [
      label('ADDRESS'),
      ...titleBlockValueLines('ADDRESS', _address),
      label('OWNER'),
      'PT Graha Nusantara Properti',
      label('CONSULTANT'),
      'PT Rekayasa MEP Indonesia',
      label('STATUS'),
      'UNTUK TENDER',
      'NTS @ A4',
      'URAIAN',
      'Konsep desain MEP',
      'Untuk tender',
    ]) {
      expect(pdf, contains('($s) Tj'), reason: s);
    }
  });

  test('knockouts: a background segment is cut away under a box only', () {
    final box = <(double, double)>[(4, -1), (6, -1), (6, 1), (4, 1)];
    final parts = clipSegmentOutsideKnockouts(0, 0, 10, 0, [box]);
    expect(parts.length, 2);
    expect(parts[0].$3, closeTo(4, 1e-9));
    expect(parts[1].$1, closeTo(6, 1e-9));
    // A segment clear of every knockout comes back whole.
    expect(clipSegmentOutsideKnockouts(0, 5, 10, 5, [box]),
        [(0.0, 5.0, 10.0, 5.0)]);
    // A rotated (clockwise) quad clips the same.
    final cw = box.reversed.toList();
    expect(clipSegmentOutsideKnockouts(0, 0, 10, 0, [cw]).length, 2);
  });

  test('riser leaders: annotation pen in the PDF, annotation layer in the '
      'DXF, and the DXF states its layer pens', () {
    const sheet = SldSheet(
        prims: [
          SldLine(0, 0, 100, 0, weight: SldWeight.medium),
          SldLine(10, 10, 40, 30, annotation: true),
          SldCircle(45, 32, 4, annotation: true),
        ],
        minX: 0,
        minY: 0,
        maxX: 100,
        maxY: 40,
        legend: [],
        supplyNote: '');
    final pdf = latin1.decode(electricalSldSheetsToPdf(
        sheets: const [sheet], projectName: 'P'));
    // The annotation pen (0.18 mm = 0.51 pt), not a scaled weight band.
    expect(pdf, contains('0.30 0.30 0.30 RG 0.51 w'));
    final dxf = electricalSldToDxf(
        sheet: sheet, layers: SldDxfLayers.mechanical);
    final ents = _entities(dxf);
    final lead = ents.where((e) =>
        e['0'] == 'LINE' && e['10']?.trim() == '10.0' ||
        e['0'] == 'LINE' && e['10']?.trim() == '10');
    expect(lead, isNotEmpty);
    expect(lead.first['8']!.trim(), SldDxfLayers.mechanical.text);
    expect(dxf, contains('LINEWEIGHT ${SldDxfLayers.mechanical.text} = 0.18 mm'));
    expect(
        dxf, contains('LINEWEIGHT ${SldDxfLayers.mechanical.device} = 0.25 mm'));
  });

  test('detail sheets: one inline code per connected same-service chain; '
      'plans keep one per run', () {
    NetNode n(String id, double x) => NetNode(
        id: id, sheetId: 's', x: x, y: 0, floorIndex: 0, role: NodeRole.main);
    NetEdge e(String id, String a, String b, ServiceType s) =>
        NetEdge(id: id, fromId: a, toId: b, service: s, kind: EdgeKind.run);
    // Two chained CW runs and one separate drainage run, all long.
    final net = Network(nodes: [
      n('A', 0),
      n('B', 300),
      n('C', 600),
      n('D', 900),
      n('E', 1200),
    ], edges: [
      e('r1', 'A', 'B', ServiceType.coldWater),
      e('r2', 'B', 'C', ServiceType.coldWater),
      e('r3', 'D', 'E', ServiceType.drainage),
    ]);
    PlanAnnotations lay(bool chain) => layoutPlanAnnotations(
        net: net,
        sheetId: 's',
        floorIndex: 0,
        map: (x, y) => (x: x, y: y),
        unitsPerMm: 1 / 0.3528,
        edgeLabels: const {},
        inlineServiceCodes: true,
        inlineCodesOnePerChain: chain);
    final plan = lay(false).inlineCodes;
    final detail = lay(true).inlineCodes;
    expect(plan.where((c) => c.text == 'CW').map((c) => c.edgeId).toSet(),
        {'r1', 'r2'});
    expect(detail.where((c) => c.text == 'CW').length, 1);
    expect(detail.where((c) => c.text == 'D').length, 1);
  });
}
