/// Drawing review R1 (2026-11-13) — the DETAIL sheet of a plan: every detail
/// callout of one plan sheet drawn again at an enlarged standard scale, ONE
/// geometry for the PDF and the DXF (golden rule 5).
///
/// The sheet is laid out in PAPER millimetres: each detail gets a viewport
/// ([planDetailPack]: one scale per sheet, frames packed in rows), a frame, its
/// caption (`DETAIL A` + `SKALA 1 : 20`) and a divided scale bar. The floor's
/// elements inside each detail are re-plotted into a synthetic network whose
/// "pixels" ARE paper millimetres (a run crossing the frame is cut at it), and
/// that network goes through the SAME plan exporters ([planToPdf] /
/// [networkToDxf]) at a fixed 1-px-per-paper-mm map ([PlanFixedFit]) — so the
/// symbols, the line styles, the label placement rule (legal slot or key tag +
/// PIPE KEY table) and the overlap honesty are the plan's own. Labels keep the
/// REAL lengths (the caller's §10 map, re-keyed), never a length measured on
/// the enlarged drawing. Pure.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../geometry/dxf_drawing.dart';
import '../network/network.dart';
import '../sizing/network_sizing.dart';
import '../units.dart';
import 'drawing_chrome.dart';
import 'dxf_export.dart';
import 'plan_annotation_layout.dart'
    show
        kPlanGlyphClearMm,
        kPlanLabelTextMm,
        kPlanPaperMmPerPt,
        PlanGridWindow,
        planGridBubbleRadiusMm,
        planGridWindowAxes,
        planSettingOutNote;
import 'plan_detail.dart';
import 'plan_pdf_export.dart';
import 'plan_symbols.dart'
    show ReferenceGrid, fixturePlanCode, kFixturePlanCodeNames;
import 'symbol_library.dart' show fixtureSymbolOf;

/// One detail as plotted on its sheet.
class PlanDetailPlot {
  final PlanDetailCallout callout;
  final int scaleDenominator;

  /// The frame (paper mm, y-down from the page top-left).
  final LabelBox frameMm;

  /// The area of the plan the frame shows (sheet px).
  final LabelBox clipPx;
  const PlanDetailPlot(
      this.callout, this.scaleDenominator, this.frameMm, this.clipPx);
}

/// The detail sheet's synthetic plot: the re-plotted network + the re-keyed
/// maps the plan exporters read, the frames / captions / scale bars as marks,
/// and the area outside the frames as occupied (labels stay in their detail).
class PlanDetailSheetPlot {
  final List<PlanDetailPlot> details;
  final Network net;
  final Map<String, EdgeSizing> sizing;
  final Map<String, Length> edgeLengths;
  final Map<String, String> edgeTags;
  final Map<String, String> edgeElevationLabels;
  final Set<String> hiddenNodeIds;

  /// Elements drawn for context whose anchor lies OUTSIDE their callout's
  /// box: labelled on the plan, so left unlabelled here (the complement of
  /// the plan's suppression — every element is labelled exactly once).
  final Set<String> unlabelledIds;

  /// Fix round 6 part 4 (Obs 9 / T7) — the nodes / runs a window coarser
  /// than 1:10 shows in its margin (outside its callout box, owned by no
  /// other detail): OPTIONAL tags, placed after every required one and only
  /// where they find a legal spot; one that does not stays plan context
  /// (never keyed, never counted in the overlap stamp, never a new sheet).
  final Set<String> optionalLabelIds;

  /// Fix round 6 part 3 (T4) — how many run break marks the windows draw.
  final int breakMarks;

  /// Fix round 6 part 3 (Obs 11) — the detail windows (paper mm): no block of
  /// the sheet's one key table is placed inside one.
  List<LabelBox> get keyTableAvoidPx => [for (final d in details) d.frameMm];
  final PlanMarks marks;
  final List<LabelBox> occupiedMm;

  /// Consultant-draft round H — the plan's VECTOR background clipped to each
  /// detail window and mapped into the sheet's paper millimetres (a synthetic
  /// underlay whose sheet pixel is one paper mm), printed beneath the
  /// details in BOTH the PDF and the DXF; null without a vector background.
  final VectorPlanUnderlay? background;

  /// Round K-5 — one window per detail (in [details] order): the plan grid's
  /// axes that cross it, in the sheet's paper millimetres and in the source
  /// sheet's pixels, with the source position of every node it draws. Empty
  /// when the plan has no grid.
  final List<PlanGridWindow> gridWindows;
  const PlanDetailSheetPlot({
    required this.details,
    required this.net,
    required this.sizing,
    required this.edgeLengths,
    required this.edgeTags,
    required this.edgeElevationLabels,
    required this.hiddenNodeIds,
    required this.unlabelledIds,
    this.optionalLabelIds = const {},
    this.breakMarks = 0,
    required this.marks,
    required this.occupiedMm,
    this.background,
    this.gridWindows = const [],
  });
}

/// Consultant-draft round H — the chord segments (sheet pixels, y-down) a
/// vector [underlay] draws: polyline segments, and circles / arcs as
/// [kDetailBackgroundArcSteps]-step chords per full turn.
List<(double, double, double, double)> planUnderlaySegmentsPx(
    VectorPlanUnderlay underlay) {
  final out = <(double, double, double, double)>[];
  void seg(double ax, double ay, double bx, double by) {
    final (x1, y1) = underlay.toSheetPx(ax, ay);
    final (x2, y2) = underlay.toSheetPx(bx, by);
    out.add((x1, y1, x2, y2));
  }

  final d = underlay.drawing;
  for (final pl in d.polylines) {
    for (var i = 1; i < pl.points.length; i++) {
      seg(pl.points[i - 1].x, pl.points[i - 1].y, pl.points[i].x,
          pl.points[i].y);
    }
    if (pl.closed && pl.points.length > 2) {
      seg(pl.points.last.x, pl.points.last.y, pl.points.first.x,
          pl.points.first.y);
    }
  }
  void arc(DxfPoint c, double r, double a0, double a1) {
    var sweep = a1 - a0;
    while (sweep <= 0) {
      sweep += 2 * math.pi;
    }
    final n = math.max(2, (kDetailBackgroundArcSteps * sweep / (2 * math.pi))
        .ceil());
    for (var i = 0; i < n; i++) {
      final t0 = a0 + sweep * i / n, t1 = a0 + sweep * (i + 1) / n;
      seg(c.x + r * math.cos(t0), c.y + r * math.sin(t0),
          c.x + r * math.cos(t1), c.y + r * math.sin(t1));
    }
  }

  for (final c in d.circles) {
    arc(c.center, c.radius, 0, 2 * math.pi);
  }
  for (final a in d.arcs) {
    arc(a.center, a.radius, a.startDeg * math.pi / 180,
        a.endDeg * math.pi / 180);
  }
  return out;
}

/// Round H — chords per full turn when a background circle / arc is clipped
/// into a detail window.
const int kDetailBackgroundArcSteps = 48;

/// Clip segment a→b to [r] (Liang–Barsky); null when it misses.
(double, double, double, double)? _clip(
    double ax, double ay, double bx, double by, LabelBox r) {
  var t0 = 0.0, t1 = 1.0;
  final dx = bx - ax, dy = by - ay;
  for (final (p, q) in [
    (-dx, ax - r.minX),
    (dx, r.maxX - ax),
    (-dy, ay - r.minY),
    (dy, r.maxY - ay),
  ]) {
    if (p == 0) {
      if (q < 0) return null;
      continue;
    }
    final t = q / p;
    if (p < 0) {
      if (t > t1) return null;
      if (t > t0) t0 = t;
    } else {
      if (t < t0) return null;
      if (t < t1) t1 = t;
    }
  }
  return (ax + t0 * dx, ay + t0 * dy, ax + t1 * dx, ay + t1 * dy);
}

bool _inside(double x, double y, LabelBox r) =>
    x >= r.minX && x <= r.maxX && y >= r.minY && y <= r.maxY;

/// The area of [area] (paper mm) NOT covered by [frames], as boxes: vertical
/// slabs between every frame x-edge, each split around the frames spanning
/// it. Pure.
List<LabelBox> planDetailOutsideFrames(List<LabelBox> frames, LabelBox area) {
  final xs = <double>{area.minX, area.maxX};
  for (final f in frames) {
    xs
      ..add(f.minX.clamp(area.minX, area.maxX))
      ..add(f.maxX.clamp(area.minX, area.maxX));
  }
  final sx = xs.toList()..sort();
  final out = <LabelBox>[];
  for (var i = 0; i + 1 < sx.length; i++) {
    final x0 = sx[i], x1 = sx[i + 1];
    if (x1 - x0 <= 1e-9) continue;
    final covering = [
      for (final f in frames)
        if (f.minX <= x0 + 1e-9 && f.maxX >= x1 - 1e-9) f
    ]..sort((p, q) => p.minY.compareTo(q.minY));
    var y = area.minY;
    for (final f in covering) {
      if (f.minY > y) out.add((minX: x0, minY: y, maxX: x1, maxY: f.minY));
      y = math.max(y, f.maxY);
    }
    if (y < area.maxY) out.add((minX: x0, minY: y, maxX: x1, maxY: area.maxY));
  }
  return out;
}

/// The caption strip under each frame: title + scale (16 mm), plus one line
/// per distinct MATCH LINE neighbour of a split piece (S1).
double planDetailCaptionMm(List<PlanDetailCallout> details,
    {DrawingLanguage language = kDefaultDrawingLanguage}) {
  var k = 0;
  for (final d in details) {
    k = math.max(k, {for (final m in d.matches) m.captionIn(language)}.length);
  }
  return k == 0 ? 16 : 16 + 1.6 * kPlanLabelTextMm * k + 2;
}

/// Plot the [details] of the plan sheet ([sheetId], [floorIndex]) into the
/// paper-mm drawing [areaMm] of a detail sheet (see the library note).
PlanDetailSheetPlot planDetailSheetPlot({
  required Network net,
  required Map<String, EdgeSizing> sizing,
  required Map<String, Length> edgeLengths,
  required String sheetId,
  required int floorIndex,
  required double metersPerPixel,
  required List<PlanDetailCallout> details,
  required LabelBox areaMm,
  Map<String, String>? edgeTags,
  Map<String, String>? edgeElevationLabels,
  DrawingLanguage language = kDefaultDrawingLanguage,
  PlanUnderlay? underlay,
  // Round K-5 — the plan's setting-out grid (source sheet px): each window
  // shows the axes that cross it ([PlanDetailSheetPlot.gridWindows]).
  ReferenceGrid? grid,
}) {
  bool onFloor(NetNode n) => n.sheetId == sheetId && n.floorIndex == floorIndex;
  const ts = kPlanLabelTextMm;
  final hasGrid = grid != null && !grid.isEmpty;
  final bubbleMm = planGridBubbleRadiusMm(grid);
  final windows = <PlanGridWindow>[];
  // Round H — the background chords, once (clipped per window below).
  final bgSegs =
      underlay is VectorPlanUnderlay ? planUnderlaySegmentsPx(underlay) : null;
  final bgMm = <DxfPolyline>[];
  const pageHmm = 841.89 * kPlanPaperMmPerPt; // A3 landscape
  final strings = DrawingStrings(language);
  final sizesM = [
    for (final d in details)
      (
        w: (d.rectPx.maxX - d.rectPx.minX) * metersPerPixel,
        h: (d.rectPx.maxY - d.rectPx.minY) * metersPerPixel,
      ),
  ];
  // S1 — a split piece's MATCH LINE caption takes a third caption line.
  final capMm = planDetailCaptionMm(details, language: language);
  // Drawing backlog I-3 (b) — several details on one sheet each at its OWN
  // scale (the one it was laid out and checked at,
  // [PlanDetailCallout.scale]) when every detail carries one and they all
  // fit ([planDetailBins] fills sheets so they do); else one shared scale —
  // a lone detail takes the largest its sheet allows, as before.
  final own = details.length > 1 && details.every((d) => d.scale != null)
      ? [for (final d in details) d.scale!]
      : null;
  final mixed = own == null
      ? null
      : planDetailMixedPack(
          sizesM: sizesM, scales: own, area: areaMm, captionMm: capMm);
  final shared = mixed != null
      ? null
      : planDetailPack(sizesM: sizesM, area: areaMm, captionMm: capMm);
  final pack = (
    ns: mixed != null ? own! : [for (final _ in details) shared!.n],
    frames: mixed ?? shared!.frames,
  );
  final plots = <PlanDetailPlot>[];
  final nodes = <NetNode>[];
  final edges = <NetEdge>[];
  final used = <String>{};
  final hidden = <String>{};
  final unlabelled = <String>{};
  final optional = <String>{};
  var breaks = 0;
  final sz = <String, EdgeSizing>{};
  final lens = <String, Length>{};
  final tags = <String, String>{};
  final elev = <String, String>{};
  final lines = <PlanMarkLine>[];
  final texts = <PlanMarkText>[];

  // Round L fix 2 (2026-11-28) — the drawn symbols and axis-parallel runs of
  // the floor: no detail WINDOW (the callout box plus its label pad) cuts a
  // symbol or carries a run along its frame ([planDetailWindowClear]).
  final riserEndIds = <String>{
    for (final e in net.edges)
      if (e.kind != EdgeKind.run) ...[e.fromId, e.toId],
  };
  final symbolsPx = <({double x, double y})>[
    for (final nd in net.nodes)
      if (onFloor(nd) &&
          (nd.component != null ||
              nd.fixture != null ||
              nd.customFixtureId != null ||
              riserEndIds.contains(nd.id)))
        (x: nd.x, y: nd.y),
  ];
  final floorRunsPx = <({double x1, double y1, double x2, double y2})>[
    for (final e in net.edges)
      if (e.kind == EdgeKind.run)
        if ((net.nodeById(e.fromId), net.nodeById(e.toId))
            case (final NetNode a, final NetNode c)
            when onFloor(a) && onFloor(c))
          (x1: a.x, y1: a.y, x2: c.x, y2: c.y),
  ];
  // The frames as issued so far: packed, then adjusted detail by detail.
  final issuedFrames = [...pack.frames];

  for (var i = 0; i < details.length; i++) {
    final d = details[i];
    final r = d.rectPx;
    final n = pack.ns[i];
    // Fix round 6 part 2 (T7) — a 1:10 window labels its whole view.
    final labelMargin = n <= kPlanDetailLabelAllScale;
    final k = metersPerPixel * 1000 / n; // paper mm per sheet px
    final packed = pack.frames[i];
    final fw = packed.maxX - packed.minX, fh = packed.maxY - packed.minY;
    final vcx = (packed.minX + packed.maxX) / 2;
    final vcy = (packed.minY + packed.maxY) / 2;
    final rcx = (r.minX + r.maxX) / 2, rcy = (r.minY + r.maxY) / 2;
    final clip0 = (
      minX: rcx - fw / 2 / k,
      minY: rcy - fh / 2 / k,
      maxX: rcx + fw / 2 / k,
      maxY: rcy + fh / 2 / k,
    );
    double mx(double x) => vcx + (x - rcx) * k;
    double my(double y) => vcy + (y - rcy) * k;
    // Round L fix 2 — the window is made clean. Each edge first tries to
    // move OUT (the cut symbol is taken in whole, a riding run comes
    // [kPlanDetailRunClearMm] inside); an edge whose frame would then leave
    // the drawing area or crowd another detail moves IN instead (the symbol
    // / run leaves the window), never into the callout's own box.
    // A symbol keeps [kPlanDetailSymbolClearMm] from the frame where the
    // sheet has the room (a run cut beside it then ends in a break mark
    // clear of the symbol), else at least the run clear distance.
    const tightMm = kPlanGlyphClearMm + kPlanDetailRunClearMm;
    // What ANOTHER detail's box holds is drawn there: this window never
    // grows to take it in (its edge steps back instead).
    bool elsewhere(double x, double y) =>
        details.any((o) => !identical(o, d) && o.containsPx(x, y));
    LabelBox clear(LabelBox b,
            {required bool outward, double symbolMm = tightMm}) =>
        planDetailWindowClear(b,
            nodesPx: outward
                ? [
                    for (final p in symbolsPx)
                      if (!elsewhere(p.x, p.y)) p
                  ]
                : symbolsPx,
            nodeRadiusPx: symbolMm / k,
            runsPx: outward
                ? [
                    for (final s in floorRunsPx)
                      if (!elsewhere(s.x1, s.y1) && !elsewhere(s.x2, s.y2)) s
                  ]
                : floorRunsPx,
            runClearPx: kPlanDetailRunClearMm / k,
            outward: outward,
            keep: r);
    LabelBox frameOf(LabelBox c) => (
          minX: mx(c.minX),
          minY: my(c.minY),
          maxX: mx(c.maxX),
          maxY: my(c.maxY)
        );
    bool fits(LabelBox f) {
      if (f.minX < areaMm.minX - 1e-6 ||
          f.maxX > areaMm.maxX + 1e-6 ||
          f.minY < areaMm.minY - 1e-6 ||
          f.maxY + capMm > areaMm.maxY + 1e-6) {
        return false;
      }
      const gap = 2.0; // paper mm kept between two details
      for (var j = 0; j < issuedFrames.length; j++) {
        if (j == i) continue;
        final o = issuedFrames[j];
        if (f.minX < o.maxX + gap &&
            o.minX < f.maxX + gap &&
            f.minY < o.maxY + capMm + gap &&
            o.minY < f.maxY + capMm + gap) {
          return false;
        }
      }
      return true;
    }

    // A window steps back off ANOTHER detail's box lying wholly to one side
    // of its own box (what that box holds is drawn there; shown here it is
    // a tangle of cut stubs in the margin).
    var base = clip0;
    for (final o in details) {
      if (identical(o, d)) continue;
      final q = o.rectPx;
      final overY = q.minY < base.maxY && base.minY < q.maxY;
      final overX = q.minX < base.maxX && base.minX < q.maxX;
      if (overY && q.minX >= r.maxX && q.minX < base.maxX) {
        base = (minX: base.minX, minY: base.minY, maxX: q.minX, maxY: base.maxY);
      } else if (overY && q.maxX <= r.minX && q.maxX > base.minX) {
        base = (minX: q.maxX, minY: base.minY, maxX: base.maxX, maxY: base.maxY);
      } else if (overX && q.minY >= r.maxY && q.minY < base.maxY) {
        base = (minX: base.minX, minY: base.minY, maxX: base.maxX, maxY: q.minY);
      } else if (overX && q.maxY <= r.minY && q.maxY > base.minY) {
        base = (minX: base.minX, minY: q.maxY, maxX: base.maxX, maxY: base.maxY);
      }
    }
    final clip0b = base;
    final roomy = clear(clip0b,
        outward: true,
        symbolMm: kPlanGlyphClearMm + kPlanDetailSymbolClearMm);
    final grown = clear(clip0b, outward: true);
    var clip = clip0b;
    if (fits(frameOf(roomy))) {
      clip = roomy;
    } else if (fits(frameOf(grown))) {
      clip = grown;
    } else {
      // Edge by edge: keep each outward move that fits on its own.
      for (final c in [
        (minX: grown.minX, minY: clip.minY, maxX: clip.maxX, maxY: clip.maxY),
        (minX: clip.minX, minY: grown.minY, maxX: clip.maxX, maxY: clip.maxY),
        (minX: clip.minX, minY: clip.minY, maxX: grown.maxX, maxY: clip.maxY),
        (minX: clip.minX, minY: clip.minY, maxX: clip.maxX, maxY: grown.maxY),
      ]) {
        final t = (
          minX: math.min(clip.minX, c.minX),
          minY: math.min(clip.minY, c.minY),
          maxX: math.max(clip.maxX, c.maxX),
          maxY: math.max(clip.maxY, c.maxY)
        );
        if (fits(frameOf(t))) clip = t;
      }
    }
    // Whatever is still cut (an edge that could not move out) moves in.
    clip = clear(clip, outward: false);
    final frame = frameOf(clip);
    issuedFrames[i] = frame;
    plots.add(PlanDetailPlot(d, n, frame, clip));
    // Round H — the background inside this window (clipped to the window's
    // view, mapped to paper mm, written y-up about the page height).
    if (bgSegs != null) {
      for (final (ax, ay, bx, by) in bgSegs) {
        final cut = _clip(ax, ay, bx, by, clip);
        if (cut == null) continue;
        final (x1, y1, x2, y2) = cut;
        bgMm.add(DxfPolyline([
          DxfPoint(mx(x1), pageHmm - my(y1)),
          DxfPoint(mx(x2), pageHmm - my(y2)),
        ]));
      }
    }

    String fresh(String base) {
      var id = base;
      var j = 0;
      while (used.contains(id)) {
        id = '$base#${d.letter}${j == 0 ? '' : j}';
        j++;
      }
      used.add(id);
      return id;
    }

    // Round K-5 — the source-sheet position of every node this window draws.
    final srcPx = <String, ({double x, double y})>{};
    // The real nodes inside the clip, at their own ids where free. Fix round
    // 3 — a node inside ANOTHER detail's boundary belongs to that detail (it
    // is labelled there): drawn here under its own id first, it was left
    // unlabelled here and skipped there, so its tag printed nowhere.
    final idOf = <String, String>{};
    for (final nd in net.nodes) {
      if (!onFloor(nd) || !_inside(nd.x, nd.y, clip)) continue;
      if (used.contains(nd.id)) continue;
      if (!d.containsPx(nd.x, nd.y) &&
          details.any((o) => !identical(o, d) && o.containsPx(nd.x, nd.y))) {
        continue;
      }
      used.add(nd.id);
      idOf[nd.id] = nd.id;
      // Fix round 6 part 2 (T7 / Obs 9) — on a 1:10 window (room to spare)
      // every node and run it SHOWS is tagged or keyed there (a detail
      // exists to be read): the margin outside the callout box used to be
      // left unlabelled ('labelled on the plan'), so the house / shophouse
      // 1:10 windows showed bare runs and fixtures. Coarser windows tag the
      // margin OPTIONALLY (part 4): a tag that finds a legal spot prints,
      // one that does not stays context (required labelling there crowded
      // the tower's details into 13-14 more sheets).
      if (!d.containsPx(nd.x, nd.y) && !labelMargin) optional.add(nd.id);
      srcPx[nd.id] = (x: nd.x, y: nd.y);
      nodes.add(nd.copyWith(x: mx(nd.x), y: my(nd.y)));
    }
    // [x], [y] are SOURCE sheet px (the cut point / the riser's own node).
    String bare(String baseId, double x, double y, int fl) {
      // Fix round 3 — a cut stub never takes a REAL node's id: a stub
      // 'Da11' in detail A used to claim the drain-stack node detail B owns,
      // so B dropped the stack and its D-R tag printed nowhere.
      final id = fresh('$baseId~${d.letter}');
      srcPx[id] = (x: x, y: y);
      nodes.add(NetNode(
          id: id, sheetId: sheetId, x: mx(x), y: my(y), floorIndex: fl));
      hidden.add(id);
      return id;
    }

    void carry(NetEdge e, String newId) {
      final s = sizing[e.id];
      if (s != null) sz[newId] = s;
      // The REAL length: the caller's §10 map, else (a run) the calibrated
      // plan length — never a length measured on the enlarged drawing.
      var l = edgeLengths[e.id];
      if (l == null && e.kind == EdgeKind.run) {
        final a = net.nodeById(e.fromId)!, c = net.nodeById(e.toId)!;
        final px =
            math.sqrt((c.x - a.x) * (c.x - a.x) + (c.y - a.y) * (c.y - a.y));
        if (px > 0) l = Length(px * metersPerPixel);
      }
      if (l != null) lens[newId] = l;
      final t = edgeTags?[e.id];
      if (t != null) tags[newId] = t;
      final el = edgeElevationLabels?[e.id];
      if (el != null) elev[newId] = el;
    }

    for (final e in net.edges) {
      final a = net.nodeById(e.fromId);
      final c = net.nodeById(e.toId);
      if (a == null || c == null) continue;
      if (e.kind == EdgeKind.run) {
        if (!onFloor(a) || !onFloor(c)) continue;
        final seg = _clip(a.x, a.y, c.x, c.y, clip);
        if (seg == null) continue;
        final (x1, y1, x2, y2) = seg;
        if ((x2 - x1).abs() + (y2 - y1).abs() < 1e-9) continue;
        // Consultant-draft round H — a run the window only GRAZES (cut at
        // both ends, a sliver shorter than one break mark's reach across
        // the edge) is not shown: it printed a lone break mark on the
        // window edge with no visible run (office M-501 Detail E).
        if (idOf[a.id] == null &&
            idOf[c.id] == null &&
            math.sqrt(math.pow(mx(x2) - mx(x1), 2) +
                    math.pow(my(y2) - my(y1), 2)) <
                kPlanDetailGrazeMm) {
          continue;
        }
        final fromId = idOf[a.id] ?? bare(a.id, x1, y1, floorIndex);
        final toId = idOf[c.id] ?? bare(c.id, x2, y2, floorIndex);
        // Fix round 6 part 3 (T4) — a run the window cuts ends in a break
        // mark at the window edge (it continues beyond the detail).
        // Round L fix 2 — only where the window really CUTS the run: an end
        // node inside the window that another detail owns (it is drawn
        // there) is no cut, so no break mark is stacked inside the frame.
        if (idOf[a.id] == null && !_inside(a.x, a.y, clip)) {
          lines.addAll(planBreakMarkLines(mx(x1), my(y1), mx(x2), my(y2)));
          breaks++;
        }
        if (idOf[c.id] == null && !_inside(c.x, c.y, clip)) {
          lines.addAll(planBreakMarkLines(mx(x2), my(y2), mx(x1), my(y1)));
          breaks++;
        }
        final id = fresh('${e.id}#${d.letter}');
        // A run another detail's box holds is labelled THERE (a split
        // piece's neighbour); every other run the window shows is labelled
        // here (T7).
        final mx2 = (a.x + c.x) / 2, my2 = (a.y + c.y) / 2;
        // Round L fix 2 — a STUB (a run the window cuts, of which less than
        // [kPlanDetailStubMm] shows, lying outside the callout box) is
        // context only: too short to carry its tag, which used to escape
        // into the neighbouring detail's frame. (A 1 : 10 window keeps
        // labelling everything it shows — T7.)
        final cutHere = !_inside(a.x, a.y, clip) || !_inside(c.x, c.y, clip);
        final shownMm = math.sqrt(math.pow(mx(x2) - mx(x1), 2) +
            math.pow(my(y2) - my(y1), 2));
        if (!labelMargin &&
            cutHere &&
            shownMm < kPlanDetailStubMm &&
            !d.containsPx((x1 + x2) / 2, (y1 + y2) / 2)) {
          unlabelled.add(id);
        } else if (!d.containsPx(mx2, my2)) {
          if (details.any((o) => !identical(o, d) && o.containsPx(mx2, my2))) {
            unlabelled.add(id);
          } else if (!labelMargin) {
            optional.add(id);
          }
        }
        edges.add(NetEdge(
            id: id,
            fromId: fromId,
            toId: toId,
            service: e.service,
            kind: e.kind,
            pipeProduct: e.pipeProduct,
            ductProduct: e.ductProduct,
            sizeOverride: e.sizeOverride));
        carry(e, id);
      } else {
        final here = onFloor(a) ? a : (onFloor(c) ? c : null);
        if (here == null || idOf[here.id] == null) continue;
        final other = here.id == a.id ? c : a;
        final otherId =
            bare(other.id, here.x, here.y, other.floorIndex);
        final id = fresh('${e.id}#${d.letter}');
        edges.add(NetEdge(
            id: id,
            fromId: here.id == a.id ? here.id : otherId,
            toId: here.id == a.id ? otherId : here.id,
            service: e.service,
            kind: e.kind,
            pipeProduct: e.pipeProduct,
            ductProduct: e.ductProduct,
            sizeOverride: e.sizeOverride));
        carry(e, id);
      }
    }

    // Round K-5 — the grid axes this window shows.
    if (hasGrid) {
      final axes = planGridWindowAxes(
          grid: grid,
          frame: frame,
          toLayoutX: mx,
          toLayoutY: my,
          bubbleRadiusMm: bubbleMm);
      windows.add(PlanGridWindow(
          clip: frame,
          grid: axes.grid,
          sourceGrid: axes.sourceGrid,
          sourcePx: srcPx,
          sourceMetersPerPixel: metersPerPixel,
          bubbleRadiusMm: bubbleMm));
    }

    // Frame, caption, scale bar.
    for (final (ax, ay, bx, by) in [
      (frame.minX, frame.minY, frame.maxX, frame.minY),
      (frame.maxX, frame.minY, frame.maxX, frame.maxY),
      (frame.maxX, frame.maxY, frame.minX, frame.maxY),
      (frame.minX, frame.maxY, frame.minX, frame.minY),
    ]) {
      lines.add(PlanMarkLine(ax, ay, bx, by));
    }
    final capY = frame.maxY + 6.5;
    final title = drawingUpper('${strings.header(DwgText.titleDetail)} '
        '${d.letter}');
    texts.add(PlanMarkText(frame.minX, capY, kLetterTitleMm, title));
    // A detail caption is a callout: Indonesian when bilingual (the window
    // is as narrow as its plot; `SKALA / SCALE 1 : 50` ran into the next).
    final scaleText = strings.callout(DwgText.detailScale, {'n': '$n'});
    texts.add(PlanMarkText(frame.minX, capY + 1.6 * ts, ts, scaleText));
    // Fix round 3 — measured (Helvetica) caption widths, and a bar that
    // would run past its frame's right edge (out of the sheet) is
    // right-aligned to the frame when that still clears the caption.
    final capEnd = frame.minX +
        math.max(helveticaTextWidth(title, kLetterTitleMm) * 1.06,
            helveticaTextWidth(scaleText, ts));
    var barX = capEnd + 8;
    var barLen = planDetailScaleBarLength(n);
    double? maxLen;
    if (barX + barLen > frame.maxX) {
      if (frame.maxX - barLen >= capEnd + 4) {
        barX = frame.maxX - barLen;
      } else {
        // Still too wide: a shorter round length that fits beside the
        // caption (the figure ends at the frame's right edge).
        maxLen = frame.maxX - barX - 2;
        barLen = planDetailScaleBarLength(n, maxLenMm: maxLen);
      }
    }
    final bar = planDetailScaleBar(
        n: n,
        x0: barX,
        y0: capY - 1.5,
        textMm: kMinPlotTextMm,
        maxLenMm: maxLen);
    lines.addAll(bar.lines);
    texts.addAll(bar.texts);
    // Drawing review S1 — the cut shared with the neighbouring piece of a
    // split detail: a dashed match line across the frame at the cut, and its
    // caption ('MATCH LINE - LIHAT DETAIL B (M-5nn)') under the scale text.
    var my0 = capY + 3.2 * ts;
    final captioned = <String>{};
    for (final m in d.matches) {
      final seg = _clip(mx(m.x1), my(m.y1), mx(m.x2), my(m.y2), frame);
      if (seg != null) {
        final (x1, y1, x2, y2) = seg;
        lines.add(PlanMarkLine(x1, y1, x2, y2, dashed: true, heavy: true));
      }
      final mCaption = m.captionIn(language);
      if (captioned.add(mCaption)) {
        texts.add(PlanMarkText(frame.minX, my0, ts, mCaption));
        my0 += 1.6 * ts;
      }
    }
  }
  return PlanDetailSheetPlot(
    details: plots,
    net: Network(nodes: nodes, edges: edges),
    sizing: sz,
    edgeLengths: lens,
    edgeTags: tags,
    edgeElevationLabels: elev,
    hiddenNodeIds: hidden,
    unlabelledIds: unlabelled,
    optionalLabelIds: optional,
    breakMarks: breaks,
    marks: PlanMarks(lines: lines, texts: texts),
    occupiedMm:
        planDetailOutsideFrames([for (final p in plots) p.frameMm], areaMm),
    gridWindows: windows,
    background: bgMm.isEmpty
        ? null
        : VectorPlanUnderlay(
            drawing: DxfDrawing(
                polylines: bgMm,
                circles: const [],
                arcs: const [],
                bounds: const DxfBounds(
                    0, 0, 1190.55 * kPlanPaperMmPerPt, pageHmm)),
            sheetWidthPx: 1190.55 * kPlanPaperMmPerPt,
            sheetHeightPx: pageHmm,
            frame: const DxfBounds(
                0, 0, 1190.55 * kPlanPaperMmPerPt, pageHmm)),
  );
}

/// Round L fix 2 (2026-11-28) — the shown paper length (mm) under which a
/// run cut by a detail window, outside the callout box, is a STUB: drawn as
/// context with its break mark, never tagged in this window.
const double kPlanDetailStubMm = 3 * kPlanDetailGrazeMm;

/// Round L fix 2 (2026-11-28) — the clear distance (paper mm) a detail
/// window keeps between its frame and a drawn symbol where the sheet has
/// room: the reach of a break mark ([kPlanDetailGrazeMm]), so a run cut at
/// the frame beside the symbol never ends its break mark on the symbol.
const double kPlanDetailSymbolClearMm = kPlanDetailGrazeMm;

/// Consultant-draft round H — the paper length (mm) under which a run cut
/// at BOTH ends by a detail window is a graze, not drawn: the reach of a
/// break mark's two strokes (2 x 1.2 mm gap + half the 3 mm stroke).
const double kPlanDetailGrazeMm = 4.0;

/// Fix round 6 part 2 (T7) — the coarsest detail scale (1 : n) at which a
/// window labels EVERY node and run it shows, its margin included.
const int kPlanDetailLabelAllScale = 10;

/// One paper mm per synthetic pixel, in metres per pixel at "1 : 1".
const double _kMmPerPx = 0.001;

/// Fix round F6 (2026-11-13) — the detail sheet's chrome with its legend
/// narrowed to what [plot] DRAWS inside its windows: the services of its
/// (clipped) runs and the component glyphs of its visible nodes. The plan's
/// legend lists the whole floor; a detail never keys a service or symbol it
/// does not show. Null / empty chrome passes through. Pure.
DrawingChrome? planDetailLegendChrome(
    DrawingChrome? chrome, PlanDetailSheetPlot plot,
    {bool settingOut = false}) {
  if (chrome == null || chrome.isEmpty) return chrome;
  final services = {for (final e in plot.net.edges) e.service};
  final symbols = {
    for (final n in plot.net.nodes)
      if (n.component != null && !plot.hiddenNodeIds.contains(n.id))
        n.component!,
  };
  // Drawing backlog C-5 (iv) — the fixture-code note keys only the fixture
  // codes drawn inside the windows.
  final codes = {
    for (final n in plot.net.nodes)
      if (!plot.hiddenNodeIds.contains(n.id)) fixturePlanCode(n),
  }..remove(null);
  // Consultant-draft round I — and the fixture symbols drawn there.
  final fixtures = {
    for (final n in plot.net.nodes)
      if (n.component == null &&
          n.role == NodeRole.fixture &&
          !plot.hiddenNodeIds.contains(n.id))
        fixtureSymbolOf(n.fixture),
  };
  final narrowed = chrome.withLegendNarrowedTo(
      keepService: services.contains,
      keepSymbol: symbols.contains,
      keepFixture: fixtures.contains,
      narrowNotes: (notes) => planDetailNarrowCodeNotes(notes, codes));
  // Fix round 6 part 3 (T4) — the break mark is keyed only where drawn.
  // Round K-5 — the setting-out note, when a window shows a grid axis and
  // the sheet is issued with setting-out dimensions (the plan's own rule).
  final settingOutNote = settingOut && plot.gridWindows.any((w) => w.hasAxes)
      ? planSettingOutNote(
          grid: plot.gridWindows.firstWhere((w) => w.hasAxes).grid,
          metersPerPixel: _kMmPerPx,
          language: chrome.language)
      : null;
  final notes = [
    if (plot.breakMarks > 0) planBreakMarkNote(chrome.language),
    if (settingOutNote != null) settingOutNote,
  ];
  return notes.isEmpty ? narrowed : narrowed.withLegendNotes(notes);
}

/// Drawing backlog C-5 (iv) — [notes] with the fixture-code note
/// (`WC water closet - LAV lavatory - ...`, [kFixturePlanCodeNames]) cut to
/// the [codes] present; a code note left empty is dropped, every other note
/// kept verbatim. Pure.
List<String> planDetailNarrowCodeNotes(List<String> notes, Set<String?> codes) {
  final out = <String>[];
  for (final note in notes) {
    final parts = note.split(' - ');
    final isCodeNote = parts.every((p) {
      final sp = p.indexOf(' ');
      if (sp <= 0) return false;
      final c = p.substring(0, sp);
      final en = kFixturePlanCodeNames[c];
      return en != null &&
          DrawingStrings.isFixtureName(c, p.substring(sp + 1), en);
    });
    if (!isCodeNote) {
      out.add(note);
      continue;
    }
    final kept = [
      for (final p in parts)
        if (codes.contains(p.substring(0, p.indexOf(' ')))) p,
    ];
    if (kept.isNotEmpty) out.add(kept.join(' - '));
  }
  return out;
}

/// The detail plot + the chrome it is issued with (F6: the legend narrowed
/// to the plot's own content). Plotted twice: the first pass finds what the
/// windows draw, the second lays the sheet out with the narrowed legend's
/// reserve — the windows' content is the callouts' own either way, so the
/// legend keys exactly what the issued plot draws.
(PlanDetailSheetPlot, DrawingChrome?) _plotFor({
  required Network net,
  required Map<String, EdgeSizing> sizing,
  required Map<String, Length> edgeLengths,
  required String sheetId,
  required int floorIndex,
  required String projectName,
  required String sheetName,
  required String dateString,
  required double metersPerPixel,
  required List<PlanDetailCallout> details,
  DrawingChrome? chrome,
  Map<String, String>? edgeTags,
  Map<String, String>? edgeElevationLabels,
  PlanUnderlay? underlay,
  ReferenceGrid? grid,
  bool settingOut = false,
}) {
  PlanDetailSheetPlot plot(DrawingChrome? c) => _plotOnce(
      grid: grid,
      underlay: underlay,
      net: net,
      sizing: sizing,
      edgeLengths: edgeLengths,
      sheetId: sheetId,
      floorIndex: floorIndex,
      projectName: projectName,
      sheetName: sheetName,
      dateString: dateString,
      metersPerPixel: metersPerPixel,
      details: details,
      chrome: c,
      edgeTags: edgeTags,
      edgeElevationLabels: edgeElevationLabels);
  final narrowed =
      planDetailLegendChrome(chrome, plot(chrome), settingOut: settingOut);
  return (plot(narrowed), narrowed);
}

PlanDetailSheetPlot _plotOnce({
  required Network net,
  required Map<String, EdgeSizing> sizing,
  required Map<String, Length> edgeLengths,
  required String sheetId,
  required int floorIndex,
  required String projectName,
  required String sheetName,
  required String dateString,
  required double metersPerPixel,
  required List<PlanDetailCallout> details,
  DrawingChrome? chrome,
  Map<String, String>? edgeTags,
  Map<String, String>? edgeElevationLabels,
  PlanUnderlay? underlay,
  ReferenceGrid? grid,
}) =>
    planDetailSheetPlot(
      grid: grid,
      underlay: underlay,
      net: net,
      sizing: sizing,
      edgeLengths: edgeLengths,
      sheetId: sheetId,
      floorIndex: floorIndex,
      metersPerPixel: metersPerPixel,
      details: details,
      areaMm: planDetailDrawingAreaMm(
          projectName: projectName,
          sheetName: sheetName,
          dateString: dateString,
          chrome: chrome),
      edgeTags: edgeTags,
      edgeElevationLabels: edgeElevationLabels,
      language: chrome?.language ?? kDefaultDrawingLanguage,
    );

/// The plan sheet's DETAIL sheet as a single-page PDF (see the library note).
/// [chrome] is the detail sheet's own (its `M-5nn` number + `DETAIL - <floor>`
/// title); the rest are the plan's own inputs.
Uint8List planDetailSheetToPdf({
  required Network net,
  required Map<String, EdgeSizing> sizing,
  required Map<String, Length> edgeLengths,
  required String sheetId,
  required int floorIndex,
  required String projectName,
  required String sheetName,
  required String dateString,
  required double metersPerPixel,
  required List<PlanDetailCallout> details,
  DrawingChrome? chrome,
  Map<String, String>? edgeElevationLabels,
  Map<String, String>? edgeTags,
  Map<String, String>? nodeTags,
  double? gravitySlope,
  bool inlineServiceCodes = false,
  PlanUnderlay? underlay,
  // Round K-5 — the plan's grid (source sheet px) and its setting-out flag:
  // each window shows the axes crossing it, and with [settingOut] its
  // labelled risers / plant / main runs are dimensioned to them.
  ReferenceGrid? grid,
  bool settingOut = false,
}) {
  final (p, detailChrome) = _plotFor(
      grid: grid,
      settingOut: settingOut,
      underlay: underlay,
      net: net,
      sizing: sizing,
      edgeLengths: edgeLengths,
      sheetId: sheetId,
      floorIndex: floorIndex,
      projectName: projectName,
      sheetName: sheetName,
      dateString: dateString,
      metersPerPixel: metersPerPixel,
      details: details,
      chrome: chrome,
      edgeTags: edgeTags,
      edgeElevationLabels: edgeElevationLabels);
  return planToPdf(
    net: p.net,
    sizing: p.sizing,
    edgeLengths: p.edgeLengths,
    sheetId: sheetId,
    floorIndex: floorIndex,
    projectName: projectName,
    sheetName: sheetName,
    dateString: dateString,
    chrome: detailChrome,
    metersPerPixel: _kMmPerPx,
    edgeElevationLabels: p.edgeElevationLabels,
    edgeTags: p.edgeTags,
    nodeTags: nodeTags,
    gravitySlope: gravitySlope,
    extraMarks: p.marks,
    extraOccupiedPx: p.occupiedMm,
    hiddenNodeIds: p.hiddenNodeIds,
    fixedFit: const PlanFixedFit(),
    // Round H — the plan's background clipped to the windows.
    underlay: p.background,
    unlabelledIds: p.unlabelledIds,
    optionalLabelIds: p.optionalLabelIds,
    keyTableAvoidPx: p.keyTableAvoidPx,
    inlineServiceCodes: inlineServiceCodes,
    inlineCodesOnePerChain: true,
    settingOut: settingOut,
    gridWindows: p.gridWindows,
  );
}

/// The DXF twin of [planDetailSheetToPdf]: the same synthetic plot in model
/// units of one PAPER millimetre (a flattened paper-space layout — each
/// detail states its own scale), through [networkToDxf].
String planDetailSheetToDxf({
  required Network net,
  required Map<String, EdgeSizing> sizing,
  required Map<String, Length> edgeLengths,
  required String sheetId,
  required int floorIndex,
  required String projectName,
  required String sheetName,
  required String dateString,
  required double metersPerPixel,
  required List<PlanDetailCallout> details,
  DrawingChrome? chrome,
  Map<String, String>? edgeElevationLabels,
  Map<String, String>? edgeTags,
  Map<String, String>? nodeTags,
  double? gravitySlope,
  bool inlineServiceCodes = false,
  PlanUnderlay? underlay,
  // Round K-5 — the plan's grid (source sheet px) and its setting-out flag:
  // each window shows the axes crossing it, and with [settingOut] its
  // labelled risers / plant / main runs are dimensioned to them.
  ReferenceGrid? grid,
  bool settingOut = false,
}) {
  final (p, detailChrome) = _plotFor(
      grid: grid,
      settingOut: settingOut,
      underlay: underlay,
      net: net,
      sizing: sizing,
      edgeLengths: edgeLengths,
      sheetId: sheetId,
      floorIndex: floorIndex,
      projectName: projectName,
      sheetName: sheetName,
      dateString: dateString,
      metersPerPixel: metersPerPixel,
      details: details,
      chrome: chrome,
      edgeTags: edgeTags,
      edgeElevationLabels: edgeElevationLabels);
  return networkToDxf(
    net: p.net,
    sizing: p.sizing,
    sheetId: sheetId,
    floorIndex: floorIndex,
    chrome: detailChrome,
    metersPerPixel: _kMmPerPx,
    edgeElevationLabels: p.edgeElevationLabels,
    edgeTags: p.edgeTags,
    nodeTags: nodeTags,
    gravitySlope: gravitySlope,
    edgeLengths: p.edgeLengths,
    projectName: projectName,
    extraMarks: p.marks,
    scaleRowOverride: planDetailScaleRow(
        detailChrome?.language ?? kDefaultDrawingLanguage),
    // Round H — the same clipped background as the PDF.
    underlay: p.background,
    unlabelledIds: p.unlabelledIds,
    optionalLabelIds: p.optionalLabelIds,
    keyTableAvoidPx: p.keyTableAvoidPx,
    inlineServiceCodes: inlineServiceCodes,
    inlineCodesOnePerChain: true,
    settingOut: settingOut,
    gridWindows: p.gridWindows,
    sheetPlot: planSheetPlot(
      inlineServiceCodes: inlineServiceCodes,
      net: p.net,
      sheetId: sheetId,
      floorIndex: floorIndex,
      projectName: projectName,
      sheetName: sheetName,
      dateString: dateString,
      chrome: detailChrome,
      metersPerPixel: _kMmPerPx,
      fixedFit: const PlanFixedFit(),
      extraOccupiedPx: p.occupiedMm,
    ),
  );
}

/// Drawing backlog I-3 (c) — a level code in a tag (`CW-L12`, `D-GF`,
/// `SP-B1`, `RW-RF`) masked, so two typical floors' tags compare equal.
String planDetailMaskLevel(String s) =>
    s.replaceAll(RegExp(r'(?<=[A-Z]-)(L\d+|GF|B\d+|RF)(?![0-9A-Za-z])'), '#');

/// Drawing backlog I-3 (c) — the CONTENT of a detail sheet's [plot] as a
/// string: every detail's scale and frame, every drawn node (paper-mm
/// position, role, component, fixture, tag) and every drawn edge (ends,
/// service, kind, size, real length, tag, level label), with level codes
/// masked ([planDetailMaskLevel]) and element ids left out. Two typical
/// floors whose detail sheets draw the same thing get the same string.
/// Pure, order-independent.
String planDetailContentSignature(PlanDetailSheetPlot plot,
    {Map<String, String>? nodeTags}) {
  String r(double v) => v.toStringAsFixed(2);
  final pos = {
    for (final n in plot.net.nodes) n.id: '${r(n.x)},${r(n.y)}',
  };
  final nodes = [
    for (final n in plot.net.nodes)
      if (!plot.hiddenNodeIds.contains(n.id))
        '${pos[n.id]}|${n.role.name}|${n.component?.name}|'
            '${n.fixture?.name}|'
            '${planDetailMaskLevel(nodeTags?[n.id] ?? '')}|'
            // Part 4 — an optional (margin) tag signs as before (context).
            '${plot.unlabelledIds.contains(n.id) || plot.optionalLabelIds.contains(n.id)}',
  ]..sort();
  final edges = <String>[];
  for (final e in plot.net.edges) {
    final s = plot.sizing[e.id];
    final ends = [pos[e.fromId] ?? '?', pos[e.toId] ?? '?']..sort();
    // A riser's storey length is not printed on a plan or detail (its tag
    // names the stack), so floors of different heights still match.
    final len = e.kind == EdgeKind.riser ? null : plot.edgeLengths[e.id];
    edges.add('${ends.join('>')}|${e.service.name}|${e.kind.name}|'
        '${s == null ? '-' : r(s.diameter.inMillimeters)}|'
        '${s?.width == null ? '-' : r(s!.width!.inMillimeters)}x'
        '${s?.height == null ? '-' : r(s!.height!.inMillimeters)}|'
        '${len == null ? '-' : r(len.meters)}|'
        '${planDetailMaskLevel(plot.edgeTags[e.id] ?? '')}|'
        '${plot.edgeElevationLabels[e.id] ?? ''}|'
        '${plot.unlabelledIds.contains(e.id) || plot.optionalLabelIds.contains(e.id)}');
  }
  edges.sort();
  final frames = [
    for (final d in plot.details)
      '${d.callout.letter}@${d.scaleDenominator}:'
          '${r(d.frameMm.minX)},${r(d.frameMm.minY)},'
          '${r(d.frameMm.maxX)},${r(d.frameMm.maxY)}|'
          '${[for (final m in d.callout.matches) m.letter].join(',')}',
  ];
  // Round K-5 — the grid each window shows: family, label and the axis's
  // SOURCE position relative to the window's own origin (the first drawn
  // callout corner), so typical floors merge only when their grids match.
  // Absent for a grid-free plot (the signature is then unchanged).
  final gridRows = <String>[];
  for (var i = 0; i < plot.gridWindows.length && i < plot.details.length; i++) {
    final w = plot.gridWindows[i];
    final d = plot.details[i];
    for (final a in w.sourceGrid.columns) {
      gridRows.add('${d.callout.letter}|C|${a.label}|'
          '${r(a.position - d.clipPx.minX)}');
    }
    for (final a in w.sourceGrid.rows) {
      gridRows.add('${d.callout.letter}|R|${a.label}|'
          '${r(a.position - d.clipPx.minY)}');
    }
  }
  return [
    ...frames,
    '#N',
    ...nodes,
    '#E',
    ...edges,
    if (gridRows.isNotEmpty) ...['#G', ...gridRows],
  ].join('\n');
}

/// Fix round 3 (O1, 2026-11-13) — a TYPICAL detail sheet (issued once for
/// several floors) prints no floor-specific level code: `CW-L7` reads
/// `CW-Ln`, `n` keyed by [kPlanTypicalDetailNote]. Riser / plant tags (no
/// level code) are unchanged. Pure.
String planTypicalTag(String s) =>
    s.replaceAll(RegExp(r'(?<=[A-Z]-)(L\d+|GF|B\d+|RF)(?![0-9A-Za-z])'), 'Ln');

/// Fix round 3 (O1) — the one note a typical detail sheet carries in place
/// of the single-floor CL datum (`CL = ... (Lantai 7 FFL +24.00)`): the
/// level code `n` is each listed floor and every CL is above THAT floor's
/// own FFL, so no one floor's FFL figure is printed.
final String kPlanTypicalDetailNote =
    planTypicalDetailNote(kDefaultDrawingLanguage);

/// Consultant-draft round G — the typical-detail note in [language].
String planTypicalDetailNote(DrawingLanguage language) =>
    DrawingStrings(language).note(DwgText.noteTypical);

/// Fix round 3 (O1) — a typical detail sheet's legend notes: the plan's
/// notes with the single-floor CL datum note dropped and
/// [kPlanTypicalDetailNote] added (once). Pure.
List<String> planTypicalDetailNotes(List<String> notes,
        {DrawingLanguage language = kDefaultDrawingLanguage}) =>
    [
      for (final n in notes)
        if (!n.startsWith('CL = ')) n,
      planTypicalDetailNote(language),
    ];

/// Drawing backlog I-3 (c) — the sheet name of a TYPICAL detail issued once
/// for the floors [floorNames]: `TIPIKAL - Lantai 2..29` for a consecutive
/// run of `<word> N` floor names sharing one word, else the runs
/// comma-joined (`TIPIKAL - Lantai 2..5, 7..9`), or the names themselves.
/// Round N-4 — the TIPIKAL word in [language]; the floor word is the floor
/// names' own (project data). Pure.
String planDetailTypicalName(List<String> floorNames,
    {DrawingLanguage language = kDefaultDrawingLanguage}) {
  final t = DrawingStrings(language);
  String named(String floors) =>
      t.note(DwgText.detailTypicalName, {'floors': floors});
  final re = RegExp(r'^(\S+) (\d+)$');
  final ms = [for (final f in floorNames) re.firstMatch(f)];
  final word = ms.isEmpty || ms.first == null ? null : ms.first!.group(1);
  if (word == null || ms.any((m) => m == null || m.group(1) != word)) {
    return named(floorNames.join(', '));
  }
  final ns = [for (final m in ms) int.parse(m!.group(2)!)]..sort();
  final runs = <String>[];
  var a = ns.first, b = ns.first;
  for (final n in ns.skip(1)) {
    if (n == b + 1) {
      b = n;
      continue;
    }
    runs.add(a == b ? '$a' : '$a..$b');
    a = b = n;
  }
  runs.add(a == b ? '$a' : '$a..$b');
  return named('$word ${runs.join(', ')}');
}
