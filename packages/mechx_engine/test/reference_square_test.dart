// Round L, stage L-8 — all five reference buildings are SQUARE drawings.
//
// Each fixture is drawn by `squareNetwork` from its proven layout table
// (`reference/square_layouts.dart`). For every building (and every drawn
// variant: the apartment and the tower without their PRV stations, the
// tower without its fire break) this holds:
//   * no run is off-square (`offSquareRunIds` — every leg lies on an axis
//     or a 45-degree diagonal, or is a 0 px splice);
//   * the Straighten planner has nothing to do: it plans no bend and skips
//     no run;
//   * every drawn bend (a degree-2 bare node that turns) turns by 45 or 90
//     degrees between two legs of one service.
import 'dart:math' as math;

import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:test/test.dart';

import 'reference/apartment.dart';
import 'reference/house.dart';
import 'reference/office.dart';
import 'reference/shophouse.dart';
import 'reference/tower.dart';

void main() {
  final buildings = <String, Network Function()>{
    'house': () => buildHouse().network,
    'shophouse': () => buildShophouse().network,
    'office': () => buildOffice().network,
    'apartment': () => buildApartment().network,
    'apartment, no PRV': () => buildApartment(prvFloor: null).network,
    'tower': () => buildTower().network,
    'tower, no PRV': () => buildTower(prvFloors: const []).network,
    'tower, one fire zone': () => buildTower(fireBreakFloor: null).network,
  };

  // The turning bends of each drawn building (hand counts in each
  // building's own test and in docs/REFERENCE-BUILDINGS.md). The tower
  // without its fire break has no relay pump room (4) and no break-tank
  // fill (1): 288 - 5.
  const bends = {
    'house': 12,
    'shophouse': 42,
    'office': 36,
    'apartment': 140,
    'apartment, no PRV': 140,
    'tower': 288,
    'tower, no PRV': 288,
    'tower, one fire zone': 283,
  };

  for (final MapEntry(key: name, value: build) in buildings.entries) {
    test('$name: no off-square run, the Straighten planner is a no-op', () {
      final net = build();
      expect(offSquareRunIds(net), isEmpty);
      final plan =
          planStraightenRuns(net, edgeIds: {for (final e in net.edges) e.id});
      expect(plan.runs, isEmpty);
      expect(plan.skipped, isEmpty);
      expect(plan.knee45Count, 0);

      var turning = 0;
      for (final n in net.nodes) {
        if (!isBendNode(net, n.id) || !bendTurns(net, n.id)) continue;
        turning++;
        final legs = [
          for (final e in net.edges)
            if (e.fromId == n.id || e.toId == n.id) e,
        ];
        expect(legs, hasLength(2), reason: n.id);
        expect(legs[0].service, legs[1].service, reason: n.id);
        // The turn between the two legs, in degrees (never bit-exact).
        final dirs = [
          for (final e in legs)
            () {
              final o = net.nodeById(e.fromId == n.id ? e.toId : e.fromId)!;
              return math.atan2(o.y - n.y, o.x - n.x);
            }(),
        ];
        var between = (dirs[0] - dirs[1]).abs() * 180 / math.pi;
        if (between > 180) between = 360 - between;
        // Straight on is 180; a 90-degree elbow leaves 90, a 45-degree
        // knee 135.
        expect(
            (between - 90).abs() < 1e-6 || (between - 135).abs() < 1e-6, isTrue,
            reason: '${n.id}: $between');
      }
      expect(turning, bends[name]);
    });
  }
}
