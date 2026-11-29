// Consultant-draft round K — the review fix round (2026-11-28).
//
//  * the grid bubbles stand IN the issued sheet's fit margin, so a grid
//    costs the fit only what the bubble strip needs beyond that margin;
//  * a setting-out dimension too short for its figure ties to the NEXT
//    nearest axis; a point item's dimension line also tries twice the
//    offset; a dimension line never lies beside a parallel grid line / run;
//    the figure keeps a text height from other text on its line;
//  * a main run repeating a riser's tie is that tie's FALLBACK;
//  * the legend's setting-out note prints only when a figure is placed, and
//    the DXF states what the pass placed / skipped.
//
// Every expected figure is derived in the comments (1 sheet px = 1 pt on
// paper, y flipped, 0.02 m/px — the K-4 suite's own frame).
import 'dart:convert';

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/dxf_export.dart';
import 'package:mechx_engine/report/line_weights.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

const double _u = 1 / kPlanPaperMmPerPt;
const double _fs = kPlanTieTextMm * _u; // 2.5 mm = 7.0866 pt

NetNode _n(String id, double x, double y,
        {int floor = 0, NodeRole role = NodeRole.main}) =>
    NetNode(
        id: id,
        sheetId: floor == 0 ? 's' : 's$floor',
        x: x,
        y: y,
        floorIndex: floor,
        role: role);

NetEdge _run(String id, String a, String b,
        {ServiceType s = ServiceType.coldWater}) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: EdgeKind.run);

/// A riser at ([x], [y]) on floor 0 rising to floor 1.
(List<NetNode>, NetEdge) _riserAt(String id, double x, double y) => (
      [_n(id, x, y), _n('${id}u', x, y, floor: 1)],
      NetEdge(
          id: '${id}r',
          fromId: id,
          toId: '${id}u',
          service: ServiceType.coldWater,
          kind: EdgeKind.riser)
    );

const _extent = (minX: 0.0, minY: 0.0, maxX: 1200.0, maxY: 1000.0);

PlanAnnotations _lay(Network net,
        {required ReferenceGrid? grid,
        List<PlanDetailCallout> details = const [],
        Map<String, PlanLineClass> classes = const {}}) =>
    layoutPlanAnnotations(
      net: net,
      sheetId: 's',
      floorIndex: 0,
      map: (x, y) => (x: x, y: -y),
      unitsPerMm: _u,
      edgeLabels: const {},
      grid: grid,
      gridExtentPx: grid == null ? null : _extent,
      metersPerPixel: 0.02,
      details: details,
      settingOut: true,
      lineClasses: classes,
    );

void main() {
  group('the grid bubbles stand in the fit margin of an issued sheet', () {
    const two = ReferenceGrid(
        columns: [GridAxis('A', 0)], rows: [GridAxis('1', 0)]);
    const one = ReferenceGrid(columns: [GridAxis('A', 0)]);

    test('the reserve is the strip beyond the 7.5 mm margin, 1.5 mm off the '
        'viewport edge', () {
      // Two families: r = 9 pt, gap = (2 x 9 + 1) / sqrt 2 - 9 = 4.4350 pt,
      // strip = 18 + 4.4350 = 22.4350 pt = 7.9146 mm.
      expect(planGridBubbleStripMm(two), closeTo(7.9146, 1e-3));
      // Legacy sheet: the whole strip.
      expect(planGridFitReserveMm(two, issued: false),
          planGridBubbleStripMm(two));
      // Issued sheet: 7.9146 + 1.5 - 7.5 = 1.9146 mm.
      expect(planGridFitReserveMm(two, issued: true), closeTo(1.9146, 1e-3));
      // One family: strip = 18 + 2 = 20 pt = 7.0556 mm -> 1.0556 mm.
      expect(planGridFitReserveMm(one, issued: true), closeTo(1.0556, 1e-3));
      expect(kPlanGridBubbleFrameClearMm, 1.5);
    });

    // An issued A3 sheet: the viewport left of the right-hand strip is
    // 316 mm wide; less the 7.5 mm fit margin each side, 301 mm. A plan
    // 29.8 m wide (the reference apartment's typical floor) needs 298 mm at
    // 1 : 100. With its grid the fit gives up 1.91 mm: 298 + 1.91 = 299.91
    // <= 301, so the sheet KEEPS 1 : 100. (Reserving the whole 7.91 mm strip
    // on top of the margin — 305.91 mm — dropped it to 1 : 200.)
    final net = Network(nodes: [
      _n('a', 0, 0),
      _n('b', 1490, 0),
      _n('c', 1490, 600),
    ], edges: [
      _run('e1', 'a', 'b'),
      _run('e2', 'b', 'c'),
    ]);
    const grid = ReferenceGrid(
        columns: [GridAxis('A', 0), GridAxis('B', 1490)],
        rows: [GridAxis('1', 0), GridAxis('2', 600)]);
    const chrome = DrawingChrome(
        drawingNumber: 'M-101',
        legendServices: [ServiceType.coldWater],
        issuedLayout: true);
    PlanSheetPlot plot(ReferenceGrid? g, {DrawingChrome c = chrome}) =>
        planSheetPlot(
            net: net,
            sheetId: 's',
            floorIndex: 0,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            chrome: c,
            metersPerPixel: 0.02,
            grid: g)!;

    test('a 29.8 m plan keeps 1 : 100 with its grid', () {
      expect(plot(null).scaleDenominator, 100);
      expect(plot(grid).scaleDenominator, 100);
    });

    test('the bubbles keep 1.5 mm from the frame and the extent its margin',
        () {
      final f = plot(grid).frame!;
      const margin = 48.0; // the sheet frame, points
      final strip = planGridBubbleStripMm(grid) * _u;
      // The row bubbles' far edge: the extent's left edge less the strip.
      expect(f.offX - strip,
          greaterThanOrEqualTo(margin + 1.5 * _u - 1e-6));
      // The extent itself keeps the whole fit margin from the frame.
      expect(f.offX, greaterThanOrEqualTo(margin + kIssuedPlanFitMarginPt));
    });
  });

  group('setting-out dimensions: fallbacks', () {
    test('too close to its nearest axis: tied to the next nearest axis', () {
      // 12 px from column A (240 mm: the 12 pt line cannot hold '240',
      // 11.82 pt + 2 x 2.83 pt). Column B is at 500 px:
      // (500 - 112) px x 0.02 m/px = 7.76 m -> 7760.
      const cols = ReferenceGrid(
          columns: [GridAxis('A', 100), GridAxis('B', 500)]);
      final (rn, re) = _riserAt('r', 112, 200);
      final a = _lay(Network(nodes: rn, edges: [re]), grid: cols);
      expect([for (final t in a.ties) t.text], ['7760']);
      expect(a.settingOutSkipped, 0);
      // From the axis (500, -200) to the riser (112, -200), direction -x;
      // the first side is that direction turned by -90 degrees = +y, 10 pt.
      expect(a.ties.single.dimension,
          (x1: 500.0, y1: -190.0, x2: 112.0, y2: -190.0));
    });

    test('both standard sides taken: the dimension line moves to twice the '
        'offset', () {
      // Riser at (160, 200), column A at 100: the standard dimension lines
      // are y = -210 and y = -190. A foreign run lies ON each (x 110..150).
      // At twice the offset, y = -220 puts the figure (above the line,
      // -217.9 .. -212.2, 0.4 text heights = 2.83 pt clear of a run) against
      // the run at -210; y = -180 is free.
      const cols = ReferenceGrid(columns: [GridAxis('A', 100)]);
      final (rn, re) = _riserAt('r', 160, 200);
      final net = Network(nodes: [
        ...rn,
        _n('p1', 110, 190),
        _n('p2', 150, 190),
        _n('q1', 110, 210),
        _n('q2', 150, 210),
      ], edges: [
        re,
        _run('p', 'p1', 'p2', s: ServiceType.drainage),
        _run('q', 'q1', 'q2', s: ServiceType.drainage),
      ]);
      final a = _lay(net, grid: cols);
      expect([for (final t in a.ties) t.text], ['1200']);
      expect(a.ties.single.dimension,
          (x1: 100.0, y1: -180.0, x2: 160.0, y2: -180.0));
      // Extension lines reach 2 pt past the dimension line: 22 pt.
      expect(a.ties.single.axisExtension,
          (x1: 100.0, y1: -198.0, x2: 100.0, y2: -178.0));
    });

    test('never beside a parallel grid line: the other side is taken', () {
      // Row 1 at y = 209 px lies 1 pt from the first dimension line
      // (y = -210): under 2 mm (5.67 pt), so the line goes to y = -190,
      // 19 pt from the row. (The row tie itself — 9 px = 180 mm — is too
      // short and there is no second row: skipped.)
      const grid = ReferenceGrid(
          columns: [GridAxis('A', 100)], rows: [GridAxis('1', 209)]);
      final (rn, re) = _riserAt('r', 160, 200);
      final a = _lay(Network(nodes: rn, edges: [re]), grid: grid);
      expect([for (final t in a.ties) t.text], ['1200']);
      expect(a.ties.single.dimension.y1, -190.0);
      expect(a.settingOutSkipped, 1);
      expect(kPlanDimParallelClearMm, 2.0);
    });

    test('the figure keeps one text height from other text on its line', () {
      // The figure '1200' on the line y = -210 spans x 122.12 .. 137.88
      // (centre 130, width 15.76), y -207.9 .. -202.2. A text box (an UP
      // mark) starts 1.1 pt after it on the same line: closer than one text
      // height (7.09 pt), so the dimension takes the other side.
      const cols = ReferenceGrid(columns: [GridAxis('A', 100)]);
      final (rn, re) = _riserAt('r', 160, 200);
      final layout = PlanLabelLayout()
        ..addTextBox((minX: 139, minY: -208, maxX: 150, maxY: -201));
      final r = placeSettingOutDimensions(
          net: Network(nodes: rn, edges: [re]),
          sheetId: 's',
          floorIndex: 0,
          map: (x, y) => (x: x, y: -y),
          unitsPerMm: _u,
          grid: cols,
          metersPerPixel: 0.02,
          layout: layout);
      expect(r.dims.single.dimension.y1, -190.0);
      // 8 pt after the figure (more than one text height) it stays.
      final far = PlanLabelLayout()
        ..addTextBox((minX: 137.88 + _fs + 1, minY: -208, maxX: 156, maxY: -201));
      final s = placeSettingOutDimensions(
          net: Network(nodes: rn, edges: [re]),
          sheetId: 's',
          floorIndex: 0,
          map: (x, y) => (x: x, y: -y),
          unitsPerMm: _u,
          grid: cols,
          metersPerPixel: 0.02,
          layout: far);
      expect(s.dims.single.dimension.y1, -210.0);
    });

    test('a main run on a riser\'s line is the fallback when the riser\'s '
        'dimension finds no slot', () {
      // Riser at (300, 80) with a vertical MAIN run down to (300, 500);
      // column A at 100. A foreign run on x = 200 (y 40..120) crosses every
      // dimension line the riser could take (y = -60, -70, -90, -100), so
      // the riser's tie is omitted; the run states the same tie at its
      // mid-point (y = 290): (300 - 100) px x 0.02 = 4.0 m -> 4000.
      const cols = ReferenceGrid(columns: [GridAxis('A', 100)]);
      final (rn, re) = _riserAt('r', 300, 80);
      final net = Network(nodes: [
        ...rn,
        _n('b', 300, 500),
        _n('w1', 200, 40),
        _n('w2', 200, 120),
      ], edges: [
        re,
        _run('v', 'r', 'b'),
        _run('w', 'w1', 'w2', s: ServiceType.drainage),
      ]);
      final a = _lay(net, grid: cols, classes: const {'v': PlanLineClass.main});
      expect([for (final t in a.ties) (t.kind, t.text)],
          [(PlanDimKind.mainRun, '4000')]);
      expect(a.ties.single.dimension,
          (x1: 100.0, y1: -290.0, x2: 300.0, y2: -290.0));
      // The tie is stated, so nothing counts as skipped.
      expect(a.settingOutSkipped, 0);
      // Without the obstacle the riser carries it and the run stays silent.
      final free = _lay(
          Network(nodes: [...rn, _n('b', 300, 500)], edges: [re, _run('v', 'r', 'b')]),
          grid: cols,
          classes: const {'v': PlanLineClass.main});
      expect([for (final t in free.ties) t.kind], [PlanDimKind.riser]);
    });
  });

  group('the setting-out note prints only with a figure', () {
    const grid = ReferenceGrid(
        columns: [GridAxis('A', 100), GridAxis('B', 500)],
        rows: [GridAxis('1', 50), GridAxis('2', 450)]);
    const chrome = DrawingChrome(
        drawingNumber: 'M-101', legendServices: [ServiceType.coldWater]);
    final note = const DrawingStrings().note(DwgText.settingOutNote);
    final (rn, re) = _riserAt('r', 160, 200);
    // A riser (dimensioned) / two fixtures on a branch run (nothing to
    // dimension: no riser, no plant item, no main run).
    final withRiser = Network(
        nodes: [...rn, _n('b', 160, 400)], edges: [re, _run('m', 'r', 'b')]);
    final branchOnly = Network(nodes: [
      _n('f1', 160, 200, role: NodeRole.fixture),
      _n('f2', 400, 200, role: NodeRole.fixture),
    ], edges: [
      _run('m', 'f1', 'f2'),
    ]);
    String pdfOf(Network net) => latin1.decode(planToPdf(
        net: net,
        sizing: const {},
        edgeLengths: const {'m': Length(4.0)},
        sheetId: 's',
        floorIndex: 0,
        projectName: 'P',
        sheetName: 'Lantai 1',
        dateString: '2026-11-28',
        chrome: chrome,
        metersPerPixel: 0.02,
        grid: grid,
        settingOut: true));
    String dxfOf(Network net) => networkToDxf(
        net: net,
        sizing: const {},
        sheetId: 's',
        floorIndex: 0,
        chrome: chrome,
        metersPerPixel: 0.02,
        projectName: 'P',
        sheetPlot: planSheetPlot(
            net: net,
            sheetId: 's',
            floorIndex: 0,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            chrome: chrome,
            metersPerPixel: 0.02,
            grid: grid,
            settingOut: true)!,
        edgeLengths: const {'m': Length(4.0)},
        grid: grid,
        settingOut: true);

    test('PDF and DXF: with a figure the note, without one no note', () {
      expect(pdfOf(withRiser), contains('($note) Tj'));
      expect(dxfOf(withRiser), contains(note));
      expect(pdfOf(branchOnly), isNot(contains(note)));
      expect(dxfOf(branchOnly), isNot(contains(note)));
      // The grid itself still prints on the sheet without a figure.
      expect(dxfOf(branchOnly), contains('G-ANNO-GRID'));
    });

    test('the fit is the same with or without the printed note', () {
      // The reserve is decided BEFORE the layout (the note-carrying
      // chrome), so dropping the printed line moves nothing.
      PlanSheetPlot p(Network net) => planSheetPlot(
          net: net,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          chrome: chrome,
          metersPerPixel: 0.02,
          grid: grid,
          settingOut: true)!;
      final q = planSheetPlot(
          net: branchOnly,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          chrome: chrome.withLegendNotes([note]),
          metersPerPixel: 0.02,
          grid: grid)!;
      expect(p(branchOnly).scaleDenominator, q.scaleDenominator);
      expect(p(branchOnly).frame!.offX, q.frame!.offX);
      expect(p(branchOnly).frame!.offY, q.frame!.offY);
    });

    test('planSettingOutLegendChrome drops only the setting-out note', () {
      final c = chrome.withLegendNotes(['CL = ...', note]);
      expect(planSettingOutLegendChrome(c, placedDimensions: 1), same(c));
      expect(planSettingOutLegendChrome(c, placedDimensions: 0).legendNotes,
          ['CL = ...']);
      expect(planSettingOutLegendChrome(chrome, placedDimensions: 0),
          same(chrome));
    });

    test('the DXF states what the pass placed and skipped', () {
      expect(dxfSettingOutComment(2, 1), 'SETTING-OUT placed=2 skipped=1');
      expect(dxfOf(withRiser),
          contains(RegExp(r'999\r?\nSETTING-OUT placed=\d+ skipped=\d+')));
      // Nothing to dimension: no comment.
      expect(dxfOf(branchOnly), isNot(contains('SETTING-OUT placed=')));
    });
  });

  test('parallelStrokeNear: parallel and beside, within the distance', () {
    final l = PlanLabelLayout()..addRun('r', 0, 0, 100, 0);
    // 3 units across, overlapping x 20..60.
    expect(l.parallelStrokeNear((x1: 20, y1: 3, x2: 60, y2: 3), 5), isTrue);
    expect(l.parallelStrokeNear((x1: 20, y1: 3, x2: 60, y2: 3), 2), isFalse);
    // Its own run is no obstacle.
    expect(
        l.parallelStrokeNear((x1: 20, y1: 3, x2: 60, y2: 3), 5,
            ownRunId: 'r'),
        isFalse);
    // Beyond its end: not beside it.
    expect(l.parallelStrokeNear((x1: 120, y1: 3, x2: 160, y2: 3), 5), isFalse);
    // Perpendicular: crossing is not "parallel".
    expect(l.parallelStrokeNear((x1: 50, y1: -10, x2: 50, y2: 10), 5), isFalse);
  });
  group('the pipe-key table', () {
    PlanKeyRegistry keys(int n) {
      final k = PlanKeyRegistry();
      for (var i = 1; i <= n; i++) {
        k.keyFor('CW-L1 - DN${10 + i} - $i.0 m');
      }
      return k;
    }

    const bounds = (minX: 0.0, minY: 0.0, maxX: 420.0, maxY: 300.0);

    test('stands clear of the background ink when a spot exists', () {
      // No ink: the first spot, the top-left corner of the bounds.
      final free = placePlanKeyTable(PlanLabelLayout(), keys(3),
          textSize: 9, bounds: bounds)!;
      expect(free.blocks.single.minX, closeTo(0, 1e-9));
      // A background stroke under the top-left corner (x 0..150 at y 290):
      // the table moves right until it covers none of it.
      final t = placePlanKeyTable(PlanLabelLayout(), keys(3),
          textSize: 9,
          bounds: bounds,
          softInk: const [(x1: 0, y1: 290, x2: 150, y2: 290)])!;
      expect(t.blocks.single.minX, greaterThan(150));
      expect(t.blocks.single.maxY, free.blocks.single.maxY);
      // Ink under every spot: a soft rule, the table keeps the first spot.
      final all = placePlanKeyTable(PlanLabelLayout(), keys(3),
          textSize: 9,
          bounds: bounds,
          softInk: [
            for (var y = 5.0; y < 300; y += 10)
              (x1: -10, y1: y, x2: 430, y2: y),
          ])!;
      expect(all.blocks.single.minX, free.blocks.single.minX);
      expect(all.blocks.single.maxY, free.blocks.single.maxY);
    });

    test('never lies on the frame: every block stays 0.6 text heights '
        'inside the viewport', () {
      const within = (minX: 0.0, minY: 0.0, maxX: 420.0, maxY: 300.0);
      final t = placePlanKeyTable(PlanLabelLayout(), keys(3),
          textSize: 9,
          bounds: (minX: -100.0, minY: -50.0, maxX: 420.0, maxY: 350.0),
          within: within)!;
      // 0.6 x 9 pt = 5.4 pt.
      for (final b in t.blocks) {
        expect(b.minX, greaterThanOrEqualTo(5.4 - 1e-9));
        expect(b.maxY, lessThanOrEqualTo(300 - 5.4 + 1e-9));
        expect(b.minY, greaterThanOrEqualTo(5.4 - 1e-9));
        expect(b.maxX, lessThanOrEqualTo(420 - 5.4 + 1e-9));
      }
    });
  });

  test('a detail bubble looks for a spot off the grid lines first', () {
    // The detail boundary's top-right corner (300, 100) px is a grid
    // intersection (column at 300, row at 100), its top-left corner lies on
    // the row line and its bottom-right corner on the column line: the
    // bubble takes the bottom-left corner (200, 200) px, centre one radius
    // out on each axis. Without a grid it takes the first corner.
    const box = (minX: 200.0, minY: 100.0, maxX: 300.0, maxY: 200.0);
    final net = Network(nodes: [
      _n('f1', 240, 140, role: NodeRole.fixture),
      _n('f2', 260, 160, role: NodeRole.fixture),
    ], edges: [
      _run('m', 'f1', 'f2'),
    ]);
    const details = [
      PlanDetailCallout(letter: 'A', rectPx: box, sheetRef: 'M-501'),
    ];
    const rb = kPlanDetailBubbleMm * _u;
    ({double x, double y}) bubble(PlanAnnotations a) {
      final c = a.marks.circles
          .firstWhere((c) => (c.r - rb).abs() < 1e-6);
      return (x: c.cx, y: c.cy);
    }

    final plain = bubble(_lay(net, grid: null, details: details));
    expect(plain.x, closeTo(300 + rb, 1e-6));
    expect(plain.y, closeTo(-100 + rb, 1e-6));
    final gridded = bubble(_lay(net,
        grid: const ReferenceGrid(
            columns: [GridAxis('A', 300)], rows: [GridAxis('1', 100)]),
        details: details));
    expect(gridded.x, closeTo(200 - rb, 1e-6));
    expect(gridded.y, closeTo(-200 - rb, 1e-6));
  });
}
