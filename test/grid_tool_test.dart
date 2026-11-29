// Consultant-draft round K-3b — the canvas grid tool, driven through the FULL
// app (real focus tree, real key routing): two clicks by dominant direction,
// typed offsets that never change the draw service, refusals with no undo
// entry, drag, armed delete, the Esc ladder and the mode exclusion.
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/app.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/canvas_modes.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/grid_tool_store.dart';
import 'package:mechx/store/history_store.dart';
import 'package:mechx/store/layer_store.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/selection_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/store/snap_settings_store.dart';
import 'package:mechx/ui/canvas/canvas_view.dart';
import 'package:mechx/ui/canvas/grid_overlay.dart';
import 'package:mechx/ui/canvas/viewport.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/network/network.dart';

import 'test_util.dart';

void main() {
  ProviderContainer containerOf(WidgetTester t) => ProviderScope.containerOf(
      t.element(find.byType(MechXApp)),
      listen: false);

  late String sheetId;

  /// The app on a seeded demo sheet calibrated at 0.01 m/px (1 px = 10 mm).
  Future<ProviderContainer> pumpApp(WidgetTester tester) async {
    setDesktopSurface(tester, size: const Size(1440, 900));
    await tester.pumpWidget(const ProviderScope(child: MechXApp()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final c = containerOf(tester);
    seedDemoSheets(c);
    await tester.pump(const Duration(milliseconds: 300));
    sheetId = c.read(sheetsControllerProvider).current!.id;
    c
        .read(projectControllerProvider.notifier)
        .setCalibration(sheetId, const ScaleCalibration(0.01));
    await tester.pump(const Duration(milliseconds: 300));
    return c;
  }

  Rect canvasRect(WidgetTester tester) =>
      tester.getRect(find.byType(CanvasView).first);

  Offset screenOf(WidgetTester tester, ProviderContainer c, Offset world) {
    final vt =
        c.read(sheetViewportProvider(sheetId)) ?? const ViewportTransform();
    return canvasRect(tester).topLeft + vt.worldToScreen(world);
  }

  Future<void> click(WidgetTester tester, Offset at) async {
    await tester.tapAt(at, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 120));
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pump(const Duration(milliseconds: 30));
  }

  Future<void> type(WidgetTester tester, List<LogicalKeyboardKey> keys) async {
    for (final k in keys) {
      await tester.sendKeyEvent(k);
    }
    await tester.pump(const Duration(milliseconds: 30));
  }

  List<String> grid(ProviderContainer c) => [
        for (final l in c.read(gridLinesProvider))
          '${l.family == GridFamily.column ? 'c' : 'r'}:${l.label}@'
              '${l.position.toStringAsFixed(1)}',
      ];

  bool gridOn(ProviderContainer c) => c.read(gridModeProvider);
  ServiceType service(ProviderContainer c) =>
      c.read(networkControllerProvider).service;

  testWidgets('key A arms the tool; two clicks place a line by the dominant '
      'direction of the stroke', (tester) async {
    final c = await pumpApp(tester);
    expect(find.byType(GridOverlay), findsOneWidget);
    await key(tester, LogicalKeyboardKey.keyA);
    expect(gridOn(c), isTrue);

    // A mostly-VERTICAL stroke from (400, 200): a COLUMN line at x = 400.
    await click(tester, screenOf(tester, c, const Offset(400, 200)));
    expect(c.read(gridToolProvider).pending, isNotNull);
    expect(grid(c), isEmpty, reason: 'the first click only pends');
    await click(tester, screenOf(tester, c, const Offset(430, 500)));
    expect(grid(c), ['c:A@400.0']);
    expect(c.read(gridToolProvider).pending, isNull);
    // The new line is selected.
    expect(c.read(selectedGridLineProvider)?.label, 'A');

    // A mostly-HORIZONTAL stroke from (700, 300): a ROW line at y = 300.
    await click(tester, screenOf(tester, c, const Offset(700, 300)));
    await click(tester, screenOf(tester, c, const Offset(900, 320)));
    expect(grid(c), ['c:A@400.0', 'r:1@300.0']);
    expect(c.read(selectedGridLineProvider)?.label, '1');
  });

  testWidgets('typed offsets chain a bay sequence and NEVER change the draw '
      'service (top row and numpad)', (tester) async {
    final c = await pumpApp(tester);
    final before = service(c);
    final h = c.read(historyProvider.notifier);
    await key(tester, LogicalKeyboardKey.keyA);
    await click(tester, screenOf(tester, c, const Offset(200, 200)));
    await click(tester, screenOf(tester, c, const Offset(200, 500)));
    expect(grid(c), ['c:A@200.0']);

    // 6000 Enter: 6000 mm at 0.01 m/px = 600 px -> 800.
    await type(tester, [
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
    ]);
    expect(c.read(gridToolProvider).typed, '6000');
    expect(service(c), before, reason: 'digits belong to the grid tool');
    await key(tester, LogicalKeyboardKey.enter);
    expect(grid(c), ['c:A@200.0', 'c:B@800.0']);
    expect(c.read(selectedGridLineProvider)?.label, 'B');
    expect(c.read(gridToolProvider).typed, isEmpty);

    // 7200 on the NUMPAD, continuing from B: 720 px -> 1520.
    await type(tester, [
      LogicalKeyboardKey.numpad7,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpad0,
      LogicalKeyboardKey.numpad0,
    ]);
    await key(tester, LogicalKeyboardKey.numpadEnter);
    expect(grid(c), ['c:A@200.0', 'c:B@800.0', 'c:C@1520.0']);
    expect(service(c), before);

    // '-' reverses; Backspace edits: -30|0|0 -> -300 px from C would land on
    // nothing... type 3000, erase one digit -> 300 mm = 30 px back -> 1490.
    await key(tester, LogicalKeyboardKey.minus);
    await type(tester, [
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
    ]);
    await key(tester, LogicalKeyboardKey.backspace);
    expect(c.read(gridToolProvider).typed, '300');
    expect(c.read(gridToolProvider).negative, isTrue);
    await key(tester, LogicalKeyboardKey.enter);
    expect(grid(c), ['c:A@200.0', 'c:B@800.0', 'c:D@1490.0', 'c:C@1520.0']);

    // Each line was exactly one undo step.
    for (var i = 0; i < 4; i++) {
      h.undo();
    }
    expect(grid(c), isEmpty);
    expect(h.canUndo, isTrue, reason: 'only the calibration is left');
  });

  testWidgets('an out-of-range offset is refused: no line, no undo entry, the '
      'reason is shown', (tester) async {
    final c = await pumpApp(tester);
    await key(tester, LogicalKeyboardKey.keyA);
    await click(tester, screenOf(tester, c, const Offset(200, 200)));
    await click(tester, screenOf(tester, c, const Offset(200, 500)));
    final rev = c.read(historyProvider);
    // 60000 mm = 6000 px -> 6200, far outside the 1684 px wide demo sheet.
    await type(tester, [
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
      LogicalKeyboardKey.digit0,
    ]);
    await key(tester, LogicalKeyboardKey.enter);
    expect(grid(c), ['c:A@200.0']);
    expect(c.read(historyProvider), rev);
    expect(c.read(gridToolProvider).message, 'Outside the sheet');
    // The typed digits stay for correction.
    expect(c.read(gridToolProvider).typed, '60000');
  });

  testWidgets('drag moves a line in one undo step; a drop onto another line '
      'is refused and the line stays', (tester) async {
    final c = await pumpApp(tester);
    final g = c.read(gridLinesProvider.notifier);
    g.add(sheetId: sheetId, family: GridFamily.column, position: 300);
    g.add(sheetId: sheetId, family: GridFamily.column, position: 900);
    await key(tester, LogicalKeyboardKey.keyA);
    final rev = c.read(historyProvider);

    Future<void> drag(Offset fromWorld, Offset toWorld) async {
      final gesture = await tester.startGesture(
          screenOf(tester, c, fromWorld),
          kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 20));
      final to = screenOf(tester, c, toWorld);
      final from = screenOf(tester, c, fromWorld);
      for (var i = 1; i <= 5; i++) {
        await gesture.moveTo(Offset.lerp(from, to, i / 5)!);
        await tester.pump(const Duration(milliseconds: 20));
      }
      await gesture.up();
      await tester.pump(const Duration(milliseconds: 120));
    }

    await drag(const Offset(300, 400), const Offset(500, 420));
    expect(grid(c), ['c:A@500.0', 'c:B@900.0']);
    expect(c.read(historyProvider), rev + 1, reason: 'one step on release');

    // Onto B: refused, A stays at 500, nothing recorded.
    await drag(const Offset(500, 400), const Offset(900, 400));
    expect(grid(c), ['c:A@500.0', 'c:B@900.0']);
    expect(c.read(historyProvider), rev + 1);
    expect(c.read(gridToolProvider).message, 'Too close to grid line B');
  });

  testWidgets('secondary click is the armed two-click delete; Delete removes '
      'the selected line', (tester) async {
    final c = await pumpApp(tester);
    final g = c.read(gridLinesProvider.notifier);
    g.add(sheetId: sheetId, family: GridFamily.column, position: 300);
    g.add(sheetId: sheetId, family: GridFamily.column, position: 900);
    await key(tester, LogicalKeyboardKey.keyA);

    Future<void> rightClick(Offset world) async {
      await tester.tapAt(screenOf(tester, c, world),
          kind: PointerDeviceKind.mouse, buttons: kSecondaryButton);
      await tester.pump(const Duration(milliseconds: 120));
    }

    await rightClick(const Offset(300, 400));
    expect(grid(c).length, 2, reason: 'the first right-click only arms');
    await rightClick(const Offset(300, 400));
    expect(grid(c), ['c:B@900.0']);

    // Select B with a click, then Delete.
    await click(tester, screenOf(tester, c, const Offset(900, 400)));
    expect(c.read(selectedGridLineProvider)?.label, 'B');
    await key(tester, LogicalKeyboardKey.delete);
    expect(grid(c), isEmpty);
  });

  testWidgets('Esc ladder: the pending point, then the typed offset, then '
      'the tool', (tester) async {
    final c = await pumpApp(tester);
    c
        .read(gridLinesProvider.notifier)
        .add(sheetId: sheetId, family: GridFamily.column, position: 300);
    await key(tester, LogicalKeyboardKey.keyA);
    await click(tester, screenOf(tester, c, const Offset(700, 300)));
    expect(c.read(gridToolProvider).pending, isNotNull);
    await key(tester, LogicalKeyboardKey.escape);
    expect(c.read(gridToolProvider).pending, isNull);
    expect(gridOn(c), isTrue);

    await click(tester, screenOf(tester, c, const Offset(300, 400)));
    await type(tester, [LogicalKeyboardKey.digit5]);
    expect(c.read(gridToolProvider).typed, '5');
    await key(tester, LogicalKeyboardKey.escape);
    expect(c.read(gridToolProvider).typed, isEmpty);
    expect(gridOn(c), isTrue);

    await key(tester, LogicalKeyboardKey.escape);
    expect(gridOn(c), isFalse);
    expect(c.read(gridToolProvider).selectedId, isNull,
        reason: 'leaving the tool drops its selection');
  });

  testWidgets('Backspace in the tool never deletes the drawn selection',
      (tester) async {
    final c = await pumpApp(tester);
    c.read(networkControllerProvider.notifier).loadNetwork(Network(nodes: [
          NetNode(id: 'a', sheetId: sheetId, x: 100, y: 100, floorIndex: 0),
          NetNode(id: 'b', sheetId: sheetId, x: 300, y: 100, floorIndex: 0),
        ], edges: const [
          NetEdge(
              id: 'e',
              fromId: 'a',
              toId: 'b',
              service: ServiceType.coldWater),
        ]));
    await tester.pump(const Duration(milliseconds: 100));
    c.read(selectionProvider.notifier).selectEdge('e');
    await key(tester, LogicalKeyboardKey.keyA);
    await key(tester, LogicalKeyboardKey.backspace);
    await key(tester, LogicalKeyboardKey.delete);
    expect(c.read(networkControllerProvider).network.edges.length, 1);
  });

  testWidgets('arming the grid tool clears every other mode, and every other '
      'mode clears it', (tester) async {
    final c = await pumpApp(tester);
    Future<void> expectClearsGrid(
        String what, Future<void> Function() arm) async {
      await key(tester, LogicalKeyboardKey.keyA);
      expect(gridOn(c), isTrue, reason: 'armed before $what');
      await arm();
      expect(gridOn(c), isFalse, reason: '$what clears the grid tool');
    }

    await expectClearsGrid('Measure (M)', () => key(tester, LogicalKeyboardKey.keyM));
    expect(c.read(measureModeProvider), isTrue);
    await expectClearsGrid('Tank (K)', () => key(tester, LogicalKeyboardKey.keyK));
    expect(c.read(tankModeProvider), isTrue);
    await expectClearsGrid('Room (B)', () => key(tester, LogicalKeyboardKey.keyB));
    expect(c.read(roomModeProvider), isTrue);
    await expectClearsGrid('Run (R)', () => key(tester, LogicalKeyboardKey.keyR));
    expect(c.read(networkControllerProvider).tool, DrawTool.drawRun);
    await key(tester, LogicalKeyboardKey.escape);
    await expectClearsGrid('Riser (E)', () => key(tester, LogicalKeyboardKey.keyE));
    await key(tester, LogicalKeyboardKey.escape);
    await expectClearsGrid('Select (V)', () => key(tester, LogicalKeyboardKey.keyV));
    await expectClearsGrid('Ref line', () async {
      clearCanvasModes(c.read, except: CanvasMode.refLine);
      c.read(refLineModeProvider.notifier).set(true);
      await tester.pump();
    });

    // The other way round: each mode is cleared when the grid tool arms.
    for (final (name, arm, isOn) in <(String, void Function(), bool Function())>[
      (
        'Measure',
        () => c.read(measureModeProvider.notifier).set(true),
        () => c.read(measureModeProvider),
      ),
      (
        'Tank',
        () => c.read(tankModeProvider.notifier).set(true),
        () => c.read(tankModeProvider),
      ),
      (
        'Room',
        () => c.read(roomModeProvider.notifier).set(true),
        () => c.read(roomModeProvider),
      ),
      (
        'Ref line',
        () => c.read(refLineModeProvider.notifier).set(true),
        () => c.read(refLineModeProvider),
      ),
    ]) {
      clearCanvasModes(c.read);
      arm();
      await tester.pump();
      expect(isOn(), isTrue);
      await key(tester, LogicalKeyboardKey.keyA);
      expect(gridOn(c), isTrue);
      expect(isOn(), isFalse, reason: 'the grid tool clears $name');
    }
    // ... and a draw tool drops to Select.
    await key(tester, LogicalKeyboardKey.escape);
    await key(tester, LogicalKeyboardKey.keyR);
    await key(tester, LogicalKeyboardKey.keyA);
    expect(c.read(networkControllerProvider).tool, DrawTool.select);
    expect(gridOn(c), isTrue);
  });

  testWidgets('on the Electrical layer the tool cannot be armed, and a layer '
      'switch disarms it; the grid still shows', (tester) async {
    final c = await pumpApp(tester);
    c
        .read(gridLinesProvider.notifier)
        .add(sheetId: sheetId, family: GridFamily.column, position: 300);
    await key(tester, LogicalKeyboardKey.keyA);
    expect(gridOn(c), isTrue);
    c
        .read(activeDisciplineProvider.notifier)
        .set(DisciplineLayer.electrical);
    await tester.pump(const Duration(milliseconds: 100));
    expect(gridOn(c), isFalse, reason: 'the layer switch disarms the tool');
    expect(find.byType(GridOverlay), findsOneWidget,
        reason: 'the grid shows on every Layout layer');

    await key(tester, LogicalKeyboardKey.keyA);
    expect(gridOn(c), isFalse);
    expect(armGridTool(c.read), isFalse);
    c.read(gridModeProvider.notifier).set(true);
    expect(gridOn(c), isFalse, reason: 'set(true) is ignored off-layer');
    // A click on the canvas places nothing.
    await click(tester, screenOf(tester, c, const Offset(700, 300)));
    expect(c.read(gridToolProvider).pending, isNull);
    expect(grid(c), ['c:A@300.0']);
  });

  testWidgets('a grid-free project builds no grid layer at all', (tester) async {
    final c = await pumpApp(tester);
    expect(gridOn(c), isFalse);
    // The overlay widget is mounted but renders nothing.
    expect(
        find.descendant(
            of: find.byType(GridOverlay), matching: find.byType(CustomPaint)),
        findsNothing);
  });
}
