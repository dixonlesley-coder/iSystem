// Round L (stage L-6) — the house AS IT WAS DRAWN before the square redraw,
// frozen as a test-only fixture for the Straighten command regression.
//
// Same topology, same spec lengths as `house.dart`; the fixtures sit on the
// INTERSECTION of two circles (centre B, radius = the cold branch; centre D,
// radius = the drain — see [_onCircles]), so 12 of its 22 runs are off-square.
// Do not "fix" this file: it is the input the command is tested on.
library;

import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/standards/sni.dart';

import 'house.dart';

export 'reference_building.dart';

const double _ox = 400;
const double _oy = 400;

/// The point at distance [ra] px from [a] AND [rb] px from [b] (two circles'
/// intersection) nearest [near] — all in un-offset drawing pixels.
(double, double) _onCircles((double, double) a, double ra, (double, double) b,
    double rb, (double, double) near) {
  final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
  final d = math.sqrt(dx * dx + dy * dy);
  final along = (ra * ra - rb * rb + d * d) / (2 * d);
  final h = math.sqrt(math.max(0, ra * ra - along * along));
  final mx = a.$1 + along * dx / d, my = a.$2 + along * dy / d;
  final p1 = (mx + h * dy / d, my - h * dx / d);
  final p2 = (mx - h * dy / d, my + h * dx / d);
  double dist((double, double) p) =>
      math.sqrt(math.pow(p.$1 - near.$1, 2) + math.pow(p.$2 - near.$2, 2));
  return dist(p1) <= dist(p2) ? p1 : p2;
}

/// Metres → pixels at the house calibration.
double _px(double meters) => meters / kHouseMetersPerPixel;

NetNode _node(
  String id,
  (double, double) at, {
  required int floor,
  NodeRole role = NodeRole.main,
  NodeComponent? component,
  PlumbingFixture? fixture,
  double? roofAreaM2,
}) =>
    NetNode(
      id: id,
      sheetId: floor == 0 ? kHouseSheetL1 : kHouseSheetL2,
      x: at.$1 + _ox,
      y: at.$2 + _oy,
      floorIndex: floor,
      role: component?.role ?? role,
      component: component,
      fixture: fixture,
      roofAreaM2: roofAreaM2,
    );

NetNode _fixture(String id, (double, double) at, PlumbingFixture f,
        {required int floor}) =>
    _node(id, at, floor: floor, role: NodeRole.fixture, fixture: f);

/// Edge id convention: `e_<svc>_<from>_<to>`.
NetEdge _edge(ServiceType s, String from, String to,
    {EdgeKind kind = EdgeKind.run}) {
  final tag = switch (s) {
    ServiceType.coldWater => 'cw',
    ServiceType.drainage => 'dr',
    ServiceType.vent => 'vt',
    ServiceType.rainwater => 'rw',
    _ => s.name,
  };
  return NetEdge(
      id: 'e_${tag}_${from}_$to',
      fromId: from,
      toId: to,
      service: s,
      kind: kind);
}

/// The DIAGONAL house's mechanical network (the pre-round-L drawing).
Network buildDiagonalHouseNetwork() {
  // ── Lantai 2 (floor index 1, sheet s_L2) ─────────────────────────────────
  const rt = (350.0, -50.0);
  const a1 = (250.0, -50.0); // RT -> A1 = 100 px = 2.0 m (west)
  const b1 = (100.0, -50.0); // A1 -> B1 = 150 px = 3.0 m (west)
  const d1 = (0.0, 25.0); // floor-1 drainage junction (top of soil stack)
  final wc1 = _onCircles(b1, _px(1.0), d1, _px(1.5), (60, -20)); // = (60,-20)
  final lav1 = _onCircles(b1, _px(1.5), d1, _px(1.5), (25, -46));
  final sh1 = _onCircles(b1, _px(2.0), d1, _px(1.5), (72, 46)); // = (72,46)
  const rd = (600.0, 300.0); // roof drain
  const rw1 = (650.0, 300.0); // RD -> RW1 = 50 px = 1.0 m (east)

  // ── Lantai 1 (floor index 0, sheet s_L1) ─────────────────────────────────
  const a0 = (250.0, -50.0); // under A1 (the cold riser)
  const b0 = (50.0, -50.0); // A0 -> B0 = 200 px = 4.0 m (west)
  const c0 = (50.0, 100.0); // B0 -> C0 = 150 px = 3.0 m (south)
  const ks0 = (0.0, 100.0); // C0 -> KS0 = 50 px = 1.0 m (west)
  const hb0 = (300.0, 100.0); // C0 -> HB0 = 250 px = 5.0 m (east)
  const d0 = (0.0, 0.0); // foot of the soil stack; KS0 -> D0 = 100 px = 2.0 m
  const out = (-300.0, 0.0); // D0 -> OUT = 300 px = 6.0 m (west)
  final wc0 = _onCircles(b0, _px(1.0), d0, _px(1.5), (6.5, -74.7));
  final lav0 = _onCircles(b0, _px(1.5), d0, _px(1.5), (71.8, 21.8));
  final sh0 = _onCircles(b0, _px(2.0), d0, _px(1.5), (-49.8, -56.1));
  const rw0 = (650.0, 300.0); // under RW1 (the downpipe)
  const rwout = (650.0, 500.0); // RW0 -> RWOUT = 200 px = 4.0 m (south)

  final nodes = <NetNode>[
    // Lantai 2.
    _node('RT', rt, floor: 1, component: NodeComponent.roofTank),
    _node('A1', a1, floor: 1),
    _node('B1', b1, floor: 1),
    _fixture('WC1', wc1, PlumbingFixture.waterClosetFlushTank, floor: 1),
    _fixture('LAV1', lav1, PlumbingFixture.lavatory, floor: 1),
    _fixture('SH1', sh1, PlumbingFixture.shower, floor: 1),
    _node('D1', d1, floor: 1),
    _node('VTR', d1, floor: 1), // vent terminal, above D1 (a riser)
    _node('RD', rd,
        floor: 1, component: NodeComponent.roofDrain, roofAreaM2: 60),
    _node('RW1', rw1, floor: 1),
    // Lantai 1.
    _node('A0', a0, floor: 0),
    _node('B0', b0, floor: 0),
    _fixture('WC0', wc0, PlumbingFixture.waterClosetFlushTank, floor: 0),
    _fixture('LAV0', lav0, PlumbingFixture.lavatory, floor: 0),
    _fixture('SH0', sh0, PlumbingFixture.shower, floor: 0),
    _node('C0', c0, floor: 0),
    _fixture('KS0', ks0, PlumbingFixture.kitchenSink, floor: 0),
    _fixture('HB0', hb0, PlumbingFixture.hoseBibb, floor: 0),
    _node('D0', d0, floor: 0),
    _node('OUT', out, floor: 0),
    _node('RW0', rw0, floor: 0),
    _node('RWOUT', rwout, floor: 0),
  ];

  const cw = ServiceType.coldWater;
  const dr = ServiceType.drainage;
  const rw = ServiceType.rainwater;
  const riser = EdgeKind.riser;
  final edges = <NetEdge>[
    // Cold water, roof-tank downfeed.
    _edge(cw, 'RT', 'A1'),
    _edge(cw, 'A1', 'B1'),
    _edge(cw, 'B1', 'WC1'),
    _edge(cw, 'B1', 'LAV1'),
    _edge(cw, 'B1', 'SH1'),
    _edge(cw, 'A1', 'A0', kind: riser),
    _edge(cw, 'A0', 'B0'),
    _edge(cw, 'B0', 'WC0'),
    _edge(cw, 'B0', 'LAV0'),
    _edge(cw, 'B0', 'SH0'),
    _edge(cw, 'B0', 'C0'),
    _edge(cw, 'C0', 'KS0'),
    _edge(cw, 'C0', 'HB0'),
    // Drainage (fixture -> junction -> stack -> outfall).
    _edge(dr, 'WC1', 'D1'),
    _edge(dr, 'LAV1', 'D1'),
    _edge(dr, 'SH1', 'D1'),
    _edge(dr, 'D1', 'D0', kind: riser),
    _edge(dr, 'WC0', 'D0'),
    _edge(dr, 'LAV0', 'D0'),
    _edge(dr, 'SH0', 'D0'),
    _edge(dr, 'KS0', 'D0'),
    _edge(dr, 'D0', 'OUT'),
    // Vent: the stack vent from the floor-1 junction to the roof terminal.
    _edge(ServiceType.vent, 'D1', 'VTR', kind: riser),
    // Rainwater: roof drain -> leader -> downpipe -> collector.
    _edge(rw, 'RD', 'RW1'),
    _edge(rw, 'RW1', 'RW0', kind: riser),
    _edge(rw, 'RW0', 'RWOUT'),
  ];
  return Network(nodes: nodes, edges: edges);
}

/// The diagonal house: `buildHouse()` with the pre-round-L network.
ReferenceBuilding buildDiagonalHouse() {
  final h = buildHouse();
  return ReferenceBuilding(
    name: 'Reference 1 - House (diagonal, frozen)',
    building: h.building,
    mounting: h.mounting,
    sheets: h.sheets,
    calibrations: h.calibrations,
    network: buildDiagonalHouseNetwork(),
    electrical: h.electrical,
    occupancy: h.occupancy,
    population: h.population,
    demandUse: h.demandUse,
  );
}
