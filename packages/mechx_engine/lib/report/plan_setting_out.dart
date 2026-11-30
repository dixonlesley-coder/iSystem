// Consultant-draft round K (2026-11-28) — setting-out of the issued plans:
// the structural grid as the exporters read it, its bubbles, the room labels
// and the dimensions from a riser / plant item / main run to its nearest
// grid line.
//
// The exporters keep their input type ([ReferenceGrid], axes in sheet px);
// [referenceGridOf] is the one adapter from the canonical grid model
// (`geometry/structural_grid.dart` [NormalizedGrid]) to it, so a printed grid
// is always a normalised one.
//
// Everything here is placed by ONE layout call (`layoutPlanAnnotations`) in
// the caller's output space, so the plan PDF and the plan DXF draw the same
// bubbles, labels and figures. No placement reads an element id or a list
// order: candidates are sorted by geometry only.
// Pure Dart, no Flutter.
library;

import 'dart:math' as math;

import '../geometry/structural_grid.dart';
import '../network/network.dart';
import 'drawing_chrome.dart'
    show
        DrawingChrome,
        LabelBox,
        helveticaTextWidth,
        kIssuedPlanFitMarginPt,
        kMinPlotTextMm;
import 'drawing_strings.dart';
import 'lettering.dart';
import 'line_weights.dart' show PlanLineClass, planNodeIsPlant;
import 'plan_symbols.dart';

/// Paper millimetres per PDF point.
const double kPlanPaperMmPerPt = 25.4 / 72;

/// Plotted height of a plan run / riser / equipment tag and of the UP/DN
/// marks: 9 pt (3.175 mm) — above the ISO 3098 2.5 mm minimum.
const double kPlanLabelTextMm = kLetterPlanTagPt * kPlanPaperMmPerPt;

/// Plotted height of a riser tie-dimension figure: the ISO 3098 minimum.
const double kPlanTieTextMm = kMinPlotTextMm;

/// Half-size of the area a glyph node keeps clear of tags (7 pt): half the
/// symbol box, which every table symbol stays inside ([symbolUnitExtent]).
const double kPlanGlyphClearMm = 7 * kPlanPaperMmPerPt;

/// Half-size of the area a plain junction keeps clear of tags (2.5 pt).
const double kPlanJunctionClearMm = 2.5 * kPlanPaperMmPerPt;

/// Plotted radius of a riser marker circle (5 pt).
const double kPlanRiserMarkerMm = 5 * kPlanPaperMmPerPt;

/// Plotted radius of a setting-out grid bubble whose label is one or two
/// characters (9 pt), and its gap beyond the drawn extent (2 pt). A sheet
/// with a wider label grows the radius ([planGridBubbleRadiusMm]).
const double kPlanGridBubbleMm = 9 * kPlanPaperMmPerPt;
const double kPlanGridBubbleGapMm = 2 * kPlanPaperMmPerPt;

/// drafting-4: a tie dimension's perpendicular offset from the axis-to-riser
/// ordinate (10 pt), and the half-length of its 45° oblique tick (2 pt).
const double kPlanTieOffsetMm = 10 * kPlanPaperMmPerPt;
const double kPlanTieTickMm = 2 * kPlanPaperMmPerPt;

/// Round K — at most this many setting-out figures on one issued SHEET.
const int kPlanSettingOutMaxDims = 24;

/// Round K — point items (risers, plant) closer than this on PAPER (mm) in
/// both coordinates share one dimension per direction (a shaft).
const double kPlanSettingOutGroupMm = 8;

/// Round K — the gap between a dimension line and the baseline of its
/// figure, in text heights.
const double kPlanDimFigureGapFactor = 0.3;

/// Round K — the clear length (paper mm) a figure keeps from each tick,
/// measured along the dimension line.
const double kPlanDimTickClearMm = 1.0;

/// Round N-4 fix — the descender band (in em of the 9 pt plan tag) a
/// setting-out dimension or extension line keeps clear of every placed tag
/// (Helvetica's descender is about 0.21 em; the pre-check reads glyphs
/// from 0.12 em below the baseline).
const double kPlanDimTagDescenderEm = 0.15;

/// Round K fix — a dimension line keeps this far (paper mm) from every
/// PARALLEL grid line, run and earlier dimension line; closer, the two read
/// as one doubled line.
const double kPlanDimParallelClearMm = 2.0;

/// Round K fix — the clear distance (text heights) a dimension figure keeps
/// from a foreign run and, across its line, from other text; along its line
/// it keeps one whole text height (an `UP` mark and a figure never read as
/// one string).
const double kPlanDimFigureRunClearFactor = 0.4;

/// The exporters' grid for a canonical [g]: columns and rows in position
/// order, each axis carrying its stored label.
ReferenceGrid referenceGridOf(NormalizedGrid g) => ReferenceGrid(
      columns: [for (final l in g.columns) GridAxis(l.label, l.position)],
      rows: [for (final l in g.rows) GridAxis(l.label, l.position)],
    );

/// A room's floor area as it is WRITTEN — on the issued plan under the room
/// name and in the Rooms inspector — one decimal, plain `m2` (no superscript:
/// the DXF R12 dialect and the plan font carry ASCII only).
String roomAreaLabel(double m2) => '${m2.toStringAsFixed(1)} m2';

/// Round K — the legend note a plan carries when it prints setting-out
/// dimensions: only for a sheet with a [grid] and a real calibration
/// ([metersPerPixel]); null otherwise. Decided BEFORE the layout, so the
/// legend reserve and the fit are the same for the PDF and the DXF.
String? planSettingOutNote(
        {required ReferenceGrid? grid,
        required double? metersPerPixel,
        DrawingLanguage language = kDefaultDrawingLanguage}) =>
    grid == null ||
            grid.isEmpty ||
            metersPerPixel == null ||
            !(metersPerPixel > 0)
        ? null
        : DrawingStrings(language).note(DwgText.settingOutNote);

/// Round K — [chrome] as a plan issued with `settingOut` carries it: the
/// legend gains [planSettingOutNote] when the sheet has a grid and a real
/// calibration. Every plan entry point (the PDF, its `planSheetPlot`, the
/// detail probes and the DXF) applies this ONE rule before its fit, so all
/// reserve the same legend. No chrome, no grid, no calibration or the flag
/// off ⇒ [chrome] itself.
DrawingChrome? planSettingOutChrome(DrawingChrome? chrome,
    {required bool settingOut,
    required ReferenceGrid? grid,
    required double? metersPerPixel}) {
  if (!settingOut || chrome == null || chrome.isEmpty) return chrome;
  final note = planSettingOutNote(
      grid: grid, metersPerPixel: metersPerPixel, language: chrome.language);
  return note == null ? chrome : chrome.withLegendNotes([note]);
}

/// Round K fix — the chrome whose LEGEND a sheet prints once its
/// annotations are laid out: [chrome] itself, or — when the sheet was issued
/// with `settingOut` but the layout placed no dimension ([placedDimensions]
/// is 0) — [chrome] without the setting-out note, so a note never promises
/// figures the sheet does not carry. The fit and the layout still use the
/// note-carrying chrome (the reserve is decided before the layout, the same
/// for the PDF and the DXF); only the printed legend loses the line.
DrawingChrome planSettingOutLegendChrome(DrawingChrome chrome,
    {required int placedDimensions}) {
  if (placedDimensions > 0) return chrome;
  final note = DrawingStrings(chrome.language).note(DwgText.settingOutNote);
  if (!chrome.legendNotes.contains(note)) return chrome;
  return chrome.withLegendNotesReplaced(
      [for (final n in chrome.legendNotes) if (n != note) n]);
}

/// The plotted radius (paper mm) of every grid bubble of a sheet whose grid
/// is [grid]: [kPlanGridBubbleMm] (9 pt), or half the widest label at
/// [kLetterGridBubblePt] plus 2 pt when that is larger — ONE radius for the
/// sheet, so the bubbles read as a row. One- and two-character labels keep
/// 9 pt (the widest, `WW`, measures 13.4 pt: 6.7 + 2 = 8.7 pt).
double planGridBubbleRadiusMm(ReferenceGrid? grid) {
  var widest = 0.0;
  if (grid != null) {
    for (final a in grid.columns) {
      widest =
          math.max(widest, helveticaTextWidth(a.label, kLetterGridBubblePt));
    }
    for (final a in grid.rows) {
      widest =
          math.max(widest, helveticaTextWidth(a.label, kLetterGridBubblePt));
    }
  }
  return math.max(kPlanGridBubbleMm, (widest / 2 + 2) * kPlanPaperMmPerPt);
}

/// The gap (paper mm) between the drawn extent and the bubbles of [grid]:
/// [kPlanGridBubbleGapMm] (2 pt) for a grid of one family. With BOTH
/// families the column bubbles hang above the extent and the row bubbles to
/// its left, each `r + gap` from it, so the bubbles of a column and a row
/// that meet at the extent's corner (a building's A / 1 corner) stand
/// `(r + gap) x sqrt 2` apart: the gap is widened until that is the two
/// radii plus 1 pt, so the corner bubbles never touch —
/// `gap = (2 r + 1 pt) / sqrt 2 - r` (r = 9 pt: 4.44 pt).
double planGridBubbleGapMm(ReferenceGrid? grid) {
  if (grid == null || grid.columns.isEmpty || grid.rows.isEmpty) {
    return kPlanGridBubbleGapMm;
  }
  final r = planGridBubbleRadiusMm(grid);
  return math.max(
      kPlanGridBubbleGapMm, (2 * r + kPlanPaperMmPerPt) / math.sqrt2 - r);
}

/// The strip (paper mm) the bubbles of [grid] take beyond the drawn extent:
/// the gap ([planGridBubbleGapMm]) plus the bubble's diameter.
double planGridBubbleStripMm(ReferenceGrid? grid) =>
    2 * planGridBubbleRadiusMm(grid) + planGridBubbleGapMm(grid);

/// Round K fix — the clear distance (paper mm) a grid bubble keeps from the
/// viewport edge on an issued sheet when it stands in the fit margin.
const double kPlanGridBubbleFrameClearMm = 1.5;

/// The strip (paper mm) the FIT of a sheet gives up, left of and above the
/// drawn extent, for the bubbles of [grid].
///
/// A legacy sheet reserves the whole bubble strip ([planGridBubbleStripMm]).
/// An ISSUED sheet ([issued]) already keeps [kIssuedPlanFitMarginPt]
/// (7.5 mm) clear all round its extent when the scale is chosen, and the
/// bubbles stand IN that margin, [kPlanGridBubbleFrameClearMm] off the
/// viewport edge: only what the strip needs beyond the margin is reserved —
/// `max(0, strip + clear - margin)`; the standard two-family grid:
/// 7.92 + 1.5 - 7.5 = 1.92 mm (was the whole 7.92 mm, which cost eleven
/// reference plans a scale rung for under 8 mm of bubbles).
double planGridFitReserveMm(ReferenceGrid? grid, {required bool issued}) {
  final strip = planGridBubbleStripMm(grid);
  if (!issued) return strip;
  return math.max(
      0.0,
      strip +
          kPlanGridBubbleFrameClearMm -
          kIssuedPlanFitMarginPt * kPlanPaperMmPerPt);
}

/// One setting-out axis as drawn: its chain [line] across the extent, its
/// bubble centre + radius beyond it, and the label's text height
/// ([textSize], output units).
class PlanGridMark {
  final String label;
  final bool isColumn;
  final LabelSegment line;
  final double bubbleX;
  final double bubbleY;
  final double bubbleR;
  final double textSize;
  const PlanGridMark(this.label, this.isColumn, this.line, this.bubbleX,
      this.bubbleY, this.bubbleR, this.textSize);

  /// The label's baseline START: centred in the bubble by its MEASURED
  /// width, the cap height centred on the bubble's centre (capitals and
  /// digits stand 0.72 em).
  double get textX => bubbleX - helveticaTextWidth(label, textSize) / 2;
  double get textY => bubbleY - 0.36 * textSize;
}

/// What a setting-out dimension ties to the grid.
enum PlanDimKind { riser, plant, mainRun }

/// A dimension from an element to a grid line: the optional axis-side and
/// element-side extension lines, the dimension line, the two oblique ticks,
/// and the figure [text] with its baseline START at ([textX], [textY]),
/// rotated [angleDeg] (CCW, y-up; 0 or 90). [anchorId] names the element
/// (a node id, or the edge id of a main run; empty for a legacy riser tie).
///
/// A legacy riser tie (`settingOut` off) keeps its historic figure position
/// at angle 0. A setting-out dimension is ALIGNED: the figure is centred
/// along the dimension line, on its reading side — above a horizontal line,
/// to the left of a vertical one (read from the right-hand side of the
/// sheet).
class PlanTieDimension {
  final LabelSegment? axisExtension;
  final LabelSegment? riserExtension;
  final LabelSegment dimension;
  final List<LabelSegment> ticks;
  final String text;
  final double textX;
  final double textY;
  final double textSize;
  final double angleDeg;
  final String anchorId;
  final PlanDimKind kind;
  const PlanTieDimension({
    required this.axisExtension,
    required this.riserExtension,
    required this.dimension,
    required this.ticks,
    required this.text,
    required this.textX,
    required this.textY,
    required this.textSize,
    this.angleDeg = 0,
    this.anchorId = '',
    this.kind = PlanDimKind.riser,
  });

  /// The extension lines that are drawn (a main run has none: the grid line
  /// and the run itself are the witness lines).
  List<LabelSegment> get extensions => [
        if (axisExtension != null) axisExtension!,
        if (riserExtension != null) riserExtension!
      ];
}

/// A room to name on a plan, in SHEET PIXELS: its rectangle ([ax], [ay]) –
/// ([bx], [by]), its [name] as entered, its NET floor area ([areaM2]; null
/// on an uncalibrated sheet — an area without a scale would be fabricated)
/// and [excludePx], the rectangles of the smaller rooms drawn inside it,
/// where its label may not sit.
class PlanRoomTag {
  final String name;
  final double? areaM2;
  final double ax, ay, bx, by;
  final List<LabelBox> excludePx;
  const PlanRoomTag({
    required this.name,
    required this.areaM2,
    required this.ax,
    required this.ay,
    required this.bx,
    required this.by,
    this.excludePx = const [],
  });

  double get minX => math.min(ax, bx);
  double get maxX => math.max(ax, bx);
  double get minY => math.min(ay, by);
  double get maxY => math.max(ay, by);
}

/// A placed room label: the [name] line (capitals) with its baseline START
/// at ([nameX], [nameY]) and, beneath it on the same centre axis, the
/// optional [area] line. Text heights in output units.
class PlanRoomLabel {
  final String name;
  final double nameX, nameY, nameSize;
  final String? area;
  final double areaX, areaY, areaSize;
  const PlanRoomLabel({
    required this.name,
    required this.nameX,
    required this.nameY,
    required this.nameSize,
    this.area,
    this.areaX = 0,
    this.areaY = 0,
    this.areaSize = 0,
  });
}

/// Lay out the setting-out grid of a sheet: every axis of [grid] as a chain
/// line across [extentPx] (the sheet-px extent the axes span) with its
/// bubble beyond the top (columns) / left (rows) of the extent. Each line is
/// registered as a soft grid obstacle and each bubble as a text box, so
/// every tag placed afterwards keeps off them. [map] takes sheet px to the
/// output space (y-up); [unitsPerMm] is the output units per paper mm.
List<PlanGridMark> layoutGridMarks({
  required ReferenceGrid grid,
  required ({double minX, double minY, double maxX, double maxY}) extentPx,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required PlanLabelLayout layout,
}) {
  final u = unitsPerMm;
  final ext = extentPx;
  final out = <PlanGridMark>[];
  final r = planGridBubbleRadiusMm(grid) * u;
  final off = r + planGridBubbleGapMm(grid) * u;
  final ts = kLetterGridBubblePt * kPlanPaperMmPerPt * u;
  for (final axis in grid.columns) {
    final p1 = map(axis.position, ext.minY), p2 = map(axis.position, ext.maxY);
    final top = math.max(p1.y, p2.y) + off;
    out.add(PlanGridMark(axis.label, true,
        (x1: p1.x, y1: p1.y, x2: p2.x, y2: p2.y), p1.x, top, r, ts));
    layout.addGridLine(p1.x, p1.y, p2.x, p2.y);
    layout.addTextBox(
        (minX: p1.x - r, minY: top - r, maxX: p1.x + r, maxY: top + r));
  }
  for (final axis in grid.rows) {
    final p1 = map(ext.minX, axis.position), p2 = map(ext.maxX, axis.position);
    final left = math.min(p1.x, p2.x) - off;
    out.add(PlanGridMark(axis.label, false,
        (x1: p1.x, y1: p1.y, x2: p2.x, y2: p2.y), left, p1.y, r, ts));
    layout.addGridLine(p1.x, p1.y, p2.x, p2.y);
    layout.addTextBox(
        (minX: left - r, minY: p1.y - r, maxX: left + r, maxY: p1.y + r));
  }
  return out;
}

/// Round K-5 — one WINDOW of a sheet that shows part of a plan at its own
/// scale (a detail sheet's viewport), with the grid axes that cross it.
///
/// [clip] is the window in the LAYOUT's sheet pixels (a detail sheet's
/// synthetic pixel is one paper millimetre) and [grid] its axes there;
/// [sourceGrid] is the same axes, in the same order, in the SOURCE sheet's
/// pixels, [sourcePx] the source-sheet position of every node the window
/// draws (by its id in the laid-out network) and [sourceMetersPerPixel] the
/// source sheet's calibration. Every FIGURE is computed from the source
/// (offset px × calibration, golden rule 3): the layout coordinates are used
/// for geometry only, so a plan and its detail print the identical figure
/// for one element. [bubblesInside]: the bubbles sit just inside the window
/// (a detail frame has no margin of its own); [bubbleRadiusMm] is the ONE
/// bubble radius of the sheet.
class PlanGridWindow {
  final LabelBox clip;
  final ReferenceGrid grid;
  final ReferenceGrid sourceGrid;
  final Map<String, ({double x, double y})> sourcePx;
  final double sourceMetersPerPixel;
  final bool bubblesInside;
  final double bubbleRadiusMm;
  const PlanGridWindow({
    required this.clip,
    required this.grid,
    required this.sourceGrid,
    required this.sourcePx,
    required this.sourceMetersPerPixel,
    this.bubblesInside = true,
    this.bubbleRadiusMm = kPlanGridBubbleMm,
  });

  bool get hasAxes => !grid.isEmpty;
}

/// Round K-5 — the axes of [grid] (source sheet px) a window shows, as its
/// [PlanGridWindow] grid pair: an axis is shown when its whole bubble (the
/// radius [bubbleRadiusMm] plus [kPlanGridBubbleGapMm] each side) fits
/// inside [frame] across the axis, and the frame is long enough along the
/// axis to carry the bubble and at least as much line again. [toLayoutX] /
/// [toLayoutY] take a source position to the layout's pixels;
/// [layoutUnitsPerMm] is layout pixels per paper mm. Position order is kept.
({ReferenceGrid grid, ReferenceGrid sourceGrid}) planGridWindowAxes({
  required ReferenceGrid grid,
  required LabelBox frame,
  required double Function(double x) toLayoutX,
  required double Function(double y) toLayoutY,
  required double bubbleRadiusMm,
  double layoutUnitsPerMm = 1,
}) {
  final need = (bubbleRadiusMm + kPlanGridBubbleGapMm) * layoutUnitsPerMm;
  final cols = <GridAxis>[], srcCols = <GridAxis>[];
  final rows = <GridAxis>[], srcRows = <GridAxis>[];
  if (frame.maxY - frame.minY >= 4 * need) {
    for (final a in grid.columns) {
      final x = toLayoutX(a.position);
      if (x - need < frame.minX || x + need > frame.maxX) continue;
      cols.add(GridAxis(a.label, x));
      srcCols.add(a);
    }
  }
  if (frame.maxX - frame.minX >= 4 * need) {
    for (final a in grid.rows) {
      final y = toLayoutY(a.position);
      if (y - need < frame.minY || y + need > frame.maxY) continue;
      rows.add(GridAxis(a.label, y));
      srcRows.add(a);
    }
  }
  return (
    grid: ReferenceGrid(columns: cols, rows: rows),
    sourceGrid: ReferenceGrid(columns: srcCols, rows: srcRows),
  );
}

/// Round K-5 — lay out the grid of every inside-bubble window of [windows]:
/// each axis as a chain line CLIPPED to the window, ending at its bubble,
/// which sits just inside the window's top edge (a column) / left edge (a
/// row) — or, when that spot is on a drawn element, run or earlier bubble,
/// inside the bottom / right edge. Windows in list order, columns then rows
/// in position order: geometry only. Lines are registered as soft grid
/// obstacles and bubbles as text boxes BEFORE any tag is placed.
List<PlanGridMark> layoutGridWindowMarks({
  required List<PlanGridWindow> windows,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required PlanLabelLayout layout,
}) {
  final u = unitsPerMm;
  final out = <PlanGridMark>[];
  final ts = kLetterGridBubblePt * kPlanPaperMmPerPt * u;
  final gap = kPlanGridBubbleGapMm * u;
  for (final w in windows) {
    if (!w.bubblesInside || !w.hasAxes) continue;
    final r = w.bubbleRadiusMm * u;
    LabelBox box(double cx, double cy) =>
        (minX: cx - r, minY: cy - r, maxX: cx + r, maxY: cy + r);
    bool free(double cx, double cy) =>
        !layout.hitsBox(box(cx, cy)) && !layout.hitsRun(box(cx, cy));
    void add(GridAxis axis, bool column) {
      // The window edge-to-edge segment along the axis, in output space.
      final a = column
          ? map(axis.position, w.clip.minY)
          : map(w.clip.minX, axis.position);
      final b = column
          ? map(axis.position, w.clip.maxY)
          : map(w.clip.maxX, axis.position);
      // "First" end: the top (larger output y) for a column, the left
      // (smaller output x) for a row.
      final firstIsA = column ? a.y >= b.y : a.x <= b.x;
      final p = firstIsA ? a : b, q = firstIsA ? b : a;
      final len =
          math.sqrt((q.x - p.x) * (q.x - p.x) + (q.y - p.y) * (q.y - p.y));
      if (!(len > 0)) return;
      final ux = (q.x - p.x) / len, uy = (q.y - p.y) / len;
      final c1x = p.x + ux * (gap + r), c1y = p.y + uy * (gap + r);
      final c2x = q.x - ux * (gap + r), c2y = q.y - uy * (gap + r);
      final atFirst = free(c1x, c1y) || !free(c2x, c2y);
      final cx = atFirst ? c1x : c2x, cy = atFirst ? c1y : c2y;
      // The line runs from the bubble's edge to the far window edge.
      final line = atFirst
          ? (x1: cx + ux * r, y1: cy + uy * r, x2: q.x, y2: q.y)
          : (x1: p.x, y1: p.y, x2: cx - ux * r, y2: cy - uy * r);
      out.add(PlanGridMark(axis.label, column, line, cx, cy, r, ts));
      layout.addGridLine(line.x1, line.y1, line.x2, line.y2);
      layout.addTextBox(box(cx, cy));
    }

    for (final axis in w.grid.columns) {
      add(axis, true);
    }
    for (final axis in w.grid.rows) {
      add(axis, false);
    }
  }
  return out;
}

/// The offsets (fractions of the room's width / height from its centre, in
/// SHEET PIXELS, y down) a room label tries, in order: the centre, then the
/// eight quarter-offset lattice points — up, down, left, right, then the
/// four corners.
const List<(double, double)> kPlanRoomLabelOffsets = [
  (0, 0),
  (0, -0.25),
  (0, 0.25),
  (-0.25, 0),
  (0.25, 0),
  (-0.25, -0.25),
  (0.25, -0.25),
  (-0.25, 0.25),
  (0.25, 0.25),
];

/// Place the labels of [rooms] — the name in capitals over the area
/// ([roomAreaLabel]; absent for an uncalibrated room), centred on one axis.
///
/// Rooms are taken SMALLEST gross footprint first, then by (min y, min x,
/// max y, max x, name): geometry and text only, so the result never depends
/// on an id or on the list order. A room tries [kPlanRoomLabelOffsets]; a
/// candidate is legal when the block lies inside the room's rectangle, off
/// every rectangle of [PlanRoomTag.excludePx] (a smaller room inside it),
/// off every occupied box and placed tag, 0.15 name heights clear of every
/// run and off every grid line. The first legal candidate is taken; a room
/// with none prints no label. Each placed block is registered as a text
/// box. Text only — no outline.
List<PlanRoomLabel> placePlanRoomLabels({
  required List<PlanRoomTag> rooms,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required PlanLabelLayout layout,
  // Round K-6 — the block must also lie inside [clip] (output units): the
  // drawing frame of a sheet whose layout has no out-of-frame strips.
  LabelBox? clip,
}) {
  final u = unitsPerMm;
  final ts = kPlanLabelTextMm * u;
  final fs = kPlanTieTextMm * u;
  final order = [...rooms]..sort((p, q) {
      final ap = (p.maxX - p.minX) * (p.maxY - p.minY);
      final aq = (q.maxX - q.minX) * (q.maxY - q.minY);
      var c = ap.compareTo(aq);
      if (c != 0) return c;
      c = p.minY.compareTo(q.minY);
      if (c != 0) return c;
      c = p.minX.compareTo(q.minX);
      if (c != 0) return c;
      c = p.maxY.compareTo(q.maxY);
      if (c != 0) return c;
      c = p.maxX.compareTo(q.maxX);
      if (c != 0) return c;
      return p.name.compareTo(q.name);
    });
  LabelBox mapped(double x0, double y0, double x1, double y1) {
    final a = map(x0, y0), c = map(x1, y1);
    return (
      minX: math.min(a.x, c.x),
      minY: math.min(a.y, c.y),
      maxX: math.max(a.x, c.x),
      maxY: math.max(a.y, c.y),
    );
  }

  bool overlap(LabelBox a, LabelBox b) =>
      a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY;
  final out = <PlanRoomLabel>[];
  for (final room in order) {
    final name = drawingUpper(room.name.trim());
    if (name.isEmpty) continue;
    final area = room.areaM2 == null ? null : roomAreaLabel(room.areaM2!);
    final wName = helveticaTextWidth(name, ts);
    final wArea = area == null ? 0.0 : helveticaTextWidth(area, fs);
    final w = math.max(wName, wArea);
    // The block, bottom up: the area line's descender room (0.25 fs), its
    // letters (0.8 fs), a gap of 0.15 name heights, the name line (0.25 ts
    // below its baseline, 0.8 ts above).
    final areaH = area == null ? 0.0 : 1.05 * fs + 0.15 * ts;
    final h = areaH + 1.05 * ts;
    final rect = mapped(room.minX, room.minY, room.maxX, room.maxY);
    final excluded = [
      for (final e in room.excludePx) mapped(e.minX, e.minY, e.maxX, e.maxY),
    ];
    final cxPx = (room.minX + room.maxX) / 2,
        cyPx = (room.minY + room.maxY) / 2;
    final wPx = room.maxX - room.minX, hPx = room.maxY - room.minY;
    for (final (fx, fy) in kPlanRoomLabelOffsets) {
      final c = map(cxPx + fx * wPx, cyPx + fy * hPx);
      final b = (
        minX: c.x - w / 2,
        minY: c.y - h / 2,
        maxX: c.x + w / 2,
        maxY: c.y + h / 2,
      );
      if (b.minX < rect.minX ||
          b.maxX > rect.maxX ||
          b.minY < rect.minY ||
          b.maxY > rect.maxY) {
        continue;
      }
      if (excluded.any((e) => overlap(e, b))) continue;
      if (clip != null &&
          (b.minX < clip.minX ||
              b.maxX > clip.maxX ||
              b.minY < clip.minY ||
              b.maxY > clip.maxY)) {
        continue;
      }
      if (layout.hitsBox(b) ||
          layout.hitsRun(b, clearance: 0.15 * ts) ||
          layout.hitsGrid(b)) {
        continue;
      }
      final nameY = b.minY + areaH + 0.25 * ts;
      out.add(PlanRoomLabel(
        name: name,
        nameX: c.x - wName / 2,
        nameY: nameY,
        nameSize: ts,
        area: area,
        areaX: c.x - wArea / 2,
        areaY: b.minY + 0.25 * fs,
        areaSize: area == null ? 0 : fs,
      ));
      layout.addTextBox(b);
      break;
    }
  }
  return out;
}

/// Round K-6 — the centre of a placed room label's block (output units):
/// the inverse of [planRoomLabelAt].
({double x, double y}) planRoomLabelCentre(PlanRoomLabel l) {
  final ts = l.nameSize, fs = l.areaSize;
  final areaH = l.area == null ? 0.0 : 1.05 * fs + 0.15 * ts;
  final minY = l.nameY - areaH - 0.25 * ts;
  return (
    x: l.nameX + helveticaTextWidth(l.name, ts) / 2,
    y: minY + (areaH + 1.05 * ts) / 2,
  );
}

/// Round K-6 — the room label whose block is centred on ([cx], [cy]): the
/// [name] line (as printed) at height [ts] over the optional [area] line at
/// [fs] — the block [placePlanRoomLabels] builds. A sheet drawn twice in
/// different units (the electrical layout's PDF and DXF) places its room
/// labels ONCE and re-builds them here, so both print the same rooms.
PlanRoomLabel planRoomLabelAt({
  required String name,
  required String? area,
  required double cx,
  required double cy,
  required double ts,
  required double fs,
}) {
  final areaH = area == null ? 0.0 : 1.05 * fs + 0.15 * ts;
  final minY = cy - (areaH + 1.05 * ts) / 2;
  return PlanRoomLabel(
    name: name,
    nameX: cx - helveticaTextWidth(name, ts) / 2,
    nameY: minY + areaH + 0.25 * ts,
    nameSize: ts,
    area: area,
    areaX: area == null ? 0 : cx - helveticaTextWidth(area, fs) / 2,
    areaY: area == null ? 0 : minY + 0.25 * fs,
    areaSize: area == null ? 0 : fs,
  );
}

/// Round K-6 — the bounds of a placed room label's block (output units).
LabelBox planRoomLabelBox(PlanRoomLabel l) {
  final c = planRoomLabelCentre(l);
  final w = math.max(helveticaTextWidth(l.name, l.nameSize),
      l.area == null ? 0.0 : helveticaTextWidth(l.area!, l.areaSize));
  final areaH = l.area == null ? 0.0 : 1.05 * l.areaSize + 0.15 * l.nameSize;
  final h = areaH + 1.05 * l.nameSize;
  return (
    minX: c.x - w / 2,
    minY: c.y - h / 2,
    maxX: c.x + w / 2,
    maxY: c.y + h / 2
  );
}

/// The axis of [axes] nearest [pos]; an element exactly midway between two
/// axes ties to the one at the LOWER position (explicit, never the list
/// order). Null when [axes] is empty.
GridAxis? nearestAxisLow(List<GridAxis> axes, double pos) {
  GridAxis? best;
  var bestErr = double.infinity;
  for (final a in axes) {
    final err = (a.position - pos).abs();
    if (err < bestErr ||
        (err == bestErr && best != null && a.position < best.position)) {
      bestErr = err;
      best = a;
    }
  }
  return best;
}

class _DimPoint {
  final double x, y; // layout sheet px
  final double sx, sy; // SOURCE sheet px (== x, y on the plan itself)
  final PlanDimKind kind;
  final double clearMm; // the element's own clear radius on paper
  final String id;
  const _DimPoint(
      this.x, this.y, this.sx, this.sy, this.kind, this.clearMm, this.id);
}

/// What one grid governs: the plan itself (source == layout), or one window
/// of a detail sheet ([PlanGridWindow]).
class _DimScope {
  final int index;
  final ReferenceGrid grid; // layout px
  final ReferenceGrid sourceGrid; // source px, same order
  final double metersPerPixel; // the SOURCE calibration

  /// The source-sheet position of a node the scope DRAWS (null: not in it).
  final ({double x, double y})? Function(NetNode n) positionOf;

  /// Whether the scope dimensions a point item / a run it draws.
  final bool Function(NetNode n) ownsPoint;
  final bool Function(NetEdge e) ownsRun;
  const _DimScope(this.index, this.grid, this.sourceGrid, this.metersPerPixel,
      this.positionOf, this.ownsPoint, this.ownsRun);

  ({double x, double y})? sourceOf(NetNode n) =>
      ownsPoint(n) ? positionOf(n) : null;
}

typedef _DimStation = ({
  double x,
  double y,
  double sx,
  double sy,
  double clearMm,
  String id
});

class _DimCandidate {
  final PlanDimKind kind;
  final bool column; // tied to a column axis (a HORIZONTAL dimension)
  final String? ownRunId;
  final _DimScope scope;

  /// The stations to try, in order: the element point (layout px + source
  /// px), the element's clear radius on paper and the id it names.
  final List<_DimStation> stations;

  /// Round K fix — a main run that states the SAME tie as a point group's
  /// candidate (same axis, same perpendicular coordinate) is that
  /// candidate's fallback: it is placed only when [fallbackOf] found no
  /// legal slot, so the tie is not lost with it.
  final _DimCandidate? fallbackOf;
  const _DimCandidate(
      this.kind, this.column, this.ownRunId, this.scope, this.stations,
      {this.fallbackOf});
}

/// The index of the axis of [axes] SECOND nearest [pos] (the nearest by
/// [_nearestAxisIndex] left out; the same tie rule); -1 when there is none.
int _secondNearestAxisIndex(List<GridAxis> axes, double pos) {
  final first = _nearestAxisIndex(axes, pos);
  var best = -1;
  var bestErr = double.infinity;
  for (var i = 0; i < axes.length; i++) {
    if (i == first) continue;
    final err = (axes[i].position - pos).abs();
    if (err < bestErr ||
        (err == bestErr &&
            best >= 0 &&
            axes[i].position < axes[best].position)) {
      bestErr = err;
      best = i;
    }
  }
  return best;
}

/// The index of the axis of [axes] nearest [pos] ([nearestAxisLow]'s rule:
/// midway between two, the one at the lower position); -1 when empty.
int _nearestAxisIndex(List<GridAxis> axes, double pos) {
  var best = -1;
  var bestErr = double.infinity;
  for (var i = 0; i < axes.length; i++) {
    final err = (axes[i].position - pos).abs();
    if (err < bestErr ||
        (err == bestErr &&
            best >= 0 &&
            axes[i].position < axes[best].position)) {
      bestErr = err;
      best = i;
    }
  }
  return best;
}

/// Round K — place the setting-out dimensions of the plan slice ([sheetId],
/// [floorIndex]) of [net]: each on-floor riser, plant item and axis-aligned
/// MAIN run ([lineClasses], the exporters' `planLineClassFor`) is tied to
/// its nearest [grid] line(s) with an ALIGNED dimension whose figure is
/// `formatTieOffsetMm` of the sheet-px offset at [metersPerPixel] (golden
/// rule 3 — length is pixels × calibration).
///
/// Candidates (never an element for which [excluded] is true — a detail
/// boundary's content is dimensioned on its detail sheet):
///  * point items: riser endpoints, then plant nodes. Points within 0.5 px
///    are ONE (two services' risers in one position); points closer than
///    [kPlanSettingOutGroupMm] on paper in both coordinates (single linkage)
///    are one group and get one dimension per direction, to the member
///    nearest that direction's axis (ties: the member first in (y, x)); a
///    member with no legal slot (a crowded shaft) hands the dimension to the
///    next nearest member;
///  * main runs, longest first then (y, x) of the mid-point: a vertical run
///    to its nearest column axis, a horizontal one to its nearest row axis,
///    at stations 0.5 / 0.3 / 0.7 of the run. A run is dropped when a
///    candidate already selected ties the same axis from the same
///    perpendicular coordinate (within 1 mm real).
/// Priority: risers, plant, main runs; inside a class by (y, x); column
/// before row per item; at most [maxDims] figures.
///
/// Geometry: a point item's dimension line is offset [kPlanTieOffsetMm] to
/// one side of the axis-to-element ordinate (the historic side first, then
/// the other) with extension lines and 45° ticks; a main run's dimension
/// line runs from the grid line to the run itself (they are its witness
/// lines). The figure sits [kPlanDimFigureGapFactor] text heights off the
/// line on its reading side, centred, at 0° on a horizontal line and 90° on
/// a vertical one. A dimension is legal only when its line is at least the
/// figure's width plus 2 × [kPlanDimTickClearMm] long and the figure, the
/// dimension line and the extension lines are clear of every box, tag, text
/// and foreign run (the lines may cross grid lines; the figure may not sit
/// on one). No legal side / station ⇒ the dimension is omitted and counted
/// in `skipped` — never forced, never counted as an overlap.
({List<PlanTieDimension> dims, int skipped}) placeSettingOutDimensions({
  required Network net,
  required String sheetId,
  required int floorIndex,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required ReferenceGrid grid,
  required double metersPerPixel,
  required PlanLabelLayout layout,
  Map<String, PlanLineClass> lineClasses = const {},
  bool Function(double xPx, double yPx)? excluded,
  int maxDims = kPlanSettingOutMaxDims,
}) {
  bool onFloor(NetNode n) => n.sheetId == sheetId && n.floorIndex == floorIndex;
  bool out(double x, double y) => excluded != null && excluded(x, y);
  return _placeDimensions(
      net: net,
      map: map,
      unitsPerMm: unitsPerMm,
      layout: layout,
      lineClasses: lineClasses,
      maxDims: maxDims,
      scopes: [
        _DimScope(
            0,
            grid,
            grid,
            metersPerPixel,
            (n) => onFloor(n) ? (x: n.x, y: n.y) : null,
            (n) => !out(n.x, n.y), (e) {
          final a = net.nodeById(e.fromId), c = net.nodeById(e.toId);
          return a != null &&
              c != null &&
              !out((a.x + c.x) / 2, (a.y + c.y) / 2);
        }),
      ]);
}

/// Round K-5 — the setting-out dimensions of a sheet of WINDOWS (a detail
/// sheet): the rules of [placeSettingOutDimensions], per window, with
///  * only the elements the window LABELS — a node / run in [skipIds] (drawn
///    for context, or an optional margin element) is not dimensioned;
///  * each tied to the nearest axis IN ITS WINDOW (none of a family crossing
///    it ⇒ no dimension of that family);
///  * every figure computed from the SOURCE sheet ([PlanGridWindow.sourcePx]
///    × its calibration), so it is the figure the plan would print;
///  * ONE cap for the sheet: the candidates of all windows are merged in
///    priority order (class, then window, then (y, x)).
({List<PlanTieDimension> dims, int skipped}) placeWindowSettingOutDimensions({
  required Network net,
  required String sheetId,
  required int floorIndex,
  required List<PlanGridWindow> windows,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required PlanLabelLayout layout,
  Map<String, PlanLineClass> lineClasses = const {},
  Set<String> skipIds = const {},
  int maxDims = kPlanSettingOutMaxDims,
}) =>
    _placeDimensions(
        net: net,
        map: map,
        unitsPerMm: unitsPerMm,
        layout: layout,
        lineClasses: lineClasses,
        maxDims: maxDims,
        scopes: [
          for (var i = 0; i < windows.length; i++)
            if (windows[i].hasAxes && windows[i].sourceMetersPerPixel > 0)
              _DimScope(
                  i,
                  windows[i].grid,
                  windows[i].sourceGrid,
                  windows[i].sourceMetersPerPixel,
                  // On-floor nodes only: a riser's far end is drawn at
                  // its own node's position on another floor.
                  (n) => n.sheetId == sheetId && n.floorIndex == floorIndex
                      ? windows[i].sourcePx[n.id]
                      : null,
                  (n) => !skipIds.contains(n.id),
                  (e) => !skipIds.contains(e.id)),
        ]);

({List<PlanTieDimension> dims, int skipped}) _placeDimensions({
  required Network net,
  required List<_DimScope> scopes,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required PlanLabelLayout layout,
  required Map<String, PlanLineClass> lineClasses,
  required int maxDims,
}) {
  final u = unitsPerMm;
  final pt = kPlanPaperMmPerPt * u;
  double clearOf(NetNode n, bool riser) => math.max(
      n.component != null || n.role == NodeRole.fixture
          ? kPlanGlyphClearMm
          : kPlanJunctionClearMm,
      riser ? kPlanRiserMarkerMm : 0);
  final candidates = <_DimCandidate>[];
  for (final scope in scopes) {
    _collectDimCandidates(
        scope: scope,
        net: net,
        map: map,
        unitsPerMm: u,
        lineClasses: lineClasses,
        clearOf: clearOf,
        out: candidates);
  }
  // One priority list for the sheet: class, then scope (window), keeping
  // each scope's own (y, x) / longest-first order (the sort is stable). A
  // single scope is already in this order.
  if (scopes.length > 1) {
    final indexed = [
      for (var i = 0; i < candidates.length; i++) (i, candidates[i])
    ]..sort((p, q) {
        var c = p.$2.kind.index.compareTo(q.$2.kind.index);
        if (c != 0) return c;
        c = p.$2.scope.index.compareTo(q.$2.scope.index);
        return c != 0 ? c : p.$1.compareTo(q.$1);
      });
    candidates
      ..clear()
      ..addAll([for (final (_, c) in indexed) c]);
  }
  // ── Placement ─────────────────────────────────────────────────────────────
  final fs = kPlanTieTextMm * u;
  final off = kPlanTieOffsetMm * u;
  final gap = kPlanDimFigureGapFactor * fs;
  final tickClear = kPlanDimTickClearMm * u;
  final dims = <PlanTieDimension>[];
  var skipped = 0;
  bool lineClear(LabelSegment s, String? ownRunId) {
    final dx = s.x2 - s.x1, dy = s.y2 - s.y1;
    final len = math.sqrt(dx * dx + dy * dy);
    if (!(len > 0)) return true;
    return !layout.orientedRectBlocked(
        cx: (s.x1 + s.x2) / 2,
        cy: (s.y1 + s.y2) / 2,
        ca: dx / len,
        sa: dy / len,
        halfU: len / 2,
        v0: -0.05 * pt,
        v1: 0.05 * pt,
        ownRunId: ownRunId,
        // Round N-4 fix — a dimension / extension line keeps a tag's
        // descender band ([kPlanDimTagDescenderEm] of the 9 pt tag) clear:
        // the placed label quads stop at the baseline, so a line could graze
        // the foot of a glyph (an Indonesian 'turun' tag ran its 'm' onto a
        // window dimension).
        textMargin: kPlanDimTagDescenderEm * kLetterPlanTagPt * pt,
        gridBlocks: false);
  }

  final parallelClear = kPlanDimParallelClearMm * u;
  // The candidates that found no legal slot (a fallback run reads this).
  final unplaced = <_DimCandidate>{};
  for (final cand in candidates) {
    if (dims.length >= maxDims) break;
    final fallbackOf = cand.fallbackOf;
    if (fallbackOf != null && !unplaced.contains(fallbackOf)) continue;
    PlanTieDimension? placed;
    var any = false;
    final sc = cand.scope;
    final axes = cand.column ? sc.grid.columns : sc.grid.rows;
    final srcAxes = cand.column ? sc.sourceGrid.columns : sc.sourceGrid.rows;
    final point = cand.kind != PlanDimKind.mainRun;
    // Reading direction and its left normal: a column tie is a HORIZONTAL
    // dimension (reads left to right, figure above); a row tie a VERTICAL
    // one (reads bottom to top, figure to the left).
    final rx = cand.column ? 1.0 : 0.0, ry = cand.column ? 0.0 : 1.0;
    final nx = -ry, ny = rx;

    // One station against one axis: the placed dimension, or null. `short`
    // is set when the dimension line cannot hold the figure.
    ({PlanTieDimension? dim, bool short, bool onAxis}) tryTie(
        _DimStation st, int ai) {
      final axis = axes[ai];
      final srcAxis = srcAxes[ai];
      final fromX = cand.column ? axis.position : st.x;
      final fromY = cand.column ? st.y : axis.position;
      // The figure is the SOURCE offset × the source calibration (golden
      // rule 3) — on the plan itself that is the layout offset.
      final text = formatTieOffsetMm(
          (cand.column ? st.sx - srcAxis.position : st.sy - srcAxis.position)
              .abs(),
          sc.metersPerPixel);
      if (text == null) return (dim: null, short: false, onAxis: true);
      any = true;
      final la = map(fromX, fromY), lb = map(st.x, st.y);
      final dxp = lb.x - la.x, dyp = lb.y - la.y;
      final len = math.sqrt(dxp * dxp + dyp * dyp);
      final w = helveticaTextWidth(text, fs);
      if (len < w + 2 * tickClear) {
        return (dim: null, short: true, onAxis: false);
      }
      final ux = dxp / len, uy = dyp / len;
      // The historic side first: the direction rotated by −90° (y-up).
      final px = uy, py = -ux;
      // Round K fix — a point item's dimension line tries the standard
      // offset on either side, then twice the offset on either side.
      for (final (side, mult) in point
          ? const [(1.0, 1.0), (-1.0, 1.0), (1.0, 2.0), (-1.0, 2.0)]
          : const [(0.0, 1.0)]) {
        final o = side * mult * off;
        final dax = la.x + px * o, day = la.y + py * o;
        final dbx = lb.x + px * o, dby = lb.y + py * o;
        final dim = (x1: dax, y1: day, x2: dbx, y2: dby);
        final over = side * (mult * off + 2 * pt);
        final near = side * (st.clearMm * u + pt);
        final axisExt = point
            ? (
                x1: la.x + px * side * 2 * pt,
                y1: la.y + py * side * 2 * pt,
                x2: la.x + px * over,
                y2: la.y + py * over,
              )
            : null;
        final elemExt = point
            ? (
                x1: lb.x + px * near,
                y1: lb.y + py * near,
                x2: lb.x + px * over,
                y2: lb.y + py * over,
              )
            : null;
        final mx = (dax + dbx) / 2, my = (day + dby) / 2;
        // Round K fix — the figure keeps a run-tag's distances: one text
        // height along its line from any other text (an UP / DN mark, a
        // tag), [kPlanDimFigureRunClearFactor] heights from a foreign run.
        if (layout.orientedRectBlocked(
            cx: mx,
            cy: my,
            ca: rx,
            sa: ry,
            halfU: w / 2,
            v0: gap - 0.05 * fs,
            v1: gap + 0.8 * fs,
            ownRunId: cand.ownRunId,
            clearance: kPlanDimFigureRunClearFactor * fs,
            textMargin: fs,
            textMarginAcross: kPlanDimFigureRunClearFactor * fs)) {
          continue;
        }
        if (!lineClear(dim, cand.ownRunId) ||
            (axisExt != null && !lineClear(axisExt, cand.ownRunId)) ||
            (elemExt != null && !lineClear(elemExt, cand.ownRunId))) {
          continue;
        }
        // Round K fix — never beside a parallel grid line, run or earlier
        // dimension line (the two would read as one doubled line).
        if (layout.parallelStrokeNear(dim, parallelClear,
            ownRunId: cand.ownRunId)) {
          continue;
        }
        final tkx = (ux + px) * kPlanTieTickMm * u / math.sqrt2;
        final tky = (uy + py) * kPlanTieTickMm * u / math.sqrt2;
        final placed = PlanTieDimension(
          axisExtension: axisExt,
          riserExtension: elemExt,
          dimension: dim,
          ticks: [
            for (final (ex, ey) in [(dax, day), (dbx, dby)])
              (x1: ex - tkx, y1: ey - tky, x2: ex + tkx, y2: ey + tky),
          ],
          text: text,
          textX: mx - rx * w / 2 + nx * gap,
          textY: my - ry * w / 2 + ny * gap,
          textSize: fs,
          angleDeg: cand.column ? 0 : 90,
          anchorId: st.id,
          kind: cand.kind,
        );
        // Registered: later dimensions keep off the lines and the figure.
        for (final l in [dim, ...placed.extensions]) {
          layout.addRun(null, l.x1, l.y1, l.x2, l.y2);
        }
        // The figure's oriented box, as its axis-aligned bounds.
        final c0x = mx + nx * (gap - 0.05 * fs),
            c0y = my + ny * (gap - 0.05 * fs);
        final c1x = mx + nx * (gap + 0.8 * fs),
            c1y = my + ny * (gap + 0.8 * fs);
        final hx = (rx * w / 2).abs(), hy = (ry * w / 2).abs();
        layout.addTextBox((
          minX: math.min(c0x, c1x) - hx,
          minY: math.min(c0y, c1y) - hy,
          maxX: math.max(c0x, c1x) + hx,
          maxY: math.max(c0y, c1y) + hy,
        ));
        return (dim: placed, short: false, onAxis: false);
      }
      return (dim: null, short: false, onAxis: false);
    }

    for (final st in cand.stations) {
      // Each station ties to ITS nearest axis (a shaft's members may sit
      // either side of a bay's mid-line).
      final pos = cand.column ? st.x : st.y;
      final r = tryTie(st, _nearestAxisIndex(axes, pos));
      if (r.onAxis) break; // on the axis: nothing to dimension
      placed = r.dim;
      if (placed != null) break;
      // Round K fix — too close to its nearest axis for the figure: the
      // element is tied to the NEXT nearest axis instead of left out.
      if (r.short) {
        final second = _secondNearestAxisIndex(axes, pos);
        if (second >= 0) {
          placed = tryTie(st, second).dim;
          if (placed != null) break;
        }
      }
    }
    if (placed != null) {
      dims.add(placed);
      // A fallback run that lands restores the tie its group lost.
      if (fallbackOf != null) skipped--;
    } else if (any) {
      unplaced.add(cand);
      if (fallbackOf == null) skipped++;
    }
  }
  return (dims: dims, skipped: skipped);
}

/// The dimension candidates of one [scope], appended to [out] in the
/// scope's own priority order (risers, plant, main runs).
void _collectDimCandidates({
  required _DimScope scope,
  required Network net,
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required double unitsPerMm,
  required Map<String, PlanLineClass> lineClasses,
  required double Function(NetNode n, bool riser) clearOf,
  required List<_DimCandidate> out,
}) {
  final u = unitsPerMm;
  final grid = scope.grid;
  final candidates = out;

  // ── Point items ───────────────────────────────────────────────────────────
  final raw = <_DimPoint>[];
  for (final e in net.edges) {
    if (e.kind == EdgeKind.run) continue;
    for (final id in [e.fromId, e.toId]) {
      final n = net.nodeById(id);
      final src = n == null ? null : scope.sourceOf(n);
      if (n == null || src == null) continue;
      raw.add(_DimPoint(
          n.x, n.y, src.x, src.y, PlanDimKind.riser, clearOf(n, true), n.id));
    }
  }
  for (final n in net.nodes) {
    if (!planNodeIsPlant(n)) continue;
    final src = scope.sourceOf(n);
    if (src == null) continue;
    raw.add(_DimPoint(
        n.x, n.y, src.x, src.y, PlanDimKind.plant, clearOf(n, false), n.id));
  }
  raw.sort((p, q) {
    var c = p.kind.index.compareTo(q.kind.index);
    if (c != 0) return c;
    c = p.y.compareTo(q.y);
    if (c != 0) return c;
    c = p.x.compareTo(q.x);
    if (c != 0) return c;
    return p.id.compareTo(q.id); // coincident points: one survives either way
  });
  final pts = <_DimPoint>[];
  for (final p in raw) {
    final i = pts.indexWhere(
        (k) => (k.sx - p.sx).abs() <= 0.5 && (k.sy - p.sy).abs() <= 0.5);
    if (i < 0) {
      pts.add(p);
    } else if (p.clearMm > pts[i].clearMm) {
      final k = pts[i];
      pts[i] = _DimPoint(k.x, k.y, k.sx, k.sy, k.kind, p.clearMm, k.id);
    }
  }
  // Groups: single linkage at kPlanSettingOutGroupMm on paper.
  final parent = [for (var i = 0; i < pts.length; i++) i];
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  final thr = kPlanSettingOutGroupMm * u;
  final mapped = [for (final p in pts) map(p.x, p.y)];
  for (var i = 0; i < pts.length; i++) {
    for (var j = i + 1; j < pts.length; j++) {
      if ((mapped[i].x - mapped[j].x).abs() < thr &&
          (mapped[i].y - mapped[j].y).abs() < thr) {
        final a = find(i), b = find(j);
        if (a != b) parent[math.max(a, b)] = math.min(a, b);
      }
    }
  }
  final groups = <int, List<_DimPoint>>{};
  for (var i = 0; i < pts.length; i++) {
    (groups[find(i)] ??= <_DimPoint>[]).add(pts[i]);
  }
  int byYx(_DimPoint p, _DimPoint q) {
    final c = p.y.compareTo(q.y);
    return c != 0 ? c : p.x.compareTo(q.x);
  }

  final groupList = [
    for (final g in groups.values) (g..sort(byYx)),
  ]..sort((p, q) {
      final kp = p.map((m) => m.kind.index).reduce(math.min);
      final kq = q.map((m) => m.kind.index).reduce(math.min);
      final c = kp.compareTo(kq);
      return c != 0 ? c : byYx(p.first, q.first);
    });

  // (column?, axis position, perpendicular SOURCE-px coordinate) of every
  // selected candidate, for the main-run rule.
  final selected = <(bool, double, double, _DimCandidate)>[];
  for (final g in groupList) {
    final kind =
        PlanDimKind.values[g.map((m) => m.kind.index).reduce(math.min)];
    for (final column in const [true, false]) {
      final axes = column ? grid.columns : grid.rows;
      if (axes.isEmpty) continue;
      // Members nearest their axis first; `g` is in (y, x) order and the
      // sort is stable, so ties keep that order.
      double dist(_DimPoint m) {
        final v = column ? m.x : m.y;
        return (nearestAxisLow(axes, v)!.position - v).abs();
      }

      final order = [
        for (var i = 0; i < g.length; i++) (i, g[i]),
      ]..sort((p, q) {
          final c = dist(p.$2).compareTo(dist(q.$2));
          return c != 0 ? c : p.$1.compareTo(q.$1);
        });
      final m = order.first.$2;
      final axis = nearestAxisLow(axes, column ? m.x : m.y)!;
      final cand = _DimCandidate(kind, column, null, scope, [
        for (final (_, o) in order)
          (x: o.x, y: o.y, sx: o.sx, sy: o.sy, clearMm: o.clearMm, id: o.id),
      ]);
      candidates.add(cand);
      selected.add((column, axis.position, column ? m.sx : m.sy, cand));
    }
  }

  // ── Main runs ─────────────────────────────────────────────────────────────
  // Lengths, squareness and the 1 mm rule are judged on the SOURCE sheet.
  final runs = <({
    NetEdge e,
    NetNode a,
    NetNode c,
    ({double x, double y}) sa,
    ({double x, double y}) sc,
    double len
  })>[];
  for (final e in net.edges) {
    if (e.kind != EdgeKind.run) continue;
    if (lineClasses[e.id] != PlanLineClass.main) continue;
    if (!scope.ownsRun(e)) continue;
    final a = net.nodeById(e.fromId), c = net.nodeById(e.toId);
    if (a == null || c == null) continue;
    final sa = scope.positionOf(a), sc = scope.positionOf(c);
    if (sa == null || sc == null) continue;
    final dx = (sc.x - sa.x).abs(), dy = (sc.y - sa.y).abs();
    final len = math.sqrt(dx * dx + dy * dy);
    if (!(len > 0) || math.min(dx, dy) > math.max(2.0, 0.02 * len)) continue;
    runs.add((e: e, a: a, c: c, sa: sa, sc: sc, len: len));
  }
  runs.sort((p, q) {
    var c = q.len.compareTo(p.len);
    if (c != 0) return c;
    c = ((p.sa.y + p.sc.y) / 2).compareTo((q.sa.y + q.sc.y) / 2);
    if (c != 0) return c;
    c = ((p.sa.x + p.sc.x) / 2).compareTo((q.sa.x + q.sc.x) / 2);
    if (c != 0) return c;
    // Two runs of one length about one mid-point: by their end points.
    c = math.min(p.sa.y, p.sc.y).compareTo(math.min(q.sa.y, q.sc.y));
    return c != 0
        ? c
        : math.min(p.sa.x, p.sc.x).compareTo(math.min(q.sa.x, q.sc.x));
  });
  final mmPx = 0.001 / scope.metersPerPixel; // one real mm in source px
  for (final r in runs) {
    final vertical = (r.sc.y - r.sa.y).abs() >= (r.sc.x - r.sa.x).abs();
    final axes = vertical ? grid.columns : grid.rows;
    if (axes.isEmpty) continue;
    final coord = vertical ? (r.sa.x + r.sc.x) / 2 : (r.sa.y + r.sc.y) / 2;
    // The axis is chosen on the layout (the same axis as on the source: the
    // map is monotone).
    final axis = nearestAxisLow(
        axes, vertical ? (r.a.x + r.c.x) / 2 : (r.a.y + r.c.y) / 2)!;
    // A run that repeats a point group's tie is kept as that candidate's
    // FALLBACK only (round K fix): placed when the group's found no slot.
    _DimCandidate? duplicates;
    for (final s in selected) {
      if (s.$1 == vertical &&
          s.$2 == axis.position &&
          (s.$3 - coord).abs() <= mmPx) {
        duplicates = s.$4;
        break;
      }
    }
    // The end with the lower along-run coordinate first, so the stations do
    // not depend on which way the run was drawn.
    final flip = vertical ? r.sa.y > r.sc.y : r.sa.x > r.sc.x;
    final a = flip ? r.c : r.a, c = flip ? r.a : r.c;
    final sa = flip ? r.sc : r.sa, sc = flip ? r.sa : r.sc;
    candidates.add(_DimCandidate(PlanDimKind.mainRun, vertical, r.e.id, scope, [
      for (final f in const [0.5, 0.3, 0.7])
        (
          x: a.x + (c.x - a.x) * f,
          y: a.y + (c.y - a.y) * f,
          sx: sa.x + (sc.x - sa.x) * f,
          sy: sa.y + (sc.y - sa.y) * f,
          clearMm: 0.0,
          id: r.e.id,
        ),
    ], fallbackOf: duplicates));
  }
}
