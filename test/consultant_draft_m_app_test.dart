// Consultant-draft round M (2026-11-28), stage M-2 — the app ISSUES one riser
// schematic per drawn system (M-201 clean water .. M-205 HVAC) instead of one
// combined riser:
//  * the Daftar Gambar rows, the package files and the title blocks agree;
//  * an undrawn system has no row and no file (its number stays a gap);
//  * the combined `riser-sld.*` is no longer written, and a re-issue removes
//    a superseded system's files and an old combined riser;
//  * the combined riser survives only as an unnumbered, not-issued OVERVIEW;
//  * the current-view export of an undrawn system writes nothing and says so.
import 'dart:convert' show latin1;
import 'dart:io';

// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/app_state.dart';
import 'package:mechx/store/document_control_store.dart';
import 'package:mechx/store/models/sheet.dart';
import 'package:mechx/store/network_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/ui/inspector/project_panel.dart'
    show writeSubmittalPackageToDir;
import 'package:mechx/ui/schematic/schematic_export.dart';
import 'package:mechx/ui/shell/issued_sld_drawings.dart';
import 'package:mechx_engine/geometry/building.dart';
import 'package:mechx_engine/geometry/scale_calibration.dart';
import 'package:mechx_engine/network/network.dart';
import 'package:mechx_engine/report/drawing_strings.dart';
import 'package:mechx_engine/report/riser_tags.dart';
import 'package:mechx_engine/report/sld_sheet.dart';
import 'package:mechx_engine/units.dart';

import 'reference_drawing_loader.dart' show FakeSavePicker;

NetNode _n(String id, double x, int floor,
        {NodeRole role = NodeRole.main, NodeComponent? component}) =>
    NetNode(
        id: id,
        sheetId: floor == 0 ? 's1' : 's2',
        x: x,
        y: 100,
        floorIndex: floor,
        role: role,
        component: component);

NetEdge _e(String id, String from, String to, ServiceType s,
        {EdgeKind kind = EdgeKind.run}) =>
    NetEdge(id: id, fromId: from, toId: to, service: s, kind: kind);

/// Clean water (with a hot branch), a drainage stack and — when [ducts] — a
/// supply duct, on two floors.
Network _net({bool ducts = true}) => Network(nodes: [
      _n('c0', 100, 0),
      _n('c1', 100, 1),
      _n('k1', 220, 1, role: NodeRole.fixture),
      _n('h1', 260, 1, role: NodeRole.fixture),
      _n('d0', 400, 0),
      _n('d1', 400, 1),
      _n('wc', 500, 1, role: NodeRole.fixture),
      if (ducts) ...[
        _n('f', 600, 1),
        _n('g', 760, 1, role: NodeRole.fixture),
      ],
    ], edges: [
      _e('cr', 'c0', 'c1', ServiceType.coldWater, kind: EdgeKind.riser),
      _e('cb', 'c1', 'k1', ServiceType.coldWater),
      _e('hb', 'c1', 'h1', ServiceType.hotWater),
      _e('dr', 'd1', 'd0', ServiceType.drainage, kind: EdgeKind.riser),
      _e('db', 'wc', 'd1', ServiceType.drainage),
      if (ducts) _e('sa', 'f', 'g', ServiceType.duct),
    ]);

Future<(ProviderContainer, WidgetRef)> _harness(WidgetTester tester) async {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  late WidgetRef ref;
  await tester.pumpWidget(UncontrolledProviderScope(
    container: c,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Consumer(builder: (context, r, _) {
        ref = r;
        return const SizedBox.shrink();
      }),
    ),
  ));
  c.read(projectControllerProvider.notifier)
    ..setName('Tower')
    ..setFloors(const [Floor('Ground', Length(4)), Floor('Level 1', Length(4))]);
  c.read(sheetsControllerProvider.notifier).loadSheets(const [
    Sheet(id: 's1', name: 'Ground', sizePx: Size(1000, 800)),
    Sheet(id: 's2', name: 'Level 1', sizePx: Size(1000, 800)),
  ]);
  for (final id in ['s1', 's2']) {
    c
        .read(projectControllerProvider.notifier)
        .setCalibration(id, const ScaleCalibration(0.02));
  }
  c.read(documentControlProvider.notifier)
    ..setDocumentNumber('BRI')
    ..setIssueStatus('UNTUK TENDER')
    ..setDrawingLanguage(DrawingLanguage.english);
  c.read(networkControllerProvider.notifier).loadNetwork(_net());
  await tester.pump();
  return (c, ref);
}

List<String> _names(Directory d) => [
      for (final f in d.listSync().whereType<File>())
        f.uri.pathSegments.last,
    ]..sort();

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('round_m_'));
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  testWidgets('register rows = package files = title blocks', (tester) async {
    final (_, ref) = await _harness(tester);
    final headers = issuedMechanicalRiserHeaders(ref);
    expect([for (final h in headers) h.system],
        [RiserSystem.cleanWater, RiserSystem.wasteVent, RiserSystem.hvac]);
    expect([for (final h in headers) h.number],
        ['BRI-M-201', 'BRI-M-202', 'BRI-M-205']);
    expect([for (final h in headers) h.title], [
      'CLEAN & HOT WATER SCHEMATIC',
      'SOIL, WASTE & VENT SCHEMATIC',
      'HVAC AIR SCHEMATIC',
    ]);
    expect([for (final h in headers) h.fileSuffix],
        ['m201-CW-riser-sld', 'm202-DWV-riser-sld', 'm205-HVAC-riser-sld']);

    final ok =
        await tester.runAsync(() => writeSubmittalPackageToDir(ref, dir.path));
    expect(ok, isTrue);
    final files = _names(dir);
    // Exactly the headers' files: no undrawn system (M-203 rainwater, M-204
    // fire), no combined riser.
    expect(files.where((f) => f.contains('riser-sld')).toList(), [
      for (final h in headers)
        for (final ext in ['dxf', 'pdf']) 'Tower-${h.fileSuffix}.$ext',
    ]);
    expect(files, isNot(contains('Tower-riser-sld.pdf')));

    final cover = latin1
        .decode(File('${dir.path}/Tower-00-cover-sheets.pdf').readAsBytesSync());
    for (final h in headers) {
      final dxf = File('${dir.path}/Tower-${h.fileSuffix}.dxf')
          .readAsStringSync();
      // The title block: this drawing's own number and title, no other
      // riser's number.
      expect(dxf, contains(h.number), reason: h.fileSuffix);
      expect(dxf, contains(h.title), reason: h.fileSuffix);
      for (final o in headers.where((o) => o != h)) {
        expect(dxf, isNot(contains(o.number)), reason: h.fileSuffix);
      }
      // The Daftar Gambar row.
      expect(cover, contains(h.number), reason: 'register ${h.number}');
      expect(cover, contains(h.title),
          reason: 'register ${h.title}');
    }
    expect(cover, isNot(contains('BRI-M-203')));
    expect(cover, isNot(contains('BRI-M-204')));
    expect(cover, isNot(contains('MECHANICAL RISER')));
  });

  testWidgets('a re-issue removes a deleted system\'s files and an old '
      'combined riser', (tester) async {
    final (c, ref) = await _harness(tester);
    await tester.runAsync(() => writeSubmittalPackageToDir(ref, dir.path));
    expect(_names(dir), contains('Tower-m205-HVAC-riser-sld.pdf'));
    // A folder issued before round M also holds the combined riser.
    File('${dir.path}/Tower-riser-sld.pdf').writeAsStringSync('old');
    File('${dir.path}/Tower-riser-sld.dxf').writeAsStringSync('old');
    File('${dir.path}/Tower-notes.txt').writeAsStringSync('keep');

    // Every duct deleted: no M-205 any more.
    c.read(networkControllerProvider.notifier).loadNetwork(_net(ducts: false));
    await tester.pump();
    final removed = <String>[];
    await tester.runAsync(
        () => writeSubmittalPackageToDir(ref, dir.path, removedOut: removed));
    final files = _names(dir);
    expect(files.where((f) => f.contains('m205')), isEmpty);
    expect(files, isNot(contains('Tower-riser-sld.pdf')));
    expect(files, isNot(contains('Tower-riser-sld.dxf')));
    expect(files, contains('Tower-m201-CW-riser-sld.pdf'));
    expect(files, contains('Tower-m202-DWV-riser-sld.dxf'));
    expect(files, contains('Tower-notes.txt'));
    expect(removed.where((p) => p.contains('riser-sld')), hasLength(4));
  });

  testWidgets('no drawn system: no riser row, no riser file', (tester) async {
    final (c, ref) = await _harness(tester);
    c.read(networkControllerProvider.notifier).loadNetwork(const Network());
    await tester.pump();
    expect(issuedMechanicalRiserHeaders(ref), isEmpty);
    final ok =
        await tester.runAsync(() => writeSubmittalPackageToDir(ref, dir.path));
    expect(ok, isTrue);
    expect(_names(dir).where((f) => f.contains('riser')), isEmpty);
    final cover = latin1
        .decode(File('${dir.path}/Tower-00-cover-sheets.pdf').readAsBytesSync());
    expect(cover, isNot(contains('BRI-M-20')));
  });

  testWidgets('the overview is unnumbered, not issued and off the register',
      (tester) async {
    final (_, ref) = await _harness(tester);
    final o = issuedMechanicalRiserOverview(ref);
    expect(o.diagramTitle, 'MECHANICAL RISER - OVERVIEW');
    expect(o.chrome!.drawingNumber, isNull);
    expect(o.chrome!.issueStatus, 'OVERVIEW - NOT ISSUED');
    final dxf = o.toDxf();
    expect(dxf, contains('OVERVIEW - NOT ISSUED'));
    expect(dxf, isNot(contains('UNTUK TENDER')));
    expect(dxf, isNot(contains('BRI-M-2')));
    // Every system on the one sheet.
    final texts = [
      for (final p in o.pages)
        for (final x in p.prims)
          if (x is SldLabel) x.text,
    ];
    expect(texts.any((t) => t.contains('-CW-')), isTrue);
    expect(texts.any((t) => t.contains('-D-')), isTrue);
    // A system sheet keeps the project's own issue status.
    final cw = issuedMechanicalRiserOf(ref, RiserSystem.cleanWater);
    expect(cw.chrome!.issueStatus, 'UNTUK TENDER');
    expect(cw.chrome!.drawingNumber, 'BRI-M-201');
    final cwTexts = [
      for (final p in cw.pages)
        for (final x in p.prims)
          if (x is SldLabel) x.text,
    ];
    expect(cwTexts.any((t) => t.contains('-CW-')), isTrue);
    expect(cwTexts.any((t) => t.contains('-HW-')), isTrue);
    expect(cwTexts.any((t) => RegExp(r'^\d+-D-').hasMatch(t)), isFalse);
  });

  testWidgets('the current-view export of an undrawn system writes nothing',
      (tester) async {
    final (c, ref) = await _harness(tester);
    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    final path = '${dir.path}/out.pdf';
    FilePickerPlatform.instance = FakeSavePicker(path);

    // A sticky focus on a service whose system is not drawn (fire).
    await tester.runAsync(
        () => exportMechanicalRiserPdf(ref, ServiceType.fireSprinkler));
    await tester.pump();
    expect(File(path).existsSync(), isFalse);
    expect(c.read(loadErrorProvider), contains('riser single-line (PDF)'));
    expect(c.read(statusMessageProvider), isNull);
    c.read(loadErrorProvider.notifier).clear();

    // A drawn system: the hot-water focus exports the clean-water schematic.
    await tester
        .runAsync(() => exportMechanicalRiserPdf(ref, ServiceType.hotWater));
    await tester.pump();
    expect(c.read(loadErrorProvider), isNull);
    expect(
        File(path).readAsBytesSync(),
        equals(
            issuedMechanicalRiserOf(ref, RiserSystem.cleanWater).toPdf()));

    // The set export with nothing drawn: nothing to export, no file.
    c.read(networkControllerProvider.notifier).loadNetwork(const Network());
    await tester.pump();
    final setPath = '${dir.path}/set.pdf';
    FilePickerPlatform.instance = FakeSavePicker(setPath);
    await tester.runAsync(() => exportMechanicalRiserSetPdf(ref, null));
    await tester.pump();
    expect(c.read(loadErrorProvider), contains('riser drawing set'));
    expect(_names(dir).where((f) => f.startsWith('set')), isEmpty);
  });
}
