// Round L (2026-11-28) — STRAIGHTEN RUNS: the pure planner.
//
// A run drawn at an arbitrary angle is re-routed as TWO legs joined at one
// bend, each leg on an axis (0 / 90 degrees) or — where the junction is too
// crowded for that — on a 45-degree diagonal. The planner only PLANS: it
// returns where each bend goes ([StraightenPlan]); the store command mints
// the bend nodes through the one bend rule (`bendNodeBetween`,
// `network/run_chain.dart`). It never moves an existing node, never touches
// a riser, and an axis / 45-degree run is never re-routed.
//
// Everything is decided from GEOMETRY (service index, coordinates): node /
// edge list order and ids never enter, so shuffling or renaming changes no
// bend. Tolerances are relative or sub-pixel, never bit-exact.
// Pure Dart, no Flutter.
library;

import 'dart:math' as math;

import '../network/network.dart';
import '../network/run_chain.dart' show compareRunsGeometrically;
import 'scale_calibration.dart';

/// How a run lies on plan.
enum RunSquareness {
  /// Horizontal or vertical (to 1e-9 of its length).
  axis,

  /// On a 45-degree diagonal (to 1e-9 of its length).
  diagonal45,

  /// Any other angle — what Straighten re-routes.
  offSquare,

  /// Not a plan run with a direction: a riser, a missing end, ends on
  /// different sheets or floors, or a zero plan length (a PRV splice).
  degenerate,
}

/// The shortest leg Straighten will draw, in metres (converted through the
/// sheet's calibration): a run whose shorter offset is below it is so nearly
/// on axis that squaring it would add a stub — it is left as drawn.
const double kStraightenMinLegM = 0.10;

/// The shortest leg on an UNCALIBRATED sheet, in sheet pixels.
const double kStraightenMinLegPx = 4;

/// Relative tolerance of the axis / 45-degree classification.
const double _kSquareRel = 1e-9;

/// Absolute geometric tolerance of the planner's constraints (sheet pixels).
const double _kEps = 1e-6;

/// The minimum leg of a sheet in pixels: [kStraightenMinLegM] through its
/// calibration, else [kStraightenMinLegPx].
double straightenMinLegPx(ScaleCalibration? calibration) {
  if (calibration == null || !(calibration.metersPerPixel > 0)) {
    return kStraightenMinLegPx;
  }
  return kStraightenMinLegM / calibration.metersPerPixel;
}

/// The [RunSquareness] of [e] in [net].
RunSquareness runSquareness(NetEdge e, Network net) {
  if (e.kind != EdgeKind.run) return RunSquareness.degenerate;
  final a = net.nodeById(e.fromId);
  final b = net.nodeById(e.toId);
  if (a == null || b == null) return RunSquareness.degenerate;
  if (a.sheetId != b.sheetId || a.floorIndex != b.floorIndex) {
    return RunSquareness.degenerate;
  }
  final dx = (b.x - a.x).abs();
  final dy = (b.y - a.y).abs();
  final len = math.sqrt(dx * dx + dy * dy);
  if (!(len > 0)) return RunSquareness.degenerate;
  final tol = _kSquareRel * len;
  if (dx <= tol || dy <= tol) return RunSquareness.axis;
  if ((dx - dy).abs() <= tol) return RunSquareness.diagonal45;
  return RunSquareness.offSquare;
}

/// The shorter of a run's two plan offsets (pixels); 0 for a degenerate run.
double _shorterOffset(NetEdge e, Network net) {
  final a = net.nodeById(e.fromId);
  final b = net.nodeById(e.toId);
  if (a == null || b == null) return 0;
  return math.min((b.x - a.x).abs(), (b.y - a.y).abs());
}

/// The ids of the off-square runs of [net] (optionally only those in
/// [within]), in the network's edge order. With [minLegPxOf] a run whose
/// shorter offset is below its sheet's minimum leg — one Straighten leaves
/// as drawn — is excluded, so the list is exactly what the command can act
/// on. Judge-only: nothing is changed.
List<String> offSquareRunIds(
  Network net, {
  Set<String>? within,
  double Function(String sheetId)? minLegPxOf,
}) {
  final out = <String>[];
  for (final e in net.edges) {
    if (within != null && !within.contains(e.id)) continue;
    if (runSquareness(e, net) != RunSquareness.offSquare) continue;
    if (minLegPxOf != null) {
      final sheet = net.nodeById(e.fromId)!.sheetId;
      if (_shorterOffset(e, net) < minLegPxOf(sheet)) continue;
    }
    out.add(e.id);
  }
  return out;
}

/// The one-bend route of a straightened run, named from the run's
/// geometrically FIRST end (the end with the smaller (x, y)) — never from
/// the edge's stored orientation.
enum StraightenRoute {
  /// Horizontal leg from the first end, then vertical.
  horizontalFirst,

  /// Vertical leg from the first end, then horizontal.
  verticalFirst,

  /// 45-degree leg from the first end, then an axis leg.
  diagonalFirst,

  /// Axis leg from the first end, then a 45-degree leg.
  axisFirst,
}

/// One planned bend: run [edgeId] turns at ([bendX], [bendY]).
class StraightenedRun {
  final String edgeId;
  final double bendX;
  final double bendY;
  final StraightenRoute kind;

  /// True when one of the two legs is a 45-degree diagonal (a knee).
  final bool is45;

  /// Plan length added by the bend, in sheet pixels (legs − straight run).
  final double addedPixels;

  const StraightenedRun({
    required this.edgeId,
    required this.bendX,
    required this.bendY,
    required this.kind,
    required this.is45,
    required this.addedPixels,
  });
}

/// Why an off-square run in the scope is left as drawn.
enum StraightenSkip {
  /// Its service is locked / hidden.
  locked,

  /// Its shorter offset is below the sheet's minimum leg.
  tooShallow,

  /// No one-bend route satisfies the hard constraints.
  noClearRoute,

  /// Another run of the same service joins the same two points.
  duplicate,
}

/// The result of [planStraightenRuns].
class StraightenPlan {
  /// The planned bends, ordered by sheet id then geometry (never by id).
  final List<StraightenedRun> runs;

  /// Each off-square run of the scope that is left as drawn, with why.
  final Map<String, StraightenSkip> skipped;

  /// Added plan length per sheet, in that sheet's pixels.
  final Map<String, double> addedPixelsBySheet;

  /// How many planned bends are 45-degree knees.
  final int knee45Count;

  const StraightenPlan({
    this.runs = const [],
    this.skipped = const {},
    this.addedPixelsBySheet = const {},
    this.knee45Count = 0,
  });

  bool get isEmpty => runs.isEmpty;
}

/// A plan segment the planner tests against.
class _Seg {
  final double ax, ay, bx, by;
  final ServiceType service;

  /// The node ids of its two ends (null for a planned bend).
  final String? aId, bId;

  const _Seg(this.ax, this.ay, this.bx, this.by, this.service,
      {this.aId, this.bId});

  double get dx => bx - ax;
  double get dy => by - ay;
  double get length => math.sqrt(dx * dx + dy * dy);
}

/// One candidate route of one run.
class _Candidate {
  final StraightenRoute kind;
  final double kx, ky;
  final bool is45;

  /// Leg at the first end P (P → knee) and at the second end Q (knee → Q).
  final _Seg legP, legQ;

  const _Candidate(this.kind, this.kx, this.ky, this.is45, this.legP,
      this.legQ);
}

class _Point {
  final double x, y;
  final String? id;
  const _Point(this.x, this.y, this.id);
}

bool _coincident(_Point a, _Point b) =>
    (a.x - b.x).abs() <= _kEps && (a.y - b.y).abs() <= _kEps;

double _distPointSeg(double px, double py, _Seg s) {
  final dx = s.dx, dy = s.dy;
  final l2 = dx * dx + dy * dy;
  if (l2 == 0) {
    return math.sqrt((px - s.ax) * (px - s.ax) + (py - s.ay) * (py - s.ay));
  }
  var t = ((px - s.ax) * dx + (py - s.ay) * dy) / l2;
  t = t.clamp(0.0, 1.0);
  final cx = s.ax + t * dx, cy = s.ay + t * dy;
  return math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
}

/// True when [s] and [t] lie on one line and share more than a point.
bool _collinearOverlap(_Seg s, _Seg t) {
  final ls = s.length, lt = t.length;
  if (ls <= _kEps || lt <= _kEps) return false;
  final cross = s.dx * t.dy - s.dy * t.dx;
  if (cross.abs() > 1e-9 * ls * lt) return false;
  // Distance of t's ends from s's line.
  final d0 = ((t.ax - s.ax) * s.dy - (t.ay - s.ay) * s.dx).abs() / ls;
  final d1 = ((t.bx - s.ax) * s.dy - (t.by - s.ay) * s.dx).abs() / ls;
  if (d0 > _kEps || d1 > _kEps) return false;
  // Overlap of the projections on s (in pixels along s).
  final p0 = ((t.ax - s.ax) * s.dx + (t.ay - s.ay) * s.dy) / ls;
  final p1 = ((t.bx - s.ax) * s.dx + (t.by - s.ay) * s.dy) / ls;
  final lo = math.max(0.0, math.min(p0, p1));
  final hi = math.min(ls, math.max(p0, p1));
  return hi - lo > _kEps;
}

/// True when leg [s] crosses the INTERIOR of [t]: at a point strictly
/// inside [t] that is inside [s] or at its KNEE end. [kneeAtA] says which
/// end of [s] is the knee; its other end is an existing node, where meeting
/// another run is not a crossing the bend introduces.
bool _crossesInterior(_Seg s, _Seg t, {required bool kneeAtA}) {
  final ls = s.length, lt = t.length;
  if (ls <= _kEps || lt <= _kEps) return false;
  final denom = s.dx * t.dy - s.dy * t.dx;
  if (denom.abs() <= 1e-9 * ls * lt) return false; // parallel
  final wx = t.ax - s.ax, wy = t.ay - s.ay;
  final ps = (wx * t.dy - wy * t.dx) / denom; // along s, 0..1
  final pt = (wx * s.dy - wy * s.dx) / denom; // along t, 0..1
  final et = _kEps / lt, es = _kEps / ls;
  if (pt <= et || pt >= 1 - et) return false; // not inside t
  final lo = kneeAtA ? -es : es;
  final hi = kneeAtA ? 1 - es : 1 + es;
  return ps >= lo && ps <= hi;
}

/// Cosine of the angle between the directions (ux, uy) and (vx, vy).
double _cos(double ux, double uy, double vx, double vy) {
  final lu = math.sqrt(ux * ux + uy * uy);
  final lv = math.sqrt(vx * vx + vy * vy);
  if (lu == 0 || lv == 0) return 0;
  return (ux * vx + uy * vy) / (lu * lv);
}

const double _kCos45 = 0.7071067811865476;

/// The planner state of one sheet.
class _Sheet {
  final Network net;
  final List<_Seg> fixed = [];
  final List<_Point> points = [];

  /// Same-service fixed segments leaving each node: node id -> directions.
  final Map<String, List<_Seg>> atNode = {};

  _Sheet(this.net);

  void addSeg(_Seg s) {
    fixed.add(s);
    if (s.aId != null) (atNode[s.aId!] ??= []).add(s);
    if (s.bId != null) (atNode[s.bId!] ??= []).add(s);
  }

  /// Direction of [s] leaving node [id].
  (double, double) _dirFrom(_Seg s, String id) =>
      s.aId == id ? (s.dx, s.dy) : (-s.dx, -s.dy);

  /// True when the leg leaving node [id] in (ux, uy) is at least 45 degrees
  /// from every fixed same-service run at that node.
  bool endClear(String id, ServiceType svc, double ux, double uy) {
    for (final s in atNode[id] ?? const <_Seg>[]) {
      if (s.service != svc) continue;
      final (vx, vy) = _dirFrom(s, id);
      if (_cos(ux, uy, vx, vy) > _kCos45 + 1e-9) return false;
    }
    return true;
  }

  /// True when the leg leaving node [id] in (ux, uy) is square (a multiple
  /// of 90 degrees) to every fixed same-service run there — the tee look.
  bool teeLook(String id, ServiceType svc, double ux, double uy) {
    for (final s in atNode[id] ?? const <_Seg>[]) {
      if (s.service != svc) continue;
      final (vx, vy) = _dirFrom(s, id);
      final c = _cos(ux, uy, vx, vy).abs();
      if (c > 1e-9 && (1 - c) > 1e-9) return false;
    }
    return true;
  }
}

List<_Candidate> _candidates(
  _Point p,
  _Point q,
  ServiceType svc, {
  required bool allow45,
  required double minLegPx,
}) {
  final dx = q.x - p.x, dy = q.y - p.y;
  final ax = dx.abs(), ay = dy.abs();
  final sx = dx.sign, sy = dy.sign;
  _Candidate mk(StraightenRoute kind, double kx, double ky, bool is45) =>
      _Candidate(
        kind,
        kx,
        ky,
        is45,
        _Seg(p.x, p.y, kx, ky, svc, aId: p.id),
        _Seg(kx, ky, q.x, q.y, svc, bId: q.id),
      );
  final out = <_Candidate>[
    mk(StraightenRoute.horizontalFirst, q.x, p.y, false),
    mk(StraightenRoute.verticalFirst, p.x, q.y, false),
  ];
  // A knee's axis leg is |ax − ay| long: not drawn below the minimum leg.
  if (allow45 && (ax - ay).abs() >= minLegPx) {
    final m = math.min(ax, ay);
    if (ax > ay) {
      out.add(mk(StraightenRoute.diagonalFirst, p.x + sx * m, q.y, true));
      out.add(mk(StraightenRoute.axisFirst, q.x - sx * m, p.y, true));
    } else {
      out.add(mk(StraightenRoute.diagonalFirst, q.x, p.y + sy * m, true));
      out.add(mk(StraightenRoute.axisFirst, p.x, q.y - sy * m, true));
    }
  }
  return out;
}

/// Plan the one-bend re-route of every off-square run in [edgeIds].
///
/// Per sheet:
///   1. Candidates are the off-square runs of [edgeIds] ([runSquareness]).
///      A run of a [lockedServices] service is skipped `locked`; one whose
///      shorter offset is below the sheet's minimum leg ([minLegPxOf],
///      default [kStraightenMinLegPx]) `tooShallow`; two runs of one service
///      on the same two points are both skipped `duplicate`.
///   2. Each run has up to four routes: horizontal-then-vertical,
///      vertical-then-horizontal and (with [allow45]) 45-then-axis and
///      axis-then-45.
///   3. HARD constraints, against every other run on the sheet as it stands
///      (already-planned runs as their two legs): at each end the leg is at
///      least 45 degrees from every other run of the same service there; no
///      collinear overlap with a same-service run; no leg passes through (or
///      bends on) another node or an earlier bend; no crossing of the
///      interior of a same-service run.
///   4. SOFT score, lexicographic: no 45-degree leg; fewer other-service
///      overlaps; fewer other-service crossings; the tee look (square to the
///      runs already there) at the higher-degree end; the longer leg at that
///      end; then the fixed route order.
///   5. Order: the run with the fewest feasible routes first (re-counted
///      after every placement); ties by the geometric key only
///      ([compareRunsGeometrically]). A run with no feasible route is
///      skipped `noClearRoute` and stays an obstacle as drawn.
///
/// Guarantees (pinned by test): invariant under node / edge shuffle and id
/// renaming; identical typical floors get identical bends; idempotent
/// (planning a straightened network plans nothing); no existing node moves.
StraightenPlan planStraightenRuns(
  Network net, {
  required Set<String> edgeIds,
  bool allow45 = true,
  Set<ServiceType> lockedServices = const {},
  double Function(String sheetId)? minLegPxOf,
}) {
  final skipped = <String, StraightenSkip>{};
  // (Sheet, floor) -> the runs to plan. Round L fix (2026-11-28): a sheet
  // may hold the nodes of several floors (a floor duplicated onto a shared
  // sheet, older files); runs of ANOTHER floor are not on this floor's
  // plan, so they neither block a route nor count as crossings.
  final toPlan = <(String, int), List<NetEdge>>{};
  final planning = <String>{};
  for (final e in net.edges) {
    if (!edgeIds.contains(e.id)) continue;
    if (runSquareness(e, net) != RunSquareness.offSquare) continue;
    if (lockedServices.contains(e.service)) {
      skipped[e.id] = StraightenSkip.locked;
      continue;
    }
    final from = net.nodeById(e.fromId)!;
    final sheet = from.sheetId;
    final minLeg = minLegPxOf?.call(sheet) ?? kStraightenMinLegPx;
    if (_shorterOffset(e, net) < minLeg) {
      skipped[e.id] = StraightenSkip.tooShallow;
      continue;
    }
    (toPlan[(sheet, from.floorIndex)] ??= []).add(e);
  }
  // Duplicates: equal geometric key among a sheet's candidates.
  for (final list in toPlan.values) {
    list.sort((a, b) => compareRunsGeometrically(a, b, net));
    final dup = <String>{};
    for (var i = 1; i < list.length; i++) {
      if (compareRunsGeometrically(list[i - 1], list[i], net) == 0) {
        dup
          ..add(list[i - 1].id)
          ..add(list[i].id);
      }
    }
    for (final id in dup) {
      skipped[id] = StraightenSkip.duplicate;
    }
    list.removeWhere((e) => dup.contains(e.id));
    planning.addAll(list.map((e) => e.id));
  }
  toPlan.removeWhere((_, list) => list.isEmpty);
  if (toPlan.isEmpty) return StraightenPlan(skipped: skipped);

  // Same-service degree of every node (risers included) — a constant.
  final degree = <String, Map<ServiceType, int>>{};
  for (final e in net.edges) {
    for (final id in [e.fromId, e.toId]) {
      final m = degree[id] ??= {};
      m[e.service] = (m[e.service] ?? 0) + 1;
    }
  }

  final runs = <StraightenedRun>[];
  final added = <String, double>{};
  var knees = 0;

  final groups = toPlan.keys.toList()
    ..sort((p, q) {
      final c = p.$1.compareTo(q.$1);
      return c != 0 ? c : p.$2.compareTo(q.$2);
    });
  for (final group in groups) {
    final (sheetId, floor) = group;
    final state = _Sheet(net);
    for (final n in net.nodes) {
      if (n.sheetId == sheetId && n.floorIndex == floor) {
        state.points.add(_Point(n.x, n.y, n.id));
      }
    }
    for (final e in net.edges) {
      if (e.kind != EdgeKind.run || planning.contains(e.id)) continue;
      final a = net.nodeById(e.fromId);
      final b = net.nodeById(e.toId);
      if (a == null || b == null) continue;
      if (a.sheetId != sheetId || b.sheetId != sheetId) continue;
      if (a.floorIndex != floor || b.floorIndex != floor) continue;
      state.addSeg(_Seg(a.x, a.y, b.x, b.y, e.service, aId: a.id, bId: b.id));
    }
    final minLeg = minLegPxOf?.call(sheetId) ?? kStraightenMinLegPx;

    // The run's ends in geometric order (P first).
    (_Point, _Point) endsOf(NetEdge e) {
      final a = net.nodeById(e.fromId)!;
      final b = net.nodeById(e.toId)!;
      final swap = a.x > b.x || (a.x == b.x && a.y > b.y);
      final p = swap ? b : a;
      final q = swap ? a : b;
      return (_Point(p.x, p.y, p.id), _Point(q.x, q.y, q.id));
    }

    bool feasible(_Candidate c, _Point p, _Point q, ServiceType svc) {
      if (!state.endClear(p.id!, svc, c.legP.dx, c.legP.dy)) return false;
      if (!state.endClear(q.id!, svc, -c.legQ.dx, -c.legQ.dy)) return false;
      for (final pt in state.points) {
        if (pt.id != null && (pt.id == p.id || pt.id == q.id)) continue;
        // A node drawn exactly ON one of the run's ends (a return grille
        // under a diffuser) is not something a leg passes through.
        if (_coincident(pt, p) || _coincident(pt, q)) continue;
        if (_distPointSeg(pt.x, pt.y, c.legP) <= _kEps) return false;
        if (_distPointSeg(pt.x, pt.y, c.legQ) <= _kEps) return false;
      }
      for (final s in state.fixed) {
        if (s.service != svc) continue;
        if (_collinearOverlap(c.legP, s) || _collinearOverlap(c.legQ, s)) {
          return false;
        }
        if (_crossesInterior(c.legP, s, kneeAtA: false) ||
            _crossesInterior(c.legQ, s, kneeAtA: true)) {
          return false;
        }
      }
      return true;
    }

    // The soft score of a feasible candidate (smaller is better).
    List<double> score(_Candidate c, _Point p, _Point q, ServiceType svc) {
      var overlaps = 0, crossings = 0;
      for (final s in state.fixed) {
        if (s.service == svc) continue;
        if (_collinearOverlap(c.legP, s)) overlaps++;
        if (_collinearOverlap(c.legQ, s)) overlaps++;
        if (_crossesInterior(c.legP, s, kneeAtA: false)) crossings++;
        if (_crossesInterior(c.legQ, s, kneeAtA: true)) crossings++;
      }
      final dp = degree[p.id!]?[svc] ?? 0;
      final dq = degree[q.id!]?[svc] ?? 0;
      // The higher-degree end (P on a tie: the geometrically first end).
      final atP = dp >= dq;
      final tee = atP
          ? state.teeLook(p.id!, svc, c.legP.dx, c.legP.dy)
          : state.teeLook(q.id!, svc, -c.legQ.dx, -c.legQ.dy);
      final legLen = atP ? c.legP.length : c.legQ.length;
      return [
        c.is45 ? 1 : 0,
        overlaps.toDouble(),
        crossings.toDouble(),
        tee ? 0 : 1,
        -legLen,
        c.kind.index.toDouble(),
      ];
    }

    int cmpScore(List<double> a, List<double> b) {
      for (var i = 0; i < a.length; i++) {
        if (a[i] < b[i]) return -1;
        if (a[i] > b[i]) return 1;
      }
      return 0;
    }

    final remaining = [...toPlan[group]!]; // sorted geometrically
    while (remaining.isNotEmpty) {
      // The most constrained run: fewest feasible routes; the list is in
      // geometric order, so the first minimum is the geometric tie-break.
      NetEdge? pick;
      List<_Candidate> pickOk = const [];
      for (final e in remaining) {
        final (p, q) = endsOf(e);
        final ok = [
          for (final c in _candidates(p, q, e.service,
              allow45: allow45, minLegPx: minLeg))
            if (feasible(c, p, q, e.service)) c,
        ];
        if (pick == null || ok.length < pickOk.length) {
          pick = e;
          pickOk = ok;
          if (ok.isEmpty) break;
        }
      }
      final e = pick!;
      remaining.remove(e);
      final (p, q) = endsOf(e);
      if (pickOk.isEmpty) {
        skipped[e.id] = StraightenSkip.noClearRoute;
        state.addSeg(_Seg(p.x, p.y, q.x, q.y, e.service, aId: p.id, bId: q.id));
        continue;
      }
      var best = pickOk.first;
      var bestScore = score(best, p, q, e.service);
      for (final c in pickOk.skip(1)) {
        final s = score(c, p, q, e.service);
        if (cmpScore(s, bestScore) < 0) {
          best = c;
          bestScore = s;
        }
      }
      state
        ..addSeg(best.legP)
        ..addSeg(best.legQ);
      state.points.add(_Point(best.kx, best.ky, null));
      final straight =
          math.sqrt((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y));
      final extra = best.legP.length + best.legQ.length - straight;
      runs.add(StraightenedRun(
        edgeId: e.id,
        bendX: best.kx,
        bendY: best.ky,
        kind: best.kind,
        is45: best.is45,
        addedPixels: extra,
      ));
      added[sheetId] = (added[sheetId] ?? 0) + extra;
      if (best.is45) knees++;
    }
  }
  return StraightenPlan(
    runs: runs,
    skipped: skipped,
    addedPixelsBySheet: added,
    knee45Count: knees,
  );
}

/// True when a one-bend route of run [e] turning at ([bendX], [bendY])
/// satisfies the planner's HARD constraints against [net] as it stands
/// (every other run on the sheet fixed as drawn). Used by the Flip-elbow
/// command: [ignoreNodeIds] are the bend node(s) being replaced and
/// [ignoreEdgeIds] the legs being replaced, [fromId] / [toId] the pipe's
/// two ends.
bool straightenRouteIsClear(
  Network net, {
  required String fromId,
  required String toId,
  required ServiceType service,
  required double bendX,
  required double bendY,
  Set<String> ignoreNodeIds = const {},
  Set<String> ignoreEdgeIds = const {},
}) {
  final a = net.nodeById(fromId);
  final b = net.nodeById(toId);
  if (a == null || b == null) return false;
  final state = _Sheet(net);
  for (final n in net.nodes) {
    if (n.sheetId != a.sheetId || ignoreNodeIds.contains(n.id)) continue;
    if (n.floorIndex != a.floorIndex) continue; // another floor's plan
    if (n.id == fromId || n.id == toId) continue;
    state.points.add(_Point(n.x, n.y, n.id));
  }
  for (final e in net.edges) {
    if (e.kind != EdgeKind.run || ignoreEdgeIds.contains(e.id)) continue;
    final p = net.nodeById(e.fromId);
    final q = net.nodeById(e.toId);
    if (p == null || q == null) continue;
    if (p.sheetId != a.sheetId || q.sheetId != a.sheetId) continue;
    if (p.floorIndex != a.floorIndex || q.floorIndex != a.floorIndex) continue;
    state.addSeg(_Seg(p.x, p.y, q.x, q.y, e.service, aId: p.id, bId: q.id));
  }
  final legP = _Seg(a.x, a.y, bendX, bendY, service, aId: a.id);
  final legQ = _Seg(bendX, bendY, b.x, b.y, service, bId: b.id);
  if (legP.length <= _kEps || legQ.length <= _kEps) return false;
  if (!state.endClear(a.id, service, legP.dx, legP.dy)) return false;
  if (!state.endClear(b.id, service, -legQ.dx, -legQ.dy)) return false;
  final pa = _Point(a.x, a.y, a.id), pb = _Point(b.x, b.y, b.id);
  for (final pt in state.points) {
    if (_coincident(pt, pa) || _coincident(pt, pb)) continue;
    if (_distPointSeg(pt.x, pt.y, legP) <= _kEps) return false;
    if (_distPointSeg(pt.x, pt.y, legQ) <= _kEps) return false;
  }
  for (final s in state.fixed) {
    if (s.service != service) continue;
    if (_collinearOverlap(legP, s) || _collinearOverlap(legQ, s)) return false;
    if (_crossesInterior(legP, s, kneeAtA: false) ||
        _crossesInterior(legQ, s, kneeAtA: true)) {
      return false;
    }
  }
  return true;
}
