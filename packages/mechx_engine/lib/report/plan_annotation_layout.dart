/// R6 — ONE annotation layout for the plan exporters (golden rule 5).
///
/// The plan PDF (points) and the plan DXF (model millimetres) used to each run
/// their own copy of the label pipeline with their own marks: the PDF printed
/// 9 pt text beside 14 pt glyphs while the DXF printed 2.5 mm text beside
/// world-sized glyphs, so the shared placer saw a different text-to-geometry
/// ratio in each format and made different choices — the same run tag was
/// two lines in the PDF and one in the DXF.
///
/// [layoutPlanAnnotations] is now the single source: every annotation size is
/// a PAPER dimension (millimetres on the plotted sheet, below), each exporter
/// passes its own sheet-pixel → output map plus its output units per paper
/// millimetre, and the layout places the setting-out grid marks, the UP/DN
/// riser marks, the riser tie dimensions and every run / riser / equipment
/// tag in that output space. At the same plotted scale the two maps differ by
/// a pure similarity, and the placer reads only geometry-to-text ratios, so
/// the PDF and the DXF make the SAME line split and the SAME slot choice.
///
/// Pure (Flutter-free) and deterministic given the network's emission order.
library;

import 'dart:math' as math;

import '../network/network.dart';
import '../network/run_chain.dart'
    show compareRunsGeometrically, isBendNode, runBendChains, runChainOf;
import '../sizing/drainage_advisory.dart' show laidGravitySlope;
import '../sizing/network_sizing.dart' show EdgeSizing, sameBentPipeLegs;
import '../units.dart' show Length;
import 'drawing_chrome.dart'
    show LabelBox, PlanKnockout, helveticaTextWidth, kUprightAngleTolRad;
import 'drawing_strings.dart';
import 'line_weights.dart' show PlanLineClass;
import 'plan_detail.dart';
import 'plan_setting_out.dart';
import 'plan_symbols.dart';
import 'riser_tags.dart' show riserServiceCode;
import 'symbol_library.dart' show kSymbolPlanPaperMm;

export 'plan_setting_out.dart';

/// Drawing review R1 — the radius of a detail bubble (5 mm) and the height
/// of its letter (4 mm).
const double kPlanDetailBubbleMm = 5;
const double kPlanDetailLetterMm = 4;

/// Plotted box of an equipment / fixture glyph (14 pt) — consultant-draft
/// round I: the symbol table's stated paper size ([kSymbolPlanPaperMm]).
const double kPlanGlyphSizeMm = kSymbolPlanPaperMm;

/// Gap from a riser marker to its UP/DN mark and to its tag (8 pt).
const double kPlanRiserTagGapMm = 8 * kPlanPaperMmPerPt;

/// Gap from an equipment glyph's centre to its tag (10 pt).
const double kPlanEquipmentTagGapMm = 10 * kPlanPaperMmPerPt;

/// Consultant-draft round C (2026-11-28) — inline service letters: the
/// shortest PAPER run (mm) that carries its service code in a gap of the
/// line, the paper spacing between codes along a long run, and the clear
/// pad each side of the code inside the gap (× text size).
const double kPlanInlineCodeMinRunMm = 25;
const double kPlanInlineCodeSpacingMm = 60;
const double kPlanInlineCodeGapPadFactor = 0.3;

/// Consultant-draft round F — the clear margin (text heights) an inline code
/// keeps ALONG its run from every placed tag and text box, beyond the gap
/// pad its box already carries (glyph to tag at least 0.5 text heights).
const double kPlanInlineCodeTextMarginFactor = 0.2;

/// Consultant-draft round F — the margin ACROSS the run (beyond the code's
/// own 0.55 text-height half box, which clears its cap by only 0.19 — a
/// tag's descender, about 0.21, used to touch the code): with it the
/// descender stays about 0.3 text heights off the code's glyphs.
const double kPlanInlineCodeTextMarginAcrossFactor = 0.3;

/// Consultant-draft round F — the across margin of the fallback pass (a
/// service with no code yet on the sheet): the code's glyphs still keep
/// about 0.13 text heights off a tag's descender.
const double kPlanInlineCodeFallbackMarginAcrossFactor = 0.15;

/// Consultant-draft round C — the last-resort stations (fractions of the
/// run) tried once by a run none of whose regular stations was clear.
const List<double> kPlanInlineCodeLastResortStations = [
  0.2,
  0.45,
  0.55,
  0.8,
  0.15,
  0.3,
  0.7,
  0.85
];

/// Consultant-draft round C — the code's cap-height centre sits ON the run:
/// its baseline is this many text sizes below the line (Helvetica capitals
/// stand 0.72 em, so ±0.36 em about the line).
const double kPlanInlineCodeBaselineFactor = 0.36;

/// Consultant-draft round C — one inline service code on a single-line plan
/// run: the edge it names, the text's baseline START ([x], [y]) and its
/// upright rotation ([angleDeg], CCW, y-up), the [text]
/// (`riserServiceCode`) and [textSize] in output units, and the gap the run
/// leaves for it as fractions [t0]..[t1] of the run from its `fromId` end
/// (frame-free, so the PDF and the DXF cut the same gap).
class PlanInlineCode {
  final String edgeId;
  final double x;
  final double y;
  final double angleDeg;
  final String text;
  final double textSize;
  final double t0;
  final double t1;
  const PlanInlineCode({
    required this.edgeId,
    required this.x,
    required this.y,
    required this.angleDeg,
    required this.text,
    required this.textSize,
    required this.t0,
    required this.t1,
  });
}

/// Consultant-draft round C — the pieces a single-line run from ([ax], [ay])
/// to ([bx], [by]) is stroked in, leaving each of [codes]' gaps open (the
/// codes' `t0..t1` fractions, measured from the a end). No code ⇒ the one
/// whole segment. The ONE helper the plan PDF and the plan DXF stroke from.
List<LabelSegment> planRunSegmentsWithGaps(
    double ax, double ay, double bx, double by, List<PlanInlineCode> codes) {
  if (codes.isEmpty) return [(x1: ax, y1: ay, x2: bx, y2: by)];
  final gaps = [
    for (final c in codes) (math.max(0.0, c.t0), math.min(1.0, c.t1)),
  ]..sort((p, q) => p.$1.compareTo(q.$1));
  final out = <LabelSegment>[];
  var t = 0.0;
  // The run's own end points are kept exact (no `a + (b − a) · 1` drift).
  ({double x, double y}) at(double f) => f <= 0
      ? (x: ax, y: ay)
      : f >= 1
          ? (x: bx, y: by)
          : (x: ax + (bx - ax) * f, y: ay + (by - ay) * f);
  for (final (g0, g1) in gaps) {
    if (g0 > t) {
      final p = at(t), q = at(g0);
      out.add((x1: p.x, y1: p.y, x2: q.x, y2: q.y));
    }
    if (g1 > t) t = g1;
  }
  if (t < 1) {
    final p = at(t), q = at(1);
    out.add((x1: p.x, y1: p.y, x2: q.x, y2: q.y));
  }
  return out;
}

/// How the plan PDF plots a sheet (R6): its standard plotted-scale
/// denominator (`1 : N`) and the sheet area OUTSIDE its drawing frame + title
/// block, as axis-aligned boxes in SHEET PIXELS (y-down). The plan DXF takes
/// it so its annotations size to the same paper dimensions and dodge the same
/// sheet limits as the PDF's.
class PlanSheetPlot {
  final int scaleDenominator;
  final List<LabelBox> occupiedPx;

  /// Drawing backlog L-1 (2026-11-13) — the plan PDF's page frame for this
  /// sheet. When present the DXF lays its annotations out ONCE in the PDF's
  /// page-point frame (the same `map`, occupied boxes, grid extent and duct
  /// widths) and maps the placed geometry into model millimetres
  /// ([mapPlanAnnotations]), so both formats draw one placement result —
  /// the same slots, keys and overlap stamp — instead of two layouts whose
  /// floating-point ties could break differently. Null ⇒ the DXF's own
  /// model-mm layout (legacy callers).
  final PlanPageFrame? frame;
  const PlanSheetPlot(
      {required this.scaleDenominator, this.occupiedPx = const [], this.frame});
}

/// Drawing backlog L-1 — the plan PDF's page geometry for one sheet: sheet
/// px → page points is `x' = offX + (x − minX) · scale`, `y' = (pageH − offY)
/// − (y − minY) · scale` (y-up); [occupiedPt] is the PDF's own occupied list
/// (frame strips, title block, legend…, then the extra px boxes mapped the
/// same way); [extent] the fit extent in sheet px (the grid extent);
/// [pointsPerMeter] the true-width duct rule's basis (null: NTS).
class PlanPageFrame {
  final double offX, offY, minX, minY, scale, pageH;
  final double? pointsPerMeter;
  final List<LabelBox> occupiedPt;
  final ({double minX, double minY, double maxX, double maxY}) extent;

  /// Consultant-draft round H — the right-hand strip room a pipe-key table
  /// takes when it fits there (page points, y-up); null ⇒ none.
  final LabelBox? keyStripPt;

  /// Round K fix — the sheet viewport (page points, y-up) every pipe-key
  /// block stays inside; null ⇒ unbounded (an unframed sheet).
  final LabelBox? viewportPt;
  const PlanPageFrame({
    required this.offX,
    required this.offY,
    required this.minX,
    required this.minY,
    required this.scale,
    required this.pageH,
    required this.pointsPerMeter,
    required this.occupiedPt,
    required this.extent,
    this.keyStripPt,
    this.viewportPt,
  });

  double tx(double x) => offX + (x - minX) * scale;
  double ty(double y) => (pageH - offY) - (y - minY) * scale;
}

/// Drawing backlog L-1 — [a] placed in one frame, re-expressed in another by
/// the uniform map `X = ox + k·x`, `Y = oy + k·y` (k > 0: both frames y-up,
/// so angles are unchanged); every length (text size, radii) scales by k.
/// The sheet-pixel anchors and counts are frame-free and kept as they are.
PlanAnnotations mapPlanAnnotations(PlanAnnotations a,
    {required double k, required double ox, required double oy}) {
  double fx(double x) => ox + k * x;
  double fy(double y) => oy + k * y;
  LabelSegment seg(LabelSegment s) =>
      (x1: fx(s.x1), y1: fy(s.y1), x2: fx(s.x2), y2: fy(s.y2));
  PlacedLabelLine line(PlacedLabelLine l) =>
      (text: l.text, x: fx(l.x), y: fy(l.y));
  ({double x, double y})? pt(({double x, double y})? p) =>
      p == null ? null : (x: fx(p.x), y: fy(p.y));
  final kt = a.keyTable;
  return PlanAnnotations(
    grid: [
      for (final g in a.grid)
        PlanGridMark(g.label, g.isColumn, seg(g.line), fx(g.bubbleX),
            fy(g.bubbleY), g.bubbleR * k, g.textSize * k),
    ],
    upDown: [
      for (final m in a.upDown)
        PlanUpDownMark(m.text, fx(m.x), fy(m.y), m.textSize * k),
    ],
    ties: [
      for (final t in a.ties)
        PlanTieDimension(
          axisExtension:
              t.axisExtension == null ? null : seg(t.axisExtension!),
          riserExtension:
              t.riserExtension == null ? null : seg(t.riserExtension!),
          dimension: seg(t.dimension),
          ticks: [for (final s in t.ticks) seg(s)],
          text: t.text,
          textX: fx(t.textX),
          textY: fy(t.textY),
          textSize: t.textSize * k,
          angleDeg: t.angleDeg,
          anchorId: t.anchorId,
          kind: t.kind,
        ),
    ],
    labels: [
      for (final l in a.labels)
        PlanPlacedLabel(
          l.kind,
          l.id,
          LeaderedLabelPlacement(
            x: fx(l.placement.x),
            y: fy(l.placement.y),
            angleDeg: l.placement.angleDeg,
            leaderAnchor: pt(l.placement.leaderAnchor),
            leaderEnd: pt(l.placement.leaderEnd),
            lines: [for (final x in l.placement.lines) line(x)],
            keyCircle: l.placement.keyCircle == null
                ? null
                : (
                    x: fx(l.placement.keyCircle!.x),
                    y: fy(l.placement.keyCircle!.y),
                    r: l.placement.keyCircle!.r * k,
                  ),
          ),
          l.textSize * k,
        ),
    ],
    keyTable: kt == null
        ? null
        : PlanKeyTable([for (final x in kt.texts) line(x)],
            [for (final s in kt.rules) seg(s)], kt.textSize * k,
            blocks: [
              for (final b in kt.blocks)
                (
                  minX: math.min(fx(b.minX), fx(b.maxX)),
                  minY: math.min(fy(b.minY), fy(b.maxY)),
                  maxX: math.max(fx(b.minX), fx(b.maxX)),
                  maxY: math.max(fy(b.minY), fy(b.maxY)),
                ),
            ]),
    overlapCount: a.overlapCount,
    marks: PlanMarks(
      lines: [
        for (final l in a.marks.lines)
          PlanMarkLine(fx(l.x1), fy(l.y1), fx(l.x2), fy(l.y2),
              dashed: l.dashed, heavy: l.heavy, fine: l.fine),
      ],
      circles: [
        for (final c in a.marks.circles)
          PlanMarkCircle(fx(c.cx), fy(c.cy), c.r * k, filled: c.filled),
      ],
      texts: [
        for (final t in a.marks.texts)
          PlanMarkText(fx(t.x), fy(t.y), t.size * k, t.text),
      ],
    ),
    unresolvedAnchorsPx: a.unresolvedAnchorsPx,
    elementAnchorsPx: a.elementAnchorsPx,
    optionalPlaced: a.optionalPlaced,
    optionalSkipped: a.optionalSkipped,
    inlineCodes: [
      for (final c in a.inlineCodes)
        PlanInlineCode(
          edgeId: c.edgeId,
          x: fx(c.x),
          y: fy(c.y),
          angleDeg: c.angleDeg,
          text: c.text,
          textSize: c.textSize * k,
          t0: c.t0,
          t1: c.t1,
        ),
    ],
    rooms: [
      for (final r in a.rooms)
        PlanRoomLabel(
          name: r.name,
          nameX: fx(r.nameX),
          nameY: fy(r.nameY),
          nameSize: r.nameSize * k,
          area: r.area,
          areaX: fx(r.areaX),
          areaY: fy(r.areaY),
          areaSize: r.areaSize * k,
        ),
    ],
    settingOutSkipped: a.settingOutSkipped,
  );
}

/// What a placed tag annotates.
enum PlanLabelKind { run, riser, equipment }

/// One placed tag: what it labels ([kind] + [id] — the edge id for a run or
/// riser, the node id for equipment), its placement (lines, rotation, leader)
/// and its text height in output units.
class PlanPlacedLabel {
  final PlanLabelKind kind;
  final String id;
  final LeaderedLabelPlacement placement;
  final double textSize;
  const PlanPlacedLabel(this.kind, this.id, this.placement, this.textSize);
}

/// A riser UP/DN mark: [text] with its baseline START at ([x], [y]).
class PlanUpDownMark {
  final String text;
  final double x;
  final double y;
  final double textSize;
  const PlanUpDownMark(this.text, this.x, this.y, this.textSize);
}

/// The whole annotation layout of one plan sheet, in the caller's output
/// space (y-up).
class PlanAnnotations {
  final List<PlanGridMark> grid;
  final List<PlanUpDownMark> upDown;
  final List<PlanTieDimension> ties;
  final List<PlanPlacedLabel> labels;

  /// Drawing-review D5 — the sheet's KETERANGAN PIPA / PIPE KEY table (null
  /// when no tag had to be keyed).
  final PlanKeyTable? keyTable;

  /// Round 24 — annotations that could only be placed OVERPRINTING something
  /// (the density limit of the sheet: no clear slot existed). The exporters
  /// print [planOverlapWarning] on the sheet when this is non-zero, so an
  /// illegible sheet is never issued as if it were clean.
  final int overlapCount;

  /// Drawing review R1 — the detail boundaries + bubbles (and a detail
  /// sheet's viewport frames / captions / scale bars), in output units.
  final PlanMarks marks;

  /// Drawing review R1 — the SHEET-PIXEL anchor of every annotation counted
  /// in [overlapCount] (the seeds of the detail clusters).
  final List<({double x, double y})> unresolvedAnchorsPx;

  /// Drawing review R1 — the sheet-pixel anchor of every annotated element
  /// on the floor (runs at their mid-point, nodes, riser markers).
  final List<({double x, double y})> elementAnchorsPx;

  /// Fix round 6 part 4 — of the OPTIONAL tags (a coarse detail window's
  /// margin), how many found a legal spot and printed, and how many were
  /// skipped (left as plan context; never keyed nor counted).
  final int optionalPlaced;
  final int optionalSkipped;

  /// Consultant-draft round C — the inline service codes placed in gaps of
  /// the single-line runs (empty unless `inlineServiceCodes`), placed LAST:
  /// nothing above moves for them.
  final List<PlanInlineCode> inlineCodes;

  /// Round K — the room labels (empty unless `settingOut`), placed after
  /// the inline codes; never counted, never keyed.
  final List<PlanRoomLabel> rooms;

  /// Round K — setting-out dimensions that found no legal side / station
  /// and were omitted (a diagnostic; never an overlap).
  final int settingOutSkipped;
  const PlanAnnotations(
      {this.grid = const [],
      this.upDown = const [],
      this.ties = const [],
      this.labels = const [],
      this.overlapCount = 0,
      this.keyTable,
      this.marks = PlanMarks.empty,
      this.unresolvedAnchorsPx = const [],
      this.elementAnchorsPx = const [],
      this.optionalPlaced = 0,
      this.optionalSkipped = 0,
      this.inlineCodes = const [],
      this.rooms = const [],
      this.settingOutSkipped = 0});
}

/// Consultant-draft round F — the KNOCKOUT quads of [ann] in its own output
/// frame (y-up): the pipe-key table (title, rules and text, one box), every
/// placed tag line and key circle, the UP/DN marks, the tie figures, the
/// detail captions / bubble letters and the inline service codes, each
/// grown by [padFactor] text heights. Both plan writers cut the screened
/// background away under these ([pdfVectorUnderlayOps] /
/// [dxfUnderlayEntities]), so no annotation reads struck through. Pure.
///
/// Round K — a tie figure's quad follows its rotation (a setting-out figure
/// on a vertical dimension reads at 90°), the room labels are knockouts
/// too, and both plan writers also cut the setting-out GRID lines away
/// under every quad. A grid bubble is not a knockout: its own line ends
/// short of it.
List<PlanKnockout> planKnockoutQuads(PlanAnnotations ann,
    {double padFactor = 0.15}) {
  final out = <PlanKnockout>[];
  void textQuad(String text, double x, double y, double ts, double angleDeg) {
    if (text.trim().isEmpty) return;
    final a = angleDeg * math.pi / 180;
    final ca = math.cos(a), sa = math.sin(a);
    final p = padFactor * ts;
    final w = helveticaTextWidth(text, ts);
    final u0 = -p, u1 = w + p, v0 = -0.25 * ts - p, v1 = 0.8 * ts + p;
    (double, double) at(double u, double v) =>
        (x + ca * u - sa * v, y + sa * u + ca * v);
    out.add([at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)]);
  }

  void box(double x0, double y0, double x1, double y1) =>
      out.add([(x0, y0), (x1, y0), (x1, y1), (x0, y1)]);

  // Round K-7 — one box per BLOCK of the pipe-key table. A split table's
  // blocks stand anywhere on the sheet; one box round all of them would cut
  // the background and the grid away under the whole drawing between them.
  final kt = ann.keyTable;
  if (kt != null && (kt.rules.isNotEmpty || kt.texts.isNotEmpty)) {
    final p = padFactor * kt.textSize;
    final blocks = kt.blocks.isNotEmpty
        ? kt.blocks
        : [planKeyTableExtent(kt.texts, kt.rules, kt.textSize)];
    for (final b in blocks) {
      box(b.minX - p, b.minY - p, b.maxX + p, b.maxY + p);
    }
  }
  for (final l in ann.labels) {
    for (final line in l.placement.lines) {
      textQuad(line.text, line.x, line.y, l.textSize, l.placement.angleDeg);
    }
    final kc = l.placement.keyCircle;
    if (kc != null) box(kc.x - kc.r, kc.y - kc.r, kc.x + kc.r, kc.y + kc.r);
  }
  for (final m in ann.upDown) {
    textQuad(m.text, m.x, m.y, m.textSize, 0);
  }
  for (final t in ann.ties) {
    textQuad(t.text, t.textX, t.textY, t.textSize, t.angleDeg);
  }
  // Round K — the room labels (both lines).
  for (final r in ann.rooms) {
    textQuad(r.name, r.nameX, r.nameY, r.nameSize, 0);
    if (r.area != null) textQuad(r.area!, r.areaX, r.areaY, r.areaSize, 0);
  }
  for (final t in ann.marks.texts) {
    textQuad(t.text, t.x, t.y, t.size, 0);
  }
  for (final c in ann.inlineCodes) {
    textQuad(c.text, c.x, c.y, c.textSize, c.angleDeg);
  }
  return out;
}

/// Round 24 — the minimum PAPER width (mm) at which a sized duct is drawn
/// true-width double-line; narrower it keeps the single band-stroke centre
/// line (two lines closer than ~1 mm on paper fuse into one heavy stroke).
const double kPlanDuctDoubleLineMinMm = 1.0;

/// Round 24 — the true PLAN width of a sized AIR run in metres (a rectangular
/// duct's W, a round duct's Ø); null for a pipe or an unsized edge. Pure; the
/// ONE source both plan exporters draw the double-line duct from.
double? planDuctWidthM(EdgeSizing? s) {
  if (s == null || !s.service.isAir) return null;
  final w = s.isRectangular ? s.width!.meters : s.diameter.meters;
  return w > 0 && w.isFinite ? w : null;
}

/// Round 24 — the two outline lines of a true-width run (a→b) offset ±[half]
/// perpendicular to it, in the caller's output space. Pure.
List<LabelSegment> planDoubleLineOutline(
    double ax, double ay, double bx, double by, double half) {
  final dx = bx - ax, dy = by - ay;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len <= 0 || !(half > 0)) return const [];
  final nx = -dy / len * half, ny = dx / len * half;
  return [
    (x1: ax + nx, y1: ay + ny, x2: bx + nx, y2: by + ny),
    (x1: ax - nx, y1: ay - ny, x2: bx - nx, y2: by - ny),
  ];
}

/// Fix round 4 (R3) — the two arms of the A5 flow chevron the plan PDF /
/// DXF draw on a sized, oriented run from ([ux], [uy]) (upstream) to
/// ([dx], [dy]): an open chevron at the 2/3 point, [arm] long, 0.75 × [arm]
/// either side of the run — the exporters' own geometry. Empty when the run
/// is not longer than [minLen] (no chevron is drawn). Pure.
List<LabelSegment> planFlowChevronArms(
    double ux, double uy, double dx, double dy,
    {required double minLen, required double arm}) {
  final len = math.sqrt((dx - ux) * (dx - ux) + (dy - uy) * (dy - uy));
  if (!(len > minLen)) return const [];
  final dirx = (dx - ux) / len, diry = (dy - uy) / len;
  final perpx = -diry, perpy = dirx;
  final atx = ux + dirx * (len * 2 / 3), aty = uy + diry * (len * 2 / 3);
  final tipx = atx + dirx * (arm * 0.5), tipy = aty + diry * (arm * 0.5);
  final backx = tipx - dirx * arm, backy = tipy - diry * arm;
  return [
    for (final sgn in const [1.0, -1.0])
      (
        x1: backx + sgn * perpx * (arm * 0.75),
        y1: backy + sgn * perpy * (arm * 0.75),
        x2: tipx,
        y2: tipy,
      ),
  ];
}

/// Round 24 — the on-sheet warning a plan exporter prints when [overlapCount]
/// annotations could not be placed clear (null when there are none). One
/// text for the PDF and the DXF. Round N-4 — in the sheet's [language]
/// (`ID / EN` on a bilingual set, [DrawingStrings.stamp]).
String? planOverlapWarning(int overlapCount,
        {DrawingLanguage language = kDefaultDrawingLanguage}) =>
    overlapCount <= 0
        ? null
        : DrawingStrings(language)
            .stamp(DwgText.warnOverlap, {'n': '$overlapCount'});

/// Round L-6 — the bent pipes a plan TAGS AS ONE: every bend chain
/// (`runChainOf`) of two or more legs whose legs all have a known length in
/// [edgeLengths], the same tag in [edgeTags] and the same sized bore / W x H
/// in [sizing]. A chain with a leg that differs (a hand-sized leg, an
/// unmeasured leg, a size change at a vertex) is not one pipe on paper and
/// is left out. Ordered by the node list (never by id).
List<List<String>> planUniformBentPipes({
  required Network net,
  required Map<String, Length> edgeLengths,
  Map<String, EdgeSizing> sizing = const {},
  Map<String, String>? edgeTags,
}) {
  final out = <List<String>>[];
  final seen = <String>{};
  for (final n in net.nodes) {
    if (!isBendNode(net, n.id)) continue;
    final first = net.edgesAt(n.id).first;
    if (seen.contains(first.id)) continue;
    final chain = runChainOf(net, first);
    seen.addAll(chain.edgeIds);
    if (chain.edgeIds.length < 2) continue;
    final head = chain.edgeIds.first;
    final headEdge = net.edgeById(head)!;
    // Round L fix — the ONE same-pipe test the riser uses too
    // ([sameBentPipeLegs]: products, hand size, sized bore / section).
    if (chain.edgeIds.every((id) =>
        edgeLengths[id] != null &&
        edgeTags?[id] == edgeTags?[head] &&
        sameBentPipeLegs(
            net.edgeById(id)!, headEdge, sizing[id], sizing[head]))) {
      out.add(chain.edgeIds);
    }
  }
  return out;
}

/// Round L-6 — the lengths a PLAN prints: a bent pipe states its DEVELOPED
/// length. Every leg of a pipe in [planUniformBentPipes] maps to the SUM
/// over its legs, so every leg composes the identical tag text and the pipe
/// is tagged once ([planChainSilencedTagIds]). Every other run and every
/// riser keeps its own length. A network without bends returns [edgeLengths]
/// itself (identical).
///
/// Call this ONCE on the true network, before the plan / detail exporters:
/// a detail window clips the network (a tee can look like a bend there), so
/// the exporters never sum legs themselves.
Map<String, Length> planDevelopedEdgeLengths({
  required Network net,
  required Map<String, Length> edgeLengths,
  Map<String, EdgeSizing> sizing = const {},
  Map<String, String>? edgeTags,
}) {
  Map<String, Length>? out;
  for (final legs in planUniformBentPipes(
      net: net, edgeLengths: edgeLengths, sizing: sizing, edgeTags: edgeTags)) {
    final sum = legs.fold(0.0, (s, id) => s + edgeLengths[id]!.meters);
    out ??= {...edgeLengths};
    for (final id in legs) {
      out[id] = Length(sum);
    }
  }
  return out ?? edgeLengths;
}

/// Round L-6 — the centreline SET-OUT label a plan prints for a bent pipe:
/// [labels] (the per-run `runCentrelineLabels`) with every leg of a pipe in
/// [planUniformBentPipes] carrying the label of the WHOLE pipe. A bend
/// minted by the one bend rule (`bendNodeBetween`) keeps the pipe's vertical
/// leg on ONE leg and every leg at one hanging height, so the legs print the
/// same `CL +h.hh` and at most one adds `drop d.dd m`: the pipe's label is
/// that one (the straight run's own label). A pipe whose legs disagree on
/// the hanging height, carry more than one drop, or include an unlabelled
/// leg (a hand-drawn rise over a ceiling vertex, a level that cannot be set
/// out) keeps each leg's own label. Gravity pipes have no label. No bent
/// pipe ⇒ [labels] itself (identical).
Map<String, String> planBentPipeElevationLabels({
  required Network net,
  required Map<String, String> labels,
  required Map<String, Length> edgeLengths,
  Map<String, EdgeSizing> sizing = const {},
  Map<String, String>? edgeTags,
}) {
  // Round N-4 — the drop clause in either drawing language.
  int dropAt(String l) => DrawingStrings.dropClauseIndex(l);
  Map<String, String>? out;
  for (final legs in planUniformBentPipes(
      net: net, edgeLengths: edgeLengths, sizing: sizing, edgeTags: edgeTags)) {
    if (!legs.every(labels.containsKey)) continue;
    String base(String l) {
      final i = dropAt(l);
      return i < 0 ? l : l.substring(0, i);
    }

    final first = base(labels[legs.first]!);
    if (!legs.every((id) => base(labels[id]!) == first)) continue;
    final dropped = [
      for (final id in legs)
        if (dropAt(labels[id]!) >= 0) labels[id]!,
    ];
    if (dropped.length > 1) continue;
    final pipe = dropped.isEmpty ? first : dropped.single;
    if (legs.every((id) => labels[id] == pipe)) continue;
    out ??= {...labels};
    for (final id in legs) {
      out[id] = pipe;
    }
  }
  return out ?? labels;
}

/// A label to place for an edge: the one-line [text] + the optional two-line
/// [split] form (both from the shared composers).
typedef PlanEdgeLabelText = ({String text, List<String>? split});

/// Round 10 (mech-drawing-props-1) — the ONE label-composition rule both plan
/// exporters call, so the PDF and the DXF of one issued sheet tag exactly the
/// same edges with exactly the same text. Every edge (run or riser, sized or
/// NOT) is composed through [composePlanEdgeLabel] /
/// [composePlanEdgeLabelLines]: an unsized run still carries its tag + its
/// take-off length (the DXF used to skip it, so one missing label shifted
/// every later greedy slot choice and the two formats disagreed). An edge with
/// nothing to say (no tag, size, length or CL) gets no label.
///
/// [sizeText] gives an edge's printed size (null = unsized); [lengthOf] its
/// real length (null = unknown — never fabricated); [gravitySlope] the laid
/// fall a gravity RUN prints (`1:100`, G5).
Map<String, PlanEdgeLabelText> composePlanEdgeLabels({
  required Network net,
  required String? Function(NetEdge e) sizeText,
  required Length? Function(NetEdge e) lengthOf,
  Map<String, String>? edgeTags,
  Map<String, String>? edgeElevationLabels,
  double? gravitySlope,
  double? Function(NetEdge e)? diameterMmOf,
}) {
  final out = <String, PlanEdgeLabelText>{};
  for (final e in net.edges) {
    final size = sizeText(e);
    final len = lengthOf(e);
    final lenText =
        (len != null && len.meters > 0) ? planLengthLabel(len) : null;
    final elev = edgeElevationLabels?[e.id];
    final slope = (e.kind == EdgeKind.run &&
            e.service.regime == FlowRegime.gravity &&
            gravitySlope != null)
        // Round 33 — the fall the run is LAID at (a ≤ DN65 drainage branch
        // never prints flatter than its 1:50 minimum).
        ? gravitySlopeLabel(
            laidGravitySlope(e, gravitySlope, diameterMmOf?.call(e)))
        : null;
    final text = composePlanEdgeLabel(
      tag: edgeTags?[e.id],
      size: size,
      length: lenText,
      elevation: elev,
      slope: slope,
    );
    if (text == null) continue;
    out[e.id] = (
      text: text,
      split: composePlanEdgeLabelLines(
        tag: edgeTags?[e.id],
        size: size,
        length: lenText,
        elevation: elev,
        slope: slope,
      ),
    );
  }
  return out;
}

/// Lay out every annotation of the plan sheet ([sheetId], [floorIndex]) —
/// see the library note. [map] takes a sheet-pixel point to the output space
/// (y-up, axis-aligned, uniform scale); [unitsPerMm] is the output units per
/// PAPER millimetre at the sheet's plotted scale (PDF: 72/25.4; DXF: the
/// plotted-scale denominator N, model mm per paper mm). [edgeLabels] maps an
/// edge id to its composed label (runs and risers; absent ⇒ unlabelled);
/// [nodeTags] the equipment tags. With [grid] + [gridExtentPx] (the sheet-px
/// extent the axes span) the setting-out grid is laid out, and with a real
/// [metersPerPixel] too the per-riser tie dimensions. [occupied] seeds hard
/// no-go boxes in output units (a PDF's frame strips + title block).
/// [runHalfWidths] (edge id → half the drawn width in output units) registers
/// a true-width duct's double-line outline as linework (Round 24).
///
/// Order (greedy, deterministic): hard marks first (runs, glyphs, grid, riser
/// markers), then the UP/DN marks (each tries the four quadrants about its
/// marker and takes the first clear of runs, marks and grid lines — R6), the
/// tie dimensions, then the run tags, equipment tags and riser tags. Two risers
/// that print the IDENTICAL tag (or mark) at the same marker print it ONCE.
/// Round L-4 — the run legs whose plan tag is NOT printed because the bent
/// pipe they belong to is tagged once: for every bend chain (`runChainOf`)
/// with two or more legs, all on the floor ([onFloor] both ends) and all
/// carrying the IDENTICAL tag text in [edgeLabels], every leg but the
/// LONGEST on plan (ties: the geometrically smallest,
/// `compareRunsGeometrically` — never an id) is returned. A chain whose legs
/// differ (a hand-sized leg, a leg off the floor, an untagged leg) keeps
/// every tag. Empty for a floor without bend nodes, so a bend-free drawing
/// is byte-identical.
Set<String> planChainSilencedTagIds({
  required Network net,
  required Map<String, PlanEdgeLabelText> edgeLabels,
  required bool Function(NetNode n) onFloor,
}) {
  final out = <String>{};
  final seen = <String>{};
  for (final n in net.nodes) {
    if (!onFloor(n) || !isBendNode(net, n.id)) continue;
    final first = net.edgesAt(n.id).first;
    if (seen.contains(first.id)) continue;
    final chain = runChainOf(net, first);
    seen.addAll(chain.edgeIds);
    String? text;
    var same = true;
    NetEdge? keep;
    var keepLen = -1.0;
    for (final id in chain.edgeIds) {
      final e = net.edgeById(id);
      final l = edgeLabels[id];
      final a = e == null ? null : net.nodeById(e.fromId);
      final b = e == null ? null : net.nodeById(e.toId);
      if (e == null ||
          l == null ||
          a == null ||
          b == null ||
          !onFloor(a) ||
          !onFloor(b) ||
          (text != null && l.text != text)) {
        same = false;
        break;
      }
      text = l.text;
      final len = runPixelLength(e, net);
      final tie = keep != null && (len - keepLen).abs() <= 1e-9 * keepLen;
      if (keep == null ||
          (!tie && len > keepLen) ||
          (tie && compareRunsGeometrically(e, keep, net) < 0)) {
        keep = e;
        keepLen = len;
      }
    }
    if (!same || keep == null) continue;
    for (final id in chain.edgeIds) {
      if (id != keep.id) out.add(id);
    }
  }
  return out;
}

PlanAnnotations layoutPlanAnnotations({
  required Network net,
  required String sheetId,
  required int floorIndex,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required Map<String, PlanEdgeLabelText> edgeLabels,
  Map<String, String>? nodeTags,
  ReferenceGrid? grid,
  ({double minX, double minY, double maxX, double maxY})? gridExtentPx,
  double? metersPerPixel,
  List<LabelBox> occupied = const [],
  Map<String, double> runHalfWidths = const {},
  bool keyedLabels = true,
  List<PlanDetailCallout> details = const [],
  PlanMarks extraMarks = PlanMarks.empty,
  Set<String> unlabelledIds = const {},
  Set<String> optionalLabelIds = const {},
  List<LabelBox> keyTableAvoidPx = const [],
  // Round O fix — the sheet-px extent an architectural background draws:
  // the key table stands clear of it when a spot exists (a soft rule).
  LabelBox? keyTableBackgroundPx,
  // Round K fix — the strokes that background draws (sheet px), and the
  // sheet viewport (output units) every key-table block stays inside.
  List<(double, double, double, double)> keyTableBackgroundInkPx = const [],
  LabelBox? keyTableViewport,
  Map<String, String> flowFromIds = const {},
  bool inlineServiceCodes = false,
  bool inlineCodesOnePerChain = false,
  DrawingLanguage language = kDefaultDrawingLanguage,
  LabelBox? keyTableStrip,
  // Round K — setting-out. [settingOut] retires the legacy riser ties (so
  // nothing of them is counted) and, unless [settingOutProbe] (a
  // layout-only probe: the pass is never counted, keyed or used to seed a
  // detail), runs the final optional pass: the labels of [rooms], then the
  // dimensions to the grid ([lineClasses]: each run's presentation class —
  // only a MAIN run may carry one).
  bool settingOut = false,
  bool settingOutProbe = false,
  List<PlanRoomTag> rooms = const [],
  Map<String, PlanLineClass> lineClasses = const {},
  // Round K-5 — a sheet of WINDOWS (a detail sheet): each window's grid
  // lines and inside bubbles are hard marks (always, like a plan's grid),
  // and with [settingOut] its labelled elements are dimensioned to the
  // window's own axes, every figure from the source sheet. Empty ⇒ the plan
  // rule ([grid]) alone.
  List<PlanGridWindow> gridWindows = const [],
}) {
  // Drawing review R1 — an element anchored inside a detail boundary is
  // labelled on the detail sheet only (its symbol and pipes stay here).
  bool inDetail(double xPx, double yPx) =>
      details.any((d) => !d.keyed && d.containsPx(xPx, yPx));
  // Drawing backlog I-3 (a) — an element anchored inside a KEYED cluster is
  // tagged with a key circle straight away (its full tag reads in the key
  // table), so the cluster reads on the plan without a detail sheet.
  bool inKeyed(double xPx, double yPx) =>
      details.any((d) => d.keyed && d.containsPx(xPx, yPx));
  final unresolvedAt = <({double x, double y})>[];
  final anchors = <({double x, double y})>[];
  // Drawing-review D5 — tags that find no legal slot are keyed.
  final keys = keyedLabels ? PlanKeyRegistry() : null;
  bool onFloor(NetNode n) => n.sheetId == sheetId && n.floorIndex == floorIndex;
  final u = unitsPerMm;
  final ts = kPlanLabelTextMm * u;
  final layout = PlanLabelLayout(boxes: [...occupied]);

  // ── Hard marks: runs, node glyphs, grid, riser markers ────────────────────
  for (final e in net.edges) {
    if (e.kind != EdgeKind.run) continue;
    final a = net.nodeById(e.fromId);
    final c = net.nodeById(e.toId);
    if (a == null || c == null || !onFloor(a) || !onFloor(c)) continue;
    final pa = map(a.x, a.y), pc = map(c.x, c.y);
    layout.addRun(e.id, pa.x, pa.y, pc.x, pc.y);
    // Round 24 — a true-width (double-line) duct's two outline lines are
    // linework other tags must clear (its own tag may sit between them).
    final hw = runHalfWidths[e.id];
    if (hw != null && hw > 0) {
      for (final o in planDoubleLineOutline(pa.x, pa.y, pc.x, pc.y, hw)) {
        layout.addRun(e.id, o.x1, o.y1, o.x2, o.y2, outline: true);
      }
    }
    // Fix round 4 (R3, 2026-11-13) — the run's flow chevron is its linework
    // too: unregistered, a foreign tag, an UP/DN mark or a key could print
    // across its arms.
    final up = flowFromIds[e.id];
    if (up != null && (up == a.id || up == c.id)) {
      final (pu, pd) = up == a.id ? (pa, pc) : (pc, pa);
      for (final arm in planFlowChevronArms(pu.x, pu.y, pd.x, pd.y,
          minLen: 30 * kPlanPaperMmPerPt * u, arm: 5 * kPlanPaperMmPerPt * u)) {
        layout.addRun(e.id, arm.x1, arm.y1, arm.x2, arm.y2);
      }
    }
  }
  for (final n in net.nodes) {
    if (!onFloor(n)) continue;
    final p = map(n.x, n.y);
    final r = (n.component != null || n.role == NodeRole.fixture
            ? kPlanGlyphClearMm
            : kPlanJunctionClearMm) *
        u;
    layout.addBox((minX: p.x - r, minY: p.y - r, maxX: p.x + r, maxY: p.y + r));
  }
  final ext = gridExtentPx;
  final gridMarks = [
    if (grid != null && !grid.isEmpty && ext != null)
      ...layoutGridMarks(
          grid: grid, extentPx: ext, map: map, unitsPerMm: u, layout: layout),
    if (gridWindows.isNotEmpty)
      ...layoutGridWindowMarks(
          windows: gridWindows, map: map, unitsPerMm: u, layout: layout),
  ];
  // Every on-floor riser endpoint, in emission order, with its UP/DN senses.
  final riserNodes = <String, List<String>>{};
  for (final e in net.edges) {
    if (e.kind == EdgeKind.run) continue;
    final a = net.nodeById(e.fromId);
    final c = net.nodeById(e.toId);
    if (a == null || c == null) continue;
    for (final n in [a, c]) {
      if (!onFloor(n)) continue;
      final senses = riserNodes.putIfAbsent(n.id, () => <String>[]);
      final other = n.id == a.id ? c : a;
      final sense =
          riserUpDown(hereFloor: n.floorIndex, otherFloor: other.floorIndex);
      // R6: two coincident risers rising the same way print ONE mark.
      if (sense != null && !senses.contains(sense)) senses.add(sense);
    }
  }
  final mr = kPlanRiserMarkerMm * u;
  for (final id in riserNodes.keys) {
    final n = net.nodeById(id)!;
    final p = map(n.x, n.y);
    layout.addBox(
        (minX: p.x - mr, minY: p.y - mr, maxX: p.x + mr, maxY: p.y + mr));
  }

  // ── Drawing review R1 — detail boundaries + bubbles, extra marks ─────────
  final mLines = <PlanMarkLine>[];
  final mCircles = <PlanMarkCircle>[];
  final mTexts = <PlanMarkText>[];
  // Fix round 6 part 2 (T10) — EVERY detail boundary is registered before
  // any bubble is placed: a bubble placed first used to sit on a later
  // detail's boundary (tower M-130 bubble B).
  for (final d in details) {
    if (d.keyed) continue;
    final r = d.rectPx;
    final c00 = map(r.minX, r.minY), c11 = map(r.maxX, r.maxY);
    final x0 = math.min(c00.x, c11.x), x1 = math.max(c00.x, c11.x);
    final y0 = math.min(c00.y, c11.y), y1 = math.max(c00.y, c11.y);
    for (final (ax, ay, bx, by) in [
      (x0, y0, x1, y0),
      (x1, y0, x1, y1),
      (x1, y1, x0, y1),
      (x0, y1, x0, y0),
    ]) {
      mLines.add(PlanMarkLine(ax, ay, bx, by, dashed: true));
      layout.addRun(null, ax, ay, bx, by);
    }
  }
  // Consultant-draft round D — the bubble leaders already drawn. A leader's
  // clearance box is tested from 15 % of its length (its own boundary is no
  // obstacle), so a long candidate could cross an earlier, shorter leader
  // inside that exempt start (the showcase office, refitted to its
  // background frame: detail B over A). A candidate that properly crosses
  // a placed leader is refused outright.
  final placedLeaders = <(double, double, double, double)>[];
  for (final d in details) {
    if (d.keyed) continue;
    final r = d.rectPx;
    final c00 = map(r.minX, r.minY), c11 = map(r.maxX, r.maxY);
    final x0 = math.min(c00.x, c11.x), x1 = math.max(c00.x, c11.x);
    final y0 = math.min(c00.y, c11.y), y1 = math.max(c00.y, c11.y);
    // The bubble (letter) + caption at the first clear corner.
    final rb = kPlanDetailBubbleMm * u;
    final lts = kPlanDetailLetterMm * u;
    final capW = helveticaTextWidth(d.captionIn(language), ts);
    LabelBox? bubbleBox, capBox;
    double bx = 0, by = 0, capX = 0;
    var placed = false;
    double leadX = 0, leadY = 0, bestM = 1;
    // Fix round 3 — with the caption measured at its real width a corner can
    // be taken by a neighbouring detail's caption: the bubble then steps
    // further out along its corner's diagonal (tied back to the corner by a
    // leader) before the sheet counts an overprint (the first ring is
    // unchanged).
    final bubbleSpots = [
      for (final step in const [1.0, 2.0, 3.0, 4.5, 6.0]) ...[
        (x1, y1, 1.0, 1.0, step),
        (x0, y1, -1.0, 1.0, step),
        (x1, y0, 1.0, -1.0, step),
        (x0, y0, -1.0, -1.0, step),
        // Fix round 6 part 2 (T10) — on the first ring the bubble may also
        // sit at a side's midpoint, tangent to the boundary (no leader), so
        // a corner on a run does not push it out onto a long leader.
        if (step == 1.0) ...[
          ((x0 + x1) / 2, y1, 0.0, 1.0, step),
          ((x0 + x1) / 2, y0, 0.0, -1.0, step),
          (x1, (y0 + y1) / 2, 1.0, 0.0, step),
          (x0, (y0 + y1) / 2, -1.0, 0.0, step),
        ],
      ],
    ];
    // Round K fix — on a gridded sheet the bubble first looks (up to the
    // third ring) for a spot no grid line passes through, so it never hides
    // a grid intersection / column mark while a clear spot is that near;
    // only then may it stand on a grid line (which is cut away under it).
    for (final offGrid in layout.hasGrid ? const [true, false] : const [false]) {
      for (final (cx, cy, sx, sy, m) in bubbleSpots) {
        if (offGrid && m > 3.0) continue;
        for (final capSide in [sx, -sx]) {
          final px = cx + sx * rb * m, py = cy + sy * rb * m;
          final bb = (minX: px - rb, minY: py - rb, maxX: px + rb, maxY: py + rb);
          final cxs = capSide > 0 ? px + rb + 1.5 * u : px - rb - 1.5 * u - capW;
          final cb = (
            minX: cxs,
            minY: py - 0.5 * ts,
            maxX: cxs + capW,
            maxY: py + 0.7 * ts
          );
          if (bubbleBox == null) {
            bubbleBox = bb;
            capBox = cb;
            bx = px;
            by = py;
            capX = cxs;
          }
          // A pulled-out bubble's leader (corner -> bubble edge) must cross no
          // run or placed label.
          final far = m > 1;
          // The bubble's near edge: its centre sits m·rb·√2 out along the
          // diagonal, the edge rb short of it.
          final k = far ? 1 - 1 / (m * math.sqrt2) : 0.0;
          final lx = cx + (px - cx) * k, ly = cy + (py - cy) * k;
          // Tested from a little off the corner: the leader starts ON the
          // detail's own boundary, which is not an obstacle to it.
          final sx0 = cx + (px - cx) * 0.15 * k, sy0 = cy + (py - cy) * 0.15 * k;
          final lb = (
            minX: math.min(sx0, lx),
            minY: math.min(sy0, ly),
            maxX: math.max(sx0, lx),
            maxY: math.max(sy0, ly)
          );
          final leaderClear = !far ||
              (!layout.hitsRun(lb, clearance: 0) &&
                  !layout.hitsBox(lb) &&
                  !placedLeaders
                      .any((p) => _leadersCross(p, (cx, cy, lx, ly))));
          // Fix round 6 part 2 (T10) — the bubble is tested against every run
          // and flow chevron on the FIRST ring too (it used to skip the run test
          // there, so bubble B sat on the FH-L1 run over its chevron). Its box
          // is inset a hair so the detail's own dashed boundary, which it only
          // touches at the corner, is no obstacle.
          final inset = 0.08 * rb;
          final bbIn = (
            minX: bb.minX + inset,
            minY: bb.minY + inset,
            maxX: bb.maxX - inset,
            maxY: bb.maxY - inset
          );
          if (!layout.hitsBox(bb) &&
              !layout.hitsBox(cb) &&
              !layout.hitsRun(cb, clearance: 0.1 * ts) &&
              !layout.hitsRun(bbIn, clearance: 0) &&
              (!offGrid || !layout.hitsGrid(bb)) &&
              leaderClear) {
            bubbleBox = bb;
            capBox = cb;
            bx = px;
            by = py;
            capX = cxs;
            leadX = cx;
            leadY = cy;
            bestM = m;
            placed = true;
            break;
          }
        }
        if (placed) break;
      }
      if (placed) break;
    }
    if (!placed) {
      layout.markUnresolved();
      unresolvedAt.add((x: r.maxX, y: r.minY));
    }
    layout.addTextBox(bubbleBox!);
    layout.addTextBox(capBox!);
    if (placed && bestM > 1) {
      // The leader from the boundary corner to the bubble's near edge.
      final k = 1 - 1 / (bestM * math.sqrt2);
      final ex = leadX + (bx - leadX) * k;
      final ey = leadY + (by - leadY) * k;
      // Round B — a leader: the annotation pen.
      mLines.add(PlanMarkLine(leadX, leadY, ex, ey, fine: true));
      layout.addRun(null, leadX, leadY, ex, ey);
      placedLeaders.add((leadX, leadY, ex, ey));
    }
    mCircles.add(PlanMarkCircle(bx, by, rb));
    mTexts.add(PlanMarkText(bx - helveticaTextWidth(d.letter, lts) / 2,
        by - 0.36 * lts, lts, d.letter));
    mTexts.add(PlanMarkText(capX, by - 0.36 * ts, ts, d.captionIn(language)));
  }
  for (final l in extraMarks.lines) {
    final a = map(l.x1, l.y1), b = map(l.x2, l.y2);
    mLines.add(PlanMarkLine(a.x, a.y, b.x, b.y,
        dashed: l.dashed, heavy: l.heavy, fine: l.fine));
    layout.addRun(null, a.x, a.y, b.x, b.y);
  }
  for (final c in extraMarks.circles) {
    final p = map(c.cx, c.cy);
    final r = c.r * u;
    mCircles.add(PlanMarkCircle(p.x, p.y, r, filled: c.filled));
    layout.addBox((minX: p.x - r, minY: p.y - r, maxX: p.x + r, maxY: p.y + r));
  }
  for (final t in extraMarks.texts) {
    final p = map(t.x, t.y);
    final h = t.size * u;
    mTexts.add(PlanMarkText(p.x, p.y, h, t.text));
    layout.addTextBox((
      minX: p.x,
      minY: p.y - 0.3 * h,
      maxX: p.x + helveticaTextWidth(t.text, h),
      maxY: p.y + h
    ));
  }

  // ── UP/DN marks: the first clear quadrant about the marker (R6) ───────────
  final upDown = <PlanUpDownMark>[];
  final gap = kPlanRiserTagGapMm * u;
  for (final entry in riserNodes.entries) {
    final n = net.nodeById(entry.key)!;
    if (inDetail(n.x, n.y) || unlabelledIds.contains(n.id)) continue;
    final p = map(n.x, n.y);
    for (final sense in entry.value) {
      final w = helveticaTextWidth(sense, ts);
      // (x, baseline) of the four quadrants: lower-right (the long-standing
      // slot), upper-right, lower-left, upper-left — each box clear of the
      // marker circle and disjoint from its vertical twin.
      final quads = <(double, double)>[
        (p.x + gap, p.y - gap),
        (p.x + gap, p.y + 0.3 * ts),
        (p.x - gap - w, p.y - gap),
        (p.x - gap - w, p.y + 0.3 * ts),
      ];
      LabelBox boxAt(double x, double y) =>
          (minX: x, minY: y, maxX: x + w, maxY: y + ts);
      // Passes, best first: well clear of every run (so the mark never
      // crowds the slot beside a run leaving the marker, where that run's
      // tag belongs) and of the grid; just clear of the runs and the grid;
      // just clear of the runs.
      bool clearAt(double x, double y, double runClear, bool avoidGrid) {
        final b = boxAt(x, y);
        if (layout.hitsBox(b)) return false;
        if (layout.hitsRun(b, clearance: runClear)) return false;
        return !avoidGrid || !layout.hitsGrid(b);
      }

      (double, double)? pick;
      for (final (runClear, avoidGrid) in [
        (0.7 * ts, true),
        (0.1 * ts, true),
        (0.1 * ts, false),
      ]) {
        for (final (x, y) in quads) {
          if (clearAt(x, y, runClear, avoidGrid)) {
            pick = (x, y);
            break;
          }
        }
        if (pick != null) break;
      }
      // Fix round 4 (R3, 2026-11-13) — every hugging quadrant crossed by a
      // run (a stack with four runs leaving it): step out on a ring of 8
      // directions, still clear of every run and mark, before the stack
      // fallback (which only checked boxes, so a foreign run could strike
      // through the 'DN' uncounted).
      if (pick == null) {
        ring:
        for (final f in const [1.6, 2.4, 3.2]) {
          final rr = gap * f;
          for (var k = 0; k < 8; k++) {
            final a = k * math.pi / 4;
            // The mark's box centred on the ring point.
            final x = p.x + rr * math.cos(a) - w / 2;
            final y = p.y + rr * math.sin(a) - 0.5 * ts;
            if (clearAt(x, y, 0.1 * ts, false)) {
              pick = (x, y);
              break ring;
            }
          }
        }
      }
      // Nothing clear: stack below the first quadrant (never dropped).
      if (pick == null) {
        var (x, y) = quads.first;
        for (var step = 0; step < 4; step++) {
          if (!layout.hitsBox(boxAt(x, y))) break;
          y -= 1.3 * ts;
        }
        // Round 24 — still colliding after the stack: counted, not silent
        // (fix round 4: a run through the mark is a collision too).
        if (layout.hitsBox(boxAt(x, y)) ||
            layout.hitsRun(boxAt(x, y), clearance: 0)) {
          layout.markUnresolved();
          unresolvedAt.add((x: n.x, y: n.y));
        }
        pick = (x, y);
      }
      final (x, y) = pick;
      upDown.add(PlanUpDownMark(sense, x, y, ts));
      layout.addTextBox(boxAt(x, y));
    }
  }

  // ── N4 riser tie dimensions (only with a real scale) ──────────────────────
  // Round K — retired by [settingOut]: the final pass dimensions the risers
  // (and the plant and the main runs) instead, uncounted.
  var ties = <PlanTieDimension>[];
  if (!settingOut &&
      grid != null &&
      !grid.isEmpty &&
      ext != null &&
      metersPerPixel != null) {
    final off = kPlanTieOffsetMm * u;
    final pt = u * kPlanPaperMmPerPt; // one plotted point in output units
    final fs = kPlanTieTextMm * u;
    void tieDim(double fromXpx, double fromYpx, double toXpx, double toYpx,
        String label) {
      final la = map(fromXpx, fromYpx); // axis end
      final lb = map(toXpx, toYpx); // riser end (at the marker)
      final dxp = lb.x - la.x, dyp = lb.y - la.y;
      final len = math.sqrt(dxp * dxp + dyp * dyp);
      final ux = len > 1e-9 * u ? dxp / len : 1.0;
      final uy = len > 1e-9 * u ? dyp / len : 0.0;
      // The direction rotated by -90° (both output spaces are y-up), so the
      // dimension lands on the SAME side in every format.
      final px = uy, py = -ux;
      final dax = la.x + px * off, day = la.y + py * off;
      final dbx = lb.x + px * off, dby = lb.y + py * off;
      final over = off + 2 * pt;
      final tkx = (ux + px) * kPlanTieTickMm * u / math.sqrt2;
      final tky = (uy + py) * kPlanTieTickMm * u / math.sqrt2;
      // The dimension + extension lines are linework later tags must not
      // overprint (nor a leader run along).
      final axisExt = (
        x1: la.x + px * 2 * pt,
        y1: la.y + py * 2 * pt,
        x2: la.x + px * over,
        y2: la.y + py * over,
      );
      final riserExt = (
        x1: lb.x + px * 6 * pt,
        y1: lb.y + py * 6 * pt,
        x2: lb.x + px * over,
        y2: lb.y + py * over,
      );
      for (final l in [
        axisExt,
        riserExt,
        (x1: dax, y1: day, x2: dbx, y2: dby)
      ]) {
        layout.addRun(null, l.x1, l.y1, l.x2, l.y2);
      }
      // Stagger the figure AWAY from the marker (back off along the line
      // toward the axis), then step perpendicular until the box clears
      // everything already placed (marker / UP-DN / other ties).
      final w = helveticaTextWidth(label, fs);
      final h = fs;
      final along = math.min(22 * pt, len * 0.5);
      LabelBox boxAt(double bcx, double bcy) => (
            minX: bcx - w / 2,
            minY: bcy - h / 2,
            maxX: bcx + w / 2,
            maxY: bcy + h / 2,
          );
      // Round 10 (mech-drawing-props-3) — the figure must clear RUNS too (a
      // parallel HW main 0.5–0.9 m from a CW riser used to strike straight
      // through the setting-out figure). Candidates, in order: the historic
      // slot stepping outward on the figure's side; the opposite side of the
      // dimension line; then the same two ladders at other stations ALONG the
      // dimension (stepping perpendicular alone can never escape a run that
      // parallels the perpendicular). Nothing clear ⇒ the historic outermost
      // slot, as before.
      bool blocked(double bcx, double bcy) =>
          layout.hitsBox(boxAt(bcx, bcy)) ||
          layout.hitsRun(boxAt(bcx, bcy), clearance: 0.1 * fs);
      final stations = <double>[
        along,
        for (final f in const [0.3, 0.5, 0.7, 0.85])
          if (len * f > w / 2 + pt && len * f < len - w / 2 - pt) len * f,
      ];
      double? fx, fy; // the historic fallback (outermost +p slot)
      double? cx, cy;
      search:
      for (var si = 0; si < stations.length; si++) {
        final cx0 = lb.x - ux * stations[si] + px * off;
        final cy0 = lb.y - uy * stations[si] + py * off;
        for (final side in const [1.0, -1.0]) {
          for (var step = 0; step <= 6; step++) {
            final o = 7 * pt + step * (h + 4 * pt);
            final x = cx0 + side * px * o, y = cy0 + side * py * o;
            if (si == 0 && side > 0) {
              fx = x;
              fy = y;
            }
            if (!blocked(x, y)) {
              cx = x;
              cy = y;
              break search;
            }
          }
        }
      }
      if (cx == null) {
        // Round 24 — the historic slot is kept, but it overlaps: counted.
        if (blocked(fx!, fy!)) layout.markUnresolved();
      }
      cx ??= fx!;
      cy ??= fy!;
      layout.addTextBox(boxAt(cx, cy));
      ties.add(PlanTieDimension(
        axisExtension: axisExt,
        riserExtension: riserExt,
        dimension: (x1: dax, y1: day, x2: dbx, y2: dby),
        ticks: [
          for (final (ex, ey) in [(dax, day), (dbx, dby)])
            (x1: ex - tkx, y1: ey - tky, x2: ex + tkx, y2: ey + tky),
        ],
        text: label,
        textX: cx - w / 2,
        textY: cy - h / 2,
        textSize: fs,
      ));
    }

    for (final id in riserNodes.keys) {
      final n = net.nodeById(id)!;
      if (inDetail(n.x, n.y)) continue;
      final before = layout.unresolvedCount;
      final col = nearestAxis(grid.columns, n.x);
      if (col != null) {
        final t = formatTieOffsetMm((n.x - col.position).abs(), metersPerPixel);
        if (t != null) tieDim(col.position, n.y, n.x, n.y, t);
      }
      final row = nearestAxis(grid.rows, n.y);
      if (row != null) {
        final t = formatTieOffsetMm((n.y - row.position).abs(), metersPerPixel);
        if (t != null) tieDim(n.x, row.position, n.x, n.y, t);
      }
      if (layout.unresolvedCount > before) unresolvedAt.add((x: n.x, y: n.y));
    }
  }

  // ── Tags: runs, then equipment, then risers ────────────────────────────────
  // Round L-4 — ONE tag per bent pipe: the legs of a bend chain that would
  // all print the identical tag are tagged once, on the longest leg.
  final chainSilenced = planChainSilencedTagIds(
      net: net, edgeLabels: edgeLabels, onFloor: onFloor);
  final labels = <PlanPlacedLabel>[];
  for (final e in net.edges) {
    if (e.kind != EdgeKind.run) continue;
    final l = edgeLabels[e.id];
    if (l == null) continue;
    if (chainSilenced.contains(e.id)) continue;
    final a = net.nodeById(e.fromId);
    final c = net.nodeById(e.toId);
    if (a == null || c == null || !onFloor(a) || !onFloor(c)) continue;
    final mx = (a.x + c.x) / 2, my = (a.y + c.y) / 2;
    anchors.add((x: mx, y: my));
    if (inDetail(mx, my) || unlabelledIds.contains(e.id)) continue;
    if (optionalLabelIds.contains(e.id)) continue; // placed last (optional)
    final before = layout.unresolvedCount;
    final pa = map(a.x, a.y), pc = map(c.x, c.y);
    labels.add(PlanPlacedLabel(
        PlanLabelKind.run,
        e.id,
        placePlanLabel(
            ax: pa.x,
            ay: pa.y,
            bx: pc.x,
            by: pc.y,
            text: l.text,
            splitLines: l.split,
            textSize: ts,
            layout: layout,
            ownRunId: e.id,
            // Round 29 (drawings-3-3) — clear the duct's own outline.
            ownHalfWidth: runHalfWidths[e.id] ?? 0,
            keys: keys,
            keyOnly: inKeyed(mx, my)),
        ts));
    if (layout.unresolvedCount > before) unresolvedAt.add((x: mx, y: my));
  }
  // A point feature's tag: a short pseudo-run just right of the feature,
  // anchored on it (so an escaped tag leaders back to the feature itself).
  LeaderedLabelPlacement pointTag(
      double px, double py, double gapMm, String text, List<String>? split,
      {bool keyOnly = false, Set<String> carrierRunIds = const {}}) {
    final w = helveticaTextWidth(text, ts);
    final x0 = px + gapMm * u;
    return placePlanLabel(
        ax: x0,
        ay: py,
        bx: x0 + w,
        by: py,
        text: text,
        splitLines: split,
        textSize: ts,
        layout: layout,
        anchorPoint: (x: px, y: py),
        keys: keys,
        keyOnly: keyOnly,
        carrierRunIds: carrierRunIds);
  }

  // Round N fix (2026-11-28) — the true-width (double-line) runs a node
  // stands in: a terminal on a drawn duct (a diffuser mid-trunk) can only
  // be tagged by leading out across its duct's outline, so that outline is
  // no obstacle to ITS leader (the tag itself still clears it).
  final carriersOf = <String, Set<String>>{};
  for (final e in net.edges) {
    if (e.kind != EdgeKind.run) continue;
    final hw = runHalfWidths[e.id];
    if (hw == null || hw <= 0) continue;
    for (final id in [e.fromId, e.toId]) {
      carriersOf.putIfAbsent(id, () => <String>{}).add(e.id);
    }
  }

  // Round 33 (engineer-walkthrough-plan-fixtures-anonymous) — every plumbing
  // fixture on the floor also carries its plan code (WC / LAV / SH / FD…)
  // through the SAME placer as the equipment tags, so PDF == DXF.
  final allNodeTags = <String, String>{
    ...fixturePlanTags(net,
        sheetId: sheetId, floorIndex: floorIndex, nodeTags: nodeTags),
    // Round 34 — air terminals carry their airflow + face size.
    ...airTerminalPlanTags(net,
        sheetId: sheetId, floorIndex: floorIndex, nodeTags: nodeTags),
    ...?nodeTags,
  };
  if (allNodeTags.isNotEmpty) {
    for (final n in net.nodes) {
      if (!onFloor(n)) continue;
      final tag = allNodeTags[n.id];
      if (tag == null || tag.isEmpty) continue;
      anchors.add((x: n.x, y: n.y));
      if (inDetail(n.x, n.y) || unlabelledIds.contains(n.id)) continue;
      if (optionalLabelIds.contains(n.id)) continue; // placed last (optional)
      final before = layout.unresolvedCount;
      final p = map(n.x, n.y);
      labels.add(PlanPlacedLabel(
          PlanLabelKind.equipment,
          n.id,
          pointTag(p.x, p.y, kPlanEquipmentTagGapMm, tag, null,
              keyOnly: inKeyed(n.x, n.y),
              carrierRunIds: carriersOf[n.id] ?? const {}),
          ts));
      if (layout.unresolvedCount > before) {
        unresolvedAt.add((x: n.x, y: n.y));
      }
    }
  }
  final printed = <String>{};
  for (final e in net.edges) {
    if (e.kind == EdgeKind.run) continue;
    final l = edgeLabels[e.id];
    if (l == null) continue;
    final a = net.nodeById(e.fromId);
    final c = net.nodeById(e.toId);
    if (a == null || c == null) continue;
    final marker = onFloor(a) ? a : (onFloor(c) ? c : null);
    if (marker == null) continue;
    // R6: two coincident risers (the stack below + above one floor) carrying
    // the IDENTICAL tag at the same marker print it ONCE.
    final key = '${marker.x.toStringAsFixed(3)},'
        '${marker.y.toStringAsFixed(3)}|${l.text}';
    if (!printed.add(key)) continue;
    anchors.add((x: marker.x, y: marker.y));
    if (inDetail(marker.x, marker.y) || unlabelledIds.contains(e.id)) {
      continue;
    }
    final before = layout.unresolvedCount;
    final p = map(marker.x, marker.y);
    labels.add(PlanPlacedLabel(
        PlanLabelKind.riser,
        e.id,
        pointTag(p.x, p.y, kPlanRiserTagGapMm, l.text, l.split,
            keyOnly: inKeyed(marker.x, marker.y)),
        ts));
    if (layout.unresolvedCount > before) {
      unresolvedAt.add((x: marker.x, y: marker.y));
    }
  }

  // Fix round 6 part 4 (Obs 9 / T7) — OPTIONAL tags last, after every
  // required one (so none can displace a required tag): each is placed only
  // where it finds a legal spot; one that does not stays unlabelled context
  // — never keyed, never counted in the overlap stamp, never paginating.
  var optionalPlaced = 0, optionalSkipped = 0;
  if (optionalLabelIds.isNotEmpty) {
    for (final e in net.edges) {
      if (e.kind != EdgeKind.run || !optionalLabelIds.contains(e.id)) continue;
      final l = edgeLabels[e.id];
      if (l == null) continue;
      if (chainSilenced.contains(e.id)) continue;
      final a = net.nodeById(e.fromId);
      final c = net.nodeById(e.toId);
      if (a == null || c == null || !onFloor(a) || !onFloor(c)) continue;
      final mx = (a.x + c.x) / 2, my = (a.y + c.y) / 2;
      if (inDetail(mx, my) || unlabelledIds.contains(e.id)) continue;
      final pa = map(a.x, a.y), pc = map(c.x, c.y);
      final placed = placeOptionalPlanLabel(
          ax: pa.x,
          ay: pa.y,
          bx: pc.x,
          by: pc.y,
          text: l.text,
          splitLines: l.split,
          textSize: ts,
          layout: layout,
          ownRunId: e.id,
          ownHalfWidth: runHalfWidths[e.id] ?? 0,
          keys: keys);
      if (placed == null) {
        optionalSkipped++;
        continue;
      }
      optionalPlaced++;
      labels.add(PlanPlacedLabel(PlanLabelKind.run, e.id, placed, ts));
    }
    for (final n in net.nodes) {
      if (!onFloor(n) || !optionalLabelIds.contains(n.id)) continue;
      final tag = allNodeTags[n.id];
      if (tag == null || tag.isEmpty) continue;
      if (inDetail(n.x, n.y) || unlabelledIds.contains(n.id)) continue;
      final p = map(n.x, n.y);
      final x0 = p.x + kPlanEquipmentTagGapMm * u;
      final placed = placeOptionalPlanLabel(
          ax: x0,
          ay: p.y,
          bx: x0 + helveticaTextWidth(tag, ts),
          by: p.y,
          text: tag,
          textSize: ts,
          layout: layout,
          anchorPoint: (x: p.x, y: p.y),
          keys: keys);
      if (placed == null) {
        optionalSkipped++;
        continue;
      }
      optionalPlaced++;
      labels.add(PlanPlacedLabel(PlanLabelKind.equipment, n.id, placed, ts));
    }
  }

  // Drawing-review D5 — the key table, in the first clear spot near the
  // drawn floor (the frame / title block / legend are occupied boxes).
  PlanKeyTable? keyTable;
  if (keys != null && !keys.isEmpty) {
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    for (final n in net.nodes) {
      if (!onFloor(n)) continue;
      final p = map(n.x, n.y);
      x0 = math.min(x0, p.x);
      y0 = math.min(y0, p.y);
      x1 = math.max(x1, p.x);
      y1 = math.max(y1, p.y);
    }
    final pad = 80 * ts;
    keyTable = placePlanKeyTable(layout, keys,
        language: language,
        // Round H — the issued sheet's right-hand strip first.
        preferred: keyTableStrip,
        textSize: ts,
        within: keyTableViewport,
        softInk: [
          for (final (ax, ay, bx, by) in keyTableBackgroundInkPx)
            () {
              final a = map(ax, ay), c = map(bx, by);
              return (x1: a.x, y1: a.y, x2: c.x, y2: c.y);
            }(),
        ],
        softAvoid: [
          if (keyTableBackgroundPx != null)
            () {
              final w = keyTableBackgroundPx;
              final a = map(w.minX, w.minY), c = map(w.maxX, w.maxY);
              return (
                minX: math.min(a.x, c.x),
                minY: math.min(a.y, c.y),
                maxX: math.max(a.x, c.x),
                maxY: math.max(a.y, c.y)
              );
            }(),
        ],
        // Fix round 6 part 3 (Obs 11) — no block inside a detail window.
        avoid: [
          for (final w in keyTableAvoidPx)
            () {
              final a = map(w.minX, w.minY), c = map(w.maxX, w.maxY);
              return (
                minX: math.min(a.x, c.x),
                minY: math.min(a.y, c.y),
                maxX: math.max(a.x, c.x),
                maxY: math.max(a.y, c.y)
              );
            }(),
        ],
        bounds: (
          minX: x0 - pad,
          minY: y0 - pad,
          maxX: x1 + pad,
          maxY: y1 + pad
        ));
  }

  // Consultant-draft round C (2026-11-28) — inline service letters, LAST
  // (after the key table, whose blocks are registered boxes), so nothing
  // placed above can move: each single-line run of at least
  // kPlanInlineCodeMinRunMm on paper carries its service code in a gap of
  // the line at stations (i + 1/3) / n (n = L / kPlanInlineCodeSpacingMm,
  // at least one; the 1/3 point keeps off the tag's mid-run slot and the
  // 2/3 flow chevron), else ±0.08 L either side, else none. A station is
  // taken only where the code is clear of every box, placed label, other
  // run, leader, grid line, the sheet / detail clip and its own chevron;
  // never counted, never keyed. A double-line duct carries none.
  final inlineCodes = <PlanInlineCode>[];
  if (inlineServiceCodes) {
    final pt = kPlanPaperMmPerPt * u;
    final minRun = kPlanInlineCodeMinRunMm * u;
    final spacing = kPlanInlineCodeSpacingMm * u;
    final pad = kPlanInlineCodeGapPadFactor * ts;
    final chevronMin = 30 * pt, chevronArm = 5 * pt;
    // Connected same-service chains of the floor's runs (union-find over
    // `service|node` keys), for the one-code-per-chain rule.
    final parent = <String, String>{};
    String find(String k) {
      var r = k;
      while (parent[r] != null && parent[r] != r) {
        r = parent[r]!;
      }
      parent[k] = r;
      return r;
    }

    for (final e in net.edges) {
      if (e.kind != EdgeKind.run) continue;
      final ka = '${e.service.name}|${e.fromId}';
      final kc = '${e.service.name}|${e.toId}';
      parent.putIfAbsent(ka, () => ka);
      parent.putIfAbsent(kc, () => kc);
      final ra = find(ka), rc = find(kc);
      if (ra != rc) parent[ra.compareTo(rc) < 0 ? rc : ra] =
          ra.compareTo(rc) < 0 ? ra : rc;
    }
    String chainOf(NetEdge e) => find('${e.service.name}|${e.fromId}');
    final codedChains = <String>{};
    // Consultant-draft round F — pass 1 keeps the full text margins; a
    // service the sheet then carries no code for gets ONE more try at the
    // reduced across margin (still clear of every tag's descender), so a
    // service keyed in the legend still reads inline somewhere.
    final codedServices = <ServiceType>{};
    // Round L-8 — a bent pipe is ONE pipe: its developed paper length (the
    // sum of its legs, `runBendChains`), for the fallback pass. Empty for a
    // bend-free drawing (every run is its own pipe).
    final pipeLen = <String, double>{};
    for (final chain in runBendChains(net)) {
      if (chain.edgeIds.length < 2) continue;
      var sum = 0.0;
      for (final id in chain.edgeIds) {
        final e = net.edgeById(id);
        final a = e == null ? null : net.nodeById(e.fromId);
        final c = e == null ? null : net.nodeById(e.toId);
        if (a == null || c == null) continue;
        final pa = map(a.x, a.y), pc = map(c.x, c.y);
        sum += math.sqrt(math.pow(pc.x - pa.x, 2) + math.pow(pc.y - pa.y, 2));
      }
      for (final id in chain.edgeIds) {
        pipeLen[id] = sum;
      }
    }
    void codePass({required bool fallback}) {
      // Round L fix 2 — the fallback stops at a service's FIRST code, so
      // the leg that carries it must not depend on the edge list order: its
      // candidates run in geometric order ([compareRunsGeometrically]).
      final ordered = fallback
          ? ([
              for (final e in net.edges)
                if (e.kind == EdgeKind.run) e
            ]..sort((p, q) {
              final d = compareRunsGeometrically(p, q, net);
              return d != 0 ? d : p.id.compareTo(q.id);
            }))
          : net.edges;
      for (final e in ordered) {
        if (e.kind != EdgeKind.run) continue;
        if ((runHalfWidths[e.id] ?? 0) > 0) continue;
        final a = net.nodeById(e.fromId);
        final c = net.nodeById(e.toId);
        if (a == null || c == null || !onFloor(a) || !onFloor(c)) continue;
        final pa = map(a.x, a.y), pc = map(c.x, c.y);
        final dx = pc.x - pa.x, dy = pc.y - pa.y;
        final len = math.sqrt(dx * dx + dy * dy);
        // The regular pass codes a LEG of at least the minimum run. The
        // fallback pass (a service the sheet has not coded yet) also takes
        // a shorter leg of a bent pipe whose DEVELOPED length reaches the
        // minimum: square drawings split a 3 m pipe into legs under 25 mm
        // of paper, and the service would read nowhere inline. The leg
        // must still hold the whole gap ([clearAt]).
        final qualifies = len >= minRun ||
            (fallback && (pipeLen[e.id] ?? 0) >= minRun);
        if (!qualifies) continue;
        final text = riserServiceCode(e.service);
        // Consultant-draft round F — on a DETAIL sheet one code per connected
        // same-service chain: every run there is tagged, so further letters
        // only crowd the small window.
        final chain = inlineCodesOnePerChain ? chainOf(e) : null;
        if (chain != null && codedChains.contains(chain)) continue;
        // The fallback pass serves only a service this sheet has not coded,
        // and stops at its first code.
        if (fallback && codedServices.contains(e.service)) continue;
        final w = helveticaTextWidth(text, ts);
        final hg = w / 2 + pad;
        // The run's bearing (a → b) and the code's upright reading angle.
        final ca = dx / len, sa = dy / len;
        var up = math.atan2(dy, dx);
        // Round L fix 2 — within [kUprightAngleTolRad] of vertical counts as
  // vertical (reads bottom-to-top): a leg whose ends differ by rounding
  // noise in x must not flip to read downward.
  if (up > math.pi / 2 + kUprightAngleTolRad ||
      up <= -math.pi / 2 + kUprightAngleTolRad) {
          up += up > 0 ? -math.pi : math.pi;
        }
        final uc = math.cos(up), us = math.sin(up);
        final upstream = flowFromIds[e.id];
        // The exporters draw the chevron whenever the run has a flow sense
        // (`flowFromId` set; an id that is not the a end — e.g. a detail
        // sheet's clipped run — reads as flowing from the b end).
        final hasChevron = upstream != null && len > chevronMin;
        bool clearAt(double s) {
          if (s - hg <= 0 || s + hg >= len) return false;
          // Its own flow chevron (registered under its own id): by geometry.
          if (hasChevron) {
            final sUp = upstream == a.id ? s : len - s;
            if ((sUp - len * 2 / 3).abs() < chevronArm + hg + 2 * pt) {
              return false;
            }
          }
          final f = s / len;
          if (inDetail(a.x + (c.x - a.x) * f, a.y + (c.y - a.y) * f)) {
            return false;
          }
          return !layout.orientedRectBlocked(
              cx: pa.x + ca * s,
              cy: pa.y + sa * s,
              ca: ca,
              sa: sa,
              halfU: hg,
              v0: -0.55 * ts,
              v1: 0.55 * ts,
              ownRunId: e.id,
              clearance: 0.1 * ts,
              textMargin: fallback ? 0 : kPlanInlineCodeTextMarginFactor * ts,
              textMarginAcross: (fallback
                      ? kPlanInlineCodeFallbackMarginAcrossFactor
                      : kPlanInlineCodeTextMarginAcrossFactor) *
                  ts,
              // Round K fix — the fallback (the one code of a service the
              // sheet has not coded) may stand on a grid line: a run drawn
              // ON a grid line has no station off it, and both writers cut
              // the grid away under the code (`planKnockoutQuads`).
              gridBlocks: !fallback);
        }

        final n = math.max(1, (len / spacing).floor());
        var placedOnRun = 0;
        for (var i = 0; i <= n; i++) {
          // After the regular stations, a run that found no clear one tries
          // the finer last-resort ladder once (so a service whose every run
          // is crowded at 1/3 still reads somewhere).
          if (i == n && placedOnRun > 0) break;
          final t = (i + 1 / 3) / n;
          double? s;
          for (final f in i < n
              ? [t, t - 0.08, t + 0.08]
              : kPlanInlineCodeLastResortStations) {
            if (clearAt(f * len)) {
              s = f * len;
              break;
            }
          }
          if (s == null) continue;
          final cx = pa.x + ca * s, cy = pa.y + sa * s;
          // Baseline start: half the text width back along the upright
          // bearing, the cap-height centre on the line.
          final bl = -kPlanInlineCodeBaselineFactor * ts;
          inlineCodes.add(PlanInlineCode(
            edgeId: e.id,
            x: cx - uc * w / 2 - us * bl,
            y: cy - us * w / 2 + uc * bl,
            angleDeg: up * 180 / math.pi,
            text: text,
            textSize: ts,
            t0: (s - hg) / len,
            t1: (s + hg) / len,
          ));
          // Registered, so a later code never lands on this one.
          final hx = (ca * hg).abs() + (sa * 0.55 * ts).abs();
          final hy = (sa * hg).abs() + (ca * 0.55 * ts).abs();
          layout.addTextBox(
              (minX: cx - hx, minY: cy - hy, maxX: cx + hx, maxY: cy + hy));
          placedOnRun++;
          codedServices.add(e.service);
          if (fallback) break;
          if (chain != null) {
            codedChains.add(chain);
            break;
          }
        }
      }
    }

    codePass(fallback: false);
    codePass(fallback: true);
  }

  // Consultant-draft round K (2026-11-28) — the setting-out pass, LAST:
  // room labels, then the dimensions to the grid. Everything above is
  // placed and registered, so nothing moves for them; each takes only a
  // legal slot, is never counted in the overlap stamp and never keyed.
  var roomLabels = const <PlanRoomLabel>[];
  var settingOutSkipped = 0;
  if (settingOut && !settingOutProbe) {
    roomLabels = placePlanRoomLabels(
        rooms: rooms, map: map, unitsPerMm: u, layout: layout);
    if (gridWindows.isNotEmpty) {
      final r = placeWindowSettingOutDimensions(
          net: net,
          sheetId: sheetId,
          floorIndex: floorIndex,
          windows: gridWindows,
          map: map,
          unitsPerMm: u,
          layout: layout,
          lineClasses: lineClasses,
          skipIds: {...unlabelledIds, ...optionalLabelIds});
      ties = r.dims;
      settingOutSkipped = r.skipped;
    } else if (grid != null &&
        !grid.isEmpty &&
        metersPerPixel != null &&
        metersPerPixel > 0) {
      final r = placeSettingOutDimensions(
          net: net,
          sheetId: sheetId,
          floorIndex: floorIndex,
          map: map,
          unitsPerMm: u,
          grid: grid,
          metersPerPixel: metersPerPixel,
          layout: layout,
          lineClasses: lineClasses,
          excluded: inDetail);
      ties = r.dims;
      settingOutSkipped = r.skipped;
    }
  }

  return PlanAnnotations(
      rooms: roomLabels,
      settingOutSkipped: settingOutSkipped,
      inlineCodes: inlineCodes,
      grid: gridMarks,
      upDown: upDown,
      ties: ties,
      labels: labels,
      overlapCount: layout.unresolvedCount,
      keyTable: keyTable,
      marks: PlanMarks(lines: mLines, circles: mCircles, texts: mTexts),
      unresolvedAnchorsPx: unresolvedAt,
      elementAnchorsPx: anchors,
      optionalPlaced: optionalPlaced,
      optionalSkipped: optionalSkipped);
}

/// Consultant-draft round D — a PROPER crossing of two leader segments
/// (shared endpoints and collinear touches do not count).
bool _leadersCross(
    (double, double, double, double) a, (double, double, double, double) b) {
  final (ax, ay, bx, by) = a;
  final (cx, cy, dx, dy) = b;
  double orient(
          double px, double py, double qx, double qy, double rx, double ry) =>
      (qx - px) * (ry - py) - (qy - py) * (rx - px);
  final d1 = orient(cx, cy, dx, dy, ax, ay);
  final d2 = orient(cx, cy, dx, dy, bx, by);
  final d3 = orient(ax, ay, bx, by, cx, cy);
  final d4 = orient(ax, ay, bx, by, dx, dy);
  const eps = 1e-9;
  return ((d1 > eps && d2 < -eps) || (d1 < -eps && d2 > eps)) &&
      ((d3 > eps && d4 < -eps) || (d3 < -eps && d4 > eps));
}
