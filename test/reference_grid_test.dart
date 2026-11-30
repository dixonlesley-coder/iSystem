/// Consultant-draft round K-7 (2026-11-28) — the reference buildings'
/// structural grids: `referenceGridFor` letters the ONE grid the round-O
/// generator derived for each building and gives every sheet the axes that
/// cross its part-plan window; `loadRefDrawingSpec(grids: true)` places them
/// through the Grid tool's own store intent. The default load stays
/// grid-free, so no hand-derived pin can move.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/sizing_store.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';

import 'reference_drawing_loader.dart';

void main() {
  for (final spec in kRefDrawingSpecs) {
    test('${spec.key}: one lettering for the building, axes inside each '
        'sheet\'s window', () {
      final set = referenceArchPlans(spec, grids: true);
      final grid = referenceGridFor(spec, plans: set);
      final g = set.building.grid;
      expect(grid.keys, set.bySheet.keys);
      // The grid's outer lines ARE the building outline: no axis beyond it.
      expect(g.xs.first, set.building.outline.x0);
      expect(g.xs.last, set.building.outline.x1);
      expect(g.ys.first, set.building.outline.y0);
      expect(g.ys.last, set.building.outline.y1);
      // One label, one building line: the label of position p is the p-th
      // canonical label of its family on every sheet.
      final cols = canonicalGridLabels(GridFamily.column).take(g.xs.length);
      final rows = canonicalGridLabels(GridFamily.row).take(g.ys.length);
      final byLabel = {
        for (final (i, l) in cols.indexed) l: g.xs[i],
        for (final (i, l) in rows.indexed) l: g.ys[i],
      };
      var drawn = 0;
      for (final e in grid.entries) {
        final view = set.bySheet[e.key]!.view;
        final labels = [for (final a in e.value) a.label];
        expect(labels.toSet(), hasLength(labels.length), reason: e.key);
        for (final a in e.value) {
          expect(isValidGridLabel(a.label), isTrue);
          expect(a.position, byLabel[a.label], reason: '${e.key} ${a.label}');
          final (lo, hi) = a.family == GridFamily.column
              ? (view.x0, view.x1)
              : (view.y0, view.y1);
          expect(a.position, inInclusiveRange(lo - 1e-6, hi + 1e-6));
          drawn++;
        }
        // Every axis that crosses the window is there.
        expect(
            e.value.where((a) => a.family == GridFamily.column).length,
            g.xs.where((x) => x >= view.x0 - 1e-6 && x <= view.x1 + 1e-6).length,
            reason: e.key);
        expect(
            e.value.where((a) => a.family == GridFamily.row).length,
            g.ys.where((y) => y >= view.y0 - 1e-6 && y <= view.y1 + 1e-6).length,
            reason: e.key);
      }
      expect(drawn, greaterThan(0));
    });
  }

  testWidgets('the default load is grid-free; grids: true places every axis '
      'and moves no size', (tester) async {
    final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'shophouse');
    final plain = ProviderContainer();
    addTearDown(plain.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(plain, spec));
    expect(plain.read(gridLinesProvider), isEmpty);

    final gridded = ProviderContainer();
    addTearDown(gridded.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(gridded, spec, grids: true));
    final want = referenceGridFor(spec);
    final lines = gridded.read(gridLinesProvider);
    expect(lines.length, want.values.fold<int>(0, (n, v) => n + v.length));
    for (final e in want.entries) {
      expect({
        for (final l in lines)
          if (l.sheetId == e.key) (l.family, l.label, l.position),
      }, {
        for (final a in e.value) (a.family, a.label, a.position),
      }, reason: e.key);
      // The printed grid of the sheet is that grid.
      final printed = gridded.read(sheetGridProvider(e.key));
      expect(printed.columns.length + printed.rows.length, e.value.length);
    }
    // Setting-out only: every pipe keeps its size.
    String sizes(ProviderContainer c) {
      final r = c.read(sizingProvider);
      final ids = r.keys.toList()..sort();
      return [
        for (final id in ids)
          '$id=${r[id]!.diameter.inMillimeters}/${r[id]!.flow.inLitersPerSecond}',
      ].join(',');
    }

    expect(sizes(gridded), sizes(plain));
  });
}
