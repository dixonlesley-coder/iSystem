// Reference buildings — GENERATED architectural backgrounds (consultant-draft
// round O). Test support, pure Dart: it dresses a reference fixture with the
// building an architect would have drawn round it, so the issued plans print
// over a screened background on all five buildings.
//
// Everything is DERIVED from the fixture (node positions, runs, risers, the
// rooms the fixture drew) plus an [ArchProgram] of typology parameters; no
// pixel coordinate is authored. It is not under `lib/`: inventing a building
// round a drawing would be a fabricated substrate in the product.
//
// Determinism: inputs are sorted by coordinates, ids are used only to look a
// run's ends up, there is no `Random`, no trig (door arcs are quadrants) and
// every tie-break ends in (x, y). Shuffling or renaming the network gives the
// same text.
//
// The building is ONE for all floors (grid, outline, core, shafts, columns,
// party walls); each sheet draws the PART PLAN of it that holds the sheet's
// content — the content box grown by a margin and then to what the sheet
// holds at the content's own scale rung (never a coarser one), so a plan
// keeps the scale its pipework had without a background and still fills its
// sheet — ending in long-break lines where the window cuts the building.
//
// A room name prints WHOLE or not at all (round O fix): clear of every wall,
// column, door, run and node symbol, and of whatever the issued sheets print
// over it when the caller passes what a first export measured
// ([ArchSheetHint]).
library;

import 'dart:math' as math;

import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/standards/sni.dart' show PlumbingFixture;

import 'arch_lettering.dart';
import 'reference_building.dart';

// ── Look constants (metres unless named Px) ────────────────────────────────

/// Wall / primitive clearance from a drawn point.
const double kArchClearM = 0.15;

/// Grid lattice: every grid line is a multiple of this.
const double kArchLatticeM = 0.5;

/// A point stays this far inside the outline; a column this far from a point.
const double kArchInsideM = 0.5;

/// Column radius and its extra clearance from a run.
const double kArchColumnRadiusM = 0.20;
const double kArchColumnRunClearM = 0.10;

/// Riser points within this distance share one shaft; the shaft rectangle is
/// the cluster bounding box grown by [kArchShaftGrowM], at least
/// [kArchShaftMinM] square.
const double kArchShaftClusterM = 1.0;
const double kArchShaftGrowM = 0.30;
const double kArchShaftMinM = 0.6;

/// Wet-room / plant-room clustering distance and growth.
const double kArchWetClusterM = 3.0;
const double kArchWetGrowM = 0.6;
const double kArchPlantClusterM = 4.0;
const double kArchPlantGrowM = 0.8;

/// Core: stairs footprint and one lift car.
const double kArchStairWM = 2.6;
const double kArchStairLM = 5.2;
const double kArchLiftM = 2.0;
const double kArchTreadM = 0.28;

/// Door widths.
const double kArchDoorWetM = 0.8;
const double kArchDoorM = 0.9;

/// A room name keeps this far from a pipe node / an electrical point.
const double kArchNameNodeClearM = 0.5;
const double kArchNameElecClearM = 0.75;

/// Part plan: the window holds every drawn point of the sheet with
/// [kArchViewMarginM] round it and every room / shaft with
/// [kArchViewRoomMarginM]; an edge within [kArchViewSliverM] of the outline
/// goes to the outline. The margins are deliberately small: the issued fit
/// unions the background's drawn extent, so every metre here is a metre the
/// plan loses, and a typical floor would drop a scale rung for it. A window
/// covering [kArchWholeBuildingShare] of the outline on both axes draws the
/// whole building.
const double kArchViewMarginM = 0.4;
const double kArchViewRoomMarginM = 0.1;
const double kArchViewSliverM = 0.5;

/// Round O fix — the window never stops at the content when the sheet has
/// room for more of the building: on each axis it grows to
/// [kArchViewFill] of what the issued viewport holds at the content's own
/// scale rung ([kArchIssuedLadder]), centred on the content, or to the
/// whole building when that fits. A part plan therefore costs no scale
/// rung, fills its sheet, and shows the whole building (and the core)
/// wherever the rung allows.
const double kArchViewFill = 0.98;
const List<int> kArchIssuedLadder = [50, 100, 200, 250, 500, 1000];

/// The issued A3 plan viewport — 316 x 263 mm less the 7.5 mm fit margin
/// on each side = [kArchViewportWM] x [kArchViewportHM] paper metres.
const double kArchViewportWM = 0.301;
const double kArchViewportHM = 0.248;

/// Lettering (D4, round O fix): a name prints [kArchNamePaperM] high — the
/// 2.5 mm annotation height of the issued drawings (`report/lettering.dart`
/// `kLetterAnnotationMm`) — at the sheet's scale: the scale the issued
/// sheets were measured at when the caller passes it ([ArchSheetHint.scale]),
/// else the rung the window fills. A name that cannot print whole at that
/// height is omitted, never shrunk and never cut.
const double kArchNamePaperM = 0.0025;

/// A name keeps this many cap heights clear of every wall, column, door,
/// run and issued annotation.
const double kArchNamePadCaps = 0.35;

/// A break line zigzags every [kArchBreakPitchCaps] cap heights, each
/// zigzag (a double notch) [kArchBreakZigCaps] cap heights into the window.
const double kArchBreakPitchCaps = 8;
const double kArchBreakZigCaps = 0.6;

/// The plan symbol box of the issued drawings, paper metres
/// (`kSymbolPlanPaperMm`): a name keeps half of it clear of a node.
const double kArchSymbolPaperM = 14 * 0.0254 / 72;

/// Snap lattice of rooms, doors and names, px.
const double kArchSnapPx = 5;

/// The sheet margin the outline keeps, px.
const double kArchSheetMarginPx = 8;

/// The room-name text as lettered: a trailing floor code (`L2`) of a
/// fixture room's own name is dropped — a room name states the room.
String archRoomName(String raw) =>
    raw.toUpperCase().replaceFirst(RegExp(r'\s+L\d+$'), '').trim();

// ── Model ──────────────────────────────────────────────────────────────────

typedef ArchRoomInput = ({
  String name,
  String sheetId,
  double ax,
  double ay,
  double bx,
  double by,
});
typedef ArchPoint = ({double x, double y});
typedef ArchRect = ({double x0, double y0, double x1, double y1});
typedef ArchElecPoint = ({String sheetId, double x, double y});
typedef ArchLine = ({
  double x1,
  double y1,
  double x2,
  double y2,
  String layer,
});
typedef ArchShaft = ({ArchRect rect, int fromFloor, int toFloor});
typedef ArchSegment = ({double x1, double y1, double x2, double y2});

/// What the ISSUED sheets of one fixture sheet print, measured on a first
/// export (round O fix): the plotted scale and everything a room name must
/// stay clear of, in sheet px. A name is placed where it touches none of
/// it, or omitted — never printed cut by a tag knockout or struck through.
class ArchSheetHint {
  /// The coarsest `1 : n` the sheet's plans print at (mechanical plan and
  /// electrical layout).
  final int? scale;

  /// Text boxes, key circles and symbol circles of the issued sheets.
  final List<ArchRect> boxes;

  /// Every issued stroke (runs, symbols, leaders, table rules).
  final List<ArchSegment> segments;

  /// Detail windows: a name stays out of them (the detail sheet letters
  /// its own enlargement there).
  final List<ArchRect> windows;
  const ArchSheetHint({
    this.scale,
    this.boxes = const [],
    this.segments = const [],
    this.windows = const [],
  });
}
typedef ArchWallGap = ({ArchWallClass cls, double x, double y});
typedef ArchOutdoor = ({double x, double y, ArchOutdoorState state});

/// A door opening: the gap in wall line [c] (a vertical wall when
/// [vertical]) from [lo] to [hi], of room index [room]; [leaf] false when no
/// swing could be drawn clear of the drawn points.
typedef ArchOpening = ({
  int room,
  bool vertical,
  double c,
  double lo,
  double hi,
  bool leaf,
});

enum ArchTypology { house, shophouseRow, office, apartment, tower }

enum ArchWallClass { outline, fixtureRoom, wetRoom, plantRoom, shaft, core, split }

enum ArchOutdoorState { outside, onBoundary, inside }

/// A program wall on a grid line: a vertical wall on x line [line] from y
/// line [from] to [to] (or the transpose). Grid INDICES, never px.
class ArchSplit {
  final bool vertical;
  final int line;
  final int from;
  final int to;
  const ArchSplit(
      {required this.vertical,
      required this.line,
      required this.from,
      required this.to});
}

/// The typology parameters of one building — the only authored input.
class ArchProgram {
  final ArchTypology typology;
  final double bayXM;
  final double bayYM;
  final int lifts;

  /// A party wall, full depth, on every interior x grid line (a shophouse
  /// row).
  final bool partyWallsOnEveryXLine;
  final List<ArchSplit> splits;

  /// Square columns (a house / shophouse frame) rather than round ones.
  final bool squareColumns;

  /// Vocabulary: `wetWc`, `wetBath`, `wetSink`, `plant`, `open`, `stairs`,
  /// `lift`, `shaft`.
  final Map<String, String> names;

  const ArchProgram({
    required this.typology,
    required this.bayXM,
    required this.bayYM,
    required this.lifts,
    this.partyWallsOnEveryXLine = false,
    this.splits = const [],
    this.squareColumns = false,
    required this.names,
  });
}

class ArchGrid {
  final List<double> xs;
  final List<double> ys;
  const ArchGrid(this.xs, this.ys);
}

/// An axis-aligned wall.
class ArchWall {
  final double x1;
  final double y1;
  final double x2;
  final double y2;
  final ArchWallClass cls;
  const ArchWall(this.x1, this.y1, this.x2, this.y2, this.cls);

  bool get vertical => x1 == x2;
}

/// A 90-degree door swing: centre, radius and the quadrant in SHEET space
/// (0 = right/up, 1 = left/up, 2 = left/down, 3 = right/down on the paper).
class ArchArc {
  final double cx;
  final double cy;
  final double r;
  final int quadrant;
  const ArchArc(this.cx, this.cy, this.r, this.quadrant);

  /// The square the swing sweeps.
  ArchRect get square {
    final sx = quadrant == 0 || quadrant == 3 ? 1.0 : -1.0;
    final sy = quadrant >= 2 ? 1.0 : -1.0;
    return (
      x0: math.min(cx, cx + sx * r),
      y0: math.min(cy, cy + sy * r),
      x1: math.max(cx, cx + sx * r),
      y1: math.max(cy, cy + sy * r),
    );
  }
}

/// A room name: kept apart from its strokes so a later round that reads
/// TEXT from a DXF can switch the serializer in one place.
class ArchLabel {
  final String text;
  final double cx;
  final double cy;
  final double heightPx;
  const ArchLabel(this.text, this.cx, this.cy, this.heightPx);

  List<ArchStroke> get strokes => archLabelStrokes(text, cx, cy, heightPx);
}

/// A room: [kind] is `fixture` (drawn by the fixture), `wetWc`, `wetBath`,
/// `wetSink` or `plant`.
class ArchRoom {
  final String kind;
  final String name;
  final ArchRect rect;
  const ArchRoom(this.kind, this.name, this.rect);
}

/// The floor-independent building.
class ArchBuilding {
  final ArchGrid grid;
  final ArchRect outline;
  final ArchRect? core;

  /// The stairs and the lift cars inside [core].
  final ArchRect? stairs;
  final List<ArchRect> liftCars;
  final List<ArchShaft> shafts;

  /// Columns after the building-wide skip.
  final List<ArchPoint> columns;
  final int skippedColumns;
  final double metersPerPixel;
  const ArchBuilding({
    required this.grid,
    required this.outline,
    required this.core,
    required this.stairs,
    required this.liftCars,
    required this.shafts,
    required this.columns,
    required this.skippedColumns,
    required this.metersPerPixel,
  });
}

/// One sheet's part plan.
class ArchPlan {
  final String sheetId;
  final int floorIndex;

  /// The part-plan window.
  final ArchRect view;
  final bool wholeBuilding;
  final List<ArchRoom> rooms;
  final List<ArchWall> walls;
  final List<ArchPoint> columns;
  final double columnRadiusPx;

  /// Square columns: four lines each (side = twice [columnRadiusPx]).
  final bool squareColumns;
  final List<ArchOpening> openings;
  final List<ArchArc> doorSwings;

  /// Treads, lift crosses, door leaves and break lines.
  final List<ArchLine> lines;
  final List<ArchLabel> labels;
  final double labelCapM;

  /// Gaps cut in a wall that could not be moved clear of a drawn point.
  final List<ArchWallGap> wallGaps;
  final int droppedRooms;
  final List<ArchOutdoor> outdoor;

  /// Whether the core / each shaft of the building is drawn on this sheet.
  final bool showsCore;
  final List<ArchRect> shafts;

  const ArchPlan({
    required this.sheetId,
    required this.floorIndex,
    required this.view,
    required this.wholeBuilding,
    required this.rooms,
    required this.walls,
    required this.columns,
    required this.columnRadiusPx,
    this.squareColumns = false,
    required this.openings,
    required this.doorSwings,
    required this.lines,
    required this.labels,
    required this.labelCapM,
    required this.wallGaps,
    required this.droppedRooms,
    required this.outdoor,
    required this.showsCore,
    required this.shafts,
  });

  /// The number of DXF entities the plan serializes to.
  int get entityCount {
    var n = walls.length +
        columns.length * (squareColumns ? 4 : 1) +
        doorSwings.length +
        lines.length;
    for (final l in labels) {
      n += l.strokes.length;
    }
    return n;
  }
}

class ArchPlanSet {
  final ArchBuilding building;
  final Map<String, ArchPlan> bySheet;
  const ArchPlanSet(this.building, this.bySheet);
}

// ── Geometry helpers ───────────────────────────────────────────────────────

const double _eps = 1e-6;

double _snapDown(double v, double step) => (v / step + 1e-9).floorToDouble() * step;
double _snapUp(double v, double step) => (v / step - 1e-9).ceilToDouble() * step;
double _snapNear(double v, double step) => (v / step + 0.5 + 1e-9).floorToDouble() * step;

double _distPointSeg(
    double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1, dy = y2 - y1;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : ((px - x1) * dx + (py - y1) * dy) / len2;
  t = t < 0 ? 0.0 : (t > 1 ? 1.0 : t);
  final ex = px - (x1 + t * dx), ey = py - (y1 + t * dy);
  return math.sqrt(ex * ex + ey * ey);
}

double _distPointRect(double px, double py, ArchRect r) {
  final dx = math.max(math.max(r.x0 - px, 0.0), px - r.x1);
  final dy = math.max(math.max(r.y0 - py, 0.0), py - r.y1);
  return math.sqrt(dx * dx + dy * dy);
}

bool _rectsOverlap(ArchRect a, ArchRect b) =>
    a.x0 < b.x1 - _eps && b.x0 < a.x1 - _eps && a.y0 < b.y1 - _eps && b.y0 < a.y1 - _eps;

bool _rectInside(ArchRect inner, ArchRect outer) =>
    inner.x0 >= outer.x0 - _eps &&
    inner.y0 >= outer.y0 - _eps &&
    inner.x1 <= outer.x1 + _eps &&
    inner.y1 <= outer.y1 + _eps;

bool _pointInRect(double x, double y, ArchRect r, [double margin = 0]) =>
    x >= r.x0 - margin && x <= r.x1 + margin && y >= r.y0 - margin && y <= r.y1 + margin;

/// Whether the segment touches the closed rectangle.
bool _segHitsRect(_Seg s, ArchRect r) {
  // Liang–Barsky.
  var t0 = 0.0, t1 = 1.0;
  final dx = s.x2 - s.x1, dy = s.y2 - s.y1;
  bool clip(double p, double q) {
    if (p == 0) return q >= 0;
    final t = q / p;
    if (p < 0) {
      if (t > t1) return false;
      if (t > t0) t0 = t;
    } else {
      if (t < t0) return false;
      if (t < t1) t1 = t;
    }
    return true;
  }

  return clip(-dx, s.x1 - r.x0) &&
      clip(dx, r.x1 - s.x1) &&
      clip(-dy, s.y1 - r.y0) &&
      clip(dy, r.y1 - s.y1);
}

/// [l] less its stretch inside the rectangle [r].
List<ArchLine> _lineOutsideRect(ArchLine l, ArchRect r) {
  var t0 = 0.0, t1 = 1.0;
  final dx = l.x2 - l.x1, dy = l.y2 - l.y1;
  bool clip(double p, double q) {
    if (p == 0) return q >= 0;
    final t = q / p;
    if (p < 0) {
      if (t > t1) return false;
      if (t > t0) t0 = t;
    } else {
      if (t < t0) return false;
      if (t < t1) t1 = t;
    }
    return true;
  }

  final hits = clip(-dx, l.x1 - r.x0) &&
      clip(dx, r.x1 - l.x1) &&
      clip(-dy, l.y1 - r.y0) &&
      clip(dy, r.y1 - l.y1);
  if (!hits || t1 - t0 <= 1e-9) return [l];
  ArchLine part(double a, double b) => (
        x1: l.x1 + a * dx,
        y1: l.y1 + a * dy,
        x2: l.x1 + b * dx,
        y2: l.y1 + b * dy,
        layer: l.layer,
      );
  return [
    if (t0 > 1e-9) part(0, t0),
    if (t1 < 1 - 1e-9) part(t1, 1),
  ];
}

ArchRect _bbox(Iterable<ArchPoint> pts) {
  var x0 = double.infinity, y0 = double.infinity;
  var x1 = double.negativeInfinity, y1 = double.negativeInfinity;
  for (final p in pts) {
    x0 = math.min(x0, p.x);
    y0 = math.min(y0, p.y);
    x1 = math.max(x1, p.x);
    y1 = math.max(y1, p.y);
  }
  return (x0: x0, y0: y0, x1: x1, y1: y1);
}

ArchRect _grow(ArchRect r, double d) =>
    (x0: r.x0 - d, y0: r.y0 - d, x1: r.x1 + d, y1: r.y1 + d);

ArchRect _snapOut(ArchRect r) => (
      x0: _snapDown(r.x0, kArchSnapPx),
      y0: _snapDown(r.y0, kArchSnapPx),
      x1: _snapUp(r.x1, kArchSnapPx),
      y1: _snapUp(r.y1, kArchSnapPx),
    );

ArchRect _clamp(ArchRect r, ArchRect to) => (
      x0: math.max(r.x0, to.x0),
      y0: math.max(r.y0, to.y0),
      x1: math.min(r.x1, to.x1),
      y1: math.min(r.y1, to.y1),
    );

ArchRect _union(ArchRect a, ArchRect b) => (
      x0: math.min(a.x0, b.x0),
      y0: math.min(a.y0, b.y0),
      x1: math.max(a.x1, b.x1),
      y1: math.max(a.y1, b.y1),
    );

int _cmpPoint(ArchPoint a, ArchPoint b) {
  final c = a.x.compareTo(b.x);
  return c != 0 ? c : a.y.compareTo(b.y);
}

int _cmpRect(ArchRect a, ArchRect b) {
  var c = a.x0.compareTo(b.x0);
  if (c != 0) return c;
  c = a.y0.compareTo(b.y0);
  if (c != 0) return c;
  c = a.x1.compareTo(b.x1);
  return c != 0 ? c : a.y1.compareTo(b.y1);
}

String _key(double x, double y) =>
    '${(x * 1000).round()},${(y * 1000).round()}';

class _Seg {
  final double x1, y1, x2, y2;
  const _Seg(this.x1, this.y1, this.x2, this.y2);
}

/// Single-linkage clusters of [pts] (already sorted) at distance <= [d].
List<List<ArchPoint>> _clusters(List<ArchPoint> pts, double d) {
  final parent = [for (var i = 0; i < pts.length; i++) i];
  int find(int i) {
    while (parent[i] != i) {
      parent[i] = parent[parent[i]];
      i = parent[i];
    }
    return i;
  }

  for (var i = 0; i < pts.length; i++) {
    for (var j = i + 1; j < pts.length; j++) {
      final dx = pts[i].x - pts[j].x, dy = pts[i].y - pts[j].y;
      if (dx * dx + dy * dy <= d * d + _eps) {
        final a = find(i), b = find(j);
        if (a != b) parent[math.max(a, b)] = math.min(a, b);
      }
    }
  }
  final groups = <int, List<ArchPoint>>{};
  for (var i = 0; i < pts.length; i++) {
    (groups[find(i)] ??= []).add(pts[i]);
  }
  final keys = groups.keys.toList()..sort();
  return [for (final k in keys) groups[k]!];
}

List<ArchPoint> _uniqueSorted(Iterable<ArchPoint> pts) {
  final seen = <String>{};
  final out = <ArchPoint>[];
  for (final p in pts) {
    if (seen.add(_key(p.x, p.y))) out.add(p);
  }
  return out..sort(_cmpPoint);
}

// ── Step 1: node classes ───────────────────────────────────────────────────

enum _Cat { outdoor, sanitary, floorDrain, kitchen, plant, none }

_Cat _classify(NetNode n, int degree, List<NetEdge> edgesOf, int topFloor) {
  final c = n.component;
  if (c != null) {
    // Exhaustive on purpose: a new component forces a decision here.
    switch (c) {
      case NodeComponent.waterMeter:
      case NodeComponent.pillarHydrant:
      case NodeComponent.fireDeptConnection:
        return _Cat.outdoor;
      case NodeComponent.floorDrain:
        return _Cat.floorDrain;
      case NodeComponent.pump:
      case NodeComponent.boosterSet:
      case NodeComponent.groundTank:
      case NodeComponent.waterHeater:
        return _Cat.plant;
      case NodeComponent.roofTank:
        return n.floorIndex >= topFloor ? _Cat.none : _Cat.plant;
      case NodeComponent.gateValve:
      case NodeComponent.checkValve:
      case NodeComponent.prv:
      case NodeComponent.balancingValve:
      case NodeComponent.roofDrain:
      case NodeComponent.cleanout:
      case NodeComponent.riser:
      case NodeComponent.strainer:
      case NodeComponent.expansionTank:
      case NodeComponent.airVent:
      case NodeComponent.waterOutlet:
      case NodeComponent.sprinklerHead:
      case NodeComponent.fireExtinguisher:
      case NodeComponent.hydrantBox:
      case NodeComponent.hoseReel:
      case NodeComponent.supplyDiffuser:
      case NodeComponent.returnGrille:
      case NodeComponent.exhaustGrille:
      case NodeComponent.linearDiffuser:
      case NodeComponent.volumeDamper:
      case NodeComponent.fireDamper:
      case NodeComponent.motorizedDamper:
      case NodeComponent.vavBox:
      case NodeComponent.ahu:
      case NodeComponent.fcu:
      case NodeComponent.supplyFan:
      case NodeComponent.exhaustFan:
      case NodeComponent.acCassette:
      case NodeComponent.acSplitWall:
      case NodeComponent.acDucted:
        return _Cat.none;
    }
  }
  final f = n.fixture;
  if (f != null) {
    switch (f) {
      case PlumbingFixture.waterClosetFlushValve:
      case PlumbingFixture.waterClosetFlushTank:
      case PlumbingFixture.urinalFlushTank:
      case PlumbingFixture.urinalFlushValve:
      case PlumbingFixture.lavatory:
      case PlumbingFixture.shower:
      case PlumbingFixture.bathtub:
        return _Cat.sanitary;
      case PlumbingFixture.kitchenSink:
        return _Cat.kitchen;
      case PlumbingFixture.hoseBibb:
        return _Cat.none;
    }
  }
  // An outfall: a bare end of one drainage / rainwater RUN.
  if (degree == 1 && edgesOf.length == 1) {
    final e = edgesOf.single;
    if (e.kind == EdgeKind.run &&
        (e.service == ServiceType.drainage ||
            e.service == ServiceType.rainwater)) {
      return _Cat.outdoor;
    }
  }
  return _Cat.none;
}

bool _isWc(PlumbingFixture? f) =>
    f == PlumbingFixture.waterClosetFlushValve ||
    f == PlumbingFixture.waterClosetFlushTank ||
    f == PlumbingFixture.urinalFlushTank ||
    f == PlumbingFixture.urinalFlushValve;

class _Node {
  final double x, y;
  final int floor;
  final String sheetId;
  final _Cat cat;
  final bool wc;
  const _Node(this.x, this.y, this.floor, this.sheetId, this.cat, this.wc);
  ArchPoint get p => (x: x, y: y);
}

// ── Working room ───────────────────────────────────────────────────────────

class _Room {
  String kind;
  ArchRect rect;
  final List<ArchPoint> members;
  String name;

  /// Sides that must not move: 0 west, 1 north, 2 east, 3 south.
  final List<bool> locked = [false, false, false, false];
  _Room(this.kind, this.rect, this.members, this.name);

  bool get fixture => kind == 'fixture';
  ArchWallClass get cls => switch (kind) {
        'fixture' => ArchWallClass.fixtureRoom,
        'plant' => ArchWallClass.plantRoom,
        _ => ArchWallClass.wetRoom,
      };

  bool holdsMembers(ArchRect r) {
    for (final m in members) {
      if (!_pointInRect(m.x, m.y, r)) return false;
    }
    return true;
  }
}

class _Piece {
  final bool vertical;
  final double c;
  final double lo;
  final double hi;
  final ArchWallClass cls;
  const _Piece(this.vertical, this.c, this.lo, this.hi, this.cls);
}

const List<ArchWallClass> _priority = [
  ArchWallClass.outline,
  ArchWallClass.core,
  ArchWallClass.shaft,
  ArchWallClass.fixtureRoom,
  ArchWallClass.wetRoom,
  ArchWallClass.plantRoom,
  ArchWallClass.split,
];

List<_Piece> _rectPieces(ArchRect r, ArchWallClass cls) => [
      _Piece(true, r.x0, r.y0, r.y1, cls),
      _Piece(true, r.x1, r.y0, r.y1, cls),
      _Piece(false, r.y0, r.x0, r.x1, cls),
      _Piece(false, r.y1, r.x0, r.x1, cls),
    ];

/// Disjoint pieces: on every wall line the highest class wins an overlap and
/// touching pieces of one class merge.
List<_Piece> _normalize(List<_Piece> pieces) {
  final lines = <String, List<_Piece>>{};
  for (final p in pieces) {
    if (p.hi - p.lo <= _eps) continue;
    (lines['${p.vertical ? 'v' : 'h'}${(p.c * 1000).round()}'] ??= []).add(p);
  }
  final out = <_Piece>[];
  for (final group in lines.values) {
    final cuts = <double>{};
    for (final p in group) {
      cuts
        ..add(p.lo)
        ..add(p.hi);
    }
    final ts = cuts.toList()..sort();
    _Piece? run;
    for (var i = 0; i + 1 < ts.length; i++) {
      final a = ts[i], b = ts[i + 1];
      if (b - a <= _eps) continue;
      ArchWallClass? best;
      for (final p in group) {
        if (p.lo <= a + _eps && p.hi >= b - _eps) {
          if (best == null ||
              _priority.indexOf(p.cls) < _priority.indexOf(best)) {
            best = p.cls;
          }
        }
      }
      if (best == null) {
        if (run != null) out.add(run);
        run = null;
        continue;
      }
      if (run != null && run.cls == best && (run.hi - a).abs() <= _eps) {
        run = _Piece(run.vertical, run.c, run.lo, b, best);
      } else {
        if (run != null) out.add(run);
        run = _Piece(group.first.vertical, group.first.c, a, b, best);
      }
    }
    if (run != null) out.add(run);
  }
  return out;
}

/// [p] less the open interval ([lo], [hi]).
List<_Piece> _subtract(_Piece p, double lo, double hi) {
  if (hi <= p.lo + _eps || lo >= p.hi - _eps) return [p];
  return [
    if (lo - p.lo > _eps) _Piece(p.vertical, p.c, p.lo, lo, p.cls),
    if (p.hi - hi > _eps) _Piece(p.vertical, p.c, hi, p.hi, p.cls),
  ];
}

double _distPointPiece(ArchPoint q, _Piece p) => p.vertical
    ? _distPointSeg(q.x, q.y, p.c, p.lo, p.c, p.hi)
    : _distPointSeg(q.x, q.y, p.lo, p.c, p.hi, p.c);

// ── The generator ──────────────────────────────────────────────────────────

/// The architectural part plans of [b], one per sheet.
///
/// [rooms] are the rooms the fixture drew, [elec] the electrical placements
/// (default: the panels' `layoutPos` and the ways' `loadPos` of
/// `b.electrical`). A [grid] passed in is validated against the same hard
/// constraints and used as is; a conflict throws a [StateError] naming it.
///
/// [viewportInsetM] (consultant-draft round K-7; paper metres, default 0)
/// is what the issued sheet takes from the viewport on each axis before the
/// drawing is fitted — the strip the structural-grid bubbles stand in. The
/// part-plan window is sized for the viewport LESS that strip, so a set
/// issued with its grid keeps the scale rung its content has.
///
/// [appNamesFixtureRooms] (round K fix, default false): the issued sheets
/// print the app's own room label for every room the fixture drew, so the
/// background leaves those rooms (and an open-plan bay one of them names)
/// unlettered — a room is named once.
ArchPlanSet buildReferenceArchPlans(
  ReferenceBuilding b, {
  required List<ArchRoomInput> rooms,
  required ArchProgram program,
  required double sheetW,
  required double sheetH,
  ArchGrid? grid,
  List<ArchElecPoint>? elec,
  Map<String, ArchSheetHint> hints = const {},
  double viewportInsetM = 0,
  bool appNamesFixtureRooms = false,
}) =>
    _Generator(b, rooms, program, sheetW, sheetH, grid, elec, hints,
            viewportInsetM, appNamesFixtureRooms)
        .build();

class _Generator {
  final ReferenceBuilding b;
  final ArchProgram program;
  final double sheetW;
  final double sheetH;
  final ArchGrid? givenGrid;
  final Map<String, ArchSheetHint> hints;
  final double viewportInsetM;
  final bool appNamesFixtureRooms;
  late final double mpp;
  late final List<ArchRoomInput> roomInputs;
  late final List<ArchElecPoint> elec;

  late final List<_Node> nodes;
  late final Map<String, List<_Node>> nodesBySheet;
  late final Map<String, List<_Seg>> runsBySheet;

  /// Unique interior (non-outdoor) points of all floors, electrical points
  /// of all floors, every point of all floors, every run of all floors.
  late final List<ArchPoint> interiorAll;
  late final List<ArchPoint> elecAll;
  late final List<ArchPoint> pointsAll;
  late final List<_Seg> runsAll;

  _Generator(this.b, List<ArchRoomInput> rooms, this.program, this.sheetW,
      this.sheetH, this.givenGrid, List<ArchElecPoint>? elecIn, this.hints,
      [this.viewportInsetM = 0, this.appNamesFixtureRooms = false]) {
    final cals = {for (final s in b.sheets) b.calibrations[s.id]?.metersPerPixel};
    if (cals.length != 1 || cals.single == null) {
      throw StateError('the sheets of ${b.name} do not share one calibration');
    }
    mpp = cals.single!;
    roomInputs = [
      for (final r in rooms)
        (
          name: r.name,
          sheetId: r.sheetId,
          ax: math.min(r.ax, r.bx),
          ay: math.min(r.ay, r.by),
          bx: math.max(r.ax, r.bx),
          by: math.max(r.ay, r.by),
        ),
    ]..sort((p, q) {
        var c = p.sheetId.compareTo(q.sheetId);
        if (c != 0) return c;
        c = p.ax.compareTo(q.ax);
        return c != 0 ? c : p.ay.compareTo(q.ay);
      });
    elec = [
      ...?elecIn,
      if (elecIn == null)
        for (final p in b.electrical.panels) ...[
          if (p.layoutPos != null)
            (
              sheetId: p.layoutPos!.sheetId,
              x: p.layoutPos!.x,
              y: p.layoutPos!.y
            ),
          for (final w in p.circuits)
            if (w.loadPos != null)
              (sheetId: w.loadPos!.sheetId, x: w.loadPos!.x, y: w.loadPos!.y),
        ],
    ]..sort((p, q) {
        var c = p.sheetId.compareTo(q.sheetId);
        if (c != 0) return c;
        c = p.x.compareTo(q.x);
        return c != 0 ? c : p.y.compareTo(q.y);
      });
    _readNetwork();
  }

  double px(double m) => m / mpp;

  /// How far a point stays inside the outline. A party-wall row ends on its
  /// last party wall, so there a point only keeps twice the wall clearance
  /// (the row would otherwise gain a whole empty bay for a few centimetres).
  double get insideM =>
      program.partyWallsOnEveryXLine ? 2 * kArchClearM : kArchInsideM;

  /// The index of the issued scale rung a [wPx] x [hPx] window fills.
  int rungOf(double wPx, double hPx) {
    final raw = math.max(wPx * mpp / (kArchViewportWM - viewportInsetM),
        hPx * mpp / (kArchViewportHM - viewportInsetM));
    for (var i = 0; i < kArchIssuedLadder.length; i++) {
      if (kArchIssuedLadder[i] >= raw - 1e-9) return i;
    }
    return kArchIssuedLadder.length - 1;
  }

  void _readNetwork() {
    final net = b.network;
    final byId = {for (final n in net.nodes) n.id: n};
    final edgesOf = <String, List<NetEdge>>{};
    for (final e in net.edges) {
      (edgesOf[e.fromId] ??= []).add(e);
      (edgesOf[e.toId] ??= []).add(e);
    }
    var topFloor = 0;
    for (final s in b.sheets) {
      topFloor = math.max(topFloor, s.floorIndex);
    }
    nodes = [
      for (final n in net.nodes)
        _Node(
          n.x,
          n.y,
          n.floorIndex,
          n.sheetId,
          _classify(n, edgesOf[n.id]?.length ?? 0, edgesOf[n.id] ?? const [],
              topFloor),
          _isWc(n.fixture),
        ),
    ]..sort((p, q) {
        var c = p.floor.compareTo(q.floor);
        if (c != 0) return c;
        c = p.x.compareTo(q.x);
        if (c != 0) return c;
        c = p.y.compareTo(q.y);
        if (c != 0) return c;
        c = p.cat.index.compareTo(q.cat.index);
        return c != 0 ? c : (p.wc ? 1 : 0).compareTo(q.wc ? 1 : 0);
      });
    nodesBySheet = {};
    for (final n in nodes) {
      (nodesBySheet[n.sheetId] ??= []).add(n);
    }
    runsBySheet = {};
    final allRuns = <String, _Seg>{};
    for (final e in net.edges) {
      if (e.kind != EdgeKind.run) continue;
      final p = byId[e.fromId], q = byId[e.toId];
      if (p == null || q == null || p.sheetId != q.sheetId) continue;
      // Geometric orientation, so an edge reversal changes nothing.
      final flip = p.x > q.x || (p.x == q.x && p.y > q.y);
      final s = flip ? _Seg(q.x, q.y, p.x, p.y) : _Seg(p.x, p.y, q.x, q.y);
      (runsBySheet[p.sheetId] ??= []).add(s);
      allRuns['${_key(s.x1, s.y1)};${_key(s.x2, s.y2)}'] = s;
    }
    runsAll = allRuns.values.toList()
      ..sort((p, q) {
        var c = p.x1.compareTo(q.x1);
        if (c != 0) return c;
        c = p.y1.compareTo(q.y1);
        if (c != 0) return c;
        c = p.x2.compareTo(q.x2);
        return c != 0 ? c : p.y2.compareTo(q.y2);
      });
    interiorAll = _uniqueSorted([
      for (final n in nodes)
        if (n.cat != _Cat.outdoor) n.p,
    ]);
    elecAll = _uniqueSorted([for (final e in elec) (x: e.x, y: e.y)]);
    pointsAll = _uniqueSorted([
      for (final n in nodes) n.p,
      ...elecAll,
    ]);

    // Connected pipe systems (runs AND risers), as unique points.
    final parent = <String, String>{for (final n in net.nodes) n.id: n.id};
    String find(String i) {
      var r = i;
      while (parent[r] != r) {
        r = parent[r]!;
      }
      return r;
    }

    for (final e in net.edges) {
      if (!byId.containsKey(e.fromId) || !byId.containsKey(e.toId)) continue;
      final a = find(e.fromId), c = find(e.toId);
      if (a != c) parent[a] = c;
    }
    final groups = <String, List<ArchPoint>>{};
    for (final n in net.nodes) {
      (groups[find(n.id)] ??= []).add((x: n.x, y: n.y));
    }
    _systems = [for (final g in groups.values) _uniqueSorted(g)]
      ..sort((p, q) {
        final c = _cmpPoint(p.first, q.first);
        return c != 0 ? c : p.length.compareTo(q.length);
      });

    // Riser ends, with the floor range of their riser.
    _riserEnds = [];
    for (final e in net.edges) {
      if (e.kind != EdgeKind.riser) continue;
      final p = byId[e.fromId], q = byId[e.toId];
      if (p == null || q == null) continue;
      final lo = math.min(p.floorIndex, q.floorIndex);
      final hi = math.max(p.floorIndex, q.floorIndex);
      _riserEnds
        ..add((x: p.x, y: p.y, lo: lo, hi: hi))
        ..add((x: q.x, y: q.y, lo: lo, hi: hi));
    }
  }

  late final List<({double x, double y, int lo, int hi})> _riserEnds;
  late final List<List<ArchPoint>> _systems;

  /// The points a wall of [sheetId] keeps clear of: its interior nodes and
  /// electrical points (outdoor nodes are exempt — a pipe end in the yard or
  /// on the building line).
  List<ArchPoint> clearSet(String sheetId) => _uniqueSorted([
        for (final n in nodesBySheet[sheetId] ?? const <_Node>[])
          if (n.cat != _Cat.outdoor) n.p,
        for (final e in elec)
          if (e.sheetId == sheetId) (x: e.x, y: e.y),
      ]);

  // ── Step 2: grid ─────────────────────────────────────────────────────────

  late ArchGrid _grid;
  late ArchRect _outline;
  late List<ArchPoint> _columns;
  late int _skipped;

  ({double lo, double hi}) _required(bool xAxis) {
    final inside = px(insideM);
    var lo = double.infinity, hi = double.negativeInfinity;
    for (final r in roomInputs) {
      lo = math.min(lo, xAxis ? r.ax : r.ay);
      hi = math.max(hi, xAxis ? r.bx : r.by);
    }
    for (final p in [...interiorAll, ...elecAll]) {
      final v = xAxis ? p.x : p.y;
      lo = math.min(lo, v - inside);
      hi = math.max(hi, v + inside);
    }
    if (lo > hi) throw StateError('${b.name} has no drawn content');
    return (lo: lo, hi: hi);
  }

  List<({bool vertical, double c, double lo, double hi})> _splitLines(
      ArchGrid g) {
    final out = <({bool vertical, double c, double lo, double hi})>[];
    if (program.partyWallsOnEveryXLine) {
      for (var i = 1; i + 1 < g.xs.length; i++) {
        out.add((vertical: true, c: g.xs[i], lo: g.ys.first, hi: g.ys.last));
      }
    }
    for (final s in program.splits) {
      final across = s.vertical ? g.xs : g.ys;
      final along = s.vertical ? g.ys : g.xs;
      if (s.line < 0 ||
          s.line >= across.length ||
          s.from < 0 ||
          s.to >= along.length ||
          s.from >= s.to) {
        continue;
      }
      out.add((
        vertical: s.vertical,
        c: across[s.line],
        lo: along[s.from],
        hi: along[s.to],
      ));
    }
    return out;
  }

  /// The first point of the interior / electrical set within the wall
  /// clearance of a split of [g], or null.
  ArchPoint? _splitConflict(ArchGrid g) {
    final clear = px(kArchClearM);
    for (final s in _splitLines(g)) {
      for (final p in [...interiorAll, ...elecAll]) {
        final d = s.vertical
            ? _distPointSeg(p.x, p.y, s.c, s.lo, s.c, s.hi)
            : _distPointSeg(p.x, p.y, s.lo, s.c, s.hi, s.c);
        if (d < clear - _eps) return p;
      }
    }
    return null;
  }

  ({List<ArchPoint> kept, int skipped}) _columnsOf(ArchGrid g) {
    final r = px(kArchColumnRadiusM);
    final near = px(kArchInsideM);
    final runClear = r + px(kArchColumnRunClearM);
    final kept = <ArchPoint>[];
    var skipped = 0;
    for (final x in g.xs) {
      for (final y in g.ys) {
        var hit = false;
        for (final p in pointsAll) {
          final dx = p.x - x, dy = p.y - y;
          if (dx * dx + dy * dy < near * near - _eps) {
            hit = true;
            break;
          }
        }
        if (!hit) {
          for (final s in runsAll) {
            if (_distPointSeg(x, y, s.x1, s.y1, s.x2, s.y2) < runClear - _eps) {
              hit = true;
              break;
            }
          }
        }
        if (hit) {
          skipped++;
        } else {
          kept.add((x: x, y: y));
        }
      }
    }
    return (kept: kept, skipped: skipped);
  }

  ArchOutdoorState _outdoorState(double x, double y, ArchRect outline) {
    final clear = px(kArchClearM);
    final inside = _pointInRect(x, y, outline);
    final edge = inside
        ? math.min(math.min(x - outline.x0, outline.x1 - x),
            math.min(y - outline.y0, outline.y1 - y))
        : _distPointRect(x, y, outline);
    if (edge <= clear + _eps) return ArchOutdoorState.onBoundary;
    return inside ? ArchOutdoorState.inside : ArchOutdoorState.outside;
  }

  void _validateGrid(ArchGrid g) {
    final inside = px(insideM);
    final o = (x0: g.xs.first, y0: g.ys.first, x1: g.xs.last, y1: g.ys.last);
    if (o.x0 < kArchSheetMarginPx - _eps ||
        o.y0 < kArchSheetMarginPx - _eps ||
        o.x1 > sheetW - kArchSheetMarginPx + _eps ||
        o.y1 > sheetH - kArchSheetMarginPx + _eps) {
      throw StateError('grid of ${b.name} leaves the sheet');
    }
    for (final r in roomInputs) {
      if (!_rectInside((x0: r.ax, y0: r.ay, x1: r.bx, y1: r.by), o)) {
        throw StateError('grid of ${b.name} excludes room ${r.name}');
      }
    }
    for (final p in [...interiorAll, ...elecAll]) {
      if (!_pointInRect(p.x, p.y, o, -inside + _eps)) {
        // A fixture room edge on that outline edge waives the margin.
        var waived = _pointInRect(p.x, p.y, o);
        if (waived) {
          waived = false;
          for (final r in roomInputs) {
            if (_pointInRect(p.x, p.y, (x0: r.ax, y0: r.ay, x1: r.bx, y1: r.by))) {
              waived = true;
            }
          }
        }
        if (!waived) {
          throw StateError(
              'grid of ${b.name} excludes the point (${p.x}, ${p.y})');
        }
      }
    }
    final hit = _splitConflict(g);
    if (hit != null) {
      throw StateError('a party wall of ${b.name} passes within '
          '$kArchClearM m of the point (${hit.x}, ${hit.y})');
    }
  }

  void _solveGrid() {
    final given = givenGrid;
    if (given != null) {
      _validateGrid(given);
      _grid = ArchGrid(List.unmodifiable(given.xs), List.unmodifiable(given.ys));
    } else {
      _grid = _searchGrid();
    }
    _outline = (
      x0: _grid.xs.first,
      y0: _grid.ys.first,
      x1: _grid.xs.last,
      y1: _grid.ys.last
    );
    final cols = _columnsOf(_grid);
    _columns = cols.kept;
    _skipped = cols.skipped;
  }

  ArchGrid _searchGrid() {
    final lattice = px(kArchLatticeM);
    final bayX = px(program.bayXM), bayY = px(program.bayYM);
    final rx = _required(true), ry = _required(false);
    final nx0 = math.max(1, ((rx.hi - rx.lo) / bayX - 1e-9).ceil());
    final ny0 = math.max(1, ((ry.hi - ry.lo) / bayY - 1e-9).ceil());
    if (nx0 * bayX > sheetW - 2 * kArchSheetMarginPx + _eps ||
        ny0 * bayY > sheetH - 2 * kArchSheetMarginPx + _eps) {
      throw StateError('the content of ${b.name} does not fit the sheet in '
          'whole bays');
    }

    List<double> origins(double lo, double hi, int n, double bay, double extent) {
      final out = <double>[];
      var o = _snapUp(math.max(hi - n * bay, kArchSheetMarginPx), lattice);
      while (o <= lo + _eps && o + n * bay <= extent - kArchSheetMarginPx + _eps) {
        out.add(o);
        o += lattice;
      }
      return out;
    }

    final outdoorPts = _uniqueSorted([
      for (final n in nodes)
        if (n.cat == _Cat.outdoor) n.p,
    ]);
    final doubleWall = px(0.6);

    ArchPoint? firstConflict;
    for (final (dnx, dny) in const [(0, 0), (1, 0), (0, 1), (1, 1)]) {
      final nx = nx0 + dnx, ny = ny0 + dny;
      if (nx * bayX > sheetW - 2 * kArchSheetMarginPx + _eps ||
          ny * bayY > sheetH - 2 * kArchSheetMarginPx + _eps) {
        continue;
      }
      ArchGrid? best;
      List<num>? bestScore;
      for (final ox in origins(rx.lo, rx.hi, nx, bayX, sheetW)) {
        for (final oy in origins(ry.lo, ry.hi, ny, bayY, sheetH)) {
          final g = ArchGrid(
            [for (var i = 0; i <= nx; i++) ox + i * bayX],
            [for (var j = 0; j <= ny; j++) oy + j * bayY],
          );
          final hit = _splitConflict(g);
          if (hit != null) {
            firstConflict ??= hit;
            continue;
          }
          var onGrid = 0, doubles = 0;
          for (final r in roomInputs) {
            for (final (v, lines) in [
              (r.ax, g.xs),
              (r.bx, g.xs),
              (r.ay, g.ys),
              (r.by, g.ys)
            ]) {
              for (final l in lines) {
                final d = (v - l).abs();
                if (d <= _eps) {
                  onGrid++;
                } else if (d < doubleWall) {
                  doubles++;
                }
              }
            }
          }
          final o = (x0: g.xs.first, y0: g.ys.first, x1: g.xs.last, y1: g.ys.last);
          var outdoorInside = 0;
          for (final p in outdoorPts) {
            if (_outdoorState(p.x, p.y, o) == ArchOutdoorState.inside) {
              outdoorInside++;
            }
          }
          final asym = ((rx.lo - o.x0) - (o.x1 - rx.hi)).abs() +
              ((ry.lo - o.y0) - (o.y1 - ry.hi)).abs();
          // Points a party wall cuts off their own system: each connected
          // pipe system is one unit's, so a wall splits as few as it can.
          var crossings = 0;
          for (final sp in _splitLines(g)) {
            for (final sys in _systems) {
              var before = 0, after = 0;
              for (final p in sys) {
                final along = sp.vertical ? p.y : p.x;
                if (along < sp.lo - _eps || along > sp.hi + _eps) continue;
                if ((sp.vertical ? p.x : p.y) < sp.c) {
                  before++;
                } else {
                  after++;
                }
              }
              crossings += math.min(before, after);
            }
          }
          // Lexicographic, lower wins. A party wall first keeps units
          // whole; then the rooms the fixture drew — the only real
          // architecture — give the grid their edges.
          final score = <num>[
            crossings,
            -onGrid,
            _columnsOf(g).skipped,
            doubles,
            outdoorInside,
            asym,
            ox,
            oy,
          ];
          if (bestScore == null || _less(score, bestScore)) {
            bestScore = score;
            best = g;
          }
        }
      }
      if (best != null) return best;
    }
    throw StateError(firstConflict == null
        ? 'no grid origin fits the content of ${b.name}'
        : 'no grid of ${b.name} keeps its party walls clear of the point '
            '(${firstConflict.x}, ${firstConflict.y})');
  }

  static bool _less(List<num> a, List<num> b) {
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() <= 1e-9) continue;
      return a[i] < b[i];
    }
    return false;
  }

  // ── Step 3: shafts ───────────────────────────────────────────────────────

  late List<ArchShaft> _shafts;
  late ArchPoint _coreAnchor;

  void _solveShafts() {
    final clear = px(kArchClearM);
    final pts = _uniqueSorted([for (final r in _riserEnds) (x: r.x, y: r.y)]);
    final groups = _clusters(pts, px(kArchShaftClusterM));
    final out = <ArchShaft>[];
    var bestCount = -1;
    ArchRect? bestBox;
    for (final g in groups) {
      final keys = {for (final p in g) _key(p.x, p.y)};
      var lo = 1 << 30, hi = -1;
      for (final r in _riserEnds) {
        if (keys.contains(_key(r.x, r.y))) {
          lo = math.min(lo, r.lo);
          hi = math.max(hi, r.hi);
        }
      }
      final box = _bbox(g);
      if (g.length > bestCount ||
          (g.length == bestCount && _cmpRect(box, bestBox!) < 0)) {
        bestCount = g.length;
        bestBox = box;
      }
      var rect = _grow(box, px(kArchShaftGrowM));
      final minSide = px(kArchShaftMinM);
      if (rect.x1 - rect.x0 < minSide) {
        final c = (rect.x0 + rect.x1) / 2;
        rect = (x0: c - minSide / 2, y0: rect.y0, x1: c + minSide / 2, y1: rect.y1);
      }
      if (rect.y1 - rect.y0 < minSide) {
        final c = (rect.y0 + rect.y1) / 2;
        rect = (x0: rect.x0, y0: c - minSide / 2, x1: rect.x1, y1: c + minSide / 2);
      }
      rect = _clamp(_snapOut(rect), _outline);
      // A non-member point of the floors the shaft runs through.
      final others = _uniqueSorted([
        for (final n in nodes)
          if (n.cat != _Cat.outdoor &&
              n.floor >= lo &&
              n.floor <= hi &&
              !keys.contains(_key(n.x, n.y)))
            n.p,
        ...elecAll,
      ]);
      bool sideHit(ArchRect r, int side) {
        final p = _rectPieces(r, ArchWallClass.shaft)[
            const [0, 2, 1, 3][side]];
        for (final q in others) {
          if (_distPointPiece(q, p) < clear - _eps) return true;
        }
        return false;
      }

      for (var side = 0; side < 4; side++) {
        var tries = 0;
        var moved = rect;
        while (sideHit(moved, side) && tries < 10) {
          tries++;
          moved = _clamp(_moveSide(moved, side, kArchSnapPx), _outline);
        }
        if (!sideHit(moved, side)) rect = moved;
      }
      out.add((rect: rect, fromFloor: lo, toFloor: hi));
    }
    out.sort((p, q) => _cmpRect(p.rect, q.rect));
    _shafts = out;
    final anchor = bestBox ?? _outline;
    _coreAnchor = (x: (anchor.x0 + anchor.x1) / 2, y: (anchor.y0 + anchor.y1) / 2);
  }

  /// [r] with side [side] (0 west, 1 north, 2 east, 3 south) moved OUTWARD
  /// by [d].
  static ArchRect _moveSide(ArchRect r, int side, double d) => switch (side) {
        0 => (x0: r.x0 - d, y0: r.y0, x1: r.x1, y1: r.y1),
        1 => (x0: r.x0, y0: r.y0 - d, x1: r.x1, y1: r.y1),
        2 => (x0: r.x0, y0: r.y0, x1: r.x1 + d, y1: r.y1),
        _ => (x0: r.x0, y0: r.y0, x1: r.x1, y1: r.y1 + d),
      };

  static _Piece _sidePiece(ArchRect r, int side, ArchWallClass cls) =>
      switch (side) {
        0 => _Piece(true, r.x0, r.y0, r.y1, cls),
        1 => _Piece(false, r.y0, r.x0, r.x1, cls),
        2 => _Piece(true, r.x1, r.y0, r.y1, cls),
        _ => _Piece(false, r.y1, r.x0, r.x1, cls),
      };

  // ── Steps 4-6: rooms ─────────────────────────────────────────────────────

  final Map<String, List<_Room>> _rooms = {};
  final Map<String, int> _dropped = {};

  void _solveRooms() {
    for (final s in b.sheets) {
      _rooms[s.id] = _roomsOf(s.id);
    }
  }

  List<_Room> _roomsOf(String sheetId) {
    final sheetNodes = nodesBySheet[sheetId] ?? const <_Node>[];
    final clearPts = clearSet(sheetId);
    final clear = px(kArchClearM);
    var dropped = 0;

    final fixtureRooms = [
      for (final r in roomInputs)
        if (r.sheetId == sheetId)
          _Room('fixture', (x0: r.ax, y0: r.ay, x1: r.bx, y1: r.by), const [],
              archRoomName(r.name))
            ..locked.fillRange(0, 4, true),
    ];

    List<_Room> derive(String family, List<ArchPoint> seeds,
        List<ArchPoint> joiners, double clusterM, double growM) {
      final out = <_Room>[];
      for (final g in _clusters(_uniqueSorted(seeds), px(clusterM))) {
        final members = [...g];
        for (final j in joiners) {
          for (final m in g) {
            final dx = m.x - j.x, dy = m.y - j.y;
            if (dx * dx + dy * dy <= px(clusterM) * px(clusterM) + _eps) {
              members.add(j);
              break;
            }
          }
        }
        final rect = _clamp(_snapOut(_grow(_bbox(members), px(growM))), _outline);
        out.add(_Room(family, rect, _uniqueSorted(members), ''));
      }
      // Rooms of one family that overlap are one room.
      var merged = true;
      while (merged) {
        merged = false;
        for (var i = 0; i < out.length && !merged; i++) {
          for (var j = i + 1; j < out.length && !merged; j++) {
            if (_rectsOverlap(out[i].rect, out[j].rect)) {
              final m = _Room(
                  family,
                  _union(out[i].rect, out[j].rect),
                  _uniqueSorted([...out[i].members, ...out[j].members]),
                  '');
              out
                ..removeAt(j)
                ..removeAt(i)
                ..insert(i, m);
              merged = true;
            }
          }
        }
      }
      return out;
    }

    final wcKeys = {
      for (final n in sheetNodes)
        if (n.wc) _key(n.x, n.y),
    };
    final sanitary = derive(
      'wet',
      [
        for (final n in sheetNodes)
          if (n.cat == _Cat.sanitary) n.p,
      ],
      [
        for (final n in sheetNodes)
          if (n.cat == _Cat.floorDrain) n.p,
      ],
      kArchWetClusterM,
      kArchWetGrowM,
    );
    for (final r in sanitary) {
      final hasWc = r.members.any((m) => wcKeys.contains(_key(m.x, m.y)));
      r.kind = hasWc ? 'wetWc' : 'wetBath';
    }
    final kitchen = derive(
      'wetSink',
      [
        for (final n in sheetNodes)
          if (n.cat == _Cat.kitchen) n.p,
      ],
      const [],
      kArchWetClusterM,
      kArchWetGrowM,
    );
    final plant = derive(
      'plant',
      [
        for (final n in sheetNodes)
          if (n.cat == _Cat.plant) n.p,
      ],
      const [],
      kArchPlantClusterM,
      kArchPlantGrowM,
    );
    var derived = [...sanitary, ...kitchen, ...plant];
    for (final r in derived) {
      r.name = program.names[r.kind] ?? '';
      for (var side = 0; side < 4; side++) {
        // A side on the outline is the outline.
        final v = switch (side) {
          0 => r.rect.x0 - _outline.x0,
          1 => r.rect.y0 - _outline.y0,
          2 => _outline.x1 - r.rect.x1,
          _ => _outline.y1 - r.rect.y1,
        };
        if (v <= _eps) r.locked[side] = true;
      }
    }

    // Against a room the fixture drew.
    final kept = <_Room>[];
    for (final r in derived) {
      var alive = true;
      for (final f in fixtureRooms) {
        if (!_rectsOverlap(r.rect, f.rect)) continue;
        final inside =
            r.members.where((m) => _pointInRect(m.x, m.y, f.rect)).length;
        if (inside == r.members.length) {
          // A sub-room of the fixture room.
          final c = _clamp(r.rect, f.rect);
          for (var side = 0; side < 4; side++) {
            final moved = switch (side) {
              0 => c.x0 != r.rect.x0,
              1 => c.y0 != r.rect.y0,
              2 => c.x1 != r.rect.x1,
              _ => c.y1 != r.rect.y1,
            };
            if (moved) r.locked[side] = true;
          }
          r.rect = c;
        } else if (inside == 0) {
          // Stay outside: the cut that keeps the members and most area.
          ArchRect? best;
          var bestSide = -1;
          final cuts = [
            (x0: r.rect.x0, y0: r.rect.y0, x1: f.rect.x0, y1: r.rect.y1),
            (x0: r.rect.x0, y0: r.rect.y0, x1: r.rect.x1, y1: f.rect.y0),
            (x0: f.rect.x1, y0: r.rect.y0, x1: r.rect.x1, y1: r.rect.y1),
            (x0: r.rect.x0, y0: f.rect.y1, x1: r.rect.x1, y1: r.rect.y1),
          ];
          const sides = [2, 3, 0, 1];
          for (var i = 0; i < 4; i++) {
            final c = cuts[i];
            if (c.x1 - c.x0 <= _eps || c.y1 - c.y0 <= _eps) continue;
            if (!r.holdsMembers(c)) continue;
            final area = (c.x1 - c.x0) * (c.y1 - c.y0);
            if (best == null ||
                area > (best.x1 - best.x0) * (best.y1 - best.y0) + _eps) {
              best = c;
              bestSide = sides[i];
            }
          }
          if (best == null) {
            alive = false;
          } else {
            r
              ..rect = best
              ..locked[bestSide] = true;
          }
        } else {
          alive = false;
        }
        if (!alive) break;
      }
      if (alive) {
        kept.add(r);
      } else {
        dropped++;
      }
    }
    derived = kept;

    // Two derived rooms that overlap share one wall between their nearest
    // points, at a coordinate clear of the drawn points.
    final gone = <_Room>{};
    for (var i = 0; i < derived.length; i++) {
      for (var j = i + 1; j < derived.length; j++) {
        final p = derived[i], q = derived[j];
        if (gone.contains(p) || gone.contains(q)) continue;
        if (!_rectsOverlap(p.rect, q.rect)) continue;
        if (!_separate(p, q, clearPts)) {
          // Interleaved: the room with fewer points goes.
          final loser = q.members.length <= p.members.length ? q : p;
          gone.add(loser);
          dropped++;
        }
      }
    }
    derived = [
      for (final r in derived)
        if (!gone.contains(r)) r,
    ];

    // Step 9 for wet / plant rooms: a free side with a point on it moves
    // outward in 5 px steps.
    final all = [...fixtureRooms, ...derived];
    for (var pass = 0; pass < 2; pass++) {
      for (final r in derived) {
        for (var side = 0; side < 4; side++) {
          if (r.locked[side]) continue;
          bool hit(ArchRect rect) {
            final piece = _sidePiece(rect, side, r.cls);
            for (final q in clearPts) {
              if (_distPointPiece(q, piece) < clear - _eps) return true;
            }
            return false;
          }

          if (!hit(r.rect)) continue;
          var moved = r.rect;
          for (var k = 0; k < 20; k++) {
            final next = _clamp(_moveSide(moved, side, kArchSnapPx), _outline);
            var blocked = false;
            for (final o in all) {
              if (identical(o, r)) continue;
              if (_rectInside(r.rect, o.rect)) {
                // The parent fixture room bounds its sub-room.
                if (!_rectInside(next, o.rect)) blocked = true;
              } else if (_rectsOverlap(next, o.rect) &&
                  !_rectsOverlap(r.rect, o.rect)) {
                blocked = true;
              }
            }
            if (blocked) break;
            moved = next;
            if (!hit(moved)) break;
          }
          if (!hit(moved)) r.rect = moved;
        }
      }
    }
    _dropped[sheetId] = dropped;
    derived.sort((p, q) => _cmpRect(p.rect, q.rect));
    return [...fixtureRooms, ...derived];
  }

  /// Cuts [p] and [q] apart by one wall; false when their points interleave.
  bool _separate(_Room p, _Room q, List<ArchPoint> clearPts) {
    final clear = px(kArchClearM);
    final pb = _bbox(p.members), qb = _bbox(q.members);
    // Gap between the member boxes on each axis (positive when apart).
    final gapX = math.max(qb.x0 - pb.x1, pb.x0 - qb.x1);
    final gapY = math.max(qb.y0 - pb.y1, pb.y0 - qb.y1);
    for (final xAxis in gapX >= gapY ? const [true, false] : const [false, true]) {
      final gap = xAxis ? gapX : gapY;
      if (gap < 2 * clear - _eps) continue;
      final pFirst = xAxis ? pb.x1 <= qb.x0 : pb.y1 <= qb.y0;
      final lo = (xAxis ? (pFirst ? pb.x1 : qb.x1) : (pFirst ? pb.y1 : qb.y1)) +
          clear;
      final hi = (xAxis ? (pFirst ? qb.x0 : pb.x0) : (pFirst ? qb.y0 : pb.y0)) -
          clear;
      final un = _union(p.rect, q.rect);
      final mid = _snapNear((lo + hi) / 2, kArchSnapPx);
      double? cut;
      for (var k = 0; k <= 40 && cut == null; k++) {
        for (final c in k == 0
            ? [mid]
            : [mid - k * kArchSnapPx, mid + k * kArchSnapPx]) {
          if (c < lo - _eps || c > hi + _eps) continue;
          final piece = xAxis
              ? _Piece(true, c, un.y0, un.y1, ArchWallClass.wetRoom)
              : _Piece(false, c, un.x0, un.x1, ArchWallClass.wetRoom);
          var hit = false;
          for (final pt in clearPts) {
            if (_distPointPiece(pt, piece) < clear - _eps) {
              hit = true;
              break;
            }
          }
          if (!hit) {
            cut = c;
            break;
          }
        }
      }
      cut ??= (mid >= lo - _eps && mid <= hi + _eps) ? mid : null;
      if (cut == null) continue;
      final first = pFirst ? p : q, second = pFirst ? q : p;
      if (xAxis) {
        first
          ..rect = (
            x0: first.rect.x0,
            y0: first.rect.y0,
            x1: math.min(first.rect.x1, cut),
            y1: first.rect.y1
          )
          ..locked[2] = true;
        second
          ..rect = (
            x0: math.max(second.rect.x0, cut),
            y0: second.rect.y0,
            x1: second.rect.x1,
            y1: second.rect.y1
          )
          ..locked[0] = true;
      } else {
        first
          ..rect = (
            x0: first.rect.x0,
            y0: first.rect.y0,
            x1: first.rect.x1,
            y1: math.min(first.rect.y1, cut)
          )
          ..locked[3] = true;
        second
          ..rect = (
            x0: second.rect.x0,
            y0: math.max(second.rect.y0, cut),
            x1: second.rect.x1,
            y1: second.rect.y1
          )
          ..locked[1] = true;
      }
      return true;
    }
    return false;
  }

  // ── Step 7: core ─────────────────────────────────────────────────────────

  ArchRect? _core;
  ArchRect? _stairs;
  List<ArchRect> _lifts = const [];

  /// True when the stairs' long side lies along x.
  bool _stairsAlongX = false;

  void _solveCore() {
    final near = px(kArchInsideM);
    final sw = px(kArchStairWM), sl = px(kArchStairLM), lift = px(kArchLiftM);
    final allRooms = [
      for (final rs in _rooms.values)
        for (final r in rs) r.rect,
      for (final s in _shafts) s.rect,
    ];
    // (lift columns, lift rows): one row, two rows, stairs only.
    final forms = <(int, int)>[
      if (program.lifts > 0) (program.lifts, 1),
      if (program.lifts > 1) ((program.lifts + 1) ~/ 2, 2),
      (0, 0),
    ];
    for (final (cols, rows) in forms) {
      ArchRect? best;
      List<num>? bestScore;
      var bestAlongX = false;
      for (final alongX in const [false, true]) {
        // Across = the short stairs side, along = its long side.
        final w = sw + cols * lift, h = sl;
        if (rows * lift > sl + _eps) continue;
        final cw = alongX ? h : w, ch = alongX ? w : h;
        for (final gx in _grid.xs) {
          for (final gy in _grid.ys) {
            for (final (ax, ay) in const [(0, 0), (-1, 0), (0, -1), (-1, -1)]) {
              final rect = (
                x0: gx + ax * cw,
                y0: gy + ay * ch,
                x1: gx + ax * cw + cw,
                y1: gy + ay * ch + ch,
              );
              if (!_rectInside(rect, _outline)) continue;
              var free = true;
              for (final p in pointsAll) {
                if (_distPointRect(p.x, p.y, rect) < near - _eps) {
                  free = false;
                  break;
                }
              }
              if (!free) continue;
              for (final r in allRooms) {
                if (_rectsOverlap(rect, r)) {
                  free = false;
                  break;
                }
              }
              if (!free) continue;
              var crossed = 0;
              for (final s in runsAll) {
                if (_segHitsRect(s, rect)) crossed++;
              }
              final cx = (rect.x0 + rect.x1) / 2, cy = (rect.y0 + rect.y1) / 2;
              final dx = cx - _coreAnchor.x, dy = cy - _coreAnchor.y;
              final score = <num>[
                crossed,
                dx * dx + dy * dy,
                rect.x0,
                rect.y0,
                alongX ? 1 : 0,
              ];
              if (bestScore == null || _less(score, bestScore)) {
                bestScore = score;
                best = rect;
                bestAlongX = alongX;
              }
            }
          }
        }
      }
      if (best == null) continue;
      _core = best;
      _stairsAlongX = bestAlongX;
      // Stairs at the low end, the lift cars beside it.
      if (bestAlongX) {
        _stairs = (x0: best.x0, y0: best.y0, x1: best.x1, y1: best.y0 + sw);
        _lifts = [
          for (var i = 0; i < program.lifts && cols > 0; i++)
            (
              x0: best.x0 + (i ~/ cols) * lift,
              y0: best.y0 + sw + (i % cols) * lift,
              x1: best.x0 + (i ~/ cols) * lift + lift,
              y1: best.y0 + sw + (i % cols) * lift + lift,
            ),
        ];
      } else {
        _stairs = (x0: best.x0, y0: best.y0, x1: best.x0 + sw, y1: best.y1);
        _lifts = [
          for (var i = 0; i < program.lifts && cols > 0; i++)
            (
              x0: best.x0 + sw + (i % cols) * lift,
              y0: best.y0 + (i ~/ cols) * lift,
              x1: best.x0 + sw + (i % cols) * lift + lift,
              y1: best.y0 + (i ~/ cols) * lift + lift,
            ),
        ];
      }
      return;
    }
    throw StateError('no core position in ${b.name}');
  }

  // ── Per-sheet assembly ───────────────────────────────────────────────────

  ArchPlan _planOf(ReferenceSheet sheet, List<ArchPoint> buildingColumns) {
    final sheetId = sheet.id;
    final clear = px(kArchClearM);
    final rooms = _rooms[sheetId] ?? const <_Room>[];
    final clearPts = clearSet(sheetId);
    final sheetNodes = nodesBySheet[sheetId] ?? const <_Node>[];
    final runs = runsBySheet[sheetId] ?? const <_Seg>[];
    final netPts = _uniqueSorted([
      for (final n in sheetNodes) n.p,
    ]);
    final elecPts = _uniqueSorted([
      for (final e in elec)
        if (e.sheetId == sheetId) (x: e.x, y: e.y),
    ]);
    final shaftsHere = [
      for (final s in _shafts)
        if (sheet.floorIndex >= s.fromFloor && sheet.floorIndex <= s.toFloor)
          s.rect,
    ];

    // Step 12 — the part-plan window.
    final outdoor = <ArchOutdoor>[
      for (final n in sheetNodes)
        if (n.cat == _Cat.outdoor)
          (x: n.x, y: n.y, state: _outdoorState(n.x, n.y, _outline)),
    ];
    // Drawn points keep the view margin; a derived room or a shaft only
    // has to be whole. A room the FIXTURE drew is not content: the window
    // holds it as far as its own nodes reach and cuts the rest with a
    // break line (it can be far larger than the pipework in it).
    final vm = px(kArchViewMarginM), rm = px(kArchViewRoomMarginM);
    List<ArchPoint> contentFor(double vm) {
      final content = <ArchPoint>[
        for (final p in [
          ...clearPts,
          for (final o in outdoor)
            if (o.state != ArchOutdoorState.outside) (x: o.x, y: o.y),
        ]) ...[
          (x: p.x - vm, y: p.y - vm),
          (x: p.x + vm, y: p.y + vm),
        ],
        for (final r in [
          for (final r in rooms)
            if (!r.fixture) r.rect,
          ...shaftsHere,
        ]) ...[
          (x: r.x0 - rm, y: r.y0 - rm),
          (x: r.x1 + rm, y: r.y1 + rm),
        ],
      ];
      return [
        for (final p in content)
          (
            x: p.x.clamp(_outline.x0, _outline.x1).toDouble(),
            y: p.y.clamp(_outline.y0, _outline.y1).toDouble()
          ),
      ];
    }

    final content = contentFor(vm);
    var view = _outline;
    var whole = true;
    if (content.isNotEmpty) {
      // The window is the content box on the 5 px snap lattice; an edge
      // that would leave only a sliver of the building beyond it goes to
      // the outline instead.
      final sliver = px(kArchViewSliverM);
      double low(double v, double edge) {
        final w = _snapDown(v, kArchSnapPx);
        return w - edge <= sliver + _eps ? edge : w;
      }

      double high(double v, double edge) {
        final w = _snapUp(v, kArchSnapPx);
        return edge - w <= sliver + _eps ? edge : w;
      }

      ArchRect snapOf(List<ArchPoint> content) {
        final box = _bbox(content);
        return (
          x0: low(box.x0, _outline.x0),
          y0: low(box.y0, _outline.y0),
          x1: high(box.x1, _outline.x1),
          y1: high(box.y1, _outline.y1),
        );
      }

      var snapped = snapOf(content);
      // Round O fix — the sheet has room for more than the content: each
      // axis grows to what the viewport holds at the content's own rung.
      // The rung is that of what the window DRAWS: a column standing on an
      // edge reaches its radius past it.
      final colR = px(kArchColumnRadiusM);
      int drawnRung(ArchRect v) {
        var x0 = v.x0, y0 = v.y0, x1 = v.x1, y1 = v.y1;
        for (final c in buildingColumns) {
          if (!_pointInRect(c.x, c.y, v, _eps)) continue;
          x0 = math.min(x0, c.x - colR);
          y0 = math.min(y0, c.y - colR);
          x1 = math.max(x1, c.x + colR);
          y1 = math.max(y1, c.y + colR);
        }
        return rungOf(x1 - x0, y1 - y0);
      }

      var rung = drawnRung(snapped);
      // Round K fix — a sheet issued with its grid: the bubbles stand in
      // the margins, so where the content misses a finer rung only by the
      // strip the fit reserves for them, the VIEW margin gives it up (half
      // the strip, at that finer rung, on each side; never below the wall
      // clearance) instead of the sheet dropping a rung.
      if (viewportInsetM > 0 && rung > 0) {
        final tight = math.max(px(kArchClearM),
            vm - px(viewportInsetM * kArchIssuedLadder[rung - 1] / 2));
        final s2 = snapOf(contentFor(tight));
        final r2 = drawnRung(s2);
        if (r2 < rung) {
          snapped = s2;
          rung = r2;
        }
      }
      final n = kArchIssuedLadder[rung];
      (double, double) grown(
          double lo, double hi, double oLo, double oHi, double paperM) {
        final cap = px(paperM * n * kArchViewFill) - 2 * colR;
        if (oHi - oLo <= cap + _eps) return (oLo, oHi);
        if (hi - lo >= cap - _eps) return (lo, hi);
        var a = (lo + hi) / 2 - cap / 2;
        a = math.min(math.max(a, oLo), oHi - cap);
        final x0 = math.min(lo, _snapUp(a, kArchSnapPx));
        final x1 = math.max(hi, _snapDown(a + cap, kArchSnapPx));
        // A sliver of building beyond the window: stop at the content side
        // rather than cut a wall-thin strip (the window may not grow).
        return (
          x0 - oLo <= sliver + _eps ? oLo : x0,
          oHi - x1 <= sliver + _eps ? oHi : x1,
        );
      }

      final (gx0, gx1) = grown(
          snapped.x0, snapped.x1, _outline.x0, _outline.x1,
          kArchViewportWM - viewportInsetM);
      final (gy0, gy1) = grown(
          snapped.y0, snapped.y1, _outline.y0, _outline.y1,
          kArchViewportHM - viewportInsetM);
      var grownView = (x0: gx0, y0: gy0, x1: gx1, y1: gy1);
      if (drawnRung(grownView) != rung) grownView = snapped;
      // The core is shown whole wherever taking it in keeps the rung.
      final core = _core;
      if (core != null && !_rectInside(core, grownView)) {
        final withCore = _union(grownView, core);
        if (drawnRung(withCore) == rung) {
          grownView = withCore;
        }
      }
      view = grownView;
      whole = (view.x0 - _outline.x0).abs() <= _eps &&
          (view.y0 - _outline.y0).abs() <= _eps &&
          (view.x1 - _outline.x1).abs() <= _eps &&
          (view.y1 - _outline.y1).abs() <= _eps;
      if (whole) view = _outline;
    }
    final hint = hints[sheetId];
    final scaleN = hint?.scale ??
        kArchIssuedLadder[rungOf(view.x1 - view.x0, view.y1 - view.y0)];
    final labelCapM = kArchNamePaperM * scaleN;
    final capPx = px(labelCapM);

    final showsCore = _core != null && _rectInside(_core!, view);

    // Walls.
    var pieces = <_Piece>[
      ..._rectPieces(_outline, ArchWallClass.outline),
      for (final s in shaftsHere) ..._rectPieces(s, ArchWallClass.shaft),
      for (final r in rooms) ..._rectPieces(r.rect, r.cls),
      for (final s in _splitLines(_grid))
        _Piece(s.vertical, s.c, s.lo, s.hi, ArchWallClass.split),
      if (showsCore) ...[
        ..._rectPieces(_core!, ArchWallClass.core),
        ..._rectPieces(_stairs!, ArchWallClass.core),
        for (final l in _lifts) ..._rectPieces(l, ArchWallClass.core),
      ],
    ];
    pieces = _normalize(pieces);

    // A wall never runs through a shaft or the core; a party wall never
    // through a room.
    final solids = [
      ...shaftsHere,
      if (showsCore) _core!,
    ];
    List<_Piece> cutInside(List<_Piece> src, List<ArchRect> rects,
        bool Function(_Piece) applies) {
      var out = src;
      for (final r in rects) {
        final next = <_Piece>[];
        for (final p in out) {
          if (!applies(p)) {
            next.add(p);
            continue;
          }
          final inside = p.vertical
              ? p.c > r.x0 + _eps && p.c < r.x1 - _eps
              : p.c > r.y0 + _eps && p.c < r.y1 - _eps;
          if (!inside) {
            next.add(p);
            continue;
          }
          next.addAll(
              _subtract(p, p.vertical ? r.y0 : r.x0, p.vertical ? r.y1 : r.x1));
        }
        out = next;
      }
      return out;
    }

    pieces = cutInside(
        pieces,
        solids,
        (p) =>
            p.cls != ArchWallClass.outline &&
            p.cls != ArchWallClass.shaft &&
            p.cls != ArchWallClass.core);
    pieces = cutInside(pieces, [for (final r in rooms) r.rect],
        (p) => p.cls == ArchWallClass.split);

    // Step 9 — what could not move is cut: a gap round the point.
    final wallGaps = <ArchWallGap>[];
    final gapHalf = 2 * clear;
    var guard = 0;
    var again = true;
    while (again && guard++ < 64) {
      again = false;
      final next = <_Piece>[];
      for (final p in pieces) {
        ArchPoint? hit;
        if (p.cls != ArchWallClass.outline) {
          for (final q in clearPts) {
            if (_distPointPiece(q, p) < clear - _eps) {
              hit = q;
              break;
            }
          }
        }
        if (hit == null) {
          next.add(p);
          continue;
        }
        again = true;
        final t = p.vertical ? hit.y : hit.x;
        wallGaps.add((cls: p.cls, x: hit.x, y: hit.y));
        next.addAll(_subtract(p, t - gapHalf, t + gapHalf));
      }
      pieces = next;
    }

    // The window: only what lies inside it; nothing on a cut edge.
    bool onCut(bool vertical, double c) => vertical
        ? ((c - view.x0).abs() <= _eps && (view.x0 - _outline.x0).abs() > _eps) ||
            ((c - view.x1).abs() <= _eps && (view.x1 - _outline.x1).abs() > _eps)
        : ((c - view.y0).abs() <= _eps && (view.y0 - _outline.y0).abs() > _eps) ||
            ((c - view.y1).abs() <= _eps && (view.y1 - _outline.y1).abs() > _eps);

    // Step 10 — doors.
    final openings = <ArchOpening>[];
    final swings = <ArchArc>[];
    final lines = <ArchLine>[];
    final ocx = (_outline.x0 + _outline.x1) / 2;
    final ocy = (_outline.y0 + _outline.y1) / 2;
    final blockers = [
      for (final r in rooms) r.rect,
      ...shaftsHere,
      if (showsCore) _core!,
    ];
    for (var ri = 0; ri < rooms.length; ri++) {
      final room = rooms[ri];
      final r = room.rect;
      final w = px(room.kind.startsWith('wet') ? kArchDoorWetM : kArchDoorM);
      final rcx = (r.x0 + r.x1) / 2, rcy = (r.y0 + r.y1) / 2;
      final dx = ocx - rcx, dy = ocy - rcy;
      // Sides clockwise from north: 1 north, 2 east, 3 south, 0 west.
      const clockwise = [1, 2, 3, 0];
      final facing = dx.abs() > dy.abs() + _eps
          ? (dx > 0 ? 2 : 0)
          : (dy.abs() > dx.abs() + _eps ? (dy > 0 ? 3 : 1) : 1);
      final start = clockwise.indexOf(facing);
      ArchOpening? fallback;
      var placed = false;
      for (var k = 0; k < 4 && !placed; k++) {
        final side = clockwise[(start + k) % 4];
        final onOutline = switch (side) {
          0 => (r.x0 - _outline.x0).abs() <= _eps,
          1 => (r.y0 - _outline.y0).abs() <= _eps,
          2 => (r.x1 - _outline.x1).abs() <= _eps,
          _ => (r.y1 - _outline.y1).abs() <= _eps,
        };
        if (onOutline) continue;
        final vertical = side == 0 || side == 2;
        final c = switch (side) { 0 => r.x0, 1 => r.y0, 2 => r.x1, _ => r.y1 };
        // Only the stretch of the wall the window shows.
        if (c < (vertical ? view.x0 : view.y0) - _eps ||
            c > (vertical ? view.x1 : view.y1) + _eps ||
            onCut(vertical, c)) {
          continue;
        }
        final lo = math.max(vertical ? r.y0 : r.x0, vertical ? view.y0 : view.x0);
        final hi = math.min(vertical ? r.y1 : r.x1, vertical ? view.y1 : view.x1);
        // Stretches of this wall another room, shaft or the core touches.
        final taken = <(double, double)>[];
        for (final o in blockers) {
          if (identical(o, r) || _rectInside(r, o)) continue;
          final touches = vertical
              ? o.x0 <= c + _eps && o.x1 >= c - _eps
              : o.y0 <= c + _eps && o.y1 >= c - _eps;
          if (touches) taken.add(vertical ? (o.y0, o.y1) : (o.x0, o.x1));
        }
        (double, double)? best;
        for (var t = _snapUp(lo + w / 2 + kArchSnapPx, kArchSnapPx);
            t <= hi - w / 2 - kArchSnapPx + _eps;
            t += kArchSnapPx) {
          final a = t - w / 2, z = t + w / 2;
          if (taken.any((s) => a < s.$2 + clear && z > s.$1 - clear)) continue;
          // Farthest from every point and every run crossing this wall.
          var d = double.infinity;
          for (final q in clearPts) {
            d = math.min(
                d,
                vertical
                    ? _distPointSeg(q.x, q.y, c, a, c, z)
                    : _distPointSeg(q.x, q.y, a, c, z, c));
          }
          for (final s in runs) {
            final p1 = vertical ? s.x1 : s.y1, p2 = vertical ? s.x2 : s.y2;
            if ((p1 - c) * (p2 - c) > 0) continue;
            final den = p2 - p1;
            final along = den == 0
                ? null
                : (vertical
                    ? s.y1 + (c - p1) / den * (s.y2 - s.y1)
                    : s.x1 + (c - p1) / den * (s.x2 - s.x1));
            if (along == null) {
              // A run lying on the wall line.
              final r1 = vertical ? s.y1 : s.x1, r2 = vertical ? s.y2 : s.x2;
              if (math.min(r1, r2) < z && math.max(r1, r2) > a) d = 0;
            } else {
              d = math.min(d, math.max(0, math.max(a - along, along - z)));
            }
          }
          if (d < clear - _eps) continue;
          if (best == null || d > best.$2 + _eps) best = (t, d);
        }
        if (best == null) continue;
        final a = best.$1 - w / 2, z = best.$1 + w / 2;
        // The swing: hinge at the low end first, into the room.
        ArchArc? swing;
        for (final hingeLow in const [true, false]) {
          final hx = vertical ? c : (hingeLow ? a : z);
          final hy = vertical ? (hingeLow ? a : z) : c;
          final quadrant = switch (side) {
            1 => hingeLow ? 3 : 2,
            3 => hingeLow ? 0 : 1,
            0 => hingeLow ? 3 : 0,
            _ => hingeLow ? 2 : 1,
          };
          final arc = ArchArc(hx, hy, w, quadrant);
          final sq = arc.square;
          if (!_rectInside(sq, r) || !_rectInside(sq, view)) continue;
          var free = true;
          for (final q in [...netPts, ...elecPts]) {
            if (_pointInRect(q.x, q.y, sq, clear)) {
              free = false;
              break;
            }
          }
          for (final o in blockers) {
            if (!identical(o, r) && !_rectInside(r, o) && _rectsOverlap(o, sq)) {
              free = false;
            }
          }
          if (free) {
            swing = arc;
            break;
          }
        }
        final opening = (
          room: ri,
          vertical: vertical,
          c: c,
          lo: a,
          hi: z,
          leaf: swing != null,
        );
        if (swing == null) {
          fallback ??= opening;
          continue;
        }
        openings.add(opening);
        swings.add(swing);
        final sq = swing.square;
        // The leaf stands open, square to the wall.
        lines.add(vertical
            ? (
                x1: swing.cx,
                y1: swing.cy,
                x2: side == 0 ? sq.x1 : sq.x0,
                y2: swing.cy,
                layer: 'A-DOOR'
              )
            : (
                x1: swing.cx,
                y1: swing.cy,
                x2: swing.cx,
                y2: side == 1 ? sq.y1 : sq.y0,
                layer: 'A-DOOR'
              ));
        placed = true;
      }
      if (!placed && fallback != null) openings.add(fallback);
    }
    for (final o in openings) {
      pieces = [
        for (final p in pieces)
          if (p.vertical == o.vertical && (p.c - o.c).abs() <= _eps)
            ..._subtract(p, o.lo, o.hi)
          else
            p,
      ];
    }

    final walls = <ArchWall>[];
    for (final p in pieces) {
      final cLo = p.vertical ? view.x0 : view.y0;
      final cHi = p.vertical ? view.x1 : view.y1;
      if (p.c < cLo - _eps || p.c > cHi + _eps || onCut(p.vertical, p.c)) {
        continue;
      }
      final lo = math.max(p.lo, p.vertical ? view.y0 : view.x0);
      final hi = math.min(p.hi, p.vertical ? view.y1 : view.x1);
      if (hi - lo <= _eps) continue;
      walls.add(p.vertical
          ? ArchWall(p.c, lo, p.c, hi, p.cls)
          : ArchWall(lo, p.c, hi, p.c, p.cls));
    }
    walls.sort((p, q) {
      var c = p.x1.compareTo(q.x1);
      if (c != 0) return c;
      c = p.y1.compareTo(q.y1);
      if (c != 0) return c;
      c = p.x2.compareTo(q.x2);
      return c != 0 ? c : p.y2.compareTo(q.y2);
    });

    final columns = [
      for (final c in buildingColumns)
        if (_pointInRect(c.x, c.y, view, _eps)) c,
    ];

    // Core furniture.
    if (showsCore) {
      final st = _stairs!;
      final tread = px(kArchTreadM);
      if (_stairsAlongX) {
        final landing = (st.y1 - st.y0) / 2;
        final mid = (st.y0 + st.y1) / 2;
        for (var x = st.x0 + landing; x < st.x1 - _eps; x += tread) {
          lines.add((x1: x, y1: st.y0, x2: x, y2: st.y1, layer: 'A-FLOR-STRS'));
        }
        lines.add((
          x1: st.x0 + landing,
          y1: mid,
          x2: st.x1,
          y2: mid,
          layer: 'A-FLOR-STRS'
        ));
      } else {
        final landing = (st.x1 - st.x0) / 2;
        final mid = (st.x0 + st.x1) / 2;
        for (var y = st.y0 + landing; y < st.y1 - _eps; y += tread) {
          lines.add((x1: st.x0, y1: y, x2: st.x1, y2: y, layer: 'A-FLOR-STRS'));
        }
        lines.add((
          x1: mid,
          y1: st.y0 + landing,
          x2: mid,
          y2: st.y1,
          layer: 'A-FLOR-STRS'
        ));
      }
      for (final l in _lifts) {
        lines
          ..add((x1: l.x0, y1: l.y0, x2: l.x1, y2: l.y1, layer: 'A-FLOR-EVTR'))
          ..add((x1: l.x0, y1: l.y1, x2: l.x1, y2: l.y0, layer: 'A-FLOR-EVTR'));
      }
    }

    // Break lines on every cut edge: a LONG-BREAK line — the cut drawn with
    // a zigzag every [kArchBreakPitchCaps] cap heights along its whole
    // length (at least two), so a cut edge never reads as a wall. The
    // zigzag turns INTO the window only, so the window is exactly what the
    // sheet draws (the issued fit unions the drawn extent).
    // Sized by the rung the window fills (never by a measured scale), so
    // the drawn extent is the same with and without [ArchSheetHint].
    final breakCapPx = px(kArchNamePaperM *
        kArchIssuedLadder[rungOf(view.x1 - view.x0, view.y1 - view.y0)]);
    void breakLine(double x1, double y1, double x2, double y2) {
      final vertical = x1 == x2;
      final lo = vertical ? y1 : x1, hi = vertical ? y2 : x2;
      final z = kArchBreakZigCaps * breakCapPx;
      final count = math.max(
          2, ((hi - lo) / (kArchBreakPitchCaps * breakCapPx) + 1e-9).floor());
      // +1 when the window lies on the greater side of this edge.
      final into = vertical
          ? ((x1 - view.x0).abs() <= _eps ? 1.0 : -1.0)
          : ((y1 - view.y0).abs() <= _eps ? 1.0 : -1.0);
      ArchPoint at(double along, double across) => vertical
          ? (x: x1 + into * across, y: along)
          : (x: along, y: y1 + into * across);
      final pts = <ArchPoint>[at(lo, 0)];
      for (var i = 0; i < count; i++) {
        final m = lo + (hi - lo) * (i + 0.5) / count;
        if (m - z <= lo + _eps || m + z >= hi - _eps) continue;
        pts
          ..add(at(m - z, 0))
          ..add(at(m - z / 2, z))
          ..add(at(m, 0))
          ..add(at(m + z / 2, z))
          ..add(at(m + z, 0));
      }
      pts.add(at(hi, 0));
      for (var i = 0; i + 1 < pts.length; i++) {
        lines.add((
          x1: pts[i].x,
          y1: pts[i].y,
          x2: pts[i + 1].x,
          y2: pts[i + 1].y,
          layer: 'A-ANNO-BRKL'
        ));
      }
    }

    if ((view.x0 - _outline.x0).abs() > _eps) {
      breakLine(view.x0, view.y0, view.x0, view.y1);
    }
    if ((view.x1 - _outline.x1).abs() > _eps) {
      breakLine(view.x1, view.y0, view.x1, view.y1);
    }
    if ((view.y0 - _outline.y0).abs() > _eps) {
      breakLine(view.x0, view.y0, view.x1, view.y0);
    }
    if ((view.y1 - _outline.y1).abs() > _eps) {
      breakLine(view.x0, view.y1, view.x1, view.y1);
    }

    // Step 11 — names. A name prints WHOLE or not at all: its box, grown
    // by the pad, touches no wall, column, door, break line, run or node
    // symbol, and (round O fix) nothing the issued sheets print over the
    // background — the measured tag / key / symbol boxes and strokes of
    // [ArchSheetHint] — and stays out of every detail window.
    final labels = <ArchLabel>[];
    final pad = math.max(4.0, kArchNamePadCaps * capPx);
    final taken = <ArchRect>[
      for (final a in swings) a.square,
      for (final c in columns)
        _grow((x0: c.x, y0: c.y, x1: c.x, y1: c.y), px(kArchColumnRadiusM)),
      ...?hint?.boxes,
      ...?hint?.windows,
    ];
    final strokes = <_Seg>[
      for (final w in walls) _Seg(w.x1, w.y1, w.x2, w.y2),
      for (final l in lines)
        if (l.layer != 'A-FLOR-STRS' && l.layer != 'A-FLOR-EVTR')
          _Seg(l.x1, l.y1, l.x2, l.y2),
      ...runs,
      for (final g in hint?.segments ?? const <ArchSegment>[])
        _Seg(g.x1, g.y1, g.x2, g.y2),
    ];
    final nodeClear = math.max(
        px(kArchNameNodeClearM), px(kArchSymbolPaperM * scaleN) / 2 + pad);
    final elecClear = math.max(px(kArchNameElecClearM), nodeClear);
    void place(String text, ArchRect within, List<ArchRect> avoid,
        {double step = kArchSnapPx}) {
      if (text.isEmpty || !archCanLetter(text)) return;
      final w = archTextWidth(text, capPx), h = capPx;
      final x0 = _snapUp(within.x0 + w / 2 + pad, step);
      final x1 = within.x1 - w / 2 - pad;
      final y0 = _snapUp(within.y0 + h / 2 + pad, step);
      final y1 = within.y1 - h / 2 - pad;
      final mx = (within.x0 + within.x1) / 2, my = (within.y0 + within.y1) / 2;
      ArchPoint? best;
      List<num>? bestScore;
      for (var y = y0; y <= y1 + _eps; y += step) {
        for (var x = x0; x <= x1 + _eps; x += step) {
          final box = (x0: x - w / 2, y0: y - h / 2, x1: x + w / 2, y1: y + h / 2);
          final padded = _grow(box, pad);
          var ok = true;
          for (final a in [...avoid, ...taken]) {
            if (_rectsOverlap(padded, a)) {
              ok = false;
              break;
            }
          }
          if (!ok) continue;
          var d = double.infinity;
          for (final q in netPts) {
            final dq = _distPointRect(q.x, q.y, box);
            if (dq < nodeClear - _eps) ok = false;
            d = math.min(d, dq);
          }
          for (final q in elecPts) {
            final dq = _distPointRect(q.x, q.y, box);
            if (dq < elecClear - _eps) ok = false;
            d = math.min(d, dq);
          }
          if (!ok) continue;
          for (final s in strokes) {
            if (math.max(s.x1, s.x2) < padded.x0 ||
                math.min(s.x1, s.x2) > padded.x1 ||
                math.max(s.y1, s.y2) < padded.y0 ||
                math.min(s.y1, s.y2) > padded.y1) {
              continue;
            }
            if (_segHitsRect(s, padded)) {
              ok = false;
              break;
            }
          }
          if (!ok) continue;
          final score = <num>[
            -math.min(d, 4 * nodeClear),
            (x - mx).abs() + (y - my).abs(),
            y,
            x,
          ];
          if (bestScore == null || _less(score, bestScore)) {
            bestScore = score;
            best = (x: x, y: y);
          }
        }
      }
      if (best == null) return;
      labels.add(ArchLabel(text, best.x, best.y, capPx));
      taken.add((
        x0: best.x - w / 2,
        y0: best.y - h / 2,
        x1: best.x + w / 2,
        y1: best.y + h / 2
      ));
    }

    // Small rooms first, so a sub-room is named before its parent.
    final order = [for (var i = 0; i < rooms.length; i++) i]
      ..sort((p, q) {
        final a = rooms[p].rect, c = rooms[q].rect;
        final byArea = ((a.x1 - a.x0) * (a.y1 - a.y0))
            .compareTo((c.x1 - c.x0) * (c.y1 - c.y0));
        return byArea != 0 ? byArea : _cmpRect(a, c);
      });
    for (final i in order) {
      final room = rooms[i];
      // Round K fix — a room the fixture drew is named by the ISSUED sheet
      // itself (the app's room label, name over area): the background does
      // not letter it a second time.
      if (appNamesFixtureRooms && room.fixture) continue;
      final shown = _clamp(room.rect, view);
      if (shown.x1 - shown.x0 <= _eps || shown.y1 - shown.y0 <= _eps) continue;
      place(room.name, shown, [
        for (final o in rooms)
          if (!identical(o, room) && !_rectInside(room.rect, o.rect)) o.rect,
        ...shaftsHere,
        if (showsCore) _core!,
      ]);
    }
    if (showsCore) {
      place(program.names['stairs'] ?? '', _stairs!, const []);
      for (final l in _lifts) {
        place(program.names['lift'] ?? '', l, const []);
      }
    }
    for (final s in shaftsHere) {
      place(program.names['shaft'] ?? '', s, const []);
    }
    // The open-plan name: one per unit of a party-wall row (the bay
    // between two party walls), else one per sheet — unless a drawn room
    // there already bears it.
    final open = program.names['open'] ?? '';
    final bays = <ArchRect>[
      if (program.partyWallsOnEveryXLine)
        for (var i = 0; i + 1 < _grid.xs.length; i++)
          (x0: _grid.xs[i], y0: _outline.y0, x1: _grid.xs[i + 1], y1: _outline.y1)
      else
        _outline,
    ];
    for (final bay in bays) {
      final shown = _clamp(bay, view);
      if (shown.x1 - shown.x0 <= _eps || shown.y1 - shown.y0 <= _eps) continue;
      // A bay of the row that holds no drawn point on any floor is no
      // unit (the stair bay at the row's end).
      if (program.partyWallsOnEveryXLine &&
          !pointsAll.any((q) => _pointInRect(q.x, q.y, bay))) {
        continue;
      }
      final named = rooms.any((r) =>
          r.name.startsWith(open) &&
          _rectsOverlap(r.rect, bay) &&
          ((appNamesFixtureRooms && r.fixture) ||
              labels.any((l) =>
                  l.text == r.name && _pointInRect(l.cx, l.cy, r.rect))));
      place(
        named ? '' : open,
        shown,
        [
          for (final r in rooms) r.rect,
          ...shaftsHere,
          if (showsCore) _core!,
        ],
        step: program.partyWallsOnEveryXLine ? kArchSnapPx : 5 * kArchSnapPx,
      );
    }

    // A name printed over the stair treads or a lift cross knocks them
    // out, so it reads.
    final clearLines = <ArchLine>[];
    for (final l in lines) {
      if (l.layer != 'A-FLOR-STRS' && l.layer != 'A-FLOR-EVTR') {
        clearLines.add(l);
        continue;
      }
      var parts = [l];
      for (final lab in labels) {
        final w = archTextWidth(lab.text, lab.heightPx), h = lab.heightPx;
        final box = (
          x0: lab.cx - w / 2 - 3,
          y0: lab.cy - h / 2 - 3,
          x1: lab.cx + w / 2 + 3,
          y1: lab.cy + h / 2 + 3,
        );
        parts = [
          for (final part in parts) ..._lineOutsideRect(part, box),
        ];
      }
      clearLines.addAll(parts);
    }

    return ArchPlan(
      sheetId: sheetId,
      floorIndex: sheet.floorIndex,
      view: view,
      wholeBuilding: whole,
      rooms: [for (final r in rooms) ArchRoom(r.kind, r.name, r.rect)],
      walls: walls,
      columns: columns,
      columnRadiusPx: px(kArchColumnRadiusM),
      squareColumns: program.squareColumns,
      openings: openings,
      doorSwings: swings,
      lines: clearLines,
      labels: labels,
      labelCapM: labelCapM,
      wallGaps: wallGaps,
      droppedRooms: _dropped[sheetId] ?? 0,
      outdoor: outdoor,
      showsCore: showsCore,
      shafts: shaftsHere,
    );
  }

  ArchPlanSet build() {
    _solveGrid();
    _solveShafts();
    _solveRooms();
    _solveCore();
    // A column never stands inside the core.
    final core = _core;
    final columns = [
      for (final c in _columns)
        if (core == null ||
            !(c.x > core.x0 + _eps &&
                c.x < core.x1 - _eps &&
                c.y > core.y0 + _eps &&
                c.y < core.y1 - _eps))
          c,
    ];
    final building = ArchBuilding(
      grid: _grid,
      outline: _outline,
      core: _core,
      stairs: _stairs,
      liftCars: List.unmodifiable(_lifts),
      shafts: List.unmodifiable(_shafts),
      columns: List.unmodifiable(columns),
      skippedColumns: _skipped,
      metersPerPixel: mpp,
    );
    return ArchPlanSet(building, {
      for (final s in b.sheets) s.id: _planOf(s, columns),
    });
  }
}

// ── Serializer ─────────────────────────────────────────────────────────────

/// At most 2 decimals, trailing zeros trimmed.
String _num(double v) {
  var s = v.toStringAsFixed(2);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s == '-0' ? '0' : s;
}

/// The DXF angles (CCW, y up) of each sheet-space quadrant.
const List<(int, int)> _quadrantAngles = [(0, 90), (90, 180), (180, 270), (270, 360)];

/// [plan] as a minimal R12 DXF: ENTITIES only (LINE, CIRCLE, ARC). World
/// units are sheet px with y UP (`wy = sheetH - y`), so a sheet loaded with
/// `dxfFrame = DxfBounds(0, 0, W, H)` registers 1:1. Pure.
String referenceArchPlanDxf(ArchPlan plan, {required double sheetH}) {
  final b = StringBuffer();
  void g(int code, String v) {
    b
      ..writeln(code)
      ..writeln(v);
  }

  void line(String layer, double x1, double y1, double x2, double y2) {
    g(0, 'LINE');
    g(8, layer);
    g(10, _num(x1));
    g(20, _num(sheetH - y1));
    g(11, _num(x2));
    g(21, _num(sheetH - y2));
  }

  g(0, 'SECTION');
  g(2, 'ENTITIES');
  for (final w in plan.walls) {
    line('A-WALL', w.x1, w.y1, w.x2, w.y2);
  }
  for (final c in plan.columns) {
    if (plan.squareColumns) {
      final r = plan.columnRadiusPx;
      line('A-COLS', c.x - r, c.y - r, c.x + r, c.y - r);
      line('A-COLS', c.x + r, c.y - r, c.x + r, c.y + r);
      line('A-COLS', c.x + r, c.y + r, c.x - r, c.y + r);
      line('A-COLS', c.x - r, c.y + r, c.x - r, c.y - r);
      continue;
    }
    g(0, 'CIRCLE');
    g(8, 'A-COLS');
    g(10, _num(c.x));
    g(20, _num(sheetH - c.y));
    g(40, _num(plan.columnRadiusPx));
  }
  for (final a in plan.doorSwings) {
    final (start, end) = _quadrantAngles[a.quadrant];
    g(0, 'ARC');
    g(8, 'A-DOOR');
    g(10, _num(a.cx));
    g(20, _num(sheetH - a.cy));
    g(40, _num(a.r));
    g(50, '$start');
    g(51, '$end');
  }
  for (final l in plan.lines) {
    line(l.layer, l.x1, l.y1, l.x2, l.y2);
  }
  for (final l in plan.labels) {
    for (final s in l.strokes) {
      line('A-ANNO-ROOM', s.x1, s.y1, s.x2, s.y2);
    }
  }
  g(0, 'ENDSEC');
  g(0, 'EOF');
  return b.toString();
}
