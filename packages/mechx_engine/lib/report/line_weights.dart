/// Consultant-draft round B (2026-11-28) — the ONE line-weight hierarchy of
/// every issued plan (and the shared sheet chrome): five named pen weights in
/// PAPER millimetres, a presentation-only [PlanLineClass] per drawn run, and
/// the DXF layer that states the same class as the PDF stroke.
///
/// The weights are the ISO 128 / consultant pen ladder:
///
/// | Constant            | mm   | pt   | Used for |
/// |---------------------|------|------|----------|
/// | [kLwMainMm]         | 0.50 | 1.42 | main runs, riser marker circle, sheet frame, heavy detail marks, electrical panels |
/// | [kLwBranchMm]       | 0.35 | 0.99 | branch / unsized runs, duct outlines, node glyphs, legend swatches, electrical routes, title-block outline |
/// | [kLwConnectionMm]   | 0.25 | 0.71 | fixture connections, tie ticks, detail circles, light detail marks |
/// | [kLwAnnotationMm]   | 0.18 | 0.51 | leaders, key circles, key and title-block rules, break marks, flow chevrons |
/// | [kLwBackgroundMm]   | 0.13 | 0.37 | background, grid chain, tie dimension lines |
///
/// The class is PRESENTATION only: it never reads a flow, never feeds a
/// clearance (a single-line stroke width reserves no box) and never changes
/// a size, length, head or verdict. Pure, zero Flutter imports.
library;

import 'dart:math' as math;

import '../network/network.dart';
import '../network/run_chain.dart' show pipeEndsOf;
import '../sizing/network_sizing.dart';
import 'drawing_chrome.dart';
import 'plan_symbols.dart' show kDxfLayerGrid, kDxfLayerRoomName;

/// Points per paper millimetre conversion: `mm × 72 / 25.4`.
double lwPt(double mm) => mm * 72 / 25.4;

/// Main runs, the riser marker circle, the sheet frame, heavy detail marks,
/// electrical panels / loads.
const double kLwMainMm = 0.50;

/// Branch and unsized runs, double-line duct outlines, node glyphs, legend
/// swatches, electrical routes, the title-block outline.
const double kLwBranchMm = 0.35;

/// Fixture / terminal connections, tie ticks, detail circles, light detail
/// marks, the scale bar.
const double kLwConnectionMm = 0.25;

/// Leaders, key circles, key-table and title-block rules, break marks, flow
/// chevrons.
const double kLwAnnotationMm = 0.18;

/// Background linework, the setting-out grid chain (its 0.55 grey kept), the
/// tie dimension and extension lines.
const double kLwBackgroundMm = 0.13;

/// [kLwMainMm] in points (1.42).
final double kLwMainPt = lwPt(kLwMainMm);

/// [kLwBranchMm] in points (0.99).
final double kLwBranchPt = lwPt(kLwBranchMm);

/// [kLwConnectionMm] in points (0.71).
final double kLwConnectionPt = lwPt(kLwConnectionMm);

/// [kLwAnnotationMm] in points (0.51).
final double kLwAnnotationPt = lwPt(kLwAnnotationMm);

/// [kLwBackgroundMm] in points (0.37).
final double kLwBackgroundPt = lwPt(kLwBackgroundMm);

/// The five pen weights in descending order (mm) — the whole ladder.
const List<double> kLineWeightLadderMm = [
  kLwMainMm,
  kLwBranchMm,
  kLwConnectionMm,
  kLwAnnotationMm,
  kLwBackgroundMm,
];

/// A PDF `w` operand for [mm] (two decimals, the exporters' number format).
String pdfLineWidthOp(double mm) => '${lwPt(mm).toStringAsFixed(2)} w';

/// The presentation class of one drawn single-line run.
enum PlanLineClass { main, branch, connection }

/// The pen weight (paper mm) of [c].
double planLineClassMm(PlanLineClass c) => switch (c) {
      PlanLineClass.main => kLwMainMm,
      PlanLineClass.branch => kLwBranchMm,
      PlanLineClass.connection => kLwConnectionMm,
    };

/// The A6 size band of a sized edge — rectangular ducts band on their larger
/// side, round ducts on Ø, pipes on DN (see [strokeBandFor]). The ONE copy
/// (it replaced the two private `_strokeBand` copies of the plan exporters).
int planStrokeBandOf(EdgeSizing s) {
  if (s.isRectangular) {
    final side = math.max(s.width!.inMillimeters, s.height!.inMillimeters);
    return strokeBandFor(sizeMm: side, isDuct: true);
  }
  return strokeBandFor(
      sizeMm: s.diameter.inMillimeters, isDuct: s.service.isAir);
}

/// The plan glyph pass's TERMINAL predicate: a fixture-role node (a draw-off
/// fixture, an air terminal, a sprinkler head …) — the node the plan draws a
/// fixture / terminal glyph at.
bool planNodeIsTerminal(NetNode? n) => n != null && n.role == NodeRole.fixture;

/// A plant node (pump, tank, air unit …).
bool planNodeIsPlant(NetNode? n) => n != null && n.role == NodeRole.plant;

/// The [PlanLineClass] of [edge] in [network] — LOCAL (its own kind, the two
/// end nodes of its PIPE and its own size) and therefore order-independent;
/// it never reads a flow:
///
/// 1. a riser → main;
/// 2. either end a fixture / terminal node → connection;
/// 3. either end a plant node → main;
/// 4. a sized run in band ≥ 1 (DN > 50, duct > 250 mm) → main;
/// 5. otherwise (incl. unsized) → branch.
///
/// Round L-4 — the ends are those of the bent pipe the run belongs to
/// (`pipeEndsOf`: through its bend nodes), so every leg of one pipe strokes
/// on ONE pen; a bend-free run reads its own two ends, as before.
PlanLineClass planLineClassFor(
    NetEdge edge, Network network, Map<String, EdgeSizing> sizing) {
  if (edge.kind == EdgeKind.riser) return PlanLineClass.main;
  final ends = pipeEndsOf(network, edge);
  final a = network.nodeById(ends.$1);
  final b = network.nodeById(ends.$2);
  if (planNodeIsTerminal(a) || planNodeIsTerminal(b)) {
    return PlanLineClass.connection;
  }
  if (planNodeIsPlant(a) || planNodeIsPlant(b)) return PlanLineClass.main;
  final s = sizing[edge.id];
  if (s != null && planStrokeBandOf(s) >= 1) return PlanLineClass.main;
  return PlanLineClass.branch;
}

/// DXF layer suffix of a main-class run on a service layer.
const String kDxfMainLayerSuffix = '-MAIN';

/// DXF layer suffix of a connection-class run on a service layer.
const String kDxfConnLayerSuffix = '-CONN';

/// The DXF layer a [cls] run of a service whose base layer is [baseLayer]
/// goes on: the base (branch) layer itself, `<layer>-MAIN` or
/// `<layer>-CONN` — same ACI colour and linetype as the base.
String dxfClassLayerName(String baseLayer, PlanLineClass cls) => switch (cls) {
      PlanLineClass.branch => baseLayer,
      PlanLineClass.main => '$baseLayer$kDxfMainLayerSuffix',
      PlanLineClass.connection => '$baseLayer$kDxfConnLayerSuffix',
    };

/// The pen weight (paper mm) a DXF [layer] plots at — the ONE layer → weight
/// map the `999 LINEWEIGHT` comment block states (an R12 file carries no
/// group-370 lineweight; a CTB plots by layer). A `-MAIN` / `-CONN` service
/// layer is main / connection, a base service layer branch; the chrome and
/// annotation layers take their own class; anything else branch.
double dxfLayerLineweightMm(String layer) {
  if (layer.endsWith(kDxfMainLayerSuffix)) return kLwMainMm;
  if (layer.endsWith(kDxfConnLayerSuffix)) return kLwConnectionMm;
  if (layer == kDxfLayerAnno || layer == kDxfLayerRoomName) {
    return kLwAnnotationMm; // round K: room names are text only
  }
  if (layer == kDxfLayerGrid ||
      layer == kDxfLayerDims ||
      layer == kDxfLayerUnderlay) {
    return kLwBackgroundMm;
  }
  if (layer == kDxfLayerScale) return kLwConnectionMm;
  // Service layers, the neutral equipment layer, the title block (outline
  // weight), the legend (swatch weight) and the north arrow.
  return kLwBranchMm;
}

/// Round P (2026-11-28) — the four DETAIL pens of a typical installation
/// detail (M-701 / E-701), each stated by its DXF layer suffix so the PDF
/// stroke and the DXF layer read one class: the subject pipe / equipment
/// main, structure (slab, wall, plinth) branch, symbols and fittings
/// connection, hatch background. (Leaders, dimension lines, centre lines
/// and bubbles are annotation lines, on the sheet's text layer.)
enum DetailPen {
  main('-DETL-MAIN', kLwMainMm),
  medium('-DETL-MEDM', kLwBranchMm),
  fine('-DETL-FINE', kLwConnectionMm),
  pattern('-DETL-PATT', kLwBackgroundMm);

  const DetailPen(this.suffix, this.mm);

  /// The DXF layer suffix (`<discipline>-DETL-...`).
  final String suffix;

  /// The pen weight (paper mm).
  final double mm;
}

/// Round P — the detail layer of [pen] in the [discipline] namespace
/// (`M` / `F` / `E`): `M-DETL-MAIN`, `F-DETL-PATT`, ...
String detailLayerName(String discipline, DetailPen pen) =>
    '$discipline${pen.suffix}';

/// Round P — the pen (paper mm) a typical-detail [layer] strokes at: 0.50 /
/// 0.35 / 0.25 / 0.13 for a name ending `-DETL-MAIN` / `-DETL-MEDM` /
/// `-DETL-FINE` / `-DETL-PATT`; null for every other layer (so no existing
/// sheet, which never names a `-DETL-` layer, changes a byte).
double? sldDetailLayerPenMm(String? layer) {
  if (layer == null) return null;
  for (final p in DetailPen.values) {
    if (layer.endsWith(p.suffix)) return p.mm;
  }
  return null;
}

/// The `999` comment block stating each of [layers]' pen weight —
/// `LINEWEIGHT <layer> = <mm> mm`, one per layer in the given order — written
/// right after the HEADER so a reader (or a CTB author) sees the class the
/// PDF strokes. Group 999 is a plain R12 comment: every reader skips it.
String dxfLineweightComments(Iterable<String> layers) =>
    dxfLineweightCommentsOf([for (final l in layers) (l, dxfLayerLineweightMm(l))]);

/// Consultant-draft round F — the same `999 LINEWEIGHT` block for writers
/// whose layers carry their own class (the single-line family, the
/// electrical layout): one `(layer, pen mm)` per line, in the given order.
String dxfLineweightCommentsOf(Iterable<(String, double)> pens) {
  final b = StringBuffer();
  for (final (l, mm) in pens) {
    b.writeln(999);
    b.writeln('LINEWEIGHT $l = ${mm.toStringAsFixed(2)} mm');
  }
  return b.toString();
}
