// Round L (stage L-5) — the SQUARE LAYOUT PROOF of the five reference
// buildings, before any fixture file is redrawn.
//
// `reference/square_layouts.dart` re-authors every node position and every
// run's bends so that each leg lies on an axis or a 45-degree diagonal and
// each run's DEVELOPED length is its spec length. This suite proves, for
// every sheet of all five buildings:
//
//   1. the sheet is a legal square drawing ([squareSheetDefects]: legs on
//      axis / 45, developed length = spec, bends of 45 / 90 degrees, no
//      same-service overlap / crossing, distinct ports, no leg through a
//      foreign node, no two services drawn on top of each other);
//   2. it is the SAME building: the layout's node ids and its runs (service,
//      ends, spec length) are exactly those of the fixture network on that
//      sheet — read through the bend-chain primitive, so the check holds
//      both before and after the fixture is redrawn;
//   3. the `ceiling` flag of every node is the engine's own run-connection
//      level, so the runs whose bends the ONE bend rule LEVELS are exactly
//      the pinned lists below.
//
// The helper geometry ([squarePolyline], [squareMeet]) and each check of
// [squareSheetDefects] are pinned first on hand-computed cases.
import 'dart:math' as math;

import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:test/test.dart';

import 'reference/apartment.dart';
import 'reference/house.dart';
import 'reference/office.dart';
import 'reference/shophouse.dart';
import 'reference/square_layout.dart';
import 'reference/square_layouts.dart';
import 'reference/tower.dart';

const _cw = ServiceType.coldWater;
const _dr = ServiceType.drainage;

/// 25 x sqrt(2): the offset of a 50 px (1.0 m) leg on a 45-degree diagonal.
const double _d50 = 25 * math.sqrt2; // 35.3553...

Matcher _near(double v) => closeTo(v, 1e-9);

void _expectPt(Pt p, double x, double y) {
  expect(p.$1, _near(x));
  expect(p.$2, _near(y));
}

/// How many legs of [sheets] lie on a 45-degree diagonal.
int _diagonalLegs(List<SqSheet> sheets) {
  var n = 0;
  for (final s in sheets) {
    for (final r in s.runs) {
      final p = s.points(r);
      for (var i = 1; i < p.length; i++) {
        final dx = (p[i].$1 - p[i - 1].$1).abs();
        final dy = (p[i].$2 - p[i - 1].$2).abs();
        if (dx > 1e-6 && dy > 1e-6) n++;
      }
    }
  }
  return n;
}

/// Runs of [sheets] with 0 / 1 / 2 bends.
List<int> _bends(List<SqSheet> sheets) {
  final h = [0, 0, 0];
  for (final s in sheets) {
    final x = s.bendHistogram;
    for (var i = 0; i < 3; i++) {
      h[i] += x[i];
    }
  }
  return h;
}

List<String> _levelled(List<SqSheet> sheets) =>
    [for (final s in sheets) ...s.levelledBendRuns];

List<String> _twoBendRuns(List<SqSheet> sheets) => [
      for (final s in sheets)
        for (final r in s.runs)
          if (r.via.length == 2) '${s.name} ${r.label}',
    ];

/// Proof 1: no defect on any sheet — and the ENGINE agrees: drawn as a
/// network (each bend a bare node, each leg a run) no leg is off-square
/// ([runSquareness]) and the Straighten planner plans nothing.
void _expectSquare(List<SqSheet> sheets) {
  for (final s in sheets) {
    expect(squareSheetDefects(s), isEmpty, reason: s.name);
    final nodes = <NetNode>[
      for (final n in s.nodes)
        NetNode(
            id: n.id, sheetId: s.name, x: n.at.$1, y: n.at.$2, floorIndex: 0),
    ];
    final edges = <NetEdge>[];
    for (var i = 0; i < s.runs.length; i++) {
      final r = s.runs[i];
      var from = r.from;
      for (var k = 0; k <= r.via.length; k++) {
        final last = k == r.via.length;
        final to = last ? r.to : 'k${i}_$k';
        if (!last) {
          nodes.add(NetNode(
              id: to,
              sheetId: s.name,
              x: r.via[k].$1,
              y: r.via[k].$2,
              floorIndex: 0));
        }
        edges.add(NetEdge(
            id: 'e${i}_$k', fromId: from, toId: to, service: r.service));
        from = to;
      }
    }
    final net = Network(nodes: nodes, edges: edges);
    for (final e in net.edges) {
      expect(runSquareness(e, net), isNot(RunSquareness.offSquare),
          reason: '${s.name} ${e.id}');
    }
    expect(offSquareRunIds(net), isEmpty, reason: s.name);
    expect(
        planStraightenRuns(net, edgeIds: {for (final e in net.edges) e.id})
            .isEmpty,
        isTrue,
        reason: s.name);
  }
}

/// Proofs 2 + 3: [sheets] is the building [b] (network [net]).
void _expectSameBuilding(
    List<SqSheet> sheets, ReferenceBuilding b, Network net) {
  expect({for (final s in sheets) s.name}, {for (final s in b.sheets) s.id});
  for (final s in sheets) {
    final ids = {for (final n in s.nodes) n.id};
    final real = [
      for (final n in net.nodes)
        if (n.sheetId == s.name) n,
    ];
    // Node ids: every layout node is a fixture node; a fixture node the
    // layout does not name must be a BEND of a redrawn run.
    expect({for (final n in real) n.id}.containsAll(ids), isTrue,
        reason: '${s.name} nodes');
    for (final n in real) {
      if (!ids.contains(n.id)) {
        expect(isBendNode(net, n.id), isTrue, reason: '${s.name} ${n.id}');
        continue;
      }
      // The `ceiling` flag is the engine's run-connection level.
      final z = runConnectionElevation(n, b.building, b.mounting).meters;
      final zc = b.building.ceilingElevationOf(n.floorIndex, b.mounting).meters;
      expect(s.node(n.id).ceiling, (z - zc).abs() <= 1e-6,
          reason: '${s.name} ${n.id} ceiling flag');
    }
    // Runs: walk every fixture run on the sheet through its bends (the
    // nodes the layout does not name) to the two layout nodes it joins:
    // one layout run per such pipe, same service, spec length = the
    // fixture's developed length.
    final seen = <String>{};
    var pipes = 0;
    for (final e in net.edges) {
      if (e.kind != EdgeKind.run || seen.contains(e.id)) continue;
      if (net.nodeById(e.fromId)!.sheetId != s.name) continue;
      seen.add(e.id);
      var px = runPixelLength(e, net);
      final ends = <String>[];
      for (var at in [e.fromId, e.toId]) {
        var edge = e;
        while (!ids.contains(at)) {
          final next = net.edgesAt(at).firstWhere((x) => x.id != edge.id);
          expect(next.service, e.service);
          seen.add(next.id);
          px += runPixelLength(next, net);
          at = next.fromId == at ? next.toId : next.fromId;
          edge = next;
        }
        ends.add(at);
      }
      pipes++;
      final r = s.run(e.service, ends[0], ends[1]);
      expect(r.lengthPx, closeTo(px, 1e-9 * math.max(1.0, px)),
          reason: '${s.name} ${r.label}');
    }
    expect(s.runs.length, pipes, reason: '${s.name} run count');
  }
}

void main() {
  group('squarePolyline', () {
    test('one leg: a straight run that already measures the length', () {
      expect(squarePolyline((0, 0), (100, 0), 100, [Dir.e]), isEmpty);
      // 50 px on a diagonal: (25 sqrt2, 25 sqrt2).
      expect(squarePolyline((0, 0), (_d50, _d50), 50, [Dir.se]), isEmpty);
      expect(() => squarePolyline((0, 0), (100, 0), 120, [Dir.e]),
          throwsStateError);
      expect(() => squarePolyline((0, 0), (100, 10), 100, [Dir.e]),
          throwsStateError);
    });

    test('two legs: the right-angle route is |dx| + |dy| long', () {
      // (0,0) -> (60,-80): east 60 then north 80 = 140.
      final via = squarePolyline((0, 0), (60, -80), 140, [Dir.e, Dir.n]);
      expect(via, hasLength(1));
      _expectPt(via.single, 60, 0);
      // Any other length has no one-bend right-angle route.
      expect(() => squarePolyline((0, 0), (60, -80), 150, [Dir.e, Dir.n]),
          throwsStateError);
    });

    test('two legs: the 45-degree route is max + (sqrt2 - 1) x min long', () {
      // (0,0) -> (100,40): 45 leg covers (40,40) = 40 sqrt2, then east 60.
      const len = 40 * math.sqrt2 + 60;
      final via = squarePolyline((0, 0), (100, 40), len, [Dir.se, Dir.e]);
      _expectPt(via.single, 40, 40);
    });

    test('three legs: every length between the 45 and right-angle routes', () {
      // (0,0) -> (100,40), 150 px along east, south-east, east is NOT
      // possible (east twice is one direction short); east, south-east,
      // south is: a + d/sqrt2 = 100, d/sqrt2 + c = 40, a + d + c = 130
      // => d (1 - sqrt2) = -10 => d = 10 / (sqrt2 - 1) = 24.1421,
      // a = 100 - 17.0711 = 82.9289, c = 40 - 17.0711 = 22.9289.
      final via =
          squarePolyline((0, 0), (100, 40), 130, [Dir.e, Dir.se, Dir.s]);
      expect(via, hasLength(2));
      _expectPt(via[0], 82.92893218813452, 0);
      _expectPt(via[1], 100, 17.071067811865476);
    });

    test('three legs: an overshoot jog above the right-angle length', () {
      // (0,0) -> (-60,0) in 100 px: north a, west 60, south a => a = 20.
      final via = squarePolyline((0, 0), (-60, 0), 100, [Dir.n, Dir.w, Dir.s]);
      _expectPt(via[0], 0, -20);
      _expectPt(via[1], -60, -20);
    });

    test('a leg below the minimum, or a fold-back, is refused', () {
      // East 97 then north 3: the 3 px leg is under the 5 px minimum.
      expect(() => squarePolyline((0, 0), (97, -3), 100, [Dir.e, Dir.n]),
          throwsStateError);
      expect(() => squarePolyline((0, 0), (50, 0), 100, [Dir.e, Dir.w]),
          throwsStateError);
    });
  });

  group('squareMeet', () {
    test('the shophouse WC: 1.0 m from B and 1.5 m from D, 1.5 m apart', () {
      // B (0,0) east a, north b; D (75,0) north e, west f.
      //   x: a = 75 - f ; y: -b = -e ; a + b = 50 ; e + f = 75
      //   => b = e, a = 75 - (75 - b) = b => a = b = 25, e = 25, f = 50.
      final m =
          squareMeet((0, 0), 50, [Dir.e, Dir.n], (75, 0), 75, [Dir.n, Dir.w]);
      _expectPt(m.at, 25, -25);
      _expectPt(m.viaA.single, 25, 0);
      _expectPt(m.viaB.single, 75, -25);
    });

    test('a straight route and a two-bend route (1 + 3 legs)', () {
      // A (0,0) east 40 straight; B (100,-30) south, west, north with 110:
      //   ends at (40, 0): west 60; south c - north e = 30, c + e = 50
      //   => c = 40, e = 10.
      final m = squareMeet(
          (0, 0), 40, [Dir.e], (100, -30), 110, [Dir.s, Dir.w, Dir.n]);
      _expectPt(m.at, 40, 0);
      expect(m.viaA, isEmpty);
      _expectPt(m.viaB[0], 100, 10);
      _expectPt(m.viaB[1], 40, 10);
    });

    test('no meeting point is a StateError', () {
      expect(
          () => squareMeet(
              (0, 0), 50, [Dir.e, Dir.n], (500, 0), 75, [Dir.n, Dir.w]),
          throwsStateError);
    });
  });

  group('squareSheetDefects', () {
    SqSheet sheet(List<SqNode> n, List<SqRun> r) => SqSheet('t', n, r);
    const a = SqNode('A', (0, 0));
    const b = SqNode('B', (100, 0));
    const c = SqNode('C', (100, 100));
    const e = SqNode('E', (50, 0));

    test('a legal sheet has none', () {
      expect(
          squareSheetDefects(sheet([
            a,
            b,
            c
          ], [
            const SqRun(_cw, 'A', 'B', 100),
            const SqRun(_cw, 'A', 'C', 200, [(0, 100)]),
            const SqRun(_dr, 'B', 'C', 100),
          ])),
          isEmpty);
    });

    test('an off-square leg', () {
      const x = SqNode('X', (100, 30));
      final d = squareSheetDefects(sheet(
          [a, x], [SqRun(_cw, 'A', 'X', math.sqrt(100 * 100 + 30 * 30))]));
      expect(d.single, contains('off-square'));
    });

    test('a developed length that is not the spec length', () {
      final d =
          squareSheetDefects(sheet([a, b], [const SqRun(_cw, 'A', 'B', 120)]));
      expect(d.single, contains('spec 120'));
    });

    test('a same-service overlap and a crossing', () {
      // A-B along y = 0 and E-B on the same line: overlap.
      var d = squareSheetDefects(sheet([
        a,
        b,
        e
      ], [
        const SqRun(_cw, 'A', 'B', 100),
        const SqRun(_cw, 'E', 'B', 50),
      ]));
      expect(d.any((x) => x.contains('overlap')), isTrue);
      // A-C' vertical through the middle of a horizontal run: crossing.
      const p = SqNode('P', (50, -50)), q = SqNode('Q', (50, 50));
      d = squareSheetDefects(sheet([
        a,
        b,
        p,
        q
      ], [
        const SqRun(_cw, 'A', 'B', 100),
        const SqRun(_cw, 'P', 'Q', 100),
      ]));
      expect(d.single, contains('crosses'));
      // Different services may cross.
      expect(
          squareSheetDefects(sheet([
            a,
            b,
            p,
            q
          ], [
            const SqRun(_cw, 'A', 'B', 100),
            const SqRun(_dr, 'P', 'Q', 100),
          ])),
          isEmpty);
    });

    test('two services drawn on top of each other', () {
      final d = squareSheetDefects(sheet([
        a,
        b,
        e
      ], [
        const SqRun(_cw, 'A', 'B', 100),
        const SqRun(_dr, 'E', 'B', 50),
      ]));
      expect(d.any((x) => x.contains('on top of each other')), isTrue);
    });

    test('two same-service legs sharing a port', () {
      // Both leave A due east for 20 px, then part.
      const p = SqNode('P', (20, -80)), q = SqNode('Q', (20, 80));
      final d = squareSheetDefects(sheet([
        a,
        p,
        q
      ], [
        const SqRun(_cw, 'A', 'P', 100, [(20, 0)]),
        const SqRun(_cw, 'A', 'Q', 100, [(20, 0)]),
      ]));
      expect(d.any((x) => x.contains('share a port at A')), isTrue);
    });

    test('a leg through a foreign node; a node ON the end is allowed', () {
      final d = squareSheetDefects(
          sheet([a, b, e], [const SqRun(_cw, 'A', 'B', 100)]));
      expect(d.single, contains('passes through E'));
      const onB = SqNode('VTR', (100, 0));
      expect(
          squareSheetDefects(
              sheet([a, b, onB], [const SqRun(_cw, 'A', 'B', 100)])),
          isEmpty);
    });

    test('a 0 px splice is not a leg', () {
      const prv = SqNode('PRV', (0, 0), ceiling: false);
      expect(
          squareSheetDefects(sheet([
            a,
            prv,
            b
          ], [
            const SqRun(_cw, 'PRV', 'A', 0),
            const SqRun(_cw, 'A', 'B', 100),
          ])),
          isEmpty);
    });

    test('levelledBendRuns: a pressurised bend between two low ends only', () {
      const lo1 = SqNode('P1', (0, 0), ceiling: false);
      const lo2 = SqNode('P2', (50, 50), ceiling: false);
      const hi = SqNode('M', (100, 0));
      final s = sheet([
        lo1,
        lo2,
        hi
      ], [
        const SqRun(_cw, 'P1', 'P2', 100, [(50, 0)]), // low-low: levelled
        const SqRun(_dr, 'P2', 'P1', 100, [(0, 50)]), // gravity: never
        const SqRun(_cw, 'P2', 'M', 100, [(100, 50)]), // one end at ceiling
      ]);
      expect(s.levelledBendRuns, ['coldWater P1-P2']);
    });
  });

  group('house', () {
    final sheets = houseSquareSheets();
    test('is a legal square drawing', () => _expectSquare(sheets));
    test('is the house', () {
      final b = buildHouse();
      _expectSameBuilding(sheets, b, b.network);
    });
    test('shape', () {
      // Lantai 1: 7 straight (A0-B0, B0-C0, C0-HB0, B0-LAV0, KS0-D0,
      // D0-OUT, RW0-RWOUT), 6 one-bend. Lantai 2: 3 straight (RT-A1,
      // A1-B1, RD-RW1), 6 one-bend (three fixtures x cold + drain).
      expect(_bends(sheets), [10, 12, 0]);
      // 45-degree legs: SH0's first cold leg and the KS0 drain.
      expect(_diagonalLegs(sheets), 2);
      expect(_levelled(sheets), isEmpty);
      // Lantai 2 (B1 at (500, 350)): WC1 north 12.5 / west 37.5;
      // D1 at (425, 375).
      final l2 = sheets[1];
      _expectPt(l2.at('WC1'), 462.5, 337.5);
      _expectPt(l2.at('LAV1'), 475, 400);
      _expectPt(l2.at('SH1'), 437.5, 312.5);
      // Lantai 1 (C0 at (450, 500), D0 at (400, 400)): KS0 is 100 px on
      // the south-east diagonal from D0 = D0 + (50 sqrt2, 50 sqrt2).
      _expectPt(sheets[0].at('KS0'), 400 + 2 * _d50, 400 + 2 * _d50);
    });
  });

  group('shophouse', () {
    final sheets = shophouseSquareSheets();
    test('is a legal square drawing', () => _expectSquare(sheets));
    test('is the shophouse row', () {
      final b = buildShophouse();
      _expectSameBuilding(sheets, b, b.network);
    });
    test('shape', () {
      // Per unit: 12 straight (WM-GT, GT-TP, TP-U0, U2-RT, RT-BS, BS-A2,
      // A-B on three floors, D0-OUT, RD-RW2, RW0-RWOUT) and 14 one-bend
      // (3 floors x (WC + LAV) x (cold + drain) = 12, KS0 cold + drain = 2);
      // x 3 units.
      expect(_bends(sheets), [36, 42, 0]);
      // The Lantai-1 sink drains on a 45-degree first leg: one per unit.
      expect(_diagonalLegs(sheets), 3);
      expect(_levelled(sheets), isEmpty);
      // Unit A, B0 at (590, 250): WC0 east 25 / north 25.
      _expectPt(sheets[0].at('WC0_A'), 615, 225);
      // Units are translations: unit B is unit A + 300 px.
      final a = sheets[0].at('KS0_A'), bb = sheets[0].at('KS0_B');
      _expectPt(bb, a.$1 + kShopPitchPx, a.$2);
    });
  });

  group('office', () {
    final sheets = officeSquareSheets();
    test('is a legal square drawing', () => _expectSquare(sheets));
    test('is the office', () {
      final b = buildOffice();
      _expectSameBuilding(sheets, b, b.network);
    });
    test('shape', () {
      // Every fixture is on a one-bend cold branch and a one-bend drain:
      // 4 floors x 5 fixtures x 2 = 40 bent runs; everything else straight.
      expect(_bends(sheets)[1], 40);
      expect(_bends(sheets)[2], 0);
      // The tee carries six pipes and the stack six, so per floor WCa
      // (cold + drain), LAVa (cold + drain) and LAVb (cold) take a
      // 45-degree first leg: 5 x 4 floors.
      expect(_diagonalLegs(sheets), 20);
      expect(_levelled(sheets), isEmpty);
      // The stack is (+50, -50) px from the tee T (250, 700); WCb = T +
      // (12.5, -87.5): north 87.5 then east 12.5 (= 100 px = 2.0 m).
      _expectPt(sheets[0].at('D0'), 300, 650);
      _expectPt(sheets[0].at('WCb0'), 262.5, 612.5);
    });
  });

  group('apartment', () {
    for (final prv in <int?>[null, kAptPrvFloor]) {
      final sheets = apartmentSquareSheets(prvFloor: prv);
      test('is a legal square drawing (PRV floor $prv)',
          () => _expectSquare(sheets));
      test('is the apartment (PRV floor $prv)', () {
        final b = buildApartment(prvFloor: prv);
        _expectSameBuilding(sheets, b, b.network);
      });
    }
    test('shape', () {
      final sheets = apartmentSquareSheets(prvFloor: kAptPrvFloor);
      // One-bend runs: per floor M-Kb (1) + per unit LAV (cold + drain),
      // SH cold, KS cold, WC drain (5) x 2 = 11 x 12 floors = 132; the BR
      // trunk on floors 10 and 11 (2); Da0-J, Db0-J (2); the standby and
      // jockey suction + discharge (4) = 140. No two-bend run.
      expect(_bends(sheets)[1], 140);
      expect(_bends(sheets)[2], 0);
      // 45-degree legs: per unit the lavatory's cold + drain first legs
      // (2 x 2 x 12 = 48), the two pump discharges into the header (2) and
      // the straight BS -> BR11 run (1).
      expect(_diagonalLegs(sheets), 51);
      // Tank (floor) to pump (floor): the bend is levelled.
      expect(_levelled(sheets), ['fireHydrant FT-FPS', 'fireHydrant FT-FJ']);
      // BR = BS (250, 850) + 50 px south-east; M (300, 800) -> BR is then
      // south 50 + 25 sqrt2 and west 50 - 25 sqrt2: 100 px = 2.0 m.
      _expectPt(kAptBr, 250 + _d50, 850 + _d50);
      expect((kAptBr.$2 - kAptM.$2) + (kAptM.$1 - kAptBr.$1), _near(100));
      // The standby pump: FT east c, north d; FH south-east a, south b:
      //   a / sqrt2 = c ; 1100 + a / sqrt2 + b = 1300 - d ; a + b = 150 ;
      //   c + d = 150 => b = 50, a = 100, c = 50 sqrt2, d = 150 - 50 sqrt2.
      _expectPt(sheets[0].at('FPS'), 1300 + 2 * _d50, 1150 + 2 * _d50);
      _expectPt(sheets[0].at('FJ'), 1300 - 2 * _d50, 1150 + 2 * _d50);
      // The two stacks are 250 px apart on one line; J is 75 px north and
      // midway: 75 + 125 = 200 px = 4.0 m from each.
      _expectPt(sheets[0].at('Da0'), 250, 575);
      _expectPt(sheets[0].at('Db0'), 500, 575);
      _expectPt(sheets[0].at('J'), 375, 500);
    });
  });

  group('tower', () {
    final variants = <(List<int>, int?)>[
      (const [], kTowerFireBreakFloor),
      (kTowerPrvFloors, kTowerFireBreakFloor),
      (const [], null),
    ];
    for (final (prv, brk) in variants) {
      final sheets = towerSquareSheets(prvFloors: prv, fireBreakFloor: brk);
      test('is a legal square drawing (PRV $prv, break $brk)',
          () => _expectSquare(sheets));
      test('is the tower (PRV $prv, break $brk)', () {
        final b = buildTower(prvFloors: prv, fireBreakFloor: brk);
        _expectSameBuilding(sheets, b, b.network);
      });
    }
    test('shape', () {
      final sheets = towerSquareSheets(prvFloors: kTowerPrvFloors);
      // One-bend runs: 30 floors x 5 fixtures x (cold + drain) = 300; the
      // BR trunk on floors 27..29 (3); GT-TPS, TPS-U0 (2); the two pump
      // rooms' standby + jockey legs (8); the break-tank fill (1); WH's
      // cold feed and hot outlet (2) = 316.
      expect(_bends(sheets)[1], 316);
      // Two-bend runs: only the 5.5 m hot branch to LAVb, three floors.
      expect(_twoBendRuns(sheets), [
        's_L28 hotWater HW27-LAVb27',
        's_L29 hotWater HW28-LAVb28',
        's_L30 hotWater HW29-LAVb29',
      ]);
      // 45-degree legs: the toilet core's five per floor (150), the four
      // pump discharges (4), BS -> BR29 (1) and the straight hot branch to
      // LAVa on three floors (3).
      expect(_diagonalLegs(sheets), 158);
      expect(_levelled(sheets), [
        'coldWater GT-TPS',
        'fireHydrant FT-FPS',
        'fireHydrant FT-FJ',
        'fireHydrant BT-FP2S',
        'fireHydrant BT-FJ2',
      ]);
      // BR = BS (300, 650) + 50 px north-east; T (400, 700) -> BR is west
      // 100 - 25 sqrt2 and north 50 + 25 sqrt2: 150 px = 3.0 m.
      _expectPt(kTowerBr, 300 + _d50, 650 - _d50);
      expect(
          (kTowerT.$1 - kTowerBr.$1) + (kTowerT.$2 - kTowerBr.$2), _near(150));
      // The standby transfer pump: 25 px beside the 100 px GT-U0 line at
      // mid-height: 25 + 50 = 75 px = 1.5 m per leg.
      _expectPt(sheets[0].at('TPS'), 125, 800);
      // The break tank: 150 px west + 20 px north of riser a's top
      // (1450, 1100): 170 px = 3.4 m.
      _expectPt(sheets[14].at('BT'), 1300, 1080);
      // LAVa is placed by the leg solve; the hot riser is 225 px (4.5 m)
      // north-west of it on the diagonal.
      final la = sheets[29].at('LAVa29'), hw = sheets[29].at('HW29');
      _expectPt(hw, la.$1 - 225 / math.sqrt2, la.$2 - 225 / math.sqrt2);
      // The same hot riser point on all three boosted floors.
      _expectPt(sheets[27].at('HW27'), hw.$1, hw.$2);
      _expectPt(sheets[28].at('HW28'), hw.$1, hw.$2);
    });

    test('typical floors are identical', () {
      final sheets = towerSquareSheets();
      for (final b in kTowerFixtures) {
        final p = sheets[1].at('${b}1');
        for (var f = 0; f < kTowerFloors; f++) {
          _expectPt(sheets[f].at('$b$f'), p.$1, p.$2);
        }
      }
    });
  });
}
