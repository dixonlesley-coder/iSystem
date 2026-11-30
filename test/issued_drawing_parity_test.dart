// Drawing backlog I-1 (2026-11-13) — a standalone drawing export is the
// submittal package's drawing: for every single-line-family drawing kind
// (mechanical riser schematics M-201..M-205, electrical SLD E-201, building single-line E-301,
// electrical riser E-401, power one-line E-501, panel schedules E-601) the
// standalone PDF and DXF are byte-identical to the package's files — so the
// page count, the per-page text, `SHEET i of n`, the LANJUT marks and the
// drawing number all agree — and a paginated drawing's DXF carries one frame
// per PDF page (it used to write ONE sheet).
//
// Backlog K-3 (2026-11-20) — the standalone PLAN exports (annotated plan
// PDF, Ctrl+P, and the plan DXF) issue the package's pages for that plan: the
// plan at the set's shared scale with its DETAIL bubbles, then every M-5nn
// detail sheet its bubbles point at, each byte-identical to the package's
// `plan-<i>-<name>[-detail[-k]]` file.
//
// Round P (2026-11-28) — the typical installation details (M-701 / E-701)
// join the single-line family: standalone PDF / DXF == package files.
import 'dart:convert' show latin1;
import 'dart:io';

// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/ui/electrical/electrical_export.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/ui/inspector/project_panel.dart'
    show
        exportAnnotatedPlanPdf,
        exportDrawingDxf,
        issuedPlanDetailPath,
        writeSubmittalPackageToDir;
import 'package:mechx/ui/schematic/schematic_export.dart'
    show
        exportMechanicalRiserDxf,
        exportMechanicalRiserPdf,
        exportMechanicalRiserSetDxf,
        exportMechanicalRiserSetPdf;
import 'package:mechx/ui/shell/issued_sld_drawings.dart'
    show issuedMechanicalRiserHeaders;
import 'package:mechx/ui/shell/typical_details_export.dart';
import 'package:mechx_engine/report/typical_details.dart'
    show TypicalDetailSheet;
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/drawing_strings.dart'
    show DrawingStrings, DwgText;
import 'package:mechx_engine/report/file_names.dart' show safeFileStem;

import 'reference_drawing_loader.dart';

/// The PDF's page count (`/Type /Page` objects, not `/Pages`).
int _pdfPages(List<int> bytes) =>
    RegExp(r'/Type\s*/Page(?![s\w])').allMatches(latin1.decode(bytes)).length;

/// The DXF's `SHEET i of n` frames: the distinct `i of n` stamps it carries.
Set<String> _dxfSheetStamps(String dxf) => {
      // Round N-4 — the counter in the set's language (`1 dari 3` on the
      // default bilingual set, `1 of 3` in English).
      for (final m in RegExp(r'^(\d+ (?:of|dari) \d+)\r?$', multiLine: true)
          .allMatches(dxf))
        m.group(1)!,
    };

void main() {
  for (final key in ['shophouse', 'house']) {
    testWidgets(
        'I-1: every standalone $key drawing equals the package drawing '
        '(PDF + DXF, same pages)', (tester) async {
      final spec = kRefDrawingSpecs.firstWhere((s) => s.key == key);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      await tester.runAsync(() => loadRefDrawingSpec(c, spec));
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
      await tester.pump();

      final tmp = Directory.systemTemp.createTempSync('i1_parity_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final pkg = Directory('${tmp.path}/pkg')..createSync();
      final solo = Directory('${tmp.path}/solo')..createSync();
      final ok = await tester
          .runAsync(() => writeSubmittalPackageToDir(ref, pkg.path));
      expect(ok, isTrue);
      final stem = safeFileStem(spec.projectName);

      final previous = FilePickerPlatform.instance;
      addTearDown(() => FilePickerPlatform.instance = previous);
      // Consultant-draft round M — one riser schematic per drawn system:
      // the current-view export of a service IS its system's package file.
      final risers = issuedMechanicalRiserHeaders(ref);
      expect(risers, isNotEmpty);
      for (final h in risers) {
        for (final ext in ['pdf', 'dxf']) {
          expect(File('${pkg.path}/$stem-${h.fileSuffix}.$ext').existsSync(),
              isTrue,
              reason: '${h.fileSuffix}.$ext');
        }
      }
      expect(File('${pkg.path}/$stem-riser-sld.pdf').existsSync(), isFalse);
      final kinds = <(String, Future<void> Function(WidgetRef))>[
        for (final h in risers) ...[
          (
            '${h.fileSuffix}.pdf',
            (r) => exportMechanicalRiserPdf(r, h.system.services.first)
          ),
          (
            '${h.fileSuffix}.dxf',
            (r) => exportMechanicalRiserDxf(r, h.system.services.first)
          ),
        ],
        ('electrical-sld.pdf', exportElectricalSldPdf),
        ('electrical-sld.dxf', exportElectricalSldDxf),
        ('electrical-overview-sld.pdf', exportElectricalOverviewPdf),
        ('electrical-overview-sld.dxf', exportElectricalOverviewDxf),
        ('electrical-riser.pdf', exportElectricalRiserPdf),
        ('electrical-riser.dxf', exportElectricalRiserDxf),
        ('electrical-power-one-line.pdf', exportPowerOneLinePdf),
        ('electrical-power-one-line.dxf', exportPowerOneLineDxf),
        ('panel-schedules.pdf', exportElectricalPanelSchedulesPdf),
        // Round P — the typical installation details M-701 / E-701.
        for (final t in TypicalDetailSheet.values) ...[
          ('${t.name}-typical.pdf', (r) => exportTypicalDetailsPdf(r, t)),
          ('${t.name}-typical.dxf', (r) => exportTypicalDetailsDxf(r, t)),
        ],
      ];
      // Every reference building draws pipe runs, so M-701 is issued.
      expect(File('${pkg.path}/$stem-mechanical-typical.pdf').existsSync(),
          isTrue);
      var multiPage = 0;
      for (final (suffix, export) in kinds) {
        final packaged = File('${pkg.path}/$stem-$suffix');
        if (!packaged.existsSync()) continue;
        final path = '${solo.path}/$stem-$suffix';
        FilePickerPlatform.instance = FakeSavePicker(path);
        await tester.runAsync(() => export(ref));
        final standalone = File(path);
        expect(standalone.existsSync(), isTrue, reason: suffix);
        final a = packaged.readAsBytesSync(), b = standalone.readAsBytesSync();
        expect(b, equals(a), reason: '$suffix: standalone != package');
        if (suffix.endsWith('.pdf')) {
          final n = _pdfPages(a);
          if (n > 1) multiPage++;
          final dxf = File(packaged.path.replaceFirst(RegExp(r'pdf$'), 'dxf'));
          if (n > 1 && dxf.existsSync()) {
            // One DXF frame per PDF page: stamps '1 of n' .. 'n of n'.
            expect(_dxfSheetStamps(dxf.readAsStringSync()),
                {
                  for (var i = 1; i <= n; i++)
                    const DrawingStrings()
                        .note(DwgText.tbSheetOf, {'i': '$i', 'n': '$n'}),
                },
                reason: '$suffix: DXF frames vs $n PDF pages');
          }
        }
      }
      if (key == 'shophouse') {
        // The shophouse riser, SLD and board schedules are paginated, so the
        // check above exercised multi-page drawings.
        expect(multiPage, greaterThanOrEqualTo(2));
      }
      // Consultant-draft round M — the riser SET export writes the package's
      // riser files, one per drawn system, beside the picked base name.
      final setDir = Directory('${tmp.path}/set')..createSync();
      for (final ext in ['pdf', 'dxf']) {
        FilePickerPlatform.instance = FakeSavePicker('${setDir.path}/$stem.$ext');
        await tester.runAsync(() => ext == 'pdf'
            ? exportMechanicalRiserSetPdf(ref, null)
            : exportMechanicalRiserSetDxf(ref, null));
        for (final h in risers) {
          final name = '$stem-${h.fileSuffix}.$ext';
          final got = File('${setDir.path}/$name');
          expect(got.existsSync(), isTrue, reason: 'set: $name');
          expect(got.readAsBytesSync(),
              equals(File('${pkg.path}/$name').readAsBytesSync()),
              reason: 'set $name != package');
        }
      }
      expect(
          setDir.listSync().length, risers.length * 2,
          reason: 'the set writes the system files only');
    });
  }

  testWidgets(
      'K-3: a standalone apartment plan export equals the package plan and '
      'the detail sheets it points at (PDF + DXF)', (tester) async {
    final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'apartment');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, spec));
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
    await tester.pump();

    final tmp = Directory.systemTemp.createTempSync('k3_parity_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final pkg = Directory('${tmp.path}/pkg')..createSync();
    final solo = Directory('${tmp.path}/solo')..createSync();
    final ok =
        await tester.runAsync(() => writeSubmittalPackageToDir(ref, pkg.path));
    expect(ok, isTrue);
    final stem = safeFileStem(spec.projectName);
    final sheets = c.read(sheetsControllerProvider).sheets;
    String planStem(int i) =>
        '$stem-plan-${i + 1}-${safeFileStem(sheets[i].name, fallback: 'sheet')}';
    // The detail files written beside [plan] (`-detail`, `-detail-2`, ...).
    List<File> detailsBeside(String plan) {
      final out = <File>[];
      while (true) {
        final f = File(issuedPlanDetailPath(plan, out.length));
        if (!f.existsSync()) return out;
        out.add(f);
      }
    }

    // The first plan that issues its own detail sheets in the package, and
    // the first later plan that issues none (a typical floor pointing at it).
    final dense = [
      for (var i = 0; i < sheets.length; i++)
        if (detailsBeside('${pkg.path}/${planStem(i)}.pdf').isNotEmpty) i,
    ].first;
    final typical = [
      for (var i = dense + 1; i < sheets.length; i++)
        if (detailsBeside('${pkg.path}/${planStem(i)}.pdf').isEmpty) i,
    ].firstOrNull;

    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    for (final i in [dense, ?typical]) {
      c.read(sheetsControllerProvider.notifier).selectSheetById(sheets[i].id);
      await tester.pump();
      for (final ext in ['pdf', 'dxf']) {
        final path = '${solo.path}/${planStem(i)}.$ext';
        FilePickerPlatform.instance = FakeSavePicker(path);
        await tester.runAsync(() =>
            ext == 'pdf' ? exportAnnotatedPlanPdf(ref) : exportDrawingDxf(ref));
        expect(File(path).readAsBytesSync(),
            equals(File('${pkg.path}/${planStem(i)}.$ext').readAsBytesSync()),
            reason: '${planStem(i)}.$ext: standalone != package');
        final got = detailsBeside(path);
        bool same(List<File> a, List<File> b) =>
            a.length == b.length &&
            [
              for (var g = 0; g < a.length; g++)
                listEquals(a[g].readAsBytesSync(), b[g].readAsBytesSync()),
            ].every((x) => x);
        if (i == dense) {
          // The plan's own detail sheets, byte for byte.
          expect(got, isNotEmpty);
          expect(
              same(got, detailsBeside('${pkg.path}/${planStem(i)}.$ext')),
              isTrue,
              reason: '${planStem(i)}.$ext: detail sheets != package');
        } else if (got.isNotEmpty) {
          // A typical floor issues none of its own: its bubbles point at an
          // earlier plan's sheets, and the standalone issues exactly those.
          expect(
              [
                for (var j = 0; j < i; j++)
                  same(got, detailsBeside('${pkg.path}/${planStem(j)}.$ext')),
              ].contains(true),
              isTrue,
              reason: '${planStem(i)}.$ext: not an issued detail set');
        }
      }
    }
  });

  testWidgets(
      'round O: with an architectural background the standalone shophouse '
      'plan exports equal the package plans, PDF and DXF both carrying it',
      (tester) async {
    final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'shophouse');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester
        .runAsync(() => loadRefDrawingSpec(c, spec, background: true));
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
    await tester.pump();

    final tmp = Directory.systemTemp.createTempSync('o_parity_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final pkg = Directory('${tmp.path}/pkg')..createSync();
    final solo = Directory('${tmp.path}/solo')..createSync();
    final ok =
        await tester.runAsync(() => writeSubmittalPackageToDir(ref, pkg.path));
    expect(ok, isTrue);
    final stem = safeFileStem(spec.projectName);
    final sheets = c.read(sheetsControllerProvider).sheets;
    String planStem(int i) =>
        '$stem-plan-${i + 1}-${safeFileStem(sheets[i].name, fallback: 'sheet')}';

    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    for (var i = 0; i < sheets.length; i++) {
      c.read(sheetsControllerProvider.notifier).selectSheetById(sheets[i].id);
      await tester.pump();
      for (final ext in ['pdf', 'dxf']) {
        final path = '${solo.path}/${planStem(i)}.$ext';
        FilePickerPlatform.instance = FakeSavePicker(path);
        await tester.runAsync(() =>
            ext == 'pdf' ? exportAnnotatedPlanPdf(ref) : exportDrawingDxf(ref));
        final bytes = File(path).readAsBytesSync();
        expect(bytes,
            equals(File('${pkg.path}/${planStem(i)}.$ext').readAsBytesSync()),
            reason: '${planStem(i)}.$ext: standalone != package');
        // The background, in both formats: the screened grey at the
        // 0.13 mm background pen in the PDF, G-ANNO-UNDR entities in the
        // DXF twin.
        expect(
            latin1.decode(bytes),
            contains(ext == 'pdf'
                ? '0.75 0.75 0.75 RG\n0.37 w\n'
                : '\n8\nG-ANNO-UNDR\n'),
            reason: '${planStem(i)}.$ext carries no background');
      }
    }
  });

  testWidgets(
      'round K: a GRIDDED house with rooms — the standalone plan exports '
      'equal the package plans, PDF and DXF both carrying the grid, the '
      'figures and the room names', (tester) async {
    final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'house');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, spec));
    final sheets = c.read(sheetsControllerProvider).sheets;
    final levels = c.read(projectControllerProvider).building.levelCount;
    for (final sh in sheets) {
      for (final (family, pos) in [
        (GridFamily.column, 200.0),
        (GridFamily.column, 900.0),
        (GridFamily.row, 150.0),
        (GridFamily.row, 800.0),
      ]) {
        expect(
            c
                .read(gridLinesProvider.notifier)
                .add(sheetId: sh.id, family: family, position: pos)
                .ok,
            isTrue);
      }
      c.read(roomAreasProvider.notifier).add(
          sheetId: sh.id,
          floorIndex: c.read(sheetsControllerProvider).floorFor(sh.id, levels),
          ax: 250,
          ay: 200,
          bx: 850,
          by: 750);
    }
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
    await tester.pump();

    final tmp = Directory.systemTemp.createTempSync('k_grid_parity_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final pkg = Directory('${tmp.path}/pkg')..createSync();
    final solo = Directory('${tmp.path}/solo')..createSync();
    final ok =
        await tester.runAsync(() => writeSubmittalPackageToDir(ref, pkg.path));
    expect(ok, isTrue);
    final stem = safeFileStem(spec.projectName);
    String planStem(int i) =>
        '$stem-plan-${i + 1}-${safeFileStem(sheets[i].name, fallback: 'sheet')}';

    final previous = FilePickerPlatform.instance;
    addTearDown(() => FilePickerPlatform.instance = previous);
    for (var i = 0; i < sheets.length; i++) {
      c.read(sheetsControllerProvider.notifier).selectSheetById(sheets[i].id);
      await tester.pump();
      for (final ext in ['pdf', 'dxf']) {
        final path = '${solo.path}/${planStem(i)}.$ext';
        FilePickerPlatform.instance = FakeSavePicker(path);
        await tester.runAsync(() =>
            ext == 'pdf' ? exportAnnotatedPlanPdf(ref) : exportDrawingDxf(ref));
        final bytes = File(path).readAsBytesSync();
        expect(bytes,
            equals(File('${pkg.path}/${planStem(i)}.$ext').readAsBytesSync()),
            reason: '${planStem(i)}.$ext: standalone != package');
        final text = latin1.decode(bytes);
        // The grid (chain line / its layer) and the room name, in both.
        expect(
            text,
            contains(
                ext == 'pdf' ? '[8 3 2 3] 0 d' : '\n8\nG-ANNO-GRID\n'),
            reason: '${planStem(i)}.$ext carries no grid');
        expect(
            text,
            contains(ext == 'pdf' ? '(RUANG ' : '\n8\nA-AREA-IDEN\n'),
            reason: '${planStem(i)}.$ext carries no room name');
      }
    }
  });
}
