/// Drawing review R1 (2026-11-13) — enlarged DETAIL sheets for dense plan
/// areas: the pure geometry rules both plan exporters share (golden rule 5).
///
/// When a plan sheet, after the normal legal-slot placement and the key-tag
/// fallback, would still stamp "N label bertumpuk", the issued set does what a
/// drafting office does: the dense area is boxed on the plan with a dashed
/// DETAIL boundary + bubble ("DETAIL A - LIHAT M-5nn"), its labels are left to
/// the detail, and a DETAIL sheet draws it again at an enlarged standard scale
/// (1:10 / 1:20 / 1:25 / 1:50) with every label placed by the same rule.
///
/// This library holds the rules only — cluster detection
/// ([planDetailClusterRects]), the scale pick + sheet packing
/// ([planDetailPack]), the detail letters and the
/// format-neutral mark list ([PlanMarks]); the sheets themselves are built in
/// `plan_detail_sheet.dart`. Pure (Flutter-free) and deterministic.
library;

import 'dart:math' as math;

import 'drawing_chrome.dart'
    show LabelBox, helveticaTextWidth, kPlanScaleLadder;
import 'drawing_strings.dart';

/// The enlarged standard scales a detail may plot at, LARGEST drawing first
/// (the pick takes the first that fits).
const List<int> kDetailScaleLadder = [10, 20, 25, 50];

/// Round L fix (2026-11-28) — a detail window holding at most this many
/// annotated elements (a single symbol with its two stubs) is SPARSE: an
/// enlargement of it shows nothing the plan does not, so a cluster-link
/// schedule that produces one ranks behind every schedule that does not
/// ([planSheetDetails]).
const int kPlanDetailSparseElementMax = 3;

/// Round L fix (2026-11-28) — the clear distance (paper mm) a detail
/// boundary keeps from a run drawn PARALLEL to it: closer, the dashed edge
/// and the pipe print as one line.
const double kPlanDetailRunClearMm = 1.5;

/// One detail callout on a plan: its [letter] (`A`, `B`…), the boxed area in
/// SHEET PIXELS (y-down) and the drawing number of the detail sheet that
/// draws it ([sheetRef], e.g. `M-504`).
class PlanDetailCallout {
  final String letter;
  final LabelBox rectPx;
  final String sheetRef;

  /// Drawing review S1 — the cuts this detail shares with the detail(s) it
  /// was split from (a cluster too dense for one sheet): each is drawn on
  /// the detail as a dashed MATCH LINE naming the neighbour.
  final List<PlanDetailMatch> matches;

  /// Drawing backlog I-3 (a) — a KEYED cluster: its detail would not plot at
  /// least twice as large as the plan, so no detail sheet is issued; the
  /// plan keys every element anchored inside [rectPx] instead (numbered key
  /// circles + the PIPE KEY table) and draws no boundary or bubble.
  final bool keyed;

  /// Drawing backlog I-3 (b) — the scale (`1 : n`) this detail was laid out
  /// and checked at; its sheet plots it at exactly this scale beside the
  /// plan's other details. Null ⇒ the sheet's shared scale.
  final int? scale;
  const PlanDetailCallout(
      {required this.letter,
      required this.rectPx,
      required this.sheetRef,
      this.matches = const [],
      this.keyed = false,
      this.scale});

  /// This callout with a new [letter], [sheetRef] and [matches].
  PlanDetailCallout renamed(String letter, String sheetRef,
          {List<PlanDetailMatch>? matches}) =>
      PlanDetailCallout(
          letter: letter,
          rectPx: rectPx,
          sheetRef: sheetRef,
          matches: matches ?? this.matches,
          keyed: keyed,
          scale: scale);

  /// This callout fixed at the scale `1 : [n]`.
  PlanDetailCallout atScale(int n) => PlanDetailCallout(
      letter: letter,
      rectPx: rectPx,
      sheetRef: sheetRef,
      matches: matches,
      keyed: keyed,
      scale: n);

  /// This callout as a keyed cluster (no detail sheet).
  PlanDetailCallout asKeyed() => PlanDetailCallout(
      letter: letter, rectPx: rectPx, sheetRef: '', keyed: true);

  bool containsPx(double x, double y) =>
      x >= rectPx.minX &&
      x <= rectPx.maxX &&
      y >= rectPx.minY &&
      y <= rectPx.maxY;

  /// The bubble caption printed beside the boundary (ASCII; PDF == DXF) in
  /// the default drawing language.
  String get caption => captionIn(kDefaultDrawingLanguage);

  /// Consultant-draft round G — the bubble caption in [language] (one
  /// string-table entry: `DETAIL A - LIHAT M-502` / `DETAIL A - SEE M-502`).
  String captionIn(DrawingLanguage language) => DrawingStrings(language)
      .callout(DwgText.detailSee, {'letter': letter, 'sheet': sheetRef});
}

/// Drawing review S1 — a shared cut between two pieces of a split detail:
/// the segment ([x1], [y1])-([x2], [y2]) in SHEET PIXELS and the neighbour
/// it continues on ([letter] on drawing [sheetRef]).
class PlanDetailMatch {
  final double x1, y1, x2, y2;
  final String letter;
  final String sheetRef;
  const PlanDetailMatch(this.x1, this.y1, this.x2, this.y2,
      {required this.letter, required this.sheetRef});

  /// The match-line caption printed under the detail (ASCII; PDF == DXF) in
  /// the default drawing language.
  String get caption => captionIn(kDefaultDrawingLanguage);

  /// Consultant-draft round G — the match-line caption in [language].
  String captionIn(DrawingLanguage language) => DrawingStrings(language)
      .callout(DwgText.matchLineSee, {'letter': letter, 'sheet': sheetRef});
}

/// Drawing review S1 — split a detail box that is still too dense for its own
/// sheet in two along its LONGER side. The cut falls in the gap between the
/// two middle [anchors] (sorted along that side) inside [r], so no anchor
/// sits on it (each element stays labelled on exactly one piece); with fewer
/// than two distinct anchor coordinates it falls at the middle. Pure.
(LabelBox, LabelBox) planDetailSplitRect(
    LabelBox r, List<({double x, double y})> anchors) {
  final horiz = (r.maxX - r.minX) >= (r.maxY - r.minY);
  final lo = horiz ? r.minX : r.minY, hi = horiz ? r.maxX : r.maxY;
  final vs = <double>{
    for (final a in anchors)
      if (a.x >= r.minX && a.x <= r.maxX && a.y >= r.minY && a.y <= r.maxY)
        horiz ? a.x : a.y
  }.toList()
    ..sort();
  var cut = (lo + hi) / 2;
  if (vs.length >= 2) {
    // The gap between distinct coordinates nearest the middle.
    var best = double.infinity;
    for (var i = 0; i + 1 < vs.length; i++) {
      final c = (vs[i] + vs[i + 1]) / 2;
      final d = (c - (lo + hi) / 2).abs();
      if (d < best) {
        best = d;
        cut = c;
      }
    }
  }
  return horiz
      ? (
          (minX: r.minX, minY: r.minY, maxX: cut, maxY: r.maxY),
          (minX: cut, minY: r.minY, maxX: r.maxX, maxY: r.maxY),
        )
      : (
          (minX: r.minX, minY: r.minY, maxX: r.maxX, maxY: cut),
          (minX: r.minX, minY: cut, maxX: r.maxX, maxY: r.maxY),
        );
}

/// Drawing review S1 — the shared cuts of a set of detail boxes: for each box
/// the segments (sheet px) where it TOUCHES another along a positive length,
/// with that neighbour's index. Boxes that overlap or only meet at a corner
/// share no cut. Pure.
List<List<({double x1, double y1, double x2, double y2, int other})>>
    planDetailSharedCuts(List<LabelBox> rects) {
  const eps = 1e-6;
  final out = [
    for (final _ in rects)
      <({double x1, double y1, double x2, double y2, int other})>[]
  ];
  for (var i = 0; i < rects.length; i++) {
    for (var j = 0; j < rects.length; j++) {
      if (i == j) continue;
      final a = rects[i], b = rects[j];
      // Vertical shared edge (a's right / left on b's left / right).
      for (final x in [a.maxX, a.minX]) {
        if ((x == a.maxX && (b.minX - x).abs() < eps) ||
            (x == a.minX && (b.maxX - x).abs() < eps)) {
          final y0 = math.max(a.minY, b.minY), y1 = math.min(a.maxY, b.maxY);
          if (y1 - y0 > eps) out[i].add((x1: x, y1: y0, x2: x, y2: y1, other: j));
        }
      }
      for (final y in [a.maxY, a.minY]) {
        if ((y == a.maxY && (b.minY - y).abs() < eps) ||
            (y == a.minY && (b.maxY - y).abs() < eps)) {
          final x0 = math.max(a.minX, b.minX), x1 = math.min(a.maxX, b.maxX);
          if (x1 - x0 > eps) out[i].add((x1: x0, y1: y, x2: x1, y2: y, other: j));
        }
      }
    }
  }
  return out;
}

/// A format-neutral mark list. As an INPUT to the annotation layout the
/// positions are sheet pixels and the sizes ([PlanMarkCircle.r],
/// [PlanMarkText.size]) paper millimetres; as an OUTPUT (`PlanAnnotations.
/// marks`) everything is in the exporter's output units.
class PlanMarks {
  final List<PlanMarkLine> lines;
  final List<PlanMarkCircle> circles;
  final List<PlanMarkText> texts;
  const PlanMarks(
      {this.lines = const [], this.circles = const [], this.texts = const []});
  static const empty = PlanMarks();
  bool get isEmpty => lines.isEmpty && circles.isEmpty && texts.isEmpty;
}

class PlanMarkLine {
  final double x1, y1, x2, y2;
  final bool dashed;
  final bool heavy;

  /// Consultant-draft round B — a FINE mark (a run break mark, a detail
  /// bubble's leader) strokes on the annotation pen instead of the
  /// light-mark (connection) pen. Presentation only.
  final bool fine;
  const PlanMarkLine(this.x1, this.y1, this.x2, this.y2,
      {this.dashed = false, this.heavy = false, this.fine = false});
}

/// Fix round 6 part 3 (T4, 2026-11-20) — the ONE run BREAK mark of a detail
/// window: a double slash across the run at its window-edge end ([x], [y]),
/// leaning 45 deg across the run's direction toward ([tx], [ty]), each stroke
/// [lenMm] long and [gapMm] apart along the run. Plain lines, so the PDF and
/// DXF draw the same mark.
List<PlanMarkLine> planBreakMarkLines(double x, double y, double tx, double ty,
    {double lenMm = 3.0, double gapMm = 1.2}) {
  final dx = tx - x, dy = ty - y;
  final l = math.sqrt(dx * dx + dy * dy);
  if (l < 1e-9) return const [];
  final ux = dx / l, uy = dy / l; // along the run, into the window
  // The stroke direction: the run's normal rotated 45 deg.
  final nx = -uy, ny = ux;
  final sx = (nx + ux) / math.sqrt2, sy = (ny + uy) / math.sqrt2;
  final out = <PlanMarkLine>[];
  for (final k in const [1.0, 2.0]) {
    final cx = x + ux * gapMm * k, cy = y + uy * gapMm * k;
    out.add(PlanMarkLine(cx - sx * lenMm / 2, cy - sy * lenMm / 2,
        cx + sx * lenMm / 2, cy + sy * lenMm / 2,
        fine: true));
  }
  return out;
}

/// Fix round 6 part 3 (T4) — the legend note of the break mark (default
/// drawing language; [planBreakMarkNote] for another).
final String kPlanBreakMarkNote = planBreakMarkNote(kDefaultDrawingLanguage);

/// Consultant-draft round G — the break-mark legend note in [language].
String planBreakMarkNote(DrawingLanguage language) =>
    DrawingStrings(language).note(DwgText.noteBreakMark);

class PlanMarkCircle {
  final double cx, cy, r;
  final bool filled;
  const PlanMarkCircle(this.cx, this.cy, this.r, {this.filled = false});
}

/// A text with its baseline START at ([x], [y]).
class PlanMarkText {
  final double x, y, size;
  final String text;
  const PlanMarkText(this.x, this.y, this.size, this.text);
}

/// The detail letter of the [i]-th (0-based) callout of a sheet: A..Z, AA…
String planDetailLetter(int i) {
  const a = 65;
  if (i < 26) return String.fromCharCode(a + i);
  return planDetailLetter(i ~/ 26 - 1) + String.fromCharCode(a + i % 26);
}

/// Room kept around a detail's boxed area inside its frame, paper mm (the
/// labels of the outermost elements sit there).
const double kPlanDetailFramePadMm = 18;

bool _overlap(LabelBox p, LabelBox q) =>
    p.minX < q.maxX - 1e-9 &&
    q.minX < p.maxX - 1e-9 &&
    p.minY < q.maxY - 1e-9 &&
    q.minY < p.maxY - 1e-9;

/// The dense clusters of a plan sheet as boxed areas in sheet pixels.
///
/// [seeds] are the anchors of the annotations that could only be placed
/// overprinting something; [elements] every annotated element anchor on the
/// floor. Seeds closer than 2 × [linkPx] form one cluster (single linkage);
/// each cluster's box spans its seeds plus every element within [linkPx] of
/// one of them (ONE hop, so a long chain of evenly spaced heads is never
/// swallowed whole), grown by [marginPx]. [existing] boxes (an earlier pass)
/// join, and boxes that overlap merge until stable (boxes that only touch —
/// the tiles of [planDetailTiles] — stay apart). Returned sorted top-to-bottom, left-to-right. Pure.
List<LabelBox> planDetailClusterRects({
  required List<({double x, double y})> seeds,
  required List<({double x, double y})> elements,
  required double linkPx,
  required double marginPx,
  List<LabelBox> existing = const [],
  List<({double x, double y})> nodesPx = const [],
  double nodeRadiusPx = 0,
  List<({double x1, double y1, double x2, double y2})> runsPx = const [],
  double runClearPx = 0,
}) {
  final n = seeds.length;
  final parent = List<int>.generate(n, (i) => i);
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  final l2 = 2 * linkPx;
  for (var i = 0; i < n; i++) {
    for (var j = i + 1; j < n; j++) {
      final dx = seeds[i].x - seeds[j].x, dy = seeds[i].y - seeds[j].y;
      if (dx * dx + dy * dy <= l2 * l2) parent[find(i)] = find(j);
    }
  }
  final groups = <int, List<int>>{};
  for (var i = 0; i < n; i++) {
    (groups[find(i)] ??= <int>[]).add(i);
  }
  final rects = <LabelBox>[...existing];
  for (final g in groups.values) {
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    void inc(double x, double y) {
      x0 = math.min(x0, x);
      y0 = math.min(y0, y);
      x1 = math.max(x1, x);
      y1 = math.max(y1, y);
    }

    for (final i in g) {
      inc(seeds[i].x, seeds[i].y);
    }
    for (final e in elements) {
      for (final i in g) {
        final dx = e.x - seeds[i].x, dy = e.y - seeds[i].y;
        if (dx * dx + dy * dy <= linkPx * linkPx) {
          inc(e.x, e.y);
          break;
        }
      }
    }
    rects.add((
      minX: x0 - marginPx,
      minY: y0 - marginPx,
      maxX: x1 + marginPx,
      maxY: y1 + marginPx
    ));
  }
  // Merge overlapping / near boxes to a fixed point.
  // Fix round 6 part 2 (T4) — and grow every box to take in WHOLE any drawn
  // node whose symbol (radius [nodeRadiusPx]) it cuts, so a detail window
  // never ends mid-symbol (M-512 Detail C cut the relay jockey P-04).
  bool growToNodes() {
    var grew = false;
    for (var i = 0; i < rects.length; i++) {
      var b = rects[i];
      for (final p in nodesPx) {
        final inside = p.x >= b.minX &&
            p.x <= b.maxX &&
            p.y >= b.minY &&
            p.y <= b.maxY;
        final cuts = p.x + nodeRadiusPx > b.minX &&
            p.x - nodeRadiusPx < b.maxX &&
            p.y + nodeRadiusPx > b.minY &&
            p.y - nodeRadiusPx < b.maxY;
        final whole = p.x - nodeRadiusPx >= b.minX &&
            p.x + nodeRadiusPx <= b.maxX &&
            p.y - nodeRadiusPx >= b.minY &&
            p.y + nodeRadiusPx <= b.maxY;
        if ((inside || cuts) && !whole) {
          b = (
            minX: math.min(b.minX, p.x - nodeRadiusPx),
            minY: math.min(b.minY, p.y - nodeRadiusPx),
            maxX: math.max(b.maxX, p.x + nodeRadiusPx),
            maxY: math.max(b.maxY, p.y + nodeRadiusPx),
          );
          grew = true;
        }
      }
      rects[i] = b;
    }
    return grew;
  }

  // Round L fix (2026-11-28) — and push a boundary edge OUTWARD off any
  // axis-parallel run ([runsPx]) lying within [runClearPx] of it along a
  // shared span (the run ends up inside the window, [runClearPx] clear), so
  // a dashed edge never rides on a pipe.
  bool growOffRuns() {
    if (runClearPx <= 0) return false;
    var grew = false;
    final tol = 1e-9 * (1 + runClearPx);
    for (var i = 0; i < rects.length; i++) {
      var b = rects[i];
      for (final r in runsPx) {
        if ((r.x1 - r.x2).abs() <= tol) {
          // A vertical run against the left / right edge.
          final lo = math.min(r.y1, r.y2), hi = math.max(r.y1, r.y2);
          if (math.min(hi, b.maxY) - math.max(lo, b.minY) <= tol) continue;
          if ((r.x1 - b.minX).abs() < runClearPx - tol) {
            b = (minX: r.x1 - runClearPx, minY: b.minY, maxX: b.maxX, maxY: b.maxY);
            grew = true;
          }
          if ((r.x1 - b.maxX).abs() < runClearPx - tol) {
            b = (minX: b.minX, minY: b.minY, maxX: r.x1 + runClearPx, maxY: b.maxY);
            grew = true;
          }
        } else if ((r.y1 - r.y2).abs() <= tol) {
          final lo = math.min(r.x1, r.x2), hi = math.max(r.x1, r.x2);
          if (math.min(hi, b.maxX) - math.max(lo, b.minX) <= tol) continue;
          if ((r.y1 - b.minY).abs() < runClearPx - tol) {
            b = (minX: b.minX, minY: r.y1 - runClearPx, maxX: b.maxX, maxY: b.maxY);
            grew = true;
          }
          if ((r.y1 - b.maxY).abs() < runClearPx - tol) {
            b = (minX: b.minX, minY: b.minY, maxX: b.maxX, maxY: r.y1 + runClearPx);
            grew = true;
          }
        }
      }
      rects[i] = b;
    }
    return grew;
  }

  var merged = true;
  while (merged) {
    merged = growToNodes() && nodeRadiusPx > 0;
    if (growOffRuns()) merged = true;
    outer:
    for (var i = 0; i < rects.length; i++) {
      for (var j = i + 1; j < rects.length; j++) {
        if (_overlap(rects[i], rects[j])) {
          final p = rects[i], q = rects[j];
          rects[i] = (
            minX: math.min(p.minX, q.minX),
            minY: math.min(p.minY, q.minY),
            maxX: math.max(p.maxX, q.maxX),
            maxY: math.max(p.maxY, q.maxY),
          );
          rects.removeAt(j);
          merged = true;
          break outer;
        }
      }
    }
  }
  rects.sort((p, q) {
    final d = p.minY.compareTo(q.minY);
    return d != 0 ? d : p.minX.compareTo(q.minX);
  });
  return rects;
}

/// Round L fix (2026-11-28) — CONGRUENT windows: where the drawn nodes in
/// and around two detail boxes are a pure translation of each other (three
/// identical shop units on one floor), both boxes take the union of their
/// shapes under that translation, so identical units are boxed — and so
/// tagged on their detail — identically. [nodes] are the floor's drawn
/// nodes with a descriptor [key] (role / fixture / component); two boxes
/// match under an offset when every node inside either box (carried to the
/// other by the offset) has a same-key node at the carried position, within
/// [tolPx], and each box holds at least two nodes. Boxes that then overlap
/// merge. Returned sorted top-to-bottom, left-to-right. Pure, deterministic.
List<LabelBox> planDetailCongruentRects(
  List<LabelBox> rects, {
  required List<({double x, double y, String key})> nodes,
  double tolPx = 1e-6,
}) {
  if (rects.length < 2 || nodes.isEmpty) return rects;
  final out = [...rects];
  bool has(double x, double y, String key) {
    for (final n in nodes) {
      if (n.key == key && (n.x - x).abs() <= tolPx && (n.y - y).abs() <= tolPx) {
        return true;
      }
    }
    return false;
  }

  List<({double x, double y, String key})> inside(LabelBox b) => [
        for (final n in nodes)
          if (n.x >= b.minX && n.x <= b.maxX && n.y >= b.minY && n.y <= b.maxY)
            n
      ];
  LabelBox shift(LabelBox b, double dx, double dy) => (
        minX: b.minX + dx,
        minY: b.minY + dy,
        maxX: b.maxX + dx,
        maxY: b.maxY + dy
      );
  LabelBox union(LabelBox p, LabelBox q) => (
        minX: math.min(p.minX, q.minX),
        minY: math.min(p.minY, q.minY),
        maxX: math.max(p.maxX, q.maxX),
        maxY: math.max(p.maxY, q.maxY)
      );
  bool same(LabelBox p, LabelBox q) =>
      (p.minX - q.minX).abs() <= tolPx &&
      (p.minY - q.minY).abs() <= tolPx &&
      (p.maxX - q.maxX).abs() <= tolPx &&
      (p.maxY - q.maxY).abs() <= tolPx;
  // The offset carrying box i's surroundings onto box j's, if any: tried
  // from each same-key node pair, smallest offset first (deterministic).
  ({double dx, double dy})? offsetOf(int i, int j) {
    final a = inside(out[i]), b = inside(out[j]);
    if (a.length < 2 || b.length < 2) return null;
    final cands = <({double dx, double dy})>[
      for (final p in a)
        for (final q in b)
          if (p.key == q.key) (dx: q.x - p.x, dy: q.y - p.y),
    ]..sort((p, q) {
        final d = (p.dx * p.dx + p.dy * p.dy)
            .compareTo(q.dx * q.dx + q.dy * q.dy);
        if (d != 0) return d;
        final e = p.dx.compareTo(q.dx);
        return e != 0 ? e : p.dy.compareTo(q.dy);
      });
    for (final t in cands) {
      if (t.dx.abs() <= tolPx && t.dy.abs() <= tolPx) continue;
      // Both boxes' union shape, at i and carried to j.
      final ui = union(out[i], shift(out[j], -t.dx, -t.dy));
      final uj = shift(ui, t.dx, t.dy);
      final ni = inside(ui), nj = inside(uj);
      if (ni.length != nj.length) continue;
      if (ni.every((n) => has(n.x + t.dx, n.y + t.dy, n.key)) &&
          nj.every((n) => has(n.x - t.dx, n.y - t.dy, n.key))) {
        return t;
      }
    }
    return null;
  }

  var changed = true;
  var guard = 0;
  while (changed && guard++ < 64) {
    changed = false;
    for (var i = 0; i < out.length; i++) {
      for (var j = i + 1; j < out.length; j++) {
        final t = offsetOf(i, j);
        if (t == null) continue;
        final ui = union(out[i], shift(out[j], -t.dx, -t.dy));
        final uj = shift(ui, t.dx, t.dy);
        if (!same(ui, out[i]) || !same(uj, out[j])) {
          out[i] = ui;
          out[j] = uj;
          changed = true;
        }
      }
    }
  }
  // Boxes that now overlap merge (as in [planDetailClusterRects]).
  var merged = true;
  while (merged) {
    merged = false;
    outer:
    for (var i = 0; i < out.length; i++) {
      for (var j = i + 1; j < out.length; j++) {
        if (_overlap(out[i], out[j])) {
          out[i] = union(out[i], out[j]);
          out.removeAt(j);
          merged = true;
          break outer;
        }
      }
    }
  }
  out.sort((p, q) {
    final d = p.minY.compareTo(q.minY);
    return d != 0 ? d : p.minX.compareTo(q.minX);
  });
  return out;
}

/// Round L fix 2 (2026-11-28) — one VISIBLE detail window made clean: [b]
/// (sheet px) with its edges moved until no drawn symbol ([nodesPx], a
/// square of half-side [nodeRadiusPx]) is cut by an edge and no
/// axis-parallel run ([runsPx]) lies on or within [runClearPx] inside an
/// edge along a shared span.
///
///   * [outward] — an edge moves OUT: a cut symbol is taken in whole, a
///     riding run ends up [runClearPx] inside the window (the rules of
///     [planDetailClusterRects], applied to one box).
///   * inward — an edge moves IN, past the cut symbol / the riding run (they
///     leave the window), never inside [keep] (the callout's own box, whose
///     elements must stay); a defect that could only be cured by cutting
///     into [keep] is left.
///
/// The cluster rules act on the callout BOX; the window a detail sheet
/// shows is that box plus its label pad, so the sheet applies this to the
/// window itself. Pure, deterministic (fixed point, at most 32 passes).
LabelBox planDetailWindowClear(
  LabelBox b, {
  required List<({double x, double y})> nodesPx,
  required double nodeRadiusPx,
  List<({double x1, double y1, double x2, double y2})> runsPx = const [],
  double runClearPx = 0,
  required bool outward,
  LabelBox? keep,
}) {
  final r = nodeRadiusPx;
  final tol = 1e-9 * (1 + r + runClearPx);
  var minX = b.minX, minY = b.minY, maxX = b.maxX, maxY = b.maxY;
  for (var pass = 0; pass < 32; pass++) {
    var changed = false;
    if (r > 0) {
      for (final p in nodesPx) {
        final hits = p.x + r > minX + tol &&
            p.x - r < maxX - tol &&
            p.y + r > minY + tol &&
            p.y - r < maxY - tol;
        if (!hits) continue;
        final cl = p.x - r < minX - tol, cr = p.x + r > maxX + tol;
        final ct = p.y - r < minY - tol, cb = p.y + r > maxY + tol;
        if (!(cl || cr || ct || cb)) continue;
        if (outward) {
          minX = math.min(minX, p.x - r);
          maxX = math.max(maxX, p.x + r);
          minY = math.min(minY, p.y - r);
          maxY = math.max(maxY, p.y + r);
          changed = true;
          continue;
        }
        // Inward: the crossed edge with the smallest legal move.
        var best = double.infinity;
        var which = -1;
        void offer(int k, double move, bool legal) {
          if (legal && move < best) {
            best = move;
            which = k;
          }
        }

        if (cl) {
          offer(0, p.x + r - minX, keep == null || p.x + r <= keep.minX + tol);
        }
        if (cr) {
          offer(1, maxX - (p.x - r), keep == null || p.x - r >= keep.maxX - tol);
        }
        if (ct) {
          offer(2, p.y + r - minY, keep == null || p.y + r <= keep.minY + tol);
        }
        if (cb) {
          offer(3, maxY - (p.y - r), keep == null || p.y - r >= keep.maxY - tol);
        }
        switch (which) {
          case 0:
            minX = p.x + r;
          case 1:
            maxX = p.x - r;
          case 2:
            minY = p.y + r;
          case 3:
            maxY = p.y - r;
          default:
            continue;
        }
        changed = true;
      }
    }
    if (runClearPx > 0) {
      for (final s in runsPx) {
        if ((s.x1 - s.x2).abs() <= tol) {
          final lo = math.min(s.y1, s.y2), hi = math.max(s.y1, s.y2);
          if (math.min(hi, maxY) - math.max(lo, minY) <= tol) continue;
          final x = s.x1;
          if (x >= minX - tol && x - minX < runClearPx - tol) {
            if (outward) {
              minX = x - runClearPx;
              changed = true;
            } else if (keep == null || x + runClearPx <= keep.minX + tol) {
              minX = x + runClearPx;
              changed = true;
            }
          }
          if (x <= maxX + tol && maxX - x < runClearPx - tol) {
            if (outward) {
              maxX = x + runClearPx;
              changed = true;
            } else if (keep == null || x - runClearPx >= keep.maxX - tol) {
              maxX = x - runClearPx;
              changed = true;
            }
          }
        } else if ((s.y1 - s.y2).abs() <= tol) {
          final lo = math.min(s.x1, s.x2), hi = math.max(s.x1, s.x2);
          if (math.min(hi, maxX) - math.max(lo, minX) <= tol) continue;
          final y = s.y1;
          if (y >= minY - tol && y - minY < runClearPx - tol) {
            if (outward) {
              minY = y - runClearPx;
              changed = true;
            } else if (keep == null || y + runClearPx <= keep.minY + tol) {
              minY = y + runClearPx;
              changed = true;
            }
          }
          if (y <= maxY + tol && maxY - y < runClearPx - tol) {
            if (outward) {
              maxY = y + runClearPx;
              changed = true;
            } else if (keep == null || y - runClearPx >= keep.maxY - tol) {
              maxY = y - runClearPx;
              changed = true;
            }
          }
        }
      }
    }
    if (!changed) break;
  }
  return (minX: minX, minY: minY, maxX: maxX, maxY: maxY);
}

/// The detail sheet's packing: every detail of [sizesM] (real metres) plotted
/// at ONE scale — the largest drawing (first rung of [kDetailScaleLadder],
/// then the coarser plan rungs) at which all their frames (the extent + [pad]
/// all round) pack into [area] (paper mm, y-down) in rows, each frame with
/// [captionMm] below it for the caption + scale bar and [gapMm] between.
/// Rows run top-down, frames left-to-right, each row centred. Pure.
({int n, List<LabelBox> frames}) planDetailPack({
  required List<({double w, double h})> sizesM,
  required LabelBox area,
  double pad = kPlanDetailFramePadMm,
  double gapMm = 8,
  double captionMm = 16,
}) {
  final rungs = [
    ...kDetailScaleLadder,
    // Round N-6 — the legacy ladder: a detail window never plots at the
    // issued plans' local-practice 1 : 150 rung.
    for (final n in kPlanScaleLadder)
      if (n > kDetailScaleLadder.last) n,
  ];
  final aw = area.maxX - area.minX, ah = area.maxY - area.minY;
  List<LabelBox>? pack(int n) {
    final frames = <LabelBox>[];
    final rows = <List<int>>[[]];
    var x = 0.0, y = 0.0, rowH = 0.0;
    final sz = [
      for (final s in sizesM) (w: s.w * 1000 / n + 2 * pad, h: s.h * 1000 / n + 2 * pad)
    ];
    final pos = <(double, double)>[];
    for (var i = 0; i < sz.length; i++) {
      final s = sz[i];
      if (s.w > aw || s.h + captionMm > ah) return null;
      if (x > 0 && x + s.w > aw) {
        y += rowH + captionMm + gapMm;
        x = 0;
        rowH = 0;
        rows.add([]);
      }
      pos.add((x, y));
      rows.last.add(i);
      x += s.w + gapMm;
      rowH = math.max(rowH, s.h);
    }
    if (y + rowH + captionMm > ah) return null;
    for (final row in rows) {
      if (row.isEmpty) continue;
      final last = row.last;
      final rowW = pos[last].$1 + sz[last].w;
      final off = (aw - rowW) / 2;
      for (final i in row) {
        final (px, py) = pos[i];
        frames.add((
          minX: area.minX + off + px,
          minY: area.minY + py,
          maxX: area.minX + off + px + sz[i].w,
          maxY: area.minY + py + sz[i].h,
        ));
      }
    }
    return frames;
  }

  for (final n in rungs) {
    final f = pack(n);
    if (f != null) return (n: n, frames: f);
  }
  final n = rungs.last;
  return (n: n, frames: pack(n) ?? [for (final _ in sizesM) area]);
}

/// Drawing backlog I-3 (b) — the scale a detail of [sizeM] (real metres)
/// plots at ALONE on a detail sheet's [area]: the largest drawing
/// [planDetailPack] finds for it. Pure.
int planDetailAloneScale(({double w, double h}) sizeM, LabelBox area,
        {double captionMm = 16}) =>
    planDetailPack(sizesM: [sizeM], area: area, captionMm: captionMm).n;

/// Drawing backlog I-3 (b) — several details on ONE sheet, each at its OWN
/// scale ([scales], `1 : n`): frames (extent + [pad] all round, [captionMm]
/// below) shelf-packed largest first (by frame area, then index) into
/// [area] in rows, each row centred. Returns the frames in input order, or
/// null when they do not all fit. Pure, deterministic.
List<LabelBox>? planDetailMixedPack({
  required List<({double w, double h})> sizesM,
  required List<int> scales,
  required LabelBox area,
  double pad = kPlanDetailFramePadMm,
  double gapMm = 8,
  double captionMm = 16,
}) {
  final aw = area.maxX - area.minX, ah = area.maxY - area.minY;
  final sz = [
    for (var i = 0; i < sizesM.length; i++)
      (
        w: sizesM[i].w * 1000 / scales[i] + 2 * pad,
        h: sizesM[i].h * 1000 / scales[i] + 2 * pad
      ),
  ];
  final order = [for (var i = 0; i < sz.length; i++) i]..sort((a, b) {
      final d = (sz[b].w * sz[b].h).compareTo(sz[a].w * sz[a].h);
      return d != 0 ? d : a.compareTo(b);
    });
  final rows = <List<int>>[[]];
  final pos = <int, (double, double)>{};
  var x = 0.0, y = 0.0, rowH = 0.0;
  for (final i in order) {
    final s = sz[i];
    if (s.w > aw || s.h + captionMm > ah) return null;
    if (x > 0 && x + s.w > aw) {
      y += rowH + captionMm + gapMm;
      x = 0;
      rowH = 0;
      rows.add([]);
    }
    pos[i] = (x, y);
    rows.last.add(i);
    x += s.w + gapMm;
    rowH = math.max(rowH, s.h);
  }
  if (y + rowH + captionMm > ah) return null;
  final frames = List<LabelBox?>.filled(sz.length, null);
  for (final row in rows) {
    if (row.isEmpty) continue;
    final last = row.last;
    final rowW = pos[last]!.$1 + sz[last].w;
    final off = (aw - rowW) / 2;
    for (final i in row) {
      final (px, py) = pos[i]!;
      frames[i] = (
        minX: area.minX + off + px,
        minY: area.minY + py,
        maxX: area.minX + off + px + sz[i].w,
        maxY: area.minY + py + sz[i].h,
      );
    }
  }
  return [for (final f in frames) f!];
}

/// Drawing backlog I-3 (b) — the detail SHEETS of one plan: details (sizes
/// [sizesM], own scales [scales]) taken largest first (frame area at their
/// own scale, then index) into the first sheet whose [planDetailMixedPack]
/// still fits them, else a new sheet. Sheets are returned in the order of
/// their first (lowest-index) detail, each listing its detail indices
/// ascending. Pure, deterministic.
List<List<int>> planDetailBins({
  required List<({double w, double h})> sizesM,
  required List<int> scales,
  required LabelBox area,
  double captionMm = 16,
}) {
  double areaOf(int i) =>
      (sizesM[i].w * 1000 / scales[i] + 2 * kPlanDetailFramePadMm) *
      (sizesM[i].h * 1000 / scales[i] + 2 * kPlanDetailFramePadMm);
  final order = [for (var i = 0; i < sizesM.length; i++) i]..sort((a, b) {
      final d = areaOf(b).compareTo(areaOf(a));
      return d != 0 ? d : a.compareTo(b);
    });
  final bins = <List<int>>[];
  for (final i in order) {
    var placed = false;
    for (final bin in bins) {
      final cand = [...bin, i]..sort();
      if (planDetailMixedPack(
              sizesM: [for (final j in cand) sizesM[j]],
              scales: [for (final j in cand) scales[j]],
              area: area,
              captionMm: captionMm) !=
          null) {
        bin
          ..add(i)
          ..sort();
        placed = true;
        break;
      }
    }
    if (!placed) bins.add([i]);
  }
  bins.sort((a, b) => a.first.compareTo(b.first));
  return bins;
}

/// The divided scale bar of a detail at `1 : [n]`: a round real length whose
/// bar spans 30..80 paper mm, as a [PlanMarks] whose positions are paper mm
/// (y-down) from ([x0], baseline [y0]) and whose text is [textMm] high.
/// Fix round 3 — the paper length (mm) of [planDetailScaleBar]'s bar at
/// 1 : [n] (its first round length of at least 30 mm).
/// [maxLenMm] caps it: a frame too narrow for the 30 mm bar beside its
/// caption takes the longest round length that fits (never below 8 mm).
double planDetailScaleBarLength(int n, {double? maxLenMm}) =>
    _scaleBarMetres(n, maxLenMm) * 1000 / n;

double _scaleBarMetres(int n, [double? maxLenMm]) {
  const options = [0.1, 0.2, 0.25, 0.5, 1.0, 2.0, 2.5, 5.0, 10.0];
  var pick = options.last;
  for (final o in options) {
    if (o * 1000 / n >= 30) {
      pick = o;
      break;
    }
  }
  if (maxLenMm != null && pick * 1000 / n > maxLenMm) {
    for (final o in options.reversed) {
      final l = o * 1000 / n;
      if (l <= maxLenMm && l >= 8) return o;
    }
  }
  return pick;
}

PlanMarks planDetailScaleBar(
    {required int n, required double x0, required double y0,
    required double textMm, double? maxLenMm}) {
  final m = _scaleBarMetres(n, maxLenMm);
  final len = m * 1000 / n; // paper mm
  const h = 1.5;
  final lines = <PlanMarkLine>[
    PlanMarkLine(x0, y0, x0 + len, y0),
    PlanMarkLine(x0, y0 - h, x0 + len, y0 - h),
    for (var i = 0; i <= 4; i++)
      PlanMarkLine(x0 + len * i / 4, y0, x0 + len * i / 4, y0 - h),
  ];
  String fig(double v) => v >= 1
      ? '${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)} m'
      : '${(v * 1000).round()} mm';
  final ty = y0 + textMm * 1.4;
  // Fix round 6 (T5) — on a short bar the end figure would run into the
  // '0' ('0' + '500 mm' read '0500 mm'): the '0' is dropped when the end
  // label does not clear it by half a text height (the bar's left end is
  // its zero).
  final endX = x0 + len - helveticaTextWidth(fig(m), textMm);
  final zeroClear = endX >= x0 + helveticaTextWidth('0', textMm) + textMm / 2;
  return PlanMarks(lines: lines, texts: [
    if (zeroClear) PlanMarkText(x0, ty, textMm, '0'),
    PlanMarkText(endX, ty, textMm, fig(m)),
  ]);
}

/// Drawing review R1 — a plan sheet plotted at a FIXED paper map instead of
/// the auto-fit: one sheet pixel is one paper millimetre measured from the
/// page's top-left corner (y-down), the SCALE row reads [scaleRow]
/// (`AS SHOWN` on a detail sheet, whose details each carry their own scale)
/// and no sheet-wide scale bar is drawn.
class PlanFixedFit {
  final String? _scaleRow;
  const PlanFixedFit({String? scaleRow}) : _scaleRow = scaleRow;

  /// The SCALE row in the default drawing language.
  String get scaleRow => scaleRowIn(kDefaultDrawingLanguage);

  /// Consultant-draft round G — the SCALE row in [language] (an explicit
  /// row wins).
  String scaleRowIn(DrawingLanguage language) =>
      _scaleRow ?? planDetailScaleRow(language);
}

/// The SCALE row of a detail sheet (each detail states its own scale).
final String kPlanDetailScaleRow = planDetailScaleRow(kDefaultDrawingLanguage);

/// Consultant-draft round G — the detail sheet's SCALE row in [language].
String planDetailScaleRow(DrawingLanguage language) =>
    DrawingStrings(language).header(DwgText.asShown);
