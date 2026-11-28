// Round L (stage L-6) — test-only: turn a SQUARE layout run (its bends from
// `square_layouts.dart`) into network nodes + edges, and read a bent pipe's
// developed length back.
//
// A reference fixture names each run by ONE edge id (`e_<svc>_<from>_<to>`).
// Drawn square, a run may have one or two bends; [bentRun] then mints
//   * the bend nodes `<from>_<to>_k1`, `<from>_<to>_k2` (in order from
//     `from`) through the ONE bend rule (`bendNodeBetween`: bare, or levelled
//     between two below-ceiling ends), and
//   * one edge per leg. The ORIGINAL id stays on the leg that touches the
//     content-bearing end (a fixture, a plant item): the last leg when only
//     `to` carries content, otherwise the first — the app's own convention
//     (`NetworkController.straightenRuns`). The other legs are `<id>_a`,
//     `<id>_b` in order from `from`.
// Orientation (from -> to) is kept on every leg.
//
// Pure Dart, shared by the engine and app suites.
library;

import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/network/run_chain.dart';

import 'square_layout.dart';

/// The legs of [edge] drawn through the bends [via] (sheet pixels, in order
/// from the edge's `from` end). Appends the minted bend nodes to [nodes]
/// (which must already hold both ends) and returns the leg edges in order
/// from `from`. No bend: returns `[edge]` and adds nothing.
List<NetEdge> bentRun(
  NetEdge edge,
  List<Pt> via, {
  required List<NetNode> nodes,
  required BuildingLevels building,
  MountingHeights mounting = const MountingHeights(),
}) {
  if (via.isEmpty) return [edge];
  final a = nodes.firstWhere((n) => n.id == edge.fromId);
  final b = nodes.firstWhere((n) => n.id == edge.toId);
  final bendIds = <String>[];
  for (var i = 0; i < via.length; i++) {
    final k = bendNodeBetween(
      id: '${edge.fromId}_${edge.toId}_k${i + 1}',
      a: a,
      b: b,
      x: via[i].$1,
      y: via[i].$2,
      service: edge.service,
      building: building,
      mounting: mounting,
    );
    nodes.add(k);
    bendIds.add(k.id);
  }
  final stops = [edge.fromId, ...bendIds, edge.toId];
  final legCount = stops.length - 1;
  final original =
      (!nodeCarriesContent(a) && nodeCarriesContent(b)) ? legCount - 1 : 0;
  final out = <NetEdge>[];
  var suffix = 0;
  for (var i = 0; i < legCount; i++) {
    final id = i == original
        ? edge.id
        : '${edge.id}_${String.fromCharCode(97 + suffix++)}';
    out.add(NetEdge(
      id: id,
      fromId: stops[i],
      toId: stops[i + 1],
      service: edge.service,
      kind: edge.kind,
      pipeProduct: edge.pipeProduct,
      ductProduct: edge.ductProduct,
      sizeOverride: edge.sizeOverride,
    ));
  }
  return out;
}

/// The bent pipe (bend chain) run [edgeId] belongs to.
RunChain chainOfEdge(Network net, String edgeId) =>
    runChainOf(net, net.edgeById(edgeId)!);

/// Developed length (m) of the whole bent pipe run [edgeId] belongs to: the
/// sum of [edgeLength] over its legs (plan + the one vertical leg). For a
/// bend-free run this is the run's own length.
double chainLengthM(
  Network net,
  String edgeId, {
  required Map<String, ScaleCalibration> calibrationBySheet,
  required BuildingLevels building,
  MountingHeights mounting = const MountingHeights(),
}) {
  var sum = 0.0;
  for (final id in chainOfEdge(net, edgeId).edgeIds) {
    sum += edgeLength(net.edgeById(id)!, net,
            calibrationBySheet: calibrationBySheet,
            building: building,
            mounting: mounting)
        .meters;
  }
  return sum;
}

/// Plan (pixel) length of the whole bent pipe run [edgeId] belongs to.
double chainPixelLength(Network net, String edgeId) {
  var sum = 0.0;
  for (final id in chainOfEdge(net, edgeId).edgeIds) {
    sum += runPixelLength(net.edgeById(id)!, net);
  }
  return sum;
}

/// The network of a reference fixture DRAWN on its square layout: every
/// node of [nodes] takes its position from the layout sheet named after its
/// `sheetId` ([SqSheet.at]), and every RUN of [edges] is drawn through the
/// layout's bends for it ([SqSheet.run] → [bentRun]). Topology, ids and
/// every non-positional node attribute are the fixture's own; risers are
/// kept as they are. The bend nodes are appended after the spec nodes; a
/// run's legs take its place in the edge list. Throws when the layout lacks
/// a node or a run (the layout and the fixture must describe one building).
Network squareNetwork({
  required List<NetNode> nodes,
  required List<NetEdge> edges,
  required List<SqSheet> sheets,
  required BuildingLevels building,
  MountingHeights mounting = const MountingHeights(),
}) {
  final byName = {for (final s in sheets) s.name: s};
  SqSheet sheetOf(NetNode n) =>
      byName[n.sheetId] ??
      (throw StateError('no layout sheet ${n.sheetId} for node ${n.id}'));
  final placed = <NetNode>[
    for (final n in nodes)
      () {
        final at = sheetOf(n).at(n.id);
        return n.copyWith(x: at.$1, y: at.$2);
      }(),
  ];
  final byId = {for (final n in placed) n.id: n};
  final out = <NetEdge>[];
  for (final e in edges) {
    final a = byId[e.fromId], b = byId[e.toId];
    if (e.kind != EdgeKind.run ||
        a == null ||
        b == null ||
        a.sheetId != b.sheetId) {
      out.add(e);
      continue;
    }
    final r = sheetOf(a).run(e.service, e.fromId, e.toId);
    final via = r.from == e.fromId ? r.via : r.via.reversed.toList();
    out.addAll(
        bentRun(e, via, nodes: placed, building: building, mounting: mounting));
  }
  return Network(nodes: placed, edges: out);
}
