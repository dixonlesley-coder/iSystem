// Round L, stage L-3 — the Straighten UX: preview state, the confirm bar
// (focus, Enter / Esc, Allow 45), the entry points, and the default
// two-click route (a right-angle L for pressurised / air runs).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/app.dart';
import 'package:mechx/data/autosave.dart';
import 'package:mechx/data/project_document.dart';
import 'package:mechx/store/app_state.dart';
import 'package:mechx/store/command_store.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/store/layer_store.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/route_geometry.dart';
import 'package:mechx/store/selection_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/store/straighten_store.dart';
import 'package:mechx/ui/shell/nav_rail.dart';
import 'package:mechx/ui/shell/shell_shortcuts.dart';
import 'package:mechx/ui/shell/straighten_bar.dart';
import 'package:mechx/ui/strings/app_strings.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/run_straighten.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/units.dart';

import 'test_util.dart';

Future<void> _loadFonts() async {
  Future<ByteData> bytes(String path) async =>
      ByteData.sublistView(await File(path).readAsBytes());
  final sans = FontLoader('Roboto')
    ..addFont(bytes('assets/fonts/Roboto-Regular.ttf'))
    ..addFont(bytes('assets/fonts/Roboto-Medium.ttf'));
  await sans.load();
}

ProviderContainer _c(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(MechXApp)),
    listen: false);

Future<ProviderContainer> _boot(WidgetTester tester) async {
  setDesktopSurface(tester);
  await tester.pumpWidget(const ProviderScope(child: MechXApp()));
  await tester.pump();
  final c = _c(tester);
  seedDemoSheets(c);
  c.read(shellSectionProvider.notifier).set(ShellSection.design);
  c.read(workspaceViewProvider.notifier).set(WorkspaceView.plan);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  return c;
}

/// One off-square cold-water run A(100,100) -> B(200,140) on [sheetId]; with
/// [crowded] runs already leave A to all four sides, so only a 45-degree
/// knee fits.
Network _net(String sheetId, {bool crowded = false}) {
  NetNode n(String id, double x, double y) =>
      NetNode(id: id, sheetId: sheetId, x: x, y: y, floorIndex: 0);
  NetEdge e(String id, String a, String b) =>
      NetEdge(id: id, fromId: a, toId: b, service: ServiceType.coldWater);
  return Network(nodes: [
    n('A', 100, 100),
    n('B', 200, 140),
    if (crowded) ...[
      n('E', 130, 100),
      n('W', 70, 100),
      n('N', 100, 70),
      n('S', 100, 130),
    ],
  ], edges: [
    e('ab', 'A', 'B'),
    if (crowded) ...[
      e('e', 'A', 'E'),
      e('w', 'A', 'W'),
      e('n', 'A', 'N'),
      e('s', 'A', 'S'),
    ],
  ]);
}

String _barText(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const ValueKey('straighten-bar-text')))
    .data!;

void main() {
  setUpAll(_loadFonts);

  group('summary + bar text (pure)', () {
    const s = MechXStringsData(AppLocale.en);
    const plan = StraightenPlan(
      runs: [
        StraightenedRun(
            edgeId: 'a',
            bendX: 0,
            bendY: 0,
            kind: StraightenRoute.horizontalFirst,
            is45: false,
            addedPixels: 30),
        StraightenedRun(
            edgeId: 'b',
            bendX: 0,
            bendY: 0,
            kind: StraightenRoute.diagonalFirst,
            is45: true,
            addedPixels: 20),
      ],
      skipped: {'c': StraightenSkip.noClearRoute},
      addedPixelsBySheet: {'s1': 30, 's2': 20},
      knee45Count: 1,
    );

    test('metres through each sheet\'s calibration: 30 px x 0.02 + 20 px x '
        '0.05 = 1.6 m', () {
      final sum = summarizeStraighten(
          plan,
          (id) => id == 's1'
              ? const ScaleCalibration(0.02)
              : const ScaleCalibration(0.05));
      expect(sum.runs, 2);
      expect(sum.addedMetres, closeTo(1.6, 1e-12));
      expect(sum.knees, 1);
      expect(sum.leftAsDrawn, 1);
      expect(straightenBarText(s, sum),
          'Straighten 2 runs · +1.6 m · +2 elbows (1 at 45 degrees) · '
          '1 left as drawn');
    });

    test('round L fix: a planned hot-water branch into a fixture is stated '
        '(its bend lengthens the recirculated pipework)', () {
      // Run a: hot water, tee T -> shower S (a branch into a fixture).
      // Run b: hot water, main to main (no fixture end) - not counted.
      const net = Network(nodes: [
        NetNode(id: 'T', sheetId: 's1', x: 0, y: 0, floorIndex: 0),
        NetNode(
            id: 'S',
            sheetId: 's1',
            x: 10,
            y: 20,
            floorIndex: 0,
            role: NodeRole.fixture),
        NetNode(id: 'U', sheetId: 's2', x: 30, y: 50, floorIndex: 0),
      ], edges: [
        NetEdge(id: 'a', fromId: 'T', toId: 'S', service: ServiceType.hotWater),
        NetEdge(id: 'b', fromId: 'T', toId: 'U', service: ServiceType.hotWater),
      ]);
      final sum = summarizeStraighten(plan, (_) => const ScaleCalibration(0.02),
          network: net);
      expect(sum.hotBranches, 1);
      // 50 px x 0.02 = 1.0 m.
      expect(straightenBarText(s, sum),
          'Straighten 2 runs · +1.0 m · +2 elbows (1 at 45 degrees) · '
          '1 left as drawn · 1 hot-water branch(es): recirculated length '
          'grows');
      // Without the network (or with no such branch) the bar is unchanged.
      expect(summarizeStraighten(plan, (_) => const ScaleCalibration(0.02))
          .hotBranches, 0);
    });

    test('an uncalibrated sheet prints "uncalibrated", never a metre figure',
        () {
      final sum = summarizeStraighten(plan,
          (id) => id == 's1' ? const ScaleCalibration(0.02) : null);
      expect(sum.addedMetres, isNull);
      expect(straightenBarText(s, sum),
          'Straighten 2 runs · uncalibrated · +2 elbows (1 at 45 degrees) · '
          '1 left as drawn');
    });

    test('one run, nothing left: the singular wording, no trailing part', () {
      expect(
          straightenBarText(
              s,
              const StraightenSummary(
                  runs: 1, addedMetres: 0.646, knees: 0, leftAsDrawn: 0)),
          'Straighten 1 run · +0.6 m · +1 elbow (0 at 45 degrees)');
    });
  });

  testWidgets('no preview at rest: no bar, no overlay paint', (tester) async {
    final c = await _boot(tester);
    expect(c.read(straightenPreviewProvider), isNull);
    expect(find.byKey(const ValueKey('straighten-bar')), findsNothing);
    expect(find.byKey(const ValueKey('straighten-preview')), findsNothing);
  });

  testWidgets('open: the bar states the plan, holds focus; Enter applies in '
      'one undo step, selects the result and confirms', (tester) async {
    final c = await _boot(tester);
    final sheet = c.read(sheetsControllerProvider).current!.id;
    c.read(networkControllerProvider.notifier).loadNetwork(_net(sheet));
    // 0.02 m per pixel: the L adds 100 + 40 - 107.7033 = 32.2967 px = 0.65 m.
    c
        .read(projectControllerProvider.notifier)
        .setCalibration(sheet, const ScaleCalibration(0.02));
    await tester.pump();
    final before = c.read(networkControllerProvider).network;

    expect(
        c
            .read(straightenPreviewProvider.notifier)
            .start(StraightenScope.selectionOrSheet),
        isTrue);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('straighten-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('straighten-preview')), findsOneWidget);
    expect(_barText(tester),
        'Straighten 1 run · +0.6 m · +1 elbow (0 at 45 degrees)');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'straighten-bar');
    // Nothing is changed by the preview itself.
    expect(identical(c.read(networkControllerProvider).network, before),
        isTrue);
    // A bare tool key behind the bar does not reach the canvas.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await tester.pump();
    expect(c.read(networkControllerProvider).tool, DrawTool.select);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(c.read(straightenPreviewProvider), isNull);
    expect(find.byKey(const ValueKey('straighten-bar')), findsNothing);
    final net = c.read(networkControllerProvider).network;
    expect(net.nodes, hasLength(3));
    expect(net.edges, hasLength(2));
    expect(offSquareRunIds(net), isEmpty);
    expect(c.read(selectionProvider).edgeIds, {for (final e in net.edges) e.id});
    expect(c.read(statusMessageProvider),
        'Straightened 1 run · Ctrl+Z to undo');
    c.read(networkControllerProvider.notifier).undo();
    expect(identical(c.read(networkControllerProvider).network, before),
        isTrue);
    c.read(statusMessageProvider.notifier).clear();
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('Esc cancels: nothing changes, nothing is recorded',
      (tester) async {
    final c = await _boot(tester);
    final sheet = c.read(sheetsControllerProvider).current!.id;
    c.read(networkControllerProvider.notifier).loadNetwork(_net(sheet));
    await tester.pump();
    final before = c.read(networkControllerProvider).network;
    c
        .read(straightenPreviewProvider.notifier)
        .start(StraightenScope.selectionOrSheet);
    await tester.pump();
    await tester.pump();
    // Uncalibrated sheet: no metre figure.
    expect(_barText(tester),
        'Straighten 1 run · uncalibrated · +1 elbow (0 at 45 degrees)');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(c.read(straightenPreviewProvider), isNull);
    expect(identical(c.read(networkControllerProvider).network, before),
        isTrue);
    expect(c.read(networkControllerProvider.notifier).canUndo, isFalse);
  });

  testWidgets('round L fix: a click on the canvas does not take the keys '
      'from the bar - Esc still cancels the preview', (tester) async {
    final c = await _boot(tester);
    final sheet = c.read(sheetsControllerProvider).current!.id;
    c.read(networkControllerProvider.notifier).loadNetwork(_net(sheet));
    await tester.pump();
    c
        .read(straightenPreviewProvider.notifier)
        .start(StraightenScope.selectionOrSheet);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('straighten-bar')), findsOneWidget);
    // Focus is taken away, as a click on the canvas behind the preview does.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump(); // the bar claims it back on the next frame
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'straighten-bar');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(c.read(straightenPreviewProvider), isNull);
  });

  test('round L fix: loading a document closes an open preview (its edge '
      'ids belong to the previous project)', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(networkControllerProvider.notifier).loadNetwork(_net('s1'));
    c.read(straightenPreviewProvider.notifier).start(StraightenScope.all);
    expect(c.read(straightenPreviewProvider), isNotNull);
    applyDocument(
        c.read,
        const ProjectDocument(
          projectName: 'B',
          floors: [Floor('G', Length(3.0))],
          calibrations: {},
          sheets: [],
          network: Network(nodes: [], edges: []),
        ));
    expect(c.read(straightenPreviewProvider), isNull);
  });

  testWidgets('Allow 45: a crowded junction needs a knee; without it the run '
      'is left as drawn and Apply is disabled', (tester) async {
    final c = await _boot(tester);
    final sheet = c.read(sheetsControllerProvider).current!.id;
    c
        .read(networkControllerProvider.notifier)
        .loadNetwork(_net(sheet, crowded: true));
    await tester.pump();
    c
        .read(straightenPreviewProvider.notifier)
        .start(StraightenScope.selectionOrSheet);
    await tester.pump();
    await tester.pump();
    expect(_barText(tester),
        'Straighten 1 run · uncalibrated · +1 elbow (1 at 45 degrees)');
    await tester.tap(find.byKey(const ValueKey('straighten-allow45')));
    await tester.pump();
    expect(c.read(straightenPreviewProvider)!.allow45, isFalse);
    expect(_barText(tester),
        'Straighten 0 runs · +0.0 m · +0 elbows (0 at 45 degrees) · '
        '1 left as drawn');
    final before = c.read(networkControllerProvider).network;
    await tester.tap(find.byKey(const ValueKey('straighten-apply')));
    await tester.pump();
    expect(identical(c.read(networkControllerProvider).network, before),
        isTrue);
    await tester.tap(find.byKey(const ValueKey('straighten-cancel')));
    await tester.pump();
    expect(c.read(straightenPreviewProvider), isNull);
  });

  testWidgets('the scope: selected runs first, else the current sheet; "all" '
      'takes every sheet', (tester) async {
    final c = await _boot(tester);
    final sheets = c.read(sheetsControllerProvider).sheets;
    final s1 = c.read(sheetsControllerProvider).current!.id;
    final s2 = sheets.firstWhere((s) => s.id != s1).id;
    NetNode n(String id, String sheet, double x, double y) =>
        NetNode(id: id, sheetId: sheet, x: x, y: y, floorIndex: 0);
    c.read(networkControllerProvider.notifier).loadNetwork(Network(nodes: [
          n('A', s1, 100, 100),
          n('B', s1, 200, 140),
          n('C', s1, 300, 300),
          n('D', s1, 400, 350),
          n('P', s2, 100, 100),
          n('Q', s2, 200, 140),
        ], edges: const [
          NetEdge(
              id: 'ab', fromId: 'A', toId: 'B', service: ServiceType.coldWater),
          NetEdge(
              id: 'cd', fromId: 'C', toId: 'D', service: ServiceType.coldWater),
          NetEdge(
              id: 'pq', fromId: 'P', toId: 'Q', service: ServiceType.coldWater),
        ]));
    await tester.pump();
    final ctl = c.read(straightenPreviewProvider.notifier);
    ctl.start(StraightenScope.selectionOrSheet);
    expect(c.read(straightenPreviewProvider)!.edgeIds, {'ab', 'cd'});
    ctl.cancel();
    c.read(selectionProvider.notifier).selectEdge('cd');
    ctl.start(StraightenScope.selectionOrSheet);
    expect(c.read(straightenPreviewProvider)!.edgeIds, {'cd'});
    ctl.cancel();
    ctl.start(StraightenScope.all);
    expect(c.read(straightenPreviewProvider)!.edgeIds, {'ab', 'cd', 'pq'});
    ctl.cancel();
    await tester.pump();
  });

  testWidgets('nothing to straighten: the preview stays closed and the '
      'status bar says so; a locked service is reported as left as drawn',
      (tester) async {
    final c = await _boot(tester);
    final sheet = c.read(sheetsControllerProvider).current!.id;
    c.read(networkControllerProvider.notifier).loadNetwork(Network(nodes: [
          NetNode(id: 'A', sheetId: sheet, x: 100, y: 100, floorIndex: 0),
          NetNode(id: 'B', sheetId: sheet, x: 200, y: 100, floorIndex: 0),
        ], edges: const [
          NetEdge(
              id: 'ab', fromId: 'A', toId: 'B', service: ServiceType.coldWater),
        ]));
    await tester.pump();
    final ctl = c.read(straightenPreviewProvider.notifier);
    expect(ctl.start(StraightenScope.all), isFalse);
    expect(c.read(straightenPreviewProvider), isNull);
    expect(c.read(statusMessageProvider), 'Nothing to straighten');

    c.read(networkControllerProvider.notifier).loadNetwork(_net(sheet));
    c.read(hiddenServicesProvider.notifier).toggle(ServiceType.coldWater);
    await tester.pump();
    expect(c.read(inertServicesProvider), contains(ServiceType.coldWater));
    expect(ctl.start(StraightenScope.all), isFalse);
    expect(c.read(statusMessageProvider),
        'Nothing to straighten · 1 left as drawn');
    c.read(statusMessageProvider.notifier).clear();
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('opening the preview cancels a pending run; leaving the Layout '
      'view closes it', (tester) async {
    final c = await _boot(tester);
    final sheet = c.read(sheetsControllerProvider).current!.id;
    final net = c.read(networkControllerProvider.notifier);
    net.loadNetwork(_net(sheet));
    net.setTool(DrawTool.drawRun);
    net.placeRunPoint(sheet, 0, const Offset(500, 500));
    expect(c.read(networkControllerProvider).pendingPoint, isNotNull);
    c.read(straightenPreviewProvider.notifier).start(StraightenScope.all);
    expect(c.read(networkControllerProvider).pendingPoint, isNull);
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('straighten-bar')), findsOneWidget);
    c.read(workspaceViewProvider.notifier).set(WorkspaceView.schematic);
    await tester.pump();
    await tester.pump();
    expect(c.read(straightenPreviewProvider), isNull);
  });

  testWidgets('the command palette opens the preview', (tester) async {
    final c = await _boot(tester);
    final sheet = c.read(sheetsControllerProvider).current!.id;
    c.read(networkControllerProvider.notifier).loadNetwork(_net(sheet));
    await tester.pump();
    c.read(commandPaletteOpenProvider.notifier).open();
    await tester.pump();
    await tester.enterText(find.byType(EditableText).last, 'Straighten all');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump();
    expect(c.read(straightenPreviewProvider)!.edgeIds, {'ab'});
    expect(find.byKey(const ValueKey('straighten-bar')), findsOneWidget);
    c.read(straightenPreviewProvider.notifier).cancel();
    await tester.pump();
  });

  test('the F1 sheet lists the preview keys', () {
    final group = kCanvasShortcutGroups
        .firstWhere((g) => g.title == 'Straighten preview (Layout)');
    expect([for (final d in group.shortcuts) d.keys], ['Enter', 'Esc']);
  });

  group('the default two-click route', () {
    test('ortho is on by default', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(orthoProvider), isTrue);
    });

    test('preferChamfer false never picks the diagonal Z: a pressurised / '
        'air run defaults to a right-angle L', () {
      // Both offsets (200) exceed the 40 px threshold.
      expect(
          autoRouteKind(const Offset(0, 0), const Offset(200, 200),
              threshold: 40, preferChamfer: false),
          OrthoRouteKind.horizontalFirst);
      expect(
          autoRouteKind(const Offset(0, 0), const Offset(200, 200),
              threshold: 40, preferChamfer: false, legFirstHorizontal: false),
          OrthoRouteKind.verticalFirst);
      // The default (a gravity run) keeps the chamfer.
      expect(
          autoRouteKind(const Offset(0, 0), const Offset(200, 200),
              threshold: 40),
          OrthoRouteKind.diagonalZ);
    });
  });
}
