// Consultant-draft round M (2026-11-28), stage M-3 — the SCHEMATIC drafting
// style of the issued per-system risers (S1): every floor (and the ATAP
// roof) line runs the sheet width with the level name and its FFL on BOTH
// sides, a level datum (the symbol library's one geometry) beside each tag,
// the BRANCHES column ending above the right-hand tag, and every
// language-bearing string from the drawing string table. The classic style
// (the overview) is unchanged.
import 'dart:math' as math;

import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/cover_sheet.dart';
import 'package:mechx_engine/report/drawing_chrome.dart'
    show helveticaTextWidth, riserSystemTitle;
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/mechanical_sld_drawing.dart';
import 'package:mechx_engine/report/plan_symbols.dart' show equipmentNodeTags;
import 'package:mechx_engine/report/riser_pagination.dart';
import 'package:mechx_engine/report/riser_tags.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/report/symbol_library.dart';
import 'package:mechx_engine/sizing/network_sizing.dart';
import 'package:mechx_engine/standards/sni.dart' show PlumbingFixture;
import 'package:mechx_engine/units.dart'
    show Diameter, FlowRate, Length, Velocity;
import 'package:test/test.dart';

import 'reference/apartment.dart' as apt;
import 'reference/house.dart' as house;
import 'reference/office.dart' as office;
import 'reference/reference_building.dart';
import 'reference/shophouse.dart' as shop;
import 'reference/tower.dart' as tower;

/// The sheet's content edge (gutter 132 + draw band 840 + fan column 150).
const double _contentMaxX = 132 + 840 + 150;

List<SldLabel> _labels(SldSheet s) => s.prims.whereType<SldLabel>().toList();

/// Whether [s] prints the level [name] (and its [ffl]) on BOTH sides of its
/// floor line: the left gutter (x 8; a long name wraps upward, its last
/// line printed there) and the ONE right-hand tag line (`name   FFL ...`,
/// bold 8, right of the draw band's middle; a long name wraps upward too).
bool _hasBothSides(SldSheet s, String name, String? ffl) {
  final ls = _labels(s);
  final left = ls.any((l) => l.x == 8 && l.bold && name.endsWith(l.text));
  final right = ls.any((l) =>
      l.x > 600 &&
      l.bold &&
      l.size == 8 &&
      (ffl == null
          ? name.endsWith(l.text) || l.text.startsWith(name)
          : l.text.endsWith(ffl) &&
              name.endsWith(l.text.substring(0, l.text.length - ffl.length)
                  .trimRight())));
  final fflLeft = ffl == null || ls.any((l) => l.x == 8 && l.text == ffl);
  return left && right && fflLeft;
}

class Fx {
  Fx(this.name, this.b)
      : sizing = autoSizeNetwork(b.network, const SizingContext(),
            leafDemand: const {},
            calibrationBySheet: b.calibrations,
            building: b.building),
        lengths = {
          for (final e in b.network.edges)
            e.id: edgeLength(e, b.network,
                calibrationBySheet: b.calibrations, building: b.building),
        };
  final String name;
  final ReferenceBuilding b;
  final Map<String, EdgeSizing> sizing;
  final Map<String, Length> lengths;

  SldSheet sheet(
    RiserSystem system,
    MechRiserStyle style, {
    ({int lo, int hi})? floorRange,
    MechRiserExtras extras = MechRiserExtras.auto,
    int? columnPart,
    MechRiserPlant plant = MechRiserPlant.auto,
  }) =>
      buildMechanicalRiserSld(
        network: b.network,
        sizing: sizing,
        building: b.building,
        edgeLengths: lengths,
        detailCallouts: true,
        nodeTags: equipmentNodeTags(b.network),
        services: system.services,
        style: style,
        floorRange: floorRange,
        extras: extras,
        columnPart: columnPart,
        plant: plant,
      );

  /// The issued pages of [system] in [style] (the app's pagination calls).
  List<SldSheet> pages(RiserSystem system, MechRiserStyle style) {
    // Round M fix — a schematic system sheet paginates its own floor span
    // (the app's call, `buildLiveRiserPages`).
    final span = style == MechRiserStyle.schematic
        ? riserSheetFloorSpan(
            riserSystemNetwork(b.network, system.services), b.building)
        : null;
    final first = span?.lo ?? 0;
    return paginatedRiserSheets(
        build: (r) => sheet(system, style, floorRange: r),
        buildWithoutExtras: (r) =>
            sheet(system, style, floorRange: r, extras: MechRiserExtras.none),
        buildExtrasOnly: () => sheet(system, style,
            floorRange: (lo: first, hi: first), extras: MechRiserExtras.only),
        buildColumnPart: (r, part, bare) => sheet(system, style,
            floorRange: r,
            columnPart: part,
            extras: bare ? MechRiserExtras.none : MechRiserExtras.auto),
        buildPlantRow: (r, bare) => sheet(system, style,
            floorRange: r,
            plant: MechRiserPlant.row,
            extras: bare ? MechRiserExtras.none : MechRiserExtras.auto),
        buildPlantPart: (r, part, bare) => sheet(system, style,
            floorRange: r,
            columnPart: part,
            plant: MechRiserPlant.split,
            extras: bare ? MechRiserExtras.none : MechRiserExtras.auto),
        levelCount: span == null ? b.building.levelCount : span.hi + 1,
        firstLevel: first,
      );
  }
}

NetNode _n(String id, double x, int floor,
        {NodeRole role = NodeRole.main, PlumbingFixture? fixture}) =>
    NetNode(
        id: id,
        sheetId: 's1',
        x: x,
        y: 0,
        floorIndex: floor,
        role: role,
        fixture: fixture);

NetEdge _e(String id, String a, String b, ServiceType s,
        {EdgeKind kind = EdgeKind.run}) =>
    NetEdge(id: id, fromId: a, toId: b, service: s, kind: kind);

void main() {
  final cw = RiserSystem.cleanWater.services;

  group('S1 level tags', () {
    test('every floor and the roof: name + FFL on both sides, two datums', () {
      const b = BuildingLevels([
        Floor('Lantai Dasar', Length(4)),
        Floor('Lantai 2', Length(4)),
      ]);
      final net = Network(nodes: [
        _n('a', 100, 0),
        _n('b', 100, 1),
        _n('f', 300, 1, role: NodeRole.fixture),
      ], edges: [
        _e('r', 'a', 'b', ServiceType.coldWater, kind: EdgeKind.riser),
        _e('x', 'b', 'f', ServiceType.coldWater),
      ]);
      final s = buildMechanicalRiserSld(
          network: net,
          building: b,
          services: cw,
          style: MechRiserStyle.schematic,
          language: DrawingLanguage.indonesian);
      for (var f = 0; f < 2; f++) {
        expect(
            _hasBothSides(
                s, b.floors[f].name, fflLabel(b.elevationOf(f).meters)),
            isTrue,
            reason: b.floors[f].name);
      }
      expect(_hasBothSides(s, 'ATAP', fflLabel(b.roofElevation.meters)),
          isTrue);
      // Every floor / roof line spans the sheet (x 8 .. the content edge).
      final full = s.prims.whereType<SldLine>().where((l) =>
          l.x1 == 8 && l.x2 == _contentMaxX && l.y1 == l.y2);
      expect(full, hasLength(3));
      // The datum: two per line, from the library, keyed in the legend.
      expect(
          s.legend.where((e) =>
              e.symbolKey == schematicSymbolKey(SchematicSymbol.levelDatum)),
          hasLength(1));
      // No classic literal on an Indonesian schematic sheet.
      expect(_labels(s).map((l) => l.text), isNot(contains('BRANCHES')));
    });

    test('English: ROOF / PART / BRANCHES, no ATAP / BAGIAN / CABANG', () {
      const b = BuildingLevels([Floor('Ground', Length(4))]);
      final net = Network(nodes: [
        _n('a', 100, 0),
        for (var i = 0; i < 4; i++)
          _n('f$i', 200.0 + 60 * i, 0,
              role: NodeRole.fixture,
              fixture: PlumbingFixture.values[i % 4 + 4]),
      ], edges: [
        for (var i = 0; i < 4; i++)
          _e('x$i', 'a', 'f$i', ServiceType.coldWater),
      ]);
      for (final part in [null, 1, 2]) {
        final s = buildMechanicalRiserSld(
            network: net,
            building: b,
            services: cw,
            style: MechRiserStyle.schematic,
            language: DrawingLanguage.english,
            floorRange: (lo: 0, hi: 0),
            columnPart: part);
        final texts = _labels(s).map((l) => l.text).join('\n');
        expect(texts, isNot(contains('ATAP')));
        expect(texts, isNot(contains('BAGIAN')));
        expect(texts, isNot(contains('CABANG')));
      }
      final s = buildMechanicalRiserSld(
          network: net,
          building: b,
          services: cw,
          style: MechRiserStyle.schematic,
          language: DrawingLanguage.english);
      expect(_labels(s).map((l) => l.text), contains('ROOF'));
      expect(_labels(s).map((l) => l.text), contains('BRANCHES'));
    });

    test('a 40-character floor name is printed whole on both sides', () {
      const long = 'Lantai Mezzanine Area Parkir Kendaraan B';
      expect(long.length, 40);
      const b = BuildingLevels([Floor(long, Length(4))]);
      final net = Network(nodes: [
        _n('a', 100, 0),
        _n('f', 300, 0, role: NodeRole.fixture),
      ], edges: [
        _e('x', 'a', 'f', ServiceType.coldWater),
      ]);
      final s = buildMechanicalRiserSld(
          network: net,
          building: b,
          services: cw,
          style: MechRiserStyle.schematic);
      final ls = _labels(s);
      final left = [
        for (final l in ls)
          if (l.x == 8 && l.bold && l.size == 10) l
      ]..sort((p, q) => p.y.compareTo(q.y));
      final right = [
        for (final l in ls)
          if (l.x > 600 && l.bold && l.size == 8 && !l.text.startsWith('ATAP')) l
      ]..sort((p, q) => p.y.compareTo(q.y));
      left.removeWhere((l) => l.text == 'ATAP');
      expect(left.map((l) => l.text).join(' '), long);
      final ffl = fflLabel(b.elevationOf(0).meters);
      final rightText = right.map((l) => l.text).join(' ');
      expect(rightText, '$long$kRiserLevelTagGap$ffl');
      for (final l in right) {
        expect(l.growLeft, isTrue);
        expect(l.x + mechRiserLabelWidth(l.text, 8),
            lessThanOrEqualTo(_contentMaxX - 4 + 1e-6));
      }
    });

    test('a plant page names its level "<floor> - PLANT" on both sides', () {
      // Round M fix — the tower's clean-water riser issues a PLANT page
      // (its plant floor's row prints below 7 pt beside the fixtures).
      final fx = Fx('tower', tower.buildTower());
      var found = 0;
      for (final p in fx.pages(RiserSystem.cleanWater, MechRiserStyle.schematic)) {
        // Round N-3 — the bilingual set's plant-page suffix is Indonesian
        // ('<floor> - RUANG MESIN'); the left tag may wrap it upward, so the
        // page is found by its one-line right-hand level tag.
        for (final f in fx.b.building.floors) {
          final name = '${f.name} - RUANG MESIN';
          if (_labels(p).any((l) =>
              l.x > 600 && l.bold && l.size == 8 && l.text.startsWith(name))) {
            found++;
            expect(_hasBothSides(p, name, null), isTrue, reason: name);
          }
        }
      }
      // A forced plant split prints one on the plant floor.
      final lo = fx.b.network.nodes
          .where((n) =>
              n.component == NodeComponent.groundTank ||
              n.component == NodeComponent.roofTank ||
              n.component == NodeComponent.pump ||
              n.component == NodeComponent.boosterSet)
          .map((n) => n.floorIndex)
          .first;
      final forced = fx.sheet(RiserSystem.cleanWater, MechRiserStyle.schematic,
          floorRange: (lo: lo, hi: lo),
          columnPart: 2,
          plant: MechRiserPlant.split);
      final name = '${fx.b.building.floors[lo].name} - RUANG MESIN';
      expect(
          _hasBothSides(
              forced, name, fflLabel(fx.b.building.elevationOf(lo).meters)),
          isTrue);
      expect(found, greaterThanOrEqualTo(1));
    });

    test('8 fan-out groups: BRANCHES never meets the right-hand tag', () {
      const b = BuildingLevels([Floor('Lantai 1', Length(4))]);
      const kinds = PlumbingFixture.values;
      final net = Network(nodes: [
        _n('a', 100, 0),
        for (var i = 0; i < kinds.length; i++)
          _n('f$i', 160.0 + 70 * i, 0,
              role: NodeRole.fixture, fixture: kinds[i]),
        // An untyped terminal: the eighth kind ('Fixture').
        _n('g', 160.0 + 70 * kinds.length, 0, role: NodeRole.fixture),
      ], edges: [
        for (var i = 0; i < kinds.length; i++)
          _e('x$i', 'a', 'f$i', ServiceType.coldWater),
        _e('xg', 'a', 'g', ServiceType.coldWater),
      ]);
      for (final bandFloors in [null, (lo: 0, hi: 0)]) {
        final s = buildMechanicalRiserSld(
            network: net,
            building: b,
            services: cw,
            style: MechRiserStyle.schematic,
            floorRange: bandFloors);
        final ls = _labels(s);
        final rows = ls.where((l) => l.x >= 132 + 840 + 12 && l.size == 7);
        expect(rows.length, greaterThanOrEqualTo(8 + 1),
            reason: 'header + at least 8 group rows');
        final headerY = rows.map((r) => r.y).reduce((a, c) => a < c ? a : c);
        final tag = ls.where((l) => l.growLeft && l.y > headerY);
        // The tag's top at the size the plot fit may grow it to.
        final tagTop = tag
            .map((l) => l.y - 0.75 * kRiserRightTagGrowPitch)
            .reduce((a, c) => a < c ? a : c);
        for (final r in rows) {
          expect(r.y + 0.25 * 7, lessThan(tagTop), reason: r.text);
        }
      }
    });
  });

  test('the Daftar Gambar wraps a long riser title onto a second row', () {
    // The bilingual soil / waste / vent title is wider than the TITLE column
    // at the size the plot fit grows the register to (16 units): it wraps at
    // its ' / ' onto a second row height, so it never runs into REV (it
    // printed at 6.12 pt on the office's full register page).
    final title = riserSystemTitle(RiserSystem.wasteVent, hasHotWater: false);
    final e = DrawingListEntry(
        number: 'M-202', title: title, revision: 'A', date: '-');
    expect(drawingListTitleLines(e), [
      'DIAGRAM SISTEM AIR KOTOR, AIR BEKAS & VEN /',
      'SOIL, WASTE & VENT SCHEMATIC',
    ]);
    expect(drawingListRowUnits(e), 2);
    const short = DrawingListEntry(
        number: 'M-201', title: 'DIAGRAM SISTEM AIR BERSIH', revision: 'A',
        date: '-');
    expect(drawingListRowUnits(short), 1);
    final s = buildDrawingListSheet([e, short]);
    final cRev = s.maxX - 260;
    for (final l in _labels(s)) {
      if (l.x == 40 + 246 && l.size == 11) {
        expect(l.x + helveticaTextWidth(l.text, 16), lessThan(cRev - 12),
            reason: l.text);
      }
    }
    // Round P fix — the wrapped row is as tall as its two lines in half
    // rows: 21 + 17 + 6 = 44 units -> ceil(44 / 17) = 3 halves = 51 (it was
    // two whole rows, 68, with a blank third line). The short row starts
    // 140 + 34 (header) + 51 down.
    expect(drawingListRowHalves(e), 3);
    expect(drawingListRowHalves(short), 2);
    expect(_labels(s).where((l) => l.text == 'M-201').single.y,
        closeTo(140 + 34 + 51 + 34 * 0.62, 1e-9));
    // Pagination counts half rows: 23 short rows (46 halves) fill page 1 up
    // to 46 of 48; the wrapped one (3) does not fit, so it starts page 2.
    // Round P fix — the carry rule: page 2 carries at least 5 drawings,
    // taken from page 1: [19, 5].
    final pages =
        drawingListPages([for (var i = 0; i < 23; i++) short, e]);
    expect(pages.map((p) => p.length), [19, kDrawingListMinCarryRows]);
    expect(buildDrawingListSheets([for (var i = 0; i < 23; i++) short, e]),
        hasLength(2));
  });

  group('S2 / S3 risers', () {
    // Two separate cold-water risers at one plan x (floors 0-2 and 5-7): one
    // riser id, two RUNS.
    final tall = BuildingLevels([
      for (var i = 0; i < 8; i++) Floor('Lantai ${i + 1}', const Length(4)),
    ]);
    final twoRuns = Network(nodes: [
      for (final f in [0, 1, 2, 5, 6, 7]) _n('r$f', 300, f),
      for (final f in [0, 2, 5, 7])
        _n('w$f', 600, f, role: NodeRole.fixture,
            fixture: PlumbingFixture.lavatory),
    ], edges: [
      _e('a1', 'r0', 'r1', ServiceType.coldWater, kind: EdgeKind.riser),
      _e('a2', 'r1', 'r2', ServiceType.coldWater, kind: EdgeKind.riser),
      _e('b1', 'r5', 'r6', ServiceType.coldWater, kind: EdgeKind.riser),
      _e('b2', 'r6', 'r7', ServiceType.coldWater, kind: EdgeKind.riser),
      for (final f in [0, 2, 5, 7])
        _e('x$f', 'r$f', 'w$f', ServiceType.coldWater),
    ]);

    test('two runs sharing one id get separate bubbles', () {
      final ids = riserTags(twoRuns, null);
      expect(ids['a1'], ids['b1'], reason: 'one id, two runs');
      final s = buildMechanicalRiserSld(
          network: twoRuns,
          building: tall,
          services: cw,
          style: MechRiserStyle.schematic);
      final bubbles = [
        for (final l in _labels(s))
          if (l.growCentred && l.text == ids['a1']) l
      ];
      // Each run: one or two bubbles, on its own floors.
      double bandMid(int f) => 24 + 40 + (7 - f + 0.5) * 150;
      final lowRun = bubbles.where((l) => l.y > bandMid(3)).length;
      final highRun = bubbles.where((l) => l.y < bandMid(4)).length;
      expect(lowRun, inInclusiveRange(1, 2));
      expect(highRun, inInclusiveRange(1, 2));
      expect(s.prims.whereType<SldCircle>().length,
          greaterThanOrEqualTo(bubbles.length));
      // No classic per-edge id label remains.
      expect(_labels(s).where((l) => l.text == ids['a1'] && !l.growCentred),
          isEmpty);
    });

    test('only a tee (3+ drawn edges) draws the take-off dot', () {
      // Round M fix (2026-11-28) — r1 / r6 join two risers (a pass-through)
      // and r0 / r2 / r5 / r7 are elbows (a riser + one branch): no box and
      // no dot anywhere, so no take-off legend row.
      final s = buildMechanicalRiserSld(
          network: twoRuns,
          building: tall,
          services: cw,
          style: MechRiserStyle.schematic);
      bool keysTakeOff(SldSheet x) => x.legend.any(
          (e) => e.symbolKey == schematicSymbolKey(SchematicSymbol.takeOff));
      expect(s.prims.whereType<SldRect>(), isEmpty);
      expect(keysTakeOff(s), isFalse);
      // A branch off r1 makes r1 a TEE (two risers + a run): one dot.
      final tee = Network(nodes: [
        ...twoRuns.nodes,
        _n('w1', 600, 1,
            role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
      ], edges: [
        ...twoRuns.edges,
        _e('x1', 'r1', 'w1', ServiceType.coldWater),
      ]);
      final t = buildMechanicalRiserSld(
          network: tee, building: tall, services: cw,
          style: MechRiserStyle.schematic);
      expect(keysTakeOff(t), isTrue);
      final c = buildMechanicalRiserSld(
          network: twoRuns, building: tall, services: cw);
      expect(c.prims.whereType<SldRect>(), hasLength(6));
    });
  });

  // ── Round M fix (2026-11-28) — the review findings ────────────────────────
  group('round M fix', () {
    final nine = BuildingLevels([
      for (var i = 0; i < 9; i++) Floor('Lantai ${i + 1}', const Length(4)),
    ]);

    test('a pass-through riser is not struck through its bubbles', () {
      // One riser from floor 0 to floor 8; the middle page (3..5) draws it
      // as one pass-through stub with an in-line bubble at each end. Each
      // cut splits the segment holding its gap (the second cut used to
      // re-draw the first gap).
      final net = Network(nodes: [
        _n('a', 300, 0),
        _n('b', 300, 8),
      ], edges: [
        _e('r', 'a', 'b', ServiceType.coldWater, kind: EdgeKind.riser),
      ]);
      final s = buildMechanicalRiserSld(
          network: net,
          building: nine,
          services: cw,
          style: MechRiserStyle.schematic,
          floorRange: (lo: 3, hi: 5));
      final bubbles =
          s.prims.whereType<SldCircle>().where((c) => c.annotation).toList();
      expect(bubbles, hasLength(2));
      final x = bubbles.first.cx;
      final lines = [
        for (final l in s.prims.whereType<SldLine>())
          if (l.weight == SldWeight.thick &&
              (l.x1 - x).abs() < 0.5 &&
              (l.x2 - x).abs() < 0.5)
            l
      ];
      expect(lines, isNotEmpty);
      for (final c in bubbles) {
        for (final l in lines) {
          final lo = math.min(l.y1, l.y2), hi = math.max(l.y1, l.y2);
          expect(lo < c.cy + c.r - 1e-6 && hi > c.cy - c.r + 1e-6, isFalse,
              reason: 'line ${l.y1}..${l.y2} through bubble at ${c.cy}');
        }
      }
    });

    test('bubbles are invariant under an edge-id rename', () {
      // Two risers 12 plan units apart compete for the slots beside them.
      final net = Network(nodes: [
        for (final f in [0, 1, 2]) ...[
          _n('p$f', 300, f),
          _n('q$f', 312, f),
        ],
        _n('w', 600, 1,
            role: NodeRole.fixture, fixture: PlumbingFixture.lavatory),
      ], edges: [
        _e('a1', 'p0', 'p1', ServiceType.coldWater, kind: EdgeKind.riser),
        _e('a2', 'p1', 'p2', ServiceType.coldWater, kind: EdgeKind.riser),
        _e('b1', 'q0', 'q1', ServiceType.hotWater, kind: EdgeKind.riser),
        _e('b2', 'q1', 'q2', ServiceType.hotWater, kind: EdgeKind.riser),
        _e('x', 'p1', 'w', ServiceType.coldWater),
      ]);
      // The same network with every edge id renamed (order reversed).
      const rename = {'a1': 'z9', 'a2': 'z8', 'b1': 'c2', 'b2': 'c1', 'x': 'y'};
      final renamed = Network(nodes: net.nodes, edges: [
        for (final e in net.edges)
          NetEdge(
              id: rename[e.id]!,
              fromId: e.fromId,
              toId: e.toId,
              service: e.service,
              kind: e.kind),
      ]);
      const b = BuildingLevels([
        Floor('L1', Length(4)),
        Floor('L2', Length(4)),
        Floor('L3', Length(4)),
      ]);
      Set<String> bubblesOf(Network n) {
        final s = buildMechanicalRiserSld(
            network: n,
            building: b,
            services: cw,
            style: MechRiserStyle.schematic);
        return {
          for (final c in s.prims.whereType<SldCircle>())
            if (c.annotation)
              '${c.cx.toStringAsFixed(3)},${c.cy.toStringAsFixed(3)}',
          for (final l in _labels(s))
            if (RegExp(r'^[A-Z]+-R\d+$').hasMatch(l.text))
              '${l.text}@${l.x.toStringAsFixed(3)},${l.y.toStringAsFixed(3)}',
        };
      }

      expect(bubblesOf(renamed), bubblesOf(net));
    });

    test('a system sheet draws only the floors its system occupies', () {
      final net = Network(nodes: [
        _n('u', 300, 4),
        _n('v', 300, 5),
        _n('g', 500, 5),
      ], edges: [
        _e('d1', 'u', 'v', ServiceType.duct, kind: EdgeKind.riser),
        _e('d2', 'v', 'g', ServiceType.duct),
      ]);
      expect(riserSheetFloorSpan(net, nine), (lo: 4, hi: 5));
      final s = buildMechanicalRiserSld(
          network: net,
          building: nine,
          services: RiserSystem.hvac.services,
          style: MechRiserStyle.schematic);
      final names = {
        for (final l in _labels(s))
          if (l.x == 8 && l.bold && l.size == 10) l.text
      };
      expect(names, {'Lantai 5', 'Lantai 6'});
      // The classic sheet keeps every level.
      final c = buildMechanicalRiserSld(network: net, building: nine);
      expect(
          _labels(c).where((l) => l.x == 8 && l.bold && l.size == 10).length,
          greaterThanOrEqualTo(9));
    });

    test('a sized duct tag carries its service code; the legend keys it', () {
      final fx = Fx('office', office.buildOffice());
      // Every air edge sized Ø500 (the reference sizing context leaves the
      // ducts unsized): the tag is then `Ø500-<code>`.
      final air = {
        for (final e in fx.b.network.edges)
          if (RiserSystem.hvac.services.contains(e.service))
            e.id: EdgeSizing(
                edgeId: e.id,
                service: e.service,
                flow: FlowRate.litersPerSecond(100),
                diameter: Diameter.mm(500),
                velocity: const Velocity(3)),
      };
      SldSheet sheet(MechRiserStyle style) => buildMechanicalRiserSld(
          network: fx.b.network,
          sizing: {...fx.sizing, ...air},
          building: fx.b.building,
          services: RiserSystem.hvac.services,
          style: style);
      final p = sheet(MechRiserStyle.schematic);
      final re = RegExp(r'^(\u00D8\d+|\d+x\d+)-(SA|RA|EA)( - |$)');
      final codes = {
        for (final l in _labels(p))
          if (re.hasMatch(l.text)) re.firstMatch(l.text)!.group(2)!
      };
      expect(codes, isNotEmpty);
      for (final c in codes) {
        expect(p.legend.any((e) => e.code == c), isTrue, reason: c);
      }
      // The classic overview keeps the code-less duct tag.
      final c = sheet(MechRiserStyle.classic);
      expect(_labels(c).any((l) => l.text.startsWith('\u00D8500')), isTrue);
      expect(_labels(c).any((l) => re.hasMatch(l.text)), isFalse);
    });

    // §5 — each riser drawn on a floor's page prints its id there (a
    // bubble, a fallback label, or the continuation mark naming it).
    for (final fx in [
      Fx('house', house.buildHouse()),
      Fx('shophouse', shop.buildShophouse()),
      Fx('office', office.buildOffice()),
    ]) {
      test('${fx.name}: every riser id on every floor page it is drawn', () {
        for (final system in riserSystemsPresent(fx.b.network)) {
          final net = riserSystemNetwork(fx.b.network, system.services);
          final ids = riserTags(net, null);
          final floorOf = {for (final n in net.nodes) n.id: n.floorIndex};
          final span = riserSheetFloorSpan(net, fx.b.building)!;
          for (var f = span.lo; f <= span.hi; f++) {
            final p = fx.sheet(system, MechRiserStyle.schematic,
                floorRange: (lo: f, hi: f));
            final tokens = {
              for (final l in _labels(p))
                ...l.text.split(RegExp(r'[\s()]+')),
            };
            for (final e in net.edges) {
              final id = ids[e.id];
              if (e.kind != EdgeKind.riser || id == null) continue;
              final a = floorOf[e.fromId]!, b = floorOf[e.toId]!;
              if (f < math.min(a, b) || f > math.max(a, b)) continue;
              expect(tokens.contains(id), isTrue,
                  reason: '${system.fileCode} floor $f: $id');
            }
          }
        }
      });
    }
  });

  group('classic is unchanged', () {
    test('the default style draws the classic gutter labels', () {
      final fx = Fx('house', house.buildHouse());
      final d = buildMechanicalRiserSld(
          network: fx.b.network,
          sizing: fx.sizing,
          building: fx.b.building,
          edgeLengths: fx.lengths,
          detailCallouts: true,
          nodeTags: equipmentNodeTags(fx.b.network),
          services: cw);
      final c = fx.sheet(RiserSystem.cleanWater, MechRiserStyle.classic);
      expect(d.prims.length, c.prims.length);
      expect(_labels(d).map((l) => '${l.x},${l.y},${l.text}').toList(),
          _labels(c).map((l) => '${l.x},${l.y},${l.text}').toList());
      expect(_labels(d).where((l) => l.growLeft), isEmpty);
      expect(d.legend.where((e) => e.symbolKey != null), isEmpty);
      expect(_labels(c).any((l) => l.text == 'ATAP' && l.x == 8), isTrue);
    });
  });

  // ── Acceptance (§2.6): schematic no worse than classic per system ─────────
  final fixtures = <Fx>[
    Fx('house', house.buildHouse()),
    Fx('shophouse', shop.buildShophouse()),
    Fx('office', office.buildOffice()),
    Fx('apartment', apt.buildApartment()),
    Fx('tower', tower.buildTower()),
  ];
  for (final fx in fixtures) {
    for (final system in riserSystemsPresent(fx.b.network)) {
      test('acceptance ${fx.name} ${system.fileCode}', () {
        final c = fx.pages(system, MechRiserStyle.classic);
        final s = fx.pages(system, MechRiserStyle.schematic);
        int sum(List<SldSheet> p, int Function(SldSheet) f) =>
            p.fold(0, (n, x) => n + f(x));
        expect(s.length, lessThanOrEqualTo(c.length), reason: 'pages');
        expect(sum(s, (x) => x.overlapCount),
            lessThanOrEqualTo(sum(c, (x) => x.overlapCount)),
            reason: 'overlaps');
        expect(sum(s, (x) => x.keyCount),
            lessThanOrEqualTo(sum(c, (x) => x.keyCount)),
            reason: 'keys');
        expect(s.where((x) => x.belowMinLabelPt != null).length,
            lessThanOrEqualTo(c.where((x) => x.belowMinLabelPt != null).length),
            reason: 'below 7 pt');
        expect(sum(s, (x) => x.glyphClashCount),
            lessThanOrEqualTo(sum(c, (x) => x.glyphClashCount)),
            reason: 'glyph clashes');
        expect(sum(s, (x) => x.riserJogCount),
            lessThanOrEqualTo(sum(c, (x) => x.riserJogCount)),
            reason: 'jogs');
        // S3: every riser id the classic page prints is printed on the
        // schematic page (a bubble, a label or a key-table row); each id has
        // at most two bubbles per run; no bubble box meets another label.
        // Round M fix — compared over the UNION of the pages (the two
        // styles may paginate differently).
        final idRe = RegExp(r'^[A-Z]+-R\d+$');
        final want = {
          for (final p in c)
            for (final l in _labels(p))
              if (idRe.hasMatch(l.text)) l.text
        };
        final got = {
          for (final p in s)
            for (final l in _labels(p))
              if (idRe.hasMatch(l.text)) l.text
        };
        expect(got.containsAll(want), isTrue,
            reason: 'ids: ${want.difference(got)}');
        for (var i = 0; i < s.length; i++) {
          final circles = s[i].prims.whereType<SldCircle>().toList();
          for (final b in _labels(s[i]).where((l) => l.growCentred)) {
            final circle = circles.firstWhere((q) =>
                (q.cx - (b.x + mechRiserLabelWidth(b.text, b.size) / 2))
                        .abs() <
                    0.01 &&
                (q.cy + 0.36 * b.size - b.y).abs() < 0.01);
            for (final l in _labels(s[i])) {
              if (identical(l, b)) continue;
              final w = mechRiserLabelWidth(l.text, l.size);
              final hit = l.x < circle.cx + circle.r &&
                  l.x + w > circle.cx - circle.r &&
                  l.y > circle.cy - circle.r &&
                  l.y - l.size < circle.cy + circle.r;
              expect(hit, isFalse, reason: '${b.text} bubble vs "${l.text}"');
            }
          }
        }
        // S2: a jogged riser (counted in riserJogCount) is the only thick
        // non-vertical stroke on a page (a riser draws thick, a run medium).
        for (final p in s) {
          final thickFlat = p.prims.whereType<SldLine>().where((l) =>
              l.weight == SldWeight.thick && (l.x2 - l.x1).abs() >= 0.5);
          expect(thickFlat.length, lessThanOrEqualTo(p.riserJogCount),
              reason: 'thick non-vertical strokes vs jogs');
        }
        // Every page's floors: the name AND its FFL on both sides.
        final floors = fx.b.building.floors;
        for (final p in s) {
          for (final l in _labels(p)) {
            final f = floors.indexWhere((x) => x.name == l.text);
            if (l.x == 8 && l.bold && l.size == 10 && f >= 0) {
              expect(
                  _hasBothSides(p, l.text,
                      fflLabel(fx.b.building.elevationOf(f).meters)),
                  isTrue,
                  reason: l.text);
            }
          }
        }
        // Round M fix (2026-11-28) — no two riser lines overprint: no two
        // thick vertical strokes share an x over more than a hairline of
        // height (shophouse M-201 drew CW-R1 / CW-R2 as one line).
        for (var i = 0; i < s.length; i++) {
          final v = [
            for (final l in s[i].prims.whereType<SldLine>())
              if (l.weight == SldWeight.thick && (l.x2 - l.x1).abs() < 0.5)
                (l.x1, math.min(l.y1, l.y2), math.max(l.y1, l.y2))
          ];
          for (var a = 0; a < v.length; a++) {
            for (var b = a + 1; b < v.length; b++) {
              final same = (v[a].$1 - v[b].$1).abs() < 0.5;
              final over = math.min(v[a].$3, v[b].$3) -
                  math.max(v[a].$2, v[b].$2);
              expect(same && over > 0.5, isFalse,
                  reason: 'page $i: two risers at x ${v[a].$1}');
            }
          }
        }
        // Round M fix — no blank page: every schematic page draws some
        // element of its system (a pipe / duct / riser stroke heavier than
        // the floor lines, an equipment symbol box / circle, or a symbol
        // stroke inside the draw band — a pipe-less AC unit's).
        for (var i = 0; i < s.length; i++) {
          final drawn = s[i].prims.any((q) =>
              (q is SldLine &&
                  (q.weight != SldWeight.thin ||
                      (q.x1 > 132 && q.x1 < 132 + 840 && q.x1 != 8))) ||
              q is SldRect ||
              (q is SldCircle && !q.annotation));
          expect(drawn, isTrue, reason: 'page $i of ${s.length} is blank');
        }
        // §5 — every jogged riser has one of the four listed causes: an
        // end in the plant group of its floor, ends in different columns,
        // an end carrying risers of two services, or an end sharing its
        // column with another riser end on its floor.
        final net = riserSystemNetwork(fx.b.network, system.services);
        final byId = {for (final n in net.nodes) n.id: n};
        final normX = riserLayoutPositions(net);
        final ends = riserEndNodeIds(net);
        Set<ServiceType> riserSvcs(String id) => {
              for (final e in net.edges)
                if (e.kind == EdgeKind.riser && (e.fromId == id || e.toId == id))
                  e.service
            };
        bool plantEnd(NetNode n) => riserPlantGroup(net,
                [for (final m in net.nodes) if (m.floorIndex == n.floorIndex) m])
            .contains(n.id);
        bool sharedColumn(NetNode n) => ends.any((o) =>
            o != n.id &&
            byId[o]!.floorIndex == n.floorIndex &&
            ((normX[o] ?? -1) - (normX[n.id] ?? -2)).abs() < 1e-9);
        for (final p in s) {
          for (final id in p.riserJogEdgeIds) {
            final e = net.edges.where((x) => x.id == id).firstOrNull;
            // A bent riser contracted to one edge (L-6) spans two columns.
            if (e == null) continue;
            final a = byId[e.fromId]!, b = byId[e.toId]!;
            final caused = plantEnd(a) ||
                plantEnd(b) ||
                ((normX[a.id] ?? 0) - (normX[b.id] ?? 0)).abs() > 1e-9 ||
                riserSvcs(a.id).length > 1 ||
                riserSvcs(b.id).length > 1 ||
                sharedColumn(a) ||
                sharedColumn(b);
            expect(caused, isTrue, reason: 'jog $id has no listed cause');
          }
        }
      });
    }
  }
}
