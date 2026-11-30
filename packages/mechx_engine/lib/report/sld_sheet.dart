/// Discipline-neutral single-line DRAWING primitives — the one geometry both the
/// PDF and DXF exporters render, and the live Flutter canvas paints. Pure
/// (Flutter-free). Originally lived in `electrical_sld_drawing.dart`; lifted here
/// so the MECHANICAL riser single-line (`mechanical_sld_drawing.dart`) can build
/// the same [SldSheet] without depending on the electrical model.
///
/// A renderer switches EXHAUSTIVELY over the sealed [SldPrim] set, so adding a
/// new subtype forces every format (PDF / DXF / canvas) to handle it (golden
/// rule 5 — one solve, generated renders).
library;

import 'drawing_strings.dart';

/// Stroke weight buckets (mapped to real widths by each renderer).
enum SldWeight { thin, medium, thick }

/// Drafting role of a primitive — drives its COLOUR (mirroring the reference
/// drawings' cyan-normal / red-essential split). `source` is the utility / MV /
/// transformer supply chain (electrical) or, on the mechanical riser, the
/// plant / supply-tank head.
///
/// `phaseR` / `phaseS` / `phaseT` mark PHASE-BEARING content (the R/S/T column
/// headers, per-way line-current cells and phase totals on a board schedule) so
/// every renderer can colour the three phases apart — the Indonesian
/// panel-builder red / yellow / blue R-S-T convention. A UI/drawing legend
/// only, deliberately NOT the PUIL/IEC conductor colours (brown/black/grey are
/// indistinguishable on screen); it claims no wiring-colour clause.
enum SldRole { normal, essential, source, phaseR, phaseS, phaseT }

/// A drawing primitive in y-down drawing space. Sealed so renderers switch
/// exhaustively over the small closed set.
sealed class SldPrim {
  const SldPrim();
}

class SldLine extends SldPrim {
  final double x1, y1, x2, y2;
  final SldWeight weight;
  final SldRole role;

  /// Optional explicit CAD layer name (e.g. `E-BUS`). When set, the DXF
  /// renderer places the entity on this layer AS-IS (the builder namespaces
  /// it); null ⇒ the renderer routes by class/weight. PDF + canvas ignore it
  /// (they have no layer concept). Default null ⇒ byte-identical.
  final String? layer;

  /// True ⇒ render as a DASHED line (PDF dash pattern, DXF `DASHED` linetype,
  /// canvas walked dash segments). Default false ⇒ solid, byte-identical.
  final bool dashed;

  /// Fix round 6 (C9) — true ⇒ the plans' DASH-DOT (fire services: PDF
  /// `[10 3 2 3]`, DXF `DASHDOT`), so a legend swatch draws the exact line
  /// style the plans use. Default false ⇒ byte-identical.
  final bool dashDot;

  /// Consultant-draft round F — true ⇒ an ANNOTATION line (a tag / key
  /// leader): the PDF strokes it on the annotation pen ([kLwAnnotationMm],
  /// not scaled with the drawing's [weight] bands) and the DXF puts it on
  /// the namespace's annotation (text) layer, so a leader never prints as
  /// heavy as pipework. Default false ⇒ byte-identical.
  final bool annotation;

  const SldLine(this.x1, this.y1, this.x2, this.y2,
      {this.weight = SldWeight.thin,
      this.role = SldRole.normal,
      this.layer,
      this.dashed = false,
      this.dashDot = false,
      this.annotation = false});
}

class SldRect extends SldPrim {
  final double x, y, w, h;
  final SldWeight weight;
  final SldRole role;
  const SldRect(this.x, this.y, this.w, this.h,
      {this.weight = SldWeight.medium, this.role = SldRole.normal});
}

class SldLabel extends SldPrim {
  final double x, y;
  final String text;
  final double size;
  final bool bold;
  final SldRole role;

  /// Consultant-draft round M — a RIGHT-aligned label (a level tag against
  /// the sheet edge): [x] is still its left edge as drawn, but when the plot
  /// fit grows it to the legibility floor it keeps its RIGHT edge fixed, so it
  /// grows into the drawing instead of past the sheet. Default false ⇒
  /// byte-identical.
  final bool growLeft;

  /// Consultant-draft round M — a CENTRED label (a riser id in its bubble):
  /// grown by the plot fit about its centre, so it stays centred in the
  /// circle drawn round it. Default false ⇒ byte-identical.
  final bool growCentred;
  const SldLabel(this.x, this.y, this.text,
      {this.size = 9,
      this.bold = false,
      this.role = SldRole.normal,
      this.growLeft = false,
      this.growCentred = false});
}

class SldCircle extends SldPrim {
  final double cx, cy, r;
  final SldWeight weight;
  final SldRole role;
  /// Consultant-draft round F — true ⇒ an annotation outline (a riser key
  /// circle), on the annotation pen like [SldLine.annotation].
  final bool annotation;

  /// Round P (2026-11-28) — optional explicit CAD layer, as [SldLine.layer]:
  /// a typical-detail circle names its `-DETL-` pen layer (the PDF strokes it
  /// at that pen, the DXF writes it to that layer). Default null ⇒
  /// byte-identical.
  final String? layer;
  const SldCircle(this.cx, this.cy, this.r,
      {this.weight = SldWeight.thin,
      this.role = SldRole.normal,
      this.annotation = false,
      this.layer});
}

/// One row of the drawing's device legend (symbol meaning).
class SldLegendEntry {
  final String code;
  final String meaning;

  /// Consultant-draft round M — a SYMBOL row: the `kSymbolLibrary` key the
  /// legend draws as a swatch in the code's place ([code] is then blank
  /// space that keeps the swatch's room). Null ⇒ a text row (byte-identical).
  final String? symbolKey;
  const SldLegendEntry(this.code, this.meaning, {this.symbolKey});
}

/// The assembled single-line: drawing-space primitives + bounds + a device
/// legend for the sheet frame (rendered page-fixed by each format).
class SldSheet {
  final List<SldPrim> prims;
  final double minX, minY, maxX, maxY;
  final List<SldLegendEntry> legend;

  /// Title-block facts (the project name + supply summary line), stamped by the
  /// renderer in page space.
  final String supplyNote;

  /// Round 29 (drawings-3-1) — annotations the builder could only place FUSED
  /// into another label. Non-zero ⇒ the PDF / DXF renderers print the plan
  /// pipeline's overlap warning ([planOverlapWarning]) so an illegible sheet
  /// is never issued as if clean. 0 (the default) ⇒ byte-identical.
  final int overlapCount;

  /// Round 43 (electrical-sim-8-riser-floor-band-illegible) — the label size
  /// (pt) this sheet prints at when its pagination could NOT reach
  /// `kMinPlotLabelPt` (a width-bound band no floor split can shrink). Non-null
  /// ⇒ the PDF / DXF renderers print [sldLegibilityWarning] on the sheet, so an
  /// illegible page is never issued silently. Null (the default) ⇒
  /// byte-identical.
  final double? belowMinLabelPt;

  /// Drawing backlog C-4 — tags the builder could only print as numbered KEY
  /// circles (read through the sheet's pipe-key table). Lets a lone-floor
  /// riser page prefer the band height that tags most elements directly.
  /// 0 (the default) ⇒ byte-identical.
  final int keyCount;

  /// Drawing backlog I-2 — of [keyCount], the keys that name a PLANT item
  /// (tank, pump, booster, PRV, water meter) or a trunk pipe between two plant
  /// items: a plant-level riser page re-draws its plant group in its own row
  /// while this is non-zero. 0 (the default) ⇒ byte-identical.
  final int plantKeyCount;

  /// Consultant-draft round M — the riser edges this page draws with a JOG
  /// (the two drawn ends differ in x by 0.5 or more: an end in the plant
  /// row, ends drawn at different plan x, a two-service stack node, a spread
  /// group holding several riser ends). A statistic, never printed.
  final int riserJogCount;

  /// Round M fix (2026-11-28) — the ids of the jogged riser edges
  /// [riserJogCount] counts (each with a cause the round-M jog class lists;
  /// asserted by test). A statistic, never printed.
  final List<String> riserJogEdgeIds;

  /// Consultant-draft round M — the pairs of drawn node-symbol boxes that
  /// intersect on this page. A statistic, never printed.
  final int glyphClashCount;

  /// Round P fix (2026-11-28) — the page is fitted into the WHOLE frame
  /// (A3 less the 40 pt margins and the 12 pt inset, [kSldA3PlotFullFrameH]
  /// high) and anchored at its top-left corner, instead of the area above a
  /// full-width title-block strip. The builder of such a sheet keeps its
  /// content off the bottom-right title-block corner itself (the typical
  /// details lay cells beside the block). Both writers fit it into the same
  /// area, so the PDF and the DXF draw it at one scale. False (the default)
  /// ⇒ byte-identical.
  final bool fullFramePlot;

  const SldSheet({
    required this.prims,
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
    required this.legend,
    required this.supplyNote,
    this.overlapCount = 0,
    this.belowMinLabelPt,
    this.keyCount = 0,
    this.plantKeyCount = 0,
    this.riserJogCount = 0,
    this.riserJogEdgeIds = const [],
    this.glyphClashCount = 0,
    this.fullFramePlot = false,
  });

  /// This sheet flagged as printing at [pt] (below the plotted floor).
  SldSheet withBelowMinLabelPt(double pt) => SldSheet(
        prims: prims,
        minX: minX,
        minY: minY,
        maxX: maxX,
        maxY: maxY,
        legend: legend,
        supplyNote: supplyNote,
        overlapCount: overlapCount,
        belowMinLabelPt: pt,
        keyCount: keyCount,
        plantKeyCount: plantKeyCount,
        riserJogCount: riserJogCount,
        riserJogEdgeIds: riserJogEdgeIds,
        glyphClashCount: glyphClashCount,
        fullFramePlot: fullFramePlot,
      );

  bool get isEmpty => prims.isEmpty;
}

/// Round 43 — the legibility warning a sheet carrying
/// [SldSheet.belowMinLabelPt] prints (EN + ID, ASCII). Null ⇒ nothing.
///
/// Fix round F3 (2026-11-13) — the stamp fires only when the size it PRINTS
/// (one decimal) is strictly below [minPt]: a page fitted to 6.9995 pt reads
/// "7.0 pt", which is the floor, never "7.0 pt (< 7 pt)".
///
/// Round N-4 — in the sheet's [language] (`ID / EN` on a bilingual set).
String? sldLegibilityWarning(double? pt,
        {double minPt = 7,
        DrawingLanguage language = kDefaultDrawingLanguage}) =>
    pt == null || !sldPrintsBelowMinPt(pt, minPt: minPt)
        ? null
        : DrawingStrings(language).stamp(DwgText.warnBelowMinPt, {
            'pt': pt.toStringAsFixed(1),
            'min': minPt.toStringAsFixed(0),
          });

/// Fix round F3 (2026-11-13) — true when [pt], rounded to the one decimal
/// [sldLegibilityWarning] prints, is strictly below [minPt]. The one test
/// every pagination flag and the stamp share, so a sheet is never stamped
/// with a size that reads as the floor itself.
bool sldPrintsBelowMinPt(double pt, {double minPt = 7}) =>
    double.parse(pt.toStringAsFixed(1)) < minPt;
