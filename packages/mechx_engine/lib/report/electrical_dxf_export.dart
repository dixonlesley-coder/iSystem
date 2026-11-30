/// ASCII DXF (R12) export of the electrical single-line — a real CAD-importable
/// drawing deliverable. The electrical mirror of `dxf_export.dart`
/// (`networkToDxf`). Pure: builds a string from the sized system; the app
/// handles file IO. Zero Flutter imports.
///
/// [electricalSldToDxf] renders the SAME professional single-line built in
/// `electrical_sld_drawing.dart` as the PDF — every panel a distribution-board
/// single-line (incomer breaker → busbar → one row per outgoing way with
/// breaker / cable / load / phase / Ib, feeders routed to the sub-panel they
/// supply) — preceded by a TABLES section (CONTINUOUS/DASHED line-types + the
/// class layers) and followed by a model-space title block + device legend.
/// Prims route to CLASS layers a CAD reviewer expects: busbars (thick lines)
/// on `E-BUS`, feeder routing (medium) on `E-FEEDER`, device/way graphics
/// (thin lines, blocks, meter circles) on `E-BREAKER`, labels on `E-TEXT`,
/// the frame/legend on `E-FRAME`, and essential-role graphics on
/// `E-ESSENTIAL` (ACI red) — an explicit `SldLine.layer` wins, used as-is.
/// [powerOneLineToDxf] renders the hybrid power one-line (utility / genset / PV
/// / battery) as boxed nodes joined by feeder LINEs (unchanged — no TABLES).
/// DXF Y is up, so screen Y is negated.
library;

import 'dart:math' as math;

import '../electrical/model.dart';
import '../electrical/panel_results.dart';
import '../electrical/power_oneline.dart';
import '../network/network.dart' show ServiceType;
import 'drawing_chrome.dart'
    show
        DrawingChrome,
        chromeFrameStrings,
        chromeStampLanguage,
        dxfFrameRevisionLines,
        dxfFrameTitleRows,
        kMinPlotLabelPt,
        kPdfTitleBlockWidth,
        kSchematicPaperLabel,
        kTitleBlockRevColW,
        kTitleBlockRevDateColW,
        titleBlockLabelText,
        titleBlockScaleText,
        dxfLayerNameFor,
        dxfLinetypeFor,
        dxfTablesSection,
        dxfText,
        kHelveticaCapHeightEm,
        kSldLegendWrapEm,
        sldLegendEntryLines,
        sldLegendLineCount,
        serviceAciColorFor,
        wrapTitleLines;
import 'drawing_strings.dart';
import 'electrical_sld_drawing.dart';
import 'line_weights.dart'
    show
        PlanLineClass,
        dxfClassLayerName,
        dxfLayerLineweightMm,
        dxfLineweightCommentsOf,
        kLwAnnotationMm,
        kLwBranchMm,
        kLwConnectionMm,
        kLwMainMm,
        sldDetailLayerPenMm;
import 'plan_annotation_layout.dart' show planOverlapWarning;
import 'riser_tags.dart' show RiserSystem, riserServiceCode;
import 'sld_plot_fit.dart';
import 'symbol_library.dart' show kSymbolLibrary, symbolSldPrims;

/// Box footprint (DXF units) for an auto-laid panel / node.
const double _boxW = 200;
const double _boxH = 90;
const double _gapX = 120;
const double _gapY = 80;

// ── Electrical class layers (drafting-style CAD conventions, no `// VERIFY`) ──

/// Busbars — the thick vertical bus lines.
const kDxfLayerEBus = 'E-BUS';

/// Feeder routing runs (medium-weight lines).
const kDxfLayerEFeeder = 'E-FEEDER';

/// Device / board graphics — thin lines, block outlines, meter circles.
const kDxfLayerEBreaker = 'E-BREAKER';

/// All annotation text.
const kDxfLayerEText = 'E-TEXT';

/// Sheet frame: title block + legend.
const kDxfLayerEFrame = 'E-FRAME';

/// Essential (emergency-supply) graphics — ACI red, toggleable as one layer.
const kDxfLayerEEssential = 'E-ESSENTIAL';

// ── Mechanical class layers (N15 — a plumbing riser must NEVER land on E-*) ──

/// Mechanical annotation text.
const kDxfLayerMText = 'M-TEXT';

/// Mechanical sheet frame: title block + legend.
const kDxfLayerMFrame = 'M-FRAME';

/// Mechanical device / detail graphics — glyphs, node boxes, callouts, datum
/// lines. Pipe runs keep their explicit per-service `SldLine.layer` (a service
/// code like `CW`/`V`/`D`); everything else that has no explicit layer lands
/// here instead of the electrical `E-BREAKER`.
const kDxfLayerMDetail = 'M-DETAIL';

// ── Fire-protection class layers (Round 34 — a fire riser is its own
// discipline: F-*, never the mechanical M-*) ───────────────────────────────

/// Fire-protection annotation text.
const kDxfLayerFText = 'F-TEXT';

/// Fire-protection sheet frame: title block + legend.
const kDxfLayerFFrame = 'F-FRAME';

/// Fire-protection device / detail graphics.
const kDxfLayerFDetail = 'F-DETAIL';

/// The DXF layer NAMESPACE an SLD render routes its prims onto. The electrical
/// default is the `E-*` distribution-board set; the MECHANICAL riser (routed
/// here via `sld_export.dart`) passes [mechanical] so a plumbing riser's text /
/// frame / device graphics land on `M-TEXT` / `M-FRAME` / `M-DETAIL` and never
/// on `E-BREAKER` / `E-TEXT` / `E-FRAME` (N15). A pipe LINE carrying an explicit
/// `SldLine.layer` (a service code) still wins under either namespace. A pure
/// drafting-office naming convention, no `// VERIFY`.
class SldDxfLayers {
  /// Thick bus lines (electrical busbars). Mechanical has no bus ⇒ [device].
  final String bus;

  /// Medium feeder-routing lines. Mechanical has no feeder ⇒ [device].
  final String feeder;

  /// Thin device / detail graphics (block outlines, meter circles, glyphs).
  final String device;

  /// All annotation TEXT.
  final String text;

  /// Sheet frame: title block + legend.
  final String frame;

  /// Essential (emergency-supply) graphics. Mechanical has no essential ⇒
  /// [device].
  final String essential;

  final int busAci;
  final int feederAci;
  final int deviceAci;
  final int textAci;
  final int frameAci;
  final int essentialAci;

  const SldDxfLayers({
    required this.bus,
    required this.feeder,
    required this.device,
    required this.text,
    required this.frame,
    required this.essential,
    required this.busAci,
    required this.feederAci,
    required this.deviceAci,
    required this.textAci,
    required this.frameAci,
    required this.essentialAci,
  });

  /// The electrical `E-*` distribution-board namespace (the default — keeps
  /// every electrical export byte-identical, including the ACI table order).
  static const electrical = SldDxfLayers(
    bus: kDxfLayerEBus,
    feeder: kDxfLayerEFeeder,
    device: kDxfLayerEBreaker,
    text: kDxfLayerEText,
    frame: kDxfLayerEFrame,
    essential: kDxfLayerEEssential,
    busAci: 7,
    feederAci: 4,
    deviceAci: 7,
    textAci: 7,
    frameAci: 8,
    essentialAci: 1,
  );

  /// The mechanical `M-*` namespace — bus / feeder / essential collapse onto
  /// `M-DETAIL` (a plumbing riser has neither).
  static const mechanical = SldDxfLayers(
    bus: kDxfLayerMDetail,
    feeder: kDxfLayerMDetail,
    device: kDxfLayerMDetail,
    text: kDxfLayerMText,
    frame: kDxfLayerMFrame,
    essential: kDxfLayerMDetail,
    busAci: 7,
    feederAci: 7,
    deviceAci: 7,
    textAci: 7,
    frameAci: 8,
    essentialAci: 7,
  );

  /// Round 34 (fire-hvac-drawings-no-discipline-split) — the fire-protection
  /// `F-*` namespace (sprinkler / hydrant risers), collapsed like
  /// [mechanical].
  static const fire = SldDxfLayers(
    bus: kDxfLayerFDetail,
    feeder: kDxfLayerFDetail,
    device: kDxfLayerFDetail,
    text: kDxfLayerFText,
    frame: kDxfLayerFFrame,
    essential: kDxfLayerFDetail,
    busAci: 1,
    feederAci: 1,
    deviceAci: 1,
    textAci: 7,
    frameAci: 8,
    essentialAci: 1,
  );

  /// Round 34 — the namespace a riser of [focus] renders onto: [fire] for a
  /// sprinkler / hydrant riser, [mechanical] for everything else (incl. the
  /// combined all-services sheet).
  static SldDxfLayers forRiser(ServiceType? focus) =>
      focus == ServiceType.fireSprinkler || focus == ServiceType.fireHydrant
          ? fire
          : mechanical;

  /// Consultant-draft round M — the layer set of a SYSTEM riser sheet: the
  /// fire system on the fire layers, every other system on the mechanical.
  static SldDxfLayers forRiserSystem(RiserSystem? s) =>
      s == RiserSystem.fire ? fire : mechanical;

  /// The de-duplicated class-layer table rows `(name, aci)` in a stable order
  /// (bus, feeder, device, text, frame, essential) — the first ACI seen for a
  /// name wins, so the collapsed mechanical set lists `M-DETAIL` once. For the
  /// electrical namespace this reproduces the original six-row order verbatim.
  /// Consultant-draft round F — the pen (paper mm) class layer [name] plots
  /// at: device / detail graphics connection, annotation text + leaders
  /// annotation, the frame branch, feeders branch, busbars main (first match
  /// in that order, so a collapsed mechanical `M-DETAIL` reads as detail).
  double penMm(String name) {
    if (name == device) return kLwConnectionMm;
    if (name == text) return kLwAnnotationMm;
    if (name == frame) return kLwBranchMm;
    if (name == essential) return kLwBranchMm;
    if (name == feeder) return kLwBranchMm;
    if (name == bus) return kLwMainMm;
    return kLwBranchMm;
  }

  List<(String, int)> classLayers() {
    final byName = <String, int>{};
    for (final (name, aci) in [
      (bus, busAci),
      (feeder, feederAci),
      (device, deviceAci),
      (text, textAci),
      (frame, frameAci),
      (essential, essentialAci),
    ]) {
      byName.putIfAbsent(name, () => aci);
    }
    return [for (final e in byName.entries) (e.key, e.value)];
  }
}

// Round 27 (export-files-2-4) — the file declares AC1009 (R12), which has
// no per-entity lineweight (group 370 arrived with R2000): none is written.
// The weight bucket of an un-layered line still rides its CLASS layer (bus /
// feeder / device), which a CTB plots by layer.

class _Dxf {
  final StringBuffer b = StringBuffer();

  /// Drawing-review D6 — the model-space X offset of the page being written
  /// (a paginated set lays its pages side by side, one frame each).
  double dx = 0;

  void g(int code, Object value) {
    if (dx != 0 && (code == 10 || code == 11) && value is num) {
      value = value + dx;
    }
    b.writeln(code);
    // drafting-5: every string value is code-page-safe ASCII (no raw `·`).
    b.writeln(value is String ? dxfText(value) : value);
  }

  void begin() {
    g(0, 'SECTION');
    g(2, 'ENTITIES');
  }

  void end() {
    g(0, 'ENDSEC');
    g(0, 'EOF');
  }

  /// A box (4 LINEs) with top-left at ([x],[y]) in screen space (Y negated).
  /// [color] is an optional ACI override (62) — null = inherit the layer colour.
  void box(String layer, double x, double y, double w, double h, {int? color}) {
    void line(double x1, double y1, double x2, double y2) {
      g(0, 'LINE');
      g(8, layer);
      if (color != null) g(62, color);
      g(10, x1);
      g(20, -y1);
      g(11, x2);
      g(21, -y2);
    }

    line(x, y, x + w, y);
    line(x + w, y, x + w, y + h);
    line(x + w, y + h, x, y + h);
    line(x, y + h, x, y);
  }

  void text(String layer, double x, double y, String value,
      {double size = 12, int? color}) {
    g(0, 'TEXT');
    g(8, layer);
    if (color != null) g(62, color);
    g(10, x);
    g(20, -y);
    g(40, size);
    g(1, value);
  }

  void circle(String layer, double cx, double cy, double r, {int? color}) {
    g(0, 'CIRCLE');
    g(8, layer);
    if (color != null) g(62, color);
    g(10, cx);
    g(20, -cy); // DXF Y negated, like box/text/connector
    g(40, r);
  }

  void connector(String layer, double x1, double y1, double x2, double y2,
      {int? color, String? linetype}) {
    g(0, 'LINE');
    g(8, layer);
    if (linetype != null) g(6, linetype);
    if (color != null) g(62, color);
    g(10, x1);
    g(20, -y1);
    g(11, x2);
    g(21, -y2);
  }

  @override
  String toString() => b.toString();
}

/// Render the sized electrical single-line as a DXF document, drawing the SAME
/// professional content as the PDF (`buildElectricalSld`) on the class layers
/// (see the library doc), preceded by a TABLES section defining the line-types
/// + layers so a CAD app resolves colour and dash without guessing. The
/// drawing is model-space (DXF Y up, so screen-space y-down is negated).
///
/// [chrome], when present, extends the frame's title block with the CLIENT /
/// DWG NO / REV / SCALE (`NTS` when unset — a single-line is schematic) /
/// DATE / DRAWN / CHECKED / APPROVED / SHEET rows as a ruled label|value band;
/// null ⇒ the original 96-tall block, byte-identical.
String electricalSldToDxf({
  ElectricalProject? project,
  ElectricalSystemResult? result,
  SldSheet? sheet,
  String? diagramTitle,
  bool overview = false,
  bool sourceChain = false,
  DrawingChrome? chrome,
  String? projectName,
  SldDxfLayers layers = SldDxfLayers.electrical,
}) {
  // Consultant-draft round N-2 — the fallbacks print in the sheet's
  // drawing language (the chrome's); a chrome-less (legacy, non-issued)
  // export keeps its English placeholder.
  final fallbackStrings = _fallbackStrings(chrome);
  diagramTitle ??= fallbackStrings.header(DwgText.titleElectricalSingleLine);
  assert(sheet != null || (project != null && result != null),
      'electricalSldToDxf needs either a prebuilt sheet or project+result');
  final d = _Dxf()..begin();
  // A prebuilt [sheet] wins; else `overview` = the ZOOMED-OUT building
  // single-line (compact panel tree, optional source spine); default = the
  // per-panel detail single-line.
  final built = sheet ??
      (overview
          ? buildElectricalOverview(
              project: project!,
              result: result!,
              sourceChain: sourceChain,
              language: chrome?.language ?? kDefaultDrawingLanguage)
          : buildElectricalSld(
              project: project!,
              result: result!,
              language: chrome?.language ?? kDefaultDrawingLanguage));
  // [projectName] overrides the derived name — a prebuilt sheet (mechanical
  // riser) carries no [project], so the app passes the live name to avoid the
  // `Untitled project` placeholder (N2). Null / empty ⇒ the derived name.
  final pname = (projectName != null && projectName.isNotEmpty)
      ? projectName
      : (project?.name.isNotEmpty ?? false)
          ? project!.name
          : _fallbackStrings(chrome).note(DwgText.untitledProject);
  final sheetResolved = _emitSldPage(d, built,
      diagramTitle: diagramTitle, chrome: chrome, pname: pname, layers: layers);
  d.end();
  return _sldDxfDocument(d, [sheetResolved], layers);
}

/// Drawing-review D6 (2026-11-13) — the DXF twin of a PAGINATED PDF set: every
/// page of [sheets] is written as its OWN frame (drawing + title block +
/// legend) side by side in model space, page i stamping `SHEET i of n` like
/// the PDF page, so the PDF and DXF of one drawing carry the same content
/// (continuation marks, counters, per-page legibility notes). One page ⇒ the
/// single-sheet [electricalSldToDxf] output.
String sldSheetsToDxfSet(
  List<SldSheet> sheets, {
  String? diagramTitle,
  DrawingChrome? chrome,
  String? projectName,
  SldDxfLayers layers = SldDxfLayers.electrical,
}) {
  // Consultant-draft round N-2 — the fallbacks print in the sheet's
  // drawing language (the chrome's); a chrome-less (legacy, non-issued)
  // export keeps its English placeholder.
  final fallbackStrings = _fallbackStrings(chrome);
  diagramTitle ??= fallbackStrings.header(DwgText.titleSingleLine);
  if (sheets.length <= 1) {
    return electricalSldToDxf(
        sheet: sheets.isEmpty
            ? const SldSheet(
                prims: [],
                minX: 0,
                minY: 0,
                maxX: 1,
                maxY: 1,
                legend: [],
                supplyNote: '')
            : sheets.single,
        diagramTitle: diagramTitle,
        chrome: chrome,
        projectName: projectName,
        layers: layers);
  }
  final d = _Dxf()..begin();
  final pname = (projectName != null && projectName.isNotEmpty)
      ? projectName
      : _fallbackStrings(chrome).note(DwgText.untitledProject);
  final resolved = <SldSheet>[];
  var x = 0.0;
  for (var i = 0; i < sheets.length; i++) {
    final base = chrome ?? const DrawingChrome();
    final pageChrome = DrawingChrome(
      drawingNumber: base.drawingNumber,
      revisionNumber: base.revisionNumber,
      sheetIndex: i + 1,
      sheetTotal: sheets.length,
      clientName: base.clientName,
      drawnBy: base.drawnBy,
      checkedBy: base.checkedBy,
      approvedBy: base.approvedBy,
      dateString: base.dateString,
      scaleText: base.scaleText,
      ownerName: base.ownerName,
      consultantName: base.consultantName,
      projectAddress: base.projectAddress,
      issueStatus: base.issueStatus,
      revisions: base.revisions,
      // Round N-4b fix — the page keeps the set's drawing language (its
      // labels and counter were printed in the default language).
      language: base.language,
    );
    d.dx = x - sheets[i].minX;
    final r = _emitSldPage(d, sheets[i],
        diagramTitle: diagramTitle,
        chrome: pageChrome,
        pname: pname,
        layers: layers);
    resolved.add(r);
    // The frame spans the drawing and the title block + legend row below it.
    final w = math.max(r.maxX - r.minX, 720.0);
    x += w + 240;
  }
  d.dx = 0;
  d.end();
  return _sldDxfDocument(d, resolved, layers);
}

/// Write ONE SLD page (plot-fitted drawing, warnings, model-space title block
/// + legend) into [d]; returns the fitted sheet (its prims feed the TABLES).
SldSheet _emitSldPage(
  _Dxf d,
  SldSheet built, {
  required String diagramTitle,
  required DrawingChrome? chrome,
  required String pname,
  required SldDxfLayers layers,
}) {
  // drafting-6: the SAME plot fit the PDF applies — labels grown in place to
  // the minimum plotted size for an A3 fit-to-sheet plot, bounds covering each
  // label's text — so the DXF and the PDF print the same label sizes.
  // Round P fix — a full-frame sheet fits the same whole-frame area the PDF
  // gives it, so both draw it at one scale.
  final sheetResolved = fitSldSheetForPlot(built,
          availW: kSldA3PlotAvailW,
          availH: built.fullFramePlot ? kSldA3PlotFullFrameH : kSldA3PlotAvailH)
      .sheet;

  // Essential prims are drawn ACI red (1); source MV-chain blue (5); normal
  // inherits the layer colour (null). Phase-bearing schedule cells carry the
  // Indonesian R/S/T = red/yellow/blue CAD convention (ACI 1 / 2 / 5 — yellow
  // reads on the CAD model-space background; the PDF prints it as dark amber).
  int? colorFor(SldRole r) => switch (r) {
        SldRole.normal => null,
        SldRole.essential => 1,
        SldRole.source => 5,
        SldRole.phaseR => 1,
        SldRole.phaseS => 2,
        SldRole.phaseT => 5,
      };

  // Class-layer routing (within the active [layers] namespace): an explicit
  // [SldLine.layer] WINS (used as-is); the essential role isolates onto the
  // essential layer (one CAD toggle for the emergency sub-tree); else a line
  // routes by weight — thick busbars → bus, medium feeder runs → feeder, thin
  // device/way graphics → device. Under the mechanical namespace bus/feeder/
  // device all collapse to M-DETAIL, so a plumbing riser never emits E-*.
  // Consultant-draft round B2 — a THICK line on a service layer (a riser)
  // rides `<layer>-MAIN`, the plan DXF's main class layer.
  String lineLayer(SldLine l) =>
      // Consultant-draft round F — a leader rides the annotation layer.
      (l.annotation ? layers.text : null) ??
      _serviceLayerForLine(l)?.$1 ??
      l.layer ??
      (l.role == SldRole.essential
          ? layers.essential
          : switch (l.weight) {
              SldWeight.thick => layers.bus,
              SldWeight.medium => layers.feeder,
              SldWeight.thin => layers.device,
            });
  String shapeLayer(SldRole role) =>
      role == SldRole.essential ? layers.essential : layers.device;

  // Drawing-space primitives (panels / busbars / ways / feeders).
  for (final p in sheetResolved.prims) {
    switch (p) {
      case SldLine():
        d.connector(lineLayer(p), p.x1, p.y1, p.x2, p.y2,
            color: colorFor(p.role),
            linetype: p.dashDot ? 'DASHDOT' : p.dashed ? 'DASHED' : null);
      case SldRect():
        d.box(shapeLayer(p.role), p.x, p.y, p.w, p.h, color: colorFor(p.role));
      case SldLabel():
        // Round 27 (export-files-2-2) — DXF group 40 is the CAP height; the
        // PDF prints this fitted label at em = p.size, whose Helvetica cap
        // height is 0.718 em. The old 1.3 x em printed the DXF label ~1.8x
        // the PDF's relative to the same geometry and overprinted the
        // schedule columns the plot fit had cleared.
        d.text(layers.text, p.x, p.y, p.text,
            size: p.size * kHelveticaCapHeightEm, color: colorFor(p.role));
      case SldCircle():
        d.circle(
            p.annotation ? layers.text : p.layer ?? shapeLayer(p.role),
            p.cx,
            p.cy,
            p.r,
            color: colorFor(p.role));
    }
  }

  // Round 29 (drawings-3-1) — the overlap warning above the drawing when the
  // builder could only place some tags fused into others.
  final overlapNote = planOverlapWarning(sheetResolved.overlapCount,
      language: chromeStampLanguage(chrome));
  if (overlapNote != null) {
    d.text(
        layers.frame, sheetResolved.minX, sheetResolved.minY - 16, overlapNote,
        size: 8);
  }
  // Round 43 — the page-legibility warning (see [SldSheet.belowMinLabelPt]).
  final legNote = sldLegibilityWarning(sheetResolved.belowMinLabelPt,
      minPt: kMinPlotLabelPt,
      language: chromeStampLanguage(chrome));
  if (legNote != null) {
    d.text(layers.frame, sheetResolved.minX,
        sheetResolved.minY - (overlapNote != null ? 28 : 16), legNote,
        size: 8);
  }

  // ── Model-space title block + legend, laid out below the drawing ────────────
  // The chrome's extra rows grow the block below the supply note; absent
  // chrome ⇒ the original 96-tall block (byte-identical bar the layer names).
  final rows = _chromeFrameRows(chrome);
  const rowH = 18.0;
  const tbW = 360.0;
  const labelW = 88.0;
  // Round 27 (export-files-2-3) — the supply note is WORD-WRAPPED to the
  // title box (tbW - 16, Helvetica metrics at the em whose cap height is the
  // written size 10) instead of running out of the box into the LEGEND; each
  // extra line grows the block by [noteLineH].
  const noteSize = 10.0;
  const noteLineH = 14.0;
  const noteEm = noteSize / kHelveticaCapHeightEm;
  final wrapped = wrapTitleLines(sheetResolved.supplyNote, tbW - 16,
          maxSize: noteEm, minSize: noteEm)
      .lines;
  final noteLines = wrapped.isEmpty ? [sheetResolved.supplyNote] : wrapped;
  final noteExtra = (noteLines.length - 1) * noteLineH;
  // Round P fix (2026-11-28) — the drawing TITLE is word-wrapped to the box
  // the same way (Helvetica metrics at the em whose cap height is the
  // written size 12), each extra line growing the block by [titleLineH]; a
  // title that fits on one line writes the bytes it always wrote. A long
  // title (the typical-detail sheets, a long riser title) no longer runs
  // out through the frame.
  const titleSize = 12.0;
  const titleLineH = 16.0;
  const titleEm = titleSize / kHelveticaCapHeightEm;
  final titleWrap = wrapTitleLines(diagramTitle, tbW - 16,
          maxSize: titleEm, minSize: titleEm)
      .lines;
  final titleLines =
      titleWrap.length > 1 ? titleWrap : <String>[diagramTitle];
  final titleExtra = (titleLines.length - 1) * titleLineH;
  final tbH = (rows.isEmpty ? 96.0 : 84.0 + rows.length * rowH + 6.0) +
      noteExtra +
      titleExtra;
  final frameTop = sheetResolved.maxY + 60;
  d.box(layers.frame, sheetResolved.minX, frameTop, tbW, tbH);
  // Drawing-review D6 — the PROJECT / TITLE cell labels the PDF title block
  // prints, so both formats carry the same strings.
  final lang = chrome?.language ?? kDefaultDrawingLanguage;
  d.text(layers.frame, sheetResolved.minX + 8, frameTop + 10,
      titleBlockLabelText('PROJECT', lang),
      size: 5);
  d.text(layers.frame, sheetResolved.minX + 8, frameTop + 22, pname, size: 16);
  d.text(layers.frame, sheetResolved.minX + 8, frameTop + 32,
      titleBlockLabelText('TITLE', lang),
      size: 5);
  for (var i = 0; i < titleLines.length; i++) {
    d.text(layers.frame, sheetResolved.minX + 8,
        frameTop + 44 + i * titleLineH, titleLines[i],
        size: titleSize);
  }
  for (var i = 0; i < noteLines.length; i++) {
    // Consultant-draft round M — a sheet with no supply note (every system
    // riser but the clean-water one) writes no empty TEXT entity; the block
    // keeps its height.
    if (noteLines[i].isEmpty) continue;
    d.text(layers.frame, sheetResolved.minX + 8,
        frameTop + 66 + titleExtra + i * noteLineH, noteLines[i],
        size: noteSize);
  }
  if (rows.isNotEmpty) {
    final x0 = sheetResolved.minX;
    // Band top, below the (wrapped) title and the supply note.
    final bandPad = 84.0 + noteExtra + titleExtra;
    final bandTop = frameTop + bandPad;
    final bandBot = bandTop + rows.length * rowH;
    // Band top rule + full-height label|value divider (the box bottom closes
    // the band 6 units below).
    d.connector(layers.frame, x0, bandTop, x0 + tbW, bandTop);
    d.connector(layers.frame, x0 + labelW, bandTop, x0 + labelW, bandBot);
    for (var i = 0; i < rows.length; i++) {
      final (label, value) = rows[i];
      final rowTop = bandTop + i * rowH;
      // A wrapped value's continuation line (label '') shares its row's cell.
      if (i > 0 && label.isNotEmpty) {
        d.connector(layers.frame, x0, rowTop, x0 + tbW, rowTop);
      }
      if (label.isNotEmpty) {
        d.text(layers.frame, x0 + 8, rowTop + 13, label, size: 7);
      }
      d.text(layers.frame, x0 + labelW + 8, rowTop + 13, value, size: 10);
    }
    d.connector(layers.frame, x0, bandBot, x0 + tbW, bandBot);
  }

  // Consultant-draft round A — the revision table (the PDF's
  // [titleBlockRevisionRows] strings) under the title box, at its width.
  final revLines = dxfFrameRevisionLines(chrome);
  if (revLines.isNotEmpty) {
    final x0 = sheetResolved.minX;
    final top = frameTop + tbH + 12;
    final bot = top + revLines.length * rowH;
    const xDate = tbW * kTitleBlockRevColW / kPdfTitleBlockWidth;
    const xDesc = tbW *
        (kTitleBlockRevColW + kTitleBlockRevDateColW) /
        kPdfTitleBlockWidth;
    d.box(layers.frame, x0, top, tbW, bot - top);
    d.connector(layers.frame, x0 + xDate, top, x0 + xDate, bot);
    d.connector(layers.frame, x0 + xDesc, top, x0 + xDesc, bot);
    for (var i = 0; i < revLines.length; i++) {
      final (rev, date, desc) = revLines[i];
      final rowTop = top + i * rowH;
      final continued = i > 0 && rev.isEmpty && date.isEmpty;
      if (i > 0 && !continued) {
        d.connector(layers.frame, x0, rowTop, x0 + tbW, rowTop);
      }
      final size = i == 0 ? 7.0 : 8.0;
      if (rev.isNotEmpty) {
        d.text(layers.frame, x0 + 6, rowTop + 13, rev, size: size);
      }
      if (date.isNotEmpty) {
        d.text(layers.frame, x0 + xDate + 6, rowTop + 13, date, size: size);
      }
      if (desc.trim().isNotEmpty) {
        d.text(layers.frame, x0 + xDesc + 6, rowTop + 13, desc, size: size);
      }
    }
  }

  if (sheetResolved.legend.isNotEmpty) {
    // F8 follow-up (2026-11-13) — the SAME wrap as the PDF legend
    // ([sldLegendEntryLines] at [kSldLegendWrapEm]); the box is as wide as
    // that wrap at the written text's em (size 9 is the cap height) and grows
    // a row per printed line, so no entry runs out through its border.
    const em = 9 / kHelveticaCapHeightEm;
    final lx = sheetResolved.minX + 400;
    final lines = sldLegendLineCount(sheetResolved.legend);
    d.box(
        layers.frame,
        lx,
        frameTop,
        math.max(300.0, 16 + kSldLegendWrapEm * em),
        math.max(96, 22.0 + lines * 14));
    d.text(layers.frame, lx + 8, frameTop + 16,
        DrawingStrings(lang).header(DwgText.legend),
        size: 11);
    var row = 0;
    for (final e in sheetResolved.legend) {
      final w = sldLegendEntryLines(e);
      for (var k = 0; k < w.lines.length; k++) {
        d.text(layers.frame, lx + 8 + (k == 0 ? 0 : w.indentEm * em),
            frameTop + 32 + row * 14, w.lines[k],
            size: 9);
        // Consultant-draft round M — a symbol row's swatch (the PDF's).
        final sym = k == 0 && e.symbolKey != null
            ? kSymbolLibrary[e.symbolKey]
            : null;
        if (sym != null) {
          const sz = 10.0;
          for (final q in symbolSldPrims(sym,
              cx: lx + 8 + sz / 2,
              cy: frameTop + 32 + row * 14 - 4.5,
              size: sz)) {
            if (q is SldLine) {
              d.connector(layers.frame, q.x1, q.y1, q.x2, q.y2);
            } else if (q is SldCircle) {
              d.circle(layers.frame, q.cx, q.cy, q.r);
            }
          }
        }
        row++;
      }
    }
  }

  return sheetResolved;
}

/// The R12 document around the written ENTITIES of [d]: HEADER + TABLES over
/// every layer the [pages] reference.
String _sldDxfDocument(_Dxf d, List<SldSheet> pages, SldDxfLayers layers) {
  final allPrims = [for (final pg in pages) ...pg.prims];
  // TABLES precede ENTITIES: the shared CONTINUOUS/DASHED/DASHDOT line-types
  // + one LAYER record per class layer of the ACTIVE namespace (electrical:
  // E-ESSENTIAL red, feeder cyan mirroring the reference drawings' cyan-normal,
  // frame grey, 7 elsewhere; mechanical: M-DETAIL / M-TEXT / M-FRAME), plus any
  // explicit per-prim layer name (colour 7, CONTINUOUS) so nothing references
  // an undefined layer.
  final classLayers = layers.classLayers();
  final classNames = {for (final (name, _) in classLayers) name};
  final explicit = <String>{
    for (final p in allPrims)
      if (p is SldLine &&
          p.layer != null &&
          _serviceLayerFor(p.layer) == null &&
          !classNames.contains(p.layer))
        p.layer!,
    // Round P — a typical-detail circle names its pen layer too.
    for (final p in allPrims)
      if (p is SldCircle &&
          !p.annotation &&
          p.layer != null &&
          !classNames.contains(p.layer))
        p.layer!,
  }.toList()
    ..sort();
  // drafting-5: a per-service pipe layer (a riser service code `CW`/`D`/…)
  // resolves to the SAME AIA layer + ACI colour + linetype the plan DXF uses
  // (`P-DOM-CWS` ACI 5 …), so riser and plan DXFs share one layer vocabulary.
  final serviceLayers = <(String, int, String)>{
    for (final p in allPrims)
      if (p is SldLine && _serviceLayerForLine(p) != null)
        _serviceLayerForLine(p)!,
  }.toList()
    ..sort((a, b) => a.$1.compareTo(b.$1));
  final tables = dxfTablesSection(layers: [
    for (final (name, aci) in classLayers) (name, aci, 'CONTINUOUS'),
    ...serviceLayers,
    for (final name in explicit) (name, 7, 'CONTINUOUS'),
  ]);
  // Consultant-draft round F — the pen each declared layer plots at, stated
  // as the plan DXF states its own (R12 carries no group 370): a riser's
  // `-MAIN` service layer main, a run's base layer branch, the detail /
  // device graphics connection, leaders and text annotation.
  final weights = dxfLineweightCommentsOf([
    for (final (name, _) in classLayers) (name, layers.penMm(name)),
    for (final (name, _, _) in serviceLayers)
      (name, dxfLayerLineweightMm(name)),
    for (final name in explicit) (name, sldDetailLayerPenMm(name) ?? kLwBranchMm),
  ]);
  // drafting-5: a minimal HEADER declaring the R12 format.
  return '0\nSECTION\n2\nHEADER\n9\n\$ACADVER\n1\nAC1009\n0\nENDSEC\n' +
      weights +
      tables +
      d.toString();
}

/// The plan DXF's AIA layer `(name, aci, linetype)` for an SLD line's explicit
/// [layer] when it is a riser SERVICE CODE (`CW`, `HW`, `D`, `V`, …), else null
/// (an ordinary explicit layer name, used as-is).
(String, int, String)? _serviceLayerFor(String? layer) {
  if (layer == null) return null;
  for (final s in ServiceType.values) {
    if (riserServiceCode(s) == layer) {
      return (dxfLayerNameFor(s), serviceAciColorFor(s), dxfLinetypeFor(s));
    }
  }
  return null;
}

/// [_serviceLayerFor] for line [l], with a THICK line's layer on the main
/// class (`<layer>-MAIN`, same colour + linetype) — consultant-draft round B2.
(String, int, String)? _serviceLayerForLine(SldLine l) {
  final base = _serviceLayerFor(l.layer);
  if (base == null || l.weight != SldWeight.thick) return base;
  return (
    dxfClassLayerName(base.$1, PlanLineClass.main),
    base.$2,
    base.$3,
  );
}

/// The chrome's title-block rows for the DXF frame — the shared
/// [dxfFrameTitleRows] (ADDRESS / OWNER / CLIENT / CONSULTANT / DWG NO / REV
/// / STATUS / SCALE / DATE / DRAWN / CHECKED / APPROVED / SHEET, filtered
/// present; PROJECT and TITLE print in the frame's own cells). SCALE defaults
/// `NTS @ A3` whenever the chrome is non-empty (a single-line is schematic);
/// null / empty chrome ⇒ no rows.
List<(String, String)> _chromeFrameRows(DrawingChrome? chrome) {
  if (chrome == null || chrome.isEmpty) return const [];
  final st = chrome.scaleText;
  return dxfFrameTitleRows(chrome,
      scaleText: st != null && st.isNotEmpty
          ? st
          : titleBlockScaleText(null, kSchematicPaperLabel));
}

/// Render a [PowerOneLine] as a DXF document — each node a labelled box, each
/// edge a LINE. Nodes are auto-laid in insertion order into a grid (no node
/// coordinates exist in the model).
String powerOneLineToDxf(PowerOneLine oneLine) {
  final d = _Dxf()..begin();
  const cols = 3;

  final pos = <String, ({double x, double y})>{};
  for (var i = 0; i < oneLine.nodes.length; i++) {
    final col = i % cols;
    final row = i ~/ cols;
    pos[oneLine.nodes[i].id] =
        (x: col * (_boxW + _gapX), y: row * (_boxH + _gapY));
  }

  ({double x, double y}) centre(String id) {
    final p = pos[id]!;
    return (x: p.x + _boxW / 2, y: p.y + _boxH / 2);
  }

  for (final edge in oneLine.edges) {
    if (!pos.containsKey(edge.from) || !pos.containsKey(edge.to)) continue;
    final a = centre(edge.from);
    final z = centre(edge.to);
    d.connector('oneline', a.x, a.y, z.x, z.y);
    if (edge.label != null) {
      d.text('oneline', (a.x + z.x) / 2, (a.y + z.y) / 2, edge.label!,
          size: 10);
    }
  }

  for (final node in oneLine.nodes) {
    final at = pos[node.id]!;
    d.box('oneline', at.x, at.y, _boxW, _boxH);
    d.text('oneline', at.x + 8, at.y + 28, node.label, size: 14);
    if (node.sub != null) {
      d.text('oneline', at.x + 8, at.y + 56, node.sub!);
    }
  }

  d.end();
  return d.toString();
}


/// Consultant-draft round N-2 — the strings a title / project-name FALLBACK
/// prints in: the chrome's drawing language; no chrome (a legacy, non-issued
/// export) ⇒ English, so those exports keep their placeholder.
DrawingStrings _fallbackStrings(DrawingChrome? chrome) =>
    chromeFrameStrings(chrome);
