// Round L (stage L-0) — test-only: split EVERY run of a network at a
// collinear point with the node the ONE bend rule really mints
// (`bendNodeBetween`: bare, or levelled between two below-ceiling ends).
// The original edge id stays on the from-leg; the to-leg is `<id>__s` and
// the bend node `<id>__k`. Pure Dart, shared by the engine and app suites.
library;

import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';

import 'reference_building.dart';

/// True when [e] is a run [splitEveryRun] splits: both ends present on one
/// sheet and floor, and a non-zero plan length (a 0 px PRV splice stays).
bool isSplittableRun(NetEdge e, Network net) {
  if (e.kind != EdgeKind.run) return false;
  final a = net.nodeById(e.fromId);
  final b = net.nodeById(e.toId);
  if (a == null || b == null) return false;
  if (a.sheetId != b.sheetId || a.floorIndex != b.floorIndex) return false;
  return runPixelLength(e, net) > 0;
}

/// [net] with every splittable run cut at fraction [t] of its plan span.
Network splitEveryRun(
  Network net,
  BuildingLevels building,
  MountingHeights mounting, {
  double t = 0.5,
}) {
  final nodes = <NetNode>[...net.nodes];
  final edges = <NetEdge>[];
  for (final e in net.edges) {
    if (!isSplittableRun(e, net)) {
      edges.add(e);
      continue;
    }
    final a = net.nodeById(e.fromId)!;
    final b = net.nodeById(e.toId)!;
    final k = bendNodeBetween(
      id: '${e.id}__k',
      a: a,
      b: b,
      x: a.x + (b.x - a.x) * t,
      y: a.y + (b.y - a.y) * t,
      service: e.service,
      building: building,
      mounting: mounting,
    );
    nodes.add(k);
    edges.add(e.copyWith(toId: k.id));
    edges.add(NetEdge(
      id: '${e.id}__s',
      fromId: k.id,
      toId: b.id,
      service: e.service,
      kind: e.kind,
      pipeProduct: e.pipeProduct,
      ductProduct: e.ductProduct,
      sizeOverride: e.sizeOverride,
    ));
  }
  return Network(nodes: nodes, edges: edges);
}

/// [b] with its network replaced by the all-runs-split copy.
ReferenceBuilding splitReferenceBuilding(ReferenceBuilding b, {double t = 0.5}) =>
    ReferenceBuilding(
      name: b.name,
      building: b.building,
      mounting: b.mounting,
      sheets: b.sheets,
      calibrations: b.calibrations,
      network: splitEveryRun(b.network, b.building, b.mounting, t: t),
      electrical: b.electrical,
      occupancy: b.occupancy,
      population: b.population,
      demandUse: b.demandUse,
    );
