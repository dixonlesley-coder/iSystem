// Reference building 5 — a 30-storey OFFICE TOWER (gedung tinggi 30 lantai).
//
// A fixed, hand-checkable input set. Cold water: water meter → ground tank →
// transfer pump TP (with a mirrored parallel STANDBY pump TPS) → fill riser →
// roof tank; the roof tank feeds a top main `A` that splits into a BOOSTED
// branch (booster set → down-riser to the top three floors, index 29..27) and
// a GRAVITY down-riser to floors 26..0. Every floor carries the same public
// toilet core ([_typicalFloor]): a floor tee `T` with two flush-valve WCs, a
// urinal and two lavatories. Hot water on the top three floors: a water
// heater WH fed from BR29, a hot riser HW29 → HW27 to both lavatories of
// each of those floors. Drainage: one 30-storey soil stack to an outfall, one
// stack vent. Rainwater: four 200 m² roof drains, one downpipe. A separate
// FIRE network in TWO designed zones (backlog Z-3): zone 1 — fire tank →
// duty / standby / jockey pumps in parallel (as the apartment) → a header
// feeding TWO Class I hydrant risers with a box on Lantai 1..15; riser a's
// top fills the break tank BT on Lantai 15 (index 14, a roof-typed tank
// below the top storey, read at its floor surface). Zone 2 — the relay room
// on Lantai 15 (FP2 / FP2S / FJ2 from BT, the ground room translated 2.4 m
// north) → header FH2 → two hydrant risers with a box on Lantai 16..30 and
// the sprinkler riser with six heads on the top floor. `fireBreakFloor:
// null` draws the pre-Z single-zone network (kept for the T1 / T2
// regressions). HVAC
// on floor index 15 ("Lantai 16"): an AHU office room (rectangular,
// equal-friction ducts) with eight supply diffusers and its return grilles,
// and an exhausted toilet with an exhaust fan and two exhaust grilles.
// Electrical: an MV service with a customer transformer, a standby genset,
// LVMDP, the essential board PP-E (three lifts, emergency lighting, the MEP
// machines) and thirty 3-phase floor boards PP-Lt1..30. Pure Dart (no
// Flutter import): the engine suite and the app suite build exactly this.
//
// GEOMETRY (round L, 2026-11-28 — the SQUARE drawing). Calibration is
// 0.02 m/px on all thirty sheets (50 px = 1 m). Topology and each run's
// developed length are the specification. No position is typed in this
// file: `squareNetwork` places every node and draws every run from the
// proven layout table `towerSquareSheets()` (`square_layouts.dart`), so
// every leg lies on an axis or a 45-degree diagonal and every run's
// DEVELOPED length x 0.02 is the spec length. Risers share x/y on their
// floors; the typical floor ([_typicalFloor]) is the office's public
// toilet core: the stack D 1.5 m east + 0.5 m south of the floor tee T,
// nine one-bend runs and LAVb's straight 2.5 m branch. The gravity riser
// GR is 3.0 m west of T; the booster riser BR reaches T on a right-angle
// 3.0 m route and sits 1.0 m on a 45-degree leg from the booster set BS.
// Hot water: HW-LAVa is a straight 4.5 m run, HW-LAVb 5.5 m with one bend;
// the heater WH is a straight 2.0 m from BR and a one-bend 2.0 m from HW.
// The upper fire zone is the ground fire layout shifted 4.4 m north, so
// the 3.4 m break-tank fill is a right-angle route. A bend is a node
// `<from>_<to>_k1` minted by the ONE bend rule (`bendNodeBetween`, via
// `bentRun`): bare, or levelled between two below-ceiling ends (GT-TPS and
// the tank-to-standby / jockey pump suctions); the run's edge id stays on
// the leg touching the fixture / plant item, the other leg is `<id>_a`.
//
// STANDBY TRANSFER PUMP. The app reads a supply standby from the DRAWING
// (`parallelStandbyPumps(legOnly: true)`, lib/store/electrical_feed.dart):
// a pump whose two legs share both ends with the duty pump (GT and U0) and
// that the sizer gave a MIRRORED set flow (`parallelLegEdgeIdsOut`). GT → TP
// → U0 is a straight 1.0 + 1.0 m, so the only point 1.0 m from both is TP
// itself: TPS is drawn on 1.5 + 1.5 m legs (the nearest mirrored leg), the
// one length that differs from the brief — 0.5 m beside the line at
// mid-height, each leg a right-angle 0.5 + 1.0 m.
//
// WATER HEATER. The app has no heater component: a heater is a PLANT node
// with no component on both a cold and a hot pipe (`hotWaterHeaters`,
// network/hot_water_pressure.dart). It is not an electrical load
// (`NodeComponent.isElectricalLoad`), so no heater way is synced, and no
// provider sizes its capacity (kW / storage).
//
// RECIRCULATION. No return pipe or HW pump is drawn: the app ASSUMES one DN20
// return along the index path when the developed hot length exceeds 15 m
// (`hotWaterRecircSystemsProvider`), sizes its flow / head / pump from that
// and syncs a 'HW recirculation pump' MEP way.
//
// PRV. [buildTowerNetwork] takes the PRV station floors: each is a
// `NodeComponent.prv` node on the gravity riser, inserted between GR(k+1)
// and GRk: the riser GR(k+1) → PRVk lands on the PRV (floor k, at the riser's
// x/y) and a zero-length run PRVk → GRk joins it to the floor's riser node
// (there is no store intent that places a component on a riser — apartment
// backlog g). An empty list draws none (the BEFORE state).
//
// ROOMS. A room is an APP annotation (`RoomArea`), described here as plain
// data ([kTowerRooms]) and drawn by the app test through `roomAreasProvider`.
// The terminal airflows are the SAME `sizeRoomAir` call the app runs (the
// Room tool's seeded ceiling, the type's ACH, AHU / exhaust fan, rectangular
// equal-friction ducts) and the faces the smallest standard face within the
// app's terminal face-velocity band ([towerTerminalFace]).
library;


import 'package:mechx_engine/electrical/load_kind.dart';
import 'package:mechx_engine/electrical/model.dart';
import 'package:mechx_engine/electrical/sources.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/sizing/air_velocity.dart'
    show AirTerminalKind, terminalFaceVelocityMax;
import 'package:mechx_engine/sizing/grille_sizing.dart';
import 'package:mechx_engine/sizing/network_sizing.dart'
    show DuctShape, DuctSizingMethod;
import 'package:mechx_engine/sizing/room_air.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/standards/ventilation.dart';
import 'package:mechx_engine/units.dart';

import 'reference_building.dart';
import 'square_layouts.dart';
import 'square_network.dart';

export 'reference_building.dart';

/// Number of storeys and the floor-to-floor height.
const int kTowerFloors = 30;
const double kTowerFloorHeightM = 4.0;

/// Sheet ids (one sheet per floor): `s_L1` .. `s_L30`.
final List<String> kTowerSheets = [
  for (var f = 0; f < kTowerFloors; f++) 's_L${f + 1}',
];

/// 0.02 m per pixel ⇒ 50 px = 1 m.
const double kTowerMetersPerPixel = 0.02;

/// The typical-floor fixtures (base ids; the id is `<base><floor>`).
const List<String> kTowerFixtures = ['WCa', 'WCb', 'UR', 'LAVa', 'LAVb'];

/// The fixture type of each base id. No flush-valve urinal type exists
/// (office backlog c): the urinal is `urinalFlushTank`.
const Map<String, PlumbingFixture> kTowerFixtureType = {
  'WCa': PlumbingFixture.waterClosetFlushValve,
  'WCb': PlumbingFixture.waterClosetFlushValve,
  'UR': PlumbingFixture.urinalFlushTank,
  'LAVa': PlumbingFixture.lavatory,
  'LAVb': PlumbingFixture.lavatory,
};

/// Plan length (m) of the cold branch T → fixture.
const Map<String, double> kTowerBranchM = {
  'WCa': 1.0,
  'WCb': 2.0,
  'UR': 3.0,
  'LAVa': 1.5,
  'LAVb': 2.5,
};

/// Plan length (m) of the hot branch HW → lavatory (top three floors).
const Map<String, double> kTowerHotBranchM = {'LAVa': 4.5, 'LAVb': 5.5};

/// Floors served by the boosted branch (index 29..27) and by gravity (26..0).
const List<int> kTowerBoostedFloors = [29, 28, 27];
final List<int> kTowerGravityFloors = [for (var f = 26; f >= 0; f--) f];

/// The riser node feeding floor [f]'s tee: `BR<f>` boosted, `GR<f>` gravity.
String towerRiserNode(int f) => f >= 27 ? 'BR$f' : 'GR$f';

/// Declared tank capacities (litres). No provider sizes a tank (office
/// backlog b), so they are the brief's values.
const double kTowerGroundTankL =
    150000; // backlog T-1: about one day (150 m3/day)
const double kTowerRoofTankL = 30000;
const double kTowerFireTankL = 120000;

/// The six sprinkler heads (top floor) and the fire pump room.
const List<String> kTowerSprinklerHeads = [
  'SP1', 'SP2', 'SP3', 'SP4', 'SP5', 'SP6', //
];
const String kTowerDutyFirePump = 'FP';
const String kTowerStandbyFirePump = 'FPS';
const String kTowerJockeyPump = 'FJ';
const String kTowerTransferPump = 'TP';
const String kTowerStandbyTransferPump = 'TPS';

/// The fire zone break (backlog Z): the break tank on the plant floor and
/// the relay duty / standby / jockey pumps drawing from it.
const String kTowerBreakTank = 'BT';
const String kTowerRelayPump = 'FP2';
const String kTowerRelayStandbyPump = 'FP2S';
const String kTowerRelayJockeyPump = 'FJ2';
const double kTowerBreakTankL = 90000;

/// The plant floor of the fire zone break (index 14, "Lantai 15"): zone 1
/// is the ground pump room serving the hydrant boxes of Lantai 1..15 and
/// refilling BT; zone 2 is the relay room on Lantai 15 serving Lantai
/// 16..30 (hydrant boxes + the top-floor sprinklers).
const int kTowerFireBreakFloor = 14;

/// The hand-picked bore of the jockey legs (mm), as in the apartment.
const double kTowerJockeyLegMm = 25;

/// The two hydrant risers.
const List<String> kTowerHydrantRisers = ['a', 'b'];

// ── HVAC (floor index 15, "Lantai 16") ───────────────────────────────────
const int kTowerHvacFloor = 15;
const String kTowerAhuId = 'AHU1';
const String kTowerExhaustFanId = 'EF1';
const List<String> kTowerDiffusers = [
  'SD1', 'SD2', 'SD3', 'SD4', 'SD5', 'SD6', 'SD7', 'SD8', //
];
const List<String> kTowerExhaustGrilles = ['EG1', 'EG2'];

/// The project duct settings the app test sets (`ductSettingsProvider`).
const DuctShape kTowerDuctShape = DuctShape.rectangular;
const DuctSizingMethod kTowerDuctMethod = DuctSizingMethod.equalFriction;

/// A room annotation as plain data.
class TowerRoom {
  final String name;
  final String sheetId;
  final int floorIndex;
  final double ax, ay, bx, by;
  final RoomType roomType;
  final AirEquipmentKind equipment;
  const TowerRoom({
    required this.name,
    required this.sheetId,
    required this.floorIndex,
    required this.ax,
    required this.ay,
    required this.bx,
    required this.by,
    required this.roomType,
    required this.equipment,
  });

  double get widthM => (bx - ax).abs() * kTowerMetersPerPixel;
  double get depthM => (by - ay).abs() * kTowerMetersPerPixel;
}

/// Kantor: 20.0 m (1000 px) x 30.0 m (1500 px), AHU. Toilet: 4.0 m (200 px)
/// x 6.0 m (300 px), exhausted (extract room: the app gives it an exhaust
/// fan whatever the equipment field says). Both drawn clear of the plumbing
/// and fire nodes (the app test's sheets are 4200 x 1800 px).
const List<TowerRoom> kTowerRooms = [
  TowerRoom(
    name: 'Kantor',
    sheetId: 's_L16',
    floorIndex: kTowerHvacFloor,
    ax: 2500,
    ay: 150,
    bx: 3500,
    by: 1650,
    roomType: RoomType.office,
    equipment: AirEquipmentKind.ahu,
  ),
  TowerRoom(
    name: 'Toilet',
    sheetId: 's_L16',
    floorIndex: kTowerHvacFloor,
    ax: 3700,
    ay: 150,
    bx: 3900,
    by: 450,
    roomType: RoomType.toilet,
    equipment: AirEquipmentKind.fan,
  ),
];

/// The ceiling the app's Room tool seeds on a 4.0 m floor: floor-to-floor
/// less the default `MountingHeights.ceilingDrop` (0.3 m) = 3.7 m.
final double kTowerRoomCeilingM =
    kTowerFloorHeightM - const MountingHeights().ceilingDrop.meters;

/// A room's air sizing exactly as `RoomArea.sizing` runs it.
RoomAirResult towerRoomAir(TowerRoom r) {
  const v = SniVentilationProfile();
  return sizeRoomAir(
    floorArea: Area(r.widthM * r.depthM),
    ceilingHeight: Length(kTowerRoomCeilingM),
    airChangesPerHour: v.recommendedAch(r.roomType).value,
    equipmentKind: r.equipment,
    grilleApplication: v.grilleApplicationFor(r.roomType),
    ductShape: kTowerDuctShape,
    ductMethod: kTowerDuctMethod,
    extractOnly: isExtractRoomType(r.roomType),
  );
}

/// The office room's sized supply airflow (supply = return).
final FlowRate kTowerOfficeAirflow = towerRoomAir(kTowerRooms[0]).airflow;

/// The toilet's sized exhaust airflow.
final FlowRate kTowerToiletAirflow = towerRoomAir(kTowerRooms[1]).airflow;

/// The smallest standard face (`standardGrilleFacesMm`) whose face velocity
/// over the 0.8 free area stays within [maxFace] (backlog F-2: the ONE limit
/// the room sizing and the air-velocity checker share,
/// [towerTerminalLimit]); null when no standard face can carry [q].
(double, double)? towerTerminalFace(FlowRate q, Velocity maxFace) {
  final faces = [...standardGrilleFacesMm]
    ..sort((a, b) => (a.$1 * a.$2).compareTo(b.$1 * b.$2));
  for (final f in faces) {
    final v = q.cubicMetersPerSecond / (f.$1 * f.$2 / 1e6 * 0.8);
    if (v <= maxFace.metersPerSecond + 1e-12) return f;
  }
  return null;
}

/// Backlog F-2 — the ONE face-velocity limit of a terminal of [kind] in room
/// [r] (`terminalFaceVelocityMax`: the room type's grille application capped
/// by the kind's band): office supply 3.0, office return min(3.0, 4.0) =
/// 3.0, toilet (retail) exhaust min(3.5, 4.0) = 3.5 m/s.
Velocity towerTerminalLimit(AirTerminalKind kind, TowerRoom r) =>
    terminalFaceVelocityMax(
        kind, const SniVentilationProfile().grilleApplicationFor(r.roomType));

/// The fewest equal return grilles whose share a standard face carries
/// within the office's return limit (3.0 m/s since backlog F-2; the 4.0 m/s
/// band gave 4): ceil(3.7 / (0.36 x 0.8 x 3.0)) = ceil(4.28) = 5.
int _returnGrilleCount() {
  final limit =
      towerTerminalLimit(AirTerminalKind.returnOrExhaust, kTowerRooms[0]);
  for (var n = 1; n < 100; n++) {
    final q = FlowRate(kTowerOfficeAirflow.cubicMetersPerSecond / n);
    if (towerTerminalFace(q, limit) != null) return n;
  }
  throw StateError('no return grille count');
}

/// The return grilles RG1..RGn (n = [_returnGrilleCount]).
final List<String> kTowerReturnGrilles = [
  for (var i = 1; i <= _returnGrilleCount(); i++) 'RG$i',
];

/// The stamped terminal airflows and faces.
final FlowRate kTowerDiffuserFlow =
    FlowRate(kTowerOfficeAirflow.cubicMetersPerSecond / kTowerDiffusers.length);
final FlowRate kTowerReturnFlow = FlowRate(
    kTowerOfficeAirflow.cubicMetersPerSecond / kTowerReturnGrilles.length);
final FlowRate kTowerExhaustFlow = FlowRate(
    kTowerToiletAirflow.cubicMetersPerSecond / kTowerExhaustGrilles.length);
final (double, double) kTowerDiffuserFaceMm = towerTerminalFace(
    kTowerDiffuserFlow,
    towerTerminalLimit(AirTerminalKind.supply, kTowerRooms[0]))!;
final (double, double) kTowerReturnFaceMm = towerTerminalFace(kTowerReturnFlow,
    towerTerminalLimit(AirTerminalKind.returnOrExhaust, kTowerRooms[0]))!;
final (double, double) kTowerExhaustFaceMm = towerTerminalFace(
    kTowerExhaustFlow,
    towerTerminalLimit(AirTerminalKind.returnOrExhaust, kTowerRooms[1]))!;

/// Edge id convention: `e_<svc>_<from>_<to>`.
NetEdge _edge(ServiceType s, String from, String to,
    {EdgeKind kind = EdgeKind.run, Diameter? sizeOverride}) {
  final tag = switch (s) {
    ServiceType.coldWater => 'cw',
    ServiceType.hotWater => 'hw',
    ServiceType.drainage => 'dr',
    ServiceType.vent => 'vt',
    ServiceType.rainwater => 'rw',
    ServiceType.fireHydrant => 'fh',
    ServiceType.fireSprinkler => 'sp',
    ServiceType.duct => 'sa',
    ServiceType.returnAir => 'ra',
    ServiceType.exhaust => 'ea',
  };
  return NetEdge(
      id: 'e_${tag}_${from}_$to',
      fromId: from,
      toId: to,
      service: s,
      kind: kind,
      sizeOverride: sizeOverride);
}

/// The four roof drains (each 2.0 m from the downpipe RW).
const List<String> _roofDrains = ['RDa', 'RDb', 'RDc', 'RDd'];

/// The building levels.
final BuildingLevels kTowerLevels = BuildingLevels([
  for (var f = 0; f < kTowerFloors; f++)
    Floor('Lantai ${f + 1}', const Length(kTowerFloorHeightM)),
]);

/// The cold-water + drainage nodes and edges of one typical floor [f], fed
/// from its riser node ([towerRiserNode]).
(List<NetNode>, List<NetEdge>) _typicalFloor(
    int f,
    NetNode Function(String, {required int floor, PlumbingFixture? fixture})
        node) {
  const cw = ServiceType.coldWater;
  const dr = ServiceType.drainage;
  final nodes = <NetNode>[
    node('T$f', floor: f),
    for (final b in kTowerFixtures)
      node('$b$f', floor: f, fixture: kTowerFixtureType[b]),
    node('D$f', floor: f),
  ];
  final edges = <NetEdge>[
    _edge(cw, towerRiserNode(f), 'T$f'), // 150 px = 3.0 m
    for (final b in kTowerFixtures) _edge(cw, 'T$f', '$b$f'),
    for (final b in kTowerFixtures) _edge(dr, '$b$f', 'D$f'), // 1.5 m
  ];
  return (nodes, edges);
}

/// The tower's mechanical + fire + HVAC network. [prvFloors] draws a PRV
/// station on the gravity riser at each floor index k (between GR(k+1) and
/// GRk); empty draws none.
Network buildTowerNetwork(
    {List<int> prvFloors = const [],
    int? fireBreakFloor = kTowerFireBreakFloor}) {
  final brk = fireBreakFloor;
  // Positions are not typed here: `squareNetwork` places every node from
  // the layout table (`towerSquareSheets()`).
  NetNode node(
    String id, {
    required int floor,
    NodeRole? role,
    NodeComponent? component,
    PlumbingFixture? fixture,
    double? roofAreaM2,
    double? tankL,
    FlowRate? airflow,
    (double, double)? faceMm,
  }) =>
      NetNode(
        id: id,
        sheetId: kTowerSheets[floor],
        x: 0,
        y: 0,
        floorIndex: floor,
        role: role ??
            component?.role ??
            (fixture != null ? NodeRole.fixture : NodeRole.main),
        component: component,
        fixture: fixture,
        roofAreaM2: roofAreaM2,
        tankCapacityLitres: tankL,
        airflow: airflow,
        faceWidthMm: faceMm?.$1,
        faceHeightMm: faceMm?.$2,
      );
  NetNode plain(String id, {required int floor, PlumbingFixture? fixture}) =>
      node(id, floor: floor, fixture: fixture);

  const top = kTowerFloors - 1;
  const cw = ServiceType.coldWater;
  const hw = ServiceType.hotWater;
  const dr = ServiceType.drainage;
  const rw = ServiceType.rainwater;
  const fh = ServiceType.fireHydrant;
  const sp = ServiceType.fireSprinkler;
  const riser = EdgeKind.riser;
  const hv = kTowerHvacFloor;

  final nodes = <NetNode>[
    // ── Cold water: fill line meter → GT → TP / TPS → riser U → RT ─────────
    node('WM', floor: 0, component: NodeComponent.waterMeter),
    node('GT',
        floor: 0,
        component: NodeComponent.groundTank,
        tankL: kTowerGroundTankL),
    node(kTowerTransferPump, floor: 0, component: NodeComponent.pump),
    node(kTowerStandbyTransferPump, floor: 0, component: NodeComponent.pump),
    for (var f = 0; f <= top; f++) node('U$f', floor: f),
    node('RT',
        floor: top, component: NodeComponent.roofTank, tankL: kTowerRoofTankL),
    // RT → top main A → booster BS → BR riser; A → GR riser.
    node('A', floor: top),
    node('BS', floor: top, component: NodeComponent.boosterSet),
    for (final f in kTowerBoostedFloors) node('BR$f', floor: f),
    for (var f = top; f >= 0; f--) node('GR$f', floor: f),
    for (final k in prvFloors)
      node('PRV$k', floor: k, component: NodeComponent.prv),
    // ── Hot water (top three floors): heater WH → hot riser HW ───────────
    // Backlog G-2 — WH is a typed electric storage water heater (it was an
    // untyped plant node at the roof datum, 120.0 m): wall-hung in Lantai
    // 30's ceiling space (116.0 + 3.7 = 119.7 m, level with BR29 / HW29),
    // sized from the six public lavatories it serves.
    node('WH', floor: top, component: NodeComponent.waterHeater),
    for (final f in kTowerBoostedFloors) node('HW$f', floor: f),
    // Drainage outfall + vent terminal.
    node('OUT', floor: 0),
    node('VTR', floor: top),
    // ── Rainwater ──────────────────────────────────────────────────────
    for (final key in _roofDrains)
      node(key,
          floor: top, component: NodeComponent.roofDrain, roofAreaM2: 200),
    for (var f = top; f >= 0; f--) node('RW$f', floor: f),
    node('RWOUT', floor: 0), // 300 px = 6.0 m
    // ── Fire: tank → duty / standby / jockey → header → risers ───────────
    node('FT',
        floor: 0, component: NodeComponent.groundTank, tankL: kTowerFireTankL),
    node(kTowerDutyFirePump, floor: 0, component: NodeComponent.pump),
    node(kTowerStandbyFirePump, floor: 0, component: NodeComponent.pump),
    node(kTowerJockeyPump, floor: 0, component: NodeComponent.pump),
    node('FH', floor: 0),
    for (var f = 0; f <= top; f++) ...[
      for (final r in kTowerHydrantRisers) ...[
        node('H$r$f', floor: f),
        node('HYD$r$f', floor: f, component: NodeComponent.hydrantBox),
      ],
      if (brk == null || f >= brk) node('S$f', floor: f),
    ],
    if (brk != null) ...[
      // The break: tank BT filled from riser a's top (Ha<brk>), relay duty /
      // standby / jockey pumps from BT, header FH2, upper riser bases.
      node(kTowerBreakTank,
          floor: brk,
          component: NodeComponent.roofTank,
          tankL: kTowerBreakTankL),
      node(kTowerRelayPump, floor: brk, component: NodeComponent.pump),
      node(kTowerRelayStandbyPump, floor: brk, component: NodeComponent.pump),
      node(kTowerRelayJockeyPump, floor: brk, component: NodeComponent.pump),
      node('FH2', floor: brk),
      for (final r in kTowerHydrantRisers) node('H2$r', floor: brk),
    ],
    for (var i = 1; i <= 6; i++)
      node('SP$i', floor: top, component: NodeComponent.sprinklerHead),
    // ── HVAC (floor 15) ──────────────────────────────────────────────────
    node(kTowerAhuId, floor: hv, component: NodeComponent.ahu),
    for (var i = 1; i <= kTowerDiffusers.length; i++)
      node('SD$i',
          floor: hv,
          component: NodeComponent.supplyDiffuser,
          airflow: kTowerDiffuserFlow,
          faceMm: kTowerDiffuserFaceMm),
    for (var i = 1; i <= kTowerReturnGrilles.length; i++)
      node('RG$i',
          floor: hv,
          component: NodeComponent.returnGrille,
          airflow: kTowerReturnFlow,
          faceMm: kTowerReturnFaceMm),
    node(kTowerExhaustFanId, floor: hv, component: NodeComponent.exhaustFan),
    for (var i = 1; i <= kTowerExhaustGrilles.length; i++)
      node('EG$i',
          floor: hv,
          component: NodeComponent.exhaustGrille,
          airflow: kTowerExhaustFlow,
          faceMm: kTowerExhaustFaceMm),
  ];

  final edges = <NetEdge>[
    // Fill line (duty TP 1.0 + 1.0 m; standby TPS 1.5 + 1.5 m).
    _edge(cw, 'WM', 'GT'), // 150 px = 3.0 m
    _edge(cw, 'GT', kTowerTransferPump), // 50 px = 1.0 m
    _edge(cw, kTowerTransferPump, 'U0'), // 50 px = 1.0 m
    _edge(cw, 'GT', kTowerStandbyTransferPump), // 75 px = 1.5 m
    _edge(cw, kTowerStandbyTransferPump, 'U0'), // 75 px = 1.5 m
    for (var f = 1; f <= top; f++) _edge(cw, 'U${f - 1}', 'U$f', kind: riser),
    _edge(cw, 'U$top', 'RT'), // 100 px = 2.0 m
    _edge(cw, 'RT', 'A'), // 100 px = 2.0 m
    // Boosted branch.
    _edge(cw, 'A', 'BS'), // 50 px = 1.0 m
    _edge(cw, 'BS', 'BR$top'), // 50 px = 1.0 m
    for (var i = 1; i < kTowerBoostedFloors.length; i++)
      _edge(
          cw, 'BR${kTowerBoostedFloors[i - 1]}', 'BR${kTowerBoostedFloors[i]}',
          kind: riser),
    // Gravity riser (no branch on 29..27), the PRV stations spliced in.
    _edge(cw, 'A', 'GR$top'), // 50 px = 1.0 m
    for (var f = top; f > 0; f--)
      if (prvFloors.contains(f - 1)) ...[
        _edge(cw, 'GR$f', 'PRV${f - 1}', kind: riser),
        _edge(cw, 'PRV${f - 1}', 'GR${f - 1}'), // 0 px (same x/y)
      ] else
        _edge(cw, 'GR$f', 'GR${f - 1}', kind: riser),
    // Hot water: BR29 → WH (cold feed), WH → HW29, hot riser, lavatories.
    _edge(cw, 'BR$top', 'WH'), // 100 px = 2.0 m
    _edge(hw, 'WH', 'HW$top'), // 100 px = 2.0 m
    for (var i = 1; i < kTowerBoostedFloors.length; i++)
      _edge(
          hw, 'HW${kTowerBoostedFloors[i - 1]}', 'HW${kTowerBoostedFloors[i]}',
          kind: riser),
    for (final f in kTowerBoostedFloors)
      for (final b in kTowerHotBranchM.keys) _edge(hw, 'HW$f', '$b$f'),
  ];
  // Every floor's typical cold-water + drainage branch.
  for (var f = 0; f <= top; f++) {
    final (n, e) = _typicalFloor(f, plain);
    nodes.addAll(n);
    edges.addAll(e);
  }
  edges.addAll([
    // Drainage stack → outfall; one stack vent.
    for (var f = top; f > 0; f--) _edge(dr, 'D$f', 'D${f - 1}', kind: riser),
    _edge(dr, 'D0', 'OUT'), // 500 px = 10.0 m
    _edge(ServiceType.vent, 'D$top', 'VTR', kind: riser),
    // Rainwater.
    for (final id in _roofDrains) _edge(rw, id, 'RW$top'), // 100 px = 2.0 m
    for (var f = top; f > 0; f--) _edge(rw, 'RW$f', 'RW${f - 1}', kind: riser),
    _edge(rw, 'RW0', 'RWOUT'), // 6.0 m
    // Fire: the pump room (duty 2.0 + 2.0 m; standby and jockey 3.0 + 3.0 m,
    // the jockey legs hand-picked DN25).
    _edge(fh, 'FT', kTowerDutyFirePump),
    _edge(fh, kTowerDutyFirePump, 'FH'),
    _edge(fh, 'FT', kTowerStandbyFirePump),
    _edge(fh, kTowerStandbyFirePump, 'FH'),
    _edge(fh, 'FT', kTowerJockeyPump,
        sizeOverride: Diameter.mm(kTowerJockeyLegMm)),
    _edge(fh, kTowerJockeyPump, 'FH',
        sizeOverride: Diameter.mm(kTowerJockeyLegMm)),
    // Two hydrant risers + a box per floor on each.
    _edge(fh, 'FH', 'Ha0'), // 150 px = 3.0 m
    _edge(fh, 'FH', 'Hb0'), // 300 px = 6.0 m
    for (final r in kTowerHydrantRisers) ...[
      for (var f = 1; f <= top; f++)
        if (brk != null && f == brk + 1)
          _edge(fh, 'H2$r', 'H$r$f', kind: riser)
        else
          _edge(fh, 'H$r${f - 1}', 'H$r$f', kind: riser),
      for (var f = 0; f <= top; f++) _edge(fh, 'H$r$f', 'HYD$r$f'), // 2.0 m
    ],
    if (brk != null) ...[
      // Fill: riser a's top → BT ((150, 80) px = 3.4 m + the vertical leg).
      _edge(fh, 'Ha$brk', kTowerBreakTank),
      // Relay pump room (as the ground room).
      _edge(fh, kTowerBreakTank, kTowerRelayPump),
      _edge(fh, kTowerRelayPump, 'FH2'),
      _edge(fh, kTowerBreakTank, kTowerRelayStandbyPump),
      _edge(fh, kTowerRelayStandbyPump, 'FH2'),
      _edge(fh, kTowerBreakTank, kTowerRelayJockeyPump,
          sizeOverride: Diameter.mm(kTowerJockeyLegMm)),
      _edge(fh, kTowerRelayJockeyPump, 'FH2',
          sizeOverride: Diameter.mm(kTowerJockeyLegMm)),
      _edge(fh, 'FH2', 'H2a'), // 150 px = 3.0 m
      _edge(fh, 'FH2', 'H2b'), // 300 px = 6.0 m
    ],
    // Sprinkler riser + six heads on the top floor.
    if (brk == null) _edge(sp, 'FH', 'S0') else _edge(sp, 'FH2', 'S$brk'),
    for (var f = (brk ?? 0) + 1; f <= top; f++)
      _edge(sp, 'S${f - 1}', 'S$f', kind: riser),
    _edge(sp, 'S$top', 'SP1'), // 150 px = 3.0 m
    for (var i = 2; i <= 6; i++) _edge(sp, 'SP${i - 1}', 'SP$i'), // 3.0 m
    // HVAC — supply trunk AHU1 → SD1 → … → SD8 (3.0 m each); return RGn →
    // … → RG1 → AHU1 (3.0 m each); exhaust EF1 → EG1 → EG2 (3.0 m each).
    _edge(ServiceType.duct, kTowerAhuId, 'SD1'),
    for (var i = 2; i <= kTowerDiffusers.length; i++)
      _edge(ServiceType.duct, 'SD${i - 1}', 'SD$i'),
    for (var i = kTowerReturnGrilles.length; i >= 2; i--)
      _edge(ServiceType.returnAir, 'RG$i', 'RG${i - 1}'),
    _edge(ServiceType.returnAir, 'RG1', kTowerAhuId),
    _edge(ServiceType.exhaust, kTowerExhaustFanId, 'EG1'),
    for (var i = 2; i <= kTowerExhaustGrilles.length; i++)
      _edge(ServiceType.exhaust, 'EG${i - 1}', 'EG$i'),
  ]);
  // Round L — drawn on the proven square layout: positions and bends come
  // from `towerSquareSheets()`.
  return squareNetwork(
      nodes: nodes,
      edges: edges,
      sheets: towerSquareSheets(
          prvFloors: prvFloors, fireBreakFloor: fireBreakFloor),
      building: kTowerLevels);
}

/// One way with the load kind's defaults (cos φ / demand factor, lighting
/// flag) — the same field defaults the app's `addCircuit` intent stamps (a
/// motor way: loadW 0 + motorKw).
ElectricalCircuit _way(String id, String name, LoadKind kind,
    {double loadW = 0,
    double? motorKw,
    required double lengthM,
    int? phases,
    String? cableType}) {
  final d = loadDefaults[kind]!;
  return ElectricalCircuit(
    id: id,
    name: name,
    loadKind: kind,
    cosPhi: d.cosPhi,
    demandFactor: d.demandFactor,
    isLighting: kind == LoadKind.lighting,
    loadW: loadW,
    motorKw: motorKw,
    length: Length(lengthM),
    phases: phases,
    phasesUserSet: phases != null,
    cableType: cableType,
  );
}

/// Panel ids.
const String kTowerMainPanelId = 'panel_lvmdp';
const String kTowerEssentialPanelId = 'panel_pp_e';
const String kTowerEssentialFeederId = 'c_feeder_pp_e';
String towerFloorPanelId(int f) => 'panel_pp_lt${f + 1}';
String towerFloorFeederId(int f) => 'c_feeder_lt${f + 1}';

/// The essential board's ways.
const List<String> kTowerLiftWayIds = ['c_lift_1', 'c_lift_2', 'c_lift_3'];
const String kTowerEmergencyLightWayId = 'c_lampu_darurat';

/// Floor board PP-Lt<f+1>: 3-phase 400 V, eight ways, fed from LVMDP.
ElectricalPanel _floorBoard(int f) {
  final t = 'lt${f + 1}';
  String c(String base) => 'c_${base}_$t';
  const lighting = LoadKind.lighting;
  const socket = LoadKind.socket;
  const hvac = LoadKind.hvac;
  return ElectricalPanel(
    id: towerFloorPanelId(f),
    name: 'PP-Lt${f + 1}',
    system: ElectricalSystem.threePhase,
    voltage: const Voltage(400),
    sourceType: PanelSource.feeder,
    fedByCircuitId: towerFloorFeederId(f),
    circuits: [
      _way(c('lampu_a'), 'Lampu A', lighting,
          loadW: 1500, lengthM: 20, phases: 1),
      _way(c('lampu_b'), 'Lampu B', lighting,
          loadW: 1500, lengthM: 25, phases: 1),
      _way(c('lampu_c'), 'Lampu C', lighting,
          loadW: 1500, lengthM: 30, phases: 1),
      _way(c('kk_a'), 'Stop kontak A', socket,
          loadW: 2500, lengthM: 15, phases: 1),
      _way(c('kk_b'), 'Stop kontak B', socket,
          loadW: 2500, lengthM: 20, phases: 1),
      _way(c('kk_c'), 'Stop kontak C', socket,
          loadW: 2500, lengthM: 25, phases: 1),
      _way(c('ac_a'), 'AC A', hvac, loadW: 5000, lengthM: 20, phases: 3),
      _way(c('ac_b'), 'AC B', hvac, loadW: 5000, lengthM: 25, phases: 3),
    ],
  );
}

/// PP-E: the essential (genset-backed) board, 3-phase 400 V, fed from LVMDP
/// over a 20 m FRC feeder; three lifts and the emergency lighting by hand
/// (the MEP machines arrive with the MEP board the app re-feeds onto it).
ElectricalPanel _essentialBoard() => ElectricalPanel(
      id: kTowerEssentialPanelId,
      name: 'PP-E',
      system: ElectricalSystem.threePhase,
      voltage: const Voltage(400),
      sourceType: PanelSource.feeder,
      fedByCircuitId: kTowerEssentialFeederId,
      essential: true,
      circuits: [
        for (var i = 0; i < kTowerLiftWayIds.length; i++)
          _way(kTowerLiftWayIds[i], 'Lift ${i + 1}', LoadKind.motor,
              motorKw: 15, lengthM: 60, phases: 3),
        _way(kTowerEmergencyLightWayId, 'Lampu darurat', LoadKind.lighting,
            loadW: 2000, lengthM: 50, phases: 1),
      ],
    );

/// LVMDP: the service entrance, 3-phase 400 V: the PP-E feeder (20 m, FRC)
/// and thirty floor feeders, manual 15 + 4 x floor index m.
ElectricalPanel _mainBoard() => ElectricalPanel(
      id: kTowerMainPanelId,
      name: 'LVMDP',
      system: ElectricalSystem.threePhase,
      voltage: const Voltage(400),
      circuits: [
        const ElectricalCircuit(
          id: kTowerEssentialFeederId,
          name: 'Feeder PP-E',
          loadKind: LoadKind.feeder,
          feedsPanelId: kTowerEssentialPanelId,
          length: Length(20),
          cableType: 'FRC',
        ),
        for (var f = 0; f < kTowerFloors; f++)
          ElectricalCircuit(
            id: towerFloorFeederId(f),
            name: 'Feeder PP-Lt${f + 1}',
            loadKind: LoadKind.feeder,
            feedsPanelId: towerFloorPanelId(f),
            length: Length(15 + 4.0 * f),
          ),
      ],
    );

/// The app-recommended supply, read from the app's own recommendation on a
/// run with none declared (the app test's BEFORE container) and set here;
/// pass null to any to read it again. Pass 2 (after T1–T4): the 998.8 kVA
/// demand (worst-phase basis 1003.3 kVA) is above the 197 kVA LV ceiling, so
/// `electricalAdvancedProvider.supply` prescribes an MV (20 kV) service on
/// the smallest ladder transformer loaded <= 80 %: 1003.3 / 0.8 = 1254 kVA ⇒
/// 1600 kVA (62.4 %). On MV `recommendedDayaVa` is null, so no PLN daya is
/// declared (the declared rating is the transformer). The unforced genset
/// sizing `sizeGenerator(gensetBackupDemandVa, minKvaForStart:
/// gensetStartFloorFor)` = 1 x 800 kVA (backup 360.6 kVA; the 200 kW fire
/// pump's start floor 764.77 kVA governs; pass 1: 1000 kVA on the 250 kW
/// pump). The power-factor study reads PF 0.867 (above the 0.85 PLN penalty,
/// `needed` false) and quotes 213.6 kvar ⇒ a 250 kvar bank to reach 0.95:
/// that bank is declared (`capacitorBankKvar`). The figures are unchanged
/// when re-read after declaring.
const double? kTowerDeclaredPlnVa = null;
const double? kTowerTransformerKva = 1600;
const double? kTowerGensetKva = 800;
const double? kTowerCapacitorKvar = 250;

/// The tower's electrical project.
ElectricalProject buildTowerElectrical({
  double? declaredPlnVa = kTowerDeclaredPlnVa,
  double? transformerKva = kTowerTransformerKva,
  double? gensetKva = kTowerGensetKva,
  double? capacitorKvar = kTowerCapacitorKvar,
}) =>
    ElectricalProject(
      id: 'ref_tower',
      name: 'Gedung kantor 30 lantai',
      supplyKind: SupplyKind.pln,
      supplyCapacityVa:
          declaredPlnVa == null ? null : ApparentPower(declaredPlnVa),
      transformerKva: transformerKva == null
          ? null
          : ApparentPower.kilovoltAmperes(transformerKva),
      capacitorBankKvar: capacitorKvar,
      sources: ElectricalSources(
        generator: GeneratorSource(
          kva: gensetKva == null
              ? null
              : ApparentPower.kilovoltAmperes(gensetKva),
        ),
      ),
      panels: [
        _mainBoard(),
        _essentialBoard(),
        for (var f = 0; f < kTowerFloors; f++) _floorBoard(f),
      ],
    );

/// The app-prescribed PRV station floors: with no PRV drawn the zone table
/// (`zonesProvider`) reads [20-29, 17-19, 14-16, 11-13, 8-10, 5-7, 2-4, 0-1]
/// — floors 20..29 straight from the roof tank (the boosted 27..29 at the
/// booster's datum), then seven PRV zones of three floors (two at the
/// bottom), each fed at the 255 kPa setpoint — and the solve raises 100
/// `downfeed-over-pressure` findings on floors 0..19. So a station sits at
/// the TOP of each PRV zone, on the gravity riser above floor 19, 16, 13,
/// 10, 7, 4 and 1 (seven PRVs in series).
const List<int> kTowerPrvFloors = [19, 16, 13, 10, 7, 4, 1];

/// Reference building 5 — the office tower.
ReferenceBuilding buildTower(
        {List<int> prvFloors = kTowerPrvFloors,
        int? fireBreakFloor = kTowerFireBreakFloor}) =>
    ReferenceBuilding(
      name: 'Reference 5 - Tower',
      building: kTowerLevels,
      sheets: [
        for (var f = 0; f < kTowerFloors; f++)
          ReferenceSheet(
              id: kTowerSheets[f], name: 'Lantai ${f + 1}', floorIndex: f),
      ],
      calibrations: {
        for (final s in kTowerSheets)
          s: const ScaleCalibration(kTowerMetersPerPixel),
      },
      network: buildTowerNetwork(
          prvFloors: prvFloors, fireBreakFloor: fireBreakFloor),
      electrical: buildTowerElectrical(),
      occupancy: Occupancy.public,
      // Backlog W-4 — 100 staff per floor x 30 floors = 3000.
      population: 3000,
    );
