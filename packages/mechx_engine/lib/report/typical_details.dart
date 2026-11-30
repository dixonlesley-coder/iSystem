/// Round P (2026-11-28) — the TYPICAL INSTALLATION DETAILS: drawing `M-701`
/// (mechanical and fire) and `E-701` (electrical), a set of number-free
/// standard details printed for the content a project draws.
///
/// Principles (the round's owner decisions):
///
///  1. Every detail is drawable with NO number. The picture carries
///     dimension LETTERS and a small dimension table; a letter with no value
///     prints `SESUAI SPESIFIKASI` / `PER SPECIFICATION`.
///  2. The engineer's own value wins: free text per letter, printed as typed,
///     never flagged ([TypicalDetailOptions.values], key `<detail>.<letter>`).
///  3. A detail never restates a solved figure: it refers (`DN sesuai
///     denah`). Presentation only — no size, length, head, verdict, BOM line
///     or price is read or touched.
///  4. A detail prints automatically when the drawn model has the content it
///     shows ([relevantTypicalDetails]); the engineer can force it on or off
///     per detail ([TypicalDetailMode]).
///
/// Page geometry: [kTypicalDetailSheetW] x [kTypicalDetailSheetH] drawing
/// units, WIDE and SHORT so the SLD writers' fit is governed by WIDTH in
/// both the PDF (area above the title block) and the DXF (the fixed A3
/// area): both draw it at [kTypicalDetailScale] points per unit and grow no
/// label. One row of three cells per page; a cell holds the drawing box, a
/// callout column (leaders run from the drawing to the column, so text
/// never crosses linework), the dimension table and a caption band (bubble
/// with the detail number over the bare sheet number, title, `TANPA
/// SKALA`).
///
/// Every stroke takes one of the five named pens: subject pipe / equipment
/// on `<ns>-DETL-MAIN` (0.50), structure on `-DETL-MEDM` (0.35), fittings and
/// symbols on `-DETL-FINE` (0.25), hatch on `-DETL-PATT` (0.13); leaders,
/// dimension lines, centre lines, the cell frame and bubbles are annotation
/// lines (0.18, on the sheet's text layer). Fire details draw on `F-DETL-*`.
/// Every word comes from the drawing string table, every text height from
/// the lettering ladder.
///
/// Pure Dart, no Flutter.
library;

import 'dart:math' as math;

import '../network/network.dart';
import 'drawing_chrome.dart'
    show DrawingSeries, drawingSeriesTitle, helveticaTextWidth;
import 'drawing_strings.dart';
import 'general_notes.dart' show wrapGeneralNote;
import 'lettering.dart';
import 'line_weights.dart';
import 'sld_plot_fit.dart' show kSldA3PlotAvailW, kSldLabelAscent, kSldLabelDescent;
import 'sld_sheet.dart';
import 'symbol_library.dart';

// ── Model ──────────────────────────────────────────────────────────────────

/// The drawing a typical detail issues on.
enum TypicalDetailSheet {
  mechanical(DrawingSeries.mechanicalTypicalDetail),
  electrical(DrawingSeries.electricalTypicalDetail);

  const TypicalDetailSheet(this.series);

  /// The drawing series (`M-7nn` / `E-7nn`).
  final DrawingSeries series;
}

/// One typical detail. The [storageName] is part of the `.mechx` contract:
/// APPEND only, never rename.
enum TypicalDetail {
  pipeHanger('pipeHanger', TypicalDetailSheet.mechanical, 'M'),
  sleeveFireStop('sleeveFireStop', TypicalDetailSheet.mechanical, 'M'),
  floorDrainTrap('floorDrainTrap', TypicalDetailSheet.mechanical, 'M'),
  pumpSet('pumpSet', TypicalDetailSheet.mechanical, 'M'),
  firePumpSet('firePumpSet', TypicalDetailSheet.mechanical, 'F'),
  storageTank('storageTank', TypicalDetailSheet.mechanical, 'M'),
  hydrantBox('hydrantBox', TypicalDetailSheet.mechanical, 'F'),
  sprinklerHead('sprinklerHead', TypicalDetailSheet.mechanical, 'F'),
  panelEarthing('panelEarthing', TypicalDetailSheet.electrical, 'E');

  const TypicalDetail(this.storageName, this.sheet, this.discipline);

  /// The `.mechx` / autosave token (never renamed).
  final String storageName;

  /// The drawing it issues on.
  final TypicalDetailSheet sheet;

  /// The DXF layer namespace of its linework (`M` / `F` / `E`).
  final String discipline;

  /// Tolerant parse of a stored token: unknown ⇒ null (golden rule 7: an
  /// unknown token is dropped on load, never an error).
  static TypicalDetail? parse(Object? raw) {
    for (final d in TypicalDetail.values) {
      if (d.storageName == raw) return d;
    }
    return null;
  }
}

/// One dimension LETTER of a detail. Letters are part of the `.mechx`
/// contract (a typed value is keyed `<detail>.<letter>`): append-only per
/// detail, never renamed.
class DetailDimension {
  final String letter;
  final DwgText description;
  const DetailDimension(this.letter, this.description);
}

/// The fixed definition of one detail: its title and its dimension letters
/// (the picture is drawn by [buildTypicalDetailArt]).
class TypicalDetailDef {
  final TypicalDetail id;
  final DwgText title;
  final List<DetailDimension> dimensions;
  const TypicalDetailDef(this.id, this.title, this.dimensions);
}

/// The definitions, one per implemented detail.
const Map<TypicalDetail, TypicalDetailDef> kTypicalDetailDefs = {
  TypicalDetail.pipeHanger: TypicalDetailDef(
      TypicalDetail.pipeHanger, DwgText.tdPipeHangerTitle, [
    DetailDimension('S', DwgText.tdPipeHangerDimS),
    DetailDimension('R', DwgText.tdPipeHangerDimR),
  ]),
  TypicalDetail.sleeveFireStop: TypicalDetailDef(
      TypicalDetail.sleeveFireStop, DwgText.tdSleeveTitle, [
    DetailDimension('A', DwgText.tdSleeveDimA),
    DetailDimension('B', DwgText.tdSleeveDimB),
  ]),
};

/// Whether a detail prints: [auto] when the drawn model has its content,
/// [always] / [never] the engineer's override.
enum TypicalDetailMode {
  auto('auto'),
  always('always'),
  never('never');

  const TypicalDetailMode(this.storageName);

  /// The `.mechx` / autosave token.
  final String storageName;

  /// Tolerant parse: unknown / missing ⇒ [auto].
  static TypicalDetailMode parse(Object? raw) {
    for (final m in TypicalDetailMode.values) {
      if (m.storageName == raw) return m;
    }
    return auto;
  }
}

/// The key of a typed value of [letter] on [detail]: `<detail>.<letter>`.
String typicalDetailValueKey(TypicalDetail detail, String letter) =>
    '${detail.storageName}.$letter';

/// The engineer's choices: a mode per detail (absent ⇒ auto) and the typed
/// value per `<detail>.<letter>` (absent / blank ⇒ `SESUAI SPESIFIKASI`).
class TypicalDetailOptions {
  final Map<TypicalDetail, TypicalDetailMode> modes;
  final Map<String, String> values;
  const TypicalDetailOptions({this.modes = const {}, this.values = const {}});

  /// The mode of [d] (auto unless overridden).
  TypicalDetailMode modeOf(TypicalDetail d) =>
      modes[d] ?? TypicalDetailMode.auto;

  /// The typed value of [letter] on [d], trimmed; null when none.
  String? valueOf(TypicalDetail d, String letter) {
    final v = values[typicalDetailValueKey(d, letter)]?.trim();
    return v == null || v.isEmpty ? null : v;
  }
}

// ── Selection ──────────────────────────────────────────────────────────────

bool _isPumpNode(NetNode n) =>
    n.component == NodeComponent.pump ||
    n.component == NodeComponent.boosterSet;

bool _isFireService(ServiceType s) =>
    s == ServiceType.fireSprinkler || s == ServiceType.fireHydrant;

/// The details the drawn [net] has content for (plus [panelEarthing] when
/// [hasElectrical] — the electrical set is issued). Reads PRESENCE only, so
/// the result is independent of node / edge order and ids, and the drawn
/// and sizing networks give the same set.
///
/// A pump / booster node is a FIRE pump when any incident edge is a fire
/// service (sprinkler / hydrant) — the rule `mepDutyBindingProvider` uses
/// for the fire pumps M-601 schedules; otherwise a domestic pump.
Set<TypicalDetail> relevantTypicalDetails(Network net,
    {required bool hasElectrical}) {
  final out = <TypicalDetail>{};
  final fireNodes = <String>{};
  for (final e in net.edges) {
    if (e.service.isAir) continue;
    out.add(e.kind == EdgeKind.riser
        ? TypicalDetail.sleeveFireStop
        : TypicalDetail.pipeHanger);
    if (_isFireService(e.service)) {
      fireNodes
        ..add(e.fromId)
        ..add(e.toId);
    }
  }
  for (final n in net.nodes) {
    switch (n.component) {
      case NodeComponent.floorDrain:
        out.add(TypicalDetail.floorDrainTrap);
      case NodeComponent.roofTank || NodeComponent.groundTank:
        out.add(TypicalDetail.storageTank);
      case NodeComponent.hydrantBox || NodeComponent.hoseReel:
        out.add(TypicalDetail.hydrantBox);
      case NodeComponent.sprinklerHead:
        out.add(TypicalDetail.sprinklerHead);
      default:
        break;
    }
    if (_isPumpNode(n)) {
      out.add(fireNodes.contains(n.id)
          ? TypicalDetail.firePumpSet
          : TypicalDetail.pumpSet);
    }
  }
  if (hasElectrical) out.add(TypicalDetail.panelEarthing);
  return out;
}

/// The details [sheet] issues, in print (enum) order: [TypicalDetailMode.
/// always] prints, [TypicalDetailMode.never] does not, [TypicalDetailMode.
/// auto] prints when [relevant]. Empty ⇒ the drawing is not issued (no
/// sheet, no register row, no file).
List<TypicalDetail> issuedTypicalDetails(Set<TypicalDetail> relevant,
        TypicalDetailOptions options, TypicalDetailSheet sheet) =>
    [
      for (final d in TypicalDetail.values)
        if (d.sheet == sheet && kTypicalDetailDefs.containsKey(d))
          if (switch (options.modeOf(d)) {
            TypicalDetailMode.always => true,
            TypicalDetailMode.never => false,
            TypicalDetailMode.auto => relevant.contains(d),
          })
            d,
    ];

// ── Page geometry ──────────────────────────────────────────────────────────

/// Page width / height (drawing units). Width governs the fit in both
/// writers (see the library doc): at the width scale the page is 366 x
/// 0.7244 = 265 pt tall, under the 297.8 pt the PDF leaves above the
/// TALLEST title block a typical-detail drawing can carry (every identity
/// row, a three-line address, four two-line revisions and the bilingual
/// mechanical title, 416.1 pt — held by `consultant_draft_p_test.dart`).
const double kTypicalDetailSheetW = 1500;
const double kTypicalDetailSheetH = 366;

/// The points-per-unit scale both SLD writers draw a page at: the A3 plot
/// width over the page width (0.7244).
const double kTypicalDetailScale = kSldA3PlotAvailW / kTypicalDetailSheetW;

/// Callout / table / letter text: the legend-row lettering (8 pt printed).
const double kTypicalDetailTextSize = kLetterLegendRowPt / kTypicalDetailScale;

/// Detail caption: the sub-title rung (3.5 mm printed).
const double kTypicalDetailCaptionSize = kLetterSubtitlePt / kTypicalDetailScale;

/// Sheet heading: the title rung (5 mm printed).
const double kTypicalDetailHeadingSize = kLetterTitlePt / kTypicalDetailScale;

/// Details per page (one row of two cells).
const int kTypicalDetailsPerPage = 2;

/// Cell x origins, width, top and height (page units).
const List<double> kTypicalDetailCellX = [20, 760];
const double kTypicalDetailCellW = 720;
const double kTypicalDetailCellTop = 56;
const double kTypicalDetailCellH = 300;

/// The drawing box inside a cell (cell-local): x, y, side.
const double kTypicalDetailArtX = 8;
const double kTypicalDetailArtY = 8;
const double kTypicalDetailArtSize = 280;

/// The callout column (cell-local): leaders end at [kTypicalDetailLeaderX],
/// text starts at [kTypicalDetailCalloutX] and wraps to
/// [kTypicalDetailCalloutW].
const double kTypicalDetailLeaderX = 298;
const double kTypicalDetailCalloutX = 302;
const double kTypicalDetailCalloutW = 170;

/// Line pitch of wrapped text and the gap between two callouts.
const double kTypicalDetailLinePitch = 13.5;
const double kTypicalDetailCalloutGap = 5;

/// The right-hand panel (cell-local x range): the dimension table at its
/// top, the caption (bubble, title, `TANPA SKALA`) at its foot.
const double kTypicalDetailPanelX = 484;
const double kTypicalDetailPanelR = 712;

// ── Drawing helpers (drawing-box coordinates, y-down) ──────────────────────

/// A callout: the anchor on the drawing and its text key.
typedef DetailCallout = ({double x, double y, DwgText text});

/// One detail's picture in its drawing box: strokes, callouts and the
/// dimension-letter labels.
class TypicalDetailArt {
  final List<SldPrim> prims;
  final List<DetailCallout> callouts;
  const TypicalDetailArt(this.prims, this.callouts);
}

class _Art {
  final String ns;
  final prims = <SldPrim>[];
  final callouts = <DetailCallout>[];
  _Art(this.ns);

  String _layer(DetailPen p) => detailLayerName(ns, p);

  void line(double x1, double y1, double x2, double y2, DetailPen pen,
          {bool dashed = false}) =>
      prims.add(SldLine(x1, y1, x2, y2, layer: _layer(pen), dashed: dashed));

  /// A polyline through [pts].
  void poly(List<(double, double)> pts, DetailPen pen, {bool close = false}) {
    for (var i = 0; i + 1 < pts.length; i++) {
      line(pts[i].$1, pts[i].$2, pts[i + 1].$1, pts[i + 1].$2, pen);
    }
    if (close && pts.length > 2) {
      line(pts.last.$1, pts.last.$2, pts.first.$1, pts.first.$2, pen);
    }
  }

  /// A box of four lines (an [SldRect] ignores weight in the DXF, so a
  /// detail never uses one).
  void box(double l, double t, double r, double b, DetailPen pen) =>
      poly([(l, t), (r, t), (r, b), (l, b)], pen, close: true);

  void circle(double cx, double cy, double r, DetailPen pen) =>
      prims.add(SldCircle(cx, cy, r, layer: _layer(pen)));

  /// A chorded arc (15-degree chords, as `symbolUnitStrokes`), angles in
  /// degrees in y-down space (0 = +x, 90 = down).
  void arc(double cx, double cy, double r, double startDeg, double sweepDeg,
      DetailPen pen) {
    final n = math.max(2, (sweepDeg.abs() / 15).ceil());
    (double, double) at(int i) {
      final a = (startDeg + sweepDeg * i / n) * math.pi / 180;
      return (cx + r * math.cos(a), cy + r * math.sin(a));
    }

    for (var i = 0; i < n; i++) {
      final (x1, y1) = at(i);
      final (x2, y2) = at(i + 1);
      line(x1, y1, x2, y2, pen);
    }
  }

  /// 45-degree hatch over the box ([pitch] apart), on the pattern pen.
  void hatch(double l, double t, double r, double b, {double pitch = 8}) {
    // Lines x - y = c for c in a lattice, clipped to the box.
    for (var c = l - b + pitch; c < r - t; c += pitch) {
      // Intersections with the box edges.
      final pts = <(double, double)>[];
      void add(double x, double y) {
        if (x >= l - 1e-9 && x <= r + 1e-9 && y >= t - 1e-9 && y <= b + 1e-9) {
          pts.add((x, y));
        }
      }

      add(l, l - c); // x = l
      add(r, r - c); // x = r
      add(t + c, t); // y = t
      add(b + c, b); // y = b
      if (pts.length < 2) continue;
      pts.sort((p, q) => p.$1.compareTo(q.$1));
      final a = pts.first, z = pts.last;
      if ((z.$1 - a.$1).abs() < 1e-6) continue;
      line(a.$1, a.$2, z.$1, z.$2, DetailPen.pattern);
    }
  }

  /// An annotation line (dimension, extension, centre line).
  void anno(double x1, double y1, double x2, double y2,
          {bool dashDot = false}) =>
      prims.add(SldLine(x1, y1, x2, y2, annotation: true, dashDot: dashDot));

  /// A dimension between ([x1], [y1]) and ([x2], [y2]) (horizontal or
  /// vertical) with 45-degree ticks, its [letter] centred beside it on the
  /// [above] / left side (else below / right).
  void dim(double x1, double y1, double x2, double y2, String letter,
      {bool above = true, (double, double)? at}) {
    anno(x1, y1, x2, y2);
    for (final (x, y) in [(x1, y1), (x2, y2)]) {
      anno(x - 3, y + 3, x + 3, y - 3);
    }
    if (at != null) {
      tag(at.$1, at.$2, letter); // a short dimension: the letter beside it
      return;
    }
    const size = kTypicalDetailTextSize;
    final w = helveticaTextWidth(letter, size);
    if ((y1 - y2).abs() < 1e-9) {
      final cx = (x1 + x2) / 2 - w / 2;
      prims.add(SldLabel(
          cx,
          above
              ? y1 - kSldLabelDescent * size - 2
              : y1 + kSldLabelAscent * size + 2,
          letter,
          size: size,
          bold: true));
    } else {
      final cy = (y1 + y2) / 2 + (kSldLabelAscent - kSldLabelDescent) * size / 2;
      prims.add(SldLabel(above ? x1 - w - 4 : x1 + 4, cy, letter,
          size: size, bold: true));
    }
  }

  /// A dimension LETTER tag beside an element (a size, not a length): the
  /// letter with its left-baseline at ([x], [y]).
  void tag(double x, double y, String letter) => prims.add(SldLabel(x, y,
      letter,
      size: kTypicalDetailTextSize, bold: true));

  /// A library symbol re-emitted on the fittings pen: a valve in a detail is
  /// the legend's symbol.
  void sym(DrawingSymbol s, double cx, double cy, double size,
      {DetailPen pen = DetailPen.fine}) {
    for (final p in symbolSldPrims(s, cx: cx, cy: cy, size: size)) {
      switch (p) {
        case SldLine():
          line(p.x1, p.y1, p.x2, p.y2, pen);
        case SldCircle():
          circle(p.cx, p.cy, p.r, pen);
        default:
          break;
      }
    }
  }

  void callout(double x, double y, DwgText text) =>
      callouts.add((x: x, y: y, text: text));

  TypicalDetailArt done() =>
      TypicalDetailArt(List.unmodifiable(prims), List.unmodifiable(callouts));
}

/// The picture of [d] in its [kTypicalDetailArtSize] drawing box.
TypicalDetailArt buildTypicalDetailArt(TypicalDetail d) {
  final a = _Art(d.discipline);
  switch (d) {
    case TypicalDetail.pipeHanger:
      _pipeHanger(a);
    case TypicalDetail.sleeveFireStop:
      _sleeveFireStop(a);
    default:
      throw StateError('no typical detail drawing for $d');
  }
  return a.done();
}

/// Pipe hangers: an elevation of a run on two clevis hangers (spacing S,
/// rod R) beside a section through a trapeze carrying a bare pipe in a
/// U-bolt and an insulated pipe on a saddle, all hung from one slab.
void _pipeHanger(_Art a) {
  // Slab across the top.
  a.box(0, 0, 280, 22, DetailPen.medium);
  a.hatch(0, 0, 280, 22);
  // ── Elevation: two clevis hangers ──
  for (final x in [24.0, 112.0]) {
    a.box(x - 6, 22, x + 6, 28, DetailPen.fine); // anchor
    a.line(x, 28, x, 98, DetailPen.fine); // rod
    a.line(x - 5, 92, x + 5, 92, DetailPen.fine); // nut
    // Clevis strap round the pipe.
    a.line(x - 10, 98, x + 10, 98, DetailPen.fine);
    a.line(x - 10, 98, x - 10, 111, DetailPen.fine);
    a.line(x + 10, 98, x + 10, 111, DetailPen.fine);
    a.arc(x, 111, 10, 0, 180, DetailPen.fine);
  }
  a.line(0, 101, 136, 101, DetailPen.main); // pipe
  a.line(0, 117, 136, 117, DetailPen.main);
  a.anno(68, 109, 136, 109, dashDot: true); // centre line
  // Spacing S between the rods, rod R.
  a.anno(24, 125, 24, 146);
  a.anno(112, 125, 112, 146);
  a.dim(24, 141, 112, 141, 'S');
  a.tag(117, 66, 'R');
  // ── Section: trapeze ──
  for (final x in [168.0, 264.0]) {
    a.box(x - 6, 22, x + 6, 28, DetailPen.fine);
    a.line(x, 28, x, 200, DetailPen.fine);
    a.box(x - 5, 192, x + 5, 198, DetailPen.fine); // nut under channel
  }
  a.box(158, 178, 274, 192, DetailPen.medium); // channel
  a.line(160, 182, 272, 182, DetailPen.medium);
  // Bare pipe in a U-bolt.
  a.circle(196, 163, 13, DetailPen.main);
  a.arc(196, 163, 16, 180, 180, DetailPen.fine);
  a.line(180, 163, 180, 178, DetailPen.fine);
  a.line(212, 163, 212, 178, DetailPen.fine);
  // Insulated pipe on a saddle.
  a.circle(238, 160, 8, DetailPen.main);
  a.circle(238, 160, 16, DetailPen.fine);
  a.arc(238, 160, 18, 35, 110, DetailPen.fine);
  a.line(224, 176, 252, 176, DetailPen.fine);
  a.callout(150, 11, DwgText.tdPipeHangerSlab);
  a.callout(168, 60, DwgText.tdPipeHangerRod);
  a.callout(102, 116, DwgText.tdPipeHangerClevis);
  a.callout(60, 101, DwgText.tdPipeHangerPipe);
  a.callout(196, 147, DwgText.tdPipeHangerUBolt);
  a.callout(250, 172, DwgText.tdPipeHangerSaddle);
  a.callout(216, 192, DwgText.tdPipeHangerTrapeze);
}

/// Sleeve and fire stop: a riser through a slab in a projecting sleeve
/// (clearance A, projection B) with fire stop in the annulus and a riser
/// clamp bearing on the slab, beside a run through a fire-rated wall.
void _sleeveFireStop(_Art a) {
  // Slab (left part) and wall (right).
  a.box(0, 150, 170, 190, DetailPen.medium);
  a.hatch(0, 150, 64, 190);
  a.hatch(116, 150, 170, 190);
  a.box(214, 0, 250, 280, DetailPen.medium);
  a.hatch(214, 0, 250, 94);
  a.hatch(214, 124, 250, 280);
  // Riser pipe x 82..98, sleeve x 70..110 (clearance A) projecting B.
  a.line(82, 0, 82, 280, DetailPen.main);
  a.line(98, 0, 98, 280, DetailPen.main);
  a.anno(90, 0, 90, 60, dashDot: true);
  a.box(70, 124, 76, 190, DetailPen.fine);
  a.box(104, 124, 110, 190, DetailPen.fine);
  // Fire stop in the annulus (fill hatch) between sleeve and pipe.
  a.hatch(76, 140, 82, 190, pitch: 4);
  a.hatch(98, 140, 104, 190, pitch: 4);
  a.line(76, 140, 82, 140, DetailPen.fine);
  a.line(98, 140, 104, 140, DetailPen.fine);
  // Riser clamp: its arms bear on the slab either side of the sleeve.
  a.box(56, 112, 124, 120, DetailPen.fine);
  a.line(58, 120, 58, 150, DetailPen.fine);
  a.line(122, 120, 122, 150, DetailPen.fine);
  // Wall run (y 100..118) through a flush sleeve.
  a.line(170, 100, 280, 100, DetailPen.main);
  a.line(170, 118, 280, 118, DetailPen.main);
  a.box(214, 94, 250, 97, DetailPen.fine);
  a.box(214, 121, 250, 124, DetailPen.fine);
  a.hatch(214, 97, 250, 100, pitch: 4);
  a.hatch(214, 118, 250, 121, pitch: 4);
  // Clearance A (sleeve bore to pipe) and projection B above the slab.
  a.anno(110, 224, 110, 200);
  a.anno(98, 224, 98, 200);
  a.dim(98, 216, 110, 216, 'A', at: (117, 220));
  a.anno(48, 124, 66, 124);
  a.anno(48, 150, 66, 150);
  a.dim(52, 124, 52, 150, 'B');
  a.callout(150, 170, DwgText.tdSleeveSlab);
  a.callout(107, 134, DwgText.tdSleeveSleeve);
  a.callout(79, 175, DwgText.tdSleeveFireStop);
  a.callout(122, 135, DwgText.tdSleeveClamp);
  a.callout(98, 40, DwgText.tdSleeveRiser);
  a.callout(232, 50, DwgText.tdSleeveWall);
}

// ── Page builder ───────────────────────────────────────────────────────────

/// One placed callout: its wrapped lines, first baseline and leader.
typedef _PlacedCallout = ({List<String> lines, double top, DetailCallout c});

double _calloutHeight(int lines) =>
    lines * kTypicalDetailLinePitch;

/// Stacks [callouts] in the column (cell-local y range [top]..[bottom]),
/// each as near its anchor height as the stack allows, in anchor order so
/// leaders run in the order of their text.
List<_PlacedCallout> _stackCallouts(List<DetailCallout> callouts,
    DrawingStrings t, double top, double bottom, double artY) {
  final sorted = [...callouts]..sort((p, q) {
      final c = p.y.compareTo(q.y);
      return c != 0 ? c : p.x.compareTo(q.x);
    });
  final lines = [
    for (final c in sorted)
      wrapGeneralNote(t.callout(c.text), kTypicalDetailCalloutW,
          size: kTypicalDetailTextSize),
  ];
  final h = [for (final l in lines) _calloutHeight(l.length)];
  final tops = <double>[];
  var y = top;
  for (var i = 0; i < sorted.length; i++) {
    final want = artY + sorted[i].y - kTypicalDetailLinePitch / 2;
    final at = math.max(y, want);
    tops.add(at);
    y = at + h[i] + kTypicalDetailCalloutGap;
  }
  // Pull back up from the foot when the stack overruns it.
  var limit = bottom;
  for (var i = sorted.length - 1; i >= 0; i--) {
    if (tops[i] + h[i] > limit) tops[i] = limit - h[i];
    limit = tops[i] - kTypicalDetailCalloutGap;
  }
  if (tops.isNotEmpty && tops.first < top - 1e-9) {
    throw StateError('typical detail callouts overrun their column');
  }
  return [
    for (var i = 0; i < sorted.length; i++)
      (lines: lines[i], top: tops[i], c: sorted[i]),
  ];
}

/// The pages of the typical-detail drawing issuing [details] (in order,
/// numbered 1..n across the pages, three per page), every word in
/// [language]. [bareSheetNumber] is the drawing number each bubble prints
/// under its detail number (`M-701`, never the project-prefixed number).
List<SldSheet> buildTypicalDetailPages({
  required List<TypicalDetail> details,
  TypicalDetailOptions options = const TypicalDetailOptions(),
  required String bareSheetNumber,
  required TypicalDetailSheet sheet,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  final t = DrawingStrings(language);
  final pageCount = (details.length / kTypicalDetailsPerPage).ceil();
  final pages = <SldSheet>[];
  const ts = kTypicalDetailTextSize;
  for (var p = 0; p < pageCount; p++) {
    final prims = <SldPrim>[];
    void label(double x, double y, String s, double size, {bool bold = false}) =>
        prims.add(SldLabel(x, y, s, size: size, bold: bold));
    // Heading, the sheet line and (several pages) LEMBAR i DARI n.
    label(20, 30, drawingSeriesTitle(sheet.series, language: language),
        kTypicalDetailHeadingSize,
        bold: true);
    label(20, 48, t.note(DwgText.tdSheetNote), ts);
    if (pageCount > 1) {
      final sub =
          t.header(DwgText.notesSheetOf, {'i': '${p + 1}', 'n': '$pageCount'});
      label(1480 - helveticaTextWidth(sub, ts), 30, sub, ts);
    }
    for (var k = 0; k < kTypicalDetailsPerPage; k++) {
      final i = p * kTypicalDetailsPerPage + k;
      if (i >= details.length) break;
      prims.addAll(_cell(details[i], i + 1, options, bareSheetNumber, t,
          kTypicalDetailCellX[k], kTypicalDetailCellTop));
    }
    pages.add(SldSheet(
      prims: prims,
      minX: 0,
      minY: 0,
      maxX: kTypicalDetailSheetW,
      maxY: kTypicalDetailSheetH,
      legend: const [],
      supplyNote: '',
    ));
  }
  return pages;
}

SldPrim _shift(SldPrim p, double dx, double dy) => switch (p) {
      SldLine() => SldLine(p.x1 + dx, p.y1 + dy, p.x2 + dx, p.y2 + dy,
          weight: p.weight,
          role: p.role,
          layer: p.layer,
          dashed: p.dashed,
          dashDot: p.dashDot,
          annotation: p.annotation),
      SldRect() => SldRect(p.x + dx, p.y + dy, p.w, p.h,
          weight: p.weight, role: p.role),
      SldLabel() => SldLabel(p.x + dx, p.y + dy, p.text,
          size: p.size, bold: p.bold, role: p.role),
      SldCircle() => SldCircle(p.cx + dx, p.cy + dy, p.r,
          weight: p.weight,
          role: p.role,
          annotation: p.annotation,
          layer: p.layer),
    };

/// One detail cell at page ([x0], [y0]).
List<SldPrim> _cell(TypicalDetail d, int number, TypicalDetailOptions options,
    String sheetNo, DrawingStrings t, double x0, double y0) {
  final def = kTypicalDetailDefs[d]!;
  final art = buildTypicalDetailArt(d);
  final out = <SldPrim>[];
  void anno(double x1, double y1, double x2, double y2) =>
      out.add(SldLine(x0 + x1, y0 + y1, x0 + x2, y0 + y2, annotation: true));
  void label(double x, double y, String s, double size, {bool bold = false}) =>
      out.add(SldLabel(x0 + x, y0 + y, s, size: size, bold: bold));
  const ts = kTypicalDetailTextSize;
  const w = kTypicalDetailCellW, h = kTypicalDetailCellH;
  // Cell frame.
  anno(0, 0, w, 0);
  anno(w, 0, w, h);
  anno(w, h, 0, h);
  anno(0, h, 0, 0);
  // The picture.
  for (final p in art.prims) {
    out.add(_shift(p, x0 + kTypicalDetailArtX, y0 + kTypicalDetailArtY));
  }
  // Callouts: stacked in the column, a leader from each anchor (a dot on
  // it) to its text's first line.
  final placed = _stackCallouts(art.callouts, t, kTypicalDetailArtY,
      kTypicalDetailArtY + kTypicalDetailArtSize, kTypicalDetailArtY);
  for (final pc in placed) {
    final ax = kTypicalDetailArtX + pc.c.x, ay = kTypicalDetailArtY + pc.c.y;
    final base = pc.top + kSldLabelAscent * ts;
    final ly = base - 0.3 * ts;
    anno(ax, ay, kTypicalDetailLeaderX, ly);
    out.add(SldCircle(x0 + ax, y0 + ay, 1.2, annotation: true));
    for (var l = 0; l < pc.lines.length; l++) {
      label(kTypicalDetailCalloutX, base + l * kTypicalDetailLinePitch,
          pc.lines[l], ts);
    }
  }
  // Caption at the panel foot: bubble (number over the bare sheet
  // number), the title wrapped beside it, TANPA SKALA under the title.
  const capSize = kTypicalDetailCaptionSize;
  const capPitch = capSize * 1.2;
  const px = kTypicalDetailPanelX, pr = kTypicalDetailPanelR;
  const foot = kTypicalDetailArtY + kTypicalDetailArtSize;
  final noText = '$number';
  final r = math.max(22.0, helveticaTextWidth(sheetNo, ts) / 2 + 8);
  final tx = px + 2 * r + 10;
  final title = wrapGeneralNote(t.header(def.title), pr - tx, size: capSize);
  const ntsBase = foot - kSldLabelDescent * ts;
  const lastBase = ntsBase -
      kSldLabelAscent * ts -
      4 -
      kSldLabelDescent * capSize;
  final firstBase = lastBase - (title.length - 1) * capPitch;
  final capTop = firstBase - kSldLabelAscent * capSize;
  for (var l = 0; l < title.length; l++) {
    label(tx, firstBase + l * capPitch, title[l], capSize, bold: true);
  }
  label(tx, ntsBase, t.callout(DwgText.tdNotToScale), ts);
  final cx = px + r, cy = math.min((capTop + foot) / 2, foot - r);
  out.add(SldCircle(x0 + cx, y0 + cy, r, annotation: true));
  anno(cx - r, cy, cx + r, cy);
  label(cx - helveticaTextWidth(noText, capSize) / 2, cy - 4, noText, capSize,
      bold: true);
  label(cx - helveticaTextWidth(sheetNo, ts) / 2,
      cy + 4 + kSldLabelAscent * ts, sheetNo, ts);
  final captionTop = math.min(capTop, cy - r);
  // Dimension table at the panel top: per letter its description and, under
  // it, the engineer's value or SESUAI SPESIFIKASI.
  if (def.dimensions.isNotEmpty) {
    const colText = px + 24;
    const wrapW = pr - colText - 8;
    var y = kTypicalDetailArtY;
    anno(px, y, pr, y);
    label(px + 4, y + 12, t.header(DwgText.tdDimensions), ts, bold: true);
    y += 17;
    final top = y;
    for (final dim in def.dimensions) {
      anno(px, y, pr, y);
      final desc = wrapGeneralNote(t.note(dim.description), wrapW, size: ts);
      final typed = options.valueOf(d, dim.letter);
      final value = wrapGeneralNote(typed ?? t.callout(DwgText.tdPerSpec),
          wrapW, size: ts);
      label(px + 6, y + 12, dim.letter, ts, bold: true);
      var ly = y + 12;
      for (final l in desc) {
        label(colText + 4, ly, l, ts);
        ly += kTypicalDetailLinePitch;
      }
      for (final l in value) {
        label(colText + 4, ly, l, ts, bold: true);
        ly += kTypicalDetailLinePitch;
      }
      y += 4 + (desc.length + value.length) * kTypicalDetailLinePitch;
    }
    anno(px, y, pr, y);
    anno(px, kTypicalDetailArtY, px, y);
    anno(pr, kTypicalDetailArtY, pr, y);
    anno(colText, top, colText, y);
    if (y > captionTop - 6) {
      throw StateError('typical detail table overruns its caption');
    }
  }
  return out;
}
