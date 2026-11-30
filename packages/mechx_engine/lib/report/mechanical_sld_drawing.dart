/// Pure (Flutter-free) geometry for a PROFESSIONAL mechanical riser single-line
/// — the air-bersih / drainage / air riser diagram as drafter-grade vector
/// content, rendered identically by the PDF (`sld_pdf_export.dart`) and DXF
/// (`sld_dxf_export.dart`) exporters. The mechanical analogue of
/// `electrical_sld_drawing.dart`: it emits the same neutral [SldSheet]
/// primitives so both formats agree and the layout is unit-testable without any
/// output encoding.
///
/// Floors are stacked by their TRUE elevation (§10): floor 0 at the bottom, the
/// roof at the top. Each piped run/riser carries the industry
/// `SIZE-SERVICE-MATERIAL[-FUNCTION]` tag (e.g. `50-CW-PPR-GRAVITASI`) and every
/// riser its per-service tag (`CW-R1`); each floor's distributed fixtures fan
/// out as short stubs. The KETERANGAN device legend + a supply note ride the
/// sheet frame (stamped page-fixed by each renderer). Zero Flutter imports.
library;

import 'dart:math' as math;

import '../geometry/building.dart' show BuildingLevels;
import '../network/network.dart';
import '../network/run_chain.dart' show contractBendChains;
import '../sizing/fire_zones.dart' show kFireBreakTankLabel;
import '../sizing/network_sizing.dart' show EdgeSizing, sameBentPipeLegs;
import '../standards/pipe_products.dart' show PipeProduct;
import '../standards/sni.dart' show PlumbingFixture;
import '../units.dart' show Length;
import 'drawing_chrome.dart' show helveticaTextWidth;
import 'drawing_strings.dart';
import 'number_format.dart' show kAutoMark;
import 'plan_symbols.dart'
    show
        pipeKeyTableTitle,
        planComponentPrims,
        planFixturePrims,
        planFlexibleJointPrims,
        planLengthLabel,
        planSewerTerminusPrims;
import 'riser_tags.dart';
import 'sld_sheet.dart';
import 'symbol_library.dart'
    show SchematicSymbol, schematicSymbol, schematicSymbolKey, symbolSldPrims;

// ── Drawing geometry (y-down drawing units) ──────────────────────────────────
/// Round 14 (drafting-visual-4) — the PUMP-SET valve train, in flow order, as
/// (glyph token, printed abbrev): suction GV · STR · FJ, the pump, then the
/// discharge FJ · CV · GV. The FLEXIBLE JOINT sits right at each pump nozzle
/// (pump > FJ > CV > GV, mirroring the suction's STR > FJ > pump) — it exists
/// to isolate pump vibration, so the check valve and the isolating gate valve
/// sit beyond it. It used to read CV · GV · FJ, putting the vibration through
/// both valves; a foreman builds the train exactly as drawn. ONE source for
/// the exported riser detail AND the live canvas painter (golden rule 5).
const List<(String, String)> kPumpSetValveTrain = [
  ('GV', 'GV'),
  ('STR', 'STR'),
  ('FJ', 'FJ'),
  ('PUMP', ''),
  ('FJ', 'FJ'),
  ('CV', 'CV'),
  ('GV', 'GV'),
];

const double _gutterW = 132; // left gutter: floor name + FFL
const double _drawW = 840; // node placement band width
const double _sidePad = 48; // inset for node x within the band
const double _bandH = 150; // per-floor band height
const double _topPad = 24;
const double _nodeBox = 12; // schematic node marker half-extent
const double _symbolSize = 20; // equipment glyph box (matches the canvas)
const double _fanColW = 150; // per-floor fan-out column width (right gutter)

// ── B1 detail-callout / notes geometry (drawn only when supplied) ────────────
const double _calloutW = 170; // valve-assembly reference detail box width
const double _calloutH = 64; // valve-assembly reference detail box height
const double _calloutGlyph = 15; // glyph box inside a callout row
const double _plantW = 240; // pump-set plant detail box width (holds the train)
const double _roofBandH =
    40; // Round 21 — the ATAP datum band above the top storey
const double _roofLineInset =
    8; // the roof line sits this far above the top band
const double _kFanPitchSingle = 12; // Round 21 — branch fan pitch, one service
const double _kFanPitchCombined = 4; // … a sub-lane gap on a combined sheet
const double _plantH = 150; // pump-set plant detail box height (roof + train)
const double _notesW = 240; // KETERANGAN system-notes block width
const double _notesLineH = 11; // per-note line pitch

// ── Label-collision metrics (B5) ─────────────────────────────────────────────
// A single per-size character-advance used to size every label's collision box
// (width = chars x size x this). Pinned to the run-tag centring already used
// below (`length x 2.4` half-width at size 8 => 4.8/char = 0.6 x 8), so the
// default (uncollided) run tag stays centred exactly as before.
// VERIFY: a representative average glyph advance for the drawing font — a
// drafting collision metric, not a standard. Public so the collision unit test
// can size boxes with the SAME constant the builder uses.
const double kMechRiserLabelCharW = 0.6;
// A chosen label slot pulled more than this far (drawing units) from its default
// anchor gets a short leader line back to the element it tags.
const double _kLeaderThreshold = 14;

/// Drawing-review D5 (2026-11-13) — the LONGEST leader a riser tag may have,
/// in label heights (× the tag's size): 4 × 8 = 32 drawing units, about 9 mm
/// on an A3 plot. A tag whose every clear slot needs a longer leader — or a
/// leader crossing another leader / a pipe it does not name — is not placed
/// at all: the element gets a numbered KEY TAG and its text goes into the
/// sheet's KETERANGAN PIPA / PIPE KEY table. A drafting rule, not a standard.
const double kMechRiserMaxLeaderLabelHeights = 4.0;

/// Drawing-review D5 — the longest leader of a KEY TAG (its small numbered
/// circle needs far less room than the text it replaces, so it is tried
/// hugging the element first): 6 label heights, still a short local tie.
const double kMechRiserMaxKeyLeaderLabelHeights = 6.0;

/// Fix round 5 (2026-11-14) — the HARD cap on any riser key leader, in label
/// heights (anchor to circle edge), the key ROWS included: a key that finds
/// no clear slot within it is counted as an overprint, so the page
/// escalation (pitch / band, single-floor pages, column split, plant row /
/// page) gives the layout room instead of a leader stretched across the
/// sheet. Tighter than the plan's `kPlanKeyTagLeaderReachFactor` (12).
const double kMechRiserKeyLeaderCapLabelHeights = 10.0;

/// Drawing review R2 — which of the extras (plant detail, reference
/// callouts, system notes) a riser page draws: `auto` on the page carrying
/// the building's lowest floor, `none`, or `only` them (a continuation sheet).
enum MechRiserExtras { auto, none, only }

/// Drawing review R2 (2026-11-13) — the least horizontal pitch between two
/// distinct node columns of a riser band (drawing units; 60 ≈ 17 mm on an A3
/// plot, room for a branch tag beside its stub). The diagram is NTS, so the
/// columns are re-spaced over the band's free width ([riserColumnRespace])
/// before any tag is placed. A drafting rule, not a standard.
const double kMechRiserMinColumnPitch = 60;

/// Drawing review R2 — a MONOTONE re-spacing of a riser band's node columns:
/// breakpoints `(old x, new x)` over the distinct values of [xs] (within
/// [tol]) such that every gap between two neighbouring columns is at least
/// [minPitch] where the width [lo]..[hi] allows (else the pitches share it
/// evenly), and otherwise keeps the columns' own proportions — the empty
/// stretches give their width to the dense ones (one λ scales every original
/// gap: new gap = max(minPitch, λ × old gap), the ends included with no
/// minimum). Order is kept, coincident columns stay coincident, so a riser
/// stack keeps ONE column on every floor. Empty input ⇒ no breakpoints. Pure.
List<(double, double)> riserColumnRespace(Iterable<double> xs,
    {required double lo,
    required double hi,
    required double minPitch,
    Iterable<double>? taggedXs,
    Iterable<(double, ServiceType)>? riserXs,
    bool separateRisers = false,
    double tol = 0.5}) {
  final sorted = xs.toList()..sort();
  final v = <double>[];
  for (final x in sorted) {
    if (v.isEmpty || x - v.last > tol) v.add(x);
  }
  if (v.isEmpty) return const [];
  final t = hi - lo;
  if (v.length == 1 || !(t > 0)) return [for (final x in v) (x, x)];
  // Gaps: lead, inner…, trail (ends may shrink to zero).
  final g = <double>[
    math.max(0.0, v.first - lo),
    for (var i = 0; i + 1 < v.length; i++) v[i + 1] - v[i],
    math.max(0.0, hi - v.last),
  ];
  // A column carrying a tagged element (a fixture / equipment glyph) needs
  // the full pitch beside it; a bare junction column none (half when only
  // one side is tagged). No [taggedXs] ⇒ every column is tagged.
  final tagged = taggedXs?.toList();
  double share(double x) =>
      tagged == null || tagged.any((t) => (t - x).abs() <= tol) ? 1 : 0;
  // Fix round 6 (T3) — two neighbouring RISER columns of DIFFERENT services
  // (each carries a vertical riser line) keep at least half a pitch between
  // them, so an untagged sprinkler riser never prints on the hydrant riser.
  final risers = riserXs?.toList() ?? const <(double, ServiceType)>[];
  Set<ServiceType> riserSvc(double x) => {
        for (final r in risers)
          if ((r.$1 - x).abs() <= tol) r.$2,
      };
  final svcs = [for (final x in v) riserSvc(x)];
  // Round M fix (2026-11-28) — [separateRisers] (the schematic system
  // sheets): ANY two neighbouring riser columns keep that half pitch, the
  // same service included. Two untagged cold-water riser columns (a
  // transfer riser beside a booster down-feed) used to share a zero
  // minimum, and a crowded band squeezed them onto ONE x: two risers
  // overprinting as one line. False ⇒ the classic rule, byte-identical.
  bool apart(int i) =>
      svcs[i].isNotEmpty &&
      svcs[i + 1].isNotEmpty &&
      (separateRisers ||
          (!svcs[i].containsAll(svcs[i + 1]) &&
              !svcs[i + 1].containsAll(svcs[i])));
  final p = <double>[
    0,
    for (var i = 0; i + 1 < v.length; i++)
      math.max(minPitch * (share(v[i]) + share(v[i + 1])) / 2,
          apart(i) ? minPitch / 2 : 0.0),
    0,
  ];
  final sumP = p.fold<double>(0, (a, b) => a + b);
  late List<double> ng;
  if (sumP >= t) {
    ng = [for (final q in p) q * t / sumP];
  } else {
    double f(double lam) {
      var s = 0.0;
      for (var i = 0; i < g.length; i++) {
        s += math.max(p[i], lam * g[i]);
      }
      return s;
    }

    final sumG = g.fold<double>(0, (a, b) => a + b);
    var a = 0.0, b = sumG > 0 ? t / sumG * 2 + 1 : 1.0;
    for (var it = 0; it < 80; it++) {
      final m = (a + b) / 2;
      if (f(m) < t) {
        a = m;
      } else {
        b = m;
      }
    }
    ng = [for (var i = 0; i < g.length; i++) math.max(p[i], b * g[i])];
  }
  final out = <(double, double)>[];
  var x = lo + ng.first;
  for (var i = 0; i < v.length; i++) {
    out.add((v[i], x));
    x += ng[i + 1];
  }
  return out;
}

/// The re-spaced position of [x] under [bp] ([riserColumnRespace]):
/// piecewise-linear between breakpoints, shifted beyond the ends. Pure.
double riserRespaceAt(List<(double, double)> bp, double x) {
  if (bp.isEmpty) return x;
  if (x <= bp.first.$1) return x + (bp.first.$2 - bp.first.$1);
  if (x >= bp.last.$1) return x + (bp.last.$2 - bp.last.$1);
  for (var i = 0; i + 1 < bp.length; i++) {
    final (a0, a1) = bp[i];
    final (b0, b1) = bp[i + 1];
    if (x <= b0) {
      final f = b0 - a0 > 0 ? (x - a0) / (b0 - a0) : 0.0;
      return a1 + f * (b1 - a1);
    }
  }
  return x;
}

// When the ladder finds no CLEAR slot (two short branch tags share a midpoint),
// the placer escapes further out in these steps until it clears, then leaders
// back — so tags never fuse into one unreadable token (N3). VERIFY: a drafting
// declutter heuristic, not a standard.
const double _kEscapeStep = 12;
const int _kEscapeSteps = 6;

/// Round 15 — the sideways escape (drafting-visual-2-1): horizontal steps
/// past a stack channel when the vertical escape stays on ink.
const double _kSideEscapeStep = 24;
const int _kSideEscapeSteps = 8;

/// Round 15 — how much worse a box over reserved INK (or a leader) is than
/// the same area over another label: a pipe through a tag's text makes it
/// unreadable, two touching tags merely crowd.
const double _kInkWeight = 1000;

/// Round 29 (drawings-3-1) — a tag FUSED into another tag (their glyph bodies
/// overlap: more than the descender allowance vertically and more than a
/// hairline horizontally) is the worst outcome of all — neither pipe size can
/// be read — so it costs TWICE ink: a pipe through a tag (one size still
/// legible beside a line) is preferred over a tag through a tag. Two boxes
/// merely touching (descender into the next row's cap allowance) keep the
/// plain area cost.
const double _kFusedLabelWeight = 2 * _kInkWeight;

/// Round 32 (riser-drawings-4-5) — the secondary (leader-tier) cost, × size,
/// of a leader that properly CROSSES a reserved pipe strip. A drafting
/// legibility weight, not a standard.
const double _kLeaderCrossingWeight = _kInkWeight / 10;

/// Round 32 — every leader is charged [_kLeaderCrossingWeight] per pipe it
/// properly crosses; for a leader longer than this (drawing units) the charge
/// is HARD (the slot cannot end the search), for a shorter one SOFT (it only
/// orders slots that cannot clear — see [_LabelPlacer._leaderInkCost]).
const double _kLongLeader = 2 * _kLeaderThreshold;
const double _kFusedHairline = 1.0;
// Minimal x nudge per coincident node so two fixtures at the same world x don't
// stack their markers/labels.
const double _kSpreadStep = 18;
// X1: half-thickness of the occupied strip a drawn pipe leg reserves, so a tag
// is never printed THROUGH the run it names (the issued riser PDF showed
// "Ground tank · 5.0 m3" struck out by its own suction pipe). A drafting
// clearance, not a standard. // VERIFY
const double _kInkHalfThickness = 2;

/// Round 17 — descender depth of a label below its baseline, as a fraction
/// of its size (Helvetica descent ≈ 0.21 em, rounded up).
const double _kDescenderFraction = 0.25;

/// Round 16 — the solve's recorded flow direction per edge (edge id -> the
/// node its flow comes FROM, `EdgeSizing.flowFromId`), the input of the
/// flow-path FUNCTION suffix ([riserFunctionFor]). Edges the solve did not
/// orient are absent.
Map<String, String> flowFromBySizing(Map<String, EdgeSizing> sizing) => {
      for (final en in sizing.entries)
        // ignore: use_null_aware_elements
        if (en.value.flowFromId case final f?) en.key: f,
    };

/// Build the mechanical riser single-line as an [SldSheet] for [network].
///
/// [sizing] maps edgeId → its sized record (for the `SIZE-SERVICE-MATERIAL` tag;
/// an edge with no sizing falls back to a service-only tag, and its
/// `flowFromId` — when the solve confidently knows the direction — draws a
/// small flow chevron on the run). [building] supplies
/// the true floor elevations for the FFL gutter labels (degrades to `Level n`
/// when absent). [focus] filters to a single service (null ⇒ the combined view).
/// [downfeed] is the feed strategy (drives the GRAVITASI/BOOSTER/TRANSFER
/// function suffix). [projectName] + [tanksNote] feed the title-block supply
/// line.
///
/// B1 export-parity extras — every one OPTIONAL, defaulting empty/off so the
/// existing output is BYTE-IDENTICAL when the app supplies nothing:
///   • [equipmentDetailByNodeId] — a per-node capacity/duty suffix (e.g.
///     `237 m3` / `5.5 kW`, from [equipmentDetail]) appended to the node label
///     as `Roof tank · 237 m3`;
///   • [notes] — real project echoes rendered as a bordered KETERANGAN block
///     bottom-right (above where the renderers stamp the title block);
///   • [detailCallouts] — the H101 reference details on the clean-water focus:
///     DETAIL WATER METER (GV·WM·GV·U) — only when a waterMeter node exists —
///     and DETAIL PRV SET (GV·STR·PRV·GV) — only when a prv node exists (G7) —
///     bottom-centre, and the PUMP-SET plant detail (roof-tank glyph +
///     capacity, booster glyph + duty, GRAVITASI/TRANSFER/BOOSTER leg labels)
///     in a right margin column — the plant detail drawn ONLY when the network
///     actually carries the relevant plant nodes, its capacity/duty text only
///     when [equipmentDetailByNodeId] supplies it (absent data ⇒ omitted).
/// [hotWaterRecirc] (G2) is the app-supplied signal that the engine's hot-water
/// RECIRCULATION loop exists (the `hotWaterRecircProvider` result is non-null).
/// When true — and the network carries hot-water RISERS — each hot-water supply
/// riser gains a thinner DASHED return riser alongside it (the `HWR` return
/// leg), a down-chevron for the recirculation flow direction, and a recirc-pump
/// glyph at the loop base. Default false / no hot-water risers ⇒ nothing drawn
/// (byte-identical); the return leg is never fabricated without the signal.
/// Pure — no clock, no IO.
///
/// [nodeTags] (drafting-7) is the stable equipment-tag map
/// (`equipmentNodeTags`) the plan exporters + the equipment schedule key on;
/// a tagged node's label leads with its tag before the role word
/// (`P-08 Pump · 2.2 kW`). Empty (the default) ⇒ byte-identical.
///
/// [edgeLengths] (N6) is the SAME §10 length-per-edge map the plan export
/// consumes — a riser carries its true elevation delta, a run its calibrated
/// pixel length. When supplied, each pipe run/riser tag gains a ` - x.x m`
/// suffix so the riser sheet is a take-off / prefab source (an edge with no
/// entry, or the default EMPTY map, appends nothing ⇒ byte-identical).
SldSheet buildMechanicalRiserSld({
  required Network network,
  Map<String, EdgeSizing> sizing = const {},
  BuildingLevels? building,
  ServiceType? focus,
  bool downfeed = false,
  String supplyNote = '',
  Map<String, String> equipmentDetailByNodeId = const {},
  Map<String, Length> edgeLengths = const {},
  List<String> notes = const [],
  bool detailCallouts = false,
  bool hotWaterRecirc = false,
  Map<String, String> nodeTags = const {},
  Set<String> transferPumpNodeIds = const {},
  ({int lo, int hi})? floorRange,
  MechRiserExtras extras = MechRiserExtras.auto,
  int? columnPart,
  MechRiserPlant plant = MechRiserPlant.auto,
  Set<String> fireBreakTankIds = const {},
  DrawingLanguage language = kDefaultDrawingLanguage,
  Set<ServiceType>? services,
  MechRiserStyle style = MechRiserStyle.classic,
}) {
  assert(services == null || focus == null,
      'a system sheet (services) is never also a one-service focus');
  // Round L-6 — the riser is a SCHEMATIC: a bent pipe (a bend chain) is one
  // pipe with one tag and its developed length, never a row of junction
  // squares at its plan bends. The network is contracted once here
  // ([contractBendChains]); the surviving edge carries the chain's summed
  // length and the head leg's sizing with its flow direction re-ended on
  // the chain. A bend-free network is untouched (byte-identical).
  // Legs that differ in sized bore are different pipes on paper.
  // Round L fix — the ONE same-pipe test the plan uses too
  // ([sameBentPipeLegs]).
  final contracted = contractBendChains(network,
      samePipe: (l, h) => sameBentPipeLegs(l, h, sizing[l.id], sizing[h.id]));
  if (contracted.legsByEdge.isNotEmpty) {
    network = contracted.network;
    final legIds = {
      for (final l in contracted.legsByEdge.values) ...l,
    };
    sizing = {
      for (final en in sizing.entries)
        if (contracted.legsByEdge.containsKey(en.key))
          en.key: en.value.flowFromId == null
              ? en.value
              : en.value.withFlowFrom(
                  contracted.endOfBend[en.value.flowFromId] ??
                      en.value.flowFromId)
        else if (!legIds.contains(en.key))
          en.key: en.value,
    };
    edgeLengths = {
      for (final en in edgeLengths.entries)
        if (!legIds.contains(en.key)) en.key: en.value,
      for (final en in contracted.legsByEdge.entries)
        if (en.value.every(edgeLengths.containsKey))
          en.key: Length(
              en.value.fold(0.0, (sum, id) => sum + edgeLengths[id]!.meters)),
    };
  }
  // Consultant-draft round M — a SYSTEM sheet is the same builder on the
  // system's sub-network ([riserSystemNetwork]): filtered ONCE, here, after
  // the bend contraction (a node that is a bend only once the other systems'
  // pipes are gone must not merge two pipes the combined sheet tags apart).
  // An already-filtered network comes back as the same instance.
  if (services != null) network = riserSystemNetwork(network, services);
  // Drawing review S2 — a LONE floor page whose key circles still overprint
  // gets a taller band (1.5x, then 2x): the page is width-bound, so the
  // extra height costs no label size, and the key rows / hugging slots get
  // free room under the stacked lanes. The fewest overprints win (ties keep
  // the standard band, so every other page is byte-identical).
  // Drawing review S3 — then a wider fan-out / service-lane / column PITCH
  // (x1.25 .. x3, each with the band steps): the first step that clears
  // wins ([riserPitchEscalation]).
  SldSheet at(double h, double p, {bool plantRow = false}) {
    SldSheet build(Set<String> classicIds) => _buildMechanicalRiserSld(
          network: network,
          sizing: sizing,
          building: building,
          focus: focus,
          downfeed: downfeed,
          supplyNote: supplyNote,
          equipmentDetailByNodeId: equipmentDetailByNodeId,
          edgeLengths: edgeLengths,
          notes: notes,
          detailCallouts: detailCallouts,
          hotWaterRecirc: hotWaterRecirc,
          nodeTags: nodeTags,
          transferPumpNodeIds: transferPumpNodeIds,
          fireBreakTankIds: fireBreakTankIds,
          floorRange: floorRange,
          extras: extras,
          columnPart: columnPart,
          bandH: h,
          pitchScale: p,
          plantRow: plantRow,
          plantSplit: plant == MechRiserPlant.split,
          language: language,
          services: services,
          style: style,
          classicIdEdges: classicIds,
        );
    final first = build(const {});
    // Consultant-draft round M (S3) — a run whose bubble found no slot is
    // re-drawn with its id among the tags (the classic way), not last.
    final failed = _riserIdFallbacks[first];
    return failed == null ? first : build(failed);
  }

  final lone = floorRange != null && floorRange.lo == floorRange.hi;
  // Drawing backlog L-2 (2026-11-13) — a SHORT multi-floor page (at most
  // [kMechRiserEscalationMaxFloors] storeys, the whole riser of a low-rise
  // building included) whose keys still overprint gets the same S2/S3
  // escalation: the office's whole-building riser with its two return
  // grilles left one `WC` key whose every clear key-row slot needed a leader
  // across another tag. A clear page is built once (byte-identical); a tall
  // page keeps the page-split rules (`paginatedRiserSheets`) instead, where
  // a 30-storey re-draw per step would cost more than the split.
  // Round M fix — a schematic system sheet counts the floors it draws.
  final span = style == MechRiserStyle.schematic && services != null
      ? riserSheetFloorSpan(network, building)
      : null;
  final floors = floorRange == null
      ? (span != null
          ? span.hi - span.lo + 1
          : (building?.levelCount ?? 1 << 30))
      : floorRange.hi - floorRange.lo + 1;
  if (plant == MechRiserPlant.row) {
    return riserPitchEscalation(
        build: (h, p) => at(h, p, plantRow: true), bandH: _bandH);
  }
  final best = riserPitchEscalation(
    build: at,
    bandH: _bandH,
    enabled: lone || floors <= kMechRiserEscalationMaxFloors,
  );
  // Drawing backlog I-2 (2026-11-13) — a lone plant-level floor page whose
  // PLANT items (tanks, pumps, booster, PRV, water meter) or the trunk pipes
  // between them still print as keys re-draws its plant group in its own row
  // under the fixture band ([riserPlantGroup], [riserPlantRows]), at a pitch
  // that fits each plant tag beside its symbol. Kept only when it keys fewer
  // plant items, overprints no more and stays width-bound (so it costs no
  // label size); a page that already tags every plant item directly is
  // returned as built (byte-identical).
  if (!lone ||
      columnPart != null ||
      plant != MechRiserPlant.auto ||
      best.plantKeyCount == 0) {
    return best;
  }
  final row = riserPitchEscalation(
    build: (h, p) => at(h, p, plantRow: true),
    bandH: _bandH,
  );
  return riserPlantRowWins(best: best, row: row) ? row : best;
}

/// Consultant-draft round M — the riser's drafting style. [classic] is the
/// combined riser as drawn since round 21 (byte-identical); [schematic] is
/// the issued per-system schematic: floor lines across the sheet with the
/// level name and FFL on BOTH sides and a level datum (stage M-3).
enum MechRiserStyle { classic, schematic }

/// Round M fix (2026-11-28) — the floors a schematic SYSTEM sheet draws:
/// the lowest .. highest floor holding a node of [systemNetwork] (the
/// system's sub-network, [riserSystemNetwork]), clamped to [building]'s
/// levels. The builder and every paginator ([paginatedRiserSheets]
/// `firstLevel` / `levelCount`) read this ONE span. Null when the network
/// has no node. Pure.
({int lo, int hi})? riserSheetFloorSpan(
    Network systemNetwork, BuildingLevels? building) {
  if (systemNetwork.nodes.isEmpty) return null;
  var lo = systemNetwork.nodes.first.floorIndex, hi = lo;
  for (final n in systemNetwork.nodes) {
    lo = math.min(lo, n.floorIndex);
    hi = math.max(hi, n.floorIndex);
  }
  if (building != null && building.levelCount > 0) {
    lo = lo.clamp(0, building.levelCount - 1);
    hi = hi.clamp(lo, building.levelCount - 1);
  }
  return (lo: lo, hi: hi);
}

/// Consultant-draft round M (S3) — the riser edges of a schematic page whose
/// run found no bubble slot (their id printed last, as a fallback); the
/// public builder re-draws such a page with those ids placed the classic
/// way, among the tags.
final Expando<Set<String>> _riserIdFallbacks = Expando<Set<String>>();

/// Drawing backlog I-2 — how a lone floor page draws its plant group:
/// [auto] in its own row when that keys fewer plant items at no size cost
/// ([riserPlantRowWins]); [row] always in its own row; [split] as the two
/// parts of a plant split (with `columnPart`: 1 = the floor without its
/// plant group, 2 = the `<floor> - PLANT` page); [none] as laid out.
enum MechRiserPlant { auto, row, split, none }

/// Drawing backlog I-2 — whether the plant-row re-draw [row] replaces the
/// standard lone-floor page [best]: strictly fewer plant keys, no more
/// overprints, and a drawing still width-bound on the A3 area (its height /
/// width within [kMechRiserKeyBandMaxAspect], or no taller in proportion
/// than [best]) so the extra row costs no label size. Pure.
bool riserPlantRowWins({required SldSheet best, required SldSheet row}) {
  double aspect(SldSheet s) {
    final w = s.maxX - s.minX;
    return w <= 0 ? double.infinity : (s.maxY - s.minY) / w;
  }

  return row.plantKeyCount < best.plantKeyCount &&
      row.overlapCount <= best.overlapCount &&
      aspect(row) <= math.max(aspect(best), kMechRiserKeyBandMaxAspect) + 1e-9;
}

/// Drawing backlog I-2 — the components a riser page treats as PLANT: the
/// water / fire sources and movers and the metering / pressure-reducing
/// sets between them.
const Set<NodeComponent> kRiserPlantComponents = {
  NodeComponent.pump,
  NodeComponent.groundTank,
  NodeComponent.roofTank,
  NodeComponent.boosterSet,
  NodeComponent.prv,
  NodeComponent.waterMeter,
};

/// Drawing backlog I-2 — the PLANT GROUP of one floor page: every page node
/// carrying a [kRiserPlantComponents] component (a roof tank parked on the
/// roof line excepted by the caller), plus any non-fixture node that is not
/// a riser end and sits BETWEEN two members (at least two of its run
/// neighbours in the group — a gate valve between two pumps), to a fixed
/// point. A run with both ends in the group is a plant TRUNK. Order-
/// independent (set semantics; the fixed point never reads list order).
/// Pure.
Set<String> riserPlantGroup(Network network, List<NetNode> pageNodes,
    {ServiceType? focus}) {
  final byId = {for (final n in pageNodes) n.id: n};
  final riserEnds = <String>{
    for (final e in network.edges)
      if (e.kind == EdgeKind.riser) ...[e.fromId, e.toId],
  };
  final group = <String>{
    for (final n in pageNodes)
      if (kRiserPlantComponents.contains(n.component)) n.id,
  };
  if (group.isEmpty) return group;
  final nbrs = <String, Set<String>>{};
  for (final e in network.edges) {
    if (e.kind != EdgeKind.run) continue;
    if (focus != null && e.service != focus) continue;
    if (!byId.containsKey(e.fromId) || !byId.containsKey(e.toId)) continue;
    (nbrs[e.fromId] ??= <String>{}).add(e.toId);
    (nbrs[e.toId] ??= <String>{}).add(e.fromId);
  }
  var grew = true;
  while (grew) {
    grew = false;
    for (final n in pageNodes) {
      if (group.contains(n.id) ||
          n.role == NodeRole.fixture ||
          riserEnds.contains(n.id)) {
        continue;
      }
      final inGroup = (nbrs[n.id] ?? const <String>{}).where(group.contains);
      if (inGroup.length >= 2) {
        group.add(n.id);
        grew = true;
      }
    }
  }
  return group;
}

/// Drawing backlog I-2 — the plant row's left-to-right order: trunk-connected
/// members adjacent (a walk from the leftmost member of each trunk component,
/// neighbours by layout x then id), components by their leftmost member.
/// [normX] is the shared layout x ([riserLayoutPositions]). Order-
/// independent. Pure.
List<String> riserPlantOrder(
    Network network, Set<String> group, Map<String, double> normX,
    {ServiceType? focus}) {
  int cmp(String a, String b) {
    final d = (normX[a] ?? 0.5).compareTo(normX[b] ?? 0.5);
    return d != 0 ? d : a.compareTo(b);
  }

  final nbrs = <String, Set<String>>{};
  for (final e in network.edges) {
    if (e.kind != EdgeKind.run) continue;
    if (focus != null && e.service != focus) continue;
    if (!group.contains(e.fromId) || !group.contains(e.toId)) continue;
    (nbrs[e.fromId] ??= <String>{}).add(e.toId);
    (nbrs[e.toId] ??= <String>{}).add(e.fromId);
  }
  final out = <String>[];
  final seen = <String>{};
  final sorted = group.toList()..sort(cmp);
  for (final first in sorted) {
    if (seen.contains(first)) continue;
    // Round L fix (2026-11-28) — the walk starts at an END of the trunk
    // component (its leftmost member with at most one trunk neighbour), so
    // a chain meter - tank - pump is laid out in pipe order: starting in
    // the middle (the tank, when all three share a plan x) drew the meter
    // feed back through the pump. A component with no end (a loop) or whose
    // leftmost member is an end starts where it always did.
    final comp = <String>{};
    final q = [first];
    while (q.isNotEmpty) {
      final id = q.removeLast();
      if (comp.add(id)) q.addAll(nbrs[id] ?? const <String>{});
    }
    final start = sorted.firstWhere(
        (id) => comp.contains(id) && (nbrs[id]?.length ?? 0) <= 1,
        orElse: () => first);
    // Depth-first walk, neighbours in layout order.
    final stack = [start];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      if (!seen.add(id)) continue;
      out.add(id);
      final next = (nbrs[id] ?? const <String>{})
          .where((m) => !seen.contains(m))
          .toList()
        ..sort(cmp);
      stack.addAll(next.reversed);
    }
  }
  return out;
}

/// Drawing backlog I-2 — pack the plant row: [order] laid left to right from
/// [lo], each member taking [widthOf] (its symbol + its tag beside it + a
/// gap), wrapping to a further row below when the next would pass [hi]. Each
/// member's x is its SYMBOL centre, in the middle of its slot (its tag is
/// centred under it, a trunk tag over the pipe beside it). Pure.
///
/// Round L fix (2026-11-28) — [componentOf] (a member's trunk component):
/// a component that fits a whole row is never broken across two rows (its
/// trunk would run between the rows through other symbols); it wraps to
/// the next row as one when it would pass [hi].
List<List<({String id, double x})>> riserPlantRows(
    List<String> order, double Function(String id) widthOf,
    {required double lo,
    required double hi,
    Object? Function(String id)? componentOf}) {
  final rows = <List<({String id, double x})>>[[]];
  var x = lo;
  for (var i = 0; i < order.length; i++) {
    final id = order[i];
    final w = widthOf(id);
    var wrap = rows.last.isNotEmpty && x + w > hi;
    if (!wrap &&
        componentOf != null &&
        rows.last.isNotEmpty &&
        (i == 0 || componentOf(order[i - 1]) != componentOf(id))) {
      // The start of a component: its whole width.
      var cw = 0.0;
      for (var j = i;
          j < order.length && componentOf(order[j]) == componentOf(id);
          j++) {
        cw += widthOf(order[j]);
      }
      wrap = x + cw > hi && lo + cw <= hi;
    }
    if (wrap) {
      rows.add([]);
      x = lo;
    }
    rows.last.add((id: id, x: x + w / 2));
    x += w;
  }
  return rows.where((r) => r.isNotEmpty).toList();
}

/// Round L fix — the trunk component of each plant-group member (the least
/// member id of its run-connected component inside [group]). Pure.
Map<String, String> riserPlantComponents(Network network, Set<String> group,
    {ServiceType? focus}) {
  final nbrs = <String, Set<String>>{};
  for (final e in network.edges) {
    if (e.kind != EdgeKind.run) continue;
    if (focus != null && e.service != focus) continue;
    if (!group.contains(e.fromId) || !group.contains(e.toId)) continue;
    (nbrs[e.fromId] ??= <String>{}).add(e.toId);
    (nbrs[e.toId] ??= <String>{}).add(e.fromId);
  }
  final out = <String, String>{};
  for (final first in group.toList()..sort()) {
    if (out.containsKey(first)) continue;
    final q = [first];
    while (q.isNotEmpty) {
      final id = q.removeLast();
      if (out.containsKey(id)) continue;
      out[id] = first;
      q.addAll(nbrs[id] ?? const <String>{});
    }
  }
  return out;
}

/// Drawing backlog I-2 — the plant row's per-row pitch and its margin above
/// the first / below the last row (drawing units).
const double kRiserPlantRowPitch = 44;

/// Drawing backlog I-2 — the fixture band kept above the plant row on a
/// '<floor> - PLANT' page (it holds only the continuation marks).
const double kRiserPlantPageFixtureBandH = 60;
const double kRiserPlantRowPad = 18;

/// Drawing backlog L-2 — the most storeys a multi-floor riser page may span
/// and still take the S2/S3 band / pitch escalation (a taller page splits).
const int kMechRiserEscalationMaxFloors = 4;

/// Drawing review S2/S3 — the band heights ([kMechRiserBandSteps], × the
/// standard band) and fan-out / lane / column PITCH scales
/// ([kMechRiserPitchSteps]) a lone-floor riser page whose key circles still
/// overprint is re-drawn at. The diagram is NTS, so both are free.
const List<double> kMechRiserBandSteps = [1.0, 1.5, 2.0];
const List<double> kMechRiserPitchSteps = [1.0, 1.25, 1.5, 2.0, 2.5, 3.0];

/// Drawing review S2/S3 — the escalation [buildMechanicalRiserSld] runs on a
/// lone-floor page: `build(bandH, 1.0)` as drawn when it already clears (or
/// [enabled] is false — byte-identical), else each pitch step in order
/// ([kMechRiserPitchSteps], the branch fan-out pitch, the service-lane pitch
/// and the least column pitch scaled together) × each band step, keeping the
/// FIRST sheet that reaches zero overprints, else the one with the strictly
/// fewest (ties keep the earlier, plainer step). Pure.
SldSheet riserPitchEscalation({
  required SldSheet Function(double bandH, double pitchScale) build,
  required double bandH,
  bool enabled = true,
}) {
  var best = build(bandH, 1.0);
  if (!enabled) return best;
  var bestK = 1.0, bestP = 1.0;
  if (best.overlapCount > 0) {
    search:
    for (final p in kMechRiserPitchSteps) {
      for (final k in kMechRiserBandSteps) {
        if (p == 1.0 && k == 1.0) continue;
        final s = build(bandH * k, p);
        if (s.overlapCount < best.overlapCount) {
          best = s;
          bestK = k;
          bestP = p;
        }
        if (best.overlapCount == 0) break search;
      }
    }
  }
  return riserKeyBandEscalation(
      build: build, bandH: bandH, best: best, bandStep: bestK, pitch: bestP);
}

/// Fix round 6 (T1) — the service-lane pitch of a riser page at escalation
/// [pitchScale] whose FIXTURE band is [fixtureBandH] tall: the scaled pitch,
/// capped so the outermost lane ([kRiserServiceLaneMax]) keeps its symbol
/// inside the band (a node is never drawn in the floor band above or below
/// its own). Pure.
double riserLanePitch(double pitchScale, double fixtureBandH,
        {double? maxLane}) =>
    math.min(
        kRiserLanePitch * pitchScale,
        (fixtureBandH / 2 - _symbolSize / 2) /
            math.max(1.0, maxLane ?? kRiserServiceLaneMax));

/// Fix round 6 (T1) — the outermost service lane the riser of [net] DRAWS
/// (every edge's [riserServiceLane], and a pipe-less AC unit's lane), the
/// |lane| [riserLanePitch] keeps inside the band. Pure.
///
/// Consultant-draft round M — [laneOf] / [acLane] are a system sheet's own
/// lane table (null ⇒ the combined sheet's, byte-identical).
double riserLaneMaxOf(Network net,
    {ServiceType? focus,
    double Function(ServiceType)? laneOf,
    double? acLane}) {
  var m = 0.0;
  if (focus != null) return 0.0;
  final lane = laneOf ?? riserServiceLane;
  for (final e in net.edges) {
    m = math.max(m, lane(e.service).abs());
  }
  for (final v
      in riserServiceLanes(net, laneOf: laneOf, acLane: acLane).values) {
    m = math.max(m, v.abs());
  }
  return m;
}

/// The riser's equipment glyph box (drawing units).
const double kRiserSymbolSize = _symbolSize;

/// Drawing backlog C-4 — the taller lone-floor bands tried to tag a crowded
/// plant level DIRECTLY: the band height is free on a width-bound page, so the
/// extra rows give the placer clear slots before it falls back to a numbered
/// key. Steps beyond [kMechRiserBandSteps].
const List<double> kMechRiserKeyBandSteps = [1.5, 2.0, 2.5, 3.0];

/// Largest drawing height / width a taller band may reach: the page stays
/// WIDTH-bound on the A3 drawing area (under its ~0.59 ratio, with room for
/// the title strip), so the band costs no label size.
const double kMechRiserKeyBandMaxAspect = 0.5;

/// Drawing backlog C-4 — from the escalation's [best] (band step [bandStep],
/// pitch [pitch]) a page that still prints KEY circles is re-drawn at each
/// taller band ([kMechRiserKeyBandSteps]) at the same pitch; the first sheet
/// with no more overprints, strictly fewer keys and a width-bound aspect wins
/// a step, and the search keeps the fewest keys. No key ⇒ [best]. Pure.
SldSheet riserKeyBandEscalation({
  required SldSheet Function(double bandH, double pitchScale) build,
  required double bandH,
  required SldSheet best,
  double bandStep = 1.0,
  double pitch = 1.0,
}) {
  var out = best;
  for (final k in kMechRiserKeyBandSteps) {
    if (out.keyCount == 0) break;
    if (k <= bandStep) continue;
    final s = build(bandH * k, pitch);
    final w = s.maxX - s.minX, h = s.maxY - s.minY;
    if (w <= 0 || h / w > kMechRiserKeyBandMaxAspect) break;
    if (s.overlapCount <= out.overlapCount && s.keyCount < out.keyCount) {
      out = s;
    }
  }
  return out;
}

/// Drawing review S4 — the FIXTURE COLUMNS of one floor page moved to part 2
/// of a two-part column split, or null when the floor has fewer than two
/// fixture groups. A group is a connected set of fixtures joined through
/// their plain branch headers (a run neighbour with no component, no riser
/// and no plant role — a unit tee `K`); a header rides with its group, so a
/// fixture's cold-water and drainage runs never part. Risers, stacks, plant
/// and the floor main stay on part 1. Groups are ordered by mean layout x
/// ([riserLayoutPositions], then the least id) and cut where the two parts'
/// fixture counts balance best (ties: the earlier cut); everything after the
/// cut moves. Order-independent. Pure.
Set<String>? riserColumnSplit(Network network, List<NetNode> pageNodes,
    {ServiceType? focus}) {
  final byId = {for (final n in pageNodes) n.id: n};
  final riserEnds = <String>{
    for (final e in network.edges)
      if (e.kind == EdgeKind.riser) ...[e.fromId, e.toId],
  };
  bool header(NetNode n) =>
      n.role == NodeRole.main &&
      n.component == null &&
      !riserEnds.contains(n.id);
  final parent = <String, String>{};
  String find(String x) {
    var r = x;
    while (parent[r] != r) {
      r = parent[r]!;
    }
    return r;
  }

  void union(String a, String b) {
    final ra = find(a), rb = find(b);
    if (ra == rb) return;
    // The lesser id roots — the grouping never reads list order.
    if (ra.compareTo(rb) < 0) {
      parent[rb] = ra;
    } else {
      parent[ra] = rb;
    }
  }

  for (final n in pageNodes) {
    if (n.role == NodeRole.fixture && n.component == null) parent[n.id] = n.id;
  }
  if (parent.length < 2) return null;
  for (final e in network.edges) {
    if (focus != null && e.service != focus) continue;
    if (e.kind != EdgeKind.run) continue;
    final a = byId[e.fromId], b = byId[e.toId];
    if (a == null || b == null) continue;
    for (final (f, h) in [(a, b), (b, a)]) {
      if (parent.containsKey(f.id) && f.role == NodeRole.fixture && header(h)) {
        parent.putIfAbsent(h.id, () => h.id);
        union(f.id, h.id);
      }
    }
  }
  final groups = <String, List<String>>{};
  for (final id in parent.keys) {
    (groups[find(id)] ??= <String>[]).add(id);
  }
  if (groups.length < 2) return null;
  final normX = riserLayoutPositions(network, focus: focus);
  int fixtures(List<String> g) =>
      g.where((id) => byId[id]!.role == NodeRole.fixture).length;
  double meanX(List<String> g) =>
      g.map((id) => normX[id] ?? 0.5).reduce((a, b) => a + b) / g.length;
  final ordered = groups.entries.toList()
    ..sort((x, y) {
      final d = meanX(x.value).compareTo(meanX(y.value));
      return d != 0 ? d : x.key.compareTo(y.key);
    });
  final total = ordered.fold<int>(0, (a, g) => a + fixtures(g.value));
  var bestK = 1;
  var bestD = 1 << 30;
  var run = 0;
  for (var k = 1; k < ordered.length; k++) {
    run += fixtures(ordered[k - 1].value);
    final d = (total - 2 * run).abs();
    if (d < bestD) {
      bestD = d;
      bestK = k;
    }
  }
  return {
    for (final g in ordered.skip(bestK)) ...g.value,
  };
}

SldSheet _buildMechanicalRiserSld({
  required Network network,
  Map<String, EdgeSizing> sizing = const {},
  BuildingLevels? building,
  ServiceType? focus,
  bool downfeed = false,
  String supplyNote = '',
  Map<String, String> equipmentDetailByNodeId = const {},
  Map<String, Length> edgeLengths = const {},
  List<String> notes = const [],
  bool detailCallouts = false,
  bool hotWaterRecirc = false,
  Map<String, String> nodeTags = const {},
  Set<String> transferPumpNodeIds = const {},
  Set<String> fireBreakTankIds = const {},
  ({int lo, int hi})? floorRange,
  MechRiserExtras extras = MechRiserExtras.auto,
  int? columnPart,
  required double bandH,
  double pitchScale = 1.0,
  bool plantRow = false,
  bool plantSplit = false,
  DrawingLanguage language = kDefaultDrawingLanguage,
  Set<ServiceType>? services,
  MechRiserStyle style = MechRiserStyle.classic,
  Set<String> classicIdEdges = const {},
}) {
  final strings = DrawingStrings(language);
  final schematic = style == MechRiserStyle.schematic;
  final lateFallbackEdges = <String>{};
  // Consultant-draft round M — a system sheet ([services]; the network is
  // already the system's sub-network) lanes its services on the system's own
  // table; an ad-hoc service set keeps the combined lanes.
  final system = services == null ? null : riserSystemOfServices(services);
  final double Function(ServiceType)? laneOf =
      system == null ? null : (s) => riserSystemLane(system, s);
  final double? acLane = system == null ? null : kRiserSystemAcLane;
  final prims = <SldPrim>[];
  // Round M fix (2026-11-28) — on a schematic sheet a duct tag carries its
  // service code (`Ø500-SA`), as a pipe tag does, so the legend keys it.
  String pipeTag(EdgeSizing? s, NetEdge e,
          {RiserFunction? function, Length? length}) =>
      _pipeTag(s, e, function: function, length: length, airCode: schematic);
  var lanePitch = kRiserLanePitch * pitchScale;
  // Round 16 — the solve's flow direction drives the FUNCTION suffix.
  final flowFromByEdge = flowFromBySizing(sizing);

  // Round 34 (fire-hvac-drawings-riser-terminals-unreadable) — a floor
  // carrying more than [kRiserTerminalCollapseMin] sprinkler heads / air
  // terminals of one service draws only its floor TAKE-OFF on the riser; the
  // terminals are counted in the per-floor BRANCHES fan-out (from the FULL
  // network) instead of drawn and labelled one by one (each head used to be
  // stated twice, on one collapsed band line, with leaders across floors).
  final fullNetwork = network;
  final Set<String>? fullVisible = _focusedNodeIds(fullNetwork, focus);
  network = collapseRiserTerminals(network);

  // Visible node ids under the focus filter (endpoints of focused-service edges).
  final Set<String>? visible = _focusedNodeIds(network, focus);
  bool nodeVisible(NetNode n) => visible == null || visible.contains(n.id);

  // Round 21 (riser-drafting-2-2) — a PAGE of a paginated riser draws only
  // the floors in [floorRange]; a riser crossing the page edge ends in a
  // 'LANJUT KE <floor>' match stub (below).
  bool onPage(NetNode n) =>
      floorRange == null ||
      (n.floorIndex >= floorRange.lo && n.floorIndex <= floorRange.hi);
  final allVisible = network.nodes.where(nodeVisible).toList(growable: false);
  final pageNodes = allVisible.where(onPage).toList(growable: false);
  // Drawing review S4 — a lone-floor page split by FIXTURE COLUMNS: part 2
  // draws the moved fixture groups, part 1 everything else ([columnPart]
  // null / no split ⇒ the whole page, byte-identical).
  final Set<String>? split =
      columnPart == null || floorRange == null || floorRange.lo != floorRange.hi
          ? null
          : plantSplit
              // Drawing backlog I-2 — the plant group on its own page.
              ? (() {
                  final g = riserPlantGroup(network, pageNodes, focus: focus);
                  return g.isEmpty || g.length == pageNodes.length ? null : g;
                })()
              : riserColumnSplit(network, pageNodes, focus: focus);
  final nodes = split == null
      ? pageNodes
      : [
          for (final n in pageNodes)
            if (split.contains(n.id) == (columnPart == 2)) n,
        ];
  final onPart = {for (final n in nodes) n.id};
  // The runs crossing the cut (one end on each part).
  final crossing = <String>{
    if (split != null)
      for (final e in network.edges)
        if ((focus == null || e.service == focus) &&
            e.kind == EdgeKind.run &&
            pageNodes.any((n) => n.id == e.fromId) &&
            pageNodes.any((n) => n.id == e.toId) &&
            split.contains(e.fromId) != split.contains(e.toId))
          e.id,
  };
  if (allVisible.isEmpty) {
    return SldSheet(
      prims: const [],
      minX: 0,
      minY: 0,
      maxX: _gutterW + _drawW,
      maxY: _topPad + bandH,
      legend: _fittingLegend(network, focus, const [], language),
      supplyNote: supplyNote,
    );
  }

  // Floor range: every building level when known, else the node floor span.
  final floorsPresent = allVisible.map((n) => n.floorIndex).toSet();
  final int fullLo;
  final int fullHi;
  // Round M fix (2026-11-28) — a schematic SYSTEM sheet draws only the
  // floors its system occupies ([riserSheetFloorSpan]): an HVAC system on
  // one storey of a 40-storey tower no longer issues pages of bare floor
  // lines. The classic sheet keeps every building level.
  final sysSpan = schematic && services != null
      ? riserSheetFloorSpan(fullNetwork, building)
      : null;
  if (sysSpan != null) {
    fullLo = sysSpan.lo;
    fullHi = sysSpan.hi;
  } else if (building != null && building.levelCount > 0) {
    fullLo = 0;
    fullHi = building.levelCount - 1;
  } else {
    fullLo = floorsPresent.reduce(math.min);
    fullHi = floorsPresent.reduce(math.max);
  }
  final loFloor = floorRange == null ? fullLo : math.max(fullLo, floorRange.lo);
  final hiFloor = floorRange == null ? fullHi : math.min(fullHi, floorRange.hi);
  // The building's real top storey (the VTR / roof gating never reads a
  // page's own top floor).
  final topFloor = building != null && building.levelCount > 0
      ? building.levelCount - 1
      : fullHi;
  final bandCount = (hiFloor - loFloor + 1).clamp(1, 999);
  // Round 21 (riser-drafting-2-7) — an ATAP (roof) datum band above the top
  // storey whenever this sheet shows it and the building is known: roof
  // tanks / roof drains park on the roof line, never inside the top floor.
  final roofBand = building != null &&
      building.levelCount > 0 &&
      hiFloor == building.levelCount - 1;
  final roofH = roofBand ? _roofBandH : 0.0;
  // The extras (plant detail, reference callouts, notes) ride the page that
  // carries the building's LOWEST floor (the last page of a set).
  // Drawing review R2 — [extras] `none` leaves them to a continuation sheet
  // (`only`), when the lowest-floor page cannot print at 7 pt with them.
  // Drawing backlog I-2 — a plant split's extras (the pump-set detail and
  // its notes) ride the '<floor> - PLANT' page, never the floor page.
  final drawExtras = split != null && (columnPart == 2) != plantSplit
      ? false
      : switch (extras) {
          MechRiserExtras.auto => floorRange == null || loFloor == fullLo,
          MechRiserExtras.none => false,
          MechRiserExtras.only => true,
        };
  String floorNameOf(int f) => (building != null && f < building.levelCount)
      ? building.floors[f].name
      : strings.note(DwgText.levelFallback, {'n': '${f + 1}'});

  // Drawing backlog I-2 — the plant row's height (set below, before any
  // node is placed; 0 ⇒ no plant row).
  var plantRowH = 0.0;
  // Band centre y for a floor index — highest floor at the TOP.
  double bandTop(int floorIndex) =>
      _topPad + roofH + (hiFloor - floorIndex) * bandH;
  double bandCentreY(int floorIndex) =>
      bandTop(floorIndex) + (bandH - plantRowH) / 2;
  final roofLineY = _topPad + roofH - _roofLineInset;
  bool parksOnRoof(NetNode n) =>
      roofBand &&
      n.floorIndex == hiFloor &&
      (n.component == NodeComponent.roofTank ||
          n.component == NodeComponent.roofDrain);

  // Map a node's x into the placement band via the SHARED layout helper (B7):
  // a normalized column position in [0,1] — the SAME geometry the on-canvas Auto
  // painter uses — so a vertical riser stack reads as one column here and on the
  // preview, instead of the two surfaces jogging apart. Absent (should not
  // happen for a visible node) falls back to centred.
  final normX = riserLayoutPositions(network, focus: focus);
  double placeX(String nodeId) =>
      _gutterW + _sidePad + (normX[nodeId] ?? 0.5) * (_drawW - 2 * _sidePad);

  // Round 14 (drafting-visual-3) — each service on its own LANE within the
  // floor band (the shared [riserServiceLanes], mirrored by the canvas Auto
  // painter), so CW / HW and drainage / vent branches no longer overdraw.
  final lanes =
      riserServiceLanes(network, focus: focus, laneOf: laneOf, acLane: acLane);

  // Drawing backlog I-2 — the node's tag text (equipment tag + role word +
  // duty suffix), the one string the node loop below places.
  String? nodeLabelText(NetNode n) {
    final tagged = nodeTags[n.id];
    // Backlog Z-4 — a fire zone break tank is named so, never 'Roof tank'.
    final word =
        fireBreakTankIds.contains(n.id)
            ? strings.componentNote(n.component ?? NodeComponent.roofTank,
                en: kFireBreakTankLabel)
            : _nodeLabel(n, strings);
    final base = (tagged != null && tagged.isNotEmpty)
        ? (word == null ? tagged : '$tagged $word')
        : word;
    if (base == null) return null;
    final detail = equipmentDetailByNodeId[n.id];
    return detail == null ? base : '$base · $detail';
  }

  // Drawing backlog I-2 — the plant group of a lone floor page (counted on
  // every such page; re-drawn in its own row only when [plantRow]).
  final lonePage = floorRange != null && floorRange.lo == floorRange.hi;
  final plantIds = !lonePage
      ? const <String>{}
      : split == null
          ? riserPlantGroup(
              network,
              [
                for (final n in nodes)
                  if (!parksOnRoof(n)) n
              ],
              focus: focus)
          // The '<floor> - PLANT' page of a plant split counts its own.
          : plantSplit && columnPart == 2
              ? split
              : const <String>{};
  // The '<floor> - PLANT' page lays its whole group out as the plant row.
  final plantPage = plantSplit && split != null && columnPart == 2;
  final rowPlant =
      (plantRow && split == null || plantPage) && plantIds.isNotEmpty;
  final plantComponents = !rowPlant
      ? const <String, String>{}
      : riserPlantComponents(network, plantIds, focus: focus);
  final plantRows = !rowPlant
      ? const <List<({String id, double x})>>[]
      : riserPlantRows(
          riserPlantOrder(network, plantIds, normX, focus: focus),
          (id) {
            // The member's tag, or a longer trunk tag riding beside it.
            final n = nodes.firstWhere((m) => m.id == id);
            final t = nodeLabelText(n);
            var w = t == null ? 0.0 : _labelWidth(t, 8);
            for (final e in network.edges) {
              if (e.kind != EdgeKind.run ||
                  (focus != null && e.service != focus) ||
                  (e.fromId != id && e.toId != id) ||
                  !plantIds.contains(e.fromId) ||
                  !plantIds.contains(e.toId)) {
                continue;
              }
              final tag = pipeTag(sizing[e.id], e,
                  function: riserFunctionFor(network, e,
                      downfeed: downfeed, flowFrom: flowFromByEdge),
                  length: edgeLengths[e.id]);
              w = math.max(w, _labelWidth(tag, 8));
            }
            return math.max(_symbolSize, w) + 24 * pitchScale;
          },
          lo: _gutterW + _sidePad,
          hi: _gutterW + _drawW - _sidePad,
          componentOf:
              plantComponents.isEmpty ? null : (id) => plantComponents[id],
        );
  // The row pitch grows with the escalation's band step, so a crowded row
  // gets room above / below its pipes for the tags.
  final plantPitch = kRiserPlantRowPitch * math.max(1.0, bandH / _bandH);
  plantRowH = plantRows.isEmpty
      ? 0.0
      : plantRows.length * plantPitch + 2 * kRiserPlantRowPad;
  // The floor band grows by the plant row; the fixture band keeps [bandH].
  // On the '<floor> - PLANT' page only the continuation marks ride the
  // fixture band, so it keeps a short one.
  if (plantPage && rowPlant) bandH = kRiserPlantPageFixtureBandH;
  bandH += plantRowH;
  // Fix round 6 (T1) — the service lanes stay INSIDE their floor band: the
  // pitch escalation scales the lane pitch (up to 3x) without growing the
  // band, so the hydrant lane (-2.2) of a ground-floor fire pump room rose
  // 92 units above the band centre, past the floor line into the band above
  // (drawn and keyed on Lantai 2). The outermost lane keeps its symbol clear
  // of the band edge whatever the escalation.
  lanePitch = riserLanePitch(pitchScale, bandH - plantRowH,
      maxLane: riserLaneMaxOf(network,
          focus: focus, laneOf: laneOf, acLane: acLane));
  Offset posOf(NetNode n) => Offset(
      placeX(n.id),
      parksOnRoof(n)
          ? roofLineY - _symbolSize / 2
          : bandCentreY(n.floorIndex) + (lanes[n.id] ?? 0) * lanePitch);

  final posById = <String, Offset>{
    for (final n in nodes) n.id: posOf(n),
  };
  // Round 17 (drafting-visual-3-1) — each RUN on its own service lane, even
  // between multi-service nodes (D + V stack junction, CW + D fixture): the
  // horizontal leg sits at `a.dy + delta × pitch` with vertical drops into the
  // endpoints, so a vent run no longer overdraws the drainage run.
  final edgeLanes = riserEdgeLaneOffsets(network,
      focus: focus, laneOf: laneOf, acLane: acLane);
  // Round 21 (riser-drafting-2-4) — sibling runs leaving ONE node on ONE
  // lane fan out to distinct y offsets (filled below, after the B5 spread).
  final fanOff = <String, double>{};
  double runY(NetEdge e, Offset a) =>
      a.dy + (edgeLanes[e.id] ?? 0) * lanePitch + (fanOff[e.id] ?? 0);

  // ── Spread coincident node positions minimally in x (B5) ─────────────────────
  // Two fixtures at the same world x land on the same band point and stack their
  // markers/labels; nudge each such group apart in x, centred on the shared
  // point, deterministically (by node id).
  // Round 26 — the ONE shared spread (the live canvas applies it too).
  final spread = coincidentSpreadDx(
    x: {for (final n in nodes) n.id: posById[n.id]!.dx},
    floorOf: {for (final n in nodes) n.id: n.floorIndex},
    step: _kSpreadStep,
    runNeighbours: riserRunNeighbours(network, focus: focus),
    riserEndIds: riserEndNodeIds(network, focus: focus),
  );
  for (final e in spread.entries) {
    final p = posById[e.key]!;
    posById[e.key] = Offset(p.dx + e.value, p.dy);
  }
  // Drawing review R2 — the band's node columns re-spaced over the free
  // width (NTS): a toilet group compressed into a few cm of plan no longer
  // stacks its stubs under each other's tags while the sheet stays empty.
  final respace = riserColumnRespace(
      [
        for (final e in posById.entries)
          if (!rowPlant || !plantIds.contains(e.key)) e.value.dx
      ],
      lo: _gutterW + _sidePad,
      hi: _gutterW + _drawW - _sidePad,
      minPitch: kMechRiserMinColumnPitch * pitchScale,
      taggedXs: [
        for (final n in nodes)
          if (posById[n.id] != null &&
              (!rowPlant || !plantIds.contains(n.id)) &&
              (n.component != null || n.role == NodeRole.fixture))
            posById[n.id]!.dx,
      ],
      riserXs: [
        for (final e in network.edges)
          if (e.kind == EdgeKind.riser)
            for (final id in [e.fromId, e.toId])
              if (posById[id] != null && (!rowPlant || !plantIds.contains(id)))
                (posById[id]!.dx, e.service),
      ],
      separateRisers: schematic);
  for (final id in posById.keys.toList()) {
    final p = posById[id]!;
    posById[id] = Offset(riserRespaceAt(respace, p.dx), p.dy);
  }
  // Drawing backlog I-2 — the plant row: each member at its packed x, rows
  // stacked under the fixture band of its floor.
  final plantRowTop = !rowPlant ? 0.0 : bandTop(loFloor) + bandH - plantRowH;
  for (var r = 0; r < plantRows.length; r++) {
    for (final m in plantRows[r]) {
      posById[m.id] =
          Offset(m.x, plantRowTop + kRiserPlantRowPad + (r + 0.5) * plantPitch);
    }
  }
  double pageX(String nodeId) => riserRespaceAt(respace, placeX(nodeId));
  // Drawing review S4 — part 2 of a column split: each part-1 end of a run
  // crossing the cut becomes a PHANTOM at the band's left edge (no symbol,
  // a 'LANJUTAN DARI' mark), so the moved branches still read from it.
  final phantoms = <String>{};
  if (split != null && columnPart == 2) {
    // Round N-3 fix — several phantoms each get their OWN x (a
    // [kRiserPhantomPitch] step right of the band's left edge), the one whose
    // run reaches deepest leftmost, so their runs' vertical legs never share
    // a line (three transfer runs used to print as one stroke) and no run's
    // horizontal leg crosses another's vertical. One phantom keeps the edge.
    final reach = <String, double>{};
    for (final e in network.edges) {
      if (!crossing.contains(e.id)) continue;
      final id = onPart.contains(e.fromId) ? e.toId : e.fromId;
      final far = onPart.contains(e.fromId) ? e.fromId : e.toId;
      final y = posById[far]?.dy ?? double.negativeInfinity;
      reach[id] = math.max(reach[id] ?? double.negativeInfinity, y);
      if (!phantoms.add(id)) continue;
      final n = pageNodes.firstWhere((m) => m.id == id);
      posById[id] = Offset(_gutterW + 6, posOf(n).dy);
    }
    final order = phantoms.toList()
      ..sort((a, b) {
        final c = reach[b]!.compareTo(reach[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    for (var k = 0; k < order.length; k++) {
      final p = posById[order[k]]!;
      posById[order[k]] = Offset(_gutterW + 6 + k * kRiserPhantomPitch, p.dy);
    }
  }
  // An edge drawn on THIS sheet: both ends drawn, and a phantom only through
  // a crossing run.
  bool drawsEdge(NetEdge e) =>
      !(phantoms.contains(e.fromId) || phantoms.contains(e.toId)) ||
      crossing.contains(e.id);

  // ── Round 21 (riser-drafting-2-4) — branch fan-out from one header ─────────
  // Runs out of one node on the same lane were collinear (WC / lavatory /
  // shower overprinting as one line with three tags). Each sibling run now
  // gets its own offset — ordered as the fixtures are spread (far-end x, then
  // id), the first on the lane itself — away from the band centre. A
  // single-service sheet has the whole band, a combined one only a sub-lane
  // gap so a fan never lands on a neighbouring service lane.
  final siblings = <String, List<NetEdge>>{};
  for (final e in network.edges) {
    if (e.kind != EdgeKind.run) continue;
    if (focus != null && e.service != focus) continue;
    if (posById[e.fromId] == null || posById[e.toId] == null) continue;
    if (!drawsEdge(e)) continue;
    final lane = edgeLanes[e.id] ?? 0;
    (siblings['${e.fromId}|${e.service.index}|$lane'] ??= <NetEdge>[]).add(e);
  }
  final singleService =
      focus != null || network.edges.map((e) => e.service).toSet().length < 2;
  final fanPitch =
      (singleService ? _kFanPitchSingle : _kFanPitchCombined) * pitchScale;
  // Each fan group is (the shared header node, its runs); the far end of a
  // run is the endpoint that is NOT the header.
  final fanGroups = <(String, List<NetEdge>)>[];
  for (final entry in siblings.entries) {
    if (entry.value.length < 2) continue;
    fanGroups.add((entry.key.split('|').first, entry.value));
  }
  // Round 21 review — runs drawn INTO the header (fixture -> header, the
  // header as `toId`) were never grouped and stayed collinear. Every run not
  // already fanned above is registered under BOTH its ends, keyed by the
  // shared node + service + lane + the SIDE (left / right) its far end lies
  // on — a series chain (A -> B -> C, far ends on opposite sides of B) never
  // groups — and joins the to-end group when that group has siblings, else
  // the from-end group.
  final fanned = {for (final g in fanGroups) ...g.$2.map((e) => e.id)};
  String endKey(NetEdge e, String nodeId) {
    final other = nodeId == e.fromId ? e.toId : e.fromId;
    final side = posById[other]!.dx < posById[nodeId]!.dx ? 'L' : 'R';
    return '$nodeId|${e.service.index}|${edgeLanes[e.id] ?? 0}|$side';
  }

  final byEnd = <String, List<NetEdge>>{};
  final loose = <NetEdge>[
    for (final group in siblings.values)
      for (final e in group)
        if (!fanned.contains(e.id)) e,
  ];
  for (final e in loose) {
    (byEnd[endKey(e, e.fromId)] ??= <NetEdge>[]).add(e);
    (byEnd[endKey(e, e.toId)] ??= <NetEdge>[]).add(e);
  }
  final headerGroups = <String, List<NetEdge>>{};
  for (final e in loose) {
    final toKey = endKey(e, e.toId);
    final fromKey = endKey(e, e.fromId);
    final key = byEnd[toKey]!.length >= 2
        ? toKey
        : byEnd[fromKey]!.length >= 2
            ? fromKey
            : null;
    if (key != null) (headerGroups[key] ??= <NetEdge>[]).add(e);
  }
  final headerKeys = headerGroups.keys.toList()..sort();
  for (final k in headerKeys) {
    final group = headerGroups[k]!;
    if (group.length < 2) continue;
    fanGroups.add((k.split('|').first, group));
  }
  for (final (header, group) in fanGroups) {
    double farX(NetEdge e) =>
        posById[e.fromId == header ? e.toId : e.fromId]!.dx;
    group.sort((x, y) {
      final d = farX(x).compareTo(farX(y));
      return d != 0 ? d : x.id.compareTo(y.id);
    });
    final lane = (laneOf ?? riserServiceLane)(group.first.service);
    final dir = lane < 0 ? -1.0 : 1.0;
    for (var i = 1; i < group.length; i++) {
      fanOff[group[i].id] = dir * i * fanPitch;
    }
  }

  // The greedy label placer tracks every emitted label rect and diverts a
  // colliding tag along an offset ladder, adding a leader when pulled far off
  // its anchor (B5). Fixed labels (gutter, fan-out) are reserved FIRST so the
  // movable band tags divert around them.
  // Drawing backlog I-2 — the tag texts of the plant items and trunks.
  final plantTexts = <String>{};
  final placer = _LabelPlacer(prims)
    // Round 34 — a tag that lands in a different floor band than the
    // element it names is counted unresolved (the sheet's overlap warning).
    ..bandIndexAt = (double y) {
      final rel = y - (_topPad + roofH);
      if (rel < 0) return null;
      final i = (rel / bandH).floor();
      return i >= bandCount ? null : i;
    }
    // Drawing review S2 — the band span of a sheet y (the KEY ROWS).
    ..bandSpanAt = (double y) {
      final rel = y - (_topPad + roofH);
      if (rel < 0) {
        return roofBand && y >= _topPad
            ? (top: _topPad, bottom: _topPad + roofH)
            : null;
      }
      final i = (rel / bandH).floor();
      if (i >= bandCount) return null;
      final top = _topPad + roofH + i * bandH;
      return (top: top, bottom: top + bandH);
    }
    // Drawing-review D5 — the floor name of a sheet y (key-table LEVEL).
    ..levelAt = (double y) {
      final rel = y - (_topPad + roofH);
      if (rel < 0) {
        return roofBand
            ? strings.callout(DwgText.levelRoof)
            : null;
      }
      final i = (rel / bandH).floor();
      if (i >= bandCount) return null;
      final f = hiFloor - i;
      return (building != null && f < building.levelCount)
          ? building.floors[f].name
          : strings.note(DwgText.levelFallback, {'n': '${f + 1}'});
    };

  // ── Floor bands: a baseline hairline + the FFL gutter label ─────────────────
  // Datum baselines stay THIN so a pipe run/riser (medium, below) reads as
  // distinct ink from the floor line (B4).
  // Consultant-draft round M (S1) — the schematic style's level tags: each
  // floor line runs the whole sheet width with the level name and FFL on
  // BOTH sides (left hanging from the line, right one line right-aligned to
  // the sheet edge) and a level datum beside each; the right tag's box per
  // floor bounds the BRANCHES column above it.
  final rightTagTop = <int, double>{};
  if (schematic) {
    _emitSchematicLevels(
      prims: prims,
      placer: placer,
      strings: strings,
      building: building,
      roofBand: roofBand,
      roofLineY: roofLineY,
      loFloor: loFloor,
      hiFloor: hiFloor,
      bandTop: bandTop,
      bandH: bandH,
      plantPage: plantPage,
      partOf: split != null && !plantSplit ? columnPart : null,
      rightTagTop: rightTagTop,
    );
    if (rowPlant && !plantPage) {
      prims.add(SldLine(_gutterW, plantRowTop, _gutterW + _drawW, plantRowTop,
          weight: SldWeight.thin, dashed: true));
      placer.reserveLine(_gutterW, plantRowTop, _gutterW + _drawW, plantRowTop);
      placer.reserve(SldLabel(
          8, plantRowTop + 16, strings.callout(DwgText.plantBand),
          size: 8, bold: true));
    }
  } else {
    // Round 21 (riser-drafting-2-7) — the ATAP datum line + its elevation.
    if (roofBand) {
      prims.add(SldLine(_gutterW, roofLineY, _gutterW + _drawW, roofLineY,
          weight: SldWeight.thin, dashed: true));
      placer.reserveLine(_gutterW, roofLineY, _gutterW + _drawW, roofLineY);
      placer.reserve(SldLabel(
          8, roofLineY - 10, strings.callout(DwgText.levelRoof),
          size: 10, bold: true));
      placer.reserve(SldLabel(
          8, roofLineY + 4, fflLabel(building.roofElevation.meters),
          size: 8, role: SldRole.source));
    }
    for (var f = loFloor; f <= hiFloor; f++) {
      final top = bandTop(f);
      final yBase = top + bandH - 1;
      prims.add(SldLine(_gutterW, yBase, _gutterW + _drawW, yBase,
          weight: SldWeight.thin));
      // X1: the floor datum is ink too — a riser tag whose mid-point lands on the
      // band line used to print straight through it.
      placer.reserveLine(_gutterW, yBase, _gutterW + _drawW, yBase);
      // Round 34 — a leader never crosses a floor datum (a tag printed in one
      // band pointing at a node in another reads as the wrong floor's).
      placer.reserveHardBox(
          _gutterW, yBase - 0.25, _gutterW + _drawW, yBase + 0.25);
      final name = floorNameOf(f);
      // Drawing backlog I-2 — the plant split's own page is '<floor> - PLANT'.
      placer.reserve(SldLabel(
          8,
          top + 18,
          plantPage
              ? strings.note(DwgText.levelPlantSuffix, {'name': name})
              : name,
          size: 10,
          bold: true));
      if (building != null && f < building.levelCount) {
        final ffl = building.elevationOf(f).meters;
        placer.reserve(SldLabel(8, top + 32, fflLabel(ffl),
            size: 8, role: SldRole.source));
      }
      if (split != null && !plantSplit) {
        placer.reserve(
            SldLabel(8, top + 46,
                strings.callout(DwgText.partOf, {'n': '$columnPart', 'm': '2'}),
                size: 8, bold: true));
      }
    }
    // Drawing backlog I-2 — the plant row's own band: a thin dashed divider
    // under the fixture band and its 'PLANT' caption in the gutter.
    if (rowPlant && !plantPage) {
      prims.add(SldLine(_gutterW, plantRowTop, _gutterW + _drawW, plantRowTop,
          weight: SldWeight.thin, dashed: true));
      placer.reserveLine(_gutterW, plantRowTop, _gutterW + _drawW, plantRowTop);
      placer.reserve(SldLabel(
          8, plantRowTop + 16, strings.callout(DwgText.plantBand),
          size: 8, bold: true));
    }
  }

  // ── Per-floor branch fan-out: the fixtures each floor distributes ───────────
  // Reserved (fixed right-column stubs) before the movable band tags.
  // Round 34 — counted over the FULL network: collapsed terminals still
  // appear here (the one place they are stated).
  final fanOuts = floorFanOuts(fullNetwork,
      visibleNodeIds: fullVisible, labelOf: (n) => _nodeLabel(n, strings) ?? strings.note(DwgText.rsFixture));
  const fanX = _gutterW + _drawW + 12;
  // Fix round 6 (T3) — a kind is listed only where the page DRAWS one (a
  // collapsed group keeps its representative terminal; a column-split part
  // lists the kinds of its own part).
  final drawnKinds = <(int, String)>{
    for (final n in nodes)
      if (n.role == NodeRole.fixture)
        (n.floorIndex, _nodeLabel(n, strings) ?? strings.note(DwgText.rsFixture)),
  };
  for (final fo in fanOuts) {
    if (fo.floorIndex < loFloor || fo.floorIndex > hiFloor) continue;
    // Fix round 6 (T3) — the '<floor> - PLANT' page draws none of the
    // floor's terminals (they ride the floor page, which lists them): it
    // never lists a BRANCHES kind it does not draw.
    if (plantPage) continue;
    final groups = [
      for (final g in fo.groups)
        if (drawnKinds.contains((fo.floorIndex, g.label))) g,
    ];
    if (groups.isEmpty) continue;
    var y = bandTop(fo.floorIndex) + 18;
    final colTop = y - 7;
    // Consultant-draft round M (S1) — the schematic header from the drawing
    // string table; classic keeps its literal.
    final header = strings.callout(DwgText.branchesHeader);
    var colRight = fanX + _labelWidth(header, 7);
    placer.reserve(SldLabel(fanX, y, header, size: 7, bold: true));
    // Consultant-draft round M (S1) — on a schematic sheet the column ends
    // above the floor's right-hand level tag: the rows that would reach it
    // fold into the existing '+N types' overflow row (never printed through
    // the tag). Classic: every row (N7).
    var shown = groups.length;
    var overflow = fo.groupOverflow;
    final tagTop = rightTagTop[fo.floorIndex];
    if (tagTop != null) {
      bool fits(int rows) =>
          y + 12 * rows + _kDescenderFraction * 7 + 2 <= tagTop - 2;
      if (!fits(shown + (overflow > 0 ? 1 : 0))) {
        while (shown > 0 && !fits(shown + 1)) {
          shown--;
        }
        overflow += groups.length - shown;
      }
    }
    // N7: enumerate EVERY fixture the floor serves, grouped per type with a
    // count (`WC x3`) — no `+N more` truncation. A count of 1 stays bare.
    for (final g in groups.take(shown)) {
      y += 12;
      final row = g.count > 1 ? '${g.label} x${g.count}' : g.label;
      placer.reserve(SldLabel(fanX + 6, y, row, size: 7));
      colRight = math.max(colRight, fanX + 6 + _labelWidth(row, 7));
    }
    if (overflow > 0) {
      y += 12;
      final more = strings.note(DwgText.rsMoreTypes, {'n': '$overflow'});
      placer
          .reserve(SldLabel(fanX + 6, y, more, size: 7, role: SldRole.source));
      colRight = math.max(colRight, fanX + 6 + _labelWidth(more, 7));
    }
    // Round 17 — the whole column (+ a 2-unit margin, descenders included) is
    // a hard obstacle: no leader may cross it to a tag parked beyond.
    placer.reserveHardBox(
        fanX - 2, colTop - 2, colRight + 2, y + _kDescenderFraction * 7 + 2);
  }

  // ── Extras geometry (plant detail / reference callouts / notes) ─────────────
  // Computed HERE (it depends only on the network + focus + band count) so the
  // label placer can reserve those blocks before it places any movable tag;
  // the blocks themselves are still EMITTED further down, unchanged.
  const contentMaxX = _gutterW + _drawW + _fanColW;
  final extrasTop = _topPad + roofH + bandCount * bandH + 12.0;
  // Round 32 (riser-drawings-4-3) — a per-service sheet carries only the
  // reference details of the system it DRAWS: with a focus, a callout is
  // gated on the focused-service nodes ([nodeVisible]); the combined view
  // (no focus) keeps the network-wide test.
  bool hasComponent(NodeComponent c) =>
      network.nodes.any((n) => n.component == c && nodeVisible(n));
  // Round 32 (riser-drawings-4-2) — the PUMP-SET DETAIL is the DOMESTIC
  // water plant: only tanks on a cold / hot water edge and the cold-water
  // movers ([_plantMovers]) count — a fire pump / fire-reserve tank never
  // reads as the domestic booster set — further limited to the focused
  // service's nodes on a per-service sheet.
  final waterNodeIds = <String>{
    for (final e in network.edges)
      if (e.service == ServiceType.coldWater ||
          e.service == ServiceType.hotWater) ...[e.fromId, e.toId],
  };
  bool plantNode(NetNode n) => waterNodeIds.contains(n.id) && nodeVisible(n);
  bool hasPlant(NodeComponent c) =>
      network.nodes.any((n) => n.component == c && plantNode(n));
  final plant = (
    roof: hasPlant(NodeComponent.roofTank),
    ground: hasPlant(NodeComponent.groundTank),
    pump: _plantMovers(network).any(nodeVisible),
  );
  // Consultant-draft round M — a system sheet earns the callouts of the
  // services it DRAWS (a PRV on a fire pipe gives no DETAIL PRV SET on the
  // fire sheet).
  final waterFocus = services != null
      ? services.contains(ServiceType.coldWater) ||
          services.contains(ServiceType.hotWater)
      : focus == null ||
          focus == ServiceType.coldWater ||
          focus == ServiceType.hotWater;
  // G4: the drainage/vent/rainwater view earns the SAME reference-detail
  // treatment the clean-water view gets.
  final drainageFocus = services != null
      ? services.contains(ServiceType.drainage) ||
          services.contains(ServiceType.vent) ||
          services.contains(ServiceType.rainwater)
      : focus == null ||
          focus == ServiceType.drainage ||
          focus == ServiceType.vent ||
          focus == ServiceType.rainwater;
  final plantWillDraw = detailCallouts &&
      drawExtras &&
      waterFocus &&
      (plant.roof || plant.ground || plant.pump);
  final detailBoxes = !detailCallouts || !drawExtras
      ? const <(String, List<(NodeComponent?, String)>)>[]
      : <(String, List<(NodeComponent?, String)>)>[
          if (waterFocus && hasComponent(NodeComponent.waterMeter))
            (
              strings.callout(DwgText.rsDetailWaterMeter),
              const [
                (NodeComponent.gateValve, 'GV'),
                (NodeComponent.waterMeter, 'WM'),
                (NodeComponent.gateValve, 'GV'),
                // Round 15 (drafting-visual-2-6) — a UNION, drawn as its own
                // mark (null component), never a fourth gate-valve bow-tie.
                (null, 'U'),
              ]
            ),
          if (waterFocus && hasComponent(NodeComponent.prv))
            (
              strings.callout(DwgText.rsDetailPrvSet),
              const [
                (NodeComponent.gateValve, 'GV'),
                (NodeComponent.strainer, 'STR'),
                (NodeComponent.prv, 'PRV'),
                (NodeComponent.gateValve, 'GV'),
              ]
            ),
          // G4: DETAIL FLOOR DRAIN (FD trap + CO) — only when one is drawn.
          if (drainageFocus && hasComponent(NodeComponent.floorDrain))
            (
              strings.callout(DwgText.rsDetailFloorDrain),
              const [
                (NodeComponent.floorDrain, 'FD'),
                (NodeComponent.cleanout, 'CO'),
              ]
            ),
          // G4: DETAIL VTR — only when a vent riser actually reaches the roof.
          if (drainageFocus &&
              ventTopTerminalIds(network, topFloor: topFloor)
                  .any((id) => visible == null || visible.contains(id)))
            (
              strings.callout(DwgText.rsDetailVtr),
              const [
                (NodeComponent.airVent, 'VTR'),
              ]
            ),
        ];
  final showNotes = notes.isNotEmpty && drawExtras;
  final notesH = !showNotes ? 0.0 : 20 + notes.length * _notesLineH + 6;
  // Round 21 (riser-drafting-2-5) — the reference callout row and the
  // KETERANGAN block share the strip below the bands: the row is centred in
  // the drawing band but never runs past the notes' left edge (minus a gap);
  // if it still cannot fit (or would start inside the gutter) the notes stack
  // BELOW the callouts instead. One geometry for reserve + emit.
  final calloutTotalW = detailBoxes.isEmpty
      ? 0.0
      : detailBoxes.length * _calloutW + (detailBoxes.length - 1) * 16;
  const notesLeft = contentMaxX - _notesW;
  // Drawing-review D4 (2026-11-13) — the PUMP-SET DETAIL rides the extras
  // strip BELOW the bands (bottom-left), never a right-margin column: that
  // column widened the lowest-floor page by 252 units, so the A3 fit printed
  // every tag of the issued sheet at ~5.3-6.1 pt. The callouts start right
  // of it.
  final plantH = plantWillDraw
      ? _plantDetailH(network,
          ground: plant.ground, pump: plant.pump, include: nodeVisible)
      : 0.0;
  const plantLeft = 8.0;
  final calloutMinX = plantWillDraw ? plantLeft + _plantW + 16 : _gutterW;
  var calloutX0 =
      math.max(calloutMinX, _gutterW + (_drawW - calloutTotalW) / 2);
  var notesTop = extrasTop;
  if (detailBoxes.isNotEmpty &&
      showNotes &&
      calloutX0 + calloutTotalW > notesLeft - 16) {
    final shifted = notesLeft - 16 - calloutTotalW;
    if (shifted >= calloutMinX) {
      calloutX0 = shifted;
    } else {
      notesTop = extrasTop + _calloutH + 12;
    }
  }

  // ── X1: seed the occupied list with the sheet's non-label INK ───────────────
  // The placer used to know only about other LABELS, so a tag could still be
  // struck through by the pipe it names, printed over an equipment glyph, or
  // land on top of the right-margin PUMP-SET / reference-detail / KETERANGAN
  // blocks (all of which are emitted later in the prim list). Reserving those
  // regions FIRST — the electrical `_RiserLabelPlacer` idiom: per-size
  // char-advance boxes, a bounded nudge ladder, leaders, never a dropped tag —
  // makes the movable tags divert around them. Nothing is emitted here, so the
  // prim order (and any sheet whose tags already sat clear) is unchanged.
  for (final n in nodes) {
    final p = posById[n.id]!;
    final half = (n.component != null ? _symbolSize : _nodeBox) / 2;
    placer.reserveGlyph(p.dx - half, p.dy - half, p.dx + half, p.dy + half);
  }
  for (final e in network.edges) {
    if (focus != null && e.service != focus) continue;
    final a = posById[e.fromId];
    final b = posById[e.toId];
    if (a == null || b == null) continue;
    if (!drawsEdge(e)) continue;
    final y = runY(e, a);
    if ((y - a.dy).abs() > 0.5) placer.reserveLine(a.dx, a.dy, a.dx, y);
    if ((b.dx - a.dx).abs() >= 0.5) placer.reserveLine(a.dx, y, b.dx, y);
    if ((b.dy - y).abs() > 0.5) {
      placer.reserveLine(b.dx, y, b.dx, b.dy);
    }
  }
  if (plantWillDraw) {
    placer.reserveBox(
        plantLeft, extrasTop, plantLeft + _plantW, extrasTop + plantH);
  }
  if (detailBoxes.isNotEmpty) {
    var bx = calloutX0;
    for (var i = 0; i < detailBoxes.length; i++) {
      placer.reserveBox(bx, extrasTop, bx + _calloutW, extrasTop + _calloutH);
      bx += _calloutW + 16;
    }
  }
  if (notesH > 0) {
    placer.reserveBox(notesLeft, notesTop, contentMaxX, notesTop + notesH);
  }

  // ── B2 STACK DETAIL: cleanouts, the vent tee, VTR terminations ──────────────
  // Data-gated on the DRAWN network (positions exist only for focus-visible
  // nodes, so a filtered system omits the other system's marks). Reserved
  // before the movable band tags so they divert around these fixed marks.
  if (focus == null || focus == ServiceType.vent) {
    // A vent riser reaching the TOP floor terminates through the roof: a short
    // dashed stub above the band + the 'VTR' code.
    for (final id in ventTopTerminalIds(network, topFloor: topFloor)) {
      final p = phantoms.contains(id) ? null : posById[id];
      if (p == null) continue;
      final stubTop = roofBand ? roofLineY - 10 : bandTop(hiFloor) - 10;
      prims.add(SldLine(p.dx, p.dy, p.dx, stubTop,
          weight: SldWeight.medium,
          layer: riserServiceCode(ServiceType.vent),
          dashed: true));
      // Roof-penetration cap tick.
      prims.add(SldLine(p.dx - 4, stubTop, p.dx + 4, stubTop,
          weight: SldWeight.medium, layer: riserServiceCode(ServiceType.vent)));
      // Round 10 (mech-drawing-props-6) — the stub + cap are ink a top-floor
      // band tag must divert around, not print through.
      placer
        ..reserveLine(p.dx, p.dy, p.dx, stubTop)
        ..reserveLine(p.dx - 4, stubTop, p.dx + 4, stubTop);
      // Round L fix (2026-11-28) — beside the stub on its RIGHT; where that
      // slot meets other ink (the next unit's stack 0.6 pt off the 'R'), on
      // its left instead, the same text clearance either way.
      const vtrSize = 8.0;
      final vtrY = stubTop + 6;
      final rightX = p.dx + 6;
      final leftX = p.dx - 6 - _labelWidth('VTR', vtrSize);
      // A vertical pipe leg is always drawn on a node column: a slot whose
      // text span (plus the tag clearance) holds another node's column may
      // be struck by a leg routed after this mark (a roof-line gravity main).
      final vtrW = _labelWidth('VTR', vtrSize);
      const clr = kMechRiserLabelClearance * vtrSize + _kInkHalfThickness;
      bool free(double x) =>
          placer.isClear(x, vtrY, 'VTR', vtrSize) &&
          !posById.entries.any((e) =>
              e.key != id &&
              e.value.dx > x - clr &&
              e.value.dx < x + vtrW + clr);
      final vtrX = free(rightX) || !free(leftX) ? rightX : leftX;
      placer.reserve(SldLabel(vtrX, vtrY, 'VTR', size: vtrSize, bold: true));
    }
  }
  if (focus == null ||
      focus == ServiceType.vent ||
      focus == ServiceType.drainage) {
    // The drawn vent-to-soil tee: a short bar across the shared junction.
    for (final id in ventSoilTeeNodeIds(network)) {
      final p = phantoms.contains(id) ? null : posById[id];
      if (p == null) continue;
      prims.add(SldLine(p.dx - 9, p.dy, p.dx + 9, p.dy,
          weight: SldWeight.medium,
          layer: riserServiceCode(ServiceType.drainage)));
    }
  }
  if (focus == null || focus == ServiceType.drainage) {
    // 'CO' code beside each cleanout that serves a drainage stack base — only
    // cleanouts the engineer actually drew (a missing one is an ADVISORY in the
    // Review panel, never fabricated here).
    for (final id in cleanoutAtStackBaseIds(network)) {
      final p = phantoms.contains(id) ? null : posById[id];
      if (p == null) continue;
      placer.reserve(SldLabel(
          p.dx - _symbolSize / 2 - 2, p.dy - _symbolSize / 2 - 4, 'CO',
          size: 7, bold: true));
    }
  }
  // Fix round 6 — notes placed only once EVERY line is reserved, the
  // page-edge riser stubs included (the shophouse's rainwater stub struck
  // 'KE SALURAN PEMBUANGAN').
  final lateNotes = <void Function()>[];
  // ── G4 DRAINAGE TERMINUS: the exit to the disposal system ───────────────────
  // The network's drainage EXIT (the lowest stack base / main outlet) carries a
  // terminus glyph + a 'KE SALURAN PEMBUANGAN' label — the point where the
  // soil/waste leaves the building. HONESTY: the model has NO septic/STP/sewer
  // component, so the destination is NEVER invented ('KE STP' / 'KE RIOL KOTA'
  // are not claimed); the generic disposal label is used. (When a septic/STP
  // NodeComponent is later added, specialise the label from the exit node's
  // component — the drainage exit is where such a component would sit.)
  // Consultant-draft round M — on a system sheet only the one drawing
  // DRAINAGE: the model has no rainwater outfall, so M-203 invents none.
  if (services != null
      ? services.contains(ServiceType.drainage)
      : focus == null ||
          focus == ServiceType.drainage ||
          focus == ServiceType.rainwater) {
    final exitId = _drainageExitNodeId(network);
    final p =
        exitId == null || phantoms.contains(exitId) ? null : posById[exitId];
    if (p != null) {
      final gy = p.dy + _symbolSize;
      prims.addAll(planSewerTerminusPrims(cx: p.dx, cy: gy, size: _symbolSize));
      // Round 15 — the terminus glyph is ink a node tag must not print over.
      placer.reserveGlyph(p.dx - _symbolSize / 2, gy - _symbolSize / 2,
          p.dx + _symbolSize / 2, gy + _symbolSize / 2);
      // Drawing backlog C-4 — the note takes its own CLEAR slot: placed
      // (not forced) after every pipe leg is reserved, so it never sits on a
      // line, and reserved before the pipe tags, which then avoid it.
      // Drawing-review D4 — 8 units like the tags, so it still plots at
      // >= 7 pt on a page fitted below 1:1.
      final note = strings.callout(DwgText.rsToDrain);
      lateNotes.add(() => placer.place(p.dx + _symbolSize / 2 + 4, gy + 3, note,
          size: 8,
          bold: true,
          anchorX: p.dx,
          anchorY: gy,
          candidates: _riserLadder(note)));
    }
  }

  // ── G2 HOT-WATER RECIRCULATION return leg (data-gated) ───────────────────────
  // When the app signals a live recirc loop, draw the return riser(s) alongside
  // the hot-water supply riser(s): a thinner dashed 'HWR' leg + a down chevron
  // (return flow) + a recirc-pump glyph at the loop base. No signal / no hot
  // water riser ⇒ nothing drawn (byte-identical).
  if (hotWaterRecirc) {
    _emitHotWaterReturn(prims, network, posById, placer, focus,
        strings: strings,
        page: floorRange == null
            ? null
            : (
                lo: loFloor,
                hi: hiFloor,
                topY: bandTop(hiFloor) + 2,
                bottomY: bandTop(loFloor) + bandH - 2,
                byId: {for (final n in allVisible) n.id: n},
                placeX: pageX,
              ));
  }

  // ── Round 21 (riser-drafting-2-2) — page-edge MATCH stubs ───────────────────
  // A riser whose far end sits on another page of a paginated set runs to the
  // page's band edge and names the floor it continues to.
  //
  // Round 22 (regression-riser-page-break-drops-tags) — the riser's
  // SIZE-SERVICE-MATERIAL tag + its riser id ride the page holding the
  // riser's LOWER end (exactly one page, so the set carries every tag once),
  // and a riser whose span strictly contains this page's floors is drawn as a
  // full-height PASS-THROUGH with its pipe tag and a LANJUT label at both
  // page edges — never absent from an intermediate page.
  final tags = riserTags(network, focus);
  // Consultant-draft round M (S3) — on a schematic sheet a riser id is not a
  // per-edge tag: each contiguous RUN of one id carries it in BUBBLES at the
  // top and bottom of the part this page draws, placed LAST (after every
  // tag, so a bubble displaces nothing into a key) by [_placeRiserBubbles];
  // a run that finds no bubble slot prints its id once the classic way. The
  // riser stubs record their prim index ([stubPrims]) so an in-line bubble
  // can cut its stub.
  bool printsIdOn(NetEdge e) => !schematic || classicIdEdges.contains(e.id);
  final stubPrims = <String, (int, double, double, double)>{};
  void emitRiserStub(NetEdge e, double x, double y1, double y2) {
    stubPrims[e.id] = (prims.length, x, y1, y2);
    prims.add(SldLine(x, y1, x, y2,
        weight: _pipeWeight(e),
        role: _edgeRole(network, e),
        layer: riserServiceCode(e.service),
        dashed: e.service == ServiceType.vent));
    placer.reserveLine(x, y1, x, y2);
  }

  if (floorRange != null) {
    final byId = {for (final n in allVisible) n.id: n};
    final topEdgeY = bandTop(hiFloor) + 2;
    final bottomEdgeY = bandTop(loFloor) + bandH - 2;
    String floorName(int f) => floorNameOf(f);
    // Fix round 6 (T3 / T8) — where each continuation mark text is printed:
    // marks of one text on risers closer than a mark's width name their pipe
    // (the riser id, else the service code), so two piled marks are never
    // identical — two risers' marks used to read 'LANJUT KE Lantai 29'
    // twice, one above the other, with nothing to tell which pipe each
    // continues.
    final lanjutAt = <String, List<double>>{};
    // Consultant-draft round G — the continuation mark from the ONE drawing
    // string table (`LANJUT KE <FLOOR>` / `CONTINUED TO <FLOOR>`).
    String continuedTo(String floor) =>
        strings.callout(DwgText.continuedTo, {'to': floor});
    void lanjut(double x, double edgeY, bool up, int floor, NetEdge e) {
      final base = continuedTo(floorName(floor));
      // Only marks close enough to pile onto each other (their risers less
      // than a mark's width apart) name their pipe.
      final reach = _labelWidth(base, 8) + 12;
      final at = lanjutAt[base] ?? const <double>[];
      final crowded = at.where((o) => (o - x).abs() < reach).length > 1;
      final text = crowded
          ? '$base (${tags[e.id] ?? riserServiceCode(e.service)})'
          : base;
      placer.place(x + 6, up ? edgeY + 9 : edgeY - 3, text,
          size: 8,
          bold: true,
          anchorX: x,
          anchorY: edgeY,
          candidates: _riserLadder(text));
    }

    void riserTagAt(NetEdge e, double x, double y1, double y2,
        {required bool withId}) {
      final role = _edgeRole(network, e);
      final fn = riserFunctionFor(network, e,
          downfeed: downfeed, flowFrom: flowFromByEdge);
      final tag =
          pipeTag(sizing[e.id], e, function: fn, length: edgeLengths[e.id]);
      final midY = math.min(y1, y2) + (y1 - y2).abs() / 4;
      placer.place(x + 6, midY, tag,
          size: 8,
          role: role,
          anchorX: x,
          anchorY: midY,
          candidates: _riserLadder(tag));
      final rt = withId ? tags[e.id] : null;
      if (rt != null) {
        placer.place(x + 6, midY + 12, rt,
            size: 8,
            bold: true,
            role: role,
            anchorX: x,
            anchorY: midY + 12,
            candidates: _riserLadder(rt));
      }
    }

    // Round 29 (drawings-3-2) — TWO passes: every pass-through / page-edge
    // stub line is emitted + reserved FIRST, then the LANJUT labels and tags
    // are placed, so a continuation reference can never be struck by a
    // neighbouring riser reserved only after it was placed.
    final deferred = <void Function()>[];
    for (final e in network.edges) {
      if (focus != null && e.service != focus) continue;
      final a = posById[e.fromId];
      final b = posById[e.toId];
      final layer = riserServiceCode(e.service);
      if (!drawsEdge(e)) continue;
      if (a == null && b == null) {
        // A pass-through: both ends visible on OTHER pages, one above and one
        // below this page's floor range.
        final na = byId[e.fromId];
        final nb = byId[e.toId];
        if (na == null || nb == null) continue;
        final lo = math.min(na.floorIndex, nb.floorIndex);
        final hi = math.max(na.floorIndex, nb.floorIndex);
        if (!(lo < loFloor && hi > hiFloor)) continue;
        final lower = na.floorIndex <= nb.floorIndex ? na : nb;
        final upper = identical(lower, na) ? nb : na;
        final x = pageX(lower.id);
        if (schematic) {
          emitRiserStub(e, x, bottomEdgeY, topEdgeY);
        } else {
          prims.add(SldLine(x, bottomEdgeY, x, topEdgeY,
              weight: _pipeWeight(e),
              role: _edgeRole(network, e),
              layer: layer,
              dashed: e.service == ServiceType.vent));
          placer.reserveLine(x, bottomEdgeY, x, topEdgeY);
        }
        for (final f in [upper.floorIndex, lower.floorIndex]) {
          (lanjutAt[continuedTo(floorName(f))] ??= <double>[]).add(x);
        }
        deferred.add(() {
          lanjut(x, topEdgeY, true, upper.floorIndex, e);
          lanjut(x, bottomEdgeY, false, lower.floorIndex, e);
          riserTagAt(e, x, topEdgeY, bottomEdgeY,
              withId: schematic && classicIdEdges.contains(e.id));
        });
        continue;
      }
      if (a == null || b == null) {
        final here = a ?? b!;
        final farNode = byId[a == null ? e.fromId : e.toId];
        if (farNode == null) continue;
        // Drawing review S4 — a far end on THIS floor is on the other column
        // part (its run is marked below), never a floor continuation.
        if (farNode.floorIndex >= loFloor && farNode.floorIndex <= hiFloor) {
          continue;
        }
        final up = farNode.floorIndex > hiFloor;
        final edgeY = up ? topEdgeY : bottomEdgeY;
        if (schematic) {
          emitRiserStub(e, here.dx, here.dy, edgeY);
        } else {
          prims.add(SldLine(here.dx, here.dy, here.dx, edgeY,
              weight: _pipeWeight(e),
              role: _edgeRole(network, e),
              layer: layer,
              dashed: e.service == ServiceType.vent));
          placer.reserveLine(here.dx, here.dy, here.dx, edgeY);
        }
        (lanjutAt[continuedTo(floorName(farNode.floorIndex))] ??= <double>[])
            .add(here.dx);
        deferred.add(() {
          lanjut(here.dx, edgeY, up, farNode.floorIndex, e);
          // The lower end's page carries the tag + riser id.
          if (up) {
            riserTagAt(e, here.dx, here.dy, edgeY, withId: printsIdOn(e));
          }
        });
      }
    }
    for (final note in lateNotes) {
      note();
    }
    lateNotes.clear();
    for (final place in deferred) {
      place();
    }
  }

  // A page with no edge stubs places its notes here.
  for (final note in lateNotes) {
    note();
  }
  // ── Drawing review S4 — the column-split CUT marks ──────────────────────────
  // Part 1: each part-1 node whose runs cross the cut gets ONE stub per
  // service lane to the band's right edge, marked 'LANJUT KE <floor> -
  // BAGIAN 2' (the runs' tags ride part 2, where they are drawn whole).
  // Part 2: each phantom names the sheet it continues from.
  if (split != null) {
    final floor = floorNameOf(loFloor);
    if (columnPart == 2) {
      final ids = phantoms.toList()..sort();
      // Fix round 3 (O2) — each mark names the pipe it continues (the run
      // crossing the cut into this phantom, its size-service-material tag),
      // so stacked marks are told apart.
      final tagOf = <String, List<String>>{};
      for (final e in network.edges) {
        if (!crossing.contains(e.id)) continue;
        final id = phantoms.contains(e.fromId) ? e.fromId : e.toId;
        final t = pipeTag(sizing[e.id], e,
            function: riserFunctionFor(network, e,
                downfeed: downfeed, flowFrom: flowFromByEdge));
        final l = tagOf.putIfAbsent(id, () => <String>[]);
        if (!l.contains(t)) l.add(t);
      }
      for (final id in ids) {
        final p = posById[id]!;
        final pipe = (tagOf[id] ?? const <String>[]).join(', ');
        // In brackets, not after ' - ': a keyed mark keeps its pipe in the
        // same PIPE KEY cell (the table splits a tag at its first ' - ').
        final via = pipe.isEmpty ? '' : ' ($pipe)';
        final text = plantSplit
            ? '${strings.callout(DwgText.continuedFrom, {'from': floor})}$via'
            : '${strings.callout(DwgText.continuedFrom, {'from': floor})} - '
                '${strings.callout(DwgText.part, {'n': '1'})}$via';
        placer.place(p.dx + 4, p.dy - 4, text,
            size: 8,
            bold: true,
            anchorX: p.dx,
            anchorY: p.dy,
            candidates: _runLadder(text));
      }
    } else {
      const xEdge = _gutterW + _drawW - 4;
      final stubs = <String, (Offset, double, NetEdge)>{};
      for (final e in network.edges) {
        if (!crossing.contains(e.id)) continue;
        final id = onPart.contains(e.fromId) ? e.fromId : e.toId;
        final a = posById[id]!;
        final y = a.dy + (edgeLanes[e.id] ?? 0) * lanePitch;
        final k = '$id|${e.service.index}|${edgeLanes[e.id] ?? 0}';
        final prev = stubs[k];
        if (prev == null || e.id.compareTo(prev.$3.id) < 0) {
          stubs[k] = (a, y, e);
        }
      }
      final keys = stubs.keys.toList()..sort();
      for (final k in keys) {
        final (a, y, e) = stubs[k]!;
        final role = _edgeRole(network, e);
        final layer = riserServiceCode(e.service);
        final dashed = e.service == ServiceType.vent;
        if ((y - a.dy).abs() > 0.5) {
          prims.add(SldLine(a.dx, a.dy, a.dx, y,
              weight: _pipeWeight(e),
              role: role,
              layer: layer,
              dashed: dashed));
          placer.reserveLine(a.dx, a.dy, a.dx, y);
        }
        prims.add(SldLine(a.dx, y, xEdge, y,
            weight: _pipeWeight(e), role: role, layer: layer, dashed: dashed));
        placer.reserveLine(a.dx, y, xEdge, y);
      }
      for (final k in keys) {
        final (_, y, e) = stubs[k]!;
        // Fix round 6 (T8) — several cut marks share the band's right edge:
        // each names its pipe (as its part-2 'LANJUTAN DARI' twin does), so
        // marks stacked at the edge are never identical.
        final via = keys.length < 2
            ? ''
            : ' (${pipeTag(sizing[e.id], e, function: riserFunctionFor(network, e, downfeed: downfeed, flowFrom: flowFromByEdge))})';
        final text = plantSplit
            ? '${strings.callout(DwgText.continuedTo, {'to': floor})} - '
                '${strings.callout(DwgText.plantBand)}$via'
            : '${strings.callout(DwgText.continuedTo, {'to': floor})} - '
                '${strings.callout(DwgText.part, {'n': '2'})}$via';
        placer.place(xEdge - _labelWidth(text, 8), y - 6, text,
            size: 8,
            bold: true,
            anchorX: xEdge,
            anchorY: y,
            candidates: _runLadder(text));
      }
    }
  }

  // Drawing backlog I-2 — a plant-row member's tag is placed FIRST (before
  // any pipe tag can take its slot), centred UNDER its symbol (its slot is
  // as wide as the tag), clear of the trunk pipes leaving it sideways.
  if (rowPlant) {
    final ids = plantIds.toList()..sort();
    for (final id in ids) {
      final n = nodes.firstWhere((m) => m.id == id);
      final p = posById[id];
      final label = nodeLabelText(n);
      if (p == null || label == null) continue;
      plantTexts.add(label);
      final w = _labelWidth(label, 8);
      final inset = (n.component != null ? _symbolSize : _nodeBox) / 2;
      placer.place(p.dx - w / 2, p.dy + _symbolSize / 2 + 10, label,
          size: 8,
          role: _nodeRole(n),
          anchorX: p.dx,
          anchorY: p.dy,
          candidates: [
            const Offset(0, 0),
            const Offset(0, 10),
            const Offset(0, -(_symbolSize + 18)),
            ..._nodeLadder(label).skip(1).map((o) =>
                Offset(o.dx + w / 2 + inset + 4, o.dy - _symbolSize / 2 - 7)),
          ]);
    }
  }

  // Round L fix (2026-11-28) — FIXTURE NAMES FIRST: a fixture terminal's
  // short name ('WC', 'Lavatory') has one natural place, beside its
  // terminal; placed after the pipe tags it found that place taken and was
  // keyed on a long leader across the branch lanes (a 'WC / -' key-table
  // row). The pipe tags, which have a ladder of slots and a meaningful key
  // row, are placed after and divert around the names.
  final earlyNamed = <String>{};
  for (final n in nodes) {
    if (n.component != null || n.role != NodeRole.fixture) continue;
    final label = nodeLabelText(n);
    if (label == null || (rowPlant && plantIds.contains(n.id))) continue;
    final p = posById[n.id]!;
    earlyNamed.add(n.id);
    placer.place(p.dx + _nodeBox / 2 + 4, p.dy + 3, label,
        size: 8,
        role: _nodeRole(n),
        anchorX: p.dx,
        anchorY: p.dy,
        candidates: _nodeLadder(label));
  }

  // ── Edges: runs + risers with the SIZE-SERVICE-MATERIAL[-FUNCTION] tag ───────
  // B4: every pipe run is MEDIUM weight (vs the thin datum), carries its
  // service code as the CAD layer, and the vent service draws DASHED.
  // Consultant-draft round B2 — a RISER (and its pass-through / continuation
  // / cut stubs) is THICK (`_pipeWeight`): the riser's main pen.
  var riserJogs = 0;
  final riserJogIds = <String>[];
  for (final e in network.edges) {
    if (focus != null && e.service != focus) continue;
    final a = posById[e.fromId];
    final b = posById[e.toId];
    if (a == null || b == null) continue;
    if (!drawsEdge(e)) continue;
    final role = _edgeRole(network, e);
    final layer = riserServiceCode(e.service);
    final dashed = e.service == ServiceType.vent;
    final sz = sizing[e.id];
    // Orthogonal L-route: horizontal at the from-y, then vertical to the to-y.
    // Round 10 (mech-drawing-props-7) — a purely vertical riser has no
    // horizontal leg: skip it rather than emit a zero-length LINE.
    // Round 17 — the run leg on the edge's own service lane (a drop at the
    // from-x first when the from node sits on another lane).
    final y = runY(e, a);
    if (e.kind == EdgeKind.riser && (b.dx - a.dx).abs() >= 0.5) {
      riserJogs++;
      riserJogIds.add(e.id);
    }
    if ((y - a.dy).abs() > 0.5) {
      prims.add(SldLine(a.dx, a.dy, a.dx, y,
          weight: _pipeWeight(e), role: role, layer: layer, dashed: dashed));
    }
    if ((b.dx - a.dx).abs() >= 0.5) {
      prims.add(SldLine(a.dx, y, b.dx, y,
          weight: _pipeWeight(e), role: role, layer: layer, dashed: dashed));
    }
    if ((b.dy - y).abs() > 0.5) {
      prims.add(SldLine(b.dx, y, b.dx, b.dy,
          weight: _pipeWeight(e), role: role, layer: layer, dashed: dashed));
    }

    // B1 flow chevron — only where the solve confidently recorded the
    // direction (EdgeSizing.flowFromId); null ⇒ nothing (byte-identical).
    final flowFrom = sz?.flowFromId;
    if (flowFrom == e.fromId || (flowFrom != null && flowFrom == e.toId)) {
      _addFlowChevron(prims, Offset(a.dx, y), b,
          reversed: flowFrom == e.toId, role: role, layer: layer);
    }

    final fn = riserFunctionFor(network, e,
        downfeed: downfeed, flowFrom: flowFromByEdge);
    final tag = pipeTag(sz, e, function: fn, length: edgeLengths[e.id]);
    if (e.kind == EdgeKind.run &&
        plantIds.contains(e.fromId) &&
        plantIds.contains(e.toId)) {
      plantTexts.add(tag);
    }
    if (e.kind == EdgeKind.riser) {
      // Tag + riser id beside the vertical leg. Round 10
      // (mech-drawing-props-7) — the default slot sits INSIDE the upper
      // floor's band, a quarter band below its node: nodes sit at band
      // centres, so the old mid-point of two adjacent floors landed exactly on
      // the reserved floor datum and EVERY riser tag walked the ladder to a
      // leader.
      final midY = math.min(a.dy, b.dy) + bandH / 4;
      placer.place(b.dx + 6, midY, tag,
          size: 8,
          role: role,
          anchorX: b.dx,
          anchorY: midY,
          candidates: _riserLadder(tag));
      final rt = printsIdOn(e) ? tags[e.id] : null;
      if (rt != null) {
        placer.place(b.dx + 6, midY + 12, rt,
            size: 8,
            bold: true,
            role: role,
            anchorX: b.dx,
            anchorY: midY + 12,
            candidates: _riserLadder(rt));
      }
    } else {
      // Tag centred above the horizontal mid.
      final midX = (a.dx + b.dx) / 2;
      placer.place(midX - _labelWidth(tag, 8) / 2, y - 6, tag,
          size: 8,
          role: role,
          anchorX: midX,
          anchorY: y,
          candidates: _runLadder(tag),
          // Fix round 3 (O2) — a SHORT run (its tag wider than the drawn
          // run) is leadered to its tag.
          alwaysLead: _labelWidth(tag, 8) > (b.dx - a.dx).abs());
    }
  }

  var takeOffDrawn = false;
  // ── Nodes: the schematic symbol + the component / fixture label ─────────────
  // B1: a node with a component draws its REAL equipment glyph (the shared
  // plan-symbol library — one geometry with the plan exports), a fixture its
  // drop-triangle terminal; only a plain junction keeps the anonymous box.
  for (final n in nodes) {
    final p = posById[n.id]!;
    final role = _nodeRole(n);
    final c = n.component;
    final double labelInset;
    if (c != null) {
      prims.addAll(_withRole(
          planComponentPrims(c, cx: p.dx, cy: p.dy, size: _symbolSize), role));
      labelInset = _symbolSize / 2;
    } else if (n.role == NodeRole.fixture) {
      // A fixture drop terminal — the down-triangle marker.
      prims.addAll(_withRole(
          planFixturePrims(cx: p.dx, cy: p.dy, size: _nodeBox), role));
      labelInset = _nodeBox / 2;
    } else if (schematic) {
      // Consultant-draft round M (S2) — a bare junction is no box on a
      // schematic: the library take-off dot marks a real TEE only.
      // Round M fix (2026-11-28) — the dot needs three or more drawn edges:
      // a two-edge junction (a riser passing through, an elbow from a riser
      // into a run) and a free end draw nothing (the dot read as a branch
      // where nothing branches).
      final drawn = [
        for (final e in network.edges)
          if ((e.fromId == n.id || e.toId == n.id) && drawsEdge(e)) e
      ];
      if (drawn.length >= 3) {
        for (final q in symbolSldPrims(schematicSymbol(SchematicSymbol.takeOff),
            cx: p.dx, cy: p.dy, size: kRiserTakeOffSize)) {
          if (q is SldLine) {
            prims.add(SldLine(q.x1, q.y1, q.x2, q.y2,
                weight: SldWeight.thin, role: role));
          }
        }
        takeOffDrawn = true;
      }
      labelInset = _nodeBox / 2;
    } else {
      prims.add(SldRect(
          p.dx - _nodeBox / 2, p.dy - _nodeBox / 2, _nodeBox, _nodeBox,
          weight: SldWeight.thin, role: role));
      labelInset = _nodeBox / 2;
    }
    // drafting-7: a scheduled unit LEADS with its stable equipment TAG (the
    // same `equipmentNodeTags` number the plan + schedule carry) ahead of its
    // descriptive word, so the riser cross-references them without losing
    // what the unit is (`TK-01 Roof tank · 5 m3`, `P-02 Pump · 2.2 kW`).
    // B1 equipment-detail suffix (capacity / duty) — only when the app
    // supplied a real datum for this node ([nodeLabelText]).
    final label = nodeLabelText(n);
    if (label != null &&
        !earlyNamed.contains(n.id) &&
        !(rowPlant && plantIds.contains(n.id))) {
      if (plantIds.contains(n.id)) plantTexts.add(label);
      placer.place(p.dx + labelInset + 4, p.dy + 3, label,
          size: 8,
          role: role,
          anchorX: p.dx,
          anchorY: p.dy,
          candidates: _nodeLadder(label),
          anchorHalf: schematic ? labelInset : 0);
    }
  }

  // ── B1 detail callouts + system-notes block (drawn only when supplied) ──────
  // The callouts and (D4) the plant detail sit in a strip BELOW the floor
  // bands (clear of every band tag), so the placer never has to divert around
  // them; the bounds grow to include whatever was drawn.
  const maxX = contentMaxX;
  var extrasBottom = extrasTop;
  final extrasFrom = prims.length;

  if (detailCallouts && drawExtras) {
    if (waterFocus &&
        _emitPlantDetail(prims, network, plantLeft, extrasTop,
            hasRoof: plant.roof,
            hasGround: plant.ground,
            hasPump: plant.pump,
            plantNode: plantNode,
            moverVisible: nodeVisible,
            equipmentDetailByNodeId: equipmentDetailByNodeId,
            downfeed: downfeed,
            transferPumpNodeIds: transferPumpNodeIds,
            strings: strings)) {
      extrasBottom = math.max(extrasBottom, extrasTop + plantH);
    }
    // Reference detail callouts, bottom-centre of the band — each drawn ONLY
    // when the network actually carries the assembly's key device (G7/G4,
    // mirroring the plant detail's has()-gating): the WATER METER / PRV SET
    // (clean water), the FLOOR DRAIN / VTR (drainage/vent). A project without a
    // device shows neither box (honesty — no boilerplate detail masquerading as
    // an as-designed assembly). The present boxes are centred as a group so a
    // lone detail still reads balanced; the combined view shows every applicable
    // box in one row. (The rects were computed + reserved above.)
    if (detailBoxes.isNotEmpty) {
      var bx = calloutX0;
      for (final (title, items) in detailBoxes) {
        _emitDetailBox(prims, bx, extrasTop, title, items);
        bx += _calloutW + 16;
      }
      extrasBottom = math.max(extrasBottom, extrasTop + _calloutH);
    }
  }
  if (showNotes) {
    // The KETERANGAN system-notes block, bottom-RIGHT (the renderers stamp the
    // page-fixed title block below/beside it in page space).
    const left = notesLeft;
    prims.add(SldRect(left, notesTop, _notesW, notesH, weight: SldWeight.thin));
    prims.add(SldLabel(left + 6, notesTop + 12, strings.header(DwgText.notes),
        size: 7, bold: true));
    var y = notesTop + 24.0;
    for (final line in notes) {
      prims.add(SldLabel(left + 6, y, line, size: 7));
      y += _notesLineH;
    }
    extrasBottom = math.max(extrasBottom, notesTop + notesH);
  }

  // Drawing review R2 — the extras-only continuation sheet: the plant
  // detail, reference callouts and notes of the lowest-floor page, lifted to
  // the top of their own sheet (the bands, tags and key table stay on the
  // floor page).
  if (extras == MechRiserExtras.only) {
    final dy = _topPad - extrasTop;
    final moved = [
      for (final p in prims.sublist(extrasFrom)) _shiftY(p, dy),
    ];
    return SldSheet(
      prims: moved,
      minX: 0,
      minY: 0,
      maxX: maxX,
      maxY: extrasBottom == extrasTop ? _topPad + 12 : extrasBottom + dy + 12,
      legend: _fittingLegend(network, focus, moved, language),
      supplyNote: supplyNote,
    );
  }

  // Drawing-review D5 — the KETERANGAN PIPA / PIPE KEY table of every keyed
  // tag, below the extras strip, on THIS sheet.
  // Consultant-draft round M (S3) — the riser id bubbles, LAST: after every
  // tag, so a bubble displaces nothing into a key. A run with no bubble slot
  // is reported ([_riserIdFallbacks]); the wrapper re-draws the page with its
  // id placed the classic way ([classicIdEdges]); a run still without a
  // bubble then prints its id here, once, never dropped.
  if (schematic) {
    final failed = _placeRiserBubbles(
      network: network,
      tags: tags,
      posById: posById,
      nodeById: {for (final n in allVisible) n.id: n},
      bandsTop: _topPad,
      bandsBottom: _topPad + roofH + bandCount * bandH,
      runY: runY,
      drawsEdge: drawsEdge,
      placer: placer,
      prims: prims,
      stubPrims: stubPrims,
      skipEdges: classicIdEdges,
    );
    for (final run in failed) {
      final (x, y, id) = run.idSlot;
      placer.place(x + 6, y, id,
          size: 8,
          bold: true,
          anchorX: x,
          anchorY: y,
          candidates: _riserLadder(id));
      lateFallbackEdges.addAll(run.edgeIds);
    }
  }
  final keyRows = placer.keyRows();
  if (keyRows.isNotEmpty) {
    final top = extrasBottom == extrasTop ? extrasTop : extrasBottom + 16;
    extrasBottom = emitMechRiserKeyTable(prims,
        rows: keyRows,
        left: 8,
        top: top,
        maxRight: contentMaxX,
        language: language);
  }

  // ── Bounds ──────────────────────────────────────────────────────────────────
  final maxY = extrasBottom == extrasTop ? extrasTop : extrasBottom + 12;
  final sheet = SldSheet(
    prims: prims,
    minX: 0,
    minY: 0,
    maxX: maxX,
    maxY: maxY,
    legend: [
      ..._fittingLegend(network, focus, prims, language),
      // Consultant-draft round M (S1) — the level datum every schematic
      // floor line carries, keyed by its library swatch.
      if (schematic)
        SldLegendEntry(
            kLegendSymbolCode, strings.nameOfKey(DwgText.legendLevelDatum),
            symbolKey: schematicSymbolKey(SchematicSymbol.levelDatum)),
      // Consultant-draft round M (S2) — the take-off dot, when one is drawn.
      if (takeOffDrawn)
        SldLegendEntry(
            kLegendSymbolCode, strings.nameOfKey(DwgText.legendTakeOff),
            symbolKey: schematicSymbolKey(SchematicSymbol.takeOff)),
    ],
    supplyNote: supplyNote,
    overlapCount: placer.unresolvedCount,
    keyCount: placer.keyOf.length,
    plantKeyCount: placer.keyOf.keys.where(plantTexts.contains).length,
    riserJogCount: riserJogs,
    riserJogEdgeIds: riserJogIds,
    glyphClashCount: _glyphClashes([
      for (final n in nodes)
        (
          posById[n.id]!,
          (n.component != null ? _symbolSize : _nodeBox) / 2,
        ),
    ]),
  );
  if (lateFallbackEdges.isNotEmpty)
    _riserIdFallbacks[sheet] = lateFallbackEdges;
  return sheet;
}

/// Consultant-draft round M (S1) — the paper size of the level-datum mark
/// ([SchematicSymbol.levelDatum]) on a schematic riser, drawing units.
const double kRiserLevelDatumSize = 8;

/// Consultant-draft round M — the blank code of a legend SYMBOL row: room
/// for the swatch the renderer draws in its place.
const String kLegendSymbolCode = '     ';

/// Consultant-draft round M (S2) — the take-off dot's box (drawing units):
/// a 0.6-wide solid dot in it is 6 units across (the reserved ±3).
const double kRiserTakeOffSize = 10;

/// Round N-3 fix — the x step between the phantoms of a column-split part 2
/// (drawing units): wider than a run's stroke plus the tag clearance.
const double kRiserPhantomPitch = 10;

/// Consultant-draft round M (S1) — a schematic level tag's offsets above its
/// floor line (drawing units): the left name's baseline, the FFL's baseline
/// (both sides), the left wrap pitch, and the right tag's line pitch at the
/// size the plot fit may grow it to (the 7 pt floor at a ~0.5 plot scale).
const double kRiserLevelNameDrop = 20;
const double kRiserLevelFflDrop = 5;
const double kRiserLevelLinePitch = 15;
const double kRiserRightTagGrowPitch = 15;

/// The right edge of the schematic level-tag column (the left gutter less
/// the datum's clearance): no movable tag is placed in it.
const double kRiserLevelGutterRight = _gutterW - 12 - kRiserLevelDatumSize / 2;

/// The gap between a right-hand level tag's name and its FFL.
const String kRiserLevelTagGap = '   ';

/// Consultant-draft round M (S1) — the widest a right-hand level tag runs
/// on one line before its name wraps upward: the fan column plus a quarter
/// of the draw band.
const double kRiserRightTagMaxW = _fanColW + _drawW / 4;

/// Consultant-draft round M (S1) — [text] word-wrapped to [maxW] at [size]
/// ([_labelWidth]); a word wider than [maxW] stays whole on its own line,
/// so nothing is dropped or cut. Pure.
List<String> _wrapWords(String text, double size, double maxW) {
  final words = text.split(' ').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return [text];
  final lines = <String>[];
  var cur = '';
  for (final w in words) {
    final cand = cur.isEmpty ? w : '$cur $w';
    if (cur.isNotEmpty && _labelWidth(cand, size) > maxW) {
      lines.add(cur);
      cur = w;
    } else {
      cur = cand;
    }
  }
  lines.add(cur);
  return lines;
}

/// Consultant-draft round M (S1) — the level datum ([SchematicSymbol
/// .levelDatum], the library's one geometry) with its apex on the floor line
/// at ([x], [lineY]), on the annotation pen; reserved as a glyph.
void _emitLevelDatum(
    List<SldPrim> prims, _LabelPlacer placer, double x, double lineY) {
  const size = kRiserLevelDatumSize;
  // The apex is the box point (0.5, 0.9): 0.4 x size below the centre.
  final cy = lineY - 0.4 * size;
  for (final p in symbolSldPrims(schematicSymbol(SchematicSymbol.levelDatum),
      cx: x, cy: cy, size: size)) {
    if (p is SldLine) {
      prims.add(SldLine(p.x1, p.y1, p.x2, p.y2, annotation: true));
    }
  }
  placer.reserveGlyph(x - size / 2, cy - size / 2, x + size / 2, cy + size / 2);
}

/// Consultant-draft round M (S1) — the schematic riser's floor lines and level
/// tags. Each floor (and the ATAP roof) line runs from the sheet's left edge
/// (x 8) to the content edge; the LEFT tag hangs from it (name 10 pt bold
/// above the FFL, `BAGIAN n/2` above a column-split part); the RIGHT tag is
/// one line right-aligned to the content edge (bold name, an 8-unit gap, the
/// FFL; the name alone when the building is unknown), its name wrapped
/// upward when the line would pass [kRiserRightTagMaxW]; a level datum sits
/// at the gutter edge and left of the right tag. Every label is reserved
/// BEFORE any movable tag. [rightTagTop] receives each floor's right-tag top
/// (the BRANCHES column ends above it).
void _emitSchematicLevels({
  required List<SldPrim> prims,
  required _LabelPlacer placer,
  required DrawingStrings strings,
  required BuildingLevels? building,
  required bool roofBand,
  required double roofLineY,
  required int loFloor,
  required int hiFloor,
  required double Function(int) bandTop,
  required double bandH,
  required bool plantPage,
  required int? partOf,
  required Map<int, double> rightTagTop,
}) {
  const contentMaxX = _gutterW + _drawW + _fanColW;
  double level(double lineY, String name, String? ffl,
      {required bool hard, int? part}) {
    prims.add(SldLine(8, lineY, contentMaxX, lineY, weight: SldWeight.thin));
    placer.reserveLine(8, lineY, contentMaxX, lineY);
    if (hard) {
      placer.reserveHardBox(
          _gutterW, lineY - 0.25, _gutterW + _drawW, lineY + 0.25);
    }
    // Left: the name hangs from the line, wrapped upward to stay clear of
    // the gutter datum; the FFL right under it, just above the line. The
    // pitches leave room for the plot fit to grow both to the 7 pt floor.
    const leftMaxW = _gutterW - 12 - kRiserLevelDatumSize / 2 - 4 - 8;
    final leftLines = _wrapWords(name, 10, leftMaxW);
    var ly = lineY - kRiserLevelNameDrop;
    for (final l in leftLines.reversed) {
      placer.reserve(SldLabel(8, ly, l, size: 10, bold: true));
      ly -= kRiserLevelLinePitch;
    }
    if (ffl != null) {
      placer.reserve(SldLabel(8, lineY - kRiserLevelFflDrop, ffl,
          size: 8, role: SldRole.source));
    }
    if (part != null) {
      placer.reserve(SldLabel(
          8, ly, strings.callout(DwgText.partOf, {'n': '$part', 'm': '2'}),
          size: 8, bold: true));
    }
    _emitLevelDatum(prims, placer, _gutterW - 12, lineY);
    // Right: the datum at the line's end, the tag right-aligned before it on
    // ONE line (name, a gap, the FFL), growing LEFT into the drawing when
    // the plot fit enlarges it ([SldLabel.growLeft]).
    const datumX = contentMaxX - 4 - kRiserLevelDatumSize / 2;
    _emitLevelDatum(prims, placer, datumX, lineY);
    const right = datumX - kRiserLevelDatumSize / 2 - 4;
    final tail = ffl == null ? '' : '$kRiserLevelTagGap$ffl';
    final one = '$name$tail';
    final lines = _labelWidth(one, 8) <= kRiserRightTagMaxW
        ? [one]
        : () {
            final w = _wrapWords(name, 8, kRiserRightTagMaxW);
            return [...w.take(w.length - 1), '${w.last}$tail'];
          }();
    var ry = lineY - kRiserLevelFflDrop;
    for (final l in lines.reversed) {
      final w = _labelWidth(l, 8);
      placer.reserve(
          SldLabel(right - w, ry, l, size: 8, bold: true, growLeft: true));
      ry -= kRiserRightTagGrowPitch;
    }
    // The tag's top at the size the plot fit may grow it to.
    return ry + kRiserRightTagGrowPitch - kRiserRightTagGrowPitch * 0.75;
  }

  if (roofBand) {
    level(roofLineY, strings.callout(DwgText.levelRoof),
        fflLabel(building!.roofElevation.meters),
        hard: false);
  }
  for (var f = loFloor; f <= hiFloor; f++) {
    final yBase = bandTop(f) + bandH - 1;
    final known = building != null && f < building.levelCount;
    final base = known
        ? building.floors[f].name
        : strings.note(DwgText.levelFallback, {'n': '${f + 1}'});
    // Drawing backlog I-2 — the plant split's own page is '<floor> - PLANT'.
    final name = plantPage
        ? strings.note(DwgText.levelPlantSuffix, {'name': base})
        : base;
    rightTagTop[f] = level(
        yBase, name, known ? fflLabel(building.elevationOf(f).meters) : null,
        hard: true, part: partOf);
    // The top of the left gutter keeps the classic level-tag clearance: a
    // movable tag (a continuation mark) parks there no more than it did when
    // the classic name / FFL sat there, so no tag it displaces is keyed.
    placer.reserveBox(
        8, bandTop(f) + 7, kRiserLevelGutterRight, bandTop(f) + 36);
  }
}

/// Consultant-draft round M (S3) — a riser id bubble's text size and the
/// size its radius is measured at: the id grows (about its centre) to the
/// 7 pt floor in the plot fit, so the circle is sized for a grown id (12:
/// the floor at a ~0.6 plot scale; at the tower's ~0.5 the id just meets
/// the circle) rather than for the drawn 10.
const double kRiserBubbleTextSize = 10;
const double kRiserBubbleGrowSize = 12;

/// The least vertical distance, in bubble radii, between a run's top and
/// bottom bubbles on one page (closer, the run keeps only the top one).
const double kRiserBubbleMinGapRadii = 6;

/// The step a riser bubble slides along its leg looking for a clear slot.
const double kRiserBubbleSlideStep = 6;

/// Round M fix (2026-11-28) — a riser bubble with no slot beside its leg
/// tries [kRiserBubbleLeaderSteps] further-out slots, each
/// [kRiserBubbleLeaderStep] drawing units out on a horizontal leader, before
/// its id falls back to text (at most 3 x 12 = 36 units, inside the 48-unit
/// key-leader reach, [kMechRiserMaxKeyLeaderLabelHeights] x 8).
const int kRiserBubbleLeaderSteps = 3;
const double kRiserBubbleLeaderStep = 12;

/// The radius of the bubble round riser id [id].
double riserBubbleRadius(String id) =>
    math.max(9.0, mechRiserLabelWidth(id, kRiserBubbleGrowSize) / 2 + 3);

/// Consultant-draft round M (S3) — one drawn vertical piece of a riser on a
/// page: its leg x, its top / bottom y, and per end the symbol half-extent
/// of the node there (null = a continuation end at the page edge).
class _RiserPiece {
  final String edgeId;
  final double x, top, bottom;
  final double? topHalf, bottomHalf;
  const _RiserPiece(this.edgeId, this.x, this.top, this.bottom, this.topHalf,
      this.bottomHalf);
}

/// Consultant-draft round M (S3) — place the riser id bubbles of a schematic
/// page, LAST (every tag is placed): each RUN of one riser id (riser edges
/// sharing the id, joined end to end through a shared node) gets a bubble at
/// the top and at the bottom of the part the page draws, the first legal of:
/// on the axis beyond a node end; in line in a continuation stub (the stub is
/// cut round it, [stubPrims]); beside the end, right, left; then beside the
/// leg sliding inward. Legal = inside the bands and clear of every label,
/// ink, leader and hard box. Returns the runs that got no bubble (their
/// edges and a classic id slot at the lowest drawn piece) — the caller
/// prints their id, never drops it. [skipEdges] (ids already placed the
/// classic way) get none. Deterministic (runs by least edge id).
List<({List<String> edgeIds, (double, double, String) idSlot})>
    _placeRiserBubbles({
  required Network network,
  required Map<String, String> tags,
  required Map<String, Offset> posById,
  required Map<String, NetNode> nodeById,
  required double bandsTop,
  required double bandsBottom,
  required double Function(NetEdge, Offset) runY,
  required bool Function(NetEdge) drawsEdge,
  required _LabelPlacer placer,
  required List<SldPrim> prims,
  required Map<String, (int, double, double, double)> stubPrims,
  Set<String> skipEdges = const {},
}) {
  double half(String id) {
    final n = nodeById[id];
    return (n != null && n.component != null ? _symbolSize : _nodeBox) / 2;
  }

  final idEdges = [
    for (final e in network.edges)
      if (e.kind == EdgeKind.riser &&
          tags[e.id] != null &&
          !skipEdges.contains(e.id))
        e
  ]..sort((a, b) => a.id.compareTo(b.id));
  final parent = <String, String>{for (final e in idEdges) e.id: e.id};
  String find(String x) {
    while (parent[x] != x) {
      x = parent[x]!;
    }
    return x;
  }

  final byNodeTag = <String, String>{};
  for (final e in idEdges) {
    for (final n in [e.fromId, e.toId]) {
      final k = '$n|${tags[e.id]}';
      final o = byNodeTag[k];
      if (o == null) {
        byNodeTag[k] = e.id;
        continue;
      }
      final ra = find(o), rb = find(e.id);
      if (ra == rb) continue;
      if (ra.compareTo(rb) < 0) {
        parent[rb] = ra;
      } else {
        parent[ra] = rb;
      }
    }
  }

  // The pieces each run draws on this page.
  final pieces = <String, List<_RiserPiece>>{};
  for (final e in idEdges) {
    if (!drawsEdge(e)) continue;
    final a = posById[e.fromId], b = posById[e.toId];
    _RiserPiece? piece;
    if (a != null && b != null) {
      final y0 = runY(e, a);
      final jog = (b.dx - a.dx).abs() >= 0.5;
      final h0 = jog ? 0.0 : half(e.fromId);
      final h1 = half(e.toId);
      piece = y0 <= b.dy
          ? _RiserPiece(e.id, b.dx, y0, b.dy, h0, h1)
          : _RiserPiece(e.id, b.dx, b.dy, y0, h1, h0);
    } else {
      final st = stubPrims[e.id];
      if (st == null) continue;
      final (_, x, y1, y2) = st;
      final here = a == null ? (b == null ? null : e.toId) : e.fromId;
      final top = math.min(y1, y2), bottom = math.max(y1, y2);
      // The node end of a stub is the one at the node's y.
      final hereY = here == null ? null : posById[here]!.dy;
      piece = _RiserPiece(
          e.id,
          x,
          top,
          bottom,
          here != null && (hereY! - top).abs() < 0.5 ? half(here) : null,
          here != null && (hereY! - bottom).abs() < 0.5 ? half(here) : null);
    }
    (pieces[find(e.id)] ??= []).add(piece);
  }

  final fallback =
      <({List<String> edgeIds, (double, double, String) idSlot})>[];
  // Round M fix (2026-11-28) — each stub's LIVE segments (prim indices): a
  // pass-through stub cut round two in-line bubbles splits the segment that
  // actually holds each gap (the second cut used to re-draw the first gap).
  final stubSegs = <int, List<int>>{};
  // The run's top / bottom piece: least top (greatest bottom), ties by x —
  // geometry only, never the edge order.
  _RiserPiece topOf(List<_RiserPiece> ps) => ps.reduce((p, q) =>
      q.top < p.top || (q.top == p.top && q.x < p.x) ? q : p);
  _RiserPiece bottomOf(List<_RiserPiece> ps) => ps.reduce((p, q) =>
      q.bottom > p.bottom || (q.bottom == p.bottom && q.x < p.x) ? q : p);
  // Round M fix — runs are placed in a GEOMETRIC order (top piece x, then
  // its top y, then the id text), so renaming edge ids never changes which
  // of two competing runs wins a slot.
  final runKeys = pieces.keys.toList()
    ..sort((a, b) {
      final ta = topOf(pieces[a]!), tb = topOf(pieces[b]!);
      var c = ta.x.compareTo(tb.x);
      if (c != 0) return c;
      c = ta.top.compareTo(tb.top);
      if (c != 0) return c;
      return tags[ta.edgeId]!.compareTo(tags[tb.edgeId]!);
    });
  for (final k in runKeys) {
    final ps = pieces[k]!;
    final id = tags[ps.first.edgeId]!;
    final r = riserBubbleRadius(id);
    final top = topOf(ps);
    final bottom = bottomOf(ps);
    var placed = 0;
    (double, double)? topAt;
    for (final (pc, isTop) in [(top, true), (bottom, false)]) {
      final yEnd = isTop ? pc.top : pc.bottom;
      final h = isTop ? pc.topHalf : pc.bottomHalf;
      final dir = isTop ? -1.0 : 1.0;
      final stub = stubPrims[pc.edgeId];
      // Round M fix (2026-11-28) — a bubble beside the leg is TANGENT to
      // it (a 1-unit gap) or tied to it by a short horizontal leader
      // (annotation pen), never floating where it reads against the
      // neighbouring riser; and the search runs on out to
      // [kRiserBubbleLeaderSteps] leader steps before the id falls back
      // to text.
      final hh = h ?? 0;
      final cands = <(double, double, bool)>[
        if (h != null) (pc.x, yEnd + dir * (h + 2 + r), false),
        if (h == null && stub != null && pc.bottom - pc.top >= 2 * r + 14)
          (pc.x, yEnd - dir * (r + 12), true),
        (pc.x + hh + 4 + r, yEnd, false),
        (pc.x - hh - 4 - r, yEnd, false),
        // Then beside the leg, sliding inward from the end along the piece
        // ([kRiserBubbleSlideStep]), right before left.
        for (var d = kRiserBubbleSlideStep;
            d <= pc.bottom - pc.top;
            d += kRiserBubbleSlideStep) ...[
          (pc.x + 1 + r, yEnd - dir * d, false),
          (pc.x - 1 - r, yEnd - dir * d, false),
        ],
        // Then further out on a leader, at the end, then along the leg.
        for (var k = 1; k <= kRiserBubbleLeaderSteps; k++) ...[
          (pc.x + hh + 4 + r + k * kRiserBubbleLeaderStep, yEnd, false),
          (pc.x - hh - 4 - r - k * kRiserBubbleLeaderStep, yEnd, false),
          for (var d = kRiserBubbleSlideStep;
              d <= pc.bottom - pc.top;
              d += kRiserBubbleSlideStep) ...[
            (pc.x + 1 + r + k * kRiserBubbleLeaderStep, yEnd - dir * d,
                false),
            (pc.x - 1 - r - k * kRiserBubbleLeaderStep, yEnd - dir * d,
                false),
          ],
        ],
      ];
      for (final (cx, cy, inLine) in cands) {
        final x0 = cx - r, y0 = cy - r, x1 = cx + r, y1 = cy + r;
        if (y0 < bandsTop || y1 > bandsBottom) continue;
        // The leader from the leg to the bubble's near edge, when the gap
        // is more than a hairline (a bubble on the axis needs none).
        final side = cx > pc.x + 0.5 ? 1.0 : (cx < pc.x - 0.5 ? -1.0 : 0.0);
        final edgeX = cx - side * r;
        // From the leg, or from the node symbol's edge level with it.
        final fromX = pc.x + side * ((cy - yEnd).abs() < 0.5 ? hh : 0);
        final leader = side != 0 && (edgeX - fromX) * side > 1.5
            ? (fromX, cy, edgeX, cy)
            : null;
        // A short run reads with ONE bubble: the bottom one is dropped
        // when it would sit within [kRiserBubbleMinGapRadii] radii of the
        // top one (two equal bubbles side by side read as two risers).
        if (topAt != null &&
            (cy - topAt.$2).abs() < kRiserBubbleMinGapRadii * r) {
          continue;
        }
        // In line, the own stub is cut round the bubble: not an obstacle;
        // beside, the bubble is tangent to its own leg (whose ink strip,
        // [_kInkHalfThickness] each side, it may touch).
        if (!placer.boxClear(x0, y0, x1, y1,
            ignoreInk: (pc.x, pc.top, pc.bottom))) {
          continue;
        }
        if (leader != null &&
            !placer.boxClear(math.min(leader.$1, leader.$3), cy - 0.5,
                math.max(leader.$1, leader.$3), cy + 0.5,
                ignoreInk: (pc.x, pc.top, pc.bottom))) {
          continue;
        }
        if (inLine) {
          final (idx, sx, _, _) = stub!;
          final segs = stubSegs[idx] ??= [idx];
          for (var j = 0; j < segs.length; j++) {
            final l = prims[segs[j]] as SldLine;
            final lo = math.min(l.y1, l.y2), hi = math.max(l.y1, l.y2);
            if (lo > y0 + 1e-9 || hi < y1 - 1e-9) continue;
            SldLine part(double from, double to) => SldLine(sx, from, sx, to,
                weight: l.weight,
                role: l.role,
                layer: l.layer,
                dashed: l.dashed,
                dashDot: l.dashDot);
            prims[segs[j]] = part(lo, y0);
            prims.add(part(y1, hi));
            segs.add(prims.length - 1);
            break;
          }
        }
        if (leader != null) {
          final (lx1, ly1, lx2, ly2) = leader;
          prims.add(SldLine(lx1, ly1, lx2, ly2,
              weight: SldWeight.thin, annotation: true));
          placer.reserveLeader(lx1, ly1, lx2, ly2);
        }
        prims.add(
            SldCircle(cx, cy, r, weight: SldWeight.thin, annotation: true));
        placer.reserveGlyph(x0, y0, x1, y1);
        final w = _labelWidth(id, kRiserBubbleTextSize);
        placer.reserve(SldLabel(
            cx - w / 2, cy + 0.36 * kRiserBubbleTextSize, id,
            size: kRiserBubbleTextSize, bold: true, growCentred: true));
        placed++;
        if (isTop) topAt = (cx, cy);
        break;
      }
    }
    if (placed == 0) {
      fallback.add((
        edgeIds: [for (final p in ps) p.edgeId],
        idSlot: (
          bottom.x,
          bottom.top + (bottom.bottom - bottom.top) / 4 + 12,
          id
        ),
      ));
    }
  }
  return fallback;
}

/// Consultant-draft round M — the pairs of node-symbol boxes (centre, half
/// extent) that intersect: [SldSheet.glyphClashCount]. Order-independent.
int _glyphClashes(List<(Offset, double)> boxes) {
  final sorted = [...boxes]
    ..sort((a, b) => (a.$1.dx - a.$2).compareTo(b.$1.dx - b.$2));
  var n = 0;
  for (var i = 0; i < sorted.length; i++) {
    final (p, h) = sorted[i];
    for (var j = i + 1; j < sorted.length; j++) {
      final (q, k) = sorted[j];
      if (q.dx - k >= p.dx + h - 1e-9) break;
      if ((q.dy - p.dy).abs() < h + k - 1e-9) n++;
    }
  }
  return n;
}

// ── Helpers ──────────────────────────────────────────────────────────────────

/// [p] moved by [dy] (drawing review R2 — the extras continuation sheet).
SldPrim _shiftY(SldPrim p, double dy) => switch (p) {
      final SldLine l => SldLine(l.x1, l.y1 + dy, l.x2, l.y2 + dy,
          weight: l.weight,
          role: l.role,
          layer: l.layer,
          dashed: l.dashed,
          dashDot: l.dashDot,
          annotation: l.annotation),
      final SldRect r =>
        SldRect(r.x, r.y + dy, r.w, r.h, weight: r.weight, role: r.role),
      final SldLabel t => SldLabel(t.x, t.y + dy, t.text,
          size: t.size, bold: t.bold, role: t.role),
      final SldCircle c => SldCircle(c.cx, c.cy + dy, c.r,
          weight: c.weight, role: c.role, annotation: c.annotation),
    };

/// Node ids kept when one system is focused — endpoints of that service's edges
/// (null ⇒ no filtering ⇒ the combined view). Mirrors the painter's filter.
/// Round 34 — a floor collapses its terminals of one service on the riser
/// sheet only beyond this many (a typical toilet with 2-3 diffusers / heads
/// keeps them drawn). A drafting threshold, not a code value.
const int kRiserTerminalCollapseMin = 3;

/// Round 34 — the terminal components a riser sheet may collapse into the
/// per-floor fan-out count: sprinkler heads and air terminals.
const Set<NodeComponent> kRiserCollapsibleTerminals = {
  NodeComponent.sprinklerHead,
  NodeComponent.supplyDiffuser,
  NodeComponent.linearDiffuser,
  NodeComponent.returnGrille,
  NodeComponent.exhaustGrille,
};

/// Round 34 (fire-hvac-drawings-riser-terminals-unreadable) — the network the
/// riser sheet DRAWS: on every (floor, service) carrying more than
/// [kRiserTerminalCollapseMin] [kRiserCollapsibleTerminals], those terminals
/// are removed, then every bare junction left dangling by that removal is
/// pruned back toward the riser — stopping at the floor TAKE-OFF (a node
/// whose only remaining neighbour is a riser end or a drawn component such as
/// a control valve / flow switch). Nothing else changes; a network with no
/// such floor is returned as is (identical). Pure.
Network collapseRiserTerminals(Network net) {
  final count = <(int, ServiceType), int>{};
  final serviceOf = <String, ServiceType>{};
  for (final e in net.edges) {
    for (final id in [e.fromId, e.toId]) {
      serviceOf.putIfAbsent(id, () => e.service);
    }
  }
  for (final n in net.nodes) {
    if (!kRiserCollapsibleTerminals.contains(n.component)) continue;
    final svc = serviceOf[n.id];
    if (svc == null) continue;
    final k = (n.floorIndex, svc);
    count[k] = (count[k] ?? 0) + 1;
  }
  final removed = <String>{
    for (final n in net.nodes)
      if (kRiserCollapsibleTerminals.contains(n.component) &&
          serviceOf[n.id] != null &&
          (count[(n.floorIndex, serviceOf[n.id]!)] ?? 0) >
              kRiserTerminalCollapseMin)
        n.id,
  };
  if (removed.isEmpty) return net;
  final byId = {for (final n in net.nodes) n.id: n};
  final riserEnds = <String>{
    for (final e in net.edges)
      if (e.kind == EdgeKind.riser) ...[e.fromId, e.toId],
  };
  // Fix round 6 (T3) — each collapsed (floor, service) group keeps ONE
  // representative terminal: the one fewest pipe hops from a riser end (then
  // the least id), with the pipe that reaches it, so the kind the BRANCHES
  // column counts (`Sprinkler head x6`) is DRAWN on the riser, its take-off
  // pipe tagged (`40-SP-BS`, keying the service in the legend). The top
  // floor of a sprinkler riser used to end in a bare junction square.
  final hops = <String, int>{for (final id in riserEnds) id: 0};
  final adjAll = <String, List<String>>{};
  for (final e in net.edges) {
    (adjAll[e.fromId] ??= []).add(e.toId);
    (adjAll[e.toId] ??= []).add(e.fromId);
  }
  final queue = (riserEnds.toList()..sort());
  for (var i = 0; i < queue.length; i++) {
    final id = queue[i];
    if (removed.contains(id)) continue; // never walk through a terminal
    final nb = (adjAll[id] ?? const <String>[]).toList()..sort();
    for (final o in nb) {
      if (hops.containsKey(o)) continue;
      hops[o] = hops[id]! + 1;
      queue.add(o);
    }
  }
  final rep = <(int, ServiceType), String>{};
  for (final id in (removed.toList()..sort())) {
    // A group no riser reaches (a horizontal duct from a floor unit) keeps
    // its least id.
    final h = hops[id] ?? 1 << 30;
    final k = (byId[id]!.floorIndex, serviceOf[id]!);
    final cur = rep[k];
    if (cur == null || h < (hops[cur] ?? 1 << 30)) rep[k] = id;
  }
  removed.removeAll(rep.values);
  List<String> neighbours(String id) => [
        for (final e in net.edges)
          if (e.fromId == id && !removed.contains(e.toId))
            e.toId
          else if (e.toId == id && !removed.contains(e.fromId))
            e.fromId,
      ];
  bool keepsTakeOff(String id) {
    final n = byId[id];
    return n == null || riserEnds.contains(id) || n.component != null;
  }

  // Prune dangling bare junctions that touched a removed node, iteratively,
  // in id order (deterministic).
  var frontier = <String>{
    for (final e in net.edges)
      if (removed.contains(e.fromId) && !removed.contains(e.toId))
        e.toId
      else if (removed.contains(e.toId) && !removed.contains(e.fromId))
        e.fromId,
  };
  while (frontier.isNotEmpty) {
    final next = <String>{};
    for (final id in frontier.toList()..sort()) {
      if (removed.contains(id)) continue;
      final n = byId[id];
      if (n == null || n.component != null || riserEnds.contains(id)) {
        continue;
      }
      if (n.role != NodeRole.main) continue;
      final nb = neighbours(id);
      if (nb.length > 1) continue;
      // The floor take-off: the stub into a riser end / a drawn device stays.
      if (nb.length == 1 && keepsTakeOff(nb.single)) continue;
      removed.add(id);
      next.addAll(nb);
    }
    frontier = next;
  }
  return Network(
    nodes: [
      for (final n in net.nodes)
        if (!removed.contains(n.id)) n
    ],
    edges: [
      for (final e in net.edges)
        if (!removed.contains(e.fromId) && !removed.contains(e.toId)) e
    ],
  );
}

Set<String>? _focusedNodeIds(Network network, ServiceType? focus) {
  if (focus == null) return null;
  final ids = <String>{};
  for (final e in network.edges) {
    if (e.service == focus) {
      ids
        ..add(e.fromId)
        ..add(e.toId);
    }
  }
  return ids;
}

/// The industry pipe tag `SIZE-SERVICE-MATERIAL[-FUNCTION][ - x.x m]`; a round
/// air duct reads `O<mm>` (ASCII), a rectangular one `<W>x<H>`. A null sizing falls back to a service-only
/// tag. [length] (N6), when non-null and positive, appends the run/riser length
/// as ` - x.x m` (a §10 metre figure — take-off / prefab data); null ⇒ no
/// suffix.
String _pipeTag(EdgeSizing? s, NetEdge edge,
    {RiserFunction? function, Length? length, bool airCode = false}) {
  final code = riserServiceCode(edge.service);
  String tag;
  if (s == null) {
    tag = code;
  } else {
    final mm = s.diameter.inMillimeters.round();
    if (s.service.regime == FlowRegime.air) {
      // A rectangular duct prints its real W x H — its `diameter` is only the
      // circular EQUIVALENT (network_sizing), a round size that does not exist
      // on site. Mirrors the plan exporters' `_sizeLabel` and the BOM.
      tag = s.isRectangular
          ? '${s.width!.inMillimeters.round()}x${s.height!.inMillimeters.round()}'
          : '\u00D8$mm'; // R5: real Ø (PDF WinAnsi 0xD8 / DXF %%c)
      // Round M fix — [airCode] (schematic sheets): `Ø500-SA`, `400x300-RA`.
      if (airCode) tag = '$tag-$code';
    } else {
      final base =
          '$mm-$code-${_pipeMaterialCode(edge.pipeProduct, edge.service)}';
      tag = function != null ? '$base-${function.code}' : base;
    }
  }
  if (length != null && length.meters > 0) {
    tag = '$tag - ${planLengthLabel(length)}';
  }
  return tag;
}

/// Pipe material code — the edge's chosen product, else the conventional default
/// for the service (clean/hot water ⇒ PPR, drainage/vent/storm ⇒ PVC, fire ⇒
/// black steel). Mirrors the painter's `_pipeMaterialCode`.
String _pipeMaterialCode(PipeProduct? p, ServiceType s) {
  if (p != null) {
    return switch (p) {
      PipeProduct.pprPn10 ||
      PipeProduct.pprPn16 ||
      PipeProduct.pprPn20 =>
        'PPR',
      PipeProduct.pvcAw ||
      PipeProduct.pvcD ||
      PipeProduct.pvcJis ||
      PipeProduct.acousticPvc =>
        'PVC',
      PipeProduct.castIron => 'CI',
      PipeProduct.hdpe => 'HDPE',
    };
  }
  return switch (s) {
    ServiceType.coldWater || ServiceType.hotWater => 'PPR',
    ServiceType.drainage || ServiceType.vent || ServiceType.rainwater => 'PVC',
    ServiceType.fireSprinkler || ServiceType.fireHydrant => 'BS',
    _ => 'GI',
  };
}

/// A node's word on the riser: its component's name or its fixture's
/// (round N-3: in [strings]' language, the note rule).
String? _nodeLabel(NetNode node, DrawingStrings strings) {
  final c = node.component;
  if (c != null) return strings.componentNote(c);
  final f = node.fixture;
  if (f != null) return _fixtureLabel(f, strings);
  return null;
}

String _fixtureLabel(PlumbingFixture f, DrawingStrings strings) =>
    switch (f) {
      PlumbingFixture.waterClosetFlushValve ||
      PlumbingFixture.waterClosetFlushTank =>
        'WC',
      PlumbingFixture.urinalFlushTank ||
      PlumbingFixture.urinalFlushValve =>
        strings.note(DwgText.rsFxUrinal),
      PlumbingFixture.lavatory => strings.note(DwgText.rsFxLavatory),
      PlumbingFixture.shower => strings.note(DwgText.rsFxShower),
      PlumbingFixture.bathtub => strings.note(DwgText.rsFxBathtub),
      PlumbingFixture.kitchenSink => strings.note(DwgText.rsFxSink),
      PlumbingFixture.hoseBibb => strings.note(DwgText.rsFxHoseBibb),
    };

/// Plant / supply head (tanks, pumps) reads as the `source` role colour; an
/// ordinary node is `normal`.
SldRole _nodeRole(NetNode n) {
  switch (n.component) {
    case NodeComponent.roofTank:
    case NodeComponent.groundTank:
    case NodeComponent.pump:
    case NodeComponent.boosterSet:
      return SldRole.source;
    default:
      return SldRole.normal;
  }
}

/// Consultant-draft round B2 (2026-11-28) — the riser's two pipe tiers: a
/// RISER edge (and every pass-through / continuation / cut stub of one) is
/// [SldWeight.thick], every run [SldWeight.medium] (the thin bucket is the
/// datum weight). Presentation only — the weight feeds no clearance.
SldWeight _pipeWeight(NetEdge e) =>
    e.kind == EdgeKind.riser ? SldWeight.thick : SldWeight.medium;

/// A run/riser touching plant (tank/pump) is drawn in the `source` colour so the
/// supply spine reads clearly; everything else is `normal`.
SldRole _edgeRole(Network net, NetEdge e) {
  final a = net.nodeById(e.fromId);
  final b = net.nodeById(e.toId);
  bool plant(NetNode? n) =>
      n != null &&
      (n.component == NodeComponent.roofTank ||
          n.component == NodeComponent.groundTank ||
          n.component == NodeComponent.pump ||
          n.component == NodeComponent.boosterSet);
  return plant(a) || plant(b) ? SldRole.source : SldRole.normal;
}

/// The riser drawing's own ABBREVIATIONS, keyed only when a label on the sheet
/// actually uses them (drafting-8). Drafting-office vocabulary, not engineering
/// values, so no `// VERIFY`. Listed in the order the legend prints them.
const List<(String, DwgText)> _kRiserTagGlossary = [
  // Line codes beyond the service codes.
  ('HWR', DwgText.rsLgHwr),
  // Pipe MATERIAL codes (the third token of a SIZE-SERVICE-MATERIAL tag).
  ('PPR', DwgText.rsLgPpr),
  ('PVC', DwgText.rsLgPvc),
  ('CI', DwgText.rsLgCi),
  ('HDPE', DwgText.rsLgHdpe),
  ('BS', DwgText.rsLgBs),
  ('GI', DwgText.rsLgGi),
  // Riser FUNCTION codes (the tag suffix; the code itself stays a token).
  ('GRAVITASI', DwgText.rsLgGravity),
  ('BOOSTER', DwgText.rsLgBooster),
  ('TRANSFER', DwgText.rsLgTransfer),
  // Fittings, valves and terminals drawn with a code.
  ('GV', DwgText.rsLgGateValve),
  ('U', DwgText.rsLgUnion),
  ('CV', DwgText.rsLgCheckValve),
  ('STR', DwgText.rsLgStrainer),
  ('PRV', DwgText.rsLgPrv),
  ('WM', DwgText.rsLgWaterMeter),
  ('AAV', DwgText.rsLgAirVent),
  ('FJ', DwgText.rsLgFlexJoint),
  ('FD', DwgText.rsLgFloorDrain),
  ('CO', DwgText.rsLgCleanout),
  ('VTR', DwgText.rsLgVtr),
];

/// Round N-3 — the riser glossary's codes in print order (the codes stay
/// tokens in every language; only the meanings are keyed).
List<String> get kRiserTagGlossaryCodes =>
    [for (final (c, _) in _kRiserTagGlossary) c];

/// The KETERANGAN device legend, built from what the sheet DRAWS (drafting-8):
/// the service codes present on the (focused) network, then each abbreviation
/// of [_kRiserTagGlossary] that some label on the sheet uses (a pipe tag's
/// material and function codes, the HWR return, the fitting codes of the
/// detail callouts…), then a riser-tag key when riser ids (`CW-R1`) are drawn.
/// A code the sheet never prints is not keyed, and nothing it prints is left
/// unexplained.
List<SldLegendEntry> _fittingLegend(Network network, ServiceType? focus,
    List<SldPrim> prims, DrawingLanguage language) {
  final out = <SldLegendEntry>[];
  final strings = DrawingStrings(language);
  // Service codes present (the focus, or every service that has an edge).
  final services = <ServiceType>{
    for (final e in network.edges)
      if (focus == null || e.service == focus) e.service,
  };
  // Every token any label prints (split on spaces, hyphens, the middle dot and
  // brackets — a tag `32-CW-PPR-BOOSTER - 4.0 m` yields CW / PPR / BOOSTER).
  final tokens = <String>{
    for (final p in prims)
      if (p is SldLabel) ...p.text.split(RegExp(r'[\s\-\u00B7/()]+')),
  };
  // Round 10 (mech-drawing-props-8) — a service code is keyed only when some
  // label actually PRINTS it (air tags print `Ø300` / `WxH`, no code, so an
  // air service with no `SA-R1` riser id earns no key).
  for (final s in ServiceType.values) {
    if (services.contains(s) && tokens.contains(riserServiceCode(s))) {
      out.add(SldLegendEntry(
          riserServiceCode(s), strings.serviceName(s)));
    }
  }
  final keyed = {for (final e in out) e.code};
  for (final (code, meaning) in _kRiserTagGlossary) {
    if (tokens.contains(code) && keyed.add(code)) {
      out.add(SldLegendEntry(code, strings.note(meaning)));
    }
  }
  // Fix round 6 (C5) — the '(auto)' capacity mark is defined on EVERY page
  // that prints it (it used to be explained only in the notes of the
  // extras page, while the tag rode another page).
  if (prims.any((p) => p is SldLabel && p.text.contains(kAutoMark))) {
    out.add(SldLegendEntry(kAutoMark, strings.note(DwgText.autoMarkMeaning)));
  }
  // A riser id (`CW-R1`) keys with the first one the sheet prints.
  final riserId = RegExp(r'^[A-Z]+-R\d+$');
  for (final p in prims) {
    if (p is SldLabel && riserId.hasMatch(p.text)) {
      out.add(SldLegendEntry(p.text, strings.note(DwgText.rsLgRiserTag)));
      break;
    }
  }
  return out;
}

/// Re-colour a symbol-library prim list with [role] (the plan-symbol library
/// emits geometry-only prims; the riser drawing owns the plant/source split).
/// Normal role passes the list through untouched.
List<SldPrim> _withRole(List<SldPrim> prims, SldRole role) {
  if (role == SldRole.normal) return prims;
  return [
    for (final p in prims)
      switch (p) {
        final SldLine l => SldLine(l.x1, l.y1, l.x2, l.y2,
            weight: l.weight,
            role: role,
            layer: l.layer,
            dashed: l.dashed,
            dashDot: l.dashDot,
            annotation: l.annotation),
        final SldRect r =>
          SldRect(r.x, r.y, r.w, r.h, weight: r.weight, role: role),
        final SldCircle c => SldCircle(c.cx, c.cy, c.r,
            weight: c.weight, role: role, annotation: c.annotation),
        final SldLabel lb => SldLabel(lb.x, lb.y, lb.text,
            size: lb.size, bold: lb.bold, role: role),
      },
  ];
}

/// A small 3-line flow chevron (two arrowhead legs + a short shaft) on the
/// edge's L-route, pointing WITH the solved flow. The chevron rides the longer
/// leg (horizontal preferred) at its 2/3 point measured from the flow's start
/// of that leg. [reversed] flips the direction (flow enters at the edge's `to`
/// endpoint). Read-only drawing of the solve's own orientation — never a guess.
void _addFlowChevron(
  List<SldPrim> prims,
  Offset a,
  Offset b, {
  required bool reversed,
  required SldRole role,
  String? layer,
}) {
  // L-route legs: horizontal a→corner at y=a.dy, vertical corner→b at x=b.dx.
  final hLen = (b.dx - a.dx).abs();
  final vLen = (b.dy - a.dy).abs();
  if (hLen < 24 && vLen < 24) return; // too short to carry a readable chevron
  final double px, py, ux, uy;
  if (hLen >= vLen) {
    // Along the horizontal leg, 2/3 from the flow's entry end.
    final startX = reversed ? b.dx : a.dx;
    final endX = reversed ? a.dx : b.dx;
    px = startX + (endX - startX) * (2 / 3);
    py = a.dy;
    ux = endX >= startX ? 1 : -1;
    uy = 0;
  } else {
    // Along the vertical leg, 2/3 from the flow's entry end.
    final startY = reversed ? b.dy : a.dy;
    final endY = reversed ? a.dy : b.dy;
    px = b.dx;
    py = startY + (endY - startY) * (2 / 3);
    ux = 0;
    uy = endY >= startY ? 1 : -1;
  }
  // Perpendicular unit.
  final wx = -uy, wy = ux;
  const legBack = 7.0, halfSpread = 3.5, shaft = 8.0;
  final tipX = px + ux * 4, tipY = py + uy * 4;
  prims
    ..add(SldLine(tipX - ux * shaft, tipY - uy * shaft, tipX, tipY,
        weight: SldWeight.thin, role: role, layer: layer))
    ..add(SldLine(tipX, tipY, tipX - ux * legBack + wx * halfSpread,
        tipY - uy * legBack + wy * halfSpread,
        weight: SldWeight.thin, role: role, layer: layer))
    ..add(SldLine(tipX, tipY, tipX - ux * legBack - wx * halfSpread,
        tipY - uy * legBack - wy * halfSpread,
        weight: SldWeight.thin, role: role, layer: layer));
}

// ── B1 detail callouts (export analogues of the canvas H101 details) ─────────

/// One bordered DETAIL box with a title + a left→right row of valve/meter
/// glyphs joined by a run line, each with its ASCII abbrev beneath — the export
/// analogue of the canvas `_drawDetailGlyphRow`. A generic REFERENCE assembly
/// (the abbrev names the real device; no claim about a specific drawn valve).
void _emitDetailBox(List<SldPrim> prims, double left, double top, String title,
    List<(NodeComponent?, String)> items) {
  prims.add(SldRect(left, top, _calloutW, _calloutH, weight: SldWeight.thin));
  prims.add(SldLabel(left + 6, top + 12, title, size: 7, bold: true));
  const gap = 36.0;
  final cy = top + 34.0;
  final firstCx = left + 18.0;
  final lastCx = firstCx + (items.length - 1) * gap;
  // The connecting run line spans the first and last glyph centres.
  prims.add(SldLine(
      firstCx - _calloutGlyph / 2, cy, lastCx + _calloutGlyph / 2, cy,
      weight: SldWeight.thin));
  for (var i = 0; i < items.length; i++) {
    final (component, abbrev) = items[i];
    final cx = firstCx + i * gap;
    if (component == null) {
      prims.addAll(unionMarkPrims(cx: cx, cy: cy, size: _calloutGlyph));
    } else {
      prims.addAll(
          planComponentPrims(component, cx: cx, cy: cy, size: _calloutGlyph));
    }
    prims.add(SldLabel(
        cx - _labelWidth(abbrev, 7) / 2, cy + _calloutGlyph / 2 + 10, abbrev,
        size: 7));
  }
}

/// Round 15 (drafting-visual-2-6) — the pipe UNION mark: two short parallel
/// bars ACROSS the run (the drafting convention for a union / coupling), pure
/// [SldLine] prims so PDF / DXF / canvas draw it alike. Never a valve glyph.
List<SldPrim> unionMarkPrims(
    {required double cx, required double cy, required double size}) {
  final half = size * 0.38;
  const dx = 2.0;
  return [
    SldLine(cx - dx, cy - half, cx - dx, cy + half, weight: SldWeight.medium),
    SldLine(cx + dx, cy - half, cx + dx, cy + half, weight: SldWeight.medium),
  ];
}

/// The PUMP-SET / ROOF-TANK plant detail (H101 top-right convention), emitted
/// in a right margin column: a roof-tank glyph + its real capacity, a
/// booster-pump glyph + its real duty, a connecting leg and the GRAVITASI /
/// TRANSFER / BOOSTER leg labels. Drawn ONLY when [network] actually carries a
/// roof-tank / ground-tank / pump / booster set (returns false ⇒ nothing
/// emitted); the capacity/duty text appears only when [equipmentDetailByNodeId]
/// supplies it (honesty: absent data ⇒ omitted). Mirrors the canvas
/// `_paintPlantDetail`.
bool _emitPlantDetail(
  List<SldPrim> prims,
  Network network,
  double left,
  double top, {
  required bool hasRoof,
  required bool hasGround,
  required bool hasPump,
  required bool Function(NetNode) plantNode,
  required bool Function(NetNode) moverVisible,
  required Map<String, String> equipmentDetailByNodeId,
  required bool downfeed,
  Set<String> transferPumpNodeIds = const {},
  DrawingStrings strings = const DrawingStrings(),
}) {
  // Round 32 (riser-drawings-4-2) — only the DOMESTIC plant ([plantNode]).
  bool has(NodeComponent c) =>
      network.nodes.any((n) => n.component == c && plantNode(n));
  String? detailOf(NodeComponent c) {
    for (final n in network.nodes) {
      if (n.component != c || !plantNode(n)) continue;
      final d = equipmentDetailByNodeId[n.id];
      if (d != null) return d;
    }
    return null;
  }

  if (!hasRoof && !hasGround && !hasPump) return false;

  prims.add(SldRect(
      left,
      top,
      _plantW,
      _plantDetailH(network,
          ground: hasGround, pump: hasPump, include: moverVisible),
      weight: SldWeight.thin));
  prims.add(
      SldLabel(left + 6, top + 12, strings.callout(DwgText.rsPumpSetDetail),
          size: 7, bold: true));

  final cx = left + _plantW / 2;
  const glyph = 20.0;
  var y = top + 24.0;

  // ── ROOF TANK row (centred) with its real capacity + GRAVITASI leg label ─────
  double? roofBottom;
  if (hasRoof) {
    prims.addAll(_withRole(
        planComponentPrims(NodeComponent.roofTank,
            cx: cx, cy: y + glyph / 2, size: glyph),
        SldRole.source));
    final m3 = detailOf(NodeComponent.roofTank);
    prims.add(SldLabel(cx + glyph / 2 + 8, y + glyph / 2 + 3,
        _withValue(strings.callout(DwgText.rsRoofTank), m3),
        size: 7, role: SldRole.source));
    if (downfeed) {
      // Round 21 (riser-drafting-2-3) — GRAVITASI names the tank's gravity
      // OUTLET to the building, drawn as its OWN stub off the tank's left side
      // (out, then down) with the word beside it at the box edge — never on
      // the pump-to-tank leg at cx (that leg is the TRANSFER / booster
      // discharge, and it used to strike through the word).
      final outY = y + glyph / 2;
      final stubX = left + 24;
      prims
        ..add(SldLine(cx - glyph / 2, outY, stubX, outY,
            weight: SldWeight.thin, role: SldRole.source))
        ..add(SldLine(stubX, outY, stubX, y + glyph + 2,
            weight: SldWeight.thin, role: SldRole.source))
        ..add(SldLabel(left + 6, y + glyph + 12, 'GRAVITASI',
            size: 7, bold: true, role: SldRole.source));
    }
    roofBottom = y + glyph;
    y += glyph + 26;
  }

  // Round 21 (riser-drafting-2-7) — the GROUND TANK and its real capacity:
  // the H-101 pump-set detail shows the GWT -> pump -> (RT) chain.
  void groundTankRow(double gx, double gy) {
    prims.addAll(_withRole(
        planComponentPrims(NodeComponent.groundTank,
            cx: gx, cy: gy + glyph / 2, size: glyph),
        SldRole.source));
    final m3 = detailOf(NodeComponent.groundTank);
    prims.add(SldLabel(gx + glyph / 2 + 8, gy + glyph / 2 + 3,
        _withValue(strings.callout(DwgText.rsGroundTank), m3),
        size: 7, role: SldRole.source));
  }

  // ── PUMP row with the suction / discharge VALVE TRAIN (G3) ───────────────────
  // The pump sits centred, flanked by its real isolation / backflow train — the
  // suction leg (GV · STR · FJ) to the left, the discharge leg (FJ · CV · GV) to
  // the right — the most safety-critical assembly on an air-bersih riser, drawn
  // instead of a bare pump icon. Glyphs reuse the plan-symbol + flexible-joint
  // libraries; the abbrevs already sit in the KETERANGAN legend.
  if (hasPump) {
    final pumpC = has(NodeComponent.boosterSet)
        ? NodeComponent.boosterSet
        : NodeComponent.pump;
    final trainCy = y + glyph / 2;
    // Connecting leg down from the roof tank to the pump train.
    if (roofBottom != null) {
      prims.add(SldLine(cx, roofBottom, cx, trainCy - glyph / 2,
          weight: SldWeight.thin, role: SldRole.source));
    }
    const train = kPumpSetValveTrain;
    const gap = 30.0;
    const gl = 15.0;
    final firstCx = cx - (train.length - 1) / 2 * gap;
    // The connecting run line through the whole train.
    prims.add(SldLine(firstCx - gl / 2, trainCy,
        firstCx + (train.length - 1) * gap + gl / 2, trainCy,
        weight: SldWeight.thin, role: SldRole.source));
    for (var i = 0; i < train.length; i++) {
      final (token, abbrev) = train[i];
      final gx = firstCx + i * gap;
      final gp = token == 'PUMP'
          ? planComponentPrims(pumpC, cx: gx, cy: trainCy, size: gl + 4)
          : _pumpTrainGlyphPrims(token, gx, trainCy, gl);
      prims.addAll(_withRole(gp, SldRole.source));
      if (abbrev.isNotEmpty) {
        prims.add(SldLabel(
            gx - _labelWidth(abbrev, 7) / 2, trainCy + gl / 2 + 10, abbrev,
            size: 7, role: SldRole.source));
      }
    }
    // Duty caption(s) + the pump-leg function label, centred below the train.
    // Round 17 (report-recompute-2-transfer-pump-drawn-as-booster) — ONE
    // caption per drawn mover from the per-node duty map, a transfer pump
    // (ground tank -> roof tank) captioned 'TRANSFER PUMP', never 'BOOSTER'.
    var capY = trainCy + gl / 2 + 24;
    for (final cap in plantMoverCaptions(network,
        detailByNodeId: equipmentDetailByNodeId,
        transferPumpNodeIds: transferPumpNodeIds,
        include: moverVisible,
        language: strings.language)) {
      prims.add(SldLabel(cx - _labelWidth(cap, 7) / 2, capY, cap,
          size: 7, role: SldRole.source));
      capY += 12;
    }
    // TRANSFER (ground -> roof lift) only when BOTH tanks exist (the legend's
    // own definition, and riserFunctionFor's rule — Round 12 printed-parity-3:
    // an upfeed ground-tank booster was labelled TRANSFER); else BOOSTER
    // (pump-up) on upfeed. Mirrors the canvas leg labels.
    final leg =
        hasGround && hasRoof ? 'TRANSFER' : (!downfeed ? 'BOOSTER' : null);
    if (leg != null) {
      prims.add(SldLabel(cx - _labelWidth(leg, 7) / 2, capY, leg,
          size: 7, bold: true, role: SldRole.source));
      capY += 12;
    }
    if (hasGround) {
      // The suction leg drops from the train's inlet end to the tank below
      // the captions (left of them, so it crosses no text).
      final inletX = firstCx - gl / 2;
      final gy = capY - 2;
      prims.add(SldLine(inletX, trainCy, inletX, gy,
          weight: SldWeight.thin, role: SldRole.source));
      groundTankRow(inletX, gy);
    }
  } else if (hasGround) {
    groundTankRow(cx, y);
  }
  return true;
}

/// Round N-3 — a caption with its value (`TANGKI ATAP 10 m3`), or bare.
String _withValue(String caption, String? value) =>
    value != null ? '$caption $value' : caption;

/// The drawn domestic-water MOVERS (pump / booster set nodes on a cold-water
/// edge — never the fire pump or the HW circulator) the plant detail captions,
/// in a deterministic id order.
List<NetNode> _plantMovers(Network network) => [
      for (final n in network.nodes)
        if ((n.component == NodeComponent.pump ||
                n.component == NodeComponent.boosterSet) &&
            network
                .edgesAt(n.id)
                .any((e) => e.service == ServiceType.coldWater))
          n,
    ]..sort((a, b) => a.id.compareTo(b.id));

/// Round 17 (report-recompute-2-transfer-pump-drawn-as-booster) — the
/// pump-set detail's duty CAPTIONS, ONE per drawn domestic-water mover from
/// the per-node duty map ([detailByNodeId], the `riserEquipmentDetails` both
/// the canvas and the export read): `TRANSFER PUMP <kW>` for a node in
/// [transferPumpNodeIds] (ground tank -> roof tank), `BOOSTER PUMP <kW>`
/// otherwise. No domestic-water mover ⇒ NO caption (Round 32, riser-drawings-
/// 4-2: the old fallback captioned the first pump anywhere — a fire pump —
/// as the 'BOOSTER PUMP'). Shared by the export and the canvas Auto painter
/// (golden rule 5) so the two never disagree.
///
/// Round 32 r2 (riser-drawings-4-2/4-3) — [include] limits the captions to
/// the movers the sheet actually DRAWS (a per-service sheet passes its
/// focus-visibility test), so a hot-water sheet never captions a cold-water
/// booster it does not show. Null ⇒ every domestic mover.
List<String> plantMoverCaptions(
  Network network, {
  required Map<String, String> detailByNodeId,
  Set<String> transferPumpNodeIds = const {},
  bool Function(NetNode)? include,
  DrawingLanguage language = DrawingLanguage.english,
}) {
  final strings = DrawingStrings(language);
  final movers = [
    for (final m in _plantMovers(network))
      if (include == null || include(m)) m,
  ];
  return [
    for (final m in movers)
      () {
        final kw = detailByNodeId[m.id];
        final noun = strings.callout(transferPumpNodeIds.contains(m.id)
            ? DwgText.rsTransferPump
            : DwgText.rsBoosterPump);
        return kw != null ? '$noun $kw' : noun;
      }(),
  ];
}

/// The plant-detail box height: [_plantH], grown one caption row per mover
/// beyond the second (Round 17 — one duty caption per mover).
///
/// Round 21 — plus one tank row when a ground tank sits below the pump train.
///
/// Round 32 r2 — counts only the movers [include] admits (the same set the
/// captions print).
double _plantDetailH(Network network,
    {required bool ground,
    required bool pump,
    bool Function(NetNode)? include}) {
  final groundBelowTrain = ground && pump;
  final movers =
      _plantMovers(network).where((m) => include == null || include(m)).length;
  return _plantH +
      math.max(0, movers - 2) * 12.0 +
      (groundBelowTrain ? 36.0 : 0.0);
}

/// The glyph for one device in the pump-set valve TRAIN (G3): GV / STR / CV
/// reuse the plan-symbol library; FJ (flexible joint) is a standalone glyph.
/// Returns geometry-only prims centred on ([cx], [cy]); an unknown token ⇒
/// empty (never fabricates a device).
List<SldPrim> _pumpTrainGlyphPrims(
        String token, double cx, double cy, double size) =>
    switch (token) {
      'GV' =>
        planComponentPrims(NodeComponent.gateValve, cx: cx, cy: cy, size: size),
      'STR' =>
        planComponentPrims(NodeComponent.strainer, cx: cx, cy: cy, size: size),
      'CV' => planComponentPrims(NodeComponent.checkValve,
          cx: cx, cy: cy, size: size),
      'FJ' => planFlexibleJointPrims(cx: cx, cy: cy, size: size),
      _ => const [],
    };

/// The network's DRAINAGE EXIT node id (G4) — the point where the soil/waste
/// leaves the building. It is the lowest drainage-connected node, PREFERRING a
/// genuine outlet (a plain main/plant, not a fixture or a cleanout branch) and,
/// among equals, a leaf. Null when the network carries no drainage. Pure
/// bookkeeping — never fabricates a node.
String? _drainageExitNodeId(Network net) {
  final touching = <String>{};
  for (final e in net.edges) {
    if (e.service != ServiceType.drainage) continue;
    touching
      ..add(e.fromId)
      ..add(e.toId);
  }
  final nodes = <NetNode>[
    for (final id in touching)
      if (net.nodeById(id) != null) net.nodeById(id)!,
  ];
  if (nodes.isEmpty) return null;
  int drainDegree(String id) => net.edges
      .where((e) =>
          e.service == ServiceType.drainage && (e.fromId == id || e.toId == id))
      .length;
  bool poorExit(NetNode n) =>
      n.role == NodeRole.fixture || n.component == NodeComponent.cleanout;
  nodes.sort((a, b) {
    final byFloor = a.floorIndex.compareTo(b.floorIndex); // lowest floor first
    if (byFloor != 0) return byFloor;
    final byExit = (poorExit(a) ? 1 : 0).compareTo(poorExit(b) ? 1 : 0);
    if (byExit != 0) return byExit; // a real outlet before a fixture/cleanout
    final byDeg = drainDegree(a.id).compareTo(drainDegree(b.id)); // leaf first
    if (byDeg != 0) return byDeg;
    final byX = a.x.compareTo(b.x);
    return byX != 0 ? byX : a.id.compareTo(b.id);
  });
  return nodes.first.id;
}

/// G2: draw the HOT-WATER RECIRCULATION return leg(s) alongside the hot-water
/// supply riser(s) — a thinner DASHED `HWR` return riser, a down chevron (the
/// recirculation flow returning to the heater), and a recirc-pump glyph at the
/// loop base. Emits nothing when the focus hides hot water or the network has no
/// hot-water riser. Appends into [prims]; labels route through [placer].
void _emitHotWaterReturn(List<SldPrim> prims, Network network,
    Map<String, Offset> posById, _LabelPlacer placer, ServiceType? focus,
    {({
      int lo,
      int hi,
      double topY,
      double bottomY,
      Map<String, NetNode> byId,
      double Function(String) placeX,
    })? page,
    DrawingStrings strings = const DrawingStrings()}) {
  if (!(focus == null || focus == ServiceType.hotWater)) return;
  final layer = riserServiceCode(ServiceType.hotWater); // 'HW'
  const off = 12.0;
  // Round 32 (riser-drawings-4-1) — on a PAGE of a paginated set a hot-water
  // riser that crosses the page edge (one end off-page) or passes straight
  // through it (both ends off-page) still belongs to the stack: its
  // off-page end is clamped to the page's band edge, so the dashed return
  // leg runs edge-to-edge with the supply riser instead of stopping short.
  // Unpaginated ([page] null) ⇒ only risers with both ends drawn, exactly as
  // before (byte-identical).
  final segs = <({double x, double y1, double y2, bool clampedTop})>[];
  for (final e in network.edges) {
    if (e.service != ServiceType.hotWater || e.kind != EdgeKind.riser) {
      continue;
    }
    final a = posById[e.fromId];
    final b = posById[e.toId];
    if (a != null && b != null) {
      segs.add((x: b.dx, y1: a.dy, y2: b.dy, clampedTop: false));
      continue;
    }
    if (page == null) continue;
    final na = page.byId[e.fromId];
    final nb = page.byId[e.toId];
    if (na == null || nb == null) continue;
    final lo = math.min(na.floorIndex, nb.floorIndex);
    final hi = math.max(na.floorIndex, nb.floorIndex);
    if (hi < page.lo || lo > page.hi) continue;
    if (a == null && b == null) {
      final lower = na.floorIndex <= nb.floorIndex ? na : nb;
      segs.add((
        x: page.placeX(lower.id),
        y1: page.bottomY,
        y2: page.topY,
        clampedTop: true,
      ));
      continue;
    }
    final here = a ?? b!;
    final far = a == null ? na : nb;
    final up = far.floorIndex > page.hi;
    segs.add((
      x: here.dx,
      y1: here.dy,
      y2: up ? page.topY : page.bottomY,
      clampedTop: up,
    ));
  }
  // Round 26 (hot-water-2-phantom-hwr-leg-on-drawn-return) — ONE return leg
  // per hot-water riser STACK (risers sharing a column), never one per
  // storey segment (every per-floor segment used to repeat its own 'HWR').
  final stacks =
      <int, ({double x, double yTop, double yBot, bool clampedTop})>{};
  for (final sg in segs) {
    final key = sg.x.round();
    final yTop = math.min(sg.y1, sg.y2);
    final yBot = math.max(sg.y1, sg.y2);
    final cur = stacks[key];
    stacks[key] = cur == null
        ? (x: sg.x, yTop: yTop, yBot: yBot, clampedTop: sg.clampedTop)
        : (
            x: cur.x,
            yTop: math.min(cur.yTop, yTop),
            yBot: math.max(cur.yBot, yBot),
            clampedTop: cur.clampedTop || sg.clampedTop,
          );
  }
  for (final key in stacks.keys.toList()..sort()) {
    final st = stacks[key]!;
    final legX = st.x + off;
    final yTop = st.yTop;
    final yBot = st.yBot;
    // The parallel return riser — THINNER + DASHED (a hot-water return).
    prims.add(SldLine(legX, yTop, legX, yBot,
        weight: SldWeight.thin, layer: layer, dashed: true));
    placer.reserveLine(legX, yTop, legX, yBot);
    // The loop turn: tie the return top back to the supply riser leg — only
    // where the stack really ends (Round 32: a stack that continues onto the
    // page above closes its loop THERE, never at this page's top).
    if (!st.clampedTop) {
      prims.add(SldLine(st.x, yTop, legX, yTop,
          weight: SldWeight.thin, layer: layer, dashed: true));
      // Round 10 — the return leg + loop turn are ink tags divert around.
      placer.reserveLine(st.x, yTop, legX, yTop);
    }
    // A down chevron: recirculation flow returns to the heater.
    final midY = (yTop + yBot) / 2;
    prims
      ..add(SldLine(legX - 4, midY - 4, legX, midY,
          weight: SldWeight.thin, layer: layer))
      ..add(SldLine(legX + 4, midY - 4, legX, midY,
          weight: SldWeight.thin, layer: layer));
    placer.place(legX + 5, midY, 'HWR',
        size: 8,
        bold: true,
        anchorX: legX,
        anchorY: midY,
        candidates: _riserLadder('HWR'));
  }
  // The recirc pump glyph at the loop base — the lowest hot-water riser node
  // of the WHOLE network (Round 26, riser-drafting-3-6: a paginated page used
  // to take the lowest node among its OWN floors and print a phantom pump on
  // every upper page), drawn only on the page that holds it, and never beside
  // a pump / booster already drawn on the hot-water service.
  final hwPumpDrawn = network.nodes.any((n) =>
      (n.component == NodeComponent.pump ||
          n.component == NodeComponent.boosterSet) &&
      network.edgesAt(n.id).any((e) => e.service == ServiceType.hotWater));
  if (hwPumpDrawn) return;
  NetNode? lowest;
  for (final e in network.edges) {
    if (e.service != ServiceType.hotWater || e.kind != EdgeKind.riser) {
      continue;
    }
    for (final id in [e.fromId, e.toId]) {
      final n = network.nodeById(id);
      if (n == null) continue;
      if (lowest == null ||
          n.floorIndex < lowest.floorIndex ||
          (n.floorIndex == lowest.floorIndex &&
              n.id.compareTo(lowest.id) < 0)) {
        lowest = n;
      }
    }
  }
  final lp = lowest == null ? null : posById[lowest.id];
  if (lp != null) {
    final px = lp.dx + off;
    prims.addAll(planComponentPrims(NodeComponent.pump,
        cx: px, cy: lp.dy, size: _nodeBox + 4));
    const half = (_nodeBox + 4) / 2;
    placer.reserveGlyph(px - half, lp.dy - half, px + half, lp.dy + half);
    final hwrPump = strings.callout(DwgText.rsHwrPump);
    placer.place(px + (_nodeBox + 4) / 2 + 4, lp.dy + 3, hwrPump,
        size: 8,
        anchorX: px,
        anchorY: lp.dy,
        candidates: _nodeLadder(hwrPump));
  }
}

// ── Label collision avoidance (B5) ───────────────────────────────────────────

/// A label's collision box width — [mechRiserLabelWidth].
double _labelWidth(String text, double size) => mechRiserLabelWidth(text, size);

/// Right clearance added to every label's collision box, × size (Round 32):
/// two tags whose boxes merely touch would print as one token
/// ('CW-R1CW-R2'), so each box keeps a word gap of white space after it.
const double kMechRiserLabelClearance = 0.3;

/// Round 32 (riser-drawings-4-4) — the printed width of a riser label: the
/// base-14 HELVETICA advance widths ([helveticaTextWidth], the `/F1` font the
/// PDF prints with), with [kMechRiserLabelCharW] only as the per-character
/// fallback for a non-ASCII glyph. The old flat 0.6 × size per character
/// under-reserved uppercase tags by ~9 % ('CW-R1' at 8 = 24.0 reserved vs
/// 26.2 printed), so two tags the placer saw 2 units apart overlapped on
/// paper. Public so the collision tests size boxes with the SAME metric.
double mechRiserLabelWidth(String text, double size) {
  var w = 0.0;
  for (final c in text.codeUnits) {
    w += (c >= 0x20 && c <= 0x7e)
        ? helveticaTextWidth(String.fromCharCode(c), size)
        : size * kMechRiserLabelCharW;
  }
  return w;
}

/// Fix round 6 — work counters of the riser placer's obstacle index (the
/// guard test's operation count): [mechRiserObstacleTests] boxes the index
/// actually examined, [mechRiserObstacleScan] the boxes the old full scans
/// would have visited for the same queries.
int mechRiserObstacleTests = 0;
int mechRiserObstacleScan = 0;

/// Fix round 6 (2026-11-14) — the riser label placer's obstacle lists with a
/// uniform-grid spatial index. [near] yields every item whose bounding box
/// meets the query box (inclusive, with a hair of margin), in INSERTION
/// order: a cost loop over [near] visits exactly the items that can add to
/// it, in the order the full scan did, so every sum is bit-identical — the
/// skipped items each added exactly 0. The full scans made one M-201 build
/// O(slots x obstacles) (~1 s for the shophouse whole riser, times the
/// pitch / band escalation and the paginator's rebuilds).
class _RectIndex<T> extends Iterable<T> {
  static const double _cell = 32;
  static const double _hair = 1e-6;
  final List<T> _items = <T>[];
  final List<(double, double, double, double)> _boxes = [];
  final Map<int, List<int>> _grid = <int, List<int>>{};
  final List<int> _seen = <int>[];
  int _stamp = 0;

  @override
  Iterator<T> get iterator => _items.iterator;

  @override
  int get length => _items.length;

  static int _key(int cx, int cy) => (cx & 0xFFFFF) << 20 | (cy & 0xFFFFF);

  void _add(T item, double minX, double minY, double maxX, double maxY) {
    final i = _items.length;
    _items.add(item);
    _boxes.add((minX, minY, maxX, maxY));
    _seen.add(0);
    if (!(minX.isFinite && minY.isFinite && maxX.isFinite && maxY.isFinite)) {
      (_grid[_key(0x7FFFF, 0x7FFFF)] ??= <int>[]).add(i);
      return;
    }
    final x0 = (minX / _cell).floor(), x1 = (maxX / _cell).floor();
    final y0 = (minY / _cell).floor(), y1 = (maxY / _cell).floor();
    for (var gx = x0; gx <= x1; gx++) {
      for (var gy = y0; gy <= y1; gy++) {
        (_grid[_key(gx, gy)] ??= <int>[]).add(i);
      }
    }
  }

  /// Add a box item (a [_LabelRect]).
  void addRect(T item) {
    final r = item as _LabelRect;
    _add(item, r.minX, r.minY, r.maxX, r.maxY);
  }

  /// Add a segment item (x1, y1, x2, y2).
  void addSeg(T item) {
    final (x1, y1, x2, y2) = item as (double, double, double, double);
    _add(item, math.min(x1, x2), math.min(y1, y2), math.max(x1, x2),
        math.max(y1, y2));
  }

  /// Items whose box meets the segment's bounding box.
  Iterable<T> nearSeg(double x1, double y1, double x2, double y2) => near(
      math.min(x1, x2), math.min(y1, y2), math.max(x1, x2), math.max(y1, y2));

  /// Items whose box meets [minX]..[maxX] x [minY]..[maxY], in insertion
  /// order.
  List<T> near(double minX, double minY, double maxX, double maxY) {
    mechRiserObstacleScan += _items.length;
    if (_items.isEmpty) return const [];
    _stamp++;
    final hits = <int>[];
    void visit(List<int>? cell) {
      if (cell == null) return;
      for (final i in cell) {
        if (_seen[i] == _stamp) continue;
        _seen[i] = _stamp;
        mechRiserObstacleTests++;
        final (a, b, c, d) = _boxes[i];
        if (a <= maxX + _hair &&
            minX <= c + _hair &&
            b <= maxY + _hair &&
            minY <= d + _hair) {
          hits.add(i);
        }
      }
    }

    visit(_grid[_key(0x7FFFF, 0x7FFFF)]);
    if (!(minX.isFinite && minY.isFinite && maxX.isFinite && maxY.isFinite) ||
        (maxX - minX) / _cell * ((maxY - minY) / _cell) > _grid.length) {
      // A query wider than the index: scan every item instead.
      for (var i = 0; i < _items.length; i++) {
        if (_seen[i] == _stamp) continue;
        mechRiserObstacleTests++;
        final (a, b, c, d) = _boxes[i];
        if (a <= maxX + _hair &&
            minX <= c + _hair &&
            b <= maxY + _hair &&
            minY <= d + _hair) {
          hits.add(i);
        }
      }
    } else {
      final x0 = ((minX - _hair) / _cell).floor();
      final x1 = ((maxX + _hair) / _cell).floor();
      final y0 = ((minY - _hair) / _cell).floor();
      final y1 = ((maxY + _hair) / _cell).floor();
      for (var gx = x0; gx <= x1; gx++) {
        for (var gy = y0; gy <= y1; gy++) {
          visit(_grid[_key(gx, gy)]);
        }
      }
    }
    hits.sort();
    return [for (final i in hits) _items[i]];
  }
}

/// An axis-aligned label box in drawing space (baseline at [maxY], the text
/// rising to [minY]).
class _LabelRect {
  final double minX, minY, maxX, maxY;

  /// Fix round 4 (R2) — true for the drawn extent of a SYMBOL (an equipment
  /// glyph, a fixture terminal, a junction box): a key circle clears it by
  /// its full radius plus a gap, never the 0.85 r box a thin pipe gets.
  final bool glyph;
  const _LabelRect(this.minX, this.minY, this.maxX, this.maxY,
      {this.glyph = false});

  /// Fix round 4 (R2) — how far a circle of radius [r] about ([cx], [cy])
  /// reaches INTO this box (0 when the circle is clear of it).
  double circlePenetration(double cx, double cy, double r) {
    final dx = math.max(math.max(minX - cx, 0.0), cx - maxX);
    final dy = math.max(math.max(minY - cy, 0.0), cy - maxY);
    return math.max(r - math.sqrt(dx * dx + dy * dy), 0.0);
  }

  /// Round 29 — do the two label boxes FUSE (glyph bodies overlap: more than
  /// the descender allowance of a [size]-pt label vertically, more than a
  /// hairline horizontally)?
  bool fusesWith(_LabelRect o, double size) {
    final dx = math.min(maxX, o.maxX) - math.max(minX, o.minX);
    final dy = math.min(maxY, o.maxY) - math.max(minY, o.minY);
    return dx > _kFusedHairline && dy > _kDescenderFraction * size;
  }

  /// Overlap AREA with [o] (0 when disjoint) — used to pick the least-bad slot.
  double overlap(_LabelRect o) {
    final dx = math.min(maxX, o.maxX) - math.max(minX, o.minX);
    final dy = math.min(maxY, o.maxY) - math.max(minY, o.minY);
    return (dx <= 0 || dy <= 0) ? 0 : dx * dy;
  }
}

/// Greedy label placer: tracks every emitted label's box and, for a movable
/// tag, walks an offset ladder until it clears all placed boxes — falling back
/// to the LEAST-overlapping slot (a tag is the drawing's content: never dropped)
/// and adding a thin leader when the chosen slot is pulled far off its anchor.
/// Appends its output straight into the shared prim list. Deterministic given a
/// stable emission order.
class _LabelPlacer {
  final List<SldPrim> prims;

  /// Boxes of LABELS already on the sheet (fixed + placed movable tags).
  final _RectIndex<_LabelRect> _labels = _RectIndex<_LabelRect>();

  /// Boxes of reserved INK — pipe legs, equipment glyphs, bordered blocks.
  final _RectIndex<_LabelRect> _ink = _RectIndex<_LabelRect>();

  /// Leader segments already drawn (x1, y1, x2, y2) — Round 15: reserved so a
  /// later tag never lands on an earlier leader.
  final _RectIndex<(double, double, double, double)> _leaders =
      _RectIndex<(double, double, double, double)>();

  /// Round 17 (drafting-visual-3-6) — HARD obstacles a leader may never cross
  /// (the per-floor BRANCHES fan-out column): a tag parked on the far side of
  /// the column used to run its leader through the fan-out text.
  final _RectIndex<_LabelRect> _hard = _RectIndex<_LabelRect>();
  _LabelPlacer(this.prims);

  /// Drawing-review D5 — the keyed entries (text → key) of tags that found no
  /// legal slot, in key order; identical texts share one key.
  final Map<String, int> keyOf = <String, int>{};

  /// The level names each keyed text was tagged on (key table LEVEL column).
  final Map<String, List<String>> keyLevels = <String, List<String>>{};

  /// Drawing-review D5 — the level (floor) name of a sheet y, for the key
  /// table; null outside the floor bands.
  String? Function(double y)? levelAt;

  /// Drawing review S2 — the vertical span (top, bottom) of the floor band
  /// holding sheet y (null outside the bands): where a KEY ROW may run.
  ({double top, double bottom})? Function(double y)? bandSpanAt;

  /// Round 29 (drawings-3-1) — tags that could only be placed FUSED into
  /// another label (the least-cost fallback after every escape). Carried on
  /// the sheet ([SldSheet.overlapCount]) so the issued PDF / DXF prints the
  /// plan pipeline's overlap warning instead of looking clean.
  int unresolvedCount = 0;

  /// Round 34 — the floor band index of a sheet y (null outside the floor
  /// bands: the roof band, the gutter rows, the callouts). When set, a tag
  /// whose box centre lands in a different band than its anchor is counted
  /// in [unresolvedCount].
  int? Function(double y)? bandIndexAt;

  /// A label's box: cap height above the baseline PLUS a descender allowance
  /// of [_kDescenderFraction] × size below it (Round 17 — a leader skimming
  /// 0.3 units under a baseline used to pass 'clear' through the descenders
  /// of 'Lavatory').
  _LabelRect _rectFor(double x, double y, String text, double size) =>
      _LabelRect(
          x,
          y - size,
          x + _labelWidth(text, size) + kMechRiserLabelClearance * size,
          y + _kDescenderFraction * size);

  /// Record a region no leader may cross (see [_hard]); also ink for labels.
  void reserveHardBox(double minX, double minY, double maxX, double maxY) {
    if (maxX <= minX || maxY <= minY) return;
    _hard.addRect(_LabelRect(minX, minY, maxX, maxY));
  }

  /// Round 15 (drafting-visual-2-1) — the COST of a label box at ([x], [y]):
  /// its overlap with other labels, plus [_kInkWeight] × its overlap with
  /// reserved ink and with drawn leaders, plus the same weight when the
  /// leader it would need (from ([anchorX], [anchorY])) would strike through
  /// a placed label. A tag over ink (a pipe through its text) is far worse
  /// than two tags touching, so the least-cost fallback never prefers it.
  double _costAt(double x, double y, String text, double size,
      {required double anchorX,
      required double anchorY,
      required bool withLeader}) {
    final r = _rectFor(x, y, text, size);
    var total = 0.0;
    // Fix round 6 — only the items whose boxes meet the slot (the rest add
    // exactly 0), visited in insertion order: the same sum, bit for bit.
    for (final p in _labels.near(r.minX, r.minY, r.maxX, r.maxY)) {
      final a = p.overlap(r);
      total += r.fusesWith(p, size) ? _kFusedLabelWeight * a : a;
    }
    for (final p in _ink.near(r.minX, r.minY, r.maxX, r.maxY)) {
      total += _kInkWeight * p.overlap(r);
    }
    for (final (x1, y1, x2, y2)
        in _leaders.near(r.minX, r.minY, r.maxX, r.maxY)) {
      if (_segmentHitsRect(x1, y1, x2, y2, r)) total += _kInkWeight * size;
    }
    for (final p in _hard.near(r.minX, r.minY, r.maxX, r.maxY)) {
      total += _kInkWeight * p.overlap(r);
    }
    // Round 34 — a slot in another floor band than the element it names is
    // worse than any overlap within the band: it reads as the wrong floor's.
    final bandOf = bandIndexAt;
    if (bandOf != null) {
      final ab = bandOf(anchorY);
      if (ab != null && bandOf((r.minY + r.maxY) / 2) != ab) total += 1e7;
    }
    if (withLeader) {
      final (ex, ey) = _leaderEnd(r, anchorX, anchorY);
      for (final p in _labels.nearSeg(anchorX, anchorY, ex, ey)) {
        if (_segmentHitsRect(anchorX, anchorY, ex, ey, p)) {
          total += _kInkWeight * size;
        }
      }
      // A leader through a hard obstacle is never acceptable: a cost no
      // ordinary overlap can reach, so any other slot wins.
      for (final p in _hard.nearSeg(anchorX, anchorY, ex, ey)) {
        if (_segmentHitsRect(anchorX, anchorY, ex, ey, p)) total += 1e9;
      }
    }
    return total;
  }

  /// Consultant-draft round M (S3) — is the box clear of every placed label,
  /// reserved ink (glyphs and pipe strips), leader and hard box? (A riser
  /// bubble's legality test.)
  /// [ignoreInk] (x, top, bottom) exempts the pipe strip of that vertical
  /// line (an in-line bubble cuts its own stub).
  bool boxClear(double minX, double minY, double maxX, double maxY,
      {(double, double, double)? ignoreInk}) {
    final r = _LabelRect(minX, minY, maxX, maxY);
    for (final p in _labels.near(minX, minY, maxX, maxY)) {
      if (p.overlap(r) > 0) return false;
    }
    for (final p in _ink.near(minX, minY, maxX, maxY)) {
      if (ignoreInk != null) {
        final (x, t, b) = ignoreInk;
        if (p.minX >= x - _kInkHalfThickness - 1e-6 &&
            p.maxX <= x + _kInkHalfThickness + 1e-6 &&
            p.minY >= t - _kInkHalfThickness - 1e-6 &&
            p.maxY <= b + _kInkHalfThickness + 1e-6) {
          continue;
        }
      }
      if (p.overlap(r) > 0) return false;
    }
    for (final (x1, y1, x2, y2) in _leaders.near(minX, minY, maxX, maxY)) {
      if (_segmentHitsRect(x1, y1, x2, y2, r)) return false;
    }
    for (final p in _hard.near(minX, minY, maxX, maxY)) {
      if (p.overlap(r) > 0) return false;
    }
    return true;
  }

  /// Round L fix — is a FIXED label's box at ([x], [y]) clear of every
  /// placed label, reserved ink, leader and hard box (with the placer's
  /// usual text clearance)?
  bool isClear(double x, double y, String text, double size) =>
      _costAt(x, y, text, size, anchorX: x, anchorY: y, withLeader: false) == 0;

  /// Round 20 (drafting-visual-4-2) — the SECONDARY cost of the leader a slot
  /// at ([x], [y]) would need: how far it runs ALONG a reserved pipe strip
  /// (beyond the strip's own thickness — the square exit), plus a text height
  /// for every OTHER glyph box it strikes (the anchor's own box is exempt:
  /// every leader leaves it). A tag's leader once ran from the third supply
  /// diffuser back along its duct, through two diffuser glyphs and the AHU,
  /// to a slot left of the plant — reading as a duct stub. This tier only
  /// ORDERS slots whose primary [_costAt] is equal (a clear slot with a
  /// square leader beats a clear slot with a collinear one, and the search
  /// keeps going past a collinear 'clear' slot); it never trades a label
  /// collision for a straighter leader.
  ({double hard, double soft}) _leaderInkCost(
      double x, double y, String text, double size,
      {required double anchorX, required double anchorY}) {
    final r = _rectFor(x, y, text, size);
    final (ex, ey) = _leaderEnd(r, anchorX, anchorY);
    // Round 32 — EVERY proper pipe crossing is charged; a LONG leader's
    // crossing is HARD (it blocks the early stop: the 150-200 unit diagonals
    // slashing across several risers keep searching), a short leader's is
    // SOFT (it only orders slots that cannot clear). Round 32 r2 — charging a
    // short hop as hard was measured on the harness M-201: no fewer long
    // crossings (9 either way) but a junction tag pushed into a slot that
    // trapped its neighbour, striking a tag through with a leader — so a
    // leader leaving its junction over the adjacent run may still clear.
    final longLeader = math.sqrt(
            (ex - anchorX) * (ex - anchorX) + (ey - anchorY) * (ey - anchorY)) >
        _kLongLeader;
    var total = 0.0;
    var soft = 0.0;
    for (final p in _ink.nearSeg(anchorX, anchorY, ex, ey)) {
      final len = _segmentClipLength(anchorX, anchorY, ex, ey, p);
      if (len <= 0) continue;
      final strip = (p.maxX - p.minX) <= 2 * _kInkHalfThickness + 0.01 ||
          (p.maxY - p.minY) <= 2 * _kInkHalfThickness + 0.01;
      final containsAnchor = anchorX >= p.minX &&
          anchorX <= p.maxX &&
          anchorY >= p.minY &&
          anchorY <= p.maxY;
      if (strip) {
        final along = len - 2 * _kInkHalfThickness;
        if (along > 0) total += along;
        // Round 32 (riser-drawings-4-5) — a leader CROSSING a pipe strip
        // (entering and leaving it: neither its anchor nor its label end
        // inside) slashes across a riser it does not name. The along-strip
        // charge is ≈ 0 for a perpendicular crossing, so a slot whose leader
        // crossed N pipes tied with a crossing-free one: each proper
        // crossing now costs a fixed [_kLeaderCrossingWeight] × size. The
        // anchor's own pipe is exempt (every leader leaves it).
        final containsEnd =
            ex >= p.minX && ex <= p.maxX && ey >= p.minY && ey <= p.maxY;
        if (!containsAnchor && !containsEnd) {
          if (longLeader) {
            total += _kLeaderCrossingWeight * size;
          } else {
            soft += _kLeaderCrossingWeight * size;
          }
        }
        continue;
      }
      if (!containsAnchor) total += size;
    }
    return (hard: total, soft: soft);
  }

  /// Set per [place] call: is candidate slot `c` (with leader soft cost) a
  /// LEGAL leader (drawing-review D5)?
  bool Function(Offset c, double soft) _leaderLegal = (_, __) => true;

  /// Drawing-review D5 — the KEY TAG fallback: a numbered circle hugging the
  /// element at ([anchorX], [anchorY]) (first clear slot of a small ring, a
  /// short leader for the outer ring), its text recorded for the key table
  /// (identical texts share one key). A tag that cannot even fit its circle
  /// clear is counted in [unresolvedCount] — the honest overlap stamp.
  /// Round L fix (2026-11-28) — the placed labels a KEY leader
  /// (ax, ay)-(ex, ey) strikes ([hard]: through the label box, as always)
  /// and those it only GRAZES ([graze]: within a hair of the box — a label
  /// box starts exactly at its first glyph, so a leader passing its left
  /// edge ran through the 'L' of 'Lavatory'). A graze is a SOFT preference:
  /// it orders the clear slots (a slot that grazes nothing wins) but never
  /// leaves a key without a slot.
  ({int hard, int graze}) _keyLeaderLabelHits(
      double ax, double ay, double ex, double ey) {
    const m = 2.0;
    var hard = 0, graze = 0;
    for (final p in _labels.near(math.min(ax, ex) - m, math.min(ay, ey) - m,
        math.max(ax, ex) + m, math.max(ay, ey) + m)) {
      // A label box starts exactly AT its first glyph and the strike test
      // insets it by 0.5: one unit more on the left keeps a leader off the
      // first letter itself (a strike, not a graze).
      if (_segmentHitsRect(
          ax, ay, ex, ey, _LabelRect(p.minX - 1.0, p.minY, p.maxX, p.maxY))) {
        hard++;
      } else if (_segmentHitsRect(
          ax,
          ay,
          ex,
          ey,
          _LabelRect(
              p.minX - m, p.minY - m / 2, p.maxX + m / 2, p.maxY + m / 2))) {
        graze++;
      }
    }
    return (hard: hard, graze: graze);
  }

  void _placeKey(String text,
      {required double size,
      required SldRole role,
      required double anchorX,
      required double anchorY}) {
    final key = keyOf.putIfAbsent(text, () => keyOf.length + 1);
    final level = levelAt?.call(anchorY);
    if (level != null) {
      final ls = keyLevels.putIfAbsent(text, () => <String>[]);
      if (!ls.contains(level)) ls.add(level);
    }
    final num = '$key';
    final w = _labelWidth(num, size);
    final r = math.max(0.9 * size, w / 2 + 2);
    // Fix round 3 (S5/S6) — against TEXT the circle tests its full drawn
    // radius plus a clear gap (a 0.85 r box left the circle tangent to, or
    // on, a neighbouring tag's glyphs); against ink the 0.85 r box stands.
    // Fix round 4 (R2, 2026-11-13) — against a SYMBOL (equipment glyph,
    // fixture terminal, junction box) the circle keeps its full radius plus
    // the same gap as against text: tested at 0.85 r a key sat tight to a
    // tank, and the on-element last resort below put keys 24 / 25 on the
    // tank and pump they key.
    final rt = r + 0.2 * size;
    double glyphCost(_LabelRect p, double cx, double cy) =>
        p.circlePenetration(cx, cy, rt) * size;
    double rectCost(_LabelRect q) {
      var t = 0.0;
      final cx = (q.minX + q.maxX) / 2, cy = (q.minY + q.maxY) / 2;
      final qt = _LabelRect(cx - rt, cy - rt, cx + rt, cy + rt);
      // Fix round 6 — qt holds q, the glyph test circle (rt) and the leader
      // test circle (r + 0.1 size): every item that can add is near it.
      for (final p in _labels.near(qt.minX, qt.minY, qt.maxX, qt.maxY)) {
        t += p.overlap(qt);
      }
      for (final p in _ink.near(qt.minX, qt.minY, qt.maxX, qt.maxY)) {
        t += p.glyph ? glyphCost(p, cx, cy) : p.overlap(q);
      }
      for (final p in _hard.near(qt.minX, qt.minY, qt.maxX, qt.maxY)) {
        t += p.overlap(q);
      }
      for (final (x1, y1, x2, y2)
          in _leaders.near(qt.minX, qt.minY, qt.maxX, qt.maxY)) {
        // Fix round 5 — a drawn leader may not pass through the CIRCLE (its
        // full radius + a hairline), not only through its 0.85 r box: a
        // later key grazed an earlier key's leader.
        if (_segmentHitsRect(x1, y1, x2, y2, q) ||
            _segPointDist(cx, cy, x1, y1, x2, y2) < r + 0.1 * size) {
          t += size;
        }
      }
      return t;
    }

    // Candidate centres on a 4-unit grid around the element, nearest first:
    // hugging it (no leader) out to a leader of at most
    // [kMechRiserMaxLeaderLabelHeights] label heights.
    final maxLead = kMechRiserMaxKeyLeaderLabelHeights * size;
    // A sliver of a pipe's 2-unit clearance halo (< 0.15 size squared units
    // of box overlap) is not an overprint — the drawn line is 0.5 wide.
    final tol = 0.15 * size;
    final cands = <(double, double, double)>[];
    final reach = (maxLead + r) ~/ 4 + 1;
    for (var i = -reach; i <= reach; i++) {
      for (var j = -reach; j <= reach; j++) {
        final dx = i * 4.0, dy = j * 4.0;
        final d = math.sqrt(dx * dx + dy * dy);
        if (d < r + 3 || d - r > maxLead) continue;
        cands.add((dx, dy, d));
      }
    }
    cands.sort((a, b) {
      final c = a.$3.compareTo(b.$3);
      if (c != 0) return c;
      final c2 = a.$2.compareTo(b.$2);
      return c2 != 0 ? c2 : a.$1.compareTo(b.$1);
    });
    // The 16-direction rings first (the preferred hugging slots), then the
    // grid.
    cands.insertAll(0, [
      for (final gap in const [4.0, 7.0, 10.0, 14.0, 18.0, 23.0, 28.0])
        for (var k = 0; k < 16; k++)
          (
            math.sin(k * math.pi / 8) * (r + gap),
            -math.cos(k * math.pi / 8) * (r + gap),
            r + gap
          ),
    ]);
    (double, double)? best;
    var bestCost = double.infinity;
    var bestSoft = 0;
    var bestFar = false;
    for (final (dx, dy, d) in cands) {
      final cx = anchorX + dx, cy = anchorY + dy;
      // The circle's collision box: its bbox less the empty corners (a
      // 0.85 r half-side square keeps the round ink, not the corners).
      final q = _LabelRect(
          cx - 0.85 * r, cy - 0.85 * r, cx + 0.85 * r, cy + 0.85 * r);
      final far = d - r > 6;
      var c = rectCost(q);
      var soft = 0;
      var graze = 0;
      if (far) {
        // Its leader must cross no other leader and no placed label.
        final ex = cx - dx / d * r, ey = cy - dy / d * r;
        for (final (x1, y1, x2, y2)
            in _leaders.nearSeg(anchorX, anchorY, ex, ey)) {
          if (_segmentsCrossProper(anchorX, anchorY, ex, ey, x1, y1, x2, y2)) {
            c += size;
          }
        }
        final lh = _keyLeaderLabelHits(anchorX, anchorY, ex, ey);
        c += lh.hard * size;
        graze = lh.graze;
        // … and preferably no pipe / glyph it does not name (a SOFT
        // preference: it orders the clear slots, never blocks the key).
        for (final p in _ink.nearSeg(anchorX, anchorY, ex, ey)) {
          final own = anchorX >= p.minX - 0.01 &&
              anchorX <= p.maxX + 0.01 &&
              anchorY >= p.minY - 0.01 &&
              anchorY <= p.maxY + 0.01;
          if (!own && _segmentHitsRect(anchorX, anchorY, ex, ey, p)) soft++;
        }
      }
      // A graze orders slots only AFTER the pipes the leader passes.
      soft = soft * 1024 + graze;
      final hardOk = c <= tol;
      if (best == null ||
          (hardOk && bestCost > tol) ||
          (hardOk == (bestCost <= tol) &&
              (hardOk ? soft < bestSoft : c < bestCost))) {
        bestCost = c;
        bestSoft = soft;
        best = (cx, cy);
        bestFar = far;
      }
      if (hardOk && soft == 0) break;
    }
    // Last resort before the honest stamp: the circle ON its own element
    // (the element's own pipe may pass under its tag; nothing else may —
    // fix round 4: not its own SYMBOL either, which it would hide).
    if (bestCost > tol) {
      final q = _LabelRect(anchorX - 0.85 * r, anchorY - 0.85 * r,
          anchorX + 0.85 * r, anchorY + 0.85 * r);
      var c = 0.0;
      for (final p in _labels.near(q.minX, q.minY, q.maxX, q.maxY)) {
        c += p.overlap(q);
      }
      for (final p in _ink.near(
          anchorX - rt, anchorY - rt, anchorX + rt, anchorY + rt)) {
        if (p.glyph) {
          c += glyphCost(p, anchorX, anchorY);
          continue;
        }
        final own = anchorX >= p.minX - 0.01 &&
            anchorX <= p.maxX + 0.01 &&
            anchorY >= p.minY - 0.01 &&
            anchorY <= p.maxY + 0.01;
        if (!own) c += p.overlap(q);
      }
      for (final p in _hard.near(q.minX, q.minY, q.maxX, q.maxY)) {
        c += p.overlap(q);
      }
      for (final (x1, y1, x2, y2)
          in _leaders.near(q.minX, q.minY, q.maxX, q.maxY)) {
        // A leader leaving this same element is its own linework.
        final mine = (x1 - anchorX).abs() < 0.01 && (y1 - anchorY).abs() < 0.01;
        if (!mine && _segmentHitsRect(x1, y1, x2, y2, q)) c += size;
      }
      if (c <= tol) {
        bestCost = 0;
        best = (anchorX, anchorY);
        bestFar = false;
      }
    }
    // Drawing review S2 — the KEY ROWS: when no hugging slot (nor the
    // element itself) is clear, the circle may sit in one of two rows along
    // the top or the bottom of its OWN floor band, as near the element in x
    // as is clear, on a straight leader that crosses no other leader / label
    // (pipes it passes are the soft preference, as for the near slots).
    final span = bestCost > tol ? bandSpanAt?.call(anchorY) : null;
    if (span != null) {
      final pitch = 2 * r + 3;
      final rows = <double>[
        for (var j = 0; j < 2; j++) ...[
          span.top + r + 2 + j * pitch,
          span.bottom - r - 2 - j * pitch,
        ],
      ];
      (double, double)? rb;
      var rbSoft = 1 << 30;
      var rbD = double.infinity;
      for (final ry in rows) {
        for (var k = 0; k <= 60; k++) {
          for (final sgn in k == 0 ? const [1.0] : const [-1.0, 1.0]) {
            final cx = anchorX + sgn * k * 4.0, cy = ry;
            final dx = cx - anchorX, dy = cy - anchorY;
            final d = math.sqrt(dx * dx + dy * dy);
            if (d < r + 3) continue;
            // Fix round 5 — never a leader beyond the hard cap (the rows
            // used to fan leaders across the whole band / plant row).
            if (d - r > kMechRiserKeyLeaderCapLabelHeights * size) continue;
            final q = _LabelRect(
                cx - 0.85 * r, cy - 0.85 * r, cx + 0.85 * r, cy + 0.85 * r);
            var c = rectCost(q);
            if (c > tol) continue;
            final ex = cx - dx / d * r, ey = cy - dy / d * r;
            for (final (x1, y1, x2, y2)
                in _leaders.nearSeg(anchorX, anchorY, ex, ey)) {
              if (_segmentsCrossProper(
                  anchorX, anchorY, ex, ey, x1, y1, x2, y2)) {
                c += size;
              }
            }
            final lh = _keyLeaderLabelHits(anchorX, anchorY, ex, ey);
            c += lh.hard * size;
            if (c > tol) continue;
            var soft = 0;
            for (final p in _ink.nearSeg(anchorX, anchorY, ex, ey)) {
              final own = anchorX >= p.minX - 0.01 &&
                  anchorX <= p.maxX + 0.01 &&
                  anchorY >= p.minY - 0.01 &&
                  anchorY <= p.maxY + 0.01;
              if (!own && _segmentHitsRect(anchorX, anchorY, ex, ey, p)) soft++;
            }
            soft = soft * 1024 + lh.graze;
            if (soft < rbSoft || (soft == rbSoft && d < rbD)) {
              rb = (cx, cy);
              rbSoft = soft;
              rbD = d;
            }
          }
        }
      }
      if (rb != null) {
        best = rb;
        bestCost = 0;
        bestFar = true;
      }
    }
    final (cx, cy) = best!;
    if (bestCost > tol) unresolvedCount++;
    // Fix round 3 — registered with its clear gap, so a LATER tag keeps
    // off the circle too (a fixture name sat tangent to it).
    final rg = r + 0.2 * size;
    _labels.addRect(_LabelRect(cx - rg, cy - rg, cx + rg, cy + rg));
    if (bestFar) {
      final dx = cx - anchorX, dy = cy - anchorY;
      final dl = math.sqrt(dx * dx + dy * dy);
      final ex = cx - dx / dl * r, ey = cy - dy / dl * r;
      prims.add(SldLine(anchorX, anchorY, ex, ey,
          weight: SldWeight.thin, role: role, annotation: true));
      _leaders.addSeg((anchorX, anchorY, ex, ey));
    }
    prims
      ..add(SldCircle(cx, cy, r,
          weight: SldWeight.thin, role: role, annotation: true))
      ..add(
          SldLabel(cx - w / 2, cy + 0.36 * size, num, size: size, role: role));
  }

  /// The key-table rows in key order (drawing-review D5).
  List<({int key, String text, String levels})> keyRows() {
    String levels(List<String>? ls) {
      if (ls == null || ls.isEmpty) return '-';
      if (ls.length <= 2) return ls.join(', ');
      return '${ls.last}..${ls.first} (x${ls.length})';
    }

    final out = [
      for (final MapEntry(:key, :value) in keyOf.entries)
        (key: value, text: key, levels: levels(keyLevels[key])),
    ]..sort((a, b) => a.key.compareTo(b.key));
    return out;
  }

  /// Emit a FIXED-position label (gutter / fan-out) and record its box so
  /// movable tags divert around it.
  void reserve(SldLabel label) {
    _labels.addRect(_rectFor(label.x, label.y, label.text, label.size));
    prims.add(label);
  }

  /// Record an occupied REGION that is not a label — an equipment glyph, a pipe
  /// run, or a bordered detail/notes block — WITHOUT emitting anything (X1). The
  /// owning prims are still drawn at their own place in the list, so the prim
  /// ORDER is unchanged; only a tag that would have printed over the region
  /// moves. Zero-area regions are ignored.
  void reserveBox(double minX, double minY, double maxX, double maxY) {
    if (maxX <= minX || maxY <= minY) return;
    _ink.addRect(_LabelRect(minX, minY, maxX, maxY));
  }

  /// Fix round 4 (R2) — [reserveBox] for a drawn SYMBOL's full extent (an
  /// equipment glyph, a fixture terminal, a junction box): ink for tags as
  /// before, and a region a KEY circle clears by its whole radius plus a
  /// gap — its own element's symbol included.
  void reserveGlyph(double minX, double minY, double maxX, double maxY) {
    if (maxX <= minX || maxY <= minY) return;
    _ink.addRect(_LabelRect(minX, minY, maxX, maxY, glyph: true));
  }

  /// Round M fix — record a drawn LEADER (a riser bubble's tie): later
  /// leaders may not cross it and later tags clear it.
  void reserveLeader(double x1, double y1, double x2, double y2) =>
      _leaders.addSeg((x1, y1, x2, y2));

  /// Record a drawn LINE as a thin occupied strip so a label is never struck
  /// through by the pipe / leg it sits on (X1). Only axis-aligned segments are
  /// seeded — every run/riser leg of the L-route is one.
  void reserveLine(double x1, double y1, double x2, double y2) {
    reserveBox(
        math.min(x1, x2) - _kInkHalfThickness,
        math.min(y1, y2) - _kInkHalfThickness,
        math.max(x1, x2) + _kInkHalfThickness,
        math.max(y1, y2) + _kInkHalfThickness);
  }

  /// Place a MOVABLE tag at its default ([defaultX], [defaultY]) trying the
  /// [candidates] offsets (candidates[0] == the default) in order; the first
  /// slot clearing every placed box wins, else the least-costly. When NO
  /// ladder slot clears — two short branch tags sharing a midpoint (N3) — the
  /// placer ESCAPES further out (growing vertical steps, down then up) and,
  /// Round 15, then SIDEWAYS past the stack channel, until it clears, so tags
  /// never overprint into one fused token nor print through a pipe. A tag is
  /// the drawing's content and is never dropped: if even the escape can't
  /// fully clear, the least-costly slot is used. Any slot displaced more than
  /// [_kLeaderThreshold] from the default — or that could not be fully
  /// cleared — gets a thin leader from ([anchorX], [anchorY]), the element the
  /// tag names, to the NEAREST point of the label's box (so it never runs
  /// through its own text), and that leader is reserved.
  void place(
    double defaultX,
    double defaultY,
    String text, {
    double size = 8,
    bool bold = false,
    SldRole role = SldRole.normal,
    required double anchorX,
    required double anchorY,
    List<Offset> candidates = const [Offset(0, 0)],
    bool alwaysLead = false,
    double anchorHalf = 0,
  }) {
    bool needsLeader(Offset c) =>
        math.sqrt(c.dx * c.dx + c.dy * c.dy) > _kLeaderThreshold;
    _leaderLegal = (Offset c, double soft) {
      if (!needsLeader(c)) return true;
      if (soft > 0) return false;
      final r = _rectFor(defaultX + c.dx, defaultY + c.dy, text, size);
      final (ex, ey) = _leaderEnd(r, anchorX, anchorY);
      final len = math.sqrt(
          (ex - anchorX) * (ex - anchorX) + (ey - anchorY) * (ey - anchorY));
      if (len > kMechRiserMaxLeaderLabelHeights * size) return false;
      for (final (x1, y1, x2, y2)
          in _leaders.nearSeg(anchorX, anchorY, ex, ey)) {
        if (_segmentsCrossProper(anchorX, anchorY, ex, ey, x1, y1, x2, y2)) {
          return false;
        }
      }
      return true;
    };
    double cost(Offset c) =>
        _costAt(defaultX + c.dx, defaultY + c.dy, text, size,
            anchorX: anchorX, anchorY: anchorY, withLeader: needsLeader(c));
    // Round 20 — the leader-along-ink tier (0 when no leader is drawn).
    ({double hard, double soft}) leaderCost(Offset c) => needsLeader(c)
        ? _leaderInkCost(defaultX + c.dx, defaultY + c.dy, text, size,
            anchorX: anchorX, anchorY: anchorY)
        : (hard: 0.0, soft: 0.0);
    Offset best = candidates.isEmpty ? const Offset(0, 0) : candidates.first;
    var bestCost = double.infinity;
    var bestLeader = double.infinity;
    var cleared = false;
    void consider(Offset c) {
      if (cleared) return;
      final total = cost(c);
      // Only a slot that is at least as clear as the best so far pays for
      // its leader check (the tier orders equal-primary slots).
      if (total > bestCost) return;
      final (:hard, :soft) = leaderCost(c);
      final lead = hard + soft;
      // Drawing-review D5 — a slot is LEGAL only when it overlaps nothing AND
      // its leader (if any) is short ([kMechRiserMaxLeaderLabelHeights]),
      // crosses no pipe it does not name and no other leader. Only a legal
      // slot ends the search; with none, the tag is keyed (below).
      if (total <= 0 && hard <= 0 && _leaderLegal(c, soft)) {
        bestCost = total;
        bestLeader = lead;
        best = c;
        cleared = true;
        return;
      }
      if (total < bestCost || lead < bestLeader) {
        bestCost = total;
        bestLeader = lead;
        best = c;
      }
    }

    for (final c in candidates) {
      consider(c);
      if (cleared) break;
    }
    // No ladder slot cleared → escape vertically (down then up, growing) from
    // the least-bad column until a clear slot appears.
    //
    // Round 20 (drafting-visual-4-2) — each step also tries the tag CENTRED
    // over its anchor, so its leader leaves the run square (perpendicular)
    // instead of running back along the pipe to a slot beside it.
    if (!cleared) {
      final baseDx = best.dx;
      final centredDx = (anchorX - defaultX) - _labelWidth(text, size) / 2;
      for (var k = 1; k <= _kEscapeSteps && !cleared; k++) {
        for (final dx in [baseDx, centredDx]) {
          for (final dy in [_kEscapeStep * k, -_kEscapeStep * k]) {
            consider(Offset(dx, dy));
            if (cleared) break;
          }
          if (cleared) break;
        }
      }
    }
    // Round 15 — still on ink or another tag: widen SIDEWAYS (right, then
    // left, growing), at the default row and a few rows either side.
    if (!cleared) {
      final w = _labelWidth(text, size);
      for (var k = 1; k <= _kSideEscapeSteps && !cleared; k++) {
        for (final dx in [_kSideEscapeStep * k, -_kSideEscapeStep * k - w]) {
          for (final dy in const [
            0.0,
            _kEscapeStep,
            -_kEscapeStep,
            2 * _kEscapeStep,
            -2 * _kEscapeStep
          ]) {
            consider(Offset(dx, dy));
            if (cleared) break;
          }
          if (cleared) break;
        }
      }
    }
    // Round 29 (drawings-3-1) — a dense branch fan can leave every slot above
    // touching SOME line or tag: widen once more (further rows, both sides)
    // before accepting a least-cost slot, appended so every tag that already
    // cleared keeps its slot.
    if (!cleared) {
      final w = _labelWidth(text, size);
      for (var k = 0; k <= _kSideEscapeSteps && !cleared; k++) {
        for (final dx in k == 0
            ? const [0.0]
            : [_kSideEscapeStep * k, -_kSideEscapeStep * k - w]) {
          for (var r = 3; r <= 2 * _kEscapeSteps && !cleared; r++) {
            for (final dy in [_kEscapeStep * r, -_kEscapeStep * r]) {
              consider(Offset(dx, dy));
              if (cleared) break;
            }
          }
          if (cleared) break;
        }
      }
    }
    // Drawing-review D5 — no legal slot: KEY the element instead of parking
    // its text far away / over another tag.
    if (!cleared) {
      _placeKey(text,
          size: size, role: role, anchorX: anchorX, anchorY: anchorY);
      return;
    }
    final lx = defaultX + best.dx;
    final ly = defaultY + best.dy;
    final rect = _rectFor(lx, ly, text, size);
    final bandOf = bandIndexAt;
    final anchorBand = bandOf?.call(anchorY);
    final labelBand = bandOf?.call((rect.minY + rect.maxY) / 2);
    if (anchorBand != null && labelBand != anchorBand) {
      unresolvedCount++;
    }
    _labels.addRect(rect);
    // A tag pulled well off its default anchor — or one that could not be fully
    // cleared — gets a leader so its element stays legible / unfused.
    // Fix round 3 (O2) — [alwaysLead]: a tag wider than the short run it
    // names is tied to it by a leader even in its default slot, so it never
    // floats between two headers unattributed.
    if (!cleared || needsLeader(best) || alwaysLead) {
      final (ex, ey) = _leaderEnd(rect, anchorX, anchorY);
      if ((ex - anchorX).abs() > 0.5 || (ey - anchorY).abs() > 0.5) {
        // Round M fix (2026-11-28) — [anchorHalf] (a schematic node's
        // symbol half-extent): the leader starts at the symbol's EDGE, not
        // inside it across its inner lines. 0 ⇒ from the anchor, as before.
        var sx = anchorX, sy = anchorY;
        final m = math.max((ex - anchorX).abs(), (ey - anchorY).abs());
        if (anchorHalf > 0 && m > anchorHalf) {
          final t = anchorHalf / m;
          sx = anchorX + (ex - anchorX) * t;
          sy = anchorY + (ey - anchorY) * t;
        }
        prims.add(SldLine(sx, sy, ex, ey,
            weight: SldWeight.thin, role: role, annotation: true));
        _leaders.addSeg((sx, sy, ex, ey));
      }
    }
    prims.add(SldLabel(lx, ly, text, size: size, bold: bold, role: role));
  }
}

/// Proper crossing of two segments (shared endpoints / touches do not count).
bool _segmentsCrossProper(double ax, double ay, double bx, double by, double cx,
    double cy, double dx, double dy) {
  double o(double px, double py, double qx, double qy, double rx, double ry) =>
      (qx - px) * (ry - py) - (qy - py) * (rx - px);
  final d1 = o(cx, cy, dx, dy, ax, ay), d2 = o(cx, cy, dx, dy, bx, by);
  final d3 = o(ax, ay, bx, by, cx, cy), d4 = o(ax, ay, bx, by, dx, dy);
  const eps = 1e-9;
  return ((d1 > eps && d2 < -eps) || (d1 < -eps && d2 > eps)) &&
      ((d3 > eps && d4 < -eps) || (d3 < -eps && d4 > eps));
}

/// Fix round 6 part 2 (New A) — the riser key table's title drops one line
/// below the extras strip, clear of the key circles above it.
const double _kKeyTitleDrop = 12;

/// Drawing-review D5 — the KETERANGAN PIPA / PIPE KEY table of a riser
/// sheet: one row per key (key, size-service-material / tag, length, level),
/// in column blocks of at most [maxRows] rows laid left to right from
/// ([left], [top]) within [maxRight]; text at [size] (the tag size, so it
/// prints at the same >= 7 pt as the tags). Returns the table's bottom y.
double emitMechRiserKeyTable(
  List<SldPrim> prims, {
  required List<({int key, String text, String levels})> rows,
  required double left,
  required double top,
  required double maxRight,
  double size = 8,
  DrawingLanguage language = kDefaultDrawingLanguage,
}) {
  if (rows.isEmpty) return top;
  const pitch = 12.0;
  final title = pipeKeyTableTitle(language);
  // ignore: parameter_assignments

  (String, String) split(String t) {
    final i = t.indexOf(' - ');
    return i < 0 ? (t, '-') : (t.substring(0, i), t.substring(i + 3));
  }

  final cells = [
    for (final r in rows)
      [
        '${r.key}',
        ...() {
          final (a, b) = split(r.text);
          return [a, b];
        }(),
        r.levels
      ],
  ];
  final t = DrawingStrings(language);
  final heads = [
    t.header(DwgText.pipeKeyColKey),
    t.header(DwgText.pipeKeyColTag),
    t.header(DwgText.pipeKeyColLength),
    t.header(DwgText.pipeKeyColLevel),
  ];
  final colW = [
    for (var c = 0; c < 4; c++)
      [heads[c], for (final row in cells) row[c]]
              .map((t) => _labelWidth(t, size))
              .fold(0.0, math.max) +
          10,
  ];
  final blockW = colW.fold(0.0, (a, b) => a + b);
  final fit = math.max(1, ((maxRight - left + 16) / (blockW + 16)).floor());
  final maxRows = (rows.length / fit).ceil();
  // Fix round 6 part 2 (New A) — the title (with the one-key-per-tag rule)
  // reserves its own line ABOVE the grid: the grid starts one line lower,
  // so a key circle placed in the extras strip never meets its text.
  prims.add(SldLabel(left, top + size + _kKeyTitleDrop, title,
      size: size, bold: true));
  top += _kKeyTitleDrop;
  var bottom = top;
  for (var b = 0; b * maxRows < rows.length; b++) {
    final x0 = left + b * (blockW + 16);
    final y0 = top + size + 6;
    final slice = cells.skip(b * maxRows).take(maxRows).toList();
    final h = (slice.length + 1) * pitch + 4;
    prims.add(SldRect(x0, y0, blockW, h, weight: SldWeight.thin));
    var x = x0;
    for (var c = 0; c < 4; c++) {
      if (c > 0) prims.add(SldLine(x, y0, x, y0 + h));
      prims.add(
          SldLabel(x + 4, y0 + pitch - 2, heads[c], size: size, bold: true));
      for (var r = 0; r < slice.length; r++) {
        prims.add(
            SldLabel(x + 4, y0 + (r + 2) * pitch - 2, slice[r][c], size: size));
      }
      x += colW[c];
    }
    prims.add(SldLine(x0, y0 + pitch + 2, x0 + blockW, y0 + pitch + 2));
    bottom = math.max(bottom, y0 + h);
  }
  return bottom;
}

/// Round 15 — where a leader from ([ax], [ay]) lands on label box [r]: the
/// NEAREST point of the box (the anchor clamped into it). The box is convex,
/// so the leader never crosses its own text. X1's near-end rule falls out:
/// an anchor beside the tag lands on that end.
(double, double) _leaderEnd(_LabelRect r, double ax, double ay) =>
    (ax.clamp(r.minX, r.maxX).toDouble(), ay.clamp(r.minY, r.maxY).toDouble());

/// Round 15 — does segment (x1,y1)-(x2,y2) pass through the open interior of
/// [r] (Liang–Barsky; touching an edge does not count)?
/// Round 20 — the LENGTH of segment (x1, y1)-(x2, y2) inside [r] (0 when it
/// misses), by the same Liang–Barsky clip as [_segmentHitsRect] (no inset).
double _segmentClipLength(
    double x1, double y1, double x2, double y2, _LabelRect r) {
  var t0 = 0.0, t1 = 1.0;
  final dx = x2 - x1, dy = y2 - y1;
  for (final (p, q) in [
    (-dx, x1 - r.minX),
    (dx, r.maxX - x1),
    (-dy, y1 - r.minY),
    (dy, r.maxY - y1),
  ]) {
    if (p == 0) {
      if (q < 0) return 0;
    } else {
      final t = q / p;
      if (p < 0) {
        if (t > t1) return 0;
        if (t > t0) t0 = t;
      } else {
        if (t < t0) return 0;
        if (t < t1) t1 = t;
      }
    }
  }
  if (t0 >= t1) return 0;
  return (t1 - t0) * math.sqrt(dx * dx + dy * dy);
}

/// Fix round 5 — the distance from ([px], [py]) to the segment
/// ([x1], [y1])-([x2], [y2]).
double _segPointDist(
    double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1, dy = y2 - y1;
  final ll = dx * dx + dy * dy;
  final t =
      ll == 0 ? 0.0 : (((px - x1) * dx + (py - y1) * dy) / ll).clamp(0.0, 1.0);
  final ex = x1 + t * dx - px, ey = y1 + t * dy - py;
  return math.sqrt(ex * ex + ey * ey);
}

bool _segmentHitsRect(
    double x1, double y1, double x2, double y2, _LabelRect r) {
  const inset = 0.5;
  final minX = r.minX + inset, maxX = r.maxX - inset;
  final minY = r.minY + inset, maxY = r.maxY - inset;
  if (minX >= maxX || minY >= maxY) return false;
  var t0 = 0.0, t1 = 1.0;
  final dx = x2 - x1, dy = y2 - y1;
  for (final (p, q) in [
    (-dx, x1 - minX),
    (dx, maxX - x1),
    (-dy, y1 - minY),
    (dy, maxY - y1),
  ]) {
    if (p == 0) {
      if (q < 0) return false;
    } else {
      final t = q / p;
      if (p < 0) {
        if (t > t1) return false;
        if (t > t0) t0 = t;
      } else {
        if (t < t0) return false;
        if (t < t1) t1 = t;
      }
    }
  }
  return t0 < t1;
}

/// Offset ladder for a RUN tag (default centred above the run): try below the
/// run, then shift along it, then the diagonal slots. // VERIFY: a drafting
/// declutter heuristic, not a standard.
List<Offset> _runLadder(String text) {
  final w = _labelWidth(text, 8);
  return [
    const Offset(0, 0), // default: above the run
    const Offset(0, 18), // below the run
    Offset(w * 0.6, 0), // shift right, above
    Offset(-w * 0.6, 0), // shift left, above
    Offset(w * 0.6, 18), // right, below
    Offset(-w * 0.6, 18), // left, below
  ];
}

/// Offset ladder for a RISER tag/id (default right of the vertical leg): try the
/// LEFT of the riser, then up/down, then the diagonal slots.
List<Offset> _riserLadder(String text) {
  final w = _labelWidth(text, 8);
  return [
    const Offset(0, 0), // default: right of the leg
    Offset(-(w + 12), 0), // left of the riser
    const Offset(0, 16), // down, right
    const Offset(0, -16), // up, right
    Offset(-(w + 12), 16), // left + down
    Offset(-(w + 12), -16), // left + up
  ];
}

/// Offset ladder for a NODE label (default right of the marker): try below,
/// above, then the LEFT of the node.
List<Offset> _nodeLadder(String text) {
  final w = _labelWidth(text, 8);
  return [
    const Offset(0, 0), // default: right of the marker
    const Offset(0, 12), // below
    const Offset(0, -12), // above
    Offset(-(w + _nodeBox + 8), 0), // left of the node
    const Offset(0, 24), // further below
    const Offset(0, -24), // further above
  ];
}

/// Minimal y-down 2-vector (the engine has no Flutter `Offset`).
class Offset {
  final double dx, dy;
  const Offset(this.dx, this.dy);
}
