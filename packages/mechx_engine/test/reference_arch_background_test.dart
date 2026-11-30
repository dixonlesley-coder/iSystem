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

/// The `1 : n` rung a window fills: the first issued rung holding it in the
/// 301 x 248 mm viewport (the generator's own rule, re-stated).
int _rungN(ArchRect v) {
  final raw = math.max((v.x1 - v.x0) / _pxPerM / kArchViewportWM,
      (v.y1 - v.y0) / _pxPerM / kArchViewportHM);
  return kArchIssuedLadder.firstWhere((n) => n >= raw - 1e-9,
      orElse: () => kArchIssuedLadder.last);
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
          // A square column is four lines, a round one a circle.
          final sq = p.squareColumns;
          expect(
              d.polylines.length,
              p.walls.length +
                  p.lines.length +
                  strokes +
                  (sq ? 4 * p.columns.length : 0),
              reason: s.id);
          expect(d.circles.length, sq ? 0 : p.columns.length, reason: s.id);
          expect(d.arcs.length, p.doorSwings.length, reason: s.id);
          expect(
              d.polylines.length + d.circles.length + d.arcs.length, p.entityCount,
              reason: s.id);
          // World y is up: sheet y = H - world y. Everything inside the
          // sheet, and inside the part-plan window grown by what may stand
          // ON its edge (a column, a break line's zigzag).
          // A break line's zigzag turns into the window, never past it.
          final m = p.columnRadiusPx + 0.01;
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
          // 0.5 m inside the outline; a party-wall row ends on its last
          // party wall, so there twice the wall clearance (0.3 m).
          final insideM = kReferenceArchPrograms[key]!.partyWallsOnEveryXLine
              ? 2 * kArchClearM
              : kArchInsideM;
          expect(_inside(n.x, n.y, bl.outline, -insideM * _pxPerM + _tol) ||
              p.rooms.any((r) => r.kind == 'fixture' && _inside(n.x, n.y, r.rect)),
              isTrue,
              reason: 'node ${n.id} is not $insideM m inside the outline');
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
          // One LONG-BREAK line per cut edge: k >= 2 zigzags (a double
          // notch, 4 strokes) joined by k + 1 straight stretches = 5 k + 1
          // strokes; every zigzag turns into the window.
          final brk = p.lines.where((l) => l.layer == 'A-ANNO-BRKL').toList();
          expect(brk.length, greaterThanOrEqualTo(cuts * 11), reason: s.id);
          expect((brk.length - cuts) % 5, 0, reason: s.id);
          for (final l in brk) {
            for (final (x, y) in [(l.x1, l.y1), (l.x2, l.y2)]) {
              expect(_inside(x, y, p.view, _tol), isTrue, reason: s.id);
            }
          }
          // D4 (round O fix): a name is the 2.5 mm annotation height at
          // the rung n the window fills — the first issued rung holding it
          // in the 301 x 248 mm viewport: cap = 0.0025 n metres.
          final cap = 0.0025 * _rungN(p.view);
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
    test('8 the shophouse grid keeps every unit in one bay', () {
      // The units repeat every kShopUnitPitchPx = 300 px (6 m). Unit A's
      // nodes run from x = 440 to its kitchen sink at x = 707.68 px (unit
      // k: + 300 k), so a party wall between two units must stand in
      // (707.68 + 7.5, 740 - 7.5) = (715.18, 732.5) to keep its 7.5 px
      // (0.15 m) clear of both; the only line of the 25 px (0.5 m) lattice
      // there is 725. The party walls are therefore 725 and 1025, and the
      // row ends on 1325 — 17.32 px past unit C's sink, which is why a
      // party-wall row only asks 15 px (0.3 m) inside its end wall. The
      // drawn room 'Toko A' starts at x = 400 < 425, so the row has one
      // more bay on that side, 125..425 (the stair bay): 4 bays, 5 lines.
      final minAx =
          shop.kShophouseRooms.map((r) => r.ax).reduce(math.min).toDouble();
      expect(minAx, 400);
      expect(sets['shophouse']!.building.grid.xs,
          [for (var k = 0; k <= 4; k++) 125.0 + k * shop.kShopUnitPitchPx]);
      // Each unit's nodes lie in its own bay, all of them.
      final net = fixtures['shophouse']!.network;
      for (final (i, unit) in ['A', 'B', 'C'].indexed) {
        final lo = 425.0 + i * shop.kShopUnitPitchPx;
        final past = {
          for (final n in net.nodes)
            if (n.id.contains('_$unit') &&
                (n.x < lo || n.x > lo + shop.kShopUnitPitchPx))
              '${n.x.toStringAsFixed(2)},${n.y.toStringAsFixed(2)}',
        };
        expect(past, isEmpty, reason: 'unit $unit');
      }
      // One 'TOKO' per unit and none in the stair bay: the drawn room
      // bears 'TOKO A' on Lantai 1, the other floors letter all three.
      final names = {
        for (final e in sets['shophouse']!.bySheet.entries)
          e.key: [
            for (final l in e.value.labels)
              if (l.text.startsWith('TOKO')) '${l.text}@${l.cx > 425}',
          ],
      };
      expect(names['s_L1'], ['TOKO A@true', 'TOKO@true', 'TOKO@true']);
      expect(names['s_L2'], ['TOKO@true', 'TOKO@true', 'TOKO@true']);
      expect(names['s_L3'], ['TOKO@true', 'TOKO@true', 'TOKO@true']);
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

    test('11 the window grows to what the sheet holds at the content rung',
        () {
      final set = sets['tower']!;
      final o = set.building.outline;
      final typical = set.bySheet['s_L3']!;
      expect(typical.wholeBuilding, isFalse);
      expect(typical.view.x1 - typical.view.x0, lessThan(o.x1 - o.x0));
      // The HVAC floor (Lantai 16). Its content box is its drawn points and
      // the 0.4 m (20 px) margin: x 130 (the supply riser at 150) .. 3875
      // (the last exhaust grille at 3855), y 135 .. 1520 — 74.9 m x 27.7 m,
      // which the 301 x 248 mm viewport holds at 1 : 250 (75.25 m wide).
      //  * x: 98 % of 75.25 m = 73.7 m < 74.9 m, so the content box stays
      //    (the outline is 80 m: a part plan, cut at 130 and 3875);
      //  * y: the outline is 32 m < 98 % of 0.248 x 250 = 60.8 m, so the
      //    window takes the whole depth, 50 .. 1650.
      final hvac = set.bySheet['s_L16']!;
      expect(hvac.wholeBuilding, isFalse);
      expect(hvac.view, (x0: 130.0, y0: 50.0, x1: 3875.0, y1: 1650.0));
      expect(_rungN(hvac.view), 250);
      // The office: Lantai 1's content (24.3 m x 12.4 m) is a 1 : 100
      // sheet. Of the 40 m x 24 m building it holds the whole depth
      // (24 m < 98 % of 24.8 m) and, in width, 98 % of 30.1 m = 29.498 m
      // less a 0.2 m column radius each side (a column may stand on an
      // edge) = 29.098 m = 1454.9 px from the west wall: 25 .. 1475 on the
      // 5 px lattice. Lantai 2's content is 30.8 m wide, a 1 : 200 sheet,
      // which holds the whole building.
      final office = sets['office']!;
      expect(office.bySheet['s_L1']!.view,
          (x0: 25.0, y0: 150.0, x1: 1475.0, y1: 1350.0));
      expect(_rungN(office.bySheet['s_L1']!.view), 100);
      expect(office.bySheet['s_L2']!.wholeBuilding, isTrue);
      expect(_rungN(office.bySheet['s_L2']!.view), 200);
      // The whole building is drawn where the rung holds it: the house
      // ground floor, every shophouse floor.
      expect(sets['house']!.bySheet['s_L1']!.wholeBuilding, isTrue);
      for (final p in sets['shophouse']!.bySheet.values) {
        expect(p.wholeBuilding, isTrue, reason: p.sheetId);
      }
      // 12 — the 4200 x 1800 px sheet holds the outline.
      expect(o.x1 - o.x0, lessThanOrEqualTo(4200 - 16));
      expect(o.y1 - o.y0, lessThanOrEqualTo(1800 - 16));
    });

    test('13 every building shows its core', () {
      // Sheets that draw the stair / lift core whole, of all sheets. The
      // tower's HVAC floor (Lantai 16) is the one sheet without: its
      // content starts 0.6 m east of the core's west wall and already
      // fills 99.5 % of the 1 : 250 viewport's width.
      expect({
        for (final k in kReferenceArchKeys)
          k: '${sets[k]!.bySheet.values.where((p) => p.showsCore).length}'
              '/${sets[k]!.bySheet.length}',
      }, {
        'house': '2/2',
        'shophouse': '3/3',
        'office': '4/4',
        'apartment': '12/12',
        'tower': '29/30',
      });
    });

    test('14 a name prints whole or not at all', () {
      for (final key in kReferenceArchKeys) {
        final b = fixtures[key]!;
        for (final p in sets[key]!.bySheet.values) {
          final pad = math.max(4.0, kArchNamePadCaps * p.labelCapM * _pxPerM);
          final runs = <(double, double, double, double)>[];
          final byId = {for (final n in b.network.nodes) n.id: n};
          for (final e in b.network.edges) {
            final a = byId[e.fromId]!, c = byId[e.toId]!;
            if (e.kind == EdgeKind.run &&
                a.sheetId == p.sheetId &&
                c.sheetId == p.sheetId) {
              runs.add((a.x, a.y, c.x, c.y));
            }
          }
          for (final l in p.labels) {
            final w = archTextWidth(l.text, l.heightPx);
            // The name's box less a hair: a stroke ON the padded edge is
            // clear of it.
            final box = (
              x0: l.cx - w / 2 - pad + 0.01,
              y0: l.cy - l.heightPx / 2 - pad + 0.01,
              x1: l.cx + w / 2 + pad - 0.01,
              y1: l.cy + l.heightPx / 2 + pad - 0.01,
            );
            bool hits(double x1, double y1, double x2, double y2) {
              // Sampled: every stroke here is far longer than the step.
              for (var i = 0; i <= 200; i++) {
                final x = x1 + (x2 - x1) * i / 200;
                final y = y1 + (y2 - y1) * i / 200;
                if (_inside(x, y, box)) return true;
              }
              return false;
            }

            for (final wall in p.walls) {
              expect(hits(wall.x1, wall.y1, wall.x2, wall.y2), isFalse,
                  reason: '$key ${p.sheetId} "${l.text}" vs a wall');
            }
            for (final r in runs) {
              expect(hits(r.$1, r.$2, r.$3, r.$4), isFalse,
                  reason: '$key ${p.sheetId} "${l.text}" vs a run');
            }
            for (final c in p.columns) {
              expect(
                  _inside(c.x, c.y, box, p.columnRadiusPx), isFalse,
                  reason: '$key ${p.sheetId} "${l.text}" vs a column');
            }
            for (final n in b.network.nodes) {
              if (n.sheetId != p.sheetId) continue;
              expect(_inside(n.x, n.y, box), isFalse,
                  reason: '$key ${p.sheetId} "${l.text}" vs node ${n.id}');
            }
          }
        }
      }
    });

    test('15 the issued sheets\' hint: scale and what a name stays clear of',
        () {
      const key = 'office';
      final b = fixtures[key]!;
      final size = kReferenceArchSheetPx[key]!;
      ArchPlanSet build(Map<String, ArchSheetHint> hints) =>
          buildReferenceArchPlans(b,
              rooms: referenceArchRooms(key),
              program: kReferenceArchPrograms[key]!,
              sheetW: size.w,
              sheetH: size.h,
              hints: hints);
      final plain = sets[key]!.bySheet['s_L1']!;
      final kantor = plain.labels.singleWhere((l) => l.text == 'KANTOR');
      final w = archTextWidth('KANTOR', kantor.heightPx);
      // A tag box measured over the name: the name moves clear of it.
      final box = (
        x0: kantor.cx - w / 2,
        y0: kantor.cy - kantor.heightPx / 2,
        x1: kantor.cx + w / 2,
        y1: kantor.cy + kantor.heightPx / 2,
      );
      final moved = build({'s_L1': ArchSheetHint(boxes: [box])})
          .bySheet['s_L1']!;
      final again = moved.labels.singleWhere((l) => l.text == 'KANTOR');
      final pad = math.max(4.0, kArchNamePadCaps * again.heightPx);
      final clear = again.cx - w / 2 - pad >= box.x1 - _tol ||
          again.cx + w / 2 + pad <= box.x0 + _tol ||
          again.cy - again.heightPx / 2 - pad >= box.y1 - _tol ||
          again.cy + again.heightPx / 2 + pad <= box.y0 + _tol;
      expect(clear, isTrue);
      // A detail window over the whole sheet: no name at all (never a part).
      final none = build({
        's_L1': ArchSheetHint(windows: [(x0: 0.0, y0: 0.0, x1: size.w, y1: size.h)]),
      }).bySheet['s_L1']!;
      expect(none.labels, isEmpty);
      // A stroke through the name's spot moves it too.
      final struck = build({
        's_L1': ArchSheetHint(segments: [
          (x1: box.x0, y1: kantor.cy, x2: box.x1, y2: kantor.cy),
        ]),
      }).bySheet['s_L1']!;
      for (final l in struck.labels) {
        expect(l.cx == kantor.cx && l.cy == kantor.cy, isFalse);
      }
      // The measured scale sets the height: 1 : 200 -> 0.0025 x 200 = 0.5 m
      // = 25 px (the window alone fills 1 : 100 -> 12.5 px).
      expect(kantor.heightPx, closeTo(12.5, 1e-9));
      final scaled =
          build({'s_L1': const ArchSheetHint(scale: 200)}).bySheet['s_L1']!;
      expect(scaled.labelCapM, closeTo(0.5, 1e-12));
      for (final l in scaled.labels) {
        expect(l.heightPx, closeTo(25, 1e-9));
      }
      // A hint moves names only: window, walls, columns, doors and break
      // lines are the same, so the issued fit (and every tag) is too.
      for (final p in [moved, none, struck, scaled]) {
        expect(p.view, plain.view);
        expect(p.walls.length, plain.walls.length);
        expect(p.columns, plain.columns);
        expect(p.doorSwings.length, plain.doorSwings.length);
        expect([
          for (final l in p.lines)
            if (l.layer == 'A-ANNO-BRKL') (l.x1, l.y1, l.x2, l.y2),
        ], [
          for (final l in plain.lines)
            if (l.layer == 'A-ANNO-BRKL') (l.x1, l.y1, l.x2, l.y2),
        ]);
      }
    });

    test('17 an electrical placement is a clearance point', () {
      // The fixtures carry no panel / load position (the app derives its
      // placements after load), so the clearance set is exercised with a
      // synthetic one: a load at the spot the office Lantai 1 name stands.
      const key = 'office';
      final b = fixtures[key]!;
      final size = kReferenceArchSheetPx[key]!;
      final plain = sets[key]!.bySheet['s_L1']!;
      final kantor = plain.labels.singleWhere((l) => l.text == 'KANTOR');
      final at = (sheetId: 's_L1', x: kantor.cx, y: kantor.cy);
      final p = buildReferenceArchPlans(b,
              rooms: referenceArchRooms(key),
              program: kReferenceArchPrograms[key]!,
              sheetW: size.w,
              sheetH: size.h,
              elec: [at])
          .bySheet['s_L1']!;
      // No wall within 0.15 m of it.
      for (final w in p.walls) {
        expect(_distPointSeg(at.x, at.y, w.x1, w.y1, w.x2, w.y2),
            greaterThanOrEqualTo(_clear - _tol));
      }
      // The name moved: its box keeps 0.75 m (37.5 px) from the load.
      final moved = p.labels.singleWhere((l) => l.text == 'KANTOR');
      final w = archTextWidth('KANTOR', moved.heightPx);
      final dx = math.max(0.0, (at.x - moved.cx).abs() - w / 2);
      final dy = math.max(0.0, (at.y - moved.cy).abs() - moved.heightPx / 2);
      expect(math.sqrt(dx * dx + dy * dy),
          greaterThanOrEqualTo(kArchNameElecClearM * _pxPerM - _tol));
    });

    test('16 a room name states the room, not its floor', () {
      expect(archRoomName('Kantor L2'), 'KANTOR');
      expect(archRoomName('Toko A'), 'TOKO A');
      expect(archRoomName('Kamar 6A'), 'KAMAR 6A');
      expect(
          sets['office']!.bySheet['s_L2']!.rooms.map((r) => r.name),
          contains('KANTOR'));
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
