/// Consultant-draft round D (2026-11-28) — two DETAIL bubble leaders never
/// cross. A pulled-out bubble's leader is clearance-tested from 15 % of its
/// length (its own boundary is no obstacle), so a long candidate could cross
/// an earlier, shorter leader inside that exempt start; the showcase office,
/// refitted to its architectural background frame, drew detail B's leader
/// over A's. Seeded property suite over crowded callout pairs.
library;

import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_chrome.dart' show LabelBox;
import 'package:mechx_engine/report/plan_annotation_layout.dart';
import 'package:mechx_engine/report/plan_detail.dart';
import 'package:test/test.dart';

bool _cross(PlanMarkLine a, PlanMarkLine b) {
  double o(double px, double py, double qx, double qy, double rx, double ry) =>
      (qx - px) * (ry - py) - (qy - py) * (rx - px);
  final d1 = o(b.x1, b.y1, b.x2, b.y2, a.x1, a.y1);
  final d2 = o(b.x1, b.y1, b.x2, b.y2, a.x2, a.y2);
  final d3 = o(a.x1, a.y1, a.x2, a.y2, b.x1, b.y1);
  final d4 = o(a.x1, a.y1, a.x2, a.y2, b.x2, b.y2);
  const e = 1e-9;
  return ((d1 > e && d2 < -e) || (d1 < -e && d2 > e)) &&
      ((d3 > e && d4 < -e) || (d3 < -e && d4 > e));
}

void main() {
  test('detail bubble leaders never cross (seeded crowded pairs)', () {
    var leadered = 0;
    for (var seed = 0; seed < 400; seed++) {
      final rnd = math.Random(seed);
      double r(double a, double b) => a + rnd.nextDouble() * (b - a);
      final details = <PlanDetailCallout>[];
      for (final letter in const ['A', 'B', 'C']) {
        final x = r(100, 220), y = r(100, 220);
        details.add(PlanDetailCallout(
          letter: letter,
          rectPx: (minX: x, minY: y, maxX: x + r(8, 40), maxY: y + r(8, 40)),
          sheetRef: 'M-501',
        ));
      }
      // Crowd the first rings so the bubbles are pulled out on leaders.
      final occupied = <LabelBox>[
        for (var i = 0; i < 40; i++)
          () {
            final x = r(60, 300), y = r(60, 300);
            return (minX: x, minY: y, maxX: x + r(4, 14), maxY: y + r(4, 14));
          }(),
      ];
      final ann = layoutPlanAnnotations(
        net: const Network(nodes: [], edges: []),
        sheetId: 's',
        floorIndex: 0,
        map: (x, y) => (x: x, y: y),
        unitsPerMm: 72 / 25.4,
        edgeLabels: const {},
        occupied: occupied,
        details: details,
        keyedLabels: false,
      );
      final leaders = [
        for (final l in ann.marks.lines)
          if (l.fine) l,
      ];
      leadered += leaders.length;
      for (var a = 0; a < leaders.length; a++) {
        for (var b = a + 1; b < leaders.length; b++) {
          expect(_cross(leaders[a], leaders[b]), isFalse,
              reason: 'seed $seed: leaders $a / $b cross');
        }
      }
    }
    // The suite really exercises pulled-out bubbles.
    expect(leadered, greaterThan(50));
  });
}
