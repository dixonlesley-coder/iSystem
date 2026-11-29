/// Consultant-draft round I (2026-11-28) — the ONE drafting SYMBOL TABLE of the
/// issued drawings.
///
/// Every symbol a sheet draws for a model element — an equipment / fitting
/// [NodeComponent], a plumbing fixture ([FixtureSymbol], from
/// [PlumbingFixture]), an electrical layout device ([ElectricalSymbol], from a
/// panel or a circuit's [LoadKind]) and the plan markers — is defined HERE once,
/// as discipline-neutral primitives in a y-DOWN unit box (0 = top / left,
/// 1 = bottom / right), with the paper size it prints at. The plan and detail
/// sheets (PDF + DXF), their legend swatches, the mechanical riser M-201, the
/// electrical layout (PDF + DXF), the G-003 master legend and the on-canvas
/// node painter all draw from this table, so the legend swatch and the drawn
/// symbol are the same primitives by construction.
///
/// Primitives: [SymLine], [SymCircle], [SymArc] (an elliptical arc),
/// [SymFill] (a SOLID polygon) and [SymLetters] (stroke letters). The exporters
/// receive them through [symbolSldPrims] as the existing neutral [SldLine] /
/// [SldCircle] records only — an arc becomes short chords, a solid fill its
/// outline plus a dense hatch (pitch [kSymbolFillPitch] of the box, finer than
/// the branch pen, so it prints solid), and a letter its strokes — so every
/// renderer keeps its two-case switch and the PDF and the DXF stroke the SAME
/// segments. The canvas painter fills [SymFill] natively.
///
/// Conventions (Indonesian / international consultant practice): pump = circle
/// with a solid triangle pointing the flow way; valves = bow-tie; water meter =
/// circle with M; sprinkler = small circle with a cross; supply diffuser =
/// square with diagonals; return grille = square with one diagonal; hydrant
/// box = rectangle half solid; panel = rectangle half solid; lighting point =
/// circle with a cross; socket = circle with two prongs; motor = circle with M.
///
/// Pure Dart, no Flutter. Presentation only — no engineering figure.
library;

import 'dart:math' as math;

import '../electrical/load_kind.dart' show LoadKind;
import '../network/network.dart' show NodeComponent;
import '../standards/sni.dart' show PlumbingFixture;
import 'sld_sheet.dart';

// ── Primitives (unit box, y-down) ───────────────────────────────────────────

/// One symbol primitive in the y-DOWN unit box.
sealed class SymPrim {
  const SymPrim();
}

/// A straight stroke.
class SymLine extends SymPrim {
  final double x1, y1, x2, y2;
  const SymLine(this.x1, this.y1, this.x2, this.y2);
}

/// A stroked circle of radius [r] (a fraction of the box).
class SymCircle extends SymPrim {
  final double cx, cy, r;
  const SymCircle(this.cx, this.cy, this.r);
}

/// A stroked ELLIPTICAL arc about ([cx], [cy]) with radii [rx] / [ry], from
/// [startDeg] sweeping [sweepDeg] (degrees, 0 = +x, positive = clockwise on
/// the y-down page). A 360° sweep is a closed ellipse.
class SymArc extends SymPrim {
  final double cx, cy, rx, ry, startDeg, sweepDeg;
  const SymArc(this.cx, this.cy, this.rx, this.ry,
      [this.startDeg = 0, this.sweepDeg = 360]);
}

/// A SOLID (filled) closed polygon — the "filled flag" of a symbol (a pump's
/// impeller, a panel's dark half).
class SymFill extends SymPrim {
  final List<(double, double)> points;
  const SymFill(this.points);
}

/// Stroke [text] (letters from [kSymbolStrokeFont] only), centred on
/// ([cx], [cy]), [h] tall. Drawn as strokes, never as a font: a symbol letter
/// is part of the glyph, not a text entity.
class SymLetters extends SymPrim {
  final String text;
  final double cx, cy, h;
  const SymLetters(this.text, this.cx, this.cy, this.h);
}

/// One table entry: [prims] in the unit box, printed in a [paperMm] square,
/// with a short drafting [description] (documentation; never printed).
class DrawingSymbol {
  final String key;
  final List<SymPrim> prims;
  final double paperMm;
  final String description;
  const DrawingSymbol(this.key, this.prims,
      {this.paperMm = kSymbolPlanPaperMm, required this.description});
}

/// The plan / detail paper size of a node symbol: 14 pt (4.94 mm), the box the
/// plan label layout reserves ([kPlanGlyphSizeMm] / [kPlanGlyphClearMm] in
/// `plan_annotation_layout.dart` read this), so no tag prints through one.
const double kSymbolPlanPaperMm = 14 * (25.4 / 72);

/// Solid-fill hatch pitch, a fraction of the symbol box: 0.04 × 4.94 mm =
/// 0.2 mm, under the 0.35 mm branch pen, so a fill prints solid.
const double kSymbolFillPitch = 0.04;

// ── Fixture + electrical symbol kinds ───────────────────────────────────────

/// The plan symbol of a plumbing fixture (one per fixture plan code).
enum FixtureSymbol {
  waterCloset('WC'),
  urinal('UR'),
  lavatory('LAV'),
  shower('SH'),
  bathtub('BT'),
  kitchenSink('KS'),
  hoseBibb('HB'),

  /// A fixture-role node with no typed fixture (a custom / untyped fixture):
  /// the drop triangle, also the riser's fixture terminal.
  generic('FIX');

  const FixtureSymbol(this.code);

  /// The fixture's plan code (the tag printed beside it; the G-003 code).
  final String code;
}

/// The fixture symbol of [f] (null ⇒ [FixtureSymbol.generic]).
FixtureSymbol fixtureSymbolOf(PlumbingFixture? f) => switch (f) {
      PlumbingFixture.waterClosetFlushValve ||
      PlumbingFixture.waterClosetFlushTank =>
        FixtureSymbol.waterCloset,
      PlumbingFixture.urinalFlushTank ||
      PlumbingFixture.urinalFlushValve =>
        FixtureSymbol.urinal,
      PlumbingFixture.lavatory => FixtureSymbol.lavatory,
      PlumbingFixture.shower => FixtureSymbol.shower,
      PlumbingFixture.bathtub => FixtureSymbol.bathtub,
      PlumbingFixture.kitchenSink => FixtureSymbol.kitchenSink,
      PlumbingFixture.hoseBibb => FixtureSymbol.hoseBibb,
      null => FixtureSymbol.generic,
    };

/// The electrical layout device symbols (a panel, then one per load family).
enum ElectricalSymbol {
  panel('E-PNL'),
  lighting('E-LT'),
  socket('E-SO'),
  motor('E-M'),
  hvac('E-AC'),
  heating('E-H'),
  evCharger('E-EV'),
  welding('E-W'),
  capacitor('E-C'),
  ups('E-UPS'),
  load('E-LD');

  const ElectricalSymbol(this.code);

  /// The G-003 legend code.
  final String code;
}

/// The layout symbol of a load of kind [k] (a feeder is no load point; a
/// spare / general way reads as the plain load point).
ElectricalSymbol electricalSymbolOfLoad(LoadKind k) => switch (k) {
      LoadKind.lighting => ElectricalSymbol.lighting,
      LoadKind.socket => ElectricalSymbol.socket,
      LoadKind.motor || LoadKind.pump => ElectricalSymbol.motor,
      LoadKind.hvac => ElectricalSymbol.hvac,
      LoadKind.heating => ElectricalSymbol.heating,
      LoadKind.evCharger => ElectricalSymbol.evCharger,
      LoadKind.welding => ElectricalSymbol.welding,
      LoadKind.capacitor => ElectricalSymbol.capacitor,
      LoadKind.ups => ElectricalSymbol.ups,
      LoadKind.general ||
      LoadKind.spare ||
      LoadKind.feeder =>
        ElectricalSymbol.load,
    };

/// Consultant-draft round M — the schematic riser's own drawing marks that
/// stand for a MODEL element (not an annotation): the floor-level datum
/// triangle and (stage M-4) the take-off dot.
enum SchematicSymbol { levelDatum, takeOff }

// ── Table keys ──────────────────────────────────────────────────────────────

/// The table key of a component symbol.
String componentSymbolKey(NodeComponent c) => 'component.${c.name}';

/// The table key of a fixture symbol.
String fixtureSymbolKey(FixtureSymbol f) => 'fixture.${f.name}';

/// The table key of an electrical device symbol.
String electricalSymbolKey(ElectricalSymbol e) => 'electrical.${e.name}';

/// The table key of a schematic riser mark.
String schematicSymbolKey(SchematicSymbol m) => 'schematic.${m.name}';

/// The table entry of schematic riser mark [m].
DrawingSymbol schematicSymbol(SchematicSymbol m) =>
    kSymbolLibrary[schematicSymbolKey(m)]!;

/// The table entry of component [c].
DrawingSymbol componentSymbol(NodeComponent c) =>
    kSymbolLibrary[componentSymbolKey(c)]!;

/// The table entry of fixture symbol [f].
DrawingSymbol fixtureSymbol(FixtureSymbol f) =>
    kSymbolLibrary[fixtureSymbolKey(f)]!;

/// The table entry of electrical device symbol [e].
DrawingSymbol electricalSymbol(ElectricalSymbol e) =>
    kSymbolLibrary[electricalSymbolKey(e)]!;

// ── Shared shapes ───────────────────────────────────────────────────────────

List<SymPrim> _rect(double l, double t, double r, double b) => [
      SymLine(l, t, r, t),
      SymLine(r, t, r, b),
      SymLine(r, b, l, b),
      SymLine(l, b, l, t),
    ];

const List<SymPrim> _bowtie = [
  SymLine(0.2, 0.28, 0.2, 0.72),
  SymLine(0.2, 0.72, 0.5, 0.5),
  SymLine(0.5, 0.5, 0.2, 0.28),
  SymLine(0.8, 0.28, 0.8, 0.72),
  SymLine(0.8, 0.72, 0.5, 0.5),
  SymLine(0.5, 0.5, 0.8, 0.28),
];

List<SymPrim> _fan() {
  const bladeR = 0.26 * 0.9;
  return [
    const SymCircle(0.5, 0.5, 0.26),
    for (var i = 0; i < 3; i++)
      SymLine(0.5, 0.5, 0.5 + bladeR * math.cos(i * 2 * math.pi / 3),
          0.5 + bladeR * math.sin(i * 2 * math.pi / 3)),
  ];
}

DrawingSymbol _c(NodeComponent c, List<SymPrim> prims, String d) =>
    DrawingSymbol(componentSymbolKey(c), prims, description: d);

DrawingSymbol _f(FixtureSymbol f, List<SymPrim> prims, String d) =>
    DrawingSymbol(fixtureSymbolKey(f), prims, description: d);

DrawingSymbol _e(ElectricalSymbol e, List<SymPrim> prims, String d) =>
    DrawingSymbol(electricalSymbolKey(e), prims, description: d);

DrawingSymbol _s(SchematicSymbol m, List<SymPrim> prims, String d) =>
    DrawingSymbol(schematicSymbolKey(m), prims, description: d);

/// A circle with stroke letters (meter / motor / heater ...).
List<SymPrim> _circleLetters(String t, {double r = 0.34, double h = 0.30}) =>
    [SymCircle(0.5, 0.5, r), SymLetters(t, 0.5, 0.5, h)];

/// A square with stroke letters.
List<SymPrim> _squareLetters(String t, {double h = 0.26}) =>
    [..._rect(0.14, 0.14, 0.86, 0.86), SymLetters(t, 0.5, 0.5, h)];

// ── THE TABLE ───────────────────────────────────────────────────────────────

/// The one symbol table, keyed by [componentSymbolKey] /
/// [fixtureSymbolKey] / [electricalSymbolKey]. Every [NodeComponent],
/// [FixtureSymbol] and [ElectricalSymbol] has exactly one entry.
final Map<String, DrawingSymbol> kSymbolLibrary = {
  for (final s in _buildTable()) s.key: s,
};

List<DrawingSymbol> _buildTable() => [
      // ── Plant ──────────────────────────────────────────────────────────
      _c(
          NodeComponent.pump,
          const [
            SymCircle(0.5, 0.5, 0.30),
            SymFill([(0.40, 0.36), (0.68, 0.50), (0.40, 0.64)]),
          ],
          'Circle with a solid triangle pointing the flow way (right).'),
      _c(
          NodeComponent.roofTank,
          [
            ..._rect(0.22, 0.34, 0.78, 0.80),
            const SymLine(0.18, 0.34, 0.82, 0.34),
            const SymLine(0.30, 0.34, 0.50, 0.18),
            const SymLine(0.70, 0.34, 0.50, 0.18),
            const SymLine(0.28, 0.50, 0.72, 0.50),
          ],
          'Tank rectangle with a roof cap and a water line.'),
      _c(
          NodeComponent.groundTank,
          [
            ..._rect(0.20, 0.30, 0.80, 0.76),
            const SymLine(0.26, 0.44, 0.74, 0.44),
            const SymLine(0.12, 0.80, 0.88, 0.80),
          ],
          'Tank rectangle on a ground line, with a water line.'),
      _c(
          NodeComponent.boosterSet,
          const [
            SymCircle(0.36, 0.50, 0.16),
            SymFill([(0.31, 0.42), (0.45, 0.50), (0.31, 0.58)]),
            SymCircle(0.64, 0.50, 0.16),
            SymFill([(0.59, 0.42), (0.73, 0.50), (0.59, 0.58)]),
            SymLine(0.14, 0.78, 0.86, 0.78),
          ],
          'Two pump symbols on a common base line.'),
      // ── Valves ─────────────────────────────────────────────────────────
      _c(NodeComponent.gateValve, _bowtie, 'Bow-tie (two open triangles).'),
      _c(
          NodeComponent.checkValve,
          const [
            SymLine(0.2, 0.28, 0.2, 0.72),
            SymLine(0.2, 0.72, 0.5, 0.5),
            SymLine(0.5, 0.5, 0.2, 0.28),
            SymFill([(0.8, 0.28), (0.8, 0.72), (0.5, 0.5)]),
            SymLine(0.30, 0.14, 0.70, 0.14),
            SymLine(0.60, 0.08, 0.70, 0.14),
            SymLine(0.70, 0.14, 0.60, 0.20),
          ],
          'Bow-tie with the outlet half solid and a flow arrow above.'),
      _c(
          NodeComponent.prv,
          [
            ..._bowtie,
            const SymLine(0.50, 0.28, 0.50, 0.08),
            const SymLine(0.40, 0.10, 0.60, 0.10),
          ],
          'Bow-tie with an adjuster stem and spring cap.'),
      _c(
          NodeComponent.balancingValve,
          [
            ..._bowtie,
            const SymLine(0.50, 0.28, 0.50, 0.12),
            const SymCircle(0.50, 0.12, 0.06),
          ],
          'Bow-tie with a handwheel stem.'),
      // ── Drains ─────────────────────────────────────────────────────────
      _c(
          NodeComponent.roofDrain,
          const [
            SymCircle(0.50, 0.50, 0.34),
            SymCircle(0.50, 0.50, 0.18),
            SymLine(0.32, 0.50, 0.68, 0.50),
            SymLine(0.50, 0.32, 0.50, 0.68),
          ],
          'Two concentric circles (dome) with a grate cross.'),
      _c(
          NodeComponent.floorDrain,
          [
            ..._rect(0.22, 0.22, 0.78, 0.78),
            const SymLine(0.30, 0.50, 0.70, 0.50),
            const SymLine(0.50, 0.30, 0.50, 0.70),
          ],
          'Square grate with a cross.'),
      _c(
          NodeComponent.cleanout,
          [
            const SymCircle(0.50, 0.54, 0.26),
            ..._rect(0.40, 0.12, 0.60, 0.24),
          ],
          'Circle with a removable plug cap.'),
      _c(
          NodeComponent.riser,
          const [
            SymCircle(0.50, 0.50, 0.42),
            SymLine(0.34, 0.44, 0.50, 0.26),
            SymLine(0.50, 0.26, 0.66, 0.44),
            SymLine(0.34, 0.56, 0.50, 0.74),
            SymLine(0.50, 0.74, 0.66, 0.56),
          ],
          'Riser mark: circle with up and down chevrons.'),
      _c(NodeComponent.waterMeter, _circleLetters('M'),
          'Circle with the letter M.'),
      _c(
          NodeComponent.strainer,
          const [
            SymLine(0.14, 0.50, 0.86, 0.50),
            SymLine(0.50, 0.50, 0.74, 0.82),
            SymLine(0.62, 0.74, 0.84, 0.90),
          ],
          'Y-strainer: line with a diagonal screen leg.'),
      _c(
          NodeComponent.expansionTank,
          [
            ..._rect(0.34, 0.16, 0.66, 0.84),
            const SymLine(0.34, 0.50, 0.66, 0.50),
          ],
          'Upright vessel with a diaphragm line.'),
      _c(
          NodeComponent.airVent,
          const [
            SymCircle(0.50, 0.64, 0.20),
            SymLine(0.50, 0.10, 0.38, 0.30),
            SymLine(0.50, 0.10, 0.62, 0.30),
            SymLine(0.50, 0.10, 0.50, 0.44),
          ],
          'Small body with an up arrow.'),
      _c(
          NodeComponent.waterOutlet,
          const [
            SymLine(0.16, 0.30, 0.60, 0.30),
            SymLine(0.60, 0.30, 0.60, 0.46),
            SymLine(0.34, 0.30, 0.34, 0.16),
            SymLine(0.24, 0.16, 0.44, 0.16),
            SymCircle(0.60, 0.66, 0.14),
          ],
          'Tap: body, handle and spout with a drop.'),
      // ── Fire ───────────────────────────────────────────────────────────
      _c(
          NodeComponent.sprinklerHead,
          const [
            SymCircle(0.50, 0.50, 0.22),
            SymLine(0.14, 0.50, 0.86, 0.50),
            SymLine(0.50, 0.14, 0.50, 0.86),
          ],
          'Small circle with a cross (upright / pendent head).'),
      _c(
          NodeComponent.fireExtinguisher,
          [
            ..._rect(0.36, 0.34, 0.64, 0.84),
            ..._rect(0.44, 0.22, 0.56, 0.34),
            const SymLine(0.56, 0.26, 0.72, 0.26),
          ],
          'Extinguisher bottle with a valve cap.'),
      _c(
          NodeComponent.hydrantBox,
          [
            ..._rect(0.14, 0.24, 0.86, 0.76),
            const SymFill([(0.14, 0.76), (0.86, 0.76), (0.86, 0.24)]),
            const SymCircle(0.36, 0.42, 0.08),
          ],
          'Hydrant box: rectangle half solid (diagonal) with a hose ring.'),
      _c(
          NodeComponent.hoseReel,
          const [
            SymCircle(0.50, 0.50, 0.28),
            SymCircle(0.50, 0.50, 0.10),
            SymLine(0.10, 0.50, 0.22, 0.50),
          ],
          'Concentric reel rings with a feed line.'),
      _c(
          NodeComponent.pillarHydrant,
          [
            ..._rect(0.38, 0.24, 0.62, 0.80),
            const SymLine(0.26, 0.84, 0.74, 0.84),
            const SymLine(0.22, 0.50, 0.38, 0.50),
            const SymLine(0.62, 0.50, 0.78, 0.50),
            const SymCircle(0.50, 0.18, 0.08),
          ],
          'Pillar hydrant barrel on a base with two outlets.'),
      _c(
          NodeComponent.fireDeptConnection,
          const [
            SymCircle(0.36, 0.50, 0.16),
            SymCircle(0.64, 0.50, 0.16),
            SymLine(0.50, 0.10, 0.40, 0.26),
            SymLine(0.50, 0.10, 0.60, 0.26),
          ],
          'Siamese: two inlets with a feed arrow.'),
      // ── Air terminals + dampers ────────────────────────────────────────
      _c(
          NodeComponent.supplyDiffuser,
          [
            ..._rect(0.22, 0.22, 0.78, 0.78),
            const SymLine(0.22, 0.22, 0.78, 0.78),
            const SymLine(0.78, 0.22, 0.22, 0.78),
          ],
          'Square with both diagonals (4-way supply diffuser).'),
      _c(
          NodeComponent.returnGrille,
          [
            ..._rect(0.22, 0.22, 0.78, 0.78),
            const SymLine(0.22, 0.78, 0.78, 0.22),
          ],
          'Square with one diagonal (return grille).'),
      _c(
          NodeComponent.exhaustGrille,
          [
            ..._rect(0.24, 0.40, 0.76, 0.92),
            const SymLine(0.24, 0.40, 0.76, 0.92),
            const SymLine(0.50, 0.06, 0.50, 0.34),
            const SymLine(0.50, 0.06, 0.40, 0.20),
            const SymLine(0.50, 0.06, 0.60, 0.20),
          ],
          'Square with one diagonal and an out arrow (exhaust grille).'),
      _c(
          NodeComponent.linearDiffuser,
          [
            ..._rect(0.14, 0.35, 0.86, 0.65),
            const SymLine(0.14, 0.50, 0.86, 0.50),
          ],
          'Long thin slot with a centre line.'),
      _c(
          NodeComponent.volumeDamper,
          [
            ..._rect(0.22, 0.28, 0.78, 0.72),
            const SymLine(0.22, 0.28, 0.78, 0.72),
            const SymCircle(0.50, 0.50, 0.04),
          ],
          'Duct box with an angled blade and pivot.'),
      _c(
          NodeComponent.fireDamper,
          [
            ..._rect(0.22, 0.28, 0.78, 0.72),
            const SymLine(0.22, 0.28, 0.78, 0.72),
            const SymLine(0.50, 0.20, 0.60, 0.10),
          ],
          'Damper box with a fusible-link tick.'),
      _c(
          NodeComponent.motorizedDamper,
          [
            ..._rect(0.22, 0.37, 0.78, 0.79),
            const SymLine(0.22, 0.37, 0.78, 0.79),
            ..._rect(0.42, 0.10, 0.58, 0.24),
          ],
          'Damper box with an actuator on top.'),
      _c(
          NodeComponent.vavBox,
          [
            ..._rect(0.18, 0.32, 0.82, 0.68),
            const SymLine(0.10, 0.50, 0.90, 0.50),
            const SymLine(0.78, 0.43, 0.90, 0.50),
            const SymLine(0.90, 0.50, 0.78, 0.57),
          ],
          'Terminal box with a through-flow arrow.'),
      // ── Air units ──────────────────────────────────────────────────────
      _c(
          NodeComponent.ahu,
          [
            ..._rect(0.14, 0.24, 0.86, 0.76),
            const SymLine(0.30, 0.24, 0.30, 0.76),
            const SymLine(0.14, 0.24, 0.30, 0.76),
            const SymCircle(0.62, 0.50, 0.14),
          ],
          'Unit casing with a coil section (diagonal) and a fan circle.'),
      _c(
          NodeComponent.fcu,
          [
            ..._rect(0.18, 0.30, 0.82, 0.70),
            for (var i = 0; i < 3; i++) ...[
              SymLine(0.26 + 0.16 * i, 0.40, 0.34 + 0.16 * i, 0.60),
              SymLine(0.34 + 0.16 * i, 0.60, 0.42 + 0.16 * i, 0.40),
            ],
          ],
          'Fan-coil casing with a coil zig-zag.'),
      _c(
          NodeComponent.supplyFan,
          [
            ..._fan(),
            const SymLine(0.80, 0.50, 0.94, 0.50),
          ],
          'Three-blade fan in a circle with an outlet line.'),
      _c(
          NodeComponent.exhaustFan,
          [
            ..._fan(),
            const SymLine(0.94, 0.50, 0.80, 0.50),
            const SymLine(0.86, 0.44, 0.80, 0.50),
            const SymLine(0.80, 0.50, 0.86, 0.56),
          ],
          'Three-blade fan in a circle with an inlet arrow.'),
      _c(
          NodeComponent.acCassette,
          [
            ..._rect(0.20, 0.20, 0.80, 0.80),
            ..._rect(0.34, 0.34, 0.66, 0.66),
          ],
          'Ceiling cassette: square with an inset square.'),
      _c(
          NodeComponent.acSplitWall,
          [
            ..._rect(0.14, 0.38, 0.86, 0.62),
            const SymLine(0.18, 0.56, 0.82, 0.56),
          ],
          'Wall split: slim bar with a louvre line.'),
      _c(
          NodeComponent.acDucted,
          [
            ..._rect(0.16, 0.30, 0.72, 0.70),
            const SymLine(0.72, 0.50, 0.92, 0.50),
            const SymLine(0.86, 0.44, 0.92, 0.50),
            const SymLine(0.92, 0.50, 0.86, 0.56),
          ],
          'Concealed ducted unit with a supply arrow.'),
      _c(
          NodeComponent.waterHeater,
          [
            ..._rect(0.26, 0.16, 0.74, 0.84),
            const SymLine(0.36, 0.66, 0.44, 0.40),
            const SymLine(0.44, 0.40, 0.52, 0.66),
            const SymLine(0.52, 0.66, 0.60, 0.40),
            const SymLine(0.60, 0.40, 0.66, 0.66),
          ],
          'Storage vessel with a heating element zig-zag.'),

      // ── Plumbing fixtures (plan view, wall at the top) ─────────────────
      _f(
          FixtureSymbol.waterCloset,
          [
            ..._rect(0.26, 0.08, 0.74, 0.28),
            const SymArc(0.50, 0.58, 0.20, 0.30),
          ],
          'Water closet: cistern rectangle with an oval bowl.'),
      _f(
          FixtureSymbol.urinal,
          const [
            SymLine(0.24, 0.14, 0.76, 0.14),
            SymLine(0.24, 0.14, 0.24, 0.50),
            SymLine(0.76, 0.14, 0.76, 0.50),
            SymArc(0.50, 0.50, 0.26, 0.34, 0, 180),
            SymCircle(0.50, 0.56, 0.05),
          ],
          'Wall urinal: U-shaped bowl off the wall with a waste outlet.'),
      _f(
          FixtureSymbol.lavatory,
          [
            ..._rect(0.12, 0.20, 0.88, 0.80),
            const SymArc(0.50, 0.54, 0.26, 0.18),
            const SymCircle(0.50, 0.29, 0.04),
          ],
          'Lavatory: counter rectangle with an oval basin and tap.'),
      _f(
          FixtureSymbol.shower,
          [
            ..._rect(0.14, 0.14, 0.86, 0.86),
            const SymCircle(0.50, 0.50, 0.08),
            const SymLine(0.14, 0.14, 0.44, 0.44),
            const SymLine(0.86, 0.14, 0.56, 0.44),
            const SymLine(0.14, 0.86, 0.44, 0.56),
            const SymLine(0.86, 0.86, 0.56, 0.56),
          ],
          'Shower tray: square falling to a centre drain ring.'),
      _f(
          FixtureSymbol.bathtub,
          [
            ..._rect(0.06, 0.28, 0.94, 0.72),
            ..._rect(0.14, 0.34, 0.86, 0.66),
            const SymCircle(0.22, 0.50, 0.04),
          ],
          'Bathtub: long rectangle with an inner basin and waste.'),
      _f(
          FixtureSymbol.kitchenSink,
          [
            ..._rect(0.08, 0.26, 0.92, 0.74),
            ..._rect(0.16, 0.34, 0.60, 0.66),
            const SymCircle(0.38, 0.50, 0.05),
            const SymLine(0.68, 0.38, 0.84, 0.38),
            const SymLine(0.68, 0.50, 0.84, 0.50),
            const SymLine(0.68, 0.62, 0.84, 0.62),
          ],
          'Kitchen sink: counter with a bowl, waste and drainboard ribs.'),
      _f(
          FixtureSymbol.hoseBibb,
          const [
            SymLine(0.50, 0.10, 0.50, 0.36),
            SymLine(0.34, 0.36, 0.66, 0.36),
            SymLine(0.66, 0.36, 0.50, 0.54),
            SymLine(0.50, 0.54, 0.34, 0.36),
            SymFill([(0.34, 0.72), (0.66, 0.72), (0.50, 0.54)]),
            SymLine(0.50, 0.72, 0.50, 0.86),
            SymLine(0.38, 0.86, 0.62, 0.86),
          ],
          'Hose bibb: wall stub, valve (bow-tie, outlet solid), hose end.'),
      _f(
          FixtureSymbol.generic,
          const [
            SymLine(0.10, 0.22, 0.90, 0.22),
            SymLine(0.90, 0.22, 0.50, 0.90),
            SymLine(0.50, 0.90, 0.10, 0.22),
          ],
          'Fixture terminal: down-pointing drop triangle (the riser '
          'convention, kept as its historical outline).'),

      // ── Electrical layout devices ──────────────────────────────────────
      _e(
          ElectricalSymbol.panel,
          [
            ..._rect(0.0, 0.2, 1.0, 0.8),
            const SymFill([(0.0, 0.8), (1.0, 0.8), (1.0, 0.2)]),
          ],
          'Distribution board: rectangle, one half solid (diagonal).'),
      _e(
          ElectricalSymbol.lighting,
          const [
            SymCircle(0.5, 0.5, 0.40),
            SymLine(0.22, 0.22, 0.78, 0.78),
            SymLine(0.78, 0.22, 0.22, 0.78),
          ],
          'Lighting point: circle with a diagonal cross.'),
      _e(
          ElectricalSymbol.socket,
          const [
            SymCircle(0.5, 0.5, 0.40),
            SymLine(0.38, 0.30, 0.38, 0.70),
            SymLine(0.62, 0.30, 0.62, 0.70),
          ],
          'Socket outlet: circle with two prongs.'),
      _e(ElectricalSymbol.motor, _circleLetters('M', r: 0.40, h: 0.36),
          'Motor / pump: circle with the letter M.'),
      _e(ElectricalSymbol.hvac, _squareLetters('AC', h: 0.30),
          'HVAC load: square with AC.'),
      _e(ElectricalSymbol.heating, _circleLetters('H', r: 0.40, h: 0.36),
          'Heater: circle with the letter H.'),
      _e(ElectricalSymbol.evCharger, _squareLetters('EV', h: 0.30),
          'EV charger: square with EV.'),
      _e(ElectricalSymbol.welding, _circleLetters('W', r: 0.40, h: 0.36),
          'Welding outlet: circle with the letter W.'),
      _e(
          ElectricalSymbol.capacitor,
          const [
            SymCircle(0.5, 0.5, 0.40),
            SymLine(0.42, 0.28, 0.42, 0.72),
            SymLine(0.58, 0.28, 0.58, 0.72),
            SymLine(0.10, 0.50, 0.42, 0.50),
            SymLine(0.58, 0.50, 0.90, 0.50),
          ],
          'Capacitor bank: circle with two parallel plates.'),
      _e(ElectricalSymbol.ups, _squareLetters('UPS', h: 0.22),
          'UPS: square with UPS.'),
      _e(
          ElectricalSymbol.load,
          const [
            SymCircle(0.5, 0.5, 0.40),
            SymFill([(0.44, 0.44), (0.56, 0.44), (0.56, 0.56), (0.44, 0.56)]),
          ],
          'Load point: circle with a solid centre.'),

      // ── Schematic riser marks (consultant-draft round M) ───────────────
      _s(
          SchematicSymbol.levelDatum,
          const [
            SymLine(0.10, 0.10, 0.90, 0.10),
            SymLine(0.90, 0.10, 0.50, 0.90),
            SymLine(0.50, 0.90, 0.10, 0.10),
          ],
          'Floor-level datum: open triangle, apex down on the floor line '
          '(the apex is the box point (0.5, 0.9)).'),
      _s(
          SchematicSymbol.takeOff,
          const [
            SymFill([
              (0.50, 0.20),
              (0.71, 0.29),
              (0.80, 0.50),
              (0.71, 0.71),
              (0.50, 0.80),
              (0.29, 0.71),
              (0.20, 0.50),
              (0.29, 0.29),
            ]),
          ],
          'Take-off / junction: a solid dot where a branch leaves a pipe.'),
    ];

// ── Stroke font (the few letters a symbol carries) ──────────────────────────

/// Stroke letters on a y-down cell 0.6 wide x 1 tall: each letter a list of
/// polylines. Only these letters can appear in a [SymLetters].
const Map<String, List<List<(double, double)>>> kSymbolStrokeFont = {
  'A': [
    [(0, 1), (0.3, 0), (0.6, 1)],
    [(0.1, 0.65), (0.5, 0.65)],
  ],
  'C': [
    [
      (0.6, 0.15),
      (0.45, 0),
      (0.15, 0),
      (0, 0.2),
      (0, 0.8),
      (0.15, 1),
      (0.45, 1),
      (0.6, 0.85)
    ],
  ],
  'E': [
    [(0.6, 0), (0, 0), (0, 1), (0.6, 1)],
    [(0, 0.5), (0.45, 0.5)],
  ],
  'H': [
    [(0, 0), (0, 1)],
    [(0.6, 0), (0.6, 1)],
    [(0, 0.5), (0.6, 0.5)],
  ],
  'M': [
    [(0, 1), (0, 0), (0.3, 0.55), (0.6, 0), (0.6, 1)],
  ],
  'P': [
    [
      (0, 1),
      (0, 0),
      (0.45, 0),
      (0.6, 0.15),
      (0.6, 0.35),
      (0.45, 0.5),
      (0, 0.5)
    ],
  ],
  'S': [
    [
      (0.6, 0.15),
      (0.45, 0),
      (0.15, 0),
      (0, 0.15),
      (0, 0.35),
      (0.15, 0.5),
      (0.45, 0.5),
      (0.6, 0.65),
      (0.6, 0.85),
      (0.45, 1),
      (0.15, 1),
      (0, 0.85)
    ],
  ],
  'U': [
    [(0, 0), (0, 0.8), (0.15, 1), (0.45, 1), (0.6, 0.8), (0.6, 0)],
  ],
  'V': [
    [(0, 0), (0.3, 1), (0.6, 0)],
  ],
  'W': [
    [(0, 0), (0.15, 1), (0.3, 0.4), (0.45, 1), (0.6, 0)],
  ],
};

const double _kLetterW = 0.6, _kLetterGap = 0.3;

// ── Rendering to the neutral drawing primitives ─────────────────────────────

/// Unit-box strokes of [s]: every primitive reduced to line segments (circles
/// kept as circles), in the y-DOWN unit box. Arcs are chorded every 15°, fills
/// outlined and hatched every [kSymbolFillPitch]. The ONE reduction every
/// exporter draws (via [symbolSldPrims]).
List<Object> symbolUnitStrokes(DrawingSymbol s) {
  final out = <Object>[]; // SymLine | SymCircle
  for (final p in s.prims) {
    switch (p) {
      case SymLine():
        out.add(p);
      case SymCircle():
        out.add(p);
      case SymArc():
        final n = math.max(2, (p.sweepDeg.abs() / 15).ceil());
        (double, double) at(int i) {
          final a = (p.startDeg + p.sweepDeg * i / n) * math.pi / 180;
          return (p.cx + p.rx * math.cos(a), p.cy + p.ry * math.sin(a));
        }

        for (var i = 0; i < n; i++) {
          final (x1, y1) = at(i);
          final (x2, y2) = at(i + 1);
          out.add(SymLine(x1, y1, x2, y2));
        }
      case SymFill():
        final pts = p.points;
        for (var i = 0; i < pts.length; i++) {
          final (x1, y1) = pts[i];
          final (x2, y2) = pts[(i + 1) % pts.length];
          out.add(SymLine(x1, y1, x2, y2));
        }
        out.addAll(_hatch(pts));
      case SymLetters():
        out.addAll(_letterStrokes(p));
    }
  }
  return out;
}

/// Horizontal scanlines filling the closed polygon [pts].
List<SymLine> _hatch(List<(double, double)> pts) {
  var minY = double.infinity, maxY = -double.infinity;
  for (final (_, y) in pts) {
    minY = math.min(minY, y);
    maxY = math.max(maxY, y);
  }
  final out = <SymLine>[];
  for (var y = minY + kSymbolFillPitch / 2; y < maxY; y += kSymbolFillPitch) {
    final xs = <double>[];
    for (var i = 0; i < pts.length; i++) {
      final (x1, y1) = pts[i];
      final (x2, y2) = pts[(i + 1) % pts.length];
      if ((y1 <= y && y2 > y) || (y2 <= y && y1 > y)) {
        xs.add(x1 + (y - y1) / (y2 - y1) * (x2 - x1));
      }
    }
    xs.sort();
    for (var i = 0; i + 1 < xs.length; i += 2) {
      if (xs[i + 1] - xs[i] > 1e-9) out.add(SymLine(xs[i], y, xs[i + 1], y));
    }
  }
  return out;
}

List<SymLine> _letterStrokes(SymLetters t) {
  final chars = t.text.split('');
  final scale = t.h; // cell height 1 → h
  final width =
      (chars.length * _kLetterW + (chars.length - 1) * _kLetterGap) * scale;
  var x0 = t.cx - width / 2;
  final y0 = t.cy - t.h / 2;
  final out = <SymLine>[];
  for (final ch in chars) {
    final glyph = kSymbolStrokeFont[ch];
    if (glyph == null) {
      throw ArgumentError('symbol stroke font has no "$ch"');
    }
    for (final poly in glyph) {
      for (var i = 0; i + 1 < poly.length; i++) {
        final (ax, ay) = poly[i];
        final (bx, by) = poly[i + 1];
        out.add(SymLine(x0 + ax * scale, y0 + ay * scale, x0 + bx * scale,
            y0 + by * scale));
      }
    }
    x0 += (_kLetterW + _kLetterGap) * scale;
  }
  return out;
}

/// [s] as the neutral [SldLine] / [SldCircle] records, centred on ([cx],
/// [cy]) in a [size] x [size] box of the caller's units, y-DOWN (a y-up
/// renderer mirrors about [cy]). The ONE geometry the PDF, the DXF, the
/// legend swatches and the riser draw.
List<SldPrim> symbolSldPrims(
  DrawingSymbol s, {
  required double cx,
  required double cy,
  required double size,
}) {
  double fx(double f) => cx + (f - 0.5) * size;
  double fy(double f) => cy + (f - 0.5) * size;
  return [
    for (final p in symbolUnitStrokes(s))
      switch (p) {
        final SymLine l => SldLine(fx(l.x1), fy(l.y1), fx(l.x2), fy(l.y2)),
        final SymCircle c => SldCircle(fx(c.cx), fy(c.cy), c.r * size),
        _ => throw StateError('unreachable'),
      },
  ];
}

/// The unit-box extent of [s] (a circle counts its full radius): the box a
/// renderer's label reservation must cover.
({double minX, double minY, double maxX, double maxY}) symbolUnitExtent(
    DrawingSymbol s) {
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = -double.infinity;
  var maxY = -double.infinity;
  void inc(double x, double y) {
    minX = math.min(minX, x);
    minY = math.min(minY, y);
    maxX = math.max(maxX, x);
    maxY = math.max(maxY, y);
  }

  for (final p in symbolUnitStrokes(s)) {
    if (p is SymLine) {
      inc(p.x1, p.y1);
      inc(p.x2, p.y2);
    } else if (p is SymCircle) {
      inc(p.cx - p.r, p.cy - p.r);
      inc(p.cx + p.r, p.cy + p.r);
    }
  }
  return (minX: minX, minY: minY, maxX: maxX, maxY: maxY);
}

/// The DXF comment a plan writer emits before a node symbol's geometry
/// (`999 SYMBOL <key> <code>`) — lets a reviewer (pre-check SY1) list the
/// symbol kinds a sheet draws. Not an entity; every reader skips it.
String dxfSymbolComment(DrawingSymbol s, String code) =>
    'SYMBOL ${s.key} $code';

/// The DXF comment a legend writer emits with each symbol row
/// (`999 LEGEND <key>`).
String dxfLegendComment(DrawingSymbol s) => 'LEGEND ${s.key}';
