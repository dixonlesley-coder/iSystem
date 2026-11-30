// Round L, stage L-6 — the Straighten COMMAND on real inputs.
//
//  A. The house AS IT WAS DRAWN before the square redraw (frozen in
//     `packages/mechx_engine/test/reference/house_diagonal.dart`): 12 of its
//     22 runs are off-square. `straightenRuns` on everything bends 10 of
//     them and leaves 2 as drawn (with the reason), moves no node, and one
//     undo restores the network exactly. Each bent branch's developed length
//     and the WC1 residual are re-derived by hand.
//
//  B. A plant fixture on one floor (meter -> ground tank -> pump -> main ->
//     two lavatories, every run diagonal): the bends the command mints between two
//     below-ceiling ends are LEVELLED, so the pump head, the W-2 mains
//     verdict, the BOM metres and the fitting take-off are exactly those of
//     the same pipes drawn straight at the straightened developed length —
//     the bend adds plan length and one elbow, nothing else.
import 'dart:math' as math;
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/app_state.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/store/sizing_store.dart';
import 'package:mechx/store/solve_store.dart';
import 'package:mechx/store/tank_fill_store.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/sizing/bom.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';

import '../packages/mechx_engine/test/reference/house_diagonal.dart';
import '../packages/mechx_engine/test/reference/square_network.dart';

ProviderContainer _loadHouse(ReferenceBuilding house) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c
      .read(sheetsControllerProvider.notifier)
      .loadSheets(
        [
          for (final s in house.sheets)
            Sheet(id: s.id, name: s.name, sizePx: const Size(1684, 1190)),
        ],
        sheetFloors: {for (final s in house.sheets) s.id: s.floorIndex},
      );
  final project = c.read(projectControllerProvider.notifier)
    ..setFloors(house.building.floors);
  for (final MapEntry(:key, :value) in house.calibrations.entries) {
    project.setCalibration(key, value);
  }
  c.read(feedStrategyProvider.notifier).set(FeedStrategy.downfeed);
  c.read(occupancyProvider.notifier).set(house.occupancy);
  c.read(populationProvider.notifier).set(house.population);
  c.read(networkControllerProvider.notifier).loadNetwork(house.network);
  return c;
}

Network _net(ProviderContainer c) => c.read(networkControllerProvider).network;

/// Hazen-Williams friction (m): 10.67 L Q^1.852 / (C^1.852 D^4.8704), C 150.
double _hf(double lM, double qLps, double dMm) =>
    10.67 *
    lM *
    math.pow(qLps / 1000, 1.852) /
    (math.pow(150, 1.852) * math.pow(dMm / 1000, 4.8704));

void main() {
  group('A. the frozen diagonal house', () {
    late ReferenceBuilding house;
    late ProviderContainer c;
    late Network before;
    late StraightenPlan plan;
    late double wc1Before;

    setUp(() {
      house = buildDiagonalHouse();
      c = _loadHouse(house);
      before = _net(c);
      wc1Before = c
          .read(downfeedProvider)!
          .residualPressure['WC1']!
          .inKiloPascals;
      plan = c.read(networkControllerProvider.notifier).straightenRuns({
        for (final e in before.edges) e.id,
      })!;
    });

    test('12 runs are off-square; 10 are bent, 2 are left as drawn with the '
        'reason', () {
      expect(offSquareRunIds(before).toSet(), {
        'e_cw_B1_WC1', 'e_cw_B1_LAV1', 'e_cw_B1_SH1', 'e_cw_B0_WC0',
        'e_cw_B0_LAV0', 'e_cw_B0_SH0', 'e_dr_WC1_D1', 'e_dr_LAV1_D1',
        'e_dr_SH1_D1', 'e_dr_WC0_D0', 'e_dr_LAV0_D0', 'e_dr_SH0_D0', //
      });
      expect(
        {for (final r in plan.runs) r.edgeId},
        {
          'e_cw_B1_WC1', 'e_cw_B0_WC0', 'e_cw_B0_LAV0', 'e_cw_B0_SH0',
          'e_dr_WC1_D1', 'e_dr_LAV1_D1', 'e_dr_SH1_D1', 'e_dr_WC0_D0',
          'e_dr_LAV0_D0', 'e_dr_SH0_D0', //
        },
      );
      // LAV1 sits 4.33 px (0.087 m) off B1's axis: below the 0.10 m minimum
      // leg, left as drawn. SH1 has no clear one-bend route: B1's south port
      // carries the WC1 branch, its west port the (as-drawn) LAV1 branch,
      // and the 45-degree route's south leg (x = 72) would cross the WC1
      // branch's west leg (y = -20, x 60..100).
      expect(plan.skipped, {
        'e_cw_B1_LAV1': StraightenSkip.tooShallow,
        'e_cw_B1_SH1': StraightenSkip.noClearRoute,
      });
      // Two 45-degree knees: the LAV0 cold branch and the LAV0 drain (the
      // right-angle corners are blocked by B0's trunk / D0's other drains).
      expect(
        {
          for (final r in plan.runs)
            if (r.is45) r.edgeId,
        },
        {'e_cw_B0_LAV0', 'e_dr_LAV0_D0'},
      );
      expect(plan.knee45Count, 2);
      // After the command the only off-square runs are the two skipped ones.
      expect(offSquareRunIds(_net(c)).toSet(), {'e_cw_B1_LAV1', 'e_cw_B1_SH1'});
    });

    test('no existing node moves or changes; 10 bare bends and 10 legs are '
        'added', () {
      final after = _net(c);
      for (final n in before.nodes) {
        expect(after.nodeById(n.id), n, reason: n.id);
      }
      expect(after.nodes.length, before.nodes.length + 10);
      expect(after.edges.length, before.edges.length + 10);
      final beforeIds = {for (final n in before.nodes) n.id};
      for (final n in after.nodes) {
        if (beforeIds.contains(n.id)) continue;
        expect(isBendNode(after, n.id), isTrue, reason: n.id);
        expect(bendTurns(after, n.id), isTrue, reason: n.id);
        // Cold branches hang from a ceiling main, drains are gravity: bare.
        expect(n.mountHeight, isNull);
        expect(n.elevation, isNull);
      }
    });

    test('each bent branch measures |dx| + |dy| (right angle) or '
        'max + (sqrt 2 - 1) min (45-degree knee), x 0.02 m/px', () {
      final after = _net(c);
      for (final r in plan.runs) {
        final e = before.edgeById(r.edgeId)!;
        final a = before.nodeById(e.fromId)!, b = before.nodeById(e.toId)!;
        final dx = (b.x - a.x).abs(), dy = (b.y - a.y).abs();
        final px = r.is45
            ? math.max(dx, dy) + (math.sqrt2 - 1) * math.min(dx, dy)
            : dx + dy;
        expect(
          chainPixelLength(after, r.edgeId),
          closeTo(px, 1e-9),
          reason: r.edgeId,
        );
      }
      // By hand, the integer-pixel ones (0.02 m/px):
      //   B1 (100,-50) -> WC1 (60,-20): 40 + 30 = 70 px = 1.40 m (was 1.0)
      //   WC1 (60,-20) -> D1 (0,25):    60 + 45 = 105 px = 2.10 m (was 1.5)
      //   SH1 (72,46) -> D1 (0,25):     72 + 21 = 93 px = 1.86 m (was 1.5)
      expect(
        chainPixelLength(after, 'e_cw_B1_WC1') * 0.02,
        closeTo(1.40, 1e-9),
      );
      expect(
        chainPixelLength(after, 'e_dr_WC1_D1') * 0.02,
        closeTo(2.10, 1e-9),
      );
      expect(
        chainPixelLength(after, 'e_dr_SH1_D1') * 0.02,
        closeTo(1.86, 1e-9),
      );
    });

    test('the WC1 residual drops by the friction of the added 0.4 m', () {
      // Path RT -> A1 -> B1 -> WC1 (docs/REFERENCE-BUILDINGS.md, house):
      //   static 7.0 - 4.6 = 2.4 m
      //   RT_A1  2.3 m, 0.64056 L/s, DN25  hf 0.1771 m
      //   A1_B1  3.0 m, 0.275 L/s,  DN15  hf 0.5807 m
      //   branch 0.125 L/s, DN15: 0.04494 m per metre
      //     as drawn    1.0 + 2.1 = 3.1 m  hf 0.1393 m
      //     straightened 1.4 + 2.1 = 3.5 m hf 0.1573 m
      //   residual as drawn     (2.4 - 0.1771 - 0.5807 - 0.1393) x 9.81
      //                         = 14.74 kPa
      //   residual straightened (2.4 - 0.1771 - 0.5807 - 0.1573) x 9.81
      //                         = 14.57 kPa
      expect(_hf(3.1, 0.125, 15), closeTo(0.1393, 5e-4));
      expect(_hf(3.5, 0.125, 15), closeTo(0.1573, 5e-4));
      expect(wc1Before, closeTo(14.74, 0.05));
      final after = c
          .read(downfeedProvider)!
          .residualPressure['WC1']!
          .inKiloPascals;
      expect(after, closeTo(14.57, 0.05));
      // The drop is exactly the added branch friction (0.4 m of DN15).
      expect(wc1Before - after, closeTo(_hf(0.4, 0.125, 15) * 9.81, 1e-3));
      // No size moves: same flow, same bore on every leg of the branch.
      final sz = c.read(sizingProvider);
      for (final id in [
        'e_cw_B1_WC1',
        ...chainOfEdge(_net(c), 'e_cw_B1_WC1').edgeIds,
      ]) {
        expect(sz[id]!.diameter.inMillimeters, closeTo(15, 1e-9), reason: id);
        expect(
          sz[id]!.flow.inLitersPerSecond,
          closeTo(0.125, 1e-4),
          reason: id,
        );
      }
    });

    test('one undo restores the network exactly; redo re-applies', () {
      final after = _net(c);
      c.read(historyProvider.notifier).undo();
      final undone = _net(c);
      expect(undone.nodes, before.nodes);
      expect(undone.edges, before.edges);
      c.read(historyProvider.notifier).redo();
      expect(_net(c).nodes, after.nodes);
      expect(_net(c).edges, after.edges);
    });
  });

  group('B. plant runs between below-ceiling ends: the levelled bend', () {
    // One 4.0 m storey at 0.02 m/px, default mounting:
    //   meter WM 0.5 m · ground tank GT 0.0 m · pump P 0.0 m ·
    //   bare main M at the ceiling 4.0 - 0.3 = 3.7 m · lavatories F, F2 1.1 m.
    // Diagonal drawing (px): WM (0,0) -> GT (150,50) -> P (250,110) ->
    // M (400,160) -> F (460,240) and M -> F2 (330,250). M is a TEE (three
    // pipes), so each of the five runs is its own pipe.
    NetNode n(
      String id,
      double x,
      double y, {
      NodeRole role = NodeRole.main,
      NodeComponent? component,
      PlumbingFixture? fixture,
      double? tank,
    }) => NetNode(
      id: id,
      sheetId: 's1',
      x: x,
      y: y,
      floorIndex: 0,
      role: component?.role ?? role,
      component: component,
      fixture: fixture,
      tankCapacityLitres: tank,
    );
    NetEdge cw(String id, String a, String b) =>
        NetEdge(id: id, fromId: a, toId: b, service: ServiceType.coldWater);
    final edges = [
      cw('feed', 'WM', 'GT'),
      cw('suction', 'GT', 'P'),
      cw('discharge', 'P', 'M'),
      cw('branch', 'M', 'F'),
      cw('branch2', 'M', 'F2'),
    ];
    Network at(Map<String, (double, double)> p) => Network(
      nodes: [
        n('WM', p['WM']!.$1, p['WM']!.$2, component: NodeComponent.waterMeter),
        n(
          'GT',
          p['GT']!.$1,
          p['GT']!.$2,
          component: NodeComponent.groundTank,
          tank: 2000,
        ),
        n('P', p['P']!.$1, p['P']!.$2, component: NodeComponent.pump),
        n('M', p['M']!.$1, p['M']!.$2),
        n(
          'F',
          p['F']!.$1,
          p['F']!.$2,
          role: NodeRole.fixture,
          fixture: PlumbingFixture.lavatory,
        ),
        n(
          'F2',
          p['F2']!.$1,
          p['F2']!.$2,
          role: NodeRole.fixture,
          fixture: PlumbingFixture.lavatory,
        ),
      ],
      edges: edges,
    );
    final diagonal = at({
      'WM': (0, 0),
      'GT': (150, 50),
      'P': (250, 110),
      'M': (400, 160),
      'F': (460, 240),
      'F2': (330, 250),
    });
    // The same pipes drawn STRAIGHT on one axis at the right-angle developed
    // lengths |dx| + |dy|: 200, 160, 200, 140, 160 px (4.0, 3.2, 4.0, 2.8,
    // 3.2 m); the second branch leaves the tee at a right angle.
    final straight = at({
      'WM': (0, 0),
      'GT': (200, 0),
      'P': (360, 0),
      'M': (560, 0),
      'F': (700, 0),
      'F2': (560, 160),
    });

    ProviderContainer load(Network net) {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c
          .read(sheetsControllerProvider.notifier)
          .loadSheets(
            [const Sheet(id: 's1', name: 'L0', sizePx: Size(1684, 1190))],
            sheetFloors: {'s1': 0},
          );
      c.read(projectControllerProvider.notifier)
        ..setFloors(const [Floor('L0', Length(4.0))])
        ..setCalibration('s1', const ScaleCalibration(0.02));
      c.read(networkControllerProvider.notifier).loadNetwork(net);
      return c;
    }

    double vertical(ProviderContainer c, String edgeId) {
      final p = c.read(projectControllerProvider);
      final net = _net(c);
      return runVerticalLeg(
        net.edgeById(edgeId)!,
        net,
        building: p.building,
        mounting: p.mounting,
      ).meters;
    }

    Map<String, double> metres(List<BomLine> bom) => {
      for (final l in bom)
        '${l.service.name}/${l.kind.name}/DN${l.diameterMm}':
            l.totalLength.meters,
    };
    Map<String, int> fittings(List<FittingLine> f) => {
      for (final l in f)
        '${l.service.name}/${l.type.name}/DN${l.diameterMm}': l.count,
    };

    test('every run is bent with a right-angle route; the bends between two '
        'below-ceiling ends are levelled with the higher end', () {
      final c = load(diagonal);
      final plan = c.read(networkControllerProvider.notifier).straightenRuns({
        for (final e in diagonal.edges) e.id,
      })!;
      expect(
        {for (final r in plan.runs) r.edgeId},
        {'feed', 'suction', 'discharge', 'branch', 'branch2'},
      );
      expect(plan.knee45Count, 0);
      final net = _net(c);
      double? levelOfBendOn(String edgeId) {
        final chain = chainOfEdge(net, edgeId);
        return net.nodeById(chain.bendIds.single)!.mountHeight?.meters;
      }

      // meter 0.5 m -> tank 0.0 m: ceiling 3.7 m is outside [0, 0.5] ->
      // levelled at 0.5 m. tank 0.0 -> pump 0.0: levelled at 0.0 m.
      expect(levelOfBendOn('feed'), closeTo(0.5, 1e-12));
      expect(levelOfBendOn('suction'), closeTo(0.0, 1e-12));
      // pump 0.0 -> main 3.7 (the ceiling is an end) and main 3.7 ->
      // lavatory 1.1: bare.
      expect(levelOfBendOn('discharge'), isNull);
      expect(levelOfBendOn('branch'), isNull);
      expect(levelOfBendOn('branch2'), isNull);
      // The summed vertical leg of each bent pipe is the straight run's:
      // 0.5, 0.0, 3.7, 3.7 - 1.1 = 2.6 m (each branch).
      const want = {
        'feed': 0.5,
        'suction': 0.0,
        'discharge': 3.7,
        'branch': 2.6,
        'branch2': 2.6,
      };
      for (final MapEntry(:key, :value) in want.entries) {
        var sum = 0.0;
        for (final id in chainOfEdge(net, key).edgeIds) {
          sum += vertical(c, id);
        }
        expect(sum, closeTo(value, 1e-12), reason: key);
      }
    });

    test('pump head, the mains verdict, BOM metres and the fitting take-off '
        'equal the straight drawing of the same developed lengths; only one '
        'elbow per bend is added', () {
      final a = load(diagonal);
      a.read(networkControllerProvider.notifier).straightenRuns({
        for (final e in diagonal.edges) e.id,
      });
      final b = load(straight);

      // Developed plan lengths (px): 150 + 50, 100 + 60, 150 + 50, 60 + 80,
      // 70 + 90.
      const px = {
        'feed': 200.0,
        'suction': 160.0,
        'discharge': 200.0,
        'branch': 140.0,
        'branch2': 160.0,
      };
      for (final MapEntry(:key, :value) in px.entries) {
        expect(
          chainPixelLength(_net(a), key),
          closeTo(value, 1e-9),
          reason: key,
        );
        expect(
          chainPixelLength(_net(b), key),
          closeTo(value, 1e-9),
          reason: key,
        );
      }

      final pa = a.read(pumpDutyProvider)!, pb = b.read(pumpDutyProvider)!;
      expect(pa.head.meters, closeTo(pb.head.meters, 1e-9));
      expect(
        pa.flow.cubicMetersPerSecond,
        closeTo(pb.flow.cubicMetersPerSecond, 1e-15),
      );
      expect(pa.selectedMotor.watts, pb.selectedMotor.watts);

      final ma = a.read(mainsPressureChecksProvider).single;
      final mb = b.read(mainsPressureChecksProvider).single;
      expect(ma.meterId, 'WM');
      expect(ma.tankId, 'GT');
      expect(ma.liftM, closeTo(mb.liftM, 1e-12));
      expect(ma.frictionM, closeTo(mb.frictionM, 1e-12));
      expect(ma.ok, mb.ok);

      // BOM pipe metres per service / kind / DN: identical (plan + the one
      // vertical leg per pipe).
      final bomA = metres(a.read(bomProvider)),
          bomB = metres(b.read(bomProvider));
      expect(bomA.keys.toSet(), bomB.keys.toSet());
      for (final k in bomB.keys) {
        expect(bomA[k], closeTo(bomB[k]!, 1e-9), reason: k);
      }

      // Fittings: everything the straight drawing takes off, plus exactly
      // one elbow per bend (5 bends), on the bent pipe's own bore. (The
      // tank and pump are equipment nozzles and M is a tee in both
      // drawings, so no other fitting differs.)
      final fa = fittings(a.read(fittingsProvider));
      final fb = fittings(b.read(fittingsProvider));
      var added = 0;
      for (final k in {...fa.keys, ...fb.keys}) {
        final d = (fa[k] ?? 0) - (fb[k] ?? 0);
        if (d == 0) continue;
        expect(k, contains('/${FittingType.elbow.name}/'), reason: k);
        expect(d, greaterThan(0), reason: k);
        added += d;
      }
      expect(added, 5);
    });
  });
}
