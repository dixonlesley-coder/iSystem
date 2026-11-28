// Round L, stage L-0 — SPLIT INVARIANCE of the engine.
//
// A bend is an ordinary `main` node on a run. Before any command or fixture
// mints bends, this suite proves the engine does not care: every run of all
// five reference buildings is split at a collinear point with the node the
// ONE bend rule mints (`bendNodeBetween`), and
//   * each leg sizes exactly as the unsplit run did (flow, bore, W x H,
//     velocity, every flag),
//   * the two legs' lengths sum to the run's length (plan AND vertical), and
//   * the summed vertical leg is the run's vertical leg.
// The split point is collinear, so no plan length is added: any difference
// is a rule that reads topology instead of the pipe.
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';
import 'package:mechx_engine/sizing/drainage_sizing.dart'
    show drainageFixtureUnit;
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/sizing/storm_sizing.dart';
import 'package:mechx_engine/sizing/tank_fill.dart';
import 'package:mechx_engine/standards/sni.dart';
import 'package:mechx_engine/units.dart';
import 'package:test/test.dart';

import 'reference/apartment.dart';
import 'reference/house.dart';
import 'reference/office.dart';
import 'reference/shophouse.dart';
import 'reference/split_runs.dart';
import 'reference/tower.dart';

// The app-side sizing defaults (see reference_house_test.dart).
const Map<ServiceType, FlowRate> _leafDemand = {
  ServiceType.duct: FlowRate(0.05),
  ServiceType.returnAir: FlowRate(0.05),
  ServiceType.exhaust: FlowRate(0.03),
  ServiceType.coldWater: FlowRate(0.0002),
  ServiceType.hotWater: FlowRate(0.0002),
  ServiceType.drainage: FlowRate(0.0008),
  ServiceType.vent: FlowRate(0.0004),
  ServiceType.rainwater: FlowRate(0.001),
  ServiceType.fireHydrant: FlowRate(0.005),
};

Map<String, EdgeSizing> _size(ReferenceBuilding b, Network net) {
  const profile = SniProfile();
  return autoSizeNetwork(
    net,
    const SizingContext(),
    leafDemand: {
      ..._leafDemand,
      ServiceType.rainwater: rainwaterDesignFlow(
          intensityMmPerHr: 200,
          roofAreaM2: 100,
          runoffCoefficient: kDefaultRunoffCoefficient),
    },
    leafFixtureUnits: const {
      ServiceType.coldWater: 2.0,
      ServiceType.hotWater: 2.0,
    },
    nodeFixtureUnits: {
      for (final n in net.nodes)
        if (n.fixture != null)
          n.id: profile.fixtureUnitLoad(n.fixture!, occupancy: b.occupancy),
    },
    nodeDrainageUnits: {
      for (final n in net.nodes)
        if (n.fixture != null) n.id: drainageFixtureUnit(n.fixture!),
    },
    nodeFlowDemand: {
      for (final n in net.nodes)
        if (n.roofAreaM2 != null && n.airflow == null)
          n.id: rainwaterDesignFlow(
              intensityMmPerHr: 200,
              roofAreaM2: n.roofAreaM2!,
              runoffCoefficient: kDefaultRunoffCoefficient),
      for (final n in net.nodes)
        if (n.airflow != null) n.id: n.airflow!,
    },
    building: b.building,
    calibrationBySheet: b.calibrations,
    mounting: b.mounting,
  );
}

String _sig(EdgeSizing? s) => s == null
    ? 'unsized'
    : '${s.service.name} q=${s.flow.cubicMetersPerSecond} '
        'd=${s.diameter.meters} v=${s.velocity.metersPerSecond} '
        'w=${s.width?.meters} h=${s.height?.meters} '
        'over=${s.overCapacity} stack=${s.stackRaisedForBranch} '
        'sc=${s.selfCleansingOk} loop=${s.loopUnbalanced} '
        'extra=${s.demandCurveExtrapolated} min=${s.belowCodeMinimum}';

void main() {
  final buildings = <String, ReferenceBuilding Function()>{
    'house': buildHouse,
    'shophouse': buildShophouse,
    'office': buildOffice,
    'apartment': buildApartment,
    'tower': buildTower,
  };

  for (final MapEntry(key: name, value: build) in buildings.entries) {
    group(name, () {
      final b = build();
      final net = b.network;
      final split = splitEveryRun(net, b.building, b.mounting);

      double len(NetEdge e, Network n) => edgeLength(e, n,
              calibrationBySheet: b.calibrations,
              building: b.building,
              mounting: b.mounting)
          .meters;
      double vert(NetEdge e, Network n) =>
          runVerticalLeg(e, n, building: b.building, mounting: b.mounting)
              .meters;

      test('every splittable run becomes a two-leg bend chain', () {
        final runs = [
          for (final e in net.edges)
            if (isSplittableRun(e, net)) e,
        ];
        expect(runs, isNotEmpty);
        expect(split.nodes.length, net.nodes.length + runs.length);
        expect(split.edges.length, net.edges.length + runs.length);
        final head = chainHeadByEdge(split);
        for (final e in runs) {
          expect(isBendNode(split, '${e.id}__k'), isTrue, reason: e.id);
          // Collinear: the pipe does not turn at the split.
          expect(bendTurns(split, '${e.id}__k'), isFalse, reason: e.id);
          expect(head[e.id], head['${e.id}__s'], reason: e.id);
        }
        // The unsplit building has no bend at all in a chain of its own
        // making... each of its runs heads itself unless it already bends.
        for (final c in runBendChains(net)) {
          expect(c.edgeIds, contains(chainHeadEdgeId(c, net)));
        }
      });

      test('plan + vertical length of the two legs is the run length; the '
          'summed vertical leg is unchanged (the bend rule)', () {
        for (final e in net.edges) {
          if (!isSplittableRun(e, net)) {
            expect(len(split.edgeById(e.id)!, split), len(e, net),
                reason: e.id);
            continue;
          }
          final a = split.edgeById(e.id)!;
          final s = split.edgeById('${e.id}__s')!;
          expect(vert(a, split) + vert(s, split), closeTo(vert(e, net), 1e-9),
              reason: 'vertical ${e.id}');
          expect(len(a, split) + len(s, split), closeTo(len(e, net), 1e-9),
              reason: 'length ${e.id}');
        }
      });

      test('each leg sizes exactly as the unsplit run', () {
        final base = _size(b, net);
        final bent = _size(b, split);
        final diffs = <String>[];
        for (final e in net.edges) {
          final want = _sig(base[e.id]);
          if (_sig(bent[e.id]) != want) {
            diffs.add('${e.id}: $want -> ${_sig(bent[e.id])}');
          }
          if (isSplittableRun(e, net) && _sig(bent['${e.id}__s']) != want) {
            diffs.add('${e.id}__s: $want -> ${_sig(bent['${e.id}__s'])}');
          }
        }
        expect(diffs, isEmpty, reason: diffs.take(40).join('\n'));
      });

      test('the meter feeds are found through the bends', () {
        final base = meterFeedsToGroundTanks(net);
        final bent = meterFeedsToGroundTanks(split);
        expect([for (final f in bent) (f.meterId, f.tankId)],
            [for (final f in base) (f.meterId, f.tankId)]);
        for (var i = 0; i < base.length; i++) {
          expect(
              bent[i].edgeIds.where((id) => !id.endsWith('__s')).toList(),
              base[i].edgeIds);
        }
      });
    });
  }
}
