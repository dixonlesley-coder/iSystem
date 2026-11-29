// Consultant-draft round C (2026-11-28) — inline service letters: a
// single-line plan run long enough carries its service code (CW / HW / D …)
// in a gap of the line, placed LAST by the shared plan layout only where the
// reservation is clear, and the plan PDF and DXF draw the same gaps and the
// same text from that one layout result.
import 'dart:convert';
import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart';
import 'package:mechx_engine/report/dxf_export.dart';
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_pdf_export.dart';
import 'package:mechx_engine/report/plan_symbols.dart';
import 'package:mechx_engine/report/riser_tags.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

import 'reference/office.dart' as office;
import 'reference/reference_building.dart';

/// Output units per paper millimetre of the plan PDF (points).
const double _u = 1 / kPlanPaperMmPerPt;
const double _ts = kPlanLabelTextMm * _u; // 9 pt

NetNode _n(String id, double x, double y,
        {NodeRole role = NodeRole.main, NodeComponent? component}) =>
    NetNode(
        id: id,
        sheetId: 's',
        x: x,
        y: y,
        floorIndex: 0,
        role: role,
        component: component);

NetEdge _e(String id, String a, String b,
        {ServiceType s = ServiceType.coldWater,
        EdgeKind kind = EdgeKind.run}) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: kind);

PlanAnnotations _lay(Network net,
        {bool on = true,
        Map<String, String> flow = const {},
        List<LabelBox> occupied = const [],
        ReferenceGrid? grid,
        Map<String, PlanEdgeLabelText> labels = const {},
        Map<String, double> halfWidths = const {}}) =>
    layoutPlanAnnotations(
        net: net,
        sheetId: 's',
        floorIndex: 0,
        map: (x, y) => (x: x, y: y),
        unitsPerMm: _u,
        edgeLabels: labels,
        occupied: occupied,
        grid: grid,
        gridExtentPx: grid == null
            ? null
            : (minX: -500.0, minY: -500.0, maxX: 500.0, maxY: 500.0),
        flowFromIds: flow,
        runHalfWidths: halfWidths,
        inlineServiceCodes: on);

/// The station (output units from the run's a end) and the half gap of [c].
({double s, double half}) _station(PlanInlineCode c, double len) =>
    (s: (c.t0 + c.t1) / 2 * len, half: (c.t1 - c.t0) / 2 * len);

/// The printed glyph quad of [c] (Helvetica advance, 0.12 em below the
/// baseline to the 0.72 em cap height — the pre-check's own glyph model).
List<(double, double)> _glyphQuad(PlanInlineCode c) {
  final r = c.angleDeg * math.pi / 180;
  final ux = math.cos(r), uy = math.sin(r);
  final vx = -uy, vy = ux;
  final adv = helveticaTextWidth(c.text, c.textSize);
  return [
    for (final (t, v) in [
      (0.0, -0.12),
      (adv, -0.12),
      (adv, 0.72),
      (0.0, 0.72),
    ])
      (c.x + ux * t + vx * v * c.textSize, c.y + uy * t + vy * v * c.textSize),
  ];
}

void main() {
  group('consultant-draft round C — inline service codes', () {
    test('the gap helper: no code keeps the one whole segment', () {
      final s = planRunSegmentsWithGaps(1.25, 2.5, 7.75, 9.125, const []);
      expect(s, [(x1: 1.25, y1: 2.5, x2: 7.75, y2: 9.125)]);
      const c = PlanInlineCode(
          edgeId: 'e',
          x: 0,
          y: 0,
          angleDeg: 0,
          text: 'CW',
          textSize: 9,
          t0: 0.3,
          t1: 0.4);
      final p = planRunSegmentsWithGaps(0, 0, 100, 0, const [c]);
      expect(p, [
        (x1: 0.0, y1: 0.0, x2: 30.0, y2: 0.0),
        (x1: 40.0, y1: 0.0, x2: 100.0, y2: 0.0),
      ]);
    });

    // Round L-8 — a square drawing splits a pipe into legs: the fallback
    // pass reads the bent pipe's DEVELOPED length.
    test('a bent pipe of 30 mm in two 15 mm legs gets its one code; a '
        '20 mm one and a lone 15 mm run get none', () {
      // 15 mm of paper in output units (the regular minimum is 25 mm).
      const leg = 15 * _u;
      Network bent(double l) => Network(nodes: [
            _n('a', 0, 0, component: NodeComponent.pump),
            _n('k', l, 0),
            _n('b', l, l, component: NodeComponent.groundTank),
          ], edges: [
            _e('e1', 'a', 'k'),
            _e('e2', 'k', 'b'),
          ]);
      final codes = _lay(bent(leg)).inlineCodes;
      expect(codes, hasLength(1));
      expect(codes.single.text, 'CW');
      // The whole gap lies inside its leg.
      expect(codes.single.t0, greaterThan(0));
      expect(codes.single.t1, lessThan(1));
      // 10 + 10 mm developed: below the 25 mm minimum.
      expect(_lay(bent(10 * _u)).inlineCodes, isEmpty);
      // A lone straight 15 mm run is no bent pipe.
      final lone = Network(nodes: [
        _n('a', 0, 0, component: NodeComponent.pump),
        _n('b', leg, 0, component: NodeComponent.groundTank),
      ], edges: [
        _e('e1', 'a', 'b'),
      ]);
      expect(_lay(lone).inlineCodes, isEmpty);
      // A sheet that already codes the service leaves the short legs alone.
      final withLong = Network(nodes: [
        ...bent(leg).nodes,
        _n('c', 0, 300, component: NodeComponent.pump),
        _n('d', 200, 300, component: NodeComponent.groundTank),
      ], edges: [
        ...bent(leg).edges,
        _e('e3', 'c', 'd'),
      ]);
      expect([for (final c in _lay(withLong).inlineCodes) c.edgeId], ['e3']);
    });

    test('flag off: no code; flag on: a long run gets its code at 1/3', () {
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', 200, 0),
      ], edges: [
        _e('m', 'A', 'B', s: ServiceType.hotWater),
      ]);
      expect(_lay(net, on: false).inlineCodes, isEmpty);
      final ann = _lay(net);
      expect(ann.inlineCodes, hasLength(1));
      final c = ann.inlineCodes.single;
      expect(c.text, riserServiceCode(ServiceType.hotWater));
      expect(c.text, 'HW');
      expect(c.textSize, closeTo(_ts, 1e-9));
      expect(_station(c, 200).s, closeTo(200 / 3, 1e-9));
      // The gap: the code's width + 0.3 text sizes each side.
      expect(_station(c, 200).half,
          closeTo(helveticaTextWidth('HW', _ts) / 2 + 0.3 * _ts, 1e-9));
    });

    test('a run shorter than 25 paper mm gets none', () {
      const short = 24.9 * _u, long = 25.1 * _u;
      for (final (len, want) in [(short, 0), (long, 1)]) {
        final net = Network(
            nodes: [_n('A', 0, 0), _n('B', len, 0)],
            edges: [_e('m', 'A', 'B')]);
        expect(_lay(net).inlineCodes, hasLength(want), reason: 'L = $len');
      }
    });

    test('a long run gets one code per 60 paper mm', () {
      const len = 130 * _u; // floor(130 / 60) = 2 stations
      final net = Network(
          nodes: [_n('A', 0, 0), _n('B', len, 0)], edges: [_e('m', 'A', 'B')]);
      final codes = _lay(net).inlineCodes;
      expect(codes, hasLength(2));
      expect(_station(codes[0], len).s, closeTo(len * (1 / 3) / 2, 1e-9));
      expect(_station(codes[1], len).s, closeTo(len * (4 / 3) / 2, 1e-9));
    });

    test('a foreign run crossing the 1/3 station pushes the code aside', () {
      const len = 240.0;
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', len, 0),
        _n('C', len / 3, -40),
        _n('D', len / 3, 40),
      ], edges: [
        _e('m', 'A', 'B'),
        _e('x', 'C', 'D', s: ServiceType.drainage),
      ]);
      final codes = _lay(net).inlineCodes.where((c) => c.edgeId == 'm');
      expect(codes, hasLength(1));
      final st = _station(codes.single, len);
      // Off the crossing (x = 80) by the gap and the run clearance.
      expect((st.s - len / 3).abs(), greaterThan(st.half));
      expect(st.s, closeTo(len * (1 / 3 - 0.08), 1e-9));
    });

    test('an occupied box and a grid line at the station push it aside', () {
      const len = 240.0;
      final net = Network(
          nodes: [_n('A', 0, 0), _n('B', len, 0)], edges: [_e('m', 'A', 'B')]);
      final boxed = _lay(net, occupied: [
        (minX: 76.0, minY: -5.0, maxX: 84.0, maxY: 5.0),
      ]).inlineCodes.single;
      final sb = _station(boxed, len);
      expect(sb.s - sb.half >= 84 || sb.s + sb.half <= 76, isTrue);
      final gl = _lay(net,
          grid: const ReferenceGrid(columns: [GridAxis('1', len / 3)]));
      final gridded = gl.inlineCodes.single;
      final sg = _station(gridded, len);
      expect((sg.s - len / 3).abs(), greaterThan(sg.half));
    });

    test('a code never sits in its own flow chevron window', () {
      const len = 240.0;
      final net = Network(
          nodes: [_n('A', 0, 0), _n('B', len, 0)], edges: [_e('m', 'A', 'B')]);
      // Flow from B: the chevron is 2/3 from B — the 1/3 point from A.
      final c = _lay(net, flow: const {'m': 'B'}).inlineCodes.single;
      final st = _station(c, len);
      final sUp = len - st.s;
      const pt = kPlanPaperMmPerPt * _u;
      expect((sUp - len * 2 / 3).abs(),
          greaterThanOrEqualTo(5 * pt + st.half + 2 * pt));
      // Flow from A: the chevron is at 2/3, the 1/3 station is clear.
      final c2 = _lay(net, flow: const {'m': 'A'}).inlineCodes.single;
      expect(_station(c2, len).s, closeTo(len / 3, 1e-9));
    });

    test('a double-line duct and a riser carry no code', () {
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', 240, 0),
        _n('R', 0, 100),
        const NetNode(id: 'R2', sheetId: 's', x: 0, y: 100, floorIndex: 1),
      ], edges: [
        _e('d', 'A', 'B', s: ServiceType.duct),
        _e('r', 'R', 'R2', kind: EdgeKind.riser),
      ]);
      expect(_lay(net, halfWidths: const {'d': 4}).inlineCodes, isEmpty);
      expect(_lay(net).inlineCodes.map((c) => c.edgeId), ['d']);
    });

    test('the gap clears the glyph quad, upright on any bearing', () {
      for (final deg in [0.0, 30.0, 90.0, 135.0, 180.0, 250.0, 300.0]) {
        final r = deg * math.pi / 180;
        const len = 240.0;
        final net = Network(nodes: [
          _n('A', 0, 0),
          _n('B', len * math.cos(r), len * math.sin(r)),
        ], edges: [
          _e('m', 'A', 'B', s: ServiceType.rainwater)
        ]);
        final c = _lay(net).inlineCodes.single;
        // Readable: never upside down.
        expect(c.angleDeg, inExclusiveRange(-90.0001, 90.0001));
        final ux = math.cos(r), uy = math.sin(r);
        // Every glyph corner projects inside the gap along the run, and the
        // drawn pieces stay out of it.
        for (final (x, y) in _glyphQuad(c)) {
          final s = x * ux + y * uy;
          expect(s, greaterThan(c.t0 * len), reason: '$deg°');
          expect(s, lessThan(c.t1 * len), reason: '$deg°');
        }
        final pieces = planRunSegmentsWithGaps(0, 0, len * ux, len * uy, [c]);
        expect(pieces, hasLength(2));
        for (final p in pieces) {
          for (final (x, y) in [(p.x1, p.y1), (p.x2, p.y2)]) {
            final s = x * ux + y * uy;
            expect(s <= c.t0 * len + 1e-9 || s >= c.t1 * len - 1e-9, isTrue);
          }
        }
        // The cap-height centre sits on the line.
        final q = _glyphQuad(c);
        final mx = (q[0].$1 + q[2].$1) / 2, my = (q[0].$2 + q[2].$2) / 2;
        final off = (-uy * mx + ux * my).abs();
        expect(off, lessThan(0.25 * c.textSize), reason: '$deg°');
      }
    });

    test('mapPlanAnnotations carries the codes (k-scaled, gap unchanged)', () {
      final net = Network(
          nodes: [_n('A', 0, 0), _n('B', 240, 0)], edges: [_e('m', 'A', 'B')]);
      final a = _lay(net);
      final m = mapPlanAnnotations(a, k: 2, ox: 10, oy: -5);
      final c = a.inlineCodes.single, d = m.inlineCodes.single;
      expect(d.edgeId, c.edgeId);
      expect(d.text, c.text);
      expect(d.x, closeTo(10 + 2 * c.x, 1e-9));
      expect(d.y, closeTo(-5 + 2 * c.y, 1e-9));
      expect(d.textSize, closeTo(2 * c.textSize, 1e-9));
      expect(d.angleDeg, c.angleDeg);
      expect((d.t0, d.t1), (c.t0, c.t1));
    });

    group('on the reference office', () {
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

      PlanAnnotations lay(ReferenceSheet sh, bool on) => layoutPlanAnnotations(
            net: net,
            sheetId: sh.id,
            floorIndex: sh.floorIndex,
            map: (x, y) => (x: x * 0.5, y: -y * 0.5),
            unitsPerMm: _u,
            edgeLabels: labels,
            flowFromIds: {
              for (final MapEntry(:key, :value) in sizing.entries)
                if (value.flowFromId case final f?) key: f,
            },
            inlineServiceCodes: on,
          );

      test('earlier labels, marks, keys and the overlap count are unchanged',
          () {
        var codes = 0;
        for (final sh in b.sheets) {
          final off = lay(sh, false), on = lay(sh, true);
          codes += on.inlineCodes.length;
          expect(on.overlapCount, off.overlapCount, reason: sh.name);
          expect(on.labels.length, off.labels.length, reason: sh.name);
          for (var i = 0; i < on.labels.length; i++) {
            final p = on.labels[i].placement, q = off.labels[i].placement;
            expect((p.x, p.y, p.angleDeg), (q.x, q.y, q.angleDeg),
                reason: '${sh.name} ${on.labels[i].id}');
            expect([for (final l in p.lines) l.text],
                [for (final l in q.lines) l.text]);
            expect(p.keyCircle, q.keyCircle);
          }
          expect([for (final m in on.upDown) (m.x, m.y)],
              [for (final m in off.upDown) (m.x, m.y)]);
          expect(on.keyTable?.texts, off.keyTable?.texts);
        }
        expect(codes, greaterThan(0), reason: 'the property is not vacuous');
      });

      test('no code is crossed by another run or lies on a tag', () {
        var checked = 0;
        for (final sh in b.sheets) {
          final ann = lay(sh, true);
          for (final c in ann.inlineCodes) {
            checked++;
            final q = _glyphQuad(c);
            for (final e in net.edges) {
              if (e.kind != EdgeKind.run || e.id == c.edgeId) continue;
              final a = net.nodeById(e.fromId)!, d = net.nodeById(e.toId)!;
              if (a.sheetId != sh.id || d.sheetId != sh.id) continue;
              if (a.floorIndex != sh.floorIndex) continue;
              expect(
                  _segCrossesQuad(
                      a.x * 0.5, -a.y * 0.5, d.x * 0.5, -d.y * 0.5, q),
                  isFalse,
                  reason: '${sh.name}: ${e.id} through ${c.edgeId} ${c.text}');
            }
            for (final l in ann.labels) {
              for (final line in l.placement.lines) {
                final r = l.placement.angleDeg * math.pi / 180;
                final tq = _glyphQuad(PlanInlineCode(
                    edgeId: '',
                    x: line.x,
                    y: line.y,
                    angleDeg: l.placement.angleDeg,
                    text: line.text,
                    textSize: l.textSize,
                    t0: 0,
                    t1: 0));
                expect(_quadsOverlap(q, tq), isFalse,
                    reason: '${sh.name}: ${c.text} on "${line.text}" ($r)');
              }
            }
          }
        }
        expect(checked, greaterThan(0));
      });
    });

    test('PDF pieces + strings equal the DXF LINE pieces + TEXT strings', () {
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', 3000, 0),
        _n('C', 3000, 1500),
        _n('W', 3000, 1600),
      ], edges: [
        _e('m', 'A', 'B'),
        _e('n', 'B', 'C', s: ServiceType.drainage),
        _e('w', 'C', 'W'),
      ]);
      const chrome = DrawingChrome(
          drawingNumber: 'M-101',
          legendServices: [ServiceType.coldWater, ServiceType.drainage]);
      const mpp = 0.005;
      // Consultant-draft round F — both formats get the SAME §10 lengths (the
      // DXF otherwise falls back to the calibrated length and tags runs the
      // PDF leaves untagged; a code keeps a margin from tags, so the two
      // inputs must match as they do in every real export).
      const lengths = {
        'm': Length(15.0),
        'n': Length(7.5),
        'w': Length(0.5),
      };
      final pdf = latin1.decode(planToPdf(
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
          inlineServiceCodes: true));
      final plot = planSheetPlot(
          net: net,
          sheetId: 's',
          floorIndex: 0,
          projectName: 'P',
          sheetName: 'Lantai 1',
          dateString: '2026-11-28',
          chrome: chrome,
          metersPerPixel: mpp,
          inlineServiceCodes: true)!;
      final dxf = networkToDxf(
          net: net,
          sizing: const {},
          sheetId: 's',
          floorIndex: 0,
          chrome: chrome,
          metersPerPixel: mpp,
          projectName: 'P',
          sheetPlot: plot,
          edgeLengths: lengths,
          inlineServiceCodes: true);
      // Strings: the service codes each format prints (runs + legend).
      final codeSet = {for (final s in ServiceType.values) riserServiceCode(s)};
      final pdfCodes = [
        for (final m in RegExp(r'\(([A-Z]{1,2})\) Tj').allMatches(pdf))
          if (codeSet.contains(m.group(1))) m.group(1)!
      ]..sort();
      final ents = _dxfEntities(dxf);
      final dxfCodes = [
        for (final t in ents)
          if (t['0'] == 'TEXT' && codeSet.contains(t['1'])) t['1']!
      ]..sort();
      expect(pdfCodes, isNotEmpty);
      expect(pdfCodes, dxfCodes);
      // The run m (CW) and n (D) are long enough for a code; w is not.
      expect(pdfCodes.where((c) => c == 'CW').length, greaterThanOrEqualTo(2));
      // Pieces: every DXF run LINE maps to a PDF segment (page points).
      final f = plot.frame!;
      const mmPerPx = mpp * 1000;
      double px(double xMm) => f.tx(xMm / mmPerPx);
      double py(double yMm) => f.ty(-yMm / mmPerPx);
      final pdfSegs = [
        for (final m in RegExp(
                r'^(-?[\d.]+) (-?[\d.]+) m (-?[\d.]+) (-?[\d.]+) l S$',
                multiLine: true)
            .allMatches(pdf))
          [for (var i = 1; i <= 4; i++) double.parse(m.group(i)!)]
      ];
      var runLines = 0;
      for (final t in ents) {
        if (t['0'] != 'LINE') continue;
        final layer = t['8']!;
        if (!(layer.startsWith(dxfLayerNameFor(ServiceType.coldWater)) ||
            layer.startsWith(dxfLayerNameFor(ServiceType.drainage)))) {
          continue;
        }
        runLines++;
        final want = [
          px(double.parse(t['10']!)),
          py(double.parse(t['20']!)),
          px(double.parse(t['11']!)),
          py(double.parse(t['21']!)),
        ];
        expect(
            pdfSegs.any((s) => [
                  for (var i = 0; i < 4; i++) (s[i] - want[i]).abs()
                ].every((d) => d < 0.02)),
            isTrue,
            reason: 'DXF line $want has no PDF twin');
      }
      // Each inline code cuts its run once more; the 0.5 m stub w (shorter
      // than 25 paper mm at the plotted scale) is whole.
      final inline = [
        for (final t in ents)
          if (t['0'] == 'TEXT' &&
              t['8'] == kDxfLayerAnno &&
              codeSet.contains(t['1']))
            t
      ];
      expect(inline, isNotEmpty);
      expect(runLines, 3 + inline.length);
    });

    test('the legend swatch widens to 34 pt and shows the code in a gap', () {
      const chrome = DrawingChrome(
          drawingNumber: 'M-101', legendServices: [ServiceType.coldWater]);
      final off = pdfLegendBox(chrome, originX: 0, originY: 0)!;
      final on =
          pdfLegendBox(chrome, originX: 0, originY: 0, inlineCodes: true)!;
      expect(on.maxX - off.maxX, closeTo(kLegendSwatchInlinePt - 18, 1e-9));
      expect(
          pdfLegend(chrome, originX: 0, originY: 0), isNot(contains('(CW)')));
      final ops = pdfLegend(chrome, originX: 0, originY: 0, inlineCodes: true);
      expect(ops, contains('(CW) Tj'));
      final gap = legendInlineCodeGapPt(ServiceType.coldWater);
      final g0 = (kLegendSwatchInlinePt - gap) / 2;
      expect(ops, contains('0.00 3.00 m ${_fmt(g0)} 3.00 l S'));
    });
  });
}

String _fmt(double v) => v.toStringAsFixed(2);

/// The DXF ENTITIES as group-code maps (last value per code).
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

bool _segCrossesQuad(
    double x1, double y1, double x2, double y2, List<(double, double)> q) {
  for (var i = 0; i <= 200; i++) {
    final t = i / 200;
    final x = x1 + (x2 - x1) * t, y = y1 + (y2 - y1) * t;
    var sign = 0;
    var inside = true;
    for (var k = 0; k < 4; k++) {
      final (ax, ay) = q[k];
      final (bx, by) = q[(k + 1) % 4];
      final c = (bx - ax) * (y - ay) - (by - ay) * (x - ax);
      final s = c > 0 ? 1 : -1;
      if (sign != 0 && s != sign) {
        inside = false;
        break;
      }
      sign = s;
    }
    if (inside) return true;
  }
  return false;
}

bool _quadsOverlap(List<(double, double)> a, List<(double, double)> b) {
  for (final poly in [a, b]) {
    for (var i = 0; i < 4; i++) {
      final (x1, y1) = poly[i];
      final (x2, y2) = poly[(i + 1) % 4];
      final nx = -(y2 - y1), ny = x2 - x1;
      double lo(List<(double, double)> p) =>
          p.map((v) => v.$1 * nx + v.$2 * ny).reduce(math.min);
      double hi(List<(double, double)> p) =>
          p.map((v) => v.$1 * nx + v.$2 * ny).reduce(math.max);
      if (hi(a) <= lo(b) + 1e-9 || hi(b) <= lo(a) + 1e-9) return false;
    }
  }
  return true;
}
