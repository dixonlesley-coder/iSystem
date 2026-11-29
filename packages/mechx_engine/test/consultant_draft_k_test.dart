// Consultant-draft round K (2026-11-28), stage K-4 — setting-out on the
// issued plans: the restyled grid bubbles and the grid lines cut away under
// annotations, the room labels, and the ALIGNED dimensions from a riser /
// plant item / main run to its nearest grid line.
//
// Every expected figure below is derived from first principles in the
// comments: a dimension figure is the sheet-pixel offset × the calibration
// (golden rule 3), printed as a bare integer of millimetres.
import 'dart:convert';
import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/dxf_export.dart';
import 'package:mechx_engine/report/line_weights.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

import 'reference/office.dart' as office;

/// Output units per paper millimetre of the plan PDF (points): the tests lay
/// out at 1 sheet px = 1 pt, y flipped (the plan PDF's own orientation).
const double _u = 1 / kPlanPaperMmPerPt;

/// The figure / area text height: 2.5 mm = 7.0866 pt.
const double _fs = kPlanTieTextMm * _u;

/// The tag / room-name text height: 9 pt.
const double _ts = kPlanLabelTextMm * _u;

NetNode _n(String id, double x, double y,
        {int floor = 0,
        NodeRole role = NodeRole.main,
        NodeComponent? component}) =>
    NetNode(
        id: id,
        sheetId: floor == 0 ? 's' : 's$floor',
        x: x,
        y: y,
        floorIndex: floor,
        role: role,
        component: component);

NetEdge _run(String id, String a, String b,
        {ServiceType s = ServiceType.coldWater}) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: EdgeKind.run);

NetEdge _riser(String id, String a, String b,
        {ServiceType s = ServiceType.coldWater}) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: EdgeKind.riser);

/// A riser at ([x], [y]) on floor 0 rising to floor 1 (nodes `<id>` and
/// `<id>u`, edge `<id>r`).
(List<NetNode>, NetEdge) _riserAt(String id, double x, double y,
        {ServiceType s = ServiceType.coldWater}) =>
    ([_n(id, x, y), _n('${id}u', x, y, floor: 1)], _riser('${id}r', id, '${id}u', s: s));

Network _risers(List<(String, double, double)> at) {
  final nodes = <NetNode>[];
  final edges = <NetEdge>[];
  for (final (id, x, y) in at) {
    final (n, e) = _riserAt(id, x, y);
    nodes.addAll(n);
    edges.add(e);
  }
  return Network(nodes: nodes, edges: edges);
}

const _extent = (minX: 0.0, minY: 0.0, maxX: 1200.0, maxY: 1000.0);

PlanAnnotations _lay(
  Network net, {
  ReferenceGrid? grid,
  double? mpp = 0.02,
  bool settingOut = true,
  bool probe = false,
  List<PlanRoomTag> rooms = const [],
  Map<String, PlanLineClass> classes = const {},
  Map<String, PlanEdgeLabelText> labels = const {},
  List<PlanDetailCallout> details = const [],
  PlanMarks extraMarks = PlanMarks.empty,
  ({double minX, double minY, double maxX, double maxY}) extent = _extent,
}) =>
    layoutPlanAnnotations(
      net: net,
      sheetId: 's',
      floorIndex: 0,
      map: (x, y) => (x: x, y: -y),
      unitsPerMm: _u,
      edgeLabels: labels,
      grid: grid,
      gridExtentPx: grid == null ? null : extent,
      metersPerPixel: mpp,
      details: details,
      extraMarks: extraMarks,
      settingOut: settingOut,
      settingOutProbe: probe,
      rooms: rooms,
      lineClasses: classes,
    );

/// The figure's printed box in its own frame: (centre along the line,
/// half-length along the line, lower / upper offset across it).
({double cx, double cy, double w}) _figure(PlanTieDimension t) {
  final w = helveticaTextWidth(t.text, t.textSize);
  final r = t.angleDeg * math.pi / 180;
  return (
    cx: t.textX + math.cos(r) * w / 2,
    cy: t.textY + math.sin(r) * w / 2,
    w: w,
  );
}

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

String _n2(double v) => v.toStringAsFixed(2);

void main() {
  group('round K-4 — grid bubbles', () {
    test('one- and two-character labels keep the 9 pt radius; a wider label '
        'grows one radius for the whole sheet', () {
      // Helvetica W = 944/1000 em. At 7.0866 pt (2.5 mm):
      //   'WW'  = 2 × 0.944 × 7.0866 = 13.3795 pt -> 6.690 + 2 = 8.690 < 9
      //   'WWW' = 3 × 0.944 × 7.0866 = 20.0693 pt -> 10.035 + 2 = 12.035
      const small = ReferenceGrid(
          columns: [GridAxis('A', 100), GridAxis('WW', 300)],
          rows: [GridAxis('1', 50)]);
      expect(planGridBubbleRadiusMm(small) * _u, closeTo(9, 1e-9));
      // A grid of ONE family keeps the 2 pt gap: strip = 2 + 18 = 20 pt.
      expect(
          planGridBubbleStripMm(const ReferenceGrid(
                  columns: [GridAxis('A', 100), GridAxis('WW', 300)])) *
              _u,
          closeTo(20, 1e-9));
      // With BOTH families a column bubble and a row bubble can meet at the
      // extent's corner, (r + gap) x sqrt 2 apart; the gap is the one that
      // leaves 1 pt between them:
      //   gap = (2 x 9 + 1) / sqrt 2 - 9 = 13.4350 - 9 = 4.4350 pt
      //   strip = 4.4350 + 18 = 22.4350 pt
      expect(planGridBubbleGapMm(small) * _u, closeTo(4.4350, 1e-4));
      expect(planGridBubbleStripMm(small) * _u, closeTo(22.4350, 1e-4));
      const wide = ReferenceGrid(
          columns: [GridAxis('A', 100), GridAxis('WWW', 300)],
          rows: [GridAxis('1', 50)]);
      expect(helveticaTextWidth('WWW', _fs), closeTo(20.0693, 1e-3));
      expect(planGridBubbleRadiusMm(wide) * _u, closeTo(12.0346, 1e-3));
      // Both families: gap = (2 x 12.0346 + 1) / sqrt 2 - 12.0346
      //   = 17.7266 - 12.0346 = 5.6920 pt; the strip is the gap plus the
      // diameter: 5.6920 + 24.0693 = 29.7613 pt.
      expect(planGridBubbleGapMm(wide) * _u, closeTo(5.6920, 1e-3));
      expect(planGridBubbleStripMm(wide) * _u, closeTo(29.7613, 1e-3));
      // The corner pair stands (r + gap) x sqrt 2 = 2 r + 1 pt apart.
      final off = (planGridBubbleRadiusMm(wide) + planGridBubbleGapMm(wide)) * _u;
      expect(off * math.sqrt2,
          closeTo(2 * planGridBubbleRadiusMm(wide) * _u + 1, 1e-9));
      final ann = _lay(_risers(const [('r', 160, 200)]), grid: wide);
      expect({for (final g in ann.grid) _n2(g.bubbleR)}, {'12.03'});
      // No label is wider than its circle.
      for (final g in ann.grid) {
        expect(helveticaTextWidth(g.label, g.textSize),
            lessThan(2 * g.bubbleR));
      }
    });

    test('the bubbles of a column and a row meeting at the extent corner '
        'stand 1 pt apart', () {
      // Column A on the extent's left edge (x = 0) and row 1 on its top
      // edge (y = 0) — a building's A / 1 corner. The column bubble hangs
      // r + gap above the corner, the row bubble r + gap to its left:
      //   centre distance = (9 + 4.4350) x sqrt 2 = 19.000 pt = 2 r + 1 pt.
      const grid = ReferenceGrid(
          columns: [GridAxis('A', 0), GridAxis('B', 600)],
          rows: [GridAxis('1', 0), GridAxis('2', 500)]);
      final ann = _lay(_risers(const [('r', 160, 200)]), grid: grid);
      final a = ann.grid.firstWhere((g) => g.label == 'A');
      final one = ann.grid.firstWhere((g) => g.label == '1');
      final d = math.sqrt(math.pow(a.bubbleX - one.bubbleX, 2) +
          math.pow(a.bubbleY - one.bubbleY, 2));
      expect(d, closeTo(19, 1e-9));
      expect(d, greaterThan(a.bubbleR + one.bubbleR));
    });

    test('the label is centred by its measured width, cap height on the '
        'bubble centre', () {
      const grid = ReferenceGrid(
          columns: [GridAxis('A', 100), GridAxis('12', 300)]);
      final ann = _lay(_risers(const [('r', 160, 200)]), grid: grid);
      for (final g in ann.grid) {
        expect(g.textSize, closeTo(_fs, 1e-9));
        final w = helveticaTextWidth(g.label, g.textSize);
        expect(g.textX + w / 2, closeTo(g.bubbleX, 1e-9));
        // Capitals and digits stand 0.72 em: centred at 0.36 em.
        expect(g.textY + 0.36 * g.textSize, closeTo(g.bubbleY, 1e-9));
      }
    });
  });

  group('round K-4 — setting-out dimensions (hand-computed)', () {
    // Column A at x = 100 px, row 1 at y = 50 px, one riser at (160, 200) px,
    // calibration 0.02 m/px, 1 px = 1 pt on paper, y flipped.
    const grid = ReferenceGrid(
        columns: [GridAxis('A', 100)], rows: [GridAxis('1', 50)]);
    final ann = _lay(_risers(const [('r', 160, 200)]), grid: grid);

    test('one dimension per direction, column first', () {
      expect(ann.ties, hasLength(2));
      expect([for (final t in ann.ties) t.text], ['1200', '3000']);
      expect([for (final t in ann.ties) t.kind],
          [PlanDimKind.riser, PlanDimKind.riser]);
      expect({for (final t in ann.ties) t.anchorId}, {'r'});
      expect(ann.settingOutSkipped, 0);
      expect(ann.overlapCount, 0);
    });

    test('to the column: (160 - 100) px × 0.02 m/px = 1.2 m -> 1200, a '
        'HORIZONTAL dimension at angle 0 with the figure above the line', () {
      final t = ann.ties[0];
      expect(t.text, '1200');
      expect(t.angleDeg, 0);
      // The ordinate runs from the axis (100, -200) to the riser
      // (160, -200), direction +x; the historic side is the direction
      // rotated by -90° = -y, so the dimension line is 10 pt below it.
      expect(t.dimension, (x1: 100.0, y1: -210.0, x2: 160.0, y2: -210.0));
      // Extension lines: at the axis from 2 pt to 12 pt off the ordinate;
      // at the riser from 6 pt (the 5 pt marker + 1 pt) to 12 pt.
      expect(t.axisExtension, (x1: 100.0, y1: -202.0, x2: 100.0, y2: -212.0));
      expect(t.riserExtension, (x1: 160.0, y1: -206.0, x2: 160.0, y2: -212.0));
      // '1200' is four digits of 556/1000 em: 4 × 0.556 × 7.0866 = 15.7606.
      final w = helveticaTextWidth('1200', _fs);
      expect(w, closeTo(15.7606, 1e-3));
      // Centred on the line's mid-point x = 130; baseline 0.3 text heights
      // ABOVE the line: -210 + 0.3 × 7.0866 = -207.874.
      expect(t.textX, closeTo(130 - w / 2, 1e-9));
      expect(t.textY, closeTo(-210 + 0.3 * _fs, 1e-9));
      expect(t.textY, greaterThan(t.dimension.y1));
    });

    test('to the row: (200 - 50) px × 0.02 m/px = 3.0 m -> 3000, a VERTICAL '
        'dimension at angle 90 with the figure left of the line', () {
      final t = ann.ties[1];
      expect(t.text, '3000');
      expect(t.angleDeg, 90);
      // The ordinate runs from the axis (160, -50) down to the riser
      // (160, -200), direction -y; rotated by -90° that is -x: the
      // dimension line is 10 pt to the left, at x = 150.
      expect(t.dimension, (x1: 150.0, y1: -50.0, x2: 150.0, y2: -200.0));
      expect(t.axisExtension, (x1: 158.0, y1: -50.0, x2: 148.0, y2: -50.0));
      expect(t.riserExtension, (x1: 154.0, y1: -200.0, x2: 148.0, y2: -200.0));
      final w = helveticaTextWidth('3000', _fs);
      // Reads bottom to top: the baseline starts w/2 BELOW the mid-point
      // y = -125 and lies 0.3 text heights LEFT of the line.
      expect(t.textX, closeTo(150 - 0.3 * _fs, 1e-9));
      expect(t.textY, closeTo(-125 - w / 2, 1e-9));
      expect(t.textX, lessThan(t.dimension.x1));
    });

    test('both orientations: the figure lies between the ticks with the '
        'tick clearance each end', () {
      for (final t in ann.ties) {
        final f = _figure(t);
        final d = t.dimension;
        final len = math.sqrt(
            math.pow(d.x2 - d.x1, 2) + math.pow(d.y2 - d.y1, 2));
        // Along-line coordinate of the figure's centre from the line start.
        final along = ((f.cx - d.x1) * (d.x2 - d.x1) +
                (f.cy - d.y1) * (d.y2 - d.y1)) /
            len;
        const clear = kPlanDimTickClearMm * _u;
        expect(along - f.w / 2, greaterThanOrEqualTo(clear - 1e-9));
        expect(along + f.w / 2, lessThanOrEqualTo(len - clear + 1e-9));
      }
    });

    test('a dimension line shorter than the figure plus 2 mm is omitted', () {
      // 12 px from the column: 240 mm. '240' is 3 × 0.556 × 7.0866 = 11.82 pt
      // wide; with 2 × 1 mm (5.67 pt) it needs 17.49 pt, the line is 12 pt.
      const cols = ReferenceGrid(columns: [GridAxis('A', 100)]);
      final a = _lay(_risers(const [('r', 112, 200)]), grid: cols);
      expect(a.ties, isEmpty);
      expect(a.settingOutSkipped, 1);
      expect(a.overlapCount, 0); // omitted, never counted as an overlap
      // 18 px: 360 mm, the line (18 pt) now holds the figure (17.49 pt).
      final b = _lay(_risers(const [('r', 118, 200)]), grid: cols);
      expect([for (final t in b.ties) t.text], ['360']);
      expect(b.settingOutSkipped, 0);
    });

    test('an element on the axis (under 1 mm) has nothing to dimension', () {
      final a = _lay(_risers(const [('r', 100, 200)]), grid: grid);
      expect([for (final t in a.ties) t.text], ['3000']);
      expect(a.settingOutSkipped, 0);
    });

    test('an element exactly midway ties to the axis at the LOWER position',
        () {
      // Columns at 100 and 300, given in either order: the riser at 200 is
      // 100 px from both; the dimension starts at x = 100.
      for (final cols in const [
        [GridAxis('A', 100), GridAxis('B', 300)],
        [GridAxis('B', 300), GridAxis('A', 100)],
      ]) {
        final a = _lay(_risers(const [('r', 200, 200)]),
            grid: ReferenceGrid(columns: cols));
        expect(a.ties.single.dimension.x1, 100.0);
        expect(a.ties.single.text, '2000');
      }
    });

    test('uncalibrated or grid-free: no dimension', () {
      expect(_lay(_risers(const [('r', 160, 200)]), grid: grid, mpp: null).ties,
          isEmpty);
      expect(_lay(_risers(const [('r', 160, 200)])).ties, isEmpty);
    });

    test('flag off: the legacy riser ties, at angle 0, unchanged in kind', () {
      final off =
          _lay(_risers(const [('r', 160, 200)]), grid: grid, settingOut: false);
      expect([for (final t in off.ties) t.text], ['1200', '3000']);
      expect(off.ties.every((t) => t.angleDeg == 0), isTrue);
      expect(off.ties.every((t) => t.anchorId.isEmpty), isTrue);
      // The probe (a layout-only pass) with the flag on places none at all.
      expect(
          _lay(_risers(const [('r', 160, 200)]), grid: grid, probe: true).ties,
          isEmpty);
    });
  });

  group('round K-4 — which elements are dimensioned', () {
    const grid = ReferenceGrid(
        columns: [GridAxis('A', 100)], rows: [GridAxis('1', 50)]);

    test('a shaft shares one dimension per direction', () {
      // Two risers 20 px apart (20 pt = 7.06 mm, under the 8 mm group
      // distance): one group. Both are 60 px from column A (1200); the
      // first in (y, x) is `a`. Row 1 is nearest y = 200 (`a`): 3000.
      final two = _lay(_risers(const [('c', 160, 220), ('a', 160, 200)]),
          grid: grid);
      expect([for (final t in two.ties) t.text], ['1200', '3000']);
      expect({for (final t in two.ties) t.anchorId}, {'a'});
      // 23 px apart (8.11 mm): two items, two pairs.
      final apart = _lay(_risers(const [('c', 160, 223), ('a', 160, 200)]),
          grid: grid);
      expect({for (final t in apart.ties) t.anchorId}, {'a', 'c'});
      // Four risers 12 px apart: still at most one figure per direction (a
      // crowded shaft may leave a direction without a legal slot — it is
      // then omitted, never forced).
      final four = _lay(
          _risers(const [
            ('d', 172, 212),
            ('c', 160, 212),
            ('b', 172, 200),
            ('a', 160, 200),
          ]),
          grid: grid);
      expect(four.ties.where((t) => t.angleDeg == 0).length, 1);
      expect(four.ties.where((t) => t.angleDeg == 90).length,
          lessThanOrEqualTo(1));
      expect(four.ties.firstWhere((t) => t.angleDeg == 0).text, '1200');
      expect(four.ties.length + four.settingOutSkipped, 2);
      expect(four.overlapCount, 0);
    });

    test('two risers of two services at one point: one pair', () {
      final (n1, e1) = _riserAt('p', 160, 200);
      final (n2, e2) = _riserAt('q', 160.2, 200.3, s: ServiceType.hotWater);
      final a = _lay(Network(nodes: [...n1, ...n2], edges: [e1, e2]),
          grid: grid);
      expect([for (final t in a.ties) t.text], ['1200', '3000']);
    });

    test('a plant item is dimensioned after the risers', () {
      final (rn, re) = _riserAt('r', 160, 200);
      final net = Network(nodes: [
        ...rn,
        _n('pump', 400, 300,
            role: NodeRole.plant, component: NodeComponent.pump),
      ], edges: [
        re
      ]);
      final a = _lay(net, grid: grid);
      expect([for (final t in a.ties) t.kind], [
        PlanDimKind.riser,
        PlanDimKind.riser,
        PlanDimKind.plant,
        PlanDimKind.plant,
      ]);
      // Pump: (400 - 100) × 0.02 = 6.0 m; (300 - 50) × 0.02 = 5.0 m.
      expect([for (final t in a.ties.skip(2)) t.text], ['6000', '5000']);
      // The pump's element extension starts beyond its 7 pt glyph box + 1 pt.
      final ext = a.ties[2].riserExtension!;
      expect((ext.y1 - (-300)).abs(), closeTo(8, 1e-9));
    });

    test('main runs: a vertical one to the column, a horizontal one to the '
        'row, at the mid-point, from the grid line to the run itself', () {
      final net = Network(nodes: [
        _n('a', 300, 100),
        _n('b', 300, 500),
        _n('c', 900, 500),
      ], edges: [
        _run('v', 'a', 'b'),
        _run('h', 'b', 'c'),
      ]);
      final a = _lay(net, grid: grid, classes: const {
        'v': PlanLineClass.main,
        'h': PlanLineClass.main,
      });
      // Longest first: h (600 px) then v (400 px).
      expect([for (final t in a.ties) t.anchorId], ['h', 'v']);
      final h = a.ties[0], v = a.ties[1];
      // h at y = 500: (500 - 50) × 0.02 = 9.0 m, vertical dimension at its
      // mid-point x = (300 + 900) / 2 = 600, from the row line to the run.
      expect(h.text, '9000');
      expect(h.angleDeg, 90);
      expect(h.dimension, (x1: 600.0, y1: -50.0, x2: 600.0, y2: -500.0));
      // v at x = 300: (300 - 100) × 0.02 = 4.0 m, horizontal dimension at
      // its mid-point y = 300.
      expect(v.text, '4000');
      expect(v.angleDeg, 0);
      expect(v.dimension, (x1: 100.0, y1: -300.0, x2: 300.0, y2: -300.0));
      // The grid line and the run are the witness lines: no extensions.
      for (final t in a.ties) {
        expect(t.kind, PlanDimKind.mainRun);
        expect(t.extensions, isEmpty);
        expect(t.ticks, hasLength(2));
      }
    });

    test('a branch run, a connection and a diagonal main run carry none', () {
      final net = Network(nodes: [
        _n('a', 300, 100),
        _n('b', 300, 500),
        _n('c', 700, 900),
      ], edges: [
        _run('v', 'a', 'b'),
        _run('d', 'b', 'c'),
      ]);
      expect(
          _lay(net, grid: grid, classes: const {
            'v': PlanLineClass.branch,
            'd': PlanLineClass.main,
          }).ties,
          isEmpty);
      expect(
          _lay(net, grid: grid, classes: const {
            'v': PlanLineClass.connection,
          }).ties,
          isEmpty);
    });

    test('a main run on the line a riser is already dimensioned from is '
        'dropped', () {
      final (rn, re) = _riserAt('r', 300, 80);
      final net = Network(nodes: [
        ...rn,
        _n('b', 300, 500),
      ], edges: [
        re,
        _run('v', 'r', 'b'),
      ]);
      final a = _lay(net, grid: grid, classes: const {'v': PlanLineClass.main});
      // The riser ties column A from x = 300; the run is on x = 300 too.
      expect(a.ties.where((t) => t.kind == PlanDimKind.mainRun), isEmpty);
      expect(a.ties.where((t) => t.kind == PlanDimKind.riser), isNotEmpty);
    });

    test('the cap: 30 isolated risers print 24 figures, for the first 12 '
        'risers in (y, x) order', () {
      // 6 × 5 risers, each 60 px right of its own column axis and 70 px
      // below its own row axis (bays of 200 px): 60 × 0.02 = 1200 and
      // 70 × 0.02 = 1400 for every riser.
      final at = <(String, double, double)>[];
      for (var j = 0; j < 5; j++) {
        for (var i = 0; i < 6; i++) {
          at.add(('r${j}_$i', 100.0 + 200 * i + 60, 50.0 + 200 * j + 70));
        }
      }
      final big = ReferenceGrid(columns: [
        for (var i = 0; i < 6; i++) GridAxis('${i + 1}', 100.0 + 200 * i),
      ], rows: [
        for (var j = 0; j < 5; j++)
          GridAxis(String.fromCharCode(65 + j), 50.0 + 200 * j),
      ]);
      // Emission order reversed: the order is geometric, not the list's.
      final a = _lay(_risers(at.reversed.toList()),
          grid: big,
          extent: (minX: 0.0, minY: 0.0, maxX: 1400.0, maxY: 1200.0));
      expect(a.ties, hasLength(kPlanSettingOutMaxDims));
      expect(kPlanSettingOutMaxDims, 24);
      expect({
        for (final t in a.ties) t.anchorId
      }, {
        for (var j = 0; j < 2; j++)
          for (var i = 0; i < 6; i++) 'r${j}_$i',
      });
      expect({for (final t in a.ties) t.text}, {'1200', '1400'});
    });

    test('an element inside a detail boundary is left to its detail sheet; '
        'one in a keyed cluster is dimensioned here', () {
      const box = (minX: 120.0, minY: 160.0, maxX: 220.0, maxY: 260.0);
      final net = _risers(const [('r', 160, 200)]);
      expect(
          _lay(net, grid: grid, details: const [
            PlanDetailCallout(letter: 'A', rectPx: box, sheetRef: 'M-501'),
          ]).ties,
          isEmpty);
      expect(
          _lay(net, grid: grid, details: const [
            PlanDetailCallout(
                letter: 'A', rectPx: box, sheetRef: 'M-501', keyed: true),
          ]).ties,
          isNotEmpty);
    });
  });

  group('round K-4 — room labels', () {
    PlanRoomTag room(String name, double ax, double ay, double bx, double by,
            {double? area = 24, List<LabelBox> exclude = const []}) =>
        PlanRoomTag(
            name: name,
            areaM2: area,
            ax: ax,
            ay: ay,
            bx: bx,
            by: by,
            excludePx: exclude);
    const empty = Network();

    test('the name in capitals over the net area, centred in the room', () {
      final a = _lay(empty, rooms: [room('Office', 100, 100, 400, 300)]);
      final l = a.rooms.single;
      expect(l.name, 'OFFICE');
      expect(l.area, '24.0 m2');
      expect(roomAreaLabel(24), '24.0 m2');
      expect(l.nameSize, closeTo(_ts, 1e-9));
      expect(l.areaSize, closeTo(_fs, 1e-9));
      // Both lines are centred on the room's centre x = 250.
      expect(l.nameX + helveticaTextWidth(l.name, l.nameSize) / 2,
          closeTo(250, 1e-9));
      expect(l.areaX + helveticaTextWidth(l.area!, l.areaSize) / 2,
          closeTo(250, 1e-9));
      // The block (area line 1.05 fs, gap 0.15 ts, name line 1.05 ts) is
      // centred on y = -200: h = 1.05 × 7.0866 + 0.15 × 9 + 1.05 × 9
      // = 7.441 + 1.35 + 9.45 = 18.241; bottom = -209.120.
      const h = 1.05 * _fs + 0.15 * _ts + 1.05 * _ts;
      expect(h, closeTo(18.241, 1e-3));
      expect(l.areaY, closeTo(-200 - h / 2 + 0.25 * _fs, 1e-9));
      expect(l.nameY,
          closeTo(-200 - h / 2 + 1.05 * _fs + 0.15 * _ts + 0.25 * _ts, 1e-9));
      // The name stands above the area.
      expect(l.nameY, greaterThan(l.areaY + l.areaSize));
      expect(a.overlapCount, 0);
    });

    test('uncalibrated: the name only', () {
      final a = _lay(empty,
          mpp: null, rooms: [room('Lobby', 100, 100, 400, 300, area: null)]);
      expect(a.rooms.single.name, 'LOBBY');
      expect(a.rooms.single.area, isNull);
    });

    test('a room too small for its label prints none', () {
      // 'STORE ROOM' at 9 pt is wider than a 30 px room.
      final a = _lay(empty, rooms: [room('Store room', 100, 100, 130, 300)]);
      expect(a.rooms, isEmpty);
    });

    test('an office with a meeting room at its centre: the office label is '
        'outside the meeting room and both print', () {
      const inner = (minX: 300.0, minY: 250.0, maxX: 500.0, maxY: 350.0);
      final a = _lay(empty, rooms: [
        room('Office', 100, 100, 700, 500, area: 220, exclude: const [inner]),
        room('Meeting', 300, 250, 500, 350, area: 20),
      ]);
      expect({for (final l in a.rooms) l.name}, {'OFFICE', 'MEETING'});
      final office = a.rooms.firstWhere((l) => l.name == 'OFFICE');
      final meeting = a.rooms.firstWhere((l) => l.name == 'MEETING');
      // The meeting room keeps its own centre (400, -300).
      expect(meeting.nameX + helveticaTextWidth('MEETING', _ts) / 2,
          closeTo(400, 1e-9));
      // The office label took the first lattice point clear of the meeting
      // room: a quarter of the height UP, (400, -200).
      final ow = helveticaTextWidth('OFFICE', _ts);
      expect(office.nameX + ow / 2, closeTo(400, 1e-9));
      expect(office.areaY, greaterThan(-250)); // above the meeting room
    });

    test('two overlapping rooms of one size: neither excludes the other, '
        'each keeps its own centre', () {
      final a = _lay(empty, rooms: [
        room('East', 300, 100, 700, 300),
        room('West', 100, 100, 500, 300),
      ]);
      double cx(String n) {
        final l = a.rooms.firstWhere((r) => r.name == n);
        return l.nameX + helveticaTextWidth(n, _ts) / 2;
      }

      expect(cx('WEST'), closeTo(300, 1e-9));
      expect(cx('EAST'), closeTo(500, 1e-9));
    });

    test('a label never sits on a tag, a run or a grid line', () {
      // A run through the room's centre: the label steps to a lattice point.
      final net = Network(nodes: [
        _n('a', 100, 200),
        _n('b', 400, 200),
      ], edges: [
        _run('e', 'a', 'b'),
      ]);
      final a = _lay(net, rooms: [room('Office', 100, 100, 400, 300)]);
      final l = a.rooms.single;
      // A quarter of the height up: the block centre is at y = -150.
      const h = 1.05 * _fs + 0.15 * _ts + 1.05 * _ts;
      expect(l.areaY, closeTo(-150 - h / 2 + 0.25 * _fs, 1e-9));
      // A grid line through the centre does the same.
      final g = _lay(empty,
          grid: const ReferenceGrid(rows: [GridAxis('1', 200)]),
          rooms: [room('Office', 100, 100, 400, 300)]);
      expect(g.rooms.single.areaY, closeTo(-150 - h / 2 + 0.25 * _fs, 1e-9));
    });

    test('rooms are placed only by the final pass (not in a probe, not with '
        'the flag off)', () {
      final rooms = [room('Office', 100, 100, 400, 300)];
      expect(_lay(empty, rooms: rooms, probe: true).rooms, isEmpty);
      expect(_lay(empty, rooms: rooms, settingOut: false).rooms, isEmpty);
    });
  });

  group('round K-4 — nothing placed earlier moves; order independence', () {
    final b = office.buildOffice();
    final net = b.network;
    final sizing = autoSizeNetwork(net, const SizingContext(),
        leafDemand: const {},
        calibrationBySheet: b.calibrations,
        building: b.building);
    final lengths = <String, Length>{
      for (final e in net.edges)
        e.id: edgeLength(e, net,
            calibrationBySheet: b.calibrations, building: b.building),
    };
    final labels = composePlanEdgeLabels(
        net: net,
        sizeText: (e) => sizing[e.id] == null ? null : 'DN50',
        lengthOf: (e) => lengths[e.id]);
    final classes = {
      for (final e in net.edges)
        if (e.kind == EdgeKind.run) e.id: planLineClassFor(e, net, sizing),
    };

    ({double minX, double minY, double maxX, double maxY}) extentOf(
        String sheetId, int floor) {
      var x0 = double.infinity, y0 = double.infinity;
      var x1 = -double.infinity, y1 = -double.infinity;
      for (final n in net.nodes) {
        if (n.sheetId != sheetId || n.floorIndex != floor) continue;
        x0 = math.min(x0, n.x);
        y0 = math.min(y0, n.y);
        x1 = math.max(x1, n.x);
        y1 = math.max(y1, n.y);
      }
      return (minX: x0, minY: y0, maxX: x1, maxY: y1);
    }

    /// A 3 × 3 grid across the sheet's drawn extent.
    ReferenceGrid gridOf(
            ({double minX, double minY, double maxX, double maxY}) e) =>
        ReferenceGrid(columns: [
          for (var i = 0; i < 3; i++)
            GridAxis(String.fromCharCode(65 + i),
                e.minX + (e.maxX - e.minX) * i / 2),
        ], rows: [
          for (var j = 0; j < 3; j++)
            GridAxis('${j + 1}', e.minY + (e.maxY - e.minY) * j / 2),
        ]);

    PlanAnnotations lay(Network n, String sheetId, int floor,
        {bool probe = false,
        ReferenceGrid? grid,
        List<PlanRoomTag>? rooms,
        Map<String, PlanEdgeLabelText>? lab,
        Map<String, PlanLineClass>? cls}) {
      final e = extentOf(sheetId, floor);
      final mpp = b.calibrations[sheetId]!.metersPerPixel;
      // Plotted at 1 : 100: one paper mm is 0.1 m.
      final k = mpp * 10 * _u;
      return layoutPlanAnnotations(
        net: n,
        sheetId: sheetId,
        floorIndex: floor,
        map: (x, y) => (x: x * k, y: -y * k),
        unitsPerMm: _u,
        edgeLabels: lab ?? labels,
        grid: grid ?? gridOf(e),
        gridExtentPx: e,
        metersPerPixel: mpp,
        inlineServiceCodes: true,
        settingOut: true,
        settingOutProbe: probe,
        rooms: rooms ??
            [
              PlanRoomTag(
                  name: 'Floor plate',
                  areaM2: 400,
                  ax: e.minX,
                  ay: e.minY,
                  bx: e.maxX,
                  by: e.maxY),
            ],
        lineClasses: cls ?? classes,
      );
    }

    String sig(PlanAnnotations a) => [
          for (final t in a.ties)
            '${t.text}@${_n2(t.textX)},${_n2(t.textY)},${t.angleDeg},'
                '${t.kind.name}|${_n2(t.dimension.x1)},${_n2(t.dimension.y1)},'
                '${_n2(t.dimension.x2)},${_n2(t.dimension.y2)}',
          for (final r in a.rooms)
            '${r.name}@${_n2(r.nameX)},${_n2(r.nameY)}|${r.area}',
        ].join('\n');

    String earlier(PlanAnnotations a) => [
          for (final l in a.labels)
            '${l.kind.name}:${[for (final x in l.placement.lines) x.text].join('/')}'
                '@${_n2(l.placement.x)},${_n2(l.placement.y)},'
                '${l.placement.angleDeg.toStringAsFixed(1)}'
                '${l.placement.keyCircle == null ? '' : 'K'}',
          for (final m in a.upDown) '${m.text}@${_n2(m.x)},${_n2(m.y)}',
          for (final c in a.inlineCodes) '${c.text}@${_n2(c.x)},${_n2(c.y)}',
          'key:${a.keyTable?.texts.length}',
          'overlap:${a.overlapCount}',
        ].join('\n');

    test('labels, keys, UP/DN marks, the key table, inline codes and the '
        'overlap count are those of the layout without the pass', () {
      var figures = 0, rooms = 0;
      for (final sh in b.sheets) {
        final full = lay(net, sh.id, sh.floorIndex);
        final probe = lay(net, sh.id, sh.floorIndex, probe: true);
        expect(earlier(full), earlier(probe), reason: sh.name);
        expect(probe.ties, isEmpty);
        expect(probe.rooms, isEmpty);
        expect(full.ties.length, lessThanOrEqualTo(kPlanSettingOutMaxDims));
        for (final t in full.ties) {
          expect(RegExp(r'^\d+$').hasMatch(t.text), isTrue);
          expect(t.angleDeg == 0 || t.angleDeg == 90, isTrue);
        }
        figures += full.ties.length;
        rooms += full.rooms.length;
      }
      expect(figures, greaterThan(0));
      expect(rooms, greaterThan(0));
    });

    test('no figure overlaps a tag, an UP/DN mark, a key circle, an inline '
        'code or a foreign run', () {
      for (final sh in b.sheets) {
        final a = lay(net, sh.id, sh.floorIndex);
        final mpp = b.calibrations[sh.id]!.metersPerPixel;
        final k = mpp * 10 * _u;
        // The glyph quads of everything placed earlier.
        final quads = planKnockoutQuads(
            PlanAnnotations(
                labels: a.labels,
                upDown: a.upDown,
                inlineCodes: a.inlineCodes,
                keyTable: a.keyTable),
            padFactor: 0);
        for (final t in a.ties) {
          final fq = planKnockoutQuads(PlanAnnotations(ties: [t]),
                  padFactor: 0)
              .single;
          var fx0 = double.infinity, fy0 = double.infinity;
          var fx1 = -double.infinity, fy1 = -double.infinity;
          for (final (x, y) in fq) {
            fx0 = math.min(fx0, x);
            fy0 = math.min(fy0, y);
            fx1 = math.max(fx1, x);
            fy1 = math.max(fy1, y);
          }
          for (final q in quads) {
            var qx0 = double.infinity, qy0 = double.infinity;
            var qx1 = -double.infinity, qy1 = -double.infinity;
            for (final (x, y) in q) {
              qx0 = math.min(qx0, x);
              qy0 = math.min(qy0, y);
              qx1 = math.max(qx1, x);
              qy1 = math.max(qy1, y);
            }
            // Tags here are axis-parallel or rotated: when the bounds are
            // disjoint the quads are; a bounds overlap is tested exactly by
            // clipping the figure's own edges against the quad.
            if (fx0 >= qx1 || qx0 >= fx1 || fy0 >= qy1 || qy0 >= fy1) continue;
            for (var i = 0; i < 4; i++) {
              final (ax, ay) = fq[i];
              final (bx, by) = fq[(i + 1) % 4];
              final outside =
                  clipSegmentOutsideKnockouts(ax, ay, bx, by, [q]);
              final kept = outside.fold<double>(
                  0,
                  (s, p) =>
                      s +
                      math.sqrt(math.pow(p.$3 - p.$1, 2) +
                          math.pow(p.$4 - p.$2, 2)));
              final len =
                  math.sqrt(math.pow(bx - ax, 2) + math.pow(by - ay, 2));
              expect(kept, closeTo(len, 1e-6),
                  reason: '${sh.name}: figure ${t.text} enters a text');
            }
          }
          // No run of another edge passes through the figure.
          for (final e in net.edges) {
            if (e.kind != EdgeKind.run || e.id == t.anchorId) continue;
            final p = net.nodeById(e.fromId), q = net.nodeById(e.toId);
            if (p == null || q == null) continue;
            if (p.sheetId != sh.id ||
                q.sheetId != sh.id ||
                p.floorIndex != sh.floorIndex ||
                q.floorIndex != sh.floorIndex) {
              continue;
            }
            final outside = clipSegmentOutsideKnockouts(
                p.x * k, -p.y * k, q.x * k, -q.y * k, [fq]);
            final kept = outside.fold<double>(
                0,
                (s, o) =>
                    s +
                    math.sqrt(math.pow(o.$3 - o.$1, 2) +
                        math.pow(o.$4 - o.$2, 2)));
            final len = math.sqrt(math.pow((q.x - p.x) * k, 2) +
                math.pow((q.y - p.y) * k, 2));
            expect(kept, closeTo(len, 1e-6),
                reason: '${sh.name}: run ${e.id} through figure ${t.text}');
          }
        }
      }
    });

    test('shuffled nodes / edges / rooms / axes and renamed ids give the '
        'same figures and room labels (seeded)', () {
      // A synthetic floor (no tags, so nothing placed earlier depends on the
      // emission order): a shaft of three risers, two coincident risers of
      // two services, isolated risers, two plant items and main runs.
      final nodes = <NetNode>[];
      final edges = <NetEdge>[];
      void riser(String id, double x, double y, ServiceType s) {
        final (n, e) = _riserAt(id, x, y, s: s);
        nodes.addAll(n);
        edges.add(e);
      }

      riser('s1', 160, 200, ServiceType.coldWater);
      riser('s2', 172, 200, ServiceType.hotWater);
      riser('s3', 160, 212, ServiceType.drainage);
      riser('c1', 560, 300, ServiceType.coldWater);
      riser('c2', 560.2, 300.1, ServiceType.vent);
      riser('i1', 900, 150, ServiceType.rainwater);
      riser('i2', 380, 720, ServiceType.fireSprinkler);
      nodes.addAll([
        _n('p1', 700, 760,
            role: NodeRole.plant, component: NodeComponent.pump),
        _n('p2', 1040, 620,
            role: NodeRole.plant, component: NodeComponent.groundTank),
        _n('m1', 250, 450),
        _n('m2', 250, 900),
        _n('m3', 950, 900),
        _n('m4', 950, 450),
      ]);
      edges.addAll([
        _run('ma', 'm1', 'm2'),
        _run('mb', 'm2', 'm3'),
        _run('mc', 'm4', 'm3'),
      ]);
      final base0 = Network(nodes: nodes, edges: edges);
      const g0 = ReferenceGrid(columns: [
        GridAxis('A', 100),
        GridAxis('B', 500),
        GridAxis('C', 1000),
      ], rows: [
        GridAxis('1', 100),
        GridAxis('2', 500),
        GridAxis('3', 950),
      ]);
      const rooms0 = [
        PlanRoomTag(
            name: 'Hall',
            areaM2: 300,
            ax: 110,
            ay: 110,
            bx: 990,
            by: 940,
            excludePx: [(minX: 600.0, minY: 520.0, maxX: 980.0, maxY: 880.0)]),
        PlanRoomTag(
            name: 'Plant', areaM2: 55, ax: 600, ay: 520, bx: 980, by: 880),
      ];
      const cls0 = {
        'ma': PlanLineClass.main,
        'mb': PlanLineClass.main,
        'mc': PlanLineClass.main,
      };
      String s0(Network n, ReferenceGrid g, List<PlanRoomTag> r,
              Map<String, PlanLineClass> c) =>
          sig(_lay(n, grid: g, rooms: r, classes: c));
      final base = s0(base0, g0, rooms0, cls0);
      // Three risers' worth of figures at least, both rooms, the main runs.
      expect(RegExp(r'riser').allMatches(base).length, greaterThanOrEqualTo(6));
      expect(base, contains('mainRun'));
      expect(base, contains('plant'));
      expect(base, contains('HALL@'));
      expect(base, contains('PLANT@'));
      for (var seed = 1; seed <= 6; seed++) {
        final rnd = math.Random(seed);
        final ids = [for (final n in base0.nodes) n.id]..shuffle(rnd);
        final rename = {
          for (var i = 0; i < ids.length; i++) ids[i]: 'z${seed}_$i',
        };
        final eIds = [for (final e in base0.edges) e.id]..shuffle(rnd);
        final eRename = {
          for (var i = 0; i < eIds.length; i++) eIds[i]: 'y${seed}_$i',
        };
        // Every second RUN is reversed too (a riser keeps its sense).
        var k = 0;
        final newEdges = <NetEdge>[];
        for (final e in base0.edges) {
          final rev = e.kind == EdgeKind.run && (k++).isOdd;
          newEdges.add(NetEdge(
              id: eRename[e.id]!,
              fromId: rename[rev ? e.toId : e.fromId]!,
              toId: rename[rev ? e.fromId : e.toId]!,
              service: e.service,
              kind: e.kind));
        }
        final shuffled = Network(
          nodes: [
            for (final n in base0.nodes)
              NetNode(
                  id: rename[n.id]!,
                  sheetId: n.sheetId,
                  x: n.x,
                  y: n.y,
                  floorIndex: n.floorIndex,
                  role: n.role,
                  component: n.component),
          ]..shuffle(rnd),
          edges: newEdges..shuffle(rnd),
        );
        final got = s0(
            shuffled,
            ReferenceGrid(
                columns: [...g0.columns]..shuffle(rnd),
                rows: [...g0.rows]..shuffle(rnd)),
            [...rooms0]..shuffle(rnd),
            {for (final c in cls0.entries) eRename[c.key]!: c.value});
        expect(got, base, reason: 'seed $seed');
      }
    });
  });

  group('round K-4 — the plan PDF and DXF', () {
    // A riser 1.2 m right of column A and 3.0 m below row 1, a main CW run
    // from it, one room. 0.02 m/px.
    final (rn, re) = _riserAt('r', 160, 200);
    final net = Network(nodes: [
      ...rn,
      _n('b', 160, 700),
      _n('pump', 760, 700, role: NodeRole.plant, component: NodeComponent.pump),
    ], edges: [
      re,
      _run('m', 'r', 'b'),
      _run('k', 'b', 'pump'),
    ]);
    const grid = ReferenceGrid(
        columns: [GridAxis('A', 100), GridAxis('B', 500)],
        rows: [GridAxis('1', 50), GridAxis('2', 450)]);
    const rooms = [
      PlanRoomTag(
          name: 'Plant room',
          areaM2: 31.5,
          ax: 520,
          ay: 480,
          bx: 880,
          by: 640),
    ];
    const chrome = DrawingChrome(
        drawingNumber: 'M-101', legendServices: [ServiceType.coldWater]);
    const mpp = 0.02;
    const lengths = {'m': Length(10.0), 'k': Length(12.0)};

    String pdfOf({bool settingOut = true, ReferenceGrid? g = grid}) =>
        latin1.decode(planToPdf(
            net: net,
            sizing: const {},
            edgeLengths: lengths,
            sheetId: 's',
            floorIndex: 0,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            chrome: chrome,
            metersPerPixel: mpp,
            grid: g,
            settingOut: settingOut,
            rooms: settingOut ? rooms : const []));
    PlanSheetPlot plotOf({bool settingOut = true, ReferenceGrid? g = grid}) =>
        planSheetPlot(
            net: net,
            sheetId: 's',
            floorIndex: 0,
            projectName: 'P',
            sheetName: 'Lantai 1',
            dateString: '2026-11-28',
            chrome: chrome,
            metersPerPixel: mpp,
            grid: g,
            settingOut: settingOut)!;
    String dxfOf({bool settingOut = true, ReferenceGrid? g = grid}) =>
        networkToDxf(
            net: net,
            sizing: const {},
            sheetId: 's',
            floorIndex: 0,
            chrome: chrome,
            metersPerPixel: mpp,
            projectName: 'P',
            sheetPlot: plotOf(settingOut: settingOut, g: g),
            edgeLengths: lengths,
            grid: g,
            settingOut: settingOut,
            rooms: settingOut ? rooms : const []);

    test('a sheet with no grid and no room is byte-identical with the flag '
        'on or off', () {
      String pdf(bool on) => latin1.decode(planToPdf(
          net: net,
          sizing: const {},
          edgeLengths: lengths,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          chrome: chrome,
          metersPerPixel: mpp,
          settingOut: on));
      expect(pdf(true), pdf(false));
      String dxf(bool on) => networkToDxf(
          net: net,
          sizing: const {},
          sheetId: 's',
          floorIndex: 0,
          chrome: chrome,
          metersPerPixel: mpp,
          projectName: 'P',
          sheetPlot: plotOf(settingOut: on, g: null),
          edgeLengths: lengths,
          settingOut: on);
      expect(dxf(true), dxf(false));
      expect(dxf(true), isNot(contains(kDxfLayerRoomName)));
    });

    test('the bubble: a SOLID 0.25-grey circle on the annotation pen, its '
        'label at 7.09 pt centred by its measured width', () {
      final pdf = pdfOf();
      final f = plotOf().frame!;
      // Column A: the bubble centre sits the radius (9 pt) + the gap above
      // the top of the fitted extent, on the axis. The grid has columns AND
      // rows, so the gap is (2 x 9 + 1) / sqrt 2 - 9 = 4.4350 pt (the corner
      // bubbles A and 1 then stand 1 pt apart).
      final cx = f.tx(100),
          cy = f.ty(f.extent.minY) + 9 + (19 / math.sqrt2 - 9);
      final wA = helveticaTextWidth('A', _fs);
      // The dash is reset before the circles are stroked.
      final dash = pdf.indexOf('[8 3 2 3] 0 d');
      final solid = pdf.indexOf('[] 0 d', dash);
      final pen = pdf.indexOf(
          '0.25 0.25 0.25 RG ${pdfLineWidthOp(kLwAnnotationMm)}', dash);
      expect(dash, greaterThan(0));
      expect(solid, greaterThan(dash));
      expect(pen, greaterThan(solid));
      // The circle's first op: move to (cx + r, cy).
      expect(pdf.indexOf('${_n2(cx + 9)} ${_n2(cy)} m', pen),
          greaterThan(pen));
      expect(
          pdf,
          contains('BT /F1 7.09 Tf 0 0 0 rg '
              '${_n2(cx - wA / 2)} ${_n2(cy - 0.36 * _fs)} Td (A) Tj ET'));
      // Four bubbles: A, B, 1, 2.
      for (final l in ['A', 'B', '1', '2']) {
        expect(RegExp('BT /F1 7\\.09 Tf 0 0 0 rg [-\\d. ]+ Td \\($l\\) Tj ET')
            .allMatches(pdf)
            .length, 1, reason: l);
      }
    });

    test('a grid line is cut away under an annotation it would strike', () {
      // A text mark sat on column A: the line is stroked in two pieces that
      // stop short of the text's box.
      const mark = PlanMarks(texts: [PlanMarkText(96, 300, 3, 'NOTE')]);
      String pdf(PlanMarks m) => latin1.decode(planToPdf(
          net: net,
          sizing: const {},
          edgeLengths: lengths,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          chrome: chrome,
          metersPerPixel: mpp,
          grid: grid,
          extraMarks: m));
      final f = plotOf(settingOut: false).frame!;
      final x = _n2(f.tx(100));
      List<(double, double)> pieces(String p) => [
            for (final m in RegExp(
                    '^${RegExp.escape(x)} (-?[\\d.]+) m '
                    '${RegExp.escape(x)} (-?[\\d.]+) l S\$',
                    multiLine: true)
                .allMatches(p))
              (
                math.min(double.parse(m.group(1)!), double.parse(m.group(2)!)),
                math.max(double.parse(m.group(1)!), double.parse(m.group(2)!)),
              )
          ]..sort((a, b) => a.$1.compareTo(b.$1));
      // The mark's text box: baseline at ty(300), text height 3 mm
      // (8.504 pt), cut from 0.25 + 0.15 heights below the baseline to
      // 0.8 + 0.15 above it.
      const h = 3 * _u;
      final lo = f.ty(300) - 0.4 * h, hi = f.ty(300) + 0.95 * h;
      bool strokedAcross(List<(double, double)> ps) =>
          ps.any((p) => p.$1 < lo + 0.02 && p.$2 > hi - 0.02);
      // Without the mark the line is stroked straight across that span.
      expect(strokedAcross(pieces(pdf(PlanMarks.empty))), isTrue);
      final cut = pieces(pdf(mark));
      expect(strokedAcross(cut), isFalse);
      expect(cut.length, pieces(pdf(PlanMarks.empty)).length + 1);
      // One piece ends at the box's lower edge, the next starts at its upper.
      expect(cut.any((p) => (p.$2 - lo).abs() < 0.01), isTrue);
      expect(cut.any((p) => (p.$1 - hi).abs() < 0.01), isTrue);
    });

    test('PDF strings == DXF strings and angles for the figures, the rooms '
        'and the bubbles', () {
      final pdf = pdfOf();
      final ents = _dxfEntities(dxfOf());
      // Figures.
      final dims = [
        for (final t in ents)
          if (t['0'] == 'TEXT' && t['8'] == kDxfLayerDims) t
      ];
      expect(dims, isNotEmpty);
      final dxfFigures = [
        for (final t in dims) '${t['1']}@${t['50'] == null ? 0 : 90}'
      ]..sort();
      for (final t in dims) {
        expect(RegExp(r'^\d+$').hasMatch(t['1']!), isTrue);
        expect(t['50'] == null || t['50'] == '90.0', isTrue);
      }
      final pdfFigures = [
        // Upright: `Td`; at 90°: the text matrix `0.00 1.00 -1.00 0.00`.
        for (final m in RegExp(
                r'BT /F1 7\.09 Tf 0 0 0 rg (-?[\d.]+ -?[\d.]+ Td|'
                r'0\.00 1\.00 -1\.00 0\.00 -?[\d.]+ -?[\d.]+ Tm) '
                r'\((\d+)\) Tj ET')
            .allMatches(pdf))
          // A bubble label ('1', '2') is a digit string too: bubbles are
          // matched separately below, by the strings the DXF grid layer has.
          '${m.group(2)}@${m.group(1)!.endsWith('Tm') ? 90 : 0}'
      ]..sort();
      final bubbles = [
        for (final t in ents)
          if (t['0'] == 'TEXT' && t['8'] == kDxfLayerGrid) t['1']!
      ]..sort();
      expect(bubbles, ['1', '2', 'A', 'B']);
      expect(
          ents.where((t) => t['0'] == 'CIRCLE' && t['8'] == kDxfLayerGrid),
          hasLength(4));
      for (final t in ents) {
        if (t['0'] == 'CIRCLE' && t['8'] == kDxfLayerGrid) {
          expect(t['6'], 'CONTINUOUS');
        }
      }
      final digitBubbles = [
        for (final l in bubbles)
          if (RegExp(r'^\d+$').hasMatch(l)) '$l@0'
      ];
      expect(pdfFigures, [...dxfFigures, ...digitBubbles]..sort());
      // The riser: (160 - 100) × 0.02 = 1200 to column A (horizontal); the
      // pump: (700 - 450) × 0.02 = 5000 to row 2 (vertical, read at 90°).
      expect(dxfFigures, containsAll(['1200@0', '5000@90']));
      // Rooms: the name and the area on A-AREA-IDEN, both in the PDF.
      final roomTexts = [
        for (final t in ents)
          if (t['0'] == 'TEXT' && t['8'] == kDxfLayerRoomName) t['1']!
      ];
      expect(roomTexts, ['PLANT ROOM', '31.5 m2']);
      expect(pdf, contains('(PLANT ROOM) Tj'));
      expect(pdf, contains('(31.5 m2) Tj'));
      // The layer is declared (with its pen) only because a room printed.
      final dxf = dxfOf();
      expect(dxf, contains('LINEWEIGHT $kDxfLayerRoomName = 0.18 mm'));
      expect(dxfOf(settingOut: false), isNot(contains(kDxfLayerRoomName)));
    });

    test('the DXF figure sits where the PDF figure sits (one layout)', () {
      final f = plotOf().frame!;
      final ents = _dxfEntities(dxfOf());
      final pdf = pdfOf();
      const mmPerPx = mpp * 1000;
      for (final t in ents) {
        if (t['0'] != 'TEXT' || t['8'] != kDxfLayerDims) continue;
        final x = f.tx(double.parse(t['10']!) / mmPerPx);
        final y = f.ty(-double.parse(t['20']!) / mmPerPx);
        final rotated = t['50'] != null;
        final op = rotated
            ? '0.00 1.00 -1.00 0.00 ${_n2(x)} ${_n2(y)} Tm (${t['1']}) Tj ET'
            : '${_n2(x)} ${_n2(y)} Td (${t['1']}) Tj ET';
        expect(pdf, contains(op), reason: '${t['1']}');
      }
    });

    test('the legend states the setting-out note only with the flag, a grid '
        'and a calibration', () {
      final note = const DrawingStrings().note(DwgText.settingOutNote);
      expect(note, 'DIMENSI SETTING-OUT DALAM mm DARI AS TERDEKAT');
      expect(const DrawingStrings(DrawingLanguage.english)
          .note(DwgText.settingOutNote),
          'SETTING-OUT DIMENSIONS IN mm FROM NEAREST GRID LINE');
      expect(pdfOf(), contains('($note) Tj'));
      expect(pdfOf(settingOut: false), isNot(contains(note)));
      expect(pdfOf(g: null), isNot(contains(note)));
      expect(dxfOf(), contains(note));
      expect(dxfOf(settingOut: false), isNot(contains(note)));
      expect(
          planSettingOutNote(grid: grid, metersPerPixel: null), isNull);
      expect(
          planSettingOutNote(
              grid: const ReferenceGrid(), metersPerPixel: mpp),
          isNull);
    });
  });

  group('round K-4 — one result in every frame', () {
    test('mapPlanAnnotations carries the angle, the anchor, the kind, the '
        'bubble text height and the rooms', () {
      const grid = ReferenceGrid(
          columns: [GridAxis('A', 100)], rows: [GridAxis('1', 50)]);
      final a = _lay(_risers(const [('r', 160, 200)]),
          grid: grid,
          rooms: const [
            PlanRoomTag(
                name: 'Hall', areaM2: 50, ax: 300, ay: 300, bx: 700, by: 600),
          ]);
      final m = mapPlanAnnotations(a, k: 2, ox: 10, oy: -5);
      expect(m.ties, hasLength(a.ties.length));
      for (var i = 0; i < a.ties.length; i++) {
        final s = a.ties[i], d = m.ties[i];
        expect(d.angleDeg, s.angleDeg);
        expect(d.anchorId, s.anchorId);
        expect(d.kind, s.kind);
        expect(d.text, s.text);
        expect(d.textX, closeTo(10 + 2 * s.textX, 1e-9));
        expect(d.textY, closeTo(-5 + 2 * s.textY, 1e-9));
        expect(d.textSize, closeTo(2 * s.textSize, 1e-9));
        expect(d.extensions, hasLength(s.extensions.length));
      }
      expect(m.grid.first.textSize, closeTo(2 * a.grid.first.textSize, 1e-9));
      final r = a.rooms.single, q = m.rooms.single;
      expect(q.name, r.name);
      expect(q.area, r.area);
      expect(q.nameX, closeTo(10 + 2 * r.nameX, 1e-9));
      expect(q.areaY, closeTo(-5 + 2 * r.areaY, 1e-9));
      expect(q.nameSize, closeTo(2 * r.nameSize, 1e-9));
      expect(m.settingOutSkipped, a.settingOutSkipped);
    });

    test('a figure at 90° is knocked out at its rotation; a room label is a '
        'knockout too', () {
      const t = PlanTieDimension(
          axisExtension: null,
          riserExtension: null,
          dimension: (x1: 0, y1: 0, x2: 0, y2: 100),
          ticks: [],
          text: '3000',
          textX: 50,
          textY: 20,
          textSize: 10,
          angleDeg: 90);
      final q = planKnockoutQuads(const PlanAnnotations(ties: [t]),
              padFactor: 0)
          .single;
      // Rotated 90°: the text runs UP from (50, 20) for its width
      // (4 × 5.56 = 22.24) and its cap side lies to the LEFT (-x): the quad
      // spans x in [50 - 8, 50 + 2.5], y in [20, 42.24].
      final xs = [for (final p in q) p.$1], ys = [for (final p in q) p.$2];
      expect(xs.reduce(math.min), closeTo(42, 1e-9));
      expect(xs.reduce(math.max), closeTo(52.5, 1e-9));
      expect(ys.reduce(math.min), closeTo(20, 1e-9));
      expect(ys.reduce(math.max), closeTo(42.24, 1e-9));
      const room = PlanRoomLabel(
          name: 'HALL',
          nameX: 0,
          nameY: 10,
          nameSize: 9,
          area: '50.0 m2',
          areaX: 0,
          areaY: 0,
          areaSize: 7);
      expect(planKnockoutQuads(const PlanAnnotations(rooms: [room])),
          hasLength(2));
    });
  });
}
