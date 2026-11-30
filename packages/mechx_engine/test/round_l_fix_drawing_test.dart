// Round L fix round (2026-11-28) — the drawing rules the two reviews of the
// square reference redraw asked for:
//   * detail windows: no boundary cuts a drawn symbol or rides on a run,
//     congruent units get congruent windows;
//   * the riser: a VTR mark never touches a neighbouring pipe, fixture
//     terminals carry their names (not key circles).
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:test/test.dart';

import 'reference/shophouse.dart';

void main() {
  group('planDetailClusterRects', () {
    test(
        'a boundary within the run clearance of a parallel run moves '
        'outward until the run is that far inside', () {
      // One seed at (10, 10), margin 4: the box is 6..14 square.
      // A vertical run at x = 5.5, y 0..20, is 0.5 from the left edge
      // (clearance 2): the left edge moves to 5.5 - 2 = 3.5.
      // A horizontal run at y = 30 is 16 from the bottom edge: no change.
      final r = planDetailClusterRects(
        seeds: const [(x: 10, y: 10)],
        elements: const [],
        linkPx: 1,
        marginPx: 4,
        runsPx: const [
          (x1: 5.5, y1: 0, x2: 5.5, y2: 20),
          (x1: 0, y1: 30, x2: 20, y2: 30),
        ],
        runClearPx: 2,
      ).single;
      expect(r.minX, closeTo(3.5, 1e-12));
      expect(r.maxX, closeTo(14, 1e-12));
      expect(r.minY, closeTo(6, 1e-12));
      expect(r.maxY, closeTo(14, 1e-12));
    });

    test('a run just OUTSIDE the edge is taken in, the clearance beyond it',
        () {
      // Run at x = 15 (1 outside the right edge 14): right edge -> 17.
      final r = planDetailClusterRects(
        seeds: const [(x: 10, y: 10)],
        elements: const [],
        linkPx: 1,
        marginPx: 4,
        runsPx: const [(x1: 15, y1: 8, x2: 15, y2: 12)],
        runClearPx: 2,
      ).single;
      expect(r.maxX, closeTo(17, 1e-12));
    });

    test(
        'a run that does not share a span with the edge, a sloped run and '
        'a zero clearance change nothing', () {
      LabelBoxLike box(
              List<({double x1, double y1, double x2, double y2})> runs,
              double clear) =>
          planDetailClusterRects(
            seeds: const [(x: 10, y: 10)],
            elements: const [],
            linkPx: 1,
            marginPx: 4,
            runsPx: runs,
            runClearPx: clear,
          ).single;
      final plain = box(const [], 0);
      expect(box(const [(x1: 5.5, y1: 20, x2: 5.5, y2: 40)], 2), plain);
      expect(box(const [(x1: 5.5, y1: 0, x2: 7.5, y2: 20)], 2), plain);
      expect(box(const [(x1: 5.5, y1: 0, x2: 5.5, y2: 20)], 0), plain);
    });
  });

  group('planDetailCongruentRects', () {
    // Two identical units 100 px apart: a tee T, a WC and a stack S each.
    //   unit 1: T (0,0)  WC (10,0)  S (20,10)
    //   unit 2: the same + 100 in x.
    const nodes = [
      (x: 0.0, y: 0.0, key: 'tee'),
      (x: 10.0, y: 0.0, key: 'wc'),
      (x: 20.0, y: 10.0, key: 'stack'),
      (x: 100.0, y: 0.0, key: 'tee'),
      (x: 110.0, y: 0.0, key: 'wc'),
      (x: 120.0, y: 10.0, key: 'stack'),
    ];

    test(
        'two boxes of different shape round translated units both take the '
        'union shape', () {
      // Unit 1 boxed -2..22 x -2..12 (all three nodes); unit 2 boxed
      // 98..112 x -5..2 (tee + WC only, taller at the top).
      // Offset +100: union at unit 1 = -2..22 x -5..12; at unit 2 = +100.
      final out = planDetailCongruentRects(const [
        (minX: -2, minY: -2, maxX: 22, maxY: 12),
        (minX: 98, minY: -5, maxX: 112, maxY: 2),
      ], nodes: nodes);
      expect(out, hasLength(2));
      expect(out[0], (minX: -2.0, minY: -5.0, maxX: 22.0, maxY: 12.0));
      expect(out[1], (minX: 98.0, minY: -5.0, maxX: 122.0, maxY: 12.0));
    });

    test('units that are NOT a translation of each other keep their boxes', () {
      // Unit 2's stack is a lavatory instead: no offset maps every node.
      final other = [
        ...nodes.take(5),
        (x: 120.0, y: 10.0, key: 'lav'),
      ];
      const rects = [
        (minX: -2.0, minY: -2.0, maxX: 22.0, maxY: 12.0),
        (minX: 98.0, minY: -5.0, maxX: 112.0, maxY: 2.0),
      ];
      // (Returned sorted top-to-bottom: the box starting at y = -5 first.)
      expect(
          planDetailCongruentRects(rects, nodes: other), [rects[1], rects[0]]);
      // A single box, or no node list, is returned as given.
      expect(
          planDetailCongruentRects([rects.first], nodes: nodes), [rects.first]);
      expect(planDetailCongruentRects(rects, nodes: const []), rects);
    });
  });

  group('the reference shophouse riser', () {
    final net = buildShophouseNetwork();
    SldSheet page(int floor,
            {DrawingLanguage language = kDefaultDrawingLanguage}) =>
        buildMechanicalRiserSld(
            language: language,
            network: net,
            building: kShopLevels,
            downfeed: true,
            floorRange: (lo: floor, hi: floor));

    test('no VTR mark touches a vertical pipe leg', () {
      final top = page(kShopLevels.levelCount - 1);
      final marks = [
        for (final p in top.prims)
          if (p is SldLabel && p.text == 'VTR') p
      ];
      expect(marks, hasLength(3)); // one vent stack per shop unit
      for (final m in marks) {
        final x0 = m.x, x1 = m.x + mechRiserLabelWidth('VTR', m.size);
        final y0 = m.y - m.size, y1 = m.y;
        for (final l in top.prims.whereType<SldLine>()) {
          if ((l.x1 - l.x2).abs() > 1e-9) continue; // vertical legs
          final lo = l.y1 < l.y2 ? l.y1 : l.y2, hi = l.y1 < l.y2 ? l.y2 : l.y1;
          if (hi < y0 || lo > y1) continue;
          // Clear by the tag clearance (0.3 x 8 = 2.4 units) either side.
          final clear = l.x1 < x0 - 2.4 || l.x1 > x1 + 2.4;
          expect(clear, isTrue,
              reason: 'VTR at ${m.x} against a leg at ${l.x1}');
        }
      }
    });

    test('fixture terminals carry their NAME, not a key circle', () {
      // Lantai 2 (floor index 1): one WC and one lavatory per unit.
      final s = page(1, language: DrawingLanguage.english);
      int count(String t) =>
          s.prims.whereType<SldLabel>().where((p) => p.text == t).length;
      expect(count('WC'), 3);
      expect(count('Lavatory'), 3);
    });
  });
}

typedef LabelBoxLike = ({double minX, double minY, double maxX, double maxY});
