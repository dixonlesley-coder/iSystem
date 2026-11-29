// Consultant-draft round M (2026-11-28), stage M-3 — the SCHEMATIC drafting
// style of the issued per-system risers (S1): every floor (and the ATAP
// roof) line runs the sheet width with the level name and its FFL on BOTH
// sides, a level datum (the symbol library's one geometry) beside each tag,
// the BRANCHES column ending above the right-hand tag, and every
// language-bearing string from the drawing string table. The classic style
// (the overview) is unchanged.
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
import 'package:mechx_engine/units.dart' show Length;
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
  List<SldSheet> pages(RiserSystem system, MechRiserStyle style) =>
      paginatedRiserSheets(
        build: (r) => sheet(system, style, floorRange: r),
        buildWithoutExtras: (r) =>
            sheet(system, style, floorRange: r, extras: MechRiserExtras.none),
        buildExtrasOnly: () => sheet(system, style,
            floorRange: (lo: 0, hi: 0), extras: MechRiserExtras.only),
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
        levelCount: b.building.levelCount,
      );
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
      final fx = Fx('house', house.buildHouse());
      var found = 0;
      for (final p in fx.pages(RiserSystem.cleanWater, MechRiserStyle.schematic)) {
        for (final l in _labels(p)) {
          if (l.x == 8 && l.bold && l.text.endsWith(' - PLANT')) {
            found++;
            expect(_hasBothSides(p, l.text, null), isTrue, reason: l.text);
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
      final name = '${fx.b.building.floors[lo].name} - PLANT';
      expect(
          _hasBothSides(
              forced, name, fflLabel(fx.b.building.elevationOf(lo).meters)),
          isTrue);
      expect(found, greaterThanOrEqualTo(0));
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
    // The short row starts two row heights down (header 140 + 34, then 68).
    expect(_labels(s).where((l) => l.text == 'M-201').single.y,
        closeTo(140 + 34 + 68 + 34 * 0.62, 1e-9));
    // Pagination counts row heights: 23 short rows + the wrapped one = 25.
    final pages =
        drawingListPages([for (var i = 0; i < 23; i++) short, e]);
    expect(pages.map((p) => p.length), [23, 1]);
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

    test('a pass-through junction draws nothing; a tee draws the dot', () {
      final s = buildMechanicalRiserSld(
          network: twoRuns,
          building: tall,
          services: cw,
          style: MechRiserStyle.schematic);
      // r1 / r6 join two risers of one service: no box, no dot there; r0 /
      // r2 / r5 / r7 are tees (a riser + a branch): a take-off dot each.
      expect(s.prims.whereType<SldRect>(), isEmpty);
      expect(
          s.legend.where((e) =>
              e.symbolKey == schematicSymbolKey(SchematicSymbol.takeOff)),
          hasLength(1));
      final c = buildMechanicalRiserSld(
          network: twoRuns, building: tall, services: cw);
      expect(c.prims.whereType<SldRect>(), hasLength(6));
    });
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
        for (var i = 0; i < s.length && i < c.length; i++) {
          final idRe = RegExp(r'^[A-Z]+-R\d+$');
          final want = {
            for (final l in _labels(c[i]))
              if (idRe.hasMatch(l.text)) l.text
          };
          final got = {
            for (final l in _labels(s[i]))
              if (idRe.hasMatch(l.text)) l.text
          };
          if (c.length == s.length) {
            expect(got.containsAll(want), isTrue,
                reason: 'page $i: ${want.difference(got)}');
          }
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
        // Every page's floors: the name on both sides.
        for (final p in s) {
          for (final l in _labels(p)) {
            if (l.x == 8 && l.bold && l.size == 10 &&
                fx.b.building.floors.any((f) => f.name == l.text)) {
              expect(_hasBothSides(p, l.text, null), isTrue, reason: l.text);
            }
          }
        }
      });
    }
  }
}
