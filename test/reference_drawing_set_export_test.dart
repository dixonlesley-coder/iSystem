// Reference buildings — DRAWING-SET EXPORT generator (gated: REF_EXPORT=1).
//
// Loads each of the five reference buildings (house, shophouse, office,
// apartment, tower — fixtures in `packages/mechx_engine/test/reference/`)
// through the SAME store intents the `reference_*_app_test.dart` suites use,
// sets the project identity the way a user would (project name, Document
// control drawn / checked / approved + revision), then writes the issued set
// through the app's own export entry points:
//   * `writeSubmittalPackageToDir` — the ONE-folder submittal package the
//     Export sheet's primary row writes (cover + Daftar Gambar, every plan
//     PDF + DXF, riser SLD, electrical SLD / overview / riser / one-line,
//     reports, schedules, BOM);
//   * `exportElectricalPanelSchedulesPdf` — the panel-schedule set (not part
//     of the package), driven through a fake save dialog.
// Nothing is asserted beyond "the files were written"; the review is done on
// the rasterised PNGs (`tool/ref_drawings_precheck.py`).
//
// Run (from the repo root):
//   REF_EXPORT=1 REF_EXPORT_DIR=/abs/out flutter test \
//       test/reference_drawing_set_export_test.dart
// Output: $REF_EXPORT_DIR/<building>/ (default build/ref_drawings).
//
// Consultant-draft round O — every building is issued over its generated
// architectural background (`REF_EXPORT_BACKGROUND=0` exports the bare
// baseline the round's acceptance gate compares against) and a
// `BACKGROUND.json` manifest is written beside the set for the pre-check
// class BG2.
import 'dart:convert' show JsonEncoder, latin1;
import 'dart:io';

// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/app_state.dart';
import 'package:mechx/store/design_issues_store.dart'
    show exportHasZeroLengthEdgesProvider;
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/ui/electrical/electrical_export.dart'
    show exportElectricalPanelSchedulesPdf;
import 'package:mechx/ui/inspector/project_panel.dart'
    show writeSubmittalPackageToDir;
import 'package:mechx_engine/report/file_names.dart' show safeFileStem;

import '../packages/mechx_engine/test/reference/arch_background.dart'
    show ArchRect;
import 'reference_drawing_loader.dart';

final bool _enabled = Platform.environment['REF_EXPORT'] == '1';
final String _outRoot =
    Platform.environment['REF_EXPORT_DIR'] ?? 'build/ref_drawings';
final bool _background = Platform.environment['REF_EXPORT_BACKGROUND'] != '0';

const String _greyPen = '0.75 0.75 0.75 RG\n0.37 w\n';
const String _underlayLayer = '\n8\nG-ANNO-UNDR\n';

void main() {
  for (final spec in kRefDrawingSpecs) {
    testWidgets('export the ${spec.key} drawing set', (tester) async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      // Consultant-draft presentation round — the office is the showcase
      // (owner / consultant / address / status + revisions); round O —
      // every building carries its architectural background.
      await tester.runAsync(() => loadRefDrawingSpec(c, spec,
          showcase: spec.key == 'office', background: _background));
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

      final dir = Directory('$_outRoot/${spec.key}');
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      dir.createSync(recursive: true);

      // Drawing-review D7 — the package path applies the SAME zero-length
      // guard [runExportGuarded] applies to every other export (the folder
      // picker in front of it cannot run headless).
      expect(c.read(exportHasZeroLengthEdgesProvider), isFalse,
          reason: 'zero-length guard would refuse the submittal package');
      final ok = await tester
          .runAsync(() => writeSubmittalPackageToDir(ref, dir.path));
      expect(ok, isTrue);

      final previous = FilePickerPlatform.instance;
      final stem = safeFileStem(spec.projectName);
      FilePickerPlatform.instance =
          FakeSavePicker('${dir.path}/$stem-panel-schedules.pdf');
      addTearDown(() => FilePickerPlatform.instance = previous);
      if (c.read(electricalResultProvider).order.isNotEmpty) {
        await tester.runAsync(() => exportElectricalPanelSchedulesPdf(ref));
      }
      final err = c.read(loadErrorProvider);
      if (err != null) {
        File('${dir.path}/EXPORT-ERRORS.txt').writeAsStringSync('$err\n');
      }
      final files = dir.listSync().whereType<File>().toList();
      expect(files, isNotEmpty);
      if (!_background) return;
      // Consultant-draft rounds D / O — every plan (mechanical and
      // electrical layout) prints the architectural background in BOTH
      // formats: the 0.75-grey 0.37 pt strokes in the PDF, G-ANNO-UNDR
      // entities in the DXF twin.
      bool pdfHas(File f) => latin1.decode(f.readAsBytesSync()).contains(_greyPen);
      bool dxfHas(File f) => f.readAsStringSync().contains(_underlayLayer);
      File twin(File pdf) =>
          File(pdf.path.replaceFirst(RegExp(r'\.pdf$'), '.dxf'));
      final plans = files.where((f) =>
          RegExp(r'-plan-\d+-[^/]*\.pdf$').hasMatch(f.path) &&
          !f.path.contains('-detail'));
      expect(plans, isNotEmpty);
      for (final pdf in plans) {
        expect(pdfHas(pdf), isTrue, reason: pdf.path);
        expect(dxfHas(twin(pdf)), isTrue, reason: twin(pdf).path);
      }
      // Round H — an M-5nn detail sheet carries the background clipped to
      // each window, in both formats or (a window that holds no background
      // stroke) in neither; a building with detail sheets shows it on at
      // least one.
      final details = files
          .where((f) => RegExp(r'-detail(-\d+)?\.pdf$').hasMatch(f.path))
          .toList();
      var dressed = 0;
      for (final pdf in details) {
        expect(pdfHas(pdf), dxfHas(twin(pdf)), reason: pdf.path);
        if (pdfHas(pdf)) dressed++;
      }
      if (details.isNotEmpty) expect(dressed, greaterThan(0));

      // The manifest the pre-check class BG2 reads.
      final set = referenceArchPlans(spec);
      final texts = referenceBackgroundTexts(spec);
      final sheets = spec.build().sheets;
      List<double> rect(ArchRect r) => [r.x0, r.y0, r.x1, r.y1];
      File('${dir.path}/BACKGROUND.json')
          .writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
        'building': spec.key,
        'project': spec.projectName,
        'metersPerPixel': set.building.metersPerPixel,
        'outline': rect(set.building.outline),
        'gridX': set.building.grid.xs,
        'gridY': set.building.grid.ys,
        'skippedColumns': set.building.skippedColumns,
        'sheets': [
          for (final (i, s) in sheets.indexed)
            {
              'index': i + 1,
              'sheetId': s.id,
              'name': s.name,
              'file': referenceBackgroundFileName(texts[s.id]!),
              'entities': set.bySheet[s.id]!.entityCount,
              'bytes': texts[s.id]!.length,
              'view': rect(set.bySheet[s.id]!.view),
              'wholeBuilding': set.bySheet[s.id]!.wholeBuilding,
              'labelCapM': set.bySheet[s.id]!.labelCapM,
              'labels': [for (final l in set.bySheet[s.id]!.labels) l.text],
              'rooms': [
                for (final r in set.bySheet[s.id]!.rooms)
                  {'kind': r.kind, 'name': r.name, 'rect': rect(r.rect)},
              ],
              'wallGaps': set.bySheet[s.id]!.wallGaps.length,
              'outdoor': [
                for (final o in set.bySheet[s.id]!.outdoor)
                  {'x': o.x, 'y': o.y, 'state': o.state.name},
              ],
            },
        ],
      }));
    }, skip: !_enabled);
  }
}
