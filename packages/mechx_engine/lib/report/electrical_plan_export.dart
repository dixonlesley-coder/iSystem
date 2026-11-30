/// Plan-accurate ELECTRICAL LAYOUT export (denah instalasi listrik) — the
/// electrical mirror of `plan_pdf_export.dart` (`planToPdf`) / `dxf_export.dart`
/// (`networkToDxf`). Every other electrical export is SCHEMATIC (single-line,
/// overview, riser, power one-line); this one reads each panel / load's REAL
/// sheet-pixel position on the calibrated floor plan (the placement the unified
/// Layout electrical layer already renders — `ElectricalPanel.layoutPos` /
/// `ElectricalCircuit.loadPos`) and draws them where they actually sit, over the
/// same floor-plan underlay + `drawing_chrome` frame / title block that the
/// mechanical plan carries (H1).
///
/// The geometry model is deliberately an HONEST v1: the app has no routed cable
/// geometry, so a feeder / drop is a STRAIGHT panel→sub-panel (or panel→load)
/// polyline, its length label the SAME §10 geo length `computeSystem` sizes the
/// cable with (`electricalCableLength`). Placements that don't land on the
/// exported sheet+floor are never invented a position — they are LISTED in a
/// corner "Unplaced" note so the omission is visible, not silent.
///
/// Split cleanly: [buildElectricalPlanData] is the pure builder (project + result
/// → the drawable node/route/unplaced lists for one sheet+floor); the two
/// renderers ([electricalPlanToPdf] / [electricalPlanToDxf]) draw that data. So
/// the two formats agree (one geometry) and the builder is unit-testable without
/// touching a byte of PDF/DXF.
///
/// Zero Flutter imports. PDF space is y-up, so screen-space (y-down) coordinates
/// are flipped during the fit; DXF Y is up, so screen Y is negated.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../electrical/genset_backup.dart' show isEssentialByName;
import '../electrical/geo_length.dart';
import '../electrical/model.dart';
import '../electrical/panel_results.dart';
import '../geometry/building.dart';
import '../geometry/scale_calibration.dart';
import 'drawing_chrome.dart';
import 'electrical_dxf_export.dart' show SldDxfLayers;
import 'electrical_sld_drawing.dart' show essentialPanelIds;
import 'line_weights.dart';
import 'plan_annotation_layout.dart' show planOverlapWarning;
import 'plan_setting_out.dart';
import 'plan_symbols.dart'
    show
        LeaderedLabelPlacement,
        PlanLabelLayout,
        ReferenceGrid,
        kDxfLayerGrid,
        kDxfLayerRoomName,
        placePlanLabel,
        planLengthLabel,
        riserUpDown;
import 'sld_sheet.dart' show SldCircle, SldLine;
import 'symbol_library.dart';

/// Whether a plan node is a distribution panel (a stroked box) or a load / meter
/// (a small circle) — drives the glyph the renderers draw.
enum ElectricalPlanNodeKind { panel, load }

/// One drawable item on the electrical layout plan — a panel or a load, at its
/// real sheet-pixel position ([x] / [y], y-down). [tag] is the identifier drawn
/// beside the glyph (`MDP`, `W3`); [sub] an optional second line (a panel's
/// incomer rating, a load's breaker). [essential] flags an emergency-supply item
/// so the renderers colour it red (the normal/essential split the single-lines
/// use).
class ElectricalPlanNode {
  final double x;
  final double y;
  final String tag;
  final String? sub;
  final ElectricalPlanNodeKind kind;
  final bool essential;

  /// Consultant-draft round I — the table symbol of a load ([ElectricalSymbol]
  /// from its circuit's load kind). Null ⇒ the kind's default (a panel's
  /// symbol, the plain load point).
  final ElectricalSymbol? loadSymbol;

  const ElectricalPlanNode({
    required this.x,
    required this.y,
    required this.tag,
    this.sub,
    required this.kind,
    this.essential = false,
    this.loadSymbol,
  });

  /// Consultant-draft round I — the symbol this node draws (the ONE table).
  ElectricalSymbol get symbol => kind == ElectricalPlanNodeKind.panel
      ? ElectricalSymbol.panel
      : (loadSymbol ?? ElectricalSymbol.load);
}

/// A straight cable route between two placed items ([x1]/[y1] → [x2]/[y2],
/// sheet pixels, y-down), with an optional length [label] (`8.4 m`) at its
/// midpoint. [essential] colours it red.
class ElectricalPlanRoute {
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final String? label;
  final bool essential;

  const ElectricalPlanRoute({
    required this.x1,
    required this.y1,
    required this.x2,
    required this.y2,
    this.label,
    this.essential = false,
  });
}

/// Round 24 — a feeder whose far board sits on ANOTHER sheet / floor: drawn
/// at the on-sheet board ([x] / [y], sheet pixels) as a riser mark + a short
/// home-run stub with its [text] (`ke LP-1 (L1) - 12.0 m` / `dari MDP (L0)`)
/// and the vertical [sense] (`UP` / `DN`, null on the same floor). Never
/// dropped: the main vertical feeders are what the foreman pulls cable for.
class ElectricalPlanRiser {
  final double x;
  final double y;
  final String text;
  final String? sense;
  final bool essential;

  const ElectricalPlanRiser({
    required this.x,
    required this.y,
    required this.text,
    this.sense,
    this.essential = false,
  });
}

/// The drawable content of one electrical layout sheet — placed [nodes], their
/// [routes], the off-sheet feeder [risers], and the honest [unplaced] note
/// lines (items with no placement on this sheet+floor, plus every off-sheet
/// feeder by name). Pure data, format-agnostic.
///
/// Consultant-draft round E (2026-11-28) — [unplaced] is DATA only: the
/// issued PDF / DXF print no placement to-do list (an unplaced panel / load
/// is the typed design issue `electrical-unplaced:<panel>` from
/// `electricalPlacementDefects`; an off-sheet feeder prints its text on its
/// riser mark).
class ElectricalPlanData {
  final List<ElectricalPlanNode> nodes;
  final List<ElectricalPlanRoute> routes;
  final List<ElectricalPlanRiser> risers;
  final List<String> unplaced;

  const ElectricalPlanData({
    this.nodes = const [],
    this.routes = const [],
    this.risers = const [],
    this.unplaced = const [],
  });

  /// True when nothing would be drawn (an empty sheet — a blank export).
  bool get isEmpty => nodes.isEmpty && routes.isEmpty && risers.isEmpty;
}

/// Build the drawable [ElectricalPlanData] for the [sheetId] / [floorIndex]
/// slice of [project]. Pure — reads only the model + the (optional) solved
/// [result] (for panel/load rating labels) + the (optional) [building] /
/// [calibrations] (for the §10 route length labels).
///
/// A panel is drawn where its [ElectricalPanel.layoutPos] lands on this sheet +
/// floor; a load where its [ElectricalCircuit.loadPos] does. A cable route is
/// drawn only when BOTH ends are on this sheet+floor. Round 24 — a FEEDER whose
/// other board is placed on another sheet / floor is drawn at the on-sheet
/// board as an [ElectricalPlanRiser] (`ke LP-1 (L1) - 12.0 m` with the §10
/// length, `UP`/`DN`) AND listed in [ElectricalPlanData.unplaced] — never given
/// a fabricated on-sheet position, never silently dropped. A panel / load with
/// no placement AT ALL is likewise listed, not invented.
///
/// Round 46 (drawings-7-layout-unplaced-count-projectwide) — the unplaced
/// note is SHEET-SCOPED: a board's unplaced loads are counted (and an
/// unplaced board listed) only on the sheet of its HOME — the board itself
/// when placed, else its nearest placed feeding board — so a floor's sheet
/// never reports another floor's missing points. Boards with no placed board
/// up their feeder chain are listed once, on the sheet the caller marks with
/// [listUnhomedUnplaced] (the first layout sheet; default true for a lone
/// sheet).
///
/// The essential board set over the MODEL alone (no solved result): a board
/// is essential when it, or any board feeding it, carries the explicit
/// `essential` flag or an emergency name — the [essentialPanelIds] rule.
Set<String> _modelEssentialPanelIds(ElectricalProject project) {
  final byId = {for (final p in project.panels) p.id: p};
  final parentOf = <String, String>{};
  for (final p in project.panels) {
    for (final c in p.circuits) {
      final f = c.feedsPanelId;
      if (f != null && byId.containsKey(f)) parentOf[f] = p.id;
    }
  }
  final out = <String>{};
  for (final p in project.panels) {
    final seen = <String>{};
    String? cur = p.id;
    while (cur != null && seen.add(cur)) {
      final b = byId[cur];
      if (b != null && (b.essential || isEssentialByName(b.name))) {
        out.add(p.id);
        break;
      }
      cur = parentOf[cur];
    }
  }
  return out;
}

ElectricalPlanData buildElectricalPlanData({
  required ElectricalProject project,
  ElectricalSystemResult? result,
  required String sheetId,
  required int floorIndex,
  Map<String, ScaleCalibration> calibrations = const {},
  BuildingLevels? building,
  bool listUnhomedUnplaced = true,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  // Round N-4 — the riser verbs and the placement list in [language].
  final strings = DrawingStrings(language);
  final panelById = {for (final p in project.panels) p.id: p};
  bool onSheet(LayoutPos? pos) =>
      pos != null && pos.sheetId == sheetId && pos.floorIndex == floorIndex;
  final feedingBoardOf = <String, String>{
    for (final p in project.panels)
      for (final c in p.circuits)
        if (c.feedsPanelId != null && panelById.containsKey(c.feedsPanelId))
          c.feedsPanelId!: p.id,
  };
  // The placement a board's unplaced items are reported at (see above).
  LayoutPos? homeOf(String id) {
    final seen = <String>{};
    for (String? cur = id;
        cur != null && seen.add(cur);
        cur = feedingBoardOf[cur]) {
      final pos = panelById[cur]?.layoutPos;
      if (pos != null) return pos;
    }
    return null;
  }

  // null ⇒ not reported on this sheet; true ⇒ homed here; false ⇒ unhomed,
  // reported here (the caller's designated sheet).
  bool? reportHere(String panelId) {
    final home = homeOf(panelId);
    if (home != null) return onSheet(home) ? true : null;
    return listUnhomedUnplaced ? false : null;
  }

  String? routeLabel(LayoutPos a, LayoutPos b) {
    if (building == null) return null;
    final l = electricalCableLength(a, b,
        calibrationBySheet: calibrations, building: building);
    // Round 21 — the ONE 0.1 m length format the board schedule, riser and
    // report print ('6.0 m', never '6 m'; float noise rounds away first).
    return l.meters > 0 ? planLengthLabel(l) : null;
  }

  // Round 38 (elec-ui-drawings-3) — ONE essential set with the overview /
  // riser / schedule: the explicit flag, an emergency NAME (DARURAT /
  // EMERGENCY …) and every board fed from an essential one. Without a solved
  // result the same rule runs over the model's feeder tree.
  final ess = result != null
      ? essentialPanelIds(project, result)
      : _modelEssentialPanelIds(project);
  final nodes = <ElectricalPlanNode>[];
  final routes = <ElectricalPlanRoute>[];
  final risers = <ElectricalPlanRiser>[];
  final offSheetFeeders = <String>[];
  final unplacedPanels = <String>[];
  var unplacedLoads = 0; // of boards homed on this sheet
  var unhomedLoads = 0; // of boards with no placed board up their chain

  String tagOf(ElectricalPanel p) =>
      (p.tag != null && p.tag!.isNotEmpty) ? p.tag! : p.name;
  String floorName(int i) {
    final fl = building?.floors;
    return (fl != null && i >= 0 && i < fl.length && fl[i].name.isNotEmpty)
        ? fl[i].name
        : 'Lt.$i';
  }

  // Round 24 — the off-sheet feeder mark at the on-sheet board [here]:
  // `ke`/`dari` <other board> (<its floor>) + the §10 length when both ends
  // are placed.
  // Round 39 (elec-reports-parity-1) — the length is ALWAYS measured from
  // the FEEDING board to the fed one ([from] → [to]), the direction the solve
  // (`resolveCircuitLengthDetailed`) measures on (the feeding board's sheet
  // scale), so the 'ke' mark on the parent's layout and the 'dari' mark on
  // the child's print one figure for one cable.
  void offSheetRiser(LayoutPos here, LayoutPos? there, DwgText verb,
      String otherTag, bool essential,
      {required LayoutPos? from, required LayoutPos? to}) {
    final where = there != null ? ' (${floorName(there.floorIndex)})' : '';
    final len = (from != null && to != null) ? routeLabel(from, to) : null;
    final text = '${strings.note(verb, {'board': otherTag})}$where'
        '${len != null ? ' - $len' : ''}';
    risers.add(ElectricalPlanRiser(
      x: here.x,
      y: here.y,
      text: text,
      sense: there == null
          ? null
          : riserUpDown(
              hereFloor: here.floorIndex, otherFloor: there.floorIndex),
      essential: essential,
    ));
    offSheetFeeders.add(text);
  }

  for (final p in project.panels) {
    final rp = result?.panels[p.id];
    final pos = p.layoutPos;
    final tag = tagOf(p);

    if (onSheet(pos)) {
      final sub = rp != null
          ? '${rp.incomer.breaker.ratingA.amperes.round()}A '
              '${rp.system.isThreePhase ? '3ph' : '1ph'}'
              '${incomerOverRangeSuffix(rp.incomer, withNeeds: false)}'
          : null;
      nodes.add(ElectricalPlanNode(
        x: pos!.x,
        y: pos.y,
        tag: tag,
        sub: sub,
        kind: ElectricalPlanNodeKind.panel,
        essential: ess.contains(p.id),
      ));
    } else if (pos == null && reportHere(p.id) != null) {
      unplacedPanels.add(tag);
    }
    final loadsHere = reportHere(p.id);

    // Circuits: feeders route to a sub-panel; loads route to their loadPos.
    for (final c in p.circuits) {
      if (c.feedsPanelId != null) {
        // A feeder route is drawn when both boards are on this sheet+floor;
        // when only ONE end is here it becomes an off-sheet riser mark there.
        final target = panelById[c.feedsPanelId];
        final tpos = target?.layoutPos;
        final routeEss =
            ess.contains(p.id) || (target != null && ess.contains(target.id));
        if (onSheet(pos) && onSheet(tpos)) {
          routes.add(ElectricalPlanRoute(
            x1: pos!.x,
            y1: pos.y,
            x2: tpos!.x,
            y2: tpos.y,
            label: routeLabel(pos, tpos),
            essential: routeEss,
          ));
        } else if (onSheet(pos) && target != null && tpos != null) {
          offSheetRiser(pos!, tpos, DwgText.elPlanTo, tagOf(target), routeEss,
              from: pos, to: tpos);
        } else if (onSheet(tpos) && target != null) {
          offSheetRiser(tpos!, pos, DwgText.elPlanFrom, tag, routeEss,
              from: pos, to: tpos);
        }
        continue;
      }
      // A normal load.
      final lp = c.loadPos;
      if (onSheet(lp)) {
        final cr = _circuitResult(rp, c.id);
        nodes.add(ElectricalPlanNode(
          x: lp!.x,
          y: lp.y,
          tag: c.name,
          sub: cr != null
              ? '${cr.breaker.deviceClass.name.toUpperCase()} '
                  '${cr.breaker.ratingA.amperes.round()}A'
              : null,
          kind: ElectricalPlanNodeKind.load,
          essential: ess.contains(p.id) || c.lifeSafety,
          loadSymbol: electricalSymbolOfLoad(c.loadKind),
        ));
        // The drop from its panel (drawn only when the panel is on-sheet too).
        if (onSheet(pos)) {
          routes.add(ElectricalPlanRoute(
            x1: pos!.x,
            y1: pos.y,
            x2: lp.x,
            y2: lp.y,
            label: routeLabel(pos, lp),
            essential: ess.contains(p.id) || c.lifeSafety,
          ));
        }
      } else if (lp == null && loadsHere != null) {
        if (loadsHere) {
          unplacedLoads++;
        } else {
          unhomedLoads++;
        }
      }
    }
  }

  final unplaced = <String>[
    for (final name in unplacedPanels)
      strings.note(DwgText.elPlanUnplacedPanel, {'name': name}),
    if (unplacedLoads > 0)
      strings.note(DwgText.elPlanUnplacedLoadsHere, {'n': '$unplacedLoads'}),
    if (unhomedLoads > 0)
      strings.note(DwgText.elPlanUnplacedLoadsNowhere, {'n': '$unhomedLoads'}),
    for (final f in offSheetFeeders)
      strings.note(DwgText.elPlanFeederOtherSheet, {'name': f}),
  ];

  return ElectricalPlanData(
      nodes: nodes, routes: routes, risers: risers, unplaced: unplaced);
}

ElectricalCircuitResult? _circuitResult(
    ElectricalPanelResult? rp, String circuitId) {
  if (rp == null) return null;
  for (final c in rp.circuits) {
    if (c.circuitId == circuitId) return c;
  }
  return null;
}

// ── Shared annotation layout (Round 24) ─────────────────────────────────────

/// The renderer-specific glyph / text sizes the annotation layout places
/// around (all in the renderer's OUTPUT units, y-up). Each renderer keeps its
/// own historic glyph sizes; the layout only needs them as obstacles.
typedef ElectricalPlanSizes = ({
  double panelW,
  double panelH,
  double panelTagSize,
  double panelSubSize,
  double panelTagGap,
  double panelTagDy,
  double panelSubDy,
  double loadR,
  double loadTagSize,
  double loadSubSize,
  double loadTagGap,
  double loadTagDy,
  double loadSubDy,
  double routeTextSize,
  double riserStub,
  double riserR,
});

/// One off-sheet feeder mark as laid out: the stub from the board to the
/// riser marker, the marker, and its placed label.
class ElectricalPlanRiserLayout {
  final ElectricalPlanRiser riser;
  final double x1, y1, x2, y2; // stub, board -> marker (output units)
  final LeaderedLabelPlacement label;
  const ElectricalPlanRiserLayout(
      this.riser, this.x1, this.y1, this.x2, this.y2, this.label);
}

typedef _Bx = ({double minX, double minY, double maxX, double maxY});

/// Fix round F1/F2 (2026-11-13) — one node's placed tag block (output units,
/// y-up, left-aligned baselines): the tag line at ([tagX], [tagY]), the
/// sub line (when the node has one) at ([tagX], [subY]), and a [leader] from
/// the symbol to the block when the block was stacked off the symbol's row.
class ElectricalPlanNodeTag {
  final double tagX, tagY, subY;
  final ({double x1, double y1, double x2, double y2})? leader;

  /// The block's footprint (the box every other annotation avoids).
  final ({double minX, double minY, double maxX, double maxY}) box;
  const ElectricalPlanNodeTag(
      this.tagX, this.tagY, this.subY, this.leader, this.box);
}

/// The placed annotations of one electrical layout sheet (output units).
class ElectricalPlanAnnotations {
  /// Route index -> its placed length label (absent = unlabelled route).
  final Map<int, LeaderedLabelPlacement> routeLabels;
  final List<ElectricalPlanRiserLayout> risers;

  /// Annotations that could only be placed overprinting something.
  final int overlapCount;

  /// Fix round F1/F2 (2026-11-13) — node index -> its placed tag / sub-tag
  /// (output units). Empty only for the legacy positional constructor.
  final Map<int, ElectricalPlanNodeTag> nodeTags;

  /// Round K-6 — the setting-out grid as drawn (chain lines + bubbles), and
  /// the placed room labels (output units). Empty without a grid / rooms.
  final List<PlanGridMark> grid;
  final List<PlanRoomLabel> rooms;
  const ElectricalPlanAnnotations(
      this.routeLabels, this.risers, this.overlapCount,
      [this.nodeTags = const {},
      this.grid = const [],
      this.rooms = const []]);
}

/// Round K-6 — the axes of [grid] that lie inside the sheet-pixel [extent]
/// (a part-plan window shows only those); null when none is left.
ReferenceGrid? electricalPlanGridWithin(
    ReferenceGrid? grid,
    ({double minX, double minY, double maxX, double maxY}) extent) {
  if (grid == null || grid.isEmpty) return null;
  const eps = 1e-6;
  final g = ReferenceGrid(columns: [
    for (final a in grid.columns)
      if (a.position >= extent.minX - eps && a.position <= extent.maxX + eps) a,
  ], rows: [
    for (final a in grid.rows)
      if (a.position >= extent.minY - eps && a.position <= extent.maxY + eps) a,
  ]);
  return g.isEmpty ? null : g;
}

/// Round 24 — lay out the electrical plan's route length labels and the
/// off-sheet feeder marks through the SHARED plan label placer
/// ([placePlanLabel]): every route is a run obstacle, every glyph + fixed
/// node tag an occupied box, so a home-run line never strikes through its own
/// figure and two figures never stack (a label sits along its route, offset
/// off the line, leadered back when crowded). [map] takes a sheet-pixel
/// point to the y-up output space. Pure; both renderers call it.
ElectricalPlanAnnotations layoutElectricalPlanAnnotations(
  ElectricalPlanData data, {
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required ElectricalPlanSizes sizes,
  ({double minX, double minY, double maxX, double maxY})? area,
  List<({double minX, double minY, double maxX, double maxY})> keepOut =
      const [],
  // Round K-6 — the setting-out [grid] (sheet px) over [gridExtentPx], laid
  // FIRST (its bubbles are boxes every tag avoids); [unitsPerMm] is output
  // units per paper mm. [rooms] are named LAST by the shared placer
  // ([placePlanRoomLabels]: only a slot clear of every symbol, tag, figure,
  // route and grid line; never counted). [fixedRooms] are labels already
  // placed for this sheet in another unit system (the DXF twin of the PDF):
  // registered before any tag, so the tags keep off them. No dimensions.
  ReferenceGrid? grid,
  ({double minX, double minY, double maxX, double maxY})? gridExtentPx,
  double unitsPerMm = 1,
  List<PlanRoomTag> rooms = const [],
  List<PlanRoomLabel> fixedRooms = const [],
  // The OTHER renderer's glyph sizes in this renderer's units: a room label
  // also keeps off the symbols and feeder stubs at those sizes, so the label
  // placed here is clear in the twin too.
  ElectricalPlanSizes? roomObstacleSizes,
}) {
  final z = sizes;
  final layout = PlanLabelLayout();
  for (var i = 0; i < data.routes.length; i++) {
    final r = data.routes[i];
    final a = map(r.x1, r.y1), b = map(r.x2, r.y2);
    layout.addRun('r$i', a.x, a.y, b.x, b.y);
  }
  final gridMarks = grid != null && !grid.isEmpty && gridExtentPx != null
      ? layoutGridMarks(
          grid: grid,
          extentPx: gridExtentPx,
          map: map,
          unitsPerMm: unitsPerMm,
          layout: layout)
      : const <PlanGridMark>[];
  // What a node tag keeps off besides symbols and earlier tags: the
  // caller's boxes, the grid bubbles and the pre-placed room labels.
  keepOut = [
    ...keepOut,
    for (final g in gridMarks)
      (
        minX: g.bubbleX - g.bubbleR,
        minY: g.bubbleY - g.bubbleR,
        maxX: g.bubbleX + g.bubbleR,
        maxY: g.bubbleY + g.bubbleR,
      ),
    for (final l in fixedRooms) planRoomLabelBox(l),
  ];
  for (final l in fixedRooms) {
    layout.addTextBox(planRoomLabelBox(l));
  }
  // Fix round F1/F2 (2026-11-13) — every node's tag block is PLACED, not
  // pinned to the symbol's right: it tries the right, then the left of its
  // symbol, then stacks a block height down / up (leadered back), and takes
  // the first slot that stays inside [area] (the drawing frame, clear of the
  // title block) and clear of every symbol, every earlier tag block and every
  // [keepOut] box. A block with no clear slot keeps the in-frame default and
  // COUNTS toward [ElectricalPlanAnnotations.overlapCount] (the sheet's
  // stamped overlap warning), so a co-located pair never silently overprints.
  bool hit(_Bx a, _Bx b) =>
      a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY;
  bool inside(_Bx b) =>
      area == null ||
      (b.minX >= area.minX &&
          b.maxX <= area.maxX &&
          b.minY >= area.minY &&
          b.maxY <= area.maxY);
  // Drawing backlog C-5 (v) — the tag box is the PRINTED text's width (the
  // Helvetica metrics, + a bold allowance), never the 0.55-em estimate alone
  // that let a capital-heavy tag on the LEFT run flush onto its own symbol.
  double textW(String t, double size) =>
      math.max(t.length * size * 0.55, helveticaTextWidth(t, size) * 1.08);
  final symbols = <_Bx>[];
  for (final nd in data.nodes) {
    final p = map(nd.x, nd.y);
    final panel = nd.kind == ElectricalPlanNodeKind.panel;
    final hw = panel ? z.panelW / 2 : z.loadR;
    final hh = panel ? z.panelH / 2 : z.loadR;
    final b = (minX: p.x - hw, minY: p.y - hh, maxX: p.x + hw, maxY: p.y + hh);
    symbols.add(b);
    layout.addBox(b);
  }
  final placedTags = <_Bx>[];
  final nodeTags = <int, ElectricalPlanNodeTag>{};
  var tagOverlaps = 0;
  for (var i = 0; i < data.nodes.length; i++) {
    final nd = data.nodes[i];
    final p = map(nd.x, nd.y);
    final panel = nd.kind == ElectricalPlanNodeKind.panel;
    final tS = panel ? z.panelTagSize : z.loadTagSize;
    final sS = panel ? z.panelSubSize : z.loadSubSize;
    final tDy = panel ? z.panelTagDy : z.loadTagDy;
    final sDy = panel ? z.panelSubDy : z.loadSubDy;
    // Drawing backlog C-5 (v) — at least half a text height of clear paper
    // between a tag and its own symbol, on either side.
    final gapR = math.max(
        panel ? z.panelW / 2 + z.panelTagGap : z.loadTagGap,
        (panel ? z.panelW / 2 : z.loadR) +
            0.5 * (panel ? z.panelTagSize : z.loadTagSize));
    final hw = panel ? z.panelW / 2 : z.loadR;
    final w =
        math.max(textW(nd.tag, tS), nd.sub == null ? 0.0 : textW(nd.sub!, sS));
    final top = tDy + tS;
    final bot = nd.sub == null ? tDy - 0.25 * tS : sDy - 0.25 * sS;
    final h = top - bot;
    ElectricalPlanNodeTag at(bool right, double shift) {
      final x0 = right ? p.x + gapR : p.x - gapR - w;
      final box = (
        minX: x0,
        minY: p.y + bot + shift,
        maxX: x0 + w,
        maxY: p.y + top + shift,
      );
      final lead = shift == 0
          ? null
          : (
              x1: right ? p.x + hw : p.x - hw,
              y1: p.y,
              x2: right ? x0 : x0 + w,
              y2: p.y + tDy + shift + 0.3 * tS,
            );
      return ElectricalPlanNodeTag(
          x0, p.y + tDy + shift, p.y + sDy + shift, lead, box);
    }

    ElectricalPlanNodeTag? chosen;
    final step = h + 0.3 * tS;
    for (final k in const [0, 1, -1, 2, -2, 3, -3, 4, -4]) {
      for (final right in const [true, false]) {
        final c = at(right, -k * step);
        if (!inside(c.box)) continue;
        if (symbols.any((b) => hit(b, c.box)) ||
            placedTags.any((b) => hit(b, c.box)) ||
            keepOut.any((b) => hit(b, c.box))) {
          continue;
        }
        chosen = c;
        break;
      }
      if (chosen != null) break;
    }
    if (chosen == null) {
      tagOverlaps++;
      // The in-frame default: the right-hand slot, flipped left when it
      // would cross the frame's right edge.
      final r = at(true, 0);
      chosen = inside(r.box) || area == null ? r : at(false, 0);
    }
    nodeTags[i] = chosen;
    placedTags.add(chosen.box);
    layout.addBox(chosen.box);
  }

  // Off-sheet feeder stubs first (they are linework): the k-th mark at one
  // board fans out at its own bearing so two never coincide.
  // Round 29 (drawings-3-6) — fanned in 45° steps ALTERNATING sides (was 30°
  // steps all to one side: two marks ~11 pt apart competed for one tag slot
  // and the second tag's leader struck the first), the first still straight
  // down, so each tag sits beside its own mark.
  const bearings = [90.0, 135.0, 45.0, 180.0, 0.0, 270.0, 225.0, 315.0];
  final perBoard = <String, int>{};
  final stubs = <(ElectricalPlanRiser, double, double, double, double)>[];
  // Round K-6 — each stub's bearing (rad) and lap, for [roomObstacleSizes].
  final stubRays = <({double x, double y, double rad, int lap})>[];
  for (final rs in data.risers) {
    final p = map(rs.x, rs.y);
    final key = '${rs.x},${rs.y}';
    final k = perBoard.update(key, (v) => v + 1, ifAbsent: () => 0);
    // Round 40 (elec-drawings-5-layout-riser-markers-coincide) — a board
    // with more than 8 off-sheet risers used to repeat the 8 bearings at one
    // stub length, so the 9th marker sat ON the 1st (21 risers drew 10
    // marks). Each further LAP of eight rotates between the earlier rays
    // (+22.5 deg on odd laps, +11.25 deg on the next pair) and reaches one
    // stub further out, so every mark — and the ray to it — is its own.
    final lap = k ~/ bearings.length;
    final deg = bearings[k % bearings.length] +
        22.5 * (lap % 2) +
        11.25 * ((lap ~/ 2) % 2);
    final rad = deg * math.pi / 180;
    stubRays.add((x: p.x, y: p.y, rad: rad, lap: lap));
    final start = z.panelH / 2;
    final reach = start + z.riserStub * (1 + lap);
    final x1 = p.x + math.cos(rad) * start, y1 = p.y + math.sin(rad) * start;
    final x2 = p.x + math.cos(rad) * reach;
    final y2 = p.y + math.sin(rad) * reach;
    layout.addRun(null, x1, y1, x2, y2);
    layout.addBox((
      minX: x2 - z.riserR,
      minY: y2 - z.riserR,
      maxX: x2 + z.riserR,
      maxY: y2 + z.riserR,
    ));
    stubs.add((rs, x1, y1, x2, y2));
  }

  final routeLabels = <int, LeaderedLabelPlacement>{};
  for (var i = 0; i < data.routes.length; i++) {
    final r = data.routes[i];
    final text = r.label;
    if (text == null || text.isEmpty) continue;
    final a = map(r.x1, r.y1), b = map(r.x2, r.y2);
    routeLabels[i] = placePlanLabel(
        ax: a.x,
        ay: a.y,
        bx: b.x,
        by: b.y,
        text: text,
        textSize: z.routeTextSize,
        layout: layout,
        ownRunId: 'r$i');
  }
  final risers = <ElectricalPlanRiserLayout>[];
  for (final (rs, x1, y1, x2, y2) in stubs) {
    final text = rs.sense != null ? '${rs.sense} ${rs.text}' : rs.text;
    final gap = z.riserR * 1.5;
    final w = text.length * z.routeTextSize * 0.55;
    // Round 29 (drawings-3-6) — the tag's horizontal pseudo-run leaves the
    // marker on the SIDE its stub points to (a stub fanned left tags to the
    // left), so the tags of a fan never queue for one slot on the right; a
    // vertical stub keeps the right-hand slot (byte-identical first mark).
    final dirX = x2 - x1;
    final stubLen = math.sqrt(dirX * dirX + (y2 - y1) * (y2 - y1));
    final left = stubLen > 0 && dirX / stubLen < -0.2;
    final label = placePlanLabel(
        ax: left ? x2 - gap : x2 + gap,
        ay: y2,
        bx: left ? x2 - gap - w : x2 + gap + w,
        by: y2,
        text: text,
        textSize: z.routeTextSize,
        layout: layout,
        anchorPoint: (x: x2, y: y2));
    risers.add(ElectricalPlanRiserLayout(rs, x1, y1, x2, y2, label));
  }
  // The overlap count is closed BEFORE the room pass (never counted).
  final overlaps = layout.unresolvedCount + tagOverlaps;
  // Round K-6 — the room names, LAST.
  var roomLabels = fixedRooms;
  if (rooms.isNotEmpty) {
    for (final b in keepOut) {
      layout.addBox(b);
    }
    final o = roomObstacleSizes;
    if (o != null) {
      for (final nd in data.nodes) {
        final p = map(nd.x, nd.y);
        final panel = nd.kind == ElectricalPlanNodeKind.panel;
        final hw = panel ? o.panelW / 2 : o.loadR;
        final hh = panel ? o.panelH / 2 : o.loadR;
        layout.addBox(
            (minX: p.x - hw, minY: p.y - hh, maxX: p.x + hw, maxY: p.y + hh));
      }
      for (final s in stubRays) {
        final start = o.panelH / 2;
        final reach = start + o.riserStub * (1 + s.lap);
        final x2 = s.x + math.cos(s.rad) * reach;
        final y2 = s.y + math.sin(s.rad) * reach;
        layout.addRun(null, s.x + math.cos(s.rad) * start,
            s.y + math.sin(s.rad) * start, x2, y2);
        layout.addBox((
          minX: x2 - o.riserR,
          minY: y2 - o.riserR,
          maxX: x2 + o.riserR,
          maxY: y2 + o.riserR,
        ));
      }
    }
    roomLabels = placePlanRoomLabels(
        rooms: rooms,
        map: map,
        unitsPerMm: unitsPerMm,
        layout: layout,
        clip: area);
  }
  return ElectricalPlanAnnotations(
      routeLabels, risers, overlaps, nodeTags, gridMarks, roomLabels);
}

/// Fix round F5 (2026-11-13) — the electrical layout legend's rows.
/// Consultant-draft round I — one row per drawn device SYMBOL (the ONE
/// symbol table, [ElectricalSymbol] order), then the cable row.
enum ElectricalPlanLegendRow {
  panel(ElectricalSymbol.panel),
  lighting(ElectricalSymbol.lighting),
  socket(ElectricalSymbol.socket),
  motor(ElectricalSymbol.motor),
  hvac(ElectricalSymbol.hvac),
  heating(ElectricalSymbol.heating),
  evCharger(ElectricalSymbol.evCharger),
  welding(ElectricalSymbol.welding),
  capacitor(ElectricalSymbol.capacitor),
  ups(ElectricalSymbol.ups),
  load(ElectricalSymbol.load),
  cable(null);

  const ElectricalPlanLegendRow(this.symbol);

  /// The device symbol the row keys (null: the cable row).
  final ElectricalSymbol? symbol;

  /// Consultant-draft round G — the (Indonesian, English) row name.
  String get id => symbol == null
      ? kDrawingText[DwgText.elPlanCable]!.$1
      : kDrawingElectricalSymbolNames[symbol!.code]!.$1;
  String get en => symbol == null
      ? kDrawingText[DwgText.elPlanCable]!.$2
      : kDrawingElectricalSymbolNames[symbol!.code]!.$2;

  /// The row name in the default drawing language.
  String get text => textIn(kDefaultDrawingLanguage);

  /// The row name in [language] ([DrawingStrings.nameOf]).
  String textIn(DrawingLanguage language) =>
      DrawingStrings(language).nameOf(id, en);
}

/// The legend rows of one electrical layout sheet: exactly the device
/// symbols the sheet DRAWS (one row per symbol kind, in table order; a cable
/// row only with a drawn route or off-sheet feeder stub). Both renderers read
/// it, so the PDF and the DXF twin list the same rows. Pure.
List<ElectricalPlanLegendRow> electricalPlanLegendRows(
    ElectricalPlanData data) {
  final drawn = {for (final n in data.nodes) n.symbol};
  return [
    for (final r in ElectricalPlanLegendRow.values)
      if (r.symbol != null && drawn.contains(r.symbol)) r,
    if (data.routes.isNotEmpty || data.risers.isNotEmpty)
      ElectricalPlanLegendRow.cable,
  ];
}

/// Consultant-draft round I — the layout symbol box (output units) of a
/// node: a panel's symbol spans [panelW] (its unit box holds a 1 x 0.6
/// board, so [panelW] x 0.6 [panelW] = the reserved panel box); a load's
/// spans 2.5 [loadR], so its 0.40-radius circle is the reserved [loadR].
double electricalPlanSymbolSize(
        ElectricalPlanNode nd, double panelW, double loadR) =>
    nd.kind == ElectricalPlanNodeKind.panel ? panelW : loadR * 2.5;

// ── PDF renderer ─────────────────────────────────────────────────────────────

String _n(double v) => v.toStringAsFixed(2);

/// One WinAnsi text rule for every vector PDF (Round 13): see
/// [pdfWinAnsiText] in `drawing_chrome.dart`.
String _pdfText(String raw) => pdfWinAnsiText(raw);

/// The essential (emergency-supply) red vs the normal dark ink — the same
/// normal/essential colour split the electrical single-lines use.
const _kNormalInk = (0.10, 0.10, 0.10);
const _kEssentialInk = (0.80, 0.12, 0.12);

const double _kElecPlanMargin = 48.0;

/// The PDF renderer's glyph / text sizes (points) for the annotation layout.
const ElectricalPlanSizes kElectricalPlanPdfSizes = (
  panelW: 20.0,
  panelH: 12.0,
  panelTagSize: 9.0,
  panelSubSize: kMinPlotLabelPt,
  panelTagGap: 4.0,
  panelTagDy: 1.0,
  panelSubDy: -9.0,
  loadR: 5.0,
  loadTagSize: 7.0,
  loadSubSize: kMinPlotLabelPt,
  loadTagGap: 8.0,
  loadTagDy: 1.0,
  loadSubDy: -8.0,
  routeTextSize: 7.0,
  riserStub: 16.0,
  riserR: 3.0,
);

typedef _ElecPlanFit = ({
  double minX,
  double minY,
  double spanX,
  double spanY,
  double availW,
  double availH,
  String blockTitle,
  String blockDate,
  PlottedScale snap,
  bool strip,
  double blockH,

  /// Round O fix — the sheet-pixel WINDOW of a part-plan layout (the
  /// background is cut at it), null when the whole background is drawn.
  LabelBox? window,

  /// Round K-6 — the strip (points) the grid bubbles take LEFT of and ABOVE
  /// the fitted extent (0 without a drawn grid), and the grid as drawn (the
  /// axes inside the fitted extent; null when none).
  double gridPad,
  ReferenceGrid? grid,
});

/// The ONE fit / snap computation of the electrical layout PDF — bounds over
/// every node, route endpoint AND the underlay frame, the real page less its
/// margins and the ACTUAL title-block height, snapped to the plan scale
/// ladder. Shared by [electricalPlanToPdf] and (via
/// [electricalPlanPlottedScaleDenominator]) the DXF twin, so both stamp the
/// same `1 : N` (Round 23 r2, elec-drafting-2-3 parity).
_ElecPlanFit _electricalPlanFit({
  required ElectricalPlanData data,
  required String projectName,
  required String sheetName,
  required String dateString,
  DrawingChrome? chrome,
  double? metersPerPixel,
  PlanUnderlay? underlay,
  PaperSize paper = PaperSize.a3Landscape,
  ReferenceGrid? grid,
}) {
  final pageW = paper.widthPt;
  final pageH = paper.heightPt;
  const margin = _kElecPlanMargin;

  // ── Bounds (sheet pixels) over every node + route endpoint + underlay frame ──
  var minX = double.infinity, minY = double.infinity;
  var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
  void grow(double x, double y) {
    if (x < minX) minX = x;
    if (y < minY) minY = y;
    if (x > maxX) maxX = x;
    if (y > maxY) maxY = y;
  }

  for (final nd in data.nodes) {
    grow(nd.x, nd.y);
  }
  for (final r in data.routes) {
    grow(r.x1, r.y1);
    grow(r.x2, r.y2);
  }
  // Consultant-draft round H — an issued layout fits a vector background by
  // its drawn extent (the plan rule, `planUnderlayDrawnBoundsPx`).
  final strip = chrome != null && !chrome.isEmpty && chrome.issuedLayout;
  // The devices' own extent (before the background joins the fit).
  final devices = minX.isFinite
      ? (minX: minX, minY: minY, maxX: maxX, maxY: maxY)
      : null;
  // Round K-6 — a setting-out grid joins the fit by every axis, and its
  // bubbles reserve a strip left of and above the extent — only when the
  // layout has at least one placed item (the plan's `hasContent` rule).
  final hasGrid = grid != null && !grid.isEmpty && devices != null;
  if (hasGrid) {
    for (final a in grid.columns) {
      grow(a.position, minY);
    }
    for (final a in grid.rows) {
      grow(minX, a.position);
    }
  }
  // Round K fix — on an issued layout the bubbles stand in the fit margin
  // ([planGridFitReserveMm]).
  final gridPad = hasGrid
      ? planGridFitReserveMm(grid, issued: strip) / kPlanPaperMmPerPt
      : 0.0;
  LabelBox? drawnBackground;
  if (underlay != null) {
    final drawn = strip ? planUnderlayDrawnBoundsPx(underlay) : null;
    drawnBackground = drawn;
    if (drawn != null) {
      grow(drawn.minX, drawn.minY);
      grow(drawn.maxX, drawn.maxY);
    } else {
      grow(0, 0);
      grow(underlay.sheetWidthPx, underlay.sheetHeightPx);
    }
  }
  // Round O fix (2026-11-28) — a vector background may coarsen an issued
  // layout by at most ONE ladder rung over the scale its devices alone
  // print at. Beyond that the sheet is a PART PLAN: the window the viewport
  // shows one rung coarser than the devices' scale, centred on them and
  // moved to stay over the fitted extent, with the background cut at it.
  LabelBox? window;
  if (strip &&
      devices != null &&
      drawnBackground != null &&
      metersPerPixel != null &&
      metersPerPixel.isFinite &&
      metersPerPixel > 0) {
    const mmPerPoint = 25.4 / 72;
    final fitW = pageW - 2 * margin - kSheetStripW - kSheetStripGap -
        2 * kIssuedPlanFitMarginPt -
        gridPad;
    final fitH = pageH - 2 * margin - 2 * kIssuedPlanFitMarginPt - gridPad;
    // The index of the first issued rung that fits a [w] x [h] px extent
    // (the ladder's length when none does).
    int rung(double w, double h) {
      final rawN = math.max(w / fitW, h / fitH) *
          metersPerPixel *
          1000 /
          mmPerPoint;
      for (var i = 0; i < kIssuedPlanScaleLadder.length; i++) {
        if (kIssuedPlanScaleLadder[i] >= rawN - 1e-9) return i;
      }
      return kIssuedPlanScaleLadder.length;
    }

    final own = rung(devices.maxX - devices.minX, devices.maxY - devices.minY);
    final all = rung(maxX - minX, maxY - minY);
    if (all > own + 1 && own + 1 < kIssuedPlanScaleLadder.length) {
      final n = kIssuedPlanScaleLadder[own + 1];
      final pxPerPt = n * mmPerPoint / (metersPerPixel * 1000);
      final w = fitW * pxPerPt, h = fitH * pxPerPt;
      (double, double) span(double lo, double hi, double c, double size) {
        if (hi - lo <= size) return (lo, hi);
        final a = math.min(math.max(c - size / 2, lo), hi - size);
        return (a, a + size);
      }

      final (wx0, wx1) =
          span(minX, maxX, (devices.minX + devices.maxX) / 2, w);
      final (wy0, wy1) =
          span(minY, maxY, (devices.minY + devices.maxY) / 2, h);
      window = (minX: wx0, minY: wy0, maxX: wx1, maxY: wy1);
      minX = wx0;
      minY = wy0;
      maxX = wx1;
      maxY = wy1;
    }
  }
  final hasContent = minX.isFinite;
  if (!hasContent) {
    minX = 0;
    minY = 0;
    maxX = 100;
    maxY = 100;
  }

  final hasChrome = chrome != null && !chrome.isEmpty;
  final blockTitle = hasChrome ? (chrome.drawingTitle ?? sheetName) : sheetName;
  final blockDate = hasChrome ? (chrome.dateString ?? dateString) : dateString;
  final blockH = hasChrome
      ? pdfTitleBlock(chrome,
              pageW: pageW,
              pageH: pageH,
              margin: margin,
              projectName: projectName,
              scaleTextOverride: 'NTS',
              titleTextOverride: blockTitle,
              dateTextOverride: blockDate)
          .height
      : 0.0;

  final spanX = maxX - minX;
  final spanY = maxY - minY;
  // Round H — the issued layout's viewport is the frame left of the
  // right-hand strip (legend, scale bar, title block), full height.
  final availW = (strip
          ? pageW - 2 * margin - kSheetStripW - kSheetStripGap
          : pageW - 2 * margin) -
      gridPad;
  final availH = (strip
          ? pageH - 2 * margin
          : pageH - 2 * margin - (hasChrome ? blockH : 24.0)) -
      gridPad;
  var scale = 1.0;
  if (spanX > 0 || spanY > 0) {
    // Round L fix — an issued sheet keeps [kIssuedPlanFitMarginPt] clear
    // all round when the scale is chosen (never hard against the frame).
    final fitPad = strip ? 2 * kIssuedPlanFitMarginPt : 0.0;
    final sx = spanX > 0 ? (availW - fitPad) / spanX : double.infinity;
    final sy = spanY > 0 ? (availH - fitPad) / spanY : double.infinity;
    scale = math.min(sx, sy);
    if (!scale.isFinite || scale <= 0) scale = 1.0;
  } else if (strip && hasContent && metersPerPixel != null) {
    // Round H — a single drawn point has no extent: it prints at the
    // largest issued rung (1 : 50), never at an arbitrary 1-to-1 fit.
    scale = double.maxFinite;
  }

  final snap = snapPlottedScale(
      rawScale: scale,
      metersPerPixel: metersPerPixel,
      hasContent: hasContent,
      paperLabel: paper.label,
      ladder: strip ? kIssuedPlanScaleLadder : kPlanScaleLadder);
  return (
    strip: strip,
    blockH: blockH,
    minX: minX,
    minY: minY,
    spanX: spanX,
    spanY: spanY,
    availW: availW,
    availH: availH,
    blockTitle: blockTitle,
    blockDate: blockDate,
    snap: snap,
    window: window,
    gridPad: gridPad,
    grid: hasGrid
        ? electricalPlanGridWithin(
            grid, (minX: minX, minY: minY, maxX: maxX, maxY: maxY))
        : null,
  );
}

/// Round O fix — the sheet-pixel WINDOW the electrical layout PDF cuts its
/// vector background at for these inputs (a part plan: the background would
/// otherwise coarsen the layout by more than one scale rung), or null when
/// it draws the whole background. Pass the SAME arguments as the
/// [electricalPlanToPdf] call and hand the result to [electricalPlanToDxf]
/// (`underlayWindowPx`) so the DXF twin cuts the background at the same
/// window. Pure.
LabelBox? electricalPlanUnderlayWindowPx({
  required ElectricalPlanData data,
  required String projectName,
  required String sheetName,
  required String dateString,
  DrawingChrome? chrome,
  double? metersPerPixel,
  PlanUnderlay? underlay,
  PaperSize paper = PaperSize.a3Landscape,
  ReferenceGrid? grid,
}) =>
    _electricalPlanFit(
            grid: grid,
            data: data,
            projectName: projectName,
            sheetName: sheetName,
            dateString: dateString,
            chrome: chrome,
            metersPerPixel: metersPerPixel,
            underlay: underlay,
            paper: paper)
        .window;

/// Round O fix — the KNOCKOUT quads of an electrical layout in its output
/// frame (y-up): every device symbol, every placed tag block, every route /
/// off-sheet figure and riser mark, each grown by [pad]; plus, for a part
/// plan, everything outside [window] (output frame). Both writers cut the
/// screened background away under these ([pdfVectorUnderlayOps] /
/// [dxfUnderlayEntities]), so no wall or room name prints through a tag —
/// the mechanical plan's rule (`planKnockoutQuads`). Pure.
List<PlanKnockout> electricalPlanKnockoutQuads(
  ElectricalPlanData data,
  ElectricalPlanAnnotations ann, {
  required ({double x, double y}) Function(double xPx, double yPx) map,
  required ElectricalPlanSizes sizes,
  LabelBox? window,
}) {
  final out = <PlanKnockout>[];
  void box(double x0, double y0, double x1, double y1) =>
      out.add([(x0, y0), (x1, y0), (x1, y1), (x0, y1)]);
  final z = sizes;
  final pad = 0.15 * z.routeTextSize;
  for (var i = 0; i < data.nodes.length; i++) {
    final nd = data.nodes[i];
    final p = map(nd.x, nd.y);
    final panel = nd.kind == ElectricalPlanNodeKind.panel;
    final half = electricalPlanSymbolSize(nd, z.panelW, z.loadR) / 2;
    final hw = math.max(half, panel ? z.panelW / 2 : z.loadR) + pad;
    final hh = math.max(half, panel ? z.panelH / 2 : z.loadR) + pad;
    box(p.x - hw, p.y - hh, p.x + hw, p.y + hh);
    final t = ann.nodeTags[i];
    if (t != null) {
      box(t.box.minX - pad, t.box.minY - pad, t.box.maxX + pad,
          t.box.maxY + pad);
    }
  }
  void placed(LeaderedLabelPlacement pl) {
    final a = pl.angleDeg * math.pi / 180;
    final ca = math.cos(a), sa = math.sin(a);
    final ts = z.routeTextSize;
    for (final line in pl.lines) {
      if (line.text.trim().isEmpty) continue;
      final w = helveticaTextWidth(line.text, ts);
      final u0 = -pad, u1 = w + pad, v0 = -0.25 * ts - pad, v1 = 0.8 * ts + pad;
      (double, double) at(double u, double v) =>
          (line.x + ca * u - sa * v, line.y + sa * u + ca * v);
      out.add([at(u0, v0), at(u1, v0), at(u1, v1), at(u0, v1)]);
    }
  }

  for (final l in ann.routeLabels.values) {
    placed(l);
  }
  for (final rl in ann.risers) {
    box(rl.x2 - z.riserR - pad, rl.y2 - z.riserR - pad, rl.x2 + z.riserR + pad,
        rl.y2 + z.riserR + pad);
    placed(rl.label);
  }
  // Round K-6 — a room label is a knockout too (for the background and for
  // the grid lines).
  for (final l in ann.rooms) {
    final b = planRoomLabelBox(l);
    box(b.minX - pad, b.minY - pad, b.maxX + pad, b.maxY + pad);
  }
  if (window != null) {
    const far = 1e7;
    box(-far, -far, window.minX, far);
    box(window.maxX, -far, far, far);
    box(window.minX, -far, window.maxX, window.minY);
    box(window.minX, window.maxY, window.maxX, far);
  }
  return out;
}

const _kElecUnderlaySlot = '%%MECHX-ELEC-UNDERLAY%%';

/// The snapped plotted-scale denominator ([kPlanScaleLadder]) the electrical
/// layout PDF prints for these inputs (`1 : N @ A3`), or null when it prints
/// NTS (uncalibrated, empty, or too large even for 1 : 1000). Pass the SAME
/// arguments as the [electricalPlanToPdf] call so the DXF twin
/// ([electricalPlanToDxf] `plottedScaleDenominator`) stamps the identical
/// scale. Pure.
int? electricalPlanPlottedScaleDenominator({
  required ElectricalPlanData data,
  required String projectName,
  required String sheetName,
  required String dateString,
  DrawingChrome? chrome,
  double? metersPerPixel,
  PlanUnderlay? underlay,
  PaperSize paper = PaperSize.a3Landscape,
  ReferenceGrid? grid,
}) {
  final snap = _electricalPlanFit(
          grid: grid,
          data: data,
          projectName: projectName,
          sheetName: sheetName,
          dateString: dateString,
          chrome: chrome,
          metersPerPixel: metersPerPixel,
          underlay: underlay,
          paper: paper)
      .snap;
  final m = RegExp(r'^1 : (\d+) @').firstMatch(snap.scaleRow);
  return m == null ? null : int.parse(m.group(1)!);
}

/// Render the [data] for one sheet+floor as a single-page ANNOTATED electrical
/// layout PDF and return its bytes. Mirrors [planToPdf]'s fit / snap / chrome
/// pipeline: the drawing auto-fits (centred, uniform scale) into [paper],
/// SNAPS to a standard plotted scale when [metersPerPixel] is given, paints an
/// optional floor-plan [underlay] beneath, and stamps the [chrome] frame /
/// title block / scale bar / north arrow. [projectName] / [sheetName] /
/// [dateString] populate the title block (the engine never reads the clock).
Uint8List electricalPlanToPdf({
  required ElectricalPlanData data,
  required String projectName,
  required String sheetName,
  required String dateString,
  DrawingChrome? chrome,
  double? metersPerPixel,
  PlanUnderlay? underlay,
  PaperSize paper = PaperSize.a3Landscape,
  // Round K-6 — the sheet's setting-out grid (chain lines + bubbles, the
  // plan's own marks) and the rooms to name (text only). No dimensions.
  ReferenceGrid? grid,
  List<PlanRoomTag> rooms = const [],
}) =>
    _electricalPlanPdf(
        data: data,
        projectName: projectName,
        sheetName: sheetName,
        dateString: dateString,
        chrome: chrome,
        metersPerPixel: metersPerPixel,
        underlay: underlay,
        paper: paper,
        grid: grid,
        rooms: rooms);

Uint8List _electricalPlanPdf({
  required ElectricalPlanData data,
  required String projectName,
  required String sheetName,
  required String dateString,
  DrawingChrome? chrome,
  double? metersPerPixel,
  PlanUnderlay? underlay,
  PaperSize paper = PaperSize.a3Landscape,
  ReferenceGrid? grid,
  List<PlanRoomTag> rooms = const [],
  List<ElectricalPlanRoomLabelPx>? roomsOut,
}) {
  final lang = chrome?.language ?? kDefaultDrawingLanguage;
  final pageW = paper.widthPt;
  final pageH = paper.heightPt;
  const margin = _kElecPlanMargin;
  final fit = _electricalPlanFit(
      grid: grid,
      data: data,
      projectName: projectName,
      sheetName: sheetName,
      dateString: dateString,
      chrome: chrome,
      metersPerPixel: metersPerPixel,
      underlay: underlay,
      paper: paper);
  final minX = fit.minX, minY = fit.minY;
  final spanX = fit.spanX, spanY = fit.spanY;
  final availW = fit.availW, availH = fit.availH;
  final hasChrome = chrome != null && !chrome.isEmpty;
  final blockTitle = fit.blockTitle, blockDate = fit.blockDate;
  final snap = fit.snap;
  final scale = snap.scale;
  final scaleRow = snap.scaleRow;
  final pointsPerMeter = snap.pointsPerMeter;

  final drawnW = spanX * scale;
  final drawnH = spanY * scale;
  // Round K-6 — the grid-bubble strip sits LEFT of and ABOVE the extent.
  final offX = margin + fit.gridPad + (availW - drawnW) / 2;
  final offY = margin + fit.gridPad + (availH - drawnH) / 2;
  double tx(double x) => offX + (x - minX) * scale;
  double ty(double y) => (pageH - offY) - (y - minY) * scale; // flip y

  final cs = StringBuffer();

  // Underlay first (pale plan beneath every stroke).
  switch (underlay) {
    case VectorPlanUnderlay():
      // Round O fix — stroked once the annotations are placed (its
      // knockouts), in this slot so it still paints first.
      cs.writeln(_kElecUnderlaySlot);
    case final RasterPlanUnderlay r:
      cs.write(pdfRasterUnderlayOps(
          x: tx(0),
          y: ty(r.sheetHeightPx),
          w: r.sheetWidthPx * scale,
          h: r.sheetHeightPx * scale));
    case null:
      break;
  }

  if (!hasChrome) {
    cs.writeln('BT /F1 16 Tf 0 0 0 rg '
        '${_n(margin)} ${_n(pageH - margin + 6)} Td '
        '(${_pdfText(projectName)}) Tj ET');
    cs.writeln('BT /F1 10 Tf 0.25 0.25 0.25 rg '
        '${_n(margin)} ${_n(pageH - margin - 9)} Td '
        '(${_pdfText('$sheetName   -   $dateString')}) Tj ET');
  }

  void setInk((double, double, double) col) {
    final (r, g, b) = col;
    cs.writeln('${_n(r)} ${_n(g)} ${_n(b)} RG');
    cs.writeln('${_n(r)} ${_n(g)} ${_n(b)} rg');
  }

  void label(double px, double py, String text, {double size = 8}) {
    cs.writeln('BT /F1 ${size.toStringAsFixed(0)} Tf 0 0 0 rg '
        '${_n(px)} ${_n(py)} Td (${_pdfText(text)}) Tj ET');
  }

  void circle(double cx, double cy, double r, {bool fill = false}) {
    const k = 0.5523;
    cs.writeln('${_n(cx + r)} ${_n(cy)} m');
    cs.writeln(
        '${_n(cx + r)} ${_n(cy + k * r)} ${_n(cx + k * r)} ${_n(cy + r)} '
        '${_n(cx)} ${_n(cy + r)} c');
    cs.writeln(
        '${_n(cx - k * r)} ${_n(cy + r)} ${_n(cx - r)} ${_n(cy + k * r)} '
        '${_n(cx - r)} ${_n(cy)} c');
    cs.writeln(
        '${_n(cx - r)} ${_n(cy - k * r)} ${_n(cx - k * r)} ${_n(cy - r)} '
        '${_n(cx)} ${_n(cy - r)} c');
    cs.writeln(
        '${_n(cx + k * r)} ${_n(cy - r)} ${_n(cx + r)} ${_n(cy - k * r)} '
        '${_n(cx + r)} ${_n(cy)} c');
    cs.writeln(fill ? 'f' : 'S');
  }

  // Consultant-draft round I — a table symbol centred on page point
  // (px, py) in a [size] box (the prims are y-down; mirrored about py).
  void drawSymbol(DrawingSymbol sym, double px, double py, double size) {
    for (final pr in symbolSldPrims(sym, cx: px, cy: py, size: size)) {
      if (pr is SldLine) {
        cs.writeln('${_n(pr.x1)} ${_n(2 * py - pr.y1)} m '
            '${_n(pr.x2)} ${_n(2 * py - pr.y2)} l S');
      } else if (pr is SldCircle) {
        circle(pr.cx, 2 * py - pr.cy, pr.r);
      }
    }
  }

  // Round 24 — the route figures + off-sheet feeder marks are placed by the
  // shared plan label placer (along the route, clear of every line / glyph).
  // Fix round F1 (2026-11-13) — the drawing frame the annotations stay in:
  // inside the sheet frame, above the title-block band, clear of the north
  // arrow, the device legend and the corner notes (laid out first, in
  // columns that never run into the title-block band).
  final strip = fit.strip;
  // Consultant-draft round N-7 — the strip's anchors from the ONE
  // [issuedStripLayout] the plan sheet reads (north arrow at the strip's
  // top left, scale bar, legend).
  final stripLayout = strip
      ? issuedStripLayout(
          pageW: pageW, pageH: pageH, margin: margin, blockH: fit.blockH)
      : null;
  final frameArea = (
    minX: margin + 2,
    minY: pageH - margin - availH - fit.gridPad,
    maxX: stripLayout?.viewport.maxX ?? pageW - margin - 2,
    maxY: pageH - margin - 2,
  );
  final notesTop = pageH - margin - (hasChrome ? 14.0 : 30.0);
  // Consultant-draft round E (2026-11-28) — the issued layout prints no
  // placement to-do list: an unplaced panel / load is a typed design issue
  // (`electricalPlacementDefects`, `electrical-unplaced:<panel>`), and an
  // off-sheet feeder prints its text on its own riser mark. Only the
  // overlap warning's band (below) is still reserved in the top-left.
  final keepOut = <_Bx>[
    // The device legend's corner (round H: it sits in the strip instead).
    if (!strip)
      (
        minX: margin,
        minY: margin,
        maxX: margin + 130,
        maxY: margin + 72,
      ),
    if (hasChrome)
      stripLayout?.northBox ??
          (
            minX: pageW - margin - 44,
            minY: pageH - margin - 70,
            maxX: pageW - margin,
            maxY: pageH - margin,
          ),
    // The overlap warning's line (it is stamped only after the layout has
    // counted the overlaps, so its band is reserved whether or not it prints).
    (
      minX: margin + 2,
      minY: notesTop - 4,
      maxX: margin + 4 + 330,
      maxY: notesTop + 10,
    ),
  ];
  final ann = layoutElectricalPlanAnnotations(data,
      map: (x, y) => (x: tx(x), y: ty(y)),
      sizes: kElectricalPlanPdfSizes,
      area: frameArea,
      keepOut: keepOut,
      grid: fit.grid,
      gridExtentPx: (
        minX: minX,
        minY: minY,
        maxX: minX + spanX,
        maxY: minY + spanY
      ),
      unitsPerMm: 1 / kPlanPaperMmPerPt,
      rooms: rooms,
      // The DXF twin's glyph sizes (quarter-mm of paper), in points.
      roomObstacleSizes: rooms.isEmpty
          ? null
          : electricalPlanDxfSizes((v) => v / (4 * kPlanPaperMmPerPt)));
  // Round K-6 — the grid beneath every electrical stroke: chain lines cut
  // away under every symbol, tag, figure and room name, then the bubbles
  // (the plan's own geometry and pens).
  final gridKnockouts = ann.grid.isEmpty
      ? const <PlanKnockout>[]
      : electricalPlanKnockoutQuads(data, ann,
          map: (x, y) => (x: tx(x), y: ty(y)), sizes: kElectricalPlanPdfSizes);
  if (ann.grid.isNotEmpty) {
    cs.writeln('0.55 0.55 0.55 RG ${pdfLineWidthOp(kLwBackgroundMm)}');
    cs.writeln('[8 3 2 3] 0 d');
    for (final g in ann.grid) {
      for (final (x1, y1, x2, y2) in clipSegmentOutsideKnockouts(
          g.line.x1, g.line.y1, g.line.x2, g.line.y2, gridKnockouts)) {
        cs.writeln('${_n(x1)} ${_n(y1)} m ${_n(x2)} ${_n(y2)} l S');
      }
    }
    cs.writeln('[] 0 d');
    cs.writeln('0.25 0.25 0.25 RG ${pdfLineWidthOp(kLwAnnotationMm)}');
    for (final g in ann.grid) {
      circle(g.bubbleX, g.bubbleY, g.bubbleR);
      cs.writeln('BT /F1 ${_n(g.textSize)} Tf 0 0 0 rg '
          '${_n(g.textX)} ${_n(g.textY)} Td (${_pdfText(g.label)}) Tj ET');
    }
  }
  void placedLabel(LeaderedLabelPlacement p, double size) {
    final lead = p.leaderAnchor, end = p.leaderEnd;
    if (lead != null && end != null) {
      cs.writeln('0.30 0.30 0.30 RG ${pdfLineWidthOp(kLwAnnotationMm)}');
      cs.writeln('${_n(lead.x)} ${_n(lead.y)} m ${_n(end.x)} ${_n(end.y)} l S');
    }
    final rad = p.angleDeg * math.pi / 180;
    final pc = math.cos(rad), ps = math.sin(rad);
    for (final line in p.lines) {
      cs.writeln('BT /F1 ${size.toStringAsFixed(0)} Tf 0 0 0 rg '
          '${_n(pc)} ${_n(ps)} ${_n(-ps)} ${_n(pc)} '
          '${_n(line.x)} ${_n(line.y)} Tm (${_pdfText(line.text)}) Tj ET');
    }
  }

  // Routes (beneath the glyphs).
  for (final r in data.routes) {
    setInk(r.essential ? _kEssentialInk : _kNormalInk);
    cs.writeln(pdfLineWidthOp(kLwBranchMm)); // round B: electrical routes
    final ax = tx(r.x1), ay = ty(r.y1), bx = tx(r.x2), by = ty(r.y2);
    cs.writeln('${_n(ax)} ${_n(ay)} m ${_n(bx)} ${_n(by)} l S');
  }
  // Off-sheet feeder marks: stub + riser circle.
  for (final rl in ann.risers) {
    setInk(rl.riser.essential ? _kEssentialInk : _kNormalInk);
    cs.writeln(pdfLineWidthOp(kLwBranchMm)); // round B: a route's stub
    cs.writeln('${_n(rl.x1)} ${_n(rl.y1)} m ${_n(rl.x2)} ${_n(rl.y2)} l S');
    circle(rl.x2, rl.y2, kElectricalPlanPdfSizes.riserR);
  }

  // Nodes on top; each tag block where the shared layout placed it (F1/F2).
  for (var i = 0; i < data.nodes.length; i++) {
    final nd = data.nodes[i];
    final px = tx(nd.x), py = ty(nd.y);
    final t = ann.nodeTags[i]!;
    setInk(nd.essential ? _kEssentialInk : _kNormalInk);
    // Round B — panels on the main pen. Consultant-draft round I — a load
    // symbol (letters / prongs inside a 12.5 pt box) on the branch pen, so
    // its detail stays legible.
    final panel = nd.kind == ElectricalPlanNodeKind.panel;
    cs.writeln(pdfLineWidthOp(panel ? kLwMainMm : kLwBranchMm));
    // Consultant-draft round I — the ONE symbol table's device symbol.
    drawSymbol(
        electricalSymbol(nd.symbol),
        px,
        py,
        electricalPlanSymbolSize(nd, kElectricalPlanPdfSizes.panelW,
            kElectricalPlanPdfSizes.loadR));
    final lead = t.leader;
    if (lead != null) {
      cs.writeln('0.30 0.30 0.30 RG ${pdfLineWidthOp(kLwAnnotationMm)}');
      cs.writeln('${_n(lead.x1)} ${_n(lead.y1)} m '
          '${_n(lead.x2)} ${_n(lead.y2)} l S');
    }
    label(t.tagX, t.tagY, nd.tag, size: panel ? 9 : 7);
    // drafting-6: sub-labels at the minimum plotted size.
    if (nd.sub != null) label(t.tagX, t.subY, nd.sub!, size: kMinPlotLabelPt);
  }

  // Every placed figure LAST, over all the linework.
  for (final e in ann.routeLabels.entries) {
    placedLabel(e.value, kElectricalPlanPdfSizes.routeTextSize);
  }
  for (final rl in ann.risers) {
    placedLabel(rl.label, kElectricalPlanPdfSizes.routeTextSize);
  }

  // Round K-6 — the room names (capitals) over their net areas: text only.
  for (final r in ann.rooms) {
    cs.writeln('BT /F1 ${_n(r.nameSize)} Tf 0 0 0 rg '
        '${_n(r.nameX)} ${_n(r.nameY)} Td (${_pdfText(r.name)}) Tj ET');
    if (r.area != null) {
      cs.writeln('BT /F1 ${_n(r.areaSize)} Tf 0 0 0 rg '
          '${_n(r.areaX)} ${_n(r.areaY)} Td (${_pdfText(r.area!)}) Tj ET');
    }
  }

  // Round 24 — the overlap warning when labels had to overprint (top-left,
  // below the loose title line). Round E — no unplaced list follows it.
  final overlapNote = planOverlapWarning(ann.overlapCount,
      language: chromeStampLanguage(chrome));
  if (overlapNote != null) {
    cs.writeln('BT /F1 8 Tf 0.75 0.10 0.10 rg '
        '${_n(margin + 4)} ${_n(notesTop)} Td (${_pdfText(overlapNote)}) Tj ET');
  }

  // A compact device legend (bottom-left): Panel / Load / Feeder — a plan
  // carries its own symbol key (the mechanical service legend doesn't apply to
  // an electrical layout).
  // Fix round F5 (2026-11-13) — it lists EXACTLY what the sheet draws
  // ([electricalPlanLegendRows]): no "Panel" / "Kabel" row on a sheet whose
  // boards are all unplaced.
  final legendRows = electricalPlanLegendRows(data);
  if (legendRows.isNotEmpty) {
    // Round H — on an issued layout the legend stacks in the right-hand
    // strip above the scale bar and the title block.
    final lx = stripLayout?.legendOrigin.x ?? margin + 6;
    var ly = stripLayout != null
        ? stripLayout.legendOrigin.y + 13.0 * (legendRows.length - 1)
        : margin + 44;
    cs.writeln('BT /F1 9 Tf 0 0 0 rg '
        '${_n(lx)} ${_n(ly + 14)} Td '
        '(${_pdfText(DrawingStrings(lang).header(DwgText.legend))}) Tj ET');
    setInk(_kNormalInk);
    cs.writeln(pdfLineWidthOp(kLwBranchMm)); // round B: legend swatches
    for (final row in legendRows) {
      final sym = row.symbol;
      if (sym == null) {
        cs.writeln(
            '${_n(lx)} ${_n(ly + 6)} m ${_n(lx + 12)} ${_n(ly + 6)} l S');
      } else {
        // Round I — the swatch IS the drawn symbol (same table primitives).
        drawSymbol(electricalSymbol(sym), lx + 6, ly + 5, 12);
      }
      label(lx + 18, ly + 2, row.textIn(lang), size: 8);
      ly -= 13;
    }
  }

  // Chrome (opt-in; byte-identical when null).
  if (hasChrome) {
    cs.write(pdfSheetFrame(pageW: pageW, pageH: pageH, margin: margin));
    cs.write(pdfTitleBlock(chrome,
            pageW: pageW,
            pageH: pageH,
            margin: margin,
            projectName: projectName,
            scaleTextOverride: scaleRow,
            titleTextOverride: blockTitle,
            dateTextOverride: blockDate)
        .ops);
    final northAt = stripLayout?.northAt ??
        (x: pageW - margin - 18, y: pageH - margin - 40);
    cs.write(pdfNorthArrow(chrome, cx: northAt.x, cy: northAt.y));
  }
  if (pointsPerMeter != null) {
    // drafting-9: on a framed (chrome) sheet the bar sits kScaleBarFrameInset
    // above the frame line so its figures print INSIDE the frame.
    cs.write(pdfScaleBarReal(
        pointsPerMeter: pointsPerMeter,
        centerX: stripLayout?.scaleBarAt.x ?? pageW / 2,
        baseY: stripLayout?.scaleBarAt.y ??
            (hasChrome ? margin + kScaleBarFrameInset : margin)));
  }

  // Round O fix — the background, cut away under every symbol, tag and
  // figure and (a part plan) outside the window.
  final win = fit.window;
  final content = underlay is VectorPlanUnderlay
      ? cs.toString().replaceFirst(
          '$_kElecUnderlaySlot\n',
          pdfVectorUnderlayOps(underlay,
              tx: tx,
              ty: ty,
              pageScale: scale,
              knockouts: electricalPlanKnockoutQuads(data, ann,
                  map: (x, y) => (x: tx(x), y: ty(y)),
                  sizes: kElectricalPlanPdfSizes,
                  window: win == null
                      ? null
                      : (
                          minX: tx(win.minX),
                          minY: ty(win.maxY),
                          maxX: tx(win.maxX),
                          maxY: ty(win.minY),
                        ))))
      : cs.toString();
  if (roomsOut != null) {
    // The placed room labels, their block centres back in sheet pixels.
    for (final l in ann.rooms) {
      final c = planRoomLabelCentre(l);
      roomsOut.add((
        name: l.name,
        area: l.area,
        xPx: (c.x - offX) / scale + minX,
        yPx: (pageH - offY - c.y) / scale + minY,
      ));
    }
  }
  return assemblePlanPdfDocument(
    content: content,
    pageW: pageW,
    pageH: pageH,
    raster: underlay is RasterPlanUnderlay ? underlay : null,
  );
}

/// Round K-6 — a room label the electrical layout PDF placed: its printed
/// [name] / [area] lines and the block's centre in SHEET PIXELS.
typedef ElectricalPlanRoomLabelPx = ({
  String name,
  String? area,
  double xPx,
  double yPx
});

/// Round K-6 — the room labels the electrical layout PDF places for these
/// inputs. Pass the SAME arguments as the [electricalPlanToPdf] call and
/// hand the result to [electricalPlanToDxf] (`roomLabels`), so the DXF twin
/// names the same rooms at the same spots (the two formats lay their tags
/// out in different units; the room names are placed once). Pure.
List<ElectricalPlanRoomLabelPx> electricalPlanRoomLabelsPx({
  required ElectricalPlanData data,
  required String projectName,
  required String sheetName,
  required String dateString,
  DrawingChrome? chrome,
  double? metersPerPixel,
  PlanUnderlay? underlay,
  PaperSize paper = PaperSize.a3Landscape,
  ReferenceGrid? grid,
  List<PlanRoomTag> rooms = const [],
}) {
  if (rooms.isEmpty) return const [];
  final out = <ElectricalPlanRoomLabelPx>[];
  _electricalPlanPdf(
      data: data,
      projectName: projectName,
      sheetName: sheetName,
      dateString: dateString,
      chrome: chrome,
      metersPerPixel: metersPerPixel,
      // The layout reads only an underlay's frame, never its pixels.
      underlay: underlay,
      paper: paper,
      grid: grid,
      rooms: rooms,
      roomsOut: out);
  return out;
}

/// The DXF renderer's glyph / text sizes: legacy quarter-millimetres of
/// paper (10 → 2.5 mm text), each through [a] (quarter-mm → output units).
ElectricalPlanSizes electricalPlanDxfSizes(double Function(double v) a) => (
      panelW: a(40),
      panelH: a(24),
      panelTagSize: a(12),
      panelSubSize: a(8),
      panelTagGap: a(6),
      panelTagDy: 0.0,
      panelSubDy: -a(16),
      loadR: a(10),
      loadTagSize: a(9),
      loadSubSize: a(7),
      loadTagGap: a(14),
      loadTagDy: 0.0,
      loadSubDy: -a(12),
      routeTextSize: a(9),
      riserStub: a(32),
      riserR: a(6),
    );

// ── DXF renderer ─────────────────────────────────────────────────────────────

/// Render the [data] for one sheet+floor as an ASCII R12 DXF electrical layout
/// (E-* class layers), preceded by a TABLES section. Panels are boxes, loads
/// circles, cable routes LINEs (on `E-FEEDER`); labels TEXT on `E-TEXT`;
/// essential items ACI red. DXF Y is up, so screen Y is negated. The [chrome]'s
/// title-block rows are stamped below the drawing (mirroring [electricalSldToDxf]).
///
/// Round 23 (elec-drafting-2-3) — with the sheet's calibration
/// ([metersPerPixel]) the DXF is written in WORLD MILLIMETRES (1 unit = 1 mm;
/// Round 27 — no R2000 `$INSUNITS` in the R12 header), like the mechanical
/// plan DXF: a 15.0 m route measures
/// 15000 units, so the denah xrefs onto the architect's mm DWG at 1:1, and
/// the SCALE row stamps the same snapped `1 : N @ A3` the PDF twin prints
/// (annotation sized for that plot, symbols in paper mm). Pass
/// [plottedScaleDenominator] = [electricalPlanPlottedScaleDenominator] over
/// the PDF call's own arguments (underlay frame + real title block) so the
/// two stamp the identical rung; null falls back to the A3 extent estimate. Uncalibrated (null)
/// keeps the legacy sheet-pixel drawing with SCALE NTS, byte-identical.
///
/// Consultant-draft round D — a vector [underlay] (the sheet's DXF / DWG
/// architectural background, the SAME one the PDF twin strokes) is emitted
/// FIRST on [kDxfLayerUnderlay] (ACI 8, declared in TABLES and stated at the
/// 0.13 mm background pen in a `999 LINEWEIGHT` comment) through the shared
/// [dxfUnderlayEntities], in the world-millimetre mode only (the legacy
/// sheet-pixel drawing has no registered frame to carry it). A null underlay
/// is byte-identical.
String electricalPlanToDxf({
  required ElectricalPlanData data,
  required String projectName,
  required String sheetName,
  DrawingChrome? chrome,
  SldDxfLayers layers = SldDxfLayers.electrical,
  double? metersPerPixel,
  int? plottedScaleDenominator,
  VectorPlanUnderlay? underlay,
  LabelBox? underlayWindowPx,
  // Round K-6 — the sheet's setting-out grid, and the room labels the PDF
  // twin placed ([electricalPlanRoomLabelsPx] over the PDF call's own
  // arguments): the same rooms, at the same spots, in this drawing's units.
  ReferenceGrid? grid,
  List<ElectricalPlanRoomLabelPx> roomLabels = const [],
}) {
  final lang = chrome?.language ?? kDefaultDrawingLanguage;
  final world =
      metersPerPixel != null && metersPerPixel.isFinite && metersPerPixel > 0;
  final drawUnderlay = world && underlay != null;
  final mmPerPx = world ? metersPerPixel * 1000 : 1.0;
  // Paper-mm → model units: the plotted-scale denominator of the drawing's mm
  // extent on A3 (the ladder the plan PDF snaps to). Legacy annotation sizes
  // are quarter-millimetres of paper (10 → 2.5 mm text), so [a] scales them.
  int? plotN;
  double u = 1;
  // Round H — the drawn extent (world mm, y-down), kept for the north arrow.
  var x0 = double.infinity, y0 = double.infinity;
  var x1 = double.negativeInfinity, y1 = double.negativeInfinity;
  if (world) {
    void grow(double x, double y) {
      x0 = math.min(x0, x * mmPerPx);
      y0 = math.min(y0, y * mmPerPx);
      x1 = math.max(x1, x * mmPerPx);
      y1 = math.max(y1, y * mmPerPx);
    }

    for (final nd in data.nodes) {
      grow(nd.x, nd.y);
    }
    for (final r in data.routes) {
      grow(r.x1, r.y1);
      grow(r.x2, r.y2);
    }
    // Round K-6 — every grid axis joins the extent, as in the PDF's fit (a
    // part plan shows only the axes inside its window instead).
    if (x0.isFinite &&
        grid != null &&
        !(drawUnderlay && underlayWindowPx != null)) {
      for (final ax in grid.columns) {
        grow(ax.position, y0 / mmPerPx);
      }
      for (final ay in grid.rows) {
        grow(x0 / mmPerPx, ay.position);
      }
    }
    // Round D — the underlay frame joins the extent, as in the PDF's fit.
    if (drawUnderlay && underlayWindowPx != null) {
      // Round O fix — a part plan: the window the PDF twin shows.
      grow(underlayWindowPx.minX, underlayWindowPx.minY);
      grow(underlayWindowPx.maxX, underlayWindowPx.maxY);
    } else if (drawUnderlay) {
      grow(0, 0);
      grow(underlay.sheetWidthPx, underlay.sheetHeightPx);
    }
    if (x0.isFinite) {
      plotN = plottedScaleDenominator ??
          a3PlottedScaleDenominatorFor(x1 - x0, y1 - y0);
      final span = math.max(x1 - x0, y1 - y0);
      u = plotN != null
          ? plotN.toDouble()
          : (span > 0 ? span / 80 / kMinPlotTextMm : 1.0);
    }
  }
  double a(double v) => world ? v * u / 4 : v; // annotation (paper) size
  double gx(double x) => x * mmPerPx; // geometry (world) coordinate
  final b = StringBuffer();
  void g(int code, Object v) {
    b.writeln(code);
    // drafting-5: every string value is code-page-safe ASCII (no raw `·`).
    b.writeln(v is String ? dxfText(v) : v);
  }

  void line(String layer, double x1, double y1, double x2, double y2,
      {int? color}) {
    g(0, 'LINE');
    g(8, layer);
    if (color != null) g(62, color);
    g(10, x1);
    g(20, -y1);
    g(11, x2);
    g(21, -y2);
  }

  void box(String layer, double x, double y, double w, double h, {int? color}) {
    line(layer, x, y, x + w, y, color: color);
    line(layer, x + w, y, x + w, y + h, color: color);
    line(layer, x + w, y + h, x, y + h, color: color);
    line(layer, x, y + h, x, y, color: color);
  }

  void dxfCircle(String layer, double cx, double cy, double r, {int? color}) {
    g(0, 'CIRCLE');
    g(8, layer);
    if (color != null) g(62, color);
    g(10, cx);
    g(20, -cy);
    g(40, r);
  }

  // Consultant-draft round I — a table symbol at (cx, cy) (screen y-down,
  // as [line] / [dxfCircle] take it).
  void drawSymbol(String layer, DrawingSymbol sym, double cx, double cy,
      double size,
      {int? color}) {
    for (final pr in symbolSldPrims(sym, cx: cx, cy: cy, size: size)) {
      if (pr is SldLine) {
        line(layer, pr.x1, pr.y1, pr.x2, pr.y2, color: color);
      } else if (pr is SldCircle) {
        dxfCircle(layer, pr.cx, pr.cy, pr.r, color: color);
      }
    }
  }

  void text(String layer, double x, double y, String value,
      {double size = 10, int? color}) {
    g(0, 'TEXT');
    g(8, layer);
    if (color != null) g(62, color);
    g(10, x);
    g(20, -y);
    g(40, size);
    g(1, value);
  }

  g(0, 'SECTION');
  g(2, 'ENTITIES');

  // Round D — the architectural background FIRST, so every electrical
  // entity lands above it (same frame as [gx]: X = x·mmPerPx, Y = −y·mmPerPx).
  // Round O fix — written into this slot once the annotations are placed
  // (its knockouts: every symbol, tag and figure, and outside a part
  // plan's window).
  const underlaySlot = '999\n%%MECHX-ELEC-UNDERLAY%%\n';
  if (drawUnderlay) b.write(underlaySlot);

  int? redIf(bool essential) => essential ? 1 : null;

  // Round 24 — the same shared annotation layout as the PDF, in this
  // drawing's y-up output space (screen y negated) at its own glyph sizes.
  final sizes = electricalPlanDxfSizes(a);
  // Round K-6 — the grid over this drawing's extent (sheet px), the axes
  // inside it; output units per paper mm = 4 legacy quarter-mm units.
  ({double minX, double minY, double maxX, double maxY})? gridExtent;
  if (grid != null && !grid.isEmpty) {
    var ex0 = double.infinity, ey0 = double.infinity;
    var ex1 = double.negativeInfinity, ey1 = double.negativeInfinity;
    void take(double x, double y) {
      ex0 = math.min(ex0, x);
      ey0 = math.min(ey0, y);
      ex1 = math.max(ex1, x);
      ey1 = math.max(ey1, y);
    }

    for (final nd in data.nodes) {
      take(nd.x, nd.y);
    }
    for (final r in data.routes) {
      take(r.x1, r.y1);
      take(r.x2, r.y2);
    }
    if (ex0.isFinite) {
      if (world) {
        gridExtent = (
          minX: x0 / mmPerPx,
          minY: y0 / mmPerPx,
          maxX: x1 / mmPerPx,
          maxY: y1 / mmPerPx
        );
      } else {
        for (final ax in grid.columns) {
          take(ax.position, ey0);
        }
        for (final ay in grid.rows) {
          take(ex0, ay.position);
        }
        gridExtent = (minX: ex0, minY: ey0, maxX: ex1, maxY: ey1);
      }
    }
  }
  final perMm = a(4);
  final ann = layoutElectricalPlanAnnotations(data,
      map: (x, y) => (x: gx(x), y: -gx(y)),
      sizes: sizes,
      grid: gridExtent == null
          ? null
          : electricalPlanGridWithin(grid, gridExtent),
      gridExtentPx: gridExtent,
      unitsPerMm: perMm,
      fixedRooms: [
        for (final l in roomLabels)
          planRoomLabelAt(
              name: l.name,
              area: l.area,
              cx: gx(l.xPx),
              cy: -gx(l.yPx),
              ts: kPlanLabelTextMm * perMm,
              fs: kPlanTieTextMm * perMm),
      ]);
  // Round K-6 — the grid: chain LINEs cut away under every symbol, tag,
  // figure and room name, then each bubble (a CONTINUOUS circle + its
  // label) on the plan DXF's own grid layer.
  final gridKnockouts = ann.grid.isEmpty
      ? const <PlanKnockout>[]
      : electricalPlanKnockoutQuads(data, ann,
          map: (x, y) => (x: gx(x), y: -gx(y)), sizes: sizes);
  for (final gm in ann.grid) {
    for (final (lx1, ly1, lx2, ly2) in clipSegmentOutsideKnockouts(
        gm.line.x1, gm.line.y1, gm.line.x2, gm.line.y2, gridKnockouts)) {
      g(0, 'LINE');
      g(8, kDxfLayerGrid);
      g(10, lx1);
      g(20, ly1);
      g(11, lx2);
      g(21, ly2);
    }
  }
  for (final gm in ann.grid) {
    g(0, 'CIRCLE');
    g(8, kDxfLayerGrid);
    g(6, 'CONTINUOUS');
    g(10, gm.bubbleX);
    g(20, gm.bubbleY);
    g(40, gm.bubbleR);
    g(0, 'TEXT');
    g(8, kDxfLayerGrid);
    g(10, gm.textX);
    g(20, gm.textY);
    g(40, gm.textSize);
    g(1, gm.label);
  }
  // Round K-6 — the room names over their net areas, on their own layer.
  for (final r in ann.rooms) {
    g(0, 'TEXT');
    g(8, kDxfLayerRoomName);
    g(10, r.nameX);
    g(20, r.nameY);
    g(40, r.nameSize);
    g(1, r.name);
    if (r.area != null) {
      g(0, 'TEXT');
      g(8, kDxfLayerRoomName);
      g(10, r.areaX);
      g(20, r.areaY);
      g(40, r.areaSize);
      g(1, r.area!);
    }
  }
  final underlayEntities = !drawUnderlay
      ? ''
      : dxfUnderlayEntities(underlay,
          unitsPerSheetPx: mmPerPx,
          knockouts: electricalPlanKnockoutQuads(data, ann,
              map: (x, y) => (x: gx(x), y: -gx(y)),
              sizes: sizes,
              window: underlayWindowPx == null
                  ? null
                  : (
                      minX: gx(underlayWindowPx.minX),
                      minY: -gx(underlayWindowPx.maxY),
                      maxX: gx(underlayWindowPx.maxX),
                      maxY: -gx(underlayWindowPx.minY),
                    )));
  // A placed label in the y-up layout space (TEXT rotation group 50).
  void placedText(LeaderedLabelPlacement p, double size, int? color) {
    for (final ln in p.lines) {
      g(0, 'TEXT');
      g(8, layers.text);
      if (color != null) g(62, color);
      g(10, ln.x);
      g(20, ln.y);
      g(40, size);
      g(1, ln.text);
      g(50, p.angleDeg.toStringAsFixed(1));
    }
    final lead = p.leaderAnchor, end = p.leaderEnd;
    if (lead != null && end != null) {
      line(layers.text, lead.x, -lead.y, end.x, -end.y);
    }
  }

  // Routes.
  for (final r in data.routes) {
    line(layers.feeder, gx(r.x1), gx(r.y1), gx(r.x2), gx(r.y2),
        color: redIf(r.essential));
  }
  for (final e in ann.routeLabels.entries) {
    placedText(e.value, sizes.routeTextSize, null);
  }
  // Off-sheet feeder marks: stub + riser circle + placed label.
  for (final rl in ann.risers) {
    final col = redIf(rl.riser.essential);
    line(layers.feeder, rl.x1, -rl.y1, rl.x2, -rl.y2, color: col);
    dxfCircle(layers.feeder, rl.x2, -rl.y2, sizes.riserR, color: col);
    placedText(rl.label, sizes.routeTextSize, col);
  }

  // Nodes (symbols are paper-sized annotation, placed at world positions).
  for (var i = 0; i < data.nodes.length; i++) {
    final nd = data.nodes[i];
    final col = redIf(nd.essential);
    final nx = gx(nd.x), ny = gx(nd.y);
    // Fix round F2 — the tag block where the shared layout placed it (the
    // layout space is y-up; [text] / [line] take screen y, hence the minus).
    final t = ann.nodeTags[i]!;
    final panel = nd.kind == ElectricalPlanNodeKind.panel;
    // Consultant-draft round I — the ONE symbol table's device symbol (the
    // PDF's primitives), announced by a `999 SYMBOL` comment.
    final sym = electricalSymbol(nd.symbol);
    g(999, dxfSymbolComment(sym, nd.symbol.code));
    drawSymbol(layers.device, sym, nx, ny,
        electricalPlanSymbolSize(nd, sizes.panelW, sizes.loadR),
        color: col);
    final lead = t.leader;
    if (lead != null) {
      line(layers.text, lead.x1, -lead.y1, lead.x2, -lead.y2);
    }
    text(layers.text, t.tagX, -t.tagY, nd.tag,
        size: panel ? a(12) : a(9), color: col);
    if (nd.sub != null) {
      text(layers.text, t.tagX, -t.subY, nd.sub!, size: panel ? a(8) : a(7));
    }
  }

  // The overlap warning (same text as the PDF) at a fixed origin below the
  // drawing extent (DXF has no page). Consultant-draft round E — the
  // unplaced list is no longer printed (a typed design issue instead).
  var noteY = a(-40.0);
  final overlapNote = planOverlapWarning(ann.overlapCount,
      language: chromeStampLanguage(chrome));
  if (overlapNote != null) {
    text(layers.text, 0, noteY, overlapNote, size: a(10), color: 1);
    noteY -= a(16);
  }

  // Title block ABOVE the topmost note (screen y grows downward, so the
  // block sits at more-negative y). Round 27 (export-files-2-1) — the block
  // used to start a(60) above the top note and grow DOWN through every note
  // (REV over 'BELUM DITEMPATKAN:'); its height is now computed first and the
  // whole box ends a(24) above the top note's baseline (its a(10) text
  // rises a(10) above that, leaving a clear a(14) gap).
  final scaleText =
      world && plotN != null ? titleBlockScaleText(plotN, 'A3') : null;
  final rows = _dxfChromeRows(chrome, scaleOverride: scaleText);
  // Round P fix (2026-11-28) — the TITLE is word-wrapped to the 360-wide box
  // (Helvetica metrics at the em whose cap height is the written a(10)),
  // each extra line growing the block by a(14); a title that fits on one
  // line writes the bytes it always wrote (pre-check TB3 now reads the
  // `E-FRAME` block too).
  final titleText = chrome?.drawingTitle ??
      drawingSeriesTitle(DrawingSeries.electricalLayout,
          sheetName: sheetName, language: lang);
  final titleEm = a(10) / kHelveticaCapHeightEm;
  final titleWrap = wrapTitleLines(titleText, a(360) - a(16),
          maxSize: titleEm, minSize: titleEm)
      .lines;
  // A dash separator stays at the end of its line ('… LAYOUT -' /
  // 'LANTAI 1'), never leading the next one like a list item.
  for (var i = 1; i < titleWrap.length; i++) {
    if (titleWrap[i].startsWith('- ')) {
      titleWrap[i - 1] = '${titleWrap[i - 1]} -';
      titleWrap[i] = titleWrap[i].substring(2);
    }
  }
  final titleLines = titleWrap.length > 1 ? titleWrap : <String>[titleText];
  final titleExtra = (titleLines.length - 1) * a(14);
  final frameH =
      (rows.isEmpty ? a(96) : a(60.0 + rows.length * 18)) + titleExtra;
  final frameTop = noteY - a(24) - frameH;
  final pname = projectName.isNotEmpty
      ? projectName
      : DrawingStrings(lang).note(DwgText.untitledProject);
  box(layers.frame, 0, frameTop, a(360), frameH);
  // Drawing-review D6 — the PDF title block's PROJECT / TITLE cell labels.
  text(layers.frame, a(8), frameTop + a(10),
      titleBlockLabelText('PROJECT', lang),
      size: a(5));
  text(layers.frame, a(8), frameTop + a(32), titleBlockLabelText('TITLE', lang),
      size: a(5));
  text(layers.frame, a(8), frameTop + a(22), pname, size: a(16));
  // Consultant-draft round G — the PDF title block's own TITLE (the chrome's
  // register title), else the series title in the drawing language.
  for (var i = 0; i < titleLines.length; i++) {
    text(layers.frame, a(8), frameTop + a(44) + i * a(14), titleLines[i],
        size: a(10));
  }
  if (rows.isNotEmpty) {
    final rowH = a(18.0);
    final labelW = a(88.0);
    final bandTop = frameTop + a(56) + titleExtra;
    for (var i = 0; i < rows.length; i++) {
      final (l, v) = rows[i];
      final rowTop = bandTop + i * rowH;
      // A wrapped value's continuation line carries no label.
      if (l.isNotEmpty) {
        text(layers.frame, a(8), rowTop + a(13), l, size: a(7));
      }
      text(layers.frame, labelW + a(8), rowTop + a(13), v, size: a(10));
    }
  }
  // Consultant-draft round A — the revision table (the PDF's
  // [titleBlockRevisionRows] strings) ABOVE the title box (more-negative y),
  // at its width, one row per printed line.
  final revLines = dxfFrameRevisionLines(chrome);
  if (revLines.isNotEmpty) {
    final rowH = a(18.0);
    final w = a(360);
    final top = frameTop - a(12) - revLines.length * rowH;
    final xDate = w * kTitleBlockRevColW / kPdfTitleBlockWidth;
    final xDesc =
        w * (kTitleBlockRevColW + kTitleBlockRevDateColW) / kPdfTitleBlockWidth;
    box(layers.frame, 0, top, w, revLines.length * rowH);
    line(layers.frame, xDate, top, xDate, top + revLines.length * rowH);
    line(layers.frame, xDesc, top, xDesc, top + revLines.length * rowH);
    for (var i = 0; i < revLines.length; i++) {
      final (rev, date, desc) = revLines[i];
      final rowTop = top + i * rowH;
      final size = i == 0 ? a(7) : a(8);
      if (rev.isNotEmpty) {
        text(layers.frame, a(6), rowTop + a(13), rev, size: size);
      }
      if (date.isNotEmpty) {
        text(layers.frame, xDate + a(6), rowTop + a(13), date, size: size);
      }
      if (desc.trim().isNotEmpty) {
        text(layers.frame, xDesc + a(6), rowTop + a(13), desc, size: size);
      }
    }
  }

  // Drawing-review D6 — the device LEGENDA the PDF prints (Panel / Beban /
  // titik / Kabel), right of the title block, same symbols and strings.
  // Fix round F5 — the same rows the PDF lists (what the sheet draws).
  final legendRows = electricalPlanLegendRows(data);
  if (legendRows.isNotEmpty) {
    final lx = a(380.0);
    var ly = frameTop + a(14);
    text(layers.frame, lx, ly, DrawingStrings(lang).header(DwgText.legend),
        size: a(9));
    ly += a(3);
    for (final row in legendRows) {
      ly += a(13);
      final sym = row.symbol;
      if (sym == null) {
        line(layers.feeder, lx, ly - a(4), lx + a(12), ly - a(4));
      } else {
        final ds = electricalSymbol(sym);
        g(999, dxfLegendComment(ds));
        drawSymbol(layers.device, ds, lx + a(6), ly - a(4), a(12));
      }
      text(layers.frame, lx + a(18), ly, row.textIn(lang), size: a(8));
    }
  }
  // … and the SAME honest scale bar (a real-metre rung at the plotted 1 : N,
  // `0` / `X/2 m` / `X m`) — only on a real plotted scale, like the PDF.
  if (world && plotN != null && plotN > 0) {
    final m = planScaleBarMetres(1000 / plotN * 72 / 25.4);
    final barLen = m * 1000; // world millimetres
    final bx = a(380.0);
    final by = frameTop + a(80);
    final barH = a(4);
    line(layers.frame, bx, by, bx + barLen, by);
    line(layers.frame, bx, by - barH, bx + barLen, by - barH);
    for (var i = 0; i <= 4; i++) {
      final x = bx + barLen * i / 4;
      line(layers.frame, x, by, x, by - barH);
    }
    text(layers.frame, bx, by + a(12), '0', size: a(8));
    text(layers.frame, bx + barLen / 2, by + a(12), planScaleBarFigure(m / 2),
        size: a(8));
    text(layers.frame, bx + barLen, by + a(12), planScaleBarFigure(m),
        size: a(8));
  }

  // Consultant-draft round H — the north arrow the PDF draws (top-right,
  // beyond the drawn extent), so both formats of the sheet carry it.
  final drawNorth = chrome != null && !chrome.isEmpty && world && x0.isFinite;
  if (drawNorth) {
    b.write(dxfNorthArrowEntities(chrome,
        cx: x1 + a(56),
        cy: -y0 - a(40),
        r: a(16 * 4 * 25.4 / 72),
        textH: a(9 * 4 * 25.4 / 72 * kHelveticaCapHeightEm),
        // Its own layer (the plan DXF's), never the title-block frame.
        layer: kDxfLayerNorth));
  }

  g(0, 'ENDSEC');
  g(0, 'EOF');

  final classLayers = layers.classLayers();
  final tables = dxfTablesSection(layers: [
    for (final (name, aci) in classLayers) (name, aci, 'CONTINUOUS'),
    // Round D — the grey background layer, declared only when emitted.
    if (drawUnderlay) (kDxfLayerUnderlay, kDxfUnderlayAci, 'CONTINUOUS'),
    // Round H — the north arrow's layer, declared only when drawn.
    if (drawNorth) (kDxfLayerNorth, 7, 'CONTINUOUS'),
    // Round K-6 — the grid and room-name layers, only when drawn.
    if (ann.grid.isNotEmpty) (kDxfLayerGrid, 8, 'DASHDOT'),
    if (ann.rooms.isNotEmpty) (kDxfLayerRoomName, 7, 'CONTINUOUS'),
  ]);
  // drafting-5: a minimal HEADER declaring the R12 format.
  // Round 27 (export-files-2-4) — no R2000 $INSUNITS / R14 $MEASUREMENT in
  // an AC1009 file: the world-mm drawing states its plotted 1 : N on the
  // title block's SCALE row instead.
  // Round K-6 — with a grid drawn in world millimetres, $LTSCALE plots the
  // chain line at the PDF's paper dash (the plan DXF's rule).
  final header = '0\nSECTION\n2\nHEADER\n9\n\$ACADVER\n1\nAC1009\n'
      '${ann.grid.isNotEmpty && world ? '9\n\$LTSCALE\n40\n${dxfLtScaleFor(u).toStringAsFixed(4)}\n' : ''}'
      '0\nENDSEC\n';
  // Round D — the background layer's pen stated once (R12 has no group 370).
  // Consultant-draft round F — and every class layer's, as the PDF strokes
  // them: panels / loads (device) on the main pen, routes and riser stubs
  // (feeder) on the branch pen, leaders + tags (text) on the annotation pen,
  // the frame on the branch pen.
  double penOf(String name) {
    if (name == layers.device) return kLwMainMm;
    if (name == layers.text) return kLwAnnotationMm;
    return kLwBranchMm;
  }

  final weights = dxfLineweightCommentsOf([
    for (final (name, _) in classLayers) (name, penOf(name)),
    if (drawUnderlay) (kDxfLayerUnderlay, kLwBackgroundMm),
    if (drawNorth) (kDxfLayerNorth, kLwBranchMm),
    if (ann.grid.isNotEmpty) (kDxfLayerGrid, kLwBackgroundMm),
    if (ann.rooms.isNotEmpty) (kDxfLayerRoomName, kLwAnnotationMm),
  ]);
  final body = b.toString();
  return header +
      weights +
      tables +
      (drawUnderlay ? body.replaceFirst(underlaySlot, underlayEntities) : body);
}

List<(String, String)> _dxfChromeRows(DrawingChrome? chrome,
    {String? scaleOverride}) {
  if (chrome == null || chrome.isEmpty) return const [];
  final st = chrome.scaleText;
  // Consultant-draft round A — the shared title-block row model.
  return dxfFrameTitleRows(chrome,
      scaleText: scaleOverride ??
          (st != null && st.isNotEmpty ? st : titleBlockScaleText(null, 'A3')));
}

/// Consultant-draft round I — every device symbol the electrical layouts of
/// [project] draw (a placed panel, a placed non-feeder load by its kind): the
/// G-003 master legend's ELECTRICAL DEVICES rows.
Set<ElectricalSymbol> electricalLayoutSymbolsOf(ElectricalProject project) => {
      for (final p in project.panels) ...[
        if (p.layoutPos != null) ElectricalSymbol.panel,
        for (final c in p.circuits)
          if (c.feedsPanelId == null && c.loadPos != null)
            electricalSymbolOfLoad(c.loadKind),
      ],
    };
