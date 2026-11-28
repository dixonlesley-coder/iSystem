// Reference building 1 — a two-storey HOUSE (rumah tinggal 2 lantai).
//
// A fixed, hand-checkable input set: roof-tank downfeed cold water to 8
// fixtures, their drainage to a soil stack and outfall, one vent, one roof
// drain + downpipe, and a single-phase house board with 9 ways. No hot
// water, fire, HVAC ducts or rooms. Pure Dart (no Flutter import): the
// engine suite and the app suite (relative import) build exactly this.
//
// GEOMETRY (round L, 2026-11-28 — the SQUARE drawing). Calibration is
// 0.02 m/px on both sheets (50 px = 1 m). Topology and each run's developed
// length are the specification; the node positions and the bends of each run
// come from the proven layout table `houseSquareSheets()`
// (`square_layouts.dart`, `reference_square_layouts_test.dart`), so every
// leg lies on an axis or a 45-degree diagonal and every run's DEVELOPED
// length x 0.02 is the spec length exactly. The trunk runs are straight on
// axis. A fixture that ends a cold branch from the tee B (1.0 / 1.5 / 2.0 m)
// AND starts a 1.5 m drain to the stack D is placed by the leg solve
// (`squareMeet`), on one-bend branches:
//   * Lantai 2 — stack top D1 / VTR at local (25, -25); WC1, LAV1, SH1 all
//     on right-angle branches (6 bends);
//   * Lantai 1 — stack foot D0 at (0, 0); WC0 right-angle both ways, LAV0 a
//     straight 1.5 m cold branch and a right-angle drain, SH0 leaves B0 on a
//     45-degree leg (B0's east and south ports carry the trunk), KS0 a
//     right-angle cold branch and a STRAIGHT 45-degree 2.0 m drain (6 bends).
//     OUT is 6.0 m north of D0 and HB0 5.0 m west of C0 (the free ports).
// A bend is an ordinary bare node minted by the ONE bend rule
// (`bendNodeBetween`, via [bentRun]): `<from>_<to>_k1`. The run's edge id
// stays on the leg touching the fixture; the other leg is `<id>_a`.
// The two plans are not stacked pixel-for-pixel: the cold riser A1/A0 shares
// x/y, the soil stack D1 (25,-25) sits off D0 (0,0) — a riser's length is an
// elevation delta (§10), never its plan offset, so this changes no number.
// The pre-round-L diagonal drawing is frozen in `house_diagonal.dart`.
//
// SHARED FIXTURE NODES. One fixture node carries both its cold-water branch
// and its drainage branch (the model keys services per EDGE, not per node).
library;

import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';

import 'reference_building.dart';
import 'square_layout.dart';
import 'square_layouts.dart';
import 'square_network.dart';

export 'reference_building.dart';

/// Sheet ids (one sheet per floor).
const String kHouseSheetL1 = 's_L1'; // Lantai 1, floor index 0
const String kHouseSheetL2 = 's_L2'; // Lantai 2, floor index 1

/// 0.02 m per pixel ⇒ 50 px = 1 m.
const double kHouseMetersPerPixel = 0.02;

/// The one electrical board.
const String kHousePanelId = 'panel_rumah';

/// The fixed fixture ids (all of them draw cold water; all but HB0 drain).
const List<String> kHouseFixtureIds = [
  'WC1', 'LAV1', 'SH1', 'WC0', 'LAV0', 'SH0', 'KS0', 'HB0', //
];

NetNode _node(
  String id,
  Pt at, {
  required int floor,
  NodeRole role = NodeRole.main,
  NodeComponent? component,
  PlumbingFixture? fixture,
  double? roofAreaM2,
}) =>
    NetNode(
      id: id,
      sheetId: floor == 0 ? kHouseSheetL1 : kHouseSheetL2,
      x: at.$1,
      y: at.$2,
      floorIndex: floor,
      role: component?.role ?? role,
      component: component,
      fixture: fixture,
      roofAreaM2: roofAreaM2,
    );

NetNode _fixture(String id, Pt at, PlumbingFixture f, {required int floor}) =>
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

/// The house's building levels.
const BuildingLevels kHouseLevels = BuildingLevels([
  Floor('Lantai 1', Length(3.5)),
  Floor('Lantai 2', Length(3.5)),
]);

/// The house's mechanical network.
Network buildHouseNetwork() {
  // Positions + bends: the proven square layout (sheet pixels, offset
  // applied). [l1] = Lantai 1 (floor 0, s_L1), [l2] = Lantai 2 (floor 1).
  final sheets = houseSquareSheets();
  final l1 = sheets.firstWhere((s) => s.name == kHouseSheetL1);
  final l2 = sheets.firstWhere((s) => s.name == kHouseSheetL2);
  Pt at(String id) => (l2.nodes.any((n) => n.id == id) ? l2 : l1).at(id);

  // ── Lantai 2 (floor index 1, sheet s_L2) ─────────────────────────────────
  final rt = at('RT');
  final a1 = at('A1'); // RT -> A1 = 100 px = 2.0 m (west)
  final b1 = at('B1'); // A1 -> B1 = 150 px = 3.0 m (west)
  final d1 = at('D1'); // floor-1 drainage junction (top of soil stack)
  final wc1 = at('WC1'), lav1 = at('LAV1'), sh1 = at('SH1');
  final rd = at('RD'); // roof drain
  final rw1 = at('RW1'); // RD -> RW1 = 50 px = 1.0 m (east)

  // ── Lantai 1 (floor index 0, sheet s_L1) ─────────────────────────────────
  final a0 = at('A0'); // under A1 (the cold riser)
  final b0 = at('B0'); // A0 -> B0 = 200 px = 4.0 m (west)
  final c0 = at('C0'); // B0 -> C0 = 150 px = 3.0 m (south)
  final ks0 = at('KS0'); // C0 -> KS0 1.0 m (east, north); KS0 -> D0 2.0 m
  final hb0 = at('HB0'); // C0 -> HB0 = 250 px = 5.0 m (west)
  final d0 = at('D0'); // foot of the soil stack
  final out = at('OUT'); // D0 -> OUT = 300 px = 6.0 m (north)
  final wc0 = at('WC0'), lav0 = at('LAV0'), sh0 = at('SH0');
  final rw0 = at('RW0'); // under RW1 (the downpipe)
  final rwout = at('RWOUT'); // RW0 -> RWOUT = 200 px = 4.0 m (south)

  final nodes = <NetNode>[
    // Lantai 2.
    _node('RT', rt, floor: 1, component: NodeComponent.roofTank),
    _node('A1', a1, floor: 1),
    _node('B1', b1, floor: 1),
    _fixture('WC1', wc1, PlumbingFixture.waterClosetFlushTank, floor: 1),
    _fixture('LAV1', lav1, PlumbingFixture.lavatory, floor: 1),
    _fixture('SH1', sh1, PlumbingFixture.shower, floor: 1),
    _node('D1', d1, floor: 1),
    _node('VTR', at('VTR'), floor: 1), // vent terminal, above D1 (a riser)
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
  final spec = <NetEdge>[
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
  // Draw each run through its layout bends (the bend nodes are appended
  // after the spec nodes; the legs take the run's place in the edge list).
  final edges = <NetEdge>[];
  for (final e in spec) {
    if (e.kind != EdgeKind.run) {
      edges.add(e);
      continue;
    }
    final sheet =
        nodes.firstWhere((n) => n.id == e.fromId).floorIndex == 0 ? l1 : l2;
    final r = sheet.run(e.service, e.fromId, e.toId);
    final via = r.from == e.fromId ? r.via : r.via.reversed.toList();
    edges.addAll(bentRun(e, via, nodes: nodes, building: kHouseLevels));
  }
  return Network(nodes: nodes, edges: edges);
}

/// One way with the load kind's defaults (cos φ / demand factor from
/// [loadDefaults], lighting flag, motor kW for a motor-like kind) — the same
/// field defaults the app's `addCircuit` intent stamps, with the house's
/// load and manual length.
ElectricalCircuit _way(String id, String name, LoadKind kind,
    {double loadW = 0, double? motorKw, required double lengthM}) {
  final d = loadDefaults[kind]!;
  final isMotor = kind == LoadKind.motor || kind == LoadKind.pump;
  return ElectricalCircuit(
    id: id,
    name: name,
    loadKind: kind,
    cosPhi: d.cosPhi,
    demandFactor: d.demandFactor,
    isLighting: kind == LoadKind.lighting,
    motorKw: isMotor ? motorKw : null,
    loadW: isMotor ? 0 : loadW,
    length: Length(lengthM),
  );
}

/// The house's electrical project: one single-phase 220 V board on a
/// declared 4400 VA PLN connection, default (TN-C-S) earthing, nine ways,
/// nothing placed on the plan (manual lengths).
ElectricalProject buildHouseElectrical() => ElectricalProject(
      id: 'ref_house',
      name: 'Rumah tinggal 2 lantai',
      supplyKind: SupplyKind.pln,
      supplyCapacityVa: const ApparentPower(4400),
      panels: [
        ElectricalPanel(
          id: kHousePanelId,
          name: 'Panel Rumah',
          system: ElectricalSystem.singlePhase,
          voltage: const Voltage(220),
          circuits: [
            _way('c_lampu_lt1', 'Lampu Lt1', LoadKind.lighting,
                loadW: 300, lengthM: 12),
            _way('c_lampu_lt2', 'Lampu Lt2', LoadKind.lighting,
                loadW: 250, lengthM: 15),
            _way('c_kk_lt1', 'Stop kontak Lt1', LoadKind.socket,
                loadW: 1200, lengthM: 15),
            _way('c_kk_lt2', 'Stop kontak Lt2', LoadKind.socket,
                loadW: 800, lengthM: 18),
            _way('c_kk_dapur', 'Stop kontak dapur', LoadKind.socket,
                loadW: 2000, lengthM: 10),
            _way('c_ac_k1', 'AC kamar 1', LoadKind.hvac,
                loadW: 750, lengthM: 14),
            _way('c_ac_k2', 'AC kamar 2', LoadKind.hvac,
                loadW: 750, lengthM: 16),
            // A resistive storage water heater: the 'heating' kind (cos φ 1).
            _way('c_pemanas', 'Pemanas air', LoadKind.heating,
                loadW: 1500, lengthM: 12),
            _way('c_pompa', 'Pompa air', LoadKind.pump,
                motorKw: 0.25, lengthM: 8),
          ],
        ),
      ],
    );

/// Reference building 1 — the house.
ReferenceBuilding buildHouse() => ReferenceBuilding(
      name: 'Reference 1 - House',
      building: kHouseLevels,
      sheets: const [
        ReferenceSheet(id: kHouseSheetL1, name: 'Lantai 1', floorIndex: 0),
        ReferenceSheet(id: kHouseSheetL2, name: 'Lantai 2', floorIndex: 1),
      ],
      calibrations: const {
        kHouseSheetL1: ScaleCalibration(kHouseMetersPerPixel),
        kHouseSheetL2: ScaleCalibration(kHouseMetersPerPixel),
      },
      network: buildHouseNetwork(),
      electrical: buildHouseElectrical(),
      occupancy: Occupancy.private,
      // Backlog W-4 — one household of 5 persons (a 2-storey house).
      population: 5,
    );
