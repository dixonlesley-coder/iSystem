// Consultant-draft round K-2 — the structural grid store: every intent is one
// undo step and reverts exactly; every refusal records nothing; the state is
// canonical (the engine's normalizedGrid) whatever the path.
import 'package:flutter/widgets.dart' show Offset, Size;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx_engine/geometry/dxf_drawing.dart' show DxfBounds;
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/plan_symbols.dart'
    show GridAxis, ReferenceGrid;

/// The grid as readable triples, in state order.
List<String> shape(ProviderContainer c) => [
      for (final l in c.read(gridLinesProvider))
        '${l.sheetId}/${l.family == GridFamily.column ? 'c' : 'r'}/'
            '${l.label}@${l.position}',
    ];

ProviderContainer container({List<Sheet>? sheets}) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.read(sheetsControllerProvider.notifier).loadSheets(sheets ??
      const [
        Sheet(id: 's1', name: 'One', sizePx: Size(1000, 800)),
        Sheet(id: 's2', name: 'Two', sizePx: Size(1000, 800)),
      ]);
  return c;
}

/// Run [edit], expect it to be exactly ONE timeline step that undo reverts to
/// the prior state and redo replays.
void expectOneStep(ProviderContainer c, void Function() edit) {
  final h = c.read(historyProvider.notifier);
  final before = shape(c);
  final rev = c.read(historyProvider);
  edit();
  final after = shape(c);
  expect(after, isNot(before), reason: 'the edit changed the grid');
  expect(c.read(historyProvider), rev + 1, reason: 'exactly one record');
  h.undo();
  expect(shape(c), before, reason: 'undo reverts exactly');
  h.redo();
  expect(shape(c), after, reason: 'redo replays exactly');
}

/// Run [edit], expect NO state change and NO timeline entry.
void expectNothing(ProviderContainer c, void Function() edit) {
  final before = shape(c);
  final rev = c.read(historyProvider);
  final canUndo = c.read(historyProvider.notifier).canUndo;
  edit();
  expect(shape(c), before);
  expect(c.read(historyProvider), rev);
  expect(c.read(historyProvider.notifier).canUndo, canUndo);
}

void main() {
  group('intents: one undo step each', () {
    test('add labels by family and keeps the state canonical', () {
      final c = container();
      final g = c.read(gridLinesProvider.notifier);
      late GridEditResult r;
      expectOneStep(c, () {
        r = g.add(sheetId: 's1', family: GridFamily.column, position: 300);
      });
      expect(r.ok, isTrue);
      expect(r.id, isNotNull);
      g.add(sheetId: 's1', family: GridFamily.row, position: 50);
      g.add(sheetId: 's1', family: GridFamily.column, position: 100);
      g.add(sheetId: 's2', family: GridFamily.column, position: 10, label: 'x');
      // Sheets by id, columns before rows, each by position — never the order
      // the lines were added in. The second column takes 'B' (the successor
      // of the maximum) although it sits left of 'A'.
      expect(shape(c), [
        's1/c/B@100.0',
        's1/c/A@300.0',
        's1/r/1@50.0',
        's2/c/X@10.0',
      ]);
    });

    test('addAtOffset: typed mm through the calibration', () {
      final c = container();
      final g = c.read(gridLinesProvider.notifier);
      final a = g.add(sheetId: 's1', family: GridFamily.column, position: 100);
      late GridEditResult b;
      // 6000 mm at 0.02 m/px = 300 px -> 400.
      expectOneStep(c, () {
        b = g.addAtOffset(
            fromLineId: a.id!, offsetMm: 6000, metersPerPixel: 0.02);
      });
      expect(shape(c), ['s1/c/A@100.0', 's1/c/B@400.0']);
      // A negative offset goes the other way: 400 - 7200/1000/0.02 = 40.
      final d = g.addAtOffset(
          fromLineId: b.id!, offsetMm: -7200, metersPerPixel: 0.02);
      expect(d.ok, isTrue);
      expect(shape(c), ['s1/c/C@40.0', 's1/c/A@100.0', 's1/c/B@400.0']);
    });

    test('rename, setPosition, remove, clearSheet, renumber, shiftSheet', () {
      final c = container();
      final g = c.read(gridLinesProvider.notifier);
      final a = g.add(sheetId: 's1', family: GridFamily.column, position: 100);
      final b = g.add(sheetId: 's1', family: GridFamily.column, position: 400);
      g.add(sheetId: 's1', family: GridFamily.row, position: 50);
      expectOneStep(c, () => expect(g.rename(a.id!, 'k9').ok, isTrue));
      expect(shape(c).first, 's1/c/K9@100.0');
      expectOneStep(c, () => expect(g.setPosition(b.id!, 60).ok, isTrue));
      expect(shape(c), ['s1/c/B@60.0', 's1/c/K9@100.0', 's1/r/1@50.0']);
      // Renumber in position order: B@60 -> A, K9@100 -> B.
      expectOneStep(c, () => g.renumber('s1', GridFamily.column));
      expect(shape(c), ['s1/c/A@60.0', 's1/c/B@100.0', 's1/r/1@50.0']);
      // Columns by dx, rows by dy.
      expectOneStep(
          c, () => expect(g.shiftSheet('s1', 10, -20).ok, isTrue));
      expect(shape(c), ['s1/c/A@70.0', 's1/c/B@110.0', 's1/r/1@30.0']);
      expectOneStep(c, () => g.remove(a.id!));
      expectOneStep(c, () => g.clearSheet('s1'));
      expect(shape(c), isEmpty);
    });
  });

  group('refusals record nothing', () {
    late ProviderContainer c;
    late GridLineController g;
    late String a, b;
    setUp(() {
      c = container();
      g = c.read(gridLinesProvider.notifier);
      a = g.add(sheetId: 's1', family: GridFamily.column, position: 100).id!;
      b = g.add(sheetId: 's1', family: GridFamily.column, position: 400).id!;
    });

    test('add: out of range, too close, bad / duplicate label', () {
      // Sheet width 1000 -> allowed [-100, 1100].
      expectNothing(c, () {
        final r = g.add(
            sheetId: 's1', family: GridFamily.column, position: 1100.5);
        expect(r.refusal, GridRefusal.outOfRange);
      });
      expectNothing(c, () {
        final r = g.add(
            sheetId: 's1', family: GridFamily.column, position: 400.5);
        expect(r.refusal, GridRefusal.tooClose);
        expect(r.conflictLabel, 'B');
      });
      expectNothing(c, () {
        final r = g.add(
            sheetId: 's1',
            family: GridFamily.column,
            position: 700,
            label: "A'");
        expect(r.refusal, GridRefusal.invalidLabel);
      });
      expectNothing(c, () {
        final r = g.add(
            sheetId: 's1',
            family: GridFamily.column,
            position: 700,
            label: 'a');
        expect(r.refusal, GridRefusal.duplicateLabel);
        expect(r.conflictLabel, 'A');
      });
      // The same label in the OTHER family is fine.
      expect(
          g
              .add(
                  sheetId: 's1',
                  family: GridFamily.row,
                  position: 700,
                  label: 'A')
              .ok,
          isTrue);
    });

    test('addAtOffset: uncalibrated, the mistyped 60000, too close', () {
      expectNothing(c, () {
        final r =
            g.addAtOffset(fromLineId: a, offsetMm: 6000, metersPerPixel: null);
        expect(r.refusal, GridRefusal.uncalibrated);
      });
      // 60000 mm at 0.02 m/px = 3000 px -> 3100, far outside a 1000 px sheet.
      expectNothing(c, () {
        final r =
            g.addAtOffset(fromLineId: a, offsetMm: 60000, metersPerPixel: 0.02);
        expect(r.refusal, GridRefusal.outOfRange);
      });
      // 6000 mm = 300 px -> 400, where B already is.
      expectNothing(c, () {
        final r =
            g.addAtOffset(fromLineId: a, offsetMm: 6000, metersPerPixel: 0.02);
        expect(r.refusal, GridRefusal.tooClose);
        expect(r.conflictLabel, 'B');
      });
      expectNothing(c, () {
        final r = g.addAtOffset(
            fromLineId: 'nope', offsetMm: 6000, metersPerPixel: 0.02);
        expect(r.refusal, GridRefusal.unknownLine);
      });
    });

    test('rename: invalid, duplicate, unchanged', () {
      expectNothing(c, () {
        expect(g.rename(a, 'ABCD').refusal, GridRefusal.invalidLabel);
      });
      expectNothing(c, () {
        final r = g.rename(a, 'b');
        expect(r.refusal, GridRefusal.duplicateLabel);
        expect(r.conflictLabel, 'B');
      });
      expectNothing(c, () {
        final r = g.rename(a, ' a ');
        expect(r.ok, isTrue);
        expect(r.unchanged, isTrue);
      });
    });

    test('setPosition: a drop onto another line, out of range, unchanged', () {
      expectNothing(c, () {
        final r = g.setPosition(a, 399.6);
        expect(r.refusal, GridRefusal.tooClose);
        expect(r.conflictLabel, 'B');
      });
      expectNothing(c, () {
        expect(g.setPosition(a, -100.5).refusal, GridRefusal.outOfRange);
      });
      expectNothing(c, () {
        expect(g.setPosition(a, double.nan).refusal, GridRefusal.outOfRange);
      });
      expectNothing(c, () => expect(g.setPosition(a, 100).unchanged, isTrue));
      expectNothing(c, () => g.remove('nope'));
      expectNothing(c, () => g.clearSheet('s2'));
    });

    test('shiftSheet is refused as a whole; renumber of A, B is a no-op', () {
      // B at 400 + 701 = 1101 > 1100.
      expectNothing(c, () {
        expect(g.shiftSheet('s1', 701, 0).refusal, GridRefusal.outOfRange);
      });
      expectNothing(c, () => g.renumber('s1', GridFamily.column));
      expectNothing(c, () {
        expect(g.shiftSheet('s2', 5, 5).refusal, GridRefusal.unknownLine);
      });
      expect(b, isNotEmpty);
    });
  });

  test('undo order across network and grid edits is the true timeline', () {
    final c = container();
    final g = c.read(gridLinesProvider.notifier);
    final net = c.read(networkControllerProvider.notifier);
    final h = c.read(historyProvider.notifier);
    g.add(sheetId: 's1', family: GridFamily.column, position: 100);
    net.addFitting('s1', 0, const Offset(100, 100));
    g.add(sheetId: 's1', family: GridFamily.column, position: 400);
    int nodes() => c.read(networkControllerProvider).network.nodes.length;
    expect(shape(c).length, 2);
    expect(nodes(), 1);
    h.undo(); // the second gridline
    expect(shape(c).length, 1);
    expect(nodes(), 1);
    h.undo(); // the node
    expect(shape(c).length, 1);
    expect(nodes(), 0);
    h.undo(); // the first gridline
    expect(shape(c), isEmpty);
    h.redo();
    h.redo();
    h.redo();
    expect(shape(c).length, 2);
    expect(nodes(), 1);
  });

  group('copyToSheets', () {
    Map<String, Sheet> sheetMap(ProviderContainer c) => {
          for (final s in c.read(sheetsControllerProvider).sheets) s.id: s,
        };

    test('same source file and page: identity, registered, one undo step', () {
      final c = container(sheets: const [
        Sheet(id: 'a', name: 'A', pdfPath: '/p.pdf', sizePx: Size(1000, 800)),
        Sheet(id: 'b', name: 'B', pdfPath: '/p.pdf', sizePx: Size(1000, 800)),
        Sheet(id: 'c', name: 'C', pdfPath: '/p.pdf', sizePx: Size(1000, 800)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 'a', family: GridFamily.column, position: 100);
      g.add(sheetId: 'a', family: GridFamily.row, position: 50);
      // A stale grid on 'b' is REPLACED.
      g.add(sheetId: 'b', family: GridFamily.column, position: 999, label: 'Q');
      late GridCopyResult r;
      expectOneStep(c, () {
        r = g.copyToSheets(
          fromSheetId: 'a',
          toSheetIds: ['a', 'b', 'c'],
          calibrations: const {},
          sheets: sheetMap(c),
        );
      });
      expect(r.copied, 2);
      expect(r.copiedByScale, 0);
      expect(r.skipped, isEmpty);
      expect(r.droppedLines, 0);
      expect(shape(c), [
        'a/c/A@100.0',
        'a/r/1@50.0',
        'b/c/A@100.0',
        'b/r/1@50.0',
        'c/c/A@100.0',
        'c/r/1@50.0',
      ]);
      // Fresh ids on every copy.
      final ids = {for (final l in c.read(gridLinesProvider)) l.id};
      expect(ids.length, 6);
      // Copying again changes nothing: no undo step.
      expectNothing(c, () {
        g.copyToSheets(
          fromSheetId: 'a',
          toSheetIds: ['b', 'c'],
          calibrations: const {},
          sheets: sheetMap(c),
        );
      });
    });

    test('a source sheet with no grid copies nothing: the targets keep '
        'theirs', () {
      // Round K fix — a "copy" of an empty grid used to CLEAR every
      // transferable target and count them as copied.
      final c = container(sheets: const [
        Sheet(id: 'a', name: 'A', pdfPath: '/p.pdf', sizePx: Size(1000, 800)),
        Sheet(id: 'b', name: 'B', pdfPath: '/p.pdf', sizePx: Size(1000, 800)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 'b', family: GridFamily.column, position: 300);
      late GridCopyResult r;
      expectNothing(c, () {
        r = g.copyToSheets(
          fromSheetId: 'a',
          toSheetIds: ['b'],
          calibrations: const {},
          sheets: sheetMap(c),
        );
      });
      expect(r.copied, 0);
      expect(r.droppedLines, 0);
      expect(shape(c), ['b/c/A@300.0']);
    });

    test('two DXF floors on one CAD origin register through their frames', () {
      // Source frame x 0..100, y 0..50 world units on a 1000 x 500 px sheet:
      //   k_from = 1000 / 100 = 10 px per unit.
      // Target frame x 20..220, y -50..50 on a 1000 x 500 px sheet:
      //   k_to = 1000 / 200 = 5 px per unit.
      // Column at source px 300 -> world x = 300 / 10 + 0 = 30
      //   -> target px = (30 - 20) * 5 = 50.
      // Row at source px 100 -> world y = maxY_from - 100 / 10 = 50 - 10 = 40
      //   -> target px = (maxY_to - 40) * 5 = (50 - 40) * 5 = 50.
      final c = container(sheets: const [
        Sheet(
            id: 'a',
            name: 'A',
            dxfPath: '/a.dxf',
            sizePx: Size(1000, 500),
            dxfFrame: DxfBounds(0, 0, 100, 50)),
        Sheet(
            id: 'b',
            name: 'B',
            dxfPath: '/b.dxf',
            sizePx: Size(1000, 500),
            dxfFrame: DxfBounds(20, -50, 220, 50)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 'a', family: GridFamily.column, position: 300);
      g.add(sheetId: 'a', family: GridFamily.row, position: 100);
      final r = g.copyToSheets(
        fromSheetId: 'a',
        toSheetIds: ['b'],
        calibrations: const {},
        sheets: sheetMap(c),
      );
      expect(r.copied, 1);
      expect(r.copiedByScale, 0);
      final onB = [
        for (final l in c.read(gridLinesProvider))
          if (l.sheetId == 'b') l,
      ];
      expect(onB[0].family, GridFamily.column);
      expect(onB[0].position, closeTo(50, 1e-9));
      expect(onB[1].family, GridFamily.row);
      expect(onB[1].position, closeTo(50, 1e-9));
    });

    test('different sources, both calibrated: scaled about the pixel origin',
        () {
      final c = container(sheets: const [
        Sheet(id: 'a', name: 'A', pdfPath: '/a.pdf', sizePx: Size(1000, 800)),
        Sheet(id: 'b', name: 'B', pdfPath: '/b.pdf', sizePx: Size(1000, 800)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 'a', family: GridFamily.column, position: 100);
      g.add(sheetId: 'a', family: GridFamily.column, position: 400);
      // 0.02 m/px -> 0.04 m/px: scale = 0.02 / 0.04 = 0.5 -> 50, 200.
      final r = g.copyToSheets(
        fromSheetId: 'a',
        toSheetIds: ['b'],
        calibrations: const {
          'a': ScaleCalibration(0.02),
          'b': ScaleCalibration(0.04),
        },
        sheets: sheetMap(c),
      );
      expect(r.copied, 1);
      expect(r.copiedByScale, 1);
      expect(shape(c).sublist(2), ['b/c/A@50.0', 'b/c/B@200.0']);
    });

    test('a scaled copy that ejects and merges lines reports them', () {
      final c = container(sheets: const [
        Sheet(id: 'a', name: 'A', pdfPath: '/a.pdf', sizePx: Size(1000, 800)),
        Sheet(id: 'b', name: 'B', pdfPath: '/b.pdf', sizePx: Size(1000, 800)),
        Sheet(id: 'z', name: 'Z', pdfPath: '/z.pdf', sizePx: Size(1000, 800)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 'a', family: GridFamily.column, position: 100);
      g.add(sheetId: 'a', family: GridFamily.column, position: 600);
      g.add(sheetId: 'a', family: GridFamily.column, position: 601.5);
      // b: scale 0.04 / 0.02 = 2 -> 200, 1200, 1203. Width 1000 allows up to
      // 1100, so two lines are outside the sheet.
      // z: scale 0.02 / 0.04 = 0.5 -> 50, 300, 300.75: the last is within
      // 1 px of its neighbour and merges.
      final r = g.copyToSheets(
        fromSheetId: 'a',
        toSheetIds: ['b', 'z'],
        calibrations: const {
          'a': ScaleCalibration(0.04),
          'b': ScaleCalibration(0.02),
          'z': ScaleCalibration(0.08),
        },
        sheets: sheetMap(c),
      );
      expect(r.copied, 2);
      expect(r.droppedLines, 3);
      expect(shape(c).where((s) => s.startsWith('b/')), ['b/c/A@200.0']);
      expect(shape(c).where((s) => s.startsWith('z/')),
          ['z/c/A@50.0', 'z/c/B@300.0']);
    });

    test('skips: not transferable, unknown sheet', () {
      final c = container(sheets: const [
        Sheet(id: 'a', name: 'A', pdfPath: '/a.pdf', sizePx: Size(1000, 800)),
        Sheet(id: 'b', name: 'B', pdfPath: '/b.pdf', sizePx: Size(1000, 800)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 'a', family: GridFamily.column, position: 100);
      expectNothing(c, () {
        final r = g.copyToSheets(
          fromSheetId: 'a',
          toSheetIds: ['b', 'ghost'],
          // Only the source is calibrated: no honest map to 'b'.
          calibrations: const {'a': ScaleCalibration(0.02)},
          sheets: sheetMap(c),
        );
        expect(r.copied, 0);
        expect(r.skipped, [
          (sheetId: 'b', reason: GridCopySkip.notTransferable),
          (sheetId: 'ghost', reason: GridCopySkip.unknownSheet),
        ]);
      });
    });
  });

  group('gridTransferBetween', () {
    const pdfA = Sheet(id: 'a', name: 'A', pdfPath: '/a.pdf');
    const pdfB = Sheet(id: 'b', name: 'B', pdfPath: '/b.pdf');
    test('placeholders never count as the same source', () {
      const p1 = Sheet(id: 'p1', name: 'P1');
      const p2 = Sheet(id: 'p2', name: 'P2');
      expect(gridTransferBetween(p1, p2, null, null), isNull);
      final t = gridTransferBetween(p1, p2, const ScaleCalibration(0.02),
          const ScaleCalibration(0.02))!;
      expect(t.registered, isFalse);
      expect(t.transfer.isIdentity, isTrue);
    });

    test('a unit-ambiguous DXF pair falls back to the calibrations', () {
      const a = Sheet(
          id: 'a',
          name: 'A',
          dxfPath: '/a.dxf',
          sizePx: Size(1000, 500),
          dxfFrame: DxfBounds(0, 0, 100, 50),
          dxfInsUnits: 4);
      const b = Sheet(
          id: 'b',
          name: 'B',
          dxfPath: '/b.dxf',
          sizePx: Size(1000, 500),
          dxfFrame: DxfBounds(0, 0, 100, 50));
      // Exactly one declares a unit: the frame map is refused (the
      // transferCalibration rule) ...
      expect(
          transferCalibration(const ScaleCalibration(0.02), from: a, to: b),
          isNull);
      expect(gridTransferBetween(a, b, null, null), isNull);
      // ... but two measured scales still give the spacing.
      final t = gridTransferBetween(
          a, b, const ScaleCalibration(0.02), const ScaleCalibration(0.01))!;
      expect(t.registered, isFalse);
      expect(t.transfer.scaleX, closeTo(2, 1e-12));
    });

    test('a declared drawing unit is converted between two DXF files', () {
      // 'a' in metres (code 6): 0..10 m across 1000 px -> k = 100 px/m.
      // 'b' in millimetres (code 4): 0..20000 mm across 1000 px
      //   -> k = 0.05 px/mm.
      // A column at source px 500 = 5 m = 5000 mm -> 5000 * 0.05 = 250 px.
      const a = Sheet(
          id: 'a',
          name: 'A',
          dxfPath: '/a.dxf',
          sizePx: Size(1000, 500),
          dxfFrame: DxfBounds(0, 0, 10, 5),
          dxfInsUnits: 6);
      const b = Sheet(
          id: 'b',
          name: 'B',
          dxfPath: '/b.dxf',
          sizePx: Size(1000, 500),
          dxfFrame: DxfBounds(0, 0, 20000, 10000),
          dxfInsUnits: 4);
      final t = gridTransferBetween(a, b, null, null)!;
      expect(t.registered, isTrue);
      expect(500 * t.transfer.scaleX + t.transfer.offsetX, closeTo(250, 1e-9));
    });

    test('mixed PDF and DXF, uncalibrated: null', () {
      const d = Sheet(
          id: 'd',
          name: 'D',
          dxfPath: '/d.dxf',
          dxfFrame: DxfBounds(0, 0, 100, 50));
      expect(gridTransferBetween(pdfA, d, null, null), isNull);
      expect(gridTransferBetween(pdfA, pdfB, null, null), isNull);
    });
  });

  test('adoptReferenceLines: valid labels kept, others replaced', () {
    final c = container();
    final g = c.read(gridLinesProvider.notifier);
    late int n;
    expectOneStep(c, () {
      n = g.adoptReferenceLines(
        's1',
        const ReferenceGrid(columns: [
          GridAxis('A', 100),
          GridAxis('Shaft wall', 300), // not a grid label
          GridAxis('A', 500), // repeats
          GridAxis('D', 500.4), // within 1 px of the previous axis
        ], rows: [
          GridAxis('1', 50),
        ]),
      );
    });
    expect(n, 4);
    expect(shape(c), [
      's1/c/A@100.0',
      's1/c/B@300.0',
      's1/c/C@500.0',
      's1/r/1@50.0',
    ]);
    // A sheet that already has gridlines adopts nothing.
    expectNothing(c, () {
      expect(
          g.adoptReferenceLines(
              's1', const ReferenceGrid(columns: [GridAxis('Z', 900)])),
          0);
    });
  });

  group('sheets', () {
    test('removing a sheet prunes its grid; one undo restores it', () {
      final c = container();
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 's1', family: GridFamily.column, position: 100);
      g.add(sheetId: 's2', family: GridFamily.column, position: 200);
      final before = shape(c);
      c.read(sheetsControllerProvider.notifier).removeSheet('s2');
      expect(shape(c), ['s1/c/A@100.0']);
      c.read(historyProvider.notifier).undo();
      expect(shape(c), before);
      expect(c.read(sheetsControllerProvider).sheets.length, 2);
    });

    test('duplicateSheetToFloor copies scale + grid as ONE undo step', () {
      final c = container(sheets: const [
        Sheet(
            id: 'typ',
            name: 'Typical',
            pdfPath: '/t.pdf',
            sizePx: Size(1000, 800)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      final h = c.read(historyProvider.notifier);
      c
          .read(projectControllerProvider.notifier)
          .setCalibration('typ', const ScaleCalibration(0.02));
      g.add(sheetId: 'typ', family: GridFamily.column, position: 100);
      g.add(sheetId: 'typ', family: GridFamily.row, position: 50);
      final before = shape(c);
      final rev = c.read(historyProvider);

      final id = c
          .read(sheetsControllerProvider.notifier)
          .duplicateSheetToFloor('typ', 0)!;
      expect(c.read(historyProvider), rev + 1, reason: 'one timeline entry');
      expect(shape(c), [
        ...before,
        '$id/c/A@100.0',
        '$id/r/1@50.0',
      ]);
      expect(c.read(projectControllerProvider).calibrationFor(id),
          const ScaleCalibration(0.02));
      // The copies are their own lines.
      expect({for (final l in c.read(gridLinesProvider)) l.id}.length, 4);

      h.undo(); // the whole duplicate: sheet, scale and grid
      expect(shape(c), before);
      expect(c.read(sheetsControllerProvider).sheets.length, 1);
      expect(c.read(projectControllerProvider).calibrationFor(id), isNull);
      expect(c.read(projectControllerProvider).calibrationFor('typ'),
          const ScaleCalibration(0.02));
      h.redo();
      expect(c.read(sheetsControllerProvider).sheets.length, 2);
      expect(shape(c).length, 4);
      expect(c.read(projectControllerProvider).calibrationFor(id),
          const ScaleCalibration(0.02));
    });

    test('a sheet imported after a duplicate survives the undo of the '
        'duplicate', () {
      // Round K fix — an import is not an undo step. The duplicate's
      // structural snapshot holds the whole sheet list; restoring it must
      // not discard a sheet imported afterwards.
      final c = container(sheets: const [
        Sheet(
            id: 'typ',
            name: 'Typical',
            pdfPath: '/t.pdf',
            sizePx: Size(1000, 800)),
      ]);
      final sheets = c.read(sheetsControllerProvider.notifier);
      final h = c.read(historyProvider.notifier);
      final dup = sheets.duplicateSheetToFloor('typ', 0)!;
      sheets.addSheets(const [
        Sheet(id: 'new', name: 'Imported', pdfPath: '/n.pdf', sizePx: Size(900, 700)),
      ]);
      List<String> ids() =>
          [for (final s in c.read(sheetsControllerProvider).sheets) s.id];
      expect(ids(), ['typ', dup, 'new']);
      h.undo(); // the duplicate only
      expect(ids(), ['typ', 'new']);
      h.redo();
      expect(ids().toSet(), {'typ', dup, 'new'});
      // The single-sheet import path too.
      h.undo();
      sheets.addSheet(
          const Sheet(id: 'one', name: 'One more', sizePx: Size(900, 700)));
      h.redo();
      expect(ids().toSet(), {'typ', dup, 'new', 'one'});
    });

    test('replacing a plan by a smaller one drops the gridlines it cannot '
        'hold, with the swap', () {
      // Round K fix — sheet 1000 px wide, columns at 100 and 1000. The
      // replacement is 500 px wide: the range is -50 .. 550, so the column
      // at 1000 goes with the swap (not with the next unrelated edit), and
      // the canvas list is the printed list throughout.
      final c = container(sheets: const [
        Sheet(id: 's1', name: 'One', pdfPath: '/a.pdf', sizePx: Size(1000, 800)),
      ]);
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 's1', family: GridFamily.column, position: 100);
      g.add(sheetId: 's1', family: GridFamily.column, position: 1000);
      expect(c.read(sheetGridLinesProvider('s1')).length, 2);
      c.read(sheetsControllerProvider.notifier).replaceSheetSource(
          's1',
          const Sheet(
              id: 'x', name: 'X', pdfPath: '/b.pdf', sizePx: Size(500, 800)));
      expect(shape(c), ['s1/c/A@100.0']);
      expect([for (final l in c.read(sheetGridLinesProvider('s1'))) l.label],
          ['A']);
      expect(c.read(sheetGridProvider('s1')).columns.length, 1);
    });

    test('the canvas list is the printed list even while the state holds an '
        'out-of-range line', () {
      final c = container();
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 's1', family: GridFamily.column, position: 100);
      g.add(sheetId: 's1', family: GridFamily.column, position: 1000);
      // A whole-set reload with a narrower sheet (no source-swap step).
      c.read(sheetsControllerProvider.notifier).loadSheets(const [
        Sheet(id: 's1', name: 'One', sizePx: Size(500, 800)),
      ]);
      expect(shape(c).length, 2, reason: 'the state still holds both');
      expect([for (final l in c.read(sheetGridLinesProvider('s1'))) l.label],
          ['A']);
      expect(c.read(sheetGridLinesProvider('s2')), isEmpty);
    });

    test('a sheet whose source shrank heals on its next edit', () {
      final c = container();
      final g = c.read(gridLinesProvider.notifier);
      g.add(sheetId: 's1', family: GridFamily.column, position: 100);
      final far =
          g.add(sheetId: 's1', family: GridFamily.column, position: 1000);
      expect(far.ok, isTrue);
      // The sheet is replaced by a 500 px wide one: 1000 > 550 is now outside.
      c.read(sheetsControllerProvider.notifier).loadSheets(const [
        Sheet(id: 's1', name: 'One', sizePx: Size(500, 800)),
      ]);
      expect(c.read(sheetGridProvider('s1')).columns.length, 1,
          reason: 'the printed grid is normalised against the live sheet');
      final r = g.add(sheetId: 's1', family: GridFamily.column, position: 300);
      expect(r.ok, isTrue);
      // The ejected line (B at 1000) is gone, so its label is free again.
      expect(shape(c), ['s1/c/A@100.0', 's1/c/B@300.0']);
    });
  });

  test('set: the load path stores the normalised grid, order-free', () {
    const lines = [
      GridLine(
          id: 'gl7',
          sheetId: 's1',
          family: GridFamily.column,
          position: 400,
          label: 'B'),
      GridLine(
          id: 'gl2',
          sheetId: 's1',
          family: GridFamily.column,
          position: 100,
          label: 'A'),
      GridLine(
          id: 'gl3',
          sheetId: 's1',
          family: GridFamily.column,
          position: 100.5,
          label: 'C'), // coincident with A
      GridLine(
          id: 'gl4',
          sheetId: 's1',
          family: GridFamily.column,
          position: 700,
          label: 'A'), // duplicate label
      GridLine(
          id: 'gl5',
          sheetId: 's1',
          family: GridFamily.row,
          position: 5000,
          label: '1'), // outside an 800 px high sheet
    ];
    List<String> load(List<GridLine> ls) {
      final c = container();
      final dropped = c.read(gridLinesProvider.notifier).set(ls,
          sheets: c.read(sheetsControllerProvider).sheets);
      expect(dropped, 3);
      expect(c.read(historyProvider.notifier).canUndo, isFalse);
      // A fresh id never collides with a loaded one (gl7 is the highest).
      final r = c
          .read(gridLinesProvider.notifier)
          .add(sheetId: 's2', family: GridFamily.row, position: 10);
      expect(r.id, 'gl8');
      c.read(historyProvider.notifier).undo();
      return shape(c);
    }

    expect(load(lines), ['s1/c/A@100.0', 's1/c/B@400.0']);
    expect(load(lines.reversed.toList()), load(lines));
  });
}
