// Consultant-draft round K-2 — the ONE grid source of a sheet
// (`sheetGridProvider`): the explicit gridlines when the sheet has any, else
// the legacy grid of its axis-aligned reference lines.
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/reference_line_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/plan_symbols.dart' show ReferenceGrid;

List<String> axes(ReferenceGrid g) => [
      for (final a in g.columns) 'c:${a.label}@${a.position}',
      for (final a in g.rows) 'r:${a.label}@${a.position}',
    ];

void main() {
  ProviderContainer container() {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(sheetsControllerProvider.notifier).loadSheets(const [
      Sheet(id: 's1', name: 'One', sizePx: Size(1000, 800)),
      Sheet(id: 's2', name: 'Two', sizePx: Size(1000, 800)),
    ]);
    return c;
  }

  test('no gridline and no reference line: an empty grid', () {
    final c = container();
    expect(c.read(sheetGridProvider('s1')).isEmpty, isTrue);
    expect(c.read(sheetHasExplicitGridProvider('s1')), isFalse);
  });

  test('legacy: axis-aligned reference lines print as the grid', () {
    final c = container();
    final r = c.read(referenceLinesProvider.notifier);
    r.add(sheetId: 's1', x1: 100, y1: 0, x2: 100, y2: 500); // column
    r.add(sheetId: 's1', x1: 0, y1: 50, x2: 500, y2: 50); // row
    r.add(sheetId: 's1', x1: 0, y1: 0, x2: 300, y2: 300); // diagonal: snap only
    expect(axes(c.read(sheetGridProvider('s1'))), ['c:A@100.0', 'r:1@50.0']);
    expect(c.read(sheetHasExplicitGridProvider('s1')), isFalse);
  });

  test('one explicit gridline retires the reference lines as grid — on that '
      'sheet only', () {
    final c = container();
    final r = c.read(referenceLinesProvider.notifier);
    r.add(sheetId: 's1', x1: 100, y1: 0, x2: 100, y2: 500);
    r.add(sheetId: 's2', x1: 200, y1: 0, x2: 200, y2: 500);
    c
        .read(gridLinesProvider.notifier)
        .add(sheetId: 's1', family: GridFamily.row, position: 70);
    // s1 prints ONLY its gridline; the traced column no longer prints.
    expect(axes(c.read(sheetGridProvider('s1'))), ['r:1@70.0']);
    expect(c.read(sheetHasExplicitGridProvider('s1')), isTrue);
    // s2 keeps the legacy grid.
    expect(axes(c.read(sheetGridProvider('s2'))), ['c:A@200.0']);
    // The reference lines themselves are untouched (still a snap aid).
    expect(c.read(referenceLinesProvider).length, 2);
  });

  test('the printed grid is the normalised one, in position order', () {
    final c = container();
    final g = c.read(gridLinesProvider.notifier);
    g.add(sheetId: 's1', family: GridFamily.column, position: 400);
    g.add(sheetId: 's1', family: GridFamily.column, position: 100);
    g.add(sheetId: 's1', family: GridFamily.row, position: 60, label: 'x1');
    expect(axes(c.read(sheetGridProvider('s1'))),
        ['c:B@100.0', 'c:A@400.0', 'r:X1@60.0']);
    // Removing the last gridline falls back to the (empty) legacy grid.
    g.clearSheet('s1');
    expect(c.read(sheetGridProvider('s1')).isEmpty, isTrue);
  });
}
