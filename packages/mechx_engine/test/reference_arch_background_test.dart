// Consultant-draft round O — the GENERATED architectural backgrounds of the
// five reference buildings (`test/reference/arch_background.dart`).
//
// The exact geometry is tested here on the generated MODEL (the pre-check
// class BG2 checks what only the issued files show). Every rule names the
// node or wall it fails on, so a fixture redraw that breaks one says where.
import 'dart:math' as math;

import 'package:mechx_engine/geometry/dxf_drawing.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:test/test.dart';

import 'reference/arch_background.dart';
import 'reference/arch_inputs.dart';
import 'reference/arch_lettering.dart';
import 'reference/reference_building.dart';
import 'reference/shophouse.dart' as shop;

const double _tol = 1e-6;

/// px per metre of every fixture sheet (0.02 m/px).
const double _pxPerM = 50;
const double _clear = kArchClearM * _pxPerM; // 0.15 m = 7.5 px

double _distPointSeg(
    double px, double py, double x1, double y1, double x2, double y2) {
  final dx = x2 - x1, dy = y2 - y1;
  final len2 = dx * dx + dy * dy;
  var t = len2 == 0 ? 0.0 : ((px - x1) * dx + (py - y1) * dy) / len2;
  t = t.clamp(0.0, 1.0);
  return math.sqrt(
      math.pow(px - (x1 + t * dx), 2) + math.pow(py - (y1 + t * dy), 2));
}

bool _inside(double x, double y, ArchRect r, [double m = 0]) =>
    x >= r.x0 - m && x <= r.x1 + m && y >= r.y0 - m && y <= r.y1 + m;

/// The node classes the generator derives, re-stated for the tests.
bool _isOutdoor(NetNode n, Network net) {
  final c = n.component;
  if (c == NodeComponent.waterMeter ||
      c == NodeComponent.pillarHydrant ||
      c == NodeComponent.fireDeptConnection) {
    return true;
  }
  if (c != null || n.fixture != null) return false;
  final es = [
    for (final e in net.edges)
      if (e.fromId == n.id || e.toId == n.id) e,
  ];
  return es.length == 1 &&
      es.single.kind == EdgeKind.run &&
      (es.single.service == ServiceType.drainage ||
          es.single.service == ServiceType.rainwater);
}

/// A NEW network with the node and edge lists shuffled, every id renamed
/// and every second edge reversed (never a list edited in place).
ReferenceBuilding _scrambled(ReferenceBuilding b, int seed) {
  final rnd = math.Random(seed);
  final ids = [for (final n in b.network.nodes) n.id]..shuffle(rnd);
  final rename = {for (var i = 0; i < ids.length; i++) ids[i]: 'z${seed}_$i'};
  final nodes = [
    for (final n in b.network.nodes)
      NetNode(
        id: rename[n.id]!,
        sheetId: n.sheetId,
        x: n.x,
        y: n.y,
        floorIndex: n.floorIndex,
        role: n.role,
        fixture: n.fixture,
        component: n.component,
      ),
  ]..shuffle(rnd);
  var k = 0;
  final edges = [
    for (final e in b.network.edges)
      NetEdge(
        id: 'y${seed}_${k++}',
        fromId: k.isEven ? rename[e.fromId]! : rename[e.toId]!,
        toId: k.isEven ? rename[e.toId]! : rename[e.fromId]!,
        service: e.service,
        kind: e.kind,
      ),
  ]..shuffle(rnd);
  return ReferenceBuilding(
    name: b.name,
    building: b.building,
    mounting: b.mounting,
    sheets: b.sheets,
    calibrations: b.calibrations,
    network: Network(nodes: nodes, edges: edges),
    electrical: b.electrical,
    occupancy: b.occupancy,
    population: b.population,
    demandUse: b.demandUse,
  );
}

Map<String, String> _texts(String key, ArchPlanSet set, ReferenceBuilding b) => {
      for (final s in b.sheets)
        s.id: referenceArchPlanDxf(set.bySheet[s.id]!,
            sheetH: kReferenceArchSheetPx[key]!.h),
    };

void main() {
  final fixtures = {
    for (final k in kReferenceArchKeys) k: referenceArchFixture(k),
  };
  final sets = {
    for (final k in kReferenceArchKeys)
      k: referenceArchPlanSet(k, b: fixtures[k]),
  };
  final texts = {
    for (final k in kReferenceArchKeys) k: _texts(k, sets[k]!, fixtures[k]!),
  };

  group('stroke alphabet', () {
    test('every stroke is axis-aligned or at 45 degrees on the 4 x 6 lattice',
        () {
      for (final e in kArchStrokeFont.entries) {
        for (final line in e.value) {
          expect(line.length.isEven && line.length >= 4, isTrue,
              reason: 'glyph ${e.key}');
          for (var i = 0; i + 3 < line.length; i += 2) {
            final dx = (line[i + 2] - line[i]).abs();
            final dy = (line[i + 3] - line[i + 1]).abs();
            expect(dx == 0 || dy == 0 || dx == dy, isTrue,
                reason: 'glyph ${e.key} stroke $i');
            expect(dx + dy > 0, isTrue, reason: 'glyph ${e.key} stroke $i');
          }
          for (var i = 0; i < line.length; i += 2) {
            expect(line[i], inInclusiveRange(0, kArchGlyphWidth),
                reason: 'glyph ${e.key}');
            expect(line[i + 1], inInclusiveRange(0, kArchGlyphHeight),
                reason: 'glyph ${e.key}');
          }
        }
      }
      // A-Z, 0-9, '.', '-', '/', space.
      expect(kArchStrokeFont.length, 26 + 10 + 4);
    });

    test('a name is centred on its point at its cap height', () {
      // 'KM/WC': 5 glyphs x 4 + 4 gaps x 1.5 = 26 lattice units; at a cap of
      // 12 px one unit is 2 px, so the name is 52 px wide and 12 px high.
      expect(archTextWidth('KM/WC', 12), closeTo(52, 1e-9));
      final strokes = archLabelStrokes('KM/WC', 100, 200, 12);
      var x0 = double.infinity, x1 = -x0, y0 = x0, y1 = -x0;
      for (final s in strokes) {
        x0 = [x0, s.x1, s.x2].reduce(math.min);
        x1 = [x1, s.x1, s.x2].reduce(math.max);
        y0 = [y0, s.y1, s.y2].reduce(math.min);
        y1 = [y1, s.y1, s.y2].reduce(math.max);
      }
      expect(x0, closeTo(100 - 26, 1e-9));
      expect(x1, closeTo(100 + 26, 1e-9));
      expect(y0, closeTo(200 - 6, 1e-9));
      expect(y1, closeTo(200 + 6, 1e-9));
      expect(() => archLabelStrokes('a', 0, 0, 10), throwsArgumentError);
      expect(archCanLetter('R. POMPA'), isTrue);
      expect(archCanLetter('r'), isFalse);
    });
  });

  for (final key in kReferenceArchKeys) {
    final b = fixtures[key]!;
    final set = sets[key]!;
    final bl = set.building;
    final size = kReferenceArchSheetPx[key]!;
    final net = b.network;
    final byId = {for (final n in net.nodes) n.id: n};
    final outdoorIds = {
      for (final n in net.nodes)
        if (_isOutdoor(n, net)) n.id,
    };

    group('$key background', () {
      test('1 pure and order-independent', () {
        expect(_texts(key, referenceArchPlanSet(key, b: b), b), texts[key]);
        for (final seed in [3, 11]) {
          final s = _scrambled(b, seed);
          expect(_texts(key, referenceArchPlanSet(key, b: s), s), texts[key],
              reason: 'seed $seed');
        }
      });

      test('2 round trip through parseDxf', () {
        for (final s in b.sheets) {
          final p = set.bySheet[s.id]!;
          final d = parseDxf(texts[key]![s.id]!)!;
          expect(d.truncated, isFalse, reason: s.id);
          final strokes = p.labels.fold<int>(0, (n, l) => n + l.strokes.length);
          expect(d.polylines.length, p.walls.length + p.lines.length + strokes,
              reason: s.id);
          expect(d.circles.length, p.columns.length, reason: s.id);
          expect(d.arcs.length, p.doorSwings.length, reason: s.id);
          expect(
              d.polylines.length + d.circles.length + d.arcs.length, p.entityCount,
              reason: s.id);
          // World y is up: sheet y = H - world y. Everything inside the
          // sheet, and inside the part-plan window grown by what may stand
          // ON its edge (a column, a break line's zigzag).
          final m = math.max(p.columnRadiusPx, kArchBreakZigPx) + 0.01;
          expect(d.bounds.minX, greaterThanOrEqualTo(0), reason: s.id);
          expect(d.bounds.minY, greaterThanOrEqualTo(0), reason: s.id);
          expect(d.bounds.maxX, lessThanOrEqualTo(size.w), reason: s.id);
          expect(d.bounds.maxY, lessThanOrEqualTo(size.h), reason: s.id);
          expect(d.bounds.minX, greaterThanOrEqualTo(p.view.x0 - m), reason: s.id);
          expect(d.bounds.maxX, lessThanOrEqualTo(p.view.x1 + m), reason: s.id);
          expect(size.h - d.bounds.maxY, greaterThanOrEqualTo(p.view.y0 - m),
              reason: s.id);
          expect(size.h - d.bounds.minY, lessThanOrEqualTo(p.view.y1 + m),
              reason: s.id);
          // The window itself is drawn to: its outline / break lines reach
          // every edge.
          expect(d.bounds.minX, lessThanOrEqualTo(p.view.x0 + _tol), reason: s.id);
          expect(d.bounds.maxX, greaterThanOrEqualTo(p.view.x1 - _tol),
              reason: s.id);
        }
      });

      test('3 containment', () {
        for (final n in net.nodes) {
          if (outdoorIds.contains(n.id)) continue;
          final p = set.bySheet[n.sheetId]!;
          expect(_inside(n.x, n.y, bl.outline, -kArchInsideM * _pxPerM + _tol) ||
              p.rooms.any((r) => r.kind == 'fixture' && _inside(n.x, n.y, r.rect)),
              isTrue,
              reason: 'node ${n.id} is not 0.5 m inside the outline');
          expect(_inside(n.x, n.y, p.view, _tol), isTrue,
              reason: 'node ${n.id} is outside the part plan of ${n.sheetId}');
          final core = bl.core;
          if (core != null) {
            expect(_inside(n.x, n.y, core), isFalse,
                reason: 'node ${n.id} is inside the core');
          }
        }
        for (final e in net.edges) {
          if (e.kind != EdgeKind.riser) continue;
          for (final id in [e.fromId, e.toId]) {
            final n = byId[id]!;
            final p = set.bySheet[n.sheetId]!;
            expect(p.shafts.any((r) => _inside(n.x, n.y, r)), isTrue,
                reason: 'riser end $id is in no shaft on ${n.sheetId}');
          }
        }
        for (final n in net.nodes) {
          final f = n.fixture;
          if (f == null || f.name == 'hoseBibb') continue;
          final p = set.bySheet[n.sheetId]!;
          expect(p.rooms.any((r) => _inside(n.x, n.y, r.rect)), isTrue,
              reason: 'fixture ${n.id} is in no room');
        }
      });

      test('4 clearance: no wall within 0.15 m of a drawn point', () {
        for (final s in b.sheets) {
          final p = set.bySheet[s.id]!;
          for (final n in net.nodes) {
            if (n.sheetId != s.id || outdoorIds.contains(n.id)) continue;
            for (final w in p.walls) {
              expect(_distPointSeg(n.x, n.y, w.x1, w.y1, w.x2, w.y2),
                  greaterThanOrEqualTo(_clear - _tol),
                  reason: 'node ${n.id} on ${s.id} vs ${w.cls.name} wall '
                      '(${w.x1}, ${w.y1})-(${w.x2}, ${w.y2})');
            }
          }
          expect(p.droppedRooms, 0, reason: s.id);
        }
      });

      test('5 one building on every sheet', () {
        for (final s in b.sheets) {
          final p = set.bySheet[s.id]!;
          expect(_inside(p.view.x0, p.view.y0, bl.outline, _tol), isTrue);
          expect(_inside(p.view.x1, p.view.y1, bl.outline, _tol), isTrue);
          // The window ends on the 5 px snap lattice (or on the outline).
          for (final v in [p.view.x0, p.view.x1, p.view.y0, p.view.y1]) {
            expect(v % kArchSnapPx, 0, reason: s.id);
          }
          // It keeps the 0.4 m margin round every interior node, or stops
          // at the outline.
          for (final n in net.nodes) {
            if (n.sheetId != s.id || outdoorIds.contains(n.id)) continue;
            const m = kArchViewMarginM * _pxPerM;
            expect(n.x - p.view.x0 >= m - _tol || p.view.x0 == bl.outline.x0,
                isTrue, reason: '${s.id} ${n.id}');
            expect(p.view.x1 - n.x >= m - _tol || p.view.x1 == bl.outline.x1,
                isTrue, reason: '${s.id} ${n.id}');
            expect(n.y - p.view.y0 >= m - _tol || p.view.y0 == bl.outline.y0,
                isTrue, reason: '${s.id} ${n.id}');
            expect(p.view.y1 - n.y >= m - _tol || p.view.y1 == bl.outline.y1,
                isTrue, reason: '${s.id} ${n.id}');
          }
          // Every building column inside the window is drawn, and no other.
          expect(p.columns, [
            for (final c in bl.columns)
              if (_inside(c.x, c.y, p.view, _tol)) c,
          ], reason: s.id);
          // The shafts of this floor, as the building holds them.
          expect(p.shafts, [
            for (final sh in bl.shafts)
              if (s.floorIndex >= sh.fromFloor && s.floorIndex <= sh.toFloor)
                sh.rect,
          ], reason: s.id);
          // The core is drawn wherever the window holds it whole.
          final core = bl.core!;
          expect(
              p.showsCore,
              _inside(core.x0, core.y0, p.view, _tol) &&
                  _inside(core.x1, core.y1, p.view, _tol),
              reason: s.id);
          // Outline walls lie on the outline.
          for (final w in p.walls) {
            if (w.cls != ArchWallClass.outline) continue;
            final onX = w.x1 == w.x2 &&
                (w.x1 == bl.outline.x0 || w.x1 == bl.outline.x1);
            final onY = w.y1 == w.y2 &&
                (w.y1 == bl.outline.y0 || w.y1 == bl.outline.y1);
            expect(onX || onY, isTrue, reason: s.id);
          }
        }
        expect(bl.grid.xs.first, bl.outline.x0);
        expect(bl.grid.ys.last, bl.outline.y1);
      });

      test('6 doors: one opening per room, swing inside and empty', () {
        for (final s in b.sheets) {
          final p = set.bySheet[s.id]!;
          for (var i = 0; i < p.rooms.length; i++) {
            final mine = p.openings.where((o) => o.room == i).toList();
            expect(mine.length, 1,
                reason: '${s.id} room ${p.rooms[i].name} ${p.rooms[i].rect}');
            final o = mine.single;
            final r = p.rooms[i].rect;
            // On one of the room's own walls.
            expect(
                o.vertical
                    ? (o.c == r.x0 || o.c == r.x1) && o.lo >= r.y0 && o.hi <= r.y1
                    : (o.c == r.y0 || o.c == r.y1) && o.lo >= r.x0 && o.hi <= r.x1,
                isTrue,
                reason: '${s.id} room $i');
            // No wall is left in the opening.
            for (final w in p.walls) {
              if (w.vertical != o.vertical) continue;
              final c = w.vertical ? w.x1 : w.y1;
              if ((c - o.c).abs() > _tol) continue;
              final lo = w.vertical ? w.y1 : w.x1, hi = w.vertical ? w.y2 : w.x2;
              expect(hi <= o.lo + _tol || lo >= o.hi - _tol, isTrue,
                  reason: '${s.id} room $i: a wall crosses its door');
            }
          }
          expect(p.doorSwings.length, p.openings.where((o) => o.leaf).length,
              reason: s.id);
          for (final a in p.doorSwings) {
            final sq = a.square;
            expect(
                p.rooms.any((r) =>
                    _inside(sq.x0, sq.y0, r.rect, _tol) &&
                    _inside(sq.x1, sq.y1, r.rect, _tol)),
                isTrue,
                reason: '${s.id} swing at (${a.cx}, ${a.cy})');
            for (final n in net.nodes) {
              if (n.sheetId != s.id) continue;
              expect(_inside(n.x, n.y, sq), isFalse,
                  reason: 'node ${n.id} stands in a door swing on ${s.id}');
            }
          }
        }
      });

      test('7 budget: at most 1500 entities and 120 KB per sheet', () {
        for (final s in b.sheets) {
          expect(set.bySheet[s.id]!.entityCount, lessThanOrEqualTo(1500),
              reason: s.id);
          expect(texts[key]![s.id]!.length, lessThanOrEqualTo(120 * 1024),
              reason: s.id);
          // At most 2 decimals anywhere.
          expect(RegExp(r'\.\d{3}').hasMatch(texts[key]![s.id]!), isFalse,
              reason: s.id);
        }
      });

      test('9 a generated name carries no number', () {
        for (final s in b.sheets) {
          final p = set.bySheet[s.id]!;
          final own = {
            for (final r in p.rooms)
              if (r.kind == 'fixture') r.name,
          };
          for (final l in p.labels) {
            if (own.contains(l.text)) continue;
            expect(RegExp(r'\d').hasMatch(l.text), isFalse,
                reason: '${s.id} "${l.text}"');
          }
        }
      });

      test('11 part plan: break lines and the name height', () {
        for (final s in b.sheets) {
          final p = set.bySheet[s.id]!;
          var cuts = 0;
          if (p.view.x0 != bl.outline.x0) cuts++;
          if (p.view.x1 != bl.outline.x1) cuts++;
          if (p.view.y0 != bl.outline.y0) cuts++;
          if (p.view.y1 != bl.outline.y1) cuts++;
          expect(p.wholeBuilding, cuts == 0, reason: s.id);
          // One break line (5 strokes: two ends and a 3-stroke zigzag) per
          // cut edge.
          expect(p.lines.where((l) => l.layer == 'A-ANNO-BRKL').length, cuts * 5,
              reason: s.id);
          // D4: r = max(viewW / 0.301, viewH / 0.248) metres per paper
          // metre (the issued A3 viewport, 316 x 263 mm less 7.5 mm fit
          // margins); cap = max(0.10, 0.003 r rounded UP to 0.05 m).
          final r = math.max((p.view.x1 - p.view.x0) / _pxPerM / 0.301,
              (p.view.y1 - p.view.y0) / _pxPerM / 0.248);
          final cap = math.max(0.10, (0.003 * r / 0.05 - 1e-9).ceil() * 0.05);
          expect(p.labelCapM, closeTo(cap, 1e-9), reason: s.id);
          for (final l in p.labels) {
            expect(l.heightPx, closeTo(cap * _pxPerM, 1e-9), reason: s.id);
          }
        }
      });

      test('8 grid: on the 0.5 m lattice, whole bays, and reusable', () {
        final program = kReferenceArchPrograms[key]!;
        for (final x in bl.grid.xs) {
          expect(x % (kArchLatticeM * _pxPerM), 0, reason: 'x line $x');
        }
        for (final y in bl.grid.ys) {
          expect(y % (kArchLatticeM * _pxPerM), 0, reason: 'y line $y');
        }
        for (var i = 1; i < bl.grid.xs.length; i++) {
          expect(bl.grid.xs[i] - bl.grid.xs[i - 1], program.bayXM * _pxPerM);
        }
        for (var i = 1; i < bl.grid.ys.length; i++) {
          expect(bl.grid.ys[i] - bl.grid.ys[i - 1], program.bayYM * _pxPerM);
        }
        // Round K passes the grid back: the same set comes out.
        final again = buildReferenceArchPlans(b,
            rooms: referenceArchRooms(key),
            program: program,
            sheetW: size.w,
            sheetH: size.h,
            grid: bl.grid);
        expect(_texts(key, again, b), texts[key]);
        // A grid that leaves a node out is refused, never adjusted.
        expect(
            () => buildReferenceArchPlans(b,
                rooms: referenceArchRooms(key),
                program: program,
                sheetW: size.w,
                sheetH: size.h,
                grid: ArchGrid([
                  for (final x in bl.grid.xs) x + program.bayXM * _pxPerM,
                ], bl.grid.ys)),
            throwsStateError);
      });

      test('12 the building fits its sheet, the core inside the outline', () {
        expect(bl.outline.x0, greaterThanOrEqualTo(kArchSheetMarginPx));
        expect(bl.outline.y0, greaterThanOrEqualTo(kArchSheetMarginPx));
        expect(bl.outline.x1, lessThanOrEqualTo(size.w - kArchSheetMarginPx));
        expect(bl.outline.y1, lessThanOrEqualTo(size.h - kArchSheetMarginPx));
        final core = bl.core!;
        expect(_inside(core.x0, core.y0, bl.outline), isTrue);
        expect(_inside(core.x1, core.y1, bl.outline), isTrue);
        expect(bl.liftCars.length, kReferenceArchPrograms[key]!.lifts);
      });
    });
  }

  group('pins', () {
    test('8 the shophouse grid is the unit pitch from the drawn room', () {
      // The drawn room 'Toko A' starts at x = 400 px and the units repeat
      // every kShopUnitPitchPx = 300 px (6 m): lines 400, 700, 1000, 1300.
      // The kitchen sink of unit C stands at x = 1307.68 px, 7.68 px past
      // the third unit's line, so the content needs a FOURTH bay (to 1600).
      final minAx =
          shop.kShophouseRooms.map((r) => r.ax).reduce(math.min).toDouble();
      expect(sets['shophouse']!.building.grid.xs,
          [for (var k = 0; k <= 4; k++) minAx + k * shop.kShopUnitPitchPx]);
      // Each unit's nodes lie in its own bay, EXCEPT its kitchen sink and
      // the sink's drain bend (x = pitch + 7.68 px): a fixture fact — the
      // square redraw (round L) put the sink 0.15 m past the unit pitch.
      final net = fixtures['shophouse']!.network;
      for (final (i, unit) in ['A', 'B', 'C'].indexed) {
        final lo = minAx + i * shop.kShopUnitPitchPx;
        final past = {
          for (final n in net.nodes)
            if (n.id.contains('_$unit') &&
                (n.x < lo || n.x > lo + shop.kShopUnitPitchPx))
              '${n.x.toStringAsFixed(2)},${n.y.toStringAsFixed(2)}',
        };
        expect(past.length, 2, reason: 'unit $unit: $past');
      }
    });

    test('4 wall gaps: none, but the three the tower fixture forces', () {
      for (final key in kReferenceArchKeys) {
        final gaps = [
          for (final p in sets[key]!.bySheet.values)
            for (final g in p.wallGaps) '${p.sheetId} ${g.cls.name} ${g.x},${g.y}',
        ];
        if (key == 'tower') {
          // Lantai 16: the toilet exhaust fan EF1 (3705, 155) and the first
          // exhaust grille EG1 (3705, 305) stand 5 px (0.10 m) inside the
          // west wall (x = 3700) — EF1 also inside the north wall
          // (y = 150) — of the room 'Toilet' the fixture drew. A fixture
          // room's wall never moves, so it is cut round them: two gaps at
          // EF1 (one per wall), one at EG1.
          expect(gaps, [
            's_L16 fixtureRoom 3705.0,155.0',
            's_L16 fixtureRoom 3705.0,155.0',
            's_L16 fixtureRoom 3705.0,305.0',
          ]);
        } else {
          expect(gaps, isEmpty, reason: key);
        }
      }
    });

    test('7 typical floors share one text', () {
      // Distinct backgrounds per building: house 2 (Lantai 1, 2);
      // shophouse 3; office 4; apartment 5 (Lantai 1, the typical floors
      // 2-5 / 7-10, Lantai 6 with its bedrooms, Lantai 11, the roof floor
      // 12); tower 7 (Lantai 1, typical low zone, the plant floor 15, the
      // HVAC floor 16, typical high zone, 28-29, the roof floor 30).
      expect({
        for (final k in kReferenceArchKeys) k: texts[k]!.values.toSet().length,
      }, {
        'house': 2,
        'shophouse': 3,
        'office': 4,
        'apartment': 5,
        'tower': 7,
      });
      expect(texts['apartment']!['s_L2'], texts['apartment']!['s_L3']);
      expect(texts['tower']!['s_L3'], texts['tower']!['s_L4']);
      expect(texts['tower']!.values.toSet().length, lessThanOrEqualTo(12));
    });

    test('10 outdoor nodes by where the building puts them', () {
      // A water meter, a yard hydrant, a fire-department connection and a
      // bare drainage / rainwater outfall are OUTDOOR nodes. Where the
      // fixture draws one inside the footprint its other nodes need, the
      // background cannot put it outdoors — only a fixture redraw can.
      //  * house: the drain outfall OUT (400, 100) and the rainwater
      //    outfall RWOUT (1050, 900) are both outside.
      //  * shophouse: per unit the meter WM (x, 650), the drain outfall
      //    OUT (x, 650) and the rainwater outfall RWOUT (x, 800) lie
      //    inside the drawn room depth (Toko A reaches y = 800): 9 inside.
      //  * office: WM (100, 1000), OUT (325, 1225), RWOUT (600, 1000) —
      //    the fire tank FT stands at y = 1000 too: 3 inside.
      //  * apartment: OUT (375, 0) outside; WM (100, 1200) beside the
      //    ground tank and RWOUT (1000, 600) inside.
      //  * tower: WM (150, 1000), OUT (475, 1225), RWOUT (1000, 600): 3
      //    inside.
      Map<String, int> table(String key) {
        final out = <String, int>{};
        for (final p in sets[key]!.bySheet.values) {
          for (final o in p.outdoor) {
            out[o.state.name] = (out[o.state.name] ?? 0) + 1;
          }
        }
        return out;
      }

      expect(table('house'), {'outside': 2});
      expect(table('shophouse'), {'inside': 9});
      expect(table('office'), {'inside': 3});
      expect(table('apartment'), {'inside': 2, 'outside': 1});
      expect(table('tower'), {'inside': 3});
    });

    test('11 the tower: every floor is a part plan, cut close to its content',
        () {
      final set = sets['tower']!;
      final o = set.building.outline;
      final typical = set.bySheet['s_L3']!;
      expect(typical.wholeBuilding, isFalse);
      expect(typical.view.x1 - typical.view.x0, lessThan(o.x1 - o.x0));
      // The HVAC floor (Lantai 16). Its window is its drawn points and the
      // 0.4 m (20 px) margin:
      //   x0 = the supply riser at x = 150 - 20 = 130;
      //   x1 = the last exhaust grille at x = 3855 + 20 = 3875 — INSIDE the
      //        room 'Toilet' the fixture drew (x 3700..3900), which the
      //        window therefore cuts with a break line;
      //   y0 = the exhaust fan at y = 155 - 20 = 135;
      //   y1 = the return duct end at y = 1500 + 20 = 1520 (the room
      //        'Kantor' runs on to y = 1650).
      // 3745 px of the 4000 px outline = 93.6 % < 95 %: a part plan. Drawn
      // whole (80 m) the sheet would issue at 1 : 500; the window is 74.9 m
      // and keeps the 1 : 250 the pipework alone has.
      final hvac = set.bySheet['s_L16']!;
      expect(hvac.wholeBuilding, isFalse);
      expect(hvac.view, (x0: 130.0, y0: 135.0, x1: 3875.0, y1: 1520.0));
      // The whole building is drawn where the content reaches every edge:
      // the house ground floor.
      expect(sets['house']!.bySheet['s_L1']!.wholeBuilding, isTrue);
      // 12 — the 4200 x 1800 px sheet holds the outline.
      expect(o.x1 - o.x0, lessThanOrEqualTo(4200 - 16));
      expect(o.y1 - o.y0, lessThanOrEqualTo(1800 - 16));
    });

    test('columns skipped building-wide', () {
      // A column within 0.5 m of a drawn point or 0.3 m of a run is left
      // out on EVERY floor.
      expect({
        for (final k in kReferenceArchKeys) k: sets[k]!.building.skippedColumns,
      }, {
        'house': 0,
        'shophouse': 0,
        'office': 0,
        'apartment': 3,
        'tower': 2,
      });
    });
  });
}
