// Consultant-draft round K-3b — the inspector's Grid section, the Draw-panel
// toggle, the palette command, the snap surface, the `grid-missing` Review
// issue and the Rooms inspector's net-area line.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/app.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/app_state.dart' show statusMessageProvider;
import 'package:mechx/store/command_store.dart';
import 'package:mechx/store/design_issues_store.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/grid_tool_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx/store/layer_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/reference_line_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/ui/inspector/grid_section.dart';
import 'package:mechx/ui/shell/shell_shortcuts.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/plan_setting_out.dart';

import 'test_util.dart';

/// The real fonts (the default test font draws every glyph as a full-em box,
/// which overflows rows that fit in the app).
Future<void> _loadFonts() async {
  Future<ByteData> bytes(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());
  final sans = FontLoader('Roboto')
    ..addFont(bytes('assets/fonts/Roboto-Regular.ttf'))
    ..addFont(bytes('assets/fonts/Roboto-Medium.ttf'));
  await sans.load();
  final mono = FontLoader('Roboto Mono')
    ..addFont(bytes('assets/fonts/RobotoMono-Regular.ttf'));
  await mono.load();
}

void main() {
  setUpAll(_loadFonts);

  ProviderContainer containerOf(WidgetTester t) => ProviderScope.containerOf(
      t.element(find.byType(MechXApp)),
      listen: false);

  late String sheetId;

  Future<ProviderContainer> pumpApp(WidgetTester tester,
      {bool calibrated = true}) async {
    setDesktopSurface(tester, size: const Size(1440, 900));
    await tester.pumpWidget(const ProviderScope(child: MechXApp()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final c = containerOf(tester);
    seedDemoSheets(c);
    await tester.pump(const Duration(milliseconds: 300));
    sheetId = c.read(sheetsControllerProvider).current!.id;
    if (calibrated) {
      c
          .read(projectControllerProvider.notifier)
          .setCalibration(sheetId, const ScaleCalibration(0.01));
    }
    await tester.pump(const Duration(milliseconds: 300));
    return c;
  }

  List<String> grid(ProviderContainer c, [String? sheet]) => [
        for (final l in c.read(gridLinesProvider))
          if (l.sheetId == (sheet ?? sheetId))
            '${l.family == GridFamily.column ? 'c' : 'r'}:${l.label}@'
                '${l.position.toStringAsFixed(1)}',
      ];

  testWidgets('no gridline and the tool off: the section builds nothing',
      (tester) async {
    await pumpApp(tester);
    expect(find.byType(GridSection), findsOneWidget);
    expect(find.text('Place grid lines'), findsNothing);
    expect(find.text('GRID'), findsNothing);
  });

  testWidgets('the section lists columns and rows with their spacing, and a '
      'label edit is validated by the store', (tester) async {
    final c = await pumpApp(tester);
    final g = c.read(gridLinesProvider.notifier);
    final a = g.add(sheetId: sheetId, family: GridFamily.column, position: 200);
    g.add(sheetId: sheetId, family: GridFamily.column, position: 800);
    g.add(sheetId: sheetId, family: GridFamily.row, position: 100);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Place grid lines'), findsOneWidget);
    expect(find.text('Columns'), findsOneWidget);
    expect(find.text('Rows'), findsOneWidget);
    // B is 600 px = 6000 mm at 0.01 m/px from A.
    expect(find.text('6000 mm'), findsOneWidget);
    expect(find.text('first'), findsNWidgets(2));

    // Rename A to B: refused (duplicate), error text shown, nothing recorded.
    final rev = c.read(historyProvider);
    final field = find.descendant(
        of: find.byKey(ValueKey('grid-row-${a.id}')),
        matching: find.byType(EditableText));
    await tester.enterText(field, 'b');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Label B is already used'), findsOneWidget);
    expect(grid(c), ['c:A@200.0', 'c:B@800.0', 'r:1@100.0']);
    expect(c.read(historyProvider), rev);

    // Rename A to K: accepted, one step, the error clears.
    await tester.enterText(field, 'k');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Label B is already used'), findsNothing);
    expect(grid(c), ['c:K@200.0', 'c:B@800.0', 'r:1@100.0']);
    expect(c.read(historyProvider), rev + 1);
  });

  testWidgets('Offset field + Add: a line that far from the selected one; '
      'the bare key A is ignored while the field has focus', (tester) async {
    final c = await pumpApp(tester);
    final g = c.read(gridLinesProvider.notifier);
    final a = g.add(sheetId: sheetId, family: GridFamily.column, position: 200);
    await tester.pump(const Duration(milliseconds: 100));

    // Select A from its row (the spacing cell).
    await tester.tap(find.descendant(
        of: find.byKey(ValueKey('grid-row-${a.id}')),
        matching: find.text('first')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(selectedGridLineProvider)?.label, 'A');
    expect(find.text('Offset from A (mm)'), findsOneWidget);

    final offset = find.descendant(
        of: find.byKey(const ValueKey('grid-offset-field')),
        matching: find.byType(EditableText));
    await tester.tap(offset);
    await tester.pump();
    // A typed 'a' goes to the FIELD, never to the tool shortcut.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.pump();
    expect(c.read(gridModeProvider), isFalse);

    await tester.enterText(offset, '4500');
    await tester.pump();
    expect(c.read(gridToolProvider).typed, '4500');
    await tester.tap(find.widgetWithText(GestureDetector, 'Add').first);
    await tester.pump(const Duration(milliseconds: 100));
    // 4500 mm = 450 px -> 650.
    expect(grid(c), ['c:A@200.0', 'c:B@650.0']);
    expect(c.read(selectedGridLineProvider)?.label, 'B');
  });

  testWidgets('Draw-panel toggle, Renumber, Delete, Copy grid to all sheets',
      (tester) async {
    final c = await pumpApp(tester);
    final g = c.read(gridLinesProvider.notifier);
    g.add(sheetId: sheetId, family: GridFamily.column, position: 800, label: 'X');
    final first =
        g.add(sheetId: sheetId, family: GridFamily.column, position: 200);
    await tester.pump(const Duration(milliseconds: 100));
    expect(grid(c), ['c:Y@200.0', 'c:X@800.0']);

    await tester.tap(find.text('Renumber'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(grid(c), ['c:A@200.0', 'c:B@800.0']);

    // Every other demo sheet takes the grid by scale (placeholders share no
    // file): both must be calibrated for an honest copy.
    final others = [
      for (final s in c.read(sheetsControllerProvider).sheets)
        if (s.id != sheetId) s.id,
    ];
    c
        .read(projectControllerProvider.notifier)
        .setCalibration(others.first, const ScaleCalibration(0.02));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Copy grid to all sheets'));
    await tester.pump(const Duration(milliseconds: 100));
    // 0.01 / 0.02 = 0.5 -> 100, 400 on the calibrated sheet; the
    // uncalibrated one is skipped.
    expect(grid(c, others.first), ['c:A@100.0', 'c:B@400.0']);
    expect(grid(c, others.last), isEmpty);
    expect(
        find.text('Copied to 1 sheet; 1 skipped (no shared scale); '
            'check alignment on sheets copied by scale'),
        findsOneWidget);

    // Delete the first line from its row.
    await tester.tap(find.descendant(
        of: find.byKey(ValueKey('grid-row-${first.id}')),
        matching: find.text('Delete')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(grid(c), ['c:B@800.0']);

    // The section toggle arms / disarms the tool.
    await tester.tap(find.text('Place grid lines'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(gridModeProvider), isTrue);
    await tester.tap(find.text('Place grid lines'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.read(gridModeProvider), isFalse);
  });

  testWidgets('Use reference lines as grid adopts the legacy axes',
      (tester) async {
    final c = await pumpApp(tester);
    final r = c.read(referenceLinesProvider.notifier);
    r.add(sheetId: sheetId, x1: 300, y1: 0, x2: 300, y2: 500);
    r.add(sheetId: sheetId, x1: 0, y1: 80, x2: 500, y2: 80);
    armGridTool(c.read);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Use reference lines as grid'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(grid(c), ['c:A@300.0', 'r:1@80.0']);
    expect(find.text('Use reference lines as grid'), findsNothing);
    c.read(historyProvider.notifier).undo();
    expect(grid(c), isEmpty);
  });

  testWidgets('palette: Place gridlines arms the tool; on the Electrical '
      'layer it says where the grid is edited instead', (tester) async {
    final c = await pumpApp(tester);
    Future<void> run() async {
      c.read(commandPaletteOpenProvider.notifier).open();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.enterText(find.byType(EditableText).last, 'gridlines');
      await tester.pump();
      expect(find.text('Place gridlines'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 100));
    }

    await run();
    expect(c.read(gridModeProvider), isTrue);
    c.read(gridModeProvider.notifier).set(false);

    c
        .read(activeDisciplineProvider.notifier)
        .set(DisciplineLayer.electrical);
    await tester.pump(const Duration(milliseconds: 100));
    await run();
    expect(c.read(gridModeProvider), isFalse);
    expect(c.read(statusMessageProvider), kGridToolLayerHint);
  });

  test('gridCopySummary and gridSpacingText', () {
    expect(
        gridCopySummary((
          copied: 3,
          copiedByScale: 0,
          skipped: const [],
          droppedLines: 0,
        )),
        'Copied to 3 sheets');
    expect(
        gridCopySummary((
          copied: 2,
          copiedByScale: 1,
          skipped: const [
            (sheetId: 'x', reason: GridCopySkip.notTransferable),
          ],
          droppedLines: 2,
        )),
        'Copied to 2 sheets; 1 skipped (no shared scale); 2 lines outside '
        'the sheet were left out; check alignment on sheets copied by scale');
    // 300 px at 0.02 m/px = 6 m = 6000 mm.
    expect(gridSpacingText(300, 0.02), '6000 mm');
    expect(gridSpacingText(300, null), '300 px');
  });

  test('the shortcuts sheet documents the grid tool', () {
    final docs = [
      for (final g in kCanvasShortcutGroups)
        for (final d in g.shortcuts) '${d.keys}|${d.label}',
    ];
    expect(docs, contains('A|Grid lines (axes)'));
    expect(kCanvasShortcutGroups.map((g) => g.title),
        contains('Grid tool (Layout)'));
  });

  group('providers', () {
    ProviderContainer container() {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(sheetsControllerProvider.notifier).loadSheets(const [
        Sheet(id: 's1', name: 'One', sizePx: Size(1000, 800)),
        Sheet(id: 's2', name: 'Two', sizePx: Size(1000, 800)),
      ]);
      return c;
    }

    test('gridlines join the snap surface as full-sheet segments', () {
      final c = container();
      expect(c.read(snapLinesProvider), isEmpty);
      c.read(referenceLinesProvider.notifier).add(
          sheetId: 's1', x1: 0, y1: 0, x2: 10, y2: 0);
      // No gridline: the list IS the reference lines.
      expect(identical(c.read(snapLinesProvider), c.read(referenceLinesProvider)),
          isTrue);
      final g = c.read(gridLinesProvider.notifier);
      final col = g.add(sheetId: 's1', family: GridFamily.column, position: 300);
      g.add(sheetId: 's1', family: GridFamily.row, position: 50);
      final lines = c.read(snapLinesProvider);
      expect(lines.length, 3);
      // The column spans the 800 px sheet height plus 10 % each way.
      final v = lines[1];
      // 800 * 0.10 = 80 px past each end.
      expect([v.x1, v.x2], [300, 300]);
      expect(v.y1, closeTo(-80, 1e-9));
      expect(v.y2, closeTo(880, 1e-9));
      final h = lines[2];
      // 1000 * 0.10 = 100 px past each end.
      expect([h.y1, h.y2], [50, 50]);
      expect(h.x1, closeTo(-100, 1e-9));
      expect(h.x2, closeTo(1100, 1e-9));
      // A moved line changes its snap id (the index is keyed on ids).
      final before = v.id;
      g.setPosition(col.id!, 320);
      expect(c.read(snapLinesProvider)[1].id, isNot(before));
    });

    test('grid-missing: a drawn sheet with no grid, once any sheet has one',
        () {
      final c = container();
      c.read(networkControllerProvider.notifier).loadNetwork(const Network(
            nodes: [
              NetNode(id: 'a', sheetId: 's1', x: 10, y: 10, floorIndex: 0),
              NetNode(id: 'b', sheetId: 's2', x: 10, y: 10, floorIndex: 0),
            ],
          ));
      List<String> kinds() => [
            for (final i in c.read(designIssuesProvider))
              if (i.kind.startsWith('grid-missing')) i.kind,
          ];
      expect(kinds(), isEmpty, reason: 'no sheet has a grid yet');
      c
          .read(gridLinesProvider.notifier)
          .add(sheetId: 's1', family: GridFamily.column, position: 300);
      expect(kinds(), ['grid-missing:s2']);
      final issue = c
          .read(designIssuesProvider)
          .firstWhere((i) => i.kind == 'grid-missing:s2');
      expect(issue.severity, IssueSeverity.info);
      expect(issue.locate?.sheetId, 's2');
      expect(issue.message, contains('"Two"'));
      // Giving s2 a grid clears it.
      c
          .read(gridLinesProvider.notifier)
          .add(sheetId: 's2', family: GridFamily.row, position: 30);
      expect(kinds(), isEmpty);
    });
  });

  testWidgets('Rooms inspector: footprint and the NET area the plan prints',
      (tester) async {
    final c = await pumpApp(tester);
    c.read(activeDisciplineProvider.notifier).set(DisciplineLayer.hvac);
    final rooms = c.read(roomAreasProvider.notifier);
    // Office 600 x 400 px = 6.0 x 4.0 m = 24.0 m2 at 0.01 m/px, with a
    // 200 x 100 px meeting room (2.0 m2) inside: net 22.0 m2.
    final office = rooms.add(
        sheetId: sheetId, floorIndex: 0, ax: 100, ay: 100, bx: 700, by: 500)!;
    final meeting = rooms.add(
        sheetId: sheetId, floorIndex: 0, ax: 200, ay: 200, bx: 400, by: 300)!;
    // The dims line is in the selected room's editor.
    c.read(selectedAnnotationProvider.notifier).selectRoom(office);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('6.0 x 4.0 m · ${roomAreaLabel(22.0)} net'),
        findsOneWidget);
    c.read(selectedAnnotationProvider.notifier).selectRoom(meeting);
    await tester.pump(const Duration(milliseconds: 300));
    // A room with nothing nested says no 'net'.
    expect(find.text('2.0 x 1.0 m · 2.0 m2'), findsOneWidget);
  });
}
