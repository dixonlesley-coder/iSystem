// Round L (stage L-5) — test-only SQUARE LAYOUT geometry for the reference
// buildings.
//
// A reference building specifies TOPOLOGY and each run's developed LENGTH;
// every node position is free. This file is the geometry that turns those
// two into a drawing whose every leg lies on an axis or a 45-degree
// diagonal:
//
//   * [squarePolyline] — the bends of a run between two FIXED points with a
//     given developed length, along a given sequence of directions;
//   * [squareMeet] — the point reached from A (length la, directions dirsA)
//     AND from B (length lb, directions dirsB): a fixture hung from a cold
//     tee and a drain junction, a pump between a tank and a header;
//   * [SqSheet] / [squareSheetDefects] — one sheet's positions + polylines
//     and the checks a square drawing must pass (legs axis / 45, developed
//     length = spec, no same-service overlap / crossing, distinct ports, no
//     leg through another node, no two services drawn on top of each other).
//
// Pure Dart, no network: the layout is proven here BEFORE any fixture file
// is redrawn. Irrational coordinates (a 45-degree leg) are compared with
// tolerances, never bit-exactly.
library;

import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';

/// A plan point in sheet pixels (x east, y south).
typedef Pt = (double, double);

/// The eight directions a square drawing may run in (y grows SOUTH).
enum Dir {
  e(1, 0),
  se(_r, _r),
  s(0, 1),
  sw(-_r, _r),
  w(-1, 0),
  nw(-_r, -_r),
  n(0, -1),
  ne(_r, -_r);

  /// Unit vector.
  final double dx, dy;
  const Dir(this.dx, this.dy);

  bool get isDiagonal => index.isOdd;

  /// The direction [eighths] x 45 degrees clockwise from this one.
  Dir turned(int eighths) => Dir.values[(index + eighths) % 8];
}

const double _r = 0.7071067811865476; // 1 / sqrt(2)

/// The shortest leg a reference layout draws (px): 0.10 m at 0.02 m/px, the
/// Straighten command's own minimum leg (`kStraightenMinLegM`).
const double kSquareMinLegPx = 5;

/// Absolute geometric tolerance (px).
const double _eps = 1e-6;

/// Least-squares solution of the (rows x cols) system a·x = b by the normal
/// equations (Gaussian elimination with partial pivoting); null when the
/// columns are dependent. The caller verifies the residual.
List<double>? _solve(List<List<double>> a, List<double> b) {
  final n = a.first.length;
  final m = List.generate(
      n,
      (i) => [
            for (var j = 0; j < n; j++)
              [for (final row in a) row[i] * row[j]].fold(0.0, (s, v) => s + v),
            [for (var r = 0; r < a.length; r++) a[r][i] * b[r]]
                .fold(0.0, (s, v) => s + v),
          ]);
  for (var c = 0; c < n; c++) {
    var p = c;
    for (var r = c + 1; r < n; r++) {
      if (m[r][c].abs() > m[p][c].abs()) p = r;
    }
    if (m[p][c].abs() < 1e-9) return null;
    final t = m[c];
    m[c] = m[p];
    m[p] = t;
    for (var r = 0; r < n; r++) {
      if (r == c) continue;
      final f = m[r][c] / m[c][c];
      for (var k = c; k <= n; k++) {
        m[r][k] -= f * m[c][k];
      }
    }
  }
  return [for (var i = 0; i < n; i++) m[i][n] / m[i][i]];
}

/// The points reached walking from [p] along [dirs] with leg lengths [legs]
/// (one point per leg; the last is the end).
List<Pt> _walk(Pt p, List<Dir> dirs, List<double> legs) {
  final out = <Pt>[];
  var x = p.$1, y = p.$2;
  for (var i = 0; i < dirs.length; i++) {
    x += dirs[i].dx * legs[i];
    y += dirs[i].dy * legs[i];
    out.add((x, y));
  }
  return out;
}

void _checkTurns(List<Dir> dirs) {
  for (var i = 1; i < dirs.length; i++) {
    final t = (dirs[i].index - dirs[i - 1].index) % 8;
    if (t != 1 && t != 2 && t != 6 && t != 7) {
      throw StateError('legs ${dirs[i - 1].name} -> ${dirs[i].name} do not '
          'turn by 45 or 90 degrees');
    }
  }
}

/// The interior bends of the run from [p] to [q] whose legs run along [dirs]
/// (in order from [p]) and whose developed length is exactly [length] px.
/// One direction: the run is straight (no bend) and must already measure
/// [length]. Two: the one-bend route. Three: a two-bend route — the
/// continuum of lengths between the 45-degree route and the right-angle one,
/// or an overshoot jog above it. Throws a [StateError] when no such route
/// exists (a leg would be shorter than [minLeg], or the length cannot be
/// met).
List<Pt> squarePolyline(Pt p, Pt q, double length, List<Dir> dirs,
    {double minLeg = kSquareMinLegPx}) {
  if (dirs.isEmpty || dirs.length > 3) {
    throw ArgumentError('1 to 3 legs, got ${dirs.length}');
  }
  _checkTurns(dirs);
  final legs = _solve([
    [for (final d in dirs) d.dx],
    [for (final d in dirs) d.dy],
    [for (final _ in dirs) 1.0],
  ], [
    q.$1 - p.$1,
    q.$2 - p.$2,
    length,
  ]);
  if (legs == null) throw StateError('no route $p -> $q along $dirs');
  final pts = _walk(p, dirs, legs);
  final sum = legs.fold(0.0, (s, v) => s + v);
  if ((pts.last.$1 - q.$1).abs() > _eps ||
      (pts.last.$2 - q.$2).abs() > _eps ||
      (sum - length).abs() > _eps) {
    throw StateError('no route $p -> $q of $length px along $dirs '
        '(reaches ${pts.last}, $sum px)');
  }
  for (final l in legs) {
    if (l < minLeg - _eps) {
      throw StateError('route $p -> $q along $dirs has a $l px leg');
    }
  }
  return pts.sublist(0, pts.length - 1);
}

/// The result of [squareMeet]: the meeting point and the two routes' bends
/// (each in order FROM its own start).
class SquareMeet {
  final Pt at;
  final List<Pt> viaA;
  final List<Pt> viaB;
  const SquareMeet(this.at, this.viaA, this.viaB);
}

/// The point X reached from [a] along [dirsA] with developed length [la] AND
/// from [b] along [dirsB] with developed length [lb] — the leg solve that
/// places a fixture hung from a cold tee ([a]) and draining to a junction
/// ([b]). The two direction lists must have four legs in total (two closure
/// equations + two lengths = four unknown leg lengths), or three when one
/// route is straight and the layout happens to close. Throws a [StateError]
/// when the system has no solution with every leg at least [minLeg].
SquareMeet squareMeet(
    Pt a, double la, List<Dir> dirsA, Pt b, double lb, List<Dir> dirsB,
    {double minLeg = kSquareMinLegPx}) {
  _checkTurns(dirsA);
  _checkTurns(dirsB);
  final na = dirsA.length, nb = dirsB.length;
  if (na < 1 || nb < 1 || na + nb > 4) {
    throw ArgumentError('at most four legs in total, got $na + $nb');
  }
  // a + Σ ai·ui = b + Σ bj·vj ; Σ ai = la ; Σ bj = lb.
  final legs = _solve([
    [for (final d in dirsA) d.dx, for (final d in dirsB) -d.dx],
    [for (final d in dirsA) d.dy, for (final d in dirsB) -d.dy],
    [for (final _ in dirsA) 1.0, for (final _ in dirsB) 0.0],
    [for (final _ in dirsA) 0.0, for (final _ in dirsB) 1.0],
  ], [
    b.$1 - a.$1,
    b.$2 - a.$2,
    la,
    lb,
  ]);
  if (legs == null) {
    throw StateError('no meeting point of $a along $dirsA and $b along $dirsB');
  }
  final legsA = legs.sublist(0, na), legsB = legs.sublist(na);
  final pa = _walk(a, dirsA, legsA), pb = _walk(b, dirsB, legsB);
  final sa = legsA.fold(0.0, (s, v) => s + v);
  final sb = legsB.fold(0.0, (s, v) => s + v);
  if ((pa.last.$1 - pb.last.$1).abs() > _eps ||
      (pa.last.$2 - pb.last.$2).abs() > _eps ||
      (sa - la).abs() > _eps ||
      (sb - lb).abs() > _eps) {
    throw StateError('no meeting point of $a ($la px along $dirsA) and '
        '$b ($lb px along $dirsB)');
  }
  for (final l in legs) {
    if (l < minLeg - _eps) {
      throw StateError('meeting $a along $dirsA / $b along $dirsB has a '
          '$l px leg');
    }
  }
  return SquareMeet(pa.last, pa.sublist(0, na - 1), pb.sublist(0, nb - 1));
}

/// One node of a layout sheet. [ceiling] is true when a RUN connects to it
/// at the floor's ceiling (a bare `main`, a sprinkler head, a ceiling-hung
/// heater / fan-coil / terminal) — the level a bare bend takes; false for a
/// fixture or floor-standing plant (the bend rule then levels a bend between
/// two such ends, `bendNodeBetween`).
class SqNode {
  final String id;
  final Pt at;
  final bool ceiling;
  const SqNode(this.id, this.at, {this.ceiling = true});
}

/// One run of a layout sheet: [from] -> [via]... -> [to], developed length
/// [lengthPx] (the SPEC length).
class SqRun {
  final ServiceType service;
  final String from, to;
  final double lengthPx;
  final List<Pt> via;
  const SqRun(this.service, this.from, this.to, this.lengthPx,
      [this.via = const []]);

  String get label => '${service.name} $from-$to';
}

/// One sheet of a layout: every node drawn on it (riser nodes included — a
/// leg may not pass through them) and every RUN on it.
class SqSheet {
  final String name;
  final List<SqNode> nodes;
  final List<SqRun> runs;
  const SqSheet(this.name, this.nodes, this.runs);

  SqNode node(String id) => nodes.firstWhere((n) => n.id == id,
      orElse: () => throw StateError('$name: no node $id'));

  Pt at(String id) => node(id).at;

  /// The run [from] -> [to] of [service] (either orientation).
  SqRun run(ServiceType service, String from, String to) =>
      runs.firstWhere((r) =>
          r.service == service &&
          ((r.from == from && r.to == to) || (r.from == to && r.to == from)));

  /// The polyline of [r]: its two ends and the bends between.
  List<Pt> points(SqRun r) => [at(r.from), ...r.via, at(r.to)];

  /// Developed length of [r] as drawn (px).
  double developed(SqRun r) {
    final p = points(r);
    var s = 0.0;
    for (var i = 1; i < p.length; i++) {
      s += _dist(p[i - 1], p[i]);
    }
    return s;
  }

  /// The runs whose bends the ONE bend rule LEVELS (a pressurised / air run
  /// with a bend and neither end at the ceiling), as `service from-to`.
  List<String> get levelledBendRuns => [
        for (final r in runs)
          if (r.via.isNotEmpty &&
              r.service.regime != FlowRegime.gravity &&
              !node(r.from).ceiling &&
              !node(r.to).ceiling)
            r.label,
      ];

  /// How many runs have 0 / 1 / 2 bends.
  List<int> get bendHistogram {
    final h = [0, 0, 0];
    for (final r in runs) {
      h[r.via.length]++;
    }
    return h;
  }
}

double _dist(Pt a, Pt b) =>
    math.sqrt((a.$1 - b.$1) * (a.$1 - b.$1) + (a.$2 - b.$2) * (a.$2 - b.$2));

bool _same(Pt a, Pt b) =>
    (a.$1 - b.$1).abs() <= _eps && (a.$2 - b.$2).abs() <= _eps;

class _Leg {
  final SqRun run;
  final int index; // leg index within the run
  final Pt a, b;
  _Leg(this.run, this.index, this.a, this.b);
  double get dx => b.$1 - a.$1;
  double get dy => b.$2 - a.$2;
  double get length => _dist(a, b);
}

double _distPointLeg(Pt p, _Leg s) {
  final l2 = s.dx * s.dx + s.dy * s.dy;
  if (l2 == 0) return _dist(p, s.a);
  var t = ((p.$1 - s.a.$1) * s.dx + (p.$2 - s.a.$2) * s.dy) / l2;
  t = t.clamp(0.0, 1.0);
  return _dist(p, (s.a.$1 + t * s.dx, s.a.$2 + t * s.dy));
}

/// True when [s] and [t] lie on one line and share more than a point.
bool _overlap(_Leg s, _Leg t) {
  final ls = s.length, lt = t.length;
  final cross = s.dx * t.dy - s.dy * t.dx;
  if (cross.abs() > 1e-9 * ls * lt) return false;
  final d0 = ((t.a.$1 - s.a.$1) * s.dy - (t.a.$2 - s.a.$2) * s.dx).abs() / ls;
  if (d0 > _eps) return false;
  final p0 = ((t.a.$1 - s.a.$1) * s.dx + (t.a.$2 - s.a.$2) * s.dy) / ls;
  final p1 = ((t.b.$1 - s.a.$1) * s.dx + (t.b.$2 - s.a.$2) * s.dy) / ls;
  final lo = math.max(0.0, math.min(p0, p1));
  final hi = math.min(ls, math.max(p0, p1));
  return hi - lo > _eps;
}

/// The point where non-parallel [s] and [t] meet (within both), else null.
Pt? _meet(_Leg s, _Leg t) {
  final denom = s.dx * t.dy - s.dy * t.dx;
  if (denom.abs() <= 1e-9 * s.length * t.length) return null;
  final wx = t.a.$1 - s.a.$1, wy = t.a.$2 - s.a.$2;
  final ps = (wx * t.dy - wy * t.dx) / denom;
  final pt = (wx * s.dy - wy * s.dx) / denom;
  final es = _eps / s.length, et = _eps / t.length;
  if (ps < -es || ps > 1 + es || pt < -et || pt > 1 + et) return null;
  return (s.a.$1 + ps * s.dx, s.a.$2 + ps * s.dy);
}

/// Every defect of [sheet] as a square drawing (empty = it passes):
///
///   1. every leg lies on an axis or a 45-degree diagonal (1e-9 of its
///      length) and is at least [minLeg] long; a 0 px run with no bend (a
///      PRV splice) is allowed;
///   2. each run's developed length equals its spec length (1e-9 relative);
///   3. each bend turns by 45 or 90 degrees;
///   4. two legs of ONE service meet only at a shared node (their common
///      end) — no collinear overlap, no crossing, no bend on another run;
///   5. distinct ports: at every node the legs of one service leave at
///      least 45 degrees apart;
///   6. no leg passes through a node or a bend that is not its own end (a
///      node drawn exactly on the leg's end — a vent terminal on its stack —
///      is not passed through);
///   7. no two legs of DIFFERENT services are drawn on top of each other
///      (collinear overlap); they may cross.
List<String> squareSheetDefects(SqSheet sheet,
    {double minLeg = kSquareMinLegPx}) {
  final out = <String>[];
  final legs = <_Leg>[];
  final ids = <String>{};
  for (final n in sheet.nodes) {
    if (!ids.add(n.id)) out.add('${sheet.name}: duplicate node ${n.id}');
  }
  for (final r in sheet.runs) {
    final p = sheet.points(r);
    if (r.via.isEmpty && r.lengthPx == 0 && _same(p.first, p.last)) continue;
    final dev = sheet.developed(r);
    if ((dev - r.lengthPx).abs() > 1e-9 * math.max(1.0, r.lengthPx)) {
      out.add('${sheet.name}: ${r.label} is $dev px, spec ${r.lengthPx}');
    }
    for (var i = 1; i < p.length; i++) {
      final leg = _Leg(r, i - 1, p[i - 1], p[i]);
      final ax = leg.dx.abs(), ay = leg.dy.abs(), len = leg.length;
      if (len < minLeg - _eps) {
        out.add('${sheet.name}: ${r.label} leg $i is $len px');
        continue;
      }
      final tol = 1e-9 * len;
      if (!(ax <= tol || ay <= tol || (ax - ay).abs() <= tol)) {
        out.add('${sheet.name}: ${r.label} leg $i is off-square');
      }
      legs.add(leg);
    }
    for (var i = 1; i + 1 < p.length; i++) {
      final ux = p[i].$1 - p[i - 1].$1, uy = p[i].$2 - p[i - 1].$2;
      final vx = p[i + 1].$1 - p[i].$1, vy = p[i + 1].$2 - p[i].$2;
      final cos = (ux * vx + uy * vy) /
          (math.sqrt(ux * ux + uy * uy) * math.sqrt(vx * vx + vy * vy));
      // 90 degrees: cos 0; 45 degrees: cos 0.7071.
      if (!(cos.abs() < 1e-9 || (cos - _r).abs() < 1e-9)) {
        out.add('${sheet.name}: ${r.label} bend $i does not turn 45 / 90');
      }
    }
  }

  // 4 + 7: pairwise legs.
  for (var i = 0; i < legs.length; i++) {
    for (var j = i + 1; j < legs.length; j++) {
      final s = legs[i], t = legs[j];
      final sameService = s.run.service == t.run.service;
      if (_overlap(s, t)) {
        out.add('${sheet.name}: ${s.run.label} and ${t.run.label} '
            '${sameService ? 'overlap' : 'are drawn on top of each other'}');
        continue;
      }
      if (!sameService) continue;
      final x = _meet(s, t);
      if (x == null) continue;
      // Allowed: the common end of both legs (a shared node, or the bend
      // between two consecutive legs of one run).
      final sEnd = _same(x, s.a) || _same(x, s.b);
      final tEnd = _same(x, t.a) || _same(x, t.b);
      if (sEnd && tEnd) continue;
      out.add('${sheet.name}: ${s.run.label} crosses ${t.run.label} at $x');
    }
  }

  // 5: ports. Group the legs leaving each node by service.
  for (final n in sheet.nodes) {
    final leaving = <ServiceType, List<(double, double, String)>>{};
    for (final r in sheet.runs) {
      final p = sheet.points(r);
      if (p.length < 2 || _same(p.first, p.last) && r.via.isEmpty) continue;
      if (r.from == n.id) {
        (leaving[r.service] ??= [])
            .add((p[1].$1 - p[0].$1, p[1].$2 - p[0].$2, r.label));
      }
      if (r.to == n.id) {
        final k = p.length - 1;
        (leaving[r.service] ??= [])
            .add((p[k - 1].$1 - p[k].$1, p[k - 1].$2 - p[k].$2, r.label));
      }
    }
    for (final list in leaving.values) {
      for (var i = 0; i < list.length; i++) {
        for (var j = i + 1; j < list.length; j++) {
          final a = list[i], b = list[j];
          final cos = (a.$1 * b.$1 + a.$2 * b.$2) /
              (math.sqrt(a.$1 * a.$1 + a.$2 * a.$2) *
                  math.sqrt(b.$1 * b.$1 + b.$2 * b.$2));
          if (cos > _r + 1e-9) {
            out.add('${sheet.name}: ${a.$3} and ${b.$3} share a port at '
                '${n.id}');
          }
        }
      }
    }
  }

  // 6: no leg through a foreign node or bend.
  final points = <(Pt, String)>[
    for (final n in sheet.nodes) (n.at, n.id),
    for (final r in sheet.runs)
      for (var i = 0; i < r.via.length; i++)
        (r.via[i], '${r.label} bend ${i + 1}'),
  ];
  for (final leg in legs) {
    for (final (pt, name) in points) {
      if (_same(pt, leg.a) || _same(pt, leg.b)) continue;
      if (_distPointLeg(pt, leg) <= _eps) {
        out.add('${sheet.name}: ${leg.run.label} passes through $name');
      }
    }
  }
  // Two bends (or a bend and a node) on one point.
  for (var i = 0; i < points.length; i++) {
    for (var j = i + 1; j < points.length; j++) {
      final a = points[i], b = points[j];
      final aBend = a.$2.contains(' bend '), bBend = b.$2.contains(' bend ');
      if (!aBend && !bBend) continue; // two nodes may share a point (a stack)
      if (_same(a.$1, b.$1)) {
        out.add('${sheet.name}: ${a.$2} sits on ${b.$2}');
      }
    }
  }
  return out;
}

/// Crossings between legs of DIFFERENT services on [sheet] (allowed, but a
/// layout keeps them few): the count.
int squareSheetCrossings(SqSheet sheet) {
  final legs = <_Leg>[];
  for (final r in sheet.runs) {
    final p = sheet.points(r);
    for (var i = 1; i < p.length; i++) {
      if (_dist(p[i - 1], p[i]) > _eps)
        legs.add(_Leg(r, i - 1, p[i - 1], p[i]));
    }
  }
  var n = 0;
  for (var i = 0; i < legs.length; i++) {
    for (var j = i + 1; j < legs.length; j++) {
      final s = legs[i], t = legs[j];
      if (s.run.service == t.run.service) continue;
      final x = _meet(s, t);
      if (x == null) continue;
      final sEnd = _same(x, s.a) || _same(x, s.b);
      final tEnd = _same(x, t.a) || _same(x, t.b);
      if (sEnd && tEnd) continue; // a shared fixture node
      n++;
    }
  }
  return n;
}
