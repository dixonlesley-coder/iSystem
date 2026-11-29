// Consultant-draft round K (2026-11-28), stage K-6 — the electrical layout
// of a sheet carries that sheet's grid and names the rooms its plan names:
// ONE helper (`electricalLayoutSettingOut`) feeds the standalone exports and
// the submittal package, and the PDF and the DXF print the same strings.
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mechx/store/annotation_store.dart';
import 'package:mechx/store/electrical_store.dart';
import 'package:mechx/store/grid_store.dart';
import 'package:mechx/store/project_store.dart';
import 'package:mechx/store/sheets_store.dart';
import 'package:mechx/ui/electrical/electrical_export.dart';
import 'package:mechx_engine/geometry/structural_grid.dart';
import 'package:mechx_engine/report/electrical_plan_export.dart';
import 'package:mechx_engine/report/plan_setting_out.dart';
import 'package:mechx_engine/report/plan_symbols.dart';

import 'reference_drawing_loader.dart';

Future<WidgetRef> _refOf(WidgetTester tester, ProviderContainer c) async {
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
  return ref;
}

/// The TEXT strings of [dxf] on [layer].
List<String> _dxfTexts(String dxf, String layer) {
  final lines = dxf.split('\n').map((l) => l.trim()).toList();
  final out = <String>[];
  for (var i = lines.indexOf('ENTITIES') + 1; i + 1 < lines.length; i += 2) {
    if (lines[i] != '0' || lines[i + 1] != 'TEXT') continue;
    String? onLayer, text;
    for (var j = i + 2; j + 1 < lines.length && lines[j] != '0'; j += 2) {
      if (lines[j] == '8') onLayer = lines[j + 1];
      if (lines[j] == '1') text = lines[j + 1];
    }
    if (onLayer == layer && text != null) out.add(text);
  }
  return out;
}

void main() {
  testWidgets('the office electrical layout prints the sheet grid and the '
      'room name, the same in PDF and DXF', (tester) async {
    final spec = kRefDrawingSpecs.firstWhere((s) => s.key == 'office');
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await tester.runAsync(() => loadRefDrawingSpec(c, spec));
    final ref = await _refOf(tester, c);
    final mech = c.read(projectControllerProvider);
    final sheets = c.read(sheetsControllerProvider);
    // The first sheet that carries placed electrical items.
    ElectricalPlanData? data;
    late final String sheetId;
    late final int floor;
    for (final s in sheets.sheets) {
      final f = sheets.floorFor(s.id, mech.building.levelCount);
      final d = buildElectricalPlanData(
          project: c.read(electricalProjectProvider),
          result: c.read(electricalResultProvider),
          sheetId: s.id,
          floorIndex: f,
          calibrations: mech.calibrations,
          building: mech.building);
      if (d.nodes.isNotEmpty) {
        data = d;
        sheetId = s.id;
        floor = f;
        break;
      }
    }
    expect(data, isNotNull, reason: 'the office places electrical items');
    final d = data!;
    final mpp = mech.calibrationFor(sheetId)!.metersPerPixel;
    // The devices' extent (sheet px).
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = double.negativeInfinity, y1 = double.negativeInfinity;
    for (final n in d.nodes) {
      if (n.x < x0) x0 = n.x;
      if (n.y < y0) y0 = n.y;
      if (n.x > x1) x1 = n.x;
      if (n.y > y1) y1 = n.y;
    }

    // Before any grid or room: the helper gives an empty grid and no room.
    final none = electricalLayoutSettingOut(ref,
        sheetId: sheetId, floorIndex: floor, metersPerPixel: mpp);
    expect(none.grid.isEmpty, isTrue);
    expect(none.rooms, isEmpty);

    // A grid round the devices, and a 12 x 8 m room well clear of them.
    final grid = c.read(gridLinesProvider.notifier);
    for (final (family, pos) in [
      (GridFamily.column, x0 - 4 / mpp),
      (GridFamily.column, x1 + 4 / mpp),
      (GridFamily.row, y0 - 4 / mpp),
      (GridFamily.row, y1 + 4 / mpp),
    ]) {
      expect(grid.add(sheetId: sheetId, family: family, position: pos).ok,
          isTrue);
    }
    final roomId = c.read(roomAreasProvider.notifier).add(
        sheetId: sheetId,
        floorIndex: floor,
        ax: x1 + 6 / mpp,
        ay: y0,
        bx: x1 + 18 / mpp,
        by: y0 + 8 / mpp);
    expect(roomId, isNotNull);
    final room = c.read(roomAreasProvider).firstWhere((r) => r.id == roomId);
    final no = RegExp(r'\d+').firstMatch(room.name)!.group(0);

    final so = electricalLayoutSettingOut(ref,
        sheetId: sheetId, floorIndex: floor, metersPerPixel: mpp);
    // The ONE grid source: what the plan of this sheet prints.
    expect([for (final a in so.grid.columns) a.label], ['A', 'B']);
    expect([for (final a in so.grid.rows) a.label], ['1', '2']);
    expect(so.rooms.single.name, 'RUANG $no');
    // 12 m x 8 m = 96.0 m2 (nothing nested in it).
    expect(roomAreaLabel(so.rooms.single.areaM2!), '96.0 m2');

    final pdf = latin1.decode(electricalPlanToPdf(
        data: d,
        projectName: 'P',
        sheetName: 'S',
        dateString: '2026-11-28',
        metersPerPixel: mpp,
        grid: so.grid,
        rooms: so.rooms));
    final dxf = electricalPlanToDxf(
        data: d,
        projectName: 'P',
        sheetName: 'S',
        metersPerPixel: mpp,
        plottedScaleDenominator: electricalPlanPlottedScaleDenominator(
            data: d,
            projectName: 'P',
            sheetName: 'S',
            dateString: '2026-11-28',
            metersPerPixel: mpp,
            grid: so.grid),
        grid: so.grid,
        roomLabels: electricalPlanRoomLabelsPx(
            data: d,
            projectName: 'P',
            sheetName: 'S',
            dateString: '2026-11-28',
            metersPerPixel: mpp,
            grid: so.grid,
            rooms: so.rooms));
    expect(_dxfTexts(dxf, kDxfLayerGrid)..sort(), ['1', '2', 'A', 'B']);
    for (final l in ['1', '2', 'A', 'B']) {
      expect(pdf, contains('($l) Tj'), reason: l);
    }
    // The room is outside the devices' extent, so the fit does not show it
    // whole: it prints in both formats or in neither — never in one only.
    final roomTexts = _dxfTexts(dxf, kDxfLayerRoomName);
    final inPdf = pdf.contains('(RUANG $no) Tj');
    expect(roomTexts.contains('RUANG $no'), inPdf);
    if (inPdf) {
      expect(roomTexts, ['RUANG $no', '96.0 m2']);
      expect(pdf, contains('(96.0 m2) Tj'));
    }
    // No setting-out figure on an electrical layout.
    expect(dxf, isNot(contains('G-ANNO-DIMS')));
  });
}
