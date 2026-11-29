/// Pure (Flutter-free) helpers for the Auto single-line / Riser view: a
/// FUNCTION suffix on a pipe tag (GRAVITASI / BOOSTER / TRANSFER) and a
/// deterministic per-service riser TAG (e.g. `CW-R1`). These live here, apart
/// from the painter, so they can be unit-tested without a widget.
///
/// HONESTY: a function suffix is appended ONLY when it is confidently derivable
/// from the two endpoints' components/roles + the feed strategy; when ambiguous
/// the helper returns null and NOTHING is appended (never guess). The riser
/// tags are pure bookkeeping numbering (no fabricated datum).
///
/// To stay engine-only (cleanly unit-testable, no Flutter import) this file
/// imports only `package:mechx_engine/network/network.dart` and redeclares the
/// feed-strategy as a plain `bool downfeed` parameter rather than importing the
/// app's `FeedStrategy` enum.
library;

import 'package:mechx_engine/geometry/building.dart' show BuildingLevels, Floor;
import 'package:mechx_engine/network/connectivity.dart' show isSelfContainedAcUnit;
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/number_format.dart'
    show formatPumpHead, formatTankCapacity, kAutoMark, signedElevationText;
import 'package:mechx_engine/units.dart' show FlowRate, Head, Power;

/// The Indonesian drawing-convention FUNCTION of a supply riser/run, appended to
/// the single-line pipe tag (e.g. `100-CW-PPR-BOOSTER`).
enum RiserFunction { gravitasi, booster, transfer }

extension RiserFunctionCode on RiserFunction {
  /// The verbatim on-canvas code drawn after the pipe tag.
  String get code => switch (this) {
        RiserFunction.gravitasi => 'GRAVITASI',
        RiserFunction.booster => 'BOOSTER',
        RiserFunction.transfer => 'TRANSFER',
      };
}

/// Two-letter service code used on the single-line (CW = air bersih, etc.).
/// The single source of truth shared by `_pipeTag` and the riser tags.
String riserServiceCode(ServiceType s) => switch (s) {
      ServiceType.coldWater => 'CW',
      ServiceType.hotWater => 'HW',
      ServiceType.drainage => 'D',
      ServiceType.vent => 'V',
      ServiceType.rainwater => 'RW',
      ServiceType.duct => 'SA',
      ServiceType.returnAir => 'RA',
      ServiceType.exhaust => 'EA',
      ServiceType.fireSprinkler => 'SP',
      ServiceType.fireHydrant => 'FH',
    };

/// The industry floor-elevation notation drawn in the riser single-line gutter —
/// the finished-floor-level datum with the `FFL` abbreviation and two decimals
/// (e.g. `FFL +4.00`). ONE formatter shared by the live Riser canvas painter and
/// the exported [buildMechanicalRiserSld] SldSheet so the working view and the
/// issued deliverable read the elevation identically (E6). [meters] is the SI
/// elevation; this is a display formatter only (no unit maths).
String fflLabel(double meters) => 'FFL ${signedElevationText(meters)}';

bool _isSupplyTank(NodeComponent? c) =>
    c == NodeComponent.groundTank || c == NodeComponent.pump ||
    c == NodeComponent.boosterSet;

bool _isPumpish(NodeComponent? c) =>
    c == NodeComponent.pump || c == NodeComponent.boosterSet;

/// True when [net] has a pump / booster set on this [service]'s component (any
/// node touching an edge of that service). Cheap O(nodes) scan, deterministic.
bool _serviceHasPump(Network net, ServiceType service) {
  for (final n in net.nodes) {
    if (!_isPumpish(n.component)) continue;
    // The pump must touch an edge of this service to count for it.
    if (net.edgesAt(n.id).any((e) => e.service == service)) return true;
  }
  return false;
}

/// Round 15 (drafting-visual-2-2) — true when [edge]'s connected component of
/// its own service contains a ROOF TANK (the source a gravity downfeed hangs
/// from). Pure BFS over the service's edges.
bool _componentHasRoofTank(Network net, NetEdge edge) {
  final adj = <String, List<String>>{};
  for (final e in net.edges) {
    if (e.service != edge.service) continue;
    (adj[e.fromId] ??= []).add(e.toId);
    (adj[e.toId] ??= []).add(e.fromId);
  }
  final seen = <String>{edge.fromId};
  final stack = [edge.fromId];
  while (stack.isNotEmpty) {
    final n = stack.removeLast();
    if (net.nodeById(n)?.component == NodeComponent.roofTank) return true;
    for (final m in adj[n] ?? const <String>[]) {
      if (seen.add(m)) stack.add(m);
    }
  }
  return false;
}

/// Best-effort FUNCTION classification for [edge] on the single-line.
///
/// Returns null for every service but cold / hot water, and for any case NOT confidently
/// derivable (the tag then stays exactly `100-CW-PPR`). Heuristic — each rule is
/// // VERIFY (drawing-convention inference, not an SNI clause):
///
///   * TRANSFER — a riser lifting supply from a groundTank / pump UP to a
///     roofTank (the unambiguous tank→tank lift). Preferred when it also reads
///     as BOOSTER.
///   * BOOSTER — a run/riser downstream of a pump / boosterSet; or, under
///     upfeed, an ASCENDING pressurized cold/hot-water riser when the service
///     has a pump.
///   * GRAVITASI — a run/riser descending/distributing from a roofTank plant;
///     or, under downfeed, a distribution main/riser NOT downstream of a pump.
///
/// When two rules could fire prefer TRANSFER; if STILL ambiguous return null.
// VERIFY heuristic — appends a function suffix only when confidently derivable;
// ambiguous => null (no suffix). Drawing-convention inference, not an SNI clause.
///
/// Round 16 (regression-riser-function-transfer-scheme-mislabelled) — when
/// the solve's recorded flow direction is supplied ([flowFrom]: edge id -> the
/// node its flow comes FROM, i.e. `EdgeSizing.flowFromId`) and covers [edge],
/// the function is read from the FLOW PATH instead of the two endpoints
/// ([_flowFunction]): walking upstream to the first plant item, an edge fed
/// through a pump / booster set is TRANSFER when a storage tank lies
/// downstream of it (the tank-filling lift, its tank INLET included) and
/// BOOSTER otherwise; an edge fed by a roof tank with no mover between is
/// GRAVITASI (the down-risers included, whatever pump the service also has);
/// fed from a ground tank (the suction) or from nothing known => null. The
/// endpoint heuristic below stays the fallback for an edge the solve did not
/// orient.
RiserFunction? riserFunctionFor(Network net, NetEdge edge,
    {required bool downfeed, Map<String, String>? flowFrom}) {
  // Round 17 (regression-flow-path-function-applies-to-fire-and-drainage) —
  // GRAVITASI / BOOSTER / TRANSFER are DOMESTIC WATER (air bersih) terms (the
  // drawing legend defines them as roof-tank gravity feed / booster-pumped
  // supply / ground-to-roof transfer), so only cold / hot water carries one:
  // a hydrant / sprinkler main is not a 'booster-pumped supply' and a sewage
  // ejector lift to the STP is not a 'transfer to the roof tank'. Air, gravity
  // drainage and fire services take no suffix on either path.
  if (edge.service != ServiceType.coldWater &&
      edge.service != ServiceType.hotWater) {
    return null;
  }
  final up = flowFrom?[edge.id];
  if (up != null && (up == edge.fromId || up == edge.toId)) {
    return _flowFunction(net, edge, up, flowFrom!);
  }

  final from = net.nodeById(edge.fromId);
  final to = net.nodeById(edge.toId);
  if (from == null || to == null) return null;

  final fromC = from.component;
  final toC = to.component;

  // Determine the LOWER / UPPER endpoint by elevation (floorIndex is the proxy
  // for vertical order in the single-line; the riser kind is the strongest cue).
  final ascending = to.floorIndex > from.floorIndex;
  final lower = ascending ? from : to;
  final upper = ascending ? to : from;
  final lowerC = lower.component;
  final upperC = upper.component;

  // ── TRANSFER (the unambiguous tank→tank lift) ───────────────────────────────
  // A riser whose LOWER end is a groundTank/pump and UPPER end is a roofTank.
  // VERIFY: tank→tank transfer riser.
  if (edge.kind == EdgeKind.riser &&
      _isSupplyTank(lowerC) &&
      upperC == NodeComponent.roofTank) {
    return RiserFunction.transfer;
  }

  // ── GRAVITASI (gravity feed from the roof tank) ─────────────────────────────
  // A run/riser with a roofTank endpoint that DESCENDS/distributes below it.
  // VERIFY: gravity downfeed from a roof tank.
  final touchesRoofTank =
      fromC == NodeComponent.roofTank || toC == NodeComponent.roofTank;
  if (touchesRoofTank) {
    // A riser descending from the roof tank, or any distribution run leaving it.
    if (edge.kind == EdgeKind.riser) {
      // Descending from a roofTank at the UPPER end => gravity.
      if (upperC == NodeComponent.roofTank && !_isSupplyTank(lowerC)) {
        return RiserFunction.gravitasi;
      }
    } else {
      // A distribution run leaving the roof tank.
      return RiserFunction.gravitasi;
    }
  }

  // ── BOOSTER (pressurized, pump-driven) ──────────────────────────────────────
  // A run/riser directly downstream of a pump/boosterSet (an endpoint is one).
  // VERIFY: pumped/pressurized run downstream of a pump.
  final touchesPump = _isPumpish(fromC) || _isPumpish(toC);
  // Round 12 (printed-parity-3) — the SUCTION run (ground tank → pump) is not
  // boosted: only the discharge side is. No suffix (never a false BOOSTER).
  final suction = (_isPumpish(fromC) && toC == NodeComponent.groundTank) ||
      (_isPumpish(toC) && fromC == NodeComponent.groundTank);
  if (suction) return null;
  if (touchesPump) return RiserFunction.booster;

  // Under UPFEED, an ASCENDING pressurized cold/hot-water riser is the booster
  // riser when the service has a pump in its component.
  // VERIFY: upfeed pressurized supply riser.
  final isWater =
      edge.service == ServiceType.coldWater || edge.service == ServiceType.hotWater;
  if (!downfeed &&
      edge.kind == EdgeKind.riser &&
      ascending &&
      isWater &&
      _serviceHasPump(net, edge.service)) {
    return RiserFunction.booster;
  }

  // Under DOWNFEED, a distribution main / riser that is NOT downstream of a pump
  // and the service is water => gravity from the roof tank — ONLY when a roof
  // tank actually feeds that system (Round 15, drafting-visual-2-2: the
  // feed-strategy SETTING alone used to stamp a meter-fed mains run of the
  // bundled sample 'GRAVITASI — gravity feed from the roof tank').
  // VERIFY: downfeed distribution main fed from the roof tank.
  if (downfeed &&
      isWater &&
      !_serviceHasPump(net, edge.service) &&
      _componentHasRoofTank(net, edge)) {
    return RiserFunction.gravitasi;
  }

  // Ambiguous — append nothing.
  return null;
}

/// The flow-path FUNCTION of [edge] whose flow comes from [up] (Round 16).
/// See [riserFunctionFor]. Pure; guarded against cycles.
// VERIFY drawing-convention inference, not an SNI clause.
RiserFunction? _flowFunction(
    Network net, NetEdge edge, String up, Map<String, String> flowFrom) {
  final service = edge.service;
  final down = up == edge.fromId ? edge.toId : edge.fromId;
  String other(NetEdge e, String n) => e.fromId == n ? e.toId : e.fromId;
  bool flowsInto(NetEdge e, String node) {
    final f = flowFrom[e.id];
    return f != null && f != node && (e.fromId == node || e.toId == node);
  }

  // First plant item upstream (against the flow), starting at [up].
  NodeComponent? first;
  var node = up;
  var via = edge.id;
  final seen = <String>{};
  while (seen.add(node)) {
    final c = net.nodeById(node)?.component;
    if (_isPumpish(c) ||
        c == NodeComponent.roofTank ||
        c == NodeComponent.groundTank) {
      first = c;
      break;
    }
    NetEdge? inE;
    for (final e in net.edgesAt(node)) {
      if (e.service != service || e.id == via) continue;
      if (flowsInto(e, node)) {
        inE = e;
        break;
      }
    }
    if (inE == null) break;
    via = inE.id;
    node = other(inE, node);
  }
  if (first == null || first == NodeComponent.groundTank) return null;
  if (first == NodeComponent.roofTank) return RiserFunction.gravitasi;

  // Fed through a mover: TRANSFER when a storage tank lies downstream.
  bool isStorage(String id) {
    final c = net.nodeById(id)?.component;
    return c == NodeComponent.roofTank || c == NodeComponent.groundTank;
  }

  final stack = [down];
  final reached = <String>{down};
  while (stack.isNotEmpty) {
    final n = stack.removeLast();
    if (isStorage(n)) return RiserFunction.transfer;
    for (final e in net.edgesAt(n)) {
      if (e.service != service || flowFrom[e.id] != n) continue;
      final m = other(e, n);
      if (reached.add(m)) stack.add(m);
    }
  }
  return RiserFunction.booster;
}

/// Deterministic per-service riser TAG for every riser edge: service code + `R`
/// + a 1-based index, e.g. `CW-R1`, `CW-R2`, `HW-R1`. Co-linear risers stacked
/// across floors (same x bucket) share one tag index.
///
/// Risers are grouped into vertical STACKS by rounding the lower endpoint's x to
/// a tolerance bucket (that grouping is geometric, and must be — a stack IS the
/// co-linear set). When [focus] is non-null only that service's risers are
/// tagged.
///
/// B4 — the NUMBERING is NOT positional. Stacks used to be numbered in
/// ascending-x order, so dragging one riser sideways past another (a
/// diagram-decluttering gesture, or any plan-side endpoint drag) silently
/// RENUMBERED `CW-R1`/`CW-R2` across the plan labels, the riser single-line, the
/// BOM tag column and the calc report between revisions — with no diff and no
/// warning. Stacks are now ordered by a STABLE first-assigned ordinal: the
/// earliest position, in `net.nodes` list order, of any node the stack's risers
/// touch. That list is INSERTION order (the store appends new nodes and never
/// reorders; the `.mechx` round-trip preserves it), so the first-drawn stack is
/// `R1` for life, a moved stack keeps its number, and a NEW stack takes the next
/// one. Ties (two stacks whose earliest node index is equal — impossible for
/// distinct nodes, defensive only) fall back to ascending x, then edge id.
///
/// Node IDS are deliberately NOT used as the ordering key: they are minted `n0`,
/// `n1`, … `n10`, so their LEXICOGRAPHIC order is not the creation order
/// (`n10` < `n2`), and an opened project keeps whatever ids it was saved with.
/// List position is the honest, stable creation order.
Map<String, String> riserTags(Network net, ServiceType? focus) {
  const xBucket = 12.0; // px tolerance for "same vertical stack".
  final out = <String, String>{};

  // First-assigned ordinal per node: its index in the network's node list.
  final nodeOrder = <String, int>{};
  for (var i = 0; i < net.nodes.length; i++) {
    nodeOrder[net.nodes[i].id] = i;
  }

  final services =
      focus != null ? [focus] : ServiceType.values.toList(growable: false);

  for (final service in services) {
    // Collect this service's riser edges with their lower-node x + the stable
    // ordinal of the EARLIEST node either endpoint occupies.
    final risers = <_RiserRef>[];
    for (final e in net.edges) {
      if (e.service != service || e.kind != EdgeKind.riser) continue;
      final a = net.nodeById(e.fromId);
      final b = net.nodeById(e.toId);
      if (a == null || b == null) continue;
      final lower = a.floorIndex <= b.floorIndex ? a : b;
      final oa = nodeOrder[a.id] ?? nodeOrder.length;
      final ob = nodeOrder[b.id] ?? nodeOrder.length;
      risers.add(_RiserRef(e.id, lower.x, oa < ob ? oa : ob));
    }
    if (risers.isEmpty) continue;

    // Group into x-buckets (the geometric stack), then rank the buckets by the
    // stable ordinal of their earliest-created node.
    double bucketOf(double x) => (x / xBucket).round() * xBucket;
    final earliestByBucket = <double, int>{};
    for (final r in risers) {
      final b = bucketOf(r.x);
      final seen = earliestByBucket[b];
      if (seen == null || r.order < seen) earliestByBucket[b] = r.order;
    }
    final buckets = earliestByBucket.keys.toList()
      ..sort((p, q) {
        final byOrder = earliestByBucket[p]!.compareTo(earliestByBucket[q]!);
        return byOrder != 0 ? byOrder : p.compareTo(q);
      });
    final indexOfBucket = <double, int>{
      for (var i = 0; i < buckets.length; i++) buckets[i]: i + 1,
    };

    final code = riserServiceCode(service);
    for (final r in risers) {
      out[r.edgeId] = '$code-R${indexOfBucket[bucketOf(r.x)]}';
    }
  }
  return out;
}

class _RiserRef {
  final String edgeId;
  final double x;

  /// The stable first-assigned ordinal of this riser: the smaller of its two
  /// endpoints' positions in the network's node list (creation order).
  final int order;
  const _RiserRef(this.edgeId, this.x, this.order);
}

/// The stable, cross-artifact ELEMENT TAG for [edge] (N13) — the SAME string on
/// the plan, the riser single-line, the BOM and the calc report, so one
/// run/riser can be traced across the whole issued set instead of matched by a
/// bare, ambiguous `DN`.
///
///   * A RISER carries its per-service stack tag from [riserTags] (e.g.
///     `CW-R1`) — position-derived and identical on every artifact. Pass the
///     network-wide map in [riserTagByEdge] (compute it once via
///     `riserTags(net, null)`); an edge with no riser-tag entry falls back to
///     the bare service code.
///   * A RUN carries `<service-code>-F<n>` where `n` is its 1-based building
///     floor (the from-node's `floorIndex + 1`), e.g. `CW-F2` — the coarsest
///     locator a per-(service, size, material, floor) BOM row can also carry (a
///     per-run serial would not survive that aggregation, so it could not read
///     identically on the BOM). A run whose from-node is unknown (should not
///     happen) falls back to the bare service code.
///
/// Pure + deterministic. Never fabricates — an absent floor / riser tag simply
/// degrades to the service code.
///
/// Round 29 (drawings-3-7) — with the project [building] the floor token
/// follows the building's GROUND-RELATIVE levels ([floorLocatorToken]: `B2`,
/// `B1`, `GF`, `L1`, …), so a run on the sheet titled 'Lantai 4' reads
/// `CW-L4` — matching the sheet title, the riser's FFL gutter and the
/// ground-relative datum — never `CW-F5`. Without a building the legacy
/// 1-based `F<n>` stands (byte-identical).
String elementTagForEdge(
    Network net, NetEdge edge, Map<String, String> riserTagByEdge,
    {BuildingLevels? building}) {
  final code = riserServiceCode(edge.service);
  if (edge.kind == EdgeKind.riser) {
    return riserTagByEdge[edge.id] ?? code;
  }
  final floor = net.nodeById(edge.fromId)?.floorIndex;
  return floor == null ? code : '$code-${floorLocatorToken(floor, building)}';
}

/// Round 29 (drawings-3-7) — the floor LOCATOR token of a run tag: relative
/// to the building's ground floor ([BuildingLevels.groundIndex], clamped into
/// the stack) — basements `B<n>` (B1 directly below ground), the ground floor
/// `GF`, upper floors `L<n>` (L1 directly above ground). Null [building] ⇒
/// the legacy 1-based `F<floorIndex + 1>`.
///
/// Backlog C-1 (2026-11-13) — the token is derived from the floor's OWN
/// displayed name first ([floorNameLevelCode]: 'Lantai 30' ⇒ `L30`,
/// 'Basement 2' ⇒ `B2`, 'Dasar' ⇒ `GF`, 'Atap' ⇒ `RF`), so a run on the
/// sheet titled 'Lantai 30' reads `SP-L30`, never the index-based `SP-L29`.
/// A name no rule recognises — or a building whose name-derived codes would
/// not be unique — keeps the index rule above for EVERY floor (one
/// convention per building, never a mix that could print one code twice).
String floorLocatorToken(int floorIndex, BuildingLevels? building) {
  if (building == null) return 'F${floorIndex + 1}';
  final named = _namedLevelCodes(building);
  if (named != null && floorIndex >= 0 && floorIndex < named.length) {
    final c = named[floorIndex];
    if (c != null) return c;
  }
  return _indexLevelCode(floorIndex, building);
}

String _indexLevelCode(int floorIndex, BuildingLevels building) {
  final n = building.levelCount;
  final g = n == 0 ? 0 : building.groundIndex.clamp(0, n - 1);
  final rel = floorIndex - g;
  if (rel < 0) return 'B${-rel}';
  if (rel == 0) return 'GF';
  return 'L$rel';
}

final Expando<(List<Floor>, int, int, List<String?>)> _namedCodeCache =
    Expando('namedLevelCodes');

/// Per-floor name-derived codes for [building], or null when they would be
/// ambiguous (two floors deriving the same code, or a derived code equal to
/// another floor's index fallback). Unrecognised names hold null (index rule).
List<String?>? _namedLevelCodes(BuildingLevels building) {
  final floors = building.floors;
  final cached = _namedCodeCache[building];
  if (cached != null &&
      identical(cached.$1, floors) &&
      cached.$2 == floors.length &&
      cached.$3 == building.groundIndex) {
    return cached.$4.isEmpty ? null : cached.$4;
  }
  final codes = <String?>[for (final f in floors) floorNameLevelCode(f.name)];
  final resolved = <String>[
    for (var i = 0; i < codes.length; i++)
      codes[i] ?? _indexLevelCode(i, building),
  ];
  final unique = resolved.toSet().length == resolved.length;
  final hit = unique && codes.any((c) => c != null);
  _namedCodeCache[building] =
      (floors, floors.length, building.groundIndex, hit ? codes : const []);
  return hit ? codes : null;
}

final RegExp _lantaiRe = RegExp(r'^lantai\s*(\d+)$', caseSensitive: false);
final RegExp _basementRe =
    RegExp(r'^(?:basement|b)\s*(\d+)$', caseSensitive: false);
const Set<String> _groundNames = {
  'ground',
  'ground floor',
  'gf',
  'dasar',
  'lantai dasar',
};
const Set<String> _roofNames = {'atap', 'roof', 'lantai atap'};

/// Backlog C-1 — the level code a floor's displayed [name] states, or null
/// when the name is not one the drawing convention recognises: 'Lantai N'
/// (any case, optional space) ⇒ `LN`; 'Basement N' / 'B N' ⇒ `BN`;
/// 'Ground' / 'GF' / 'Dasar' ⇒ `GF`; 'Atap' / 'Roof' ⇒ `RF`. Pure.
String? floorNameLevelCode(String name) {
  final s = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  final l = _lantaiRe.firstMatch(s);
  if (l != null) return 'L${int.parse(l.group(1)!)}';
  final b = _basementRe.firstMatch(s);
  if (b != null) return 'B${int.parse(b.group(1)!)}';
  final lower = s.toLowerCase();
  if (_groundNames.contains(lower)) return 'GF';
  if (_roofNames.contains(lower)) return 'RF';
  return null;
}

/// Per-edge stable element tags for the WHOLE [net] (N13), keyed by edge id: the
/// [riserTags] stack tag for each riser, `<code>-F<floor>` for each run. This is
/// the ONE map threaded into the plan-drawing labels ([planToPdf]/[networkToDxf]
/// `edgeTags`), the BOM tag column and the calc-report run schedule, so a
/// run/riser reads the same tag on all four artifacts. Pure + deterministic.
Map<String, String> elementTags(Network net, {BuildingLevels? building}) {
  final risers = riserTags(net, null);
  return <String, String>{
    for (final e in net.edges)
      e.id: elementTagForEdge(net, e, risers, building: building),
  };
}

/// px tolerance for grouping nodes into one vertical COLUMN — shared with
/// [riserTags]'s stack bucket so a co-linear riser stack that shares a tag id
/// also shares a layout column.
const double kRiserColumnBucket = 12.0;

/// Visible node ids under a single-service [focus] — endpoints of that service's
/// edges (null ⇒ the combined view, no filter). Shared by [riserLayoutPositions]
/// and mirrors the painter/export focus filters.
Set<String>? _layoutFocusedNodeIds(Network net, ServiceType? focus) {
  if (focus == null) return null;
  final ids = <String>{};
  for (final e in net.edges) {
    if (e.service == focus) {
      ids
        ..add(e.fromId)
        ..add(e.toId);
    }
  }
  return ids;
}

/// The ONE horizontal-layout helper shared by the on-canvas Auto riser painter
/// and the vector EXPORT builder (B7), so a vertical riser stack reads as a
/// single clean column on BOTH surfaces instead of jogging into L-shapes.
///
/// Returns a NORMALIZED x in [0, 1] per visible node id — 0 = the left edge of
/// the placement band, 1 = the right edge — which each consumer maps into its
/// own band width (`left + t * innerWidth`). A single column (every node
/// vertically aligned, or a lone node) maps to 0.5 (centred), matching both
/// consumers' prior single-node/zero-span centring.
///
/// Nodes are grouped into vertical COLUMNS by bucketing their world x with the
/// [kRiserColumnBucket] tolerance (the same bucket the riser tags use), so
/// co-linear nodes across floors — a riser stack — land in ONE column and read
/// vertical regardless of how many other nodes each floor carries. The distinct
/// buckets are ranked left→right by x, so non-stack nodes keep their horizontal
/// rank order. [focus] restricts to a single service's node set (null ⇒ the
/// combined view). Pure + deterministic (bucket rounding + a stable rank).
Map<String, double> riserLayoutPositions(Network net, {ServiceType? focus}) {
  final visible = _layoutFocusedNodeIds(net, focus);
  final nodes = <NetNode>[
    for (final n in net.nodes)
      if (visible == null || visible.contains(n.id)) n,
  ];
  if (nodes.isEmpty) return const {};

  double bucketOf(double x) => (x / kRiserColumnBucket).round() * kRiserColumnBucket;

  // Fix round 6 (T3) — risers of DIFFERENT services never share a column
  // line: a node on the vertical riser edges of exactly one service is
  // columned by (x bucket, that service), so a sprinkler riser drawn at the
  // hydrant riser's plan x gets its own column beside FH-R1 (it was drawn on
  // the same red line, two junction squares and two LANJUT marks on one
  // pipe). Every other node keeps its plain x bucket (sub-rank -1).
  final shown = {for (final n in nodes) n.id};
  final riserServices = <String, Set<ServiceType>>{};
  for (final e in net.edges) {
    if (e.kind != EdgeKind.riser) continue;
    if (focus != null && e.service != focus) continue;
    if (!shown.contains(e.fromId) || !shown.contains(e.toId)) continue;
    (riserServices[e.fromId] ??= <ServiceType>{}).add(e.service);
    (riserServices[e.toId] ??= <ServiceType>{}).add(e.service);
  }
  // The services whose risers share one x bucket.
  final bucketServices = <double, Set<ServiceType>>{};
  for (final n in nodes) {
    final rs = riserServices[n.id];
    if (rs != null && rs.length == 1) {
      (bucketServices[bucketOf(n.x)] ??= <ServiceType>{}).add(rs.single);
    }
  }
  (double, int) keyOf(NetNode n) {
    final b = bucketOf(n.x);
    final rs = riserServices[n.id];
    // Only a bucket that two risers of different services share splits.
    if (rs == null || rs.length != 1 || (bucketServices[b]?.length ?? 0) < 2) {
      return (b, -1);
    }
    return (b, rs.single.index);
  }

  // Distinct columns, sorted ascending → a stable left→right rank.
  final keys = <(double, int)>{for (final n in nodes) keyOf(n)}.toList()
    ..sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : a.$2.compareTo(b.$2);
    });
  final rankOf = <(double, int), int>{
    for (var i = 0; i < keys.length; i++) keys[i]: i,
  };
  final columns = keys.length;

  return <String, double>{
    for (final n in nodes)
      n.id: columns <= 1 ? 0.5 : rankOf[keyOf(n)]! / (columns - 1),
  };
}

/// Round 26 (riser-drafting-3-3) — the B5 COINCIDENT spread, shared by the
/// issued riser and the live canvas: nodes on one floor that land on the same
/// x (a WC and a lavatory sharing a plan x — an ordinary toilet layout) are
/// nudged apart, centred on the shared point, deterministically by node id.
/// [x] is each node's laid-out x and [floorOf] its floor; [step] is the
/// consumer's spacing (drawing units / screen px). Returns the x SHIFT per
/// node (absent ⇒ 0). Pure.
Map<String, double> coincidentSpreadDx({
  required Map<String, double> x,
  required Map<String, int> floorOf,
  required double step,
  Map<String, Set<String>> runNeighbours = const {},
  Set<String> riserEndIds = const {},
}) {
  final groups = <String, List<String>>{};
  for (final e in x.entries) {
    final f = floorOf[e.key];
    if (f == null) continue;
    (groups['$f:${e.value.round()}'] ??= <String>[]).add(e.key);
  }
  final out = <String, double>{};
  for (final g0 in groups.values) {
    if (g0.length < 2) continue;
    g0.sort();
    // Round L fix (2026-11-28) — members joined by a run ([runNeighbours])
    // stay ADJACENT, in pipe order: a meter, tank, pump and riser base drawn
    // on one plan line (a square plant layout) used to spread by id, so the
    // meter feed was drawn through the pump and the riser. Each run-connected
    // component is walked from its least-id END (a member with at most one
    // in-group neighbour; else its least id), neighbours by id; components
    // follow by least id. No run inside the group ⇒ the plain id order.
    final inGroup = g0.toSet();
    List<String> nb(String id) => [
          for (final m in runNeighbours[id] ?? const <String>{})
            if (m != id && inGroup.contains(m)) m
        ]..sort();
    final g = <String>[];
    final seen = <String>{};
    for (final seed in g0) {
      if (seen.contains(seed)) continue;
      // The seed's component.
      final comp = <String>{};
      final q = [seed];
      while (q.isNotEmpty) {
        final id = q.removeLast();
        if (comp.add(id)) q.addAll(nb(id));
      }
      final ends = [
        for (final id in g0)
          if (comp.contains(id) && nb(id).length <= 1) id
      ];
      final stack = [ends.isNotEmpty ? ends.first : seed];
      while (stack.isNotEmpty) {
        final id = stack.removeLast();
        if (!seen.add(id)) continue;
        g.add(id);
        stack.addAll(nb(id).where((m) => !seen.contains(m)).toList().reversed);
      }
    }
    final baseX = x[g.first]!;
    // Round L fix — a group holding exactly ONE riser end ([riserEndIds])
    // spreads AWAY from it: that node keeps the column x, so its riser stays
    // one straight line (no jog back through the group's other symbols).
    final ends = [
      for (var i = 0; i < g.length; i++)
        if (riserEndIds.contains(g[i])) i
    ];
    // With the riser end at one END of the order the whole group lies to
    // one side of it: the side holding fewer of the floor's other nodes
    // inside the group's span (a neighbouring riser column must not land
    // between the pump and its tank); a tie keeps the right.
    if (ends.length == 1 && (ends.single == 0 || ends.single == g.length - 1)) {
      final f = floorOf[g.first];
      final span = (g.length - 1) * step + step / 2;
      int foreign(double lo, double hi) => [
            for (final e in x.entries)
              if (!inGroup.contains(e.key) &&
                  floorOf[e.key] == f &&
                  e.value > lo &&
                  e.value < hi)
                e.key
          ].length;
      final right = foreign(baseX, baseX + span);
      final left = foreign(baseX - span, baseX);
      final goLeft = left < right;
      if (goLeft != (ends.single == g.length - 1)) {
        final r = g.reversed.toList();
        g
          ..clear()
          ..addAll(r);
        ends[0] = g.length - 1 - ends.single;
      }
    }
    final origin = ends.length == 1 ? ends.single.toDouble() : (g.length - 1) / 2;
    for (var i = 0; i < g.length; i++) {
      final target = baseX + (i - origin) * step;
      out[g[i]] = target - x[g[i]]!;
    }
  }
  return out;
}

/// Round L fix (2026-11-28) — the ends of the riser edges ([focus] one
/// service): the node of a coincident group [coincidentSpreadDx] keeps on
/// the column. Pure.
Set<String> riserEndNodeIds(Network net, {ServiceType? focus}) => {
      for (final e in net.edges)
        if (e.kind == EdgeKind.riser && (focus == null || e.service == focus))
          ...[e.fromId, e.toId],
    };

/// Round L fix (2026-11-28) — each node's RUN neighbours (same-floor pipe
/// runs; [focus] one service), the adjacency [coincidentSpreadDx] keeps
/// together. Pure.
Map<String, Set<String>> riserRunNeighbours(Network net,
    {ServiceType? focus}) {
  final out = <String, Set<String>>{};
  for (final e in net.edges) {
    if (e.kind != EdgeKind.run) continue;
    if (focus != null && e.service != focus) continue;
    (out[e.fromId] ??= <String>{}).add(e.toId);
    (out[e.toId] ??= <String>{}).add(e.fromId);
  }
  return out;
}

/// Round 14 (drafting-visual-3) — the per-SERVICE horizontal LANE of the
/// combined riser sheet, as a multiple of a consumer's lane pitch (the export
/// uses [kRiserLanePitch] drawing units; the canvas scales the same fraction of
/// its band height). Every node on a floor used to sit on the band centre
/// whatever its service, so the HW branch was drawn ON the CW branch and the
/// vent on the drainage run (their tags landing on the wrong pipe). Supply
/// services rise above the band centre, gravity services drop below it.
double riserServiceLane(ServiceType s) => switch (s) {
      ServiceType.coldWater => 0,
      ServiceType.hotWater => -1,
      ServiceType.fireSprinkler => -1.6,
      ServiceType.fireHydrant => -2.2,
      ServiceType.duct => -2.8,
      ServiceType.drainage => 1,
      ServiceType.vent => 1.6,
      ServiceType.rainwater => 2.2,
      ServiceType.returnAir => 2.8,
      ServiceType.exhaust => 3.4,
    };

/// Fix round 6 (T1) — the largest |[riserServiceLane]|: the outermost lane a
/// consumer must keep inside its floor band.
final double kRiserServiceLaneMax = ServiceType.values
    .map((s) => riserServiceLane(s).abs())
    .reduce((a, b) => a > b ? a : b);

/// The lane pitch (drawing units) the riser EXPORT applies to
/// [riserServiceLane]; the band is 150 units tall, so the outermost lane
/// (3.4 × 14 ≈ 48) stays inside it.
const double kRiserLanePitch = 14;

/// [kRiserLanePitch] as a fraction of the export's 150-unit floor band — the
/// canvas Auto painter multiplies its own band height by this, so both
/// surfaces offset each lane by the same share of a floor.
const double kRiserLaneBandFraction = kRiserLanePitch / 150;

/// Round 14 — each visible node's lane factor ([riserServiceLane] of the ONE
/// service its visible edges carry) for the COMBINED riser sheet: ONE helper
/// for the vector export and the on-canvas Auto painter (golden rule 5), so
/// both separate CW / HW (and drainage / vent) runs identically. A node joined
/// to several services (a fixture fed by CW and HW) stays on the band centre
/// (lane 0). Empty — every node on the centre, byte-identical — for a
/// single-service [focus] or a network drawing only one service.
///
/// Consultant-draft round M — a per-SYSTEM riser sheet passes its own lane
/// table as [laneOf] (and its pipe-less AC unit lane as [acLane]); both null
/// ⇒ the combined sheet's lanes, byte-identical. With a [laneOf] the
/// "fewer than two services" early return covers the SERVICE entries only:
/// the AC-unit entries are always emitted, so a sheet drawing one air
/// service (or none) still keeps its pipe-less units off the band centre.
Map<String, double> riserServiceLanes(Network net,
    {ServiceType? focus,
    double Function(ServiceType)? laneOf,
    double? acLane}) {
  if (focus != null) return const {};
  final lane = laneOf ?? riserServiceLane;
  final services = <String, Set<ServiceType>>{};
  final all = <ServiceType>{};
  for (final e in net.edges) {
    all.add(e.service);
    (services[e.fromId] ??= <ServiceType>{}).add(e.service);
    (services[e.toId] ??= <ServiceType>{}).add(e.service);
  }
  if (all.length < 2 && laneOf == null) return const {};
  return <String, double>{
    if (all.length >= 2)
      for (final entry in services.entries)
        if (entry.value.length == 1 && lane(entry.value.single) != 0)
          entry.key: lane(entry.value.single),
    // Fix round 6 (T6) — a self-contained AC unit (cassette / split wall)
    // has no pipe or duct: it rides the air lane, never the band centre the
    // cold-water run occupies (AC-01 / AC-02 were drawn ON the booster run).
    for (final n in net.nodes)
      if (isSelfContainedAcUnit(n.component) && !services.containsKey(n.id))
        n.id: acLane ?? kRiserSelfContainedAcLane,
  };
}

/// Fix round 6 (T6) — the riser lane of a pipe-less AC unit: the supply-air
/// lane ([riserServiceLane] of [ServiceType.duct]).
final double kRiserSelfContainedAcLane = riserServiceLane(ServiceType.duct);

/// Round 17 (drafting-visual-3-1) — the per-EDGE run-lane offset of the
/// combined riser sheet: for each edge whose horizontal leg would NOT already
/// sit on its own service's lane, the lane-factor delta (its
/// [riserServiceLane] minus its FROM node's lane from [riserServiceLanes]).
/// [riserServiceLanes] only lanes a node that carries ONE service, so on a
/// real floor — a stack junction carrying D + V, a WC carrying CW + D — both
/// endpoints sit on the band centre and a vent run was drawn exactly on top
/// of the drainage run (their tags pointing at one line). Each consumer draws
/// the horizontal leg at `fromY + delta × pitch` with short vertical drops
/// into the multi-service endpoints. ONE helper for the vector export and the
/// on-canvas Auto painter (golden rule 5). Empty — every run on its node's
/// lane, byte-identical — for a single-service [focus] or a one-service
/// network, and for every edge between single-service nodes.
Map<String, double> riserEdgeLaneOffsets(Network net,
    {ServiceType? focus,
    double Function(ServiceType)? laneOf,
    double? acLane}) {
  if (focus != null) return const {};
  final lane = laneOf ?? riserServiceLane;
  final all = {for (final e in net.edges) e.service};
  if (all.length < 2) return const {};
  final nodeLanes =
      riserServiceLanes(net, focus: focus, laneOf: laneOf, acLane: acLane);
  final out = <String, double>{};
  for (final e in net.edges) {
    final delta = lane(e.service) - (nodeLanes[e.fromId] ?? 0);
    if (delta.abs() > 1e-9) out[e.id] = delta;
  }
  return out;
}

// ── Consultant-draft round M — the per-SYSTEM riser schematics ──────────────

/// Consultant-draft round M — the five riser SYSTEMS an issued set draws,
/// one schematic each, on a FIXED drawing-number slot (M-201 .. M-205): a
/// system that is not drawn leaves a number gap, so a number never changes
/// between revisions. [fileCode] names the issued file
/// (`<stem>-m201-CW-riser-sld.pdf`).
enum RiserSystem {
  cleanWater(1, 'CW', {ServiceType.coldWater, ServiceType.hotWater}),
  wasteVent(2, 'DWV', {ServiceType.drainage, ServiceType.vent}),
  rainwater(3, 'RW', {ServiceType.rainwater}),
  fire(4, 'FP', {ServiceType.fireSprinkler, ServiceType.fireHydrant}),
  hvac(5, 'HVAC',
      {ServiceType.duct, ServiceType.returnAir, ServiceType.exhaust});

  const RiserSystem(this.slot, this.fileCode, this.services);

  /// The drawing-number slot: the sheet is `M-20<slot>`.
  final int slot;

  /// The system code in the issued file name.
  final String fileCode;

  /// The services the system's sheet draws. The five sets partition
  /// [ServiceType.values].
  final Set<ServiceType> services;
}

/// The ONE system of a service (total: every service is on exactly one).
RiserSystem riserSystemOf(ServiceType s) =>
    RiserSystem.values.firstWhere((r) => r.services.contains(s));

/// The system whose service set is EXACTLY [services], else null (an
/// engine caller's ad-hoc set keeps the combined sheet's lanes).
RiserSystem? riserSystemOfServices(Set<ServiceType> services) {
  for (final r in RiserSystem.values) {
    if (r.services.length == services.length &&
        r.services.containsAll(services)) {
      return r;
    }
  }
  return null;
}

/// The systems [net] draws, in slot order: a system is present when the
/// network has at least one edge of its services; [RiserSystem.hvac] also
/// when it has a pipe-less self-contained AC unit no edge touches (a
/// building of cassettes with no ducts still issues its units on M-205).
List<RiserSystem> riserSystemsPresent(Network net) {
  final drawn = {for (final e in net.edges) e.service};
  final touched = {
    for (final e in net.edges) ...[e.fromId, e.toId],
  };
  final looseAc = net.nodes.any(
      (n) => isSelfContainedAcUnit(n.component) && !touched.contains(n.id));
  return [
    for (final r in RiserSystem.values)
      if (r.services.any(drawn.contains) ||
          (r == RiserSystem.hvac && looseAc))
        r,
  ];
}

/// The SUB-NETWORK a system sheet is built from — the one filter of round M
/// (never a second drawing path): the edges of [services] in their order,
/// their end nodes in [net]'s node order, and — only when [services] holds
/// [ServiceType.duct] — every self-contained AC unit no edge of the FULL
/// network touches. Returns [net] ITSELF when nothing would be removed (so
/// an already-filtered network is filtered for free); otherwise a new
/// [Network] on new lists — the input lists are never touched.
///
/// An edge-less node that is not a self-contained AC unit is on no system
/// sheet (it is a Review orphan already).
Network riserSystemNetwork(Network net, Set<ServiceType> services) {
  final edges = [
    for (final e in net.edges)
      if (services.contains(e.service)) e,
  ];
  final keep = <String>{
    for (final e in edges) ...[e.fromId, e.toId],
  };
  if (services.contains(ServiceType.duct)) {
    final touched = {
      for (final e in net.edges) ...[e.fromId, e.toId],
    };
    for (final n in net.nodes) {
      if (isSelfContainedAcUnit(n.component) && !touched.contains(n.id)) {
        keep.add(n.id);
      }
    }
  }
  final nodes = [
    for (final n in net.nodes)
      if (keep.contains(n.id)) n,
  ];
  if (edges.length == net.edges.length && nodes.length == net.nodes.length) {
    return net;
  }
  return Network(nodes: nodes, edges: edges);
}

/// The lane of [s] on its SYSTEM's sheet, as a multiple of the lane pitch:
/// a system sheet has the band to itself, so its services sit on a compact
/// table of their own instead of the combined sheet's ten lanes
/// ([riserServiceLane]). A node joined to several services stays on 0.
/// A service outside [system] keeps its combined lane.
double riserSystemLane(RiserSystem system, ServiceType s) =>
    switch ((system, s)) {
      (RiserSystem.cleanWater, ServiceType.coldWater) => 0,
      (RiserSystem.cleanWater, ServiceType.hotWater) => -1,
      (RiserSystem.wasteVent, ServiceType.drainage) => 0,
      (RiserSystem.wasteVent, ServiceType.vent) => -1,
      (RiserSystem.rainwater, ServiceType.rainwater) => 0,
      (RiserSystem.fire, ServiceType.fireSprinkler) => -0.7,
      (RiserSystem.fire, ServiceType.fireHydrant) => 0.7,
      (RiserSystem.hvac, ServiceType.duct) => -1,
      (RiserSystem.hvac, ServiceType.returnAir) => 1,
      (RiserSystem.hvac, ServiceType.exhaust) => 2,
      _ => riserServiceLane(s),
    };

/// The lane of a pipe-less AC unit on the HVAC system sheet: its own lane,
/// outside the supply-air one.
const double kRiserSystemAcLane = -2;

/// Round 30 (regression-feed-line-any-pump-counts) — the WATER-SUPPLY feed
/// equipment the drawing carries: only nodes that are an endpoint of a
/// cold / hot WATER edge count, so a fire pump on the hydrant line, a sump /
/// ejector pump on drainage or a tank on another service never turns the water
/// feed into 'booster pump'. The ONE evidence source for the inspector feed
/// line, the riser export notes and the canvas notes card (Review's
/// `mains-fed` / `upfeed-pump-assumed` infos are per cold-water component, so
/// every surface now tells the same story).
class WaterFeedEquipment {
  const WaterFeedEquipment({
    required this.anyWaterNode,
    required this.hasRoofTank,
    required this.hasGroundTank,
    required this.hasPump,
    required this.hasWaterMeter,
  });

  /// At least one node sits on a cold / hot water edge.
  final bool anyWaterNode;
  final bool hasRoofTank;
  final bool hasGroundTank;

  /// A pump or booster set on the water network.
  final bool hasPump;
  final bool hasWaterMeter;
}

/// [WaterFeedEquipment] for [net] — see that class.
WaterFeedEquipment drawnWaterFeedEquipment(Network net) {
  final ids = <String>{
    for (final e in net.edges)
      if (e.service == ServiceType.coldWater ||
          e.service == ServiceType.hotWater) ...[e.fromId, e.toId],
  };
  var roof = false, ground = false, pump = false, meter = false;
  for (final n in net.nodes) {
    if (!ids.contains(n.id)) continue;
    switch (n.component) {
      case NodeComponent.roofTank:
        roof = true;
      case NodeComponent.groundTank:
        ground = true;
      case NodeComponent.pump || NodeComponent.boosterSet:
        pump = true;
      case NodeComponent.waterMeter:
        meter = true;
      default:
        break;
    }
  }
  return WaterFeedEquipment(
    anyWaterNode: ids.isNotEmpty,
    hasRoofTank: roof,
    hasGroundTank: ground,
    hasPump: pump,
    hasWaterMeter: meter,
  );
}

/// Round 17 (drafting-visual-3-4) — the riser sheet's FEED note, gated on the
/// equipment the network actually carries (the evidence the Round-15
/// GRAVITASI suffix rule uses), never on the feed-strategy SETTING alone: a
/// gravity downfeed hangs from a ROOF TANK, so a downfeed-set project with no
/// roof tank and no pump (the bundled meter-fed sample) is fed direct from the
/// mains, and one with a pump but no roof tank is pumped. Upfeed is unchanged
/// (an undrawn upfeed pump is still sized by the solve). [detailed] adds the
/// '(roof tank)' / '(water meter)' qualifier the KETERANGAN box prints.
// VERIFY drawing-convention wording, not an SNI clause.
String riserFeedNote({
  required bool downfeed,
  required bool hasRoofTank,
  required bool hasPump,
  bool hasWaterMeter = false,
  bool detailed = false,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  // Consultant-draft round G — the note comes from the ONE drawing string
  // table (Indonesian when bilingual, as every note).
  final t = DrawingStrings(language);
  if (!downfeed) {
    return t.note(detailed ? DwgText.feedUpfeedDetailed : DwgText.feedUpfeed);
  }
  if (hasRoofTank) {
    return t.note(
        detailed ? DwgText.feedDownfeedDetailed : DwgText.feedDownfeed);
  }
  if (hasPump) {
    return t
        .note(detailed ? DwgText.feedBoosterDetailed : DwgText.feedBooster);
  }
  return t.note(detailed && hasWaterMeter
      ? DwgText.feedMainsDetailed
      : DwgText.feedMains);
}

/// One grouped entry in a floor's fan-out: a fixture TYPE label and how many of
/// that type the floor distributes (e.g. `WC` × 3). Grouping by type means a
/// whole floor's fixture population fits in a few compact rows, so the riser
/// SHEET can enumerate every fixture with counts instead of truncating at a
/// per-fixture cap (N7). Pure bookkeeping — the count is a real tally, never a
/// fabricated value.
class FanGroup {
  /// The fixture-type stub label (e.g. `WC`, `Lavatory`).
  final String label;

  /// How many fixtures of this type the floor distributes (>= 1).
  final int count;

  const FanGroup(this.label, this.count);
}

/// One floor's branch fan-out for the riser single-line: the fixtures/terminals
/// that floor DISTRIBUTES, exposed two ways over the SAME node set —
///   • [labels] / [overflow] — the legacy per-fixture list capped at `max` (the
///     on-canvas Auto painter still renders this compact preview);
///   • [groups] / [groupOverflow] — the per fixture-TYPE counts the issued riser
///     SHEET renders, capped only at a much higher DISTINCT-TYPE bound so a real
///     floor's whole fixture population is enumerated with no truncation (N7).
/// A node counts as a distributed fixture when its [NodeRole] is `fixture`. Pure
/// bookkeeping over the network (no fabricated value).
class FloorFanOut {
  /// The floor index this fan-out belongs to.
  final int floorIndex;

  /// The shown per-fixture stub labels (length <= max) — the legacy preview.
  final List<String> labels;

  /// How many fixtures were elided past the per-fixture cap (0 when none).
  final int overflow;

  /// Per fixture-TYPE counts in first-appearance order (x-then-id) — the whole
  /// floor with no per-fixture cap loss. Empty only when the floor has no
  /// fixtures.
  final List<FanGroup> groups;

  /// Distinct fixture TYPES elided past the group cap (0 in practice — a real
  /// floor never carries that many distinct types). Surfaced so the cap is
  /// LOGGED, never silently dropped.
  final int groupOverflow;

  const FloorFanOut(
    this.floorIndex,
    this.labels,
    this.overflow, {
    this.groups = const [],
    this.groupOverflow = 0,
  });
}

/// The ONE motor-kW figure every mechanical drawing prints beside a pump /
/// fan (Round 12, printed-parity-2): 2 dp below 1 kW (0.37 / 0.55 — the real
/// IEC frames; 1 dp printed non-existent '0.4' / '0.6' kW frames), 1 dp from
/// 1 kW up (1.1 / 5.5 / 55.0), matching the equipment schedule's figures.
String motorKwText(Power motor) {
  final kw = motor.inKiloWatts;
  return '${kw < 1 ? kw.toStringAsFixed(2) : kw.toStringAsFixed(1)} kW';
}

/// The equipment detail SUFFIX drawn beside an equipment symbol on the
/// single-line — a tank capacity (`237 m3`) or a duty (`5.5 kW`) — or null when
/// no datum genuinely exists (the node then keeps its plain name, no fabricated
/// value). HONEST: a tank's m3 is a direct conversion of the stored
/// [NetNode.tankCapacityLitres]; a duty is shown only for the node's OWN
/// solved [motor] — Round 12 (printed-parity-1): the caller resolves it per
/// node (fire-piped pump → the NFPA 20 frame, the domestic source pump → the
/// booster, each air unit → the system rooted at it), so one system duty is
/// never stamped on every pump / air unit of that kind. Null [motor] ⇒ no
/// duty suffix.
///
/// Pure + Flutter-free (engine types only) so it is unit-testable in isolation
/// and shared by the schematic painter AND the riser single-line EXPORT builder
/// (`mechanical_sld_drawing.dart` `equipmentDetailByNodeId` — B1 parity).
String? equipmentDetail(NetNode node,
    {Power? motor, FlowRate? flow, Head? head}) {
  final c = node.component;
  if (c == null) return null;
  switch (c) {
    case NodeComponent.roofTank:
    case NodeComponent.groundTank:
    case NodeComponent.expansionTank:
      final litres = node.tankCapacityLitres;
      if (litres == null || litres <= 0) return null;
      // Backlog W-7 — the ONE capacity formatter (litres below 1 m3, else
      // m3 to 3 decimals), ASCII 'm3' (the PDF sanitizer would mangle a
      // superscript). Backlog T-2 — an app-sized capacity says so.
      final cap = formatTankCapacity(litres);
      return node.tankCapacityAuto ? '$cap $kAutoMark' : cap;
    case NodeComponent.pump:
    case NodeComponent.boosterSet:
    case NodeComponent.ahu:
    case NodeComponent.fcu:
    case NodeComponent.supplyFan:
    case NodeComponent.exhaustFan:
      if (motor == null || motor.watts <= 0) return null;
      // Fix round 3 (O2, 2026-11-13) — a PUMP prints its duty point beside
      // the motor (`Q 10.8 L/s · H 122.1 m · 18.5 kW`), the SAME solved duty
      // (and the same 1 dp / 2 dp below 1 rounding) the equipment schedule
      // prints under its tag. Absent flow / head ⇒ the motor alone.
      if (flow != null && head != null && flow.cubicMetersPerSecond > 0) {
        String f(double v) => v.toStringAsFixed(v.abs() < 1 ? 2 : 1);
        return 'Q ${f(flow.inLitersPerSecond)} L/s · '
            'H ${formatPumpHead(head.meters)} m · ${motorKwText(motor)}';
      }
      return motorKwText(motor);
    default:
      return null;
  }
}

// ── B2 stack-detail bookkeeping (drainage / vent riser conventions) ──────────
// Pure detections over the DRAWN network for the Diagram Air Kotor treatment:
// the cleanout at a drainage stack base, the vent-to-soil tee, and the
// vent-through-roof (VTR) termination. HONESTY: each returns only what the
// engineer actually drew — a missing cleanout is SURFACED (advisory), never
// fabricated into the drawing.

/// Node ids at the BASE of a drainage stack: the LOWER endpoint of a drainage
/// riser that is not itself the UPPER endpoint of another drainage riser (i.e.
/// the stack's lowest drawn point). Deterministic bookkeeping, no geometry.
Set<String> drainageStackBaseIds(Network net) {
  final lowerIds = <String>{};
  final upperIds = <String>{};
  for (final e in net.edges) {
    if (e.service != ServiceType.drainage || e.kind != EdgeKind.riser) continue;
    final a = net.nodeById(e.fromId);
    final b = net.nodeById(e.toId);
    if (a == null || b == null) continue;
    final lower = a.floorIndex <= b.floorIndex ? a : b;
    final upper = identical(lower, a) ? b : a;
    lowerIds.add(lower.id);
    upperIds.add(upper.id);
  }
  return lowerIds.difference(upperIds);
}

/// Whether stack base [nodeId] is served by a cleanout — the base node itself,
/// or an immediately drainage-connected neighbour, carries
/// [NodeComponent.cleanout] (the conventional rodding point beside the base).
bool _stackBaseHasCleanout(Network net, String nodeId) {
  if (net.nodeById(nodeId)?.component == NodeComponent.cleanout) return true;
  for (final e in net.edgesAt(nodeId)) {
    if (e.service != ServiceType.drainage) continue;
    final otherId = e.fromId == nodeId ? e.toId : e.fromId;
    if (net.nodeById(otherId)?.component == NodeComponent.cleanout) return true;
  }
  return false;
}

/// Drainage stack bases LACKING a cleanout at/beside the base — the advisory
/// feed ('Drainage stack has no cleanout at its base'). Sorted by node id so the
/// issue list is deterministic. Empty when every stack base is served (or there
/// are no drainage risers at all).
List<String> drainageStackBasesLackingCleanout(Network net) {
  final out = [
    for (final id in drainageStackBaseIds(net))
      if (!_stackBaseHasCleanout(net, id)) id,
  ]..sort();
  return out;
}

/// Ids of the CLEANOUT nodes that serve a drainage stack base (the base node
/// itself or a drainage-connected neighbour) — the nodes that carry the `CO`
/// tag on the riser drawing. Only cleanouts the engineer actually drew.
Set<String> cleanoutAtStackBaseIds(Network net) {
  final out = <String>{};
  for (final baseId in drainageStackBaseIds(net)) {
    if (net.nodeById(baseId)?.component == NodeComponent.cleanout) {
      out.add(baseId);
    }
    for (final e in net.edgesAt(baseId)) {
      if (e.service != ServiceType.drainage) continue;
      final otherId = e.fromId == baseId ? e.toId : e.fromId;
      if (net.nodeById(otherId)?.component == NodeComponent.cleanout) {
        out.add(otherId);
      }
    }
  }
  return out;
}

/// Node ids where a VENT riser tees into the soil stack: a vent-riser endpoint
/// that also touches a drainage edge (the drawn vent-to-soil connection).
Set<String> ventSoilTeeNodeIds(Network net) {
  final out = <String>{};
  for (final e in net.edges) {
    if (e.service != ServiceType.vent || e.kind != EdgeKind.riser) continue;
    for (final id in [e.fromId, e.toId]) {
      if (net.edgesAt(id).any((d) => d.service == ServiceType.drainage)) {
        out.add(id);
      }
    }
  }
  return out;
}

/// UPPER endpoints of vent risers that REACH [topFloor] — the vent-through-roof
/// (VTR) terminations. A vent riser stopping short of the top floor is NOT a
/// VTR (never fabricate the roof penetration).
Set<String> ventTopTerminalIds(Network net, {required int topFloor}) {
  final out = <String>{};
  for (final e in net.edges) {
    if (e.service != ServiceType.vent || e.kind != EdgeKind.riser) continue;
    final a = net.nodeById(e.fromId);
    final b = net.nodeById(e.toId);
    if (a == null || b == null) continue;
    final upper = a.floorIndex >= b.floorIndex ? a : b;
    if (upper.floorIndex == topFloor) out.add(upper.id);
  }
  return out;
}

/// Group the demand-bearing FIXTURE/terminal nodes per floor into a capped
/// fan-out — the per-floor branch list under each riser band. A node counts as a
/// distributed fixture when its [NodeRole] is `fixture` (a WC / lavatory /
/// diffuser / drain endpoint), which is what a floor's branch actually serves;
/// plant + plain junctions + inline valves are excluded (they aren't fixtures
/// the floor distributes to).
///
/// [visibleNodeIds] is the focus filter (null ⇒ all services). [labelOf] maps a
/// node to its short stub label (the painter passes its own fixture/component
/// label resolver). Deterministic ordering: by node x then id. Floors with no
/// fixtures are omitted. The legacy [FloorFanOut.labels] keeps at most [max]
/// per-fixture labels (overflow counted); the grouped [FloorFanOut.groups] tally
/// every fixture per TYPE with no truncation, capped only at [groupMax] distinct
/// types (a bound a real floor never reaches — surfaced via `groupOverflow`).
List<FloorFanOut> floorFanOuts(
  Network net, {
  Set<String>? visibleNodeIds,
  required String Function(NetNode) labelOf,
  int max = 4,
  int groupMax = 8,
}) {
  final byFloor = <int, List<NetNode>>{};
  for (final node in net.nodes) {
    if (node.role != NodeRole.fixture) continue;
    if (visibleNodeIds != null && !visibleNodeIds.contains(node.id)) continue;
    (byFloor[node.floorIndex] ??= []).add(node);
  }

  final out = <FloorFanOut>[];
  final floors = byFloor.keys.toList()..sort();
  for (final floor in floors) {
    final nodes = byFloor[floor]!
      ..sort((a, b) {
        final byX = a.x.compareTo(b.x);
        return byX != 0 ? byX : a.id.compareTo(b.id);
      });
    final shown = <String>[];
    for (final n in nodes) {
      if (shown.length >= max) break;
      shown.add(labelOf(n));
    }
    final overflow = nodes.length - shown.length;
    // Group every fixture on the floor by its type label — insertion order (a
    // LinkedHashMap over the x-then-id sorted nodes) keeps the display
    // deterministic and first-appearance ordered.
    final counts = <String, int>{};
    for (final n in nodes) {
      final l = labelOf(n);
      counts[l] = (counts[l] ?? 0) + 1;
    }
    final groups = <FanGroup>[];
    var groupOverflow = 0;
    for (final entry in counts.entries) {
      if (groups.length >= groupMax) {
        groupOverflow++;
        continue;
      }
      groups.add(FanGroup(entry.key, entry.value));
    }
    out.add(FloorFanOut(floor, shown, overflow,
        groups: groups, groupOverflow: groupOverflow));
  }
  return out;
}
