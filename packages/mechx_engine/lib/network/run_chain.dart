// Round L (2026-11-28) — the ONE bend-chain primitive and the ONE
// bend-minting rule.
//
// A run that turns a corner on plan is drawn as several run edges joined at
// BEND nodes (the auto-elbow of the draw tool, the Straighten command, the
// reference fixtures' square polylines). A bend is an ordinary `main` node —
// no `.mechx` change — and this file is the single definition of
//   * what a bend node is ([isBendNode], [bendTurns]),
//   * which edges form one bent pipe ([runBendChains], [chainHeadByEdge]),
//   * the node a new bend is minted as ([bendNodeBetween]).
//
// It is deliberately NOT the same notion as:
//   * `meterFeedsToGroundTanks` (`sizing/tank_fill.dart`) — a mains feed may
//     pass through a RISER and across floors, a bend chain never does;
//   * `trapArmRuns` (`sizing/drainage_advisory.dart`) — a trap arm follows
//     the solved flow direction to the first vented point, through tees;
//   * the plan-annotation union-find — whole connected same-service
//     components through tees.
// Pure Dart, no Flutter.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../geometry/building.dart';
import '../units.dart';
import 'network.dart';

/// True when [nodeId] is a BEND of one pipe / duct: a `main` node that
/// carries nothing but the two legs of one run —
///   * role `main`;
///   * no component (an inline device counts as bare when
///     [allowInlineDevice]), no fixture, custom fixture, airflow, tank
///     capacity / refill time, roof area, electrical load or face size;
///   * exactly two incident edges in the WHOLE network, both runs, of the
///     same service, each with its other end on this node's sheet and floor.
///
/// An explicit `elevation` / `mountHeight` is allowed: a levelled bend
/// ([bendNodeBetween]) carries a datum, so the rule is deliberately not
/// `!nodeCarriesContent`. Pure, order-independent.
bool isBendNode(Network net, String nodeId, {bool allowInlineDevice = false}) {
  final n = net.nodeById(nodeId);
  if (n == null) return false;
  if (n.role != NodeRole.main) return false;
  final c = n.component;
  if (c != null && !(allowInlineDevice && isInlineDeviceComponent(c))) {
    return false;
  }
  if (n.fixture != null ||
      n.customFixtureId != null ||
      n.airflow != null ||
      n.tankCapacityLitres != null ||
      n.tankRefillHours != null ||
      n.roofAreaM2 != null ||
      n.electricalLoadW != null ||
      n.faceWidthMm != null ||
      n.faceHeightMm != null) {
    return false;
  }
  NetEdge? first;
  var count = 0;
  for (final e in net.edgesAt(nodeId)) {
    count++;
    if (count > 2) return false;
    if (e.kind != EdgeKind.run) return false;
    if (e.fromId == e.toId) return false;
    final otherId = e.fromId == nodeId ? e.toId : e.fromId;
    final other = net.nodeById(otherId);
    if (other == null ||
        other.sheetId != n.sheetId ||
        other.floorIndex != n.floorIndex) {
      return false;
    }
    if (first == null) {
      first = e;
    } else if (e.service != first.service) {
      return false;
    }
  }
  return count == 2;
}

/// The two legs' far ends of bend [nodeId] (null when it is not a node with
/// exactly two incident edges).
(NetNode, NetNode)? _legEnds(Network net, String nodeId) {
  final es = net.edgesAt(nodeId).toList();
  if (es.length != 2) return null;
  final a = net.nodeById(es[0].fromId == nodeId ? es[0].toId : es[0].fromId);
  final b = net.nodeById(es[1].fromId == nodeId ? es[1].toId : es[1].fromId);
  if (a == null || b == null) return null;
  return (a, b);
}

/// True when the two legs at bend [nodeId] are NOT collinear (the pipe
/// really turns there): |cross| > 1e-9 x |leg a| x |leg b|, or the legs fold
/// back on each other. A relative test — never bit-exact (Windows trig).
/// False for a node that is not a two-edge node or has a zero-length leg.
bool bendTurns(Network net, String nodeId) {
  final n = net.nodeById(nodeId);
  final ends = _legEnds(net, nodeId);
  if (n == null || ends == null) return false;
  final ax = ends.$1.x - n.x, ay = ends.$1.y - n.y;
  final bx = ends.$2.x - n.x, by = ends.$2.y - n.y;
  final la = math.sqrt(ax * ax + ay * ay);
  final lb = math.sqrt(bx * bx + by * by);
  if (la == 0 || lb == 0) return false;
  final cross = ax * by - ay * bx;
  if (cross.abs() > 1e-9 * la * lb) return true;
  // Collinear: straight through when the legs point opposite ways.
  return ax * bx + ay * by > 0;
}

/// One bent pipe: a maximal path of same-service run edges joined at bend
/// nodes. [nodeIds] has one more entry than [edgeIds] (ends included);
/// [endA] / [endB] are its first / last node. A bend-free run is a chain of
/// one edge. The orientation is geometric ([endA] is the end with the
/// smaller (x, y)), never id-dependent.
class RunChain {
  final List<String> edgeIds;
  final List<String> nodeIds;

  const RunChain({required this.edgeIds, required this.nodeIds});

  String get endA => nodeIds.first;
  String get endB => nodeIds.last;

  /// The interior (bend) node ids, in chain order.
  List<String> get bendIds =>
      nodeIds.length <= 2 ? const [] : nodeIds.sublist(1, nodeIds.length - 1);
}

int _cmpNum(double a, double b) => a < b ? -1 : (a > b ? 1 : 0);

/// The geometric sort key of run [e]: service index, floor, then its two
/// endpoints' coordinates with the smaller (x, y) first. Ids never enter.
List<double> _edgeKey(NetEdge e, Network net) {
  final a = net.nodeById(e.fromId);
  final b = net.nodeById(e.toId);
  if (a == null || b == null) {
    return [e.service.index.toDouble(), double.infinity, 0, 0, 0, 0];
  }
  final swap = _cmpNum(a.x, b.x) > 0 || (a.x == b.x && a.y > b.y);
  final p = swap ? b : a;
  final q = swap ? a : b;
  return [
    e.service.index.toDouble(),
    a.floorIndex.toDouble(),
    p.x,
    p.y,
    q.x,
    q.y,
  ];
}

int _cmpKey(List<double> a, List<double> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final c = _cmpNum(a[i], b[i]);
    if (c != 0) return c;
  }
  return 0;
}

/// Compare two run edges by their geometric key (service index, floor,
/// sorted endpoint coordinates). 0 only for two runs of one service on the
/// same two points. Pure; ids never enter.
int compareRunsGeometrically(NetEdge a, NetEdge b, Network net) =>
    _cmpKey(_edgeKey(a, net), _edgeKey(b, net));

/// Every [RunChain] of [net]: each RUN edge belongs to exactly one chain (a
/// riser to none). With [throughInlineDevices] an inline device (valve,
/// meter, strainer…) on the pipe is walked through like a bend. Chains are
/// returned sorted by their head edge's geometric key, so the result does
/// not depend on the node / edge list order or on any id.
List<RunChain> runBendChains(Network net, {bool throughInlineDevices = false}) {
  bool bend(String id) =>
      isBendNode(net, id, allowInlineDevice: throughInlineDevices);
  final seen = <String>{};
  final out = <RunChain>[];

  // Walk from [start] through [first] until a non-bend node (or a closed
  // loop of bends) is reached.
  (List<String>, List<String>) walk(String start, NetEdge first) {
    final edges = <String>[first.id];
    final nodes = <String>[start];
    var at = first.fromId == start ? first.toId : first.fromId;
    var edge = first;
    nodes.add(at);
    while (at != start && bend(at)) {
      final next = net.edgesAt(at).firstWhere((e) => e.id != edge.id);
      edge = next;
      at = next.fromId == at ? next.toId : next.fromId;
      edges.add(next.id);
      nodes.add(at);
    }
    return (edges, nodes);
  }

  RunChain oriented(List<String> edges, List<String> nodes) {
    final a = net.nodeById(nodes.first);
    final b = net.nodeById(nodes.last);
    var flip = false;
    if (a != null && b != null) {
      flip = _cmpNum(a.x, b.x) > 0 || (a.x == b.x && a.y > b.y);
    }
    return flip
        ? RunChain(
            edgeIds: edges.reversed.toList(),
            nodeIds: nodes.reversed.toList())
        : RunChain(edgeIds: edges, nodeIds: nodes);
  }

  // Chains with at least one non-bend end start at that end.
  for (final e in net.edges) {
    if (e.kind != EdgeKind.run || seen.contains(e.id)) continue;
    if (net.nodeById(e.fromId) == null || net.nodeById(e.toId) == null) {
      continue;
    }
    for (final start in [e.fromId, e.toId]) {
      if (seen.contains(e.id) || bend(start)) continue;
      final (edges, nodes) = walk(start, e);
      seen.addAll(edges);
      out.add(oriented(edges, nodes));
    }
  }
  // What is left are closed loops made only of bends: start each at its
  // geometrically smallest edge.
  final rest = [
    for (final e in net.edges)
      if (e.kind == EdgeKind.run &&
          !seen.contains(e.id) &&
          net.nodeById(e.fromId) != null &&
          net.nodeById(e.toId) != null)
        e,
  ]..sort((a, b) => compareRunsGeometrically(a, b, net));
  for (final e in rest) {
    if (seen.contains(e.id)) continue;
    final (edges, nodes) = walk(e.fromId, e);
    seen.addAll(edges);
    out.add(RunChain(edgeIds: edges, nodeIds: nodes));
  }
  out.sort((a, b) => compareRunsGeometrically(
      net.edgeById(chainHeadEdgeId(a, net))!,
      net.edgeById(chainHeadEdgeId(b, net))!,
      net));
  return out;
}

/// The HEAD edge of [c] — the one edge a bent pipe is tagged / judged on:
/// the leg touching the chain's content-bearing end ([nodeCarriesContent]:
/// a fixture, terminal, plant…); when both ends or neither end carries
/// content, the leg with the smallest geometric key
/// ([compareRunsGeometrically]). Never id-dependent.
String chainHeadEdgeId(RunChain c, Network net) {
  if (c.edgeIds.length == 1) return c.edgeIds.single;
  final a = net.nodeById(c.endA);
  final b = net.nodeById(c.endB);
  final ca = a != null && nodeCarriesContent(a);
  final cb = b != null && nodeCarriesContent(b);
  if (ca && !cb) return c.edgeIds.first;
  if (cb && !ca) return c.edgeIds.last;
  var best = c.edgeIds.first;
  for (final id in c.edgeIds.skip(1)) {
    final e = net.edgeById(id);
    final be = net.edgeById(best);
    if (e == null || be == null) continue;
    if (compareRunsGeometrically(e, be, net) < 0) best = id;
  }
  return best;
}

/// Edge id -> the head edge id of its chain ([chainHeadEdgeId]); the
/// identity for a bend-free run. Risers are absent.
Map<String, String> chainHeadByEdge(Network net,
    {bool throughInlineDevices = false}) {
  final out = <String, String>{};
  for (final c
      in runBendChains(net, throughInlineDevices: throughInlineDevices)) {
    final head = chainHeadEdgeId(c, net);
    for (final id in c.edgeIds) {
      out[id] = head;
    }
  }
  return out;
}

/// The [RunChain] run [e] belongs to, found by a LOCAL walk through the bend
/// nodes at its two ends (no whole-network pass): the same chain, with the
/// same geometric orientation, [runBendChains] returns for it. A riser (or a
/// run with a missing end) is a chain of itself.
RunChain runChainOf(Network net, NetEdge e) {
  if (e.kind != EdgeKind.run ||
      net.nodeById(e.fromId) == null ||
      net.nodeById(e.toId) == null) {
    return RunChain(edgeIds: [e.id], nodeIds: [e.fromId, e.toId]);
  }
  // Walk from [at] (reached over [edge]) through bends; returns the legs and
  // nodes beyond [at], in walking order.
  (List<String>, List<String>) walk(String at, NetEdge edge, String stop) {
    final edges = <String>[];
    final nodes = <String>[];
    final seen = <String>{stop, at};
    while (isBendNode(net, at)) {
      final next = net.edgesAt(at).firstWhere((x) => x.id != edge.id);
      final far = next.fromId == at ? next.toId : next.fromId;
      edges.add(next.id);
      nodes.add(far);
      if (!seen.add(far)) break; // a closed loop of bends
      edge = next;
      at = far;
    }
    return (edges, nodes);
  }

  final (fwdE, fwdN) = walk(e.toId, e, e.fromId);
  // A closed loop was walked all the way round forward.
  final closed = fwdN.isNotEmpty && fwdN.last == e.fromId;
  final (backE, backN) =
      closed ? (const <String>[], const <String>[]) : walk(e.fromId, e, e.toId);
  final edges = [...backE.reversed, e.id, ...fwdE];
  final nodes = [...backN.reversed, e.fromId, e.toId, ...fwdN];
  final a = net.nodeById(nodes.first);
  final b = net.nodeById(nodes.last);
  final flip = a != null &&
      b != null &&
      (_cmpNum(a.x, b.x) > 0 || (a.x == b.x && a.y > b.y));
  return flip
      ? RunChain(
          edgeIds: edges.reversed.toList(), nodeIds: nodes.reversed.toList())
      : RunChain(edgeIds: edges, nodeIds: nodes);
}

/// The two END node ids of the pipe run [e] belongs to ([runChainOf]) — its
/// own ends for a bend-free run or a riser.
(String, String) pipeEndsOf(Network net, NetEdge e) {
  final c = runChainOf(net, e);
  return (c.endA, c.endB);
}

/// Edge id -> the two END nodes of the pipe it belongs to: its bend chain's
/// ends for a run ([runBendChains]), its own ends for a riser. A rule that
/// asks "what does this pipe connect" (does it end at a sprinkler head, at a
/// fixture…) reads THIS, never the edge's own nodes — so a bend on the pipe
/// never changes the answer.
Map<String, (String, String)> pipeEndsByEdge(Network net) {
  final out = <String, (String, String)>{};
  for (final c in runBendChains(net)) {
    for (final id in c.edgeIds) {
      out[id] = (c.endA, c.endB);
    }
  }
  for (final e in net.edges) {
    out.putIfAbsent(e.id, () => (e.fromId, e.toId));
  }
  return out;
}

/// The nodes [nodeId] is piped to, walking THROUGH bend nodes: each
/// incident edge's far end, continued along its bend chain to the first
/// non-bend node. A rule that asks "do these two machines share a
/// neighbour" reads this, so a bend on a leg never hides the shared node.
Set<String> neighboursThroughBends(Network net, String nodeId) {
  final out = <String>{};
  for (final first in net.edgesAt(nodeId)) {
    var edge = first;
    var at = first.fromId == nodeId ? first.toId : first.fromId;
    final seen = <String>{nodeId};
    while (at != nodeId && seen.add(at) && isBendNode(net, at)) {
      final next = net.edgesAt(at).firstWhere((e) => e.id != edge.id);
      edge = next;
      at = next.fromId == at ? next.toId : next.fromId;
    }
    if (at != nodeId) out.add(at);
  }
  return out;
}

/// The ONE bend-minting rule: the node a new bend at ([x], [y]) on the run
/// [a]–[b] of [service] is created as. Sheet and floor are those of [a]
/// (callers guarantee both ends share them).
///
///   * GRAVITY service — a bare, datum-less node: a gravity run has no
///     vertical leg, and a roof drain's leader must still end at a bare
///     rainwater junction ([runVerticalLeg]).
///   * PRESSURISED / AIR service — let zA, zB be the ends'
///     [runConnectionElevation] and zC the floor's ceiling (where a bare
///     `main` sits). When zC is the level of one of the ends (within
///     1e-6 m) the bend is bare — the ordinary tee-to-fixture branch.
///     Otherwise (a pump to a ground tank, a meter to a tank, fixture to
///     fixture, AHU to fan) a bare ceiling bend would add a false rise and
///     drop — or, with the ceiling strictly between the ends, cut the one
///     vertical leg in two — so the bend is LEVELLED with the higher end:
///     `mountHeight = max(zA, zB) − floor surface`, and the drop stays at
///     the lower equipment.
///
/// Guarantee (pinned by test): exactly ONE of the two legs carries a
/// vertical leg and it equals the original run's [runVerticalLeg], so
/// vertical length, friction, the static terms and the vertical-leg elbow
/// count (`buildFittings`: one per run with a vertical leg) are unchanged
/// by the bend.
///
/// The level is a STORED, visible, editable mounting height: it does not
/// follow a later change of the ends' mounting heights.
NetNode bendNodeBetween({
  required String id,
  required NetNode a,
  required NetNode b,
  required double x,
  required double y,
  required ServiceType service,
  required BuildingLevels building,
  MountingHeights mounting = const MountingHeights(),
}) {
  final bare = NetNode(
    id: id,
    sheetId: a.sheetId,
    x: x,
    y: y,
    floorIndex: a.floorIndex,
  );
  if (service.regime == FlowRegime.gravity) return bare;
  if (building.levelCount == 0) return bare;
  final zA = runConnectionElevation(a, building, mounting).meters;
  final zB = runConnectionElevation(b, building, mounting).meters;
  final zC = building.ceilingElevationOf(a.floorIndex, mounting).meters;
  final lo = math.min(zA, zB);
  final hi = math.max(zA, zB);
  if ((zC - lo).abs() <= 1e-6 || (zC - hi).abs() <= 1e-6) return bare;
  final surface = building.elevationOf(a.floorIndex).meters;
  // Round L fix (2026-11-28) — the level is read back as `surface + mount`
  // ([nodeElevation]); in floating point `surface + (hi - surface)` can miss
  // `hi` by one unit in the last place (surface -1.64 m, end 3.64 m above
  // it reads 1.9999999999999998, not 2.0), which would leave the LEVEL leg
  // a 2e-16 m vertical leg and a second vertical-leg elbow. The stored
  // height is stepped by single representable values until it reads back
  // exactly `hi` (at most a few steps; kept as computed if none does).
  var mount = hi - surface;
  for (var i = 0; i < 4 && surface + mount != hi; i++) {
    mount = _stepToward(mount, up: surface + mount < hi);
  }
  if (surface + mount != hi) mount = hi - surface;
  return bare.copyWith(mountHeight: Length(mount));
}

/// The next representable double after [v], upward or downward. Pure.
double _stepToward(double v, {required bool up}) {
  if (v.isNaN || v.isInfinite) return v;
  if (v == 0) return up ? double.minPositive : -double.minPositive;
  final d = ByteData(8)..setFloat64(0, v);
  final bits = d.getInt64(0);
  // Away from zero adds one to the magnitude bits, toward zero subtracts.
  d.setInt64(0, (v > 0) == up ? bits + 1 : bits - 1);
  return d.getFloat64(0);
}

/// Round L-6 — a network with every BENT pipe drawn as ONE edge, for a
/// SCHEMATIC render (the mechanical riser diagram) that shows topology, not
/// plan shape: see [contractBendChains].
class ContractedNetwork {
  /// The network without bend nodes: each bend chain is one edge.
  final Network network;

  /// Surviving edge id -> the ids of every leg of its chain, in chain order
  /// (only for chains of two or more legs).
  final Map<String, List<String>> legsByEdge;

  /// Removed bend node id -> the node id it maps to for a flow-direction
  /// lookup on the surviving edge (the chain end on the bend's side of the
  /// head leg).
  final Map<String, String> endOfBend;

  const ContractedNetwork({
    required this.network,
    this.legsByEdge = const {},
    this.endOfBend = const {},
  });
}

/// [net] with every bend chain ([runChainOf]) of two or more legs replaced
/// by ONE edge between the chain's two real ends and its bend nodes removed.
/// The surviving edge is the chain's head leg ([chainHeadEdgeId]: its id,
/// service, kind, products and hand size), re-ended on the chain ends with
/// its own orientation along the chain kept. A chain is contracted only when
/// every leg is the [samePipe] as the head (default: same products and hand
/// size) — a leg that differs is a different pipe and keeps its bends. The
/// node and edge ORDER of the survivors is unchanged; a network without
/// bends is returned as is (identical).
///
/// This is a PRESENTATION transform: never size or solve on its result (the
/// per-leg plan lengths are gone — sum them over
/// [ContractedNetwork.legsByEdge]).
ContractedNetwork contractBendChains(
  Network net, {
  bool Function(NetEdge leg, NetEdge head)? samePipe,
}) {
  final same = samePipe ??
      (NetEdge l, NetEdge h) =>
          l.pipeProduct == h.pipeProduct &&
          l.ductProduct == h.ductProduct &&
          l.sizeOverride == h.sizeOverride;
  final replaced = <String, NetEdge>{}; // head id -> contracted edge
  final dropEdges = <String>{};
  final dropNodes = <String>{};
  final legsByEdge = <String, List<String>>{};
  final endOfBend = <String, String>{};
  final seen = <String>{};
  for (final n in net.nodes) {
    if (!isBendNode(net, n.id)) continue;
    final first = net.edgesAt(n.id).first;
    if (seen.contains(first.id)) continue;
    final chain = runChainOf(net, first);
    seen.addAll(chain.edgeIds);
    if (chain.edgeIds.length < 2) continue;
    if (chain.endA == chain.endB) continue; // a closed ring: leave as drawn
    final headId = chainHeadEdgeId(chain, net);
    final head = net.edgeById(headId)!;
    final legs = [for (final id in chain.edgeIds) net.edgeById(id)!];
    if (!legs.every((l) => same(l, head))) continue;
    final i = chain.edgeIds.indexOf(headId);
    final forward = head.fromId == chain.nodeIds[i];
    replaced[headId] = head.copyWith(
      fromId: forward ? chain.endA : chain.endB,
      toId: forward ? chain.endB : chain.endA,
    );
    legsByEdge[headId] = List.unmodifiable(chain.edgeIds);
    for (final id in chain.edgeIds) {
      if (id != headId) dropEdges.add(id);
    }
    for (var k = 1; k < chain.nodeIds.length - 1; k++) {
      dropNodes.add(chain.nodeIds[k]);
      // Bends before the head leg stand for endA, bends after it for endB.
      endOfBend[chain.nodeIds[k]] = k <= i ? chain.endA : chain.endB;
    }
  }
  if (replaced.isEmpty) return ContractedNetwork(network: net);
  return ContractedNetwork(
    network: Network(
      nodes: [
        for (final n in net.nodes)
          if (!dropNodes.contains(n.id)) n,
      ],
      edges: [
        for (final e in net.edges)
          if (!dropEdges.contains(e.id)) replaced[e.id] ?? e,
      ],
    ),
    legsByEdge: legsByEdge,
    endOfBend: endOfBend,
  );
}
