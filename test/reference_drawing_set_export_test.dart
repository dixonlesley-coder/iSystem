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
//
// Round O fix — the set is exported TWICE. The first export (into
// `<building>.pass1`, deleted afterwards) is measured: each plan and
// electrical-layout DXF states its plotted scale and where every tag, key
// circle, symbol, run and detail window prints, in sheet pixels
// (`measureBackgroundHints`). The second export regenerates the background
// with those measurements, so every room name prints whole, clear of
// everything issued over it, at the 2.5 mm annotation height — or is left
// out. The measurements move names only, never a wall or the part-plan
// window, so the two exports place every tag identically.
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
import 'package:mechx/store/document_control_store.dart'
    show documentControlProvider;
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/ui/electrical/electrical_export.dart'
    show exportElectricalPanelSchedulesPdf;
import 'package:mechx/ui/inspector/project_panel.dart'
    show writeSubmittalPackageToDir;
import 'package:mechx_engine/geometry/structural_grid.dart' show GridFamily;
import 'package:mechx_engine/report/file_names.dart' show safeFileStem;

import 'dart:math' as math;

import '../packages/mechx_engine/test/reference/arch_background.dart'
    show ArchRect, ArchSegment, ArchSheetHint;
import '../packages/mechx_engine/test/reference/arch_lettering.dart'
    show archLabelStrokes, archTextWidth;
import '../packages/mechx_engine/test/reference/reference_building.dart'
    show ReferenceSheet;
import 'drawing_tokens.dart';
import 'reference_drawing_loader.dart';

final bool _enabled = Platform.environment['REF_EXPORT'] == '1';
final String _outRoot =
    Platform.environment['REF_EXPORT_DIR'] ?? 'build/ref_drawings';
final bool _background = Platform.environment['REF_EXPORT_BACKGROUND'] != '0';
final bool _grids = Platform.environment['REF_EXPORT_GRID'] != '0';

const String _greyPen = '0.75 0.75 0.75 RG\n0.37 w\n';
const String _underlayLayer = '\n8\nG-ANNO-UNDR\n';

/// The ENTITIES of a DXF text as group maps (first value of each code).
List<Map<String, String>> _entities(String dxf) {
  final lines = dxf.split('\n');
  final start = lines.indexOf('ENTITIES');
  final out = <Map<String, String>>[];
  Map<String, String>? cur;
  for (var i = start + 1; i + 1 < lines.length; i += 2) {
    final code = lines[i].trim(), value = lines[i + 1].trimRight();
    if (code == '0') {
      cur = {'0': value};
      out.add(cur);
    } else {
      cur?.putIfAbsent(code, () => value);
    }
  }
  return out;
}

/// What the issued sheets of [sheets] print, measured on the DXFs of a
/// first export in [dir] (world millimetres: X = x px x mm/px, Y = -y px x
/// mm/px): the coarsest plotted scale of the mechanical plan and the
/// electrical layout, every TEXT as its box, every CIRCLE as its box, every
/// LINE as a stroke, and every dashed DETAIL boundary as a window. The
/// background's own entities (`G-ANNO-UNDR`) are not obstacles.
Map<String, ArchSheetHint> measureBackgroundHints(
    Directory dir, List<ReferenceSheet> sheets, double metersPerPixel) {
  final mm = metersPerPixel * 1000;
  final files = dir.listSync().whereType<File>().toList();
  final out = <String, ArchSheetHint>{};
  for (final (i, sheet) in sheets.indexed) {
    int? scale;
    final boxes = <ArchRect>[];
    final segments = <ArchSegment>[];
    final windows = <ArchRect>[];
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      if (!name.endsWith('.dxf') || name.contains('-detail')) continue;
      if (!RegExp('-plan-${i + 1}-').hasMatch(name)) continue;
      final dashed = <ArchSegment>[];
      // The extent the electrical layout draws the background over (a part
      // plan cuts it at a window): a name is inside or outside, never
      // across, so the extent's edges are strokes too.
      var bx0 = double.infinity, by0 = double.infinity;
      var bx1 = -double.infinity, by1 = -double.infinity;
      for (final e in _entities(f.readAsStringSync())) {
        double v(String code) => double.parse(e[code]!);
        if (e['8'] == 'G-ANNO-UNDR') {
          if (e['0'] == 'LINE' && name.contains('-elec-plan-')) {
            for (final (cx, cy) in [('10', '20'), ('11', '21')]) {
              bx0 = math.min(bx0, v(cx) / mm);
              bx1 = math.max(bx1, v(cx) / mm);
              by0 = math.min(by0, -v(cy) / mm);
              by1 = math.max(by1, -v(cy) / mm);
            }
          }
          continue;
        }
        switch (e['0']) {
          case 'LINE':
            final seg = (
              x1: v('10') / mm,
              y1: -v('20') / mm,
              x2: v('11') / mm,
              y2: -v('21') / mm,
            );
            segments.add(seg);
            if (e['6'] == 'DASHED' && e['8'] == 'G-ANNO-TEXT') dashed.add(seg);
          case 'CIRCLE':
            final cx = v('10') / mm, cy = -v('20') / mm, r = v('40') / mm;
            boxes.add((x0: cx - r, y0: cy - r, x1: cx + r, y1: cy + r));
          case 'TEXT':
            final text = (e['1'] ?? '')
                .replaceAll(RegExp(r'%%\d{3}|%%[a-zA-Z]'), 'x');
            final m = RegExp(r'^1 : (\d+) @').firstMatch(text);
            if (m != null) {
              scale = math.max(scale ?? 0, int.parse(m.group(1)!));
            }
            if (text.trim().isEmpty) continue;
            // The TEXT height is the font size; Helvetica runs about 0.56
            // em per character and no wider than 0.72 em (capitals), so
            // 0.72 em x the length bounds the string. Its box, rotated by
            // group 50, as the axis-aligned box of the four corners.
            final h = v('40') / mm;
            final w = 0.72 * h * text.length;
            final a = (double.tryParse(e['50'] ?? '') ?? 0) * math.pi / 180;
            final ca = math.cos(a), sa = math.sin(a);
            final x = v('10') / mm, y = -v('20') / mm;
            var x0 = double.infinity, y0 = double.infinity;
            var x1 = -double.infinity, y1 = -double.infinity;
            for (final (u, t) in [
              (0.0, -0.25 * h),
              (w, -0.25 * h),
              (w, 0.85 * h),
              (0.0, 0.85 * h),
            ]) {
              // DXF y is up, the sheet's is down: the v offset flips.
              final px = x + ca * u - sa * t, py = y - (sa * u + ca * t);
              x0 = math.min(x0, px);
              y0 = math.min(y0, py);
              x1 = math.max(x1, px);
              y1 = math.max(y1, py);
            }
            boxes.add((x0: x0, y0: y0, x1: x1, y1: y1));
        }
      }
      if (bx0.isFinite) {
        segments
          ..add((x1: bx0, y1: by0, x2: bx1, y2: by0))
          ..add((x1: bx1, y1: by0, x2: bx1, y2: by1))
          ..add((x1: bx1, y1: by1, x2: bx0, y2: by1))
          ..add((x1: bx0, y1: by1, x2: bx0, y2: by0));
      }
      // A DETAIL boundary is four dashed strokes, written in order.
      for (var k = 0; k + 3 < dashed.length; k += 4) {
        final q = dashed.sublist(k, k + 4);
        windows.add((
          x0: q.map((s) => math.min(s.x1, s.x2)).reduce(math.min),
          y0: q.map((s) => math.min(s.y1, s.y2)).reduce(math.min),
          x1: q.map((s) => math.max(s.x1, s.x2)).reduce(math.max),
          y1: q.map((s) => math.max(s.y1, s.y2)).reduce(math.max),
        ));
      }
    }
    out[sheet.id] = ArchSheetHint(
        scale: scale, boxes: boxes, segments: segments, windows: windows);
  }
  return out;
}

void main() {
  for (final spec in kRefDrawingSpecs) {
    testWidgets('export the ${spec.key} drawing set', (tester) async {
      late WidgetRef ref;
      // Consultant-draft presentation round — the office is the showcase
      // (owner / consultant / address / status + revisions); round O —
      // every building carries its architectural background.
      Future<ProviderContainer> mount(
          Map<String, ArchSheetHint> hints, String pass) async {
        final c = ProviderContainer();
        addTearDown(c.dispose);
        await tester.runAsync(() => loadRefDrawingSpec(c, spec,
            showcase: spec.key == 'office',
            background: _background,
            grids: _grids,
            backgroundHints: hints));
        await tester.pumpWidget(UncontrolledProviderScope(
          key: ValueKey(pass),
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
        return c;
      }

      // Round O fix — pass 1: export once and measure what the issued
      // plans print over each sheet.
      var hints = const <String, ArchSheetHint>{};
      if (_background) {
        await mount(const {}, 'pass1');
        final probe = Directory('$_outRoot/${spec.key}.pass1');
        if (probe.existsSync()) probe.deleteSync(recursive: true);
        probe.createSync(recursive: true);
        expect(
            await tester
                .runAsync(() => writeSubmittalPackageToDir(ref, probe.path)),
            isTrue);
        final fixture = spec.build();
        hints = measureBackgroundHints(probe, fixture.sheets,
            fixture.calibrations.values.first.metersPerPixel);
        probe.deleteSync(recursive: true);
        await tester.pumpWidget(const SizedBox.shrink());
      }
      final c = await mount(hints, 'issue');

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
      // Consultant-draft round N-0 — the composed strings the pre-check
      // matches, in the set's drawing language, and what the project has
      // (the zero-candidate rule).
      File('${dir.path}/drawing_tokens.json').writeAsStringSync(
          const JsonEncoder.withIndent(' ').convert(drawingTokensFor(
              c.read(documentControlProvider).drawingLanguage,
              features: drawingFeaturesOf(c))));
      // Consultant-draft round K-7 — the manifest the pre-check class GR1
      // reads: the axes each sheet's grid holds (one label, one building
      // line, on every sheet).
      if (_grids) {
        final grid = referenceGridFor(spec);
        File('${dir.path}/GRID.json')
            .writeAsStringSync(const JsonEncoder.withIndent(' ').convert({
          'building': spec.key,
          'sheets': [
            for (final (i, s) in spec.build().sheets.indexed)
              {
                'index': i + 1,
                'sheetId': s.id,
                'columns': [
                  for (final a in grid[s.id]!)
                    if (a.family == GridFamily.column) a.label,
                ],
                'rows': [
                  for (final a in grid[s.id]!)
                    if (a.family == GridFamily.row) a.label,
                ],
              },
          ],
        }));
      }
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
      final set = referenceArchPlans(spec, hints: hints, grids: _grids);
      final texts = referenceBackgroundTexts(spec, hints: hints, grids: _grids);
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
              'scale': hints[s.id]?.scale,
              // Each name with its centre, cap height and the total length
              // of its strokes (sheet px): BG2-e / BG2-g measure the issued
              // strokes against these.
              'labels': [
                for (final l in set.bySheet[s.id]!.labels)
                  {
                    'text': l.text,
                    'cx': l.cx,
                    'cy': l.cy,
                    'heightPx': l.heightPx,
                    'widthPx': archTextWidth(l.text, l.heightPx),
                    'strokePx': archLabelStrokes(
                            l.text, l.cx, l.cy, l.heightPx)
                        .fold<double>(
                            0,
                            (n, k) =>
                                n +
                                math.sqrt(math.pow(k.x2 - k.x1, 2) +
                                    math.pow(k.y2 - k.y1, 2))),
                  },
              ],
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
