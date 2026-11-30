// Round L, stage L-0 — SPLIT INVARIANCE through the app's stores.
//
// Each reference building is loaded twice through the real store intents:
// as drawn, and with EVERY run split at a collinear point by the node the
// ONE bend rule mints (`bendNodeBetween`, bare or levelled). A collinear
// bend adds no pipe, so every figure a printed surface reads must be
// identical: sizes and flows per leg, the delivered residual at every
// original node, pump / booster / fire / jockey / fan duties, PRV zones, the
// mains-pressure verdicts, BOM pipe metres per line, the electrical ways the
// MEP sync mints from the drawn plant (the topology readers
// `parallelFirePumpRoles` / `parallelStandbyPumps` in
// `store/electrical_feed.dart`), and the SET of Review issue kinds.
//
// ONE recorded exception: the hot-water recirculation loop. Its dead-leg
// boundary is the last drawn vertex before a fixture (a main drawn to its
// last elbow is circulated up to that elbow — pinned since Round 26), and a
// bend on a hot branch to a fixture is such a vertex: the circulated length
// grows by the leg before the bend (the conservative direction: more heat
// loss, more recirculation flow). No topological rule can tell the two
// apart, so the rule is kept and the consequence pinned below. (Fix round
// 2: the whole-pipe reading was tried and backed out — it deletes the loop
// of a main that ends in a bare node before its last fixture. Open owner
// decision, docs/PROJECT-HISTORY.md Round L (3).)
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/design_issues_store.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/store/fire_store.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sizing_store.dart';
import 'package:mechx/store/solve_store.dart';
import 'package:mechx/store/tank_fill_store.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/sizing/hot_water.dart' show waterSpecificHeat;
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/sizing/fan.dart' show FanDuty;
import 'package:mechx_engine/sizing/pump.dart' show PumpDuty;
import 'package:mechx_engine/standards/sni.dart' show PlumbingFixture;
import 'package:mechx_engine/units.dart';

import 'reference_drawing_loader.dart';
import '../packages/mechx_engine/test/reference/split_runs.dart';

String _n(double v) => v.toStringAsFixed(9);

String _pump(PumpDuty? d) => d == null
    ? '-'
    : 'hyd=${_n(d.hydraulicPower.watts)} shaft=${_n(d.shaftPower.watts)} '
        'motor=${_n(d.selectedMotor.watts)}';

String _fan(FanDuty d) => 'q=${_n(d.airflow.cubicMetersPerSecond)} '
    'sp=${_n(d.totalStaticPressure.pascals)} motor=${_n(d.selectedMotor.watts)}';

/// Drop the split suffixes so a leg / bend reads as its original run.
String _norm(String s) => s.replaceAll('__s', '').replaceAll('__k', '');

/// Every compared figure of a loaded building, as `section|key -> text`.
Map<String, String> _figures(ProviderContainer c, Network original) {
  final out = <String, String>{};
  final sizing = c.read(sizingProvider);
  final net = c.read(sizingNetworkProvider);
  for (final e in net.edges) {
    final s = sizing[e.id];
    final sig = s == null
        ? 'unsized'
        : 'q=${_n(s.flow.cubicMetersPerSecond)} d=${s.diameter.meters} '
            'w=${s.width?.meters} h=${s.height?.meters} '
            'v=${_n(s.velocity.metersPerSecond)} over=${s.overCapacity} '
            'stack=${s.stackRaisedForBranch} sc=${s.selfCleansingOk} '
            'loop=${s.loopUnbalanced} extra=${s.demandCurveExtrapolated} '
            'min=${s.belowCodeMinimum}';
    // Both legs of a split run must read the SAME text: a differing leg
    // collides on the normalised key and is caught below.
    final key = 'size|${_norm(e.id)}';
    final prev = out[key];
    out[key] = prev == null || prev == sig ? sig : '$prev <> $sig';
  }
  final residual = c.read(residualByNodeProvider);
  for (final n in original.nodes) {
    final r = residual[n.id];
    out['residual|${n.id}'] = r == null ? '-' : _n(r.pascals);
  }
  for (final e in c.read(supplyMoverDutiesProvider).entries) {
    out['mover|${e.key}'] = _pump(e.value);
  }
  out['pump|primary'] = _pump(c.read(pumpDutyProvider));
  final booster = c.read(supplyBoosterProvider);
  out['booster'] = booster == null
      ? '-'
      : '${booster.nodeId} q=${_n(booster.flow.cubicMetersPerSecond)} '
          'in=${_norm(booster.inEdgeId)}';
  out['fire|duty'] = _pump(c.read(firePumpDutyProvider));
  out['fire|jockey'] = _pump(c.read(fireJockeyDutyProvider));
  final bases = c.read(fireSystemBasesProvider);
  for (var i = 0; i < bases.length; i++) {
    final b = bases[i];
    out['fire|basis$i'] = 'pumps=${b.pumpIds.join(',')} '
        'q=${_n(b.flow.cubicMetersPerSecond)} h=${_n(b.head.meters)} '
        'risers=${b.standpipeRisers} hf=${b.indexFrictionM} '
        'duty=${_pump(b.duty)} jockey=${_pump(b.jockey)}';
  }
  for (final e in c.read(supplyFanDutiesByRootProvider).entries) {
    out['fan|supply|${e.key}'] = _fan(e.value);
  }
  for (final e in c.read(exhaustFanDutiesByRootProvider).entries) {
    out['fan|exhaust|${e.key}'] = _fan(e.value);
  }
  final zones = c.read(zonesProvider);
  for (var i = 0; i < zones.length; i++) {
    out['zone|$i'] = zones[i].toString() == zones[i].runtimeType.toString()
        ? 'zone'
        : zones[i].toString();
  }
  out['zone|count'] = '${zones.length}';
  for (final m in c.read(mainsPressureChecksProvider)) {
    out['mains|${m.meterId}'] = 'lift=${_n(m.liftM)} hf=${_n(m.frictionM)} '
        'q=${_n(m.flow.cubicMetersPerSecond)} ok=${m.ok}';
  }
  final bom = <String, double>{};
  for (final l in c.read(bomProvider)) {
    final k = 'bom|${l.service.name}|${l.kind.name}|${l.diameterMm}|'
        '${l.material}|${l.tag}';
    bom[k] = (bom[k] ?? 0) + l.totalLength.meters;
  }
  for (final e in bom.entries) {
    out[e.key] = e.value.toStringAsFixed(6);
  }
  for (final p in c.read(electricalProjectProvider).panels) {
    if (p.id != 'mep-equipment') continue;
    for (final w in p.circuits) {
      out['mep|${w.name}'] = 'W=${_n(w.loadW)} kw=${w.motorKw} '
          'ph=${w.phases} ls=${w.lifeSafety} df=${w.demandFactor}';
    }
  }
  final fit = <String, int>{};
  for (final f in c.read(fittingsProvider)) {
    final k = 'fitting|${f.service.name}|${f.type.name}|${f.diameterMm}|'
        '${f.material}|${f.widthMm}x${f.heightMm}';
    fit[k] = (fit[k] ?? 0) + f.count;
  }
  for (final e in fit.entries) {
    out[e.key] = '${e.value}';
  }
  for (final s in c.read(hotWaterRecircSystemsProvider)) {
    out['recirc|${s.rootId}'] = 'drawn=${s.drawnReturn} '
        'ret=${_n(s.assumedReturnLengthM)} '
        'q=${_n(s.design.recircFlow.cubicMetersPerSecond)} '
        'h=${_n(s.design.loopHead.meters)} '
        'len=${_n(s.design.loopLength.meters)} pump=${_pump(s.design.pump)}';
  }
  for (final e in c.read(ejectorDutiesProvider).entries) {
    out['ejector|${e.key}'] = _pump(e.value);
  }
  for (final e in c.read(waterVelocityChecksProvider).entries) {
    final key = 'velocity|${_norm(e.key)}';
    final v = '${_n(e.value.actual.metersPerSecond)} ${e.value.verdict.name}';
    final prev = out[key];
    out[key] = prev == null || prev == v ? v : '$prev <> $v';
  }
  for (final a in c.read(drainageAdvisoryProvider)) {
    out['drainage|${_norm(a.edgeId)}|${a.kind.name}'] = _norm(a.message);
  }
  for (final z in c.read(fireZoneLinesProvider)) {
    out['firezone|${z.zone.number}'] = 'suction=${z.zone.suctionTankId} '
        'fill=${z.zone.fillTankId} floors=${z.lowFloor}-${z.highFloor} '
        'z=${_n(z.lowTerminalZ)}-${_n(z.highTerminalZ)} '
        'q=${_n(z.basis.flow.cubicMetersPerSecond)} '
        'h=${_n(z.basis.head.meters)} '
        'fillq=${z.basis.fillFlow?.cubicMetersPerSecond} '
        'fillh=${z.basis.fillHeadM} tank=${z.breakTank?.tankId}';
  }
  final kinds = <String>{
    for (final i in c.read(designIssuesProvider)) _norm(i.kind),
  };
  for (final k in kinds) {
    out['issue|$k'] = 'raised';
  }
  return out;
}

/// Text equality, except that numeric tokens agree to 1e-9 RELATIVE: the
/// friction of two half-lengths summed is not bit-identical to the friction
/// of the whole length (float rounding in the last digit) — the tolerance of
/// a Windows / Linux float difference, far below any printed figure.
bool _same(String? a, String? b) {
  if (a == b) return true;
  if (a == null || b == null) return false;
  final ta = a.split(RegExp(r'[ =]'));
  final tb = b.split(RegExp(r'[ =]'));
  if (ta.length != tb.length) return false;
  for (var i = 0; i < ta.length; i++) {
    if (ta[i] == tb[i]) continue;
    final x = double.tryParse(ta[i]);
    final y = double.tryParse(tb[i]);
    if (x == null || y == null) return false;
    final scale = x.abs() > y.abs() ? x.abs() : y.abs();
    if ((x - y).abs() > 1e-9 * (scale < 1 ? 1 : scale)) return false;
  }
  return true;
}

void main() {
  for (final spec in kRefDrawingSpecs) {
    testWidgets('${spec.key}: every solved figure is unchanged when every run '
        'is split at a collinear bend', (t) async {
      final base = ProviderContainer();
      addTearDown(base.dispose);
      await t.runAsync(() => loadRefDrawingSpec(base, spec));
      await t.pump();
      final original = spec.build().network;

      final bentSpec = RefDrawingSpec(
        key: spec.key,
        projectName: spec.projectName,
        build: () => splitReferenceBuilding(spec.build()),
        sheetPx: spec.sheetPx,
        feed: spec.feed,
        fireLightHazard: spec.fireLightHazard,
        rooms: spec.rooms,
        extra: spec.extra,
        afterElectrical: spec.afterElectrical,
      );
      final bent = ProviderContainer();
      addTearDown(bent.dispose);
      await t.runAsync(() => loadRefDrawingSpec(bent, bentSpec));
      await t.pump();

      final want = _figures(base, original);
      final got = _figures(bent, original);
      final diffs = <String>[
        for (final k in {...want.keys, ...got.keys}.toList()..sort())
          if (!_same(want[k], got[k])) '$k: ${want[k]} -> ${got[k]}',
      ];
      // The ONE recorded exception (see the last test of this file): the
      // hot-water dead-leg boundary is the last drawn VERTEX before a
      // fixture, so a bend on a hot branch to a fixture carries the
      // circulated length — and the assumed return's index run — to the bend.
      bool hotLoop(String d) =>
          d.startsWith('recirc|') || d.contains('HWR-ASSUMED');
      final rest = [
        for (final d in diffs)
          if (!hotLoop(d)) d,
      ];
      expect(rest, isEmpty, reason: rest.take(60).join('\n'));
      final loop = [
        for (final d in diffs)
          if (hotLoop(d)) d.split(':').first,
      ];
      if (spec.key == 'tower') {
        // The tower's heater serves LAVa (4.5 m, straight) and LAVb (5.5 m)
        // by hot branches off the 10 m circulated run (WH -> HW29 2.0 m +
        // two 4.0 m risers). Round L-8 — on the square drawing the LAVb
        // branch bends once: from HW27 east 75 + 25 sqrt2 px = 1.5 +
        // 0.5 sqrt2 = 2.207107 m, then south 5.5 - 2.207107 = 3.292893 m to
        // the lavatory. The dead leg starts at the last drawn vertex, so as
        // drawn the index run ends at that bend: 10 + 2.207107 =
        // 12.207107 m (the assumed DN20 return's length). Split at every
        // leg's midpoint it ends half-way down the last leg: 12.207107 +
        // 3.292893 / 2 = 13.853553 m.
        expect(loop, ['bom|hotWater|run|20|PPR|HWR-ASSUMED', 'recirc|WH']);
        expect(want['bom|hotWater|run|20|PPR|HWR-ASSUMED'], '12.207107');
        expect(got['bom|hotWater|run|20|PPR|HWR-ASSUMED'], '13.853553');
      } else {
        expect(loop, isEmpty, reason: diffs.join('\n'));
      }
      // The comparison is not vacuous.
      expect(want.keys.where((k) => k.startsWith('size|')), isNotEmpty);
      expect(want.keys.where((k) => k.startsWith('residual|')), isNotEmpty);
      expect(want.keys.where((k) => k.startsWith('bom|')), isNotEmpty);
    });
  }

  test('recorded exception: a bend on a hot branch to a fixture moves the '
      'dead-leg boundary to the bend', () {
    // One wing (the Round-26 fixture): heater H, a 4 x 10 m ceiling main
    // M1..M4 (1000 px at 0.01 m/px), a 3 m branch to a shower at each Mi.
    // Two 3.5 m floors, ceiling 3.5 - 0.3 = 3.2 m.
    Network wing({required bool bent}) {
      NetNode n(String id, double x, double y,
              {NodeRole role = NodeRole.main, PlumbingFixture? fixture}) =>
          NetNode(
              id: id,
              sheetId: 's1',
              x: x,
              y: y,
              floorIndex: 0,
              role: role,
              fixture: fixture);
      NetEdge hw(String id, String a, String b) => NetEdge(
          id: id, fromId: a, toId: b, service: ServiceType.hotWater);
      final nodes = [
        n('H', 0, 0, role: NodeRole.plant),
        for (var i = 1; i <= 4; i++) ...[
          n('M$i', 1000.0 * i, 0),
          n('S$i', 1000.0 * i, 300,
              role: NodeRole.fixture, fixture: PlumbingFixture.shower),
        ],
      ];
      final edges = [
        for (var i = 1; i <= 4; i++) ...[
          hw('m$i', i == 1 ? 'H' : 'M${i - 1}', 'M$i'),
          if (!(bent && i == 2)) hw('b$i', 'M$i', 'S$i'),
        ],
      ];
      if (bent) {
        // The branch to S2 turns at its midpoint K (the node the one bend
        // rule mints: M2 is on the ceiling, so K is bare).
        final byId = {for (final x in nodes) x.id: x};
        final k = bendNodeBetween(
            id: 'K',
            a: byId['M2']!,
            b: byId['S2']!,
            x: 2000,
            y: 150,
            service: ServiceType.hotWater,
            building: const BuildingLevels(
                [Floor('L0', Length(3.5)), Floor('L1', Length(3.5))]));
        expect(k.mountHeight, isNull);
        nodes.add(k);
        edges
          ..add(hw('b2', 'M2', 'K'))
          ..add(hw('b2s', 'K', 'S2'));
      }
      return Network(nodes: nodes, edges: edges);
    }

    HotWaterRecircSystem solve(Network net) {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(projectControllerProvider.notifier)
        ..setFloors(
            [Floor('L0', const Length(3.5)), Floor('L1', const Length(3.5))])
        ..setCalibration('s1', const ScaleCalibration(0.01));
      c.read(networkControllerProvider.notifier).loadNetwork(net);
      return c.read(hotWaterRecircSystemsProvider).single;
    }

    // Straight: circulated = the 40 m main + the 3.2 m rise from the
    // floor-standing heater to the ceiling main = 43.2 m; the assumed
    // return mirrors that index run, 43.2 m.
    //   Q = 25 W/m x (43.2 + 43.2) / (1000 x 4186 x 5 K)
    final straight = solve(wing(bent: false));
    expect(straight.assumedReturnLengthM, closeTo(43.2, 1e-9));
    expect(straight.design.recircFlow.cubicMetersPerSecond,
        closeTo(25 * 86.4 / (1000 * waterSpecificHeat * 5), 1e-12));
    // Bent at K: the 1.5 m leg M2-K is no longer the fixture's last edge, so
    // it joins the circulated pipework: 43.2 + 1.5 = 44.7 m. The index run
    // (to M4) and so the assumed return are unchanged.
    //   Q = 25 x (44.7 + 43.2) / (1000 x 4186 x 5)
    final bent = solve(wing(bent: true));
    expect(bent.assumedReturnLengthM, closeTo(43.2, 1e-9));
    expect(bent.design.recircFlow.cubicMetersPerSecond,
        closeTo(25 * 87.9 / (1000 * waterSpecificHeat * 5), 1e-12));
  });
}
