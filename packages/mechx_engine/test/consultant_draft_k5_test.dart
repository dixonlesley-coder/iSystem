// Consultant-draft round K (2026-11-28), stage K-5 — the detail sheets
// (M-5nn) inherit the plan's grid: each window shows the axes that cross it
// (a chain line clipped to the frame, the bubble just inside it) and, with
// setting-out on, its labelled risers / plant / main runs are dimensioned to
// the window's own axes.
//
// Every figure is the SOURCE sheet's pixel offset × its calibration (golden
// rule 3), never a length measured on the enlarged drawing — so a plan and
// its detail print the identical figure. The expected values are derived in
// the comments.
import 'dart:convert';

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart' show kDxfLayerDims;
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:mechx_engine/report/plan_detail_sheet.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:test/test.dart';

/// Output units (points) per paper millimetre.
const double _u = 1 / kPlanPaperMmPerPt;

NetNode _n(String id, double x, double y, {int floor = 0}) => NetNode(
    id: id, sheetId: floor == 0 ? 's' : 's$floor', x: x, y: y, floorIndex: floor);

/// A cold-water riser at ([x], [y]) on floor 0 rising to floor 1.
Network _risers(List<(String, double, double)> at) => Network(nodes: [
      for (final (id, x, y) in at) ...[
        _n(id, x, y),
        _n('${id}u', x, y, floor: 1),
      ],
    ], edges: [
      for (final (id, _, _) in at)
        NetEdge(
            id: '${id}r',
            fromId: id,
            toId: '${id}u',
            service: ServiceType.coldWater,
            kind: EdgeKind.riser),
    ]);

PlanDetailCallout _callout(String letter, double x0, double y0, double x1,
        double y1) =>
    PlanDetailCallout(
        letter: letter,
        rectPx: (minX: x0, minY: y0, maxX: x1, maxY: y1),
        sheetRef: 'M-501');

final _area =
    planDetailDrawingAreaMm(projectName: 'P', sheetName: 'S', dateString: 'x');

PlanDetailSheetPlot _plot(Network net, List<PlanDetailCallout> details,
        {ReferenceGrid? grid, double mpp = 0.02}) =>
    planDetailSheetPlot(
        net: net,
        sizing: const {},
        edgeLengths: const {},
        sheetId: 's',
        floorIndex: 0,
        metersPerPixel: mpp,
        details: details,
        areaMm: _area,
        grid: grid);

/// The detail sheet's annotation layout, as both writers call it: one
/// synthetic pixel is one paper mm, laid out in points, y flipped.
PlanAnnotations _lay(PlanDetailSheetPlot plot, {bool settingOut = true}) =>
    layoutPlanAnnotations(
      net: plot.net,
      sheetId: 's',
      floorIndex: 0,
      map: (x, y) => (x: x * _u, y: -y * _u),
      unitsPerMm: _u,
      edgeLabels: const {},
      metersPerPixel: 0.001,
      occupied: [
        for (final o in plot.occupiedMm)
          (
            minX: o.minX * _u,
            minY: -o.maxY * _u,
            maxX: o.maxX * _u,
            maxY: -o.minY * _u
          ),
      ],
      extraMarks: plot.marks,
      unlabelledIds: plot.unlabelledIds,
      optionalLabelIds: plot.optionalLabelIds,
      settingOut: settingOut,
      gridWindows: plot.gridWindows,
    );

List<Map<String, String>> _dxfEntities(String dxf) {
  final lines = dxf.split('\n').map((l) => l.trim()).toList();
  final i0 = lines.indexOf('ENTITIES');
  final out = <Map<String, String>>[];
  Map<String, String>? cur;
  for (var i = i0 + 1; i + 1 < lines.length; i += 2) {
    final code = lines[i], value = lines[i + 1];
    if (code == '0') {
      if (value == 'ENDSEC') break;
      cur = {'0': value};
      out.add(cur);
    } else {
      cur?[code] = value;
    }
  }
  return out;
}

// The fixture: 0.02 m/px (one px is 20 mm). A callout (100,100)–(300,250)
// px (4.0 m × 3.0 m). Column A at x = 100, column B at x = 220, row 1 at
// y = 140. A lone riser R at (170, 200):
//   to column B: |170 − 220| = 50 px × 20 mm = 1000  (A is 70 px away)
//   to row 1:    |200 − 140| = 60 px × 20 mm = 1200
const _grid = ReferenceGrid(
    columns: [GridAxis('A', 100), GridAxis('B', 220)],
    rows: [GridAxis('1', 140)]);
final _detail = _callout('A', 100, 100, 300, 250);

void main() {
  group('round K-5 — a detail window shows the axes that cross it', () {
    test('each crossing axis is a window axis, paired with its source', () {
      final plot = _plot(_risers([('R', 170, 200)]), [_detail], grid: _grid);
      final w = plot.gridWindows.single;
      final d = plot.details.single;
      expect([for (final a in w.grid.columns) a.label], ['A', 'B']);
      expect([for (final a in w.grid.rows) a.label], ['1']);
      // The source axes are the plan's own, in the same order.
      expect([for (final a in w.sourceGrid.columns) a.position], [100, 220]);
      expect(w.sourceGrid.rows.single.position, 140);
      // The layout position is the window's own map: paper mm per sheet px
      // k = 0.02 × 1000 / n, about the frame / clip origin.
      final k = 0.02 * 1000 / d.scaleDenominator;
      for (var i = 0; i < 2; i++) {
        expect(
            w.grid.columns[i].position,
            closeTo(
                d.frameMm.minX +
                    (w.sourceGrid.columns[i].position - d.clipPx.minX) * k,
                1e-9));
      }
      expect(w.grid.rows.single.position,
          closeTo(d.frameMm.minY + (140 - d.clipPx.minY) * k, 1e-9));
      // Every node the window draws has its source position.
      expect(w.sourcePx['R'], (x: 170.0, y: 200.0));
      expect(w.sourceMetersPerPixel, 0.02);
    });

    test('the line is clipped to the frame and ends at its inside bubble', () {
      final plot = _plot(_risers([('R', 170, 200)]), [_detail], grid: _grid);
      final ann = _lay(plot);
      final f = plot.details.single.frameMm;
      // The frame in output points (y up).
      final top = -f.minY * _u, bottom = -f.maxY * _u;
      final left = f.minX * _u, right = f.maxX * _u;
      const r = 9.0; // one- and two-character labels: the 9 pt bubble
      const gap = 2.0; // kPlanGridBubbleGapMm = 2 pt
      expect(ann.grid, hasLength(3));
      for (final g in ann.grid) {
        expect(g.bubbleR, closeTo(r, 1e-9));
        if (g.isColumn) {
          // Bubble centred on the axis, gap + r inside the top edge; the
          // line runs from the bubble's lower edge to the bottom edge.
          expect(g.bubbleY, closeTo(top - gap - r, 1e-9));
          expect(g.line.x1, closeTo(g.bubbleX, 1e-9));
          expect(g.line.y1, closeTo(top - gap - 2 * r, 1e-9));
          expect(g.line.y2, closeTo(bottom, 1e-9));
        } else {
          expect(g.bubbleX, closeTo(left + gap + r, 1e-9));
          expect(g.line.y1, closeTo(g.bubbleY, 1e-9));
          expect(g.line.x1, closeTo(left + gap + 2 * r, 1e-9));
          expect(g.line.x2, closeTo(right, 1e-9));
        }
        // Whole inside the frame.
        expect(g.bubbleX - r, greaterThanOrEqualTo(left));
        expect(g.bubbleX + r, lessThanOrEqualTo(right));
        expect(g.bubbleY + r, lessThanOrEqualTo(top));
        expect(g.bubbleY - r, greaterThanOrEqualTo(bottom));
      }
    });

    test('an axis whose bubble would not fit inside the frame is not shown',
        () {
      final plot = _plot(_risers([('R', 170, 200)]), [_detail], grid: _grid);
      final d = plot.details.single;
      final k = 0.02 * 1000 / d.scaleDenominator;
      // An axis 1 paper mm inside the frame's left edge: its bubble (9 pt
      // radius + 2 pt gap = 3.88 mm each side) would cross the frame.
      final near = d.clipPx.minX + 1 / k;
      final w = _plot(_risers([('R', 170, 200)]), [_detail],
              grid: ReferenceGrid(columns: [
                GridAxis('X', near),
                const GridAxis('B', 220),
                GridAxis('Z', d.clipPx.maxX + 5), // outside the window
              ]))
          .gridWindows
          .single;
      expect([for (final a in w.grid.columns) a.label], ['B']);
    });

    test('a bubble moves to the far edge when the near one is taken', () {
      // A riser straight under column B's top bubble: the frame's view is
      // centred on the box, so a riser on the axis near the top edge of the
      // view sits where the bubble would.
      final probe = _plot(_risers([('R', 170, 200)]), [_detail], grid: _grid);
      final d = probe.details.single;
      final k = 0.02 * 1000 / d.scaleDenominator;
      // 4 paper mm below the view's top edge, on column B.
      final y = d.clipPx.minY + 4 / k;
      final plot = _plot(
          _risers([('R', 170, 200), ('T', 220, y)]), [_detail],
          grid: _grid);
      final frame = plot.details.single.frameMm;
      final ann = _lay(plot);
      final b = ann.grid.firstWhere((g) => g.label == 'B');
      final a = ann.grid.firstWhere((g) => g.label == 'A');
      // B's bubble is inside the BOTTOM edge; A keeps the top.
      expect(b.bubbleY, closeTo(-frame.maxY * _u + 2 + 9, 1e-6));
      expect(a.bubbleY, closeTo(-frame.minY * _u - 2 - 9, 1e-6));
      // Its line then runs from the top edge down to the bubble.
      expect(b.line.y1, closeTo(-frame.minY * _u, 1e-6));
      expect(b.line.y2, closeTo(b.bubbleY + 9, 1e-6));
    });

    test('no grid ⇒ no window, no mark, and the signature is unchanged', () {
      final net = _risers([('R', 170, 200)]);
      final bare = _plot(net, [_detail]);
      expect(bare.gridWindows, isEmpty);
      expect(_lay(bare).grid, isEmpty);
      expect(planDetailContentSignature(bare), isNot(contains('#G')));
      // A grid none of whose axes crosses the window adds nothing either.
      final far = _plot(net, [_detail],
          grid: const ReferenceGrid(columns: [GridAxis('Q', 5000)]));
      expect(far.gridWindows.single.hasAxes, isFalse);
      expect(_lay(far).grid, isEmpty);
      expect(_lay(far).ties, isEmpty);
      expect(planDetailContentSignature(far), planDetailContentSignature(bare));
    });
  });

  group('round K-5 — dimensions on the detail', () {
    test('a labelled riser is dimensioned to the window axes: 1000 and 1200',
        () {
      final plot = _plot(_risers([('R', 170, 200)]), [_detail], grid: _grid);
      final ann = _lay(plot);
      final byAngle = {for (final t in ann.ties) t.angleDeg: t};
      // Column B, 50 px × 0.02 m/px = 1.000 m: a horizontal dimension.
      expect(byAngle[0]!.text, '1000');
      expect(byAngle[0]!.anchorId, 'R');
      expect(byAngle[0]!.kind, PlanDimKind.riser);
      // Row 1, 60 px × 0.02 m/px = 1.200 m: a vertical one, read at 90°.
      expect(byAngle[90]!.text, '1200');
      expect(ann.ties, hasLength(2));
      expect(ann.settingOutSkipped, 0);
    });

    test('without setting-out the window shows its grid but no dimension',
        () {
      final plot = _plot(_risers([('R', 170, 200)]), [_detail], grid: _grid);
      final ann = _lay(plot, settingOut: false);
      expect(ann.grid, hasLength(3));
      expect(ann.ties, isEmpty);
    });

    test('the riser is dimensioned on the detail and not on the plan', () {
      final net = _risers([('R', 170, 200)]);
      PlanAnnotations plan(List<PlanDetailCallout> details) =>
          layoutPlanAnnotations(
            net: net,
            sheetId: 's',
            floorIndex: 0,
            map: (x, y) => (x: x, y: -y),
            unitsPerMm: _u,
            edgeLabels: const {},
            grid: _grid,
            gridExtentPx: (minX: 0.0, minY: 0.0, maxX: 600.0, maxY: 500.0),
            metersPerPixel: 0.02,
            details: details,
            settingOut: true,
          );
      // With no detail the plan dimensions it; boxed, the plan leaves it to
      // the detail — which prints the SAME figures.
      final alone = {for (final t in plan(const []).ties) t.angleDeg: t.text};
      expect(alone, {0.0: '1000', 90.0: '1200'});
      expect(plan([_detail]).ties, isEmpty);
      final onDetail = {
        for (final t in _lay(_plot(net, [_detail], grid: _grid)).ties)
          t.angleDeg: t.text
      };
      expect(onDetail, alone);
    });

    test('the figure is the source offset × the calibration, not a length '
        'read back off the enlarged drawing', () {
      // 0.0125 m/px (one px is 12.5 mm); column B at x = 220 px; the riser
      // 42.04 px to its left, at x = 177.96:
      //   42.04 px × 12.5 mm/px = 525.5 mm — on the rounding step.
      // In binary 220 − 177.96 is a hair over 42.04, so the plan prints 526.
      // Read back through the detail's map (paper mm × the scale) the same
      // offset comes out a hair under and would print 525.
      const mpp = 0.0125;
      const rx = 177.96;
      const grid = ReferenceGrid(
          columns: [GridAxis('B', 220)], rows: [GridAxis('1', 140)]);
      final net = _risers([('R', rx, 200)]);
      final truth = formatTieOffsetMm((rx - 220).abs(), mpp);
      expect(truth, '526');
      final plot = _plot(net, [_detail], grid: grid, mpp: mpp);
      final w = plot.gridWindows.single;
      final n = plot.details.single.scaleDenominator;
      final naive = formatTieOffsetMm(
          (plot.net.nodeById('R')!.x - w.grid.columns.single.position).abs(),
          0.001 * n);
      expect(naive, '525', reason: 'the premise: the round trip differs');
      final t = _lay(plot).ties.firstWhere((t) => t.angleDeg == 0);
      expect(t.text, '526');
      // And it is what the plan prints for the same riser.
      final plan = layoutPlanAnnotations(
        net: net,
        sheetId: 's',
        floorIndex: 0,
        map: (x, y) => (x: x, y: -y),
        unitsPerMm: _u,
        edgeLabels: const {},
        grid: grid,
        gridExtentPx: (minX: 0.0, minY: 0.0, maxX: 600.0, maxY: 500.0),
        metersPerPixel: mpp,
        settingOut: true,
      );
      expect(plan.ties.firstWhere((t) => t.angleDeg == 0).text, '526');
    });

    test('no axis of a family crosses the window ⇒ no dimension of it', () {
      final plot = _plot(_risers([('R', 170, 200)]), [_detail],
          grid: const ReferenceGrid(columns: [GridAxis('B', 220)]));
      final ann = _lay(plot);
      expect([for (final t in ann.ties) (t.text, t.angleDeg)], [('1000', 0.0)]);
    });

    test('an element the window does not label is not dimensioned', () {
      // A second riser T inside the window's VIEW but outside the callout
      // box: on a window coarser than 1 : 10 it is an optional margin
      // element (labelled on the plan), so it carries no dimension here.
      final probe = _plot(_risers([('R', 170, 200)]), [_detail], grid: _grid);
      final d = probe.details.single;
      expect(d.scaleDenominator, greaterThan(kPlanDetailLabelAllScale));
      final tx = (d.clipPx.minX + 100) / 2; // between the view edge and the box
      final plot =
          _plot(_risers([('R', 170, 200), ('T', tx, 200)]), [_detail], grid: _grid);
      expect(plot.optionalLabelIds, contains('T'));
      final ann = _lay(plot);
      expect({for (final t in ann.ties) t.anchorId}, {'R'});
    });

    test('the cap is per SHEET: three windows share the 24', () {
      // Three callouts in a row, each with 12 isolated risers (well over
      // 8 paper mm apart at any detail scale): 36 risers × 2 directions = 72
      // candidates, and the sheet prints at most 24 figures.
      final at = <(String, double, double)>[];
      final details = <PlanDetailCallout>[];
      const grid = ReferenceGrid(columns: [
        GridAxis('A', 150),
        GridAxis('B', 650),
        GridAxis('C', 1150),
      ], rows: [
        GridAxis('1', 160)
      ]);
      for (var w = 0; w < 3; w++) {
        final x0 = 100.0 + 500 * w;
        details.add(_callout(planDetailLetter(w), x0, 100, x0 + 300, 400));
        for (var i = 0; i < 12; i++) {
          at.add(('w${w}r$i', x0 + 80 + 60 * (i % 4), 200 + 70.0 * (i ~/ 4)));
        }
      }
      final plot = _plot(_risers(at), details, grid: grid);
      expect(plot.gridWindows, hasLength(3));
      expect(plot.gridWindows.every((w) => w.hasAxes), isTrue);
      final ann = _lay(plot);
      expect(ann.ties.length, lessThanOrEqualTo(kPlanSettingOutMaxDims));
      expect(ann.ties, isNotEmpty);
      // Risers come before anything else, window by window: the first
      // window's risers are served before the third's.
      final first = ann.ties.where((t) => t.anchorId.startsWith('w0')).length;
      final last = ann.ties.where((t) => t.anchorId.startsWith('w2')).length;
      expect(first, greaterThanOrEqualTo(last));
      // Every figure is an integer of millimetres.
      for (final t in ann.ties) {
        expect(t.text, matches(RegExp(r'^\d+$')));
      }
    });
  });

  group('round K-5 — typical floors', () {
    PlanDetailSheetPlot floor(ReferenceGrid g) =>
        _plot(_risers([('R', 170, 200)]), [_detail], grid: g);

    test('a copied grid keeps one signature; a shifted grid splits it', () {
      final a = planDetailContentSignature(floor(_grid));
      // The same grid on another floor (a copy: same labels and positions).
      final b = planDetailContentSignature(floor(const ReferenceGrid(
          columns: [GridAxis('A', 100), GridAxis('B', 220)],
          rows: [GridAxis('1', 140)])));
      expect(b, a);
      expect(a, contains('#G'));
      // Shifted 5 px (100 mm): the detail would print other figures.
      final c = planDetailContentSignature(floor(const ReferenceGrid(
          columns: [GridAxis('A', 105), GridAxis('B', 225)],
          rows: [GridAxis('1', 140)])));
      expect(c, isNot(a));
      // Relabelled: another drawing too.
      final e = planDetailContentSignature(floor(const ReferenceGrid(
          columns: [GridAxis('A', 100), GridAxis('C', 220)],
          rows: [GridAxis('1', 140)])));
      expect(e, isNot(a));
    });

    test('the #G rows are family | label | source offset from the window', () {
      final plot = floor(_grid);
      final d = plot.details.single;
      final rows = planDetailContentSignature(plot).split('#G\n').last;
      expect(rows.split('\n'), [
        'A|C|A|${(100 - d.clipPx.minX).toStringAsFixed(2)}',
        'A|C|B|${(220 - d.clipPx.minX).toStringAsFixed(2)}',
        'A|R|1|${(140 - d.clipPx.minY).toStringAsFixed(2)}',
      ]);
    });
  });

  group('round K-5 — the PDF and the DXF draw one result', () {
    String pdf({ReferenceGrid? grid, bool settingOut = true}) =>
        latin1.decode(planDetailSheetToPdf(
            net: _risers([('R', 170, 200)]),
            sizing: const {},
            edgeLengths: const {},
            sheetId: 's',
            floorIndex: 0,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            metersPerPixel: 0.02,
            details: [_detail],
            grid: grid,
            settingOut: settingOut));
    String dxf({ReferenceGrid? grid, bool settingOut = true}) =>
        planDetailSheetToDxf(
            net: _risers([('R', 170, 200)]),
            sizing: const {},
            edgeLengths: const {},
            sheetId: 's',
            floorIndex: 0,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            metersPerPixel: 0.02,
            details: [_detail],
            grid: grid,
            settingOut: settingOut);

    test('bubbles, clipped lines and figures in both formats', () {
      final p = pdf(grid: _grid);
      final ents = _dxfEntities(dxf(grid: _grid));
      final gridTexts = [
        for (final e in ents)
          if (e['0'] == 'TEXT' && e['8'] == kDxfLayerGrid) e['1']
      ];
      expect(gridTexts.toSet(), {'A', 'B', '1'});
      // One bubble CIRCLE per label, CONTINUOUS on the chain layer.
      final circles = [
        for (final e in ents)
          if (e['0'] == 'CIRCLE' && e['8'] == kDxfLayerGrid) e
      ];
      expect(circles, hasLength(3));
      expect(circles.every((c) => c['6'] == 'CONTINUOUS'), isTrue);
      for (final l in gridTexts) {
        expect(p, contains('($l) Tj'));
      }
      // The chain dash and the 0.25-grey solid bubbles in the PDF.
      expect(p, contains('[8 3 2 3] 0 d'));
      expect(p, contains('0.25 0.25 0.25 RG'));
      // The figures: the same multiset, the row figure at 90° in both.
      final dims = [
        for (final e in ents)
          if (e['0'] == 'TEXT' && e['8'] == kDxfLayerDims) e
      ];
      expect({for (final e in dims) e['1']}, {'1000', '1200'});
      expect(dims.firstWhere((e) => e['1'] == '1200')['50'], '90.0');
      expect(dims.firstWhere((e) => e['1'] == '1000').containsKey('50'), isFalse);
      expect(p, contains('(1000) Tj'));
      expect(RegExp(r'0\.00 1\.00 -1\.00 0\.00 [-\d.]+ [-\d.]+ Tm \(1200\) Tj')
          .hasMatch(p), isTrue);
      // The layers are declared.
      final d = dxf(grid: _grid);
      expect(d, contains('\n$kDxfLayerGrid\n'));
      expect(d, contains('\n$kDxfLayerDims\n'));
    });

    test('grid-free: the bytes are those of a sheet issued without a grid',
        () {
      expect(pdf(settingOut: false), pdf(settingOut: true));
      expect(dxf(settingOut: false), dxf(settingOut: true));
      expect(dxf(), isNot(contains('\n$kDxfLayerGrid\n')));
      expect(dxf(), isNot(contains('\n$kDxfLayerDims\n')));
    });

    test('a gridded sheet without setting-out shows the grid, no figure', () {
      final ents = _dxfEntities(dxf(grid: _grid, settingOut: false));
      expect(ents.where((e) => e['8'] == kDxfLayerGrid), isNotEmpty);
      expect(ents.where((e) => e['8'] == kDxfLayerDims), isEmpty);
      expect(pdf(grid: _grid, settingOut: false), isNot(contains('(1000) Tj')));
    });
  });
}
