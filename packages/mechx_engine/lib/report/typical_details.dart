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
    show
        DrawingSeries,
        drawingSeriesTitle,
        helveticaTextWidth,
        sheetDrawingNumber;
import 'drawing_strings.dart';
import 'general_notes.dart' show wrapGeneralNote;
import 'lettering.dart';
import 'line_weights.dart';
import 'sld_plot_fit.dart'
    show kSldA3PlotAvailW, kSldLabelAscent, kSldLabelDescent;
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
  TypicalDetail.pipeHanger:
      TypicalDetailDef(TypicalDetail.pipeHanger, DwgText.tdPipeHangerTitle, [
    DetailDimension('S', DwgText.tdPipeHangerDimS),
    DetailDimension('R', DwgText.tdPipeHangerDimR),
  ]),
  TypicalDetail.sleeveFireStop:
      TypicalDetailDef(TypicalDetail.sleeveFireStop, DwgText.tdSleeveTitle, [
    DetailDimension('A', DwgText.tdSleeveDimA),
    DetailDimension('B', DwgText.tdSleeveDimB),
  ]),
  TypicalDetail.floorDrainTrap:
      TypicalDetailDef(TypicalDetail.floorDrainTrap, DwgText.tdDrainTitle, [
    DetailDimension('T', DwgText.tdDrainDimT),
  ]),
  TypicalDetail.pumpSet:
      TypicalDetailDef(TypicalDetail.pumpSet, DwgText.tdPumpTitle, []),
  TypicalDetail.firePumpSet:
      TypicalDetailDef(TypicalDetail.firePumpSet, DwgText.tdFireTitle, []),
  TypicalDetail.storageTank:
      TypicalDetailDef(TypicalDetail.storageTank, DwgText.tdTankTitle, [
    DetailDimension('G', DwgText.tdTankDimG),
    DetailDimension('O', DwgText.tdTankDimO),
  ]),
  TypicalDetail.hydrantBox:
      TypicalDetailDef(TypicalDetail.hydrantBox, DwgText.tdHydrantTitle, [
    DetailDimension('H', DwgText.tdHydrantDimH),
  ]),
  TypicalDetail.sprinklerHead:
      TypicalDetailDef(TypicalDetail.sprinklerHead, DwgText.tdSprinklerTitle, [
    DetailDimension('D', DwgText.tdSprinklerDimD),
    DetailDimension('E', DwgText.tdSprinklerDimE),
  ]),
  TypicalDetail.panelEarthing:
      TypicalDetailDef(TypicalDetail.panelEarthing, DwgText.tdEarthTitle, [
    DetailDimension('H', DwgText.tdEarthDimH),
    DetailDimension('L', DwgText.tdEarthDimL),
    DetailDimension('R', DwgText.tdEarthDimR),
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

/// The longest value the engineer may type for one letter (characters): two
/// lines in the dimension table, so a detail's table never overruns its
/// caption (held by `consultant_draft_p_test.dart`).
const int kTypicalDetailValueMaxChars = 32;

/// Whether [letter] is a dimension letter of [d].
bool isTypicalDetailLetter(TypicalDetail d, String letter) =>
    kTypicalDetailDefs[d]?.dimensions.any((x) => x.letter == letter) ?? false;

/// [value] as stored: trimmed, inner whitespace runs collapsed, capped at
/// [kTypicalDetailValueMaxChars]; null when blank.
String? normalizeTypicalDetailValue(String? value) {
  final v = value?.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
  if (v.isEmpty) return null;
  return v.length > kTypicalDetailValueMaxChars
      ? v.substring(0, kTypicalDetailValueMaxChars).trimRight()
      : v;
}

/// The `.mechx` form of [modes]: `{token: mode}` for the non-auto modes,
/// sorted by token.
Map<String, String> typicalDetailModesToJson(
        Map<TypicalDetail, TypicalDetailMode> modes) =>
    {
      for (final d in TypicalDetail.values)
        if ((modes[d] ?? TypicalDetailMode.auto) != TypicalDetailMode.auto)
          d.storageName: modes[d]!.storageName,
    };

/// Tolerant read of the stored modes: unknown detail tokens and auto /
/// unknown modes are dropped (golden rule 7).
Map<TypicalDetail, TypicalDetailMode> typicalDetailModesFromJson(Object? raw) {
  final out = <TypicalDetail, TypicalDetailMode>{};
  if (raw is! Map) return out;
  for (final e in raw.entries) {
    final d = TypicalDetail.parse(e.key);
    final m = TypicalDetailMode.parse(e.value);
    if (d != null && m != TypicalDetailMode.auto) out[d] = m;
  }
  return out;
}

/// Tolerant read of the stored values `{'<detail>.<letter>': text}`: an
/// unknown detail token or letter, a non-string or blank value is dropped;
/// each kept value is normalised ([normalizeTypicalDetailValue]).
Map<String, String> typicalDetailValuesFromJson(Object? raw) {
  final out = <String, String>{};
  if (raw is! Map) return out;
  for (final e in raw.entries) {
    final key = e.key;
    if (key is! String || e.value is! String) continue;
    final dot = key.indexOf('.');
    if (dot < 0) continue;
    final d = TypicalDetail.parse(key.substring(0, dot));
    final letter = key.substring(dot + 1);
    if (d == null || !isTypicalDetailLetter(d, letter)) continue;
    final v = normalizeTypicalDetailValue(e.value as String);
    if (v != null) out[key] = v;
  }
  return out;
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
const double kTypicalDetailCaptionSize =
    kLetterSubtitlePt / kTypicalDetailScale;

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
      final cy =
          (y1 + y2) / 2 + (kSldLabelAscent - kSldLabelDescent) * size / 2;
      prims.add(SldLabel(above ? x1 - w - 4 : x1 + 4, cy, letter,
          size: size, bold: true));
    }
  }

  /// A dimension LETTER tag beside an element (a size, not a length): the
  /// letter with its left-baseline at ([x], [y]).
  void tag(double x, double y, String letter) => prims
      .add(SldLabel(x, y, letter, size: kTypicalDetailTextSize, bold: true));

  /// A library symbol re-emitted on the fittings pen: a valve in a detail is
  /// the legend's symbol.
  void sym(DrawingSymbol s, double cx, double cy, double size,
      {DetailPen pen = DetailPen.fine, bool rotate = false}) {
    // [rotate]: a quarter turn about the centre (a valve on a vertical pipe).
    (double, double) r(double x, double y) =>
        rotate ? (cx - (y - cy), cy + (x - cx)) : (x, y);
    for (final p in symbolSldPrims(s, cx: cx, cy: cy, size: size)) {
      switch (p) {
        case SldLine():
          final (x1, y1) = r(p.x1, p.y1);
          final (x2, y2) = r(p.x2, p.y2);
          line(x1, y1, x2, y2, pen);
        case SldCircle():
          final (x, y) = r(p.cx, p.cy);
          circle(x, y, p.r, pen);
        default:
          break;
      }
    }
  }

  /// Mirror everything drawn so far left to right about the box centre (a
  /// pump set drawn with its suction train beside the callout column, so
  /// the leaders stay short). Labels are not mirrored (none are drawn on a
  /// mirrored detail; asserted).
  void mirror() {
    const w = kTypicalDetailArtSize;
    for (var i = 0; i < prims.length; i++) {
      final p = prims[i];
      prims[i] = switch (p) {
        SldLine() => SldLine(w - p.x1, p.y1, w - p.x2, p.y2,
            layer: p.layer,
            dashed: p.dashed,
            dashDot: p.dashDot,
            annotation: p.annotation),
        SldCircle() => SldCircle(w - p.cx, p.cy, p.r,
            annotation: p.annotation, layer: p.layer),
        _ => throw StateError('mirror() on a labelled detail'),
      };
    }
    for (var i = 0; i < callouts.length; i++) {
      final c = callouts[i];
      callouts[i] = (x: w - c.x, y: c.y, text: c.text);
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
    case TypicalDetail.floorDrainTrap:
      _floorDrainTrap(a);
    case TypicalDetail.pumpSet:
      _pumpSet(a);
    case TypicalDetail.firePumpSet:
      _firePumpSet(a);
    case TypicalDetail.storageTank:
      _storageTank(a);
    case TypicalDetail.hydrantBox:
      _hydrantBox(a);
    case TypicalDetail.sprinklerHead:
      _sprinklerHead(a);
    case TypicalDetail.panelEarthing:
      _panelEarthing(a);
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

/// Floor drain: a section through the floor build-up — slab, membrane
/// clamped by the drain's flange, screed with its fall to the drain — and
/// the drain's P-trap (seal T) with a cleanout below the slab.
void _floorDrainTrap(_Art a) {
  // Slab (split round the drain opening), membrane, screed top.
  a.box(0, 130, 104, 170, DetailPen.medium);
  a.box(176, 130, 280, 170, DetailPen.medium);
  a.hatch(0, 130, 104, 170);
  a.hatch(176, 130, 280, 170);
  a.line(0, 126, 104, 126, DetailPen.fine, dashed: true); // membrane
  a.line(176, 126, 280, 126, DetailPen.fine, dashed: true);
  a.line(0, 112, 112, 112, DetailPen.medium); // screed / finish top
  a.line(168, 112, 280, 112, DetailPen.medium);
  // Drain body, grating and the membrane clamp flange.
  a.line(112, 112, 112, 138, DetailPen.fine);
  a.line(168, 112, 168, 138, DetailPen.fine);
  a.line(112, 138, 130, 152, DetailPen.fine);
  a.line(168, 138, 150, 152, DetailPen.fine);
  for (var x = 118.0; x <= 162; x += 8) {
    a.line(x, 112, x, 118, DetailPen.fine);
  }
  a.line(112, 118, 168, 118, DetailPen.fine);
  a.box(100, 124, 112, 128, DetailPen.fine);
  a.box(168, 124, 180, 128, DetailPen.fine);
  // Outlet down into the P-trap and out to the branch.
  a.line(130, 152, 130, 210, DetailPen.main);
  a.line(150, 152, 150, 210, DetailPen.main);
  a.arc(170, 210, 40, 0, 180, DetailPen.main);
  a.arc(170, 210, 20, 0, 180, DetailPen.main);
  a.line(190, 210, 190, 190, DetailPen.main);
  a.line(190, 190, 280, 190, DetailPen.main);
  a.line(210, 210, 280, 210, DetailPen.main);
  a.line(130, 210, 150, 210, DetailPen.fine, dashed: true); // water level
  a.box(164, 250, 176, 256, DetailPen.fine); // cleanout plug
  // Fall arrow on the screed, toward the drain.
  a.anno(24, 104, 92, 104);
  a.anno(92, 104, 86, 101);
  a.anno(92, 104, 86, 107);
  // Trap seal T: weir (outlet invert) to the dip.
  a.anno(174, 230, 244, 230);
  a.dim(240, 210, 240, 230, 'T', above: false);
  a.callout(140, 115, DwgText.tdDrainGrate);
  a.callout(50, 104, DwgText.tdDrainFall);
  a.callout(106, 126, DwgText.tdDrainMembrane);
  a.callout(60, 150, DwgText.tdDrainSlab);
  a.callout(150, 230, DwgText.tdDrainTrap);
  a.callout(170, 256, DwgText.tdDrainCleanout);
  a.callout(250, 200, DwgText.tdDrainPipe);
}

/// A flexible connector on a horizontal (or [vertical]) pipe at ([cx], [cy]):
/// a short bellows between two flanges.
void _flex(_Art a, double cx, double cy, {bool vertical = false}) {
  (double, double) p(double u, double v) =>
      vertical ? (cx + v, cy + u) : (cx + u, cy + v);
  void l(double u1, double v1, double u2, double v2) {
    final (x1, y1) = p(u1, v1);
    final (x2, y2) = p(u2, v2);
    a.line(x1, y1, x2, y2, DetailPen.fine);
  }

  l(-8, -7, -8, 7);
  l(8, -7, 8, 7);
  for (var k = 0; k < 4; k++) {
    final u = -8 + k * 4.0;
    l(u, -5, u + 2, 5);
    l(u + 2, 5, u + 4, -5);
  }
}

/// A reducer on a horizontal (or [vertical]) pipe: a trapezium from the
/// small end ([u] = -[len] / 2) to the large end, flat on one side when
/// [eccentric].
void _reducer(_Art a, double cx, double cy, double len,
    {bool vertical = false, bool eccentric = false, bool flip = false}) {
  (double, double) p(double u, double v) =>
      vertical ? (cx + v, cy + u) : (cx + u, cy + v);
  final s = flip ? -1.0 : 1.0;
  final pts = eccentric
      ? [
          p(-len / 2 * s, -5),
          p(len / 2 * s, -5),
          p(len / 2 * s, 9),
          p(-len / 2 * s, 3)
        ]
      : [
          p(-len / 2 * s, -4),
          p(len / 2 * s, -8),
          p(len / 2 * s, 8),
          p(-len / 2 * s, 4)
        ];
  a.poly(pts, DetailPen.fine, close: true);
}

/// A pressure gauge on a stem from ([x], [y]) rising [h] with a cock.
void _gauge(_Art a, double x, double y, double dx) {
  a.line(x, y, x + dx, y, DetailPen.fine);
  a.circle(x + dx + 8, y, 8, DetailPen.fine);
  a.line(x + dx + 8, y, x + dx + 12, y - 5, DetailPen.fine);
}

/// The floor under a pump base: a slab top line with hatch beneath.
void _floor(_Art a, double y) {
  a.line(0, y, 280, y, DetailPen.medium);
  a.hatch(0, y, 280, math.min(280, y + 14));
}

/// Domestic pump set: an end-suction pump and motor on an inertia base with
/// isolators; suction through a gate valve, strainer, flexible connector
/// and eccentric reducer; discharge up through a concentric reducer,
/// flexible connector, check valve, gate valve and pressure gauge.
void _pumpSet(_Art a) {
  _floor(a, 262);
  a.box(36, 228, 244, 248, DetailPen.medium); // inertia base
  for (final x in [52.0, 228.0]) {
    a.poly([(x - 8, 248), (x - 4, 262), (x, 248), (x + 4, 262), (x + 8, 248)],
        DetailPen.fine);
  }
  a.circle(150, 196, 26, DetailPen.main); // pump casing
  a.box(138, 222, 162, 228, DetailPen.fine); // pump foot
  a.box(184, 180, 236, 212, DetailPen.main); // motor
  a.line(176, 196, 184, 196, DetailPen.fine); // coupling
  a.box(196, 212, 224, 228, DetailPen.fine); // motor foot
  // Suction (left) into the pump eye.
  a.line(0, 196, 12, 196, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.gateValve), 22, 196, 20);
  a.line(32, 196, 42, 196, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.strainer), 52, 196, 20);
  a.line(62, 196, 72, 196, DetailPen.main);
  _flex(a, 80, 196);
  a.line(88, 196, 96, 196, DetailPen.main);
  _reducer(a, 106, 196, 20, eccentric: true);
  a.line(116, 196, 124, 196, DetailPen.main);
  // Discharge up from the casing top, then right.
  _reducer(a, 150, 160, 20, vertical: true, flip: true);
  a.line(150, 150, 150, 140, DetailPen.main);
  _flex(a, 150, 132, vertical: true);
  a.line(150, 124, 150, 112, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.checkValve), 150, 102, 20, rotate: true);
  a.line(150, 92, 150, 80, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.gateValve), 150, 70, 20, rotate: true);
  a.line(150, 60, 150, 30, DetailPen.main);
  _gauge(a, 150, 46, 12);
  a.line(150, 30, 280, 30, DetailPen.main);
  a.callout(22, 196, DwgText.tdPumpGateValve);
  a.callout(52, 190, DwgText.tdPumpStrainer);
  a.callout(80, 203, DwgText.tdPumpFlex);
  a.callout(110, 205, DwgText.tdPumpReducer);
  a.callout(156, 102, DwgText.tdPumpCheckValve);
  a.callout(178, 46, DwgText.tdPumpGauge);
  a.callout(150, 170, DwgText.tdPumpPump);
  a.callout(200, 238, DwgText.tdPumpBase);
  a.mirror();
}

/// Fire pump set: suction through an OS&Y gate valve and an eccentric
/// reducer (no strainer) into the fire pump; discharge through a check
/// valve and an OS&Y valve to the header, the relief valve and test header
/// shown as items on it, and the jockey pump beside.
void _firePumpSet(_Art a) {
  _floor(a, 262);
  a.box(20, 228, 196, 248, DetailPen.medium); // base
  a.circle(110, 196, 26, DetailPen.main); // fire pump
  a.box(98, 222, 122, 228, DetailPen.fine);
  a.box(144, 180, 192, 212, DetailPen.main); // driver
  a.line(136, 196, 144, 196, DetailPen.fine);
  a.box(154, 212, 182, 228, DetailPen.fine);
  // Suction: OS&Y valve (stem + handwheel) and eccentric reducer.
  a.line(0, 196, 22, 196, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.gateValve), 32, 196, 20);
  a.line(32, 196, 32, 176, DetailPen.fine);
  a.line(25, 176, 39, 176, DetailPen.fine);
  a.line(42, 196, 56, 196, DetailPen.main);
  _reducer(a, 66, 196, 20, eccentric: true);
  a.line(76, 196, 84, 196, DetailPen.main);
  // Discharge: check valve, OS&Y valve, up to the header.
  a.line(110, 170, 110, 150, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.checkValve), 110, 140, 20, rotate: true);
  a.line(110, 130, 110, 120, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.gateValve), 110, 110, 20, rotate: true);
  a.line(110, 110, 90, 110, DetailPen.fine);
  a.line(90, 103, 90, 117, DetailPen.fine);
  a.line(110, 100, 110, 40, DetailPen.main);
  a.line(110, 40, 280, 40, DetailPen.main);
  // Relief valve on a tee off the discharge, to waste.
  a.line(110, 70, 132, 70, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.checkValve), 142, 70, 20);
  a.poly([(146, 62), (150, 56), (154, 62), (158, 56)], DetailPen.fine);
  a.line(152, 70, 164, 70, DetailPen.main);
  a.line(164, 70, 164, 92, DetailPen.main);
  // Test header off the header end: a manifold with hose valves.
  a.line(250, 40, 250, 70, DetailPen.main);
  a.box(236, 70, 264, 80, DetailPen.fine);
  for (final x in [242.0, 250.0, 258.0]) {
    a.circle(x, 86, 4, DetailPen.fine);
    a.line(x, 80, x, 82, DetailPen.fine);
  }
  // Jockey pump beside, discharging to the header.
  a.circle(236, 216, 12, DetailPen.main);
  a.box(212, 236, 260, 248, DetailPen.medium);
  a.line(236, 204, 236, 160, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.checkValve), 236, 150, 16, rotate: true);
  a.line(236, 142, 236, 112, DetailPen.main);
  a.line(236, 112, 210, 112, DetailPen.main);
  a.line(210, 112, 210, 40, DetailPen.main);
  a.callout(32, 176, DwgText.tdFireOsyValve);
  a.callout(66, 205, DwgText.tdFireReducer);
  a.callout(110, 170, DwgText.tdFirePump);
  a.callout(116, 140, DwgText.tdFireCheckValve);
  a.callout(150, 60, DwgText.tdFireReliefValve);
  a.callout(258, 90, DwgText.tdFireTestHeader);
  a.callout(248, 216, DwgText.tdFireJockey);
  a.mirror();
}

/// Storage tank connections: a section with the float-valve inlet (air gap
/// G over the overflow level), the overflow with its insect screen, the
/// vent, manhole, level switch, the outlet (height O over the floor), the
/// drain and the plinth.
void _storageTank(_Art a) {
  a.box(30, 60, 230, 240, DetailPen.medium); // tank shell
  a.box(20, 240, 240, 256, DetailPen.medium); // plinth
  a.hatch(20, 240, 240, 256);
  a.line(30, 104, 230, 104, DetailPen.fine, dashed: true); // overflow level
  // Inlet from the right with its float valve.
  a.line(196, 76, 280, 76, DetailPen.main);
  a.line(196, 76, 196, 84, DetailPen.main);
  a.box(192, 84, 200, 90, DetailPen.fine);
  a.line(196, 90, 176, 112, DetailPen.fine);
  a.circle(170, 118, 8, DetailPen.fine);
  // Air gap G: the float valve's outlet to the overflow level.
  a.anno(200, 90, 218, 90);
  a.dim(214, 90, 214, 104, 'G', at: (199, 101));
  // Overflow out through the left wall, screened end.
  a.line(0, 104, 30, 104, DetailPen.main);
  a.line(30, 104, 56, 104, DetailPen.main);
  a.box(0, 98, 8, 110, DetailPen.fine);
  a.hatch(0, 98, 8, 110, pitch: 3);
  // Vent with a goose neck and the manhole.
  a.line(70, 60, 70, 34, DetailPen.main);
  a.arc(78, 34, 8, 180, 180, DetailPen.main);
  a.line(86, 34, 86, 42, DetailPen.main);
  a.box(130, 50, 170, 60, DetailPen.fine);
  a.line(126, 50, 174, 50, DetailPen.fine);
  // Level switch hanging from the roof.
  a.line(104, 60, 104, 150, DetailPen.fine);
  a.box(100, 150, 108, 160, DetailPen.fine);
  // Outlet through the right wall, valved; drain low on the left.
  a.line(230, 200, 280, 200, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.gateValve), 256, 200, 18);
  a.line(0, 232, 30, 232, DetailPen.main);
  a.sym(componentSymbol(NodeComponent.gateValve), 14, 232, 14);
  // Outlet height O above the tank floor.
  a.anno(210, 200, 230, 200);
  a.dim(214, 200, 214, 240, 'O');
  a.callout(240, 76, DwgText.tdTankInlet);
  a.callout(4, 110, DwgText.tdTankOverflow);
  a.callout(86, 40, DwgText.tdTankVent);
  a.callout(150, 50, DwgText.tdTankManhole);
  a.callout(108, 155, DwgText.tdTankLevelSwitch);
  a.callout(264, 200, DwgText.tdTankOutlet);
  a.callout(14, 232, DwgText.tdTankDrain);
  a.callout(130, 248, DwgText.tdTankPlinth);
}

/// Hydrant box: an elevation of the cabinet on the wall — landing valve
/// at height H over the finished floor, hose rack / reel and nozzle — fed by
/// the hydrant pipe from below.
void _hydrantBox(_Art a) {
  a.line(0, 252, 280, 252, DetailPen.medium); // finished floor
  a.hatch(0, 252, 280, 266);
  a.box(70, 40, 240, 220, DetailPen.medium); // cabinet
  a.box(78, 48, 232, 212, DetailPen.fine); // door glazing
  // Hose reel / rack.
  a.circle(176, 110, 36, DetailPen.fine);
  a.circle(176, 110, 12, DetailPen.fine);
  a.poly([(206, 168), (220, 176), (220, 184), (206, 176)], DetailPen.fine,
      close: true); // nozzle
  a.line(176, 146, 206, 172, DetailPen.fine); // hose to nozzle
  // Landing valve and its supply.
  a.circle(110, 160, 9, DetailPen.fine);
  a.line(110, 151, 110, 140, DetailPen.fine);
  a.line(104, 140, 116, 140, DetailPen.fine);
  a.line(119, 160, 130, 160, DetailPen.fine);
  a.line(110, 169, 110, 280, DetailPen.main);
  // H: valve centre to the finished floor.
  a.anno(40, 160, 100, 160);
  a.dim(46, 160, 46, 252, 'H');
  a.callout(150, 40, DwgText.tdHydrantCabinet);
  a.callout(200, 82, DwgText.tdHydrantReel);
  a.callout(220, 180, DwgText.tdHydrantNozzle);
  a.callout(119, 160, DwgText.tdHydrantValve);
  a.callout(110, 236, DwgText.tdHydrantPipe);
  a.callout(200, 252, DwgText.tdHydrantFloor);
}

/// Sprinkler branch: a section under the slab — an upright head (deflector
/// D below the slab) and a hanger on the branch, a pendent drop through the
/// ceiling with its escutcheon, the branch end E beyond the last head.
void _sprinklerHead(_Art a) {
  a.box(0, 0, 280, 24, DetailPen.medium); // slab
  a.hatch(0, 0, 280, 24);
  a.line(0, 70, 250, 70, DetailPen.main); // branch
  a.line(0, 80, 250, 80, DetailPen.main);
  a.line(250, 68, 250, 82, DetailPen.main); // end cap
  // Upright head.
  a.line(70, 70, 70, 50, DetailPen.fine);
  a.line(64, 50, 76, 50, DetailPen.fine);
  a.poly([(70, 50), (66, 44), (74, 44)], DetailPen.fine, close: true);
  a.line(62, 42, 78, 42, DetailPen.fine); // deflector
  // D: slab underside to the deflector.
  a.anno(50, 42, 60, 42);
  a.dim(54, 24, 54, 42, 'D', at: (40, 37));
  // Hanger on the branch.
  a.line(130, 24, 130, 66, DetailPen.fine);
  a.line(122, 66, 138, 66, DetailPen.fine);
  a.arc(130, 75, 10, 0, 180, DetailPen.fine);
  // Ceiling and the pendent drop.
  a.line(110, 170, 280, 170, DetailPen.medium);
  a.line(110, 176, 280, 176, DetailPen.medium);
  a.line(196, 80, 196, 186, DetailPen.main);
  a.line(204, 80, 204, 186, DetailPen.main);
  a.line(186, 176, 214, 176, DetailPen.fine); // escutcheon
  a.line(188, 180, 212, 180, DetailPen.fine);
  a.poly([(200, 186), (195, 194), (205, 194)], DetailPen.fine, close: true);
  a.line(190, 196, 210, 196, DetailPen.fine); // deflector
  // E: last head to the branch end.
  a.anno(200, 84, 200, 104);
  a.anno(250, 84, 250, 104);
  a.dim(200, 100, 250, 100, 'E', above: false);
  a.callout(78, 42, DwgText.tdSprinklerUpright);
  a.callout(130, 40, DwgText.tdSprinklerHanger);
  a.callout(30, 80, DwgText.tdSprinklerBranch);
  a.callout(196, 140, DwgText.tdSprinklerDrop);
  a.callout(214, 178, DwgText.tdSprinklerEscutcheon);
  a.callout(206, 196, DwgText.tdSprinklerPendent);
  a.callout(250, 173, DwgText.tdSprinklerCeiling);
}

/// Panel mounting and earthing: a wall panel (bottom at H over the floor)
/// with its gland plate and PE bar, the earth conductor to the main earthing
/// terminal and down to the earth pit and rod (length L, earth resistance
/// R).
void _panelEarthing(_Art a) {
  a.line(0, 150, 280, 150, DetailPen.medium); // finished floor
  a.hatch(0, 150, 200, 164);
  a.hatch(256, 150, 280, 164);
  a.box(70, 16, 170, 120, DetailPen.main); // panel
  a.line(160, 60, 160, 76, DetailPen.fine); // handle
  a.box(80, 98, 156, 106, DetailPen.fine); // PE bar
  for (final x in [90.0, 104.0, 118.0, 132.0, 146.0]) {
    a.circle(x, 102, 2, DetailPen.fine);
  }
  a.box(70, 120, 170, 126, DetailPen.fine); // gland plate
  for (final x in [96.0, 120.0, 144.0]) {
    a.line(x, 126, x, 150, DetailPen.fine); // cables
  }
  // Earth conductor: PE bar → MET on the wall → earth pit.
  a.line(150, 106, 150, 138, DetailPen.medium);
  a.line(150, 138, 214, 138, DetailPen.medium);
  a.box(214, 130, 240, 144, DetailPen.fine); // MET
  a.line(228, 144, 228, 156, DetailPen.medium);
  a.box(204, 150, 252, 176, DetailPen.medium); // pit
  a.line(228, 156, 228, 176, DetailPen.medium);
  a.line(228, 176, 228, 270, DetailPen.main); // rod
  a.line(224, 270, 228, 276, DetailPen.main);
  a.line(232, 270, 228, 276, DetailPen.main);
  // H: panel bottom over the floor; L: rod length; R at the rod.
  a.anno(36, 126, 66, 126);
  a.dim(42, 126, 42, 150, 'H');
  a.anno(232, 176, 266, 176);
  a.anno(232, 270, 266, 270);
  a.dim(260, 176, 260, 270, 'L', above: false);
  a.tag(206, 236, 'R');
  a.callout(120, 40, DwgText.tdEarthPanel);
  a.callout(84, 102, DwgText.tdEarthPeBar);
  a.callout(110, 123, DwgText.tdEarthGland);
  a.callout(180, 138, DwgText.tdEarthConductor);
  a.callout(240, 137, DwgText.tdEarthMet);
  a.callout(210, 164, DwgText.tdEarthPit);
  a.callout(228, 220, DwgText.tdEarthRod);
}

/// [text] wrapped to [width] at [size] like `wrapGeneralNote`, a word wider
/// than the width broken inside itself (an engineer's value may be one long
/// token).
List<String> _wrapHard(String text, double width, double size) {
  final out = <String>[];
  for (final line in wrapGeneralNote(text, width, size: size)) {
    var rest = line;
    while (helveticaTextWidth(rest, size) > width && rest.length > 1) {
      var n = rest.length - 1;
      while (n > 1 && helveticaTextWidth(rest.substring(0, n), size) > width) {
        n--;
      }
      out.add(rest.substring(0, n));
      rest = rest.substring(n);
    }
    out.add(rest);
  }
  return out;
}

// ── Page builder ───────────────────────────────────────────────────────────

/// One placed callout: its wrapped lines, first baseline and leader.
typedef _PlacedCallout = ({List<String> lines, double top, DetailCallout c});

double _calloutHeight(int lines) => lines * kTypicalDetailLinePitch;

/// Stacks [callouts] in the column (cell-local y range [top]..[bottom]),
/// each as near its anchor height as the stack allows, in anchor order so
/// leaders run in the order of their text.
List<_PlacedCallout> _stackCallouts(List<DetailCallout> callouts,
    DrawingStrings t, double top, double bottom, double artY, String schedule) {
  final order = [...callouts]..sort((p, q) {
      final c = p.y.compareTo(q.y);
      return c != 0 ? c : p.x.compareTo(q.x);
    });
  final text = {
    for (final c in callouts)
      c: wrapGeneralNote(
          t.callout(c.text, {'schedule': schedule}), kTypicalDetailCalloutW,
          size: kTypicalDetailTextSize),
  };
  List<double> stack() {
    final h = [for (final c in order) _calloutHeight(text[c]!.length)];
    final tops = <double>[];
    var y = top;
    for (var i = 0; i < order.length; i++) {
      final want = artY + order[i].y - kTypicalDetailLinePitch / 2;
      final at = math.max(y, want);
      tops.add(at);
      y = at + h[i] + kTypicalDetailCalloutGap;
    }
    // Pull back up from the foot when the stack overruns it.
    var limit = bottom;
    for (var i = order.length - 1; i >= 0; i--) {
      if (tops[i] + h[i] > limit) tops[i] = limit - h[i];
      limit = tops[i] - kTypicalDetailCalloutGap;
    }
    if (tops.isNotEmpty && tops.first < top - 1e-9) {
      throw StateError('typical detail callouts overrun their column');
    }
    return tops;
  }

  // The leader of the i-th callout: anchor (art) to its first line (column).
  (double, double, double, double) leader(List<double> tops, int i) => (
        kTypicalDetailArtX + order[i].x,
        artY + order[i].y,
        kTypicalDetailLeaderX,
        tops[i] + (kSldLabelAscent - 0.3) * kTypicalDetailTextSize,
      );
  // Anchor order, then swap any two neighbours whose leaders cross (a
  // far-left anchor pushed below a right-hand one), so no two leaders
  // cross; bounded and deterministic.
  var tops = stack();
  for (var pass = 0; pass < 4 * order.length; pass++) {
    var swapped = false;
    for (var i = 0; i + 1 < order.length && !swapped; i++) {
      if (_segmentsCross(leader(tops, i), leader(tops, i + 1))) {
        final tmp = order[i];
        order[i] = order[i + 1];
        order[i + 1] = tmp;
        tops = stack();
        swapped = true;
      }
    }
    if (!swapped) break;
  }
  return [
    for (var i = 0; i < order.length; i++)
      (lines: text[order[i]]!, top: tops[i], c: order[i]),
  ];
}

bool _segmentsCross(
    (double, double, double, double) a, (double, double, double, double) b) {
  double cross(
          double ax, double ay, double bx, double by, double cx, double cy) =>
      (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
  final (ax1, ay1, ax2, ay2) = a;
  final (bx1, by1, bx2, by2) = b;
  final d1 = cross(ax1, ay1, ax2, ay2, bx1, by1);
  final d2 = cross(ax1, ay1, ax2, ay2, bx2, by2);
  final d3 = cross(bx1, by1, bx2, by2, ax1, ay1);
  final d4 = cross(bx1, by1, bx2, by2, ax2, ay2);
  return d1 * d2 < -1e-9 && d3 * d4 < -1e-9;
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
  String? scheduleNumber,
}) {
  // A pump callout refers to the equipment schedule by its BARE number,
  // as the bubble prints the bare sheet number.
  final scheduleNo = scheduleNumber ??
      sheetDrawingNumber(series: DrawingSeries.equipmentSchedule);
  final t = DrawingStrings(language);
  final pageCount = (details.length / kTypicalDetailsPerPage).ceil();
  final pages = <SldSheet>[];
  const ts = kTypicalDetailTextSize;
  for (var p = 0; p < pageCount; p++) {
    final prims = <SldPrim>[];
    void label(double x, double y, String s, double size,
            {bool bold = false}) =>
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
      prims.addAll(_cell(details[i], i + 1, options, bareSheetNumber,
          scheduleNo, t, kTypicalDetailCellX[k], kTypicalDetailCellTop));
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
      SldRect() =>
        SldRect(p.x + dx, p.y + dy, p.w, p.h, weight: p.weight, role: p.role),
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
    String sheetNo, String scheduleNo, DrawingStrings t, double x0, double y0) {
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
  final placed = _stackCallouts(
      art.callouts,
      t,
      kTypicalDetailArtY,
      kTypicalDetailArtY + kTypicalDetailArtSize,
      kTypicalDetailArtY,
      scheduleNo);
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
  const lastBase =
      ntsBase - kSldLabelAscent * ts - 4 - kSldLabelDescent * capSize;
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
  label(cx - helveticaTextWidth(sheetNo, ts) / 2, cy + 4 + kSldLabelAscent * ts,
      sheetNo, ts);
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
      final value = _wrapHard(typed ?? t.callout(DwgText.tdPerSpec), wrapW, ts);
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
