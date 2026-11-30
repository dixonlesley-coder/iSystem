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
/// units filling the whole A3 frame ([SldSheet.fullFramePlot]); width
/// governs the fit in both the PDF and the DXF, so both draw it at
/// [kTypicalDetailScale] points per unit and grow no label. A 2 x 3 grid of
/// cells, less the cells the bottom-right title block would cover
/// ([typicalDetailCellOrigins]); a cell holds the drawing box, a callout
/// column (leaders run from the drawing to the column), the dimension table
/// and a caption band (bubble with the detail number over the bare sheet
/// number, title, `TANPA SKALA`).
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
        DrawingChrome,
        DrawingSeries,
        drawingSeriesTitle,
        helveticaTextWidth,
        kPdfTitleBlockWidth,
        kSchematicPaperLabel,
        pdfTitleBlockHeight,
        sheetDrawingNumber,
        titleBlockScaleText;
import 'drawing_strings.dart';
import 'general_notes.dart' show wrapGeneralNote;
import 'lettering.dart';
import 'line_weights.dart';
import 'sld_plot_fit.dart'
    show
        kSldA3PlotAvailW,
        kSldA3PlotFullFrameH,
        kSldLabelAscent,
        kSldLabelDescent;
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

  /// The typed value of [letter] on [d] as stored
  /// ([normalizeTypicalDetailValue]: trimmed, collapsed, capped at
  /// [kTypicalDetailValueMaxChars]); null when none. Normalised here too, so
  /// a caller that builds options directly can never hand the page builder
  /// a value its dimension table cannot hold.
  String? valueOf(TypicalDetail d, String letter) =>
      normalizeTypicalDetailValue(values[typicalDetailValueKey(d, letter)]);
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

/// Page width / height (drawing units). The page fills the WHOLE A3 frame
/// ([SldSheet.fullFramePlot]: both writers fit it into the
/// 1086.55 x 737.89 pt frame less its inset, top-left anchored) and width
/// governs: 1500 x 0.7244 = 1086.55 pt wide, 1018 x 0.7244 = 737.4 pt tall
/// (under 737.89). The title block sits in the bottom-right corner of the
/// same frame; the cells beside and above it are used, the cells it would
/// cover are not ([typicalDetailCellOrigins]).
const double kTypicalDetailSheetW = 1500;
const double kTypicalDetailSheetH = 1018;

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

/// Cell column x origins, width, the first row's top, the height and the
/// row pitch (page units): a grid of two columns by three rows.
const List<double> kTypicalDetailCellX = [20, 760];
const double kTypicalDetailCellW = 720;
const double kTypicalDetailCellTop = 56;
const double kTypicalDetailCellH = 300;
const double kTypicalDetailRowPitch = 310;
const int kTypicalDetailRows = 3;

/// The title-block height (points, revision table included) a page keeps
/// clear when the caller does not give the real one: above the tallest
/// block a typical-detail drawing can carry (every identity row, a
/// three-line address, four two-line revisions, the bilingual title:
/// 416.1 pt, held by `consultant_draft_p_test.dart`).
const double kTypicalDetailTitleBlockBudgetPt = 420;

/// Clear space (points) kept between a cell and the title block.
const double kTypicalDetailTitleBlockGapPt = 12;

/// The cell origins (page units, reading order) a page offers beside a
/// title block [titleBlockHeightPt] tall: every cell of the 2 x 3 grid that
/// keeps [kTypicalDetailTitleBlockGapPt] off the block. The block's left
/// edge is the frame's right edge less its 190 pt width, its top the frame
/// bottom plus its height, both measured from the drawing's top-left corner
/// (the frame corner plus the writers' 12 pt inset): left
/// (1086.55 + 12 - 190) / 0.7244 = 1254.3 units, top
/// (737.89 + 12 - h) / 0.7244 units. The left column never reaches the
/// block, so every page offers at least three cells.
List<({double x, double y})> typicalDetailCellOrigins(
    double titleBlockHeightPt) {
  const gap = kTypicalDetailTitleBlockGapPt / kTypicalDetailScale;
  const blockLeft =
      (kSldA3PlotAvailW + 12 - kPdfTitleBlockWidth) / kTypicalDetailScale;
  final blockTop =
      (kSldA3PlotFullFrameH + 12 - titleBlockHeightPt) / kTypicalDetailScale;
  return [
    for (var r = 0; r < kTypicalDetailRows; r++)
      for (final x in kTypicalDetailCellX)
        if (x + kTypicalDetailCellW <= blockLeft - gap ||
            kTypicalDetailCellTop +
                    r * kTypicalDetailRowPitch +
                    kTypicalDetailCellH <=
                blockTop - gap)
          (x: x, y: kTypicalDetailCellTop + r * kTypicalDetailRowPitch),
  ];
}

/// The height (points) of the title block the SLD PDF writer stamps on a
/// typical-detail page of [chrome] (revision table included), for the
/// widest sheet counter the drawing can carry ([detailCount] of
/// [detailCount]); 0 with no chrome. Pure.
double typicalDetailTitleBlockHeightPt(DrawingChrome? chrome,
    {required String projectName,
    required String title,
    required int detailCount}) {
  if (chrome == null || chrome.isEmpty) return 0;
  final c = chrome.withSheet(detailCount, detailCount);
  return pdfTitleBlockHeight(c,
      projectName: projectName,
      scaleTextOverride:
          c.scaleText ?? titleBlockScaleText(null, kSchematicPaperLabel),
      titleTextOverride: title);
}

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

/// The callout column width of a detail with no dimension table (a pump
/// set): its panel holds only the caption, so the column takes 90 units of
/// it and most callouts print on one line.
const double kTypicalDetailCalloutWideW = 260;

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

  /// A library symbol inline on a pipe through ([cx], [cy]): the symbol
  /// (turned a quarter when [vertical]) plus the pipe on [pipe] from each
  /// edge of its [size] box to the symbol's body, so the run reads unbroken
  /// with only the symbol knocked out of it.
  void inline(DrawingSymbol s, double cx, double cy, double size,
      {bool vertical = false, DetailPen pipe = DetailPen.main}) {
    sym(s, cx, cy, size, rotate: vertical);
    final e = symbolUnitExtent(s);
    final a0 = (e.minX - 0.5) * size, a1 = (e.maxX - 0.5) * size;
    void stub(double u0, double u1) {
      if (u1 - u0 < 1e-6) return;
      if (vertical) {
        line(cx, cy + u0, cx, cy + u1, pipe);
      } else {
        line(cx + u0, cy, cx + u1, cy, pipe);
      }
    }

    stub(-size / 2, a0);
    stub(a1, size / 2);
  }

  /// A dimension LETTER that names a property rather than a length (a rod
  /// diameter, an earth resistance): the letter at left-baseline ([x], [y])
  /// with a short leader from it to the element at ([ex], [ey]), dotted
  /// there.
  void letterTo(String letter, double x, double y, double ex, double ey) {
    const size = kTypicalDetailTextSize;
    tag(x, y, letter);
    final w = helveticaTextWidth(letter, size);
    anno(x + w + 2, y - 0.35 * size, ex, ey);
    prims.add(SldCircle(ex, ey, 1.2, annotation: true));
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
/// U-bolt and an insulated pipe on a saddle, all hung from one slab. Every
/// callout is anchored on the side of its element facing the callout
/// column.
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
  a.anno(40, 109, 96, 109, dashDot: true); // centre line
  // Spacing S between the rods; the rod diameter R tagged on the rod.
  a.anno(24, 125, 24, 146);
  a.anno(112, 125, 112, 146);
  a.dim(24, 141, 112, 141, 'S');
  a.letterTo('R', 4, 66, 24, 62);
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
  a.callout(280, 11, DwgText.tdPipeHangerSlab);
  a.callout(264, 60, DwgText.tdPipeHangerRod);
  a.callout(124, 109, DwgText.tdPipeHangerPipe);
  a.callout(112, 121, DwgText.tdPipeHangerClevis);
  a.callout(196, 147, DwgText.tdPipeHangerUBolt);
  // On the saddle, 35 degrees below the pipe's centre line.
  a.callout(238 + 18 * math.cos(35 * math.pi / 180),
      160 + 18 * math.sin(35 * math.pi / 180), DwgText.tdPipeHangerSaddle);
  a.callout(274, 185, DwgText.tdPipeHangerTrapeze);
}

/// Sleeve and fire stop: a run through a fire-rated wall in a flush sleeve
/// (top) and, below it, a riser through a slab in a projecting sleeve
/// (clearance A, projection B) with fire stop in the annulus and a riser
/// clamp bearing on the sleeve. The wall and the slab stop short of the
/// callout column, so no leader crosses either.
void _sleeveFireStop(_Art a) {
  // ── Wall penetration (top) ──
  a.box(160, 0, 196, 112, DetailPen.medium); // wall section
  a.hatch(160, 0, 196, 40);
  a.hatch(160, 70, 196, 112);
  a.line(110, 46, 250, 46, DetailPen.main); // run through the wall
  a.line(110, 64, 250, 64, DetailPen.main);
  a.box(160, 40, 196, 43, DetailPen.fine); // flush sleeve
  a.box(160, 67, 196, 70, DetailPen.fine);
  a.hatch(160, 43, 196, 46, pitch: 4); // fire stop
  a.hatch(160, 64, 196, 67, pitch: 4);
  // ── Slab penetration (bottom) ──
  // Riser x 60..76 in a sleeve x 48..88 projecting B above the slab.
  a.line(60, 120, 60, 280, DetailPen.main);
  a.line(76, 120, 76, 280, DetailPen.main);
  a.anno(68, 120, 68, 150, dashDot: true);
  a.box(0, 190, 140, 230, DetailPen.medium); // slab
  a.hatch(0, 190, 48, 230);
  a.hatch(88, 190, 140, 230);
  a.box(48, 166, 54, 230, DetailPen.fine); // sleeve walls
  a.box(82, 166, 88, 230, DetailPen.fine);
  a.hatch(54, 176, 60, 230, pitch: 4); // fire stop in the annulus
  a.hatch(76, 176, 82, 230, pitch: 4);
  a.line(54, 176, 60, 176, DetailPen.fine);
  a.line(76, 176, 82, 176, DetailPen.fine);
  // Riser clamp bearing on the sleeve.
  a.box(40, 158, 96, 166, DetailPen.fine);
  // Projection B (slab top to sleeve top) and clearance A (pipe to sleeve).
  a.anno(12, 166, 38, 166);
  a.dim(20, 166, 20, 190, 'B');
  a.anno(82, 234, 82, 256);
  a.dim(76, 250, 82, 250, 'A', at: (90, 255));
  a.callout(196, 20, DwgText.tdSleeveWall);
  a.callout(76, 135, DwgText.tdSleeveRiser);
  a.callout(96, 162, DwgText.tdSleeveClamp);
  a.callout(88, 170, DwgText.tdSleeveSleeve);
  a.callout(79, 177, DwgText.tdSleeveFireStop);
  a.callout(140, 215, DwgText.tdSleeveSlab);
}

/// Floor drain: a section through the floor build-up — slab, membrane
/// clamped by the drain's flange, screed falling to the drain — and the
/// drain's P-trap (seal T) with a cleanout below. The section is cut short
/// on the right (slab, screed and outlet), so the leaders reach the callout
/// column clear of the construction.
void _floorDrainTrap(_Art a) {
  // Slab (split round the drain opening), membrane, screed top.
  a.box(0, 110, 104, 150, DetailPen.medium);
  a.box(176, 110, 226, 150, DetailPen.medium);
  a.hatch(0, 110, 104, 150);
  a.hatch(176, 110, 226, 150);
  a.line(0, 106, 104, 106, DetailPen.fine, dashed: true); // membrane
  a.line(176, 106, 226, 106, DetailPen.fine, dashed: true);
  a.line(0, 80, 112, 92, DetailPen.medium); // screed falling to the drain
  a.line(168, 92, 226, 92, DetailPen.medium);
  // Drain body, grating and the membrane clamp flange.
  a.line(112, 92, 112, 118, DetailPen.fine);
  a.line(168, 92, 168, 118, DetailPen.fine);
  a.line(112, 118, 130, 132, DetailPen.fine);
  a.line(168, 118, 150, 132, DetailPen.fine);
  for (var x = 118.0; x <= 162; x += 8) {
    a.line(x, 92, x, 98, DetailPen.fine);
  }
  a.line(112, 98, 168, 98, DetailPen.fine);
  a.box(100, 104, 112, 108, DetailPen.fine);
  a.box(168, 104, 180, 108, DetailPen.fine);
  // Outlet down into the P-trap and out to the branch (cut at x 244).
  a.line(130, 132, 130, 190, DetailPen.main);
  a.line(150, 132, 150, 190, DetailPen.main);
  a.arc(170, 190, 40, 0, 180, DetailPen.main);
  a.arc(170, 190, 20, 0, 180, DetailPen.main);
  a.line(190, 190, 190, 170, DetailPen.main);
  a.line(190, 170, 244, 170, DetailPen.main);
  a.line(210, 190, 244, 190, DetailPen.main);
  a.line(130, 190, 150, 190, DetailPen.fine, dashed: true); // water level
  a.box(164, 230, 176, 236, DetailPen.fine); // cleanout plug
  // Fall arrow over the screed, parallel to it, toward the drain.
  a.anno(14, 62, 84, 70);
  a.anno(84, 70, 78.4, 66.3);
  a.anno(84, 70, 77.7, 72.3);
  // Trap seal T: weir (outlet invert) to the dip.
  a.anno(174, 210, 236, 210);
  a.dim(232, 190, 232, 210, 'T', above: false);
  a.callout(40, 80 + 12 * 40 / 112, DwgText.tdDrainFall);
  a.callout(168, 100, DwgText.tdDrainGrate);
  a.callout(226, 106, DwgText.tdDrainMembrane);
  a.callout(226, 130, DwgText.tdDrainSlab);
  a.callout(244, 180, DwgText.tdDrainPipe);
  a.callout(170 + 40 * math.cos(math.pi / 4), 190 + 40 * math.sin(math.pi / 4),
      DwgText.tdDrainTrap);
  a.callout(176, 233, DwgText.tdDrainCleanout);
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

/// A reducer on a horizontal (or [vertical]) pipe centred on ([cx], [cy]),
/// [len] long: the small end at u = -[len] / 2 (left, or top when
/// [vertical]) unless [flip]; flat on the top side when [eccentric].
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

/// A pressure gauge on a horizontal stem from the pipe at ([x], [y]), [dx]
/// long (negative: to the left), with its cock: the dial beyond the stem.
void _gauge(_Art a, double x, double y, double dx) {
  final sx = dx.sign;
  a.line(x, y, x + dx, y, DetailPen.fine);
  a.line(x + dx * 0.5, y - 3, x + dx * 0.5, y + 3, DetailPen.fine); // cock
  final cx = x + dx + sx * 8;
  a.circle(cx, y, 8, DetailPen.fine);
  a.line(cx, y, cx + 4, y - 5, DetailPen.fine); // needle
}

/// A pressure gauge rising on a vertical stem from the pipe at ([x], [y]).
void _gaugeUp(_Art a, double x, double y) {
  a.line(x, y, x, y - 10, DetailPen.fine);
  a.line(x - 3, y - 5, x + 3, y - 5, DetailPen.fine); // cock
  a.circle(x, y - 18, 8, DetailPen.fine);
  a.line(x, y - 18, x + 4, y - 23, DetailPen.fine); // needle
}

/// The floor under a pump base: a slab top line with hatch beneath, from
/// [x0] to [x1].
void _floor(_Art a, double y, {double x0 = 0, double x1 = 280}) {
  a.line(x0, y, x1, y, DetailPen.medium);
  a.hatch(x0, y, x1, math.min(280, y + 14));
}

/// Domestic pump set: an end-suction pump and motor on an inertia base with
/// spring isolators. Suction from the right (the callout side) through a
/// gate valve, a Y-strainer, a flexible connector and an eccentric reducer
/// (flat side up); discharge up through a concentric reducer, flexible
/// connector, check valve, gate valve and a pressure gauge to the header,
/// which leaves to the left. The pipe runs unbroken between the fittings.
void _pumpSet(_Art a) {
  _floor(a, 266);
  a.box(30, 230, 176, 248, DetailPen.medium); // inertia base
  for (final x in [46.0, 160.0]) {
    // Spring isolator under the base.
    a.poly([(x - 8, 248), (x - 4, 266), (x, 248), (x + 4, 266), (x + 8, 248)],
        DetailPen.fine);
  }
  a.circle(130, 196, 26, DetailPen.main); // pump casing
  a.box(118, 222, 142, 230, DetailPen.fine); // pump foot
  a.box(44, 180, 96, 212, DetailPen.main); // motor
  a.line(96, 196, 104, 196, DetailPen.fine); // coupling
  a.box(56, 212, 84, 230, DetailPen.fine); // motor foot
  // Suction from the right into the pump eye (casing edge x 156).
  a.line(156, 196, 160, 196, DetailPen.main);
  _reducer(a, 170, 196, 20, eccentric: true); // small end at the pump
  a.line(180, 196, 184, 196, DetailPen.main);
  _flex(a, 192, 196);
  a.line(200, 196, 246, 196, DetailPen.main); // through the strainer
  a.sym(componentSymbol(NodeComponent.strainer), 220, 196, 28);
  a.inline(componentSymbol(NodeComponent.gateValve), 256, 196, 20);
  a.line(266, 196, 270, 196, DetailPen.main); // cut short of the column
  // Discharge up from the casing top, then left to the header.
  _reducer(a, 130, 160, 20, vertical: true, flip: true);
  a.line(130, 150, 130, 146, DetailPen.main);
  _flex(a, 130, 138, vertical: true);
  a.line(130, 130, 130, 118, DetailPen.main);
  a.inline(componentSymbol(NodeComponent.checkValve), 130, 108, 20,
      vertical: true);
  a.line(130, 98, 130, 90, DetailPen.main);
  a.inline(componentSymbol(NodeComponent.gateValve), 130, 80, 20,
      vertical: true);
  a.line(130, 70, 130, 30, DetailPen.main);
  _gauge(a, 130, 50, 12);
  a.line(130, 30, 0, 30, DetailPen.main);
  a.callout(158, 50, DwgText.tdPumpGauge);
  a.callout(135, 108, DwgText.tdPumpCheckValve);
  // On the casing, 60 degrees above its centre line.
  a.callout(130 + 26 * math.cos(math.pi / 3), 196 - 26 * math.sin(math.pi / 3),
      DwgText.tdPumpPump);
  a.callout(192, 189, DwgText.tdPumpFlex);
  a.callout(262, 200.4, DwgText.tdPumpGateValve);
  // At the foot of the strainer's screen leg.
  a.callout(220 + 0.24 * 28, 196 + 0.32 * 28, DwgText.tdPumpStrainer);
  a.callout(176, 205, DwgText.tdPumpReducer);
  a.callout(176, 239, DwgText.tdPumpBase);
}

/// Fire pump set: suction from the right through an OS&Y gate valve (no
/// strainer) and an eccentric reducer, with a suction gauge; discharge up
/// through a concentric reducer, a discharge gauge, a check valve and an
/// OS&Y valve to the header; a pressure relief valve on a tee off the
/// header, its outlet broken over a drain funnel; a test header with hose
/// valves at the header end; and the jockey pump's discharge joining the
/// header (the jockey itself is not drawn: it is scheduled where provided).
void _firePumpSet(_Art a) {
  _floor(a, 248);
  a.box(30, 230, 176, 248, DetailPen.medium); // base, on the floor
  a.circle(130, 196, 26, DetailPen.main); // fire pump
  a.box(118, 222, 142, 230, DetailPen.fine);
  a.box(44, 180, 96, 212, DetailPen.main); // driver
  a.line(96, 196, 104, 196, DetailPen.fine);
  a.box(56, 212, 84, 230, DetailPen.fine);
  // Suction from the right: reducer, gauge, OS&Y valve (stem + handwheel).
  a.line(156, 196, 166, 196, DetailPen.main);
  _reducer(a, 176, 196, 20, eccentric: true);
  a.line(186, 196, 240, 196, DetailPen.main);
  _gaugeUp(a, 212, 196);
  a.inline(componentSymbol(NodeComponent.gateValve), 250, 196, 20);
  a.line(250, 191.6, 250, 176, DetailPen.fine);
  a.line(243, 176, 257, 176, DetailPen.fine);
  a.line(260, 196, 266, 196, DetailPen.main); // cut short of the column
  // Discharge: reducer, gauge, check valve, OS&Y valve, up to the header.
  _reducer(a, 130, 160, 20, vertical: true, flip: true);
  a.line(130, 150, 130, 118, DetailPen.main);
  _gauge(a, 130, 140, 12);
  a.inline(componentSymbol(NodeComponent.checkValve), 130, 108, 20,
      vertical: true);
  a.line(130, 98, 130, 90, DetailPen.main);
  a.inline(componentSymbol(NodeComponent.gateValve), 130, 80, 20,
      vertical: true);
  a.line(125.6, 80, 112, 80, DetailPen.fine); // OS&Y stem, handwheel
  a.line(112, 73, 112, 87, DetailPen.fine);
  a.line(130, 70, 130, 40, DetailPen.main);
  // Header, to the system on the left; the test header rising at its right
  // end, a manifold with three hose valves.
  a.line(0, 40, 220, 40, DetailPen.main);
  a.line(220, 40, 220, 30, DetailPen.main);
  a.box(204, 24, 236, 30, DetailPen.fine);
  for (final x in [210.0, 220.0, 230.0]) {
    a.line(x, 24, x, 20, DetailPen.fine);
    a.circle(x, 16, 4, DetailPen.fine);
  }
  // Relief valve on a tee off the header, spring beside it, its outlet
  // dropping into a drain funnel (an air break).
  a.line(170, 40, 170, 46, DetailPen.main);
  a.inline(componentSymbol(NodeComponent.gateValve), 170, 56, 20,
      vertical: true);
  a.line(174.4, 56, 178, 56, DetailPen.fine);
  a.poly([(178, 51), (184, 53.5), (178, 56), (184, 58.5), (178, 61)],
      DetailPen.fine);
  a.line(170, 66, 170, 80, DetailPen.main);
  a.poly([(162, 84), (168, 92), (168, 98)], DetailPen.fine);
  a.poly([(178, 84), (172, 92), (172, 98)], DetailPen.fine);
  // The jockey pump's discharge joining the header, broken off above.
  a.line(60, 40, 60, 4, DetailPen.main);
  a.line(54, 8, 66, 0, DetailPen.fine); // break mark
  a.callout(60, 10, DwgText.tdFireJockey);
  a.callout(236, 27, DwgText.tdFireTestHeader);
  a.callout(184, 56, DwgText.tdFireReliefValve);
  a.callout(135, 108, DwgText.tdFireCheckValve);
  a.callout(257, 176, DwgText.tdFireOsyValve);
  a.callout(184, 204.6, DwgText.tdFireReducer);
  // On the casing, 30 degrees below its centre line.
  a.callout(130 + 26 * math.cos(math.pi / 6), 196 + 26 * math.sin(math.pi / 6),
      DwgText.tdFirePump);
}

/// Storage tank connections: a section with the float-valve inlet (air gap
/// G over the overflow level), the screened overflow, the outlet (height O
/// over the floor) and the drain, all on the side facing the callout
/// column; the vent, manhole and level switch from the roof; the plinth.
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
  a.dim(214, 90, 214, 104, 'G', at: (219, 101));
  // Overflow out through the right wall, screened end.
  a.line(206, 104, 272, 104, DetailPen.main);
  a.box(272, 98, 280, 110, DetailPen.fine);
  a.hatch(272, 98, 280, 110, pitch: 3);
  // Vent with a goose neck and the manhole.
  a.line(70, 60, 70, 34, DetailPen.main);
  a.arc(78, 34, 8, 180, 180, DetailPen.main);
  a.line(86, 34, 86, 42, DetailPen.main);
  a.box(190, 50, 226, 60, DetailPen.fine);
  a.line(186, 50, 230, 50, DetailPen.fine);
  // Level switch hanging from the roof.
  a.line(104, 60, 104, 150, DetailPen.fine);
  a.box(100, 150, 108, 160, DetailPen.fine);
  // Outlet and drain through the right wall, each valved.
  a.line(230, 200, 246, 200, DetailPen.main);
  a.inline(componentSymbol(NodeComponent.gateValve), 256, 200, 20);
  a.line(266, 200, 280, 200, DetailPen.main);
  a.line(230, 232, 248, 232, DetailPen.main);
  a.inline(componentSymbol(NodeComponent.gateValve), 256, 232, 16);
  a.line(264, 232, 280, 232, DetailPen.main);
  // Outlet height O above the tank floor.
  a.anno(206, 200, 226, 200);
  a.dim(210, 200, 210, 240, 'O');
  a.callout(86, 38, DwgText.tdTankVent);
  a.callout(226, 55, DwgText.tdTankManhole);
  a.callout(280, 76, DwgText.tdTankInlet);
  a.callout(280, 104, DwgText.tdTankOverflow);
  a.callout(108, 155, DwgText.tdTankLevelSwitch);
  a.callout(280, 200, DwgText.tdTankOutlet);
  a.callout(280, 232, DwgText.tdTankDrain);
  a.callout(240, 248, DwgText.tdTankPlinth);
}

/// Hydrant box: an elevation of the cabinet on the wall — landing valve
/// at height H over the finished floor, hose rack / reel and nozzle — fed by
/// the hydrant pipe from below.
void _hydrantBox(_Art a) {
  a.line(0, 252, 252, 252, DetailPen.medium); // finished floor
  a.hatch(0, 252, 252, 266);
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
  // H: valve centre to the finished floor (the extension line stops short
  // of the valve).
  a.anno(40, 160, 98, 160);
  a.dim(46, 160, 46, 252, 'H');
  a.callout(240, 44, DwgText.tdHydrantCabinet);
  a.callout(212, 110, DwgText.tdHydrantReel);
  // On the valve body, 45 degrees above its centre line.
  a.callout(110 + 9 * math.cos(math.pi / 4), 160 - 9 * math.sin(math.pi / 4),
      DwgText.tdHydrantValve);
  a.callout(220, 180, DwgText.tdHydrantNozzle);
  a.callout(110, 236, DwgText.tdHydrantPipe);
  a.callout(252, 252, DwgText.tdHydrantFloor);
}

/// Sprinkler branch: a section under the slab — an upright head (deflector
/// D below the slab) and a hanger on the branch, a pendent drop near the
/// branch end through the ceiling with its escutcheon, the branch end E
/// beyond the drop.
void _sprinklerHead(_Art a) {
  a.box(0, 0, 280, 24, DetailPen.medium); // slab
  a.hatch(0, 0, 280, 24);
  a.line(0, 70, 262, 70, DetailPen.main); // branch
  a.line(0, 80, 262, 80, DetailPen.main);
  a.line(262, 68, 262, 82, DetailPen.main); // end cap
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
  a.line(150, 170, 280, 170, DetailPen.medium);
  a.line(150, 176, 280, 176, DetailPen.medium);
  a.line(236, 80, 236, 186, DetailPen.main);
  a.line(244, 80, 244, 186, DetailPen.main);
  a.line(226, 176, 254, 176, DetailPen.fine); // escutcheon
  a.line(228, 180, 252, 180, DetailPen.fine);
  a.poly([(240, 186), (235, 194), (245, 194)], DetailPen.fine, close: true);
  a.line(230, 196, 250, 196, DetailPen.fine); // deflector
  // E: the drop's centre line to the branch end.
  a.anno(240, 84, 240, 104, dashDot: true);
  a.anno(262, 84, 262, 104);
  a.dim(240, 100, 262, 100, 'E', above: false);
  a.callout(78, 42, DwgText.tdSprinklerUpright);
  a.callout(130, 56, DwgText.tdSprinklerHanger);
  a.callout(262, 75, DwgText.tdSprinklerBranch);
  a.callout(244, 130, DwgText.tdSprinklerDrop);
  a.callout(280, 173, DwgText.tdSprinklerCeiling);
  a.callout(254, 177, DwgText.tdSprinklerEscutcheon);
  a.callout(250, 196, DwgText.tdSprinklerPendent);
}

/// Panel mounting and earthing: a wall panel (bottom at H over the floor)
/// with its gland plate and PE bar, the earth conductor to the main earthing
/// terminal and down to the earth pit and rod (length L), the maximum earth
/// resistance R tagged on the rod.
void _panelEarthing(_Art a) {
  a.line(0, 150, 252, 150, DetailPen.medium); // finished floor
  a.hatch(0, 150, 204, 164);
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
  // H: panel bottom over the floor; L: rod length, on the rod's left; R
  // tagged on the rod.
  a.anno(36, 126, 66, 126);
  a.dim(42, 126, 42, 150, 'H');
  a.anno(190, 176, 202, 176); // to the pit's foot
  a.anno(190, 270, 224, 270);
  a.dim(196, 176, 196, 270, 'L');
  a.letterTo('R', 204, 252, 228, 248);
  a.callout(170, 40, DwgText.tdEarthPanel);
  a.callout(156, 102, DwgText.tdEarthPeBar);
  a.callout(170, 123, DwgText.tdEarthGland);
  a.callout(150, 132, DwgText.tdEarthConductor);
  a.callout(240, 137, DwgText.tdEarthMet);
  a.callout(252, 163, DwgText.tdEarthPit);
  a.callout(228, 214, DwgText.tdEarthRod);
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
List<_PlacedCallout> _stackCallouts(
    List<DetailCallout> callouts,
    DrawingStrings t,
    double top,
    double bottom,
    double artY,
    String schedule,
    double width) {
  final order = [...callouts]..sort((p, q) {
      final c = p.y.compareTo(q.y);
      return c != 0 ? c : p.x.compareTo(q.x);
    });
  final text = {
    for (final c in callouts)
      c: wrapGeneralNote(t.callout(c.text, {'schedule': schedule}), width,
          size: kTypicalDetailTextSize),
  };
  // Balanced stacking: each callout wants its first line level with its
  // anchor; callouts that would overlap are pooled into a block placed at
  // the mean of its members' wishes (least squares), clamped into the
  // column — so a crowded group spreads up AND down from its anchors
  // instead of drifting down the column.
  List<double> stack() {
    final h = [for (final c in order) _calloutHeight(text[c]!.length)];
    const gap = kTypicalDetailCalloutGap;
    final firsts = <int>[]; // first member of each block
    final sums = <double>[]; // sum over members of (wish - offset in block)
    final counts = <int>[];
    final heights = <double>[]; // block height
    final starts = <double>[]; // block top
    double clampTop(double s, double height) {
      final lo = top, hi = bottom - height;
      if (hi < lo - 1e-9) {
        throw StateError('typical detail callouts overrun their column');
      }
      return s.clamp(lo, hi);
    }

    for (var i = 0; i < order.length; i++) {
      final want = artY + order[i].y - kTypicalDetailLinePitch / 2;
      firsts.add(i);
      sums.add(want);
      counts.add(1);
      heights.add(h[i]);
      starts.add(clampTop(want, h[i]));
      while (starts.length > 1 &&
          starts[starts.length - 2] + heights[heights.length - 2] + gap >
              starts.last + 1e-9) {
        final k = starts.length - 1;
        final shift = heights[k - 1] + gap;
        sums[k - 1] += sums[k] - counts[k] * shift;
        counts[k - 1] += counts[k];
        heights[k - 1] += gap + heights[k];
        starts[k - 1] = clampTop(sums[k - 1] / counts[k - 1], heights[k - 1]);
        for (final l in [firsts, sums, counts, heights, starts]) {
          l.removeLast();
        }
      }
    }
    final tops = <double>[];
    for (var b = 0; b < starts.length; b++) {
      final end = b + 1 < firsts.length ? firsts[b + 1] : order.length;
      var y = starts[b];
      for (var i = firsts[b]; i < end; i++) {
        tops.add(y);
        y += h[i] + gap;
      }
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
/// numbered 1..n across the pages, as many per page as
/// [typicalDetailCellOrigins] offers beside a title block
/// [titleBlockHeightPt] tall), every word in [language]. [bareSheetNumber]
/// is the drawing number each bubble prints under its detail number
/// (`M-701`, never the project-prefixed number).
List<SldSheet> buildTypicalDetailPages({
  required List<TypicalDetail> details,
  TypicalDetailOptions options = const TypicalDetailOptions(),
  required String bareSheetNumber,
  required TypicalDetailSheet sheet,
  DrawingLanguage language = kDefaultDrawingLanguage,
  String? scheduleNumber,
  double titleBlockHeightPt = kTypicalDetailTitleBlockBudgetPt,
}) {
  // A pump callout refers to the equipment schedule by its BARE number,
  // as the bubble prints the bare sheet number.
  final scheduleNo = scheduleNumber ??
      sheetDrawingNumber(series: DrawingSeries.equipmentSchedule);
  final t = DrawingStrings(language);
  final slots = typicalDetailCellOrigins(titleBlockHeightPt);
  final perPage = slots.length;
  final pageCount = (details.length / perPage).ceil();
  final pages = <SldSheet>[];
  const ts = kTypicalDetailTextSize;
  for (var p = 0; p < pageCount; p++) {
    final prims = <SldPrim>[];
    void label(double x, double y, String s, double size,
            {bool bold = false}) =>
        prims.add(SldLabel(x, y, s, size: size, bold: bold));
    // Heading, the sheet line and (several pages) LEMBAR i DARI n, at the
    // top of the frame.
    label(20, 30, drawingSeriesTitle(sheet.series, language: language),
        kTypicalDetailHeadingSize,
        bold: true);
    label(20, 48, t.note(DwgText.tdSheetNote), ts);
    if (pageCount > 1) {
      final sub =
          t.header(DwgText.notesSheetOf, {'i': '${p + 1}', 'n': '$pageCount'});
      label(1480 - helveticaTextWidth(sub, ts), 30, sub, ts);
    }
    for (var k = 0; k < perPage; k++) {
      final i = p * perPage + k;
      if (i >= details.length) break;
      prims.addAll(_cell(details[i], i + 1, options, bareSheetNumber,
          scheduleNo, t, slots[k].x, slots[k].y));
    }
    pages.add(SldSheet(
      prims: prims,
      minX: 0,
      minY: 0,
      maxX: kTypicalDetailSheetW,
      maxY: kTypicalDetailSheetH,
      legend: const [],
      supplyNote: '',
      fullFramePlot: true,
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
  // A detail with no dimension table lends the column part of its panel.
  final hasTable = def.dimensions.isNotEmpty;
  final placed = _stackCallouts(
      art.callouts,
      t,
      kTypicalDetailArtY,
      kTypicalDetailArtY + kTypicalDetailArtSize,
      kTypicalDetailArtY,
      scheduleNo,
      hasTable ? kTypicalDetailCalloutW : kTypicalDetailCalloutWideW);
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
  final px = hasTable
      ? kTypicalDetailPanelX
      : kTypicalDetailCalloutX + kTypicalDetailCalloutWideW + 12;
  const pr = kTypicalDetailPanelR;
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
    final colText = px + 24;
    final wrapW = pr - colText - 8;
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
