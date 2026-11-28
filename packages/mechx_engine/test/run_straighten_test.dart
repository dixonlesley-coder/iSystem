// Round L, stage L-1 — the pure Straighten planner
// (`geometry/run_straighten.dart`).
//
// Coordinates are sheet pixels on one uncalibrated sheet, so the minimum leg
// is kStraightenMinLegPx = 4 px unless a test passes its own.
import 'dart:math' as math;

import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

NetNode _n(String id, double x, double y,
        {String sheet = 's', int floor = 0}) =>
    NetNode(id: id, sheetId: sheet, x: x, y: y, floorIndex: floor);

NetEdge _e(String id, String a, String b,
        [ServiceType s = ServiceType.coldWater,
        EdgeKind kind = EdgeKind.run]) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: kind);

Set<String> _all(Network net) => {for (final e in net.edges) e.id};

/// [net] with [plan] applied the way the store command does: one bare bend
/// node per planned run, the run split in two legs. No existing node moves.
Network _apply(Network net, StraightenPlan plan) {
  final nodes = [...net.nodes];
  final edges = <NetEdge>[];
  final byEdge = {for (final r in plan.runs) r.edgeId: r};
  for (final e in net.edges) {
    final r = byEdge[e.id];
    if (r == null) {
      edges.add(e);
      continue;
    }
    final a = net.nodeById(e.fromId)!;
    nodes.add(NetNode(
        id: '${e.id}_k',
        sheetId: a.sheetId,
        x: r.bendX,
        y: r.bendY,
        floorIndex: a.floorIndex));
    edges
      ..add(e.copyWith(toId: '${e.id}_k'))
      ..add(NetEdge(
          id: '${e.id}_s',
          fromId: '${e.id}_k',
          toId: e.toId,
          service: e.service));
  }
  return Network(nodes: nodes, edges: edges);
}

void main() {
  group('runSquareness', () {
    final net = Network(nodes: [
      _n('O', 0, 0),
      _n('H', 100, 0),
      _n('V', 0, -70),
      _n('D', 60, 60),
      _n('X', 100, 40),
      _n('Z', 0, 0),
      _n('U', 0, 0, sheet: 's2', floor: 1),
    ], edges: [
      _e('h', 'O', 'H'),
      _e('v', 'O', 'V'),
      _e('d', 'O', 'D'),
      _e('x', 'O', 'X'),
      _e('z', 'O', 'Z'),
      _e('r', 'O', 'U', ServiceType.coldWater, EdgeKind.riser),
      _e('f', 'O', 'U'),
      _e('m', 'O', 'missing'),
    ]);
    RunSquareness sq(String id) => runSquareness(net.edgeById(id)!, net);

    test('axis, 45 degrees, off-square', () {
      expect(sq('h'), RunSquareness.axis);
      expect(sq('v'), RunSquareness.axis);
      expect(sq('d'), RunSquareness.diagonal45);
      expect(sq('x'), RunSquareness.offSquare);
    });

    test('a riser, a zero-length splice, another floor and a missing end '
        'are degenerate', () {
      expect(sq('z'), RunSquareness.degenerate);
      expect(sq('r'), RunSquareness.degenerate);
      expect(sq('f'), RunSquareness.degenerate);
      expect(sq('m'), RunSquareness.degenerate);
    });

    test('a 45-degree run on irrational coordinates is still 45 degrees '
        '(relative tolerance, never bit-exact)', () {
      final r = 25 / math.sqrt(2);
      final n2 = Network(
          nodes: [_n('A', 10.1, 20.3), _n('B', 10.1 + r, 20.3 - r)],
          edges: [_e('a', 'A', 'B')]);
      expect(runSquareness(n2.edges.single, n2), RunSquareness.diagonal45);
    });

    test('offSquareRunIds lists only what Straighten can act on', () {
      expect(offSquareRunIds(net), ['x']);
      expect(offSquareRunIds(net, within: {'h', 'd'}), isEmpty);
      // The run's shorter offset is 40 px: below a 50 px minimum leg it is
      // left as drawn and not listed.
      expect(offSquareRunIds(net, minLegPxOf: (_) => 50), isEmpty);
      expect(offSquareRunIds(net, minLegPxOf: (_) => 40), ['x']);
    });
  });

  test('the minimum leg is 0.10 m through the calibration, 4 px without',
      () {
    expect(straightenMinLegPx(null), 4);
    // 0.02 m per pixel: 0.10 / 0.02 = 5 px.
    final cal = ScaleCalibration.fromReference(
        pixelDistance: 50, realDistance: const Length(1.0));
    expect(straightenMinLegPx(cal), closeTo(5.0, 1e-12));
  });

  group('one run', () {
    // A(0,0) -> B(100,40). Straight length sqrt(100^2 + 40^2) = 107.7033 px.
    Network lone([List<NetNode> moreNodes = const [],
            List<NetEdge> moreEdges = const []]) =>
        Network(
            nodes: [_n('A', 0, 0), _n('B', 100, 40), ...moreNodes],
            edges: [_e('ab', 'A', 'B'), ...moreEdges]);

    test('alone: horizontal first (the longer leg at the first end), bend at '
        '(100, 0), +32.2967 px', () {
      final net = lone();
      final plan = planStraightenRuns(net, edgeIds: _all(net));
      final r = plan.runs.single;
      expect(r.edgeId, 'ab');
      expect(r.kind, StraightenRoute.horizontalFirst);
      expect(r.is45, isFalse);
      expect((r.bendX, r.bendY), (100.0, 0.0));
      // 100 + 40 - 107.70329614 = 32.29670386.
      expect(r.addedPixels, closeTo(32.29670386, 1e-6));
      expect(plan.addedPixelsBySheet, {'s': r.addedPixels});
      expect(plan.knee45Count, 0);
      expect(plan.skipped, isEmpty);
    });

    test('the route does not depend on the edge orientation', () {
      final flipped = Network(
          nodes: [_n('A', 0, 0), _n('B', 100, 40)],
          edges: [_e('ab', 'B', 'A')]);
      final r = planStraightenRuns(flipped, edgeIds: {'ab'}).runs.single;
      expect((r.bendX, r.bendY, r.kind),
          (100.0, 0.0, StraightenRoute.horizontalFirst));
    });

    test('a same-service run already leaving A eastward: the horizontal leg '
        'would lie on it, so vertical first', () {
      final net = lone([_n('E', 50, 0)], [_e('ae', 'A', 'E')]);
      final r = planStraightenRuns(net, edgeIds: {'ab'}).runs.single;
      expect(r.kind, StraightenRoute.verticalFirst);
      expect((r.bendX, r.bendY), (0.0, 40.0));
    });

    test('a node on the vertical leg of the horizontal-first route: vertical '
        'first', () {
      final net = lone([_n('N', 100, 20)]);
      final r = planStraightenRuns(net, edgeIds: {'ab'}).runs.single;
      expect((r.bendX, r.bendY), (0.0, 40.0));
    });

    test('a node exactly where the bend would go blocks that route', () {
      final net = lone([_n('N', 100, 0)]);
      final r = planStraightenRuns(net, edgeIds: {'ab'}).runs.single;
      expect((r.bendX, r.bendY), (0.0, 40.0));
    });

    test('a node drawn exactly on one of the run\'s ends (a grille under a '
        'diffuser) blocks nothing', () {
      final net = lone([_n('N', 100, 40)]);
      final r = planStraightenRuns(net, edgeIds: {'ab'}).runs.single;
      expect((r.bendX, r.bendY), (100.0, 0.0));
    });

    test('crossing a same-service run is forbidden; crossing another service '
        'is only avoided', () {
      // A run from (50,-10) to (50,10) crosses the horizontal leg y = 0.
      final same = lone([_n('P', 50, -10), _n('Q', 50, 10)],
          [_e('pq', 'P', 'Q')]);
      expect(planStraightenRuns(same, edgeIds: {'ab'}).runs.single.kind,
          StraightenRoute.verticalFirst);
      final other = lone([_n('P', 50, -10), _n('Q', 50, 10)],
          [_e('pq', 'P', 'Q', ServiceType.drainage)]);
      expect(planStraightenRuns(other, edgeIds: {'ab'}).runs.single.kind,
          StraightenRoute.verticalFirst);
      // With the vertical-first route also crossing it (a second drainage
      // run across x = 0), both routes cross once and the default returns.
      final both = lone([
        _n('P', 50, -10),
        _n('Q', 50, 10),
        _n('R', -10, 20),
        _n('S', 10, 20),
      ], [
        _e('pq', 'P', 'Q', ServiceType.drainage),
        _e('rs', 'R', 'S', ServiceType.drainage),
      ]);
      expect(planStraightenRuns(both, edgeIds: {'ab'}).runs.single.kind,
          StraightenRoute.horizontalFirst);
    });

    test('a crowded junction (runs already leaving A to all four sides): a '
        '45-degree knee, exactly 45 degrees from its neighbours', () {
      final net = lone([
        _n('E', 30, 0),
        _n('W', -30, 0),
        _n('No', 0, -30),
        _n('So', 0, 30),
      ], [
        _e('e', 'A', 'E'),
        _e('w', 'A', 'W'),
        _e('n', 'A', 'No'),
        _e('s', 'A', 'So'),
      ]);
      final plan = planStraightenRuns(net, edgeIds: {'ab'});
      final r = plan.runs.single;
      // |dx| = 100 > |dy| = 40: the diagonal covers 40, the knee is at
      // (40, 40) and a 60 px horizontal leg closes to B.
      expect(r.kind, StraightenRoute.diagonalFirst);
      expect(r.is45, isTrue);
      expect((r.bendX, r.bendY), (40.0, 40.0));
      // 40 * sqrt(2) + 60 - 107.70329614 = 8.86524636.
      expect(r.addedPixels, closeTo(8.86524636, 1e-6));
      expect(plan.knee45Count, 1);
      // Without 45-degree legs there is no route: left as drawn.
      final strict = planStraightenRuns(net, edgeIds: {'ab'}, allow45: false);
      expect(strict.runs, isEmpty);
      expect(strict.skipped, {'ab': StraightenSkip.noClearRoute});
    });

    test('skips: locked service, too shallow, duplicate', () {
      final net = lone();
      expect(
          planStraightenRuns(net,
              edgeIds: {'ab'},
              lockedServices: {ServiceType.coldWater}).skipped,
          {'ab': StraightenSkip.locked});
      // Shorter offset 40 px < a 41 px minimum leg.
      final shallow =
          planStraightenRuns(net, edgeIds: {'ab'}, minLegPxOf: (_) => 41);
      expect(shallow.runs, isEmpty);
      expect(shallow.skipped, {'ab': StraightenSkip.tooShallow});
      final dup = lone(const [], [_e('ab2', 'B', 'A')]);
      final p = planStraightenRuns(dup, edgeIds: _all(dup));
      expect(p.runs, isEmpty);
      expect(p.skipped,
          {'ab': StraightenSkip.duplicate, 'ab2': StraightenSkip.duplicate});
      // Two services on the same two points are not duplicates.
      final two = lone(const [], [_e('d', 'A', 'B', ServiceType.drainage)]);
      expect(planStraightenRuns(two, edgeIds: _all(two)).runs, hasLength(2));
    });

    test('a knee whose axis leg would be shorter than the minimum leg is '
        'not offered', () {
      // dx 100, dy 98: the knee's axis leg would be 2 px (< 4 px). With all
      // four sides of A taken only a knee could fit, so there is no route.
      final net = Network(nodes: [
        _n('A', 0, 0),
        _n('B', 100, 98),
        _n('E', 30, 0),
        _n('So', 0, 30),
      ], edges: [
        _e('ab', 'A', 'B'),
        _e('e', 'A', 'E'),
        _e('s', 'A', 'So'),
      ]);
      expect(planStraightenRuns(net, edgeIds: {'ab'}).skipped,
          {'ab': StraightenSkip.noClearRoute});
    });

    test('axis, 45-degree and degenerate runs are never touched or reported',
        () {
      final net = Network(nodes: [
        _n('O', 0, 0),
        _n('H', 100, 0),
        _n('D', 60, 60),
        _n('U', 0, 0, sheet: 's2', floor: 1),
      ], edges: [
        _e('h', 'O', 'H'),
        _e('d', 'O', 'D'),
        _e('r', 'O', 'U', ServiceType.coldWater, EdgeKind.riser),
      ]);
      final plan = planStraightenRuns(net, edgeIds: _all(net));
      expect(plan.runs, isEmpty);
      expect(plan.skipped, isEmpty);
      expect(plan.isEmpty, isTrue);
    });
  });

  group('a fan of runs from one tee', () {
    // Tee T(0,0) on a main running west-east (W-T-E) feeds four fixtures at
    // (40,-90), (-70,-50), (60,80), (-30,100).
    Network fan({String sheet = 's', String p = ''}) => Network(nodes: [
          _n('${p}T', 0, 0, sheet: sheet),
          _n('${p}W', -200, 0, sheet: sheet),
          _n('${p}E', 200, 0, sheet: sheet),
          _n('${p}F1', 40, -90, sheet: sheet),
          _n('${p}F2', -70, -50, sheet: sheet),
          _n('${p}F3', 60, 80, sheet: sheet),
          _n('${p}F4', -30, 100, sheet: sheet),
        ], edges: [
          _e('${p}w', '${p}W', '${p}T'),
          _e('${p}e', '${p}T', '${p}E'),
          _e('${p}1', '${p}T', '${p}F1'),
          _e('${p}2', '${p}T', '${p}F2'),
          _e('${p}3', '${p}T', '${p}F3'),
          _e('${p}4', '${p}T', '${p}F4'),
        ]);

    test('every branch is squared, each leg at least 45 degrees from its '
        'neighbours, and planning the result plans nothing (idempotent)', () {
      final net = fan();
      final plan = planStraightenRuns(net, edgeIds: _all(net));
      expect(plan.skipped, isEmpty);
      expect(plan.runs.map((r) => r.edgeId).toSet(), {'1', '2', '3', '4'});
      final out = _apply(net, plan);
      // No existing node moved; four bends were added.
      for (final n in net.nodes) {
        final m = out.nodeById(n.id)!;
        expect((m.x, m.y), (n.x, n.y));
      }
      expect(out.nodes.length, net.nodes.length + 4);
      for (final e in out.edges) {
        expect(runSquareness(e, out),
            anyOf(RunSquareness.axis, RunSquareness.diagonal45),
            reason: e.id);
      }
      expect(offSquareRunIds(out), isEmpty);
      final again = planStraightenRuns(out, edgeIds: _all(out));
      expect(again.runs, isEmpty);
      expect(again.skipped, isEmpty);
      // Two branches leave T north and two south, so one of each pair needs
      // a knee: with the main on the x axis only the two vertical ports
      // are square.
      expect(plan.knee45Count, 2);
    });

    test('shuffling the node / edge lists and renaming every id changes no '
        'bend', () {
      final net = fan();
      Map<String, String> sig(Network n, StraightenPlan p) => {
            for (final r in p.runs)
              () {
                final e = n.edgeById(r.edgeId)!;
                final a = n.nodeById(e.fromId)!;
                final b = n.nodeById(e.toId)!;
                final pts = [
                  '${a.x},${a.y}',
                  '${b.x},${b.y}'
                ]..sort();
                return '${e.service.name}|${pts.join('|')}';
              }(): '${r.bendX},${r.bendY},${r.kind.name},${r.is45}',
          };
      final want = sig(net, planStraightenRuns(net, edgeIds: _all(net)));
      expect(want, hasLength(4));
      final rnd = math.Random(20261128);
      for (var round = 0; round < 20; round++) {
        final names = {
          for (final n in net.nodes) n.id: 'n${rnd.nextInt(1 << 30)}_${n.id}',
        };
        final nodes = [
          for (final n in net.nodes)
            NetNode(
                id: names[n.id]!,
                sheetId: n.sheetId,
                x: n.x,
                y: n.y,
                floorIndex: n.floorIndex),
        ]..shuffle(rnd);
        final edges = [
          for (final e in net.edges)
            // Renamed, and half of them reversed.
            rnd.nextBool()
                ? _e('e${rnd.nextInt(1 << 30)}', names[e.fromId]!,
                    names[e.toId]!)
                : _e('e${rnd.nextInt(1 << 30)}', names[e.toId]!,
                    names[e.fromId]!),
        ]..shuffle(rnd);
        final shuffled = Network(nodes: nodes, edges: edges);
        expect(
            sig(shuffled,
                planStraightenRuns(shuffled, edgeIds: _all(shuffled))),
            want,
            reason: 'round $round');
      }
    });

    test('identical typical floors get identical bends', () {
      final a = fan(sheet: 's1', p: 'a');
      final b = fan(sheet: 's2', p: 'b');
      final both = Network(
          nodes: [...a.nodes, ...b.nodes], edges: [...a.edges, ...b.edges]);
      final plan = planStraightenRuns(both, edgeIds: _all(both));
      expect(plan.runs, hasLength(8));
      String bend(String id) {
        final r = plan.runs.firstWhere((r) => r.edgeId == id);
        return '${r.bendX},${r.bendY},${r.kind.name}';
      }

      for (final k in ['1', '2', '3', '4']) {
        expect(bend('a$k'), bend('b$k'), reason: k);
      }
      expect(plan.addedPixelsBySheet['s1'],
          closeTo(plan.addedPixelsBySheet['s2']!, 1e-9));
    });

    test('only the runs in the scope are planned; the others stay obstacles '
        'as drawn', () {
      final net = fan();
      final plan = planStraightenRuns(net, edgeIds: {'1'});
      expect(plan.runs.single.edgeId, '1');
      expect(plan.skipped, isEmpty);
    });
  });
  group('round L fix: two floors on ONE sheet', () {
    // A (0,0) -> B (100,40) on floor 0, off-square. Alone its route is
    // horizontal first, bend at (100, 0) (the 'alone' case above).
    // Floor 1 shares the sheet and has a node N exactly at (100, 0) and a
    // same-service run through (50, -20)-(50, 60), which crosses both
    // one-bend routes of A-B. Neither is on floor 0's plan.
    Network net() => Network(nodes: [
          _n('A', 0, 0),
          _n('B', 100, 40),
          _n('N', 100, 0, floor: 1),
          _n('P', 50, -20, floor: 1),
          _n('Q', 50, 60, floor: 1),
        ], edges: [
          _e('ab', 'A', 'B'),
          _e('pq', 'P', 'Q'),
        ]);

    test('the other floor neither blocks a route nor counts as a crossing',
        () {
      final plan = planStraightenRuns(net(), edgeIds: {'ab'});
      expect(plan.skipped, isEmpty);
      final r = plan.runs.single;
      expect(r.kind, StraightenRoute.horizontalFirst);
      expect((r.bendX, r.bendY), (100.0, 0.0));
    });

    test('the same obstacles on the run\'s OWN floor do block it', () {
      final same = Network(nodes: [
        for (final n in net().nodes)
          NetNode(id: n.id, sheetId: n.sheetId, x: n.x, y: n.y, floorIndex: 0),
      ], edges: net().edges);
      final plan = planStraightenRuns(same, edgeIds: {'ab'});
      expect(plan.runs, isEmpty);
      expect(plan.skipped['ab'], StraightenSkip.noClearRoute);
    });

    test('Flip elbow reads only its own floor too', () {
      expect(
          straightenRouteIsClear(net(),
              fromId: 'A',
              toId: 'B',
              service: ServiceType.coldWater,
              bendX: 100,
              bendY: 0,
              ignoreEdgeIds: {'ab'}),
          isTrue);
    });
  });
}
